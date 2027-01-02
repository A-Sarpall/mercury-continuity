# Demo scripts

There are two scripts, both built around one moment: **the pre-send duplicate warning**, which
stops a business from paying a vendor twice while the original payment is still queued at a
failed partner bank.

- [A. 90 seconds, for a recruiter or founder](#a-90-second-demo)
- [B. 5–7 minutes, technical](#b-57-minute-technical-demo)

**Setup (either script).**
- Run `scripts/db.sh start`, then `cabal run continuity-api` in `api/` and `npm run dev` in `web/`.
- Open http://localhost:5173 as **Priya Raman · Halcyon Robotics (admin)**.
- If it isn't a fresh start, use **Simulation → Reset**.
- Make sure the guide card is showing (bottom right); if it was hidden, click **Guided demo** in the dark banner at the top. On a first visit, the intro dialog's **Start the guided demo** runs step 1.
- Everything is synthetic. The dark banner at the top says so on every page; say it once out loud.

Numbers below are what the seeded scenario produces. Don't round them differently on screen and in
speech.

---

## A. 90-second demo

Every click is in the blue **Guided demo** bar at the top of the page, so no navigation needs to be
remembered.

**0:00–0:15. The disruption and the problem.**
- *Screen:* the overview on Tue Dec 8, before anything happens.
- *Say:* "This December, a vendor problem at Choice Financial Group, one of Mercury's partner banks,
  stopped wires, payroll drawdowns and checks for about a week. Mercury told customers to send urgent
  payments by ACH. That same evening it told them *not* to send duplicates, because the original might
  still go through. Every business had to work out for itself what that meant for its own payments.
  Continuity works it out for them."
- *Click:* **Start the outage**.

**0:15–0:35. A business with a payroll problem.**
- *Click:* **Next** three times, which brings you to *Cancelled payroll drawdown*.
- *Say:* "Halcyon Robotics has 38 employees. Their payroll provider's $212,480.17 pull was cancelled
  by the outage, and payroll is tomorrow." Point at the five questions: "Which payments are affected,
  how much, what do I do, could I pay someone twice, and how do I get fully recovered. One screen."
- *Click:* **Next**. Priya pays payroll by ACH instead, which is the right move.

**0:35–0:55. The replacement payment and the warning.** This is the centerpiece; don't rush it.
- *Say:* "Their $48,250 wire to a supplier is stuck too. The natural reaction is to just send it again."
- *Click:* **Try re-sending the Kestrel invoice** → **Review and send**.
- *Say:* "Before any money moves: *This may pay the same obligation twice.* High confidence, and here
  is exactly why: same recipient, same amount, same invoice number, and the original wire is still
  queued. When the bank recovers, it will go out too. So the answer is: don't send."
- *Click:* **Don't send**.
- *Optional, if time allows:* "The payroll payment got a different answer. Its original was
  cancelled, so paying again was correct. The only risk there is the provider re-trying, and
  Continuity tracks that instead."

**0:55–1:15. The checklist and Mercury's side.**
- *Click:* **Next**. In the story, someone at Halcyon re-sends it anyway.
- *Click:* **Review the flagged duplicates** → **Yes, this is a duplicate**.
- *Click:* **Next** → **Act as Mercury operations**.
- *Say:* "Now we're Mercury's ops team. The customer confirmed it, so ops can stop the *original*
  wire before the backlog runs. The software never allows the replacement to be stopped."
- *Click:* **Cancel queued payment** → **Confirm**.

**1:15–1:30. Recovery, and what's underneath.**
- *Click:* **Next** twice → **See the finished checklist**: "Fully recovered. One double payment
  prevented."
- *Say:* "It's built on Mercury's stack: Haskell, Postgres, React with Redux. Money is integer cents,
  webhook processing is idempotent and survives out-of-order delivery, and every financial rule is a
  pure, tested function: 98 backend tests and 7 end-to-end. It's an independent prototype on
  simulated data, built from Mercury's public status updates and API docs."

If you are running short on time, skip the optional payroll line. If a click lags, keep talking:
the guide card always shows the next step.

---

## B. 5–7 minute technical demo

Run the same story, but stop at each step to show how it works. Times are cumulative. Have
`api/src/Continuity/` open in an editor beside the browser.

**0:00–0:40. Problem and scope.**
- Give the same framing as the 90-second script, plus how the claims are sourced:
  - The *risk* of paying twice is documented on Mercury's status page.
  - Public customer posts show confusion, not double payments.
  - Nothing claims that anyone actually paid twice ([RESEARCH.md](RESEARCH.md)).
- Scope: the five customer questions, plus an ops view of the same state.

**0:40–1:40. The Haskell architecture.** Run *Start the outage* while talking.
- Layers ([ARCHITECTURE.md](ARCHITECTURE.md)):
  - `Domain.*` is pure: money, the state machine, impact, duplicates and recovery. No IO, no database.
  - `Services.recomputeOrg` derives state.
  - `Actions` holds every command, with role checks and audit rows.
  - `Views` holds read models; `Api` holds the Servant routes.
- Show `Money.hs`:
  - `Cents` is an `Int64` newtype.
  - `dollarsToCents` parses Mercury's decimal amounts exactly and *rejects* sub-cent values instead
    of rounding.
- Show `StateMachine.allowed`: `pending → sent | cancelled | failed | blocked`, `sent → reversed`;
  everything else is terminal. "The compiler, not convention, keeps money and status handling
  honest."

**1:40–2:30. The PostgreSQL model.**
- Source-of-truth tables: transactions, status history, webhook events, incidents, decisions.
- Derived tables: impacts, duplicate cases, recovery tasks. They are rebuilt idempotently and
  upserted by stable keys (`pair_key`, `dedupe_key`). Human decisions are inputs to the rebuild and
  are never overwritten by it.
- Each request is one transaction. Its `audit_log` row commits with the change or not at all.
  Writes take an advisory lock, so recomputation never races with itself.
- In the hosted demo, every visitor gets a private schema, selected with
  `SET LOCAL search_path` ([DEPLOYMENT.md](DEPLOYMENT.md)).

**2:30–3:30. Event processing and idempotency.** Run up to *Partial service restoration*, then open
**Ops → Event inbox** as Jordan.
- Mercury's webhooks are at-least-once, with no ordering guarantee. Each event carries
  `resourceVersion` and a JSON Merge Patch.
- On screen: Marrow & Pine's v3 arrives, then the late v2 (it still fills in a field v3 never
  touched), then v3 again, marked `duplicate delivery` and not re-applied.
- Show `Events.hs`:
  - the inbox keyed by event id
  - per-field versions
  - an update that arrives before its create is deferred
  - a version gap with an illegal-looking transition is deferred
  - an illegal transition with no gap is quarantined for a human
- "A duplicate *event* is a no-op. A duplicate *payment* is two real payments, flagged for a human.
  They're different problems, solved in different modules."

**3:30–4:30. Duplicate classification.** Show the Kestrel case on **Duplicate review**.
- Gates (all must pass):
  - both payments can still move money
  - same recipient (saved record, destination account or normalized name)
  - same or nearly the same amount (wire-fee tolerance)
  - within 21 days
- Additive, explainable points:

  | Signal | Points |
  |---|---|
  | recipient | +35 |
  | amount | +30 (near amount +15) |
  | same obligation | +30 |
  | shared invoice reference | +20 |
  | timing | +10 / +5 |
  | incident replacement pattern | +15 |
  | originator can retry | +10 |
  | different invoice references | −30 |
  | regular recurring series | −50 |

- Flag at 55, high confidence at 75. A pair whose original was *cancelled* is capped at 74: a real
  but conditional risk is never shown as high.
- Every point appears on screen as a reason. Nothing is a black box, and the rent and biweekly
  contractor payments are correctly *not* flagged.
- The pre-send warning runs the same `evaluatePair` on the draft payment.

**4:30–5:15. Financial safety rules.**
- Detection only flags. A customer admin confirms. Only an ops user can stop a payment, and only
  the original queued payment of a *confirmed, non-conditional* pair.
- That rule is one function, `Recovery.cancellationTarget`, used by the checklist, the case view
  (`cancellationTargetId`) and the cancel action.
- **The payroll bug** (DECISIONS D9): an early version would have routed the *payroll replacement* to
  ops for cancellation. Found and fixed, with tests that make it impossible again.
- The warning's advice was also wrong for payroll ("consider waiting"). It now depends on whether
  the original can still move money (D18).

**5:15–6:00. Testing.**
- 98 hspec examples:
  - pure domain properties: order-independence, every point explained, recurring series ignored
  - Postgres scenario tests for all eight steps
  - idempotent recompute
  - authorization (404 across tenants, 403 by role, 409 for unsafe cancels)
  - the sandbox client against a mock HTTP server
  - public-demo world isolation
- 7 Playwright tests, including the full guided path to a prevented double payment.

**6:00–6:30. API integration.**
- `continuity-sandbox check|import` reads `GET /accounts` and `GET /transactions` from Mercury's
  sandbox:
  - cursor pagination
  - bounded retries
  - schema validation
  - production URL refused
  - GET-only, asserted in tests
- What the public API *can't* say: which partner bank holds an account. "That's why this is an
  internal Mercury feature. Imported data is deliberately never attributed to an incident."
- Not yet run against the live sandbox, which needs a token.

**6:30–7:00. Tradeoffs and what changes with real access.**
- The thresholds are hand-set; they need labelled outcomes to calibrate.
- The simulated clock is deliberate.
- Persona headers stand in for real sessions.
- The simulator stands in for real webhooks.
- With internal access: partner-bank attribution, processor status, real incident scope, and
  calibration against confirmed duplicates ([ROADMAP.md](ROADMAP.md)).

**Close.** "Happy to go deeper on any layer. The decisions log records why each choice was made."
