import clsx from 'clsx'
import { useNavigate } from 'react-router'
import { date, dateTime } from '../lib/format'
import { statusLabel, td, th, tr, trLink } from '../lib/styles'
import type { Txn } from '../lib/types'
import { Avatar, Chip, ImpactChip, Money, StatusChip } from './ui'

/**
 * The transaction table. Columns follow a bank statement: date, counterparty, amount (right-aligned,
 * tabular), then status and context. `compact` folds method into the counterparty cell for side
 * panels and the home page.
 */
export default function TxnTable({ rows, linkBase = '/transactions', compact, showBank = true }: { rows: Txn[]; linkBase?: string | null; compact?: boolean; showBank?: boolean }) {
  const navigate = useNavigate()
  const open = (t: Txn) => linkBase && navigate(`${linkBase}/${t.id}`)
  return (
    <>
    {/* Phones: a two-line list, so the amount never scrolls out of view. */}
    <ul className="sm:hidden">
      {rows.map((t) => (
        <li key={t.id} className={clsx(tr)}>
          <button type="button" disabled={!linkBase} onClick={() => open(t)} className="flex w-full items-center gap-3 py-3 text-left">
            <Avatar name={t.counterpartyName} size={32} tone="auto" />
            <span className="min-w-0 flex-1">
              <span className="flex items-baseline justify-between gap-3">
                <span className="truncate text-base text-ink">{t.counterpartyName}</span>
                <Money cents={t.amountCents} signed className={clsx('text-base', t.status === 'cancelled' || t.status === 'failed' ? 'text-ink-4 line-through decoration-ink-5' : t.amountCents < 0 && 'text-ink')} />
              </span>
              <span className="mt-1 flex items-center justify-between gap-3 text-xs text-ink-4">
                <span className="truncate">{date(t.createdAt)} · {t.railLabel}{t.duplicateCaseIds.length > 0 && <span className="text-bad"> · Possible duplicate</span>}</span>
                {t.impact ? <ImpactChip impact={t.impact.impact} /> : <StatusChip status={t.status} />}
              </span>
            </span>
          </button>
        </li>
      ))}
    </ul>
    <div className="hidden overflow-x-auto sm:block">
      <table className={clsx('w-full border-collapse text-base', compact ? 'min-w-[520px]' : 'min-w-[600px]')}>
        <thead>
          <tr className="border-b border-line">
            <th className={clsx(th, 'w-[72px]')}>Date</th>
            <th className={th}>To / From</th>
            <th className={clsx(th, 'text-right')}>Amount</th>
            <th className={clsx(th, 'pl-6')}>Status</th>
            {!compact && <th className={clsx(th, 'hidden xl:table-cell')}>Method</th>}
            {showBank && !compact && <th className={clsx(th, 'hidden xl:table-cell')}>Account</th>}
          </tr>
        </thead>
        <tbody>
          {rows.map((t) => (
            <tr
              key={t.id}
              onClick={linkBase ? () => open(t) : undefined}
              onKeyDown={linkBase ? (e) => e.key === 'Enter' && open(t) : undefined}
              tabIndex={linkBase ? 0 : undefined}
              className={clsx(tr, linkBase && trLink)}
            >
              <td className={clsx(td, 'tabular whitespace-nowrap text-ink-3')} title={`${dateTime(t.createdAt)} ET`}>{date(t.createdAt)}</td>
              <td className={clsx(td, 'max-w-[320px]')}>
                <div className="flex items-center gap-3">
                  <Avatar name={t.counterpartyName} size={28} tone="auto" />
                  <div className="min-w-0">
                    <div className="flex items-center gap-2">
                      <span className="truncate text-ink">{t.counterpartyName}</span>
                      {t.source === 'mercury_sandbox' && <Chip tone="info" title="Imported read-only from the Mercury sandbox API">Sandbox import</Chip>}
                    </div>
                    <div className="flex min-w-0 items-center gap-1.5 text-xs text-ink-4">
                      {t.duplicateCaseIds.length > 0 && <span className="shrink-0 text-bad" title="Continuity flagged this as a possible duplicate payment">Possible duplicate{(compact ? t.railLabel : t.externalMemo) ? ' ·' : ''}</span>}
                      <span className="truncate">{compact ? t.railLabel : t.externalMemo}</span>
                    </div>
                  </div>
                </div>
              </td>
              <td className={clsx(td, 'text-right whitespace-nowrap')}>
                <Money cents={t.amountCents} signed className={clsx(t.status === 'cancelled' || t.status === 'failed' ? 'text-ink-4 line-through decoration-ink-5' : t.amountCents < 0 && 'text-ink')} />
              </td>
              <td className={clsx(td, 'pl-6')}>
                {/* The incident's effect says more than the raw status; the status stays in the tooltip. */}
                <span title={`Status: ${statusLabel[t.status]}`} className="whitespace-nowrap">
                  {t.impact ? <ImpactChip impact={t.impact.impact} /> : <StatusChip status={t.status} />}
                </span>
              </td>
              {!compact && <td className={clsx(td, 'hidden whitespace-nowrap text-ink-3 xl:table-cell')}>{t.railLabel}</td>}
              {showBank && !compact && (
                <td className={clsx(td, 'hidden whitespace-nowrap text-ink-3 xl:table-cell')}>
                  {t.accountName} ••{t.accountLast4}
                  <div className="text-2xs text-ink-4">{t.partnerBank}</div>
                </td>
              )}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
    </>
  )
}
