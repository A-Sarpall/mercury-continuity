# Design

How Continuity's interface was designed: what was observed in Mercury's product, how the previous
version compared, and the design system that came out of it. Tokens live in `web/src/index.css`;
components in `web/src/components/ui.tsx`.

## 1. What was studied, and how

On 2026-12-20, Mercury's public interactive demo (https://demo.mercury.com, the "Mercury Demo"
company, viewed as Admin) was opened in a headless Chromium at 1440×900 and 390×844. Screenshots were
taken and computed styles were read from the DOM. Pages inspected:

| Inspected | Pages |
|---|---|
| Yes | Home, Transactions (table, summary strip, filters, onboarding tooltip), a transaction's detail panel, Tasks, Payments (tabs + table), Wire Drawdowns, an account page (Ops / Payroll), the send-money flow (recipient step and its stepper), the mobile Transactions page |
| Not inspected | Charts beyond the home balance chart, dropdown menus' contents, notifications panel, empty and loading states, account settings, hover states (not captured in static screenshots) |

On 2027-01-01 the demo was opened again to measure its frame (demo banner, top bar, sidebar, filter
controls, table headers) from computed styles, and the frame below was rebuilt to match.

The reference screenshots stay out of this repository because they are Mercury's work. Facts below
come from those observations or from computed styles, not from Mercury's source code. Mercury's
fonts (Arcadia) and logo are not used.

## 2. Mercury's conventions (observed)

**Layout**
- A dark demo banner across the top (56px, `#363644`, white text) holds the demo's own controls:
  "Viewing as Admin" as a translucent pill (`rgba(180,183,200,0.12)`) and an indigo call to action.
  The product itself sits below it, untouched by demo machinery.
- White working surface. The sidebar is 220px, `#fbfcfd`, separated by a `rgba(112,115,147,0.1)`
  hairline. Nav items are 30px high, 15px text in `#535461`, radius 8; the active item is tinted
  `rgba(112,115,147,0.1)` and its text turns `#1e1e2a`.
- Top bar (48px, no border): "Search for anything" on the left; "Move money", settings,
  notifications and avatar on the right, all as borderless 32px pills.
- Filter controls are 32px boxes with radius 8, a `rgba(112,115,147,0.16)` border and a `#fbfcfd`
  fill. Table headers are 12px `#70707d`.
- Content is centred with generous side margins. Pages open with a large, light heading.

**Typography**
- Proprietary "Arcadia Text"/"Arcadia Display".
- Body 16px at weight 360; headings 28px at weight 380.
- Table headers 13px, regular weight, grey `#70707d`, sentence case, 0.1px tracking.
- Emphasis comes from size and colour, almost never from bold.

**Colour**

| Role | Value |
|---|---|
| Text | `#1e1e2a`, `#363644`, `#535461`, `#70707d`, `#9d9da8` |
| Accent | `#5266eb` |
| Money in | `#036e43` |
| Failed text | `#b0175f` |
| Secondary button fill | `rgba(112,115,147,0.1)` |
| Hairlines | `#dddde5` and `rgba(112,115,147,0.16)` |

**Tables**
- Rows about 48–50px with 16px cell padding.
- Avatars with initials on soft tints next to counterparties.
- Amounts right-aligned, cents set smaller and raised (`−$1,234.56` with `.56` reduced).
- Failed amounts struck through; status shown as a small chip beside the name.
- No card around the table.

**Buttons**
- Pills, 32px high.
- Primary is indigo; secondary is a tinted grey fill with no border.
- Filter controls are outlined pills ("Saved views", "Filters", "Date").

**Panels and cards**
- A transaction opens a floating right-hand panel: 424px wide, 24px radius, a very soft two-layer
  shadow.
- The detail is a vertical tracking line (account → delivered → recipient).
- Summary cards (balance, account details) are bordered and rounded.
- Everything else sits directly on the page.

**Tabs**: underlined, with grey count badges ("Needs approval 8").

**Status**
- Chips with a radius of about 4px, tinted ("Overdue") or outlined ("Failed").
- Badges are restrained; there is almost no coloured background on the page.

**Onboarding**
- A collapsible floating panel bottom-right ("Try out Mercury for yourself"), plus a dark top
  banner ("Explore the Mercury Demo").
