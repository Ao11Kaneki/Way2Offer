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

const FLOAT_Z_BASE = 35
const FLOAT_Z_MAX = 55

function normalizeFloatingZ(wins: FloatingNoteWindow[]): { wins: FloatingNoteWindow[]; topZ: number } {
  if (wins.length === 0) return { wins: [], topZ: FLOAT_Z_BASE }
  const order = [...wins].sort((a, b) => a.zIndex - b.zIndex)
  const rank = new Map(order.map((w, i) => [w.noteId, FLOAT_Z_BASE + Math.min(i + 1, FLOAT_Z_MAX - FLOAT_Z_BASE)]))
  const normalized = wins.map((w) => ({ ...w, zIndex: rank.get(w.noteId) ?? FLOAT_Z_BASE + 1 }))
  const topZ = Math.max(FLOAT_Z_BASE, ...normalized.map((w) => w.zIndex))
  return { wins: normalized, topZ }
}

function loadPersistedWindows(): FloatingNoteWindow[] {
  try {
    const raw = localStorage.getItem(FLOAT_STORAGE_KEY)
    if (!raw) return []
    const parsed = JSON.parse(raw)
    if (!Array.isArray(parsed)) return []
    return normalizeFloatingZ(parsed).wins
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

export function clampFloatingWindow(win: FloatingNoteWindow, vw: number, vh: number): FloatingNoteWindow {
  const margin = vw < 480 ? 8 : 16
  const maxW = Math.max(240, vw - margin * 2)
  const maxH = Math.max(220, vh - margin * 2)
  const minW = Math.min(380, maxW)
  const width = Math.min(Math.max(minW, win.width), maxW)
  const height = Math.min(Math.max(220, win.height), maxH)
  const effW = win.collapsed ? Math.min(Math.max(220, width), maxW) : width
  const effH = win.collapsed ? 40 : height
  const x = Math.max(margin, Math.min(Math.max(margin, vw - effW - margin), win.x))
  const y = Math.max(margin, Math.min(Math.max(margin, vh - effH - margin), win.y))
  return { ...win, x, y, width, height }
}

interface QuickNotesStoreState {
  notes: QuickNote[]
  todayKey: string
  todayCount: number
  loading: boolean
  saveStatus: Record<string, 'saving' | 'error'>
  floatingWindows: FloatingNoteWindow[]
  topZ: number
  agentPrompt: AgentPromptRequest | null

  load: () => Promise<boolean>
  applyList: (res: { notes: QuickNote[]; todayKey: string; todayCount: number }) => void
  createNote: (payload?: { title?: string; content?: string; dayKey?: string; pinned?: boolean }) => Promise<QuickNote | null>
  updateNoteLocalAndSave: (id: string, patch: { title?: string; content?: string; dayKey?: string }) => void
  togglePinned: (id: string) => Promise<void>
  retrySaveNote: (id: string) => Promise<void>
  deleteNote: (id: string) => Promise<void>
  batchDelete: (ids: string[]) => Promise<void>

  openFloating: (noteId: string) => void
  closeFloating: (noteId: string) => void
  focusFloating: (noteId: string) => void
  updateFloating: (noteId: string, patch: Partial<FloatingNoteWindow>) => void
  clampAllFloating: () => void
  openAgentPrompt: (req: AgentPromptRequest | null) => void
}

const saveTimers = new Map<string, number>()
const dirtyNoteIds = new Set<string>()
let lifecycleHooksInstalled = false

export const useQuickNotesStore = create<QuickNotesStoreState>((set, get) => {
  const persistNote = async (id: string, showErrorToast: boolean) => {
    const latest = get().notes.find((n) => n.id === id)
    if (!latest) {
      dirtyNoteIds.delete(id)
      return
    }
    const snapUpdatedAt = latest.updatedAt
    set((s) => ({ saveStatus: { ...s.saveStatus, [id]: 'saving' } }))
    try {
      const res = await quickNotesApi.update(id, {
        title: latest.title,
        content: latest.content,
        dayKey: latest.dayKey,
        pinned: Boolean(latest.pinned),
      })
      const current = get().notes.find((n) => n.id === id)
      if (!current || current.updatedAt === snapUpdatedAt) {
        dirtyNoteIds.delete(id)
        set((s) => {
          const nextStatus = { ...s.saveStatus }
          delete nextStatus[id]
          return { todayKey: res.todayKey, todayCount: res.todayCount, saveStatus: nextStatus }
        })
      } else {
        set({ todayKey: res.todayKey, todayCount: res.todayCount })
      }
    } catch {
      dirtyNoteIds.add(id)
      const prevErr = get().saveStatus[id] === 'error'
      set((s) => ({ saveStatus: { ...s.saveStatus, [id]: 'error' } }))
      if (showErrorToast && !prevErr) {
        useAppStore.getState().showToast('便签保存失败，请检查网络或点击重试', 'failure')
      }
    }
  }

  if (typeof window !== 'undefined' && !lifecycleHooksInstalled) {
    lifecycleHooksInstalled = true
    window.addEventListener('pagehide', () => {
      const tz = Intl.DateTimeFormat().resolvedOptions().timeZone || 'Asia/Shanghai'
      for (const id of Array.from(dirtyNoteIds)) {
        const timer = saveTimers.get(id)
        if (timer) {
          window.clearTimeout(timer)
          saveTimers.delete(id)
        }
        const latest = useQuickNotesStore.getState().notes.find((n) => n.id === id)
        if (!latest) continue
        try {
          void fetch(`/api/quick-notes/${encodeURIComponent(id)}`, {
            method: 'PATCH',
            credentials: 'same-origin',
            keepalive: true,
            headers: { 'Content-Type': 'application/json', 'X-Client-TZ': tz },
            body: JSON.stringify({ title: latest.title, content: latest.content, dayKey: latest.dayKey, pinned: Boolean(latest.pinned) }),
          })
        } catch {
          // best-effort flush on unload
        }
      }
    })
    window.addEventListener('online', () => {
      for (const id of Array.from(dirtyNoteIds)) {
        if (!saveTimers.has(id)) {
          void persistNote(id, false)
        }
      }
    })
  }

  const initialWindows = loadPersistedWindows()
  const initialTopZ = initialWindows.reduce((m, w) => Math.max(m, w.zIndex), FLOAT_Z_BASE)

  return {
  notes: [],
  todayKey: '',
  todayCount: 0,
  loading: false,
  saveStatus: {},
  floatingWindows: initialWindows,
  topZ: initialTopZ,
  agentPrompt: null,

  applyList: (res) => {
    const prevNotes = get().notes
    const mergedNotes = res.notes.map((n) => {
      if (!dirtyNoteIds.has(n.id)) return n
      return prevNotes.find((p) => p.id === n.id) ?? n
    })
    const validIds = new Set(mergedNotes.map((n) => n.id))
    const vw = typeof window !== 'undefined' ? window.innerWidth : 1200
    const vh = typeof window !== 'undefined' ? window.innerHeight : 800
    const wins = get()
      .floatingWindows.filter((w) => validIds.has(w.noteId))
      .map((w) => clampFloatingWindow(w, vw, vh))
    savePersistedWindows(wins)
    set({
      notes: mergedNotes,
      todayKey: res.todayKey,
      todayCount: res.todayCount,
      floatingWindows: wins,
    })
    useAppStore.setState({ notesCount: mergedNotes.length })
  },

  load: async () => {
    set({ loading: true })
    try {
      const res = await quickNotesApi.list()
      get().applyList(res)
      return true
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '加载便签失败', 'failure')
      return false
    } finally {
      set({ loading: false })
    }
  },

  createNote: async (payload = {}) => {
    try {
      const res = await quickNotesApi.create(payload)
      set({ notes: res.notes, todayKey: res.todayKey, todayCount: res.todayCount })
      useAppStore.setState({ notesCount: res.notes.length })
      return res.note ?? res.notes[0] ?? null
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '新建便签失败', 'failure')
      return null
    }
  },

  updateNoteLocalAndSave: (id, patch) => {
    const nowIso = new Date().toISOString()
    dirtyNoteIds.add(id)
    set((s) => ({
      notes: s.notes.map((n) => (n.id === id ? { ...n, ...patch, updatedAt: nowIso } : n)),
      saveStatus: { ...s.saveStatus, [id]: 'saving' },
    }))
    const prev = saveTimers.get(id)
    if (prev) window.clearTimeout(prev)
    const timer = window.setTimeout(() => {
      saveTimers.delete(id)
      void persistNote(id, true)
    }, 280)
    saveTimers.set(id, timer)
  },

  togglePinned: async (id) => {
    const target = get().notes.find((n) => n.id === id)
    if (!target) return
    const nextPinned = !target.pinned
    set((s) => ({
      notes: s.notes.map((n) => (n.id === id ? { ...n, pinned: nextPinned } : n)),
    }))
    try {
      const res = await quickNotesApi.update(id, { pinned: nextPinned })
      get().applyList(res)
    } catch (err) {
      set((s) => ({
        notes: s.notes.map((n) => (n.id === id ? { ...n, pinned: !nextPinned } : n)),
      }))
      useAppStore.getState().showToast(err instanceof Error ? err.message : '更新置顶状态失败', 'failure')
    }
  },

  retrySaveNote: async (id) => {
    const prev = saveTimers.get(id)
    if (prev) {
      window.clearTimeout(prev)
      saveTimers.delete(id)
    }
    await persistNote(id, true)
  },

  deleteNote: async (id) => {
    dirtyNoteIds.delete(id)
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
      useAppStore.setState({ notesCount: res.notes.length })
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
      useAppStore.setState({ notesCount: res.notes.length })
      useAppStore.getState().showToast(`已删除 ${ids.length} 条便签`, 'success')
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '批量删除失败', 'failure')
    }
  },

  openFloating: (noteId) => {
    const { floatingWindows, topZ } = get()
    const vw = typeof window !== 'undefined' ? window.innerWidth : 1200
    const vh = typeof window !== 'undefined' ? window.innerHeight : 800
    const existing = floatingWindows.find((w) => w.noteId === noteId)
    let rawNext: FloatingNoteWindow[]
    if (existing) {
      rawNext = floatingWindows.map((w) =>
        w.noteId === noteId ? clampFloatingWindow({ ...w, collapsed: false, zIndex: topZ + 1 }, vw, vh) : w,
      )
    } else {
      const offset = (floatingWindows.length * 28) % 140
      const win = clampFloatingWindow(
        {
          noteId,
          x: Math.round(vw / 2 + 60 + offset),
          y: Math.round(vh / 2 - 200 + offset),
          width: 480,
          height: 420,
          collapsed: false,
          zIndex: topZ + 1,
        },
        vw,
        vh,
      )
      rawNext = [...floatingWindows, win]
    }
    const { wins: next, topZ: nextZ } = topZ + 1 > FLOAT_Z_MAX ? normalizeFloatingZ(rawNext) : { wins: rawNext, topZ: topZ + 1 }
    savePersistedWindows(next)
    set({ floatingWindows: next, topZ: nextZ })
  },

  closeFloating: (noteId) => {
    const next = get().floatingWindows.filter((w) => w.noteId !== noteId)
    savePersistedWindows(next)
    set({ floatingWindows: next })
  },

  focusFloating: (noteId) => {
    const { floatingWindows, topZ } = get()
    const target = floatingWindows.find((w) => w.noteId === noteId)
    if (!target || (floatingWindows.length > 0 && target.zIndex === topZ)) return
    const rawNext = floatingWindows.map((w) => (w.noteId === noteId ? { ...w, zIndex: topZ + 1 } : w))
    const { wins: next, topZ: nextZ } = topZ + 1 > FLOAT_Z_MAX ? normalizeFloatingZ(rawNext) : { wins: rawNext, topZ: topZ + 1 }
    savePersistedWindows(next)
    set({ floatingWindows: next, topZ: nextZ })
  },

  updateFloating: (noteId, patch) => {
    const vw = typeof window !== 'undefined' ? window.innerWidth : 1200
    const vh = typeof window !== 'undefined' ? window.innerHeight : 800
    const next = get().floatingWindows.map((w) =>
      w.noteId === noteId ? clampFloatingWindow({ ...w, ...patch }, vw, vh) : w,
    )
    savePersistedWindows(next)
    set({ floatingWindows: next })
  },

  clampAllFloating: () => {
    const { floatingWindows } = get()
    if (floatingWindows.length === 0 || typeof window === 'undefined') return
    const vw = window.innerWidth
    const vh = window.innerHeight
    const next = floatingWindows.map((w) => clampFloatingWindow(w, vw, vh))
    savePersistedWindows(next)
    set({ floatingWindows: next })
  },

  openAgentPrompt: (agentPrompt) => set({ agentPrompt }),
}})
