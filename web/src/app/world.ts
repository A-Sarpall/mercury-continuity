/*
  Public-demo worlds. In the hosted demo every visitor gets a private copy of the
  synthetic world (a server-issued id sent as X-Demo-World), so nobody can change
  anyone else's simulation. Locally (VITE_PUBLIC_DEMO unset) there is one shared
  world and none of this runs.
*/
export const API_BASE = import.meta.env.VITE_API_URL ?? '/api'
export const PUBLIC_DEMO = import.meta.env.VITE_PUBLIC_DEMO === '1'

const KEY = 'continuity.world'

export const worldId = (): string | null => (PUBLIC_DEMO ? localStorage.getItem(KEY) : null)

let pending: Promise<string> | null = null

/** Ask the server for a new world. Shared by concurrent callers; retries while a cold server wakes. */
export function createWorld(): Promise<string> {
  pending ??= (async () => {
    try {
      for (let attempt = 0; ; attempt++) {
        try {
          const res = await fetch(`${API_BASE}/worlds`, { method: 'POST' })
          if (res.ok) {
            const { worldId } = (await res.json()) as { worldId: string }
            localStorage.setItem(KEY, worldId)
            return worldId
          }
          if (res.status === 429) throw new Error('The demo is busy right now. Please try again in a minute.')
          if (res.status < 500 || attempt >= 6) throw new Error(`The demo server answered ${res.status}.`)
        } catch (e) {
          // Network errors while a free-tier server is waking up: keep trying for about two minutes.
          if (e instanceof TypeError && attempt < 12) {
            await new Promise((r) => setTimeout(r, 10_000))
            continue
          }
          throw e
        }
        await new Promise((r) => setTimeout(r, 5_000))
      }
    } finally {
      pending = null
    }
  })()
  return pending
}
