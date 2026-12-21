import clsx from 'clsx'
import { useState } from 'react'
import { useRunStepMutation, useSimulationQuery } from '../app/api'
import { setGuideHidden, switchTo } from '../app/session'
import { useAppDispatch, usePersona } from '../app/store'
import { IconChevronDown, IconChevronUp, IconCompass, IconPlay, IconX } from './icons'
import SendPayment from './SendPayment'
import { Button, ErrorNote } from './ui'

// The persona whose story the guided demo follows.
const LEAD = 'halcyon-priya'
const COLLAPSE_KEY = 'continuity.guideCollapsed'

/** What the guide points at after each completed step, keyed by that step. */
const after: Record<string, string> = {
  outage: 'Halcyon’s $48,250.00 wire to Kestrel Machining is now stuck. Home answers the five questions a founder asks first.',
  intl_delay: 'A delay becomes “confirmed” only once a payment misses its expected delivery. Until then it is shown as an estimate.',
  drawdown_cancelled: 'Thursday’s payroll for 38 employees no longer has a way to arrive. This is the moment people send a second payment.',
  manual_replacement: 'Halcyon is about to re-send the stuck Kestrel invoice by ACH. Try it yourself: Continuity checks the payment before any money moves.',
  duplicate_request: 'Continuity flagged both pairs, with the evidence behind each score. Nothing is cancelled automatically: confirm the Kestrel pair so Mercury knows which payment to stop.',
  partial_restoration: 'Before the backlog runs, Mercury operations can stop the original Kestrel wire, but only because the customer confirmed the pair, and never the replacement.',
  full_restoration: 'The incident is resolved. If nobody stopped the original wire, both Kestrel payments settled and the checklist now asks for a refund instead.',
  customer_recovery: 'Every recovery step is done or no longer needed. Reset from Simulation to replay it, or switch persona to explore.',
}

/**
 * A compact walkthrough of the eight simulation steps that floats over the product, bottom right,
 * and collapses to a pill. It uses the same mutations as the Simulation panel and adds no state of
 * its own beyond "collapsed" and "hidden".
 */
