import clsx from 'clsx'
import { useEffect, useId, useLayoutEffect, useRef, useState, type ButtonHTMLAttributes, type ReactNode } from 'react'
import { createPortal } from 'react-dom'
import { Link } from 'react-router'
import { errorMessage } from '../app/api'
import { money, titleCase } from '../lib/format'
import { impactLabel, statusLabel } from '../lib/styles'
import { useEscape } from '../lib/hooks'
import type { Cents, ImpactKind, TxnStatus } from '../lib/types'
import { IconAlert, IconCheckCircle, IconChevronLeft, IconInfo, IconX } from './icons'

// ---------------------------------------------------------------------------------------------
// Page structure

export function PageHeader({ title, subtitle, actions, back }: { title: ReactNode; subtitle?: ReactNode; actions?: ReactNode; back?: { to: string; label: string } }) {
  return (
    <div className="mb-7">
      {back && (
        <Link to={back.to} className="-ml-1 mb-2 inline-flex items-center gap-0.5 rounded-md px-1 text-sm text-ink-4 hover:text-ink-2">
          <IconChevronLeft size={14} /> {back.label}
        </Link>
      )}
      <div className="flex flex-wrap items-start justify-between gap-x-6 gap-y-3">
        <div className="min-w-0">
          <h1 className="text-2xl font-normal tracking-[-0.015em] text-ink">{title}</h1>
          {subtitle && <p className="mt-1 max-w-3xl text-base text-ink-3">{subtitle}</p>}
        </div>
        {actions && <div className="flex shrink-0 items-center gap-2 pt-0.5">{actions}</div>}
      </div>
    </div>
  )
}

/**
 * A titled block of content. By default it sits directly on the page (tables and lists need no
 * box around them); `card` gives it a bordered surface for compact side information.
 */
export function Panel({ title, actions, children, className, flush, card }: { title?: ReactNode; actions?: ReactNode; children: ReactNode; className?: string; flush?: boolean; card?: boolean }) {
  return (
    <section className={clsx(card && 'rounded-[var(--radius-card)] border border-line bg-surface', className)}>
      {(title || actions) && (
        <header className={clsx('flex min-h-9 items-center justify-between gap-3', card ? 'border-b border-line px-4 py-2.5' : 'pb-2')}>
          <h2 className={clsx('text-ink', card ? 'text-sm font-medium' : 'text-lg font-normal tracking-[-0.01em]')}>{title}</h2>
          {actions}
        </header>
      )}
      <div className={clsx(flush ? (card ? '' : 'border-t border-line') : card ? 'p-4' : 'pt-1')}>{children}</div>
    </section>
  )
}

/** A label/value list. Values align on one column; long values wrap. */
export function DefinitionList({ items, labelWidth = 140 }: { items: [ReactNode, ReactNode][]; labelWidth?: number }) {
  return (
    <dl className="grid gap-x-4 gap-y-2.5 text-sm" style={{ gridTemplateColumns: `${labelWidth}px minmax(0, 1fr)` }}>
      {items.filter(([, v]) => v !== null && v !== undefined && v !== '').map(([k, v], i) => (
        <div key={i} className="contents">
          <dt className="text-ink-4">{k}</dt>
          <dd className="min-w-0 break-words text-ink">{v}</dd>
        </div>
      ))}
    </dl>
  )
}

// ---------------------------------------------------------------------------------------------
// Status

type Tone = 'ok' | 'warn' | 'bad' | 'info' | 'muted' | 'accent'
const toneClass: Record<Tone, string> = {
  ok: 'bg-ok-soft text-ok',
  warn: 'bg-warn-soft text-warn',
  bad: 'bg-bad-soft text-bad',
  info: 'bg-info-soft text-info',
  muted: 'bg-muted-soft text-ink-3',
  accent: 'bg-accent-soft text-info', // the accent itself is 4.2:1 on its tint; the info shade passes AA
}
const dotClass: Record<Tone, string> = { ok: 'bg-ok', warn: 'bg-warn', bad: 'bg-bad', info: 'bg-info', muted: 'bg-ink-5', accent: 'bg-accent' }

export function Chip({ tone = 'muted', children, title, dot }: { tone?: Tone; children: ReactNode; title?: string; dot?: boolean }) {
  return (
    <span title={title} className={clsx('inline-flex h-[22px] items-center gap-1.5 rounded-[var(--radius-chip)] px-2 text-2xs font-medium whitespace-nowrap', toneClass[tone])}>
      {dot && <span className={clsx('h-1.5 w-1.5 rounded-full', dotClass[tone])} aria-hidden />}
      {children}
    </span>
  )
}

