# PRD: Continuity, payment-incident recovery

Status: prototype complete (independent, unofficial). Author: Ahan Saripalli. Last updated 2026-12-20 (customer evidence added).

Evidence tags follow [RESEARCH.md](RESEARCH.md): **[V]** Verified, **[S]** Secondary, **[A]** Anecdotal
(individual customer reports), **[H]** Hypothesis, **[U]** Unverified assumption. No customer interviews
were conducted, and nothing below is presented as if they were.

---

## 1. Problem

When a partner bank's payment processing fails, a business banking customer needs answers about
*their own* payments. A global status page can't give them.

From December 8 to 14, 2026, a vendor problem at Choice Financial Group disrupted wires, wire
drawdowns, checks and internal transfers for Mercury accounts held at Choice **[V]**. Over those
seven days, the guidance on Mercury's status page asked customers to make a series of per-transaction
judgements **[V]**:

- "Send urgent payments by ACH" (Dec 9, morning), then "please don't send a duplicate, even by ACH.
  The original payment may still go through" (Dec 9, evening, repeated in every later post).
- Wire drawdowns for Dec 8–11 were cancelled, and "your payroll or other provider may not receive a
  rejection notice".
- Lower the drawdown authorization to $0.01, and "re-enable it before your next payroll".
- Drawdowns submitted after 7 PM ET Dec 11 will process; earlier ones remain cancelled. "Ensure
  they do not initiate or proceed with a drawdown for the same payment, to avoid paying twice."

Each instruction depends on facts only the customer's own transaction list can answer:
- Was my wire one of the delayed ones?
- Did I already re-send it?
- Which side of the cutoff was my drawdown on?
- When is my next payroll?

The guidance was correct, but the work of applying it fell to the customer. The cost of getting it
wrong would be a double payment or a failed payroll **[H]**. Mercury's own "don't send a duplicate"
warning shows the risk was real **[V]**. We have no evidence that any customer actually paid twice,
and this PRD does not claim one did.

### Evidence, by strength

