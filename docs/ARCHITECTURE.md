# Architecture

Continuity is a modular monolith: one Haskell API process, one PostgreSQL database, and one
single-page React app. There is no queue, cache, or second service. At this scale every guarantee
below can be had from one Postgres transaction, and each extra moving part would be something
else to explain and keep running. See [DECISIONS.md](DECISIONS.md) D1.

```
 browser ── React + RTK Query ──/api──▶ Servant (Continuity.Api)
                                          │  one DB transaction per request
                     ┌────────────────────┼──────────────────────────┐
                     ▼                    ▼                          ▼
              Views (read)        Actions (commands)        Events (webhook ingest)
                     │              │   RBAC + audit             │ verify → inbox → apply
                     │              ▼                            ▼
                     │        Services.recomputeOrg  ◀───────────┘
                     │   impacts · duplicate cases · recovery tasks
                     │              │ uses only pure domain modules
                     │              ▼
                     │   Money · Domain.{StateMachine, Impact, Duplicates, Recovery}
                     ▼
                PostgreSQL 16 (persistent / esqueleto)
```

## Layers

| Module | Role | Side effects |
|---|---|---|
| `Continuity.Money` | `Cents` (`Int64` newtype); exact dollar → cents parsing; USD formatting | none |
| `Domain.StateMachine` | Mercury's six statuses and the legal transitions between them | none |
| `Domain.Impact` | Classify one transaction against one incident scope | none |
| `Domain.Duplicates` | Score candidate payment pairs; explain every point | none |
| `Domain.Recovery` | Generate the recovery checklist from current facts | none |
| `Events` | Signature check, event inbox, ordered field-level application | DB |
| `Services` | Recompute derived state for one organization | DB |
| `Actions` | Every command: authorization, validation, audit, recompute | DB |
| `Views` | Read models for both interfaces; tenant scoping | DB (read) |
| `Simulation.Seed` / `Scenario` | Synthetic world; the eight-step incident | DB, via `Events` |
| `Api` | Servant routes, transaction boundary, write lock, CORS | HTTP |

The domain modules take plain values and return plain values. They never read the clock or the
database, so their tests need neither (`test/MoneySpec`, `StateMachineSpec`, `ImpactSpec`,
`DuplicatesSpec`, `RecoverySpec`). Everything that decides a financial fact lives here. The frontend
only renders what the API returns. It does no arithmetic beyond dividing cents by 100 for display,
plus parsing user-typed amounts into integer cents.

## Event processing

