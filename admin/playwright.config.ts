import { defineConfig, devices } from '@playwright/test'

const adminPort = 5174
const apiPort = 8000
const python =
  process.platform === 'win32'
    ? '..\\server\\.venv\\Scripts\\python.exe'
    : '../server/.venv/bin/python'
const useInstalledChrome = !process.env.CI && process.platform === 'win32'

export default defineConfig({
  testDir: './e2e',
  fullyParallel: false,
  workers: 1,
  timeout: 90_000,
  expect: { timeout: 15_000 },
  reporter: [['list']],
  use: {
    baseURL: `http://127.0.0.1:${adminPort}`,
    trace: 'on-first-retry',
    screenshot: 'only-on-failure',
  },
  projects: [
    {
      name: 'chromium',
      use: {
        ...devices['Desktop Chrome'],
        ...(useInstalledChrome ? { channel: 'chrome' } : {}),
      },
    },
  ],
  webServer: [
    {
      command: `${python} scripts/run_ui_test_api.py`,
      cwd: '../server',
      url: `http://127.0.0.1:${apiPort}/api/v1/health`,
      reuseExistingServer: true,
      timeout: 120_000,
    },
    {
      command: `npx vite --host 127.0.0.1 --port ${adminPort}`,
      url: `http://127.0.0.1:${adminPort}`,
      reuseExistingServer: false,
      timeout: 120_000,
      env: {
        ...process.env,
        VITE_API_BASE_URL: '',
      },
    },
  ],
})
