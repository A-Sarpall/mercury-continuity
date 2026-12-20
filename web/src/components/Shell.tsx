import clsx from 'clsx'
import { useEffect } from 'react'
import { NavLink, Outlet, useLocation, useNavigate } from 'react-router'
import { useMeQuery, usePersonasQuery, useSimulationQuery } from '../app/api'
import { landed, setGuideHidden, setPersona, toggleSim } from '../app/session'
import { useAppDispatch, useAppSelector, usePersona } from '../app/store'
import { fullDateTime } from '../lib/format'
import {
  IconAlert, IconBuilding, IconCheckList, IconCopy, IconFlask, IconGauge, IconHistory, IconHome, IconInbox, IconList, IconWebhook,
} from './icons'
import Guide from './Guide'
import SimulationPanel from './SimulationPanel'

const customerNav = [
  { to: '/overview', label: 'Overview', icon: IconHome },
  { to: '/incidents', label: 'Incidents', icon: IconAlert },
  { to: '/transactions', label: 'Transactions', icon: IconList },
  { to: '/duplicates', label: 'Duplicate review', icon: IconCopy },
  { to: '/recovery', label: 'Recovery', icon: IconCheckList },
]
const opsNav = [
  { to: '/ops', label: 'Dashboard', icon: IconGauge, end: true },
  { to: '/ops/incidents', label: 'Incidents', icon: IconAlert },
  { to: '/ops/customers', label: 'Customers', icon: IconBuilding },
  { to: '/ops/tasks', label: 'Ops queue', icon: IconInbox },
  { to: '/ops/events', label: 'Event inbox', icon: IconWebhook },
  { to: '/ops/audit', label: 'Audit log', icon: IconHistory },
]

