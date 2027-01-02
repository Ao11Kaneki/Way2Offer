import { useEffect, useRef, useState } from 'react'
import {
  DndContext,
  PointerSensor,
  closestCenter,
  useSensor,
  useSensors,
  type DragEndEvent,
} from '@dnd-kit/core'
import { SortableContext, arrayMove, verticalListSortingStrategy } from '@dnd-kit/sortable'
import {
  Archive,
  BadgeCheck,
  CalendarClock,
  Check,
  ChevronLeft,
  ChevronRight,
  Coffee,
  CornerDownRight,
  Moon,
  Plus,
  RotateCcw,
  Search,
  SquarePen,
  X,
} from 'lucide-react'
import { DQButton, DQIconButton, DQSegmented, EmptyState } from '@/components/dq'
import { dayStatusColor, dayStatusLabel } from '@/features/calendar/CalendarCell'
import { CalendarStrip } from '@/features/calendar/CalendarStrip'
import { GoalContextPicker } from '@/features/goals/GoalContextPicker'
import { GoalPhasesBar } from '@/features/goals/GoalPhasesBar'
import { MarkdownRenderer } from '@/features/library/MarkdownRenderer'
import { QuickNoteEntryButton } from '@/features/notes/QuickNoteEntryButton'
import { quotaApi } from '@/lib/quotaApi'
import {
  addDaysLocal,
  dayRecordHasProgress,
  dayTaskTotalTarget,
  formatLocalDayKey,
  leaveForDay,
  parseLocalDayKey,
  statusForDay,
  type HistoryDayResponse,
} from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useDailyQuizStore } from '@/stores/useDailyQuizStore'
import { useQuotaStore } from '@/stores/useQuotaStore'
import { DailyQuizAnalyticsModal } from './DailyQuizAnalyticsModal'
import { DailyQuizConfigModal } from './DailyQuizConfigModal'
import { DailyQuizSessionModal } from './DailyQuizSessionModal'
import { DailyQuizTaskCard } from './DailyQuizTaskCard'
import { HistoryTaskRow } from './HistoryTaskRow'
import {
  buildBackfillPayload,
  createInlineBackfillDraft,
  draftCurrentCompleted,
  isBackfillDraftValid,
  type InlineBackfillDraft,
} from './inlineBackfillDraft'
import { InlineBackfillTaskRow } from './InlineBackfillTaskRow'
import { BaselineSummary, StudyDaysSummary } from './SummaryStrip'
import { TaskRow } from './TaskRow'

