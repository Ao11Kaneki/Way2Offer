import { create } from 'zustand'
import { api, ApiError, type AppLanguage, type AppearanceMode } from '@/lib/api'

export type SettingsSection = 'general' | 'library' | 'interview' | 'sync'

export type Route =
  | { kind: 'goals' }
  | { kind: 'workspace' }
  | { kind: 'library' }
  | { kind: 'applications' }
  | { kind: 'interview' }
  | { kind: 'notes' }
  | { kind: 'settings'; section?: SettingsSection }
  | { kind: 'category'; id: string }

export interface ToastAction {
  label: string
  onClick: () => void
}

export interface ToastItem {
  id: string
  text: string
  kind: 'success' | 'failure'
  action?: ToastAction
}

export interface SidebarCategory {
  id: string
  name: string
  count: number
}

interface AppState {
  ready: boolean
  authRequired: boolean
  authenticated: boolean
  version: string
  dataDir: string
  obsidianConfigured: boolean
  language: AppLanguage
  appearance: AppearanceMode
  defaultLibraryMemorization: boolean
  resolvedDark: boolean
  route: Route
  visited: Record<string, boolean>
  mobileSidebarOpen: boolean
  toast: ToastItem | null
  // Preview/hydration counters populated by Quota & QuickNote stores in Step 2-4
  categories: SidebarCategory[]
  undoneBaselineCount: number
  totalBaselineCount: number
  todayProgress: number
  notesCount: number

  init: () => Promise<void>
  unlock: (token: string) => Promise<void>
  setRoute: (route: Route) => void
  setLanguage: (lang: AppLanguage) => Promise<void>
  setAppearance: (mode: AppearanceMode) => Promise<void>
  setDefaultLibraryMemorization: (enabled: boolean) => Promise<void>
  syncSystemDark: (isDark: boolean) => void
  setMobileSidebarOpen: (open: boolean) => void
  showToast: (text: string, kind?: 'success' | 'failure', action?: ToastAction) => void
  dismissToast: () => void
  t: (zh: string, en: string) => string
}

const APPEARANCE_KEY = 'way2offer.appearance'

function resolveDark(mode: AppearanceMode): boolean {
  if (mode === 'dark') return true
  if (mode === 'light') return false
  return typeof window !== 'undefined' && window.matchMedia('(prefers-color-scheme: dark)').matches
}

function applyAppearanceToDOM(mode: AppearanceMode): boolean {
  const dark = resolveDark(mode)
  if (typeof document !== 'undefined') {
    document.documentElement.classList.toggle('dark', dark)
    try {
      localStorage.setItem(APPEARANCE_KEY, mode)
    } catch {
      // ignore storage quota errors
    }
  }
  return dark
}

export function routeKey(route: Route): string {
  return route.kind === 'category' ? `category:${route.id}` : route.kind
}

export function useT() {
  const language = useAppStore((s) => s.language)
  return (zh: string, en: string) => (language === 'en' ? en : zh)
}

export const useAppStore = create<AppState>((set, get) => ({
  ready: false,
  authRequired: false,
  authenticated: true,
  version: '',
  dataDir: '',
  obsidianConfigured: false,
  language: 'zh',
  appearance: 'system',
  defaultLibraryMemorization: false,
  resolvedDark: resolveDark('system'),
  route: { kind: 'workspace' },
  visited: { workspace: true },
  mobileSidebarOpen: false,
  toast: null,
  categories: [],
  undoneBaselineCount: 0,
  totalBaselineCount: 0,
  todayProgress: 0,
  notesCount: 0,

  init: async () => {
    try {
      const auth = await api.authStatus()
      if (auth.authRequired && !auth.authenticated) {
        set({ ready: true, authRequired: true, authenticated: false })
        return
      }
      const boot = await api.bootstrap()
      const dark = applyAppearanceToDOM(boot.preferences.appearance)
      set({
        ready: true,
        authRequired: auth.authRequired,
        authenticated: true,
        version: boot.version,
        dataDir: boot.dataDir,
        obsidianConfigured: boot.obsidianConfigured,
        language: boot.preferences.language,
        appearance: boot.preferences.appearance,
        defaultLibraryMemorization: Boolean(boot.preferences.defaultLibraryMemorization),
        resolvedDark: dark,
      })
    } catch (err) {
      if (err instanceof ApiError && err.status === 401) {
        set({ ready: true, authRequired: true, authenticated: false })
        return
      }
      set({ ready: true })
      get().showToast(err instanceof Error ? err.message : 'Failed to connect to backend', 'failure')
    }
  },

  unlock: async (token: string) => {
    await api.unlock(token)
    await get().init()
  },

  setRoute: (route) =>
    set((s) => ({
      route,
      mobileSidebarOpen: false,
      visited: { ...s.visited, [route.kind === 'category' ? 'workspace' : route.kind]: true },
    })),

  setLanguage: async (language) => {
    const prev = get().language
    set({ language })
    try {
      await api.updatePreferences({ language })
    } catch (err) {
      set({ language: prev })
      get().showToast(err instanceof Error ? err.message : 'Save failed', 'failure')
    }
  },

  setAppearance: async (appearance) => {
    const prev = get().appearance
    const dark = applyAppearanceToDOM(appearance)
    set({ appearance, resolvedDark: dark })
    try {
      await api.updatePreferences({ appearance })
    } catch (err) {
      const fallbackDark = applyAppearanceToDOM(prev)
      set({ appearance: prev, resolvedDark: fallbackDark })
      get().showToast(err instanceof Error ? err.message : 'Save failed', 'failure')
    }
  },

  setDefaultLibraryMemorization: async (defaultLibraryMemorization) => {
    const prev = get().defaultLibraryMemorization
    set({ defaultLibraryMemorization })
    try {
      await api.updatePreferences({ defaultLibraryMemorization })
    } catch (err) {
      set({ defaultLibraryMemorization: prev })
      get().showToast(err instanceof Error ? err.message : 'Save failed', 'failure')
    }
  },

  syncSystemDark: (isDark) => {
    if (get().appearance !== 'system') return
    document.documentElement.classList.toggle('dark', isDark)
    set({ resolvedDark: isDark })
  },

  setMobileSidebarOpen: (open) => set({ mobileSidebarOpen: open }),

  showToast: (text, kind = 'success', action) =>
    set({ toast: { id: `${Date.now()}-${Math.random()}`, text, kind, action } }),

  dismissToast: () => set({ toast: null }),

  t: (zh, en) => (get().language === 'en' ? en : zh),
}))
