import { useLiveQuery } from 'dexie-react-hooks'
import { db } from '../data/local/db'

export function useBaytnaData() {
  const entries = useLiveQuery(() => db.ledger.orderBy('occurred_at').reverse().toArray(), [], []) ?? []
  const categories = useLiveQuery(() => db.categories.orderBy('sort_order').toArray(), [], []) ?? []
  const profiles = useLiveQuery(() => db.profiles.toArray(), [], []) ?? []
  const members = useLiveQuery(() => db.memberships.filter((m) => !m.left_at).toArray(), [], []) ?? []
  const bills = useLiveQuery(() => db.bills.orderBy('due_date').toArray(), [], []) ?? []
  const templates = useLiveQuery(() => db.billTemplates.orderBy('created_at').toArray(), [], []) ?? []
  const budgets = useLiveQuery(() => db.budgets.toArray(), [], []) ?? []
  const goals = useLiveQuery(() => db.goals.toArray(), [], []) ?? []
  const notifications = useLiveQuery(() => db.notifications.orderBy('created_at').reverse().toArray(), [], []) ?? []
  const comments = useLiveQuery(() => db.comments.orderBy('created_at_device').reverse().toArray(), [], []) ?? []
  const outbox = useLiveQuery(() => db.outbox.where('status').anyOf('pending', 'needs_review').toArray(), [], []) ?? []
  return { entries, categories, profiles, members, bills, templates, budgets, goals, notifications, comments, outbox }
}
