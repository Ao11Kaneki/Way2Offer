import { useEffect, useRef, useState } from 'react'
import { CheckCircle2, Code2, Eye, PauseCircle, Pencil, RotateCcw, Trash2 } from 'lucide-react'
import { ChoiceButton, DQButton, DQDialog, DQIconButton, DQInput, DQSegmented, FieldError, FieldLabel } from '@/components/dq'
import { MarkdownRenderer } from '@/features/library/MarkdownRenderer'
import { handleMarkdownTabKey, insertCodeFenceAtCursor } from '@/lib/markdownEditorUtils'
import { quotaApi } from '@/lib/quotaApi'
import {
  formatAppleDate,
  formatUnitLabel,
  unitKeyOf,
  type TaskLearningState,
  type TaskMergeHistorySource,
  type TaskOption,
  type TaskWorkConversionInput,
} from '@/lib/quotaTypes'

function mergedTaskOptions(a?: TaskOption[], b?: TaskOption[]): TaskOption[] | undefined {
  const out: TaskOption[] = []
  const seen = new Set<string>()
  for (const opt of [...(a ?? []), ...(b ?? [])]) {
    const title = opt.title.trim()
    if (!title) continue
    const key = title.toLowerCase()
    if (seen.has(key)) continue
    seen.add(key)
    out.push({ ...opt, title })
  }
  return out.length >= 2 && out.length <= 8 ? out : a
}
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'

