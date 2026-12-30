import { useRef, useState } from 'react'
import {
  Check,
  Crosshair,
  FilePenLine,
  Folder,
  Hash,
  Minus,
  MinusCircle,
  MoreHorizontal,
  Plus,
  Star,
  StickyNote,
} from 'lucide-react'
import { DQButton, DQIconButton, DQInput, FieldError, ProgressBar } from '@/components/dq'
import { AnchoredPopover } from '@/components/dq/AnchoredPopover'
import {
  dayTaskTotalGoal,
  dayTaskTotalTarget,
  formatUnitLabel,
  type DayTaskRecord,
} from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'
import {
  draftActiveOptionID,
  draftCurrentCompleted,
  draftSetOption,
  draftSetTask,
  draftSetUnassigned,
  draftStepOption,
  draftStepTask,
  draftStepUnassigned,
  draftToggleComplete,
  optionInputsTotal,
  parseBackfillAmount,
  type InlineBackfillDraft,
} from './inlineBackfillDraft'

interface InlineBackfillTaskRowProps {
  row: DayTaskRecord
  draft: InlineBackfillDraft
  onChange: (next: InlineBackfillDraft) => void
}

export function InlineBackfillTaskRow({ row, draft, onChange }: InlineBackfillTaskRowProps) {
  const workspace = useQuotaStore((s) => s.workspace)
  const language = useAppStore((s) => s.language)
  const t = useT()

  const [editingProgress, setEditingProgress] = useState(false)
  const [editingNote, setEditingNote] = useState(false)
  const [menuOpen, setMenuOpen] = useState(false)
  const progressRef = useRef<HTMLDivElement>(null)
  const noteRef = useRef<HTMLDivElement>(null)
  const menuRef = useRef<HTMLDivElement>(null)

  const totalTarget = dayTaskTotalTarget(row)
  const totalGoal = dayTaskTotalGoal(row)
  const completed = draftCurrentCompleted(draft, row)
  const isDone = completed >= totalTarget && (row.baseline > 0 || totalTarget > 0)
  const goalMet = totalGoal !== null && completed >= totalGoal
  const progress = totalTarget === 0 ? (completed > 0 ? 1 : 0) : Math.min(1, completed / totalTarget)
  const barTint = goalMet ? 'var(--dq-success)' : 'var(--dq-accent)'
  const unit = formatUnitLabel(row.unit, row.countUnit, language)
  const step = row.unit === 'minutes' ? 5 : 1
  const quickAddLabel = row.unit === 'count' ? '+1' : t('+5 分钟', '+5 min')

  const liveTask =
    workspace?.tasks.find((item) => item.id === row.id) ??
    workspace?.archivedTasks.find((item) => item.id === row.id)
  const catName = liveTask
    ? workspace?.categories.find((c) => c.id === liveTask.categoryID)?.name ?? t('未分类', 'Uncategorized')
    : null
  const isRequired = row.completionRequired ?? true
  const hasNote = Boolean((draft.notes[row.id] ?? '').trim())

  const optDraft = draft.optionInputs[row.id]
  const activeOptionID = draftActiveOptionID(draft, row)
  const optionSummaryParts: string[] = []
  if (optDraft) {
    for (const o of optDraft.options) {
      const v = parseBackfillAmount(optDraft.amounts[o.id] ?? '') ?? 0
      if (v > 0) optionSummaryParts.push(`${o.title} ${v}`)
    }
    if (optDraft.unassigned !== null) {
      const rem = parseBackfillAmount(optDraft.unassigned) ?? 0
      if (rem > 0) optionSummaryParts.push(t(`未归属 ${rem}`, `Unassigned ${rem}`))
    }
  }

  const rowValid = optDraft
    ? !optDraft.edited || ((optionInputsTotal(optDraft) ?? -1) >= 0 && (optionInputsTotal(optDraft) ?? 0) <= 1_000_000)
    : parseBackfillAmount(draft.inputs[row.id] ?? '') !== null

  const ringR = 6.2
  const ringCirc = 2 * Math.PI * ringR
  const ringOffset = ringCirc * (1 - Math.min(1, Math.max(0, progress)))

  return (
    <div
      className={[
        'group relative flex flex-col gap-2 rounded-[12px] border bg-dq-surface px-3 py-2.5 sm:flex-row sm:items-center sm:gap-3 sm:px-[14px] sm:py-[7px] min-h-[62px] shadow-[var(--dq-card-shadow)] transition-all duration-150',
        rowValid
          ? 'border-[color-mix(in_srgb,var(--dq-accent)_26%,transparent)] hover:border-[color-mix(in_srgb,var(--dq-accent)_45%,transparent)]'
          : 'border-dq-danger/65',
      ].join(' ')}
    >
      {isDone && (
        <span
          className="absolute left-[1px] top-[14px] bottom-[14px] w-[3px] rounded-full"
          style={{ backgroundColor: barTint }}
        />
      )}

      <div className="flex min-w-0 items-start gap-2.5 sm:contents">
        {/* Circular Checkbox matching TaskRow & macOS InlineBackfillTaskRow */}
        <button
          type="button"
          onClick={() => onChange(draftToggleComplete(draft, row))}
          title={isDone ? t('取消完成', 'Mark incomplete') : t('一键完成基本量', 'Complete baseline')}
          className="relative flex h-[28px] w-[28px] -mx-1 shrink-0 items-center justify-center cursor-pointer"
        >
          <span
            className="relative flex h-[20px] w-[20px] items-center justify-center rounded-full border-[1.5px] transition-colors"
            style={{
              borderColor: isDone ? barTint : 'color-mix(in srgb, var(--dq-secondary) 48%, transparent)',
              backgroundColor: isDone ? barTint : 'transparent',
            }}
          >
            {isDone ? (
              <Check className="h-[11px] w-[11px] text-white stroke-[3]" />
            ) : progress > 0 ? (
              <svg className="h-[18px] w-[18px] -rotate-90" viewBox="0 0 18 18">
                <circle
                  cx="9"
                  cy="9"
                  r={ringR}
                  fill="none"
                  stroke="var(--dq-accent)"
                  strokeOpacity={0.72}
                  strokeWidth="2"
                  strokeLinecap="round"
                  strokeDasharray={ringCirc}
                  strokeDashoffset={ringOffset}
                />
              </svg>
            ) : null}
          </span>
        </button>

        {/* Title & Metadata Line */}
        <div className="min-w-0 flex-1 space-y-[5px]">
          <div className="flex items-center gap-1.5">
            <span
              className={[
                'truncate text-[14px] font-semibold',
                isDone ? 'text-dq-secondary line-through decoration-dq-secondary/50' : 'text-dq-ink',
              ].join(' ')}
            >
              {row.title}
            </span>
            {goalMet && (
              <Star
                className="h-3.5 w-3.5 shrink-0 fill-dq-success text-dq-success"
                aria-label={t('已达成目标量', 'Goal reached')}
              />
            )}
          </div>

          <div className="flex flex-wrap items-center gap-x-1.5 gap-y-0.5 text-[11px] text-dq-secondary">
            {catName && (
              <span className="inline-flex items-center gap-[3px]">
                <Folder className="h-[10px] w-[10px]" />
                {catName}
              </span>
            )}
            {!isRequired && (
              <span className="rounded-full border border-dq-line/80 bg-dq-canvas px-[5px] py-[1px] text-[10.5px]">
                {t('按需完成', 'Optional')}
              </span>
            )}
            {row.carryOver > 0 && (
              <span className="dq-tabular rounded-full bg-dq-soft px-[5px] py-[1px] text-[10.5px] text-dq-accent">
                {t(`结转 +${row.carryOver} ${unit}`, `+${row.carryOver} ${unit} carried`)}
              </span>
            )}
            {optionSummaryParts.length > 0 && (
              <span className="dq-tabular rounded-full bg-dq-soft px-[5px] py-[1px] text-[10.5px] text-dq-accent">
                {optionSummaryParts.join(' · ')}
              </span>
            )}
          </div>
          {hasNote && (
            <p className="line-clamp-2 text-[11px] leading-[1.35] text-dq-secondary/90">
              {(draft.notes[row.id] ?? '').trim()}
            </p>
          )}
          {!rowValid && (
            <div className="text-[11px] text-dq-danger">
              {t('数量格式无效，请点击右侧数字修正（0–1000000 整数）', 'Invalid amount — click progress to fix')}
            </div>
          )}
        </div>
      </div>

      {/* Wrapping Option Picker Pills */}
      {optDraft && optDraft.options.length > 0 && (
        <div className="flex flex-wrap gap-1 pl-[30px] sm:max-w-[260px] sm:shrink-0 sm:justify-end sm:pl-0">
          {optDraft.options.map((opt) => {
            const selected = opt.id === activeOptionID
            return (
              <button
                key={opt.id}
                type="button"
                onClick={() =>
                  onChange({ ...draft, selectedOptions: { ...draft.selectedOptions, [row.id]: opt.id } })
                }
                className={[
                  'shrink-0 whitespace-nowrap rounded-full border px-[8px] py-[3px] text-[11px] transition-colors cursor-pointer',
                  selected
                    ? 'border-[color-mix(in_srgb,var(--dq-accent)_35%,transparent)] bg-dq-soft font-semibold text-dq-accent'
                    : 'border-dq-line bg-dq-canvas text-dq-secondary hover:text-dq-ink',
                ].join(' ')}
              >
                {opt.title}
              </button>
            )
          })}
        </div>
      )}

      <div className="flex items-center justify-between gap-2 pl-[30px] sm:contents">
        {/* Progress Column + Click-to-edit Popover */}
        <div ref={progressRef} className="relative flex min-w-[110px] sm:w-[110px] shrink-0 flex-col items-start sm:items-end gap-[2px]">
          <button
            type="button"
            onClick={() => setEditingProgress((v) => !v)}
            title={t('点击输入完成量', 'Click to enter progress')}
            className="dq-tabular -ml-1.5 sm:ml-0 sm:-mr-1.5 inline-flex items-baseline gap-[3px] rounded-[6px] px-1.5 py-0.5 transition-colors hover:bg-dq-hover cursor-pointer"
          >
            <span className="text-[13px] font-semibold text-dq-ink">{completed}</span>
            <span className="text-[11px] text-dq-secondary">
              / {totalTarget} {unit}
            </span>
          </button>

          <div className="w-[110px]">
            <ProgressBar value={progress} tint={barTint} />
          </div>

          {totalGoal !== null && (
            <span
              className="dq-tabular inline-flex items-center gap-[3px] text-[10px] font-medium"
              style={{ color: goalMet ? 'var(--dq-success)' : 'var(--dq-secondary)' }}
            >
              <Crosshair className="h-[9.5px] w-[9.5px]" />
              {t(`目标 ${totalGoal} ${unit}`, `Goal ${totalGoal} ${unit}`)}
            </span>
          )}

          <AnchoredPopover open={editingProgress} anchorRef={progressRef} onClose={() => setEditingProgress(false)} align="right" minWidth={280}>
            <div className="w-[280px] space-y-3 rounded-[11px] border border-dq-line bg-dq-surface p-3.5 shadow-2xl">
              <div className="flex items-center justify-between text-[12px]">
                <span className="font-semibold text-dq-ink">{t('完成量', 'Progress')}</span>
                <span className="dq-tabular text-[11px] text-dq-secondary">
                  {t(`基本 ${totalTarget} ${unit}`, `Baseline ${totalTarget} ${unit}`)}
                </span>
              </div>

              {optDraft ? (
                <div className="space-y-2">
                  {optDraft.options.map((opt) => {
                    const curOptVal = parseBackfillAmount(optDraft.amounts[opt.id] ?? '') ?? 0
                    return (
                      <div key={opt.id} className="flex items-center gap-2">
                        <span
                          className={`min-w-0 flex-1 truncate text-[12px] ${
                            opt.id === activeOptionID ? 'font-semibold text-dq-ink' : 'text-dq-secondary'
                          }`}
                        >
                          {opt.title}
                        </span>
                        <DQIconButton
                          disabled={curOptVal <= 0}
                          onClick={() => onChange(draftStepOption(draft, row.id, opt.id, -step))}
                        >
                          <Minus className="h-3 w-3" />
                        </DQIconButton>
                        <DQInput
                          autoFocus={opt.id === activeOptionID}
                          type="text"
                          inputMode="numeric"
                          value={optDraft.amounts[opt.id] ?? ''}
                          onChange={(e) => onChange(draftSetOption(draft, row.id, opt.id, e.target.value))}
                          onKeyDown={(e) => {
                            if (e.key === 'Enter' && rowValid) setEditingProgress(false)
                          }}
                          className="dq-tabular !w-[56px] !py-1 text-center text-[12px]"
                        />
                        <DQIconButton onClick={() => onChange(draftStepOption(draft, row.id, opt.id, step))}>
                          <Plus className="h-3 w-3" />
                        </DQIconButton>
                      </div>
                    )
                  })}
                  {optDraft.unassigned !== null && (
                    <div className="flex items-center gap-2 border-t border-dq-line pt-2">
                      <span className="min-w-0 flex-1 truncate text-[12px] text-dq-warning">
                        {t('未归属', 'Unassigned')}
                      </span>
                      <DQIconButton
                        disabled={(parseBackfillAmount(optDraft.unassigned) ?? 0) <= 0}
                        onClick={() => onChange(draftStepUnassigned(draft, row.id, -step))}
                      >
                        <Minus className="h-3 w-3" />
                      </DQIconButton>
                      <DQInput
                        type="text"
                        inputMode="numeric"
                        value={optDraft.unassigned}
                        onChange={(e) => onChange(draftSetUnassigned(draft, row.id, e.target.value))}
                        onKeyDown={(e) => {
                          if (e.key === 'Enter' && rowValid) setEditingProgress(false)
                        }}
                        className="dq-tabular !w-[56px] !py-1 text-center text-[12px]"
                      />
                      <DQIconButton onClick={() => onChange(draftStepUnassigned(draft, row.id, step))}>
                        <Plus className="h-3 w-3" />
                      </DQIconButton>
                    </div>
                  )}
                </div>
              ) : (
                <div className="flex items-center gap-2">
                  <DQIconButton
                    disabled={completed <= 0}
                    onClick={() => onChange(draftStepTask(draft, row, -step))}
                  >
                    <Minus className="h-3.5 w-3.5" />
                  </DQIconButton>
                  <DQInput
                    autoFocus
                    type="text"
                    inputMode="numeric"
                    value={draft.inputs[row.id] ?? ''}
                    onChange={(e) => onChange(draftSetTask(draft, row, e.target.value))}
                    onKeyDown={(e) => {
                      if (e.key === 'Enter' && rowValid) setEditingProgress(false)
                    }}
                    placeholder="0"
                    className="dq-tabular !w-[72px] !py-1 text-center text-[12.5px]"
                  />
                  <DQIconButton onClick={() => onChange(draftStepTask(draft, row, step))}>
                    <Plus className="h-3.5 w-3.5" />
                  </DQIconButton>
                  <div className="flex-1" />
                  {completed < totalTarget && (
                    <DQButton onClick={() => onChange(draftSetTask(draft, row, String(totalTarget)))}>
                      {t('补齐', 'Fill')}
                    </DQButton>
                  )}
                  {totalGoal !== null && completed < totalGoal && (
                    <DQButton onClick={() => onChange(draftSetTask(draft, row, String(totalGoal)))}>
                      {t(`目标 ${totalGoal}`, `Goal ${totalGoal}`)}
                    </DQButton>
                  )}
                </div>
              )}

              {!rowValid && (
                <FieldError message={t('请输入 0–1000000 的整数', 'Enter an integer from 0 to 1,000,000')} />
              )}

              <div className="flex justify-end">
                <DQButton prominent disabled={!rowValid} onClick={() => setEditingProgress(false)}>
                  {t('完成', 'Done')}
                </DQButton>
              </div>
            </div>
          </AnchoredPopover>
        </div>

        <div className="flex shrink-0 items-center gap-1.5 sm:contents">
          {/* Quick -step on hover/mobile when completed > 0 + Quick-add button (+1 / +5 min) */}
          <div className="flex shrink-0 items-center gap-1">
            <button
              type="button"
              disabled={completed <= 0}
              aria-hidden={completed <= 0}
              tabIndex={completed > 0 ? undefined : -1}
              onClick={() => onChange(draftStepTask(draft, row, -step))}
              title={t(`撤回 ${step} ${unit}`, `Undo ${step} ${unit}`)}
              aria-label={t(`减少 ${step}`, `Decrease by ${step}`)}
              className={`flex h-[28px] w-[24px] shrink-0 items-center justify-center rounded-[7px] border border-dq-line bg-dq-surface text-dq-secondary transition-all duration-120 hover:border-dq-accent/40 hover:bg-dq-hover hover:text-dq-ink active:scale-[0.92] cursor-pointer ${completed > 0 ? 'sm:opacity-0 sm:group-hover:opacity-100 sm:focus-visible:opacity-100' : 'invisible'}`}
            >
              <Minus className="h-3 w-3 stroke-[2.4]" />
            </button>
            <button
              type="button"
              onClick={(e) => {
                if (e.altKey) {
                  if (completed <= 0) return
                  onChange(draftStepTask(draft, row, -step))
                  return
                }
                onChange(draftStepTask(draft, row, step))
              }}
              title={t('快速增加完成量（按住 ⌥ 点击减量）', 'Quickly add progress (Alt-click to undo)')}
              className="dq-tabular inline-flex h-[28px] min-w-[46px] shrink-0 items-center justify-center rounded-[7px] border border-[color-mix(in_srgb,var(--dq-accent)_28%,transparent)] bg-dq-soft px-2.5 text-[12px] font-semibold text-dq-accent transition-all duration-100 hover:bg-dq-accent hover:text-white active:scale-[0.96] cursor-pointer"
            >
              {quickAddLabel}
            </button>
          </div>

          {/* Note Button + Overflow Menu */}
          <div className="flex shrink-0 items-center">
            <div ref={noteRef} className="relative">
              <DQIconButton
                active={hasNote}
                onClick={() => setEditingNote((v) => !v)}
                title={hasNote ? t('编辑当天备注', 'Edit day note') : t('添加当天备注', 'Add day note')}
              >
                {hasNote ? <StickyNote className="h-3.5 w-3.5" /> : <FilePenLine className="h-3.5 w-3.5" />}
              </DQIconButton>
              <AnchoredPopover open={editingNote} anchorRef={noteRef} onClose={() => setEditingNote(false)} align="right" minWidth={280}>
                <div className="w-[280px] space-y-2.5 rounded-[11px] border border-dq-line bg-dq-surface p-3.5 shadow-2xl">
                  <div className="text-[13px] font-semibold text-dq-ink">{t('当天备注', 'Day note')}</div>
                  <textarea
                    autoFocus
                    rows={4}
                    maxLength={10_000}
                    value={draft.notes[row.id] ?? ''}
                    onChange={(e) =>
                      onChange({ ...draft, dirty: true, notes: { ...draft.notes, [row.id]: e.target.value } })
                    }
                    placeholder={t('记录当天学习内容…', 'Notes for this day…')}
                    className="dq-input resize-y text-[12.5px]"
                  />
                  <div className="flex justify-end">
                    <DQButton prominent onClick={() => setEditingNote(false)}>
                      {t('完成', 'Done')}
                    </DQButton>
                  </div>
                </div>
              </AnchoredPopover>
            </div>

            <div ref={menuRef} className="relative">
              <DQIconButton onClick={() => setMenuOpen((v) => !v)} title={t('更多操作', 'More actions')}>
                <MoreHorizontal className="h-3.5 w-3.5" />
              </DQIconButton>
              <AnchoredPopover open={menuOpen} anchorRef={menuRef} onClose={() => setMenuOpen(false)} align="right" minWidth={164}>
                <div className="w-[164px] rounded-[9px] border border-dq-line bg-dq-surface p-1 shadow-xl">
                  <button
                    type="button"
                    disabled={completed === 0}
                    onClick={() => {
                      onChange(draftStepTask(draft, row, -step))
                      setMenuOpen(false)
                    }}
                    className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 text-left text-[12px] text-dq-ink hover:bg-dq-hover disabled:opacity-40 cursor-pointer"
                  >
                    <MinusCircle className="h-3.5 w-3.5 text-dq-secondary" />
                    <span>{t(`撤回 ${step} ${unit}`, `Undo ${step} ${unit}`)}</span>
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      setMenuOpen(false)
                      setEditingProgress(true)
                    }}
                    className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 text-left text-[12px] text-dq-ink hover:bg-dq-hover cursor-pointer"
                  >
                    <Hash className="h-3.5 w-3.5 text-dq-secondary" />
                    <span>{t('输入具体完成量…', 'Enter exact amount…')}</span>
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      setMenuOpen(false)
                      setEditingNote(true)
                    }}
                    className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 text-left text-[12px] text-dq-ink hover:bg-dq-hover cursor-pointer"
                  >
                    <StickyNote className="h-3.5 w-3.5 text-dq-secondary" />
                    <span>{t('学习备注…', 'Learning note…')}</span>
                  </button>
                </div>
              </AnchoredPopover>
            </div>
          </div>
        </div>
      </div>
    </div>
  )
}
