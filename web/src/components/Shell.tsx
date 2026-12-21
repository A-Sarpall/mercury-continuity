import clsx from 'clsx'
import { useEffect, useState, type ComponentType } from 'react'
import { NavLink, Outlet, useLocation, useNavigate } from 'react-router'
import { useMeQuery, useOpsDashboardQuery, useOverviewQuery, usePersonasQuery, useSimulationQuery } from '../app/api'
import { landed, setGuideHidden, setPersona, toggleSim } from '../app/session'
import { useAppDispatch, useAppSelector, usePersona } from '../app/store'
import { fullDateTime } from '../lib/format'
import type { User as Persona } from '../lib/types'
import Guide from './Guide'
import { guideFocus } from '../lib/guide'
import {
  IconAlert, IconBuilding, IconCheckList, IconChevronDown, IconClock, IconCode, IconCompass, IconCopy, IconFlask, IconGauge,
  IconHistory, IconHome, IconInbox, IconInfo, IconList, IconMenu, IconWebhook, IconX,
} from './icons'
import Intro from './Intro'
import { useIntro } from '../lib/intro'
import SimulationPanel from './SimulationPanel'
import { Avatar, Menu, MenuItem, MenuLabel } from './ui'

export const REPO_URL = 'https://github.com/a-sarpall/mercury-continuity'

type NavItem = { to: string; label: string; icon: ComponentType<{ size?: number }>; end?: boolean; count?: number; tone?: 'bad' | 'muted' }
type NavGroup = { label?: string; items: NavItem[] }

