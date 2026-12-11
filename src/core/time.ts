import { DateTime } from 'luxon'

export const CAIRO_ZONE = 'Africa/Cairo'

export function nowISO(): string { return new Date().toISOString() }

export function cairoDateTime(value: string | Date = new Date()): DateTime {
  return typeof value === 'string' ? DateTime.fromISO(value, { zone: CAIRO_ZONE }) : DateTime.fromJSDate(value, { zone: CAIRO_ZONE })
}

export function monthKey(value: string | Date = new Date()): string {
  return cairoDateTime(value).toFormat('yyyy-MM')
}

export function cairoMonthRange(month: string): { start: string; end: string } {
  const start = DateTime.fromFormat(month, 'yyyy-MM', { zone: CAIRO_ZONE }).startOf('month')
  return { start: start.toUTC().toISO()!, end: start.plus({ months: 1 }).toUTC().toISO()! }
}

export function monthLabel(month: string, locale = 'ar-EG'): string {
  return DateTime.fromFormat(month, 'yyyy-MM', { zone: CAIRO_ZONE }).setLocale(locale).toFormat('LLLL yyyy')
}

export function shortDate(value: string, digits: 'latin' | 'arabic' = 'latin'): string {
  const text = cairoDateTime(value).setLocale('ar-EG').toFormat('d MMM')
  return digits === 'arabic' ? localizeDigits(text) : text
}

export function timeLabel(value: string, digits: 'latin' | 'arabic' = 'latin'): string {
  const text = cairoDateTime(value).toFormat('h:mm a').replace('AM', 'ص').replace('PM', 'م')
  return digits === 'arabic' ? localizeDigits(text) : text
}

export function dateTimeLabel(value: string, digits: 'latin' | 'arabic' = 'latin'): string {
  return `${shortDate(value, digits)} · ${timeLabel(value, digits)}`
}

export function localizeDigits(value: string): string {
  return value.replace(/\d/g, (digit) => '٠١٢٣٤٥٦٧٨٩'[Number(digit)])
}

export function localDateInputValue(value = new Date()): string {
  return cairoDateTime(value).toFormat('yyyy-MM-dd')
}

export function occurredAtFromDateInput(date: string): string {
  return DateTime.fromISO(date, { zone: CAIRO_ZONE }).endOf('day').toUTC().toISO()!
}

export function daysInMonth(month: string): number {
  return DateTime.fromFormat(month, 'yyyy-MM', { zone: CAIRO_ZONE }).daysInMonth ?? 0
}

export function dueDate(month: string, dueDay?: number | null, lastDay = false): string {
  const dt = DateTime.fromFormat(month, 'yyyy-MM', { zone: CAIRO_ZONE })
  const days = dt.daysInMonth ?? 0
  const day = lastDay ? days : Math.min(dueDay ?? days, days)
  return dt.set({ day }).toFormat('yyyy-MM-dd')
}

export function isFutureBeyond24Hours(occurredAt: string, now = new Date()): boolean {
  return new Date(occurredAt).getTime() > now.getTime() + 24 * 60 * 60 * 1000
}

export function createdAtClockSkew(createdAtDevice: string, serverNow = new Date()): boolean {
  return new Date(createdAtDevice).getTime() > serverNow.getTime() + 5 * 60 * 1000
}

export function tzOffsetMinutes(value = new Date()): number {
  return -cairoDateTime(value).offset
}

export function monthDiff(monthA: string, monthB: string): number {
  const a = DateTime.fromFormat(monthA, 'yyyy-MM', { zone: CAIRO_ZONE })
  const b = DateTime.fromFormat(monthB, 'yyyy-MM', { zone: CAIRO_ZONE })
  return Math.round(a.diff(b, 'months').months)
}
