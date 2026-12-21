# Research

Research conducted 2026-12-19 (weekday labels corrected 2026-12-20). Every claim is tagged:

- **[Verified]**: read directly from a primary source (Mercury's site, docs, status page, job posting), URL given.
- **[Secondary]**: third-party reporting or search-engine summaries of pages that could not be read directly.
- **[Anecdotal]**: an individual customer's public statement.
- **[Hypothesis]**: our inference; to be validated.
- **[Unverified assumption]**: something the design depends on that no source supports either way.

Evidence comes in three different strengths, and the documents keep them apart:

| Kind | Example | Strength |
|---|---|---|
| Officially documented operational problems | Mercury's status page: cancelled drawdowns, "don't send a duplicate" | Strong: Mercury's own words |
| Individual customer-reported experiences | Reddit posts (§3) | Real but anecdotal; a handful of people, self-selected |
| Product hypotheses and assumptions | "Customers re-sent wires by ACH and some paid twice" | Not evidenced; must be tested |

Pages that could not be read are listed in [Gaps](#gaps-and-open-questions). Nothing in this
document comes from customer interviews; none were conducted.

---

## 1. Mercury: business and customers

- [Verified] Mercury describes itself as "a fintech company, not an FDIC-insured bank." Deposits are
  held at partner banks **Choice Financial Group** and **Column N.A.**; the IO card is issued by
  Patriot Bank, N.A. Up to $5M FDIC coverage via sweep networks. (https://mercury.com/)
- [Verified] Homepage claims (as of 2026-12-19): "450K+" entrepreneurs, "$20B+ monthly transaction
  volume", "1 in 3 startups" (Crunchbase angel–Series A, US). Press callouts link to "$1B in annualized
  revenue and 4+ years profitable" and a $5.2B valuation. (https://mercury.com/)
- [Verified] Pricing: Mercury $0/mo, Plus $29.90/mo, Pro $299/mo (relationship manager). ACH,
  domestic wire, RTP and check payments are $0. (https://mercury.com/pricing)
- [Verified] Product surface includes checking/savings, Treasury, IO credit card, Bill Pay, Invoicing,
  Payroll, Accounting/Books, API, MCP. Target segments include tech, ecommerce, agencies, VC funds,
  SaaS, life science, real estate. (https://mercury.com/)
- [Secondary] Revenue is predominantly deposit-interest sharing with partner banks, followed by card
  interchange; subscriptions, FX, lending, treasury are smaller. (Sacra estimates, not Mercury
  disclosures: https://sacra.com/c/mercury)
- [Secondary] Mercury left Evolve Bank & Trust in March 2025, requiring affected customers to adopt
  new account/routing numbers (Bloomberg, American Banker). TNW reported (2026-12-09) that Mercury had
  been migrating customers from Choice to Column into December 2026.
  (https://thenextweb.com/news/mercury-outage-delays-payments-for-choice-accounts)

**Implication [Hypothesis]:** Mercury's revenue depends on retaining *balances*. For a deposit-driven
business, trust damage from a payments incident shows up as balance outflow, not as a line-item cost,
which raises the value of incident recovery work above what support-ticket volume alone suggests.

## 2. The December 2026 Choice Financial Group disruption

Primary source: https://status.mercury.com/incidents/01M9BAQSHD563861WD2BAP8EFZ ([Verified], full text
read). The status page shows times in UTC−6; converted to ET below.

| When (ET) | Status | What Mercury said |
|---|---|---|
| Tue Dec 8, 12:24 PM | Investigating | Delays to domestic and international wires for Choice accounts. "No action is needed from you at this time." |
| Dec 8, 2:41 PM | Identified | "Do not retry transactions." Affected: incoming/outgoing domestic & international wires, Treasury transfers, checks sent via Mercury, check cancellations, internal transfers between Choice accounts. |
| Wed Dec 9, 11:35 AM | | **ACH unaffected; send urgent payments by ACH.** Some urgent wires processed manually via Support. "We are cancelling wire drawdowns scheduled for December 8 and 9 … please send them manually." "Payments already initiated will be processed once service is restored." |
| Dec 9, 1:00 PM | | Incoming wires processing. |
| Dec 9, 2:58 PM | | Some outgoing domestic wires processed manually. *Correction (3:55 PM):* earlier post wrongly said checks had resumed. |
| Dec 9, 8:00 PM | | Domestic wires processed manually "first in, first out". From here on every post: **"please don't send a duplicate, even by ACH. The original payment may still go through."** |
| Thu Dec 10, 8:57 AM | | "Please do not attempt wire drawdowns today, December 10." |
| Dec 10, 1:59 PM | | Drawdown cancellation extended to Dec 8–10. Urgent wires: contact Support with amount, recipient, transaction link, deadline. *Correction (5:30 PM):* check deposits were never affected. |
| Dec 10, 7:55 PM | | Outgoing international wires back to normal. |
| Fri Dec 11, 11:00 AM | | Domestic wire backlog mostly processed. **"Any drawdown request that reaches Choice during the disruption will be rejected, and your payroll or other provider may not receive a rejection notice."** Advice: pay provider directly (ACH if possible) and ask them not to request the drawdown, or "remove your wire drawdown authorization or lower the limit to $0.01. You'll need to re-enable it before your next payroll." |
| Dec 11, 3:01 PM | Monitoring | New payments can be initiated; internal/Treasury transfers may lag "a couple of hours". Drawdowns still unavailable; Dec 8–11 drawdowns cancelled. Next update promised Dec 14 (no weekend updates). |
| Mon Dec 14, 10:42 AM | Resolved | Drawdowns resume. Drawdowns submitted after 7 PM ET Fri Dec 11 will process; earlier ones "will remain canceled". **"If you already paid your provider another way… ensure they do not initiate or proceed with a drawdown for the same payment, to avoid paying twice."** Restore any authorization you removed or lowered. |

Derived facts:

- [Verified] Rails affected: wires (both directions, domestic and international), wire drawdowns,
  outbound checks, internal and Treasury transfers. **ACH was not affected.** Card payments were not
  mentioned.
- [Verified] Only accounts held at **Choice** were affected. Column-held accounts were not mentioned.
- [Verified] Root cause per Mercury: "an issue with one of Choice's payment vendors" (unnamed).
  [Secondary] Industry reporting linked a broader Dec 8 wire disruption to a vendor (Finzly), with
  later speculation about a different processor; neither attribution is confirmed.
- [Verified] Payments disrupted roughly 3 days (Dec 8 → Dec 11 afternoon); drawdowns roughly 6 days
  (Dec 8 → Dec 14).
- [Verified] Mercury said affected customers would be notified individually by email or separate
  notice, and directed customers to their Transactions page. The status page itself has no
  per-customer view.
- [Verified] The status page was corrected twice (checks; check deposits).

### What this means for customers [Hypothesis, grounded in the verified timeline]

The advice changed in ways that put the duplicate-payment risk on the customer:

1. **Dec 9, late morning:** "send urgent payments by ACH". A customer with a delayed wire could reasonably
   re-send it by ACH. *[Unverified assumption: we have no evidence of how many did, or whether any did.]*
2. **Dec 9, evening:** "don't send a duplicate, even by ACH. The original payment may still go
   through." Any customer who had already followed step 1 would now hold two live payments to the same
   recipient. Mercury's own warning shows it considered this risk real **[Verified]**.
   Mercury's guidance was that originals "will be processed once service is restored".
3. **Dec 9–11:** drawdowns cancelled, and providers "may not receive a rejection notice". A payroll
   provider may retry, or the customer may pay manually, or both.
4. **Dec 11:** customers told to lower drawdown limits to $0.01: a *modified authorization* that must
   be restored "before your next payroll". **[Hypothesis]** Forgetting it would cause the *next* drawdown to fail.
5. **Dec 14:** drawdowns submitted after a specific cutoff (7 PM ET Dec 11) process; earlier ones stay
   cancelled. A customer has to work out which side of that cutoff each of their drawdowns fell on.

Each of these is a per-customer, per-transaction question that a single global status page cannot
answer. This is the gap Continuity addresses.

## 3. Customer evidence

### 3a. Reddit (customer-reported) [Anecdotal]

Both threads were retrieved by Ahan through external research on 2026-12-20, after this project's
automated tools were blocked from Reddit. The excerpts below are as supplied. Quotation marks mark
the original posters' words; bullet points summarize commenters. They have not been
independently re-fetched by the project's tooling.

**Source 1: "Choice bank downtime - poor handling"** (r/mercurybank, December 9, 2026)
https://www.reddit.com/r/mercurybank/comments/1ygplhl/choice_bank_downtime_poor_handling/

- Original post: "wild that Mercury's status site[1] hasn't had an update in 16-17 hours."
- Commenters reported:
  - significant uncertainty about incoming and outgoing wire transfers
  - status updates with too little actionable information
  - difficulty getting meaningful support responses
  - a $20,000 wire with too little information about its status
  - uncertainty about alternative ways to pay

*Cross-check against the primary source [Verified]:* the status page has no post between Dec 8,
2:41 PM ET and Dec 9, 11:35 AM ET (§2), a gap of about 21 hours. A post made on the morning of Dec 9
(roughly 7–8 AM ET) would see a 16–17 hour gap, so the complaint is consistent with the official
record. The post's exact time is not known.

**Source 2: "Has anyone else had a terrible experience trying to resolve a payment issue with Mercury?"**
(r/smallbusiness, December 16, 2026, 27 upvotes when indexed)
https://www.reddit.com/r/smallbusiness/comments/1ym8gxx/has_anyone_else_had_a_terrible_experience_trying/

- Original post: "I've got a wire payment stuck with Mercury at the moment and it's VERY frustrating."
- The poster described:
  - an outstanding business expense that depended on the wire
  - difficulty planning around the uncertainty
  - frustration with the resolution process
  - no clarity about how to escalate
- **It cannot be established that this was caused by the Choice disruption.** The post is dated two
  days after Mercury declared the incident resolved (Dec 14), and it names neither Choice nor the
  outage. It is cited only as an example of the *kind* of experience a stuck wire produces, not as
  evidence about this incident.

**What these sources do and do not show**

| They support | They do not support |
|---|---|
| At least some customers could not tell what was happening to specific wires | That any customer paid a recipient twice |
| Customers found the global status page insufficient for decisions about their own payments | How many customers were affected, or how badly |
| Customers wanted to know whether to use another payment method | That customers actually re-sent payments by ACH |
| Escalation paths were unclear to at least one customer | That support response times were objectively slow |

### 3b. Other public sources

- [Verified] Hacker News: "Mercury.com money movement outage (day 3)", Dec 10, 4 points, 0 comments.
  This shows the incident was discussed publicly, but it contains no customer testimony.
- [Anecdotal] Trustpilot (https://www.trustpilot.com/review/mercury.com), about 20 most recent reviews,
  mostly from Dec 2026. Overall 3.9/5 from 2,975 reviews. Themes:
  - slow or generic support (~8)
  - account closures with funds or statements delayed (~4)
  - unexplained freezes (1)
  - declined applications (2)

  **No recent review mentioned the outage**, and several 5-star reviews were posted during and after it.
- [Gap] G2 and X/Twitter were not reviewed.

### 3c. Honest read

- **Officially documented:** Mercury itself warned customers about paying twice ("please don't send
  a duplicate, even by ACH"), cancelled payroll drawdowns, said providers "may not receive a
  rejection notice", and asked customers to change and later restore their authorizations. The
  *risk* of duplicate payments during recovery is therefore documented by Mercury.
- **Customer-reported:** a small number of customers said publicly that they could not tell what was
  happening to their wires, and that the updates were not actionable.
- **Not evidenced:** that any customer actually paid twice, missed a payroll, or re-sent a payment.
  Continuity does **not** claim any of these happened.
- **Product position:** Continuity addresses the *documented risk* of duplicate payments and the
  *reported* lack of per-payment clarity. It claims to reduce that risk and confusion, not to fix a
  measured harm.

## 4. Mercury's payment infrastructure and existing features

- [Verified] Transaction statuses: `pending`, `sent`, `cancelled`, `failed`, `reversed`, `blocked`.
  "Successful payments move from `pending` to `sent`." (https://docs.mercury.com/docs/send-money)
- [Verified] Transaction `kind` includes `externalTransfer`, `outgoingPayment`, `incomingDomesticWire`,
  `incomingInternationalWire`, `exogenousWireDrawdown`, `internalTransfer`, `treasuryTransfer`,
  `checkDeposit`, `wireFee`, among others. (https://docs.mercury.com/reference/listtransactions)
- [Verified] Wire drawdowns are funds "initiated by your recipient to withdraw funds from your
  account", "most commonly used for payroll". [Secondary: support article 403'd; via search summary]
- [Verified] **Existing duplicate protection #1, Bill Pay:** "Never pay the same bill twice. Mercury
  automatically detects duplicate bills." (https://mercury.com/bill-pay) This targets duplicate
  *invoices* entering Bill Pay, not duplicate *payments* across rails.
- [Verified] **Existing duplicate protection #2, API:** `createTransaction` rejects a second payment
  with the same recipient, account, amount and payment method within 24 hours (`400`), even with a
  different idempotency key, unless `duplicateCheckOverride: true`.
  (https://docs.mercury.com/reference/createtransaction)
- [Hypothesis] Neither protection covers the incident pattern: (a) the replacement uses a *different
  rail* (wire → ACH), (b) it may be >24h later (the original wire was Dec 8, the ACH replacement Dec 9–10),
  (c) a third party initiates one side (drawdown), and (d) the original is still `pending` at a partner
  bank and will complete days later.
- [Verified] The demo app's code references pages for Wire Drawdowns and ACH Authorizations, and a Bill
  Pay state field `invoicesGroupedWithDuplicates`. (demo.mercury.com JS bundle)
- [Secondary] No per-customer incident impact view, affected-transaction list, or recovery checklist
  was found in Mercury's product, help center (partially unreadable), or status page. Absence of
  evidence only.

## 5. API capabilities and limits (relevant to the build)

All [Verified] from https://docs.mercury.com (fetched as Markdown + embedded OpenAPI):

- Base URLs: production `https://api.mercury.com/api/v1`; sandbox `https://api-sandbox.mercury.com/api/v1`.
  Sandbox tokens are created in the sandbox dashboard; production tokens do not work there.
- Auth: `Authorization: Bearer secret-token:...` (or HTTP Basic with token as username). Read-only
  tokens need no IP allowlist; read-write tokens do.
- `amount` is a JSON number in **dollars**, `multipleOf: 0.01`; positive = credit, negative = debit.
  → Continuity converts once at the boundary to integer cents, exactly (`Continuity.Money.dollarsToCents`, which rejects sub-cent values).
- **There is no partner-bank field** in the Account or Transaction schema. → Partner-bank attribution
  in Continuity is an *internal* mapping, which Mercury would have and an external app would not.
- `GET /transactions`: cursor pagination (`start_after`, `end_before`), filters on `status[]`,
  `start`/`end` (createdAt), `search`, `accountId[]`; `limit` ≤ 1000.
- Transactions carry `relatedTransactions[]` with `relationKind` (e.g. `ReturnToOriginalTransaction`).
- **Webhooks:** "Webhooks are currently not available in the sandbox environment." (exact wording,
  https://docs.mercury.com/reference/webhooks, updated 2026-12-08). **Confirmed.**
- Event types: `transaction.created`, `transaction.updated`, `checkingAccount.balance.updated`,
  `savingsAccount.balance.updated`, `treasuryAccount.balance.updated`, `investmentAccount.balance.updated`,
  `creditAccount.balance.updated`, `approvalRequest.created`, `approvalRequest.updated`.
- Event envelope (JSON Merge Patch, RFC 7396):
  `id, resourceType, resourceId, operationType (create|update|delete), resourceVersion (starts at 1),
  occurredAt, changedPaths[], mergePatch{}, previousValues{} | null`.
- Signature: header `Mercury-Signature: t=<unix>,v1=<hex HMAC-SHA256>` over `"<t>.<raw body>"` with the
  endpoint secret. Recommend rejecting timestamps older than 5 minutes.
- Delivery: **at-least-once**; dedupe on event `id`. Retries up to 10 times over ~1 day on non-2xx (4xx
  other than 429 not retried). **No ordering guarantee documented**; `resourceVersion` is the tool.
- Events API (`getEvents`) retains 90 days, which allows reconciliation polling where webhooks are absent.
- Doc inconsistency: Send Money guide (2026-10-28) says approval requests have "no event today"; the
  webhooks page (2026-12-08) lists `approvalRequest.*` events.

## 6. Design language (demo.mercury.com)

[Verified] from the demo's production CSS (the app is client-rendered; layout itself could not be
rendered by our tools):

- Type: proprietary "Arcadia Text"/"Arcadia Display" (not used by Continuity; licensed font). Body 15/24,
  secondary 14/20, label 13/20. Medium weight is **480**, not 500/600.
- Color: canvas `#ededf3`, surface `#fff`, sidebar `#fbfcfd`, accent `#5266eb`; text `#1e1e2a` /
  `#363644` / `#535461` / `#70707d`; money in `#036e43`, money out `#b0175f`, pending grey; status chips
  are ~10%-alpha tints with same-hue text.
- Shape: radius 4/8/12px; **pill-shaped buttons** at 24/32/40px heights; 8px spacing scale; 150–200ms motion.

Continuity uses a related but distinct palette and an open-source typeface (Geist), and identifies
itself as an independent prototype throughout, so it cannot be mistaken for a Mercury product.
Layout observations from rendering the demo in a browser (added 2026-12-20) are in
[DESIGN.md](DESIGN.md).

## 7. Target role

[Verified] *Software Engineer – Product* (https://job-boards.greenhouse.io/mercury/jobs/6101145004):
product groups Banking, Everyday Experiences, Expansion, Risk; SF/NYC/Portland/remote; 1–4 years
backend or full-stack; Haskell, React, TypeScript, **Redux**; "strong product ownership",
"startup within a startup", "actively incorporates AI tools"; $122,400–$158,400 + equity.
[Secondary] Mercury's backend is Haskell (~1.2M+ lines) with Postgres, Nix, AWS; frontend React/TypeScript.

Relevant team: **Banking** (money movement) and **Risk**.

## 8. Additional opportunities (evidence-backed)

1. **Authorization hygiene** [Verified need]: Mercury asked customers to lower drawdown limits to
   $0.01 and restore them before the next payroll. Nothing reminds them. A dated reminder tied to the
   next payroll run is cheap and prevents a second-order failure.
2. **Cutoff-aware drawdown classification** [Verified need]: "submitted after 7 PM ET Dec 11 will
   process; earlier will remain canceled" is a per-transaction rule that can be computed, not read.
3. **Check-in-flight visibility** [Verified need]: checks requested from Dec 8 were not printed until
   Dec 11. A customer who re-paid a vendor by ACH has a check in the mail that will also be cashed.
4. **Support-ticket pre-fill** [Verified need]: urgent wires required contacting Support with amount,
   recipient, transaction link and deadline. All four are already known to the system.
5. **Partner-bank migration status** [Secondary]: customers being moved Choice → Column would benefit
   from seeing which accounts sit at which bank. Mercury's help center says the account details page
   shows this; an incident view should reuse it.

## Gaps and open questions

| Gap | Effect | How to close |
|---|---|---|
| Reddit threads retrieved manually (2026-12-20), not by project tooling | Customer voice exists but is anecdotal; exact post times unknown | Closed enough for the PRD; interviews would go further |
| support.mercury.com returned 403 | Drawdown setup, missing-payment tracking, partner-bank articles known only via search summaries | Manual read |
| demo.mercury.com layout not rendered | Navigation order and page structure inferred from code | Manual walkthrough with screenshots |
| ACH same-day cutoff conflicting (9am vs 12pm PT) | Minor; affects estimated delivery copy | Manual read |
| Events API in sandbox unverified | Affects whether sandbox polling can replace webhooks | Test with a sandbox token |
| No data on how many customers paid twice, or whether any did | Cannot size harm or claim it happened | Not available publicly; do not estimate or imply |
| No interviews with affected customers | Priorities are inferred from Mercury's guidance, not from users | Interview 5–8 finance owners who held Choice accounts in Dec 2026 |
