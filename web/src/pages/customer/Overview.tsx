import clsx from 'clsx'
import { useState } from 'react'
import { Link } from 'react-router'
import { useOverviewQuery, useRecoveryQuery } from '../../app/api'
import { usePersona } from '../../app/store'
import { IconAlert, IconChevron, IconSend } from '../../components/icons'
import SendPayment from '../../components/SendPayment'
import TxnTable from '../../components/TxnTable'
import { Button, Certainty, Chip, Empty, IncidentStatus, Money, PageHeader, Panel, Query, Stat } from '../../components/ui'
import { td, th } from '../../lib/styles'
import { date, dateTime, money, plural } from '../../lib/format'
import type { Overview as OverviewT, Task } from '../../lib/types'

export default function Overview() {
  const persona = usePersona()
  const q = useOverviewQuery(persona)
  const rec = useRecoveryQuery(persona)
  const [sending, setSending] = useState(false)

  return (
    <Query q={q} rows={8}>
      {(d) => (
        <>
          <PageHeader
            title="Overview"
            subtitle={`${d.org.name} · ${d.org.industry}`}
            actions={<Button variant="primary" onClick={() => setSending(true)}><IconSend size={14} /> Send payment</Button>}
          />
          {d.org.dataSource === 'mercury_sandbox' && (
            <div className="mb-4 rounded-xl border border-info/25 bg-info-soft px-4 py-3 text-sm text-ink-2">
              <strong className="font-semibold text-ink">Imported from the Mercury sandbox.</strong> These accounts and transactions were read
              (GET only) from Mercury's test environment and mapped into Continuity's model. They are not simulated, and they are not real
              money. Mercury's API doesn't say which partner bank holds an account, so incident impact isn't computed for this data.
              <div className="mt-1 text-xs text-ink-4">{d.org.description}</div>
            </div>
          )}
          {d.incidents.filter((i) => i.incident.status !== 'resolved' || i.impact.transactions > 0).slice(0, 2).map(({ incident, impact }) => (
            <Link
              key={incident.id}
              to="/incidents"
              className={clsx(
                'mb-4 flex items-start gap-3 rounded-xl border px-4 py-3 transition-colors',
                incident.status === 'resolved' ? 'border-line bg-surface hover:bg-sidebar' : 'border-warn/25 bg-warn-soft hover:brightness-[0.99]',
              )}
            >
              <IconAlert size={18} className={clsx('mt-0.5 shrink-0', incident.status === 'resolved' ? 'text-ink-4' : 'text-warn')} />
              <div className="min-w-0 flex-1">
                <div className="flex flex-wrap items-center gap-2">
                  <span className="text-sm font-semibold text-ink">{incident.title}</span>
                  <IncidentStatus status={incident.status} />
                </div>
                <div className="mt-0.5 text-sm text-ink-2">
                  {impact.transactions > 0
                    ? <>Affects <strong className="font-semibold">{impact.transactions} of your payments</strong> ({money(impact.amountCents)}). </>
                    : <>None of your payments are affected. </>}
                  <span className="text-ink-3">Last update {dateTime(incident.lastUpdateAt)} ET.</span>
                </div>
              </div>
              <IconChevron size={16} className="mt-1 shrink-0 text-ink-4" />
            </Link>
          ))}

          <div className="mb-4 grid grid-cols-2 gap-x-6 gap-y-4 rounded-xl border border-line bg-surface p-4 md:grid-cols-3 lg:grid-cols-6">
            <Stat label="Available balance" value={money(d.totals.availableCents)} hint={plural(d.accounts.length, 'account')} />
            <Stat label="Pending outgoing" value={money(d.pending.outgoingCents)} hint={plural(d.pending.outgoingCount, 'payment')} />
            <Stat label="Pending incoming" value={money(d.pending.incomingCents)} hint={plural(d.pending.incomingCount, 'payment')} />
            <Stat label="Affected by incidents" value={money(d.impact.amountCents)} tone={d.impact.amountCents > 0 ? 'warn' : undefined} hint={d.impact.estimatedCents > 0 ? `${money(d.impact.estimatedCents)} estimated` : 'All confirmed'} />
            <Stat label="Your recovery steps" value={d.recovery.openCustomer} tone={d.recovery.openCustomer > 0 ? 'bad' : undefined} hint={d.recovery.nextDueAt ? `Next due ${date(d.recovery.nextDueAt)}` : 'Nothing due'} />
            <Stat label="Possible duplicates" value={d.duplicates.open} tone={d.duplicates.open > 0 ? 'bad' : undefined} hint={d.duplicates.open ? `${money(d.duplicates.openExposureCents)} at risk` : 'None open'} />
          </div>

          <div className="grid gap-4 lg:grid-cols-[minmax(0,1fr)_380px]">
            <div className="space-y-4">
              <FiveQuestions d={d} tasks={rec.data?.tasks ?? []} />
              <Panel title="Recent activity" flush actions={<Link to="/transactions" className="text-xs font-medium text-accent">View all</Link>}>
                {d.recent.length ? <TxnTable rows={d.recent} compact /> : <Empty title="No transactions yet" />}
              </Panel>
            </div>
            <div className="space-y-4">
              <Panel title="Accounts" flush>
                <table className="w-full">
                  <tbody>
                    {d.accounts.map((a) => (
                      <tr key={a.id} className="border-b border-line last:border-0">
                        <td className={td}>
                          <div className="font-medium text-ink">{a.name} ••{a.last4}</div>
                          <div className="text-xs text-ink-4">{a.kind === 'savings' ? 'Savings' : 'Checking'} · {a.partnerBank}</div>
                        </td>
                        <td className={clsx(td, 'text-right')}>
                          <Money cents={a.availableCents} className="font-medium text-ink" />
                          {a.availableCents !== a.currentCents && <div className="tabular text-xs text-ink-4">{money(a.currentCents)} current</div>}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </Panel>
              <Panel title="Upcoming obligations" flush>
                {d.upcoming.length === 0 ? (
                  <Empty title="Nothing due in the next 30 days" />
                ) : (
                  <table className="w-full">
                    <thead><tr className="border-b border-line"><th className={th}>Due</th><th className={th}>Obligation</th><th className={clsx(th, 'text-right')}>Amount</th></tr></thead>
                    <tbody>
                      {d.upcoming.map((u) => (
                        <tr key={u.obligation.id} className="border-b border-line last:border-0">
                          <td className={clsx(td, 'tabular whitespace-nowrap text-ink-3')}>{date(u.obligation.dueAt)}</td>
                          <td className={td}>
                            <div className="text-ink">{u.obligation.description}</div>
                            <div className="mt-0.5">{u.covered ? <Chip tone="ok">Payment {u.paymentStatuses.includes('sent') ? 'sent' : 'scheduled'}</Chip> : <Chip>Not yet paid</Chip>}</div>
                          </td>
                          <td className={clsx(td, 'text-right')}><Money cents={u.obligation.amountCents} /></td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                )}
              </Panel>
            </div>
          </div>
          {sending && <SendPayment onClose={() => setSending(false)} />}
        </>
      )}
    </Query>
  )
}

/** The five questions a customer asks during a payments incident, answered from their own data. */
function FiveQuestions({ d, tasks }: { d: OverviewT; tasks: Task[] }) {
  const open = tasks.filter((t) => t.status === 'open' && t.owner === 'customer')
  const mercury = tasks.filter((t) => t.status === 'open' && t.owner === 'mercury')
  const b = d.impact.byImpact
  const rows: { q: string; a: React.ReactNode; to: string }[] = [
    {
      q: 'Which of my payments are affected?',
      a: d.impact.transactions === 0 ? 'None.' : (
        <>
          {d.impact.transactions} payments: {[b.cancelled.count && `${b.cancelled.count} canceled`, b.delayed.count && `${b.delayed.count} delayed`, b.at_risk.count && `${b.at_risk.count} at risk`, b.completed_late.count && `${b.completed_late.count} completed late`].filter(Boolean).join(', ')}.
        </>
      ),
      to: '/transactions?impact=any',
    },
    {
      q: 'How much money is affected?',
      a: d.impact.amountCents === 0 ? 'None.' : (
        <span className="inline-flex flex-wrap items-baseline gap-x-2">
          <span className="tabular font-medium text-ink">{money(d.impact.amountCents)}</span>
          {d.impact.estimatedCents === 0 ? <Certainty value="confirmed" /> : (
            <>
              <span className="text-ink-3">{money(d.impact.confirmedCents)} <Certainty value="confirmed" /></span>
              <span className="text-ink-3">{money(d.impact.estimatedCents)} <Certainty value="estimated" /></span>
            </>
          )}
        </span>
      ),
      to: '/incidents',
    },
    {
      q: 'Which payments need me to act?',
      a: open.length === 0 ? (mercury.length ? `Nothing for you. Mercury is handling ${mercury.length} step${mercury.length > 1 ? 's' : ''}.` : 'Nothing. Delayed payments will complete on their own.') : `${open.length} step${open.length > 1 ? 's' : ''}: ${open[0].title.replace(/\.$/, '')}${open.length > 1 ? `, and ${open.length - 1} more` : ''}.`,
      to: '/recovery',
    },
    {
      q: 'Could I pay someone twice?',
      a: d.duplicates.open === 0 ? 'No open risks detected.' : <span className="text-bad">{d.duplicates.open} possible duplicate{d.duplicates.open > 1 ? 's' : ''}, {money(d.duplicates.openExposureCents)} at risk. Review before the original payments process.</span>,
      to: '/duplicates',
    },
    {
      q: 'What do I need to do to fully recover?',
      a: d.recovery.total === 0 ? 'Nothing. You were not affected.' : d.recovery.open === 0 ? 'You are fully recovered.' : `${d.recovery.done} of ${d.recovery.total} recovery steps done.`,
      to: '/recovery',
    },
  ]
  return (
    <Panel title="Your incident summary" flush>
      <dl>
        {rows.map((r) => (
          <Link key={r.q} to={r.to} className="group grid grid-cols-[minmax(0,240px)_minmax(0,1fr)_16px] items-baseline gap-3 border-b border-line px-4 py-2.5 last:border-0 hover:bg-sidebar">
            <dt className="text-sm text-ink-3">{r.q}</dt>
            <dd className="text-sm text-ink-2">{r.a}</dd>
            <IconChevron size={14} className="self-center text-ink-5 group-hover:text-ink-3" />
          </Link>
        ))}
      </dl>
    </Panel>
  )
}
