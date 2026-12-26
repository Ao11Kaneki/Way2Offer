import { ApiError } from '@/lib/api'
import { recordKnownRevision } from '@/lib/syncEvents'
import type {
  BackfillNoteInput,
  BackfillRowInput,
  HistoryDayResponse,
  HistoryPeriod,
  HistorySummaryResponse,
  LearningHistoryDay,
  TaskDraftInput,
  TaskLearningState,
  TaskMergeHistorySource,
  TaskUnit,
  TaskWorkConversionInput,
  WorkspaceSnapshot,
} from './quotaTypes'

function clientTZ(): string {
  try {
    return Intl.DateTimeFormat().resolvedOptions().timeZone || ''
  } catch {
    return ''
  }
}

async function reqJSON<T>(path: string, method: string, body?: unknown): Promise<T> {
  const tz = clientTZ()
  const res = await fetch(path, {
    method,
    credentials: 'same-origin',
    headers: {
      'Content-Type': 'application/json',
      ...(tz ? { 'X-Client-TZ': tz } : {}),
    },
    ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
  })
  const text = await res.text()
  const data = text ? JSON.parse(text) : {}
  if (!res.ok) {
    throw new ApiError(res.status, data.error || `HTTP ${res.status}`)
  }
  return data as T
}

function newOpID(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return `web-${crypto.randomUUID()}`
  }
  return `web-${Date.now()}-${Math.random().toString(16).slice(2, 10)}`
}

async function reqWorkspace(path: string, method: string, body?: unknown): Promise<WorkspaceSnapshot> {
  const data = await reqJSON<{ workspace: WorkspaceSnapshot; revision?: string }>(path, method, body)
  recordKnownRevision(data.revision)
  return data.workspace
}

