import clsx from 'clsx'
import { useEffect, useRef, useState, type ComponentType } from 'react'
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
  IconHistory, IconHome, IconInbox, IconInfo, IconList, IconMenu, IconSearch, IconTransfer, IconWebhook, IconX,
} from './icons'
import Intro from './Intro'
import { useIntro } from '../lib/intro'
import SendPayment from './SendPayment'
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
  const [query, setQuery] = useState('')
  const [sending, setSending] = useState(false)
  const scroller = useRef<HTMLDivElement>(null)
  // The page scrolls inside the main column; start each page at the top.
  useEffect(() => { scroller.current?.scrollTo(0, 0) }, [location.pathname])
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
      <div className="flex h-14 shrink-0 items-center gap-2.5 px-3.5">
        <Avatar name={isOps ? 'Operations' : current?.orgName ?? ''} size={24} tone={isOps ? 'ink' : 'muted'} />
        <span className="min-w-0 flex-1 truncate text-base text-ink">{isOps ? 'Operations' : current?.orgName ?? ' '}</span>
        {isOps && <span className="rounded-[5px] bg-ink px-1.5 py-px text-2xs text-white">Internal</span>}
      </div>
      <nav className="flex-1 overflow-y-auto px-2 pt-1" aria-label="Primary">
        {nav.map((g, gi) => (
          <div key={gi} className={clsx(gi > 0 && 'mt-3 border-t border-hairline pt-3')}>
            {g.label && <div className="px-2 pb-2 text-xs text-ink-4">{g.label}</div>}
            <div className="space-y-1.5">
              {g.items.map((n) => (
                <NavLink
                  key={n.to}
                  to={n.to}
                  end={n.end}
                  className={({ isActive }) =>
                    clsx(
                      'flex h-[30px] items-center gap-2.5 rounded-[var(--radius-control)] px-2 text-base transition-colors duration-100',
                      isActive ? 'bg-[rgb(112_115_147/0.1)] text-ink' : 'text-ink-3 hover:bg-[rgb(112_115_147/0.06)] hover:text-ink',
                    )
                  }
                >
                  {({ isActive }) => (
                    <>
                      <span className={isActive ? 'text-ink' : 'text-ink-4'}><n.icon size={16} /></span>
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
      <div className="space-y-1 border-t border-hairline p-2">
        <button onClick={() => intro.show()} className="flex h-[30px] w-full items-center gap-2.5 rounded-[var(--radius-control)] px-2 text-sm text-ink-3 hover:bg-[rgb(112_115_147/0.06)]">
          <IconInfo size={16} /> About this prototype
        </button>
        <a href={REPO_URL} target="_blank" rel="noreferrer" className="flex h-[30px] w-full items-center gap-2.5 rounded-[var(--radius-control)] px-2 text-sm text-ink-3 hover:bg-[rgb(112_115_147/0.06)]">
          <IconCode size={16} /> Source code
        </a>
        <p className="px-2 pt-1 text-2xs leading-4 text-ink-4 2xl:hidden">Not affiliated with or endorsed by Mercury. No real money moves.</p>
      </div>
    </div>
  )

  return (
    <div className={clsx('flex h-dvh flex-col overflow-hidden', isOps ? 'density-compact' : 'density-comfortable')}>
      {/* Demo machinery lives in the dark banner; everything below it is the product. */}
      <header className="flex min-h-12 shrink-0 items-center gap-2 bg-banner px-3 py-2 text-white sm:min-h-14 sm:gap-3 sm:px-5">
        <span className="hidden h-7 w-7 shrink-0 items-center justify-center rounded-full border border-white/25 sm:flex"><IconFlask size={14} /></span>
        <div className="min-w-0 flex-1 leading-snug">
          <span className="text-xs sm:text-base">Independent prototype built for Mercury • {sandbox ? 'Read-only data from Mercury’s sandbox' : 'Simulated data'}</span>
          <span className="hidden text-sm text-[#b4b7c8] 2xl:inline"> · Not affiliated with or endorsed by Mercury. No real money moves.</span>
          <button onClick={() => intro.show()} className="ml-3 hidden text-sm text-[#dddde5] underline decoration-white/40 underline-offset-4 hover:text-white xl:inline">About this prototype</button>
        </div>
        {sim.data && (
          <span className="hidden shrink-0 items-center gap-1.5 text-sm text-[#dddde5] xl:inline-flex" title="The demo runs on a simulated clock.">
            <IconClock size={15} className="opacity-70" /> {fullDateTime(sim.data.now)}
          </span>
        )}
        <button
          onClick={() => dispatch(toggleSim())}
          aria-expanded={simOpen}
          className={clsx('inline-flex h-8 shrink-0 items-center gap-1.5 rounded-full px-3 text-sm transition-colors', simOpen ? 'bg-white text-ink' : 'bg-[rgb(180_183_200/0.12)] text-[#dddde5] hover:bg-[rgb(180_183_200/0.2)]')}
        >
          <IconFlask size={15} /> <span className="sr-only sm:not-sr-only">Simulation</span>
          {sim.data && <span className={clsx('tabular', simOpen ? 'text-ink-4' : 'text-[#9d9da8]')}>{doneCount}/{sim.data.steps.length}</span>}
        </button>
        <PersonaMenu persona={persona} current={current} onPick={(id) => dispatch(setPersona(id))} />
        {guideHidden && !sandbox && (
          <button onClick={() => dispatch(setGuideHidden(false))} className="hidden h-8 shrink-0 items-center gap-1.5 rounded-full bg-accent px-3.5 text-sm text-white hover:bg-accent-hover sm:inline-flex">
            <IconCompass size={15} /> Guided demo
          </button>
        )}
      </header>

      <div className="flex min-h-0 flex-1">
        <aside className="hidden w-[220px] shrink-0 border-r border-[rgb(112_115_147/0.1)] bg-sidebar lg:block">{sidebar}</aside>

        {drawer && (
          <div className="anim-fade fixed inset-0 z-50 bg-[rgb(30_30_42/0.32)] lg:hidden" onMouseDown={(e) => e.target === e.currentTarget && setDrawer(false)}>
            <aside className="anim-slide-in relative h-full w-[280px] max-w-[85vw] bg-sidebar shadow-[var(--shadow-pop)]" aria-label="Navigation" onClick={(e) => (e.target as HTMLElement).closest('a') && setDrawer(false)}>
              <button onClick={() => setDrawer(false)} aria-label="Close navigation" className="absolute top-3 right-3 flex h-8 w-8 items-center justify-center rounded-full text-ink-4 hover:bg-fill"><IconX size={16} /></button>
              {sidebar}
            </aside>
          </div>
        )}

        <div ref={scroller} className="flex min-w-0 flex-1 flex-col overflow-y-auto">
          <div className="sticky top-0 z-30 flex h-12 shrink-0 items-center gap-1 bg-surface/95 px-2 backdrop-blur-[2px] sm:px-5">
            <button onClick={() => setDrawer(true)} aria-label="Open navigation" className="flex h-9 w-9 items-center justify-center rounded-full text-ink-3 hover:bg-fill lg:hidden"><IconMenu size={18} /></button>
            <form
              role="search"
              className="flex h-8 min-w-0 flex-1 items-center gap-2 rounded-full px-2.5 text-ink-2 focus-within:bg-fill sm:max-w-[360px]"
              onSubmit={(e) => {
                e.preventDefault()
                const q = query.trim()
                navigate(isOps ? `/ops/customers${q ? `?q=${encodeURIComponent(q)}` : ''}` : `/transactions${q ? `?q=${encodeURIComponent(q)}` : ''}`)
                setQuery('')
              }}
            >
              <IconSearch size={15} className="shrink-0 text-ink-3" />
              <input
                aria-label="Search for anything"
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder="Search for anything"
                className="min-w-0 flex-1 bg-transparent text-base text-ink-2 placeholder:text-ink-2 focus:outline-none focus:placeholder:text-ink-5"
              />
            </form>
            <div className="hidden flex-1 sm:block" />
            {!isOps && !sandbox && current && (
              <button onClick={() => setSending(true)} className="inline-flex h-8 shrink-0 items-center gap-1.5 rounded-full px-3 text-base text-ink-2 hover:bg-fill">
                <IconTransfer size={16} className="text-ink-3" /> <span className="hidden sm:inline">Move money</span><span className="sr-only sm:hidden">Move money</span>
              </button>
            )}
            <span className="ml-1 shrink-0" title={current ? `${current.name} · ${current.interface === 'ops' ? roleLabel(current) : current.orgName}` : undefined}>
              <Avatar name={current?.name ?? '?'} size={32} tone={current?.interface === 'ops' ? 'ink' : 'accent'} />
            </span>
          </div>

          <main className="mx-auto w-full max-w-[1120px] flex-1 px-4 pt-6 pb-36 sm:px-8">
            {ready && <Outlet />}
          </main>
        </div>
      </div>

      {ready && !sandbox && !guideHidden && <Guide />}
      {simOpen && <SimulationPanel />}
      {intro.open && <Intro onClose={intro.hide} />}
      {sending && <SendPayment onClose={() => setSending(false)} />}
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
        <button onClick={toggle} aria-expanded={open} aria-haspopup="menu" aria-label={`Viewing as ${current?.name ?? ''}. Switch persona`} className="inline-flex h-8 shrink-0 items-center gap-1.5 rounded-full bg-[rgb(180_183_200/0.12)] px-3 text-sm text-[#dddde5] hover:bg-[rgb(180_183_200/0.2)]">
          <span className="sm:hidden">{current?.name.split(' ')[0] ?? ' '}</span>
          <span className="hidden max-w-[220px] truncate sm:inline">Viewing as {current?.name ?? ' '}</span>
          <IconChevronDown size={14} className="opacity-70" />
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
