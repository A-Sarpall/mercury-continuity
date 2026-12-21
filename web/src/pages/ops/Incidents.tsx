import clsx from 'clsx'
import { useState } from 'react'
import {
  type IncidentBody, useCreateIncidentMutation, useMeQuery, useOpsIncidentsQuery, usePreviewIncidentMutation, usePublishUpdateMutation, useResolveIncidentMutation,
} from '../../app/api'
import { usePersona } from '../../app/store'
import { IncidentScope, IncidentTimeline } from '../../components/IncidentTimeline'
import { Button, Empty, ErrorNote, Field, IncidentStatus, Money, PageHeader, Panel, Query, Stat } from '../../components/ui'
import { inputClass, selectClass, td, th } from '../../lib/styles'
import { money } from '../../lib/format'
import type { Incident } from '../../lib/types'

const BANKS = [{ id: 'choice', name: 'Choice Financial Group' }, { id: 'column', name: 'Column N.A.' }]
const RAILS = [
  { id: 'ach', label: 'ACH' }, { id: 'domestic_wire', label: 'Domestic wire' }, { id: 'international_wire', label: 'International wire' },
  { id: 'wire_drawdown', label: 'Wire drawdown' }, { id: 'check', label: 'Check' }, { id: 'internal', label: 'Internal transfer' },
]

export default function Incidents() {
  const persona = usePersona()
  const me = useMeQuery(persona)
  const q = useOpsIncidentsQuery(persona)
  const [creating, setCreating] = useState(false)
  const isLead = me.data?.role === 'ops_lead'
  return (
    <>
      <PageHeader
        title="Incidents"
        subtitle={isLead ? 'Declare, scope, update and resolve partner-bank incidents. Customers see each update in their own context.' : 'Read-only: only an incident lead can publish.'}
        actions={isLead && !creating && <Button variant="primary" onClick={() => setCreating(true)}>Declare incident</Button>}
      />
      {creating && <CreateIncident onDone={() => setCreating(false)} />}
      <Query q={q}>
        {(list) => list.length === 0 ? <Panel card><Empty title="No incidents" /></Panel> : (
          <div className="space-y-12">
            {list.map(({ incident, impact, businesses }) => (
              <div key={incident.id} className="grid gap-x-10 gap-y-8 lg:grid-cols-[minmax(0,1fr)_380px]">
                <Panel title={<span className="flex flex-wrap items-center gap-2">{incident.title} <IncidentStatus status={incident.status} /></span>}>
                  <p className="mb-4 text-base text-ink-3">{incident.summary}</p>
                  <div className="mb-5 grid grid-cols-3 gap-4 border-y border-line py-3">
                    <Stat label="Businesses" value={businesses} />
                    <Stat label="Payments" value={impact.transactions} />
                    <Stat label="Value" value={money(impact.amountCents)} />
                  </div>
                  <IncidentScope incident={incident} />
                  {isLead && incident.status !== 'resolved' && <PublishUpdate incident={incident} />}
                </Panel>
                <Panel title="Published updates" card className="self-start"><IncidentTimeline incident={incident} /></Panel>
              </div>
            ))}
          </div>
        )}
      </Query>
    </>
  )
}

function toggle(list: string[], v: string) {
  return list.includes(v) ? list.filter((x) => x !== v) : [...list, v]
}

function Checks({ options, value, onChange, name }: { options: { id: string; label: string }[]; value: string[]; onChange: (v: string[]) => void; name: string }) {
  return (
    <fieldset className="flex flex-wrap gap-1.5">
      <legend className="sr-only">{name}</legend>
      {options.map((o) => (
        <label key={o.id} className={clsx('inline-flex h-7 cursor-pointer items-center gap-1.5 rounded-full border px-3 text-sm transition-colors', value.includes(o.id) ? 'border-accent bg-accent-soft text-accent' : 'border-line-strong text-ink-3 hover:bg-sidebar')}>
          <input type="checkbox" className="sr-only" checked={value.includes(o.id)} onChange={() => onChange(toggle(value, o.id))} />
          {o.label}
        </label>
      ))}
    </fieldset>
  )
}

