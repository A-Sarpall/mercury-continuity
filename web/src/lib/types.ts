// Shapes returned by the Continuity API (see api/src/Continuity/Views.hs).
// Money is always integer cents; timestamps are ISO-8601 UTC strings.

export type Cents = number

export interface User {
  id: string
  name: string
  email: string
  role: 'admin' | 'bookkeeper' | 'ops_agent' | 'ops_lead'
  title: string
  orgId: string | null
  orgName: string | null
  interface: 'customer' | 'ops'
}

export type TxnStatus = 'pending' | 'sent' | 'cancelled' | 'failed' | 'reversed' | 'blocked'
export type ImpactKind = 'cancelled' | 'delayed' | 'at_risk' | 'completed_late'

export interface Obligation {
  id: string
  kind: 'bill' | 'payroll_run' | 'rent' | 'tax'
  reference: string
  description: string
  amountCents: Cents
  dueAt: string
  employeeCount: number | null
}

export interface TxnImpact {
  incidentId: string
  impact: ImpactKind
  certainty: 'confirmed' | 'estimated'
  explanation: string
}

export interface Txn {
  id: string
  accountId: string
  accountName: string | null
  accountLast4: string | null
  partnerBank: string | null
  partnerBankId: string | null
  counterpartyId: string | null
  counterpartyName: string
  amountCents: Cents
  direction: 'incoming' | 'outgoing'
  kind: string
  /** 'simulation' (synthetic) or 'mercury_sandbox' (imported read-only from Mercury's sandbox) */
  source: 'simulation' | 'mercury_sandbox'
  rail: string
  railLabel: string
  status: TxnStatus
  createdAt: string
  postedAt: string | null
  estimatedDeliveryDate: string | null
  failedAt: string | null
  reasonForFailure: string | null
  externalMemo: string | null
  bankDescription: string | null
  initiatedBy: string
  resourceVersion: number
  obligation: Obligation | null
  impact: TxnImpact | null
  duplicateCaseIds: string[]
}

export interface IncidentUpdate {
  status: string
  body: string
  customerAction: string | null
  publishedAt: string
}

export interface Incident {
  id: string
  title: string
  summary: string
  status: 'investigating' | 'identified' | 'monitoring' | 'resolved'
  severity: 'minor' | 'major' | 'critical'
  partnerBanks: { id: string; name: string }[]
  rails: { id: string; label: string; restored: boolean }[]
  directions: string[]
  windowStart: string
  windowEnd: string | null
  resolvedAt: string | null
  createdAt: string
  lastUpdateAt: string | null
  updates: IncidentUpdate[]
}

export interface ImpactBucket {
  count: number
  amountCents: Cents
}

export interface ImpactSummary {
  transactions: number
  amountCents: Cents
  confirmedCents: Cents
  estimatedCents: Cents
  byImpact: Record<ImpactKind, ImpactBucket>
}

export interface Account {
  id: string
  name: string
  kind: string
  last4: string
  partnerBank: string | null
  partnerBankId: string
  currentCents: Cents
  availableCents: Cents
}

export interface Overview {
  org: { id: string; name: string; industry: string; description: string; dataSource: 'simulation' | 'mercury_sandbox' }
  now: string
  accounts: Account[]
  totals: { availableCents: Cents }
  pending: { incomingCents: Cents; incomingCount: number; outgoingCents: Cents; outgoingCount: number }
  upcoming: { obligation: Obligation; counterpartyId: string; covered: boolean; paymentStatuses: TxnStatus[] }[]
  incidents: { incident: Incident; impact: ImpactSummary }[]
  impact: ImpactSummary
  recovery: { open: number; openCustomer: number; openMercury: number; done: number; total: number; nextDueAt: string | null }
  duplicates: { open: number; openExposureCents: Cents }
  recent: Txn[]
}

export interface CustomerIncident {
  incident: Incident
  impact: ImpactSummary
  affectedAccounts: string[]
  yourBanks: string[]
  transactions: Txn[]
}

export interface Reason {
  signal: string
  detail: string
  points: number
}

export interface DuplicateCase {
  id: string
  status: 'open' | 'confirmed' | 'dismissed' | 'resolved'
  score: number
  confidence: 'high' | 'medium'
  conditional: boolean
  reasons: Reason[]
  counterEvidence: Reason[]
  riskSummary: string
  exposureCents: Cents
  decisionNote: string | null
  decidedBy: string | null
  decidedAt: string | null
  detectedAt: string
  transactionIds: string[]
  transactions: Txn[]
  /** the only payment Mercury may stop for this case (confirmed, non-conditional pairs); null otherwise */
  cancellationTargetId: string | null
}

