import { v4 as uuidv4, v5 as uuidv5 } from 'uuid'

export const BILL_NAMESPACE = '6f1c2a9e-3b7d-4c58-9a41-2d8e5b7c1f30'

/** UUID v7 shape, with the current millisecond in the sortable prefix. */
export function uuidv7(now = Date.now()): string {
  const hexTime = Math.floor(now).toString(16).padStart(12, '0').slice(-12)
  const random = uuidv4().replace(/-/g, '').slice(0, 20)
  const bytes = `${hexTime}7${random.slice(1, 4)}8${random.slice(4, 19)}`
  return `${bytes.slice(0, 8)}-${bytes.slice(8, 12)}-${bytes.slice(12, 16)}-${bytes.slice(16, 20)}-${bytes.slice(20, 32)}`
}

export function deterministicBillId(templateId: string, period: string): string {
  return uuidv5(`${templateId}|${period}`, BILL_NAMESPACE)
}

export function newId(): string { return uuidv7() }