export function TaskListView() {
  const route = useAppStore((s) => s.route)
  const language = useAppStore((s) => s.language)
  const workspace = useQuotaStore((s) => s.workspace)
  const run = useQuotaStore((s) => s.run)
  const setSheet = useQuotaStore((s) => s.setSheet)
  const t = useT()

  const applyWorkspace = useQuotaStore((s) => s.applyWorkspace)
  const showToast = useAppStore((s) => s.showToast)
  const loadDailyQuiz = useDailyQuizStore((s) => s.load)
  const [quizInviteDismissed, setQuizInviteDismissed] = useState<boolean>(() => {
    try {
      return window.localStorage.getItem('way2offer.dailyQuizInviteDismissed') === '1'
    } catch {
      return false
    }
  })

  const dismissQuizInvite = () => {
    setQuizInviteDismissed(true)
    try {
      window.localStorage.setItem('way2offer.dailyQuizInviteDismissed', '1')
    } catch {
      // ignore storage quota errors
    }
  }

  useEffect(() => {
    if (!workspace) return
    void loadDailyQuiz(true)
  }, [workspace?.selectedGoalID, workspace?.currentDayKey, loadDailyQuiz])

  const [filter, setFilter] = useState<'all' | 'incomplete'>('all')
  const [query, setQuery] = useState('')
  const [searchFocused, setSearchFocused] = useState(false)
  const searchRef = useRef<HTMLInputElement>(null)

  const [viewingDayKey, setViewingDayKey] = useState<string>(
    () => workspace?.currentDayKey ?? formatLocalDayKey(new Date()),
  )
  const [backfillDraft, setBackfillDraft] = useState<InlineBackfillDraft | null>(null)
  const [savingBackfill, setSavingBackfill] = useState(false)
  const [historyDayResp, setHistoryDayResp] = useState<HistoryDayResponse | null>(null)
  const [historyRefreshTick, setHistoryRefreshTick] = useState(0)
  const prevCurrentDayRef = useRef<string | null>(workspace?.currentDayKey ?? null)
  const prevScopeRef = useRef<string>('')

  const sensors = useSensors(useSensor(PointerSensor, { activationConstraint: { distance: 6 } }))

  const routeScopeKey =
    route.kind === 'category'
      ? `category:${route.id}:${workspace?.selectedGoalID ?? ''}`
      : route.kind === 'workspace'
        ? `workspace:${workspace?.selectedGoalID ?? ''}`
        : ''

  useEffect(() => {
    if (!routeScopeKey) return
    if (prevScopeRef.current && prevScopeRef.current !== routeScopeKey) {
      setFilter('all')
      setQuery('')
      setBackfillDraft(null)
      if (workspace?.currentDayKey) setViewingDayKey(workspace.currentDayKey)
    }
    prevScopeRef.current = routeScopeKey
  }, [routeScopeKey, workspace?.currentDayKey])

  useEffect(() => {
    const cur = workspace?.currentDayKey
    if (!cur) return
    const prev = prevCurrentDayRef.current
    if (prev === null || viewingDayKey === prev || viewingDayKey > cur) {
      setViewingDayKey(cur)
    }
    prevCurrentDayRef.current = cur
  }, [workspace?.currentDayKey])

  useEffect(() => {
    setBackfillDraft(null)
    setHistoryDayResp(null)
  }, [viewingDayKey])

  const isCategoryRoute = route.kind === 'category'
  const viewingToday = isCategoryRoute || !workspace || viewingDayKey === workspace.currentDayKey

  // Re-fetch historical day whenever workspace snapshot changes (e.g. leave/rest toggle or SSE sync)
  useEffect(() => {
    if (!workspace || viewingToday) {
      setHistoryDayResp(null)
      return
    }
    let cancelled = false
    const requestedDay = viewingDayKey
    quotaApi
      .getHistoryDay(requestedDay)
      .then((res) => {
        if (!cancelled && res.day.dayKey === requestedDay) setHistoryDayResp(res)
      })
      .catch(() => {
        if (!cancelled) setHistoryDayResp(null)
      })
    return () => {
      cancelled = true
    }
  }, [workspace, viewingDayKey, viewingToday, historyRefreshTick])

  const confirmLeaveBackfill = (): boolean => {
    if (!backfillDraft?.dirty) return true
    return window.confirm(t('当前补记有未保存的修改，确认放弃？', 'Discard unsaved backfill changes?'))
  }

  const navigateDay = (nextDayKey: string) => {
    if (nextDayKey === viewingDayKey) return
    if (!confirmLeaveBackfill()) return
    setViewingDayKey(nextDayKey)
  }

  const startBackfill = () => {
    if (
      !historyDayResp ||
      historyDayResp.day.dayKey !== viewingDayKey ||
      !historyDayResp.backfillTemplate ||
      !historyDayResp.canEdit
    ) {
      return
    }
    setBackfillDraft(
      createInlineBackfillDraft(
        viewingDayKey,
        historyDayResp.backfillTemplate,
        historyDayResp.day.notes,
        workspace,
      ),
    )
  }

  const saveBackfill = async () => {
    if (!backfillDraft || savingBackfill || !isBackfillDraftValid(backfillDraft) || !backfillDraft.dirty) return
    const { rows, notes } = buildBackfillPayload(backfillDraft)
    setSavingBackfill(true)
    try {
      const res = await quotaApi.saveBackfill(
        backfillDraft.dayKey,
        rows,
        notes,
        backfillDraft.creditLegacyCarry,
      )
      applyWorkspace(res.workspace)
      setBackfillDraft(null)
      setHistoryRefreshTick((k) => k + 1)
      showToast(t(`已保存 ${backfillDraft.dayKey} 的补记`, `Backfill saved for ${backfillDraft.dayKey}`))
    } catch (e) {
      showToast(e instanceof Error ? e.message : t('保存补记失败', 'Failed to save backfill'), 'failure')
    } finally {
      setSavingBackfill(false)
    }
  }

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (route.kind !== 'workspace' && route.kind !== 'category') return
      if (useQuotaStore.getState().sheet !== null) return
      if (backfillDraft) {
        if (e.key === 'Escape') {
          e.preventDefault()
          if (confirmLeaveBackfill()) setBackfillDraft(null)
          return
        }
        if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 's') {
          e.preventDefault()
          void saveBackfill()
          return
        }
      }
      if ((e.metaKey || e.ctrlKey) && !e.altKey) {
        const key = e.key.toLowerCase()
        if (key === 'f') {
          e.preventDefault()
          searchRef.current?.focus()
          return
        }
        if (!e.shiftKey && key === 'n') {
          e.preventDefault()
          setSheet({ kind: 'newTask', defaultCategoryId: route.kind === 'category' ? route.id : null })
          return
        }
        if (route.kind === 'workspace' && workspace) {
          if (e.key === '[') {
            e.preventDefault()
            navigateDay(addDaysLocal(viewingDayKey, -1))
            return
          }
          if (e.key === ']') {
            const next = addDaysLocal(viewingDayKey, 1)
            if (next <= workspace.currentDayKey) {
              e.preventDefault()
              navigateDay(next)
            }
            return
          }
          if (key === 't') {
            e.preventDefault()
            navigateDay(workspace.currentDayKey)
            return
          }
        }
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [route, setSheet, backfillDraft, savingBackfill, viewingDayKey, workspace])

  if (!workspace) {
    return (
      <div className="flex h-full items-center justify-center bg-dq-canvas text-[12px] text-dq-secondary">
        {t('正在加载学习工作区…', 'Loading workspace…')}
      </div>
    )
  }

  const isCategory = route.kind === 'category'
  const sectionTitle = isCategory
    ? workspace.categories.find((c) => c.id === route.id)?.name ?? t('集合', 'Collection')
    : t('每日任务', 'Daily tasks')

  const baseTasks = isCategory
    ? workspace.tasks.filter((task) => task.categoryID === route.id)
    : workspace.tasks.filter((task) => task.isActionable)

  const trimmed = query.trim().toLowerCase()
  const shown = baseTasks.filter(
    (task) =>
      (filter === 'all' || !task.isDone) &&
      (!trimmed || task.title.toLowerCase().includes(trimmed)),
  )
  const dailyQuizTask = !isCategory ? baseTasks.find((x) => x.dailyQuiz != null) ?? null : null
  const pausedDailyQuiz = !isCategory ? workspace.archivedTasks.find((x) => x.dailyQuiz != null) ?? null : null
  const showPinnedQuizCard =
    !isCategory &&
    (dailyQuizTask
      ? (filter === 'all' || !dailyQuizTask.isDone) &&
        (!trimmed || dailyQuizTask.title.toLowerCase().includes(trimmed))
      : !quizInviteDismissed && !pausedDailyQuiz && filter === 'all' && !trimmed)
  const regularShown = !isCategory ? shown.filter((x) => x.dailyQuiz == null) : shown

  const hasActivePhase = !isCategory && Boolean(workspace.activePhaseID)
  const primaryTasks = hasActivePhase ? regularShown.filter((x) => x.isActiveInPhase) : regularShown
  const offPhaseTasks = hasActivePhase ? regularShown.filter((x) => !x.isActiveInPhase) : []

  const primaryIds = primaryTasks.map((x) => x.id)
  const offPhaseIds = offPhaseTasks.map((x) => x.id)

  const handleDragEnd = (ids: string[]) => (event: DragEndEvent) => {
    const { active, over } = event
    if (!over || active.id === over.id) return
    const oldIdx = ids.indexOf(String(active.id))
    const newIdx = ids.indexOf(String(over.id))
    if (oldIdx < 0 || newIdx < 0) return
    const nextOrder = arrayMove(ids, oldIdx, newIdx)
    void run(() => quotaApi.reorderTasks(nextOrder))
  }

  const handleMoveOrder = (ids: string[], id: string, dir: 'up' | 'down' | 'top' | 'bottom') => {
    const idx = ids.indexOf(id)
    if (idx < 0) return
    const dest =
      dir === 'up'
        ? Math.max(0, idx - 1)
        : dir === 'down'
          ? Math.min(ids.length - 1, idx + 1)
          : dir === 'top'
            ? 0
            : ids.length - 1
    if (dest === idx) return
    const next = [...ids]
    next.splice(idx, 1)
    next.splice(dest, 0, id)
    void run(() => quotaApi.reorderTasks(next))
  }

  const isViewingToday = isCategory || viewingDayKey === workspace.currentDayKey
  const activeDate = parseLocalDayKey(isViewingToday ? workspace.currentDayKey : viewingDayKey)
  const dateLabelText = activeDate.toLocaleDateString(language === 'en' ? 'en-US' : 'zh-CN', {
    month: 'long',
    day: 'numeric',
    weekday: 'long',
  })

  const viewingStatus =
    historyDayResp?.day.status ??
    statusForDay(
      viewingDayKey,
      workspace.currentDayKey,
      workspace.todayStatus,
      workspace.history,
      workspace.leaves,
      workspace.restDays,
    )
  const viewingLeave = leaveForDay(viewingDayKey, workspace.leaves)
  const viewingRest = workspace.restDays.includes(viewingDayKey)

  const shiftViewingDay = (delta: number) => {
    const next = addDaysLocal(viewingDayKey, delta)
    if (next <= workspace.currentDayKey) navigateDay(next)
  }

  const historyRecord = historyDayResp?.day.record ?? null
  const historyRows = historyRecord?.tasks ?? []
  const shownHistoryRows = historyRows.filter((row) => {
    const rowDone =
      historyRecord != null &&
      dayRecordHasProgress(historyRecord, row) &&
      row.completed >= dayTaskTotalTarget(row) &&
      (row.baseline > 0 || dayTaskTotalTarget(row) > 0)
    return (filter === 'all' || !rowDone) && (!trimmed || row.title.toLowerCase().includes(trimmed))
  })
  const totalListCount = isViewingToday
    ? baseTasks.length
    : backfillDraft
      ? backfillDraft.record.tasks.length
      : historyRows.length
  const incompleteListCount = isViewingToday
    ? baseTasks.filter((x) => !x.isDone).length
    : backfillDraft
      ? backfillDraft.record.tasks.filter((r) => {
          const tt = dayTaskTotalTarget(r)
          const done = draftCurrentCompleted(backfillDraft, r) >= tt && (r.baseline > 0 || tt > 0)
          return !done
        }).length
      : historyRows.filter((row) => {
          const done =
            historyRecord != null &&
            dayRecordHasProgress(historyRecord, row) &&
            row.completed >= dayTaskTotalTarget(row) &&
            (row.baseline > 0 || dayTaskTotalTarget(row) > 0)
          return !done
        }).length
  const orphanHistoryNotes = (historyDayResp?.day.notes ?? []).filter(
    (n) =>
      !historyRows.some((r) => r.id === n.taskID) &&
      (!trimmed ||
        n.title.toLowerCase().includes(trimmed) ||
        n.content.toLowerCase().includes(trimmed)),
  )

  return (
    <div className="flex h-full flex-col overflow-hidden bg-dq-canvas">
      <div className="mx-auto flex h-full w-full max-w-[1080px] flex-col gap-[10px] px-3 py-3 sm:px-[22px] sm:py-[16px]">
        {/* Exact macOS Header: GoalContextPicker + Section Title + < Date > + Actions */}
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="flex flex-wrap items-center gap-x-3 gap-y-1 min-w-0">
            <div className="flex items-center gap-[10px] min-w-0">
              <GoalContextPicker />
              <h1 className="truncate text-[16px] font-semibold tracking-[-0.5px] text-dq-ink">
                {sectionTitle}
              </h1>
            </div>

            {!isCategory ? (
              <div className="inline-flex items-center gap-1">
                <DQIconButton
                  onClick={() => shiftViewingDay(-1)}
                  title={t('查看前一天', 'Previous day')}
                >
                  <ChevronLeft className="h-[13px] w-[13px] stroke-[2.2]" />
                </DQIconButton>
                {isViewingToday ? (
                  <span className="dq-tabular text-[12px] text-dq-secondary whitespace-nowrap">
                    {dateLabelText}
                  </span>
                ) : (
                  <span
                    className="dq-tabular inline-flex items-center gap-[5px] rounded-full px-2 py-[3px] text-[12px] whitespace-nowrap"
                    style={{
                      color: viewingStatus === 'neutral' ? 'var(--dq-secondary)' : dayStatusColor(viewingStatus),
                      backgroundColor: `color-mix(in srgb, ${
                        viewingStatus === 'neutral' ? 'var(--dq-secondary)' : dayStatusColor(viewingStatus)
                      } 11%, transparent)`,
                    }}
                  >
                    <span>{dateLabelText}</span>
                    <span>·</span>
                    <span className="font-medium">
                      {dayStatusLabel(viewingStatus, false, language)}
                    </span>
                  </span>
                )}
                <DQIconButton
                  disabled={isViewingToday}
                  onClick={() => shiftViewingDay(1)}
                  title={t('查看后一天', 'Next day')}
                >
                  <ChevronRight className="h-[13px] w-[13px] stroke-[2.2]" />
                </DQIconButton>
              </div>
            ) : (
              <span className="dq-tabular text-[12px] text-dq-secondary whitespace-nowrap">
                {dateLabelText}
              </span>
            )}
          </div>

          <div className="flex flex-wrap items-center gap-2 shrink-0">
            <QuickNoteEntryButton />
            {isViewingToday ? (
              <>
                {workspace.todayLeave && (
                  <DQButton
                    icon={<RotateCcw className="h-3.5 w-3.5" />}
                    title={workspace.todayLeave.reason}
                    onClick={() => {
                      const prevLeave = workspace.todayLeave!
                      const day = workspace.currentDayKey
                      void run(
                        () => quotaApi.cancelLeaveDay(day),
                        t('已撤销今日请假', "Cancelled today's leave"),
                        {
                          toastAction: {
                            label: t('撤销', 'Undo'),
                            onClick: () =>
                              void run(
                                () => quotaApi.addLeave(day, 1, prevLeave.reason, prevLeave.carryForward),
                                t('已恢复今日请假', 'Leave restored'),
                              ),
                          },
                        },
                      )
                    }}
                  >
                    {t('撤销今日请假', "Cancel today's leave")}
                  </DQButton>
                )}
                <DQButton
                  icon={<Coffee className="h-3.5 w-3.5" />}
                  onClick={() => setSheet({ kind: 'leave' })}
                >
                  {t('请假/休息', 'Leave / Rest')}
                </DQButton>
                <DQButton
                  prominent
                  icon={<Plus className="h-3.5 w-3.5" />}
                  onClick={() =>
                    setSheet({ kind: 'newTask', defaultCategoryId: isCategory ? route.id : null })
                  }
                >
                  {t('新建待办', 'New task')}
                </DQButton>
              </>
            ) : backfillDraft ? (
              <>
                <DQButton
                  onClick={() => {
                    if (confirmLeaveBackfill()) setBackfillDraft(null)
                  }}
                >
                  {t('取消', 'Cancel')}
                </DQButton>
                <DQButton
                  prominent
                  disabled={savingBackfill || !isBackfillDraftValid(backfillDraft) || !backfillDraft.dirty}
                  icon={<Check className="h-3.5 w-3.5" />}
                  onClick={() => void saveBackfill()}
                >
                  {savingBackfill ? t('保存中…', 'Saving…') : t('保存补记', 'Save backfill')}
                </DQButton>
              </>
            ) : (
              <>
                {viewingLeave ? (
                  <DQButton
                    icon={<RotateCcw className="h-3.5 w-3.5" />}
                    title={viewingLeave.reason}
                    onClick={() => {
                      const prevLv = viewingLeave
                      const d = viewingDayKey
                      void run(() => quotaApi.cancelLeaveDay(d), t('已撤销当天请假', 'Leave cancelled'), {
                        toastAction: {
                          label: t('撤销', 'Undo'),
                          onClick: () =>
                            void run(
                              () => quotaApi.addLeave(d, 1, prevLv.reason, prevLv.carryForward),
                              t('已恢复当天请假', 'Leave restored'),
                            ),
                        },
                      })
                    }}
                  >
                    {t('撤销当天请假', 'Cancel leave')}
                  </DQButton>
                ) : viewingRest ? (
                  <DQButton
                    icon={<RotateCcw className="h-3.5 w-3.5" />}
                    onClick={() => {
                      const d = viewingDayKey
                      void run(() => quotaApi.cancelRestDay(d), t('已撤销当天休息', 'Rest cancelled'), {
                        toastAction: {
                          label: t('撤销', 'Undo'),
                          onClick: () => void run(() => quotaApi.addRest(d, 1), t('已恢复当天休息', 'Rest restored')),
                        },
                      })
                    }}
                  >
                    {t('撤销当天休息', 'Cancel rest')}
                  </DQButton>
                ) : (
                  <DQButton
                    icon={<Coffee className="h-3.5 w-3.5" />}
                    onClick={() => setSheet({ kind: 'leave', startDay: viewingDayKey })}
                  >
                    {t('请假/休息', 'Leave / Rest')}
                  </DQButton>
                )}
                <DQButton
                  icon={<CalendarClock className="h-3.5 w-3.5" />}
                  disabled={!historyDayResp || historyDayResp.day.dayKey !== viewingDayKey || !historyDayResp.canEdit}
                  onClick={startBackfill}
                >
                  {t('补记', 'Backfill')}
                </DQButton>
                <DQButton
                  prominent
                  icon={<CornerDownRight className="h-3.5 w-3.5" />}
                  onClick={() => navigateDay(workspace.currentDayKey)}
                >
                  {t('回到今天', 'Back to today')}
                </DQButton>
              </>
            )}
          </div>
        </div>

        {!isCategory && (
          <>
            <GoalPhasesBar />
            <div className="flex flex-wrap items-center gap-[10px]">
              <StudyDaysSummary />
              <BaselineSummary
                dayRecord={isViewingToday ? null : historyDayResp?.day ?? null}
                backfillDraft={isViewingToday ? null : backfillDraft}
              />
            </div>

            {isViewingToday && workspace.todayLeave && (
              <div
                className="flex flex-wrap items-center justify-between gap-2 rounded-[12px] border px-3.5 py-2"
                style={{
                  backgroundColor: 'color-mix(in srgb, var(--dq-warning) 10%, transparent)',
                  borderColor: 'color-mix(in srgb, var(--dq-warning) 28%, transparent)',
                }}
              >
                <span className="inline-flex items-center gap-2 text-[12px] font-medium text-dq-warning">
                  <Coffee className="h-3.5 w-3.5 shrink-0" />
                  {t(`今日请假 · ${workspace.todayLeave.reason}`, `On leave today · ${workspace.todayLeave.reason}`)}
                </span>
              </div>
            )}

            {isViewingToday && workspace.shouldOfferRestToday && (
              <div
                className="flex flex-wrap items-center justify-between gap-3 rounded-[12px] border px-3.5 py-2.5"
                style={{
                  backgroundColor: 'color-mix(in srgb, var(--dq-rest) 10%, transparent)',
                  borderColor: 'color-mix(in srgb, var(--dq-rest) 28%, transparent)',
                }}
              >
                <div className="flex items-center gap-2.5 text-[13px] font-semibold text-dq-ink">
                  <Moon className="h-4 w-4 shrink-0 text-dq-rest" />
                  <span>
                    {t(
                      `已连续达标 ${workspace.restStreakDays} 天，今天要休息一天吗？`,
                      `You've met your goal ${workspace.restStreakDays} days in a row. Take a rest day today?`,
                    )}
                  </span>
                </div>
                <div className="flex items-center gap-2">
                  <DQButton onClick={() => void run(() => quotaApi.dismissRestPrompt())}>
                    {t('继续学习', 'Keep studying')}
                  </DQButton>
                  <DQButton
                    prominent
                    onClick={() =>
                      void run(() => quotaApi.takeRestToday(), t('今日已设为休息日', 'Rest day set'))
                    }
                  >
                    {t('休息一天', 'Take a rest')}
                  </DQButton>
                </div>
              </div>
            )}

            {isViewingToday && !workspace.shouldOfferRestToday && workspace.isRestToday && (
              <div
                className="flex flex-wrap items-center justify-between gap-2 rounded-[12px] border px-3.5 py-2"
                style={{
                  backgroundColor: 'color-mix(in srgb, var(--dq-rest) 10%, transparent)',
                  borderColor: 'color-mix(in srgb, var(--dq-rest) 25%, transparent)',
                }}
              >
                <span className="inline-flex items-center gap-2 text-[12px] font-medium text-dq-rest">
                  <Moon className="h-3.5 w-3.5 shrink-0" />
                  {t('今日休息', 'Rest day today')}
                </span>
                <DQButton
                  onClick={() => {
                    const day = workspace.currentDayKey
                    void run(
                      () => quotaApi.cancelRestDay(day),
                      t('已撤销今日休息', "Cancelled today's rest"),
                      {
                        toastAction: {
                          label: t('撤销', 'Undo'),
                          onClick: () => void run(() => quotaApi.takeRestToday(), t('已恢复今日休息', 'Rest restored')),
                        },
                      },
                    )
                  }}
                >
                  {t('撤销今日休息', "Cancel today's rest")}
                </DQButton>
              </div>
            )}
          </>
        )}

        {/* Exact macOS listToolbar: Search first -> Segmented (全部/未完成) -> Spacer -> Archive */}
        <div className="flex flex-wrap items-center gap-2 text-[12px]">
          <div
            className={[
              'flex h-[28px] min-w-[130px] flex-1 sm:flex-none sm:w-[186px] items-center gap-[5px] rounded-[8px] border bg-dq-surface px-[9px] transition-colors duration-120',
              searchFocused
                ? 'border-[color-mix(in_srgb,var(--dq-accent)_60%,transparent)]'
                : 'border-dq-line',
            ].join(' ')}
          >
            <Search className="h-[11.5px] w-[11.5px] shrink-0 text-dq-secondary" />
            <input
              ref={searchRef}
              value={query}
              onFocus={() => setSearchFocused(true)}
              onBlur={() => setSearchFocused(false)}
              onKeyDown={(e) => {
                if (e.key === 'Escape') {
                  setQuery('')
                  searchRef.current?.blur()
                }
              }}
              onChange={(e) => setQuery(e.target.value)}
              placeholder={t('搜索 (⌘F)', 'Search (⌘F)')}
              className="w-full bg-transparent text-[12px] text-dq-ink outline-none placeholder:text-dq-secondary/75"
            />
            {query && (
              <button
                type="button"
                onClick={() => setQuery('')}
                className="text-dq-secondary hover:text-dq-ink cursor-pointer"
              >
                <X className="h-3 w-3" />
              </button>
            )}
          </div>

          <DQSegmented
            value={filter}
            onChange={setFilter}
            options={[
              { value: 'all', title: t(`全部 ${totalListCount}`, `All ${totalListCount}`) },
              { value: 'incomplete', title: t(`未完成 ${incompleteListCount}`, `Open ${incompleteListCount}`) },
            ]}
          />

          <div className="hidden flex-1 sm:block" />

          <DQIconButton
            onClick={() => setSheet({ kind: 'taskArchive' })}
            title={t('暂停和已学完的任务', 'Paused and finished tasks')}
          >
            <Archive className="h-3.5 w-3.5" />
            <span>{t('任务归档', 'Archive')}</span>
          </DQIconButton>
        </div>

        {/* Scrollable Task List or Historical Day View */}
        <div className="min-h-0 flex-1 overflow-y-auto px-[1px] py-[2px]">
          {isViewingToday ? (
            baseTasks.length === 0 ? (
              <div className="space-y-2">
                {showPinnedQuizCard && <DailyQuizTaskCard task={dailyQuizTask} onDismissInvite={dismissQuizInvite} />}
                <EmptyState
                  icon={<SquarePen className="h-[22px] w-[22px] stroke-[1.6]" />}
                  title={t('暂无任务', 'No tasks')}
                  subtitle={t(
                    '设定一个每日基本量，坚持完成就能点亮日历。',
                    'Set a daily baseline. Each day you meet it lights up the calendar.',
                  )}
                  button={t('新建待办', 'New task')}
                  onAction={() =>
                    setSheet({ kind: 'newTask', defaultCategoryId: isCategory ? route.id : null })
                  }
                />
              </div>
            ) : shown.length === 0 ? (
              <div className="space-y-1.5">
                {showPinnedQuizCard && <DailyQuizTaskCard task={dailyQuizTask} onDismissInvite={dismissQuizInvite} />}
                <div className="flex flex-col items-center gap-2 py-8 text-[13px] text-dq-secondary">
                  {trimmed ? (
                    <>
                      <Search className="h-5 w-5" />
                      <span>{t(`没有匹配「${trimmed}」的待办`, `No tasks match "${trimmed}"`)}</span>
                      <DQIconButton active onClick={() => setQuery('')}>
                        {t('清除搜索', 'Clear search')}
                      </DQIconButton>
                    </>
                  ) : (
                    <>
                      <BadgeCheck className="h-[26px] w-[26px] text-dq-success" />
                      <span>{t('当前清单已全部完成。', 'Everything in this list is complete.')}</span>
                      <DQIconButton active onClick={() => setFilter('all')}>
                        {t('显示全部', 'Show all')}
                      </DQIconButton>
                    </>
                  )}
                </div>
                <AddTaskRow
                  onClick={() =>
                    setSheet({ kind: 'newTask', defaultCategoryId: isCategory ? route.id : null })
                  }
                />
              </div>
            ) : (
              <div className="space-y-[6px] pb-2">
                {showPinnedQuizCard && (
                  <DailyQuizTaskCard
                    task={dailyQuizTask}
                    alignWithReorderHandle={primaryIds.length > 1}
                    onDismissInvite={dismissQuizInvite}
                  />
                )}
                <DndContext sensors={sensors} collisionDetection={closestCenter} onDragEnd={handleDragEnd(primaryIds)}>
                  <SortableContext items={primaryIds} strategy={verticalListSortingStrategy}>
                    {primaryTasks.map((task) => (
                      <TaskRow
                        key={task.id}
                        task={task}
                        sortable={primaryIds.length > 1}
                        visibleIds={primaryIds}
                        onMoveOrder={(id, dir) => handleMoveOrder(primaryIds, id, dir)}
                      />
                    ))}
                  </SortableContext>
                </DndContext>

                {offPhaseTasks.length > 0 && (
                  <>
                    <div className="flex items-center gap-2 px-1 pt-2 pb-0.5">
                      <span className="text-[11px] font-medium text-dq-secondary whitespace-nowrap">
                        {t('其他阶段 · 免结转', 'Other phases · No carryover')}
                      </span>
                      <div className="h-px flex-1 bg-dq-line" />
                    </div>
                    <DndContext sensors={sensors} collisionDetection={closestCenter} onDragEnd={handleDragEnd(offPhaseIds)}>
                      <SortableContext items={offPhaseIds} strategy={verticalListSortingStrategy}>
                        {offPhaseTasks.map((task) => (
                          <TaskRow
                            key={task.id}
                            task={task}
                            isOffPhase
                            sortable={offPhaseIds.length > 1}
                            visibleIds={offPhaseIds}
                            onMoveOrder={(id, dir) => handleMoveOrder(offPhaseIds, id, dir)}
                          />
                        ))}
                      </SortableContext>
                    </DndContext>
                  </>
                )}

                <AddTaskRow
                  onClick={() =>
                    setSheet({ kind: 'newTask', defaultCategoryId: isCategory ? route.id : null })
                  }
                />
              </div>
            )
          ) : (
            <div className="space-y-2 pb-2">
              {viewingLeave ? (
                <div
                  className="flex items-center gap-2 rounded-[10px] px-3 py-2 text-[12px] text-dq-warning"
                  style={{ backgroundColor: 'color-mix(in srgb, var(--dq-warning) 9%, transparent)' }}
                >
                  <Coffee className="h-3.5 w-3.5 shrink-0" />
                  <span>{t(`请假原因：${viewingLeave.reason}`, `Leave reason: ${viewingLeave.reason}`)}</span>
                </div>
              ) : viewingRest ? (
                <div
                  className="flex items-center gap-2 rounded-[10px] px-3 py-2 text-[12px] text-dq-rest"
                  style={{ backgroundColor: 'color-mix(in srgb, var(--dq-rest) 10%, transparent)' }}
                >
                  <Moon className="h-3.5 w-3.5 shrink-0" />
                  <span>{t('当天休息', 'Rest day')}</span>
                </div>
              ) : null}

              {backfillDraft ? (() => {
                const editableRows = backfillDraft.record.tasks.filter((r) => {
                  const tt = dayTaskTotalTarget(r)
                  const rowDone = draftCurrentCompleted(backfillDraft, r) >= tt && (r.baseline > 0 || tt > 0)
                  return (filter === 'all' || !rowDone) && (!trimmed || r.title.toLowerCase().includes(trimmed))
                })
                return (
                  <div className="space-y-2">
                    {backfillDraft.record.inferred && !backfillDraft.record.skipFreshQuota && (
                      <label className="flex items-center gap-2 rounded-[9px] bg-dq-soft/60 px-3 py-1.5 text-[12px] text-dq-ink cursor-pointer">
                        <input
                          type="checkbox"
                          checked={backfillDraft.creditLegacyCarry}
                          onChange={(e) =>
                            setBackfillDraft({
                              ...backfillDraft,
                              creditLegacyCarry: e.target.checked,
                              dirty: true,
                            })
                          }
                          className="accent-dq-accent"
                        />
                        <span>{t('抵扣已有结转', 'Offset carryover')}</span>
                      </label>
                    )}
                    {editableRows.length === 0 ? (
                      trimmed ? (
                        <div className="flex flex-col items-center gap-2 py-8 text-[13px] text-dq-secondary">
                          <Search className="h-5 w-5" />
                          <span>{t(`没有匹配「${trimmed}」的补记项`, `No backfill tasks match "${trimmed}"`)}</span>
                          <DQIconButton active onClick={() => setQuery('')}>
                            {t('清除搜索', 'Clear search')}
                          </DQIconButton>
                        </div>
                      ) : filter === 'incomplete' && backfillDraft.record.tasks.length > 0 ? (
                        <div className="flex flex-col items-center gap-2 py-8 text-[13px] text-dq-secondary">
                          <BadgeCheck className="h-[26px] w-[26px] text-dq-success" />
                          <span>{t('补记清单已全部达标。', 'All backfill items are complete.')}</span>
                          <DQIconButton active onClick={() => setFilter('all')}>
                            {t('显示全部', 'Show all')}
                          </DQIconButton>
                        </div>
                      ) : (
                        <EmptyState
                          icon={<CalendarClock className="h-[22px] w-[22px] stroke-[1.6]" />}
                          title={t('当天没有可补记的任务', 'No tasks to backfill on this day')}
                          subtitle=""
                          button={t('退出补记', 'Exit backfill')}
                          onAction={() => setBackfillDraft(null)}
                        />
                      )
                    ) : (
                      <div className="space-y-[6px]">
                        {editableRows.map((row) => (
                          <InlineBackfillTaskRow
                            key={row.id}
                            row={row}
                            draft={backfillDraft}
                            onChange={setBackfillDraft}
                          />
                        ))}
                      </div>
                    )}
                  </div>
                )
              })() : !historyDayResp ? (
                <div className="py-10 text-center text-[12px] text-dq-secondary">
                  {t('正在加载历史记录…', 'Loading day record…')}
                </div>
              ) : historyRows.length === 0 && historyDayResp.day.notes.length === 0 ? (
                <EmptyState
                  icon={<CalendarClock className="h-[22px] w-[22px] stroke-[1.6]" />}
                  title={t('这一天没有学习记录', 'No records on this day')}
                  subtitle={t(
                    '如有遗漏，可以直接补记当天的完成情况。',
                    'If you studied on this day, you can backfill your progress.',
                  )}
                  button={historyDayResp.canEdit ? t('补记这一天', 'Backfill this day') : undefined}
                  onAction={historyDayResp.canEdit ? startBackfill : undefined}
                />
              ) : shownHistoryRows.length === 0 && orphanHistoryNotes.length === 0 ? (
                <div className="flex flex-col items-center gap-2 py-8 text-[13px] text-dq-secondary">
                  {trimmed ? (
                    <>
                      <Search className="h-5 w-5" />
                      <span>{t(`没有匹配「${trimmed}」的待办`, `No tasks match "${trimmed}"`)}</span>
                      <DQIconButton active onClick={() => setQuery('')}>
                        {t('清除搜索', 'Clear search')}
                      </DQIconButton>
                    </>
                  ) : (
                    <>
                      <BadgeCheck className="h-[26px] w-[26px] text-dq-success" />
                      <span>{t('当前清单已全部完成。', 'Everything in this list is complete.')}</span>
                      <DQIconButton active onClick={() => setFilter('all')}>
                        {t('显示全部', 'Show all')}
                      </DQIconButton>
                    </>
                  )}
                </div>
              ) : (
                <div className="space-y-[6px]">
                  {historyRecord &&
                    shownHistoryRows.map((row) => (
                      <HistoryTaskRow
                        key={row.id}
                        row={row}
                        record={historyRecord}
                        dayKey={viewingDayKey}
                        notes={historyDayResp.day.notes.filter((n) => n.taskID === row.id)}
                        canEdit={historyDayResp.canEdit}
                        onBackfill={startBackfill}
                        onDeleted={() => setHistoryRefreshTick((k) => k + 1)}
                      />
                    ))}
                  {orphanHistoryNotes.map((note) => (
                    <div
                      key={note.id}
                      className="space-y-1 rounded-[12px] border border-dq-line bg-dq-surface px-[14px] py-2.5 shadow-[var(--dq-card-shadow)]"
                    >
                      <div className="text-[14px] font-semibold text-dq-ink">{note.title}</div>
                      <div className="text-[12px] text-dq-secondary">
                        <MarkdownRenderer markdown={note.content} compact />
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </div>
          )}
        </div>

        {/* Bottom interactive CalendarStrip matching macOS */}
        {!isCategory && (
          <CalendarStrip
            selectedDayKey={viewingDayKey}
            onSelectDay={(key) => navigateDay(key)}
          />
        )}
      </div>
      <DailyQuizConfigModal />
      <DailyQuizSessionModal />
      <DailyQuizAnalyticsModal />
    </div>
  )
}

function AddTaskRow({ onClick }: { onClick: () => void }) {
  const t = useT()
  return (
    <button
      type="button"
      onClick={onClick}
      className="flex h-[40px] w-full items-center justify-start gap-1.5 rounded-[12px] border border-dashed border-dq-line bg-transparent px-[14px] text-[13px] font-normal text-dq-secondary transition-all duration-120 hover:border-[color-mix(in_srgb,var(--dq-accent)_40%,transparent)] hover:bg-[color-mix(in_srgb,var(--dq-soft)_60%,transparent)] hover:font-medium hover:text-dq-accent cursor-pointer"
    >
      <Plus className="h-3.5 w-3.5" />
      {t('添加待办', 'Add a task')}
    </button>
  )
}
