# Metrics

**No metrics have been measured.** Continuity is a prototype with synthetic data. This document
defines what success would mean if Mercury built it, how each metric would be computed from data
Mercury already has, and what would count as a bad result. Hypotheses H1–H4 are from [PRD.md §7](PRD.md).

## North star

**Share of incident-affected customers who end the incident with no unresolved financial harm.**
That means no unrefunded double payment, no missed payroll attributable to the incident, and every
recovery step done within 7 days of resolution.

This favors outcomes over activity. It would be measured per incident and compared across incidents
(before and after launch), not against a target picked in advance.

## Primary metrics

| Metric | Definition | Data source | Hypothesis |
|---|---|---|---|
| Double-payment rate | Affected customers with ≥1 confirmed duplicate that *settled* / affected customers | Duplicate cases + transaction status | H1 ↓ |
| Prevention rate | Confirmed duplicates stopped before settlement / all confirmed duplicates | `cancel_duplicate` tasks + status history | H1 ↑ |
| Pre-send save rate | Warnings after which the draft was abandoned or changed / warnings shown | Precheck + send logs | H1 ↑ |
| Incident contacts per affected customer | Support conversations tagged to the incident / affected customers | Support tooling | H2 ↓ |
| Authorization restore rate | Lowered drawdown limits restored before the next payroll run / lowered limits | `drawdown_authorizations` + obligations | H3 ↑ |
| Time to handle deadline-bound payments | Declared → last `expedite` task done for payments due within 2 days | Recovery tasks | H4 ↓ |

## Guardrails (should not get worse)

| Guardrail | Why |
|---|---|
| Duplicate flag precision (confirmed / (confirmed + dismissed)) | Too many false flags and customers stop reading them. Watch per signal, because each dismissal note says why |
| Warnings per 1,000 payments outside incidents | The pre-send check must stay quiet in normal operation |
| Payments wrongly stopped | Must be zero. Any occurrence is a severity-1 bug |
| Customers shown an "estimated" impact that never materialized | Measures over-broad incident scoping |
| p95 API latency during an incident | The feature must not degrade when it's most needed |

## Diagnostic

- Time from incident declared to a customer's first view of their impact.
- Recovery checklist completion curve (percent of affected customers fully recovered by day N).
- Dismissal reasons, clustered, to tune scoring signals.
- Webhook outcomes: share of `deferred` and `quarantined` events. A rise suggests a provider-side ordering or data problem.

## What the prototype shows today

The ops dashboard computes several of these over the synthetic world: affected businesses and
value, payroll exposure, open and confirmed duplicates, double payments prevented, and recovery
completion. These numbers demonstrate the computation. They are not evidence about real customers.
