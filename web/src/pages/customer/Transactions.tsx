import { useState } from 'react'
import { useSearchParams } from 'react-router'
import { useTransactionsQuery } from '../../app/api'
import { usePersona } from '../../app/store'
import { IconSearch, IconSend } from '../../components/icons'
import SendPayment from '../../components/SendPayment'
import TxnTable from '../../components/TxnTable'
import { Button, Empty, PageHeader, Query, Tabs } from '../../components/ui'
import { pillSelect, searchInput, statusLabel } from '../../lib/styles'
import { plural } from '../../lib/format'
import type { TxnStatus } from '../../lib/types'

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

  return (
    <>
      <PageHeader title="Transactions" subtitle="Every payment in and out of your accounts, with what any incident means for it." actions={<Button variant="primary" onClick={() => setSending(true)}><IconSend size={14} /> Send payment</Button>} />
      <Tabs label="Filter by incident impact" tabs={tabs} value={filters.impact} onChange={(k) => update('impact', k)} />
      <div className="flex flex-wrap items-center gap-2 py-3">
        <div className="relative min-w-[220px] flex-1 sm:max-w-[340px]">
          <IconSearch size={15} className="pointer-events-none absolute top-1/2 left-3 -translate-y-1/2 text-ink-4" />
          <input aria-label="Search transactions" className={searchInput} placeholder="Recipient, memo, invoice or amount" value={filters.q} onChange={(e) => update('q', e.target.value)} />
        </div>
        <select aria-label="Status" className={pillSelect} value={filters.status} onChange={(e) => update('status', e.target.value)}>
          <option value="">Status</option>
          {['pending', 'sent', 'cancelled', 'failed', 'reversed', 'blocked'].map((s) => <option key={s} value={s}>{statusLabel[s as TxnStatus]}</option>)}
        </select>
        <select aria-label="Payment method" className={pillSelect} value={filters.rail} onChange={(e) => update('rail', e.target.value)}>
          <option value="">Method</option>
          <option value="ach">ACH</option>
          <option value="domestic_wire">Domestic wire</option>
          <option value="international_wire">International wire</option>
          <option value="wire_drawdown">Wire drawdown</option>
          <option value="check">Check</option>
        </select>
        <select aria-label="Direction" className={pillSelect} value={filters.direction} onChange={(e) => update('direction', e.target.value)}>
          <option value="">In and out</option>
          <option value="outgoing">Money out</option>
          <option value="incoming">Money in</option>
        </select>
      </div>
      <Query q={q} rows={8}>
        {(d) => d.transactions.length ? (
          <>
            <div className="border-t border-line"><TxnTable rows={d.transactions} /></div>
            <div className="border-t border-line py-3 text-xs text-ink-4">{plural(d.total, 'transaction')}</div>
          </>
        ) : (
          <div className="border-t border-line"><Empty title="No matching transactions">Try clearing a filter.</Empty></div>
        )}
      </Query>
      {sending && <SendPayment onClose={() => setSending(false)} />}
    </>
  )
}