/** datetime-local values are interpreted as US Eastern (EST, UTC−5 in December). */
const etToIso = (local: string) => (local ? new Date(`${local}:00-05:00`).toISOString() : '')

function CreateIncident({ onDone }: { onDone: () => void }) {
  const [preview, p] = usePreviewIncidentMutation()
  const [create, c] = useCreateIncidentMutation()
  const [f, setF] = useState({ title: '', summary: '', severity: 'major', banks: ['choice'], rails: ['domestic_wire'], directions: ['outgoing', 'incoming'], start: '2026-12-08T09:00', end: '', firstUpdate: '' })
  const body: IncidentBody = {
    title: f.title, summary: f.summary, severity: f.severity, partnerBankIds: f.banks, rails: f.rails, directions: f.directions,
    windowStart: etToIso(f.start), windowEnd: f.end ? etToIso(f.end) : null, firstUpdate: f.firstUpdate || undefined,
  }
  const valid = f.title.trim() && f.summary.trim() && f.banks.length && f.rails.length && f.directions.length && f.start
  const setScope = (patch: Partial<typeof f>) => { setF({ ...f, ...patch }); p.reset() }

  return (
    <Panel title="Declare incident" card className="mb-10">
      <div className="grid gap-4 lg:grid-cols-[minmax(0,1fr)_340px]">
        <div className="space-y-3">
          <div className="grid gap-3 md:grid-cols-[minmax(0,1fr)_140px]">
            <Field label="Title"><input className={inputClass} value={f.title} onChange={(e) => setF({ ...f, title: e.target.value })} placeholder="e.g. Delayed checks at Column N.A." /></Field>
            <Field label="Severity">
              <select className={selectClass} value={f.severity} onChange={(e) => setF({ ...f, severity: e.target.value })}><option value="minor">Minor</option><option value="major">Major</option><option value="critical">Critical</option></select>
            </Field>
          </div>
          <Field label="Customer-facing summary"><textarea className={clsx(inputClass, 'h-20 py-2')} value={f.summary} onChange={(e) => setF({ ...f, summary: e.target.value })} /></Field>
          <Field label="Partner banks"><Checks name="Partner banks" options={BANKS.map((b) => ({ id: b.id, label: b.name }))} value={f.banks} onChange={(v) => setScope({ banks: v })} /></Field>
          <Field label="Payment methods"><Checks name="Payment methods" options={RAILS} value={f.rails} onChange={(v) => setScope({ rails: v })} /></Field>
          <Field label="Direction"><Checks name="Direction" options={[{ id: 'outgoing', label: 'Money out' }, { id: 'incoming', label: 'Money in' }]} value={f.directions} onChange={(v) => setScope({ directions: v })} /></Field>
          <div className="grid gap-3 md:grid-cols-2">
            <Field label="Window start (ET)"><input type="datetime-local" className={inputClass} value={f.start} onChange={(e) => setScope({ start: e.target.value })} /></Field>
            <Field label="Window end (ET)" hint="Leave empty while ongoing."><input type="datetime-local" className={inputClass} value={f.end} onChange={(e) => setScope({ end: e.target.value })} /></Field>
          </div>
          <Field label="First update (optional)"><input className={inputClass} value={f.firstUpdate} onChange={(e) => setF({ ...f, firstUpdate: e.target.value })} placeholder="We are investigating…" /></Field>
        </div>
        <div className="rounded-[var(--radius-card)] bg-sidebar p-4">
          <div className="mb-2 text-sm text-ink">Impact preview</div>
          {p.data ? (
            <>
              <div className="grid grid-cols-3 gap-3">
                <Stat label="Businesses" value={p.data.businesses} />
                <Stat label="Payments" value={p.data.transactions} />
                <Stat label="Value" value={money(p.data.amountCents)} />
              </div>
              <table className="mt-3 w-full">
                <thead><tr className="border-b border-line"><th className={th}>Business</th><th className={clsx(th, 'text-right')}>Payments</th><th className={clsx(th, 'text-right')}>Value</th></tr></thead>
                <tbody>
                  {p.data.byOrg.slice(0, 8).map((o) => (
                    <tr key={o.orgId} className="border-b border-line last:border-0"><td className={clsx(td, 'py-1.5 text-xs')}>{o.name}</td><td className={clsx(td, 'tabular py-1.5 text-right text-xs')}>{o.transactions}</td><td className={clsx(td, 'py-1.5 text-right text-xs')}><Money cents={o.amountCents} /></td></tr>
                  ))}
                </tbody>
              </table>
              {p.data.byOrg.length > 8 && <div className="mt-1 text-2xs text-ink-4">and {p.data.byOrg.length - 8} more</div>}
            </>
          ) : (
            <p className="text-sm text-ink-4">Preview which customers and payments this scope covers before publishing. Nothing is published until you declare it.</p>
          )}
        </div>
      </div>
      {(p.error || c.error) && <div className="mt-3"><ErrorNote error={p.error ?? c.error} /></div>}
      <div className="mt-4 flex justify-end gap-2">
        <Button onClick={onDone}>Cancel</Button>
        <Button disabled={!valid || p.isLoading} onClick={() => preview(body)}>{p.isLoading ? 'Previewing…' : 'Preview impact'}</Button>
        <Button variant="primary" disabled={!valid || !p.data || c.isLoading} title={!p.data ? 'Preview the impact first' : undefined} onClick={async () => { const r = await create(body); if ('data' in r) onDone() }}>Declare incident</Button>
      </div>
    </Panel>
  )
}

