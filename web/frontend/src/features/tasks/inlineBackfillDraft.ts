import {
  dayRecordHasProgress,
  dayTaskTotalTarget,
  type BackfillNoteInput,
  type BackfillRowInput,
  type DayLearningRecord,
  type DayTaskRecord,
  type TaskNote,
  type TaskOption,
  type TaskOptionProgress,
  type WorkspaceSnapshot,
} from '@/lib/quotaTypes'

export interface InlineOptionInputs {
  options: TaskOption[]
  amounts: Record<string, string>
  unassigned: string | null
  edited: boolean
}

export interface InlineBackfillDraft {
  dayKey: string
  record: DayLearningRecord
  inputs: Record<string, string>
  optionInputs: Record<string, InlineOptionInputs>
  selectedOptions: Record<string, string>
  notes: Record<string, string>
  creditLegacyCarry: boolean
  dirty: boolean
}

export function parseBackfillAmount(text: string): number | null {
  const trimmed = text.trim()
  if (trimmed === '') return 0
  if (!/^\d+$/.test(trimmed)) return null
  const n = Number(trimmed)
  return n >= 0 && n <= 1_000_000 ? n : null
}

export function optionInputsTotal(opt: InlineOptionInputs): number | null {
  let sum = 0
  for (const o of opt.options) {
    const v = parseBackfillAmount(opt.amounts[o.id] ?? '')
    if (v === null) return null
    sum += v
  }
  if (opt.unassigned !== null) {
    const rem = parseBackfillAmount(opt.unassigned)
    if (rem === null) return null
    sum += rem
  }
  return sum
}

export function isBackfillDraftValid(draft: InlineBackfillDraft): boolean {
  if (draft.record.tasks.length === 0) return false
  for (const v of Object.values(draft.notes)) {
    if (v.length > 10_000) return false
  }
  for (const v of Object.values(draft.inputs)) {
    if (parseBackfillAmount(v) === null) return false
  }
  for (const opt of Object.values(draft.optionInputs)) {
    if (!opt.edited) continue
    const total = optionInputsTotal(opt)
    if (total === null || total > 1_000_000) return false
  }
  return true
}

function resolveBackfillOptions(row: DayTaskRecord, workspace: WorkspaceSnapshot | null): TaskOption[] {
  const result: TaskOption[] = []
  const seen = new Set<string>()
  const pushUnique = (opt: TaskOption) => {
    const key = opt.id.toLowerCase()
    if (!key || seen.has(key)) return
    seen.add(key)
    result.push(opt)
  }
  if (row.options && row.options.length > 0) {
    for (const opt of row.options) pushUnique(opt)
  } else {
    const live =
      workspace?.tasks.find((t) => t.id === row.id) ??
      workspace?.archivedTasks.find((t) => t.id === row.id)
    if (
      live &&
      live.unit === row.unit &&
      (live.countUnit ?? '') === (row.countUnit ?? '') &&
      live.options &&
      live.options.length > 0
    ) {
      for (const opt of live.options) pushUnique(opt)
    }
  }
  if (row.optionProgress && row.optionProgress.length > 0) {
    for (const p of row.optionProgress) {
      if (p.id) pushUnique({ id: p.id, title: p.title, action: 'none' })
    }
  }
  return result
}

export function createInlineBackfillDraft(
  dayKey: string,
  record: DayLearningRecord,
  existingNotes: TaskNote[],
  workspace: WorkspaceSnapshot | null,
): InlineBackfillDraft {
  const inputs: Record<string, string> = {}
  const optionInputs: Record<string, InlineOptionInputs> = {}
  const selectedOptions: Record<string, string> = {}
  const notes: Record<string, string> = {}
  const noteByTask = new Map(existingNotes.map((n) => [n.taskID, n.content]))

  for (const row of record.tasks) {
    const options = resolveBackfillOptions(row, workspace)
    if (options.length === 0) {
      inputs[row.id] = dayRecordHasProgress(record, row) ? String(row.completed) : ''
    } else {
      const progressMap = new Map((row.optionProgress ?? []).map((p) => [p.id, p.completed]))
      const amounts: Record<string, string> = {}
      let assignedSum = 0
      for (const opt of options) {
        const val = progressMap.get(opt.id) ?? 0
        amounts[opt.id] = String(val)
        assignedSum += val
      }
      const unassigned = Math.max(0, row.completed - assignedSum)
      optionInputs[row.id] = {
        options,
        amounts,
        unassigned: unassigned > 0 ? String(unassigned) : null,
        edited: false,
      }
      selectedOptions[row.id] = options[0].id
    }
    notes[row.id] = noteByTask.get(row.id) ?? ''
  }

  return {
    dayKey,
    record,
    inputs,
    optionInputs,
    selectedOptions,
    notes,
    creditLegacyCarry: false,
    dirty: false,
  }
}

export function draftCurrentCompleted(draft: InlineBackfillDraft, row: DayTaskRecord): number {
  const opt = draft.optionInputs[row.id]
  if (opt) return optionInputsTotal(opt) ?? row.completed
  return parseBackfillAmount(draft.inputs[row.id] ?? '') ?? 0
}

export function draftActiveOptionID(draft: InlineBackfillDraft, row: DayTaskRecord): string | null {
  const opt = draft.optionInputs[row.id]
  if (!opt || opt.options.length === 0) return null
  const chosen = draft.selectedOptions[row.id]
  if (chosen && opt.options.some((o) => o.id === chosen)) return chosen
  return opt.options[0].id
}

