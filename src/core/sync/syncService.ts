import { db, currentHouseholdId, currentUserId, markOutboxSent, pendingOutbox, setCurrentContext } from '../../data/local/db'
import { supabase } from '../../data/remote/supabase'
import type { BillInstance, BillTemplate, Budget, Category, Comment, Goal, Household, LedgerEntry, Membership, Notification, OutboxItem, Profile } from '../../types'
import { ledgerChecksum } from '../ledger'
import { monthKey, nowISO } from '../time'

export type SyncSnapshot = {
  status: 'synced' | 'syncing' | 'offline' | 'needs_review'
  pending: number
  lastSyncAt?: string
  lastError?: string
  serverTime?: string
  clockSkewMinutes?: number
}

type Listener = (snapshot: SyncSnapshot) => void
const listeners = new Set<Listener>()
let snapshot: SyncSnapshot = { status: 'synced', pending: 0 }
let timer: number | undefined
let started = false
let realtimeChannel: ReturnType<NonNullable<typeof supabase>['channel']> | null = null
const channel = typeof BroadcastChannel !== 'undefined' ? new BroadcastChannel('baytna-sync') : null

function publish(next: Partial<SyncSnapshot>): void {
  snapshot = { ...snapshot, ...next }
  listeners.forEach((listener) => listener(snapshot))
  if (next.status || next.pending !== undefined) channel?.postMessage({ type: 'sync-state', snapshot })
}

export function getSyncSnapshot(): SyncSnapshot { return snapshot }
export function subscribeSync(listener: Listener): () => void { listeners.add(listener); listener(snapshot); return () => listeners.delete(listener) }

function isNetworkError(error: unknown): boolean {
  const value = error as { status?: number; code?: string; message?: string } | null
  if (!value) return true
  if (typeof value.status === 'number') return value.status === 0 || value.status >= 500
  return !value.code || value.code === 'FETCH_ERROR' || /network|fetch|offline|timeout/i.test(value.message ?? '')
}

function tableFor(name: OutboxItem['table']): string {
  if (name === 'ledger_entries') return 'ledger_entries'
  if (name === 'entry_comments') return 'entry_comments'
  if (name === 'bill_templates') return 'bill_templates'
  if (name === 'bill_instances') return 'bill_instances'
  if (name === 'push_subscriptions') return 'push_subscriptions'
  if (name === 'profiles') return 'profiles'
  if (name === 'attachments') return 'attachments'
  return name
}

async function markLocalSent(item: OutboxItem): Promise<void> {
  await markOutboxSent(item.id)
  const payload = item.payload as { id?: string }
  if (!payload.id) return
  if (item.table === 'ledger_entries') await db.ledger.update(payload.id, { sync_state: 'sent' })
  if (item.table === 'attachments') await db.attachments.update(payload.id, { sync_state: 'sent' })
}

async function uploadAttachmentForEntry(entryId: string): Promise<string | null> {
  if (!supabase) return null
  const attachment = await db.attachments.where('entry_id').equals(entryId).first()
  if (!attachment) return null
  if (attachment.remote_path && attachment.sync_state === 'sent') return attachment.remote_path
  const remotePath = `${attachment.household_id}/${attachment.entry_id}/${attachment.id}.webp`
  const upload = await supabase.storage.from('receipts').upload(remotePath, attachment.blob, { contentType: attachment.mime_type, upsert: true })
  if (upload.error) throw upload.error
  await db.attachments.update(attachment.id, { remote_path: remotePath, sync_state: 'sent' })
  const attachmentOutbox = await db.outbox.toArray()
  const queued = attachmentOutbox.find((queuedItem) => queuedItem.table === 'attachments' && (queuedItem.payload as { id?: string }).id === attachment.id)
  if (queued) await markOutboxSent(queued.id)
  return remotePath
}

