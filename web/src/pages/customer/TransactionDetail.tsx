import clsx from 'clsx'
import { Link, useParams } from 'react-router'
import { useTransactionQuery } from '../../app/api'
import { usePersona } from '../../app/store'
import DuplicateCard from '../../components/DuplicateCard'
import TaskRow from '../../components/TaskRow'
import TxnTable from '../../components/TxnTable'
import { Certainty, ImpactChip, Money, PageHeader, Panel, Query, StatusChip } from '../../components/ui'
import { dateTime } from '../../lib/format'

export default function TransactionDetail({ base = '/transactions' }: { base?: string }) {
  const { id = '' } = useParams()
  const persona = usePersona()
  const q = useTransactionQuery({ persona, id })
  return (
    <Query q={q} rows={8}>
      {({ transaction: t, counterparty, history, incident, related, duplicates, nextSteps }) => (
        <>
          <Link to={base} className="mb-2 inline-block text-xs font-medium text-accent">← Transactions</Link>
          <PageHeader
            title={t.counterpartyName}
            subtitle={<>{t.railLabel} · {t.direction === 'incoming' ? 'Money in' : 'Money out'} · created {dateTime(t.createdAt)} ET</>}
            actions={<div className="text-right"><Money cents={t.amountCents} signed className="text-xl font-semibold text-ink" /><div className="mt-1"><StatusChip status={t.status} /></div></div>}
          />
          <div className="grid gap-4 lg:grid-cols-[minmax(0,1fr)_360px]">
            <div className="space-y-4">
              {t.impact && incident && (
                <Panel title={<span className="flex items-center gap-2">Incident impact <ImpactChip impact={t.impact.impact} /></span>}>
                  <p className="text-sm text-ink-2">{t.impact.explanation}</p>
                  <div className="mt-2 flex items-center gap-2 text-xs text-ink-4">
                    <Certainty value={t.impact.certainty} /> · <Link className="text-accent" to="/incidents">{incident.title}</Link>
                  </div>
                </Panel>
              )}
              {nextSteps.length > 0 && (
                <Panel title="Next steps" flush>
                  {nextSteps.map((task) => <TaskRow key={task.id} task={task} />)}
                </Panel>
              )}
              {duplicates.map((c) => <DuplicateCard key={c.id} c={c} focusId={t.id} />)}
              <Panel title="Status history">
                <ol className="space-y-2">
                  {history.map((h, i) => (
                    <li key={i} className="grid grid-cols-[150px_minmax(0,1fr)] gap-3 text-sm">
                      <span className="tabular text-ink-4">{dateTime(h.at)} ET</span>
                      <span className="text-ink-2">
                        {h.from ? <>{h.from} → <strong className="font-medium">{h.to}</strong></> : <>Created as <strong className="font-medium">{h.to}</strong></>}
                        <span className="ml-2 font-mono text-2xs text-ink-4">v{h.version}{h.eventId ? ` · ${h.eventId.slice(0, 8)}` : ''}</span>
                      </span>
                    </li>
                  ))}
                </ol>
              </Panel>
              {related.length > 0 && (
                <Panel title={`Other payments with ${t.counterpartyName}`} flush>
                  <TxnTable rows={related} compact linkBase={base} />
                </Panel>
              )}
            </div>
            <Panel title="Details">
              <dl className="grid grid-cols-[120px_minmax(0,1fr)] gap-y-2 text-sm">
                {[
                  ['Account', `${t.accountName ?? ''} ••${t.accountLast4 ?? ''}`],
                  ['Partner bank', t.partnerBank],
                  ['Recipient', counterparty ? `${counterparty.name}${counterparty.destinationLast4 ? ` ••${counterparty.destinationLast4}` : ''}` : t.counterpartyName],
                  ['Category', counterparty?.category],
                  ['Method', t.railLabel],
                  ['Memo', t.externalMemo],
                  ['Bank description', t.bankDescription],
                  ['Expected delivery', t.estimatedDeliveryDate && `${dateTime(t.estimatedDeliveryDate)} ET`],
                  ['Posted', t.postedAt && `${dateTime(t.postedAt)} ET`],
                  ['Failure reason', t.reasonForFailure],
                  ['Obligation', t.obligation && `${t.obligation.description} (${t.obligation.reference})`],
                  ['Initiated by', t.initiatedBy === 'counterparty' ? 'Recipient (drawdown)' : t.initiatedBy],
                  ['Transaction ID', <span key="id" className="font-mono text-xs">{t.id}</span>],
                ].filter(([, v]) => v).map(([k, v]) => (
                  <div key={String(k)} className="contents">
                    <dt className="text-ink-3">{k}</dt>
                    <dd className={clsx('min-w-0 break-words text-ink')}>{v}</dd>
                  </div>
                ))}
              </dl>
            </Panel>
          </div>
        </>
      )}
    </Query>
  )
}
