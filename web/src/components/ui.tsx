import clsx from 'clsx'
import type { ButtonHTMLAttributes, ReactNode } from 'react'
import { errorMessage } from '../app/api'
import { money, titleCase } from '../lib/format'
import { impactLabel } from '../lib/styles'
import type { Cents, ImpactKind, TxnStatus } from '../lib/types'
import { IconAlert, IconInfo } from './icons'

export function PageHeader({ title, subtitle, actions }: { title: string; subtitle?: ReactNode; actions?: ReactNode }) {
  return (
    <div className="mb-5 flex flex-wrap items-end justify-between gap-3">
      <div>
        <h1 className="text-xl font-semibold tracking-[-0.01em] text-ink">{title}</h1>
        {subtitle && <p className="mt-0.5 text-sm text-ink-3">{subtitle}</p>}
      </div>
      {actions && <div className="flex items-center gap-2">{actions}</div>}
    </div>
  )
}

export function Panel({ title, actions, children, className, flush }: { title?: ReactNode; actions?: ReactNode; children: ReactNode; className?: string; flush?: boolean }) {
  return (
    <section className={clsx('rounded-xl border border-line bg-surface', className)}>
      {(title || actions) && (
        <header className="flex items-center justify-between gap-3 border-b border-line px-4 py-2.5">
          <h2 className="text-sm font-semibold text-ink">{title}</h2>
          {actions}
        </header>
      )}
      <div className={flush ? '' : 'p-4'}>{children}</div>
    </section>
  )
}

type Tone = 'ok' | 'warn' | 'bad' | 'info' | 'muted' | 'accent'
const toneClass: Record<Tone, string> = {
  ok: 'bg-ok-soft text-ok',
  warn: 'bg-warn-soft text-warn',
  bad: 'bg-bad-soft text-bad',
  info: 'bg-info-soft text-info',
  muted: 'bg-muted-soft text-ink-3',
  accent: 'bg-accent-soft text-accent',
}

export function Chip({ tone = 'muted', children, title }: { tone?: Tone; children: ReactNode; title?: string }) {
  return (
    <span title={title} className={clsx('inline-flex h-5 items-center gap-1 whitespace-nowrap rounded-full px-2 text-2xs font-medium', toneClass[tone])}>
      {children}
    </span>
  )
}

const statusTone: Record<TxnStatus, Tone> = { pending: 'muted', sent: 'ok', cancelled: 'bad', failed: 'bad', reversed: 'warn', blocked: 'bad' }
const statusLabel: Record<TxnStatus, string> = { pending: 'Pending', sent: 'Sent', cancelled: 'Canceled', failed: 'Failed', reversed: 'Reversed', blocked: 'Blocked' }
export const StatusChip = ({ status }: { status: TxnStatus }) => <Chip tone={statusTone[status]}>{statusLabel[status]}</Chip>

const impactTone: Record<ImpactKind, Tone> = { cancelled: 'bad', delayed: 'warn', at_risk: 'info', completed_late: 'muted' }
export const ImpactChip = ({ impact }: { impact: ImpactKind }) => <Chip tone={impactTone[impact]}>{impactLabel[impact]}</Chip>

/** Confirmed facts are shown plainly; estimates are always labelled. */
export function Certainty({ value }: { value: 'confirmed' | 'estimated' }) {
  return value === 'confirmed' ? (
    <span className="text-2xs font-medium uppercase tracking-wide text-ink-3">Confirmed</span>
  ) : (
    <span className="text-2xs font-medium uppercase tracking-wide text-info" title="Inferred from the incident's scope, not from an observed status.">Estimated</span>
  )
}

const incidentTone: Record<string, Tone> = { investigating: 'bad', identified: 'warn', monitoring: 'info', resolved: 'ok' }
export const IncidentStatus = ({ status }: { status: string }) => <Chip tone={incidentTone[status] ?? 'muted'}>{titleCase(status)}</Chip>

