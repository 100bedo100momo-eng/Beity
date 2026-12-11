import { createClient, type Session, type SupabaseClient, type User } from '@supabase/supabase-js'
import { db, setCurrentContext } from '../local/db'
import type { Profile } from '../../types'

const url = import.meta.env.VITE_SUPABASE_URL as string | undefined
const anonKey = import.meta.env.VITE_SUPABASE_ANON_KEY as string | undefined

export const supabase: SupabaseClient | null = url && anonKey ? createClient(url, anonKey, {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true }
}) : null

export const isSupabaseConfigured = Boolean(supabase)

export async function getAuthSession(): Promise<Session | null> {
  if (!supabase) return null
  const result = await supabase.auth.getSession()
  return result.data.session
}

export async function hydrateLocalUser(user: User): Promise<Profile> {
  const now = new Date().toISOString()
  const metadata = user.user_metadata as { display_name?: string; avatar_key?: string } | undefined
  const existing = await db.profiles.get(user.id)
  const profile: Profile = {
    id: user.id,
    display_name: existing?.display_name ?? metadata?.display_name ?? user.email?.split('@')[0] ?? 'صاحب البيت',
    avatar_key: existing?.avatar_key ?? metadata?.avatar_key ?? 'a1',
    locale: existing?.locale ?? 'ar', theme: existing?.theme ?? 'system', digits: existing?.digits ?? 'latin',
    hide_amounts_in_push: existing?.hide_amounts_in_push ?? false, created_at: existing?.created_at ?? now, updated_at: now
  }
  await db.profiles.put(profile)
  const previousUser = (await db.meta.get('current-user-id'))?.value
  const previousHousehold = previousUser === user.id ? (await db.meta.get('current-household-id'))?.value as string | undefined : undefined
  const activeMembership = previousHousehold ? await db.memberships.where('user_id').equals(user.id).filter((item) => item.household_id === previousHousehold && !item.left_at).first() : undefined
  await setCurrentContext(user.id, activeMembership ? previousHousehold : undefined)
  return profile
}

export async function signOutEverywhere(): Promise<void> {
  if (supabase) await supabase.auth.signOut()
  await db.meta.delete('auth-session')
  await db.meta.delete('current-user-id')
  await db.meta.delete('current-household-id')
  await db.meta.delete('pairing-code')
  await db.meta.delete('pending-join-code')
}
