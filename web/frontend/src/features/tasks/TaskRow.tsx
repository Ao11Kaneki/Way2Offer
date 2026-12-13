import { useEffect, useRef, useState } from 'react'
import { useSortable } from '@dnd-kit/sortable'
import { CSS } from '@dnd-kit/utilities'
import {
  ArrowDown,
  ArrowDownRight,
  ArrowUp,
  ArrowUpRight,
  ArrowUpToLine,
  ArrowDownToLine,
  BarChart3,
  Calendar,
  Check,
  FastForward,
  FilePenLine,
  Folder,
  GitMerge,
  GripVertical,
  MoreHorizontal,
  PauseCircle,
  Pencil,
  Plus,
  Repeat,
  Star,
  StickyNote,
  Trash2,
} from 'lucide-react'
import { DQIconButton, ProgressBar } from '@/components/dq'
import { quotaApi } from '@/lib/quotaApi'
import { appleTimeToDate, formatUnitLabel, type TaskView } from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'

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
  const [progressInput, setProgressInput] = useState('')
  const [menuOpen, setMenuOpen] = useState(false)
  const menuRef = useRef<HTMLDivElement>(null)

  const { attributes, listeners, setNodeRef, transform, transition, isDragging } = useSortable({
    id: task.id,
    disabled: !sortable,
  })

  useEffect(() => {
    if (!menuOpen) return
    const onDoc = (e: MouseEvent) => {
      if (menuRef.current && !menuRef.current.contains(e.target as Node)) setMenuOpen(false)
    }
    document.addEventListener('mousedown', onDoc)
    return () => document.removeEventListener('mousedown', onDoc)
  }, [menuOpen])

  const unit = formatUnitLabel(task.unit, task.countUnit, language)
  const step = task.unit === 'minutes' ? 5 : 1
  const catName =
    workspace?.categories.find((c) => c.id === task.categoryID)?.name ?? t('未分类', 'Uncategorized')
  const assignedPhaseNames = (task.phaseIDs ?? [])
    .map((pid) => workspace?.phases.find((p) => p.id === pid)?.name)
    .filter(Boolean)
    .join(' / ')
  const hasNote = Boolean(task.todayNote)
  const isSubdued = isOffPhase && task.completed === 0
  const barTint = isSubdued
    ? 'var(--dq-secondary)'
    : task.goalMet
      ? 'var(--dq-success)'
      : 'var(--dq-accent)'

  const selectedOption =
    task.options?.find((o) => o.id === task.selectedOptionID) ?? task.options?.[0] ?? null
  const optionProgress = (task.options ?? [])
    .map((o) => ({ title: o.title, count: task.optionCompleted?.[o.id] ?? 0 }))
    .filter((o) => o.count > 0)

  const otherActiveTasks = (workspace?.tasks ?? []).filter((other) => other.id !== task.id)
  const idxInVisible = visibleIds.indexOf(task.id)

  const commitProgress = async () => {
    setEditingProgress(false)
    const parsed = parseInt(progressInput.trim(), 10)
    if (!Number.isNaN(parsed) && parsed >= 0) {
      await run(() => quotaApi.setProgress(task.id, parsed))
    }
  }

  return (
    <div
      ref={setNodeRef}
      style={{
        transform: CSS.Transform.toString(transform),
        transition,
        opacity: isDragging ? 0.65 : isSubdued ? 0.82 : 1,
      }}
      className={[
        'group relative flex items-center gap-3 rounded-[12px] px-[14px] transition-all duration-120',
        isOffPhase
          ? 'min-h-[54px] py-[4px] border border-dashed border-dq-line bg-dq-surface/65 hover:border-solid hover:bg-dq-surface'
          : 'min-h-[62px] py-[6px] border border-dq-line bg-dq-surface shadow-[0_1px_2px_rgba(0,0,0,0.03)] hover:shadow-[0_2px_6px_rgba(0,0,0,0.07)]',
      ].join(' ')}
    >
      {/* Left accent edge when done */}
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
          className="-ml-1.5 flex h-6 w-4 shrink-0 items-center justify-center text-dq-secondary/45 opacity-0 transition-opacity group-hover:opacity-100 cursor-grab active:cursor-grabbing"
        >
          <GripVertical className="h-3.5 w-3.5" />
        </button>
      )}

      {/* Completion Checkbox */}
      <button
        type="button"
        disabled={!task.isActionable}
        onClick={() => void run(() => quotaApi.toggleComplete(task.id))}
        title={task.isDone ? t('取消完成', 'Mark incomplete') : t('一键完成基本量', 'Complete baseline')}
        className={[
          'flex h-[20px] w-[20px] shrink-0 items-center justify-center rounded-full border-[1.75px] transition-all cursor-pointer disabled:opacity-40',
          task.isDone
            ? 'border-transparent text-white'
            : 'border-dq-line bg-transparent hover:border-dq-accent',
        ].join(' ')}
        style={task.isDone ? { backgroundColor: barTint } : undefined}
      >
        {task.isDone && <Check className="h-3 w-3 stroke-[3]" />}
      </button>

      {/* Title & Metadata */}
      <div className="min-w-0 flex-1 space-y-[4px]">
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
          <span className="inline-flex items-center gap-1">
            <Folder className="h-[10px] w-[10px]" />
            {catName}
          </span>
          <span>·</span>
          <span className="inline-flex items-center gap-1">
            {task.daily ? <Repeat className="h-[10px] w-[10px]" /> : <Calendar className="h-[10px] w-[10px]" />}
            {task.daily
              ? t('每天', 'Daily')
              : appleTimeToDate(task.scheduledDate).toLocaleDateString(language === 'en' ? 'en-US' : 'zh-CN', {
                  month: 'short',
                  day: 'numeric',
                })}
          </span>
          {isOffPhase ? (
            <span className="rounded-full bg-dq-soft/80 px-1.5 py-[1px] text-[10.5px]">
              {assignedPhaseNames
                ? t(`${assignedPhaseNames} · 免结转`, `${assignedPhaseNames} · No carryover`)
                : t('其他阶段 · 免结转', 'Other phase · No carryover')}
            </span>
          ) : !task.isRequired ? (
            <span className="rounded-full bg-dq-canvas px-1.5 py-[1px] text-[10.5px]">
              {t('按需完成', 'Optional')}
            </span>
          ) : null}
          {task.carryOver > 0 && (
            <span className="dq-tabular rounded-full bg-dq-soft px-1.5 py-[1px] text-dq-accent">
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
            <span className="dq-tabular rounded-full bg-dq-soft px-1.5 py-[1px] text-dq-accent">
              {optionProgress.map((o) => `${o.title} ${o.count}`).join(' · ')}
            </span>
          )}
        </div>
      </div>

      {/* Inline Options Picker */}
      {selectedOption && task.options && task.options.length > 0 && (
        <select
          value={selectedOption.id}
          onChange={(e) => void run(() => quotaApi.selectOption(task.id, e.target.value))}
          aria-label={t('执行方式', 'Execution option')}
          className="max-w-[132px] truncate rounded-[7px] border border-dq-line bg-dq-canvas px-2 py-1 text-[11.5px] font-medium text-dq-ink outline-none focus:border-dq-accent cursor-pointer"
        >
          {task.options.map((opt) => (
            <option key={opt.id} value={opt.id}>
              {opt.title}
            </option>
          ))}
        </select>
      )}

      {/* Progress Column */}
      <div className="w-[114px] shrink-0 space-y-1 text-right">
        {editingProgress ? (
          <input
            autoFocus
            type="number"
            min={0}
            max={1000000}
            value={progressInput}
            onChange={(e) => setProgressInput(e.target.value)}
            onBlur={() => void commitProgress()}
            onKeyDown={(e) => {
              if (e.key === 'Enter') void commitProgress()
              if (e.key === 'Escape') setEditingProgress(false)
            }}
            className="dq-input dq-tabular h-6 w-20 px-1.5 py-0 text-right text-[12px]"
          />
        ) : (
          <button
            type="button"
            disabled={!task.isActionable}
            onClick={() => {
              setProgressInput(String(task.completed))
              setEditingProgress(true)
            }}
            title={t('点击输入具体完成量', 'Click to edit progress')}
            className="dq-tabular text-[12px] font-semibold text-dq-ink hover:text-dq-accent cursor-pointer"
          >
            {task.completed}
            <span className="font-normal text-dq-secondary">
              {' / '}
              {task.totalTarget}
              {task.totalGoalTarget ? ` (${task.totalGoalTarget})` : ''} {unit}
            </span>
          </button>
        )}
        <ProgressBar value={task.progress} tint={barTint} />
      </div>

      {/* Quick +step Button */}
      <button
        type="button"
        disabled={!task.isActionable}
        onClick={() => void run(() => quotaApi.incrementTask(task.id))}
        title={t(`+${step} ${unit}`, `+${step} ${unit}`)}
        className="dq-tabular inline-flex h-[28px] min-w-[42px] shrink-0 items-center justify-center gap-0.5 rounded-[7px] border border-dq-line bg-dq-canvas px-2 text-[11.5px] font-semibold text-dq-ink transition-all hover:bg-dq-soft hover:text-dq-accent hover:border-[color-mix(in_srgb,var(--dq-accent)_35%,transparent)] active:scale-95 cursor-pointer disabled:opacity-40"
      >
        <Plus className="h-3 w-3 stroke-[2.5]" />
        {step}
      </button>

      {/* Note + More Menu */}
      <div className="flex shrink-0 items-center gap-0.5">
        <DQIconButton
          active={hasNote}
          onClick={() => setSheet({ kind: 'taskNote', taskId: task.id })}
          title={hasNote ? t('查看今日备注', "View today's note") : t('添加学习备注', 'Add learning note')}
        >
          {hasNote ? <StickyNote className="h-3.5 w-3.5" /> : <FilePenLine className="h-3.5 w-3.5" />}
        </DQIconButton>

        <div ref={menuRef} className="relative">
          <DQIconButton
            onClick={() => setMenuOpen((v) => !v)}
            title={t('更多操作', 'More actions')}
            aria-label={t('更多操作', 'More actions')}
          >
            <MoreHorizontal className="h-4 w-4" />
          </DQIconButton>

          {menuOpen && (
            <div className="absolute right-0 top-full z-30 mt-1 w-48 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] shadow-xl">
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
                label={t('累积工作量', 'Accumulated work')}
                onClick={() => {
                  setMenuOpen(false)
                  setSheet({ kind: 'taskWork', taskId: task.id })
                }}
              />
              {task.daily && task.advanceLimit > 0 && (
                <MenuBtn
                  icon={<FastForward className="h-3.5 w-3.5 text-dq-success" />}
                  label={t(`延顺到明天 (可转 ${task.advanceLimit})`, `Advance to tomorrow (${task.advanceLimit})`)}
                  onClick={() => {
                    setMenuOpen(false)
                    setSheet({ kind: 'advanceTask', taskId: task.id })
                  }}
                />
              )}
              {otherActiveTasks.length > 0 && (
                <MenuBtn
                  icon={<GitMerge className="h-3.5 w-3.5" />}
                  label={t('合并其他待办…', 'Merge with task…')}
                  onClick={() => {
                    setMenuOpen(false)
                    setSheet({ kind: 'mergeTasks', primaryId: task.id, secondaryId: otherActiveTasks[0].id })
                  }}
                />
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
              {task.daily && (
                <>
                  <div className="my-1 h-px bg-dq-line" />
                  <MenuBtn
                    icon={<PauseCircle className="h-3.5 w-3.5" />}
                    label={t('结束重复待办…', 'Stop recurring task…')}
                    onClick={() => {
                      setMenuOpen(false)
                      setSheet({ kind: 'stopTask', taskId: task.id })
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
                  void run(() => quotaApi.deleteTask(task.id), t('已删除待办', 'Task deleted'))
                }}
              />
            </div>
          )}
        </div>
      </div>
    </div>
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
