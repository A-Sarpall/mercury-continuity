import clsx from 'clsx'
import { Link, useParams } from 'react-router'
import { useTransactionQuery } from '../../app/api'
import { usePersona } from '../../app/store'
import DuplicateCard from '../../components/DuplicateCard'
import TaskRow from '../../components/TaskRow'
import TxnTable from '../../components/TxnTable'
import { Avatar, Certainty, DefinitionList, ImpactChip, Money, Notice, PageHeader, Panel, Query, StatusChip } from '../../components/ui'
import { dateTime, titleCase } from '../../lib/format'
import { impactLabel, statusLabel } from '../../lib/styles'
import type { TxnStatus } from '../../lib/types'

export default function TransactionDetail({ base = '/transactions' }: { base?: string }) {
  const { id = '' } = useParams()
  const persona = usePersona()
  const q = useTransactionQuery({ persona, id })
  return (
    <Query q={q} rows={8}>
      {({ transaction: t, counterparty, history, incident, related, duplicates, nextSteps }) => (
        <>
          <PageHeader
            back={{ to: base, label: 'Transactions' }}
            title={<span className="flex items-center gap-3"><Avatar name={t.counterpartyName} size={36} tone="auto" />{t.counterpartyName}</span>}
            subtitle={<>{t.railLabel} · {t.direction === 'incoming' ? 'Money in' : 'Money out'} · created {dateTime(t.createdAt)} ET</>}
          />
          <div className="mb-10 flex flex-wrap items-end gap-x-6 gap-y-2 border-y border-line py-5">
            <Money cents={t.amountCents} signed className={clsx('text-3xl tracking-[-0.02em]', t.status === 'cancelled' || t.status === 'failed' ? 'text-ink-4 line-through decoration-ink-5' : 'text-ink')} />
            <div className="flex flex-wrap items-center gap-1.5 pb-1.5">
              <StatusChip status={t.status} />
              {t.impact && <ImpactChip impact={t.impact.impact} />}
            </div>
          </div>
          <div className="grid gap-x-10 gap-y-10 lg:grid-cols-[minmax(0,1fr)_340px]">
            <div className="min-w-0 space-y-10">
              {t.impact && incident && (
                <Notice tone={t.impact.impact === 'cancelled' ? 'bad' : t.impact.impact === 'completed_late' ? 'muted' : 'warn'} title={impactLabel[t.impact.impact]}>
                  <span className="text-ink-2">{t.impact.explanation}</span>
                  <span className="mt-1.5 flex flex-wrap items-center gap-2 text-xs text-ink-4">
                    <Certainty value={t.impact.certainty} /> · <Link className="text-accent hover:text-accent-hover" to="/incidents">{incident.title}</Link>
                  </span>
                </Notice>
              )}
              {nextSteps.length > 0 && (
                <Panel title="Next steps" flush>
                  {nextSteps.map((task) => <TaskRow key={task.id} task={task} />)}
                </Panel>
              )}
              {duplicates.map((c) => <DuplicateCard key={c.id} c={c} focusId={t.id} />)}
              <Panel title="Tracking">
                <ol className="pt-2">
                  {history.map((h, i) => (
                    <li key={i} className="grid grid-cols-[14px_minmax(0,1fr)] gap-3">
                      <div className="flex flex-col items-center">
                        <span className={clsx('mt-[7px] h-2 w-2 rounded-full', i === history.length - 1 ? 'bg-accent' : 'bg-ink-5')} />
                        {i < history.length - 1 && <span className="mt-1 w-px flex-1 bg-line-strong" />}
                      </div>
                      <div className="pb-4">
                        <div className="text-base text-ink">{h.from ? <>{statusLabel[h.from as TxnStatus] ?? h.from} → {statusLabel[h.to as TxnStatus] ?? h.to}</> : <>Created as {(statusLabel[h.to as TxnStatus] ?? h.to).toLowerCase()}</>}</div>
                        <div className="tabular text-xs text-ink-4">{dateTime(h.at)} ET <span className="font-mono">· v{h.version}{h.eventId ? ` · event ${h.eventId.slice(0, 8)}` : ''}</span></div>
                      </div>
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
            <Panel title="Details" card className="self-start">
              <DefinitionList labelWidth={124} items={[
                  ['Account', `${t.accountName ?? ''} ••${t.accountLast4 ?? ''}`],
                  ['Partner bank', t.partnerBank],
                  ['Recipient', counterparty ? `${counterparty.name}${counterparty.destinationLast4 ? ` ••${counterparty.destinationLast4}` : ''}` : t.counterpartyName],
                  ['Category', counterparty?.category && titleCase(counterparty.category)],
                  ['Method', t.railLabel],
                  ['Memo', t.externalMemo],
                  ['Bank description', t.bankDescription],
                  ['Expected delivery', t.estimatedDeliveryDate && `${dateTime(t.estimatedDeliveryDate)} ET`],
                  ['Posted', t.postedAt && `${dateTime(t.postedAt)} ET`],
                  ['Failure reason', t.reasonForFailure],
                  ['Obligation', t.obligation && `${t.obligation.description} (${t.obligation.reference})`],
                  ['Initiated by', t.initiatedBy === 'counterparty' ? 'Recipient (drawdown)' : titleCase(t.initiatedBy)],
                  ['Transaction ID', <span key="id" className="font-mono text-xs break-all">{t.id}</span>],
                ]} />
            </Panel>
          </div>
        </>
      )}
    </Query>
  )
}
