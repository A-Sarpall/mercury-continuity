import clsx from 'clsx'
import { useState } from 'react'
import { errorMessage, useResetMutation, useRunStepMutation, useSimulationQuery } from '../app/api'
import { toggleSim } from '../app/session'
import { useAppDispatch } from '../app/store'
import type { StepLogEntry } from '../lib/types'
import { IconCheck, IconPlay, IconReset } from './icons'
import { Button, ErrorNote, SlideOver } from './ui'

const outcomeTone: Record<string, string> = {
  applied: 'text-ok',
  partially_applied: 'text-ok',
  duplicate_delivery: 'text-info',
  deferred: 'text-warn',
  stale: 'text-ink-3',
  quarantined: 'text-bad',
}

export default function SimulationPanel() {
  const dispatch = useAppDispatch()
  const sim = useSimulationQuery()
  const [runStep, run] = useRunStepMutation()
  const [reset, resetState] = useResetMutation()
  const [log, setLog] = useState<{ step: string; entries: StepLogEntry[] }[]>([])
  const [confirmReset, setConfirmReset] = useState(false)

  const next = sim.data?.steps.find((s) => !s.done)

  async function runNext() {
    if (!next) return
    const res = await runStep(next.key)
    if ('data' in res && res.data) setLog((l) => [{ step: next.title, entries: res.data.log }, ...l])
  }

  async function doReset() {
    await reset()
    setLog([])
    setConfirmReset(false)
  }

  return (
    <SlideOver
      label="Simulation panel"
      title="Simulation"
      subtitle="Replays the Dec 8–14, 2026 disruption against synthetic customers"
      onClose={() => dispatch(toggleSim(false))}
      footer={
        <div className="flex items-center gap-2">
          <Button variant="primary" className="flex-1" disabled={!next || run.isLoading} onClick={runNext}>
            <IconPlay size={12} /> {run.isLoading ? 'Running…' : next ? `Run: ${next.title}` : 'Scenario complete'}
          </Button>
          {confirmReset ? (
            <>
              <Button variant="ghost" onClick={() => setConfirmReset(false)}>Keep</Button>
              <Button variant="danger" onClick={doReset} disabled={resetState.isLoading}>{resetState.isLoading ? 'Resetting…' : 'Confirm reset'}</Button>
            </>
          ) : (
            <Button onClick={() => setConfirmReset(true)} title="Restore the synthetic world to its starting state"><IconReset size={14} /> Reset</Button>
          )}
        </div>
      }
    >
      <ol className="px-5 py-4">
        {sim.data?.steps.map((s, i) => {
          const isNext = s.key === next?.key
          return (
            <li key={s.key} className="relative flex gap-3 pb-4 last:pb-0">
              <div className="flex flex-col items-center">
                <span className={clsx('tabular flex h-6 w-6 shrink-0 items-center justify-center rounded-full text-2xs', s.done ? 'bg-accent-soft text-accent' : isNext ? 'bg-accent text-white' : 'bg-fill text-ink-4')}>
                  {s.done ? <IconCheck size={13} /> : i + 1}
                </span>
                {i < (sim.data?.steps.length ?? 0) - 1 && <span className={clsx('mt-1 w-px flex-1', s.done ? 'bg-accent/30' : 'bg-line')} />}
              </div>
              <div className={clsx('min-w-0 pt-0.5', !s.done && !isNext && 'opacity-55')}>
                <div className="text-sm text-ink">{s.title}</div>
                <div className="text-2xs text-ink-4">{s.clock}</div>
                {(isNext || s.done) && <p className="mt-1 text-xs leading-[18px] text-ink-3">{s.description}</p>}
              </div>
            </li>
          )
        })}
      </ol>

      {(run.error || resetState.error) && <div className="px-5 pb-3"><ErrorNote error={run.error ?? resetState.error} /></div>}

      {log.length > 0 && (
        <div className="border-t border-line px-5 py-4">
          <div className="mb-2 text-xs text-ink-4">What the system did</div>
          {log.map((l, i) => (
            <div key={i} className="mb-3">
              <div className="mb-1 text-xs text-ink-2">{l.step}</div>
              <ul className="space-y-1.5">
                {l.entries.map((e, j) => (
                  <li key={j} className="text-xs leading-[18px] text-ink-3">
                    {e.kind === 'event' ? (
                      <span>
                        <span className="font-mono text-2xs text-ink-4">webhook </span>
                        {e.text}{' '}
                        <span className={clsx(outcomeTone[e.outcome ?? ''] ?? 'text-ink-3')}>→ {e.outcome?.replace('_', ' ')}</span>
                        {e.detail && <span className="block text-2xs text-ink-4">{e.detail}</span>}
                      </span>
                    ) : (
                      e.text
                    )}
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </div>
      )}
      {run.error && <span className="sr-only">{errorMessage(run.error)}</span>}
    </SlideOver>
  )
}