export function Money({ cents, className, signed, muted }: { cents: Cents; className?: string; signed?: boolean; muted?: boolean }) {
  return (
    <span className={clsx('tabular whitespace-nowrap', signed && cents > 0 && 'text-money-in', muted && 'text-ink-4', className)}>
      {money(cents, { sign: signed })}
    </span>
  )
}

type BtnVariant = 'primary' | 'secondary' | 'ghost' | 'danger'
export function Button({ variant = 'secondary', size = 'md', className, ...rest }: ButtonHTMLAttributes<HTMLButtonElement> & { variant?: BtnVariant; size?: 'sm' | 'md' }) {
  return (
    <button
      {...rest}
      className={clsx(
        'inline-flex items-center justify-center gap-1.5 whitespace-nowrap rounded-full font-medium transition-colors duration-150 disabled:cursor-not-allowed disabled:opacity-50',
        size === 'sm' ? 'h-7 px-3 text-xs' : 'h-8 px-3.5 text-sm',
        variant === 'primary' && 'bg-accent text-white hover:bg-accent-hover',
        variant === 'secondary' && 'border border-line-strong bg-surface text-ink-2 hover:bg-sidebar',
        variant === 'ghost' && 'text-ink-3 hover:bg-muted-soft hover:text-ink',
        variant === 'danger' && 'border border-line-strong bg-surface text-bad hover:bg-bad-soft',
        className,
      )}
    />
  )
}

export function Stat({ label, value, hint, tone }: { label: string; value: ReactNode; hint?: ReactNode; tone?: 'bad' | 'warn' }) {
  return (
    <div className="min-w-0">
      <div className="text-xs text-ink-3">{label}</div>
      <div className={clsx('tabular mt-1 text-lg font-semibold tracking-[-0.01em]', tone === 'bad' ? 'text-bad' : tone === 'warn' ? 'text-warn' : 'text-ink')}>{value}</div>
      {hint && <div className="mt-0.5 text-xs text-ink-4">{hint}</div>}
    </div>
  )
}

export function Empty({ title, children, icon }: { title: string; children?: ReactNode; icon?: ReactNode }) {
  return (
    <div className="flex flex-col items-center px-6 py-10 text-center">
      <div className="mb-2 text-ink-5">{icon ?? <IconInfo size={20} />}</div>
      <div className="text-sm font-medium text-ink-2">{title}</div>
      {children && <div className="mt-1 max-w-md text-sm text-ink-3">{children}</div>}
    </div>
  )
}

export function ErrorNote({ error }: { error: unknown }) {
  return (
    <div role="alert" className="flex items-start gap-2 rounded-lg border border-bad/20 bg-bad-soft px-3 py-2 text-sm text-bad">
      <IconAlert size={16} className="mt-0.5 shrink-0" />
      <span>{errorMessage(error)}</span>
    </div>
  )
}

export function Loading({ rows = 4 }: { rows?: number }) {
  return (
    <div className="space-y-2 p-4" aria-busy="true" aria-label="Loading">
      {Array.from({ length: rows }).map((_, i) => (
        <div key={i} className="h-4 animate-pulse rounded bg-muted-soft" style={{ width: `${90 - i * 12}%` }} />
      ))}
    </div>
  )
}

/** Renders loading / error / content for an RTK Query result. */
export function Query<T>({ q, children, rows }: { q: { data?: T; error?: unknown; isLoading: boolean }; children: (d: T) => ReactNode; rows?: number }) {
  if (q.isLoading) return <Loading rows={rows} />
  if (q.error) return <div className="p-4"><ErrorNote error={q.error} /></div>
  if (!q.data) return null
  return <>{children(q.data)}</>
}


export function Field({ label, children, hint }: { label: string; children: ReactNode; hint?: ReactNode }) {
  return (
    <label className="block">
      <span className="mb-1 block text-xs font-medium text-ink-2">{label}</span>
      {children}
      {hint && <span className="mt-1 block text-xs text-ink-4">{hint}</span>}
    </label>
  )
}

