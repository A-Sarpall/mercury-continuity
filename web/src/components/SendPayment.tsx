import clsx from 'clsx'
import { useState, type ReactNode } from 'react'
import { useNavigate } from 'react-router'
import { usePayeesQuery, usePrecheckMutation, useSendPaymentMutation, useSimulationQuery, useTransactionQuery, type PaymentBody } from '../app/api'
import { usePersona } from '../app/store'
import { date, dateTime, money, parseCents } from '../lib/format'
import { inputClass, selectClass, statusLabel } from '../lib/styles'
import type { DuplicateWarning } from '../lib/types'
import { IconAlert, IconChevronLeft, IconInfo } from './icons'
import { Button, Chip, Dialog, ErrorNote, Field, Money } from './ui'

type Draft = { counterpartyName?: string; amount?: string; rail?: string; memo?: string }

const rails: Record<string, string> = { ach: 'ACH', domestic_wire: 'Domestic wire', international_wire: 'International wire', check: 'Check', wire_drawdown: 'Wire drawdown' }
/** A method name inside a sentence: 'domestic wire', but 'ACH'. */
const inline = (label: string) => (label === 'ACH' ? label : label.toLowerCase())

/**
 * Send a (simulated) payment. Before anything is sent, the server's pre-send check compares it with
 * the business's recent payments. If it may settle the same obligation as one still in flight, the
 * dialog turns into a review: the original and the new payment side by side, why they match, what
 * is at risk, and what each choice will do.
 */
