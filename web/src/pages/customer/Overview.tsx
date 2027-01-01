import clsx from 'clsx'
import { useState } from 'react'
import { Link } from 'react-router'
import { useMeQuery, useOverviewQuery, useRecoveryQuery } from '../../app/api'
import { usePersona } from '../../app/store'
import { IconCheckList, IconChevron, IconList, IconSend } from '../../components/icons'
import SendPayment from '../../components/SendPayment'
import TxnTable from '../../components/TxnTable'
import { Button, Certainty, Chip, Empty, IncidentStatus, Money, Notice, PageHeader, Panel, Query, Stat, StatRow } from '../../components/ui'
import { td, th, tr } from '../../lib/styles'
import { date, dateTime, money, plural } from '../../lib/format'
import type { Overview as OverviewT, Task } from '../../lib/types'

export default function Overview() {
  const persona = usePersona()
  const q = useOverviewQuery(persona)
  const rec = useRecoveryQuery(persona)
  const me = useMeQuery(persona)
  const [sending, setSending] = useState(false)

  return (
    <Query q={q} rows={8}>
      {(d) => (
        <>
          <PageHeader title={me.data ? `Welcome, ${me.data.name.split(' ')[0]}` : 'Home'} subtitle={`${d.org.name} · ${d.org.industry}`} />
          <div className="-mt-3 mb-7 flex flex-wrap gap-2">
            <Button variant="primary" onClick={() => setSending(true)}><IconSend size={14} /> Send payment</Button>
            <Link to="/transactions" className="inline-flex h-8 items-center gap-1.5 rounded-full bg-fill px-3.5 text-base text-ink-2 hover:bg-fill-strong"><IconList size={15} /> Transactions</Link>
            <Link to="/recovery" className="inline-flex h-8 items-center gap-1.5 rounded-full bg-fill px-3.5 text-base text-ink-2 hover:bg-fill-strong"><IconCheckList size={15} /> Recovery checklist</Link>
          </div>
          {d.org.dataSource === 'mercury_sandbox' && (
            <div className="mb-6 rounded-[var(--radius-card)] border border-line bg-sidebar px-4 py-3 text-sm text-ink-2">
              <span className="text-ink">Imported from the Mercury sandbox.</span> These accounts and transactions were read
              (GET only) from Mercury's test environment and mapped into Continuity's model. They are not simulated, and they are not real
              money. Mercury's API doesn't say which partner bank holds an account, so incident impact isn't computed for this data.
              <div className="mt-1 text-xs text-ink-4">{d.org.description}</div>
            </div>
          )}
          <div className="mb-6 space-y-2">
            {d.incidents.filter((i) => i.incident.status !== 'resolved' || i.impact.transactions > 0).slice(0, 2).map(({ incident, impact }) => {
              const active = incident.status !== 'resolved'
              return (
                <Notice
                  key={incident.id}
                  to="/incidents"
                  tone={!active ? 'ok' : impact.transactions > 0 ? 'warn' : 'info'}
                  title={<span className="flex flex-wrap items-center gap-x-2 gap-y-1">{incident.title} <IncidentStatus status={incident.status} /></span>}
                  action={<IconChevron size={16} className="mt-1.5 shrink-0 text-ink-4" />}
                >
                  {impact.transactions > 0
                    ? <>{active ? 'Affects' : 'Affected'} <span className="text-ink">{plural(impact.transactions, 'of your payments', 'of your payments')}</span> ({money(impact.amountCents)}). </>
                    : <>None of your payments are affected. </>}
                  Last update {dateTime(incident.lastUpdateAt)} ET.
                </Notice>
              )
            })}
          </div>

          <StatRow cols={6} className="mb-10">
            <Stat label="Available balance" value={money(d.totals.availableCents)} hint={plural(d.accounts.length, 'account')} />
            <Stat label="Pending outgoing" value={money(d.pending.outgoingCents)} hint={plural(d.pending.outgoingCount, 'payment')} />
            <Stat label="Pending incoming" value={money(d.pending.incomingCents)} hint={plural(d.pending.incomingCount, 'payment')} />
            <Stat label="Affected by incidents" value={money(d.impact.amountCents)} tone={d.impact.amountCents > 0 ? 'warn' : undefined} hint={d.impact.estimatedCents > 0 ? `${money(d.impact.estimatedCents)} estimated` : 'All confirmed'} />
            <Stat label="Your recovery steps" value={d.recovery.openCustomer} tone={d.recovery.openCustomer > 0 ? 'bad' : undefined} hint={d.recovery.nextDueAt ? `Next due ${date(d.recovery.nextDueAt)}` : 'Nothing due'} />
            <Stat label="Possible duplicates" value={d.duplicates.open} tone={d.duplicates.open > 0 ? 'bad' : undefined} hint={d.duplicates.open ? `${money(d.duplicates.openExposureCents)} at risk` : 'None open'} />
          </StatRow>

          <div className="grid gap-x-10 gap-y-10 lg:grid-cols-[minmax(0,1fr)_340px]">
            <div className="min-w-0 space-y-10">
              <FiveQuestions d={d} tasks={rec.data?.tasks ?? []} />
              <Panel title="Recent transactions" flush actions={<Link to="/transactions" className="inline-flex items-center gap-0.5 text-sm text-accent hover:text-accent-hover">View all <IconChevron size={14} /></Link>}>
                {d.recent.length ? <TxnTable rows={d.recent} compact /> : <Empty title="No transactions yet" />}
              </Panel>
            </div>
            <div className="space-y-6">
              <Panel title="Accounts" card flush>
                <ul>
                  {d.accounts.map((a) => (
                    <li key={a.id} className="border-b border-line px-4 py-3 last:border-0">
                      <div className="flex items-baseline justify-between gap-3">
                        <span className="truncate text-ink">{a.name} ••{a.last4}</span>
                        <Money cents={a.availableCents} className="text-ink" />
                      </div>
                      <div className="mt-0.5 flex justify-between gap-3 text-xs text-ink-4">
                        <span className="truncate">{a.kind === 'savings' ? 'Savings' : 'Checking'} · {a.partnerBank}</span>
                        {a.availableCents !== a.currentCents && <span className="tabular shrink-0" title="Current balance, before pending payments">{money(a.currentCents)} current</span>}
                      </div>
                    </li>
                  ))}
                </ul>
              </Panel>
              <Panel title="Upcoming obligations" card flush>
                {d.upcoming.length === 0 ? (
                  <Empty title="Nothing due in the next 30 days" />
                ) : (
                  <table className="w-full">
                    <thead><tr className="border-b border-line"><th className={clsx(th, 'h-9')}>Due</th><th className={clsx(th, 'h-9')}>Obligation</th><th className={clsx(th, 'h-9 text-right')}>Amount</th></tr></thead>
                    <tbody>
                      {d.upcoming.map((u) => (
                        <tr key={u.obligation.id} className={clsx(tr, 'text-sm')}>
                          <td className={clsx(td, 'tabular align-top whitespace-nowrap text-ink-3')}>{date(u.obligation.dueAt)}</td>
                          <td className={td}>
                            <div className="text-ink">{u.obligation.description}</div>
                            <div className="mt-1">{u.covered ? <Chip tone="ok">Payment {u.paymentStatuses.includes('sent') ? 'sent' : 'scheduled'}</Chip> : <Chip>Not yet paid</Chip>}</div>
                          </td>
                          <td className={clsx(td, 'text-right align-top')}><Money cents={u.obligation.amountCents} className="text-ink" /></td>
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
          {d.impact.transactions} payment{d.impact.transactions === 1 ? '' : 's'}: {[b.cancelled.count && `${b.cancelled.count} canceled`, b.delayed.count && `${b.delayed.count} delayed`, b.at_risk.count && `${b.at_risk.count} at risk`, b.completed_late.count && `${b.completed_late.count} completed late`].filter(Boolean).join(', ')}.
        </>
      ),
      to: '/transactions?impact=any',
    },
    {
      q: 'How much money is affected?',
      a: d.impact.amountCents === 0 ? 'None.' : (
        <span className="flex flex-col gap-0.5">
          <span className="inline-flex items-baseline gap-x-2">
            <span className="tabular text-ink">{money(d.impact.amountCents)}</span>
            {d.impact.estimatedCents === 0 && <Certainty value="confirmed" />}
            {d.impact.confirmedCents === 0 && <Certainty value="estimated" />}
          </span>
          {d.impact.estimatedCents > 0 && d.impact.confirmedCents > 0 && (
            <span className="inline-flex flex-wrap items-baseline gap-x-3 text-xs text-ink-3">
              <span className="tabular">{money(d.impact.confirmedCents)} <Certainty value="confirmed" /></span>
              <span className="tabular">{money(d.impact.estimatedCents)} <Certainty value="estimated" /></span>
            </span>
          )}
        </span>
      ),
      to: '/incidents',
    },
    {
      q: 'Which payments need me to act?',
      a: open.length === 0 ? (mercury.length ? `Nothing for you. Mercury is handling ${mercury.length} step${mercury.length > 1 ? 's' : ''}.` : d.impact.transactions > 0 ? 'Nothing right now. This updates as the incident develops.' : 'Nothing.') : `${open.length} step${open.length > 1 ? 's' : ''}: ${open[0].title.replace(/(?<!\b(?:Co|Inc|Ltd|Corp))\.$/, '')}${open.length > 1 ? `, and ${open.length - 1} more` : ''}.`,
      to: '/recovery',
    },
    {
      q: 'Could I pay someone twice?',
      a: d.duplicates.open === 0 ? 'No open risks detected.' : <span className="text-bad">{d.duplicates.open} possible duplicate{d.duplicates.open > 1 ? 's' : ''}, {money(d.duplicates.openExposureCents)} at risk. Review before the original payments process.</span>,
      to: '/duplicates',
    },
    {
      q: 'What do I need to do to fully recover?',
      a: d.recovery.total === 0 ? (d.impact.transactions > 0 ? 'Nothing yet. Steps will appear here if a payment needs action.' : 'Nothing. You were not affected.') : d.recovery.open === 0 ? 'You are fully recovered.' : `${d.recovery.done} of ${d.recovery.total} recovery steps done.`,
      to: '/recovery',
    },
  ]
  return (
    <Panel title="Your incident summary" flush actions={<span className="text-xs text-ink-4">From your own payments</span>}>
      <dl>
        {rows.map((r) => (
          <Link key={r.q} to={r.to} className="group grid grid-cols-1 gap-x-4 gap-y-0.5 border-b border-line px-3 py-3 transition-colors last:border-0 hover:bg-sidebar sm:grid-cols-[264px_minmax(0,1fr)_16px] sm:items-baseline">
            <dt className="text-sm text-ink-4">{r.q}</dt>
            <dd className="text-base text-ink">{r.a}</dd>
            <IconChevron size={14} className="hidden self-center text-ink-5 group-hover:text-ink-3 sm:block" />
          </Link>
        ))}
      </dl>
    </Panel>
  )
}
