import type { ImpactKind, TxnStatus } from './types'

// Shared class strings for the few elements that are plain HTML rather than components.
// Row padding comes from the page's density (see .density-* in index.css).
export const th = 'h-10 px-3 text-left align-middle text-2xs font-normal whitespace-nowrap text-ink-4'
export const td = 'px-3 py-[var(--row-py,12px)] align-middle'
export const tr = 'border-b border-line last:border-0'
export const trLink = 'cursor-pointer transition-colors duration-100 hover:bg-fill/60 focus-visible:bg-fill/60 focus-visible:outline-none'
export const inputClass =
  'h-9 w-full rounded-[var(--radius-control)] border border-line-strong bg-surface px-3 text-base text-ink placeholder:text-ink-5 transition-[border-color,box-shadow] duration-150 hover:border-ink-5 focus:border-accent focus:outline-none focus:ring-3 focus:ring-accent/15'
export const selectClass = `${inputClass} appearance-none bg-[url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='16' height='16' fill='none' stroke='%2370707d' stroke-width='1.6' stroke-linecap='round' stroke-linejoin='round'%3E%3Cpath d='m4.5 6.5 3.5 3.5 3.5-3.5'/%3E%3C/svg%3E")] bg-[position:right_8px_center] bg-no-repeat pr-8`
/** Filter controls: quiet outlined boxes with a chevron, as in a statement's filter bar. */
export const pillSelect = `h-8 appearance-none rounded-[var(--radius-control)] border border-hairline bg-sidebar bg-[url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='16' height='16' fill='none' stroke='%2370707d' stroke-width='1.6' stroke-linecap='round' stroke-linejoin='round'%3E%3Cpath d='m4.5 6.5 3.5 3.5 3.5-3.5'/%3E%3C/svg%3E")] bg-[position:right_8px_center] bg-no-repeat pr-8 pl-3 text-base text-ink transition-colors hover:bg-fill focus:border-accent focus:outline-none`
export const searchInput = 'h-8 w-full rounded-[var(--radius-control)] border border-hairline bg-sidebar pr-3 pl-8 text-base text-ink placeholder:text-ink-5 transition-colors hover:border-ink-5 focus:border-accent focus:outline-none focus:ring-3 focus:ring-accent/15'
export const link = 'text-accent hover:text-accent-hover'

export const impactLabel: Record<ImpactKind, string> = { cancelled: 'Canceled by incident', delayed: 'Delayed', at_risk: 'At risk', completed_late: 'Completed late' }

export const customerTone = { recovering: 'warn', monitoring: 'info', recovered: 'ok', unaffected: 'muted' } as const

export const statusLabel: Record<TxnStatus, string> = { pending: 'Pending', sent: 'Sent', cancelled: 'Canceled', failed: 'Failed', reversed: 'Reversed', blocked: 'Blocked' }
