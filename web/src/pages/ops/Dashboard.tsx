import clsx from 'clsx'
import { Link } from 'react-router'
import { useOpsCustomersQuery, useOpsDashboardQuery, useOpsIncidentsQuery } from '../../app/api'
import { usePersona } from '../../app/store'
import { Chip, IncidentStatus, Money, PageHeader, Panel, Query, Stat, StatRow } from '../../components/ui'
import { td, th, tr } from '../../lib/styles'
import { dateTime, money, titleCase } from '../../lib/format'
import { customerTone } from '../../lib/styles'

const railName: Record<string, string> = { domestic_wire: 'Domestic wire', international_wire: 'International wire', wire_drawdown: 'Wire drawdown', check: 'Check', ach: 'ACH', internal: 'Internal transfer' }

export default function Dashboard() {
  const persona = usePersona()
  const q = useOpsDashboardQuery(persona)
  const inc = useOpsIncidentsQuery(persona)
  const cust = useOpsCustomersQuery(persona)
  return (
    <Query q={q} rows={8}>
      {(d) => {
        const railTotal = Object.values(d.byRail).reduce((a, b) => a + b, 0)
        const attention = (cust.data ?? []).filter((c) => c.status === 'recovering').sort((a, b) => b.openDuplicates - a.openDuplicates || b.impact.amountCents - a.impact.amountCents).slice(0, 8)
        return (
          <>
            <PageHeader title="Incident dashboard" subtitle={`${d.activeIncidents} active incident${d.activeIncidents === 1 ? '' : 's'}`} />
            <StatRow cols={6} className="mb-10">
              <Stat label="Affected businesses" value={d.affectedBusinesses} />
              <Stat label="Affected payments" value={d.affectedTransactions} hint={`${money(d.impact.confirmedCents)} confirmed`} />
              <Stat label="Value affected" value={money(d.impact.amountCents)} hint={d.impact.estimatedCents ? `${money(d.impact.estimatedCents)} estimated` : 'All confirmed'} />
              <Stat label="Payroll exposure" value={money(d.payroll.exposureCents)} tone={d.payroll.exposureCents ? 'warn' : undefined} hint={`${d.payroll.runs} runs · ${d.payroll.employees} employees`} />
              <Stat label="Open duplicate risks" value={d.duplicates.open} tone={d.duplicates.open ? 'bad' : undefined} hint={`${money(d.duplicates.openExposureCents)} · ${d.duplicates.high} high`} />
              <Stat label="Recovery complete" value={`${d.recovery.percent}%`} hint={`${d.recovery.unresolvedBusinesses} businesses unresolved`} />
            </StatRow>
            <div className="grid gap-x-10 gap-y-10 lg:grid-cols-[minmax(0,1fr)_340px]">
              <div className="min-w-0 space-y-10">
                <Panel title="Customers needing attention" flush actions={<Link to="/ops/customers" className="text-sm text-accent hover:text-accent-hover">All customers</Link>}>
                  {attention.length === 0 ? <p className="py-4 text-sm text-ink-3">No customer has open recovery work.</p> : (
                    <div className="overflow-x-auto"><table className="w-full min-w-[560px] text-sm">
                      <thead><tr className="border-b border-line"><th className={th}>Business</th><th className={clsx(th, 'text-right')}>Affected</th><th className={clsx(th, 'text-right')}>Duplicates</th><th className={clsx(th, 'text-right')}>Open steps</th><th className={clsx(th, 'pl-6')}>Status</th></tr></thead>
                      <tbody>
                        {attention.map((c) => (
                          <tr key={c.id} className={clsx(tr, 'transition-colors hover:bg-sidebar')}>
                            <td className={td}><Link to={`/ops/customers/${c.id}`} className="text-base text-ink hover:text-accent">{c.name}</Link><div className="text-xs text-ink-4">{c.industry}</div></td>
                            <td className={clsx(td, 'text-right whitespace-nowrap')}><span className="tabular text-ink-4">{c.impact.transactions} · </span><Money cents={c.impact.amountCents} className="text-ink" /></td>
                            <td className={clsx(td, 'tabular text-right', c.openDuplicates ? 'text-bad' : 'text-ink-4')}>{c.openDuplicates}</td>
                            <td className={clsx(td, 'tabular text-right')}>{c.openTasks}</td>
                            <td className={clsx(td, 'pl-6')}><Chip tone={customerTone[c.status]}>{titleCase(c.status)}</Chip></td>
                          </tr>
                        ))}
                      </tbody>
                    </table></div>
                  )}
                </Panel>
                <Panel title="Affected value by payment method" flush>
                  <table className="w-full text-sm">
                    <tbody>
                      {Object.entries(d.byRail).sort((a, b) => b[1] - a[1]).map(([rail, cents]) => (
                        <tr key={rail} className={tr}>
                          <td className={clsx(td, 'w-40 text-ink-2')}>{railName[rail] ?? rail}</td>
                          <td className={td}>
                            <div className="h-1.5 rounded-full bg-fill"><div className="h-full rounded-full bg-accent/70" style={{ width: `${railTotal ? (cents / railTotal) * 100 : 0}%` }} /></div>
                          </td>
                          <td className={clsx(td, 'w-36 text-right')}><Money cents={cents} className="text-ink" /></td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </Panel>
              </div>
              <div className="space-y-6">
                <Panel title="Incidents" card flush actions={<Link to="/ops/incidents" className="text-sm text-accent hover:text-accent-hover">Manage</Link>}>
                  {(inc.data ?? []).map(({ incident, businesses, impact }) => (
                    <Link key={incident.id} to="/ops/incidents" className="block border-b border-line px-4 py-3 transition-colors last:border-0 hover:bg-sidebar">
                      <div className="flex items-start justify-between gap-2"><span className="text-sm text-ink">{incident.title}</span><IncidentStatus status={incident.status} /></div>
                      <div className="mt-0.5 text-xs text-ink-4">{businesses} businesses · {money(impact.amountCents)} · updated {dateTime(incident.lastUpdateAt)} ET</div>
                    </Link>
                  ))}
                </Panel>
                <Panel title="Recovery work" card>
                  <dl className="grid grid-cols-[minmax(0,1fr)_auto] gap-y-1.5 text-sm">
                    <dt className="text-ink-4">Steps done</dt><dd className="tabular text-right text-ink">{d.recovery.tasksDone} / {d.recovery.tasksTotal}</dd>
                    <dt className="text-ink-4">Mercury-owned steps open</dt><dd className="tabular text-right text-ink"><Link to="/ops/tasks" className="text-accent hover:text-accent-hover">{d.recovery.mercuryOpen}</Link></dd>
                    <dt className="text-ink-4">Duplicates confirmed</dt><dd className="tabular text-right text-ink">{d.duplicates.confirmed}</dd>
                    <dt className="text-ink-4">Double payments prevented</dt><dd className="tabular text-right text-ink">{d.duplicates.prevented}</dd>
                  </dl>
                </Panel>
                <Panel title="Webhook processing" card actions={<Link to="/ops/events" className="text-sm text-accent hover:text-accent-hover">Inbox</Link>}>
                  <dl className="grid grid-cols-[minmax(0,1fr)_auto] gap-y-1.5 text-sm">
                    <dt className="text-ink-4">Unique events</dt><dd className="tabular text-right">{d.events.received}</dd>
                    <dt className="text-ink-4">Deliveries (incl. retries)</dt><dd className="tabular text-right">{d.events.deliveries}</dd>
                    {Object.entries(d.events.byOutcome).map(([k, v]) => (<div key={k} className="contents"><dt className="text-ink-4">{titleCase(k)}</dt><dd className="tabular text-right">{v}</dd></div>))}
                  </dl>
                </Panel>
              </div>
            </div>
          </>
        )
      }}
    </Query>
  )
}
