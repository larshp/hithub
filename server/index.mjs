// The local host of the ABAP application.
//
// ZCL_HITHUB_HTTP answers every request, including the policies around it:
// request IDs, the content security policy, CORS, the rate limit, CSRF and the
// body limit are in ZCL_HITHUB_HTTP_GUARD. What is left here needs the process
// or the socket: starting the runtime, reading the body, timeouts, concurrency
// and process telemetry.
import express from "express";
import {readFileSync} from "node:fs";
import {fileURLToPath} from "node:url";
import {
  createLocalDatabase,
  sqliteSchemaStatements,
} from "../scripts/local-database.mjs";
import {readSerializedAssets} from "../scripts/local-assets.mjs";
import {initializeABAP} from "../output/init.mjs";
import {cl_express_icf_shim} from "../output/express-icf-shim/cl_express_icf_shim.clas.mjs";
import {zcl_hithub_persistence} from "../output/project/zcl_hithub_persistence.clas.mjs";
import {
  zcl_hithub_local_asset_store,
} from "../output/project/zcl_hithub_local_asset_store.clas.mjs";
import {
  zcl_hithub_http_settings,
} from "../output/project/zcl_hithub_http_settings.clas.mjs";
import {
  zcl_hithub_request_id,
} from "../output/project/zcl_hithub_request_id.clas.mjs";
import {logEvent} from "./logger.mjs";
import {metricsSnapshot, observeRequest} from "./metrics.mjs";
import {createGitAdmission} from "./git-admission.mjs";
import {seedDatabase} from "./seed.mjs";

const environment = process.env;

await initializeABAP();
const generated = readFileSync(new URL("../output/init.mjs", import.meta.url), "utf8");
const database = await createLocalDatabase(sqliteSchemaStatements(generated));
globalThis.abap.context.databaseConnections.DEFAULT = database;
// ZCL_HITHUB_PERSISTENCE defaults to the SAP adapters, which is right for an
// installed ICF service but wrong here: this process drives SQLite and holds
// its repository lock in memory. Opt out before serving a single request.
await zcl_hithub_persistence.use_open_abap();
// The policies are off until they are configured, because an installed service
// has a gateway for them. The values are passed on as they are, ABAP parses
// them and knows the defaults.
await zcl_hithub_http_settings.configure({
  iv_cors_origins: environment.HITHUB_CORS_ORIGIN ?? "",
  iv_cookie_auth: environment.HITHUB_COOKIE_AUTH ?? "",
  iv_csrf_cookie: environment.HITHUB_CSRF_COOKIE ?? "",
  iv_body_limit: environment.HITHUB_BODY_LIMIT ?? "",
  iv_rate_limit: environment.HITHUB_RATE_LIMIT ?? "",
  iv_rate_window_ms: environment.HITHUB_RATE_WINDOW_MS ?? "",
});
// ZCL_HITHUB_HTTP serves the browser UI from the asset store in both runtimes.
// An installed service finds the assets in the MIME repository; here they have
// to be handed over from the serialized SMIM files before the first request.
const frontendRoot = fileURLToPath(new URL("../src/frontend", import.meta.url));
for (const asset of await readSerializedAssets(frontendRoot)) {
  await zcl_hithub_local_asset_store.register({
    iv_name: asset.name,
    iv_mime_type: asset.mimeType,
    iv_content: asset.content,
  });
}
await seedDatabase(database, environment);

// The path of the serialized SICF node, see src/http/*.sicf.xml.
const servicePath = "/sap/zhithub";
const host = "127.0.0.1";
const port = Number(environment.HITHUB_PORT || 3000);
const configuredTimeout = Number(environment.HITHUB_OPERATION_TIMEOUT_MS);
const operationTimeoutMs = configuredTimeout > 0 && Number.isFinite(configuredTimeout)
  ? configuredTimeout : 120000;
const bodyLimit = Number((await zcl_hithub_http_settings.body_limit()).get());

// Only for requests the ABAP application cannot answer itself.
function sendProblem(req, res, status, title, name, detail) {
  res.setHeader("X-Request-ID", req.headers["x-request-id"]);
  res.status(status).type("application/problem+json").send(JSON.stringify({
    type: `https://hithub.invalid/problems/${name}`,
    title,
    status,
    detail,
    instance: req.path,
  }));
}

