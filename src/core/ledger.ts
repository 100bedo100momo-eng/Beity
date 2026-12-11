import type { EntryType, LedgerBalance, LedgerEntry, MemberDues, ReportSummary } from '../types'
import { cairoDateTime, cairoMonthRange } from './time'
import { sumMinor } from './money'

export function activeEntries(entries: LedgerEntry[]): LedgerEntry[] {
  // A remote pull can contain the same id more than once while two devices converge.
  // Collapse ids before calculating anything, and never mutate the Dexie/query result.
  const unique = [...new Map(entries.map((entry) => [entry.id, entry])).values()]
  const reversed = new Set(unique.filter((entry) => entry.type === 'reversal' && entry.reverses_entry_id).map((entry) => entry.reverses_entry_id!))
  return unique
    .filter((entry) => entry.type !== 'reversal' && !entry.duplicate_flag && !reversed.has(entry.id))
    .sort((a, b) => a.occurred_at.localeCompare(b.occurred_at) || a.id.localeCompare(b.id))
}

export function calculateBalance(entries: LedgerEntry[]): LedgerBalance {
  const active = activeEntries(entries)
  return {
    totalDeposits: sumMinor(active.filter((e) => e.type === 'deposit').map((e) => e.amount_minor)),
    totalExpenses: sumMinor(active.filter((e) => e.type === 'expense').map((e) => e.amount_minor)),
    fundExpenses: sumMinor(active.filter((e) => e.type === 'expense' && e.payer_source === 'fund').map((e) => e.amount_minor)),
    totalSettlements: sumMinor(active.filter((e) => e.type === 'settlement').map((e) => e.amount_minor)),
    goalDeposits: sumMinor(active.filter((e) => e.type === 'goal_deposit').map((e) => e.amount_minor)),
    goalWithdrawals: sumMinor(active.filter((e) => e.type === 'goal_withdrawal').map((e) => e.amount_minor)),
    fundBalanceMinor: sumMinor(active.filter((e) => e.type === 'deposit').map((e) => e.amount_minor))
      - sumMinor(active.filter((e) => e.type === 'expense' && e.payer_source === 'fund').map((e) => e.amount_minor))
      - sumMinor(active.filter((e) => e.type === 'settlement').map((e) => e.amount_minor))
      - sumMinor(active.filter((e) => e.type === 'goal_deposit').map((e) => e.amount_minor))
      + sumMinor(active.filter((e) => e.type === 'goal_withdrawal').map((e) => e.amount_minor))
  }
}

export function calculateDues(entries: LedgerEntry[], memberIds: string[]): MemberDues[] {
  const active = activeEntries(entries)
  return memberIds.map((userId) => ({
    userId,
    dueMinor: sumMinor(active.filter((entry) => entry.type === 'expense' && entry.payer_source === 'own_pocket' && entry.author_id === userId).map((entry) => entry.amount_minor))
      - sumMinor(active.filter((entry) => entry.type === 'settlement' && entry.settled_user_id === userId).map((entry) => entry.amount_minor))
  }))
}

export function entriesForMonth(entries: LedgerEntry[], month: string): LedgerEntry[] {
  const { start, end } = cairoMonthRange(month)
  return activeEntries(entries).filter((entry) => entry.occurred_at >= start && entry.occurred_at < end)
}