| Kind | What it says | Source |
|---|---|---|
| **Officially documented** [V] | Wires, drawdowns, checks and internal transfers were disrupted for Choice accounts; drawdowns Dec 8–11 cancelled with possibly no rejection notice; customers told to use ACH, then not to send duplicates "even by ACH"; told to lower then restore drawdown limits; told to make sure providers don't pull twice | Mercury status page ([RESEARCH.md §2](RESEARCH.md#2-the-december-2026-choice-financial-group-disruption)) |
| **Customer-reported** [A] | "wild that Mercury's status site hasn't had an update in 16-17 hours" (Dec 9), consistent with a ~21-hour gap in the official timeline. Commenters: uncertainty about specific wires (one cites $20,000), updates not actionable, hard to reach useful support, unsure whether to use another payment method | r/mercurybank, Dec 9 ([RESEARCH.md §3a](RESEARCH.md#3a-reddit-customer-reported-anecdotal)) |
| **Customer-reported, cause unknown** [A] | "I've got a wire payment stuck with Mercury at the moment and it's VERY frustrating." A business expense depended on it; no clear escalation path | r/smallbusiness, Dec 16, two days after resolution. **Not attributable to this incident** |
| **Product hypotheses** [H] | Per-payment impact answers questions the status page couldn't; a pre-send warning prevents duplicates the customer would otherwise create; a dated reminder prevents a missed limit restore | This PRD (§7) |
| **Unverified assumptions** [U] | Customers re-sent payments by ACH; some held two live payments; Mercury has per-transaction partner-bank and processor status internally | None; the design depends on these, and they must be checked |

The customer reports point at the same gap the official guidance implies: people needed answers
about *their* payments, and a global status page couldn't give them. That is the problem this PRD
addresses. Continuity targets the documented *risk* of duplicate payments during recovery, not a
measured incidence of them.

Existing protections don't cover this pattern **[V/H]**:
- Bill Pay detects duplicate *bills*.
- The API rejects an identical payment (same recipient, account, amount and **method**) within
  **24 hours**.

The incident replacement is a *different method* (wire → ACH), often more than 24 hours later, and
sometimes one side is initiated by a third party (drawdown).

### What we do not know

- Whether any customer, and if so how many, re-sent payments, paid twice, or missed payroll. This
  is not public, and we do not estimate it **[gap]**.
- How representative the Reddit posts are. They come from a handful of self-selected posters;
  Trustpilot reviews from the period don't mention the outage **[A]**.

So this PRD claims to reduce *risk and effort* in a situation Mercury itself described. It does not
claim to fix a measured harm.

## 2. Users

These personas are assumptions grounded in Mercury's stated segments **[V]**, not in research subjects.

| Persona | Context | Job during an incident |
|---|---|---|
| **Finance owner** (CFO, founder; role `admin`) | Startup or SMB, 10–150 employees, runs payroll by drawdown, pays vendors by wire | Make sure payroll and critical vendors get paid exactly once; decide quickly. *Reported need [A]: know the status of a specific wire and whether to pay another way* |
| **Bookkeeper** (`bookkeeper`) | Reconciles, chases refunds; can't approve payments | Know what changed, and do follow-up such as refunds |
| **Incident lead** (`ops_lead`) | Mercury banking ops; owns customer communication | Scope the blast radius, publish accurate updates, know who is still at risk |
| **Ops agent** (`ops_agent`) | Mercury support and ops | Work the queue: expedite deadline-bound payments, stop confirmed duplicates |

## 3. Goals and non-goals

**Goals**
1. Each affected customer can answer the five questions (affected payments, amount, required
   action, double-payment risk, path to recovery) within one screen of opening the app.
2. A double payment is caught *before* the second payment is sent wherever possible, and otherwise
   before the original settles.
3. Ops can see and act on per-customer risk, not only aggregate status.
4. Every financial fact shown is computed on the server, is explainable, and is labelled confirmed
   or estimated.

**Non-goals**
- Automatically cancelling or sending payments. Humans decide; the system only flags.
- Replacing the status page or support. Continuity contextualizes them.
- Root-cause analysis of the partner bank's failure.

## 4. User stories and acceptance criteria

Priority: **P0** is MVP (built), **P1** would be next (some built), **P2** is later. The status column reflects this prototype.

| # | Story | Priority | Acceptance criteria | Status |
|---|---|---|---|---|
| 1 | As a finance owner, I see which of my payments an incident affects | P0 | Each in-scope payment shows impact (canceled / delayed / at risk / completed late) with a one-sentence explanation; out-of-scope banks, rails, directions and times are excluded; a Column-only customer sees "not affected" | Built (`ImpactSpec`, scenario Orbital test) |
| 2 | …and how much money | P0 | Totals split into confirmed (observed status) and estimated (in scope, not yet late); money is integer cents end to end | Built |
| 3 | …and what I must do, by when | P0 | Checklist generated from state; each task has owner (me / Mercury), role, due date, priority; tasks close themselves when their condition is met; my completions are attributed to me | Built (`RecoverySpec`) |
| 4 | …and whether I could pay someone twice | P0 | Pairs flagged across ACH, wire, drawdown and check; every point explained; recurring rent, biweekly contractors, and same-amount different-invoice payments are **not** flagged; a pair with a canceled side is "conditional" and never high confidence | Built (`DuplicatesSpec`) |
| 5 | As a finance owner, I'm warned before sending a payment that would duplicate a queued one | P0 | Precheck runs the same scorer on the draft; sending a flagged draft needs explicit acknowledgement (409 otherwise) | Built (scenario + e2e) |
| 6 | As a finance owner, I confirm or dismiss a match | P0 | Admin only (bookkeeper sees the reason it's disabled); dismissal requires a note; confirming moves no money | Built |
| 7 | As an ops agent, I stop the original queued payment of a confirmed duplicate | P0 | Only for confirmed, non-conditional pairs; only the original (or a still-pending replacement if the original already went out); never the replacement in a conditional pair; audited | Built (`RecoverySpec`, scenario) |
| 8 | As a finance owner, I'm reminded to restore a lowered drawdown limit before the next payroll | P0 | Task due 2 days before the next payroll run for that provider; closes when restored, credited to whoever restored it | Built |
| 9 | As an incident lead, I declare an incident and preview its blast radius before publishing | P0 | Scope by partner bank, rails, direction and window; preview lists affected businesses, payments and value; lead only | Built |
| 10 | …publish updates and resolve | P0 | Updates appear in every affected customer's timeline; restored rails change customer explanations | Built |
| 11 | As ops, I see the dashboard: affected businesses, value, payroll exposure, duplicates, completion | P0 | Numbers equal the sum of per-customer views (same server code) | Built |
| 12 | As ops, I investigate one customer | P0 | Impacts, cases, tasks, status history, audit, events for one org | Built |
| 13 | As ops, I see every state change and webhook | P0 | Audit log and event inbox with outcomes (applied / duplicate delivery / deferred / stale / quarantined) | Built |
| 14 | Webhook redelivery and reordering never corrupt state | P0 | Redelivery is a no-op; out-of-order updates merge per field; update-before-create defers and replays; illegal transitions quarantine | Built (`EventsSpec`) |
| 15 | Drawdown cutoff awareness: tell me which of my drawdowns will process and which stay cancelled | P1 | Uses the published cutoff per incident | Not built |
| 16 | Check-in-flight visibility: a check I replaced by ACH may still be cashed | P1 | Flag check + replacement pairs; suggest stop-payment | Partly (checks are scored as a rail; no stop-payment flow) |
| 17 | Support-ticket prefill for urgent payments (amount, recipient, link, deadline) | P1 | One click from a delayed payment | Not built |
| 18 | Notifications (email / in-app) when my impact changes | P1 | Only on change to *my* impact or tasks | Not built |
| 19 | Mercury sandbox read-only import | P2 | `GET /accounts`, `GET /transactions` into the same model | Not built (sandbox lacks webhooks and partner-bank data) |

## 5. Prioritization rationale

- **Pre-send warning (story 5) is ranked with detection.** Catching a duplicate before the second
  payment exists costs nothing to undo. Catching it afterward needs a cancellation race or a refund.
- **Authorization restore (story 8) is P0 despite being small.** It is the one instruction whose
  failure shows up *a week later*, as a failed payroll.
- **Notifications (P1)** matter, but they are a delivery channel for state this prototype already
  computes. The same is true of support prefill.
- **Cutoff awareness (P1)** is valuable but specific to drawdowns. The general mechanism (impact
  classification from scope + status) came first.

## 6. Design principles

1. **Answer, then explain.** Every number links to the transactions behind it, and every flag lists its reasons.
2. **Label certainty.** Confirmed comes from observed status; estimated comes from scope. Never blur them.
3. **Flag, don't act.** Detection and checklists move no money. The only money-affecting action
   (stopping a queued payment) needs a customer confirmation *and* an ops action, and is restricted
   to one specific payment.
4. **One source of truth.** The customer view, the ops view and the dashboard come from the same
   server functions.

## 7. Expected impact (hypotheses, not results)

| Hypothesis | Mechanism | How it would be tested |
|---|---|---|
| H1: Fewer double payments during incidents | Pre-send warning; review of cross-rail pairs | Duplicate rate among affected customers vs a prior incident; share of warnings that led to an abandoned send |
| H2: Fewer "what happened to my payment" support contacts | Per-transaction impact and explanation | Incident-tagged ticket volume per affected customer |
| H3: Fewer next-payroll failures after authorization changes | Dated restore reminder | Share of lowered limits restored before the next payroll run |
| H4: Faster ops triage | Per-customer exposure ranking; Mercury-owned queue | Time from incident declared to all deadline-bound payments handled |

None of these has been measured. [METRICS.md](METRICS.md) defines them.

## 8. Risks

| Risk | Mitigation in this design |
|---|---|
| False positives train customers to ignore warnings | Counter-evidence scoring (recurring cadence, different invoices); thresholds; conditional pairs capped below high; every dismissal note is reviewable |
| False negatives (a real duplicate with a different memo or amount) | Near-amount and normalized-name matching; but detection is not a guarantee, and the UI says so |
| Wrong "estimated" impact alarms unaffected customers | Estimated is labelled; scope is previewed by ops before publishing |
| Cancelling the wrong payment | Single shared rule (`cancellationTarget`); conditional pairs have no target; customer confirmation + ops action + audit |
| Stale data from missed webhooks | Idempotent ingest so Events API polling can reconcile (not built) |
| Privacy: ops sees customer detail | Role-gated; every ops read path is audited in production (not built: reads are not audited here) |
| Customers depend on a feature during an incident that fails during the incident | Derived state lives in the core DB; no extra infrastructure to fail |

## 9. Open questions

1. Does Mercury have, internally, per-transaction partner-bank attribution and processor-level
   status in real time? The design assumes yes; the public API exposes neither.
2. Would Mercury want the pre-send warning on *all* payments, or only during an active incident?
   This prototype runs it always, and it rarely fires outside incidents.
3. Should confirmed duplicates create a stop request automatically, or stay a two-person action as here?
4. What did affected customers actually do? Did anyone re-send by ACH? The Reddit reports show
   uncertainty, not behavior. Interviews would change the priority order.
