import { useOpsAuditQuery } from '../../app/api'
import { usePersona } from '../../app/store'
import AuditTable from '../../components/AuditTable'
import { PageHeader, Panel, Query } from '../../components/ui'

export default function Audit() {
  const persona = usePersona()
  const q = useOpsAuditQuery({ persona })
  return (
    <>
      <PageHeader title="Audit log" subtitle="Every state change, by customers, operations staff, the event processor and the simulator, written in the same database transaction as the change." />
      <Panel flush><Query q={q} rows={12}>{(rows) => <AuditTable rows={rows} />}</Query></Panel>
    </>
  )
}
