import type { SimulationState } from './types'

/** Where the guide wants the visitor to look next, so the sidebar can mark it. */
export function guideFocus(steps: SimulationState['steps']): string | null {
  const last = steps.filter((s) => s.done).at(-1)?.key
  return ({ duplicate_request: '/duplicates', partial_restoration: '/ops/customers', customer_recovery: '/recovery' } as Record<string, string>)[last ?? ''] ?? null
}
