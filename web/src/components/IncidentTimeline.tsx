import { dateTime } from '../lib/format'
import type { Incident } from '../lib/types'
import { Chip, IncidentStatus } from './ui'

export function IncidentScope({ incident }: { incident: Incident }) {
  return (
    <dl className="grid grid-cols-[120px_minmax(0,1fr)] gap-y-2.5 text-sm">
      <dt className="text-ink-4">Partner bank</dt>
      <dd className="text-ink">{incident.partnerBanks.map((b) => b.name).join(', ')}</dd>
      <dt className="text-ink-4">Payment methods</dt>
      <dd className="flex flex-wrap gap-1">
        {incident.rails.map((r) => <Chip key={r.id} tone={r.restored ? 'ok' : 'muted'} dot>{r.label.charAt(0).toUpperCase() + r.label.slice(1)}{r.restored ? ' · restored' : ''}</Chip>)}
      </dd>
      <dt className="text-ink-4">Direction</dt>
      <dd className="text-ink">{incident.directions.map((d) => d[0].toUpperCase() + d.slice(1)).join(' and ')}</dd>
      <dt className="text-ink-4">Window</dt>
      <dd className="tabular text-ink">{dateTime(incident.windowStart)} – {incident.windowEnd ? dateTime(incident.windowEnd) : 'ongoing'} ET</dd>
    </dl>
  )
}

export function IncidentTimeline({ incident }: { incident: Incident }) {
  return (
    <ol className="space-y-0">
      {incident.updates.map((u, i) => (
        <li key={i} className="relative grid grid-cols-[14px_minmax(0,1fr)] gap-3 pb-4 last:pb-0">
          <div className="flex flex-col items-center">
            <span className={`mt-1.5 h-2 w-2 rounded-full ${i === 0 ? 'bg-accent' : 'bg-ink-5'}`} />
            {i < incident.updates.length - 1 && <span className="mt-1 w-px flex-1 bg-line" />}
          </div>
          <div>
            <div className="flex flex-wrap items-center gap-2">
              <IncidentStatus status={u.status} />
              <span className="tabular text-xs text-ink-4">{dateTime(u.publishedAt)} ET{i === 0 ? ' · last confirmed update' : ''}</span>
            </div>
            <p className="mt-1 text-sm leading-[21px] text-ink-2">{u.body}</p>
            {u.customerAction && <p className="mt-2 border-l-2 border-accent pl-3 text-sm text-ink-2"><span className="text-accent">What to do: </span>{u.customerAction}</p>}
          </div>
        </li>
      ))}
    </ol>
  )
}
