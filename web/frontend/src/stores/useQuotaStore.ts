import { create } from 'zustand'
import { quotaApi } from '@/lib/quotaApi'
import type { WorkspaceSnapshot } from '@/lib/quotaTypes'
import { useAppStore } from './useAppStore'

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
  run: (op: () => Promise<WorkspaceSnapshot>, successMsg?: string) => Promise<boolean>
}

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

  run: async (op, successMsg) => {
    try {
      const ws = await op()
      get().applyWorkspace(ws)
      if (successMsg) useAppStore.getState().showToast(successMsg, 'success')
      return true
    } catch (err) {
      useAppStore.getState().showToast(err instanceof Error ? err.message : '操作失败', 'failure')
      return false
    }
  },
}))
