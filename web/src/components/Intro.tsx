import { useState, type ReactNode } from 'react'
import { useRunStepMutation, useSimulationQuery } from '../app/api'
import { setGuideHidden, switchTo } from '../app/session'
import { useAppDispatch } from '../app/store'
import { IconArrowRight, IconVideo } from './icons'
import { Button, Dialog } from './ui'
import { WALKTHROUGH_URL } from '../lib/intro'

/** The 30-second explanation: the disruption, the customer problem, what Continuity does, how to start. */
export function IntroContent() {
  return (
    <div className="space-y-4 text-base leading-[23px] text-ink-2">
      <Point label="What happened">
        On Dec 8, 2026, a vendor problem at Choice Financial Group, one of Mercury’s partner banks, stopped wires, wire drawdowns and
        checks for accounts held there. Payments were disrupted for about three days, drawdowns for six.
      </Point>
      <Point label="The customer problem">
        A status page speaks to every customer at once. Businesses had to work out which of their own payments were stuck, and the advice
        changed: send urgent payments by ACH, then, that evening, don’t send duplicates, because the original may still go through.
      </Point>
      <Point label="What Continuity does">
        It shows each business exactly which payments are affected and what to do next, checks every new payment against the ones still
        queued so the same bill isn’t paid twice, and gives Mercury operations a recovery queue.
      </Point>
    </div>
  )
}

function Point({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="grid gap-1 sm:grid-cols-[150px_minmax(0,1fr)] sm:gap-4">
      <div className="text-sm text-ink-4 sm:pt-px">{label}</div>
      <p>{children}</p>
    </div>
  )
}

/** The recorded walkthrough, if one is configured. Renders nothing otherwise. */
export function Walkthrough({ autoOpen = false }: { autoOpen?: boolean }) {
  const [open, setOpen] = useState(autoOpen)
  if (!WALKTHROUGH_URL) return null
  if (!open)
    return (
      <button onClick={() => setOpen(true)} className="inline-flex items-center gap-2 text-sm text-accent hover:text-accent-hover">
        <IconVideo size={16} /> Watch the recorded walkthrough
      </button>
    )
  const file = /\.(mp4|webm)(\?|$)/i.test(WALKTHROUGH_URL)
  return (
    <div className="aspect-video w-full overflow-hidden rounded-[var(--radius-card)] bg-ink">
      {file ? (
        <video src={WALKTHROUGH_URL} controls playsInline className="h-full w-full" />
      ) : (
        <iframe src={WALKTHROUGH_URL} title="Continuity walkthrough" allow="fullscreen; picture-in-picture" className="h-full w-full border-0" />
      )}
    </div>
  )
}

export default function Intro({ onClose }: { onClose: () => void }) {
  const dispatch = useAppDispatch()
  const sim = useSimulationQuery()
  const [runStep, run] = useRunStepMutation()
  const started = !!sim.data?.steps.some((s) => s.done)

  async function start() {
    dispatch(setGuideHidden(false))
    if (!started) {
      dispatch(switchTo({ persona: 'halcyon-priya', path: '/overview' }))
      await runStep('outage')
    }
    onClose()
  }

  return (
    <Dialog
      width={640}
      onClose={onClose}
      title="Payment-incident recovery for business banking"
      subtitle="Continuity · an independent prototype built for Mercury. Simulated companies and payments; not affiliated with or endorsed by Mercury."
      footer={
        <>
          <Button variant="secondary" onClick={onClose}>Explore on my own</Button>
          <Button variant="primary" disabled={run.isLoading} onClick={start}>
            {run.isLoading ? 'Starting…' : started ? 'Continue the guided demo' : 'Start the guided demo'} <IconArrowRight size={15} />
          </Button>
        </>
      }
    >
      <IntroContent />
      <div className="mt-5 flex flex-wrap items-center gap-x-5 gap-y-2 rounded-[var(--radius-card)] bg-sidebar px-4 py-3 text-sm text-ink-3">
        <span>The guided demo takes about 90 seconds: eight steps, as Halcyon Robotics’ CFO and then Mercury operations.</span>
        <Walkthrough />
      </div>
    </Dialog>
  )
}
