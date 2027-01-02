import clsx from 'clsx'
import { useState } from 'react'
import { useSearchParams } from 'react-router'
import { Link } from 'react-router'
import { useOpsCustomersQuery } from '../../app/api'
import { usePersona } from '../../app/store'
import { IconSearch } from '../../components/icons'
import { Chip, Money, PageHeader, Query } from '../../components/ui'
import { pillSelect, searchInput, td, th, tr } from '../../lib/styles'
import { customerTone } from '../../lib/styles'
import { titleCase } from '../../lib/format'

export default function Customers() {
  const persona = usePersona()
  const q = useOpsCustomersQuery(persona)
  const [params] = useSearchParams()
  const [search, setSearch] = useState(params.get('q') ?? '')
  const [status, setStatus] = useState('')
  return (
    <>
      <PageHeader title="Customers" subtitle="Per-business impact and recovery status." />
      <div>
        <div className="flex flex-wrap gap-2 pb-3">
          <div className="relative min-w-[220px] flex-1 sm:max-w-[340px]">
            <IconSearch size={15} className="pointer-events-none absolute top-1/2 left-3 -translate-y-1/2 text-ink-4" />
            <input aria-label="Search customers" className={searchInput} placeholder="Search businesses" value={search} onChange={(e) => setSearch(e.target.value)} />
          </div>
          <select aria-label="Status" className={pillSelect} value={status} onChange={(e) => setStatus(e.target.value)}>
            <option value="">Status</option><option value="recovering">Recovering</option><option value="monitoring">Monitoring</option><option value="recovered">Recovered</option><option value="unaffected">Unaffected</option>
          </select>
        </div>
        <Query q={q} rows={10}>
          {(rows) => (
            <div className="overflow-x-auto border-t border-line">
              <table className="w-full min-w-[760px] text-sm">
                <thead><tr className="border-b border-line"><th className={th}>Business</th><th className={th}>Partner banks</th><th className={clsx(th, 'text-right')}>Affected payments</th><th className={clsx(th, 'text-right')}>Value</th><th className={clsx(th, 'text-right')}>Duplicates</th><th className={clsx(th, 'text-right')}>Steps</th><th className={clsx(th, 'pl-6')}>Status</th></tr></thead>
                <tbody>
                  {rows.filter((r) => (!status || r.status === status) && r.name.toLowerCase().includes(search.toLowerCase())).map((c) => (
                    <tr key={c.id} className={clsx(tr, 'transition-colors hover:bg-tint')}>
                      <td className={td}><Link to={`/ops/customers/${c.id}`} className="text-base text-ink hover:text-accent">{c.name}</Link><div className="text-xs text-ink-4">{c.industry}</div></td>
                      <td className={clsx(td, 'text-ink-3')}>{c.partnerBanks.join(', ')}</td>
                      <td className={clsx(td, 'tabular text-right')}>{c.impact.transactions}</td>
                      <td className={clsx(td, 'text-right')}><Money cents={c.impact.amountCents} muted={!c.impact.amountCents} className={c.impact.amountCents ? 'text-ink' : undefined} /></td>
                      <td className={clsx(td, 'tabular text-right', c.openDuplicates > 0 ? 'text-bad' : 'text-ink-4')}>{c.openDuplicates}</td>
                      <td className={clsx(td, 'tabular text-right text-ink-3')}>{c.doneTasks}/{c.openTasks + c.doneTasks}</td>
                      <td className={clsx(td, 'pl-6')}><Chip tone={customerTone[c.status]}>{titleCase(c.status)}</Chip></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </Query>
      </div>
    </>
  )
}