export function reportMonth(entries: LedgerEntry[], month: string): ReportSummary {
  const list = entriesForMonth(entries, month)
  const expenses = list.filter((entry) => entry.type === 'expense')
  const byCategoryMap = new Map<string | null, number>()
  const byAuthorMap = new Map<string, { deposits: number; expenses: number }>()
  const byDay = new Map<string, number>()
  for (const entry of list) {
    if (!byAuthorMap.has(entry.author_id)) byAuthorMap.set(entry.author_id, { deposits: 0, expenses: 0 })
    const person = byAuthorMap.get(entry.author_id)!
    if (entry.type === 'deposit') person.deposits += entry.amount_minor
    if (entry.type === 'expense') {
      person.expenses += entry.amount_minor
      byCategoryMap.set(entry.category_id ?? null, (byCategoryMap.get(entry.category_id ?? null) ?? 0) + entry.amount_minor)
      const day = cairoDateTime(entry.occurred_at).toFormat('yyyy-MM-dd')
      byDay.set(day, (byDay.get(day) ?? 0) + entry.amount_minor)
    }
  }
  const busiest = [...byDay.entries()].sort((a, b) => b[1] - a[1])[0]
  return {
    deposits: sumMinor(list.filter((e) => e.type === 'deposit').map((e) => e.amount_minor)),
    expenses: sumMinor(expenses.map((e) => e.amount_minor)),
    fundExpenses: sumMinor(expenses.filter((e) => e.payer_source === 'fund').map((e) => e.amount_minor)),
    ownPocketExpenses: sumMinor(expenses.filter((e) => e.payer_source === 'own_pocket').map((e) => e.amount_minor)),
    net: sumMinor(list.filter((e) => e.type === 'deposit').map((e) => e.amount_minor)) - sumMinor(expenses.map((e) => e.amount_minor)),
    exceptional: expenses.filter((e) => e.is_exceptional),
    important: list.filter((e) => e.is_important),
    byCategory: [...byCategoryMap.entries()].map(([categoryId, total]) => ({ categoryId, total })).sort((a, b) => b.total - a.total),
    byAuthor: [...byAuthorMap.entries()].map(([authorId, values]) => ({ authorId, ...values })),
    largest: [...expenses].sort((a, b) => b.amount_minor - a.amount_minor).slice(0, 10),
    busiestDay: busiest ? { date: busiest[0], total: busiest[1] } : null
  }
}

export function validateSplits(amountMinor: number, splits: Array<{ category_id: string; amount_minor: number }> | null | undefined): boolean {
  if (!splits?.length) return true
  return splits.every((split) => Number.isSafeInteger(split.amount_minor) && split.amount_minor > 0)
    && sumMinor(splits.map((split) => split.amount_minor)) === amountMinor
}

export function signedEffect(entry: LedgerEntry): number {
  if (entry.type === 'deposit' || entry.type === 'goal_withdrawal') return entry.amount_minor
  if (entry.type === 'expense' && entry.payer_source === 'fund') return -entry.amount_minor
  if (entry.type === 'settlement' || entry.type === 'goal_deposit') return -entry.amount_minor
  return 0
}

export function entryLabel(entry: LedgerEntry): string {
  const labels: Record<EntryType, string> = {
    deposit: 'إيداع', expense: 'مصروف', settlement: 'تسوية', reversal: 'عكس عملية', goal_deposit: 'تحويل لهدف', goal_withdrawal: 'سحب من هدف'
  }
  return labels[entry.type]
}

export function validateLedgerEntry(entry: LedgerEntry): boolean {
  if (!Number.isSafeInteger(entry.amount_minor) || entry.amount_minor <= 0) return false
  if (!entry.household_id || !entry.author_id || !entry.occurred_at || !entry.created_at_device) return false
  if (entry.type === 'reversal' && !entry.reverses_entry_id) return false
  if (entry.type !== 'reversal' && entry.reverses_entry_id) return false
  if (entry.type === 'settlement' && !entry.settled_user_id) return false
  if ((entry.type === 'goal_deposit' || entry.type === 'goal_withdrawal') && !entry.goal_id) return false
  if (entry.splits && !validateSplits(entry.amount_minor, entry.splits)) return false
  return true
}

export function ledgerChecksum(entries: LedgerEntry[]): { entries: number; totalMinor: number; idHash: string } {
  const active = activeEntries(entries)
  // This is intentionally deterministic and portable; the server uses the same ordered id list
  // as a lightweight daily divergence signal, not as a security signature.
  const ids = active.map((entry) => entry.id).sort().join(',')
  let hash = 2166136261
  for (let index = 0; index < ids.length; index += 1) {
    hash ^= ids.charCodeAt(index)
    hash = Math.imul(hash, 16777619)
  }
  return { entries: active.length, totalMinor: sumMinor(active.map((entry) => entry.amount_minor)), idHash: (hash >>> 0).toString(16).padStart(8, '0') }
}
