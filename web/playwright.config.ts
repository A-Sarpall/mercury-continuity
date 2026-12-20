import { defineConfig } from '@playwright/test'

// Expects the API on :8000 (cabal run continuity-api) and Postgres running (scripts/db.sh start).
export default defineConfig({
  testDir: './e2e',
  fullyParallel: false,
  workers: 1,
  timeout: 60_000,
  use: { baseURL: 'http://localhost:5173', viewport: { width: 1440, height: 1000 } },
  webServer: { command: 'npx vite --port 5173 --strictPort', url: 'http://localhost:5173', reuseExistingServer: true },
})