async function sendOne(item: OutboxItem): Promise<void> {
  if (!supabase) { await markLocalSent(item); return }
  const table = tableFor(item.table)
  if (item.table === 'attachments') {
    const attachment = await db.attachments.get((item.payload as { id: string }).id)
    if (!attachment) { await markLocalSent(item); return }
    const remotePath = `${attachment.household_id}/${attachment.entry_id}/${attachment.id}.webp`
    const upload = await supabase.storage.from('receipts').upload(remotePath, attachment.blob, { contentType: attachment.mime_type, upsert: true })
    if (upload.error) throw upload.error
    await db.attachments.update(attachment.id, { remote_path: remotePath })
    await db.ledger.where('id').equals(attachment.entry_id).modify({ attachment_path: remotePath })
    await markLocalSent(item)
    return
  }

  let payload = item.payload as Record<string, unknown>
  if (item.table === 'ledger_entries' || item.table === 'entry_comments') {
    // Upload a receipt before inserting its immutable ledger row, then persist
    // the final Storage path in the one server insert. The ledger is never updated.
    if (item.table === 'ledger_entries' && typeof payload.attachment_path === 'string' && payload.attachment_path.startsWith('local:')) {
      const path = await uploadAttachmentForEntry(String(payload.id))
      if (path) {
        payload = { ...payload, attachment_path: path }
        await db.ledger.update(String(payload.id), { attachment_path: path })
      }
    }
    // Append-only rows use INSERT. A duplicate primary key means the same id was
    // accepted by the server earlier, so treating it as success is idempotent.
    const result = await supabase.from(table).insert(payload as never)
    if (result.error && result.error.code !== '23505') throw result.error
    await markLocalSent(item)
    return
  }

  if (item.table === 'bill_instances') {
    const result = await supabase.from('bill_instances').insert(payload as never)
    if (result.error && result.error.code !== '23505') throw result.error
    await markLocalSent(item)
    return
  }
  if (item.table === 'notifications' && payload.id) {
    const { id, ...changes } = payload
    const result = await supabase.from('notifications').update(changes as never).eq('id', String(id))
    if (result.error) throw result.error
    await markLocalSent(item)
    return
  }
  if (item.table === 'profiles' && payload.id) {
    const { id, ...changes } = payload
    const result = await supabase.from('profiles').update(changes as never).eq('id', String(id))
    if (result.error) throw result.error
    await markLocalSent(item)
    return
  }

  // Editable records carry a version. Do not overwrite a newer copy from the
  // other phone; leave the item visible in Review for an explicit decision.
  if (payload.id && ['goals', 'bill_templates', 'budgets'].includes(item.table)) {
    if (item.operation === 'insert') {
      const result = await supabase.from(table).insert(payload as never)
      if (result.error && result.error.code !== '23505') throw result.error
      await markLocalSent(item)
      return
    }
    const current = await supabase.from(table).select('id,version').eq('id', String(payload.id)).maybeSingle()
    if (current.error) throw current.error
    const serverVersion = (current.data as { version?: number } | null)?.version
    if (serverVersion !== undefined && item.base_version !== undefined && item.base_version !== null && serverVersion !== item.base_version) {
      throw Object.assign(new Error('التعديل اتعارض مع نسخة أحدث على الموبايل التاني'), { code: 'VERSION_CONFLICT', status: 409 })
    }
    if (current.data) {
      const fields: Record<string, string[]> = {
        goals: ['name', 'icon', 'target_minor', 'deadline', 'archived'],
        bill_templates: ['name', 'icon', 'category_id', 'due_day', 'due_last_day', 'remind_days_before', 'estimated_amount_minor', 'default_payer_source', 'active', 'start_period'],
        budgets: ['category_id', 'monthly_limit_minor']
      }
      const changes = Object.fromEntries(fields[item.table].filter((field) => field in payload).map((field) => [field, payload[field]]))
      if (Object.keys(changes).length === 0) { await markLocalSent(item); return }
      const result = await supabase.from(table).update(changes as never).eq('id', String(payload.id))
      if (result.error) throw result.error
    } else {
      const result = await supabase.from(table).insert(payload as never)
      if (result.error && result.error.code !== '23505') throw result.error
    }
    await markLocalSent(item)
    return
  }
  if (item.table === 'push_subscriptions') {
    const result = await supabase.from('push_subscriptions').upsert(payload as never, { onConflict: 'endpoint', ignoreDuplicates: false })
    if (result.error) throw result.error
    await markLocalSent(item)
    return
  }
  const result = await supabase.from(table).upsert(payload as never, { onConflict: 'id', ignoreDuplicates: false })
  if (result.error) throw result.error
  await markLocalSent(item)
}

