import clsx from 'clsx'
import { dateTime } from '../lib/format'
import type { AuditEntry } from '../lib/types'
import { Empty } from './ui'
import { td, th, tr } from '../lib/styles'

export default function AuditTable({ rows }: { rows: AuditEntry[] }) {
  if (!rows.length) return <Empty title="No audit entries" />
  return (
    <div className="overflow-x-auto">
      <table className="w-full min-w-[680px] text-sm">
        <thead><tr className="border-b border-line"><th className={th}>Time (ET)</th><th className={th}>Actor</th><th className={th}>Action</th><th className={th}>Summary</th></tr></thead>
        <tbody>
          {rows.map((a) => (
            <tr key={a.id} className={clsx(tr, 'align-top')}>
              <td className={clsx(td, 'tabular whitespace-nowrap text-ink-3')}>{dateTime(a.at)}</td>
              <td className={clsx(td, 'whitespace-nowrap')}><span className="text-ink">{a.actorId}</span><div className="text-2xs text-ink-4">{a.actorType}</div></td>
              <td className={td}><span className="font-mono text-2xs text-ink-3">{a.action}</span></td>
              <td className={clsx(td, 'text-ink-2')}>{a.summary}<div className="font-mono text-2xs text-ink-4">{a.entityType}:{a.entityId.slice(0, 24)}</div></td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  )
}