export default function Guide() {
  const persona = usePersona()
  const dispatch = useAppDispatch()
  const sim = useSimulationQuery()
  const [runStep, run] = useRunStepMutation()
  const [trying, setTrying] = useState(false)
  // Starts expanded, except on phones, where it would cover half the screen.
  const [collapsed, setCollapsedState] = useState(() => localStorage.getItem(COLLAPSE_KEY) === '1' || (localStorage.getItem(COLLAPSE_KEY) === null && window.innerWidth < 640))
  const setCollapsed = (v: boolean) => { setCollapsedState(v); localStorage.setItem(COLLAPSE_KEY, v ? '1' : '0') }
  if (!sim.data) return null

  const steps = sim.data.steps
  const done = steps.filter((s) => s.done)
  const last = done.at(-1)
  const next = steps.find((s) => !s.done)
  const go = (who: string, path: string) => dispatch(switchTo({ persona: who, path }))
  const runNext = () => next && runStep(next.key)
  const actionFirst = !!last && ['manual_replacement', 'duplicate_request', 'partial_restoration', 'full_restoration'].includes(last.key)

  const progress = (
    <div className="flex gap-1" aria-hidden>
      {steps.map((s) => <span key={s.key} className={clsx('h-1 flex-1 rounded-full transition-colors duration-300', s.done ? 'bg-accent' : 'bg-fill-strong')} />)}
    </div>
  )

  return (
    <>
      {collapsed ? (
        <button
          onClick={() => setCollapsed(false)}
          aria-label={`Show the guided demo, step ${done.length} of ${steps.length}`}
          className="anim-rise fixed right-4 bottom-4 z-30 flex h-10 items-center gap-2.5 rounded-full bg-surface pr-4 pl-3 text-sm text-ink shadow-[var(--shadow-pop)] hover:bg-sidebar"
        >
          <IconCompass size={16} className="text-accent" />
          Guided demo
          <span className="tabular text-ink-4">{done.length}/{steps.length}</span>
          <IconChevronUp size={14} className="text-ink-4" />
        </button>
      ) : (
        <section
          aria-label="Guided demo"
          className="anim-rise fixed inset-x-0 bottom-0 z-30 rounded-t-[var(--radius-panel)] bg-surface shadow-[var(--shadow-pop)] sm:inset-x-auto sm:right-4 sm:bottom-4 sm:w-[384px] sm:rounded-[var(--radius-panel)]"
        >
          <div className="flex items-center gap-2 px-4 pt-3">
            <IconCompass size={15} className="text-accent" />
            <span className="text-xs text-ink-3">Guided demo</span>
            <span className="tabular text-xs text-ink-4">· {last ? `Step ${done.length} of ${steps.length}` : 'about 90 seconds'}</span>
            <span className="flex-1" />
            <button onClick={() => setCollapsed(true)} aria-label="Collapse the guided demo" className="flex h-7 w-7 items-center justify-center rounded-full text-ink-4 hover:bg-fill hover:text-ink"><IconChevronDown size={15} /></button>
            <button onClick={() => dispatch(setGuideHidden(true))} aria-label="Hide the guided demo" title="Hide (Simulation still has every step)" className="-mr-1.5 flex h-7 w-7 items-center justify-center rounded-full text-ink-4 hover:bg-fill hover:text-ink"><IconX size={14} /></button>
          </div>
          <div className="px-4 pt-2.5">{progress}</div>

          <div key={last?.key ?? 'start'} className="anim-fade px-4 pt-3 pb-4">
            {last && <div className="text-2xs text-ink-4">{last.clock}</div>}
            <h2 className="mt-0.5 text-md text-ink">{last ? last.title : 'A partner bank stops processing payments'}</h2>
            <p className="mt-1 text-sm leading-[21px] text-ink-3">
              {last ? after[last.key] : 'It’s Dec 8, 2026. Halcyon Robotics banks with Mercury through Choice Financial Group. You’ll follow its CFO, then Mercury operations, through the next six days.'}
            </p>
            {last && (
              <details className="group mt-1.5">
                <summary className="cursor-pointer list-none text-2xs text-ink-4 hover:text-ink-2 [&::-webkit-details-marker]:hidden">What just happened <span className="inline-block transition-transform group-open:rotate-180">▾</span></summary>
                <p className="mt-1 text-xs leading-[18px] text-ink-4">{last.description}</p>
              </details>
            )}
            <div className="mt-3 flex flex-wrap items-center gap-2">
              {last?.key === 'manual_replacement' && (
                <Button variant="primary" size="sm" onClick={() => { if (persona !== LEAD) go(LEAD, '/overview'); setTrying(true) }}>Try re-sending the Kestrel invoice</Button>
              )}
              {last?.key === 'duplicate_request' && <Button variant="primary" size="sm" onClick={() => go(LEAD, '/duplicates')}>Review the flagged duplicates</Button>}
              {last?.key === 'partial_restoration' && <Button variant="primary" size="sm" onClick={() => go('ops-jordan', '/ops/customers/halcyon')}>Act as Mercury operations</Button>}
              {last?.key === 'full_restoration' && persona !== 'ops-jordan' && <Button variant="primary" size="sm" onClick={() => go('ops-jordan', '/ops')}>See Mercury’s operations view</Button>}
              {last?.key === 'customer_recovery' && <Button variant="primary" size="sm" onClick={() => go(LEAD, '/recovery')}>See the finished checklist</Button>}
              {next && (
                <Button variant={actionFirst ? 'secondary' : 'primary'} size="sm" disabled={run.isLoading} onClick={runNext}>
                  <IconPlay size={11} /> {run.isLoading ? 'Running…' : !last ? 'Start the outage' : `Next: ${next.title}`}
                </Button>
              )}
            </div>
            {run.error && <div className="mt-2"><ErrorNote error={run.error} /></div>}
          </div>
        </section>
      )}
      {trying && (
        <SendPayment
          initial={{ counterpartyName: 'Kestrel Machining Co.', amount: '48,250.00', rail: 'ach', memo: 'INV-2231 chassis parts (wire delayed)' }}
          onClose={() => setTrying(false)}
        />
      )}
    </>
  )
}