export default function Shell() {
  const persona = usePersona()
  const dispatch = useAppDispatch()
  const simOpen = useAppSelector((s) => s.session.simOpen)
  const guideHidden = useAppSelector((s) => s.session.guideHidden)
  const landing = useAppSelector((s) => s.session.landing)
  const me = useMeQuery(persona)
  const sim = useSimulationQuery()
  const navigate = useNavigate()
  const location = useLocation()
  const [drawer, setDrawer] = useState(false)
  const intro = useIntro()
  // currentData, not data: during a persona switch, data still holds the previous persona.
  const current = me.currentData
  const isOps = current?.interface === 'ops'
  const onOps = location.pathname.startsWith('/ops')
  // Render pages only once the URL is in the selected persona's interface, so a switch never
  // fires requests the new persona isn't allowed to make.
  const ready = !!current && isOps === onOps
  const overview = useOverviewQuery(persona, { skip: !ready || isOps })
  const ops = useOpsDashboardQuery(persona, { skip: !ready || !isOps })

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

  const o = overview.data
  const customerNav: NavGroup[] = [
    { items: [
      { to: '/overview', label: 'Home', icon: IconHome },
      { to: '/transactions', label: 'Transactions', icon: IconList },
    ] },
    { label: 'Payment disruptions', items: [
      { to: '/incidents', label: 'Incidents', icon: IconAlert, count: o?.incidents.filter((i) => i.incident.status !== 'resolved' && i.impact.transactions > 0).length },
      { to: '/duplicates', label: 'Duplicate review', icon: IconCopy, count: o?.duplicates.open, tone: 'bad' },
      { to: '/recovery', label: 'Recovery', icon: IconCheckList, count: o?.recovery.openCustomer },
    ] },
  ]
  const opsNav: NavGroup[] = [
    { items: [
      { to: '/ops', label: 'Dashboard', icon: IconGauge, end: true },
      { to: '/ops/incidents', label: 'Incidents', icon: IconAlert, count: ops.data?.activeIncidents },
      { to: '/ops/customers', label: 'Customers', icon: IconBuilding },
      { to: '/ops/tasks', label: 'Ops queue', icon: IconInbox, count: ops.data?.recovery.mercuryOpen, tone: 'bad' },
    ] },
    { label: 'Systems', items: [
      { to: '/ops/events', label: 'Event inbox', icon: IconWebhook },
      { to: '/ops/audit', label: 'Audit log', icon: IconHistory },
    ] },
  ]
  const nav = isOps ? opsNav : customerNav
  const focus = sim.data && !guideHidden ? guideFocus(sim.data.steps) : null
  const sandbox = current?.orgId === 'mercury-sandbox'
  const doneCount = sim.data?.steps.filter((s) => s.done).length ?? 0

  const sidebar = (
    <div className="flex h-full flex-col">
      <div className="flex h-14 items-center gap-2.5 px-4">
        <Avatar name={isOps ? 'Banking Operations' : current?.orgName ?? ''} size={26} tone={isOps ? 'ink' : 'muted'} />
        <div className="min-w-0 leading-tight">
          <div className="truncate text-sm font-medium text-ink">{isOps ? 'Banking Operations' : current?.orgName ?? ' '}</div>
          <div className="truncate text-2xs text-ink-4">{isOps ? 'Internal tools' : 'Business banking'}</div>
        </div>
      </div>
      <nav className="flex-1 overflow-y-auto px-2.5 pt-1" aria-label="Primary">
        {nav.map((g, gi) => (
          <div key={gi} className={clsx(gi > 0 && 'mt-3 border-t border-line pt-3')}>
            {g.label && <div className="px-2.5 pb-1.5 text-2xs text-ink-4">{g.label}</div>}
            <div className="space-y-px">
              {g.items.map((n) => (
                <NavLink
                  key={n.to}
                  to={n.to}
                  end={n.end}
                  className={({ isActive }) =>
                    clsx(
                      'flex h-8 items-center gap-2.5 rounded-[var(--radius-control)] px-2.5 text-base transition-colors duration-100',
                      isActive ? 'bg-fill-strong/70 text-ink' : 'text-ink-2 hover:bg-fill',
                    )
                  }
                >
                  {({ isActive }) => (
                    <>
                      <span className={isActive ? 'text-ink' : 'text-ink-4'}><n.icon size={17} /></span>
                      <span className="flex-1 truncate">{n.label}</span>
                      {focus === n.to && !isActive && <span className="h-1.5 w-1.5 rounded-full bg-accent" title="The guided demo continues here" aria-label="Next in the guided demo" />}
                      {!!n.count && <span className={clsx('tabular min-w-5 rounded-full px-1.5 text-center text-2xs leading-5', n.tone === 'bad' ? 'bg-bad-soft text-bad' : 'text-ink-4')}>{n.count}</span>}
                    </>
                  )}
                </NavLink>
              ))}
            </div>
          </div>
        ))}
      </nav>
      <div className="space-y-0.5 border-t border-line p-2.5">
        <button onClick={() => intro.show()} className="flex h-8 w-full items-center gap-2.5 rounded-[var(--radius-control)] px-2.5 text-sm text-ink-3 hover:bg-fill">
          <IconInfo size={16} /> About this prototype
        </button>
        <a href={REPO_URL} target="_blank" rel="noreferrer" className="flex h-8 w-full items-center gap-2.5 rounded-[var(--radius-control)] px-2.5 text-sm text-ink-3 hover:bg-fill">
          <IconCode size={16} /> Source code
        </a>
      </div>
    </div>
  )

  return (
    <div className={clsx('flex min-h-screen flex-col', isOps ? 'density-compact' : 'density-comfortable')}>
      <Disclosure sandbox={sandbox} />

      <div className="flex flex-1">
        <div className="hidden w-[232px] shrink-0 border-r border-line bg-sidebar lg:block">
          <aside className="sticky top-0 h-screen">{sidebar}</aside>
        </div>

        {drawer && (
          <div className="anim-fade fixed inset-0 z-50 bg-[rgb(30_30_42/0.32)] lg:hidden" onMouseDown={(e) => e.target === e.currentTarget && setDrawer(false)}>
            <aside className="anim-slide-in relative h-full w-[280px] max-w-[85vw] bg-sidebar shadow-[var(--shadow-pop)]" aria-label="Navigation" onClick={(e) => (e.target as HTMLElement).closest('a') && setDrawer(false)}>
              <button onClick={() => setDrawer(false)} aria-label="Close navigation" className="absolute top-3 right-3 flex h-8 w-8 items-center justify-center rounded-full text-ink-4 hover:bg-fill"><IconX size={16} /></button>
              {sidebar}
            </aside>
          </div>
        )}

        <div className="flex min-w-0 flex-1 flex-col">
          <header className="sticky top-0 z-30 flex h-14 items-center gap-2 border-b border-line bg-surface/95 px-3 backdrop-blur-[2px] sm:gap-3 sm:px-6">
            <button onClick={() => setDrawer(true)} aria-label="Open navigation" className="flex h-9 w-9 items-center justify-center rounded-full text-ink-3 hover:bg-fill lg:hidden"><IconMenu size={18} /></button>
            <div className="min-w-0 flex-1">
              {sim.data && (
                <div className="flex items-center gap-1.5 truncate text-sm text-ink-3" title="The demo runs on a simulated clock.">
                  <IconClock size={15} className="shrink-0 text-ink-4" />
                  <span className="truncate"><span className="hidden sm:inline">Simulated time · </span>{fullDateTime(sim.data.now)}</span>
                </div>
              )}
            </div>
            {guideHidden && !sandbox && (
              <button onClick={() => dispatch(setGuideHidden(false))} className="hidden h-8 items-center gap-1.5 rounded-full px-3 text-sm text-ink-3 hover:bg-fill hover:text-ink sm:inline-flex">
                <IconCompass size={15} /> Guided demo
              </button>
            )}
            <button
              onClick={() => dispatch(toggleSim())}
              aria-expanded={simOpen}
              className={clsx('inline-flex h-8 items-center gap-1.5 rounded-full px-3 text-sm transition-colors', simOpen ? 'bg-ink text-white' : 'bg-fill text-ink-2 hover:bg-fill-strong')}
            >
              <IconFlask size={15} /> <span className="sr-only sm:not-sr-only">Simulation</span>
              {sim.data && <span className={clsx('tabular', simOpen ? 'text-white/70' : 'text-ink-4')}>{doneCount}/{sim.data.steps.length}</span>}
            </button>
            <PersonaMenu persona={persona} current={current} onPick={(id) => dispatch(setPersona(id))} />
          </header>

          <main className="mx-auto w-full max-w-[1120px] flex-1 px-4 pt-8 pb-36 sm:px-8">
            {ready && <Outlet />}
          </main>
        </div>
      </div>

      {ready && !sandbox && !guideHidden && <Guide />}
      {simOpen && <SimulationPanel />}
      {intro.open && <Intro onClose={intro.hide} />}
    </div>
  )
}