export function draftSetOption(
  draft: InlineBackfillDraft,
  taskID: string,
  optionID: string,
  value: string,
): InlineBackfillDraft {
  const prev = draft.optionInputs[taskID]
  if (!prev) return draft
  return {
    ...draft,
    dirty: true,
    optionInputs: {
      ...draft.optionInputs,
      [taskID]: { ...prev, edited: true, amounts: { ...prev.amounts, [optionID]: value } },
    },
  }
}

export function draftStepOption(
  draft: InlineBackfillDraft,
  taskID: string,
  optionID: string,
  delta: number,
): InlineBackfillDraft {
  const prev = draft.optionInputs[taskID]
  if (!prev) return draft
  const cur = parseBackfillAmount(prev.amounts[optionID] ?? '') ?? 0
  const next = Math.min(1_000_000, Math.max(0, cur + delta))
  return draftSetOption(draft, taskID, optionID, String(next))
}

export function draftSetUnassigned(draft: InlineBackfillDraft, taskID: string, value: string): InlineBackfillDraft {
  const prev = draft.optionInputs[taskID]
  if (!prev) return draft
  return {
    ...draft,
    dirty: true,
    optionInputs: { ...draft.optionInputs, [taskID]: { ...prev, edited: true, unassigned: value } },
  }
}

export function draftStepUnassigned(draft: InlineBackfillDraft, taskID: string, delta: number): InlineBackfillDraft {
  const prev = draft.optionInputs[taskID]
  if (!prev) return draft
  const cur = parseBackfillAmount(prev.unassigned ?? '') ?? 0
  const next = Math.min(1_000_000, Math.max(0, cur + delta))
  return draftSetUnassigned(draft, taskID, String(next))
}

export function draftSetTask(draft: InlineBackfillDraft, row: DayTaskRecord, value: string): InlineBackfillDraft {
  return { ...draft, dirty: true, inputs: { ...draft.inputs, [row.id]: value } }
}

export function draftStepTask(draft: InlineBackfillDraft, row: DayTaskRecord, delta: number): InlineBackfillDraft {
  const opt = draft.optionInputs[row.id]
  const activeOpt = draftActiveOptionID(draft, row)
  if (opt && activeOpt) {
    if (delta < 0) {
      const activeVal = parseBackfillAmount(opt.amounts[activeOpt] ?? '') ?? 0
      if (activeVal > 0) return draftStepOption(draft, row.id, activeOpt, delta)
      if (opt.unassigned !== null && (parseBackfillAmount(opt.unassigned) ?? 0) > 0) {
        return draftStepUnassigned(draft, row.id, delta)
      }
      for (let i = opt.options.length - 1; i >= 0; i--) {
        const cand = opt.options[i]
        if ((parseBackfillAmount(opt.amounts[cand.id] ?? '') ?? 0) > 0) {
          return draftStepOption(draft, row.id, cand.id, delta)
        }
      }
      return draft
    }
    return draftStepOption(draft, row.id, activeOpt, delta)
  }
  const cur = parseBackfillAmount(draft.inputs[row.id] ?? '') ?? 0
  const next = Math.min(1_000_000, Math.max(0, cur + delta))
  return draftSetTask(draft, row, String(next))
}

export function draftToggleComplete(draft: InlineBackfillDraft, row: DayTaskRecord): InlineBackfillDraft {
  const totalTarget = dayTaskTotalTarget(row)
  const completed = draftCurrentCompleted(draft, row)
  const isDone = completed >= totalTarget && (row.baseline > 0 || totalTarget > 0)
  const opt = draft.optionInputs[row.id]
  const activeOpt = draftActiveOptionID(draft, row)
  if (opt && activeOpt) {
    if (isDone) {
      const zeroAmounts: Record<string, string> = {}
      for (const o of opt.options) zeroAmounts[o.id] = '0'
      return {
        ...draft,
        dirty: true,
        optionInputs: {
          ...draft.optionInputs,
          [row.id]: { ...opt, edited: true, amounts: zeroAmounts, unassigned: opt.unassigned !== null ? '0' : null },
        },
      }
    }
    const needed = Math.max(0, totalTarget - completed)
    const cur = parseBackfillAmount(opt.amounts[activeOpt] ?? '') ?? 0
    return draftSetOption(draft, row.id, activeOpt, String(Math.min(1_000_000, cur + needed)))
  }
  return draftSetTask(draft, row, isDone ? '0' : String(totalTarget))
}

export function buildBackfillPayload(draft: InlineBackfillDraft): {
  rows: BackfillRowInput[]
  notes: BackfillNoteInput[]
} {
  const rows: BackfillRowInput[] = []
  for (const row of draft.record.tasks) {
    const opt = draft.optionInputs[row.id]
    if (opt) {
      if (opt.edited) {
        const total = optionInputsTotal(opt) ?? 0
        const optionProgress: TaskOptionProgress[] = opt.options
          .map((o) => ({ id: o.id, title: o.title, completed: parseBackfillAmount(opt.amounts[o.id] ?? '') ?? 0 }))
          .filter((p) => p.completed > 0)
        rows.push({ taskID: row.id, completed: total, optionProgress })
      } else if (dayRecordHasProgress(draft.record, row)) {
        rows.push({ taskID: row.id, completed: row.completed, optionProgress: row.optionProgress })
      } else {
        rows.push({ taskID: row.id, completed: null })
      }
    } else {
      const raw = (draft.inputs[row.id] ?? '').trim()
      if (raw === '') {
        rows.push({ taskID: row.id, completed: dayRecordHasProgress(draft.record, row) ? 0 : null })
      } else {
        rows.push({ taskID: row.id, completed: parseBackfillAmount(raw) ?? 0 })
      }
    }
  }
  const notes: BackfillNoteInput[] = draft.record.tasks.map((r) => ({
    taskID: r.id,
    title: r.title,
    content: draft.notes[r.id] ?? '',
  }))
  return { rows, notes }
}
