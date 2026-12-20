import { useEffect, useState, type ReactNode } from 'react'
import { API_BASE, createWorld, PUBLIC_DEMO, worldId } from '../app/world'
import { Button } from './ui'

/**
 * Hosted demo only: wake the (free-tier, sleeping) API and make sure this visitor
 * has a private world before rendering the app. Locally it renders children at once.
 */
export default function WorldGate({ children }: { children: ReactNode }) {
  const [ready, setReady] = useState(!PUBLIC_DEMO)
  const [slow, setSlow] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [attempt, setAttempt] = useState(0)

  useEffect(() => {
    if (!PUBLIC_DEMO) return
    let live = true
    const timer = setTimeout(() => live && setSlow(true), 1500)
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
    <div className="flex min-h-screen items-center justify-center bg-canvas p-6">
      <div className="w-full max-w-md rounded-xl border border-line bg-surface p-6 text-center">
        <div className="text-sm font-semibold text-ink">Continuity</div>
        <p className="mt-1 text-xs text-ink-4">Independent prototype. Not affiliated with Mercury. All data is simulated.</p>
        {error ? (
          <>
            <p className="mt-5 text-sm text-bad">{error}</p>
            <Button className="mt-4" onClick={() => { setError(null); setAttempt((n) => n + 1) }}>Try again</Button>
          </>
        ) : (
          <>
            <div className="mx-auto mt-6 h-1 w-40 overflow-hidden rounded-full bg-muted-soft">
              <div className="h-full w-1/3 animate-[slide_1.2s_ease-in-out_infinite] rounded-full bg-accent" />
            </div>
            <p className="mt-4 text-sm text-ink-2">{slow ? 'Waking the demo server…' : 'Preparing your demo…'}</p>
            {slow && (
              <p className="mt-1 text-xs leading-relaxed text-ink-4">
                It runs on free hosting that sleeps when idle, so the first visit can take up to a minute. You'll get your own
                private copy of the simulation.
              </p>
            )}
          </>
        )}
      </div>
    </div>
  )
}