export default function SendPayment({ onClose, initial }: { onClose: () => void; initial?: Draft }) {
  const persona = usePersona()
  const payees = usePayeesQuery(persona)
  const [precheck, pre] = usePrecheckMutation()
  const [send, sent] = useSendPaymentMutation()
  const navigate = useNavigate()
  const [form, setForm] = useState({ accountId: '', counterpartyId: '', amount: initial?.amount ?? '', rail: initial?.rail ?? 'ach', memo: initial?.memo ?? '' })
  const [warnings, setWarnings] = useState<DuplicateWarning[] | null>(null)

  // Default to the first account and payee once they load (derived, not copied into state).
  const accountId = form.accountId || payees.data?.accounts[0]?.id || ''
  const counterpartyId =
    form.counterpartyId ||
    payees.data?.counterparties.find((c) => c.name === initial?.counterpartyName)?.id ||
    payees.data?.counterparties[0]?.id ||
    ''
  const cents = parseCents(form.amount)
  const body: PaymentBody | null = cents && accountId && counterpartyId ? { accountId, counterpartyId, amountCents: cents, rail: form.rail, memo: form.memo } : null
  const set = (k: keyof typeof form) => (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement>) => {
    setForm({ ...form, [k]: e.target.value })
    setWarnings(null)
  }

  async function review(e: React.FormEvent) {
    e.preventDefault()
    if (!body) return
    const res = await precheck(body)
    if ('data' in res && res.data) {
      if (res.data.warnings.length === 0) return submit(false)
      setWarnings(res.data.warnings)
    }
  }

  async function submit(ack: boolean) {
    if (!body) return
    const res = await send({ ...body, acknowledgeDuplicates: ack })
    if ('data' in res && res.data) {
      onClose()
      navigate(`/transactions/${res.data.transactionId}`)
    }
  }

  const recipient = payees.data?.counterparties.find((c) => c.id === counterpartyId)?.name ?? ''
  const account = payees.data?.accounts.find((a) => a.id === accountId)

  if (warnings?.length && body)
    return (
      <DuplicateReview
        warnings={warnings}
        draft={{ recipient, cents: body.amountCents, rail: form.rail, memo: form.memo, account: account ? `${account.name} ••${account.last4}` : '' }}
        busy={sent.isLoading}
        error={sent.error}
        onBack={() => setWarnings(null)}
        onClose={onClose}
        onSend={() => submit(true)}
      />
    )

  return (
    <Dialog
      title="Send payment"
      subtitle="Simulated. No real money moves."
      onClose={onClose}
      width={560}
      footer={
        <>
          <Button type="button" variant="ghost" onClick={onClose}>Cancel</Button>
          <Button type="submit" form="send-form" variant="primary" disabled={!body || pre.isLoading || sent.isLoading}>
            {pre.isLoading ? 'Checking…' : body ? `Review and send ${money(body.amountCents)}` : 'Review and send'}
          </Button>
        </>
      }
    >
      <form id="send-form" onSubmit={review} className="space-y-4">
        <div className="grid gap-4 sm:grid-cols-2">
          <Field label="From">
            <select className={selectClass} value={accountId} onChange={set('accountId')}>
              {payees.data?.accounts.map((a) => <option key={a.id} value={a.id}>{a.name} ••{a.last4} · {a.partnerBank}</option>)}
            </select>
          </Field>
          <Field label="To">
            <select className={selectClass} value={counterpartyId} onChange={set('counterpartyId')}>
              {payees.data?.counterparties.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </select>
          </Field>
          <Field label="Amount (USD)" error={!!form.amount && !cents} hint={form.amount && !cents ? 'Enter dollars and up to two decimal places.' : undefined}>
            <div className="relative">
              <span className="pointer-events-none absolute top-1/2 left-3 -translate-y-1/2 text-ink-4">$</span>
              <input className={clsx(inputClass, 'tabular pl-6')} inputMode="decimal" placeholder="0.00" value={form.amount} onChange={set('amount')} />
            </div>
          </Field>
          <Field label="Method">
            <select className={selectClass} value={form.rail} onChange={set('rail')}>
              {['ach', 'domestic_wire', 'international_wire', 'check'].map((r) => <option key={r} value={r}>{rails[r]}</option>)}
            </select>
          </Field>
        </div>
        <Field label="Memo / invoice reference" hint="References like INV-2231 help Continuity recognize payments for the same bill.">
          <input className={inputClass} value={form.memo} onChange={set('memo')} placeholder="e.g. INV-2231" />
        </Field>
        <p className="flex items-start gap-2 text-xs text-ink-4">
          <IconInfo size={14} className="mt-0.5 shrink-0" />
          Before sending, Continuity checks this payment against your recent ones, including payments still queued at a bank.
        </p>
        {(pre.error || sent.error) && <ErrorNote error={pre.error ?? sent.error} />}
      </form>
    </Dialog>
  )
}

type DraftView = { recipient: string; cents: number; rail: string; memo: string; account: string }

function DuplicateReview({ warnings, draft, busy, error, onBack, onClose, onSend }: { warnings: DuplicateWarning[]; draft: DraftView; busy: boolean; error: unknown; onBack: () => void; onClose: () => void; onSend: () => void }) {
  const persona = usePersona()
  const sim = useSimulationQuery()
  // The strongest match is the one to explain; others are listed underneath.
  const w = [...warnings].sort((a, b) => Number(a.conditional) - Number(b.conditional) || b.score - a.score)[0]
  const others = warnings.filter((x) => x !== w)
  const conditional = warnings.every((x) => x.conditional)
  const original = useTransactionQuery({ persona, id: w.transactionId }).data?.transaction
  const ex = w.existing
  const exRail = rails[ex.rail] ?? ex.rail
  const bank = original?.partnerBank
  const amountAtRisk = Math.abs(ex.amountCents)

  const originalState: ReactNode = conditional ? (
    <>Your original {inline(exRail)} from {date(ex.createdAt)} was <strong className="font-medium text-ink">canceled</strong>{bank ? ` at ${bank}` : ''}. It won’t complete on its own, but the recipient can request it again.</>
  ) : ex.status === 'pending' ? (
    <>Your original {inline(exRail)} from {date(ex.createdAt)} is <strong className="font-medium text-ink">still queued</strong>{bank ? ` at ${bank}` : ''}. Queued payments are processed once the bank recovers, so it may still arrive.</>
  ) : (
    <>Your original {inline(exRail)} from {date(ex.createdAt)} has already been <strong className="font-medium text-ink">{statusLabel[ex.status].toLowerCase()}</strong>.</>
  )

  return (
    <Dialog
      onClose={onClose}
      width={720}
      labelledBy="dup-title"
    >
      <button onClick={onBack} className="-mt-1 mb-3 inline-flex items-center gap-0.5 text-sm text-ink-4 hover:text-ink-2"><IconChevronLeft size={14} /> Edit payment</button>
      {/* Heading */}
      <div className="flex items-start gap-3">
        <span className={clsx('mt-0.5 flex h-9 w-9 shrink-0 items-center justify-center rounded-full', conditional ? 'bg-warn-soft text-warn' : 'bg-bad-soft text-bad')}>
          <IconAlert size={18} />
        </span>
        <div className="min-w-0">
          <div className={clsx('text-sm', conditional ? 'text-warn' : 'text-bad')}>
            {conditional ? 'This replaces a canceled payment' : 'This may pay the same obligation twice'}
          </div>
          <h2 id="dup-title" className="text-xl font-normal tracking-[-0.01em] text-ink">
            {conditional ? `Check before re-sending to ${draft.recipient}` : `You may already be paying ${draft.recipient}`}
          </h2>
          <p className="mt-1 text-base text-ink-3">{originalState}</p>
        </div>
      </div>

      {/* Side by side */}
      <div className="mt-5 overflow-hidden rounded-[var(--radius-card)] border border-line">
        <div className="grid grid-cols-[76px_minmax(0,1fr)_minmax(0,1fr)] text-xs sm:grid-cols-[120px_minmax(0,1fr)_minmax(0,1fr)] sm:text-sm">
          <div className="border-b border-line bg-sidebar" />
          <div className="border-b border-l border-line bg-sidebar px-3 py-2 text-xs text-ink-4">Original payment</div>
          <div className="border-b border-l border-line bg-sidebar px-3 py-2 text-xs text-ink-4">This payment</div>
          <Row label="Status">
            {conditional ? <Chip tone="bad">Canceled</Chip> : ex.status === 'pending' ? <Chip tone="warn" dot>Queued</Chip> : <Chip>{statusLabel[ex.status]}</Chip>}
            <Chip tone="accent">Not sent yet</Chip>
          </Row>
          <Row label="Amount">
            <Money cents={amountAtRisk} className={clsx('text-md', conditional ? 'text-ink-4 line-through decoration-ink-5' : 'text-ink')} />
            <Money cents={draft.cents} className="text-md text-ink" />
          </Row>
          <Row label="Recipient">
            <span className="text-ink">{original?.counterpartyName ?? draft.recipient}</span>
            <span className="text-ink">{draft.recipient}</span>
          </Row>
          <Row label="Method">
            <span>{exRail}{bank ? <span className="block text-2xs text-ink-4">via {bank}</span> : null}</span>
            <span>{rails[draft.rail] ?? draft.rail}</span>
          </Row>
          <Row label="Reference">
            <span className="break-words">{ex.memo || '—'}</span>
            <span className="break-words">{draft.memo || '—'}</span>
          </Row>
          <Row label="Created" last>
            <span className="tabular">{dateTime(ex.createdAt)} ET</span>
            <span className="tabular">{sim.data ? `${dateTime(sim.data.now)} ET` : 'Now'}</span>
          </Row>
        </div>
      </div>

      {/* Why */}
      <div className="mt-5 grid gap-5 sm:grid-cols-[minmax(0,1fr)_190px]">
        <div>
          <div className="flex items-baseline justify-between gap-2">
            <h3 className="text-sm text-ink">Why they match</h3>
            <span className="tabular text-xs text-ink-4">Score {w.score}/100 · {w.confidence === 'high' ? 'high' : 'medium'} confidence</span>
          </div>
          <ul className="mt-2 space-y-1">
            {w.reasons.map((r, i) => (
              <li key={i} className="grid grid-cols-[32px_minmax(0,1fr)] gap-2 text-sm text-ink-2">
                <span className="tabular text-right text-xs leading-5 text-ink-4">+{r.points}</span>
                <span>{r.detail}</span>
              </li>
            ))}
            {w.counterEvidence.map((r, i) => (
              <li key={`c${i}`} className="grid grid-cols-[32px_minmax(0,1fr)] gap-2 text-sm text-ink-2">
                <span className="tabular text-right text-xs leading-5 text-ok">{r.points}</span>
                <span>{r.detail}</span>
              </li>
            ))}
          </ul>
        </div>
        <div className="self-start rounded-[var(--radius-card)] bg-sidebar p-3.5">
          <div className="text-xs text-ink-4">{conditional ? 'At risk only if re-requested' : 'At risk if both complete'}</div>
          <Money cents={amountAtRisk} className="mt-0.5 block text-xl text-ink" />
          <div className="mt-1 text-xs text-ink-4">
            {conditional ? `If the canceled ${inline(exRail)} is re-attempted after you pay` : `${draft.recipient} would receive ${money(amountAtRisk + draft.cents)} in total`}
          </div>
        </div>
      </div>

      {/* Consequences */}
      <div className="mt-5 grid gap-x-6 gap-y-5 border-t border-line pt-4 sm:grid-cols-2">
        {conditional ? (
          <>
            <Choice title="Send replacement" badge="If the payment is due" button={<Button variant="primary" disabled={busy} onClick={onSend}>Send replacement</Button>}>
              Sends {money(draft.cents)} by {inline(rails[draft.rail] ?? draft.rail)} now. Then ask the recipient not to re-attempt the canceled
              {` ${inline(exRail)}`}; Continuity adds that step to your recovery checklist and keeps the pair open for review.
            </Choice>
            <Choice title="Don’t send" button={<Button variant="secondary" onClick={onClose}>Don’t send</Button>}>
              Nothing is sent. The original stays canceled, so this obligation stays unpaid until you or the recipient act.
            </Choice>
          </>
        ) : (
          <>
            <Choice title="Don’t send" badge="Recommended" button={<Button variant="primary" onClick={onClose}>Don’t send</Button>}>
              Nothing changes. The original stays queued and should arrive when the bank recovers. If you no longer want it, confirm the pair
              in Duplicate review and Mercury can stop the original.
            </Choice>
            <Choice title="Send anyway" danger button={<Button variant="danger" disabled={busy} onClick={onSend}>Send anyway</Button>}>
              Both payments may settle. {draft.recipient} could receive {money(amountAtRisk + draft.cents)}, and you’d have to ask for a refund.
              Continuity will flag the pair for review.
            </Choice>
          </>
        )}
      </div>

      {others.length > 0 && (
        <p className="mt-3 text-xs text-ink-4">
          Also similar: {others.map((o) => `${money(Math.abs(o.existing.amountCents))} ${inline(rails[o.existing.rail] ?? o.existing.rail)} from ${date(o.existing.createdAt)} (score ${o.score})`).join('; ')}.
        </p>
      )}
      {!!error && <div className="mt-3"><ErrorNote error={error} /></div>}
    </Dialog>
  )
}

function Row({ label, children, last }: { label: string; children: [ReactNode, ReactNode]; last?: boolean }) {
  const cell = clsx('border-l border-line px-3 py-2 text-ink-2', !last && 'border-b')
  return (
    <>
      <div className={clsx('px-3 py-2 text-ink-4', !last && 'border-b border-line')}>{label}</div>
      <div className={cell}>{children[0]}</div>
      <div className={cell}>{children[1]}</div>
    </>
  )
}

function Choice({ title, children, badge, danger, button }: { title: string; children: ReactNode; badge?: string; danger?: boolean; button: ReactNode }) {
  return (
    <div className="flex flex-col">
      <div className={clsx('flex items-center gap-2 text-sm', danger ? 'text-bad' : 'text-ink')}>
        {title}
        {badge && <Chip tone="accent">{badge}</Chip>}
      </div>
      <p className="mt-1 mb-3 flex-1 text-xs leading-[18px] text-ink-3">{children}</p>
      <div>{button}</div>
    </div>
  )
}
