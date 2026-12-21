import { useState } from 'react'
import { useMeQuery, useOverviewQuery, useRecoveryQuery, useSetLimitMutation } from '../../app/api'
import { usePersona } from '../../app/store'
import TaskRow from '../../components/TaskRow'
import { Button, Chip, Empty, ErrorNote, Money, PageHeader, Panel, Query } from '../../components/ui'
import { inputClass } from '../../lib/styles'
import { dateTime, parseCents } from '../../lib/format'
import type { Authorization } from '../../lib/types'

export default function Recovery() {
  const persona = usePersona()
  const q = useRecoveryQuery(persona)
  const ov = useOverviewQuery(persona)
  return (
    <>
      <PageHeader title="Recovery" subtitle="Everything still needed to fully recover, for you and for Mercury. Steps update as payments settle and decisions are made." />
      <Query q={q}>
        {(d) => {
          const open = d.tasks.filter((t) => t.status === 'open')
          const done = d.tasks.filter((t) => t.status !== 'open')
          return (
            <div className="grid gap-x-10 gap-y-10 lg:grid-cols-[minmax(0,1fr)_340px]">
              <div className="min-w-0 space-y-10">
                <div className="flex items-center gap-4 border-y border-line py-4">
                  <div className="min-w-0">
                    <div className="text-sm text-ink-4">Progress</div>
                    <div className="tabular text-lg text-ink">{d.progress.done} of {d.progress.total} steps closed</div>
                  </div>
                  <div className="h-1.5 flex-1 overflow-hidden rounded-full bg-fill" role="progressbar" aria-label="Recovery progress" aria-valuenow={d.progress.percent} aria-valuemin={0} aria-valuemax={100}>
                    <div className="h-full rounded-full bg-accent transition-[width] duration-500" style={{ width: `${d.progress.percent}%` }} />
                  </div>
                  <span className="tabular text-sm text-ink-3">{d.progress.percent}%</span>
                </div>
                <Panel title={`Open · ${open.length}`} flush>
                  {open.length ? open.map((t) => <TaskRow key={t.id} task={t} now={ov.data?.now} names={d.userNames} />) : (
                    <Empty title={d.progress.total ? 'You are fully recovered' : 'Nothing to recover'}>{d.progress.total ? 'Every recovery step is complete.' : 'No incident has affected your payments.'}</Empty>
                  )}
                </Panel>
                {done.length > 0 && <Panel title={`Closed · ${done.length}`} flush>{done.map((t) => <TaskRow key={t.id} task={t} names={d.userNames} />)}</Panel>}
              </div>
              <div className="space-y-6">
                <Panel title="Wire drawdown authorizations" card flush>
                  {d.authorizations.length ? d.authorizations.map((a) => <AuthRow key={a.id} a={a} />) : <Empty title="No drawdown authorizations" />}
                </Panel>
              </div>
            </div>
          )
        }}
      </Query>
    </>
  )
}

function AuthRow({ a }: { a: Authorization }) {
  const persona = usePersona()
  const me = useMeQuery(persona)
  const [setLimit, s] = useSetLimitMutation()
  const [value, setValue] = useState('')
  const cents = parseCents(value)
  return (
    <div className="space-y-2 border-b border-line px-4 py-3.5 last:border-0">
      <div className="flex items-center justify-between gap-2">
        <span className="text-base text-ink">{a.counterpartyName}</span>
        {a.reduced ? <Chip tone="warn">Limit lowered</Chip> : <Chip tone="ok">Normal</Chip>}
      </div>
      <div className="text-sm text-ink-3">Limit <Money cents={a.limitCents} className="text-ink" />{a.reduced && <> (normally <Money cents={a.originalLimitCents} />)</>}</div>
      <div className="text-2xs text-ink-4">Updated {dateTime(a.updatedAt)} ET</div>
      {me.data?.role === 'admin' && (
        <div className="flex gap-2 pt-1">
          {a.reduced ? (
            <Button size="sm" variant="primary" disabled={s.isLoading} onClick={() => setLimit({ id: a.id, limitCents: a.originalLimitCents })}>Restore to <Money cents={a.originalLimitCents} plain /></Button>
          ) : (
            <>
              <input aria-label="New limit" className={inputClass} placeholder="New limit, e.g. 0.01" value={value} onChange={(e) => setValue(e.target.value)} />
              <Button size="sm" disabled={!cents || s.isLoading} onClick={() => cents && setLimit({ id: a.id, limitCents: cents }).then(() => setValue(''))}>Set</Button>
            </>
          )}
        </div>
      )}
      {s.error && <ErrorNote error={s.error} />}
    </div>
  )
}
