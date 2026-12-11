import { useLiveQuery } from 'dexie-react-hooks'
import { db } from '../data/local/db'
import type { BillInstance, BillTemplate, Budget, Category, Comment, Goal, Household, LedgerEntry, Membership, Notification, OutboxItem, Profile } from '../types'

export function useBaytnaData() {
  const context = useLiveQuery(() => db.meta.get('current-household-id'), [], null)
  const userContext = useLiveQuery(() => db.meta.get('current-user-id'), [], null)
  const householdId = typeof context?.value === 'string' ? context.value : ''
  const userId = typeof userContext?.value === 'string' ? userContext.value : ''
  const entries = useLiveQuery<LedgerEntry[], LedgerEntry[]>(() => householdId ? db.ledger.where('household_id').equals(householdId).sortBy('occurred_at').then((items) => items.reverse()) : Promise.resolve([]), [householdId], [])
  const categories = useLiveQuery<Category[], Category[]>(() => db.categories.filter((category) => !category.household_id || category.household_id === householdId).sortBy('sort_order'), [householdId], [])
  const memberships = useLiveQuery<Membership[], Membership[]>(() => householdId ? db.memberships.where('household_id').equals(householdId).filter((membership) => !membership.left_at).toArray().then((rows) => [...new Map(rows.map((membership) => [membership.user_id, membership])).values()]) : Promise.resolve([]), [householdId], [])
  const memberIds = memberships.map((membership) => membership.user_id).sort().join('|')
  const profiles = useLiveQuery<Profile[], Profile[]>(() => memberships.length ? db.profiles.filter((profile) => memberships.some((membership) => membership.user_id === profile.id)).toArray() : Promise.resolve([]), [memberIds], [])
  const households = useLiveQuery<Household[], Household[]>(() => householdId ? db.households.where('id').equals(householdId).toArray() : Promise.resolve([]), [householdId], [])
  const bills = useLiveQuery<BillInstance[], BillInstance[]>(() => householdId ? db.bills.where('household_id').equals(householdId).sortBy('due_date') : Promise.resolve([]), [householdId], [])
  const templates = useLiveQuery<BillTemplate[], BillTemplate[]>(() => householdId ? db.billTemplates.where('household_id').equals(householdId).sortBy('created_at') : Promise.resolve([]), [householdId], [])
  const budgets = useLiveQuery<Budget[], Budget[]>(() => householdId ? db.budgets.where('household_id').equals(householdId).toArray() : Promise.resolve([]), [householdId], [])
  const goals = useLiveQuery<Goal[], Goal[]>(() => householdId ? db.goals.where('household_id').equals(householdId).toArray() : Promise.resolve([]), [householdId], [])
  const notifications = useLiveQuery<Notification[], Notification[]>(() => householdId ? db.notifications.where('household_id').equals(householdId).filter((item) => !userId || item.recipient_id === userId).toArray().then((items) => items.sort((a, b) => b.created_at.localeCompare(a.created_at))) : Promise.resolve([]), [householdId, userId], [])
  const comments = useLiveQuery<Comment[], Comment[]>(() => householdId ? db.comments.where('household_id').equals(householdId).sortBy('created_at_device').then((items) => items.reverse()) : Promise.resolve([]), [householdId], [])
  const outbox = useLiveQuery<OutboxItem[], OutboxItem[]>(() => db.outbox.where('status').anyOf('pending', 'needs_review').toArray(), [], [])
  return { entries, categories, profiles, households, members: memberships, bills, templates, budgets, goals, notifications, comments, outbox, userId, householdId }
}
