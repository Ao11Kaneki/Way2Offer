import type { AppLanguage } from '@/lib/api'

export type DayStatus = 'complete' | 'missed' | 'leave' | 'rest' | 'neutral' | 'extra'
export type TaskUnit = 'count' | 'minutes'
export type TaskOptionAction = 'none' | 'interview' | 'memorize'
export type TaskLearningState = 'paused' | 'finished'
export type TaskLifecycleAction = 'paused' | 'finished' | 'resumed'
export type GoalRecordKind = 'created' | 'note' | 'finished' | 'phaseChanged' | 'phaseEnded'
export type TaskMergeHistorySource = 'keepPrimary' | 'keepSecondary' | 'combineBoth' | 'fresh'

export interface TaskOption {
  id: string
  title: string
  action: TaskOptionAction
}

export interface TaskOptionProgress {
  id: string
  title: string
  completed: number
}

export interface TaskWorkUnitTotal {
  unit: TaskUnit
  countUnit?: string | null
  total: number
}

export interface TaskWorkDay {
  dayKey: string
  date: number
  title: string
  completed: number
  unit: TaskUnit
  countUnit?: string | null
  optionProgress?: TaskOptionProgress[]
}

export interface TaskOptionBreakdownItem {
  id: string
  optionID?: string | null
  title: string
  recorded: number
  allocated: number
  total: number
  isCurrentOption: boolean
}

export interface TaskOptionUnitBreakdown {
  id: string
  unit: TaskUnit
  countUnit?: string | null
  total: number
  items: TaskOptionBreakdownItem[]
  unattributedPool: number
  allocatedTotal: number
  remainingUnattributed: number
}

export interface TaskAccumulatedWork {
  days: TaskWorkDay[]
  totalsByUnit: TaskWorkUnitTotal[]
  optionBreakdowns: TaskOptionUnitBreakdown[]
  activeDays: number
}

export interface TaskNote {
  id: string
  taskID: string
  title: string
  day: number
  content: string
  updatedAt: number
}

export interface TaskCategory {
  id: string
  name: string
}

export interface GoalRecord {
  id: string
  date: number
  kind: GoalRecordKind
  content: string
}

export interface GoalPhaseInterval {
  start: number
  end?: number | null
}

export interface GoalPhase {
  id: string
  name: string
  note?: string | null
  intervals: GoalPhaseInterval[]
  endedAt?: number | null
}

export interface PhaseStats {
  studiedDays: number
  met: number
  excellent: number
  missed: number
  leave: number
  rest: number
  boundTaskCount: number
  generalTaskCount: number
}

export interface GoalSummary {
  id: string
  title: string
  createdAt: number
  completedAt?: number | null
  isComplete: boolean
  records: GoalRecord[]
  studiedDays: number
  activeTaskCount: number
  activePhaseName?: string
  phases: GoalPhase[]
  activePhaseID?: string | null
  phaseStats: Record<string, PhaseStats>
}

export interface LearningTask {
  id: string
  title: string
  categoryID?: string | null
  unit: TaskUnit
  target: number
  recommendedTarget?: number | null
  daily: boolean
  scheduledDate: number
  createdAt: number
  completed: number
  carryOver: number
  activeTarget?: number | null
  learningState?: TaskLearningState | null
  stateChangedAt?: number | null
  countUnit?: string | null
  advanceCredit?: number | null
  advanceDate?: number | null
  activeAdvance?: number | null
  advanceSent?: number | null
  options?: TaskOption[]
  selectedOptionID?: string | null
  optionCompleted?: Record<string, number>
  completionRequired?: boolean | null
  phaseIDs?: string[]
}

export interface TaskView extends LearningTask {
  totalTarget: number
  totalGoalTarget?: number | null
  progress: number
  isDone: boolean
  goalMet: boolean
  isRequired: boolean
  isActiveInPhase: boolean
  isActionable: boolean
  advanceLimit: number
  todayNote?: TaskNote | null
  accumulatedWork: TaskAccumulatedWork
}

export interface TaskLifecycleRecord {
  id: string
  taskID: string
  title: string
  date: number
  action: TaskLifecycleAction
  unit: TaskUnit
  countUnit?: string | null
  completed: number
  totalTarget: number
  carryOver: number
}

export interface StatusCounts {
  studied: number
  met: number
  excellent: number
  missed: number
  leave: number
  rest: number
}

export interface LearningPeriod {
  startDay: string
  days: number
}

export interface LeaveRecord {
  id: string
  start: number
  days: number
  reason: string
  carryForward: boolean
}

export interface WorkspaceSnapshot {
  currentDayKey: string
  language: string
  selectedGoalID?: string | null
  goals: GoalSummary[]
  categories: TaskCategory[]
  phases: GoalPhase[]
  activePhaseID?: string | null
  phaseStats: Record<string, PhaseStats>
  tasks: TaskView[]
  archivedTasks: LearningTask[]
  lifecycleRecords: TaskLifecycleRecord[]
  allNotes: TaskNote[]
  baselineDone: number
  baselineTotal: number
  baselineProgress: number
  todayStatus: DayStatus
  statusCounts: StatusCounts
  learningPeriod: LearningPeriod
  todayLeave?: LeaveRecord | null
  isRestToday: boolean
}

export interface TaskDraftInput {
  title: string
  categoryID?: string | null
  unit: TaskUnit
  countUnit?: string | null
  target: number
  goalTarget?: number | null
  daily: boolean
  scheduledDate?: string | null
  completionRequired: boolean
  options?: TaskOption[]
  phaseIDs?: string[]
}

export interface TaskWorkConversionInput {
  source: TaskWorkUnitTotal
  convertedTotal: number
}

const APPLE_EPOCH_MS = Date.UTC(2001, 0, 1, 0, 0, 0)

export function appleTimeToDate(secs: number): Date {
  return new Date(APPLE_EPOCH_MS + secs * 1000)
}

export function formatAppleDate(secs: number, lang: AppLanguage, includeTime = false): string {
  const d = appleTimeToDate(secs)
  return d.toLocaleDateString(lang === 'en' ? 'en-US' : 'zh-CN', {
    year: 'numeric',
    month: 'short',
    day: 'numeric',
    ...(includeTime ? { hour: '2-digit', minute: '2-digit' } : {}),
  })
}

export function formatUnitLabel(unit: TaskUnit, countUnit: string | null | undefined, lang: AppLanguage): string {
  if (unit === 'minutes') return lang === 'en' ? 'min' : '分钟'
  const custom = (countUnit ?? '').trim()
  if (custom) return custom
  return lang === 'en' ? 'items' : '个'
}

export function unitKeyOf(unit: TaskUnit, countUnit?: string | null): string {
  if (unit !== 'count') return `${unit}|`
  const cu = (countUnit ?? '').trim()
  return `count|${cu}`
}
