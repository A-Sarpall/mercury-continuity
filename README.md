# Continuity

**Payment-incident recovery for business banking customers. An independent prototype.**

> Continuity is an independent, unofficial prototype. It is not affiliated with or endorsed by
> Mercury. Every company, person and payment in it is synthetic, and no real money moves.

In December 2026 a payment vendor problem at one of Mercury's partner banks (Choice Financial Group)
delayed wires, cancelled payroll drawdowns, and held up checks for about a week. Mercury's status page
told customers to send urgent payments by ACH, and later told them *not* to send duplicates "even by
ACH", because the original might still go through. Each customer was left to work out, transaction
by transaction, what had happened to them. The timeline is in [docs/RESEARCH.md](docs/RESEARCH.md).

Continuity answers the five questions a business has during an incident like that, from its own data:

1. **Which of my payments are affected?** Each payment is classified as canceled, delayed, at risk,
   or completed late, and labelled *confirmed* (observed status) or *estimated* (in scope, not yet late).
2. **How much money is affected?** Totals are split into confirmed and estimated.
3. **Which payments need me to act?** A recovery checklist is generated from state, with owners and
   deadlines. It updates itself as payments settle.
4. **Could I pay someone twice?** Duplicate-payment detection works across ACH, wires, drawdowns and
   checks. Every match shows the signals behind it, recurring payments are not flagged, and detection
   never moves money. The same check runs *before* a new payment is sent.
5. **What do I need to do to fully recover?** The checklist includes the easy-to-forget step of
   restoring a lowered drawdown limit before the next payroll.

An internal operations interface lets incident staff:
- scope and preview an incident
- publish updates that every customer sees in their own context
- work a queue of Mercury-owned recovery steps
- investigate any customer
- inspect the webhook inbox and audit log

## Run it locally

Requirements: GHC 9.10 + cabal (via [ghcup](https://www.haskell.org/ghcup/)), PostgreSQL 16, Node 22.

```bash
scripts/db.sh start                         # project-local Postgres cluster in .pgdata on :54329
(cd api && cabal run continuity-api)        # API on :8000; migrates and seeds on first start
(cd web && npm install && npm run dev)      # UI on http://localhost:5173
```

No credentials are needed. Open the app and follow the **Guided demo** bar (about 90 seconds), or
open **Simulation** to step through the eight scenario steps yourself. Use the persona menu to switch between customers (Priya, an admin at Halcyon Robotics, is the
main one) and operations staff. **Reset** restores the starting state. A walkthrough is in
[docs/DEMO_SCRIPT.md](docs/DEMO_SCRIPT.md).

Configuration is optional; see [.env.example](.env.example). The API reads environment variables
directly, so export them, for example with `set -a; source .env; set +a`.

## Tests

```bash
(cd api && cabal test)                 # 98 hspec examples: domain rules, events, scenario, authorization, sandbox adapter, public-demo worlds
(cd web && npm test)                   # unit tests (money parsing)
(cd web && npx playwright test)        # 7 end-to-end tests through the UI (API must be running)
```

## Stack

Haskell (Servant, persistent/esqueleto) and PostgreSQL on the backend; React, TypeScript, Redux
Toolkit (RTK Query) and Tailwind on the frontend, built with Vite. This matches the stack in Mercury's
job posting. Design notes are in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Documents

| | |
|---|---|
| [RESEARCH.md](docs/RESEARCH.md) | Sources and evidence, each claim tagged Verified / Secondary / Anecdotal / Hypothesis |
| [PRD.md](docs/PRD.md) | Problem, personas, user stories, priorities, acceptance criteria, risks |
| [ARCHITECTURE.md](docs/ARCHITECTURE.md) | Modules, event processing, consistency, security |
| [DATABASE.md](docs/DATABASE.md) | Schema and invariants |
| [DECISIONS.md](docs/DECISIONS.md) | Decision log with alternatives considered |
| [METRICS.md](docs/METRICS.md) | What success would mean and how it would be measured. No results are claimed. |
| [PRODUCT_REVIEW.md](docs/PRODUCT_REVIEW.md) | A critical review from five viewpoints; the five biggest weaknesses and what changed |
| [DEPLOYMENT.md](docs/DEPLOYMENT.md) | Hosting plan (Vercel + Render + Neon, $0), per-visitor isolation and abuse limits. Prepared, not deployed |
| [SANDBOX.md](docs/SANDBOX.md) | The optional read-only Mercury sandbox import: safety, token setup, limitations |
| [ROADMAP.md](docs/ROADMAP.md) | What is not built, and what would come next |
| [DEMO_SCRIPT.md](docs/DEMO_SCRIPT.md) | A 90-second demo and a 5–7 minute technical demo |
| [INTERVIEW_PREP.md](docs/INTERVIEW_PREP.md) | How every part works and why, with likely questions |

## What this is not

- It is not connected to Mercury's production systems. An optional, local-only CLI can import accounts
  and transactions read-only from Mercury's **sandbox** ([SANDBOX.md](docs/SANDBOX.md)), but the
  sandbox has no webhooks and the API has no partner-bank field
  ([RESEARCH.md §5](docs/RESEARCH.md#5-api-capabilities-and-limits-relevant-to-the-build)), so the
  incident view only makes sense as an *internal* Mercury feature. The prototype simulates that
  internal view, using Mercury's documented event format.
- It is not evidence that customers were harmed in a particular way. Mercury's status page documents
  the *risk* of paying twice, and a few customers reported publicly that they couldn't tell what was
  happening to their wires ([RESEARCH.md §3](docs/RESEARCH.md#3-customer-evidence)). No source shows
  that anyone actually paid twice, and no interviews were conducted.