async function pullRemote(): Promise<void> {
  if (!supabase) return
  const userId = await currentUserId()
  if (!userId) return
  const localHouseholdId = await currentHouseholdId()
  const membershipResponse = localHouseholdId
    ? await supabase.from('memberships').select('*').eq('household_id', localHouseholdId)
    : await supabase.from('memberships').select('*').eq('user_id', userId)
  if (membershipResponse.error) throw membershipResponse.error
  let memberships = (membershipResponse.data ?? []) as Membership[]
  const activeMembership = memberships.find((item) => item.user_id === userId && !item.left_at)
  const householdId = activeMembership?.household_id ?? ''
  if (householdId && !memberships.some((item) => item.household_id === householdId && item.user_id !== userId)) {
    const allMembers = await supabase.from('memberships').select('*').eq('household_id', householdId)
    if (allMembers.error) throw allMembers.error
    memberships = (allMembers.data ?? []) as Membership[]
  }
  const memberIds = [...new Set(memberships.filter((item) => item.household_id === householdId && !item.left_at).map((item) => item.user_id).concat(userId))]
  const [householdResponse, categoriesResponse, profilesResponse, notificationsResponse] = await Promise.all([
    householdId ? supabase.from('households').select('*').eq('id', householdId).maybeSingle() : Promise.resolve({ data: null, error: null }),
    householdId
      ? supabase.from('categories').select('*').or(`household_id.is.null,household_id.eq.${householdId}`)
      : supabase.from('categories').select('*').is('household_id', null),
    supabase.from('profiles').select('*').in('id', memberIds),
    supabase.from('notifications').select('*').eq('recipient_id', userId).order('created_at', { ascending: false }).limit(200)
  ])
  for (const response of [householdResponse, categoriesResponse, profilesResponse, notificationsResponse]) if (response.error) throw response.error
  if (!householdId) {
    await db.transaction('rw', [db.categories, db.memberships, db.profiles, db.notifications, db.meta], async () => {
      await db.categories.bulkPut((categoriesResponse.data ?? []) as Category[])
      await db.memberships.bulkPut(memberships)
      await db.profiles.bulkPut((profilesResponse.data ?? []) as Profile[])
      await db.notifications.bulkPut((notificationsResponse.data ?? []) as Notification[])
      await db.meta.delete('current-household-id')
    })
    return
  }

  const last = (await db.meta.get('last-server-received-at'))?.value as string | undefined
  const overlap = last ? new Date(new Date(last).getTime() - 5 * 60 * 1000).toISOString() : undefined
  const entriesQuery = supabase.from('ledger_entries').select('*').eq('household_id', householdId).order('occurred_at', { ascending: false }).limit(5000)
  if (overlap) entriesQuery.gte('server_received_at', overlap)
  const [entries, templates, bills, budgets, goals, comments] = await Promise.all([
    entriesQuery,
    supabase.from('bill_templates').select('*').eq('household_id', householdId),
    supabase.from('bill_instances').select('*').eq('household_id', householdId),
    supabase.from('budgets').select('*').eq('household_id', householdId),
    supabase.from('goals').select('*').eq('household_id', householdId),
    supabase.from('entry_comments').select('*').eq('household_id', householdId).order('created_at_device', { ascending: false }).limit(1000)
  ])
  for (const response of [entries, templates, bills, budgets, goals, comments]) if (response.error) throw response.error
  const localOutbox = await db.outbox.where('status').anyOf('pending', 'needs_review').toArray()
  const pendingKeys = new Set(localOutbox.map((item) => {
    const id = (item.payload as { id?: string }).id
    return id ? `${item.table}:${id}` : ''
  }))
  const pendingBillIds = new Set(localOutbox
    .filter((item) => item.table === 'ledger_entries')
    .map((item) => (item.payload as { bill_instance_id?: string | null }).bill_instance_id)
    .filter((id): id is string => Boolean(id)))
  const remoteEntries = (entries.data ?? []) as LedgerEntry[]
  const serverMarker = remoteEntries.map((entry) => entry.server_received_at).filter((value): value is string => Boolean(value)).sort().at(-1)
  await db.transaction('rw', [db.ledger, db.billTemplates, db.bills, db.budgets, db.goals, db.notifications, db.comments, db.profiles, db.categories, db.households, db.memberships, db.meta], async () => {
    for (const entry of remoteEntries) if (!pendingKeys.has(`ledger_entries:${entry.id}`)) await db.ledger.put({ ...entry, sync_state: 'sent' })
    for (const row of (templates.data ?? []) as BillTemplate[]) {
      const local = await db.billTemplates.get(row.id)
      if (!pendingKeys.has(`bill_templates:${row.id}`) && (!local || (local.version ?? 0) <= (row.version ?? 0))) await db.billTemplates.put(row)
    }
    for (const row of (bills.data ?? []) as BillInstance[]) if (!pendingBillIds.has(row.id)) await db.bills.put(row)
    for (const row of (budgets.data ?? []) as Budget[]) {
      const local = await db.budgets.get(row.id)
      if (!pendingKeys.has(`budgets:${row.id}`) && (!local || (local.version ?? 0) <= (row.version ?? 0))) await db.budgets.put(row)
    }
    for (const row of (goals.data ?? []) as Goal[]) {
      const local = await db.goals.get(row.id)
      if (!pendingKeys.has(`goals:${row.id}`) && (!local || (local.version ?? 0) <= (row.version ?? 0))) await db.goals.put(row)
    }
    for (const row of (notificationsResponse.data ?? []) as Notification[]) if (!pendingKeys.has(`notifications:${row.id}`)) await db.notifications.put(row)
    if (comments.data) await db.comments.bulkPut(comments.data as Comment[])
    for (const row of (profilesResponse.data ?? []) as Profile[]) if (!pendingKeys.has(`profiles:${row.id}`)) await db.profiles.put(row)
    await db.categories.bulkPut((categoriesResponse.data ?? []) as Category[])
    if (householdResponse.data) await db.households.put(householdResponse.data as Household)
    // The RPC can create a membership before the client receives its UUID;
    // replace provisional local rows with the server-authoritative set.
    await db.memberships.where('household_id').equals(householdId).delete()
    await db.memberships.bulkPut(memberships)
    await db.meta.put({ key: 'last-server-received-at', value: serverMarker ?? (await db.meta.get('server-time'))?.value ?? nowISO() })
  })
  await setCurrentContext(userId, householdId)
}

