import { useCustomerIncidentsQuery } from '../../app/api'
import { usePersona } from '../../app/store'
import { IncidentScope, IncidentTimeline } from '../../components/IncidentTimeline'
import TxnTable from '../../components/TxnTable'
import { Certainty, Empty, IncidentStatus, PageHeader, Panel, Query, Stat, StatRow } from '../../components/ui'
import { dateTime, money } from '../../lib/format'

export default function Incidents() {
  const persona = usePersona()
  const q = useCustomerIncidentsQuery(persona)
  return (
    <>
      <PageHeader title="Incidents" subtitle="Service incidents at Mercury's partner banks, and exactly how each one affects your business." />
      <Query q={q}>
        {(list) =>
          list.length === 0 ? (
            <Panel card><Empty title="No incidents">When a partner bank or payment network has a problem, you'll see what it means for your payments here.</Empty></Panel>
          ) : (
            <div className="space-y-14">
              {list.map(({ incident, impact, transactions, affectedAccounts, yourBanks }) => (
                <article key={incident.id} className="space-y-6">
                  <div>
                  <div className="flex flex-wrap items-center gap-2">
                    <h2 className="text-xl font-normal tracking-[-0.01em] text-ink">{incident.title}</h2>
                    <IncidentStatus status={incident.status} />
                    {incident.status === 'resolved' && <span className="text-xs text-ink-4">Resolved {dateTime(incident.resolvedAt)} ET</span>}
                  </div>
                  <p className="mt-1 max-w-3xl text-base text-ink-3">{incident.summary}</p>
                  </div>

                  <div className="grid gap-x-10 gap-y-10 lg:grid-cols-[minmax(0,1fr)_360px]">
                    <div className="min-w-0 space-y-10">
                      <Panel title="Impact on your business">
                        {impact.transactions === 0 ? (
                          <p className="text-base text-ink-2">
                            None of your payments are affected. Your accounts are held at {yourBanks.join(' and ')}.
                          </p>
                        ) : (
                          <>
                            <StatRow cols={4} className="border-t-0 pt-2">
                              <Stat label="Affected payments" value={impact.transactions} hint={affectedAccounts.join(', ')} />
                              <Stat label="Total affected" value={money(impact.amountCents)} />
                              <Stat label={'Confirmed'} value={money(impact.confirmedCents)} hint="From observed payment status" />
                              <Stat label="Estimated" value={money(impact.estimatedCents)} hint="In scope, not yet late" />
                            </StatRow>
                            <div className="flex flex-wrap gap-x-6 gap-y-1 pt-3 text-sm text-ink-4">
                              <span>Canceled <span className="tabular text-ink">{impact.byImpact.cancelled.count}</span></span>
                              <span>Delayed <span className="tabular text-ink">{impact.byImpact.delayed.count}</span></span>
                              <span>At risk <span className="tabular text-ink">{impact.byImpact.at_risk.count}</span></span>
                              <span>Completed late <span className="tabular text-ink">{impact.byImpact.completed_late.count}</span></span>
                            </div>
                          </>
                        )}
                      </Panel>
                      {transactions.length > 0 && (
                        <Panel title="Your affected payments" flush>
                          <TxnTable rows={transactions} compact />
                          <div className="space-y-2 border-t border-line py-4">
                            {transactions.map((t) => t.impact && (
                              <p key={t.id} className="text-sm text-ink-3">
                                <span className="text-ink-2">{t.counterpartyName}:</span> {t.impact.explanation} <Certainty value={t.impact.certainty} />
                              </p>
                            ))}
                          </div>
                        </Panel>
                      )}
                    </div>
                    <div className="space-y-6">
                      <Panel title="Scope" card><IncidentScope incident={incident} /></Panel>
                      <Panel title="Updates from Mercury" card><IncidentTimeline incident={incident} /></Panel>
                    </div>
                  </div>
                </article>
              ))}
            </div>
          )
        }
      </Query>
    </>
  )
}
