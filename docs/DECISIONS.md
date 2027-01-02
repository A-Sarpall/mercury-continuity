# Decisions

Each entry records the decision, why it was made, and what was given up.

### D1. Modular monolith: one API, one Postgres, no queue
The incident volume is small, and correctness matters more than throughput. One transaction per
request gives atomic derived state and audit for free. *Alternatives:* a queue plus workers for
event processing, which would add retries, ordering and a second failure mode while solving nothing
at this scale. *Cost:* a single global write lock (D7).

### D2. Mercury's stack: Haskell (Servant, persistent/esqueleto), Postgres, React/TypeScript/Redux
The project was first scaffolded in FastAPI and Next.js. It was rewritten after Ahan asked to match
Mercury's stack, which the target job posting lists as Haskell, React, TypeScript and Redux. The
Python version was discarded rather than kept alongside. *Cost:* slower iteration. *Benefit:* the
domain is modelled with sum types (`Status`, `Rail`), so an illegal status or rail cannot be represented.

### D3. Integer cents everywhere; exact parsing at the boundary
`Cents` is an `Int64` newtype. Mercury's dollar amounts (JSON numbers, `multipleOf 0.01`) are parsed
from `Scientific` exactly, and sub-cent values are rejected rather than rounded. The UI parses
user-typed amounts the same way. *Alternative:* `Double`, rejected because, for example,
`0.29 * 100 ≠ 29` in floating point (a test asserts this case).

### D4. Model Mercury's event format; simulate delivery
Mercury's sandbox doesn't offer webhooks ([RESEARCH.md §5](RESEARCH.md)), and the public API has no
partner-bank field. The simulator therefore signs and delivers events in Mercury's documented
envelope through the same `ingest` path a real webhook would use. *Consequence:* the product is an
internal-Mercury design. An external app could not build it, and the README says so.

### D5. Per-field versions instead of "last event wins"
Ordering is not guaranteed. Whole-row last-write-wins would let a late v2 overwrite v3's status,
and dropping all older events would lose v2-only fields. Tracking a version per field
(`field_versions`) applies exactly the fields that are newer. *Cost:* one jsonb column and a little
logic.

### D6. Derived state is recomputed, not incrementally maintained
`recomputeOrg` rebuilds impacts, duplicate cases and tasks from facts on every write, upserting by
stable keys and preserving human decisions. That makes it idempotent and easy to reason about: a
fact change can never leave stale derived state. *Cost:* O(org history) per write. That is fine for
hundreds of transactions, and [DATABASE.md](DATABASE.md) notes what would change at scale.

### D7. A single advisory lock for writes
Every write takes `pg_advisory_xact_lock(7417)`, so concurrent recomputes cannot race. It is simple
and obviously correct for a demo. *Next step:* a lock per organization (`pg_advisory_xact_lock(hash(org))`)
plus `SERIALIZABLE` for cross-org ops actions.
In the public demo the lock is already per world (`hashtext(world_id)`), since worlds share nothing.

### D8. Duplicate detection is explainable additive scoring, not ML
There are no labels to train on, and both customers and ops need to see *why*. Every point carries a
sentence. Counter-evidence (recurring cadence, different invoice references) subtracts points.
*Alternative:* a classifier, which would be opaque and would need data that doesn't exist.

### D9. Only flag; stopping a payment needs two people and one rule
- A customer admin confirms the duplicate.
- An ops user stops one specific payment, chosen by `Recovery.cancellationTarget`: the original if
  it is still queued, otherwise a still-pending replacement.
- Conditional pairs (one side already canceled) have no target. Their live side is the customer's
  legitimate replacement, and stopping it would leave, for example, payroll unpaid.

This rule was added after review found that an earlier version would have routed the payroll
replacement for cancellation. Both the checklist and the permission check now call the same function.

### D10. Confirmed vs estimated is a first-class field
During the incident, Mercury's own guidance distinguished "may still go through" from "cancelled".
Impact rows carry `certainty`, and the UI never shows an estimated figure without its label.

