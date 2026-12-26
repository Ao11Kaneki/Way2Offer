import { useEffect, useState } from 'react'
import {
  ArrowDownRight,
  ArrowUpRight,
  CalendarClock,
  Check,
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  Circle,
  Coffee,
  Moon,
  StickyNote,
  Trash2,
} from 'lucide-react'
import { DQButton, DQCard, DQDialog, DQIconButton, DQPager, DQSegmented } from '@/components/dq'
import { CalendarCell, dayStatusColor, dayStatusLabel } from '@/features/calendar/CalendarCell'
import { MonthCalendarCard } from '@/features/calendar/MonthCalendarCard'
import { quotaApi } from '@/lib/quotaApi'
import { LinkifiedText } from '@/lib/linkify'
import {
  addDaysLocal,
  dayRecordHasProgress,
  dayTaskTotalGoal,
  dayTaskTotalTarget,
  formatLocalDayKey,
  formatUnitLabel,
  parseLocalDayKey,
  type DayStatus,
  type HistoryDayResponse,
  type HistoryPeriod,
  type HistorySummaryResponse,
} from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'
import { BackfillEditor } from './BackfillEditor'

export function LearningRecordsModal() {
  const sheet = useQuotaStore((s) => s.sheet)
  const setSheet = useQuotaStore((s) => s.setSheet)
  const workspace = useQuotaStore((s) => s.workspace)
  const applyWorkspace = useQuotaStore((s) => s.applyWorkspace)
  const run = useQuotaStore((s) => s.run)
  const language = useAppStore((s) => s.language)
  const showToast = useAppStore((s) => s.showToast)
  const t = useT()

  const isOpen = sheet?.kind === 'learningRecords'
  const goalId = sheet?.kind === 'learningRecords' ? sheet.goalId ?? workspace?.selectedGoalID ?? null : null
  const goal = workspace?.goals.find((g) => g.id === goalId) ?? null

  const [section, setSection] = useState<'calendar' | 'statistics'>('calendar')
  const [period, setPeriod] = useState<HistoryPeriod>('week')
  const [statsDetail, setStatsDetail] = useState<'days' | 'amounts'>('days')
  const [anchorDay, setAnchorDay] = useState(() => workspace?.currentDayKey ?? formatLocalDayKey(new Date()))
  const [selectedDay, setSelectedDay] = useState<string | null>(null)
  const [backfilling, setBackfilling] = useState(false)
  const [deletingMode, setDeletingMode] = useState(false)
  const [confirmDeleteRow, setConfirmDeleteRow] = useState<{ taskID: string; title: string } | null>(null)

  const [summaryData, setSummaryData] = useState<HistorySummaryResponse | null>(null)
  const [dayData, setDayData] = useState<HistoryDayResponse | null>(null)
  const [refreshTick, setRefreshTick] = useState(0)

  useEffect(() => {
    if (!isOpen || sheet?.kind !== 'learningRecords') return
    setAnchorDay(sheet.anchorDay ?? workspace?.currentDayKey ?? formatLocalDayKey(new Date()))
    setSelectedDay(sheet.selectedDay ?? null)
    setBackfilling(false)
    setDeletingMode(false)
    setConfirmDeleteRow(null)
    if (!sheet.selectedDay) setSection('calendar')
  }, [isOpen, sheet])

  useEffect(() => {
    if (!isOpen || !goalId) return
    let cancelled = false
    quotaApi
      .getHistorySummary(period, anchorDay, goalId)
      .then((res) => {
        if (!cancelled) setSummaryData(res)
      })
      .catch(() => {})
    return () => {
      cancelled = true
    }
  }, [isOpen, goalId, period, anchorDay, refreshTick, workspace])

  useEffect(() => {
    setDayData(null)
    setConfirmDeleteRow(null)
  }, [goalId, selectedDay])

  useEffect(() => {
    if (!isOpen || !goalId || !selectedDay) {
      setDayData(null)
      return
    }
    let cancelled = false
    const requestedDay = selectedDay
    quotaApi
      .getHistoryDay(requestedDay, goalId)
      .then((res) => {
        if (!cancelled && res.day.dayKey === requestedDay) setDayData(res)
      })
      .catch(() => {
        if (!cancelled) setDayData(null)
      })
    return () => {
      cancelled = true
    }
  }, [isOpen, goalId, selectedDay, refreshTick, workspace?.currentDayKey])

  if (!isOpen || !workspace) return null

  const currentDayKey = summaryData?.currentDayKey ?? workspace.currentDayKey
  const canEdit = summaryData?.canEdit ?? (!goal?.isComplete && goalId === workspace.selectedGoalID)

  const shiftAnchor = (delta: number) => {
    const d = parseLocalDayKey(anchorDay)
    if (period === 'week') {
      d.setDate(d.getDate() + delta * 7)
    } else if (period === 'month') {
      const origDay = d.getDate()
      d.setDate(1)
      d.setMonth(d.getMonth() + delta)
      const lastDay = new Date(d.getFullYear(), d.getMonth() + 1, 0).getDate()
      d.setDate(Math.min(origDay, lastDay))
    } else {
      const origDay = d.getDate()
      const origMonth = d.getMonth()
      d.setDate(1)
      d.setFullYear(d.getFullYear() + delta)
      d.setMonth(origMonth)
      const lastDay = new Date(d.getFullYear(), origMonth + 1, 0).getDate()
      d.setDate(Math.min(origDay, lastDay))
    }
    setAnchorDay(formatLocalDayKey(d))
  }

  const periodTitle = (() => {
    const s = summaryData?.summary
    const locale = language === 'en' ? 'en-US' : 'zh-CN'
    if (period === 'year') return `${parseLocalDayKey(anchorDay).getFullYear()}${language === 'zh' ? '年' : ''}`
    if (period === 'month') {
      return parseLocalDayKey(anchorDay).toLocaleDateString(locale, { year: 'numeric', month: 'long' })
    }
    if (!s) return anchorDay
    const sd = parseLocalDayKey(s.startDay)
    const ed = parseLocalDayKey(s.endDay)
    return `${sd.toLocaleDateString(locale, { month: 'short', day: 'numeric' })} – ${ed.toLocaleDateString(locale, { month: 'short', day: 'numeric' })}`
  })()

  const currentPeriodLabel =
    period === 'week' ? t('本周', 'This week') : period === 'month' ? t('本月', 'This month') : t('今年', 'This year')
  const isCurrentPeriod = summaryData
    ? currentDayKey >= summaryData.summary.startDay && currentDayKey <= summaryData.summary.endDay
    : true

  const headerTitle = backfilling
    ? t('补记', 'Backfill')
    : selectedDay
      ? t('每日明细', 'Day details')
      : t('学习记录', 'Learning records')

  return (
    <>
      <DQDialog
        open={isOpen}
        title={headerTitle}
        onClose={() => setSheet(null)}
        width={backfilling ? 740 : 520}
        maxHeight="86vh"
        canvasBody
        hideTitleBar
      >
        <div className="space-y-4 pt-1">
          {/* Header matching LearningRecordsSheet.swift */}
          <div className="flex items-center gap-2.5">
            {(selectedDay || backfilling) && (
              <DQIconButton
                onClick={() => {
                  if (backfilling) {
                    setBackfilling(false)
                  } else {
                    setSelectedDay(null)
                    setDeletingMode(false)
                  }
                }}
                aria-label={t('返回学习记录', 'Back')}
              >
                <ChevronLeft className="h-4 w-4" />
              </DQIconButton>
            )}
            <div className="min-w-0 flex-1">
              <h2 className="text-[20px] font-semibold tracking-[-0.4px] text-dq-ink leading-tight">
                {headerTitle}
              </h2>
              {goal && <div className="truncate text-[12px] text-dq-secondary">{goal.title}</div>}
            </div>
            {!selectedDay && !backfilling && canEdit && (
              <DQButton
                icon={<CalendarClock className="h-3.5 w-3.5" />}
                onClick={() => {
                  const yest = addDaysLocal(currentDayKey, -1)
                  setSelectedDay(yest)
                  setBackfilling(true)
                }}
              >
                {t('补记', 'Backfill')}
              </DQButton>
            )}
            <DQButton onClick={() => setSheet(null)}>{t('关闭', 'Close')}</DQButton>
          </div>

          {/* Body: Backfill / Day Details / Calendar & Stats */}
          {selectedDay && (!dayData || dayData.day.dayKey !== selectedDay) ? (
            <div className="py-12 text-center text-[12.5px] text-dq-secondary">
              {t('正在加载当天记录…', 'Loading day details…')}
            </div>
          ) : backfilling && selectedDay && dayData ? (
            <BackfillEditor
              dayKey={selectedDay}
              currentDayKey={currentDayKey}
              onChangeDay={(nextDay) => setSelectedDay(nextDay)}
              template={dayData.backfillTemplate}
              existingNotes={dayData.day.notes}
              onCancel={() => setBackfilling(false)}
              onSaved={() => {
                setBackfilling(false)
                setRefreshTick((n) => n + 1)
              }}
            />
          ) : selectedDay && dayData ? (
            <div className="space-y-3">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div>
                  <div className="text-[15px] font-semibold text-dq-ink">
                    {parseLocalDayKey(selectedDay).toLocaleDateString(language === 'en' ? 'en-US' : 'zh-CN', {
                      year: 'numeric',
                      month: 'long',
                      day: 'numeric',
                      weekday: 'long',
                    })}
                  </div>
                  <div
                    className="text-[12px]"
                    style={{
                      color: dayData.day.isInProgress
                        ? 'var(--dq-secondary)'
                        : dayStatusColor(dayData.day.status),
                    }}
                  >
                    {dayStatusLabel(dayData.day.status, dayData.day.isToday, language)}
                  </div>
                </div>
                <div className="flex items-center gap-1.5">
                  {canEdit && !dayData.leave && !dayData.isRest && (
                    <DQButton onClick={() => setSheet({ kind: 'leave', startDay: selectedDay })}>
                      {t('请假/休息', 'Leave / Rest')}
                    </DQButton>
                  )}
                  {dayData.canEdit && (
                    <>
                      <DQButton onClick={() => setBackfilling(true)}>{t('补记', 'Backfill')}</DQButton>
                      {((dayData.day.record?.tasks.length ?? 0) > 0 || dayData.day.notes.length > 0) && (
                        <DQButton
                          icon={deletingMode ? <Check className="h-3.5 w-3.5" /> : <Trash2 className="h-3.5 w-3.5" />}
                          onClick={() => setDeletingMode((v) => !v)}
                        >
                          {deletingMode ? t('完成', 'Done') : t('删除', 'Delete')}
                        </DQButton>
                      )}
                    </>
                  )}
                </div>
              </div>

              {dayData.leave && (
                <div className="flex items-center justify-between gap-2 rounded-[10px] bg-dq-warning/10 px-3 py-2 text-[12px] text-dq-warning">
                  <span className="inline-flex items-center gap-1.5">
                    <Coffee className="h-3.5 w-3.5" />
                    {dayData.leave.reason}
                  </span>
                  {canEdit && (
                    <DQButton
                      onClick={async () => {
                        await run(() => quotaApi.cancelLeaveDay(selectedDay), t('已撤销当天请假', 'Leave cancelled'))
                        setRefreshTick((n) => n + 1)
                      }}
                    >
                      {t('撤销当天请假', "Cancel this day's leave")}
                    </DQButton>
                  )}
                </div>
              )}

              {dayData.isRest && !dayData.leave && (
                <div className="flex items-center justify-between gap-2 rounded-[10px] bg-dq-rest/10 px-3 py-2 text-[12px] text-dq-rest">
                  <span className="inline-flex items-center gap-1.5">
                    <Moon className="h-3.5 w-3.5" />
                    {t('休息日', 'Rest day')}
                  </span>
                  {canEdit && (
                    <DQButton
                      onClick={async () => {
                        await run(() => quotaApi.cancelRestDay(selectedDay), t('已撤销当天休息', 'Rest cancelled'))
                        setRefreshTick((n) => n + 1)
                      }}
                    >
                      {t('撤销当天休息', "Cancel this day's rest")}
                    </DQButton>
                  )}
                </div>
              )}

              <div className="space-y-2.5">
                {dayData.day.record?.tasks.map((row) => {
                  const rec = dayData.day.record!
                  const hasProg = dayRecordHasProgress(rec, row)
                  const totalTarget = dayTaskTotalTarget(row)
                  const totalGoal = dayTaskTotalGoal(row)
                  const done = hasProg && row.completed >= totalTarget && (row.baseline > 0 || totalTarget > 0)
                  const unit = formatUnitLabel(row.unit, row.countUnit, language)
                  const rowNotes = dayData.day.notes.filter((n) => n.taskID === row.id)
                  return (
                    <DQCard key={row.id} radius={10} className="space-y-1.5 p-3">
                      <div className="flex items-start gap-2">
                        {done ? (
                          <CheckCircle2 className="mt-0.5 h-4 w-4 shrink-0 text-dq-accent" />
                        ) : (
                          <Circle className="mt-0.5 h-4 w-4 shrink-0 text-dq-secondary" />
                        )}
                        <div className="min-w-0 flex-1">
                          <span className="text-[13px] font-medium text-dq-ink">{row.title}</span>
                          {row.completionRequired === false && (
                            <span className="ml-1.5 text-[11px] text-dq-secondary">{t('按需完成', 'Optional')}</span>
                          )}
                        </div>
                        <span className="dq-tabular shrink-0 text-[12px] font-medium text-dq-accent">
                          {hasProg ? row.completed : '—'}/{totalTarget} {unit}
                        </span>
                        {deletingMode && dayData.canEdit && (
                          <DQIconButton
                            onClick={() => setConfirmDeleteRow({ taskID: row.id, title: row.title })}
                            title={t('删除这条学习记录', 'Delete this record')}
                          >
                            <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
                          </DQIconButton>
                        )}
                      </div>
                      {(row.advanceSent ?? 0) > 0 && (
                        <div className="inline-flex items-center gap-1 text-[11px] font-medium text-dq-success">
                          <ArrowUpRight className="h-3 w-3" />
                          {t(`已延顺 ${row.advanceSent} ${unit} 至次日`, `Advanced ${row.advanceSent} ${unit}`)}
                        </div>
                      )}
                      {(row.advanceReceived ?? 0) > 0 && (
                        <div className="inline-flex items-center gap-1 text-[11px] font-medium text-dq-success">
                          <ArrowDownRight className="h-3 w-3" />
                          {t(`昨日预付 ${row.advanceReceived} ${unit}`, `Prepaid ${row.advanceReceived} ${unit}`)}
                        </div>
                      )}
                      {totalGoal != null && (
                        <div className="dq-tabular text-[11px] text-dq-secondary">
                          {t(`目标 ${totalGoal} ${unit}`, `Goal ${totalGoal} ${unit}`)}
                        </div>
                      )}
                      {row.optionProgress && row.optionProgress.length > 0 && (
                        <div className="dq-tabular text-[11px] font-medium text-dq-accent">
                          {row.optionProgress.map((o) => `${o.title} ${o.completed} ${unit}`).join(' · ')}
                        </div>
                      )}
                      {rowNotes.map((n) => (
                        <p key={n.id} className="text-[12px] leading-relaxed text-dq-secondary whitespace-pre-wrap">
                          <LinkifiedText text={n.content} />
                        </p>
                      ))}
                    </DQCard>
                  )
                })}

                {/* Orphan notes */}
                {dayData.day.notes
                  .filter((n) => !(dayData.day.record?.tasks ?? []).some((r) => r.id === n.taskID))
                  .map((n) => (
                    <DQCard key={n.id} radius={10} className="space-y-1.5 p-3">
                      <div className="flex items-start justify-between gap-2">
                        <span className="text-[13px] font-medium text-dq-ink">{n.title}</span>
                        {deletingMode && dayData.canEdit && (
                          <DQIconButton onClick={() => setConfirmDeleteRow({ taskID: n.taskID, title: n.title })}>
                            <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
                          </DQIconButton>
                        )}
                      </div>
                      <p className="text-[12px] leading-relaxed text-dq-secondary whitespace-pre-wrap">
                        <LinkifiedText text={n.content} />
                      </p>
                    </DQCard>
                  ))}

                {(dayData.day.record?.tasks.length ?? 0) === 0 && dayData.day.notes.length === 0 && (
                  <p className="py-8 text-center text-[12px] text-dq-secondary">{t('暂无记录', 'No records')}</p>
                )}
              </div>
            </div>
          ) : (
            <div className="space-y-3.5">
              <DQSegmented<'calendar' | 'statistics'>
                fill
                value={section}
                onChange={setSection}
                options={[
                  { value: 'calendar', title: t('日历', 'Calendar') },
                  { value: 'statistics', title: t('统计', 'Statistics') },
                ]}
              />

              {section === 'calendar' && summaryData && (
                <MonthCalendarCard
                  monthAnchorDay={anchorDay}
                  selectedDayKey={selectedDay ?? anchorDay}
                  currentDayKey={currentDayKey}
                  todayStatus={summaryData.todayStatus}
                  history={summaryData.history}
                  leaves={summaryData.leaves}
                  restDays={summaryData.restDays}
                  canEdit={canEdit}
                  onMonthChange={setAnchorDay}
                  onSelectDay={(k) => {
                    setAnchorDay(k)
                    setSelectedDay(k)
                  }}
                  onCancelRemainingLeave={async (id) => {
                    await run(() => quotaApi.cancelRemainingLeave(id), t('已撤销剩余请假', 'Leave cancelled'))
                    setRefreshTick((n) => n + 1)
                  }}
                />
              )}

              {section === 'statistics' && summaryData && (
                <div className="space-y-3">
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <DQSegmented<HistoryPeriod>
                      value={period}
                      onChange={setPeriod}
                      options={[
                        { value: 'week', title: t('周', 'Week') },
                        { value: 'month', title: t('月', 'Month') },
                        { value: 'year', title: t('年', 'Year') },
                      ]}
                    />
                    <DQPager
                      title={periodTitle}
                      currentTitle={currentPeriodLabel}
                      isCurrent={isCurrentPeriod}
                      canGoForward={!isCurrentPeriod}
                      onPrevious={() => shiftAnchor(-1)}
                      onNext={() => shiftAnchor(1)}
                      onCurrent={() => setAnchorDay(currentDayKey)}
                    />
                  </div>

                  {/* 5 Metric Cards matching LearningStatisticsView.swift */}
                  <div className="grid grid-cols-2 gap-2 sm:grid-cols-5">
                    {(
                      [
                        [summaryData.summary.met, t('达标', 'Met'), 'complete'],
                        [summaryData.summary.excellent, t('优秀', 'Excellent'), 'extra'],
                        [summaryData.summary.missed, t('未达标', 'Missed'), 'missed'],
                        [summaryData.summary.leave, t('请假', 'Leave'), 'leave'],
                        [summaryData.summary.rest, t('休息', 'Rest'), 'rest'],
                      ] as Array<[number, string, DayStatus]>
                    ).map(([val, label, st]) => (
                      <DQCard key={st} radius={10} className="flex flex-wrap items-baseline gap-1.5 px-2.5 py-2.5">
                        <span
                          className="dq-tabular text-[22px] font-semibold leading-none"
                          style={{ color: dayStatusColor(st) }}
                        >
                          {val}
                        </span>
                        <span className="text-[11px] text-dq-secondary truncate">{label}</span>
                      </DQCard>
                    ))}
                  </div>

                  <div className="flex items-center justify-between gap-2 text-[11px] text-dq-secondary">
                    <DQSegmented<'days' | 'amounts'>
                      value={statsDetail}
                      onChange={setStatsDetail}
                      options={[
                        { value: 'days', title: t('每日记录', 'Daily records') },
                        { value: 'amounts', title: t('学习量', 'Learning amount') },
                      ]}
                    />
                    <div className="dq-tabular flex items-center gap-2.5">
                      <span>
                        {t(
                          `任务达标 ${summaryData.summary.completedTasks}/${summaryData.summary.requiredTasks}`,
                          `Tasks met ${summaryData.summary.completedTasks}/${summaryData.summary.requiredTasks}`,
                        )}
                      </span>
                      <span className="inline-flex items-center gap-1">
                        <StickyNote className="h-3 w-3" />
                        {summaryData.summary.noteCount}
                      </span>
                    </div>
                  </div>

                  {statsDetail === 'amounts' ? (
                    summaryData.summary.learningAmounts.length === 0 ? (
                      <p className="py-10 text-center text-[13px] text-dq-secondary">
                        {t('暂无学习量', 'No completed work yet')}
                      </p>
                    ) : (
                      <div className="space-y-1.5">
                        {summaryData.summary.learningAmounts.map((amt) => {
                          const unit = formatUnitLabel(amt.unit, amt.countUnit, language)
                          return (
                            <DQCard
                              key={`${amt.taskID}-${amt.unit}-${amt.countUnit ?? ''}`}
                              radius={10}
                              className="flex items-center justify-between gap-3 p-3"
                            >
                              <div className="min-w-0 space-y-0.5">
                                <div className="truncate text-[13px] font-medium text-dq-ink">{amt.title}</div>
                                {amt.optionProgress.length > 0 && (
                                  <div className="dq-tabular truncate text-[11px] text-dq-secondary">
                                    {amt.optionProgress.map((o) => `${o.title} ${o.completed} ${unit}`).join(' · ')}
                                  </div>
                                )}
                              </div>
                              <span className="dq-tabular shrink-0 text-[13px] font-semibold text-dq-accent">
                                {amt.completed} {unit}
                              </span>
                            </DQCard>
                          )
                        })}
                      </div>
                    )
                  ) : summaryData.summary.days.length === 0 ? (
                    <p className="py-10 text-center text-[13px] text-dq-secondary">
                      {t('暂无学习记录', 'No learning records')}
                    </p>
                  ) : (
                    <div className="space-y-1.5">
                      {[...summaryData.summary.days].reverse().map((d) => {
                        const dt = parseLocalDayKey(d.dayKey)
                        const color = d.isInProgress ? 'var(--dq-secondary)' : dayStatusColor(d.status)
                        return (
                          <button
                            key={d.dayKey}
                            type="button"
                            onClick={() => setSelectedDay(d.dayKey)}
                            className="flex w-full items-center gap-2.5 rounded-[10px] border border-dq-line bg-dq-surface p-3 text-left shadow-[var(--dq-card-shadow)] transition-colors hover:bg-dq-hover/40 cursor-pointer"
                          >
                            <span className="h-[7px] w-[7px] shrink-0 rounded-full" style={{ backgroundColor: color }} />
                            <div className="min-w-0 flex-1 space-y-0.5">
                              <div className="text-[13px] font-medium text-dq-ink">
                                {dt.toLocaleDateString(language === 'en' ? 'en-US' : 'zh-CN', {
                                  month: 'short',
                                  day: 'numeric',
                                  weekday: 'short',
                                })}
                              </div>
                              <div className="text-[11px]" style={{ color }}>
                                {dayStatusLabel(d.status, d.isToday, language)}
                              </div>
                            </div>
                            {d.requiredTasks > 0 && (
                              <span className="dq-tabular text-[13px] font-medium text-dq-ink">
                                {d.completedTasks}/{d.requiredTasks}
                              </span>
                            )}
                            {d.notes.length > 0 && <StickyNote className="h-3 w-3 text-dq-secondary" />}
                            <ChevronRight className="h-3.5 w-3.5 text-dq-secondary" />
                          </button>
                        )
                      })}
                    </div>
                  )}
                </div>
              )}
            </div>
          )}
        </div>
      </DQDialog>

      <DQDialog
        open={confirmDeleteRow !== null}
        title={t(
          `删除「${confirmDeleteRow?.title ?? ''}」当天的学习记录？`,
          `Delete this day's record for "${confirmDeleteRow?.title ?? ''}"?`,
        )}
        onClose={() => setConfirmDeleteRow(null)}
        width={400}
        footer={
          <>
            <DQButton onClick={() => setConfirmDeleteRow(null)}>{t('取消', 'Cancel')}</DQButton>
            <DQButton
              prominent
              destructive
              onClick={async () => {
                if (!confirmDeleteRow || !selectedDay) return
                const target = confirmDeleteRow
                setConfirmDeleteRow(null)
                try {
                  const res = await quotaApi.deleteHistoryRecord(selectedDay, target.taskID)
                  applyWorkspace(res.workspace)
                  setRefreshTick((n) => n + 1)
                  showToast(t('已删除当天记录并更新统计与结转', 'Daily record deleted'))
                } catch (e) {
                  showToast(e instanceof Error ? e.message : t('删除失败', 'Delete failed'), 'failure')
                }
              }}
            >
              {t('删除', 'Delete')}
            </DQButton>
          </>
        }
      >
        <p className="text-[13px] text-dq-secondary">
          {t(
            `将删除 ${selectedDay ?? ''} 的这条记录及备注，并更新月历、统计和相关结转。待办本身不会被删除。`,
            `Removes this record and note for ${selectedDay ?? ''} and recomputes calendar, stats and carryover. The task itself is kept.`,
          )}
        </p>
      </DQDialog>
    </>
  )
}

export { CalendarCell }