function limitConcurrency(limit, applies, name, detail) {
  const admission = createGitAdmission(limit);
  return (req, res, next) => {
    if (!applies(req)) {
      next();
      return;
    }
    if (!admission.acquire()) {
      res.setHeader("Retry-After", "1");
      sendProblem(req, res, 503, "Service Unavailable", name, detail);
      return;
    }
    // Emitted exactly once, whether or not the response was completed.
    res.once("close", () => admission.release());
    next();
  };
}

const app = express();

app.use(async (req, _res, next) => {
  // Resolved here as well, so that the log and the answers below carry the ID
  // the application uses.
  const requestId = await zcl_hithub_request_id.resolve({
    iv_supplied: req.get("x-request-id") ?? "",
  });
  req.headers["x-request-id"] = requestId.get();
  // ICF provides the peer address in this field, the shim does not.
  req.headers["~remote_addr"] = req.socket.remoteAddress ?? "";
  next();
});

app.use(limitConcurrency(
  Number(environment.HITHUB_HTTP_CONCURRENCY || 64),
  () => true,
  "http-backpressure",
  "HTTP request capacity is currently exhausted.",
));
app.use(limitConcurrency(
  Number(environment.HITHUB_GIT_CONCURRENCY || 8),
  (req) => req.path.includes(".git/"),
  "git-backpressure",
  "Git operation capacity is currently exhausted.",
));

app.use((req, res, next) => {
  const startedAt = Date.now();
  const request = {
    method: req.method,
    path: req.path,
    request_id: req.headers["x-request-id"],
  };
  res.setTimeout(operationTimeoutMs, () => {
    if (res.headersSent) return;
    logEvent("error", "http.timeout", {...request, timeout_ms: operationTimeoutMs});
    sendProblem(req, res, 504, "Gateway Timeout", "timeout",
      "The operation exceeded its configured timeout.");
  });
  res.on("finish", () => {
    const duration = Date.now() - startedAt;
    logEvent(res.statusCode >= 500 ? "error" : "info", "http.request", {
      ...request,
      status: res.statusCode,
      duration_ms: duration,
    });
    observeRequest(res.statusCode, duration);
  });
  next();
});

app.get("/metrics", (_req, res) => {
  res.type("application/json").send(JSON.stringify(metricsSnapshot()));
});

app.use(express.raw({type: "*/*", limit: bodyLimit}));
app.use((error, req, _res, next) => {
  if (error?.type !== "entity.too.large") {
    next(error);
    return;
  }
  // The body was not kept. Tell the application how long it was, a chunked or
  // compressed one did not say, and leave the answer to its limit.
  req.headers["content-length"] = String(error.received ?? error.length);
  next();
});

// Express 5 leaves req.body undefined when there is no body to parse, the ICF
// shim always reads it as a Buffer.
app.use((req, _res, next) => {
  if (!Buffer.isBuffer(req.body)) req.body = Buffer.alloc(0);
  next();
});

// Mirror the serialized SAP SICF mount locally. The shim splits the path into
// ~script_name, the service node, and ~path_info, just as ICF does before
// ZCL_HITHUB_HTTP sees it. A route rather than app.use keeps req.path complete:
// the shim removes the first occurrence of base, which has to be the mount.
app.all(`${servicePath}{/*splat}`, (req, res) => cl_express_icf_shim.run({
  req, res, class: "ZCL_HITHUB_HTTP", base: servicePath,
}));
app.all("/{*splat}", (req, res) => cl_express_icf_shim.run({
  req, res, class: "ZCL_HITHUB_HTTP",
}));

app.use((error, req, res, next) => {
  const failure = {
    method: req.method,
    path: req.path,
    request_id: req.headers["x-request-id"],
  };
  if (res.headersSent) {
    logEvent("error", "http.error", {...failure, error_type: error?.type || "internal"});
    next(error);
    return;
  }
  logEvent("error", "http.error", {...failure, status: 500, error_type: "internal"});
  sendProblem(req, res, 500, "Internal Server Error", "internal-error",
    "The request could not be completed.");
});

const httpServer = app.listen(port, host, (error) => {
  if (error) throw error;
  logEvent("info", "server.started", {
    host, port, url: `http://${host}:${port}${servicePath}/`,
  });
});
httpServer.requestTimeout = operationTimeoutMs;
httpServer.headersTimeout = Math.min(operationTimeoutMs, 60000);
