import Dexie, { type Table } from 'dexie'
import type { AttachmentRecord, BillInstance, BillTemplate, Budget, Category, Comment, Goal, Household, LedgerEntry, Membership, MetaRecord, Notification, OutboxItem, Profile } from '../../types'
import { newId } from '../../core/ids'
import { validateLedgerEntry } from '../../core/ledger'
import { monthKey, nowISO } from '../../core/time'

export class BaytnaDB extends Dexie {
  profiles!: Table<Profile, string>
  households!: Table<Household, string>
  memberships!: Table<Membership, string>
  categories!: Table<Category, string>
  ledger!: Table<LedgerEntry, string>
  billTemplates!: Table<BillTemplate, string>
  bills!: Table<BillInstance, string>
  budgets!: Table<Budget, string>
  goals!: Table<Goal, string>
  notifications!: Table<Notification, string>
  comments!: Table<Comment, string>
  attachments!: Table<AttachmentRecord, string>
  outbox!: Table<OutboxItem, string>
  meta!: Table<MetaRecord, string>

  constructor() {
    super('baytna-local')
    this.version(1).stores({
      profiles: 'id, display_name',
      households: 'id, status',
      memberships: 'id, user_id, household_id, [household_id+color_slot]',
      categories: 'id, household_id, key, kind, sort_order',
      ledger: 'id, household_id, occurred_at, server_received_at, type, author_id, category_id, bill_instance_id, sync_state',
      billTemplates: 'id, household_id, active, start_period',
      bills: 'id, template_id, household_id, period, due_date, status',
      budgets: 'id, household_id, category_id, version',
      goals: 'id, household_id, archived, version',
      notifications: 'id, household_id, recipient_id, created_at, read_at',
      comments: 'id, entry_id, household_id, created_at_device',
      attachments: 'id, entry_id, household_id, created_at, sync_state',
      outbox: 'id, table, status, created_at, next_attempt_at',
      meta: 'key'
    })
    this.version(2).stores({
      profiles: 'id, display_name',
      households: 'id, status',
      memberships: 'id, user_id, household_id, [household_id+color_slot]',
      categories: 'id, household_id, key, kind, sort_order',
      ledger: 'id, household_id, occurred_at, server_received_at, type, author_id, category_id, bill_instance_id, sync_state',
      billTemplates: 'id, household_id, active, start_period',
      bills: 'id, template_id, household_id, period, due_date, status',
      budgets: 'id, household_id, category_id, version',
      goals: 'id, household_id, archived, version',
      notifications: 'id, household_id, recipient_id, created_at, read_at',
      comments: 'id, entry_id, household_id, created_at_device',
      attachments: 'id, entry_id, household_id, created_at, sync_state',
      outbox: 'id, table, status, created_at, next_attempt_at',
      meta: 'key'
    })
  }
}

export const db = new BaytnaDB()

export const categorySeed: Category[] = [
  ['electricity', 'كهربا', 'electricity', 'expense'], ['water', 'مية', 'water', 'expense'], ['gas', 'غاز', 'gas', 'expense'],
  ['internet', 'نت', 'internet', 'expense'], ['mobile', 'موبايل', 'mobile', 'expense'], ['rent', 'إيجار', 'rent', 'expense'],
  ['food', 'أكل', 'food', 'expense'], ['groceries', 'خضار وفاكهة', 'groceries', 'expense'], ['transport', 'مواصلات', 'transport', 'expense'],
  ['fuel', 'بنزين', 'fuel', 'expense'], ['health', 'علاج', 'health', 'expense'], ['education', 'مدارس ودروس', 'education', 'expense'],
  ['clothes', 'ملابس', 'clothes', 'expense'], ['gifts', 'هدايا', 'gifts', 'expense'], ['fun', 'ترفيه', 'fun', 'expense'],
  ['maintenance', 'صيانة', 'maintenance', 'expense'], ['kids', 'أطفال', 'kids', 'expense'], ['installment', 'قسط وسُلفة', 'installment', 'expense'],
  ['other', 'تاني', 'other', 'expense'], ['salary', 'مرتب', 'salary', 'income'], ['bonus', 'مكافأة', 'bonus', 'income'], ['other_income', 'دخل تاني', 'other_income', 'income']
].map(([key, name_ar, icon, kind], index) => ({
  id: `aaaaaaaa-aaaa-4aaa-8aaa-${String(index + 1).padStart(12, '0')}`,
  household_id: null,
  key,
  name_ar,
  name_en: key,
  icon,
  kind: kind as 'expense' | 'income',
  sort_order: index + 1,
  is_archived: false
}))

