# Continuity

**Payment-incident recovery for business banking customers. An independent prototype.**

> Continuity is an independent prototype built for Mercury. It is not affiliated with or endorsed by
> Mercury. Every company, person and payment in it is synthetic, and no real money moves.

**Live demo: https://mercury-continuity.vercel.app** (free hosting: the first visit after a quiet
spell can take up to a minute while the server wakes; the introduction is readable meanwhile).

<p>
  <img src="docs/screenshots/warning-queued.png" alt="Pre-send review: a new ACH payment to Kestrel Machining Co. compared side by side with the original wire still queued at the partner bank, with the reasons they match and the amount at risk" width="100%">
</p>

## The problem

On Dec 8, 2026, a vendor problem at Choice Financial Group, one of Mercury's partner banks, stopped
wires, wire drawdowns and checks for accounts held there. Payments were disrupted for about three
days and drawdowns for six. Mercury's status page gave advice that changed as the incident went on:
- On Dec 9 it said to send urgent payments by ACH.
- That evening it started saying *"please don't send a duplicate, even by ACH. The original payment
  may still go through."*
- Payroll drawdowns from Dec 8–11 were canceled, and providers "may not receive a rejection notice".

A status page speaks to every customer at once. Each business had to work out for itself, payment by
payment, what had happened to its money and what to do. The sourced timeline is in
[docs/RESEARCH.md §2](docs/RESEARCH.md#2-the-december-2026-choice-financial-group-disruption).

## What Continuity does

It answers, from the customer's own data, the five questions a business has during an incident:

1. **Which of my payments are affected?** Each payment is classified as canceled, delayed, at risk
   or completed late. Each classification is labelled *confirmed* (an observed status) or
   *estimated* (in scope, not yet late).
2. **How much money is affected?** Totals are split into confirmed and estimated.
3. **Which payments need me to act?** A recovery checklist is generated from state, with an owner and
   a deadline for each step. It updates itself as payments settle.
4. **Could I pay someone twice?** Duplicate-payment detection works across ACH, wires, drawdowns and
   checks.
   - Every match shows the signals behind it.
   - Recurring payments are not flagged.
   - The same check runs *before* a new payment is sent (pictured above).
   - Detection only flags; it never moves money.
5. **What do I need to do to fully recover?** That includes the easy-to-forget step of restoring a
   lowered drawdown limit before the next payroll.

An internal operations interface lets incident staff:
- scope an incident and publish updates that each customer sees in their own context
- work a queue of Mercury-owned recovery steps
- stop the original of a customer-confirmed duplicate pair (never the replacement)
- inspect the webhook inbox and audit log

**Try it: https://mercury-continuity.vercel.app**. It opens with a one-screen introduction and a
90-second guided demo. Each visitor gets a private copy of the simulation.

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/home.png" alt="Customer home during the incident: the five questions answered from the customer's own payments"></td>
    <td width="50%"><img src="docs/screenshots/duplicate-review.png" alt="Duplicate review: each flagged pair with its score, evidence for and against, and the amount at risk"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/warning-canceled.png" alt="Pre-send review when the original was canceled: the replacement is reasonable, and the risk is only that the provider re-requests the original"></td>
    <td><img src="docs/screenshots/ops-customer.png" alt="Operations view of one customer: affected payments, duplicate cases, and the action to stop only the original queued wire"></td>
  </tr>
</table>

## Evidence, and what it doesn't show

- The incident timeline and the status-page advice are verified from the primary source.
- Public customer posts show confusion about wire status. They are tagged *Anecdotal*
  ([RESEARCH.md §3](docs/RESEARCH.md#3-customer-evidence)).
- **No source shows that any customer actually paid twice, and no interviews were conducted.**
  Continuity addresses the risk Mercury itself documented. It makes no claim of observed harm.

Every claim in the docs is tagged [Verified], [Secondary], [Anecdotal] or [Hypothesis].

## Architecture

```mermaid
flowchart LR
  UI["React 19 + TypeScript<br/>Redux Toolkit / RTK Query"] -->|"/api (JSON)"| API["Servant API<br/>one DB transaction per request"]
  API --> V["Views<br/>(read models)"]
  API --> A["Actions<br/>RBAC + audit row"]
  API --> E["Events<br/>verify → inbox → apply"]
  A --> R["recomputeOrg<br/>impacts · duplicate cases · recovery tasks"]
  E --> R
  R --> D["Pure domain<br/>Money · StateMachine · Impact · Duplicates · Recovery"]
  V --> DB[("PostgreSQL 16")]
  A --> DB
  E --> DB
  R --> DB
```

This is a modular monolith: one Haskell process, one Postgres database, one single-page app.
- All financial classification lives in pure, unit-tested Haskell modules. The frontend never
  computes a financial fact.
- Webhooks use Mercury's documented event format. Redeliveries are recognized by event id.
  Out-of-order updates are merged per field by `resourceVersion`. Illegal transitions are
  quarantined rather than applied.

Details: [ARCHITECTURE.md](docs/ARCHITECTURE.md), [DATABASE.md](docs/DATABASE.md).

## Key decisions

The full log with alternatives is in [DECISIONS.md](docs/DECISIONS.md).

| Decision | Why |
|---|---|
| Mercury's stack: Haskell (Servant, persistent/esqueleto), Postgres, React/TS/Redux | Match the team's stack (D2) |
| Integer cents, exact parsing at the boundary | No floating-point money; sub-cent input is rejected (D3) |
| Per-field versions instead of "last event wins" | Out-of-order webhooks can't regress a field (D5) |
| Derived state recomputed, not incrementally maintained | Idempotent and easy to verify (D6) |
| Explainable additive scoring for duplicates, not ML | Every flag shows its reasons; no training data exists (D8) |
| Only flag; stopping a payment needs customer confirmation and an ops action | Detection never moves money (D9) |
| Warning advice depends on whether the original can still move money | Waiting is wrong when payroll's original was canceled (D18) |
| Simulated clock | The scenario is deterministic and replayable (D13) |

## Safety rules

- **No real money movement.** No Mercury write endpoint is ever called.
- **No real customer data.** All companies, people and transactions are synthetic
  (`api/src/Continuity/Simulation/Seed.hs`).
- **Secrets stay in environment variables.** No credentials are in the repository or in the hosted
  demo.
- The optional Mercury **sandbox** import is read-only (`GET /accounts`, `GET /transactions`),
  local-only, and the hosted API refuses to start if a sandbox token is set.
- **Every state-changing action writes an audit row** in the same database transaction.
- **Tenant isolation.** Tenant scope comes from the user, never from a client-supplied id. In the
  hosted demo each visitor has an isolated world that expires when idle.

## Run it locally

Requirements: GHC 9.10 + cabal (via [ghcup](https://www.haskell.org/ghcup/)), PostgreSQL 16, Node 22.

```bash
scripts/db.sh start                         # project-local Postgres cluster in .pgdata on :54329
(cd api && cabal run continuity-api)        # API on :8000; migrates and seeds on first start
(cd web && npm install && npm run dev)      # UI on http://localhost:5173
```

No credentials are needed.
- Choose **Start the guided demo** in the introduction, or open **Simulation** to run the eight
  scenario steps yourself.
- **Viewing as …** in the dark banner switches personas: Priya, the admin at Halcyon Robotics, is the main one, alongside
  Mercury operations staff.
- **Reset** restores the starting state.

The script is in [DEMO_SCRIPT.md](docs/DEMO_SCRIPT.md). Optional configuration is in
[.env.example](.env.example).

## Tests

| Suite | Count | Covers |
|---|---|---|
| `cd api && cabal test` (hspec) | 98 examples | Money, state machine, impact, duplicates, recovery rules, event ingestion, the 8-step scenario, authorization, sandbox adapter, public-demo worlds |
| `cd web && npm test` (vitest) | 3 | Money parsing |
| `cd web && npx playwright test` | 8 end-to-end | Disclosure on every page, a customer decision and an ops cancellation agreeing across both interfaces, all eight steps, reset, a bookkeeper denied a decision, the pre-send warning, the guided demo, the first-visit intro |
| `cd web && HOSTED_URL=… npx playwright test` | 4 against the live demo | Full guided demo, visitor isolation and reset, expired worlds, phone layout |

CI runs the backend and frontend suites on every push.

## Limitations

- **Not connected to Mercury.** The sandbox has no webhooks and the public API has no partner-bank
  field ([RESEARCH.md §5](docs/RESEARCH.md#5-api-capabilities-and-limits-relevant-to-the-build)).
  The incident view could only be built as an *internal* Mercury feature. The prototype simulates
  that view using Mercury's documented event format.
- **Duplicate scoring weights are hand-set**, not calibrated on real data. False-positive and
  false-negative rates are unknown.
- **Demo auth** is persona-based (`X-Demo-User`). There is no real login.
- **Free hosting.** The API sleeps when idle; the first request can take up to a minute while it
  wakes.
- **What isn't built:** notifications and the other items in [ROADMAP.md](docs/ROADMAP.md).

## Documents

| | |
|---|---|
| [RESEARCH.md](docs/RESEARCH.md) | Sources and evidence, each claim tagged |
| [PRD.md](docs/PRD.md) | Problem, personas, user stories, acceptance criteria, risks |
| [DESIGN.md](docs/DESIGN.md) | What was observed in Mercury's product, the design system, remaining differences |
| [ARCHITECTURE.md](docs/ARCHITECTURE.md) | Modules, event processing, consistency, security |
| [DATABASE.md](docs/DATABASE.md) | Schema and invariants |
| [DECISIONS.md](docs/DECISIONS.md) | Decision log with alternatives considered |
| [METRICS.md](docs/METRICS.md) | What success would mean and how to measure it. No results are claimed |
| [PRODUCT_REVIEW.md](docs/PRODUCT_REVIEW.md) | A critical review from five viewpoints |
| [DEPLOYMENT.md](docs/DEPLOYMENT.md) | Hosting (Vercel + Render + Neon, free tiers), per-visitor isolation, abuse limits |
| [SANDBOX.md](docs/SANDBOX.md) | The optional read-only sandbox import |
| [ROADMAP.md](docs/ROADMAP.md) | What is not built, and what would come next |
| [DEMO_SCRIPT.md](docs/DEMO_SCRIPT.md) | A 90-second demo and a technical demo |

---

Built by Ahan Saripalli as an independent prototype. Mercury is a fintech company, not a bank;
banking services are provided by its partner banks. Nothing here is Mercury's code, data or brand.
