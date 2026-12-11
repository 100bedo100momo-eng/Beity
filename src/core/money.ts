import type { Digits } from '../types'

/** All money in the app is an integer number of piastres. No floating point arithmetic. */
export function normalizeDigits(value: string): string {
  return value
    .replace(/[٠-٩]/g, (digit) => String('٠١٢٣٤٥٦٧٨٩'.indexOf(digit)))
    .replace(/[۰-۹]/g, (digit) => String('۰۱۲۳۴۵۶۷۸۹'.indexOf(digit)))
    .replace(/٫/g, '.')
    .replace(/٬/g, ',')
}

export function parseMinor(value: string | number): number {
  const raw = normalizeDigits(String(value)).trim().replace(/جنيه|ج/g, '').replace(/\s/g, '')
  if (!raw) return 0
  const cleaned = raw.replace(/,/g, '')
  // Never round or truncate user input: a third decimal is invalid, not a hidden float.
  if (!/^\d+(\.\d{0,2})?$/.test(cleaned)) return 0
  const [pounds, piastres = ''] = cleaned.split('.')
  const minor = Number(`${pounds}${piastres.padEnd(2, '0')}`)
  return Number.isSafeInteger(minor) && minor > 0 ? minor : 0
}

export function isMinor(value: unknown): value is number {
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= 0
}

export function minorToPounds(minor: number): number {
  if (!Number.isSafeInteger(minor)) throw new Error('المبلغ لازم يكون رقم صحيح بالقروش')
  return Math.trunc(minor / 100)
}

export function formatMinor(minor: number, digits: Digits = 'latin', withCurrency = false): string {
  const safe = Number.isFinite(minor) ? Math.trunc(minor) : 0
  const sign = safe < 0 ? '−' : ''
  const absolute = Math.abs(safe)
  const pounds = Math.trunc(absolute / 100)
  const piastres = absolute % 100
  const grouped = new Intl.NumberFormat('en-US', { maximumFractionDigits: 0 }).format(pounds)
  const text = piastres === 0 ? `${sign}${grouped}` : `${sign}${grouped}.${String(piastres).padStart(2, '0')}`
  const withDigits = digits === 'arabic'
    ? text.replace(/\d/g, (d) => '٠١٢٣٤٥٦٧٨٩'[Number(d)])
    : text
  return withCurrency ? `${withDigits} جنيه` : withDigits
}

export function formatSignedMinor(minor: number, digits: Digits = 'latin'): string {
  return `${minor > 0 ? '+' : ''}${formatMinor(minor, digits, true)}`
}

export function formatPercent(numerator: number, denominator: number, digits: Digits = 'latin'): string {
  if (!denominator) return digits === 'arabic' ? '٠٪' : '0%'
  const value = Math.round((numerator * 10000) / denominator) / 100
  const text = `${value.toFixed(value % 1 === 0 ? 0 : 1)}%`
  return digits === 'arabic' ? text.replace(/\d/g, (d) => '٠١٢٣٤٥٦٧٨٩'[Number(d)]) : text
}

export function sumMinor(values: Iterable<number>): number {
  let total = 0
  for (const value of values) total += Math.trunc(value)
  return total
}

export function clampMinor(value: number, min = 0, max = Number.MAX_SAFE_INTEGER): number {
  return Math.min(max, Math.max(min, Math.trunc(value)))
}
