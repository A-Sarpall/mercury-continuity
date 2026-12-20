import type { ImpactKind } from './types'

export const th = 'px-3 py-2 text-left text-2xs font-medium uppercase tracking-wide text-ink-4'
export const td = 'px-3 py-2 align-middle text-sm'
export const inputClass = 'h-8 w-full rounded-lg border border-line-strong bg-surface px-2.5 text-sm text-ink placeholder:text-ink-5 focus:border-accent focus:outline-none'

export const impactLabel: Record<ImpactKind, string> = { cancelled: 'Canceled by incident', delayed: 'Delayed', at_risk: 'At risk', completed_late: 'Completed late' }

export const customerTone = { recovering: 'warn', monitoring: 'info', recovered: 'ok', unaffected: 'muted' } as const