### D11. Pre-send check runs on every payment
It costs one scoring pass and catches the cheapest-to-fix case. Outside incidents the cross-rail
signals rarely co-occur, so it rarely fires; whether it should run always is an open product
question (PRD §9).

### D12. Demo personas instead of login
The brief asked for no login. The persona header feeds the same `Actor` that real sessions would,
so RBAC and tenant isolation are fully exercised. The header is not a security boundary, and the
docs say so.

### D13. Simulated clock
All domain and simulation code reads `simulation_state.now`. The eight steps move the clock through
Dec 8–14, so due dates and "late" classification behave as they would have at the time. The only
wall-clock use is webhook signature timestamps, which must be real to pass the 5-minute tolerance.

### D14. Public design tokens, distinct identity
The palette and spacing follow Mercury's public CSS tokens. The typeface is Geist (SIL OFL), not the
proprietary Arcadia. There is no Mercury logo, and a permanent strip discloses that this is an
independent prototype with simulated data. (Superseded in part by D20; the typeface was Inter until then.)

### D15. Ops sees every customer, including unaffected ones
An earlier version hid unaffected generated organizations from the ops customer list. That made the
"Unaffected" filter meaningless and the list silently incomplete. The list now shows every customer,
and the status filter does the narrowing.

### D16. "No longer needed" is not "done"
When a step stops applying, it is marked `not_applicable`, not done. Otherwise a missed cancellation
(the queued payment went out first) would show as completed by the system. A step whose goal was
actually met (the customer paid another way) is marked done.

### D17. A guided path instead of a blank pre-incident screen
The demo opens on Tue Dec 8, before the outage, when there is honestly nothing to show. A first-time
visitor saw "None" in every answer and had to find the Simulation menu on their own. They would
almost never find the pre-send warning, which needed them to re-send a specific invoice. A dismissible
guide bar now follows the simulation. It shows one sentence of context per step and a single primary
action, and it invites the visitor to make the risky payment themselves at the moment a real founder
would. It reuses the same step mutations as the Simulation panel and holds no state beyond "hidden".
If the visitor already sent the replacement, the scripted step doesn't send a second one.

### D18. Warning advice depends on whether the original can still move money
The pre-send warning used to say "the original may still be processed, consider waiting" for every
match. That included payroll replacing a *cancelled* drawdown, where waiting means employees aren't
paid. When every match is conditional, the warning now says that sending the replacement is reasonable,
and that the follow-up is to stop the originator from re-attempting the original. The primary button is
"Send replacement". When the original is still queued, the primary button is "Don't send".

### D19. The cancel button targets what the server would accept
The ops cancel control used to pick "the first pending payment" in a confirmed pair. When both were
pending, that could be the customer's replacement, which the server refuses. The case view now carries
`cancellationTargetId`, computed by the same `Recovery.cancellationTarget` rule the action enforces.
A successful cancellation also completes the matching checklist step, credited to the operator.
Previously recompute retired it as "no longer needed", which erased who prevented the double payment.

### D20. Follow Mercury's observed layout conventions; keep the demo controls secondary
The first interface followed Mercury's CSS tokens but not its layout: grey canvas, every section in a
card, a loud guide banner above every page, and a native persona `<select>`. Studying Mercury's public
demo ([DESIGN.md](DESIGN.md)) showed a white working surface, unboxed tables, tinted secondary buttons,
raised cents, and onboarding as a collapsible floating panel. The redesign adopts those conventions
with an open-source typeface (Geist). The guided demo moves into a floating card and the simulation
controls into a slide-over, so the product, not the demo machinery, is what a visitor sees first.
A second pass measured Mercury's frame: demo controls live in a dark banner above the product
(as in Mercury's own public demo), so Continuity's disclosure, clock, Simulation and persona switch
moved there, and the product top bar carries only search, Move money and the avatar.
The pre-send warning became a dedicated review step that compares the two payments side by side,
because that comparison is the decision the customer is making. No financial logic changed.