- On mobile, a bottom sheet ("Learn more about Mercury").

**Send flow**: a full-page stepper (Recipient → Amount → Categorization → Details → Review), with
tinted grey fill blocks for the recipient summary.

## 3. Audit of the previous Continuity UI

Before screenshots: `docs/screenshots/before-*.png`.

| Area | Before | Mercury | Change |
|---|---|---|---|
| Canvas | Grey page, every section in a white bordered card | White page; cards only for summaries | White page. `Panel` is unboxed by default; `card` is opt-in for side information |
| Type | Inter, 14px base, semibold headings, uppercase tracked table headers | Light weights, 15–16px body, sentence-case grey headers | Geist (SIL OFL), 15px base, weight 400; headings 28px at 400; 13px sentence-case headers |
| Amounts | Plain text, bold in tables | Cents reduced and raised; strikethrough for failed | `Money` raises the cents (the full figure is kept for screen readers); canceled amounts struck through |
| Buttons | Outlined white secondaries | Tinted fill secondaries | `secondary` = tinted fill; `outline` kept for filters and destructive choices |
| Navigation | Flat list; active item a white box with a ring | Grouped sections, tinted active row, org at top | Org block at top, grouped sections ("Payment disruptions", "Systems"), tinted active row, count badges |
| Persona switch | A native `<select>` in the header | "Viewing as Admin" in the demo banner | "Viewing as Priya Raman" in the demo banner, a menu of grouped personas with an explanation |
| Demo controls | A large indigo guide banner above every page; the indigo "Simulation" button was the loudest control | Floating, collapsible panel bottom-right | Floating guide card with 8-segment progress, collapsible to a pill; Simulation is a neutral secondary button; a slide-over panel |
| Disclosure | A dark full-width bar | A dark full-width demo banner | A dark demo banner carrying the required text and every demo control (clock, Simulation, persona, Guided demo); "Not affiliated…" at the foot of the sidebar |
| Top bar | Simulated clock and demo controls | Search, Move money, avatar | Search (jumps to matching transactions, or customers for ops), Move money (opens Send payment), avatar |
| Pre-send warning | An inline red box inside the form | (Not observed) | A dedicated review step: side-by-side comparison, reasons, amount at risk, and each choice with its consequence (§5) |
| Transaction detail | A heading plus a status-history list | Large amount, tracking line | Large amount with raised cents, a tracking timeline, and a details card |
| Mobile | Table scrolled sideways; amounts off-screen | Hamburger; list rows | Navigation drawer; a two-line transaction list with amounts always visible; the guide starts collapsed |

## 4. The system

**Tokens** (`index.css`, `@theme`). Every colour, type size, radius and shadow is a token.

| Token | Values |
|---|---|
| Surfaces | `canvas` / `surface` white, `sidebar` `#f8f8fa`, `fill` `#f1f1f4`, `fill-strong` `#e7e7ec`, `line` `#ebebef`, `line-strong` `#dddde5` |
| Text | `ink` … `ink-5`, the observed greys |
| Accent | `accent` `#5266eb` (the only saturated colour used for actions) |
| Money | `money-in` `#036e43`. Money out uses the ink colour with a minus sign |
| Status | Pairs for ok, warn, bad and info. Text colours pass WCAG AA on white and on their tint |
| Frame | `sidebar` `#fbfcfd`, `tint` `#f8f8fa` (tinted blocks and hovers), `hairline` (control borders), `banner` `#363644` |
| Type scale | 12 / 13 / 14 / 15 / 16 / 18 / 22 / 28 / 34px. Weights 400 / 500 / 560 |
| Radii | Chips 6, controls 8, cards 12, panels and dialogs 16, buttons full |
| Shadows | `raised` (hairline plus 3px) and `pop` (the floating-panel shadow, used for dialogs, menus, the slide-over and the guide) |
| Density | `.density-comfortable` (customer, 12px row padding) and `.density-compact` (ops, 8px) set `--row-py`, which all table cells read |
| Motion | 150–200ms `rise`, `fade` and `slide-in`, all disabled under `prefers-reduced-motion` |

