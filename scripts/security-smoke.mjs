import {spawn} from "node:child_process";
import {createHash} from "node:crypto";

const port = 3300;
const baseUrl = `http://127.0.0.1:${port}/sap/zhithub`;
const child = spawn(process.execPath, ["server/index.mjs"], {
  env: {...process.env, HITHUB_PORT: String(port), HITHUB_COOKIE_AUTH: "true"},
  stdio: "inherit",
});

try {
  let ready = false;
  for (let attempt = 0; attempt < 50; attempt += 1) {
    try {
      ready = (await fetch(`${baseUrl}/health`)).ok;
      if (ready) break;
    } catch (_error) {
      await new Promise((resolve) => setTimeout(resolve, 100));
    }
  }
  if (!ready) throw new Error("CSRF smoke server did not start");

  const shell = await fetch(`${baseUrl}/`);
  const policy = shell.headers.get("content-security-policy") || "";
  if (!shell.ok || !policy.includes("default-src 'self'")
      || !policy.includes("object-src 'none'")
      || !policy.includes("frame-ancestors 'none'")) {
    throw new Error("CSP smoke did not receive a strict content security policy");
  }
  // ZCL_HITHUB_HTTP_GUARD names the inline script by its hash. Browsers hash it
  // after normalizing the line endings.
  const inlineScript = (await shell.text()).replaceAll("\r\n", "\n")
    .match(/<script>([\s\S]*?)<\/script>/)?.[1] ?? "";
  const scriptHash = createHash("sha256").update(inlineScript).digest("base64");
  if (!policy.includes(`'sha256-${scriptHash}'`)) {
    throw new Error(`CSP does not allow the inline script: sha256-${scriptHash}`);
  }
  const app = await fetch(`${baseUrl}/app.js`);
  const appSource = await app.text();
  if (!app.ok || appSource.includes("innerHTML")
      || appSource.includes("eval(") || appSource.includes("new Function")) {
    throw new Error("UI security smoke found an unsafe DOM execution sink");
  }

  const traversal = await fetch(
    `${baseUrl}/api/repos/%2e%2e%2fsecret`,
  );
  if (traversal.status !== 404
      || !traversal.headers.get("content-type")?.includes("application/problem+json")) {
    throw new Error("path traversal smoke did not reject the route");
  }

  const rejected = await fetch(`${baseUrl}/api/repos`, {
    method: "POST",
    headers: {"content-type": "application/json"},
    body: JSON.stringify({name: "csrf-rejected"}),
  });
  if (rejected.status !== 403
      || !rejected.headers.get("content-type")?.includes("application/problem+json")) {
    throw new Error("CSRF smoke accepted a mutation without a token");
  }

  const accepted = await fetch(`${baseUrl}/api/repos`, {
    method: "POST",
    headers: {
      "content-type": "application/json",
      cookie: "hithub_csrf=smoke-token",
      "x-csrf-token": "smoke-token",
    },
    body: JSON.stringify({name: "csrf-accepted"}),
  });
  if (accepted.status !== 201) {
    throw new Error(`CSRF smoke rejected a valid token: ${accepted.status}`);
  }
  console.log("CSRF smoke test passed");
} finally {
  child.kill("SIGTERM");
}
