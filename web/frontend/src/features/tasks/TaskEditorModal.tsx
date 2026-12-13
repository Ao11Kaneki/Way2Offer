import { useEffect, useState } from 'react'
import { Plus, Trash2 } from 'lucide-react'
import { DQButton, DQDialog, DQIconButton, DQInput, DQSegmented, FieldError, FieldLabel } from '@/components/dq'
import { quotaApi } from '@/lib/quotaApi'
import {
  appleTimeToDate,
  formatUnitLabel,
  unitKeyOf,
  type TaskDraftInput,
  type TaskOption,
  type TaskUnit,
  type TaskWorkUnitTotal,
} from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'

function toDateInputValue(d: Date): string {
  const y = d.getFullYear()
  const m = String(d.getMonth() + 1).padStart(2, '0')
  const day = String(d.getDate()).padStart(2, '0')
  return `${y}-${m}-${day}`
}

export function TaskEditorModal() {
  const sheet = useQuotaStore((s) => s.sheet)
  const setSheet = useQuotaStore((s) => s.setSheet)
  const workspace = useQuotaStore((s) => s.workspace)
  const run = useQuotaStore((s) => s.run)
  const language = useAppStore((s) => s.language)
  const t = useT()

  const isOpen = sheet?.kind === 'newTask' || sheet?.kind === 'editTask'
  const editingTask =
    sheet?.kind === 'editTask' ? workspace?.tasks.find((x) => x.id === sheet.taskId) ?? null : null

  const [title, setTitle] = useState('')
  const [unit, setUnit] = useState<TaskUnit>('count')
  const [countUnit, setCountUnit] = useState('')
  const [target, setTarget] = useState('3')
  const [goalTarget, setGoalTarget] = useState('')
  const [daily, setDaily] = useState(true)
  const [scheduledDate, setScheduledDate] = useState(() => toDateInputValue(new Date()))
  const [categoryID, setCategoryID] = useState<string>('')
  const [completionRequired, setCompletionRequired] = useState(true)
  const [phaseIDs, setPhaseIDs] = useState<string[]>([])
  const [useOptions, setUseOptions] = useState(false)
  const [options, setOptions] = useState<TaskOption[]>([])
  const [error, setError] = useState<string | null>(null)

  // Unit conversion confirmation when editing a task whose history has other units
  const [pendingConversions, setPendingConversions] = useState<TaskWorkUnitTotal[] | null>(null)
  const [conversionValues, setConversionValues] = useState<Record<string, string>>({})

  useEffect(() => {
    if (!isOpen) return
    setError(null)
    setPendingConversions(null)
    setConversionValues({})
    if (editingTask) {
      setTitle(editingTask.title)
      setUnit(editingTask.unit)
      setCountUnit(editingTask.countUnit ?? '')
      setTarget(String(editingTask.target))
      setGoalTarget(editingTask.recommendedTarget ? String(editingTask.recommendedTarget) : '')
      setDaily(editingTask.daily)
      setScheduledDate(toDateInputValue(appleTimeToDate(editingTask.scheduledDate)))
      setCategoryID(editingTask.categoryID ?? '')
      setCompletionRequired(editingTask.isRequired)
      setPhaseIDs(editingTask.phaseIDs ?? [])
      const opts = editingTask.options ?? []
      setUseOptions(opts.length >= 2)
      setOptions(opts.length >= 2 ? opts.map((o) => ({ ...o })) : [])
    } else {
      setTitle('')
      setUnit('count')
      setCountUnit('')
      setTarget('3')
      setGoalTarget('')
      setDaily(true)
      setScheduledDate(toDateInputValue(new Date()))
      setCategoryID(sheet?.kind === 'newTask' && sheet.defaultCategoryId ? sheet.defaultCategoryId : '')
      setCompletionRequired(true)
      setPhaseIDs(workspace?.activePhaseID ? [workspace.activePhaseID] : [])
      setUseOptions(false)
      setOptions([])
    }
  }, [isOpen, editingTask, sheet, workspace?.activePhaseID])

  const unitLocked =
    Boolean(editingTask) &&
    (editingTask!.completed > 0 ||
      editingTask!.carryOver > 0 ||
      (editingTask!.activeAdvance ?? 0) > 0 ||
      (editingTask!.advanceCredit ?? 0) > 0)

  const buildDraft = (): TaskDraftInput | null => {
    const trimmed = title.trim()
    if (!trimmed) {
      setError(t('请输入待办名称', 'Please enter a task name'))
      return null
    }
    const parsedTarget = parseInt(target.trim(), 10)
    if (Number.isNaN(parsedTarget) || parsedTarget < 1 || parsedTarget > 100000) {
      setError(t('基本量需为 1–100000 的整数', 'Baseline must be between 1 and 100,000'))
      return null
    }
    let parsedGoal: number | null = null
    if (goalTarget.trim()) {
      const g = parseInt(goalTarget.trim(), 10)
      if (Number.isNaN(g) || g < parsedTarget || g > 100000) {
        setError(t('目标量须大于或等于基本量', 'Goal target must be >= baseline'))
        return null
      }
      parsedGoal = g
    }
    let normalizedOpts: TaskOption[] | undefined
    if (useOptions) {
      const cleaned = options
        .map((o) => ({ ...o, title: o.title.trim() }))
        .filter((o) => o.title.length > 0)
      if (cleaned.length < 2 || cleaned.length > 8) {
        setError(t('开启内部选项后需填写 2–8 个选项', 'Provide 2–8 options when enabled'))
        return null
      }
      normalizedOpts = cleaned
    }
    return {
      title: trimmed,
      categoryID: categoryID || null,
      unit,
      countUnit: unit === 'count' && countUnit.trim() ? countUnit.trim() : null,
      target: parsedTarget,
      goalTarget: parsedGoal,
      daily,
      scheduledDate: daily ? null : `${scheduledDate}T00:00:00Z`,
      completionRequired,
      options: normalizedOpts,
      phaseIDs,
    }
  }

  const handleSave = async () => {
    setError(null)
    const draft = buildDraft()
    if (!draft) return

    if (editingTask && !pendingConversions) {
      const targetKey = unitKeyOf(draft.unit, draft.countUnit)
      const otherSources = (editingTask.accumulatedWork.totalsByUnit ?? []).filter(
        (s) => unitKeyOf(s.unit, s.countUnit) !== targetKey && s.total > 0,
      )
      if (otherSources.length > 0) {
        const init: Record<string, string> = {}
        for (const s of otherSources) init[unitKeyOf(s.unit, s.countUnit)] = String(s.total)
        setConversionValues(init)
        setPendingConversions(otherSources)
        return
      }
    }

    const ok = editingTask
      ? await run(
          () =>
            quotaApi.updateTask(
              editingTask.id,
              draft,
              pendingConversions
                ? pendingConversions.map((src) => ({
                    source: src,
                    convertedTotal: Math.max(0, parseInt(conversionValues[unitKeyOf(src.unit, src.countUnit)] || '0', 10) || 0),
                  }))
                : undefined,
            ),
          t('已更新待办', 'Task updated'),
        )
      : await run(() => quotaApi.addTask(draft), t('已新建待办', 'Task created'))

    if (ok) setSheet(null)
  }

  const togglePhase = (id: string) => {
    setPhaseIDs((prev) => (prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id]))
  }

  return (
    <DQDialog
      open={isOpen}
      title={editingTask ? t('编辑待办', 'Edit task') : t('新建待办', 'New task')}
      onClose={() => setSheet(null)}
      width={600}
      footer={
        pendingConversions ? (
          <>
            <DQButton onClick={() => setPendingConversions(null)}>{t('返回修改', 'Back')}</DQButton>
            <DQButton prominent onClick={() => void handleSave()}>
              {t('确认换算并保存', 'Confirm & Save')}
            </DQButton>
          </>
        ) : (
          <>
            <DQButton onClick={() => setSheet(null)}>{t('取消', 'Cancel')}</DQButton>
            <DQButton prominent onClick={() => void handleSave()}>
              {editingTask ? t('保存', 'Save') : t('创建', 'Create')}
            </DQButton>
          </>
        )
      }
    >
      {pendingConversions ? (
        <div className="space-y-3">
          <p className="text-[12.5px] text-dq-secondary">
            {t(
              '该待办在其他计量单位下已有历史累计，请填写换算为新单位后的数量（填 0 表示从累计中舍弃，不影响原每日记录）：',
              'This task has historical work under other units. Enter converted amounts (0 discards from totals without altering daily history):',
            )}
          </p>
          {pendingConversions.map((src) => {
            const key = unitKeyOf(src.unit, src.countUnit)
            return (
              <div key={key} className="flex items-center justify-between gap-3 rounded-[9px] border border-dq-line bg-dq-canvas/60 px-3 py-2">
                <span className="dq-tabular text-[12.5px] text-dq-ink">
                  {src.total} {formatUnitLabel(src.unit, src.countUnit, language)} →
                </span>
                <div className="flex items-center gap-2">
                  <DQInput
                    type="number"
                    min={0}
                    max={1000000}
                    value={conversionValues[key] ?? '0'}
                    onChange={(e) => setConversionValues((v) => ({ ...v, [key]: e.target.value }))}
                    className="!w-28 text-right dq-tabular"
                  />
                  <span className="text-[12px] text-dq-secondary">
                    {formatUnitLabel(unit, countUnit, language)}
                  </span>
                </div>
              </div>
            )
          })}
        </div>
      ) : (
        <div className="space-y-3.5">
          {error && <FieldError message={error} />}

          <div className="space-y-1">
            <FieldLabel title={t('待办名称', 'Task name')} />
            <DQInput
              autoFocus
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              placeholder={t('例如：LeetCode 刷题 / 八股背诵', 'e.g. LeetCode / System Design')}
            />
          </div>

          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <div className="space-y-1">
              <FieldLabel title={t('计量方式', 'Unit')} />
              <div className="flex items-center gap-2">
                <DQSegmented<TaskUnit>
                  value={unit}
                  onChange={(u) => {
                    if (unitLocked) return
                    setUnit(u)
                    if (!editingTask) setTarget(u === 'minutes' ? '30' : '3')
                  }}
                  options={[
                    { value: 'count', title: t('数量', 'Count') },
                    { value: 'minutes', title: t('时长(分)', 'Minutes') },
                  ]}
                />
                {unit === 'count' && (
                  <DQInput
                    value={countUnit}
                    onChange={(e) => setCountUnit(e.target.value)}
                    placeholder={t('单位(如道)', 'Unit')}
                    maxLength={12}
                    className="!w-24 !py-[5px] text-[12px]"
                  />
                )}
              </div>
              {unitLocked && (
                <p className="text-[10.5px] text-dq-secondary">
                  {t('已有今日进度/结转/预付时计量方式锁定', 'Locked while progress/carryover/advance exists')}
                </p>
              )}
            </div>

            <div className="grid grid-cols-2 gap-2">
              <div className="space-y-1">
                <FieldLabel title={t('基本量 *', 'Baseline *')} />
                <DQInput
                  type="number"
                  min={1}
                  max={100000}
                  value={target}
                  onChange={(e) => setTarget(e.target.value)}
                  className="dq-tabular"
                />
              </div>
              <div className="space-y-1">
                <FieldLabel title={t('目标量 (选填)', 'Goal (opt)')} />
                <DQInput
                  type="number"
                  min={1}
                  max={100000}
                  value={goalTarget}
                  onChange={(e) => setGoalTarget(e.target.value)}
                  placeholder={t('优秀门槛', 'Excellent')}
                  className="dq-tabular"
                />
              </div>
            </div>
          </div>

          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <div className="space-y-1">
              <FieldLabel title={t('安排频率', 'Schedule')} />
              <div className="flex items-center gap-2">
                <DQSegmented<'daily' | 'once'>
                  value={daily ? 'daily' : 'once'}
                  onChange={(v) => setDaily(v === 'daily')}
                  options={[
                    { value: 'daily', title: t('每天重复', 'Daily') },
                    { value: 'once', title: t('指定日期', 'One-time') },
                  ]}
                />
                {!daily && (
                  <DQInput
                    type="date"
                    value={scheduledDate}
                    onChange={(e) => setScheduledDate(e.target.value)}
                    className="!py-[5px] text-[12px]"
                  />
                )}
              </div>
            </div>

            <div className="space-y-1">
              <FieldLabel title={t('所属集合', 'Collection')} />
              <select
                value={categoryID}
                onChange={(e) => setCategoryID(e.target.value)}
                className="dq-input !py-[7px] text-[12.5px]"
              >
                <option value="">{t('未分类', 'Uncategorized')}</option>
                {(workspace?.categories ?? []).map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.name}
                  </option>
                ))}
              </select>
            </div>
          </div>

          {(workspace?.phases ?? []).length > 0 && (
            <div className="space-y-1.5">
              <FieldLabel title={t('归属阶段（不选表示全阶段生效）', 'Assigned phases (none = all phases)')} />
              <div className="flex flex-wrap gap-1.5">
                {(workspace?.phases ?? []).map((p) => {
                  const selected = phaseIDs.includes(p.id)
                  return (
                    <button
                      key={p.id}
                      type="button"
                      onClick={() => togglePhase(p.id)}
                      className={[
                        'rounded-full border px-2.5 py-1 text-[11.5px] font-medium transition-colors cursor-pointer',
                        selected
                          ? 'border-dq-accent/50 bg-dq-soft text-dq-accent'
                          : 'border-dq-line bg-dq-surface text-dq-secondary hover:text-dq-ink',
                      ].join(' ')}
                    >
                      {p.name}
                    </button>
                  )
                })}
              </div>
            </div>
          )}

          {/* Side-by-side: Required toggle + Internal options (matching macOS 600x560 layout) */}
          <div className="grid grid-cols-1 gap-3 border-t border-dq-line pt-3 sm:grid-cols-2">
            <label className="flex items-start gap-2.5 rounded-[10px] border border-dq-line bg-dq-canvas/50 p-3 cursor-pointer">
              <input
                type="checkbox"
                checked={completionRequired}
                onChange={(e) => setCompletionRequired(e.target.checked)}
                className="mt-0.5 h-4 w-4 accent-dq-accent"
              />
              <div>
                <div className="text-[12.5px] font-medium text-dq-ink">{t('计入每日达标', 'Count toward daily goal')}</div>
                <div className="text-[11px] text-dq-secondary">
                  {t('关闭后为按需完成，未完成不产生结转欠账。', 'Turn off for optional tasks with no carryover debt.')}
                </div>
              </div>
            </label>

            <div className="space-y-2 rounded-[10px] border border-dq-line bg-dq-canvas/50 p-3">
              <label className="flex items-center justify-between cursor-pointer">
                <span className="text-[12.5px] font-medium text-dq-ink">{t('内部选项', 'Internal options')}</span>
                <input
                  type="checkbox"
                  checked={useOptions}
                  onChange={(e) => {
                    const next = e.target.checked
                    setUseOptions(next)
                    if (next && options.length < 2) {
                      setOptions([
                        { id: crypto.randomUUID().toUpperCase(), title: '', action: 'none' },
                        { id: crypto.randomUUID().toUpperCase(), title: '', action: 'none' },
                      ])
                    }
                  }}
                  className="h-4 w-4 accent-dq-accent"
                />
              </label>

              {useOptions && (
                <div className="max-h-[140px] space-y-1.5 overflow-y-auto pr-0.5">
                  {options.map((opt, idx) => (
                    <div key={opt.id} className="flex items-center gap-1.5">
                      <DQInput
                        value={opt.title}
                        onChange={(e) =>
                          setOptions((list) =>
                            list.map((item, i) => (i === idx ? { ...item, title: e.target.value } : item)),
                          )
                        }
                        placeholder={t(`选项 ${idx + 1}`, `Option ${idx + 1}`)}
                        className="!py-1 text-[12px]"
                      />
                      {options.length > 2 && (
                        <DQIconButton onClick={() => setOptions((list) => list.filter((_, i) => i !== idx))}>
                          <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
                        </DQIconButton>
                      )}
                    </div>
                  ))}
                  {options.length < 8 && (
                    <button
                      type="button"
                      onClick={() =>
                        setOptions((list) => [
                          ...list,
                          { id: crypto.randomUUID().toUpperCase(), title: '', action: 'none' },
                        ])
                      }
                      className="inline-flex items-center gap-1 text-[11.5px] font-medium text-dq-accent hover:underline cursor-pointer"
                    >
                      <Plus className="h-3 w-3" />
                      {t('添加选项', 'Add option')}
                    </button>
                  )}
                </div>
              )}
            </div>
          </div>
        </div>
      )}
    </DQDialog>
  )
}
