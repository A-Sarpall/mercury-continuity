import { useState } from 'react'
import { useParams } from 'react-router'
import { useMeQuery, useOpsCancelMutation, useOpsCustomerQuery } from '../../app/api'
import { usePersona } from '../../app/store'
import AuditTable from '../../components/AuditTable'
import DuplicateCard from '../../components/DuplicateCard'
import TaskRow from '../../components/TaskRow'
import TxnTable from '../../components/TxnTable'
import { Avatar, Button, Empty, ErrorNote, Money, PageHeader, Panel, Query, Stat, StatRow } from '../../components/ui'
import { dateTime } from '../../lib/format'
import type { DuplicateCase } from '../../lib/types'

export default function CustomerDetail() {
  const { id = '' } = useParams()
  const persona = usePersona()
  const q = useOpsCustomerQuery({ persona, id })
  return (
    <Query q={q} rows={10}>
      {(d) => (
        <>
          <PageHeader back={{ to: '/ops/customers', label: 'Customers' }} title={d.org.name} subtitle={`${d.org.industry} · ${d.org.description}`} />
          <StatRow cols={4} className="mb-10">
            <Stat label="Affected payments" value={d.impact.transactions} />
            <Stat label="Value affected" value={<Money cents={d.impact.amountCents} />} />
            <Stat label="Open duplicate cases" value={d.duplicates.filter((c) => c.status === 'open').length} />
            <Stat label="Open steps" value={d.tasks.filter((t) => t.status === 'open').length} hint={`${d.tasks.filter((t) => t.status === 'open' && t.owner === 'mercury').length} owned by Mercury`} />
          </StatRow>
          <div className="grid gap-x-10 gap-y-10 lg:grid-cols-[minmax(0,1fr)_320px]">
            <div className="min-w-0 space-y-10">
              <Panel title="Affected payments" flush>{d.affectedTransactions.length ? <TxnTable rows={d.affectedTransactions} linkBase={null} showBank={false} compact /> : <Empty title="No affected payments" />}</Panel>
              {d.duplicates.length > 0 && (
                <Panel title="Duplicate cases">
                  <div className="space-y-4">
                    {d.duplicates.map((c) => (
                      <div key={c.id} className="space-y-2">
                        <CancelAction c={c} />
                        <DuplicateCard c={c} readOnly />
                      </div>
                    ))}
                  </div>
                </Panel>
              )}
              <Panel title="Recovery steps" flush>{d.tasks.length ? d.tasks.map((t) => <TaskRow key={t.id} task={t} />) : <Empty title="No recovery steps" />}</Panel>
              <Panel title="Audit trail" flush><AuditTable rows={d.audit} /></Panel>
            </div>
            <div className="space-y-6">
              <Panel title="People" card flush>
                {d.users.map((u) => <div key={u.id} className="flex items-center gap-2.5 border-b border-line px-4 py-2.5 text-sm last:border-0"><Avatar name={u.name} size={24} tone="auto" /><div className="min-w-0"><div className="text-ink">{u.name}</div><div className="truncate text-xs text-ink-4">{u.title} · {u.role}</div></div></div>)}
              </Panel>
              <Panel title="Accounts" card flush>
                {d.accounts.map((a) => <div key={a.id} className="border-b border-line px-4 py-2.5 text-sm last:border-0"><div className="text-ink">{a.name} ••{a.last4}</div><div className="text-xs text-ink-4">{a.partnerBank}</div></div>)}
              </Panel>
              <Panel title="Status changes" card flush>
                <ol className="max-h-[420px] overflow-y-auto">
                  {d.statusHistory.map((h, i) => (
                    <li key={i} className="border-b border-line px-4 py-2 text-xs last:border-0">
                      <div className="text-ink-2">{h.counterpartyName}: {h.from ?? 'created'} → <strong className="font-medium">{h.to}</strong></div>
                      <div className="tabular text-ink-4">{dateTime(h.at)} ET · v{h.version}</div>
                    </li>
                  ))}
                </ol>
              </Panel>
            </div>
          </div>
        </>
      )}
    </Query>
  )
}

/** Ops can stop a still-pending payment only after the customer confirmed it as a duplicate. */
function CancelAction({ c }: { c: DuplicateCase }) {
  const persona = usePersona()
  const me = useMeQuery(persona)
  const [cancel, s] = useOpsCancelMutation()
  const [confirming, setConfirming] = useState(false)
  const pending = c.transactions.find((t) => t.id === c.cancellationTargetId)
  if (!pending || me.data?.interface !== 'ops') return null
  return (
    <div className="rounded-[var(--radius-card)] border border-accent/30 bg-accent-soft/50 px-4 py-3 text-sm">
      <div className="flex flex-wrap items-center gap-3">
        <span className="min-w-[240px] flex-1 text-ink-2"><span className="text-ink">Action available.</span> The customer confirmed this duplicate. The original {pending.railLabel.toLowerCase()} for <Money cents={Math.abs(pending.amountCents)} className="text-ink" /> is still queued and can be stopped before it processes.</span>
        {confirming ? (
          <>
            <Button onClick={() => setConfirming(false)}>Back</Button>
            <Button variant="primary" disabled={s.isLoading} onClick={() => cancel({ id: pending.id, reason: `Customer-confirmed duplicate (case ${c.id.slice(0, 8)})` })}>Confirm: cancel queued payment</Button>
          </>
        ) : (
          <Button variant="primary" onClick={() => setConfirming(true)}>Cancel queued payment</Button>
        )}
      </div>
      <p className="mt-1.5 text-xs text-ink-4">{confirming ? `Stops only this payment (${pending.counterpartyName}, ${pending.railLabel.toLowerCase()}). The customer’s replacement is untouched. ` : ''}Simulated. Recorded in the audit log.</p>
      {s.error && <div className="mt-2"><ErrorNote error={s.error} /></div>}
    </div>
  )
}
