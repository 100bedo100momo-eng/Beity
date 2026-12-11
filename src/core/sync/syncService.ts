import { db, currentHouseholdId, currentUserId, markOutboxSent, pendingOutbox } from '../../data/local/db'
import { supabase } from '../../data/remote/supabase'
import type { BillInstance, BillTemplate, Budget, Comment, Goal, LedgerEntry, Notification, OutboxItem } from '../../types'
import { nowISO } from '../time'

export type SyncSnapshot = { status: 'synced' | 'syncing' | 'offline'; pending: number; lastSyncAt?: string; lastError?: string }

type Listener = (snapshot: SyncSnapshot) => void
const listeners = new Set<Listener>()
let snapshot: SyncSnapshot = { status: 'synced', pending: 0 }
let timer: number | undefined
let started = false
const channel = typeof BroadcastChannel !== 'undefined' ? new BroadcastChannel('baytna-sync') : null

function publish(next: Partial<SyncSnapshot>): void {
  snapshot = { ...snapshot, ...next }
  listeners.forEach((listener) => listener(snapshot))
  channel?.postMessage({ type: 'sync-state', snapshot })
}

export function getSyncSnapshot(): SyncSnapshot { return snapshot }
export function subscribeSync(listener: Listener): () => void { listeners.add(listener); listener(snapshot); return () => listeners.delete(listener) }

function tableFor(name: OutboxItem['table']): string {
  return name === 'ledger_entries' ? 'ledger_entries' : name === 'entry_comments' ? 'entry_comments' : name === 'bill_templates' ? 'bill_templates' : name === 'bill_instances' ? 'bill_instances' : name
}

async function sendOne(item: OutboxItem): Promise<void> {
  if (!supabase) { await markOutboxSent(item.id); return }
  const { error } = await supabase.from(tableFor(item.table)).upsert(item.payload as never, { onConflict: 'id', ignoreDuplicates: false })
  if (error) {
    if (error.code === '23505' && item.table === 'ledger_entries' && (item.payload as LedgerEntry).type === 'reversal') {
      await markOutboxSent(item.id)
      return
    }
    throw error
  }
  await markOutboxSent(item.id)
}

async function pullRemote(): Promise<void> {
  if (!supabase) return
  const householdId = await currentHouseholdId()
  const [entries, templates, bills, budgets, goals, notifications, comments] = await Promise.all([
    supabase.from('ledger_entries').select('*').eq('household_id', householdId).order('occurred_at', { ascending: false }).limit(5000),
    supabase.from('bill_templates').select('*').eq('household_id', householdId),
    supabase.from('bill_instances').select('*').eq('household_id', householdId),
    supabase.from('budgets').select('*').eq('household_id', householdId),
    supabase.from('goals').select('*').eq('household_id', householdId),
    supabase.from('notifications').select('*').eq('recipient_id', await currentUserId()).order('created_at', { ascending: false }).limit(200),
    supabase.from('entry_comments').select('*').eq('household_id', householdId).order('created_at_device', { ascending: false }).limit(1000)
  ])
  if (entries.error) throw entries.error
  await db.transaction('rw', [db.ledger, db.billTemplates, db.bills, db.budgets, db.goals, db.notifications, db.comments], async () => {
    if (entries.data) await db.ledger.bulkPut(entries.data as LedgerEntry[])
    if (templates.data) await db.billTemplates.bulkPut(templates.data as BillTemplate[])
    if (bills.data) await db.bills.bulkPut(bills.data as BillInstance[])
    if (budgets.data) await db.budgets.bulkPut(budgets.data as Budget[])
    if (goals.data) await db.goals.bulkPut(goals.data as Goal[])
    if (notifications.data) await db.notifications.bulkPut(notifications.data as Notification[])
    if (comments.data) await db.comments.bulkPut(comments.data as Comment[])
    await db.meta.put({ key: 'last-server-received-at', value: nowISO() })
  })
}

async function lockAndRun(task: () => Promise<void>): Promise<void> {
  if ('locks' in navigator && navigator.locks?.request) {
    await navigator.locks.request('baytna-sync', { ifAvailable: true }, async (lock) => { if (lock) await task() })
  } else if (!snapshot.status || snapshot.status !== 'syncing') {
    await task()
  }
}

export async function syncNow(): Promise<void> {
  if (!navigator.onLine) {
    publish({ status: 'offline', pending: (await pendingOutbox()).length })
    return
  }
  await lockAndRun(async () => {
    publish({ status: 'syncing', pending: (await pendingOutbox()).length, lastError: undefined })
    try {
      if (supabase) {
        const { error: clockError } = await supabase.rpc('server_time')
        if (clockError) throw clockError
      }
      const queue = await pendingOutbox()
      for (const item of queue) {
        try { await sendOne(item) } catch (error) {
          const message = error instanceof Error ? error.message : 'تعذر الإرسال'
          await db.outbox.update(item.id, { attempts: item.attempts + 1, next_attempt_at: new Date(Date.now() + Math.min(300000, 1000 * 2 ** Math.min(item.attempts, 8))).toISOString(), error: message })
          if (item.attempts >= 5) await db.outbox.update(item.id, { status: 'needs_review' })
          throw error
        }
      }
      await pullRemote()
      publish({ status: 'synced', pending: (await pendingOutbox()).length, lastSyncAt: nowISO() })
      channel?.postMessage({ type: 'sync-requested' })
    } catch (error) {
      publish({ status: 'offline', pending: (await pendingOutbox()).length, lastError: error instanceof Error ? error.message : 'مشكلة مؤقتة' })
    }
  })
}

export function startSync(): () => void {
  if (started) return () => undefined
  started = true
  const onOnline = () => void syncNow()
  const onVisibility = () => { if (document.visibilityState === 'visible') void syncNow() }
  window.addEventListener('online', onOnline)
  document.addEventListener('visibilitychange', onVisibility)
  timer = window.setInterval(() => { if (document.visibilityState === 'visible') void syncNow() }, 30000)
  channel?.addEventListener('message', (event) => { if (event.data?.type === 'sync-requested') void syncNow() })
  const realtime = supabase?.channel('baytna-realtime')
    .on('postgres_changes', { event: '*', schema: 'public', table: 'ledger_entries' }, () => void syncNow())
    .on('postgres_changes', { event: '*', schema: 'public', table: 'notifications' }, () => void syncNow())
    .on('postgres_changes', { event: '*', schema: 'public', table: 'bill_instances' }, () => void syncNow())
  void realtime?.subscribe()
  void syncNow()
  return () => {
    window.removeEventListener('online', onOnline)
    document.removeEventListener('visibilitychange', onVisibility)
    if (timer) window.clearInterval(timer)
    if (realtime) void supabase?.removeChannel(realtime)
    channel?.close()
    started = false
  }
}

export function requestBackgroundSync(): void {
  const registration = navigator.serviceWorker?.ready
  void registration?.then((ready) => {
    const sync = (ready as ServiceWorkerRegistration & { sync?: { register: (tag: string) => Promise<void> } }).sync
    return sync?.register('baytna-outbox')
  })
}