export interface Task {
  id: string
  kind: string
  title: string
  detail: string
  owner: 'customer' | 'mercury'
  ownerRole: 'admin' | 'bookkeeper' | 'ops'
  dueAt: string | null
  priority: number
  status: 'open' | 'done' | 'not_applicable'
  completedBy: string | null
  completedAt: string | null
  createdAt: string
  transactionId: string | null
  duplicateCaseId: string | null
  obligationId: string | null
  incidentId: string | null
  orgId: string
  orgName?: string | null
  decisionBacked: boolean
}

export interface Authorization {
  id: string
  counterpartyName: string
  limitCents: Cents
  originalLimitCents: Cents
  reduced: boolean
  updatedAt: string
}

export interface Recovery {
  tasks: Task[]
  userNames: Record<string, string>
  progress: { done: number; total: number; percent: number }
  authorizations: Authorization[]
}

export interface TxnDetail {
  transaction: Txn
  counterparty: { id: string; name: string; category: string; destinationLast4: string | null } | null
  history: { from: string | null; to: string; at: string; version: number; eventId: string | null }[]
  incident: Incident | null
  related: Txn[]
  duplicates: DuplicateCase[]
  nextSteps: Task[]
}

export interface DuplicateWarning {
  transactionId: string
  score: number
  confidence: 'high' | 'medium'
  summary: string
  reasons: Reason[]
  counterEvidence: Reason[]
  /** the existing payment was cancelled; a risk only if its originator re-initiates it */
  conditional: boolean
  existing: { status: TxnStatus; rail: string; amountCents: Cents; createdAt: string; memo: string | null }
}

export interface Payees {
  accounts: { id: string; name: string; last4: string; partnerBank: string | null }[]
  counterparties: { id: string; name: string; category: string }[]
}

export interface OpsDashboard {
  affectedBusinesses: number
  affectedTransactions: number
  impact: ImpactSummary
  payroll: { exposureCents: Cents; runs: number; employees: number }
  duplicates: { open: number; openExposureCents: Cents; high: number; confirmed: number; prevented: number; total: number }
  recovery: { unresolvedBusinesses: number; tasksDone: number; tasksTotal: number; percent: number; mercuryOpen: number }
  events: { received: number; deliveries: number; byOutcome: Record<string, number> }
  activeIncidents: number
  byRail: Record<string, Cents>
}

export interface OpsIncident {
  incident: Incident
  impact: ImpactSummary
  businesses: number
}

export interface OpsCustomerRow {
  id: string
  name: string
  industry: string
  partnerBanks: string[]
  impact: ImpactSummary
  openTasks: number
  doneTasks: number
  openDuplicates: number
  status: 'unaffected' | 'recovering' | 'monitoring' | 'recovered'
}

export interface AuditEntry {
  id: number
  at: string
  actorId: string
  actorType: string
  orgId: string | null
  action: string
  entityType: string
  entityId: string
  summary: string
  before: unknown
  after: unknown
}

export interface WebhookEvent {
  id: string
  resourceType: string
  resourceId: string
  operationType: string
  resourceVersion: number
  occurredAt: string
  receivedAt: string
  deliveryCount: number
  outcome: string
  outcomeDetail: string
  orgId: string | null
  payload: unknown
}

export interface OpsCustomerDetail {
  org: { id: string; name: string; industry: string; description: string }
  users: { id: string; name: string; role: string; title: string }[]
  accounts: { id: string; name: string; last4: string; partnerBank: string | null }[]
  impact: ImpactSummary
  affectedTransactions: Txn[]
  duplicates: DuplicateCase[]
  tasks: Task[]
  authorizations: { id: string; limitCents: Cents; originalLimitCents: Cents }[]
  statusHistory: { transactionId: string; counterpartyName: string; from: string | null; to: string; at: string; version: number; eventId: string | null }[]
  audit: AuditEntry[]
  events: WebhookEvent[]
}

export interface IncidentPreview {
  businesses: number
  transactions: number
  amountCents: Cents
  byImpact: Record<ImpactKind, number>
  byOrg: { orgId: string; name: string; transactions: number; amountCents: Cents }[]
}

export interface SimulationState {
  now: string
  next: string | null
  steps: { key: string; title: string; description: string; clock: string; done: boolean }[]
}

export interface StepLogEntry {
  kind: 'note' | 'event'
  text: string
  eventId?: string
  outcome?: string
  detail?: string
  replayed?: string[]
}
