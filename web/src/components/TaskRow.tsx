import clsx from 'clsx'
import { Link } from 'react-router'
import { useCompleteTaskMutation, useMeQuery, useOpsCompleteTaskMutation } from '../app/api'
import { usePersona } from '../app/store'
import { dateTime } from '../lib/format'
import type { Task } from '../lib/types'
import { IconCheck } from './icons'
import { Button, Chip, ErrorNote } from './ui'

export default function TaskRow({ task, now, names, showOrg }: { task: Task; now?: string; names?: Record<string, string>; showOrg?: boolean }) {
  const persona = usePersona()
  const me = useMeQuery(persona)
  const [complete, c] = useCompleteTaskMutation()
  const [opsComplete, oc] = useOpsCompleteTaskMutation()
  const done = task.status !== 'open'
  const overdue = !done && now && task.dueAt && task.dueAt < now
  const isOps = me.data?.interface === 'ops'
  const canComplete = !done && !task.decisionBacked && (isOps ? task.owner === 'mercury' : task.owner === 'customer' && (task.ownerRole !== 'admin' || me.data?.role === 'admin'))

  return (
    <div className={clsx('flex gap-3 border-b border-line px-3 py-3.5 last:border-0')}>
      <span className={clsx('mt-px flex h-5 w-5 shrink-0 items-center justify-center rounded-full border', task.status === 'done' ? 'border-accent bg-accent text-white' : task.status === 'not_applicable' ? 'border-line-strong bg-fill text-ink-4' : overdue ? 'border-bad' : 'border-ink-5')}>
        {task.status === 'done' && <IconCheck size={12} />}
        {task.status === 'not_applicable' && <span className="h-px w-2 bg-current" />}
      </span>
      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-center gap-2">
          <span className={clsx('text-base', done ? 'text-ink-4' : 'text-ink')}>{task.title}</span>
          {task.owner === 'mercury' ? <Chip tone="accent">Mercury</Chip> : <Chip>{task.ownerRole === 'admin' ? 'Admin' : 'You'}</Chip>}
          {!done && task.priority === 1 && <Chip tone="bad">Urgent</Chip>}
          {showOrg && task.orgName && <span className="text-xs text-ink-4">{task.orgName}</span>}
        </div>
        {!done && <p className="mt-0.5 text-sm text-ink-3">{task.detail}</p>}
        <div className="mt-1 flex flex-wrap gap-x-3 text-xs text-ink-4">
          {task.dueAt && <span className={clsx(overdue && 'font-medium text-bad')}>{done ? 'Was due' : overdue ? 'Overdue since' : 'Due'} {dateTime(task.dueAt)} ET</span>}
          {task.status === 'not_applicable' && <span>No longer needed as of {dateTime(task.completedAt)} ET</span>}
          {task.status === 'done' && <span>Done {dateTime(task.completedAt)} ET by {task.completedBy === 'system' ? 'Continuity (condition met)' : names?.[task.completedBy ?? ''] ?? task.completedBy}</span>}
          {task.transactionId && !isOps && <Link className="text-accent hover:text-accent-hover" to={`/transactions/${task.transactionId}`}>View payment</Link>}
          {task.duplicateCaseId && !isOps && !done && <Link className="text-accent hover:text-accent-hover" to="/duplicates">Review match</Link>}
        </div>
        {(c.error || oc.error) && <div className="mt-2"><ErrorNote error={c.error ?? oc.error} /></div>}
      </div>
      {canComplete && (
        <Button size="sm" variant="secondary" className="shrink-0 self-start" disabled={c.isLoading || oc.isLoading} onClick={() => (isOps ? opsComplete({ id: task.id }) : complete({ id: task.id }))}>
          Mark done
        </Button>
      )}
    </div>
  )
}