async function readServerTime(): Promise<void> {
  if (!supabase) return
  const result = await supabase.rpc('server_time')
  if (result.error) throw result.error
  const serverTime = String(result.data)
  const skew = Math.round((Date.now() - new Date(serverTime).getTime()) / 60000)
  await db.meta.put({ key: 'server-time', value: serverTime })
  publish({ serverTime, clockSkewMinutes: skew })
}

async function verifyDailyChecksum(): Promise<boolean> {
  if (!supabase) return false
  const householdId = await currentHouseholdId()
  if (!householdId) return false
  const ledgerOutbox = (await db.outbox.where('status').anyOf('pending', 'needs_review').toArray()).some((item) => item.table === 'ledger_entries')
  if (ledgerOutbox) return false
  const month = monthKey()
  const key = `checksum:${month}`
  const today = new Date().toISOString().slice(0, 10)
  const stored = await db.meta.get(key)
  if (stored && (stored.value as { day?: string }).day === today) return Boolean((stored.value as { mismatch?: boolean }).mismatch)
  const localEntries = (await db.ledger.toArray()).filter((entry) => entry.household_id === householdId && entry.sync_state !== 'pending' && entry.sync_state !== 'needs_review')
  const local = ledgerChecksum(localEntries)
  const result = await supabase.rpc('ledger_checksum', { p_month: `${month}-01` })
  if (result.error) throw result.error
  const raw = (Array.isArray(result.data) ? result.data[0] : result.data) as { entries?: number | string; total_minor?: number | string; id_hash?: string } | null
  const remote = { entries: Number(raw?.entries ?? 0), totalMinor: Number(raw?.total_minor ?? 0), idHash: String(raw?.id_hash ?? '') }
  const mismatch = local.entries !== remote.entries || local.totalMinor !== remote.totalMinor || local.idHash !== remote.idHash
  await db.meta.put({ key, value: { day: today, local, remote, mismatch } })
  return mismatch
}

async function lockAndRun(task: () => Promise<void>): Promise<void> {
  if (typeof navigator !== 'undefined' && 'locks' in navigator && navigator.locks?.request) {
    await navigator.locks.request('baytna-sync', { ifAvailable: true }, async (lock) => { if (lock) await task() })
  } else if (snapshot.status !== 'syncing') {
    await task()
  }
}

