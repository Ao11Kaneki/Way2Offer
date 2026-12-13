import { create } from 'zustand'
import { quickNotesApi } from '@/lib/quickNotesApi'
import type { QuickNote } from '@/lib/libraryTypes'
import { useAppStore } from './useAppStore'

export interface FloatingNoteWindow {
  noteId: string
  x: number
  y: number
  width: number
  height: number
  collapsed: boolean
  zIndex: number
}

export interface AgentPromptRequest {
  scope: 'single' | 'selected' | 'day' | 'all'
  noteId?: string
  selectedIds?: string[]
  dayKey?: string
}

const FLOAT_STORAGE_KEY = 'way2offer.floatingNotes.v1'

function loadPersistedWindows(): FloatingNoteWindow[] {
  try {
    const raw = localStorage.getItem(FLOAT_STORAGE_KEY)
    if (!raw) return []
    const parsed = JSON.parse(raw)
    return Array.isArray(parsed) ? parsed : []
  } catch {
    return []
  }
}

function savePersistedWindows(wins: FloatingNoteWindow[]) {
  try {
    localStorage.setItem(FLOAT_STORAGE_KEY, JSON.stringify(wins))
  } catch {
    // ignore storage errors
  }
}

interface QuickNotesStoreState {
  notes: QuickNote[]
  todayKey: string
  todayCount: number
  loading: boolean
  floatingWindows: FloatingNoteWindow[]
  topZ: number
  agentPrompt: AgentPromptRequest | null

  load: () => Promise<void>
  createNote: (payload?: { title?: string; content?: string; dayKey?: string }) => Promise<QuickNote | null>
  updateNoteLocalAndSave: (id: string, patch: { title?: string; content?: string; dayKey?: string }) => void
  deleteNote: (id: string) => Promise<void>
  batchDelete: (ids: string[]) => Promise<void>

  openFloating: (noteId: string) => void
  closeFloating: (noteId: string) => void
  focusFloating: (noteId: string) => void
  updateFloating: (noteId: string, patch: Partial<FloatingNoteWindow>) => void
  openAgentPrompt: (req: AgentPromptRequest | null) => void
}

const saveTimers = new Map<string, number>()

export const useQuickNotesStore = create<QuickNotesStoreState>((set, get) => ({
  notes: [],
  todayKey: '',
  todayCount: 0,
  loading: false,
  floatingWindows: loadPersistedWindows(),
  topZ: 60,
  agentPrompt: null,

  load: async () => {
    set({ loading: true })
    try {
      const res = await quickNotesApi.list()
      const validIds = new Set(res.notes.map((n) => n.id))
      const wins = get().floatingWindows.filter((w) => validIds.has(w.noteId))
      savePersistedWindows(wins)
      set({
        notes: res.notes,
        todayKey: res.todayKey,
        todayCount: res.todayCount,
        floatingWindows: wins,
      })
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '加载便签失败', 'failure')
    } finally {
      set({ loading: false })
    }
  },

  createNote: async (payload = {}) => {
    try {
      const res = await quickNotesApi.create(payload)
      set({ notes: res.notes, todayKey: res.todayKey, todayCount: res.todayCount })
      return res.note ?? res.notes[0] ?? null
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '新建便签失败', 'failure')
      return null
    }
  },

  updateNoteLocalAndSave: (id, patch) => {
    const nowIso = new Date().toISOString()
    set((s) => ({
      notes: s.notes.map((n) => (n.id === id ? { ...n, ...patch, updatedAt: nowIso } : n)),
    }))
    const prev = saveTimers.get(id)
    if (prev) window.clearTimeout(prev)
    const timer = window.setTimeout(async () => {
      saveTimers.delete(id)
      const latest = get().notes.find((n) => n.id === id)
      if (!latest) return
      try {
        const res = await quickNotesApi.update(id, {
          title: latest.title,
          content: latest.content,
          dayKey: latest.dayKey,
        })
        set({ todayKey: res.todayKey, todayCount: res.todayCount })
      } catch {
        // silent retry on next edit
      }
    }, 280)
    saveTimers.set(id, timer)
  },

  deleteNote: async (id) => {
    const prev = saveTimers.get(id)
    if (prev) {
      window.clearTimeout(prev)
      saveTimers.delete(id)
    }
    try {
      const res = await quickNotesApi.remove(id)
      const wins = get().floatingWindows.filter((w) => w.noteId !== id)
      savePersistedWindows(wins)
      set({ notes: res.notes, todayKey: res.todayKey, todayCount: res.todayCount, floatingWindows: wins })
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '删除便签失败', 'failure')
    }
  },

  batchDelete: async (ids) => {
    if (ids.length === 0) return
    try {
      const res = await quickNotesApi.batchDelete(ids)
      const del = new Set(ids)
      const wins = get().floatingWindows.filter((w) => !del.has(w.noteId))
      savePersistedWindows(wins)
      set({ notes: res.notes, todayKey: res.todayKey, todayCount: res.todayCount, floatingWindows: wins })
      useAppStore.getState().showToast(`已删除 ${ids.length} 条便签`, 'success')
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '批量删除失败', 'failure')
    }
  },

  openFloating: (noteId) => {
    const { floatingWindows, topZ } = get()
    const nextZ = topZ + 1
    const existing = floatingWindows.find((w) => w.noteId === noteId)
    if (existing) {
      const next = floatingWindows.map((w) =>
        w.noteId === noteId ? { ...w, collapsed: false, zIndex: nextZ } : w,
      )
      savePersistedWindows(next)
      set({ floatingWindows: next, topZ: nextZ })
      return
    }
    const offset = (floatingWindows.length * 28) % 140
    const vw = typeof window !== 'undefined' ? window.innerWidth : 1200
    const vh = typeof window !== 'undefined' ? window.innerHeight : 800
    const win: FloatingNoteWindow = {
      noteId,
      x: Math.max(24, Math.min(vw - 420, Math.round(vw / 2 + 100 + offset))),
      y: Math.max(24, Math.min(vh - 410, Math.round(vh / 2 - 180 + offset))),
      width: 400,
      height: 390,
      collapsed: false,
      zIndex: nextZ,
    }
    const next = [...floatingWindows, win]
    savePersistedWindows(next)
    set({ floatingWindows: next, topZ: nextZ })
  },

  closeFloating: (noteId) => {
    const next = get().floatingWindows.filter((w) => w.noteId !== noteId)
    savePersistedWindows(next)
    set({ floatingWindows: next })
  },

  focusFloating: (noteId) => {
    const nextZ = get().topZ + 1
    const next = get().floatingWindows.map((w) => (w.noteId === noteId ? { ...w, zIndex: nextZ } : w))
    savePersistedWindows(next)
    set({ floatingWindows: next, topZ: nextZ })
  },

  updateFloating: (noteId, patch) => {
    const next = get().floatingWindows.map((w) => (w.noteId === noteId ? { ...w, ...patch } : w))
    savePersistedWindows(next)
    set({ floatingWindows: next })
  },

  openAgentPrompt: (agentPrompt) => set({ agentPrompt }),
}))
