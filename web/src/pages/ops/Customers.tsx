import clsx from 'clsx'
import { useState } from 'react'
import { Link } from 'react-router'
import { useOpsCustomersQuery } from '../../app/api'
import { usePersona } from '../../app/store'
import { IconSearch } from '../../components/icons'
import { Chip, Money, PageHeader, Panel, Query } from '../../components/ui'
import { inputClass, td, th } from '../../lib/styles'
import { customerTone } from '../../lib/styles'
import { titleCase } from '../../lib/format'

export default function Customers() {
  const persona = usePersona()
  const q = useOpsCustomersQuery(persona)
  const [search, setSearch] = useState('')
  const [status, setStatus] = useState('')
  return (
    <>
      <PageHeader title="Customers" subtitle="Per-business impact and recovery status." />
      <Panel flush>
        <div className="flex flex-wrap gap-2 border-b border-line p-3">
          <div className="relative min-w-[220px] flex-1">
            <IconSearch size={15} className="pointer-events-none absolute top-1/2 left-2.5 -translate-y-1/2 text-ink-4" />
            <input aria-label="Search customers" className={clsx(inputClass, 'pl-8')} placeholder="Search businesses" value={search} onChange={(e) => setSearch(e.target.value)} />
          </div>
          <select aria-label="Status" className="h-8 rounded-lg border border-line-strong bg-surface px-2 text-sm" value={status} onChange={(e) => setStatus(e.target.value)}>
            <option value="">Any status</option><option value="recovering">Recovering</option><option value="monitoring">Monitoring</option><option value="recovered">Recovered</option><option value="unaffected">Unaffected</option>
          </select>
        </div>
        <Query q={q} rows={10}>
          {(rows) => (
            <div className="overflow-x-auto">
              <table className="w-full min-w-[760px]">
                <thead><tr className="border-b border-line"><th className={th}>Business</th><th className={th}>Partner banks</th><th className={th}>Affected payments</th><th className={clsx(th, 'text-right')}>Value</th><th className={th}>Duplicates</th><th className={th}>Steps</th><th className={th}>Status</th></tr></thead>
                <tbody>
                  {rows.filter((r) => (!status || r.status === status) && r.name.toLowerCase().includes(search.toLowerCase())).map((c) => (
                    <tr key={c.id} className="border-b border-line last:border-0 hover:bg-sidebar">
                      <td className={td}><Link to={`/ops/customers/${c.id}`} className="font-medium text-ink hover:text-accent">{c.name}</Link><div className="text-xs text-ink-4">{c.industry}</div></td>
                      <td className={clsx(td, 'text-ink-3')}>{c.partnerBanks.join(', ')}</td>
                      <td className={clsx(td, 'tabular')}>{c.impact.transactions}</td>
                      <td className={clsx(td, 'text-right')}><Money cents={c.impact.amountCents} muted={!c.impact.amountCents} /></td>
                      <td className={clsx(td, 'tabular', c.openDuplicates > 0 && 'font-medium text-bad')}>{c.openDuplicates}</td>
                      <td className={clsx(td, 'tabular text-ink-3')}>{c.doneTasks}/{c.openTasks + c.doneTasks}</td>
                      <td className={td}><Chip tone={customerTone[c.status]}>{titleCase(c.status)}</Chip></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </Query>
      </Panel>
    </>
  )
}