export async function syncNow(): Promise<void> {
  if (typeof navigator !== 'undefined' && !navigator.onLine) {
    publish({ status: 'offline', pending: (await pendingOutbox()).length })
    return
  }
  await lockAndRun(async () => {
    const pending = await pendingOutbox()
    publish({ status: 'syncing', pending: pending.length, lastError: undefined })
    try {
      await readServerTime()
      for (const item of pending) {
        try {
          await sendOne(item)
        } catch (error) {
          const message = error instanceof Error ? error.message : 'تعذر الإرسال'
          const attempts = item.attempts + 1
          const retryable = isNetworkError(error)
          const status = !retryable || attempts >= 4 ? 'needs_review' : 'pending'
          const delay = Math.min(30 * 60 * 1000, 1000 * 2 ** Math.min(attempts, 8))
          await db.outbox.update(item.id, { attempts, status, next_attempt_at: new Date(Date.now() + delay).toISOString(), error: message })
          if (item.table === 'ledger_entries') await db.ledger.update((item.payload as { id: string }).id, { sync_state: status === 'needs_review' ? 'needs_review' : 'pending' })
          if (status === 'needs_review') publish({ status: 'needs_review', lastError: message })
          if (status !== 'needs_review') publish({ status: 'offline', lastError: message })
          // FIFO means later writes wait for this one rather than overtaking it.
          break
        }
      }
      await pullRemote()
      const checksumMismatch = await verifyDailyChecksum()
      const pendingCount = await db.outbox.where('status').equals('pending').count()
      const needsReview = await db.outbox.where('status').equals('needs_review').count()
      const pendingError = (await db.outbox.where('status').equals('pending').toArray()).find((item) => item.error)?.error
      publish({
        status: needsReview || checksumMismatch ? 'needs_review' : pendingCount ? 'offline' : 'synced',
        pending: pendingCount + needsReview,
        lastSyncAt: nowISO(),
        lastError: checksumMismatch ? 'حصل اختلاف في بصمة الدفتر؛ راجعوا المزامنة' : pendingError ?? undefined
      })
      channel?.postMessage({ type: 'sync-complete', snapshot })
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
  const onServiceWorkerMessage = (event: MessageEvent) => { if (event.data?.type === 'baytna-sync') void syncNow() }
  window.addEventListener('online', onOnline)
  document.addEventListener('visibilitychange', onVisibility)
  navigator.serviceWorker?.addEventListener('message', onServiceWorkerMessage)
  timer = window.setInterval(() => { if (document.visibilityState === 'visible') void syncNow() }, 30000)
  const requestAll = (table: string) => ({ event: '*', schema: 'public', table }) as const
  realtimeChannel = supabase?.channel('baytna-realtime') ?? null
  if (realtimeChannel) {
    for (const table of ['ledger_entries', 'bill_instances', 'bill_templates', 'notifications', 'entry_comments', 'budgets', 'goals', 'memberships', 'households', 'join_requests', 'unlink_requests', 'profiles']) {
      realtimeChannel.on('postgres_changes', requestAll(table), () => void syncNow())
    }
    void realtimeChannel.subscribe()
  }
  const onBroadcastMessage = (event: MessageEvent) => {
    if (event.data?.type === 'sync-requested') void syncNow()
    if (event.data?.type === 'sync-state' && event.data.snapshot) {
      snapshot = event.data.snapshot as SyncSnapshot
      listeners.forEach((listener) => listener(snapshot))
    }
  }
  channel?.addEventListener('message', onBroadcastMessage)
  requestBackgroundSync()
  void syncNow()
  return () => {
    window.removeEventListener('online', onOnline)
    document.removeEventListener('visibilitychange', onVisibility)
    navigator.serviceWorker?.removeEventListener('message', onServiceWorkerMessage)
    if (timer) window.clearInterval(timer)
    if (realtimeChannel) void supabase?.removeChannel(realtimeChannel)
    realtimeChannel = null
    channel?.removeEventListener('message', onBroadcastMessage)
    started = false
  }
}

export function requestBackgroundSync(): void {
  const registration = navigator.serviceWorker?.ready
  void registration?.then((ready) => {
    const sync = (ready as ServiceWorkerRegistration & { sync?: { register: (tag: string) => Promise<void> } }).sync
    return sync?.register('baytna-outbox')
  }).catch(() => undefined)
}
