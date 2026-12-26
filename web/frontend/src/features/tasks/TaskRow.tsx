import { useRef, useState } from 'react'
import { useSortable } from '@dnd-kit/sortable'
import { CSS } from '@dnd-kit/utilities'
import {
  ArrowDown,
  ArrowDownRight,
  ArrowDownToLine,
  ArrowUp,
  ArrowUpRight,
  ArrowUpToLine,
  BarChart3,
  Calendar,
  Check,
  ChevronRight,
  Crosshair,
  FastForward,
  FilePenLine,
  Folder,
  GitMerge,
  GripVertical,
  Minus,
  MinusCircle,
  MoreHorizontal,
  PauseCircle,
  Pencil,
  Repeat,
  Star,
  StickyNote,
  Trash2,
} from 'lucide-react'
import { DQButton, DQDialog, DQIconButton, ProgressBar } from '@/components/dq'
import { AnchoredPopover } from '@/components/dq/AnchoredPopover'
import { LinkifiedText } from '@/lib/linkify'
import { quotaApi } from '@/lib/quotaApi'
import { appleTimeToDate, formatUnitLabel, type TaskView, type WorkspaceSnapshot } from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'
import { ProgressPopover, TaskOptionAccumulatedStrip, TaskOptionsBar } from './TaskRowWidgets'

interface TaskRowProps {
  task: TaskView
  isOffPhase?: boolean
  sortable?: boolean
  visibleIds: string[]
  onMoveOrder: (id: string, dir: 'up' | 'down' | 'top' | 'bottom') => void
}

