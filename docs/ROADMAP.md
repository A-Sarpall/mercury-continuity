# Roadmap

What exists, what does not, and what would come next. Nothing here is a commitment. It is the
order the evidence suggests.

## Built (prototype)

- Per-customer incident impact with confirmed/estimated labels
- Cross-rail duplicate-payment detection with explanations, counter-evidence and human decisions
- Pre-send duplicate warning with explicit acknowledgement
- Self-updating recovery checklist, including the drawdown-limit restore reminder
- Ops: declare / preview / update / resolve incidents; dashboard; per-customer investigation;
  Mercury-owned queue; audited cancellation of confirmed duplicates; event inbox; audit log
- Mercury-format event ingestion: signatures, redelivery, out-of-order, deferral, quarantine
- Eight-step simulation with reset; 98 backend tests, 7 end-to-end tests

## Not built, and why

| Item | Why not yet |
|---|---|
| Real authentication and sessions | The brief asked for no-login demo access. `Actor` is the seam where sessions would go |
| Live sandbox verification | The read-only importer is built and tested against documented-shape fixtures and a mock server ([SANDBOX.md](SANDBOX.md)). It has not been run against the real sandbox, which needs a token |
| Events API reconciliation polling | Needs a real event source; ingest is already idempotent, so it is a scheduler plus a cursor |
| Notifications | A delivery channel for state that is already computed |
| Audit of read access by ops | Writes are audited; reads are not |
| Deployment | Live on free tiers (Vercel, Render, Neon) with per-visitor isolation and rate limits ([DEPLOYMENT.md](DEPLOYMENT.md)). A paid always-on instance would remove the cold start |

## Next (in order)

1. **Drawdown cutoff awareness.** Store each incident's published cutoffs and tell a customer which
   of their drawdowns will process and which stay cancelled. This is a direct translation of the
   Dec 14 guidance ([RESEARCH.md §2](RESEARCH.md)).
2. **Support-ticket prefill.** One click from a delayed payment to a support request carrying amount,
   recipient, link and deadline. Mercury asked customers for exactly these four fields.
3. **Check-in-flight handling.** Pair checks with their replacements and offer a stop-payment request.
4. **Change-only notifications.** Email or in-app, only when *this customer's* impact or tasks change.
5. **Production hardening:**
   - per-organization write locks
   - versioned SQL migrations
   - indexes and CHECK constraints ([DATABASE.md](DATABASE.md))
   - DB-enforced append-only audit
   - Events API reconciliation
   - read auditing
6. **Validation with customers.** Interviews with finance owners who lived through the December
   incident, to re-rank items 1–4 and calibrate duplicate thresholds against real dismissals.