export const categoryByKey = (key: string) => categorySeed.find((category) => category.key === key)!

export async function bootstrapLocalData(options: { demo?: boolean } = {}): Promise<void> {
  const demo = options.demo ?? true
  if (!demo) {
    // Production starts empty and is filled from the saved Supabase session + sync.
    // Global categories are still available offline before the first pull.
    if ((await db.categories.count()) === 0) await db.categories.bulkPut(categorySeed)
    return
  }
  const seeded = await db.meta.get('demo-seeded')
  if (seeded) return
  const now = nowISO()
  const currentMonth = monthKey()
  const twoDaysAgo = new Date(Date.now() - 2 * 86400000).toISOString()
  const yesterday = new Date(Date.now() - 86400000).toISOString()
  const electricity = categoryByKey('electricity')
  const food = categoryByKey('food')
  const salary = categoryByKey('salary')
  const groceries = categoryByKey('groceries')
  const demoEntries: LedgerEntry[] = [
    {
      id: '0192a8d0-aaaa-7000-8000-000000000001', household_id: '11111111-1111-7111-8111-111111111111', author_id: '22222222-2222-7222-8222-222222222222', type: 'deposit', amount_minor: 480000,
      category_id: salary.id, note: 'مرتب الشهر', payer_source: 'fund', is_exceptional: false, is_important: true, occurred_at: twoDaysAgo, created_at_device: twoDaysAgo, tz_offset_minutes: 120, server_received_at: twoDaysAgo, clock_skew_flag: false, duplicate_flag: false, sync_state: 'sent'
    },
    {
      id: '0192a8d0-aaaa-7000-8000-000000000002', household_id: '11111111-1111-7111-8111-111111111111', author_id: '33333333-3333-7333-8333-333333333333', type: 'expense', amount_minor: 22500,
      category_id: groceries.id, note: 'خضار وفاكهة الأسبوع', payer_source: 'fund', is_exceptional: false, is_important: false, occurred_at: yesterday, created_at_device: yesterday, tz_offset_minutes: 120, server_received_at: yesterday, clock_skew_flag: false, duplicate_flag: false, sync_state: 'sent'
    },
    {
      id: '0192a8d0-aaaa-7000-8000-000000000003', household_id: '11111111-1111-7111-8111-111111111111', author_id: '22222222-2222-7222-8222-222222222222', type: 'expense', amount_minor: 18500,
      category_id: food.id, note: 'غدا الجمعة', payer_source: 'own_pocket', is_exceptional: false, is_important: true, occurred_at: now, created_at_device: now, tz_offset_minutes: 120, server_received_at: now, clock_skew_flag: false, duplicate_flag: false, sync_state: 'sent'
    }
  ]
  const template: BillTemplate = {
    id: '44444444-4444-7444-8444-444444444444', household_id: '11111111-1111-7111-8111-111111111111', name: 'كهربا البيت', icon: 'electricity', category_id: electricity.id, due_day: 18, due_last_day: false, remind_days_before: 3, estimated_amount_minor: 32000, default_payer_source: 'fund', active: true, start_period: currentMonth + '-01', created_by: '22222222-2222-7222-8222-222222222222', created_at: now, updated_at: now, version: 1
  }
  const bill: BillInstance = { id: '55555555-5555-7555-8555-555555555555', template_id: template.id, household_id: template.household_id, period: currentMonth + '-01', due_date: `${currentMonth}-18`, status: 'pending', entry_id: null, paid_by: null, paid_at: null, created_at: now }
  const profile1: Profile = { id: '22222222-2222-7222-8222-222222222222', display_name: 'أحمد', avatar_key: 'a2', locale: 'ar', theme: 'system', digits: 'latin', hide_amounts_in_push: false, created_at: now, updated_at: now }
  const profile2: Profile = { id: '33333333-3333-7333-8333-333333333333', display_name: 'رنا', avatar_key: 'a5', locale: 'ar', theme: 'system', digits: 'latin', hide_amounts_in_push: false, created_at: now, updated_at: now }
  const household: Household = { id: '11111111-1111-7111-8111-111111111111', name: 'بيتنا', status: 'active', currency: 'EGP', timezone: 'Africa/Cairo', large_amount_minor: 500000, created_by: profile1.id, created_at: now }
  const memberships: Membership[] = [
    { id: '66666666-6666-7666-8666-666666666661', user_id: profile1.id, household_id: household.id, color_slot: 1, joined_at: now },
    { id: '66666666-6666-7666-8666-666666666662', user_id: profile2.id, household_id: household.id, color_slot: 2, joined_at: now }
  ]
  const notifications: Notification[] = [{ id: newId(), household_id: household.id, recipient_id: profile1.id, kind: 'entry_created', entry_id: demoEntries[1].id, payload: { author_name: 'رنا', amount_minor: 22500, category_name: 'خضار وفاكهة' }, occurred_at: yesterday, created_at: yesterday }]
  await db.transaction('rw', [db.meta, db.profiles, db.households, db.memberships, db.categories, db.ledger, db.billTemplates, db.bills, db.notifications], async () => {
    await db.profiles.bulkPut([profile1, profile2])
    await db.households.put(household)
    await db.memberships.bulkPut(memberships)
    await db.categories.bulkPut(categorySeed)
    await db.ledger.bulkPut(demoEntries)
    await db.billTemplates.put(template)
    await db.bills.put(bill)
    await db.notifications.bulkPut(notifications)
    await db.meta.put({ key: 'demo-seeded', value: true })
    await db.meta.put({ key: 'current-user-id', value: profile1.id })
    await db.meta.put({ key: 'current-household-id', value: household.id })
    await db.meta.put({ key: 'last-server-received-at', value: yesterday })
  })
}

