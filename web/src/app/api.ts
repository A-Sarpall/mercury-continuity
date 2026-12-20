import { createApi, fetchBaseQuery, type BaseQueryFn, type FetchArgs, type FetchBaseQueryError } from '@reduxjs/toolkit/query/react'
import type {
  AuditEntry, CustomerIncident, DuplicateCase, DuplicateWarning, IncidentPreview, OpsCustomerDetail,
  OpsCustomerRow, OpsDashboard, OpsIncident, Overview, Payees, Recovery, SimulationState, StepLogEntry,
  Task, Txn, TxnDetail, User, WebhookEvent,
} from '../lib/types'
import type { RootState } from './store'
import { API_BASE, createWorld, PUBLIC_DEMO, worldId } from './world'

/*
  One cache, one invalidation rule. Every mutation in either interface (or the
  simulator) can change derived state for both the customer and operations
  views, so mutations invalidate the shared 'World' tag. This is why the two
  interfaces never disagree: they re-read the same server state.
*/
const TAGS = ['World', 'Session'] as const

const rawBaseQuery = fetchBaseQuery({
  baseUrl: API_BASE,
  prepareHeaders: (headers, { getState }) => {
    headers.set('X-Demo-User', (getState() as RootState).session.persona)
    const world = worldId()
    if (world) headers.set('X-Demo-World', world)
    return headers
  },
})

/** In the hosted demo, an expired world (evicted after idling) is replaced with a fresh one, once. */
let recovering: Promise<void> | null = null
const baseQuery: BaseQueryFn<string | FetchArgs, unknown, FetchBaseQueryError> = async (args, api, extra) => {
  const result = await rawBaseQuery(args, api, extra)
  if (PUBLIC_DEMO && result.error?.status === 410) {
    recovering ??= (async () => {
      localStorage.removeItem('continuity.world')
      await createWorld()
      window.location.reload()
    })()
    await recovering
  }
  return result
}