**Components** (`ui.tsx`)
- `PageHeader` (with back link), `Panel` (section or card), `DefinitionList`.
- `Chip`, `StatusChip`, `ImpactChip`, `IncidentStatus`, `Certainty` (confirmed: a check; estimated:
  a dashed ring).
- `Notice` (white surface, toned icon), `Money`.
- `Button` (primary / secondary / outline / ghost / danger at 28, 32 and 40px), `Field` (label
  linked to its control by id, hint linked by `aria-describedby`), `Tip`
  (tooltip), `Avatar` (stable tint per name), `Tabs`.
- `Dialog` (with a sticky footer on small screens), `Menu` / `MenuItem` (dropdown), `SlideOver`.
- `StatRow` / `Stat` (an unboxed figure strip), `Empty`, `ErrorNote`, `Loading`.

**Icons**: one inline set on a 24px grid with a 1.5 stroke and round caps (`icons.tsx`). There is
no icon font and no emoji.

**Tables**
- Columns run date, counterparty, amount (right-aligned, tabular figures), status, then context.
- Method and account columns appear only at 1280px and above.
- Below 640px the table becomes a two-line list.

## 5. The pre-send warning

This is the screen the product exists for. Before anything is sent, the dialog becomes a review:

1. **Heading.** The verdict in one line, in plain words ("You may already be paying Kestrel
   Machining Co."), then the original's state in a sentence: *still queued at Choice Financial
   Group… it may still arrive* versus *canceled… it won't complete on its own, but the recipient can
   request it again*.
2. **Side by side.** The original and the new payment, row by row: status, amount, recipient,
   method (with the partner bank), reference, created. A queued original is a warn chip with a dot.
   A canceled original is a "Canceled" chip with its amount struck through. The two cases are told
   apart at a glance, not by reading.
3. **Why they match.** Each signal with its points, and any counter-evidence in green, with the score
   and confidence stated plainly.
4. **Amount at risk.** For a queued original, "at risk if both complete", with the total the
   recipient would receive. For a canceled one, "at risk only if re-requested".
5. **Choices, each with its consequence and its own button.**
   - Queued original: *Don't send* (recommended) or *Send anyway*, which spells out the double total
     and the refund.
   - Canceled original: *Send replacement* ("if the payment is due") or *Don't send*.

   The advice is the same as the server's rule (D18). The UI decides nothing financial; it lays out
   what the server returned.

## 6. Guided demo and first visit

- **First visit.** A dialog explains, in about 30 seconds of reading: what happened (with dates),
  the customer problem, and what Continuity does. Then *Start the guided demo* (runs step 1 and opens
  the guide) or *Explore on my own*. It opens once; "About this prototype" in the sidebar reopens it.
- **Guide.** A floating card, bottom right (a bottom sheet on phones). It has an 8-segment progress
  bar, the simulated clock, the step title, one sentence on what to look at, the step's description
  behind a "What just happened" disclosure, and the next action. It collapses to a pill. The sidebar
  marks the page the guide points to with a small indigo dot.
- **Simulation panel.** A right-hand slide-over with the eight steps as a timeline, a log of what
  the system did, Run, and a two-step Reset.
- **Cold start (hosted demo).** While the free-tier server wakes, the visitor reads the same
  introduction instead of a spinner. If `VITE_WALKTHROUGH_URL` is set at build time, a recorded
  walkthrough can be watched there and from the intro dialog. If it isn't set, no video placeholder
  appears anywhere.

## 7. Remaining differences from Mercury

- **Typeface.** Geist is close to Arcadia in its proportions and light weights, but not identical.
  Figures are narrower, and the "a" and "y" differ.
- **Send flow.** Mercury's send flow is a full-page stepper; Continuity's is a dialog, because the
  prototype's point is the review step, not the form.
- **Not reproduced.** Notifications, settings, bookmarks, the balance chart and the product switcher
  (Banking / Payroll / Books). Each would be decoration without a function in this prototype. Search
  and Move money are reproduced because they do something here.
- **Search** is a plain field that filters transactions (or customers); Mercury's opens a command
  palette.
- **Colours.** Status colours for warn and info are Continuity's own; Mercury's exact values for
  those weren't observed.
- **Mercury's mark.** Mercury's mark appears next to its own transactions in its product. Continuity
  uses initials avatars for everything.