/** Persistent, quiet disclosure. Always visible, never the loudest thing on the screen. */
function Disclosure({ sandbox }: { sandbox: boolean }) {
  return (
    <div className="flex min-h-7 items-center justify-center gap-1.5 border-b border-line bg-sidebar px-3 py-1 text-center text-2xs text-ink-3">
      <IconFlask size={12} className="shrink-0 text-ink-4" />
      <span>
        Independent prototype built for Mercury • {sandbox ? 'Read-only data from Mercury’s sandbox (test environment)' : 'Simulated data'}
        <span className="hidden text-ink-4 md:inline"> · Not affiliated with or endorsed by Mercury. No real money moves.</span>
      </span>
    </div>
  )
}

const roleLabel = (p: Persona) => (p.interface === 'ops' ? (p.role === 'ops_lead' ? 'Incident lead' : 'Ops agent') : p.role === 'admin' ? 'Admin' : titleRole(p.role))
const titleRole = (r: string) => r.charAt(0).toUpperCase() + r.slice(1).replace(/_/g, ' ')

function PersonaMenu({ persona, current, onPick }: { persona: string; current?: Persona; onPick: (id: string) => void }) {
  const personas = usePersonasQuery()
  const all = personas.data ?? []
  const groups: [string, Persona[]][] = [
    ['Business customers', all.filter((p) => p.interface === 'customer' && p.orgId !== 'mercury-sandbox')],
    ['Imported from Mercury’s sandbox (read-only)', all.filter((p) => p.orgId === 'mercury-sandbox')],
    ['Mercury operations', all.filter((p) => p.interface === 'ops')],
  ]
  return (
    <Menu
      label="Switch persona"
      width={320}
      trigger={({ open, toggle }) => (
        <button onClick={toggle} aria-expanded={open} aria-haspopup="menu" aria-label={`Viewing as ${current?.name ?? ''}. Switch persona`} className="flex h-9 items-center gap-2 rounded-full py-1 pr-2 pl-1 hover:bg-fill">
          <Avatar name={current?.name ?? '?'} size={28} tone={current?.interface === 'ops' ? 'ink' : 'accent'} />
          <span className="hidden min-w-0 text-left leading-tight md:block">
            <span className="block max-w-[160px] truncate text-sm text-ink">{current?.name ?? ' '}</span>
            <span className="block max-w-[160px] truncate text-2xs text-ink-4">{current ? (current.interface === 'ops' ? roleLabel(current) : current.orgName) : ' '}</span>
          </span>
          <IconChevronDown size={14} className="text-ink-4" />
        </button>
      )}
    >
      {(close) => (
        <>
          <div className="px-2.5 pt-1.5 pb-2 text-xs text-ink-4">Switch persona to see the same incident from another seat. Each one sees only what their role allows.</div>
          {groups.filter(([, ps]) => ps.length).map(([label, ps]) => (
            <div key={label} className="border-t border-line pt-1 pb-1 first:border-0">
              <MenuLabel>{label}</MenuLabel>
              {ps.map((p) => (
                <MenuItem key={p.id} active={p.id === persona} hint={p.interface === 'ops' ? roleLabel(p) : `${p.orgName} · ${roleLabel(p)}`} onSelect={() => { onPick(p.id); close() }}>
                  {p.name}
                </MenuItem>
              ))}
            </div>
          ))}
        </>
      )}
    </Menu>
  )
}
