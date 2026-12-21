import { useOpsTasksQuery } from '../../app/api'
import { usePersona } from '../../app/store'
import TaskRow from '../../components/TaskRow'
import { Empty, PageHeader, Panel, Query } from '../../components/ui'

export default function Tasks() {
  const persona = usePersona()
  const q = useOpsTasksQuery(persona)
  return (
    <>
      <PageHeader title="Ops queue" subtitle="Recovery steps Mercury owns: expediting delayed payments and stopping queued payments customers confirmed as duplicates." />
      <Query q={q}>
        {(tasks) => {
          const open = tasks.filter((t) => t.status === 'open')
          const done = tasks.filter((t) => t.status !== 'open')
          return (
            <div className="space-y-10">
              <Panel title={`Open · ${open.length}`} flush>{open.length ? open.map((t) => <TaskRow key={t.id} task={t} showOrg />) : <Empty title="Queue is empty" />}</Panel>
              {done.length > 0 && <Panel title={`Completed · ${done.length}`} flush>{done.map((t) => <TaskRow key={t.id} task={t} showOrg />)}</Panel>}
            </div>
          )
        }}
      </Query>
    </>
  )
}
