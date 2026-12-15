import { defineConfig, devices } from "@playwright/test";

export default defineConfig({
  testDir: "./tests",
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: 0,
  workers: 2,
  timeout: 30_000,
  use: {
    ...devices["Desktop Chrome"],
    bypassCSP: false,
    baseURL: "http://127.0.0.1:3317",
    launchOptions: {
      executablePath: process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE_PATH,
    },
  },
  webServer: {
    command: "npm start -- --hostname 127.0.0.1 --port 3317",
    url: "http://127.0.0.1:3317",
    reuseExistingServer: false,
    timeout: 30_000,
  },
});