const DEMO_USER_ID = '22222222-2222-7222-8222-222222222222'
const DEMO_HOUSEHOLD_ID = '11111111-1111-7111-8111-111111111111'

export async function currentUserId(): Promise<string> {
  return String((await db.meta.get('current-user-id'))?.value ?? DEMO_USER_ID)
}

export async function currentHouseholdId(): Promise<string> {
  const value = await db.meta.get('current-household-id')
  const seeded = await db.meta.get('demo-seeded')
  return String(value?.value ?? (seeded ? DEMO_HOUSEHOLD_ID : ''))
}

export async function setCurrentContext(userId: string, householdId?: string | null): Promise<void> {
  await db.transaction('rw', db.meta, async () => {
    await db.meta.put({ key: 'current-user-id', value: userId })
    if (householdId) await db.meta.put({ key: 'current-household-id', value: householdId })
    else await db.meta.delete('current-household-id')
  })
}

export async function getMeta<T>(key: string, fallback?: T): Promise<T | undefined> {
  const value = (await db.meta.get(key))?.value
  return (value === undefined ? fallback : value) as T | undefined
}

export async function enqueue(item: Omit<OutboxItem, 'id' | 'created_at' | 'attempts' | 'status'>): Promise<OutboxItem> {
  const now = nowISO()
  if (item.dedupe_key) {
    const existing = await db.outbox.filter((queued) => queued.dedupe_key === item.dedupe_key && queued.status === 'pending').first()
    if (existing) {
      const updated: OutboxItem = { ...existing, ...item, created_at: now, attempts: 0, status: 'pending', next_attempt_at: null, error: null }
      await db.outbox.put(updated)
      return updated
    }
  }
  const outbox: OutboxItem = { ...item, id: newId(), created_at: now, attempts: 0, status: 'pending', next_attempt_at: null }
  await db.outbox.put(outbox)
  return outbox
}

