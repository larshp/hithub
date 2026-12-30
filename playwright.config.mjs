import {defineConfig, devices} from "@playwright/test";

export default defineConfig({
  testDir: "./e2e",
  globalSetup: "./e2e/global-setup.mjs",
  timeout: 30_000,
  expect: {timeout: 5_000},
  fullyParallel: true,
  reporter: "list",
  use: {
    // Tests use relative paths ("ui/create"), a leading slash would drop the
    // service path.
    baseURL: "http://127.0.0.1:3600/sap/zhithub/",
    trace: "retain-on-failure",
    screenshot: "only-on-failure",
    video: "off",
  },
  projects: [
    {name: "chromium", use: {...devices["Desktop Chrome"]}},
    {name: "firefox", use: {...devices["Desktop Firefox"]}},
  ],
  webServer: {
    command: "node server/index.mjs",
    // /health answers from a static branch that never touches the REST
    // dispatch or the database, so it reports ready while the first real API
    // call is still loading the ABAP runtime. Gate on a REST route instead,
    // otherwise the first tests race a cold server and time out.
    url: "http://127.0.0.1:3600/sap/zhithub/api/repos",
    reuseExistingServer: !process.env.CI,
    timeout: 60_000,
    env: {
      ...process.env,
      HITHUB_PORT: "3600",
      HITHUB_FIXTURE_REPOSITORY: "compare-fixture",
      // Parallel browsers share one client address, so the default per-address
      // budget throttles the harness itself. scripts/limits-smoke.mjs covers
      // the rate limiter; here it only needs to stay out of the way.
      HITHUB_RATE_LIMIT: "5000",
    },
  },
});
