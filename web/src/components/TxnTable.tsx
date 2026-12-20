import clsx from 'clsx'
import { useNavigate } from 'react-router'
import { date, dateTime } from '../lib/format'
import type { Txn } from '../lib/types'
import { IconArrowIn, IconArrowOut } from './icons'
import { Chip, ImpactChip, Money, StatusChip } from './ui'
import { td, th } from '../lib/styles'

export default function TxnTable({ rows, linkBase = '/transactions', compact, showBank = true }: { rows: Txn[]; linkBase?: string | null; compact?: boolean; showBank?: boolean }) {
  const navigate = useNavigate()
  return (
    <div className="overflow-x-auto">
      <table className={clsx('w-full border-collapse', compact ? 'min-w-[560px]' : 'min-w-[760px]')}>
        <thead>
          <tr className="border-b border-line">
            <th className={th}>Date</th>
            <th className={th}>To / From</th>
            {!compact && <th className={th}>Method</th>}
            {showBank && !compact && <th className={th}>Account</th>}
            <th className={th}>Status</th>
            <th className={th}>Incident</th>
            <th className={clsx(th, 'pr-4 text-right')}>Amount</th>
          </tr>
        </thead>
        <tbody>
          {rows.map((t) => (
            <tr
              key={t.id}
              onClick={linkBase ? () => navigate(`${linkBase}/${t.id}`) : undefined}
              onKeyDown={linkBase ? (e) => e.key === 'Enter' && navigate(`${linkBase}/${t.id}`) : undefined}
              tabIndex={linkBase ? 0 : undefined}
              className={clsx('border-b border-line last:border-0', linkBase && 'cursor-pointer hover:bg-sidebar focus:bg-sidebar')}
            >
              <td className={clsx(td, 'tabular whitespace-nowrap text-ink-3')} title={dateTime(t.createdAt)}>{date(t.createdAt)}</td>
              <td className={td}>
                <div className="flex items-center gap-2">
                  <span className={clsx('flex h-6 w-6 shrink-0 items-center justify-center rounded-full', t.direction === 'incoming' ? 'bg-ok-soft text-ok' : 'bg-muted-soft text-ink-3')}>
                    {t.direction === 'incoming' ? <IconArrowIn size={13} /> : <IconArrowOut size={13} />}
                  </span>
                  <div className="min-w-0">
                    <div className="flex items-center gap-1.5">
                      <span className="truncate font-medium text-ink">{t.counterpartyName}</span>
                      {!compact && t.source === 'mercury_sandbox' && <Chip tone="info" title="Imported read-only from the Mercury sandbox API">Sandbox import</Chip>}
                    </div>
                    {compact ? <div className="truncate text-xs text-ink-4">{t.railLabel}</div> : t.externalMemo && <div className="truncate text-xs text-ink-4">{t.externalMemo}</div>}
                  </div>
                </div>
              </td>
              {!compact && <td className={clsx(td, 'whitespace-nowrap text-ink-3')}>{t.railLabel}</td>}
              {showBank && !compact && (
                <td className={clsx(td, 'whitespace-nowrap text-ink-3')}>
                  {t.accountName} ••{t.accountLast4}
                  <div className="text-2xs text-ink-4">{t.partnerBank}</div>
                </td>
              )}
              <td className={td}><StatusChip status={t.status} /></td>
              <td className={td}>
                <div className="flex flex-wrap gap-1">
                  {t.impact && <ImpactChip impact={t.impact.impact} />}
                  {t.duplicateCaseIds.length > 0 && <Chip tone="bad">Possible duplicate</Chip>}
                  {!t.impact && t.duplicateCaseIds.length === 0 && <span className="text-ink-5">—</span>}
                </div>
              </td>
              <td className={clsx(td, 'whitespace-nowrap pr-4 text-right font-medium text-ink')}><Money cents={t.amountCents} signed /></td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  )
}
