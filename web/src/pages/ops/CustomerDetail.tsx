import { useState } from 'react'
import { Link, useParams } from 'react-router'
import { useMeQuery, useOpsCancelMutation, useOpsCustomerQuery } from '../../app/api'
import { usePersona } from '../../app/store'
import AuditTable from '../../components/AuditTable'
import DuplicateCard from '../../components/DuplicateCard'
import TaskRow from '../../components/TaskRow'
import TxnTable from '../../components/TxnTable'
import { Button, Empty, ErrorNote, Money, PageHeader, Panel, Query, Stat } from '../../components/ui'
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
          <Link to="/ops/customers" className="mb-2 inline-block text-xs font-medium text-accent">← Customers</Link>
          <PageHeader title={d.org.name} subtitle={`${d.org.industry} · ${d.org.description}`} />
          <div className="mb-4 grid grid-cols-2 gap-4 rounded-xl border border-line bg-surface p-4 md:grid-cols-4">
            <Stat label="Affected payments" value={d.impact.transactions} />
            <Stat label="Value affected" value={<Money cents={d.impact.amountCents} />} />
            <Stat label="Open duplicate cases" value={d.duplicates.filter((c) => c.status === 'open').length} />
            <Stat label="Open steps" value={d.tasks.filter((t) => t.status === 'open').length} hint={`${d.tasks.filter((t) => t.status === 'open' && t.owner === 'mercury').length} owned by Mercury`} />
          </div>
          <div className="grid gap-4 lg:grid-cols-[minmax(0,1fr)_380px]">
            <div className="space-y-4">
              <Panel title="Affected payments" flush>{d.affectedTransactions.length ? <TxnTable rows={d.affectedTransactions} linkBase={null} /> : <Empty title="No affected payments" />}</Panel>
              {d.duplicates.map((c) => (
                <div key={c.id} className="space-y-2">
                  <DuplicateCard c={c} readOnly />
                  <CancelAction c={c} />
                </div>
              ))}
              <Panel title="Recovery steps" flush>{d.tasks.length ? d.tasks.map((t) => <TaskRow key={t.id} task={t} />) : <Empty title="No recovery steps" />}</Panel>
              <Panel title="Audit trail" flush><AuditTable rows={d.audit} /></Panel>
            </div>
            <div className="space-y-4">
              <Panel title="People" flush>
                {d.users.map((u) => <div key={u.id} className="border-b border-line px-4 py-2 text-sm last:border-0"><span className="font-medium text-ink">{u.name}</span> <span className="text-ink-4">· {u.title} · {u.role}</span></div>)}
              </Panel>
              <Panel title="Accounts" flush>
                {d.accounts.map((a) => <div key={a.id} className="border-b border-line px-4 py-2 text-sm last:border-0">{a.name} ••{a.last4} <span className="text-ink-4">· {a.partnerBank}</span></div>)}
              </Panel>
              <Panel title="Status changes" flush>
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
  const pending = c.transactions.find((t) => t.status === 'pending')
  if (c.status !== 'confirmed' || !pending || me.data?.interface !== 'ops') return null
  return (
    <div className="rounded-xl border border-warn/30 bg-warn-soft px-4 py-3 text-sm">
      <div className="flex flex-wrap items-center gap-2">
        <span className="flex-1 text-ink-2">Customer confirmed this duplicate. The {pending.railLabel.toLowerCase()} for <Money cents={pending.amountCents} /> is still queued.</span>
        {confirming ? (
          <>
            <Button onClick={() => setConfirming(false)}>Back</Button>
            <Button variant="danger" disabled={s.isLoading} onClick={() => cancel({ id: pending.id, reason: `Customer-confirmed duplicate (case ${c.id.slice(0, 8)})` })}>Confirm: cancel queued payment</Button>
          </>
        ) : (
          <Button variant="danger" onClick={() => setConfirming(true)}>Cancel queued payment</Button>
        )}
      </div>
      <p className="mt-1 text-xs text-ink-4">Simulated. Recorded in the audit log.</p>
      {s.error && <div className="mt-2"><ErrorNote error={s.error} /></div>}
    </div>
  )
}
