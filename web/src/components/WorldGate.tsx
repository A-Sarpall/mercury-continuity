import { useEffect, useState, type ReactNode } from 'react'
import { API_BASE, createWorld, PUBLIC_DEMO, worldId } from '../app/world'
import { IntroContent, Walkthrough } from './Intro'
import { WALKTHROUGH_URL } from '../lib/intro'
import { Button } from './ui'

/**
 * Hosted demo only: wake the (free-tier, sleeping) API and make sure this visitor has a private
 * world before rendering the app. While it wakes, the visitor reads what the demo is about (and can
 * watch the walkthrough, if one is configured) instead of staring at a spinner. Locally it renders
 * children at once.
 */
export default function WorldGate({ children }: { children: ReactNode }) {
  const [ready, setReady] = useState(!PUBLIC_DEMO)
  const [slow, setSlow] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [attempt, setAttempt] = useState(0)

  useEffect(() => {
    if (!PUBLIC_DEMO) return
    let live = true
    const timer = setTimeout(() => live && setSlow(true), 1200)
    ;(async () => {
      try {
        // Health never touches the database; it only wakes the server.
        await fetch(`${API_BASE}/health`).catch(() => undefined)
        if (!worldId()) await createWorld()
        if (live) setReady(true)
      } catch (e) {
        if (live) setError(e instanceof Error ? e.message : 'The demo server could not be reached.')
      } finally {
        clearTimeout(timer)
      }
    })()
    return () => {
      live = false
      clearTimeout(timer)
    }
  }, [attempt])

  if (ready) return <>{children}</>
  return (
    <div className="flex min-h-screen flex-col bg-tint">
      <div className="flex min-h-12 items-center bg-banner px-4 py-2 text-sm text-white sm:min-h-14 sm:px-5 sm:text-base">
        Independent prototype built for Mercury • Simulated data
        <span className="hidden text-sm text-[#b4b7c8] md:inline">&nbsp;· Not affiliated with or endorsed by Mercury.</span>
      </div>
      <div className="flex flex-1 items-start justify-center p-4 pt-[8vh] sm:p-6 sm:pt-[10vh]">
        <div className="anim-rise w-full max-w-[640px] rounded-[var(--radius-panel)] bg-surface p-6 shadow-[var(--shadow-raised)] sm:p-8">
          <div className="text-sm text-ink-4">Continuity</div>
          <h1 className="mt-1 text-2xl font-normal tracking-[-0.015em] text-ink">Payment-incident recovery for business banking</h1>
          <div className="mt-6"><IntroContent /></div>
          {WALKTHROUGH_URL && <div className="mt-6"><Walkthrough /></div>}
          <div className="mt-7 border-t border-line pt-5">
            {error ? (
              <div className="flex flex-wrap items-center gap-3">
                <p className="flex-1 text-sm text-bad">{error}</p>
                <Button onClick={() => { setError(null); setAttempt((n) => n + 1) }}>Try again</Button>
              </div>
            ) : (
              <div className="flex items-center gap-4" role="status">
                <div className="h-1 w-24 shrink-0 overflow-hidden rounded-full bg-fill">
                  <div className="h-full w-1/3 animate-[slide_1.2s_ease-in-out_infinite] rounded-full bg-accent" />
                </div>
                <p className="text-sm text-ink-3">
                  {slow
                    ? 'Waking the demo server. It runs on free hosting that sleeps when idle, so this can take up to a minute. You’ll get your own private copy of the simulation.'
                    : 'Preparing your private copy of the simulation…'}
                </p>
              </div>
            )}
          </div>
        </div>
      </div>
    </div>
  )
}
