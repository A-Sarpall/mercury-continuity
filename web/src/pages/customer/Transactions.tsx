import clsx from 'clsx'
import { useState } from 'react'
import { useSearchParams } from 'react-router'
import { useTransactionsQuery } from '../../app/api'
import { usePersona } from '../../app/store'
import { IconSearch, IconSend } from '../../components/icons'
import SendPayment from '../../components/SendPayment'
import TxnTable from '../../components/TxnTable'
import { Button, Empty, PageHeader, Panel, Query } from '../../components/ui'
import { inputClass } from '../../lib/styles'

const tabs = [
  { key: '', label: 'All' },
  { key: 'any', label: 'Affected by incidents' },
  { key: 'duplicate', label: 'Possible duplicates' },
  { key: 'cancelled', label: 'Canceled' },
  { key: 'delayed', label: 'Delayed' },
]

export default function Transactions() {
  const persona = usePersona()
  const [params, setParams] = useSearchParams()
  const [sending, setSending] = useState(false)
  const filters = {
    q: params.get('q') ?? '',
    impact: params.get('impact') ?? '',
    status: params.get('status') ?? '',
    rail: params.get('rail') ?? '',
    direction: params.get('direction') ?? '',
  }
  const q = useTransactionsQuery({ persona, ...filters })
  const update = (k: string, v: string) => {
    const next = new URLSearchParams(params)
    if (v) next.set(k, v)
    else next.delete(k)
    setParams(next, { replace: true })
  }
  const select = 'h-8 rounded-lg border border-line-strong bg-surface px-2 text-sm text-ink-2'

  return (
    <>
      <PageHeader title="Transactions" actions={<Button variant="primary" onClick={() => setSending(true)}><IconSend size={14} /> Send payment</Button>} />
      <div className="mb-3 flex flex-wrap gap-1" role="tablist" aria-label="Filter by incident impact">
        {tabs.map((t) => (
          <button key={t.key} role="tab" aria-selected={filters.impact === t.key} onClick={() => update('impact', t.key)}
            className={clsx('h-7 rounded-full px-3 text-xs font-medium', filters.impact === t.key ? 'bg-ink text-white' : 'text-ink-3 hover:bg-muted-soft')}>
            {t.label}
          </button>
        ))}
      </div>
      <Panel flush>
        <div className="flex flex-wrap items-center gap-2 border-b border-line p-3">
          <div className="relative min-w-[220px] flex-1">
            <IconSearch size={15} className="pointer-events-none absolute top-1/2 left-2.5 -translate-y-1/2 text-ink-4" />
            <input aria-label="Search transactions" className={clsx(inputClass, 'pl-8')} placeholder="Search recipient, memo, invoice or amount" value={filters.q} onChange={(e) => update('q', e.target.value)} />
          </div>
          <select aria-label="Status" className={select} value={filters.status} onChange={(e) => update('status', e.target.value)}>
            <option value="">Any status</option>
            {['pending', 'sent', 'cancelled', 'failed', 'reversed', 'blocked'].map((s) => <option key={s} value={s}>{s[0].toUpperCase() + s.slice(1)}</option>)}
          </select>
          <select aria-label="Payment method" className={select} value={filters.rail} onChange={(e) => update('rail', e.target.value)}>
            <option value="">Any method</option>
            <option value="ach">ACH</option>
            <option value="domestic_wire">Domestic wire</option>
            <option value="international_wire">International wire</option>
            <option value="wire_drawdown">Wire drawdown</option>
            <option value="check">Check</option>
          </select>
          <select aria-label="Direction" className={select} value={filters.direction} onChange={(e) => update('direction', e.target.value)}>
            <option value="">In and out</option>
            <option value="outgoing">Money out</option>
            <option value="incoming">Money in</option>
          </select>
        </div>
        <Query q={q} rows={8}>
          {(d) => d.transactions.length ? (
            <>
              <TxnTable rows={d.transactions} />
              <div className="border-t border-line px-4 py-2 text-xs text-ink-4">{d.total} transactions</div>
            </>
          ) : (
            <Empty title="No matching transactions">Try clearing a filter.</Empty>
          )}
        </Query>
      </Panel>
      {sending && <SendPayment onClose={() => setSending(false)} />}
    </>
  )
}
