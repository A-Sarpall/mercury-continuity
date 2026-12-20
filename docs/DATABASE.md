# Database

PostgreSQL 16. The schema is declared once in `api/src/Continuity/Model.hs` (persistent's
`persistLowerCase` quasi-quoter) and created with `migrateAll` on startup. Reset drops the `public`
schema, re-migrates, and re-seeds (`Simulation.Seed.resetDatabase`).

Conventions:
- Ids are text. Seed and simulator ids are deterministic UUIDv5, so a reset reproduces the same world.
- Money is `bigint` cents (`Cents`), signed for transactions: negative means money out, as in Mercury's API.
- Times are `timestamptz` in UTC. The UI shows them in US Eastern, the timezone Mercury's status updates used.
- Status and kind columns are text, but they are validated in Haskell against closed sum types
  (`Domain.StateMachine.Status`, `Domain.Duplicates.Rail`) before anything is written.
- `jsonb` stores small lists and maps that are always read whole (`JSONB a` wrapper in `Continuity.Json`).

## Tables

### Tenants and people
| Table | Key columns | Notes |
|---|---|---|
| `organizations` | `id`, `name`, `industry` | One per business customer |
| `users` | `id`, `org_id` (null for ops staff), `role` | `admin`, `bookkeeper`, `ops_agent`, `ops_lead` |

### Banking
| Table | Key columns | Notes |
|---|---|---|
| `partner_banks` | `id`, `name` | `choice`, `column`. Internal attribution; Mercury's public API has no such field |
| `accounts` | `org_id`, `partner_bank_id`, `opening_cents` | Balances are derived from opening balance plus transactions; no balance column can drift |
| `counterparties` | `org_id`, `name`, `destination_fingerprint`, `destination_last4` | The fingerprint lets two recipient records pointing at the same bank account match |
| `obligations` | `org_id`, `counterparty_id`, `kind`, `reference`, `amount_cents`, `due_at`, `employee_count` | Bills, payroll runs and rent that payments settle |
| `drawdown_authorizations` | `org_id`, `counterparty_id`, `limit_cents`, `original_limit_cents` | Supports the "lower to $0.01, then restore" guidance |

### Transactions and events
| Table | Key columns | Notes |
|---|---|---|
| `transactions` | Mercury fields (`kind`, `status`, `amount_cents`, `created_at`, `posted_at`, `estimated_delivery_date`, `failed_at`, `reason_for_failure`, `external_memo`, `bank_description`, `tracking_number`) plus `rail`, `obligation_id`, `initiated_by`, `resource_version`, `field_versions jsonb`, `source` | `field_versions` maps each tracked field to the event version that last wrote it. This is what makes out-of-order delivery safe |
| `transaction_status_history` | `txn_id`, `from_status`, `to_status`, `resource_version`, `occurred_at`, `event_id` | Append-only. Every status change, with the event that caused it |
| `webhook_events` | `id` (Mercury event id, **primary key**), `resource_id`, `resource_version`, `payload jsonb`, `delivery_count`, `outcome`, `outcome_detail` | The inbox. The primary key is what makes redelivery a no-op |

### Incidents and derived state
| Table | Key columns | Notes |
|---|---|---|
| `incidents` | `status`, `severity`, `partner_bank_ids`, `rails`, `restored_rails`, `directions` (jsonb), `window_start`, `window_end`, `resolved_at` | The scope that ops declares |
| `incident_updates` | `incident_id`, `status`, `body`, `customer_action`, `published_at` | The customer-visible timeline |
| `incident_impacts` | `incident_id`, `txn_id`, `org_id`, `impact`, `certainty`, `amount_cents`, `explanation` | **Derived.** Unique on (`incident_id`, `txn_id`). Rebuilt by recompute |
| `duplicate_cases` | `org_id`, `pair_key`, `txn_a_id`, `txn_b_id`, `score`, `confidence`, `reasons jsonb`, `counter_evidence jsonb`, `conditional`, `status`, `decision_note`, `decided_by`, `decided_at` | **Derived, with human decisions preserved.** Unique on (`org_id`, `pair_key`) |
| `recovery_tasks` | `org_id`, `dedupe_key`, `kind`, `owner`, `owner_role`, `due_at`, `priority`, links to txn/case/obligation, `status` (`open`, `done`, `not_applicable`), `completed_by` | **Derived, with completions preserved.** Unique on (`org_id`, `dedupe_key`) |

### Operations
| Table | Notes |
|---|---|
| `audit_log` | `at`, `actor_id`, `actor_type` (`user`, `system`, `webhook`, `simulation`), `org_id`, `action`, `entity_type`, `entity_id`, `summary`, `before`/`after` jsonb. Written in the same transaction as the change |
| `simulation_state` | A single row: simulated `now`, `completed_steps`, `seed_version` |

## Invariants

| Invariant | Enforced by |
|---|---|
| A webhook event is applied at most once | `webhook_events.id` primary key, checked before apply |
| A field is never overwritten by an older event | Per-field version comparison in `Events` |
| Status changes follow Mercury's lifecycle | `Domain.StateMachine.canTransition`; illegal changes are quarantined |
| One case per payment pair; one task per rule instance | Unique (`org_id`, `pair_key`) and (`org_id`, `dedupe_key`) |
| Derived state matches facts at commit | `recomputeOrg` runs inside every write transaction |
| Writes do not interleave | `pg_advisory_xact_lock(7417)` |
| Every change is attributable | An audit row in the same transaction |
| Money is exact | `bigint` cents; dollar input parsed with `Money.dollarsToCents` (rejects sub-cent) |

## Known gaps (acceptable at demo scale, listed for production)

- **No secondary indexes beyond the unique constraints.** The seed has about 25 organizations and a
  few hundred transactions. Production would add `transactions (org_id, created_at desc)`,
  `transactions (account_id, status)`, `webhook_events (resource_id, outcome, resource_version)`,
  and `audit_log (org_id, at desc)`.
- **Status and kind are text, not Postgres enums or CHECK constraints.** They are validated in
  Haskell. A CHECK constraint would also protect the data from writes that bypass the application.
- **The audit log is append-only by convention.** Production would revoke UPDATE/DELETE on it from
  the application role.
- **Migrations come from persistent's `migrateAll`,** which is convenient for a prototype but not
  reviewable. Production would use versioned SQL migrations.
- **Duplicate-case and task recompute is per organization and reads its whole recent history.**
  That is fine for hundreds of transactions per org. For high-volume orgs it would need
  incremental candidate selection (same recipient, ±21 days).
