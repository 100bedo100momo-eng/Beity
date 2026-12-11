import './i18n'
import '@fontsource/alexandria/400.css'
import '@fontsource/alexandria/500.css'
import '@fontsource/alexandria/600.css'
import '@fontsource/marhey/400.css'
import '@fontsource/marhey/500.css'
import '@fontsource/amiri/400.css'
import '@fontsource/amiri/700.css'
import React from 'react'
import { createRoot } from 'react-dom/client'
import { BrowserRouter } from 'react-router-dom'
import BaytnaApp from './AppComplete'
import { bootstrapLocalData } from './data/local/db'
import { getAuthSession, hydrateLocalUser, isSupabaseConfigured } from './data/remote/supabase'
import './styles.css'

async function boot() {
  await bootstrapLocalData({ demo: !isSupabaseConfigured })
  if (isSupabaseConfigured) {
    const session = await getAuthSession()
    if (session?.user) await hydrateLocalUser(session.user)
  }
  if (navigator.storage?.persist) void navigator.storage.persist()
  createRoot(document.getElementById('root')!).render(<React.StrictMode><BrowserRouter><BaytnaApp /></BrowserRouter></React.StrictMode>)
}
void boot()
