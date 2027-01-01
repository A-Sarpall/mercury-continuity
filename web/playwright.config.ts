import { defineConfig } from '@playwright/test'

// Local: expects the API on :8000 (cabal run continuity-api) and Postgres running (scripts/db.sh start).
// Hosted: HOSTED_URL=https://… npx playwright test runs only e2e/hosted.spec.ts against that deployment.
const hosted = process.env.HOSTED_URL

export default defineConfig({
  testDir: './e2e',
  fullyParallel: false,
  workers: 1,
  timeout: hosted ? 180_000 : 60_000,
  ...(hosted ? { testMatch: 'hosted.spec.ts' } : { testIgnore: 'hosted.spec.ts' }),
  use: { baseURL: hosted ?? 'http://localhost:5173', viewport: { width: 1440, height: 1000 } },
  ...(hosted ? {} : { webServer: { command: 'npx vite --port 5173 --strictPort', url: 'http://localhost:5173', reuseExistingServer: true } }),
})
