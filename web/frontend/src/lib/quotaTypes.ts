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

export interface DailyQuizSpec {
  projectQuota: number
  knowledgeQuota: number
  algorithmQuota: number
  experienceQuota: number
  reviewRatioCap: number
  onlyMemorizationBank: boolean
  projectIDs?: string[]
  experienceIDs?: string[]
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
  dailyQuiz?: DailyQuizSpec | null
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
  history: Record<string, DayStatus>
  leaves: LeaveRecord[]
  restDays: string[]
  restStreakDays: number
  shouldOfferRestToday: boolean
}

export interface DayTaskRecord {
  id: string
  title: string
  unit: TaskUnit
  countUnit?: string | null
  baseline: number
  goal?: number | null
  carryOver: number
  completed: number
  progressRecorded?: boolean | null
  advanceSent?: number | null
  advanceReceived?: number | null
  completionRequired?: boolean | null
  options?: TaskOption[]
  optionProgress?: TaskOptionProgress[]
}

export interface DayLearningRecord {
  date: number
  tasks: DayTaskRecord[]
  onLeave: boolean
  skipFreshQuota: boolean
  inferred: boolean
  updatedAt?: number | null
  originalStatus?: DayStatus | null
  deletedTaskIDs?: string[]
  onRest?: boolean | null
}

export interface LearningHistoryDay {
  dayKey: string
  date: number
  status: DayStatus
  record?: DayLearningRecord | null
  notes: TaskNote[]
  isToday: boolean
  isInProgress: boolean
  completedTasks: number
  requiredTasks: number
}

export interface TaskLearningAmount {
  taskID: string
  title: string
  unit: TaskUnit
  countUnit?: string | null
  completed: number
  optionProgress: TaskOptionProgress[]
}

export type HistoryPeriod = 'week' | 'month' | 'year'

export interface LearningHistorySummary {
  period: HistoryPeriod
  startDay: string
  endDay: string
  met: number
  excellent: number
  missed: number
  leave: number
  rest: number
  noteCount: number
  completedTasks: number
  requiredTasks: number
  days: LearningHistoryDay[]
  learningAmounts: TaskLearningAmount[]
}

export interface HistoryDayResponse {
  day: LearningHistoryDay
  backfillTemplate: DayLearningRecord
  leave?: LeaveRecord | null
  isRest: boolean
  canEdit: boolean
}

export interface HistorySummaryResponse {
  summary: LearningHistorySummary
  history: Record<string, DayStatus>
  leaves: LeaveRecord[]
  restDays: string[]
  currentDayKey: string
  todayStatus: DayStatus
  canEdit: boolean
}

export interface BackfillRowInput {
  taskID: string
  completed: number | null
  optionProgress?: TaskOptionProgress[]
}

export interface BackfillNoteInput {
  taskID: string
  title: string
  content: string
}

export interface TaskDraftInput {
  title: string
  categoryID?: string | null
  unit: TaskUnit
  countUnit?: string | null
  target: number
  goalTarget?: number | null
  daily: boolean
  scheduledDate?: string | number | null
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

export function formatLocalDayKey(d: Date): string {
  const y = d.getFullYear()
  const m = String(d.getMonth() + 1).padStart(2, '0')
  const day = String(d.getDate()).padStart(2, '0')
  return `${y}-${m}-${day}`
}

export function parseLocalDayKey(key: string): Date {
  const [y, m, d] = key.split('-').map(Number)
  if (!y || !m || !d) return new Date()
  return new Date(y, m - 1, d)
}

export function addDaysLocal(key: string, delta: number): string {
  const d = parseLocalDayKey(key)
  d.setDate(d.getDate() + delta)
  return formatLocalDayKey(d)
}

export function dayTaskTotalTarget(r: DayTaskRecord): number {
  return Math.max(0, r.baseline - (r.advanceReceived ?? 0)) + r.carryOver
}

export function dayTaskTotalGoal(r: DayTaskRecord): number | null {
  if (r.baseline <= 0 || r.goal == null) return null
  return Math.max(0, r.goal - (r.advanceReceived ?? 0)) + r.carryOver
}

export function dayRecordHasProgress(rec: DayLearningRecord, row: DayTaskRecord): boolean {
  if (row.progressRecorded != null) return row.progressRecorded
  return !rec.inferred || row.completed > 0
}

export function statusForDay(
  dayKey: string,
  currentDayKey: string,
  todayStatus: DayStatus,
  history: Record<string, DayStatus>,
  leaves: LeaveRecord[],
  restDays: string[],
): DayStatus {
  if (dayKey === currentDayKey) return todayStatus
  const target = parseLocalDayKey(dayKey)
  for (const lv of leaves) {
    const start = appleTimeToDate(lv.start)
    const s = new Date(start.getFullYear(), start.getMonth(), start.getDate())
    const e = new Date(s.getFullYear(), s.getMonth(), s.getDate() + lv.days)
    if (target >= s && target < e) return 'leave'
  }
  if (restDays.includes(dayKey)) return 'rest'
  return history[dayKey] ?? 'neutral'
}

export function leaveForDay(dayKey: string, leaves: LeaveRecord[]): LeaveRecord | null {
  const target = parseLocalDayKey(dayKey)
  for (const lv of leaves) {
    const start = appleTimeToDate(lv.start)
    const s = new Date(start.getFullYear(), start.getMonth(), start.getDate())
    const e = new Date(s.getFullYear(), s.getMonth(), s.getDate() + lv.days)
    if (target >= s && target < e) return lv
  }
  return null
}