function PublishUpdate({ incident }: { incident: Incident }) {
  const [publish, pu] = usePublishUpdateMutation()
  const [resolve, rs] = useResolveIncidentMutation()
  const [status, setStatus] = useState<string>(incident.status === 'investigating' ? 'identified' : incident.status)
  const [body, setBody] = useState('')
  const [action, setAction] = useState('')
  const [restored, setRestored] = useState(incident.rails.filter((r) => r.restored).map((r) => r.id))
  const busy = pu.isLoading || rs.isLoading
  const reset = () => { setBody(''); setAction('') }

  return (
    <div className="mt-4 space-y-3 border-t border-line pt-4">
      <div className="text-sm text-ink">Publish update</div>
      <div className="grid gap-3 md:grid-cols-[160px_minmax(0,1fr)]">
        <Field label="Status">
          <select className={selectClass} value={status} onChange={(e) => setStatus(e.target.value)}>
            <option value="investigating">Investigating</option><option value="identified">Identified</option><option value="monitoring">Monitoring</option>
          </select>
        </Field>
        <Field label="Update"><input className={inputClass} value={body} onChange={(e) => setBody(e.target.value)} placeholder="What changed, in plain language" /></Field>
      </div>
      <Field label="What customers should do (optional)"><input className={inputClass} value={action} onChange={(e) => setAction(e.target.value)} /></Field>
      <Field label="Restored payment methods"><Checks name="Restored" options={incident.rails.map((r) => ({ id: r.id, label: r.label }))} value={restored} onChange={setRestored} /></Field>
      {(pu.error || rs.error) && <ErrorNote error={pu.error ?? rs.error} />}
      <div className="flex flex-wrap justify-end gap-2">
        <Button variant="secondary" disabled={!body.trim() || busy} onClick={async () => { const r = await resolve({ id: incident.id, body, customerAction: action || undefined }); if ('data' in r) reset() }}>Resolve incident</Button>
        <Button variant="primary" disabled={!body.trim() || busy} onClick={async () => { const r = await publish({ id: incident.id, status, body, customerAction: action || undefined, restoredRails: restored }); if ('data' in r) reset() }}>Publish update</Button>
      </div>
    </div>
  )
}