export const quotaApi = {
  getWorkspace: () => reqWorkspace('/api/workspace', 'GET'),
  settleDay: () => reqWorkspace('/api/workspace/settle', 'POST'),

  // Goals
  addGoal: (title: string) => reqWorkspace('/api/goals', 'POST', { title }),
  renameGoal: (id: string, title: string) => reqWorkspace(`/api/goals/${id}`, 'PATCH', { title }),
  selectGoal: (id: string) => reqWorkspace(`/api/goals/${id}/select`, 'POST'),
  completeGoal: (id: string) => reqWorkspace(`/api/goals/${id}/complete`, 'POST'),
  deleteGoal: (id: string) => reqWorkspace(`/api/goals/${id}`, 'DELETE'),
  addGoalNote: (id: string, content: string) => reqWorkspace(`/api/goals/${id}/notes`, 'POST', { content }),
  deleteGoalNote: (id: string, recordId: string) => reqWorkspace(`/api/goals/${id}/notes/${recordId}`, 'DELETE'),

  // Phases
  addPhase: (name: string, note: string | null, activate: boolean) =>
    reqWorkspace('/api/phases', 'POST', { name, note, activate }),
  updatePhase: (id: string, name: string, note: string | null) =>
    reqWorkspace(`/api/phases/${id}`, 'PATCH', { name, note }),
  activatePhase: (id: string) => reqWorkspace(`/api/phases/${id}/activate`, 'POST'),
  endPhase: (id: string) => reqWorkspace(`/api/phases/${id}/end`, 'POST'),
  reopenPhase: (id: string, activate: boolean) => reqWorkspace(`/api/phases/${id}/reopen`, 'POST', { activate }),
  deletePhase: (id: string) => reqWorkspace(`/api/phases/${id}`, 'DELETE'),

  // Categories
  addCategory: (name: string) => reqWorkspace('/api/categories', 'POST', { name }),
  renameCategory: (id: string, name: string) => reqWorkspace(`/api/categories/${id}`, 'PATCH', { name }),
  deleteCategory: (id: string) => reqWorkspace(`/api/categories/${id}`, 'DELETE'),

  // Tasks
  addTask: (draft: TaskDraftInput) => reqWorkspace('/api/tasks', 'POST', draft),
  updateTask: (id: string, draft: TaskDraftInput, workConversions?: TaskWorkConversionInput[]) =>
    reqWorkspace(`/api/tasks/${id}`, 'PATCH', { draft, workConversions }),
  deleteTask: (id: string) => reqWorkspace(`/api/tasks/${id}`, 'DELETE'),
  setProgress: (id: string, value: number, optionID?: string | null) =>
    reqWorkspace(`/api/tasks/${id}/progress`, 'POST', { value, intent: 'set', opID: newOpID(), optionID }),
  adjustProgress: (id: string, delta: number, optionID?: string | null) =>
    reqWorkspace(`/api/tasks/${id}/progress`, 'POST', { delta, intent: 'add', opID: newOpID(), optionID }),
  setOptionProgress: (id: string, optionValues: Record<string, number>) =>
    reqWorkspace(`/api/tasks/${id}/option-progress`, 'POST', { optionValues }),
  selectOption: (id: string, optionID: string) =>
    reqWorkspace(`/api/tasks/${id}/select-option`, 'POST', { optionID }),
  toggleComplete: (id: string) => reqWorkspace(`/api/tasks/${id}/toggle`, 'POST', { opID: newOpID() }),
  incrementTask: (id: string) => reqWorkspace(`/api/tasks/${id}/increment`, 'POST', { opID: newOpID() }),
  advanceTask: (id: string, amount: number) => reqWorkspace(`/api/tasks/${id}/advance`, 'POST', { amount }),
  stopTask: (id: string, state: TaskLearningState) => reqWorkspace(`/api/tasks/${id}/stop`, 'POST', { state }),
  resumeTask: (id: string) => reqWorkspace(`/api/tasks/${id}/resume`, 'POST'),
  saveTaskNote: (id: string, content: string, title?: string, dayKey?: string) =>
    reqWorkspace(`/api/tasks/${id}/note`, 'POST', { content, title, dayKey }),
  setAllocations: (id: string, unit: TaskUnit, countUnit: string | null | undefined, values: Record<string, number>) =>
    reqWorkspace(`/api/tasks/${id}/allocations`, 'POST', { unit, countUnit, values }),
  convertWorkUnits: (id: string, conversions: TaskWorkConversionInput[]) =>
    reqWorkspace(`/api/tasks/${id}/convert-units`, 'POST', { conversions }),
  reorderTasks: (orderedIDs: string[]) => reqWorkspace('/api/tasks/reorder', 'POST', { orderedIDs }),
  reorderCategories: (orderedIDs: string[]) => reqWorkspace('/api/categories/reorder', 'POST', { orderedIDs }),
  mergeTasks: (primaryID: string, secondaryID: string, draft: TaskDraftInput, historySource: TaskMergeHistorySource) =>
    reqWorkspace('/api/tasks/merge', 'POST', { primaryID, secondaryID, draft, historySource }),
  deleteArchivedTask: (id: string) => reqWorkspace(`/api/archive/tasks/${id}`, 'DELETE'),
  deleteLifecycleRecord: (id: string) => reqWorkspace(`/api/archive/records/${id}`, 'DELETE'),

  // Leave & Rest
  addLeave: (startDay: string, days: number, reason: string, carryForward: boolean) =>
    reqWorkspace('/api/leaves', 'POST', { startDay, days, reason, carryForward }),
  cancelLeaveDay: (dayKey: string) => reqWorkspace('/api/leaves/cancel-day', 'POST', { dayKey }),
  cancelRemainingLeave: (id: string) => reqWorkspace(`/api/leaves/${id}/remaining`, 'DELETE'),
  takeRestToday: () => reqWorkspace('/api/rest/today', 'POST'),
  dismissRestPrompt: () => reqWorkspace('/api/rest/dismiss', 'POST'),
  addRest: (startDay: string, days: number) => reqWorkspace('/api/rest', 'POST', { startDay, days }),
  cancelRestDay: (dayKey: string) => reqWorkspace('/api/rest/cancel-day', 'POST', { dayKey }),

  // History, Backfill & Stats
  getHistoryDay: (dayKey: string, goalId?: string | null) => {
    const qs = new URLSearchParams({ day: dayKey })
    if (goalId) qs.set('goalId', goalId)
    return reqJSON<HistoryDayResponse>(`/api/history/day?${qs.toString()}`, 'GET')
  },
  getHistorySummary: (period: HistoryPeriod, anchorDay: string, goalId?: string | null) => {
    const qs = new URLSearchParams({ period, anchor: anchorDay })
    if (goalId) qs.set('goalId', goalId)
    return reqJSON<HistorySummaryResponse>(`/api/history/summary?${qs.toString()}`, 'GET')
  },
  saveBackfill: async (
    dayKey: string,
    rows: BackfillRowInput[],
    notes: BackfillNoteInput[],
    creditLegacyCarry: boolean,
  ) => {
    const data = await reqJSON<{ workspace: WorkspaceSnapshot; day: LearningHistoryDay; revision?: string }>(
      '/api/history/backfill',
      'POST',
      {
        dayKey,
        rows,
        notes,
        creditLegacyCarry,
      },
    )
    recordKnownRevision(data.revision)
    return data
  },
  deleteHistoryRecord: async (dayKey: string, taskID: string) => {
    const data = await reqJSON<{ workspace: WorkspaceSnapshot; day: LearningHistoryDay; revision?: string }>(
      '/api/history/delete-record',
      'POST',
      {
        dayKey,
        taskID,
      },
    )
    recordKnownRevision(data.revision)
    return data
  },
}
