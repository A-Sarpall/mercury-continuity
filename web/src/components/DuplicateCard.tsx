import clsx from 'clsx'
import { useState } from 'react'
import { Link } from 'react-router'
import { useDecideDuplicateMutation, useMeQuery } from '../app/api'
import { usePersona } from '../app/store'
import { dateTime, money } from '../lib/format'
import type { DuplicateCase } from '../lib/types'
import { Button, Chip, ErrorNote, Money, StatusChip } from './ui'
import { inputClass } from '../lib/styles'

const statusTone = { open: 'bad', confirmed: 'warn', dismissed: 'muted', resolved: 'ok' } as const
const statusText = { open: 'Needs review', confirmed: 'Confirmed duplicate', dismissed: 'Not a duplicate', resolved: 'Resolved' }

/** One duplicate-payment case: every signal is shown with its weight, so the match is never a black box. */
export default function DuplicateCard({ c, focusId, readOnly }: { c: DuplicateCase; focusId?: string; readOnly?: boolean }) {
  const persona = usePersona()
  const me = useMeQuery(persona)
  const [decide, d] = useDecideDuplicateMutation()
  const [dismissing, setDismissing] = useState(false)
  const [note, setNote] = useState('')
  const canDecide = !readOnly && c.status === 'open' && me.data?.role === 'admin'

  return (
    <section className="rounded-[var(--radius-card)] border border-line bg-surface" aria-label={`Duplicate case: ${c.riskSummary}`}>
      <header className="flex items-start justify-between gap-4 px-5 pt-4 pb-3">
        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-center gap-2">
            <Chip tone={statusTone[c.status]}>{statusText[c.status]}</Chip>
            {c.status === 'open' && <Chip tone={c.confidence === 'high' ? 'bad' : 'warn'} title="Score out of 100 from the signals below">{c.confidence === 'high' ? 'High' : 'Medium'} confidence · {c.score}</Chip>}
            {c.conditional && <Chip tone="info" title="One side is canceled; it only becomes a double payment if re-attempted.">Conditional</Chip>}
          </div>
          <p className="mt-2 text-md text-ink">{c.riskSummary}</p>
        </div>
        <div className="shrink-0 text-right">
          <div className="text-xs text-ink-4">At risk</div>
          <Money cents={c.exposureCents} className="text-xl text-ink" />
        </div>
      </header>

      <div className="mx-5 grid overflow-hidden rounded-[var(--radius-control)] border border-line md:grid-cols-2">
        {c.transactions.map((t, i) => (
          <Link key={t.id} to={`/transactions/${t.id}`} className={clsx('block px-4 py-3 transition-colors hover:bg-sidebar', i === 0 && 'border-b border-line md:border-r md:border-b-0', focusId === t.id && 'bg-accent-soft/50')}>
            <div className="flex items-center justify-between gap-2">
              <span className="text-xs text-ink-4">{i === 0 ? 'Original' : 'Second payment'} · {t.railLabel}</span>
              <StatusChip status={t.status} />
            </div>
            <div className="mt-1 flex items-baseline justify-between gap-2">
              <span className="truncate text-sm text-ink-2">{t.externalMemo ?? t.counterpartyName}</span>
              <Money cents={t.amountCents} className={clsx('text-md', t.status === 'cancelled' || t.status === 'failed' ? 'text-ink-4 line-through decoration-ink-5' : 'text-ink')} />
            </div>
            <div className="mt-0.5 text-2xs text-ink-4">{dateTime(t.createdAt)} ET · {t.accountName} ••{t.accountLast4}</div>
          </Link>
        ))}
      </div>

      <div className="grid gap-5 px-5 py-4 md:grid-cols-2">
        <div>
          <div className="mb-2 text-sm text-ink">Why this was flagged <span className="tabular text-xs text-ink-4">· score {c.score}/100</span></div>
          <ul className="space-y-1">
            {c.reasons.map((r, i) => (
              <li key={i} className="flex gap-2 text-sm text-ink-2">
                <span className="tabular w-8 shrink-0 text-right text-xs leading-5 text-ink-4">+{r.points}</span>
                <span>{r.detail}</span>
              </li>
            ))}
          </ul>
        </div>
        <div>
          <div className="mb-2 text-sm text-ink">Evidence against</div>
          {c.counterEvidence.length ? (
            <ul className="space-y-1">
              {c.counterEvidence.map((r, i) => (
                <li key={i} className="flex gap-2 text-sm text-ink-2">
                  <span className="tabular w-8 shrink-0 text-right text-xs leading-5 text-ok">{r.points}</span>
                  <span>{r.detail}</span>
                </li>
              ))}
            </ul>
          ) : (
            <p className="text-sm text-ink-4">None found. Not a recurring payment, and no conflicting invoice references.</p>
          )}
        </div>
      </div>

      {c.status !== 'open' && c.decidedAt && (
        <div className="border-t border-line px-5 py-3 text-xs text-ink-3">
          {c.decidedBy ? `Decided by ${c.decidedBy}` : 'Closed automatically'} · {dateTime(c.decidedAt)} ET{c.decisionNote ? ` · “${c.decisionNote}”` : ''}
        </div>
      )}

      {canDecide && (
        <div className="border-t border-line px-5 py-3.5">
          {dismissing ? (
            <div className="flex flex-wrap items-center gap-2">
              <input autoFocus className={clsx(inputClass, 'min-w-[260px] flex-1')} placeholder="Why is this not a duplicate? (required, kept in the audit log)" value={note} onChange={(e) => setNote(e.target.value)} />
              <Button onClick={() => setDismissing(false)}>Back</Button>
              <Button variant="primary" disabled={!note.trim() || d.isLoading} onClick={() => decide({ id: c.id, decision: 'dismissed', note })}>Dismiss match</Button>
            </div>
          ) : (
            <div className="flex flex-wrap items-center gap-2">
              <Button variant="primary" disabled={d.isLoading} onClick={() => decide({ id: c.id, decision: 'confirmed' })}>Yes, this is a duplicate</Button>
              <Button onClick={() => setDismissing(true)}>Not a duplicate</Button>
              <span className="text-xs text-ink-4">{consequence(c)}</span>
            </div>
          )}
          {d.error && <div className="mt-2"><ErrorNote error={d.error} /></div>}
        </div>
      )}
      {!readOnly && c.status === 'open' && me.data && me.data.role !== 'admin' && (
        <div className="border-t border-line px-5 py-3 text-xs text-ink-4">Only an account admin can confirm or dismiss a possible duplicate.</div>
      )}
    </section>
  )
}

/** Say exactly what confirming will and will not do for this case. */
function consequence(c: DuplicateCase): string {
  if (c.conditional) {
    const dead = c.transactions.find((t) => t.status !== 'pending' && t.status !== 'sent')
    return `Confirming does not move money. Your replacement payment stays as is; the risk is the ${dead?.railLabel.toLowerCase() ?? 'original payment'} being re-attempted, so you'll get a step to prevent that.`
  }
  const pending = c.transactions.filter((t) => t.status === 'pending')
  if (pending.length > 0) {
    const original = [...pending].sort((a, b) => a.createdAt.localeCompare(b.createdAt))[0]
    return `Confirming does not move money. It asks Mercury to stop the queued ${original.railLabel.toLowerCase()} (${money(Math.abs(original.amountCents))}) before it processes.`
  }
  return 'Both payments have settled. Confirming creates a step to request a refund from the recipient.'
}
