import { defineConfig } from '@playwright/test';

/**
 * End-to-end test of both sides of a booking on the Flutter web build, in demo
 * mode. Flutter draws to a canvas, so the test drives the app through its
 * accessibility tree (roles and labels), which also keeps screen readers honest.
 *
 *   flutter build web --no-web-resources-cdn --dart-define=E2E=true
 *   cd e2e && npm test
 */
export default defineConfig({
  testDir: '.',
  timeout: 180_000,
  expect: { timeout: 20_000 },
  reporter: process.env.CI ? 'github' : 'list',
  use: {
    baseURL: 'http://localhost:8091',
    browserName: 'chromium',
    viewport: { width: 400, height: 860 },
    deviceScaleFactor: 2,
    trace: 'retain-on-failure',
  },
  webServer: { command: 'node serve.mjs', url: 'http://localhost:8091', reuseExistingServer: !process.env.CI },
});
