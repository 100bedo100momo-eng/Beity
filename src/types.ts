export type EntryType = 'deposit' | 'expense' | 'settlement' | 'reversal' | 'goal_deposit' | 'goal_withdrawal'
export type PayerSource = 'fund' | 'own_pocket'
export type BillStatus = 'pending' | 'paid' | 'skipped'
export type SyncStatus = 'synced' | 'syncing' | 'offline' | 'needs_review'
export type Theme = 'light' | 'dark' | 'system'
export type Digits = 'latin' | 'arabic'

export interface Profile {
  id: string
  display_name: string
  avatar_key: string
  locale: 'ar' | 'en'
  theme: Theme
  digits: Digits
  hide_amounts_in_push: boolean
  created_at: string
  updated_at: string
}

export interface Household {
  id: string
  name: string
  status: 'pending' | 'active' | 'closed'
  currency: 'EGP'
  timezone: 'Africa/Cairo'
  large_amount_minor: number
  created_by: string
  created_at: string
  closed_at?: string | null
}

export interface Membership {
  id: string
  user_id: string
  household_id: string
  color_slot: 1 | 2
  joined_at: string
  left_at?: string | null
}

export interface Category {
  id: string
  household_id?: string | null
  key: string
  name_ar: string
  name_en?: string
  icon: string
  kind: 'expense' | 'income'
  sort_order: number
  is_archived: boolean
}

export interface LedgerEntry {
  id: string
  household_id: string
  author_id: string
  type: EntryType
  /** Integer piastres. A value such as 1250 means 12.50 EGP. */
  amount_minor: number
  category_id?: string | null
  note?: string | null
  payer_source: PayerSource
  is_exceptional: boolean
  is_important: boolean
  occurred_at: string
  created_at_device: string
  tz_offset_minutes: number
  server_received_at?: string | null
  clock_skew_flag: boolean
  duplicate_flag: boolean
  reverses_entry_id?: string | null
  bill_instance_id?: string | null
  goal_id?: string | null
  settled_user_id?: string | null
  splits?: Array<{ category_id: string; amount_minor: number }> | null
  attachment_path?: string | null
  sync_state?: 'pending' | 'sent' | 'needs_review'
}

export interface AttachmentRecord {
  id: string
  household_id: string
  entry_id: string
  mime_type: string
  blob: Blob
  created_at: string
  sync_state: 'pending' | 'sent' | 'needs_review'
  remote_path?: string | null
}

export interface BillTemplate {
  id: string
  household_id: string
  name: string
  icon: string
  category_id?: string | null
  due_day?: number | null
  due_last_day: boolean
  remind_days_before: number
  estimated_amount_minor?: number | null
  default_payer_source: PayerSource
  active: boolean
  start_period: string
  created_by: string
  created_at: string
  updated_at: string
  version: number
}

export interface BillInstance {
  id: string
  template_id: string
  household_id: string
  period: string
  due_date: string
  status: BillStatus
  entry_id?: string | null
  paid_by?: string | null
  paid_at?: string | null
  created_at: string
  duplicate_flag?: boolean
}

export interface Budget {
  id: string
  household_id: string
  category_id?: string | null
  monthly_limit_minor: number
  updated_at: string
  version: number
}

export interface Goal {
  id: string
  household_id: string
  name: string
  icon: string
  target_minor: number
  deadline?: string | null
  archived: boolean
  created_by: string
  created_at: string
  updated_at: string
  version: number
}

export interface Notification {
  id: string
  household_id: string
  recipient_id: string
  kind: string
  entry_id?: string | null
  payload: Record<string, unknown>
  occurred_at: string
  created_at: string
  read_at?: string | null
  dedupe_key?: string | null
}

export interface Comment {
  id: string
  entry_id: string
  household_id: string
  author_id: string
  body: string
  created_at_device: string
  server_received_at?: string | null
}

export interface OutboxItem {
  id: string
  table: 'ledger_entries' | 'entry_comments' | 'bill_templates' | 'bill_instances' | 'budgets' | 'goals' | 'push_subscriptions' | 'profiles' | 'attachments' | 'notifications'
  operation: 'insert' | 'upsert' | 'update'
  payload: unknown
  created_at: string
  attempts: number
  next_attempt_at?: string | null
  status: 'pending' | 'sent' | 'needs_review'
  error?: string | null
  /** Version observed when an editable row was last read. */
  base_version?: number | null
  dedupe_key?: string | null
}

export interface MetaRecord {
  key: string
  value: unknown
}

export interface MemberDues {
  userId: string
  dueMinor: number
}

export interface LedgerBalance {
  totalDeposits: number
  totalExpenses: number
  fundExpenses: number
  totalSettlements: number
  goalDeposits: number
  goalWithdrawals: number
  fundBalanceMinor: number
}

export interface ReportSummary {
  deposits: number
  expenses: number
  fundExpenses: number
  ownPocketExpenses: number
  net: number
  exceptional: LedgerEntry[]
  important: LedgerEntry[]
  byCategory: Array<{ categoryId: string | null; total: number }>
  byAuthor: Array<{ authorId: string; deposits: number; expenses: number }>
  largest: LedgerEntry[]
  busiestDay: { date: string; total: number } | null
}

export const HOUSEHOLD_ID = '11111111-1111-7111-8111-111111111111'
