import { create } from 'zustand'
import { persist } from 'zustand/middleware'
import type { Digits, Theme } from '../types'

interface AppState {
  theme: Theme
  digits: Digits
  navOpen: boolean
  installPrompt: BeforeInstallPromptEvent | null
  hasSeenInstallGuide: boolean
  hasSeenPushGuide: boolean
  undoEntryId: string | null
  undoUntil: number | null
  setTheme: (theme: Theme) => void
  setDigits: (digits: Digits) => void
  setNavOpen: (open: boolean) => void
  setInstallPrompt: (event: BeforeInstallPromptEvent | null) => void
  markInstallGuide: () => void
  markPushGuide: () => void
  setUndo: (entryId: string, until: number) => void
  clearUndo: () => void
}

export interface BeforeInstallPromptEvent extends Event {
  prompt: () => Promise<void>
  userChoice: Promise<{ outcome: 'accepted' | 'dismissed'; platform: string }>
}

export const useAppStore = create<AppState>()(persist((set) => ({
  theme: 'system', digits: 'latin', navOpen: false, installPrompt: null, hasSeenInstallGuide: false, hasSeenPushGuide: false, undoEntryId: null, undoUntil: null,
  setTheme: (theme) => set({ theme }),
  setDigits: (digits) => set({ digits }),
  setNavOpen: (navOpen) => set({ navOpen }),
  setInstallPrompt: (installPrompt) => set({ installPrompt }),
  markInstallGuide: () => set({ hasSeenInstallGuide: true }),
  markPushGuide: () => set({ hasSeenPushGuide: true }),
  setUndo: (undoEntryId, undoUntil) => set({ undoEntryId, undoUntil }),
  clearUndo: () => set({ undoEntryId: null, undoUntil: null })
}), { name: 'baytna-ui', partialize: (state) => ({ theme: state.theme, digits: state.digits, hasSeenInstallGuide: state.hasSeenInstallGuide, hasSeenPushGuide: state.hasSeenPushGuide }) }))
