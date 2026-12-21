import clsx from 'clsx'
import { Fragment, useState } from 'react'
import { useOpsEventsQuery } from '../../app/api'
import { usePersona } from '../../app/store'
import { Chip, Empty, PageHeader, Query } from '../../components/ui'
import { td, th, tr, trLink } from '../../lib/styles'
import { dateTime } from '../../lib/format'

const tone: Record<string, 'ok' | 'info' | 'warn' | 'bad' | 'muted'> = { applied: 'ok', partially_applied: 'ok', duplicate_delivery: 'info', deferred: 'warn', stale: 'muted', quarantined: 'bad' }

export default function Events() {
  const persona = usePersona()
  const q = useOpsEventsQuery(persona)
  const [open, setOpen] = useState<string | null>(null)
  return (
    <>
      <PageHeader title="Event inbox" subtitle="Mercury-format transaction webhooks, signature-verified and stored before processing. Redeliveries are recognized by event id; out-of-order updates are merged per field by resourceVersion." />
      <div className="border-t border-line">
        <Query q={q} rows={12}>
          {(rows) => rows.length === 0 ? <Empty title="No events yet">Run the simulation to deliver webhooks.</Empty> : (
            <div className="overflow-x-auto">
              <table className="w-full min-w-[820px] text-sm">
                <thead><tr className="border-b border-line"><th className={th}>Received (ET)</th><th className={th}>Event</th><th className={th}>Resource</th><th className={th}>Version</th><th className={th}>Deliveries</th><th className={th}>Outcome</th></tr></thead>
                <tbody>
                  {rows.map((e) => (
                    <Fragment key={e.id}>
                      <tr onClick={() => setOpen(open === e.id ? null : e.id)} aria-expanded={open === e.id} className={clsx(tr, trLink)}>
                        <td className={clsx(td, 'tabular whitespace-nowrap text-ink-3')}>{dateTime(e.receivedAt)}</td>
                        <td className={clsx(td, 'font-mono text-xs')}>{e.id.slice(0, 13)}… <span className="text-ink-4">{e.operationType}</span></td>
                        <td className={clsx(td, 'font-mono text-xs text-ink-3')}>{e.resourceType}/{e.resourceId.slice(0, 8)}</td>
                        <td className={clsx(td, 'tabular')}>v{e.resourceVersion}</td>
                        <td className={clsx(td, 'tabular', e.deliveryCount > 1 && 'text-info')}>{e.deliveryCount}</td>
                        <td className={td}><Chip tone={tone[e.outcome] ?? 'muted'}>{e.outcome.replace('_', ' ')}</Chip><div className="mt-0.5 max-w-[320px] text-2xs text-ink-4">{e.outcomeDetail}</div></td>
                      </tr>
                      {open === e.id && (
                        <tr className="border-b border-line bg-sidebar">
                          <td colSpan={6} className="px-3 py-2"><pre className="max-h-72 overflow-auto rounded-[var(--radius-control)] border border-line bg-surface p-3 font-mono text-2xs text-ink-2">{JSON.stringify(e.payload, null, 2)}</pre></td>
                        </tr>
                      )}
                    </Fragment>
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