const statusTone: Record<TxnStatus, Tone> = { pending: 'muted', sent: 'ok', cancelled: 'bad', failed: 'bad', reversed: 'warn', blocked: 'bad' }
export const StatusChip = ({ status }: { status: TxnStatus }) => <Chip tone={statusTone[status]}>{statusLabel[status]}</Chip>

const impactTone: Record<ImpactKind, Tone> = { cancelled: 'bad', delayed: 'warn', at_risk: 'info', completed_late: 'muted' }
export const ImpactChip = ({ impact }: { impact: ImpactKind }) => <Chip tone={impactTone[impact]}>{impactLabel[impact]}</Chip>

/** Confirmed facts are shown plainly; estimates are always labelled. */
export function Certainty({ value }: { value: 'confirmed' | 'estimated' }) {
  return value === 'confirmed' ? (
    <span className="inline-flex items-center gap-1 text-2xs text-ink-4" title="From an observed payment status.">
      <IconCheckCircle size={12} /> Confirmed
    </span>
  ) : (
    <span className="inline-flex items-center gap-1 text-2xs text-info" title="Inferred from the incident's scope, not from an observed status.">
      <span className="h-2.5 w-2.5 rounded-full border border-dashed border-current" aria-hidden /> Estimated
    </span>
  )
}

const incidentTone: Record<string, Tone> = { investigating: 'bad', identified: 'warn', monitoring: 'info', resolved: 'ok' }
export const IncidentStatus = ({ status }: { status: string }) => <Chip tone={incidentTone[status] ?? 'muted'} dot>{titleCase(status)}</Chip>

/**
 * An inline notice. The tone sets the icon and its colour; the surface stays white so a page can
 * carry several notices without turning into a wall of colour.
 */
export function Notice({ tone = 'info', title, children, action, to, className }: { tone?: 'info' | 'warn' | 'bad' | 'ok' | 'muted'; title: ReactNode; children?: ReactNode; action?: ReactNode; to?: string; className?: string }) {
  const Icon = tone === 'ok' ? IconCheckCircle : tone === 'info' || tone === 'muted' ? IconInfo : IconAlert
  const body = (
    <>
      <span className={clsx('mt-px flex h-7 w-7 shrink-0 items-center justify-center rounded-full', toneClass[tone === 'muted' ? 'muted' : tone])}>
        <Icon size={15} />
      </span>
      <div className="min-w-0 flex-1">
        <div className="text-base text-ink">{title}</div>
        {children && <div className="mt-0.5 text-sm text-ink-3">{children}</div>}
      </div>
      {action}
    </>
  )
  const cls = clsx('flex items-start gap-3 rounded-[var(--radius-card)] border border-line bg-surface px-4 py-3', className)
  return to ? <Link to={to} className={clsx(cls, 'transition-colors hover:border-line-strong hover:bg-tint')}>{body}</Link> : <div className={cls}>{body}</div>
}

// ---------------------------------------------------------------------------------------------
// Money

/**
 * An amount in integer cents. Cents are set smaller and raised; the full figure is kept for
 * screen readers and copy-paste. `signed` colours money in green; money out keeps its minus sign.
 */
export function Money({ cents, className, signed, muted, plain }: { cents: Cents; className?: string; signed?: boolean; muted?: boolean; plain?: boolean }) {
  const text = money(cents)
  const dot = text.lastIndexOf('.')
  return (
    <span className={clsx('tabular whitespace-nowrap', signed && cents > 0 && 'text-money-in', muted && 'text-ink-4', className)}>
      {plain || dot < 0 ? text : (
        <>
          <span aria-hidden>{text.slice(0, dot)}<span className="money-cents">{text.slice(dot)}</span></span>
          <span className="sr-only">{text}</span>
        </>
      )}
    </span>
  )
}

// ---------------------------------------------------------------------------------------------
// Controls