export function TaskRow({
  task,
  isOffPhase = false,
  sortable = false,
  visibleIds,
  onMoveOrder,
}: TaskRowProps) {
  const workspace = useQuotaStore((s) => s.workspace)
  const run = useQuotaStore((s) => s.run)
  const setSheet = useQuotaStore((s) => s.setSheet)
  const language = useAppStore((s) => s.language)
  const t = useT()

  const [editingProgress, setEditingProgress] = useState(false)
  const [menuOpen, setMenuOpen] = useState(false)
  const [moveMenuOpen, setMoveMenuOpen] = useState(false)
  const [confirmDelete, setConfirmDelete] = useState(false)
  const menuRef = useRef<HTMLDivElement>(null)
  const popoverRef = useRef<HTMLDivElement>(null)

  const { attributes, listeners, setNodeRef, transform, transition, isDragging } = useSortable({
    id: task.id,
    disabled: !sortable,
  })

  const unit = formatUnitLabel(task.unit, task.countUnit, language)
  const step = task.unit === 'minutes' ? 5 : 1
  const catName =
    workspace?.categories.find((c) => c.id === task.categoryID)?.name ?? t('未分类', 'Uncategorized')
  const assignedPhaseNames = (task.phaseIDs ?? [])
    .map((pid) => workspace?.phases.find((p) => p.id === pid)?.name)
    .filter(Boolean)
    .join(' / ')
  const hasNote = Boolean(task.todayNote?.content?.trim())
  const isSubdued = isOffPhase && task.completed === 0
  const barTint = isSubdued
    ? 'var(--dq-secondary)'
    : task.goalMet
      ? 'var(--dq-success)'
      : 'var(--dq-accent)'

  const totals = task.accumulatedWork.totalsByUnit ?? []
  const accumulatedLabel =
    totals.length > 0
      ? totals.map((x) => `${x.total} ${formatUnitLabel(x.unit, x.countUnit, language)}`).join(' · ')
      : `0 ${unit}`

  const hasOptionsSection =
    (task.options ?? []).length > 0 ||
    (task.accumulatedWork.optionBreakdowns ?? []).some((b) => (b.items ?? []).some((i) => i.total > 0))
  const optionProgress = (task.options ?? [])
    .map((o) => ({ title: o.title, count: task.optionCompleted?.[o.id] ?? 0 }))
    .filter((o) => o.count > 0)
  const selectedOpt = (task.options ?? []).find((o) => o.id === task.selectedOptionID) ?? task.options?.[0]

  const otherActiveTasks = (workspace?.tasks ?? []).filter((other) => other.id !== task.id)
  const idxInVisible = visibleIds.indexOf(task.id)
  const quickAddLabel = task.unit === 'count' ? '+1' : t('+5 分钟', '+5 min')

  const applyOptimisticDelta = (ws: WorkspaceSnapshot, delta: number): WorkspaceSnapshot => ({
    ...ws,
    tasks: ws.tasks.map((item) => {
      if (item.id !== task.id) return item
      const nextCompleted = Math.max(0, Math.min(1_000_000, item.completed + delta))
      const nextDone = item.totalTarget > 0 ? nextCompleted >= item.totalTarget : item.isDone
      const nextProg = item.totalTarget > 0 ? Math.min(1, nextCompleted / item.totalTarget) : nextCompleted > 0 ? 1 : 0
      const nextGoalMet = item.totalGoalTarget != null ? nextCompleted >= item.totalGoalTarget : false
      let nextOpts = item.optionCompleted
      if ((item.options ?? []).length > 0 && selectedOpt) {
        const curMap = { ...(item.optionCompleted ?? {}) }
        const curVal = curMap[selectedOpt.id] ?? 0
        const nextVal = Math.max(0, curVal + delta)
        if (nextVal > 0) curMap[selectedOpt.id] = nextVal
        else delete curMap[selectedOpt.id]
        nextOpts = Object.keys(curMap).length > 0 ? curMap : undefined
      }
      return {
        ...item,
        completed: nextCompleted,
        isDone: nextDone,
        progress: nextProg,
        goalMet: nextGoalMet,
        optionCompleted: nextOpts,
      }
    }),
  })

  const handleToggleComplete = () => {
    if (task.isDone) {
      const prevCompleted = task.completed
      const prevOpts = task.optionCompleted ? { ...task.optionCompleted } : null
      const hasOptMap = Boolean(prevOpts && Object.keys(prevOpts).length > 0 && (task.options ?? []).length > 0)
      void run(
        () => quotaApi.toggleComplete(task.id),
        t(`已清除「${task.title}」今日进度`, `Cleared progress for "${task.title}"`),
        {
          queueKey: task.id,
          toastAction: {
            label: t('撤销', 'Undo'),
            onClick: () => {
              if (hasOptMap && prevOpts) {
                void run(() => quotaApi.setOptionProgress(task.id, prevOpts), t('已恢复进度', 'Progress restored'), { queueKey: task.id })
              } else {
                void run(() => quotaApi.setProgress(task.id, prevCompleted), t('已恢复进度', 'Progress restored'), { queueKey: task.id })
              }
            },
          },
        },
      )
    } else {
      void run(() => quotaApi.toggleComplete(task.id), undefined, { queueKey: task.id })
    }
  }

  // Partial progress gauge ring math inside 20x20 checkbox (radius 6.5, padding 3px)
  const ringR = 6.2
  const ringCirc = 2 * Math.PI * ringR
  const ringOffset = ringCirc * (1 - Math.min(1, Math.max(0, task.progress)))

  return (
    <>
      <div
        ref={setNodeRef}
        style={{
          transform: CSS.Transform.toString(transform),
          transition,
          opacity: isDragging ? 0.65 : isSubdued ? 0.82 : 1,
        }}
        className={[
          'group relative flex flex-col gap-2 rounded-[12px] px-3 py-2.5 sm:flex-row sm:items-center sm:gap-3 sm:px-[14px] transition-all duration-150',
          isOffPhase
            ? 'min-h-[54px] sm:py-[4px] border border-dashed border-dq-line bg-dq-surface/55 hover:border-solid hover:border-[color-mix(in_srgb,var(--dq-accent)_38%,transparent)] hover:bg-dq-surface/92'
            : task.isDone
              ? 'min-h-[62px] sm:py-[6px] border border-dq-line/80 bg-dq-surface/75 shadow-[var(--dq-card-shadow)] hover:border-[color-mix(in_srgb,var(--dq-accent)_38%,transparent)] hover:bg-dq-surface'
              : 'min-h-[62px] sm:py-[6px] border border-dq-line bg-dq-surface shadow-[var(--dq-card-shadow)] hover:border-[color-mix(in_srgb,var(--dq-accent)_38%,transparent)] hover:shadow-[0_2px_8px_rgba(0,0,0,0.08)]',
        ].join(' ')}
      >
        {/* Left 3px accent edge marking completed rows */}
        {task.isDone && (
          <span
            className="absolute left-[1px] top-[14px] bottom-[14px] w-[3px] rounded-full"
            style={{ backgroundColor: barTint }}
          />
        )}

        {sortable && (
          <button
            type="button"
            {...attributes}
            {...listeners}
            aria-label={t('拖动排序', 'Drag to reorder')}
            className="hidden sm:flex -ml-2 h-6 w-3.5 shrink-0 items-center justify-center text-dq-secondary/45 opacity-0 transition-opacity group-hover:opacity-100 cursor-grab active:cursor-grabbing"
          >
            <GripVertical className="h-3.5 w-3.5" />
          </button>
        )}

        {/* Row 1 on mobile (sm:contents restores exact desktop horizontal flow) */}
        <div className="flex min-w-0 items-start gap-2.5 sm:contents">
        {/* Exact macOS 20x20 Checkbox with inner partial-progress gauge arc */}
        <button
          type="button"
          disabled={!task.isActionable}
          onClick={handleToggleComplete}
          title={task.isDone ? t('撤销完成', 'Mark incomplete') : t('一键完成', 'Mark complete')}
          className="relative flex h-[28px] w-[28px] -mx-1 shrink-0 items-center justify-center cursor-pointer disabled:opacity-40"
        >
          <span
            className="relative flex h-[20px] w-[20px] items-center justify-center rounded-full border-[1.5px] transition-colors"
            style={{
              borderColor: task.isDone
                ? barTint
                : 'color-mix(in srgb, var(--dq-secondary) 48%, transparent)',
              backgroundColor: task.isDone ? barTint : 'transparent',
            }}
          >
            {task.isDone ? (
              <Check className="h-[11px] w-[11px] text-white stroke-[3]" />
            ) : task.progress > 0 ? (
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

        {/* Title & Compact Metadata Line */}
        <div className="min-w-0 flex-1 space-y-[5px]">
          <div className="flex items-center gap-1.5">
            <button
              type="button"
              onClick={() => setSheet({ kind: 'editTask', taskId: task.id })}
              title={t(`编辑待办：${task.title}`, `Edit task: ${task.title}`)}
              className={[
                'truncate text-left cursor-pointer hover:underline',
                isOffPhase ? 'text-[13px] font-medium' : 'text-[14px] font-semibold',
                task.isDone || isSubdued ? 'text-dq-secondary' : 'text-dq-ink',
                task.isDone ? 'line-through decoration-dq-secondary/50' : '',
              ].join(' ')}
            >
              {task.title}
            </button>
            {task.goalMet && (
              <Star
                className="h-3.5 w-3.5 shrink-0 fill-dq-success text-dq-success"
                aria-label={t('已达成目标量', 'Goal reached')}
              />
            )}
          </div>

          <div className="flex flex-wrap items-center gap-x-1.5 gap-y-0.5 text-[11px] text-dq-secondary">
            <span className="inline-flex items-center gap-[3px]">
              <Folder className="h-[10px] w-[10px]" />
              {catName}
            </span>
            <span>·</span>
            <span className="inline-flex items-center gap-[3px]">
              {task.daily ? <Repeat className="h-[10px] w-[10px]" /> : <Calendar className="h-[10px] w-[10px]" />}
              {task.daily
                ? t('每天', 'Daily')
                : appleTimeToDate(task.scheduledDate).toLocaleDateString(language === 'en' ? 'en-US' : 'zh-CN', {
                    month: 'short',
                    day: 'numeric',
                  })}
            </span>
            {!task.isActionable && !task.daily && (
              <span className="rounded-full border border-dq-line/80 bg-dq-canvas px-[5px] py-[1px] text-[10.5px]">
                {t('未到计划日期', 'Scheduled later')}
              </span>
            )}
            {isOffPhase ? (
              <span className="rounded-full bg-dq-soft/80 px-[5px] py-[1px] text-[10.5px]">
                {assignedPhaseNames
                  ? t(`${assignedPhaseNames} · 免结转`, `${assignedPhaseNames} · No carryover`)
                  : t('其他阶段 · 免结转', 'Other phase · No carryover')}
              </span>
            ) : !task.isRequired ? (
              <span className="rounded-full border border-dq-line/80 bg-dq-canvas px-[5px] py-[1px] text-[10.5px]">
                {t('按需完成', 'Optional')}
              </span>
            ) : null}
            {task.carryOver > 0 && (
              <span className="dq-tabular rounded-full bg-dq-soft px-[5px] py-[1px] text-dq-accent">
                {t(`结转 +${task.carryOver} ${unit}`, `+${task.carryOver} ${unit} carried`)}
              </span>
            )}
            {(task.activeAdvance ?? 0) > 0 && (
              <span className="dq-tabular inline-flex items-center gap-0.5 text-dq-success">
                <ArrowDownRight className="h-3 w-3" />
                {t(`昨日预付 ${task.activeAdvance} ${unit}`, `Prepaid ${task.activeAdvance} ${unit}`)}
              </span>
            )}
            {(task.advanceSent ?? 0) > 0 && (
              <span className="dq-tabular inline-flex items-center gap-0.5 text-dq-success">
                <ArrowUpRight className="h-3 w-3" />
                {t(`明日预付 ${task.advanceSent} ${unit}`, `Tomorrow +${task.advanceSent} ${unit}`)}
              </span>
            )}
            {optionProgress.length > 0 && (
              <span className="dq-tabular rounded-full bg-dq-soft px-[5px] py-[1px] text-dq-accent">
                {optionProgress.map((o) => `${o.title} ${o.count}`).join(' · ')}
              </span>
            )}
          </div>

          {hasNote && task.todayNote && (
            <p className="line-clamp-2 text-[11.5px] leading-snug text-dq-secondary/90">
              <LinkifiedText text={task.todayNote.content} />
            </p>
          )}
        </div>
        </div>

        {/* Inline Option Dropdown + Colored-Dot Accumulated Strip (visible on mobile too) */}
        {hasOptionsSection && (
          <div className="flex flex-wrap items-center justify-between gap-1.5 pl-[30px] sm:pl-0 sm:shrink-0 sm:flex-col sm:items-end sm:gap-1">
            {(task.options ?? []).length > 0 && <TaskOptionsBar task={task} />}
            <TaskOptionAccumulatedStrip
              task={task}
              onOpenOverview={() => setSheet({ kind: 'taskWork', taskId: task.id })}
              onOpenAllocate={() => setSheet({ kind: 'taskWork', taskId: task.id, focus: 'allocate' })}
            />
          </div>
        )}

        {/* Row 2 on mobile: Progress + QuickAdd + Actions (sm:contents restores exact desktop flow) */}
        <div className="flex items-center justify-between gap-2 pl-[30px] sm:contents">
        {/* Exact 4-Line Progress Column (110px wide) + Rich Popover */}
        <div ref={popoverRef} className="relative flex min-w-[110px] sm:w-[110px] shrink-0 flex-col items-start sm:items-end gap-[2px]">
          <button
            type="button"
            disabled={!task.isActionable}
            onClick={() => setEditingProgress((v) => !v)}
            title={t('点击输入完成量', 'Click to enter progress')}
            className="dq-tabular -ml-[7px] sm:ml-0 sm:-mr-[7px] rounded-[6px] px-[7px] py-[2px] text-left sm:text-right transition-colors hover:bg-dq-hover cursor-pointer disabled:opacity-45"
          >
            <span className="text-[13px] font-semibold text-dq-ink">{task.completed}</span>
            <span className="text-[11px] text-dq-secondary">
              {' / '}
              {task.isActionable ? task.totalTarget : task.target} {unit}
            </span>
          </button>

          <ProgressBar value={task.progress} tint={barTint} />

          <button
            type="button"
            onClick={() => setSheet({ kind: 'taskWork', taskId: task.id })}
            title={t('查看累积工作量明细', 'View accumulated work details')}
            className="dq-tabular w-full truncate text-left sm:text-right text-[10px] font-medium text-dq-secondary hover:text-dq-ink cursor-pointer"
          >
            {t('累计', 'Total')} {accumulatedLabel}
          </button>

          {task.recommendedTarget != null && (
            <div
              className={`dq-tabular inline-flex items-center gap-[3px] text-[10px] font-medium ${
                task.goalMet ? 'text-dq-success' : 'text-dq-secondary'
              }`}
            >
              <Crosshair className="h-[9.5px] w-[9.5px]" />
              <span>
                {t('目标', 'Goal')} {task.isActionable ? (task.totalGoalTarget ?? task.recommendedTarget) : task.recommendedTarget} {unit}
              </span>
            </div>
          )}

          {editingProgress && (
            <ProgressPopover task={task} anchorRef={popoverRef} onClose={() => setEditingProgress(false)} />
          )}
        </div>

        <div className="flex shrink-0 items-center gap-1.5 sm:contents">
        {/* Quick -step on hover/mobile when completed > 0 + Signature QuickAddButton */}
        <div className="flex shrink-0 items-center gap-1">
          {task.isActionable && (
            <button
              type="button"
              disabled={task.completed <= 0}
              aria-hidden={task.completed <= 0}
              tabIndex={task.completed > 0 ? undefined : -1}
              onClick={() =>
                void run(() => quotaApi.adjustProgress(task.id, -step), undefined, {
                  queueKey: task.id,
                  optimistic: (ws) => applyOptimisticDelta(ws, -step),
                })
              }
              title={
                selectedOpt
                  ? t(`减 ${step} ${unit}（${selectedOpt.title}）`, `-${step} ${unit} (${selectedOpt.title})`)
                  : t(`减 ${step} ${unit}`, `-${step} ${unit}`)
              }
              aria-label={t(`减少 ${step}`, `Decrease by ${step}`)}
              className={`flex h-[28px] w-[24px] shrink-0 items-center justify-center rounded-[7px] border border-dq-line bg-dq-surface text-dq-secondary transition-all duration-120 hover:border-dq-accent/40 hover:bg-dq-hover hover:text-dq-ink active:scale-[0.92] cursor-pointer ${task.completed > 0 ? 'sm:opacity-0 sm:group-hover:opacity-100 sm:focus-visible:opacity-100' : 'invisible'}`}
            >
              <Minus className="h-3 w-3 stroke-[2.4]" />
            </button>
          )}
          <button
            type="button"
            disabled={!task.isActionable}
            onClick={(e) => {
              if (e.altKey) {
                if (task.completed <= 0) return
                void run(() => quotaApi.adjustProgress(task.id, -step), undefined, {
                  queueKey: task.id,
                  optimistic: (ws) => applyOptimisticDelta(ws, -step),
                })
                return
              }
              void run(() => quotaApi.incrementTask(task.id), undefined, {
                queueKey: task.id,
                optimistic: (ws) => applyOptimisticDelta(ws, step),
              })
            }}
            title={
              selectedOpt
                ? t(`${quickAddLabel} → ${selectedOpt.title}（按住 ⌥ 点击减量）`, `${quickAddLabel} → ${selectedOpt.title} (Alt-click to undo)`)
                : t('快速增加完成量（按住 ⌥ 点击减量）', 'Quickly add progress (Alt-click to undo)')
            }
            className="dq-tabular flex h-[30px] w-[58px] shrink-0 items-center justify-center rounded-[8px] bg-dq-soft text-[11px] font-semibold text-dq-accent transition-all duration-120 hover:bg-dq-accent hover:text-white active:scale-[0.92] cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed"
          >
            {quickAddLabel}
          </button>
        </div>

        {/* Note & Ellipsis Actions */}
        <div className="flex shrink-0 items-center gap-0">
          <DQIconButton
            active={hasNote}
            onClick={() => setSheet({ kind: 'taskNote', taskId: task.id })}
            title={
              hasNote && task.todayNote
                ? task.todayNote.content.slice(0, 120)
                : t('添加学习备注', 'Add a learning note')
            }
          >
            {hasNote ? <StickyNote className="h-[13px] w-[13px]" /> : <FilePenLine className="h-[13px] w-[13px]" />}
          </DQIconButton>

          <div ref={menuRef} className="relative">
            <DQIconButton
              onClick={() => {
                setMoveMenuOpen(false)
                setMenuOpen((v) => !v)
              }}
              title={t('更多操作', 'More actions')}
              aria-label={t('更多操作', 'More actions')}
            >
              <MoreHorizontal className="h-3.5 w-3.5" />
            </DQIconButton>

            <AnchoredPopover
              open={menuOpen}
              anchorRef={menuRef}
              onClose={() => {
                setMenuOpen(false)
                setMoveMenuOpen(false)
              }}
              align="right"
              minWidth={196}
            >
              <div className="w-[200px] rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] shadow-xl">
                <MenuBtn
                  icon={<Pencil className="h-3.5 w-3.5" />}
                  label={t('编辑待办', 'Edit task')}
                  onClick={() => {
                    setMenuOpen(false)
                    setSheet({ kind: 'editTask', taskId: task.id })
                  }}
                />
                <MenuBtn
                  icon={<BarChart3 className="h-3.5 w-3.5" />}
                  label={t('累积工作量…', 'Accumulated work…')}
                  onClick={() => {
                    setMenuOpen(false)
                    setSheet({ kind: 'taskWork', taskId: task.id })
                  }}
                />
                <MenuBtn
                  icon={<StickyNote className="h-3.5 w-3.5" />}
                  label={t('学习备注…', 'Learning note…')}
                  onClick={() => {
                    setMenuOpen(false)
                    setSheet({ kind: 'taskNote', taskId: task.id })
                  }}
                />
                {task.isActionable && (
                  <MenuBtn
                    icon={<MinusCircle className="h-3.5 w-3.5" />}
                    label={t(`撤回 ${step} ${unit}`, `Undo ${step} ${unit}`)}
                    disabled={task.completed === 0}
                    onClick={() => {
                      setMenuOpen(false)
                      void run(() => quotaApi.adjustProgress(task.id, -step), undefined, {
                        queueKey: task.id,
                        optimistic: (ws) => applyOptimisticDelta(ws, -step),
                      })
                    }}
                  />
                )}
                {task.daily && (
                  <MenuBtn
                    icon={<FastForward className="h-3.5 w-3.5 text-dq-success" />}
                    label={
                      task.advanceLimit > 0
                        ? t(`延顺到明天… (可转 ${task.advanceLimit})`, `Advance… (${task.advanceLimit})`)
                        : t('延顺到明天…', 'Advance to tomorrow…')
                    }
                    disabled={task.advanceLimit === 0}
                    onClick={() => {
                      setMenuOpen(false)
                      setSheet({ kind: 'advanceTask', taskId: task.id })
                    }}
                  />
                )}
                {task.daily && (
                  <MenuBtn
                    icon={<PauseCircle className="h-3.5 w-3.5" />}
                    label={t('结束重复待办…', 'Stop recurring task…')}
                    onClick={() => {
                      setMenuOpen(false)
                      setSheet({ kind: 'stopTask', taskId: task.id })
                    }}
                  />
                )}
                {otherActiveTasks.length > 0 && (
                  <MenuBtn
                    icon={<GitMerge className="h-3.5 w-3.5" />}
                    label={t('合并待办…', 'Merge task…')}
                    onClick={() => {
                      setMenuOpen(false)
                      setSheet({ kind: 'mergeTasks', primaryId: task.id, secondaryId: otherActiveTasks[0].id })
                    }}
                  />
                )}
                {(workspace?.categories ?? []).length > 0 && (
                  <div className="my-1 border-t border-dq-line pt-1">
                    <button
                      type="button"
                      onClick={() => setMoveMenuOpen((v) => !v)}
                      className="flex w-full items-center justify-between gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-[12px] text-dq-ink hover:bg-dq-hover cursor-pointer"
                    >
                      <span className="inline-flex items-center gap-2">
                        <Folder className="h-3.5 w-3.5 text-dq-secondary" />
                        <span>{t('移动到集合', 'Move to collection')}</span>
                      </span>
                      <ChevronRight
                        className={`h-3.5 w-3.5 text-dq-secondary transition-transform ${moveMenuOpen ? 'rotate-90' : ''}`}
                      />
                    </button>
                    {moveMenuOpen && (
                      <div className="mt-0.5 max-h-[160px] overflow-y-auto pl-2">
                        {[
                          { id: null as string | null, name: t('未分类', 'Uncategorized') },
                          ...(workspace?.categories ?? []).map((c) => ({ id: c.id as string | null, name: c.name })),
                        ].map((cat) => {
                          const active = (task.categoryID ?? null) === cat.id
                          return (
                            <MenuBtn
                              key={cat.id ?? '__none__'}
                              icon={<Folder className="h-3 w-3" />}
                              label={active ? `${cat.name} ✓` : cat.name}
                              disabled={active}
                              onClick={() => {
                                setMenuOpen(false)
                                setMoveMenuOpen(false)
                                void run(() =>
                                  quotaApi.updateTask(task.id, {
                                    title: task.title,
                                    categoryID: cat.id,
                                    unit: task.unit,
                                    countUnit: task.countUnit,
                                    target: task.target,
                                    goalTarget: task.recommendedTarget,
                                    daily: task.daily,
                                    completionRequired: task.isRequired,
                                    options: task.options,
                                    phaseIDs: task.phaseIDs,
                                  }),
                                )
                              }}
                            />
                          )
                        })}
                      </div>
                    )}
                  </div>
                )}
                {visibleIds.length > 1 && idxInVisible >= 0 && (
                  <>
                    <div className="my-1 h-px bg-dq-line" />
                    <MenuBtn
                      icon={<ArrowUp className="h-3.5 w-3.5" />}
                      label={t('上移', 'Move up')}
                      disabled={idxInVisible === 0}
                      onClick={() => {
                        setMenuOpen(false)
                        onMoveOrder(task.id, 'up')
                      }}
                    />
                    <MenuBtn
                      icon={<ArrowDown className="h-3.5 w-3.5" />}
                      label={t('下移', 'Move down')}
                      disabled={idxInVisible === visibleIds.length - 1}
                      onClick={() => {
                        setMenuOpen(false)
                        onMoveOrder(task.id, 'down')
                      }}
                    />
                    <MenuBtn
                      icon={<ArrowUpToLine className="h-3.5 w-3.5" />}
                      label={t('置顶', 'Move to top')}
                      disabled={idxInVisible === 0}
                      onClick={() => {
                        setMenuOpen(false)
                        onMoveOrder(task.id, 'top')
                      }}
                    />
                    <MenuBtn
                      icon={<ArrowDownToLine className="h-3.5 w-3.5" />}
                      label={t('置底', 'Move to bottom')}
                      disabled={idxInVisible === visibleIds.length - 1}
                      onClick={() => {
                        setMenuOpen(false)
                        onMoveOrder(task.id, 'bottom')
                      }}
                    />
                  </>
                )}
                <div className="my-1 h-px bg-dq-line" />
                <MenuBtn
                  icon={<Trash2 className="h-3.5 w-3.5" />}
                  label={t('删除待办', 'Delete task')}
                  destructive
                  onClick={() => {
                    setMenuOpen(false)
                    setConfirmDelete(true)
                  }}
                />
              </div>
            </AnchoredPopover>
          </div>
        </div>
        </div>
        </div>
      </div>

      <DQDialog
        open={confirmDelete}
        title={t(`删除「${task.title}」？`, `Delete "${task.title}"?`)}
        onClose={() => setConfirmDelete(false)}
        width={380}
        footer={
          <>
            <DQButton onClick={() => setConfirmDelete(false)}>{t('取消', 'Cancel')}</DQButton>
            <DQButton
              prominent
              destructive
              onClick={async () => {
                setConfirmDelete(false)
                await run(() => quotaApi.deleteTask(task.id), t('已删除待办', 'Task deleted'))
              }}
            >
              {t('删除', 'Delete')}
            </DQButton>
          </>
        }
      >
        <p className="text-[13px] text-dq-secondary">
          {t('该操作无法撤销，历史记录会保留。', "This can't be undone. Past history is kept.")}
        </p>
      </DQDialog>
    </>
  )
}

function MenuBtn({
  icon,
  label,
  onClick,
  destructive = false,
  disabled = false,
}: {
  icon: React.ReactNode
  label: string
  onClick: () => void
  destructive?: boolean
  disabled?: boolean
}) {
  return (
    <button
      type="button"
      disabled={disabled}
      onClick={onClick}
      className={[
        'flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left transition-colors cursor-pointer disabled:opacity-40 disabled:cursor-not-allowed',
        destructive ? 'text-dq-danger hover:bg-dq-hover' : 'text-dq-ink hover:bg-dq-hover',
      ].join(' ')}
    >
      <span className="shrink-0 opacity-80">{icon}</span>
      <span className="truncate">{label}</span>
    </button>
  )
}
