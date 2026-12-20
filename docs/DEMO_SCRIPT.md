# Demo script (about 7 minutes)

Setup:
- Run `scripts/db.sh start`, then `cabal run continuity-api` in `api/` and `npm run dev` in `web/`.
- Open http://localhost:5173. The persona is **Priya Raman · Halcyon Robotics (admin)**.
- If it's not a fresh start, open **Simulation → Reset**.

All data is synthetic. Say so once at the start; the banner says it on every page anyway.

---

**0. Framing (30s).**
"In December 2026, a vendor problem at one of Mercury's partner banks held up wires, payroll
drawdowns and checks for a week. Mercury's status page told customers to send urgent payments by
ACH, and later told them not to send duplicates, even by ACH, because the original might still go
through. Every customer had to work out on their own which of their payments that applied to.
Continuity answers those questions per customer."

**1. Partner bank outage** (Simulation → Run). Tue Dec 8, 12:24 PM ET.
- An incident banner appears on Overview, along with the number of Priya's payments it affects.
- **Incident summary** answers the five questions. The Kestrel wire for INV-2231 is *at risk* and
  labelled **Estimated**: it is in scope but not yet late.

**2. Delayed international wire.**
- The Kestrel wire is now *Delayed* and **Confirmed**, because it is past its expected delivery.
- Recovery shows a **Mercury-owned** step: expedite it, since the invoice is due within two days.

**3. Cancelled payroll drawdown.**
- Ledgerline's $212,480.17 drawdown for the Dec 10 payroll is *Canceled by incident*.
- Recovery: "Pay Ledgerline Payroll another way". Urgent, due before payroll.

**4. Manual replacement payment.**
- Priya pays Ledgerline by ACH. The "pay another way" step closes itself and becomes "confirm
  Ledgerline received your replacement".

**5. Duplicate payment request.** Priya re-sends the Kestrel invoice by ACH while the wire is still queued.
- **Duplicate review** shows two cases:
  - **Kestrel, high confidence (100).** Walk through the reasons: same saved recipient, identical
    amount, same bill, both cite INV-2231, wire hit by the incident and then an ACH followed.
    "Evidence against: none."
  - **Ledgerline, medium, Conditional.** The drawdown is canceled, so this only becomes a double
    payment if the provider retries it. That is the risk Mercury warned about.
- Show the **pre-send warning**: close the panel, click **Send payment**, and choose Kestrel,
  $48,250.00, memo INV-2231. "This may pay the same obligation twice." Cancel the dialog.
- Show what does **not** get flagged: on Transactions, the monthly rent ACH and the two Delta
  Precision payments of the same amount with different invoices.

**6. Interface consistency.**
- On the Kestrel case, click **Yes, this is a duplicate**.
- Switch persona to **Sam (ops agent)**. The dashboard already counts it. Open **Customers →
  Halcyon Robotics**. The confirmed case offers **Cancel queued payment**, for the *original wire
  only*. Don't click it; the scenario lets the backlog run so the refund path shows up.
- Point out that the Ledgerline case could never offer this: its live payment is the legitimate
  replacement (DECISIONS D9).

**7. Partial service restoration** (as ops is fine).
- **Event inbox**: Marrow & Pine's wire events arrive as v3, then v2 (late, still applies its own
  field), then v3 again (`duplicate delivery`, not re-applied). This is webhook redelivery, a
  different thing from a duplicate payment.
- Priya lowers the Ledgerline drawdown limit to $0.01, as Mercury advised. A reminder to restore
  it, due before the Dec 24 payroll, appears in her checklist.

**8. Complete service restoration.**
- The backlog processes, including the Kestrel wire nobody stopped. Both Kestrel payments have now
  settled, so the case moves to a **refund** step for the bookkeeper.
- The incident is resolved. On the ops **Incidents** page, show the published-update timeline;
  this is also where a lead can declare a new incident and **preview** its blast radius before
  publishing.

**9. Completed customer recovery.** Switch back to Priya.
- **Recovery** shows 100%. Each step shows who completed it, or "Continuity (condition met)" when it
  closed on its own.
- The **Audit log** (as ops) shows every change and who made it.

**Close (30s).**
- "Everything financial is computed on the server, in pure Haskell modules with tests. Nothing here
  moves money on its own."
- "The honest limitation: this only works as an internal Mercury feature, because the public API has
  no partner-bank field and the sandbox has no webhooks. And I haven't talked to affected customers.
  That's the first thing I'd do next."

---

Backup if something breaks: `cd web && npx playwright test` runs the same path headlessly in about 7 seconds.
