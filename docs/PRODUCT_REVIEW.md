# Critical product review

A review of the prototype as of 2026-12-20, written to find what would weaken it in front of Mercury
engineering and product leadership. The method: walk through the app cold, as a first-time visitor
with no instructions, at 1440×900. Then walk through it again with the full scenario, and review the
code paths behind each screen. The review takes five viewpoints. The findings are ranked, and each
one records what was changed and what was deliberately left alone.

## The 30-second test

**Before this review: failed.** A visitor arrives at the Halcyon overview on Tue Dec 8, *before* the
outage. Every answer reads "None", "Nothing" or "No open risks detected". The page looks like an
ordinary, well-made banking dashboard with nothing happening. The product only comes alive after the
visitor finds and opens **Simulation** and runs at least one step. The centerpiece pre-send warning
appeared only if the visitor happened to send $48,250.00 to Kestrel with "INV-2231" in the memo.

**After: passes, with one caveat.** A guide bar now states the situation and the promise in two
sentences, with "…how to recover **without paying anyone twice**" in bold, and offers one button:
**Start the outage**. On the fifth click, the visitor is asked to re-send the stuck invoice
themselves and is stopped by the warning. The caveat is that the value of an *incident* product needs
an incident, so it takes one click, not zero, before anything happens.

## Five viewpoints

**Mercury product engineer.**
- The domain layer is the strongest part. The questions an engineer would ask have answers in tests:
  - integer cents
  - an explicit state machine
  - idempotent ingestion with per-field versions
  - pure scoring
  - one rule (`cancellationTarget`) shared by the checklist, the view and the action
- Weaknesses found:
  - Two UI paths disagreed with the server rule. The cancel button picked the first pending payment,
    and a successful cancel left the checklist step marked "no longer needed".
  - The partner-bank attribution the incident model depends on is not in Mercury's public API, so the
    model's central join is an assumption about internal data.

**Senior PM.**
- The problem framing is honest: documented risk, not claimed harm.
- The five questions are the right spine.
- Weaknesses found:
  - The value was invisible on first load, and the best moment (stopping a double payment *before*
    it happens) was hidden.
  - The guided story ended with "Double payments prevented: 0", because the default path let the
    duplicate settle and showed the refund path instead. A demo of a prevention product should show
    a prevention.
- Open question a PM would ask: would Mercury ship this as a separate surface? Probably not. The
  overview card, the pre-send check and the ops queue would more likely fold into the existing
  dashboard, payment flow and internal tools. The prototype shows the behaviour, not the navigation.

**Product designer.**
- The visual language is restrained and consistent: a grey canvas, white panels, one accent, soft
  chips, dense tables.
- Weaknesses found:
  - The status colours didn't follow one rule. Ops "recovering" used the magenta reserved for money
    out and danger.
  - Some labels were lowercase machine words ("recovering", "applied").
  - Grammar: "1 payments".
  - The persona select was truncated.
  - The recent-activity table on the overview scrolled sideways and clipped the amount column. That
    is the one column a finance user reads first.
  - The pre-send warning used the same red treatment and the same "Send anyway" button whether
    sending would double-pay a vendor or was the correct way to make payroll.

**Startup founder using Mercury.**
- "Which of my payments are affected, how much, and what do I do" is what people on the public forums
  were asking ([RESEARCH.md §3](RESEARCH.md)), and the overview answers it in one screen.
- Weakness found: for the payroll case, the warning told the founder to "consider waiting". With
  payroll due the next morning, that is the wrong advice, and a founder who followed it would be
  harmed by the product. This was the most important correctness problem the review found.

**Technical hiring manager.**
- The breadth is credible: Haskell domain, Postgres model, event processing, a tested sandbox adapter
  with mocked HTTP, and end-to-end tests. The decisions log is an asset.
- Weaknesses found:
  - Before this pass, nothing tested the path a recruiter would actually click.
  - The duplicate thresholds (55/75) are hand-set, with no labelled data behind them. That is fine for
    a prototype, but it has to be said rather than implied.

## The five biggest weaknesses, and what was done

| # | Weakness | Severity | Action |
|---|---|---|---|
| 1 | **Value invisible in the first 30 seconds**, and the centerpiece warning was undiscoverable | High | **Fixed.** Guide bar (D17): one sentence of context per step, one primary action, a prompt to make the risky payment yourself. Dismissible; the Simulation panel still has every step. A new e2e test runs the whole guided path |
| 2 | **Wrong advice in the warning for payroll**: "consider waiting" when the original was already cancelled | High (product correctness) | **Fixed.** Advice and buttons depend on whether the original can still move money (D18). The signal text no longer claims a cancelled original "still completes". Tested |
| 3 | **The story ended in a refund, not a prevention**, and the operator's cancellation wasn't credited | Medium | **Fixed.** The guide prompts the two human actions that prevent the double payment (customer confirms; Mercury stops the original). The cancel action now completes the checklist step for the operator, and the cancel button targets exactly what the server allows (D19). Tested. The refund path still happens if the visitor skips those actions |
| 4 | **Polish that reads as "not quite a bank"**: inconsistent status colours, lowercase labels, "1 payments", clipped amounts, truncated persona names; a permission race that fired 403s when switching personas | Medium | **Fixed.** One colour rule (magenta only for money out and danger), title-cased labels, pluralization, the method folded into the counterparty cell on compact tables, a wider persona select. Pages render only once the URL matches the selected persona's interface, so no forbidden requests are made. A persona switch with a destination waits for the persona to resolve |
| 5 | **Assumptions an expert will probe**: partner-bank attribution isn't in the public API; duplicate thresholds aren't calibrated on data; one shared simulation world | Medium | **Disclosed, not "fixed".** Attribution is documented in RESEARCH §5 and SANDBOX.md, and sandbox imports are deliberately left unattributed. Thresholds are labelled hypotheses in DECISIONS and METRICS, and INTERVIEW_PREP covers how they'd be calibrated. Shared-world isolation is a deployment concern, addressed in DEPLOYMENT.md |

## Considered and rejected

To avoid growing the project for its own sake, these were considered and rejected:

- **An onboarding modal or product tour library.** The guide bar does the job inside the page, with
  no overlay to dismiss.
- **Notifications (email/SMS) for incident updates.** A delivery channel for state that already
  exists; it adds nothing to the argument.
- **Charts on the customer overview.** Five answers and a table read faster than a chart.
- **More scenario branches** (e.g. a failed ops cancellation race). The tests already cover the
  refusal rules; more branches would lengthen the demo without changing the point.
- **Mobile-first redesign.** The layout is responsive and usable at phone widths, but the audience
  will open it on a laptop.

## Still true after this pass

- The guide's step 4 copy assumes the Halcyon persona's story. Other personas see the same steps
  with less specific framing.
- "Which payments need me to act? Nothing. Delayed payments will complete on their own." still reads
  slightly oddly after the incident is resolved.
- The ops customer page is long. A real ops tool would split the audit trail onto its own tab.
