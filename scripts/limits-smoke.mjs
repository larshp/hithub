import {spawn} from "node:child_process";

const port = 3400;
const baseUrl = `http://127.0.0.1:${port}/sap/zhithub`;
const child = spawn(process.execPath, ["server/index.mjs"], {
  env: {
    ...process.env,
    HITHUB_PORT: String(port),
    HITHUB_RATE_LIMIT: "3",
    HITHUB_RATE_WINDOW_MS: "60000",
    HITHUB_BODY_LIMIT: "1b",
  },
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
  if (!ready) throw new Error("limits smoke server did not start");

  const oversized = await fetch(`${baseUrl}/api/repos`, {
    method: "POST",
    headers: {"content-type": "application/json"},
    body: "{}",
  });
  if (oversized.status !== 413
      || !oversized.headers.get("content-type")?.includes("application/problem+json")) {
    throw new Error(`request-size limit returned ${oversized.status}`);
  }

  // A chunked body does not announce its length.
  const chunked = await fetch(`${baseUrl}/api/repos`, {
    method: "POST",
    headers: {"content-type": "application/json"},
    body: new Blob(["{}"]).stream(),
    duplex: "half",
  });
  if (chunked.status !== 413) {
    throw new Error(`chunked request-size limit returned ${chunked.status}`);
  }

  // The refused requests count as well.
  const limited = await fetch(`${baseUrl}/health`);
  if (limited.status !== 429
      || !limited.headers.get("retry-after")) {
    throw new Error("rate limit did not return 429 with Retry-After");
  }
  console.log("request and rate limit smoke test passed");
} finally {
  child.kill("SIGTERM");
}
