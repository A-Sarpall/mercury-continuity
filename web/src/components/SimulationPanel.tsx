import clsx from 'clsx'
import { useState } from 'react'
import { errorMessage, useResetMutation, useRunStepMutation, useSimulationQuery } from '../app/api'
import { toggleSim } from '../app/session'
import { useAppDispatch } from '../app/store'
import type { StepLogEntry } from '../lib/types'
import { IconCheck, IconPlay, IconReset, IconX } from './icons'
import { Button, ErrorNote } from './ui'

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
    <aside className="fixed inset-y-0 right-0 z-30 flex w-full max-w-[400px] flex-col border-l border-line bg-surface shadow-[-8px_0_24px_rgba(28,29,41,0.06)]" aria-label="Simulation controls">
      <div className="flex items-center justify-between border-b border-line px-4 py-3">
        <div>
          <div className="text-sm font-semibold text-ink">Simulation</div>
          <div className="text-xs text-ink-4">Replays the Dec 2026 disruption against synthetic customers</div>
        </div>
        <Button variant="ghost" size="sm" onClick={() => dispatch(toggleSim(false))} aria-label="Close simulation panel"><IconX /></Button>
      </div>

      <div className="flex-1 overflow-y-auto">
        <ol className="px-4 py-3">
          {sim.data?.steps.map((s, i) => {
            const isNext = s.key === next?.key
            return (
              <li key={s.key} className="relative flex gap-3 pb-3 last:pb-0">
                <div className="flex flex-col items-center">
                  <span className={clsx('tabular flex h-6 w-6 shrink-0 items-center justify-center rounded-full text-2xs font-semibold', s.done ? 'bg-ok-soft text-ok' : isNext ? 'bg-accent text-white' : 'bg-muted-soft text-ink-4')}>
                    {s.done ? <IconCheck size={13} /> : i + 1}
                  </span>
                  {i < (sim.data?.steps.length ?? 0) - 1 && <span className="mt-1 w-px flex-1 bg-line" />}
                </div>
                <div className={clsx('min-w-0 pb-1', !s.done && !isNext && 'opacity-60')}>
                  <div className="text-sm font-medium text-ink">{s.title}</div>
                  <div className="text-2xs text-ink-4">{s.clock}</div>
                  {(isNext || s.done) && <p className="mt-1 text-xs leading-relaxed text-ink-3">{s.description}</p>}
                </div>
              </li>
            )
          })}
        </ol>

        {(run.error || resetState.error) && <div className="px-4"><ErrorNote error={run.error ?? resetState.error} /></div>}

        {log.length > 0 && (
          <div className="border-t border-line px-4 py-3">
            <div className="mb-2 text-2xs font-medium uppercase tracking-wide text-ink-4">What happened</div>
            {log.map((l, i) => (
              <div key={i} className="mb-3">
                <div className="mb-1 text-xs font-medium text-ink-2">{l.step}</div>
                <ul className="space-y-1.5">
                  {l.entries.map((e, j) => (
                    <li key={j} className="text-xs leading-relaxed text-ink-3">
                      {e.kind === 'event' ? (
                        <span>
                          <span className="font-mono text-2xs text-ink-4">webhook </span>
                          {e.text}{' '}
                          <span className={clsx('font-medium', outcomeTone[e.outcome ?? ''] ?? 'text-ink-3')}>→ {e.outcome?.replace('_', ' ')}</span>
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
      </div>

      <div className="flex items-center gap-2 border-t border-line p-3">
        <Button variant="primary" className="flex-1" disabled={!next || run.isLoading} onClick={runNext}>
          <IconPlay size={14} /> {run.isLoading ? 'Running…' : next ? `Run: ${next.title}` : 'Scenario complete'}
        </Button>
        {confirmReset ? (
          <Button variant="danger" onClick={doReset} disabled={resetState.isLoading}>{resetState.isLoading ? 'Resetting…' : 'Confirm reset'}</Button>
        ) : (
          <Button onClick={() => setConfirmReset(true)} title="Restore the synthetic world to its starting state"><IconReset size={14} /> Reset</Button>
        )}
      </div>
      {run.error && <span className="sr-only">{errorMessage(run.error)}</span>}
    </aside>
  )
}