export default function Shell() {
  const persona = usePersona()
  const dispatch = useAppDispatch()
  const simOpen = useAppSelector((s) => s.session.simOpen)
  const guideHidden = useAppSelector((s) => s.session.guideHidden)
  const landing = useAppSelector((s) => s.session.landing)
  const me = useMeQuery(persona)
  const personas = usePersonasQuery()
  const sim = useSimulationQuery()
  const navigate = useNavigate()
  const location = useLocation()
  // currentData, not data: during a persona switch, data still holds the previous persona.
  const current = me.currentData
  const isOps = current?.interface === 'ops'
  const onOps = location.pathname.startsWith('/ops')
  // Render pages only once the URL is in the selected persona's interface, so a switch never
  // fires requests the new persona isn't allowed to make.
  const ready = !!current && isOps === onOps

  // Keep the URL inside the interface that matches the selected persona.
  useEffect(() => {
    if (!current) return
    if (landing) {
      // Router navigation commits in a transition, so keep `landing` until the URL has arrived.
      if (location.pathname === landing) dispatch(landed())
      else if (landing.startsWith('/ops') === isOps) navigate(landing)
      else dispatch(landed())
      return
    }
    if (isOps && !onOps) navigate('/ops', { replace: true })
    if (!isOps && onOps) navigate('/overview', { replace: true })
  }, [current, isOps, onOps, landing, location.pathname, navigate, dispatch])

  const nav = isOps ? opsNav : customerNav

  return (
    <div className="flex min-h-screen flex-col">
      <div className="flex items-center justify-center gap-2 bg-ink px-4 py-1.5 text-center text-xs text-white/85">
        <IconFlask size={13} />
        <span>
          <strong className="font-medium text-white">Independent prototype.</strong> Not affiliated with or endorsed by Mercury.{' '}
          {me.data?.orgId === 'mercury-sandbox'
            ? "You are viewing data imported read-only from Mercury's sandbox (test environment). No real money moves."
            : 'All companies, people and payments are simulated. No real money moves.'}
        </span>
      </div>

      <div className="flex flex-1">
        <div className="hidden w-56 shrink-0 border-r border-line bg-sidebar md:block">
        <aside className="sticky top-0 flex h-screen flex-col">
          <div className="flex h-14 items-center gap-2 px-4">
            <svg width="22" height="22" viewBox="0 0 32 32" aria-hidden><rect width="32" height="32" rx="8" fill="#1c1d29" /><path d="M9 16a7 7 0 0 1 12-4.9M23 16a7 7 0 0 1-12 4.9" stroke="#fff" strokeWidth="2.4" fill="none" strokeLinecap="round" /></svg>
            <div className="leading-tight">
              <div className="text-sm font-semibold text-ink">Continuity</div>
              <div className="text-2xs text-ink-4">{isOps ? 'Internal operations' : 'Payment recovery'}</div>
            </div>
          </div>
          <nav className="mt-2 flex-1 space-y-0.5 px-2" aria-label="Primary">
            {nav.map((n) => (
              <NavLink
                key={n.to}
                to={n.to}
                end={'end' in n && n.end === true}
                className={({ isActive }) =>
                  clsx(
                    'flex h-8 items-center gap-2.5 rounded-lg px-2.5 text-sm transition-colors',
                    isActive ? 'bg-surface font-medium text-ink shadow-[0_0_0_1px_var(--color-line)]' : 'text-ink-3 hover:bg-muted-soft hover:text-ink',
                  )
                }
              >
                <n.icon size={16} />
                {n.label}
              </NavLink>
            ))}
          </nav>
          <div className="border-t border-line p-3 text-2xs leading-relaxed text-ink-4">
            Modelled on the public record of the Dec 8–14, 2026 partner-bank disruption. See docs/RESEARCH.md.
          </div>
        </aside>
        </div>

        <div className="flex min-w-0 flex-1 flex-col">
          <header className="sticky top-0 z-20 flex h-14 items-center gap-3 border-b border-line bg-canvas/95 px-4 backdrop-blur-sm md:px-6">
            <div className="min-w-0 flex-1">
              <div className="truncate text-sm font-medium text-ink">{isOps ? 'Banking Operations' : me.data?.orgName ?? ' '}</div>
              {sim.data && (
                <div className="text-2xs text-ink-4" title="The demo runs on a simulated clock.">
                  Simulated time · {fullDateTime(sim.data.now)}
                </div>
              )}
            </div>
            <label className="sr-only" htmlFor="persona">Viewing as</label>
            <select
              id="persona"
              value={persona}
              onChange={(e) => dispatch(setPersona(e.target.value))}
              className="h-8 max-w-[22rem] rounded-full border border-line-strong bg-surface px-3 text-sm text-ink-2"
            >
              {personas.data && (
                <>
                  <optgroup label="Business customers">
                    {personas.data.filter((p) => p.interface === 'customer' && p.orgId !== 'mercury-sandbox').map((p) => (
                      <option key={p.id} value={p.id}>{p.name} · {p.orgName} ({p.role})</option>
                    ))}
                  </optgroup>
                  {personas.data.some((p) => p.orgId === 'mercury-sandbox') && (
                    <optgroup label="Imported (Mercury sandbox, read-only)">
                      {personas.data.filter((p) => p.orgId === 'mercury-sandbox').map((p) => (
                        <option key={p.id} value={p.id}>{p.name} · {p.orgName}</option>
                      ))}
                    </optgroup>
                  )}
                  <optgroup label="Internal operations">
                    {personas.data.filter((p) => p.interface === 'ops').map((p) => (
                      <option key={p.id} value={p.id}>{p.name} · {p.role === 'ops_lead' ? 'Incident lead' : 'Ops agent'}</option>
                    ))}
                  </optgroup>
                </>
              )}
            </select>
            {guideHidden && (
              <button onClick={() => dispatch(setGuideHidden(false))} className="hidden h-8 rounded-full px-3 text-sm text-ink-3 hover:bg-muted-soft hover:text-ink sm:inline-flex sm:items-center">
                Guide
              </button>
            )}
            <button
              onClick={() => dispatch(toggleSim())}
              aria-expanded={simOpen}
              className={clsx(
                'inline-flex h-8 items-center gap-1.5 rounded-full px-3.5 text-sm font-medium transition-colors',
                simOpen ? 'bg-ink text-white' : 'bg-accent text-white hover:bg-accent-hover',
              )}
            >
              <IconFlask size={15} /> Simulation
              {sim.data && <span className="tabular text-white/70">{sim.data.steps.filter((s) => s.done).length}/{sim.data.steps.length}</span>}
            </button>
          </header>

          <nav className="flex gap-1 overflow-x-auto border-b border-line bg-sidebar px-3 py-2 md:hidden" aria-label="Primary (mobile)">
            {nav.map((n) => (
              <NavLink key={n.to} to={n.to} end={'end' in n && n.end === true} className={({ isActive }) => clsx('whitespace-nowrap rounded-full px-3 py-1 text-xs', isActive ? 'bg-surface font-medium text-ink' : 'text-ink-3')}>
                {n.label}
              </NavLink>
            ))}
          </nav>

          <main className="mx-auto w-full max-w-[1240px] flex-1 px-4 py-6 md:px-6">
            {!guideHidden && ready && current.orgId !== 'mercury-sandbox' && <Guide />}
            {ready && <Outlet />}
          </main>
        </div>

        {simOpen && <SimulationPanel />}
      </div>
    </div>
  )
}
