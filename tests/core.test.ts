import { describe, expect, it } from 'vitest'
import fc from 'fast-check'
import golden from './fixtures/golden.json'
import { activeEntries, calculateBalance, calculateDues, entriesForMonth, ledgerChecksum, reportMonth, validateLedgerEntry, validateSplits } from '../src/core/ledger'
import { formatMinor, parseMinor } from '../src/core/money'
import { cairoMonthRange, daysInMonth, dueDate, isFutureBeyond24Hours, createdAtClockSkew } from '../src/core/time'
import { deterministicBillId, uuidv7 } from '../src/core/ids'
import type { LedgerEntry } from '../src/types'

const entries = golden.entries as LedgerEntry[]

describe('فلوس بيتنا بالقروش', () => {
  it('matches the golden ledger result', () => {
    const balance = calculateBalance(entries)
    const dues = calculateDues(entries, ['a', 'b'])
    const report = reportMonth(entries, golden.month)
    expect(balance.totalDeposits).toBe(golden.expected.deposits)
    expect(balance.totalExpenses).toBe(golden.expected.expenses)
    expect(balance.fundBalanceMinor).toBe(golden.expected.fundBalanceMinor)
    expect(dues.find((item) => item.userId === 'a')?.dueMinor).toBe(golden.expected.aDue)
    expect(report.exceptional).toHaveLength(golden.expected.exceptional)
    expect(report.important).toHaveLength(golden.expected.important)
  })

  it('keeps arithmetic integer-only and formats exact piastres', () => {
    expect(parseMinor('٢٠٠')).toBe(20000)
    expect(parseMinor('200.50')).toBe(20050)
    expect(formatMinor(20050)).toBe('200.50')
    expect(formatMinor(-12500, 'arabic', true)).toBe('−١٢٥ جنيه')
    expect(parseMinor('20.125')).toBe(0)
    expect(parseMinor('١٢٫٥٠')).toBe(1250)
    expect(validateSplits(10000, [{ category_id: 'a', amount_minor: 2500 }, { category_id: 'b', amount_minor: 7500 }])).toBe(true)
    expect(validateSplits(10000, [{ category_id: 'a', amount_minor: 2500 }, { category_id: 'b', amount_minor: 7000 }])).toBe(false)
  })

  it('uses Cairo month boundaries across midnight and February', () => {
    const range = cairoMonthRange('2025-02')
    const inFebruary = '2025-02-28T21:30:00.000Z'
    expect(inFebruary >= range.start && inFebruary < range.end).toBe(true)
    expect(daysInMonth('2024-02')).toBe(29)
    expect(daysInMonth('2025-02')).toBe(28)
    expect(dueDate('2025-02', 31)).toBe('2025-02-28')
    expect(dueDate('2025-02', null, true)).toBe('2025-02-28')
  })

  it('does not lose a row to a reversal and sorts by occurred_at then id', () => {
    const reversed = { ...entries[1], id: '01900000-0000-7000-8000-000000000000', type: 'reversal' as const, reverses_entry_id: entries[1].id }
    const active = activeEntries([...entries, reversed])
    expect(active.some((entry) => entry.id === entries[1].id)).toBe(false)
    expect(active.every((entry, index) => index === 0 || active[index - 1].occurred_at <= entry.occurred_at)).toBe(true)
  })
})

describe('ساعة الموبايل والمعرّفات', () => {
  it('flags clock skew and future dates', () => {
    const now = new Date('2025-01-01T00:00:00.000Z')
    expect(createdAtClockSkew('2025-01-01T00:06:00.000Z', now)).toBe(true)
    expect(isFutureBeyond24Hours('2025-01-02T00:00:01.000Z', now)).toBe(true)
    expect(isFutureBeyond24Hours('2025-01-01T12:00:00.000Z', now)).toBe(false)
  })
  it('creates sortable UUID-shaped IDs and deterministic invoice IDs', () => {
    const one = uuidv7(1700000000000); const two = uuidv7(1700000001000)
    expect(one).toMatch(/^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-8[0-9a-f]{3}-[0-9a-f]{12}$/)
    expect(one < two).toBe(true)
    expect(deterministicBillId('template', '2025-02')).toBe(deterministicBillId('template', '2025-02'))
    expect(deterministicBillId('template', '2025-02')).not.toBe(deterministicBillId('template', '2025-03'))
  })

  it('rejects malformed ledger rows and produces a stable checksum', () => {
    expect(validateLedgerEntry(entries[0])).toBe(true)
    expect(validateLedgerEntry({ ...entries[0], amount_minor: 1.2 })).toBe(false)
    const checksum = ledgerChecksum([...entries].reverse())
    expect(checksum.entries).toBe(activeEntries(entries).length)
    expect(checksum.totalMinor).toBe(activeEntries(entries).reduce((sum, entry) => sum + entry.amount_minor, 0))
    expect(ledgerChecksum(entries)).toEqual(checksum)
  })
})

describe('مزامنة خاصية', () => {
  it('gives the same active balance regardless of delivery order or duplicates', () => {
    fc.assert(fc.property(fc.array(fc.record({ amount: fc.integer({ min: 1, max: 100000 }), kind: fc.constantFrom<'deposit' | 'expense'>('deposit', 'expense') })), (items) => {
      const make = (offset: number): LedgerEntry => ({ id: `01900000-0000-7000-8000-${String(offset).padStart(12, '0')}`, household_id: 'h', author_id: 'a', type: items[offset].kind, amount_minor: items[offset].amount, category_id: null, payer_source: 'fund', is_exceptional: false, is_important: false, occurred_at: `2025-02-${String((offset % 27) + 1).padStart(2, '0')}T10:00:00.000Z`, created_at_device: '2025-02-01T10:00:00.000Z', tz_offset_minutes: 120, clock_skew_flag: false, duplicate_flag: false })
      const clean = items.map((_, index) => make(index))
      const shuffled = [...clean].sort(() => Math.random() - .5)
      const withDuplicates = [...shuffled, ...shuffled.slice(0, Math.min(3, shuffled.length))]
      const deduped = [...new Map(withDuplicates.map((entry) => [entry.id, entry])).values()]
      expect(calculateBalance(clean).fundBalanceMinor).toBe(calculateBalance(deduped).fundBalanceMinor)
    }))
  })
})