export function TaskActionModals() {
  const sheet = useQuotaStore((s) => s.sheet)
  const setSheet = useQuotaStore((s) => s.setSheet)
  const workspace = useQuotaStore((s) => s.workspace)
  const run = useQuotaStore((s) => s.run)
  const language = useAppStore((s) => s.language)
  const t = useT()

  const taskForNote =
    sheet?.kind === 'taskNote' ? workspace?.tasks.find((x) => x.id === sheet.taskId) ?? null : null
  const taskForAdvance =
    sheet?.kind === 'advanceTask' ? workspace?.tasks.find((x) => x.id === sheet.taskId) ?? null : null
  const taskForStop =
    sheet?.kind === 'stopTask' ? workspace?.tasks.find((x) => x.id === sheet.taskId) ?? null : null
  const taskForWork =
    sheet?.kind === 'taskWork' ? workspace?.tasks.find((x) => x.id === sheet.taskId) ?? null : null
  const mergePrimary =
    sheet?.kind === 'mergeTasks' ? workspace?.tasks.find((x) => x.id === sheet.primaryId) ?? null : null

  const [noteContent, setNoteContent] = useState('')
  const [notePreview, setNotePreview] = useState(false)
  const noteTextareaRef = useRef<HTMLTextAreaElement>(null)
  const [advanceAmount, setAdvanceAmount] = useState('1')
  const [stopState, setStopState] = useState<TaskLearningState>('paused')
  const [allocInputs, setAllocInputs] = useState<Record<string, Record<string, string>>>({})
  const [workTab, setWorkTab] = useState<'overview' | 'allocate' | 'mergeUnits'>('overview')
  const [unitConvertInputs, setUnitConvertInputs] = useState<Record<string, string>>({})
  const [mergeSecondaryId, setMergeSecondaryId] = useState('')
  const [mergeTitle, setMergeTitle] = useState('')
  const [mergeTarget, setMergeTarget] = useState('3')
  const [mergeGoalTarget, setMergeGoalTarget] = useState('')
  const [mergeHistory, setMergeHistory] = useState<TaskMergeHistorySource>('combineBoth')
  const [merging, setMerging] = useState(false)
  const initKeyRef = useRef<string | null>(null)

  const sheetKey =
    sheet?.kind === 'taskNote'
      ? `taskNote:${sheet.taskId}`
      : sheet?.kind === 'advanceTask'
        ? `advanceTask:${sheet.taskId}`
        : sheet?.kind === 'stopTask'
          ? `stopTask:${sheet.taskId}`
          : sheet?.kind === 'taskWork'
            ? `taskWork:${sheet.taskId}:${sheet.focus ?? 'overview'}`
            : sheet?.kind === 'mergeTasks'
              ? `mergeTasks:${sheet.primaryId}:${sheet.secondaryId}`
              : null

  useEffect(() => {
    if (!sheetKey) {
      initKeyRef.current = null
      setMerging(false)
      return
    }
    if (initKeyRef.current === sheetKey) return
    if (sheet?.kind === 'taskNote' && !taskForNote) return
    if (sheet?.kind === 'advanceTask' && !taskForAdvance) return
    if (sheet?.kind === 'stopTask' && !taskForStop) return
    if (sheet?.kind === 'taskWork' && !taskForWork) return
    if (sheet?.kind === 'mergeTasks' && !mergePrimary) return
    initKeyRef.current = sheetKey

    if (taskForNote) setNoteContent(taskForNote.todayNote?.content ?? '')
    if (taskForAdvance) setAdvanceAmount(String(Math.max(1, taskForAdvance.advanceLimit)))
    if (taskForStop) setStopState('paused')
    if (sheet?.kind === 'taskWork' && taskForWork) {
      setWorkTab(sheet.focus ?? 'overview')
      const curKey = unitKeyOf(taskForWork.unit, taskForWork.countUnit)
      const conv: Record<string, string> = {}
      for (const u of taskForWork.accumulatedWork.totalsByUnit ?? []) {
        const uk = unitKeyOf(u.unit, u.countUnit)
        if (uk !== curKey) conv[uk] = String(u.total)
      }
      setUnitConvertInputs(conv)
    }
    if (sheet?.kind === 'mergeTasks' && mergePrimary) {
      setMergeSecondaryId(sheet.secondaryId)
      setMergeTitle(mergePrimary.title)
      setMergeTarget(String(mergePrimary.target))
      setMergeGoalTarget(mergePrimary.recommendedTarget ? String(mergePrimary.recommendedTarget) : '')
      setMergeHistory('combineBoth')
    }
  }, [sheetKey, sheet, taskForNote, taskForAdvance, taskForStop, taskForWork, mergePrimary])

  useEffect(() => {
    if (!taskForWork) return
    const init: Record<string, Record<string, string>> = {}
    for (const bd of taskForWork.accumulatedWork.optionBreakdowns ?? []) {
      init[bd.id] = {}
      for (const item of bd.items) {
        if (item.optionID) init[bd.id][item.optionID] = String(item.allocated)
      }
    }
    setAllocInputs(init)
  }, [taskForWork?.accumulatedWork])

  const taskHistoricalNotes = taskForNote
    ? (workspace?.allNotes ?? [])
        .filter((n) => n.taskID === taskForNote.id)
        .sort((a, b) => b.day - a.day)
    : []

  const otherMergeCandidates = mergePrimary
    ? (workspace?.tasks ?? []).filter((x) => x.id !== mergePrimary.id)
    : []

  return (
    <>
      {/* 1. Task Learning Note */}
      <DQDialog
        open={taskForNote !== null}
        title={t(`学习备注 · ${taskForNote?.title ?? ''}`, `Note · ${taskForNote?.title ?? ''}`)}
        onClose={() => {
          const orig = taskForNote?.todayNote?.content ?? ''
          if (noteContent !== orig && !window.confirm(t('备注尚未保存，确认关闭？', 'Discard unsaved note?'))) return
          setSheet(null)
        }}
        width={420}
        footer={
          <>
            <DQButton onClick={() => setSheet(null)}>{t('取消', 'Cancel')}</DQButton>
            <DQButton
              prominent
              onClick={async () => {
                if (!taskForNote) return
                const ok = await run(
                  () => quotaApi.saveTaskNote(taskForNote.id, noteContent, taskForNote.title),
                  t('已保存学习备注', 'Note saved'),
                )
                if (ok) setSheet(null)
              }}
            >
              {t('保存 (⌘↩)', 'Save (⌘↩)')}
            </DQButton>
          </>
        }
      >
        <div className="space-y-3">
          <div className="space-y-1.5">
            <div className="flex items-center justify-between gap-2">
              <FieldLabel title={t('今日学习记录', "Today's note")} />
              <div className="flex items-center gap-1.5">
                <DQButton
                  icon={<Code2 className="h-3.5 w-3.5" />}
                  className="!py-0.5 !px-2 !text-[11.5px]"
                  onClick={() => {
                    if (notePreview) {
                      setNotePreview(false)
                      requestAnimationFrame(() =>
                        insertCodeFenceAtCursor(noteTextareaRef.current, noteContent, setNoteContent),
                      )
                    } else {
                      insertCodeFenceAtCursor(noteTextareaRef.current, noteContent, setNoteContent)
                    }
                  }}
                >
                  {t('代码块', 'Code')}
                </DQButton>
                <DQButton
                  prominent={notePreview}
                  icon={notePreview ? <Pencil className="h-3.5 w-3.5" /> : <Eye className="h-3.5 w-3.5" />}
                  className="!py-0.5 !px-2 !text-[11.5px]"
                  onClick={() => setNotePreview((v) => !v)}
                >
                  {notePreview ? t('编辑', 'Edit') : t('预览', 'Preview')}
                </DQButton>
              </div>
            </div>
            {notePreview ? (
              <div className="min-h-[118px] max-h-[220px] overflow-y-auto rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2">
                {noteContent.trim() ? (
                  <MarkdownRenderer markdown={noteContent} compact />
                ) : (
                  <p className="text-[12.5px] text-dq-secondary/50">{t('暂无内容', 'Nothing to preview')}</p>
                )}
              </div>
            ) : (
              <textarea
                ref={noteTextareaRef}
                rows={5}
                maxLength={10000}
                value={noteContent}
                onChange={(e) => setNoteContent(e.target.value)}
                onKeyDown={async (e) => {
                  if (handleMarkdownTabKey(e, noteContent, setNoteContent)) return
                  if ((e.metaKey || e.ctrlKey) && e.key === 'Enter' && taskForNote) {
                    e.preventDefault()
                    const ok = await run(
                      () => quotaApi.saveTaskNote(taskForNote.id, noteContent, taskForNote.title),
                      t('已保存学习备注', 'Note saved'),
                    )
                    if (ok) {
                      setNotePreview(false)
                      setSheet(null)
                    }
                  }
                }}
                placeholder={t('支持 Markdown 与 ``` 代码块，记录今天学到哪里、卡点或复盘…', 'Supports Markdown & ``` code blocks…')}
                className="dq-input resize-y"
              />
            )}
          </div>
          {taskHistoricalNotes.length > 0 && (
            <div className="space-y-1.5 border-t border-dq-line pt-3">
              <FieldLabel title={t('历史备注', 'History')} />
              <div className="max-h-[180px] space-y-1.5 overflow-y-auto">
                {taskHistoricalNotes.map((n) => (
                  <div key={n.id} className="rounded-[8px] border border-dq-line bg-dq-canvas/60 px-2.5 py-2">
                    <div className="dq-tabular text-[10.5px] text-dq-secondary">
                      {formatAppleDate(n.day, language)}
                    </div>
                    <div className="mt-1 text-[12px] text-dq-ink">
                      <MarkdownRenderer markdown={n.content} compact />
                    </div>
                  </div>
                ))}
              </div>
            </div>
          )}
        </div>
      </DQDialog>

      {/* 2. Advance Surplus to Tomorrow */}
      {(() => {
        const advNum = /^\d+$/.test(advanceAmount.trim()) ? Number(advanceAmount.trim()) : NaN
        const advValid = Boolean(taskForAdvance) && !Number.isNaN(advNum) && advNum >= 1 && advNum <= (taskForAdvance?.advanceLimit ?? 0)
        const submitAdvance = async () => {
          if (!taskForAdvance || !advValid) return
          const ok = await run(
            () => quotaApi.advanceTask(taskForAdvance.id, advNum),
            t(`已将 ${advNum} 预付至明天`, `Prepaid ${advNum} to tomorrow`),
          )
          if (ok) setSheet(null)
        }
        return (
          <DQDialog
            open={taskForAdvance !== null}
            title={t('延顺到明天', 'Advance to tomorrow')}
            onClose={() => setSheet(null)}
            width={370}
            footer={
              <>
                <DQButton onClick={() => setSheet(null)}>{t('取消', 'Cancel')}</DQButton>
                <DQButton prominent disabled={!advValid} onClick={() => void submitAdvance()}>
                  {t('确认延顺', 'Advance')}
                </DQButton>
              </>
            }
          >
            {taskForAdvance && (
              <div className="space-y-3">
                <p className="dq-tabular text-[12.5px] text-dq-secondary">
                  {t(
                    `可延顺 ${taskForAdvance.advanceLimit} ${formatUnitLabel(taskForAdvance.unit, taskForAdvance.countUnit, language)}`,
                    `Up to ${taskForAdvance.advanceLimit} ${formatUnitLabel(taskForAdvance.unit, taskForAdvance.countUnit, language)}`,
                  )}
                </p>
                <div className="space-y-1">
                  <FieldLabel title={t('延顺数量', 'Amount to advance')} />
                  <DQInput
                    type="number"
                    min={1}
                    max={taskForAdvance.advanceLimit}
                    value={advanceAmount}
                    onChange={(e) => setAdvanceAmount(e.target.value)}
                    onKeyDown={(e) => {
                      if (e.key === 'Enter') {
                        e.preventDefault()
                        void submitAdvance()
                      }
                    }}
                    className="dq-tabular"
                  />
                </div>
                {!advValid && (
                  <FieldError
                    message={t(
                      `请输入 1–${taskForAdvance.advanceLimit} 之间的整数`,
                      `Enter an integer between 1 and ${taskForAdvance.advanceLimit}`,
                    )}
                  />
                )}
              </div>
            )}
          </DQDialog>
        )
      })()}

      {/* 3. Stop Recurring Task */}
      <DQDialog
        open={taskForStop !== null}
        title={t('结束重复待办', 'Stop recurring task')}
        onClose={() => setSheet(null)}
        width={360}
        footer={
          <>
            <DQButton onClick={() => setSheet(null)}>{t('取消', 'Cancel')}</DQButton>
            <DQButton
              prominent
              onClick={async () => {
                if (!taskForStop) return
                const stoppedId = taskForStop.id
                const ok = await run(
                  () => quotaApi.stopTask(stoppedId, stopState),
                  stopState === 'finished' ? t('已标记为学完并归档', 'Marked finished') : t('已暂停学习并归档', 'Paused & archived'),
                  {
                    toastAction: {
                      label: t('撤销', 'Undo'),
                      onClick: () => void run(() => quotaApi.resumeTask(stoppedId), t('已恢复至每日任务', 'Task resumed')),
                    },
                  },
                )
                if (ok) setSheet(null)
              }}
            >
              {t('确认', 'Confirm')}
            </DQButton>
          </>
        }
      >
        <div className="space-y-2.5">
          <ChoiceButton
            title={t('暂停学习', 'Pause learning')}
            icon={<PauseCircle className="h-4 w-4" />}
            selected={stopState === 'paused'}
            onClick={() => setStopState('paused')}
          />
          <ChoiceButton
            title={t('已学完', 'Finished')}
            icon={<CheckCircle2 className="h-4 w-4" />}
            selected={stopState === 'finished'}
            onClick={() => setStopState('finished')}
          />
        </div>
      </DQDialog>

      {/* 4. Task Archive */}
      <DQDialog
        open={sheet?.kind === 'taskArchive'}
        title={t('任务归档', 'Task archive')}
        onClose={() => setSheet(null)}
        width={460}
      >
        <div className="space-y-4">
          <div className="space-y-2">
            <FieldLabel title={t('已暂停 / 已学完待办', 'Paused / Finished tasks')} />
            {(workspace?.archivedTasks ?? []).length === 0 ? (
              <p className="rounded-[9px] border border-dashed border-dq-line py-5 text-center text-[12px] text-dq-secondary">
                {t('暂无归档待办', 'No archived tasks')}
              </p>
            ) : (
              (workspace?.archivedTasks ?? []).map((task) => (
                <div
                  key={task.id}
                  className="flex items-center justify-between gap-2 rounded-[10px] border border-dq-line bg-dq-canvas/60 px-3 py-2"
                >
                  <div className="min-w-0">
                    <div className="truncate text-[13px] font-semibold text-dq-ink">{task.title}</div>
                    <div className="text-[11px] text-dq-secondary">
                      {task.learningState === 'finished' ? t('已学完', 'Finished') : t('暂停中', 'Paused')}
                      {task.stateChangedAt ? ` · ${formatAppleDate(task.stateChangedAt, language)}` : ''}
                    </div>
                  </div>
                  <div className="flex items-center gap-1 shrink-0">
                    <DQButton
                      icon={<RotateCcw className="h-3 w-3" />}
                      onClick={() => void run(() => quotaApi.resumeTask(task.id), t('已恢复至每日任务', 'Task resumed'))}
                    >
                      {t('恢复', 'Resume')}
                    </DQButton>
                    <DQIconButton
                      onClick={() => {
                        if (!window.confirm(t(`确认删除归档待办「${task.title}」？（每日历史快照保留）`, `Delete archived "${task.title}"?`))) return
                        void run(() => quotaApi.deleteArchivedTask(task.id), t('已删除归档待办', 'Archived task deleted'))
                      }}
                      title={t('删除归档（保留每日历史快照）', 'Delete archived task (keeps snapshots)')}
                    >
                      <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
                    </DQIconButton>
                  </div>
                </div>
              ))
            )}
          </div>

          {(workspace?.lifecycleRecords ?? []).length > 0 && (
            <div className="space-y-1.5 border-t border-dq-line pt-3">
              <FieldLabel title={t('状态变更记录', 'Lifecycle records')} />
              <div className="max-h-[180px] space-y-1.5 overflow-y-auto">
                {[...(workspace?.lifecycleRecords ?? [])].reverse().map((rec) => (
                  <div
                    key={rec.id}
                    className="flex items-center justify-between gap-2 rounded-[8px] border border-dq-line bg-dq-surface px-2.5 py-1.5 text-[11.5px]"
                  >
                    <div className="min-w-0">
                      <span className="font-medium text-dq-ink">{rec.title}</span>
                      <span className="text-dq-secondary">
                        {' · '}
                        {rec.action === 'finished'
                          ? t('已学完', 'Finished')
                          : rec.action === 'paused'
                            ? t('暂停', 'Paused')
                            : t('恢复', 'Resumed')}
                        {' · '}
                        {formatAppleDate(rec.date, language)}
                      </span>
                    </div>
                    <DQIconButton
                      onClick={() => {
                        if (!window.confirm(t('确认删除这条状态变更记录？', 'Delete this lifecycle record?'))) return
                        void run(() => quotaApi.deleteLifecycleRecord(rec.id), t('已删除记录', 'Record deleted'))
                      }}
                    >
                      <Trash2 className="h-3 w-3 text-dq-danger" />
                    </DQIconButton>
                  </div>
                ))}
              </div>
            </div>
          )}
        </div>
      </DQDialog>

      {/* 5. Accumulated Work, Option Allocation & Unit Merge */}
      <DQDialog
        open={taskForWork !== null}
        title={t(`累积工作量 · ${taskForWork?.title ?? ''}`, `Accumulated Work · ${taskForWork?.title ?? ''}`)}
        onClose={() => setSheet(null)}
        width={480}
      >
        {taskForWork && (() => {
          const curUnitKey = unitKeyOf(taskForWork.unit, taskForWork.countUnit)
          const otherUnits = (taskForWork.accumulatedWork.totalsByUnit ?? []).filter(
            (u) => unitKeyOf(u.unit, u.countUnit) !== curUnitKey,
          )
          const hasOptionsBreakdown = (taskForWork.accumulatedWork.optionBreakdowns ?? []).length > 0
          const tabOpts: Array<{ value: 'overview' | 'allocate' | 'mergeUnits'; title: string }> = [
            { value: 'overview', title: t('明细概览', 'Overview') },
          ]
          if (hasOptionsBreakdown) tabOpts.push({ value: 'allocate', title: t('选项归属', 'Options') })
          if (otherUnits.length > 0) tabOpts.push({ value: 'mergeUnits', title: t('合并单位', 'Merge units') })
          const activeWorkTab = tabOpts.some((o) => o.value === workTab) ? workTab : 'overview'

          return (
            <div className="space-y-4">
              {tabOpts.length > 1 && (
                <DQSegmented<'overview' | 'allocate' | 'mergeUnits'>
                  fill
                  value={activeWorkTab}
                  onChange={setWorkTab}
                  options={tabOpts}
                />
              )}

              {activeWorkTab === 'overview' && (
                <>
                  <div className="flex flex-wrap gap-2">
                    {(taskForWork.accumulatedWork.totalsByUnit ?? []).length === 0 ? (
                      <span className="text-[12px] text-dq-secondary">{t('暂无完成量记录', 'No completed work yet')}</span>
                    ) : (
                      taskForWork.accumulatedWork.totalsByUnit.map((u) => (
                        <div
                          key={`${u.unit}|${u.countUnit ?? ''}`}
                          className="dq-tabular rounded-[10px] border border-dq-line bg-dq-soft/60 px-3 py-2"
                        >
                          <div className="text-[18px] font-semibold text-dq-accent">{u.total}</div>
                          <div className="text-[11px] text-dq-secondary">
                            {formatUnitLabel(u.unit, u.countUnit, language)} · {t(`${taskForWork.accumulatedWork.activeDays} 天`, `${taskForWork.accumulatedWork.activeDays} days`)}
                          </div>
                        </div>
                      ))
                    )}
                  </div>

                  {(taskForWork.accumulatedWork.days ?? []).length > 0 && (
                    <div className="space-y-1.5 border-t border-dq-line pt-3">
                      <FieldLabel title={t('按日明细', 'Daily breakdown')} />
                      <div className="max-h-[240px] space-y-1.5 overflow-y-auto">
                        {taskForWork.accumulatedWork.days.map((d) => {
                          const isTodayRow = d.dayKey === workspace?.currentDayKey
                          const uLabel = formatUnitLabel(d.unit, d.countUnit, language)
                          return (
                            <div
                              key={`${d.dayKey}-${d.unit}-${d.countUnit ?? ''}`}
                              className="flex items-center justify-between gap-2 rounded-[8px] bg-dq-canvas/60 px-2.5 py-1.5 text-[12px]"
                            >
                              <div className="min-w-0">
                                <div className="flex items-center gap-1.5">
                                  <span className="dq-tabular text-dq-secondary">{d.dayKey}</span>
                                  {isTodayRow && (
                                    <span className="rounded bg-dq-soft px-1.5 py-0.5 text-[10px] font-medium text-dq-accent">
                                      {t('今日', 'Today')}
                                    </span>
                                  )}
                                </div>
                                {d.optionProgress && d.optionProgress.length > 0 && (
                                  <div className="dq-tabular truncate text-[10.5px] text-dq-accent">
                                    {d.optionProgress.map((o) => `${o.title} ${o.completed}`).join(' · ')}
                                  </div>
                                )}
                              </div>
                              <div className="flex shrink-0 items-center gap-1.5">
                                <span className="dq-tabular font-semibold text-dq-ink">
                                  {d.completed} {uLabel}
                                </span>
                                {!isTodayRow && (
                                  <DQIconButton
                                    onClick={async () => {
                                      if (!window.confirm(t(`确认删除 ${d.dayKey} 当天的学习记录？`, `Delete record on ${d.dayKey}?`))) return
                                      await run(
                                        async () => (await quotaApi.deleteHistoryRecord(d.dayKey, taskForWork.id)).workspace,
                                        t(`已删除 ${d.dayKey} 的记录`, `Deleted record on ${d.dayKey}`),
                                      )
                                    }}
                                    title={t('删除当天记录', 'Delete day record')}
                                  >
                                    <Trash2 className="h-3 w-3 text-dq-danger" />
                                  </DQIconButton>
                                )}
                              </div>
                            </div>
                          )
                        })}
                      </div>
                    </div>
                  )}
                </>
              )}

              {activeWorkTab === 'allocate' &&
                (taskForWork.accumulatedWork.optionBreakdowns ?? []).map((bd) => {
                  let inputSum = 0
                  let validInputs = true
                  const vals: Record<string, number> = {}
                  for (const item of bd.items) {
                    if (!item.optionID) continue
                    const raw = (allocInputs[bd.id]?.[item.optionID] ?? '0').trim()
                    if (raw === '') {
                      vals[item.optionID] = 0
                      continue
                    }
                    if (!/^\d+$/.test(raw)) {
                      validInputs = false
                    } else {
                      const n = Number(raw)
                      vals[item.optionID] = n
                      inputSum += n
                    }
                  }
                  const liveRemaining = bd.unattributedPool - inputSum
                  const overAllocated = !validInputs || liveRemaining < 0
                  return (
                    <div key={bd.id} className="space-y-2 rounded-[10px] border border-dq-line bg-dq-canvas/50 p-3">
                      <div className="flex items-center justify-between text-[12px]">
                        <span className="font-semibold text-dq-ink">
                          {t('选项分布', 'Option breakdown')} ({formatUnitLabel(bd.unit, bd.countUnit, language)})
                        </span>
                        <span className={`dq-tabular text-[11px] ${overAllocated ? 'font-semibold text-dq-danger' : 'text-dq-secondary'}`}>
                          {t(`剩余未归属 ${liveRemaining}`, `Remaining ${liveRemaining}`)}
                        </span>
                      </div>
                      {bd.items.map((item) => (
                        <div key={item.id} className="flex items-center justify-between gap-2 text-[12px]">
                          <span className="truncate text-dq-ink">{item.title}</span>
                          <div className="flex items-center gap-2">
                            <span className="dq-tabular text-[11px] text-dq-secondary">
                              {t(`已记 ${item.recorded}`, `Rec ${item.recorded}`)}
                            </span>
                            {item.optionID && bd.unattributedPool > 0 && (
                              <DQInput
                                type="number"
                                min={0}
                                max={bd.unattributedPool}
                                value={allocInputs[bd.id]?.[item.optionID] ?? '0'}
                                onChange={(e) =>
                                  setAllocInputs((prev) => ({
                                    ...prev,
                                    [bd.id]: { ...(prev[bd.id] ?? {}), [item.optionID!]: e.target.value },
                                  }))
                                }
                                className="!w-16 !py-1 text-right dq-tabular text-[11.5px]"
                              />
                            )}
                            <span className="dq-tabular w-12 text-right font-semibold text-dq-accent">{item.total}</span>
                          </div>
                        </div>
                      ))}
                      {overAllocated && (
                        <FieldError message={t('分配总量不能超过未归属池，且须为非负整数。', 'Allocations exceed unassigned pool or contain invalid numbers.')} />
                      )}
                      {bd.unattributedPool > 0 && (
                        <div className="flex justify-end pt-1">
                          <DQButton
                            prominent
                            disabled={overAllocated}
                            onClick={() => {
                              void run(
                                () => quotaApi.setAllocations(taskForWork.id, bd.unit, bd.countUnit, vals),
                                t('已保存历史选项归属', 'Allocations saved'),
                              )
                            }}
                          >
                            {t('保存归属分配', 'Save allocations')}
                          </DQButton>
                        </div>
                      )}
                    </div>
                  )
                })}

              {activeWorkTab === 'mergeUnits' && (
                <div className="space-y-3">
                  <p className="text-[12px] text-dq-secondary">
                    {t(
                      `将该待办的历史不同单位工作量折算并合并到当前单位（${formatUnitLabel(taskForWork.unit, taskForWork.countUnit, language)}）。`,
                      `Convert historical totals into current unit (${formatUnitLabel(taskForWork.unit, taskForWork.countUnit, language)}).`,
                    )}
                  </p>
                  {otherUnits.map((u) => {
                    const uk = unitKeyOf(u.unit, u.countUnit)
                    return (
                      <div key={uk} className="flex items-center justify-between gap-2 rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2">
                        <span className="dq-tabular text-[12.5px] text-dq-ink">
                          {u.total} {formatUnitLabel(u.unit, u.countUnit, language)} →
                        </span>
                        <div className="flex items-center gap-1.5">
                          <DQInput
                            type="number"
                            min={0}
                            max={1000000}
                            value={unitConvertInputs[uk] ?? String(u.total)}
                            onChange={(e) => setUnitConvertInputs((prev) => ({ ...prev, [uk]: e.target.value }))}
                            className="!w-24 !py-1 text-right dq-tabular"
                          />
                          <span className="text-[12px] text-dq-secondary">
                            {formatUnitLabel(taskForWork.unit, taskForWork.countUnit, language)}
                          </span>
                        </div>
                      </div>
                    )
                  })}
                  <div className="flex justify-end">
                    <DQButton
                      prominent
                      onClick={async () => {
                        const convs: TaskWorkConversionInput[] = []
                        for (const u of otherUnits) {
                          const uk = unitKeyOf(u.unit, u.countUnit)
                          const raw = (unitConvertInputs[uk] ?? String(u.total)).trim()
                          if (!/^\d+$/.test(raw)) return
                          convs.push({
                            source: u,
                            convertedTotal: Number(raw),
                          })
                        }
                        const ok = await run(
                          () => quotaApi.convertWorkUnits(taskForWork.id, convs),
                          t('已合并历史单位统计', 'Historical units merged'),
                        )
                        if (ok) setWorkTab('overview')
                      }}
                    >
                      {t('确认合并单位', 'Merge units')}
                    </DQButton>
                  </div>
                </div>
              )}
            </div>
          )
        })()}
      </DQDialog>

      {/* 6. Merge Tasks */}
      {(() => {
        const parsedTarget = /^\d+$/.test(mergeTarget.trim()) ? Number(mergeTarget.trim()) : NaN
        const rawGoal = mergeGoalTarget.trim()
        const parsedGoal = rawGoal === '' ? null : /^\d+$/.test(rawGoal) ? Number(rawGoal) : NaN
        const mergeTargetValid = !Number.isNaN(parsedTarget) && parsedTarget >= 1 && parsedTarget <= 100000
        const mergeGoalValid = parsedGoal === null || (!Number.isNaN(parsedGoal) && parsedGoal >= parsedTarget && parsedGoal <= 100000)
        const mergeSecondary = otherMergeCandidates.find((c) => c.id === mergeSecondaryId)
        const combinedUniqueOptsCount = (() => {
          if (mergeHistory !== 'combineBoth' || !mergePrimary) return 0
          const seen = new Set<string>()
          for (const opt of [...(mergePrimary.options ?? []), ...(mergeSecondary?.options ?? [])]) {
            const k = opt.title.trim().toLowerCase()
            if (k) seen.add(k)
          }
          return seen.size
        })()
        const mergeValid = Boolean(mergePrimary && mergeSecondaryId && mergeTitle.trim() && mergeTargetValid && mergeGoalValid)

        return (
          <DQDialog
            open={mergePrimary !== null}
            title={t('合并待办', 'Merge tasks')}
            onClose={() => setSheet(null)}
            width={520}
            footer={
              <>
                <DQButton onClick={() => setSheet(null)}>{t('取消', 'Cancel')}</DQButton>
                <DQButton
                  prominent
                  disabled={merging || !mergeValid}
                  onClick={async () => {
                    if (merging || !mergePrimary || !mergeSecondaryId || !mergeValid) return
                    const mergedOpts =
                      mergeHistory === 'keepPrimary'
                        ? mergePrimary.options
                        : mergeHistory === 'keepSecondary'
                          ? mergeSecondary?.options
                          : mergedTaskOptions(mergePrimary.options, mergeSecondary?.options)
                    setMerging(true)
                    try {
                      const ok = await run(
                        () =>
                          quotaApi.mergeTasks(
                            mergePrimary.id,
                            mergeSecondaryId,
                            {
                              title: mergeTitle.trim(),
                              categoryID: mergePrimary.categoryID ?? null,
                              unit: mergePrimary.unit,
                              countUnit: mergePrimary.countUnit ?? null,
                              target: parsedTarget,
                              goalTarget: parsedGoal,
                              daily: mergePrimary.daily,
                              scheduledDate: mergePrimary.daily ? null : mergePrimary.scheduledDate,
                              completionRequired: mergePrimary.isRequired,
                              options: mergedOpts,
                              phaseIDs: mergePrimary.phaseIDs,
                            },
                            mergeHistory,
                          ),
                        t('已合并待办', 'Tasks merged'),
                      )
                      if (ok) setSheet(null)
                    } finally {
                      setMerging(false)
                    }
                  }}
                >
                  {t('确认合并', 'Merge')}
                </DQButton>
              </>
            }
          >
            {mergePrimary && (
              <div className="space-y-3">
                <div className="space-y-1">
                  <FieldLabel title={t('将以下待办合并入「' + mergePrimary.title + '」', `Merge into "${mergePrimary.title}"`)} />
                  <select
                    value={mergeSecondaryId}
                    onChange={(e) => setMergeSecondaryId(e.target.value)}
                    className="dq-input !py-[7px]"
                  >
                    {otherMergeCandidates.map((cand) => (
                      <option key={cand.id} value={cand.id}>
                        {cand.title}
                      </option>
                    ))}
                  </select>
                </div>
                <div className="space-y-1">
                  <FieldLabel title={t('合并后名称', 'Merged title')} />
                  <DQInput value={mergeTitle} onChange={(e) => setMergeTitle(e.target.value)} />
                </div>
                <div className="grid grid-cols-2 gap-2.5">
                  <div className="space-y-1">
                    <FieldLabel title={t('合并后基本量 *', 'Baseline *')} />
                    <DQInput type="number" min={1} max={100000} value={mergeTarget} onChange={(e) => setMergeTarget(e.target.value)} className="dq-tabular" />
                  </div>
                  <div className="space-y-1">
                    <FieldLabel title={t('合并后目标量（选填）', 'Goal (optional)')} />
                    <DQInput
                      type="number"
                      min={1}
                      max={100000}
                      value={mergeGoalTarget}
                      onChange={(e) => setMergeGoalTarget(e.target.value)}
                      placeholder={t('留空则不设目标量', 'Optional')}
                      className="dq-tabular"
                    />
                  </div>
                </div>
                {(!mergeTargetValid || !mergeGoalValid) && (
                  <FieldError
                    message={t(
                      '基本量须为 1–100000 的整数，目标量留空或不小于基本量。',
                      'Baseline must be 1–100,000; goal must be empty or >= baseline.',
                    )}
                  />
                )}
                {combinedUniqueOptsCount > 8 && (
                  <FieldError
                    message={t(
                      `双方合并后的选项共 ${combinedUniqueOptsCount} 个（超过上限 8 个），将仅保留主待办选项。`,
                      `Combined options (${combinedUniqueOptsCount}) exceed max 8; primary task options will be kept.`,
                    )}
                  />
                )}
                <div className="space-y-1.5">
                  <FieldLabel title={t('历史记录处理策略', 'History strategy')} />
                  <DQSegmented<TaskMergeHistorySource>
                    fill
                    value={mergeHistory}
                    onChange={setMergeHistory}
                    options={[
                      { value: 'combineBoth', title: t('合并双方', 'Combine') },
                      { value: 'keepPrimary', title: t('保留主项', 'Primary') },
                      { value: 'keepSecondary', title: t('保留次项', 'Secondary') },
                      { value: 'fresh', title: t('全新开始', 'Fresh') },
                    ]}
                  />
                </div>
              </div>
            )}
          </DQDialog>
        )
      })()}
    </>
  )
}