export async function saveEntryLocally(entry: LedgerEntry, outbox = true): Promise<void> {
  if (!validateLedgerEntry(entry)) throw new Error('بيانات العملية مش مكتملة')
  const local = { ...entry, sync_state: entry.sync_state ?? 'pending' as const }
  await db.transaction('rw', [db.ledger, db.outbox], async () => {
    await db.ledger.put(local)
    if (outbox) await enqueue({ table: 'ledger_entries', operation: 'insert', payload: local, dedupe_key: `ledger:${entry.id}` })
  })
}

export async function saveEntriesLocally(entries: LedgerEntry[]): Promise<void> {
  if (entries.some((entry) => !validateLedgerEntry(entry))) throw new Error('فيه عملية بياناتها مش سليمة')
  await db.transaction('rw', [db.ledger, db.outbox], async () => {
    await db.ledger.bulkPut(entries.map((entry) => ({ ...entry, sync_state: entry.sync_state ?? 'pending' as const })))
    for (const entry of entries) await enqueue({ table: 'ledger_entries', operation: 'insert', payload: entry, dedupe_key: `ledger:${entry.id}` })
  })
}

export async function createReversalAndReplacement(original: LedgerEntry, replacement: LedgerEntry): Promise<void> {
  const now = nowISO()
  const reversal: LedgerEntry = {
    ...original,
    id: newId(),
    type: 'reversal',
    amount_minor: original.amount_minor,
    occurred_at: now,
    created_at_device: now,
    server_received_at: null,
    reverses_entry_id: original.id,
    bill_instance_id: original.bill_instance_id ?? null,
    note: 'عكس العملية قبل تعديلها',
    sync_state: 'pending'
  }
  await saveEntriesLocally([reversal, { ...replacement, sync_state: 'pending' }])
}

export async function reverseEntryLocally(original: LedgerEntry): Promise<LedgerEntry> {
  const now = nowISO()
  const reversal: LedgerEntry = {
    ...original,
    id: newId(),
    type: 'reversal',
    occurred_at: now,
    created_at_device: now,
    server_received_at: null,
    reverses_entry_id: original.id,
    note: 'عكس العملية',
    sync_state: 'pending'
  }
  await saveEntryLocally(reversal)
  return reversal
}

export async function saveCommentLocally(comment: Comment): Promise<void> {
  await db.transaction('rw', [db.comments, db.outbox], async () => {
    await db.comments.put(comment)
    await enqueue({ table: 'entry_comments', operation: 'insert', payload: comment, dedupe_key: `comment:${comment.id}` })
  })
}

export async function saveAttachmentLocally(attachment: AttachmentRecord): Promise<void> {
  await db.transaction('rw', [db.attachments, db.outbox], async () => {
    await db.attachments.put(attachment)
    await enqueue({ table: 'attachments', operation: 'insert', payload: { ...attachment, blob: undefined }, dedupe_key: `attachment:${attachment.id}` })
  })
}

export async function saveEntryWithAttachmentLocally(entry: LedgerEntry, attachment?: AttachmentRecord): Promise<void> {
  if (!validateLedgerEntry(entry)) throw new Error('بيانات العملية مش مكتملة')
  const local = { ...entry, sync_state: entry.sync_state ?? 'pending' as const }
  await db.transaction('rw', [db.ledger, db.attachments, db.outbox], async () => {
    await db.ledger.put(local)
    if (attachment) {
      if (attachment.entry_id !== entry.id || attachment.household_id !== entry.household_id) throw new Error('الإيصال مش مربوط بالعملية')
      await db.attachments.put(attachment)
      await enqueue({ table: 'attachments', operation: 'insert', payload: { ...attachment, blob: undefined }, dedupe_key: `attachment:${attachment.id}` })
    }
    await enqueue({ table: 'ledger_entries', operation: 'insert', payload: local, dedupe_key: `ledger:${entry.id}` })
  })
}

export async function markOutboxSent(id: string): Promise<void> { await db.outbox.update(id, { status: 'sent', error: null, next_attempt_at: null }) }
export async function pendingOutbox(now = Date.now()): Promise<OutboxItem[]> {
  const items = await db.outbox.where('status').equals('pending').sortBy('created_at')
  return items.filter((item) => !item.next_attempt_at || new Date(item.next_attempt_at).getTime() <= now)
}
