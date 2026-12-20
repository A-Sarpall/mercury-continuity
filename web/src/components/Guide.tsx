import { useState } from 'react'
import { useRunStepMutation, useSimulationQuery } from '../app/api'
import { setGuideHidden, switchTo } from '../app/session'
import { useAppDispatch, usePersona } from '../app/store'
import { IconPlay, IconX } from './icons'
import SendPayment from './SendPayment'
import { Button, ErrorNote } from './ui'

// The persona whose story the guided demo follows.
const LEAD = 'halcyon-priya'

/** What the guide adds after each completed step, keyed by that step. */
const after: Record<string, string> = {
  outage: 'Halcyon’s $48,250.00 wire to Kestrel Machining is now stuck. The overview answers the five questions a founder asks first.',
  intl_delay: 'Delays become “confirmed” only once a payment misses its expected delivery. Until then they are shown as at risk.',
  drawdown_cancelled: 'Thursday’s payroll for 38 employees no longer has a way to arrive. This is the moment people send a second payment.',
  manual_replacement:
    'Next, Halcyon re-sends the stuck Kestrel invoice by ACH. Try it yourself first: Continuity checks the payment before any money moves.',
  duplicate_request:
    'Continuity flagged both pairs for review, with the evidence behind each score. Nothing is cancelled automatically: confirm the Kestrel pair, and Mercury learns which payment to stop.',
  partial_restoration:
    'Before the backlog runs, Mercury operations can stop the original Kestrel wire, but only because the customer confirmed the pair, and never the replacement.',
  full_restoration:
    'The incident is resolved. If nobody stopped the original wire, both Kestrel payments settled and the checklist now asks for a refund instead.',
  customer_recovery: 'Every recovery step is done or no longer needed. Reset to replay it, or explore any persona.',
}

/**
 * A guided path through the eight simulation steps, for a first-time visitor.
 * It uses the same mutations as the Simulation panel; it adds no state of its own beyond "hidden".
 */
export default function Guide() {
  const persona = usePersona()
  const dispatch = useAppDispatch()
  const sim = useSimulationQuery()
  const [runStep, run] = useRunStepMutation()
  const [trying, setTrying] = useState(false)
  if (!sim.data) return null

  const steps = sim.data.steps
  const done = steps.filter((s) => s.done)
  const last = done.at(-1)
  const next = steps.find((s) => !s.done)

  const go = (who: string, path: string) => dispatch(switchTo({ persona: who, path }))
  const runNext = () => next && runStep(next.key)

  return (
    <section aria-label="Guided demo" className="mb-5 rounded-xl border border-accent/20 bg-accent-soft/60 px-4 py-3">
      <div className="flex items-start gap-3">
        <div className="min-w-0 flex-1">
          <div className="text-2xs font-semibold uppercase tracking-wide text-accent">
            Guided demo · {last ? `step ${done.length} of ${steps.length}: ${last.title}` : 'about 90 seconds'}
          </div>
          {!last ? (
            <p className="mt-1 text-sm leading-relaxed text-ink-2">
              It’s Tuesday, Dec 8, 2026. Halcyon Robotics banks with Mercury through Choice Financial Group, a partner bank whose
              payment processing is about to stop. Continuity shows a business which payments an outage affected, what it needs to do,
              and how to recover <strong className="font-semibold text-ink">without paying anyone twice</strong>.
            </p>
          ) : (
            <p className="mt-1 text-sm leading-relaxed text-ink-2">
              {last.description} <span className="text-ink">{after[last.key]}</span>
            </p>
          )}
          <div className="mt-2.5 flex flex-wrap items-center gap-2">
            {last?.key === 'manual_replacement' && (
              <Button variant="primary" size="sm" onClick={() => { if (persona !== LEAD) go(LEAD, '/overview'); setTrying(true) }}>
                Try re-sending the Kestrel invoice
              </Button>
            )}
            {last?.key === 'duplicate_request' && (
              <Button variant="primary" size="sm" onClick={() => go(LEAD, '/duplicates')}>Review the flagged duplicates</Button>
            )}
            {last?.key === 'partial_restoration' && (
              <Button variant="primary" size="sm" onClick={() => go('ops-jordan', '/ops/customers/halcyon')}>Act as Mercury operations</Button>
            )}
            {last?.key === 'full_restoration' && persona !== 'ops-jordan' && (
              <Button variant="primary" size="sm" onClick={() => go('ops-jordan', '/ops')}>See Mercury’s operations view</Button>
            )}
            {last?.key === 'customer_recovery' && (
              <Button variant="primary" size="sm" onClick={() => go(LEAD, '/recovery')}>See the finished checklist</Button>
            )}
            {next && (
              <Button
                variant={last && ['manual_replacement', 'duplicate_request', 'partial_restoration', 'full_restoration'].includes(last.key) ? 'secondary' : 'primary'}
                size="sm"
                disabled={run.isLoading}
                onClick={runNext}
              >
                <IconPlay size={12} /> {run.isLoading ? 'Running…' : !last ? 'Start the outage' : `Next: ${next.title}`}
              </Button>
            )}
          </div>
          {run.error && <div className="mt-2"><ErrorNote error={run.error} /></div>}
        </div>
        <Button variant="ghost" size="sm" onClick={() => dispatch(setGuideHidden(true))} aria-label="Hide the guided demo" title="Hide (the Simulation menu still has every step)">
          <IconX size={14} />
        </Button>
      </div>
      {trying && (
        <SendPayment
          initial={{ counterpartyName: 'Kestrel Machining Co.', amount: '48,250.00', rail: 'ach', memo: 'INV-2231 chassis parts (wire delayed)' }}
          onClose={() => setTrying(false)}
        />
      )}
    </section>
  )
}