type BtnVariant = 'primary' | 'secondary' | 'ghost' | 'danger' | 'outline'
export function Button({ variant = 'secondary', size = 'md', className, ...rest }: ButtonHTMLAttributes<HTMLButtonElement> & { variant?: BtnVariant; size?: 'sm' | 'md' | 'lg' }) {
  return (
    <button
      {...rest}
      className={clsx(
        'inline-flex items-center justify-center gap-1.5 rounded-full whitespace-nowrap transition-colors duration-150 select-none disabled:cursor-not-allowed disabled:opacity-45',
        size === 'sm' ? 'h-7 px-3 text-sm' : size === 'lg' ? 'h-10 px-5 text-base' : 'h-8 px-3.5 text-base',
        variant === 'primary' && 'bg-accent text-white hover:bg-accent-hover active:bg-accent-hover',
        variant === 'secondary' && 'bg-fill text-ink-2 hover:bg-fill-strong',
        variant === 'outline' && 'border border-line-strong bg-surface text-ink-2 hover:bg-tint',
        variant === 'ghost' && 'text-ink-3 hover:bg-fill hover:text-ink',
        variant === 'danger' && 'border border-line-strong bg-surface text-bad hover:border-bad/40 hover:bg-bad-soft',
        className,
      )}
    />
  )
}

/**
  A labelled form control. The label points at the control by id rather than wrapping it: a wrapping
  label makes a select's accessible name include its selected option ("To Brickyard Properties").
  The control is found after render, so callers can pass a bare control or one inside a wrapper.
*/
export function Field({ label, children, hint, error }: { label: string; children: ReactNode; hint?: ReactNode; error?: boolean }) {
  const id = useId()
  const hintId = useId()
  const box = useRef<HTMLDivElement>(null)
  useLayoutEffect(() => {
    const control = box.current?.querySelector('input, select, textarea')
    if (!control) return
    control.id = id
    if (hint) control.setAttribute('aria-describedby', hintId)
    else control.removeAttribute('aria-describedby')
    if (error) control.setAttribute('aria-invalid', 'true')
    else control.removeAttribute('aria-invalid')
  })
  return (
    <div>
      <label htmlFor={id} className="mb-1.5 block text-sm text-ink-3">{label}</label>
      <div ref={box}>{children}</div>
      {hint && <span id={hintId} className={clsx('mt-1 block text-xs', error ? 'text-bad' : 'text-ink-4')}>{hint}</span>}
    </div>
  )
}

/** A hover/focus tooltip for short explanations. Falls back to the native title for touch. */
export function Tip({ label, children }: { label: string; children: ReactNode }) {
  const id = useId()
  return (
    <span className="group relative inline-flex" aria-describedby={id}>
      {children}
      <span role="tooltip" id={id} className="pointer-events-none absolute bottom-full left-1/2 z-50 mb-1.5 w-max max-w-64 -translate-x-1/2 rounded-md bg-ink px-2 py-1 text-2xs text-white opacity-0 shadow-[var(--shadow-pop)] transition-opacity delay-150 duration-150 group-focus-within:opacity-100 group-hover:opacity-100">
        {label}
      </span>
    </span>
  )
}

// Soft identity tints for initials, picked by name so a counterparty keeps its colour everywhere.
const tints = ['bg-[#e4e9f6] text-[#3f4c8a]', 'bg-[#dcefee] text-[#2c625f]', 'bg-[#ece6f5] text-[#5b4787]', 'bg-[#e8ecef] text-[#4a5560]', 'bg-[#f3e9e1] text-[#7a5236]']
const tintFor = (name: string) => tints[[...name].reduce((h, c) => (h * 31 + c.charCodeAt(0)) >>> 0, 7) % tints.length]

export function Avatar({ name, size = 28, tone = 'muted' }: { name: string; size?: number; tone?: 'muted' | 'accent' | 'ink' | 'auto' }) {
  const initials = name.replace(/[^A-Za-z ]/g, '').split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]).join('').toUpperCase()
  return (
    <span
      aria-hidden
      style={{ width: size, height: size, fontSize: Math.round(size * 0.38) }}
      className={clsx('inline-flex shrink-0 items-center justify-center rounded-full font-medium tracking-wide', tone === 'accent' ? 'bg-accent-soft text-accent' : tone === 'ink' ? 'bg-ink text-white' : tone === 'auto' ? tintFor(name) : 'bg-[#e4e9f2] text-ink-3')}
    >
      {initials}
    </span>
  )
}

