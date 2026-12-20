import { useEffect, useState } from 'react'
import { useNavigate } from 'react-router'
import { usePayeesQuery, usePrecheckMutation, useSendPaymentMutation, type PaymentBody } from '../app/api'
import { usePersona } from '../app/store'
import { date, money, parseCents } from '../lib/format'
import type { DuplicateWarning } from '../lib/types'
import { IconAlert, IconX } from './icons'
import { Button, Chip, ErrorNote, Field } from './ui'
import { inputClass } from '../lib/styles'

export default function SendPayment({ onClose }: { onClose: () => void }) {
  const persona = usePersona()
  const payees = usePayeesQuery(persona)
  const [precheck, pre] = usePrecheckMutation()
  const [send, sent] = useSendPaymentMutation()
  const navigate = useNavigate()
  const [form, setForm] = useState({ accountId: '', counterpartyId: '', amount: '', rail: 'ach', memo: '' })
  const [warnings, setWarnings] = useState<DuplicateWarning[] | null>(null)

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onClose()
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [onClose])

  // Default to the first account and payee once they load (derived, not copied into state).
  const accountId = form.accountId || payees.data?.accounts[0]?.id || ''
  const counterpartyId = form.counterpartyId || payees.data?.counterparties[0]?.id || ''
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

  return (
    <div className="fixed inset-0 z-40 flex items-start justify-center overflow-y-auto bg-ink/30 p-4 pt-[8vh]" onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
      <div role="dialog" aria-modal="true" aria-labelledby="send-title" className="w-full max-w-lg rounded-xl border border-line bg-surface shadow-xl">
        <div className="flex items-center justify-between border-b border-line px-5 py-3">
          <div>
            <h2 id="send-title" className="text-md font-semibold text-ink">Send payment</h2>
            <p className="text-xs text-ink-4">Simulated. No real money moves.</p>
          </div>
          <Button variant="ghost" size="sm" onClick={onClose} aria-label="Close"><IconX /></Button>
        </div>

        <form onSubmit={review} className="space-y-3 px-5 py-4">
          <div className="grid grid-cols-2 gap-3">
            <Field label="From">
              <select className={inputClass} value={accountId} onChange={set('accountId')}>
                {payees.data?.accounts.map((a) => <option key={a.id} value={a.id}>{a.name} ••{a.last4} · {a.partnerBank}</option>)}
              </select>
            </Field>
            <Field label="To">
              <select className={inputClass} value={counterpartyId} onChange={set('counterpartyId')}>
                {payees.data?.counterparties.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
              </select>
            </Field>
            <Field label="Amount (USD)" hint={form.amount && !cents ? 'Enter dollars and up to two decimal places.' : undefined}>
              <input className={inputClass} inputMode="decimal" placeholder="0.00" value={form.amount} onChange={set('amount')} />
            </Field>
            <Field label="Method">
              <select className={inputClass} value={form.rail} onChange={set('rail')}>
                <option value="ach">ACH</option>
                <option value="domestic_wire">Domestic wire</option>
                <option value="international_wire">International wire</option>
                <option value="check">Check</option>
              </select>
            </Field>
          </div>
          <Field label="Memo / invoice reference" hint="References like INV-2231 help detect payments for the same bill.">
            <input className={inputClass} value={form.memo} onChange={set('memo')} placeholder="e.g. INV-2231" />
          </Field>

          {warnings && warnings.length > 0 && (
            <div className="rounded-lg border border-bad/25 bg-bad-soft/60 p-3">
              <div className="flex items-center gap-2 text-sm font-semibold text-bad"><IconAlert size={16} /> This may pay the same obligation twice</div>
              {warnings.slice(0, 2).map((w) => (
                <div key={w.transactionId} className="mt-2 rounded-md bg-surface p-2.5 text-sm">
                  <div className="flex flex-wrap items-center gap-2">
                    <Chip tone={w.confidence === 'high' ? 'bad' : 'warn'}>{w.confidence === 'high' ? 'High' : 'Medium'} confidence · {w.score}</Chip>
                    <span className="text-ink-2">Existing {money(Math.abs(w.existing.amountCents))} {w.existing.rail.replace('_', ' ')} from {date(w.existing.createdAt)}, now <strong className="font-medium">{w.existing.status}</strong></span>
                  </div>
                  <ul className="mt-1.5 list-disc space-y-0.5 pl-5 text-xs text-ink-3">
                    {w.reasons.map((r, i) => <li key={i}>{r.detail}</li>)}
                    {w.counterEvidence.map((r, i) => <li key={`c${i}`} className="text-ok">{r.detail}</li>)}
                  </ul>
                </div>
              ))}
              <p className="mt-2 text-xs text-ink-3">If the original payment is delayed by an incident, it may still be processed. Consider waiting, or contact Support to stop the original first.</p>
            </div>
          )}

          {(pre.error || sent.error) && <ErrorNote error={pre.error ?? sent.error} />}

          <div className="flex justify-end gap-2 pt-1">
            <Button type="button" onClick={onClose}>Cancel</Button>
            {warnings && warnings.length > 0 ? (
              <Button type="button" variant="danger" disabled={sent.isLoading} onClick={() => submit(true)}>Send anyway</Button>
            ) : (
              <Button type="submit" variant="primary" disabled={!body || pre.isLoading || sent.isLoading}>{pre.isLoading ? 'Checking…' : body ? `Review and send ${money(body.amountCents)}` : 'Review and send'}</Button>
            )}
          </div>
        </form>
      </div>
    </div>
  )
}