export const api = createApi({
  reducerPath: 'api',
  baseQuery,
  tagTypes: TAGS,
  endpoints: (b) => ({
    personas: b.query<User[], void>({ query: () => 'session/personas', providesTags: ['Session'] }),
    me: b.query<User, string>({ query: () => 'session/me', providesTags: ['Session'] }),

    overview: b.query<Overview, string>({ query: () => 'customer/overview', providesTags: ['World'] }),
    customerIncidents: b.query<CustomerIncident[], string>({ query: () => 'customer/incidents', providesTags: ['World'] }),
    transactions: b.query<{ transactions: Txn[]; total: number }, { persona: string; q?: string; status?: string; rail?: string; impact?: string; direction?: string }>({
      query: ({ persona: _p, ...params }) => ({ url: 'customer/transactions', params }),
      providesTags: ['World'],
    }),
    transaction: b.query<TxnDetail, { persona: string; id: string }>({ query: ({ id }) => `customer/transactions/${id}`, providesTags: ['World'] }),
    duplicates: b.query<DuplicateCase[], string>({ query: () => 'customer/duplicates', providesTags: ['World'] }),
    recovery: b.query<Recovery, string>({ query: () => 'customer/recovery', providesTags: ['World'] }),
    payees: b.query<Payees, string>({ query: () => 'customer/payees', providesTags: ['World'] }),

    decideDuplicate: b.mutation<unknown, { id: string; decision: 'confirmed' | 'dismissed'; note?: string }>({
      query: ({ id, ...body }) => ({ url: `customer/duplicates/${id}/decision`, method: 'POST', body }),
      invalidatesTags: ['World'],
    }),
    completeTask: b.mutation<unknown, { id: string; note?: string }>({
      query: ({ id, ...body }) => ({ url: `customer/tasks/${id}/complete`, method: 'POST', body }),
      invalidatesTags: ['World'],
    }),
    setLimit: b.mutation<unknown, { id: string; limitCents: number }>({
      query: ({ id, ...body }) => ({ url: `customer/authorizations/${id}/limit`, method: 'POST', body }),
      invalidatesTags: ['World'],
    }),
    precheck: b.mutation<{ warnings: DuplicateWarning[] }, PaymentBody>({
      query: (body) => ({ url: 'customer/payments/precheck', method: 'POST', body }),
    }),
    sendPayment: b.mutation<{ transactionId: string }, PaymentBody>({
      query: (body) => ({ url: 'customer/payments', method: 'POST', body }),
      invalidatesTags: ['World'],
    }),

    opsDashboard: b.query<OpsDashboard, string>({ query: () => 'ops/dashboard', providesTags: ['World'] }),
    opsIncidents: b.query<OpsIncident[], string>({ query: () => 'ops/incidents', providesTags: ['World'] }),
    opsCustomers: b.query<OpsCustomerRow[], string>({ query: () => 'ops/customers', providesTags: ['World'] }),
    opsCustomer: b.query<OpsCustomerDetail, { persona: string; id: string }>({ query: ({ id }) => `ops/customers/${id}`, providesTags: ['World'] }),
    opsTasks: b.query<Task[], string>({ query: () => 'ops/tasks', providesTags: ['World'] }),
    opsAudit: b.query<AuditEntry[], { persona: string; org?: string }>({ query: ({ org }) => ({ url: 'ops/audit', params: org ? { org } : {} }), providesTags: ['World'] }),
    opsEvents: b.query<WebhookEvent[], string>({ query: () => 'ops/events', providesTags: ['World'] }),
    previewIncident: b.mutation<IncidentPreview, IncidentBody>({ query: (body) => ({ url: 'ops/incidents/preview', method: 'POST', body }) }),
    createIncident: b.mutation<{ id: string }, IncidentBody>({ query: (body) => ({ url: 'ops/incidents', method: 'POST', body }), invalidatesTags: ['World'] }),
    publishUpdate: b.mutation<unknown, { id: string; status: string; body: string; customerAction?: string; restoredRails?: string[] }>({
      query: ({ id, ...body }) => ({ url: `ops/incidents/${id}/updates`, method: 'POST', body }),
      invalidatesTags: ['World'],
    }),
    resolveIncident: b.mutation<unknown, { id: string; body: string; customerAction?: string }>({
      query: ({ id, ...body }) => ({ url: `ops/incidents/${id}/resolve`, method: 'POST', body }),
      invalidatesTags: ['World'],
    }),
    opsCompleteTask: b.mutation<unknown, { id: string; note?: string }>({
      query: ({ id, ...body }) => ({ url: `ops/tasks/${id}/complete`, method: 'POST', body }),
      invalidatesTags: ['World'],
    }),
    opsCancel: b.mutation<unknown, { id: string; reason: string }>({
      query: ({ id, ...body }) => ({ url: `ops/transactions/${id}/cancel`, method: 'POST', body }),
      invalidatesTags: ['World'],
    }),

    simulation: b.query<SimulationState, void>({ query: () => 'simulation', providesTags: ['World'] }),
    runStep: b.mutation<{ log: StepLogEntry[] }, string>({ query: (key) => ({ url: `simulation/steps/${key}`, method: 'POST' }), invalidatesTags: ['World'] }),
    reset: b.mutation<unknown, void>({ query: () => ({ url: 'simulation/reset', method: 'POST' }), invalidatesTags: ['World', 'Session'] }),
  }),
})

export interface PaymentBody {
  accountId: string
  counterpartyId: string
  amountCents: number
  rail: string
  memo: string
  acknowledgeDuplicates?: boolean
}

export interface IncidentBody {
  title: string
  summary: string
  severity: string
  partnerBankIds: string[]
  rails: string[]
  directions: string[]
  windowStart: string
  windowEnd?: string | null
  firstUpdate?: string
}

export function errorMessage(e: unknown): string {
  const err = e as FetchBaseQueryError | undefined
  if (err && 'data' in err && err.data && typeof err.data === 'object' && 'error' in err.data) {
    return String((err.data as { error: unknown }).error)
  }
  if (err && 'status' in err && err.status === 'FETCH_ERROR') return 'Cannot reach the Continuity API. Is it running on port 8000?'
  return 'Something went wrong.'
}

export const {
  usePersonasQuery, useMeQuery, useOverviewQuery, useCustomerIncidentsQuery, useTransactionsQuery, useTransactionQuery,
  useDuplicatesQuery, useRecoveryQuery, usePayeesQuery, useDecideDuplicateMutation, useCompleteTaskMutation,
  useSetLimitMutation, usePrecheckMutation, useSendPaymentMutation, useOpsDashboardQuery, useOpsIncidentsQuery,
  useOpsCustomersQuery, useOpsCustomerQuery, useOpsTasksQuery, useOpsAuditQuery, useOpsEventsQuery,
  usePreviewIncidentMutation, useCreateIncidentMutation, usePublishUpdateMutation, useResolveIncidentMutation,
  useOpsCompleteTaskMutation, useOpsCancelMutation, useSimulationQuery, useRunStepMutation, useResetMutation,
} = api
