import { useDuplicatesQuery } from '../../app/api'
import { usePersona } from '../../app/store'
import DuplicateCard from '../../components/DuplicateCard'
import { IconCheck } from '../../components/icons'
import { Empty, PageHeader, Panel, Query } from '../../components/ui'

export default function Duplicates() {
  const persona = usePersona()
  const q = useDuplicatesQuery(persona)
  return (
    <>
      <PageHeader
        title="Duplicate review"
        subtitle="Payments that may settle the same obligation twice, across ACH, wires, drawdowns and checks. Continuity only flags; it never sends or cancels a payment on its own."
      />
      <Query q={q}>
        {(cases) => {
          const open = cases.filter((c) => c.status === 'open')
          const closed = cases.filter((c) => c.status !== 'open')
          return (
            <div className="space-y-10">
              {open.length === 0 ? (
                <Panel card><Empty title="No possible duplicates to review" icon={<IconCheck size={20} />}>Recurring payments like rent and payroll are recognized and not flagged.</Empty></Panel>
              ) : (
                <div className="space-y-4">{open.map((c) => <DuplicateCard key={c.id} c={c} />)}</div>
              )}
              {closed.length > 0 && (
                <div>
                  <h2 className="mb-3 text-lg font-normal text-ink">Reviewed</h2>
                  <div className="space-y-4">{closed.map((c) => <DuplicateCard key={c.id} c={c} />)}</div>
                </div>
              )}
            </div>
          )
        }}
      </Query>
    </>
  )
}
