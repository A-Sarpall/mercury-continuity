# Continuity: project context

Independent, unofficial prototype of payment-incident recovery for Mercury business customers.
It was built by Ahan Saripalli (UT Dallas CS, graduating May 2027) as a portfolio piece for
Mercury's Software Engineer – Product role. **Deadline: 2026-12-24.** The audience is Mercury
engineering and product leadership, so every claim must hold up under expert scrutiny.

## Non-negotiables
- **No real money movement.** Never call a write endpoint against Mercury production. Any future
  sandbox integration is read-only (`GET /accounts`, `GET /transactions`).
- **No real customer data.** All companies, people and transactions are synthetic (`api/src/Continuity/Simulation/Seed.hs`).
- **Secrets stay in env vars.** `.env` is gitignored; document new vars in `.env.example`.
- **Don't publish, deploy, or contact Mercury** without Ahan's explicit OK. Don't incur paid infra without approval.
- **Don't fabricate** customer quotes, interviews, metrics, or results. Docs tag claims as
  [Verified] / [Secondary] / [Anecdotal] / [Hypothesis]; see `docs/RESEARCH.md`.
- **Disclose clearly** in the UI that this is an independent prototype with simulated data. Don't use
  Mercury's logo or its proprietary fonts (Arcadia).

## Stack (Mercury's: Haskell + Postgres + React/TypeScript/Redux)
- `api/`: Haskell (GHC 9.10, cabal), Servant, persistent + esqueleto, PostgreSQL 16, hspec.
  - `Continuity.Money`, `Continuity.Domain.*`: pure, framework-free logic: integer-cents money, the
    payment state machine, duplicate detection, incident impact, recovery task generation.
    **All financial classification lives here and is unit tested.** The frontend never computes financial facts.
  - `Continuity.Events`: Mercury-format event ingestion. It dedupes by event id, applies per-field
    `resourceVersion` merge patches, quarantines illegal transitions, and defers updates that
    arrive before their create.
  - `Continuity.Services`: derived state (`recomputeOrg`): impacts, duplicate cases, recovery tasks. Idempotent.
  - `Continuity.Actions`: every state-changing command, with RBAC checks and audit rows.
  - `Continuity.Views`: read models (JSON shapes mirrored in `web/src/lib/types.ts`).
  - `Continuity.Simulation.*`: seed data, the 8 scenario steps, reset.
  - `Continuity.Api`: Servant routes. Each request is one DB transaction; writes take an advisory lock.
- `web/`: Vite + React 19 + TypeScript (strict) + Redux Toolkit / RTK Query + react-router + Tailwind v4.
  Every mutation invalidates the shared `World` tag, so the customer and ops interfaces re-read the same state.

## Conventions
- Money is **integer cents** (`Cents`, an `Int64` newtype) everywhere. Mercury dollar amounts are
  converted once with `Money.dollarsToCents`, which rejects sub-cent values. Never use floating point for money.
- Transaction fields and status/kind values mirror Mercury's API (`docs/RESEARCH.md` §5).
- "Duplicate *event*" (webhook redelivery → no-op, `Events`) and "duplicate *payment*" (two real
  payments for one obligation → flagged for human review, `Domain.Duplicates`) are different concepts.
- Duplicate detection only **flags**. Only the original queued payment of a *confirmed, non-conditional*
  pair can be stopped (`Recovery.cancellationTarget`), and only by an ops user.
- Every state-changing action writes an `audit_log` row in the same DB transaction.
- The demo uses a **simulated clock** (`simulation_state.now`, read with `getNow`). Never use the
  wall clock in domain or simulation code. The only exception is webhook signature timestamps.
- Auth is demo persona-based (`X-Demo-User` header). Tenant scoping comes from the user, never from
  a client-supplied org id. Cross-tenant reads return 404.

## Commands
```bash
scripts/db.sh start                                   # project-local Postgres on :54329
export PATH="$HOME/.ghcup/bin:$PATH"
cd api && cabal run continuity-api                    # http://localhost:8000
cd api && cabal test                                  # hspec (uses database continuity_test)
cd web && npm run dev                                 # http://localhost:5173
cd web && npm test && npx tsc -b && npx oxlint src    # unit tests, types, lint
cd web && npx playwright test                         # e2e (API must be running)
```

## Design
Restrained fintech UI informed by Mercury's public design tokens (`docs/RESEARCH.md` §6): a cool grey
canvas, white surfaces, one indigo accent, green/magenta for money in/out, soft tinted status chips,
pill buttons, and dense tables. No gradients, glassmorphism, emoji icons, or decorative charts.