/** Centered modal dialog. Focus moves into it on open. */
export function Dialog({ title, subtitle, onClose, children, footer, width = 560, labelledBy }: { title?: ReactNode; subtitle?: ReactNode; onClose: () => void; children: ReactNode; footer?: ReactNode; width?: number; labelledBy?: string }) {
  const ref = useRef<HTMLDivElement>(null)
  const titleId = useId()
  useEscape(onClose)
  useEffect(() => { ref.current?.focus() }, [])
  return createPortal(
    <div className="anim-fade fixed inset-0 z-50 flex items-start justify-center overflow-y-auto bg-[rgb(30_30_42/0.32)] p-3 pt-[6vh] sm:p-6 sm:pt-[8vh]" onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
      <div ref={ref} tabIndex={-1} role="dialog" aria-modal="true" aria-labelledby={labelledBy ?? (title ? titleId : undefined)} style={{ maxWidth: width }} className="anim-rise w-full rounded-[var(--radius-panel)] bg-surface shadow-[var(--shadow-pop)] outline-none focus-visible:outline-none">
        {title && (
          <div className="flex items-start justify-between gap-4 px-6 pt-5 pb-1">
            <div>
              <h2 id={titleId} className="text-xl font-normal tracking-[-0.01em] text-ink">{title}</h2>
              {subtitle && <p className="mt-0.5 text-sm text-ink-4">{subtitle}</p>}
            </div>
            <button onClick={onClose} aria-label="Close" className="-mr-2 flex h-8 w-8 items-center justify-center rounded-full text-ink-4 hover:bg-fill hover:text-ink"><IconX size={16} /></button>
          </div>
        )}
        <div className="px-6 py-4">{children}</div>
        {footer && <div className="sticky bottom-0 flex flex-wrap items-center justify-end gap-2 rounded-b-[var(--radius-panel)] border-t border-line bg-surface px-6 py-3.5">{footer}</div>}
      </div>
    </div>,
    document.body,
  )
}

/** A dropdown anchored to its trigger. Closes on outside click, Escape, or selection. */
export function Menu({ trigger, children, align = 'right', width = 300, label }: { trigger: (p: { open: boolean; toggle: () => void }) => ReactNode; children: (close: () => void) => ReactNode; align?: 'left' | 'right'; width?: number; label: string }) {
  const [open, setOpen] = useState(false)
  const ref = useRef<HTMLDivElement>(null)
  useEffect(() => {
    if (!open) return
    const onDown = (e: MouseEvent) => ref.current && !ref.current.contains(e.target as Node) && setOpen(false)
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false)
    document.addEventListener('mousedown', onDown)
    document.addEventListener('keydown', onKey)
    return () => { document.removeEventListener('mousedown', onDown); document.removeEventListener('keydown', onKey) }
  }, [open])
  return (
    <div ref={ref} className="relative">
      {trigger({ open, toggle: () => setOpen((o) => !o) })}
      {open && (
        <div role="menu" aria-label={label} style={{ width }} className={clsx('anim-rise absolute top-full z-40 mt-1.5 max-h-[70vh] max-w-[calc(100vw-24px)] overflow-y-auto rounded-[var(--radius-card)] bg-surface p-1.5 shadow-[var(--shadow-pop)]', align === 'right' ? 'right-0' : 'left-0')}>
          {children(() => setOpen(false))}
        </div>
      )}
    </div>
  )
}

export function MenuLabel({ children }: { children: ReactNode }) {
  return <div className="px-2.5 pt-2 pb-1 text-2xs text-ink-4">{children}</div>
}

export function MenuItem({ children, onSelect, active, hint }: { children: ReactNode; onSelect: () => void; active?: boolean; hint?: ReactNode }) {
  return (
    <button role="menuitemradio" aria-checked={!!active} onClick={onSelect} className={clsx('flex w-full items-center gap-2.5 rounded-lg px-2.5 py-2 text-left text-sm transition-colors', active ? 'bg-fill text-ink' : 'text-ink-2 hover:bg-fill')}>
      <span className="min-w-0 flex-1">
        <span className="block truncate">{children}</span>
        {hint && <span className="block truncate text-2xs text-ink-4">{hint}</span>}
      </span>
      {active && <span className="h-1.5 w-1.5 shrink-0 rounded-full bg-accent" aria-hidden />}
    </button>
  )
}

/** A panel that slides in from the right edge, floating like a detail card. */
export function SlideOver({ title, subtitle, onClose, children, footer, label }: { title: ReactNode; subtitle?: ReactNode; onClose: () => void; children: ReactNode; footer?: ReactNode; label: string }) {
  useEscape(onClose)
  return createPortal(
    <aside aria-label={label} className="anim-slide-in fixed inset-y-0 right-0 z-40 flex w-full max-w-[420px] flex-col bg-surface shadow-[var(--shadow-pop)] sm:inset-y-3 sm:right-3 sm:rounded-[var(--radius-panel)]">
      <div className="flex items-start justify-between gap-3 px-5 pt-4 pb-3">
        <div className="min-w-0">
          <div className="text-md text-ink">{title}</div>
          {subtitle && <div className="mt-0.5 text-xs text-ink-4">{subtitle}</div>}
        </div>
        <button onClick={onClose} aria-label={`Close ${label.toLowerCase()}`} className="-mr-1.5 flex h-8 w-8 items-center justify-center rounded-full text-ink-4 hover:bg-fill hover:text-ink"><IconX size={16} /></button>
      </div>
      <div className="min-h-0 flex-1 overflow-y-auto border-t border-line">{children}</div>
      {footer && <div className="border-t border-line p-3">{footer}</div>}
    </aside>,
    document.body,
  )
}

