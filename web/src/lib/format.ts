import type { Cents } from './types'

const usd = new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD' })
const usdCompact = new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD', notation: 'compact', maximumFractionDigits: 1 })

/** Format integer cents. Division happens only for display. */
export function money(cents: Cents, opts: { sign?: boolean } = {}): string {
  const s = usd.format(Math.abs(cents) / 100)
  if (cents < 0) return `−${s}`
  if (opts.sign && cents > 0) return `+${s}`
  return s
}

export function moneyCompact(cents: Cents): string {
  return usdCompact.format(cents / 100)
}

// All demo times are shown in US Eastern, matching Mercury's status updates.
const TZ = 'America/New_York'
const dateFmt = new Intl.DateTimeFormat('en-US', { timeZone: TZ, month: 'short', day: 'numeric' })
const dateTimeFmt = new Intl.DateTimeFormat('en-US', { timeZone: TZ, month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' })
const timeFmt = new Intl.DateTimeFormat('en-US', { timeZone: TZ, hour: 'numeric', minute: '2-digit' })
const fullFmt = new Intl.DateTimeFormat('en-US', { timeZone: TZ, weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit', timeZoneName: 'short' })

export const date = (iso: string | null | undefined) => (iso ? dateFmt.format(new Date(iso)) : '—')
export const dateTime = (iso: string | null | undefined) => (iso ? dateTimeFmt.format(new Date(iso)) : '—')
export const time = (iso: string | null | undefined) => (iso ? timeFmt.format(new Date(iso)) : '—')
export const fullDateTime = (iso: string | null | undefined) => (iso ? fullFmt.format(new Date(iso)) : '—')

export function relativeTo(iso: string | null | undefined, now: string): string {
  if (!iso) return '—'
  const diff = new Date(iso).getTime() - new Date(now).getTime()
  const hours = Math.round(Math.abs(diff) / 36e5)
  const days = Math.round(Math.abs(diff) / 864e5)
  const span = hours < 36 ? `${hours}h` : `${days}d`
  return diff >= 0 ? `in ${span}` : `${span} ago`
}

export const shortId = (id: string) => id.slice(0, 8)

export const plural = (n: number, one: string, many = `${one}s`) => `${n} ${n === 1 ? one : many}`

export const titleCase = (s: string) => s.replace(/_/g, ' ').replace(/^\w/, (c) => c.toUpperCase())

/** Parse a user-typed dollar amount into integer cents without floating point. */
export function parseCents(input: string): number | null {
  const m = input.replace(/[$,\s]/g, '').match(/^(\d{1,9})(?:\.(\d{1,2}))?$/)
  if (!m) return null
  return Number(m[1]) * 100 + Number((m[2] ?? '').padEnd(2, '0'))
}
