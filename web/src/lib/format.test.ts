import { describe, expect, it } from 'vitest'
import { money, parseCents } from './format'

describe('parseCents', () => {
  it('parses dollars to integer cents without floating point error', () => {
    expect(parseCents('48,250.00')).toBe(4_825_000)
    expect(parseCents('$0.01')).toBe(1)
    expect(parseCents('212480.17')).toBe(21_248_017)
    expect(parseCents('0.29')).toBe(29) // 0.29 * 100 = 28.999999999999996 in floats
    expect(parseCents('7.5')).toBe(750)
  })
  it('rejects sub-cent and malformed amounts', () => {
    for (const bad of ['1.001', 'abc', '', '-5', '1.2.3']) expect(parseCents(bad)).toBeNull()
  })
})

describe('money', () => {
  it('formats signed cents', () => {
    expect(money(-4_825_000)).toBe('−$48,250.00')
    expect(money(150, { sign: true })).toBe('+$1.50')
  })
})