/** Underlined tabs with optional counts. */
export function Tabs<K extends string>({ tabs, value, onChange, label }: { tabs: { key: K; label: string; count?: number }[]; value: K; onChange: (k: K) => void; label: string }) {
  return (
    <div role="tablist" aria-label={label} className="-mx-1 flex gap-5 overflow-x-auto border-b border-line px-1">
      {tabs.map((t) => (
        <button
          key={t.key}
          role="tab"
          aria-selected={value === t.key}
          onClick={() => onChange(t.key)}
          className={clsx('-mb-px flex h-10 shrink-0 items-center gap-1.5 border-b-2 text-base whitespace-nowrap transition-colors', value === t.key ? 'border-accent text-ink' : 'border-transparent text-ink-4 hover:text-ink-2')}
        >
          {t.label}
          {t.count !== undefined && <span className="tabular rounded-md bg-fill px-1.5 text-2xs leading-5 text-ink-3">{t.count}</span>}
        </button>
      ))}
    </div>
  )
}

// ---------------------------------------------------------------------------------------------
// Figures

/** A row of key figures separated by hairlines, as on a statement summary. Not boxed. */
export function StatRow({ children, className, cols = 3 }: { children: ReactNode; className?: string; cols?: 3 | 4 | 6 }) {
  return <div className={clsx('grid grid-cols-2 gap-x-8 gap-y-5 border-y border-line py-4 sm:grid-cols-3', cols === 4 && 'lg:grid-cols-4', cols === 6 && 'xl:grid-cols-6 xl:gap-x-6', className)}>{children}</div>
}

export function Stat({ label, value, hint, tone }: { label: string; value: ReactNode; hint?: ReactNode; tone?: 'bad' | 'warn' | 'ok' }) {
  return (
    <div className="min-w-0">
      <div className="text-sm text-ink-4">{label}</div>
      <div className={clsx('tabular mt-0.5 truncate text-lg font-normal tracking-[-0.01em]', tone === 'bad' ? 'text-bad' : tone === 'warn' ? 'text-warn' : tone === 'ok' ? 'text-ok' : 'text-ink')}>{value}</div>
      {hint && <div className="mt-0.5 text-xs text-ink-4">{hint}</div>}
    </div>
  )
}

// ---------------------------------------------------------------------------------------------
// States

export function Empty({ title, children, icon }: { title: string; children?: ReactNode; icon?: ReactNode }) {
  return (
    <div className="flex flex-col items-center px-6 py-10 text-center">
      <div className="mb-3 flex h-9 w-9 items-center justify-center rounded-full bg-fill text-ink-4">{icon ?? <IconInfo size={18} />}</div>
      <div className="text-base text-ink-2">{title}</div>
      {children && <div className="mt-1 max-w-md text-sm text-ink-4">{children}</div>}
    </div>
  )
}

export function ErrorNote({ error }: { error: unknown }) {
  return (
    <div role="alert" className="flex items-start gap-2 rounded-[var(--radius-control)] bg-bad-soft px-3 py-2 text-sm text-bad">
      <IconAlert size={16} className="mt-0.5 shrink-0" />
      <span>{errorMessage(error)}</span>
    </div>
  )
}

export function Loading({ rows = 4 }: { rows?: number }) {
  return (
    <div className="space-y-3 py-4" aria-busy="true" aria-label="Loading">
      {Array.from({ length: rows }).map((_, i) => (
        <div key={i} className="h-3.5 animate-pulse rounded bg-fill" style={{ width: `${88 - i * 9}%` }} />
      ))}
    </div>
  )
}

/** Renders loading / error / content for an RTK Query result. */
export function Query<T>({ q, children, rows }: { q: { data?: T; error?: unknown; isLoading: boolean }; children: (d: T) => ReactNode; rows?: number }) {
  if (q.isLoading) return <Loading rows={rows} />
  if (q.error) return <div className="py-4"><ErrorNote error={q.error} /></div>
  if (!q.data) return null
  return <>{children(q.data)}</>
}