Mercury documents webhooks as at-least-once with no ordering guarantee. Each event carries
`resourceVersion` and a JSON Merge Patch ([RESEARCH.md §5](RESEARCH.md#5-api-capabilities-and-limits-relevant-to-the-build)).
`Continuity.Events.ingest` handles a delivery in the caller's transaction:

1. **Verify.** It checks `Mercury-Signature: t=…,v1=…`, an HMAC-SHA256 over `"t.body"`, with a
   constant-time comparison and a 5-minute timestamp tolerance. A bad signature returns 401, and
   nothing is stored.
2. **Inbox.** It inserts into `webhook_events` keyed by the event `id`. If the id already exists, the
   delivery count goes up and the outcome is `duplicate_delivery`. The event is **not re-applied**.
   This is redelivery handling. It is unrelated to duplicate *payments*.
3. **Apply.**
   - `create` builds the transaction row, mapping Mercury's `kind` and details to a rail, converting
     `amount` dollars to cents exactly, and recording version 1 for every field.
   - `update` applies the patch *field by field*. Each field remembers the version that last wrote
     it (`transactions.field_versions`). A field is written only if the event's version is newer, so
     a late v2 can still fill a field that v3 didn't touch, and can never overwrite a field v3 set.
4. **Guard the state machine.** A status change that `Domain.StateMachine` forbids is handled in
   one of two ways:
   - If versions are missing in between, the missing event may hold the intermediate status, so the
     event is **deferred**.
   - Otherwise it is **quarantined** for an operator. History is never rewritten.
5. **Before create.** An update for an unknown transaction is deferred. Once the create lands, its
   deferred events are replayed oldest-version-first until no more progress is made.

The outcomes are `applied`, `partially_applied`, `stale`, `duplicate_delivery`, `deferred`, and
`quarantined`. They are visible in the ops Event inbox and tested in `test/EventsSpec`.

The simulator produces its payment activity by signing and delivering events through this same
path. Event ids are deterministic (UUIDv5), so replaying a step's events yields `duplicate_delivery`,
not a second application.

Mercury's sandbox does not offer webhooks. A separate, local-only CLI (`continuity-sandbox`,
`Continuity.Mercury.*`) reads accounts and transactions from the sandbox with GET requests and maps
them into the same tables, labelled `source = mercury_sandbox`; see [SANDBOX.md](SANDBOX.md). A production integration would also poll the Events API
(90-day retention) to reconcile missed deliveries. Because ingestion is idempotent, the same
`ingest` function serves both paths.

## Derived state

`Services.recomputeOrg` rebuilds three things for one organization from the current transactions,
incidents, decisions and authorizations:

- **Incident impacts.** For each non-draft incident, it selects the org's transactions on in-scope
  partner banks with an esqueleto join, then runs `Impact.classify`. Impacts are replaced wholesale.
- **Duplicate cases.** It collects outgoing payments that can still move money, plus a 30-day
  lookback of settled payments, and runs `Duplicates.findDuplicates`. Cases are upserted by a stable
  `pair_key`. Human decisions are preserved. When a case stops matching, it becomes `resolved` with a
  note that distinguishes a prevented duplicate from a risk that simply went away.
- **Recovery tasks.** It calls `Recovery.generate` and upserts tasks by `dedupe_key`:
  - A task whose condition is met is marked done by `system`.
  - An open task the rules no longer produce becomes `not_applicable` ("No longer needed"), not
    done. For example, if a queued payment went out before anyone stopped it, its cancel step is marked
    not applicable, and a refund step appears instead.
  - Tasks completed by people keep their attribution.

Recompute is idempotent: running it twice changes nothing (tested). Every command and every
applied event calls it before the transaction commits, so a reader never sees a transaction status
without its matching impacts, cases and tasks.

## Duplicate payments

A pair is considered only if all of these hold:
- both payments can still move money (a canceled payment counts only if its originator can retry it, as with a drawdown)
- they share a recipient (saved counterparty, destination account fingerprint, or normalized name)
- the amounts are equal or within 0.5% (capped at $50)
- they were created within 21 days of each other

Scoring is additive and every point comes with a sentence:

| Signal | Points |
|---|---|
| Same saved recipient or destination account / same normalized name | +35 / +20 |
| Identical / near amount | +30 / +15 |
| Linked to the same obligation (bill, payroll run) | +30 |
| A shared invoice or payroll reference in the memos | +20 |
| Created ≤ 3 days apart / within the window | +10 / +5 |
| Different rails, and one payment was hit by an incident (the manual-replacement pattern) | +15 |
| The canceled side can be re-initiated by its originator | +10 |
| **Different** invoice references | −30 |
| The pair fits the recipient's regular cadence (rent, biweekly contractor) | −50 |

A pair is flagged at 55 and rated high confidence at 75. A pair with a canceled side is
*conditional*: it only becomes a double payment if the originator retries. Conditional pairs are
capped at 74, so they are never rated high confidence.

Detection never acts. A customer admin confirms or dismisses the match (dismissing requires a note).
For a confirmed, non-conditional pair, `Recovery.cancellationTarget` names the one payment that may
be stopped:
- the original, if it is still queued
- otherwise the replacement, if it is still pending

For a conditional pair there is no target, because the live side is the customer's legitimate
replacement. Instead the customer gets a step to prevent the canceled payment from being retried.
`Actions.opsCancelTransaction` enforces the same function, so the checklist and the permission check
cannot disagree.

The same scorer runs on a draft before sending (`POST /customer/payments/precheck`). Sending a
flagged draft requires explicit acknowledgement (otherwise the API returns 409).

## Consistency and concurrency

- Each HTTP request runs in exactly one database transaction (`runSqlPool`). An `AppError` thrown
  anywhere rolls the whole request back, including its audit rows.
- Writes take `pg_advisory_xact_lock(7417)`, so recomputation never interleaves. Throughput is
  bounded by one writer, which is deliberate for a demo; [ROADMAP.md](ROADMAP.md) describes
  per-organization locking.
- The frontend has one cache. Every mutation invalidates the RTK Query `World` tag, so every open
  view re-reads server state. Because of this, a decision made as the customer is visible to ops
  immediately, and vice versa. Neither side keeps its own copy of a financial fact.

## Security model

- **Public-demo isolation** (`CONTINUITY_PUBLIC_DEMO=1`). Each visitor has a private world: a
  Postgres schema selected per transaction with `SET LOCAL search_path`. The id is server-issued and
  validated, and worlds are capped, expire when idle and are rate-limited. See
  [DEPLOYMENT.md](DEPLOYMENT.md). Locally there is one shared world in `public`.
- **Authentication** is a demo stand-in. The persona id travels in `X-Demo-User`. There is no
  login, by design (the brief asked for one-click demo access). Everything downstream of `Actor`
  would be unchanged under real sessions.
- **Tenant isolation.** The organization always comes from the authenticated user, never from the
  request. Customer reads filter by `org_id`, and fetching another tenant's object returns 404, so
  its existence isn't revealed (tested).
- **Roles:**

  | Role | Can do |
  |---|---|
  | `admin` | Send payments, decide duplicates, change drawdown limits |
  | `bookkeeper` | Read everything in the org; complete bookkeeping steps |
  | `ops_agent` | Read all orgs; work the Mercury queue; cancel a confirmed duplicate |
  | `ops_lead` | Everything `ops_agent` can do, plus declare, update and resolve incidents |

  Customers get 403 on `/ops/*`.
- **Audit.** Every command writes an `audit_log` row in the same transaction, with before/after
  values. The log is append-only by convention; production would add a database-level guard
  ([ROADMAP.md](ROADMAP.md)).
- **Validation.**
  - Amounts must be positive and at most $10M per simulated payment.
  - Rails must come from a fixed list.
  - Accounts and counterparties must belong to the caller.
  - Incident windows must be ordered, and status changes must go through the state machine.
- **Secrets** come from environment variables only (`.env.example`). The repository contains no
  credentials.

## Frontend

- Vite + React 19 + TypeScript (strict). Routing uses react-router. State lives in Redux Toolkit:
  a small session slice (persona, simulation panel) plus RTK Query for all server state.
- `src/lib/types.ts` mirrors `Continuity.Views` one-to-one. Pages are in `src/pages/customer` and
  `src/pages/ops`, with shared components in `src/components`. Every query renders explicit
  loading, empty and error states.
- The design follows conventions observed in Mercury's public demo ([DESIGN.md](DESIGN.md)):
  - Geist instead of the proprietary Arcadia; one indigo accent; tinted status chips; pill buttons.
  - Tokens in `src/index.css`, components in `src/components/ui.tsx`; a comfortable density for
    customers and a compact one for operations.
  - A navigation drawer and two-line transaction lists on phones.
  - No charts other than one proportional bar list on the ops dashboard.

## Tests

| Suite | What it covers |
|---|---|
| `api/test/MoneySpec` | Exact cents parsing, sub-cent rejection, formatting |
| `StateMachineSpec` | Every allowed and forbidden transition |
| `ImpactSpec` | Scope matching, confirmed vs estimated, restored rails |
| `DuplicatesSpec` | Each signal; recurring rent and biweekly contractors not flagged; different invoices not flagged; conditional cap |
| `RecoverySpec` | Each task rule; cancellation target rules; conditional pairs never route the replacement for cancellation |
| `EventsSpec` (Postgres) | Duplicate delivery, out-of-order, stale, quarantine, gap deferral, update-before-create, signatures |
| `ScenarioSpec` (Postgres) | The eight steps end to end; idempotent recompute; prevention path; authorization (404/403/409) |
| `WorldSpec` (Postgres + HTTP) | Public-demo worlds: isolation, id validation, eviction, idle expiry, 400/410 contract, rate limit |
| `MercurySpec` (mock HTTP + Postgres) | Sandbox adapter: schema validation, pagination, retries, GET-only, production URL refused, labelled import |
| `web/src/lib/format.test.ts` | Dollar input → cents |
| `web/e2e/demo.spec.ts` (Playwright) | Disclosure; full scenario; cross-interface consistency; reset; role limits; pre-send warning; the guided demo from outage to a prevented double payment |
