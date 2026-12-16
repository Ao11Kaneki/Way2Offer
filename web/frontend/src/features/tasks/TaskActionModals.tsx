import { useEffect, useRef, useState } from 'react'
import { CheckCircle2, PauseCircle, RotateCcw, Trash2 } from 'lucide-react'
import { ChoiceButton, DQButton, DQDialog, DQIconButton, DQInput, DQSegmented, FieldLabel } from '@/components/dq'
import { quotaApi } from '@/lib/quotaApi'
import {
  formatAppleDate,
  formatUnitLabel,
  type TaskLearningState,
  type TaskMergeHistorySource,
  type TaskOption,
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
  const [advanceAmount, setAdvanceAmount] = useState('1')
  const [stopState, setStopState] = useState<TaskLearningState>('paused')
  const [allocInputs, setAllocInputs] = useState<Record<string, Record<string, string>>>({})
  const [mergeSecondaryId, setMergeSecondaryId] = useState('')
  const [mergeTitle, setMergeTitle] = useState('')
  const [mergeTarget, setMergeTarget] = useState('3')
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
            ? `taskWork:${sheet.taskId}`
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
    if (taskForWork) {
      const init: Record<string, Record<string, string>> = {}
      for (const bd of taskForWork.accumulatedWork.optionBreakdowns ?? []) {
        init[bd.id] = {}
        for (const item of bd.items) {
          if (item.optionID) init[bd.id][item.optionID] = String(item.allocated)
        }
      }
      setAllocInputs(init)
    }
    if (sheet?.kind === 'mergeTasks' && mergePrimary) {
      setMergeSecondaryId(sheet.secondaryId)
      setMergeTitle(mergePrimary.title)
      setMergeTarget(String(mergePrimary.target))
      setMergeHistory('combineBoth')
    }
  }, [sheetKey, sheet, taskForNote, taskForAdvance, taskForStop, taskForWork, mergePrimary])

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
        onClose={() => setSheet(null)}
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
              {t('保存', 'Save')}
            </DQButton>
          </>
        }
      >
        <div className="space-y-3">
          <div className="space-y-1">
            <FieldLabel title={t('今日学习记录', "Today's note")} />
            <textarea
              rows={5}
              maxLength={10000}
              value={noteContent}
              onChange={(e) => setNoteContent(e.target.value)}
              placeholder={t('记录今天学到哪里、卡点或复盘…', 'Note where you stopped or key takeaways…')}
              className="dq-input resize-y"
            />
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
                    <div className="mt-0.5 text-[12px] text-dq-ink whitespace-pre-wrap">{n.content}</div>
                  </div>
                ))}
              </div>
            </div>
          )}
        </div>
      </DQDialog>

      {/* 2. Advance Surplus to Tomorrow */}
      <DQDialog
        open={taskForAdvance !== null}
        title={t('延顺到明天', 'Advance to tomorrow')}
        onClose={() => setSheet(null)}
        width={370}
        footer={
          <>
            <DQButton onClick={() => setSheet(null)}>{t('取消', 'Cancel')}</DQButton>
            <DQButton
              prominent
              onClick={async () => {
                if (!taskForAdvance) return
                const amt = parseInt(advanceAmount, 10)
                if (Number.isNaN(amt) || amt < 1 || amt > taskForAdvance.advanceLimit) return
                const ok = await run(
                  () => quotaApi.advanceTask(taskForAdvance.id, amt),
                  t(`已将 ${amt} 预付至明天`, `Prepaid ${amt} to tomorrow`),
                )
                if (ok) setSheet(null)
              }}
            >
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
                className="dq-tabular"
              />
            </div>
          </div>
        )}
      </DQDialog>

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
                const ok = await run(
                  () => quotaApi.stopTask(taskForStop.id, stopState),
                  stopState === 'finished' ? t('已标记为学完并归档', 'Marked finished') : t('已暂停学习并归档', 'Paused & archived'),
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
                      onClick={() => void run(() => quotaApi.deleteArchivedTask(task.id))}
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
                    <DQIconButton onClick={() => void run(() => quotaApi.deleteLifecycleRecord(rec.id))}>
                      <Trash2 className="h-3 w-3 text-dq-danger" />
                    </DQIconButton>
                  </div>
                ))}
              </div>
            </div>
          )}
        </div>
      </DQDialog>

      {/* 5. Accumulated Work & Option Allocation */}
      <DQDialog
        open={taskForWork !== null}
        title={t(`累积工作量 · ${taskForWork?.title ?? ''}`, `Accumulated Work · ${taskForWork?.title ?? ''}`)}
        onClose={() => setSheet(null)}
        width={440}
      >
        {taskForWork && (
          <div className="space-y-4">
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

            {(taskForWork.accumulatedWork.optionBreakdowns ?? []).map((bd) => (
              <div key={bd.id} className="space-y-2 rounded-[10px] border border-dq-line bg-dq-canvas/50 p-3">
                <div className="flex items-center justify-between text-[12px]">
                  <span className="font-semibold text-dq-ink">
                    {t('选项分布', 'Option breakdown')} ({formatUnitLabel(bd.unit, bd.countUnit, language)})
                  </span>
                  <span className="dq-tabular text-[11px] text-dq-secondary">
                    {t(`未归属池 ${bd.remainingUnattributed}`, `Unassigned ${bd.remainingUnattributed}`)}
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
                {bd.unattributedPool > 0 && (
                  <div className="flex justify-end pt-1">
                    <DQButton
                      prominent
                      onClick={() => {
                        const vals: Record<string, number> = {}
                        for (const [oid, v] of Object.entries(allocInputs[bd.id] ?? {})) {
                          const n = parseInt(v, 10)
                          if (!Number.isNaN(n) && n >= 0) vals[oid] = n
                        }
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
            ))}

            {(taskForWork.accumulatedWork.days ?? []).length > 0 && (
              <div className="space-y-1.5 border-t border-dq-line pt-3">
                <FieldLabel title={t('按日明细', 'Daily breakdown')} />
                <div className="max-h-[180px] space-y-1 overflow-y-auto">
                  {taskForWork.accumulatedWork.days.map((d) => (
                    <div
                      key={`${d.dayKey}-${d.unit}-${d.countUnit ?? ''}`}
                      className="flex items-center justify-between rounded-[7px] bg-dq-canvas/60 px-2.5 py-1.5 text-[12px]"
                    >
                      <span className="dq-tabular text-dq-secondary">{d.dayKey}</span>
                      <span className="dq-tabular font-semibold text-dq-ink">
                        {d.completed} {formatUnitLabel(d.unit, d.countUnit, language)}
                      </span>
                    </div>
                  ))}
                </div>
              </div>
            )}
          </div>
        )}
      </DQDialog>

      {/* 6. Merge Tasks */}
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
              disabled={merging || !mergeSecondaryId || !mergeTitle.trim()}
              onClick={async () => {
                if (merging || !mergePrimary || !mergeSecondaryId) return
                const parsed = parseInt(mergeTarget, 10)
                if (Number.isNaN(parsed) || parsed < 1) return
                const mergeSecondary = otherMergeCandidates.find((c) => c.id === mergeSecondaryId)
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
                          target: parsed,
                          goalTarget: mergePrimary.recommendedTarget ?? null,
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
            <div className="grid grid-cols-3 gap-2">
              <div className="col-span-2 space-y-1">
                <FieldLabel title={t('合并后名称', 'Merged title')} />
                <DQInput value={mergeTitle} onChange={(e) => setMergeTitle(e.target.value)} />
              </div>
              <div className="space-y-1">
                <FieldLabel title={t('合并后基本量', 'Baseline')} />
                <DQInput type="number" min={1} value={mergeTarget} onChange={(e) => setMergeTarget(e.target.value)} className="dq-tabular" />
              </div>
            </div>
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
    </>
  )
}
