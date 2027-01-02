import { useEffect, useRef, useState } from 'react'
import { MinusCircle, Plus, Sparkles, X } from 'lucide-react'
import {
  DQButton,
  DQDialog,
  DQIconButton,
  DQInput,
  DQSegmented,
  DQSwitch,
  FieldError,
  FieldLabel,
  FormHeading,
} from '@/components/dq'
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
import { useDailyQuizStore } from '@/stores/useDailyQuizStore'
import { useQuotaStore } from '@/stores/useQuotaStore'

function toDateInputValue(d: Date): string {
  const y = d.getFullYear()
  const m = String(d.getMonth() + 1).padStart(2, '0')
  const day = String(d.getDate()).padStart(2, '0')
  return `${y}-${m}-${day}`
}

function safeOptionUUID(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID().toUpperCase()
  }
  const seg = () => Math.floor((1 + Math.random()) * 0x10000).toString(16).slice(1).toUpperCase()
  return `${seg()}${seg()}-${seg()}-4${seg().slice(1)}-8${seg().slice(1)}-${seg()}${seg()}${seg()}`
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
  const [creatingCategory, setCreatingCategory] = useState(false)
  const [newCategoryName, setNewCategoryName] = useState('')
  const [completionRequired, setCompletionRequired] = useState(true)
  const [phaseIDs, setPhaseIDs] = useState<string[]>([])
  const [useOptions, setUseOptions] = useState(false)
  const [options, setOptions] = useState<TaskOption[]>([])
  const [error, setError] = useState<string | null>(null)

  const [pendingConversions, setPendingConversions] = useState<TaskWorkUnitTotal[] | null>(null)
  const [conversionValues, setConversionValues] = useState<Record<string, string>>({})
  const [submitting, setSubmitting] = useState(false)
  const submittingRef = useRef(false)
  const initKeyRef = useRef<string | null>(null)

  const sheetKey =
    sheet?.kind === 'editTask'
      ? `edit:${sheet.taskId}`
      : sheet?.kind === 'newTask'
        ? `new:${sheet.defaultCategoryId ?? ''}`
        : null

  useEffect(() => {
    if (!isOpen || !sheetKey) {
      initKeyRef.current = null
      submittingRef.current = false
      setSubmitting(false)
      return
    }
    if (sheet?.kind === 'editTask' && !editingTask) return
    if (initKeyRef.current === sheetKey) return
    initKeyRef.current = sheetKey
    setError(null)
    setCreatingCategory(false)
    setNewCategoryName('')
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
      setPhaseIDs([])
      setUseOptions(false)
      setOptions([])
    }
  }, [isOpen, sheetKey, editingTask, sheet])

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
    const rawTarget = target.trim()
    const parsedTarget = /^\d+$/.test(rawTarget) ? Number(rawTarget) : NaN
    if (Number.isNaN(parsedTarget) || parsedTarget < 1 || parsedTarget > 100000) {
      setError(t('基本量须为 1–100000 的整数，目标量不能低于基本量。', 'Baseline must be an integer 1–100,000; goal must be at least baseline.'))
      return null
    }
    let parsedGoal: number | null = null
    const rawGoal = goalTarget.trim()
    if (rawGoal) {
      const g = /^\d+$/.test(rawGoal) ? Number(rawGoal) : NaN
      if (Number.isNaN(g) || g < parsedTarget || g > 100000) {
        setError(t('目标量须为不小于基本量的整数（上限 100000）。', 'Goal must be an integer >= baseline (max 100,000).'))
        return null
      }
      parsedGoal = g
    }
    let normalizedOpts: TaskOption[] | undefined
    if (useOptions) {
      const cleaned = options
        .map((o) => ({ ...o, title: o.title.trim() }))
        .filter((o) => o.title.length > 0)
      const seenNames = new Set(cleaned.map((o) => o.title.toLowerCase()))
      if (cleaned.length < 2 || cleaned.length > 8) {
        setError(t('开启内部选项后需填写 2–8 个选项。', 'Provide 2–8 options when enabled.'))
        return null
      }
      if (seenNames.size !== cleaned.length) {
        setError(t('内部选项名称不能重复。', 'Option names must be unique.'))
        return null
      }
      if (cleaned.some((o) => o.title.length > 30)) {
        setError(t('单个选项名称不超过 30 字。', 'Option names must be <= 30 characters.'))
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
      scheduledDate: daily ? null : scheduledDate,
      completionRequired,
      options: normalizedOpts,
      phaseIDs,
    }
  }

  const handleSave = async () => {
    if (submittingRef.current) return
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

    submittingRef.current = true
    setSubmitting(true)
    try {
      const ok = editingTask
        ? await run(
            () =>
              quotaApi.updateTask(
                editingTask.id,
                draft,
                pendingConversions
                  ? pendingConversions.map((src) => ({
                      source: src,
                      convertedTotal: Math.max(
                        0,
                        parseInt(conversionValues[unitKeyOf(src.unit, src.countUnit)] || '0', 10) || 0,
                      ),
                    }))
                  : undefined,
              ),
            t('已更新待办', 'Task updated'),
          )
        : await run(() => quotaApi.addTask(draft), t('已新建待办', 'Task created'))

      if (ok) setSheet(null)
    } finally {
      submittingRef.current = false
      setSubmitting(false)
    }
  }

  const togglePhase = (id: string) => {
    setPhaseIDs((prev) => (prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id]))
  }

  return (
    <DQDialog
      open={isOpen}
      title={editingTask ? t('编辑待办', 'Edit task') : t('新建待办', 'New task')}
      onClose={() => {
        const isDirty = editingTask
          ? title !== editingTask.title ||
            target !== String(editingTask.target) ||
            goalTarget !== (editingTask.recommendedTarget ? String(editingTask.recommendedTarget) : '') ||
            unit !== editingTask.unit ||
            countUnit !== (editingTask.countUnit ?? '') ||
            categoryID !== (editingTask.categoryID ?? '')
          : title.trim().length > 0 || options.some((o) => o.title.trim().length > 0)
        if (isDirty && !window.confirm(t('有未保存的编辑内容，确认关闭？', 'Discard unsaved task changes?'))) return
        setSheet(null)
      }}
      width={600}
      canvasBody
      hideTitleBar
      footer={
        <div className="flex w-full flex-col gap-2">
          {error && <FieldError message={error} />}
          <div className="flex items-center justify-between gap-2">
            <div>
              {!pendingConversions &&
                !editingTask &&
                !workspace?.tasks.some((x) => x.dailyQuiz != null) && (
                  <DQButton
                    disabled={submitting}
                    icon={<Sparkles className="h-3.5 w-3.5 text-dq-accent" />}
                    onClick={() => {
                      setSheet(null)
                      useDailyQuizStore.getState().setModal('config')
                    }}
                  >
                    {workspace?.archivedTasks.some((x) => x.dailyQuiz != null)
                      ? t('配置每日小测', 'Configure Daily Quiz')
                      : t('开启每日小测', 'Enable Daily Quiz')}
                  </DQButton>
                )}
            </div>
            <div className="flex items-center gap-2">
              {pendingConversions ? (
                <>
                  <DQButton disabled={submitting} onClick={() => setPendingConversions(null)}>{t('返回修改', 'Back')}</DQButton>
                  <DQButton prominent disabled={submitting} onClick={() => void handleSave()}>
                    {t('确认换算并保存', 'Confirm & Save')}
                  </DQButton>
                </>
              ) : (
                <>
                  <DQButton disabled={submitting} onClick={() => setSheet(null)}>{t('取消', 'Cancel')}</DQButton>
                  <DQButton prominent disabled={submitting} onClick={() => void handleSave()}>
                    {editingTask ? t('保存', 'Save') : t('创建', 'Create')}
                  </DQButton>
                </>
              )}
            </div>
          </div>
        </div>
      }
    >
      {pendingConversions ? (
        <div className="space-y-3 pt-1">
          <FormHeading title={t('换算历史累计', 'Convert historical totals')} />
          {pendingConversions.map((src) => {
            const key = unitKeyOf(src.unit, src.countUnit)
            return (
              <div
                key={key}
                className="flex items-center justify-between gap-3 rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2"
              >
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
        <div className="space-y-3 pt-1">
          <div className="flex items-center justify-between">
            <FormHeading title={editingTask ? t('编辑待办', 'Edit task') : t('新建待办', 'New task')} />
            <DQIconButton onClick={() => setSheet(null)} aria-label={t('关闭', 'Close')}>
              <X className="h-3.5 w-3.5" />
            </DQIconButton>
          </div>

          <DQInput
            autoFocus
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === 'Enter' && !e.nativeEvent.isComposing) {
                e.preventDefault()
                void handleSave()
              }
            }}
            placeholder={t('任务名称', 'Task name')}
          />

          {/* Row 1: Measure & Schedule (exact fill: true side-by-side) */}
          <div className="grid grid-cols-2 gap-3">
            <div className="space-y-[7px]">
              <FieldLabel title={unitLocked ? t('计量（已有进度/结转/预付，已锁定）', 'Measure (locked)') : t('计量', 'Measure')} />
              <div className={unitLocked ? 'pointer-events-none opacity-55' : ''}>
                <DQSegmented<TaskUnit>
                  fill
                  value={unit}
                  onChange={(u) => {
                    if (unitLocked) return
                    setUnit(u)
                    if (!editingTask) setTarget(u === 'minutes' ? '30' : '3')
                  }}
                  options={[
                    { value: 'count', title: t('数量', 'Count') },
                    { value: 'minutes', title: t('时长', 'Time') },
                  ]}
                />
              </div>
            </div>
            <div className="space-y-[7px]">
              <FieldLabel title={t('安排', 'Schedule')} />
              <DQSegmented<'daily' | 'once'>
                fill
                value={daily ? 'daily' : 'once'}
                onChange={(v) => setDaily(v === 'daily')}
                options={[
                  { value: 'daily', title: t('每天', 'Daily') },
                  { value: 'once', title: t('指定日期', 'On a date') },
                ]}
              />
            </div>
          </div>

          {/* Row 2: Baseline + custom unit inline & Goal target */}
          <div className="grid grid-cols-2 gap-3">
            <div className="space-y-[6px]">
              <FieldLabel title={t('基本量 *', 'Baseline *')} />
              <div className="flex items-center gap-1.5">
                <DQInput
                  type="number"
                  min={1}
                  max={100000}
                  value={target}
                  onChange={(e) => setTarget(e.target.value)}
                  onKeyDown={(e) => {
                    if (e.key === 'Enter') {
                      e.preventDefault()
                      void handleSave()
                    }
                  }}
                  className="dq-tabular flex-1"
                />
                {unit === 'count' ? (
                  <DQInput
                    value={countUnit}
                    disabled={unitLocked}
                    onChange={(e) => setCountUnit(e.target.value)}
                    placeholder={t('个', 'unit')}
                    maxLength={12}
                    className="!w-[64px] shrink-0 text-center text-[12px] disabled:opacity-55"
                  />
                ) : (
                  <span className="shrink-0 px-1 text-[12px] text-dq-secondary">{t('分钟', 'min')}</span>
                )}
              </div>
            </div>
            <div className="space-y-[6px]">
              <FieldLabel title={t('目标量', 'Goal')} />
              <div className="flex items-center gap-1.5">
                <DQInput
                  type="number"
                  min={1}
                  max={100000}
                  value={goalTarget}
                  onChange={(e) => setGoalTarget(e.target.value)}
                  onKeyDown={(e) => {
                    if (e.key === 'Enter') {
                      e.preventDefault()
                      void handleSave()
                    }
                  }}
                  placeholder={t('选填', 'Optional')}
                  className="dq-tabular flex-1"
                />
                <span className="shrink-0 px-1 text-[12px] text-dq-secondary">
                  {formatUnitLabel(unit, countUnit, language)}
                </span>
              </div>
            </div>
          </div>

          {/* Row 3: Collection picker + inline quick add + date picker */}
          <div className="flex flex-wrap items-center gap-2.5">
            <FieldLabel title={t('集合', 'Collection')} />
            <select
              value={categoryID}
              onChange={(e) => setCategoryID(e.target.value)}
              className="dq-input !w-auto min-w-[140px] max-w-[180px] !py-[6px] text-[12.5px]"
            >
              <option value="">{t('未分类', 'Uncategorized')}</option>
              {(workspace?.categories ?? []).map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
            <DQIconButton
              active={creatingCategory}
              onClick={() => setCreatingCategory((v) => !v)}
              title={t('新建集合', 'New collection')}
            >
              {creatingCategory ? <X className="h-3 w-3" /> : <Plus className="h-3 w-3" />}
            </DQIconButton>
            <span className="flex-1" />
            {!daily && (
              <DQInput
                type="date"
                value={scheduledDate}
                onChange={(e) => setScheduledDate(e.target.value)}
                className="!w-auto !py-[5px] text-[12px]"
              />
            )}
          </div>

          {creatingCategory && (
            <div className="flex items-center gap-2">
              <DQInput
                value={newCategoryName}
                onChange={(e) => setNewCategoryName(e.target.value)}
                onKeyDown={async (e) => {
                  if (e.key !== 'Enter' || e.nativeEvent.isComposing) return
                  e.preventDefault()
                  e.stopPropagation()
                  const name = newCategoryName.trim()
                  if (!name) return
                  const ok = await run(() => quotaApi.addCategory(name))
                  if (ok) {
                    const created = useQuotaStore.getState().workspace?.categories.find((c) => c.name === name)
                    if (created) setCategoryID(created.id)
                    setNewCategoryName('')
                    setCreatingCategory(false)
                  }
                }}
                placeholder={t('集合名称', 'Collection name')}
                className="!py-[6px]"
              />
              <DQButton
                disabled={!newCategoryName.trim()}
                onClick={async () => {
                  const name = newCategoryName.trim()
                  if (!name) return
                  const ok = await run(() => quotaApi.addCategory(name))
                  if (ok) {
                    const created = useQuotaStore.getState().workspace?.categories.find((c) => c.name === name)
                    if (created) setCategoryID(created.id)
                    setNewCategoryName('')
                    setCreatingCategory(false)
                  }
                }}
              >
                {t('添加', 'Add')}
              </DQButton>
            </div>
          )}

          <div className="h-px bg-dq-line" />

          {/* Exact macOS Side-by-Side Two Columns: Required + Phases | Internal Options */}
          <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
            {/* Left column */}
            <div className="space-y-3">
              <div className="flex items-center justify-between gap-2">
                <span className="text-[13px] font-medium text-dq-ink">
                  {t('计入每日达标', 'Count toward daily achievement')}
                </span>
                <DQSwitch
                  checked={completionRequired}
                  onChange={setCompletionRequired}
                  ariaLabel={t('计入每日达标', 'Count toward daily achievement')}
                />
              </div>

              {(workspace?.phases ?? []).length > 0 && (
                <div className="space-y-1.5">
                  <FieldLabel title={t('所属状态', 'Applicable phases')} />
                  <div className="flex flex-wrap gap-1.5">
                    <button
                      type="button"
                      onClick={() => setPhaseIDs([])}
                      className={[
                        'rounded-full border px-2.5 py-1 text-[11px] transition-colors cursor-pointer',
                        phaseIDs.length === 0
                          ? 'border-[color-mix(in_srgb,var(--dq-accent)_45%,transparent)] bg-[color-mix(in_srgb,var(--dq-accent)_12%,transparent)] font-semibold text-dq-accent'
                          : 'border-dq-line bg-dq-surface text-dq-secondary hover:text-dq-ink',
                      ].join(' ')}
                    >
                      {t('全部通用', 'All phases')}
                    </button>
                    {(workspace?.phases ?? []).map((p) => {
                      const sel = phaseIDs.includes(p.id)
                      return (
                        <button
                          key={p.id}
                          type="button"
                          onClick={() => togglePhase(p.id)}
                          className={[
                            'rounded-full border px-2.5 py-1 text-[11px] transition-colors cursor-pointer',
                            sel
                              ? 'border-[color-mix(in_srgb,var(--dq-accent)_45%,transparent)] bg-[color-mix(in_srgb,var(--dq-accent)_12%,transparent)] font-semibold text-dq-accent'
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
            </div>

            {/* Right column: Internal Options */}
            <div className="space-y-2.5">
              <div className="flex items-center justify-between gap-2">
                <span className="text-[13px] font-medium text-dq-ink">{t('内部选项', 'Task options')}</span>
                <DQSwitch
                  checked={useOptions}
                  onChange={(next) => {
                    setUseOptions(next)
                    if (next && options.length < 2) {
                      setOptions([
                        { id: safeOptionUUID(), title: '', action: 'none' },
                        { id: safeOptionUUID(), title: '', action: 'none' },
                      ])
                    }
                  }}
                  ariaLabel={t('内部选项', 'Task options')}
                />
              </div>

              {useOptions && (
                <div className="space-y-2">
                  <div className="max-h-[155px] space-y-2 overflow-y-auto p-[1px]">
                    {options.map((opt, idx) => (
                      <div key={opt.id} className="flex items-center gap-1.5">
                        <DQInput
                          value={opt.title}
                          onChange={(e) =>
                            setOptions((list) =>
                              list.map((item, i) => (i === idx ? { ...item, title: e.target.value } : item)),
                            )
                          }
                          placeholder={idx < 2 ? t(`选项 ${idx + 1}`, `Option ${idx + 1}`) : t('选项名称', 'Option name')}
                          className="!py-[7px] text-[12.5px]"
                        />
                        <DQIconButton
                          disabled={options.length <= 2}
                          onClick={() => setOptions((list) => list.filter((_, i) => i !== idx))}
                          title={t('移除选项', 'Remove option')}
                        >
                          <MinusCircle className="h-3.5 w-3.5" />
                        </DQIconButton>
                      </div>
                    ))}
                  </div>
                  <div className="flex items-center justify-between">
                    <DQButton
                      disabled={options.length >= 8}
                      icon={<Plus className="h-3.5 w-3.5" />}
                      onClick={() =>
                        setOptions((list) => [
                          ...list,
                          { id: safeOptionUUID(), title: '', action: 'none' },
                        ])
                      }
                    >
                      {t('添加选项', 'Add option')}
                    </DQButton>
                    <span className="dq-tabular text-[11px] text-dq-secondary">{options.length} / 8</span>
                  </div>
                </div>
              )}
            </div>
          </div>
        </div>
      )}
    </DQDialog>
  )
}
