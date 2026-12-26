import { create } from 'zustand'
import { quotaApi } from '@/lib/quotaApi'
import type { WorkspaceSnapshot } from '@/lib/quotaTypes'
import { useAppStore, type ToastAction } from './useAppStore'

export interface QuotaRunOptions {
  queueKey?: string
  toastAction?: ToastAction
  optimistic?: (ws: WorkspaceSnapshot) => WorkspaceSnapshot
}

export type QuotaSheet =
  | { kind: 'newGoal' }
  | { kind: 'editGoal'; goalId: string }
  | { kind: 'goalJournal'; goalId: string }
  | { kind: 'managePhases' }
  | { kind: 'newCategory' }
  | { kind: 'renameCategory'; categoryId: string }
  | { kind: 'newTask'; defaultCategoryId?: string | null }
  | { kind: 'editTask'; taskId: string }
  | { kind: 'taskNote'; taskId: string }
  | { kind: 'advanceTask'; taskId: string }
  | { kind: 'stopTask'; taskId: string }
  | { kind: 'taskArchive' }
  | { kind: 'taskWork'; taskId: string; focus?: 'overview' | 'allocate' | 'mergeUnits' }
  | { kind: 'mergeTasks'; primaryId: string; secondaryId: string }
  | { kind: 'leave'; startDay?: string }
  | { kind: 'learningRecords'; goalId?: string | null; anchorDay?: string; selectedDay?: string | null }

interface QuotaStoreState {
  workspace: WorkspaceSnapshot | null
  loading: boolean
  sheet: QuotaSheet | null
  setSheet: (sheet: QuotaSheet | null) => void
  applyWorkspace: (ws: WorkspaceSnapshot) => void
  load: () => Promise<void>
  run: (op: () => Promise<WorkspaceSnapshot>, successMsg?: string, options?: QuotaRunOptions) => Promise<boolean>
}

const taskQueues = new Map<string, Promise<unknown>>()
const taskPendingCounts = new Map<string, number>()

function syncSidebarFromWorkspace(ws: WorkspaceSnapshot) {
  const counts: Record<string, number> = {}
  for (const t of ws.tasks) {
    if (t.categoryID) counts[t.categoryID] = (counts[t.categoryID] ?? 0) + 1
  }
  useAppStore.setState({
    categories: ws.categories.map((c) => ({ id: c.id, name: c.name, count: counts[c.id] ?? 0 })),
    undoneBaselineCount: Math.max(0, ws.baselineTotal - ws.baselineDone),
    totalBaselineCount: ws.baselineTotal,
    todayProgress: ws.baselineProgress,
  })
}

export const useQuotaStore = create<QuotaStoreState>((set, get) => ({
  workspace: null,
  loading: false,
  sheet: null,

  setSheet: (sheet) => set({ sheet }),

  applyWorkspace: (ws) => {
    set({ workspace: ws })
    syncSidebarFromWorkspace(ws)
  },

  load: async () => {
    set({ loading: true })
    try {
      const ws = await quotaApi.getWorkspace()
      get().applyWorkspace(ws)
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '加载学习数据失败', 'failure')
    } finally {
      set({ loading: false })
    }
  },

  run: async (op, successMsg, options) => {
    const qKey = options?.queueKey
    if (options?.optimistic) {
      const cur = get().workspace
      if (cur) get().applyWorkspace(options.optimistic(cur))
    }
    const exec = async (): Promise<boolean> => {
      try {
        const ws = await op()
        // Only apply response when no newer queued op for the same key is still in flight
        if (!qKey || (taskPendingCounts.get(qKey) ?? 0) <= 1) {
          get().applyWorkspace(ws)
        }
        if (successMsg) useAppStore.getState().showToast(successMsg, 'success', options?.toastAction)
        return true
      } catch (err) {
        if (options?.optimistic) {
          void quotaApi.getWorkspace().then((fresh) => get().applyWorkspace(fresh)).catch(() => {})
        }
        useAppStore.getState().showToast(err instanceof Error ? err.message : '操作失败', 'failure')
        return false
      }
    }
    if (!qKey) return exec()
    taskPendingCounts.set(qKey, (taskPendingCounts.get(qKey) ?? 0) + 1)
    const prev = taskQueues.get(qKey) ?? Promise.resolve()
    const next = prev.catch(() => {}).then(async () => {
      try {
        return await exec()
      } finally {
        const rem = (taskPendingCounts.get(qKey) ?? 1) - 1
        if (rem <= 0) {
          taskPendingCounts.delete(qKey)
          if (taskQueues.get(qKey) === next) taskQueues.delete(qKey)
        } else {
          taskPendingCounts.set(qKey, rem)
        }
      }
    })
    taskQueues.set(qKey, next)
    return next
  },
}))
