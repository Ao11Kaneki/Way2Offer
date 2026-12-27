import { useRef, useState } from 'react'
import {
  ArrowDownRight,
  ArrowUpRight,
  CalendarClock,
  Check,
  Crosshair,
  Folder,
  MoreHorizontal,
  Star,
  StickyNote,
  Trash2,
} from 'lucide-react'
import { DQButton, DQDialog, DQIconButton, ProgressBar } from '@/components/dq'
import { AnchoredPopover } from '@/components/dq/AnchoredPopover'
import { MarkdownRenderer } from '@/features/library/MarkdownRenderer'
import { LinkifiedText } from '@/lib/linkify'
import { quotaApi } from '@/lib/quotaApi'
import {
  dayRecordHasProgress,
  dayTaskTotalGoal,
  dayTaskTotalTarget,
  formatUnitLabel,
  type DayLearningRecord,
  type DayTaskRecord,
  type TaskNote,
} from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'

interface HistoryTaskRowProps {
  row: DayTaskRecord
  record: DayLearningRecord
  dayKey: string
  notes: TaskNote[]
  canEdit: boolean
  onBackfill: () => void
  onDeleted: () => void
}

export function HistoryTaskRow({
  row,
  record,
  dayKey,
  notes,
  canEdit,
  onBackfill,
  onDeleted,
}: HistoryTaskRowProps) {
  const workspace = useQuotaStore((s) => s.workspace)
  const applyWorkspace = useQuotaStore((s) => s.applyWorkspace)
  const language = useAppStore((s) => s.language)
  const showToast = useAppStore((s) => s.showToast)
  const t = useT()

  const [menuOpen, setMenuOpen] = useState(false)
  const [noteOpen, setNoteOpen] = useState(false)
  const [confirmDelete, setConfirmDelete] = useState(false)
  const noteBtnRef = useRef<HTMLDivElement>(null)
  const menuBtnRef = useRef<HTMLDivElement>(null)

  const hasProgress = dayRecordHasProgress(record, row)
  const totalTarget = dayTaskTotalTarget(row)
  const totalGoal = dayTaskTotalGoal(row)
  const isDone = hasProgress && row.completed >= totalTarget && (row.baseline > 0 || totalTarget > 0)
  const goalMet = hasProgress && totalGoal != null && row.completed >= totalGoal
  const progress = !hasProgress
    ? 0
    : totalTarget === 0
      ? row.completed > 0
        ? 1
        : 0
      : Math.min(1, row.completed / totalTarget)
  const barTint = goalMet ? 'var(--dq-success)' : 'var(--dq-accent)'
  const unit = formatUnitLabel(row.unit, row.countUnit, language)

  const liveTask = workspace?.tasks.find((x) => x.id === row.id)
  const catName = liveTask
    ? workspace?.categories.find((c) => c.id === liveTask.categoryID)?.name ?? t('未分类', 'Uncategorized')
    : null

  const ringR = 6.2
  const ringCirc = 2 * Math.PI * ringR
  const ringOffset = ringCirc * (1 - progress)

  return (
    <>
      <div className="relative flex min-h-[62px] flex-col gap-2 rounded-[12px] border border-dq-line bg-dq-surface px-3 py-2.5 sm:flex-row sm:items-center sm:gap-3 sm:px-[14px] sm:py-2 shadow-[var(--dq-card-shadow)] transition-all hover:border-[color-mix(in_srgb,var(--dq-accent)_38%,transparent)]">
        {isDone && (
          <span
            className="absolute left-[1px] top-[14px] bottom-[14px] w-[3px] rounded-full"
            style={{ backgroundColor: barTint }}
          />
        )}

        <div className="flex min-w-0 items-start gap-2.5 sm:contents">
          {/* Status badge matching HistoryTaskRow.swift */}
          <span
            className="relative mt-0.5 sm:mt-0 flex h-[20px] w-[20px] shrink-0 items-center justify-center rounded-full border-[1.5px]"
            style={{
              borderColor: isDone ? barTint : 'color-mix(in srgb, var(--dq-secondary) 45%, transparent)',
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
                  strokeOpacity={0.7}
                  strokeWidth="2"
                  strokeLinecap="round"
                  strokeDasharray={ringCirc}
                  strokeDashoffset={ringOffset}
                />
              </svg>
            ) : null}
          </span>

          <div className="min-w-0 flex-1 space-y-1">
            <div className="flex items-center gap-1.5">
              <span className="truncate text-[14px] font-semibold text-dq-ink">{row.title}</span>
              {goalMet && <Star className="h-3.5 w-3.5 shrink-0 fill-dq-success text-dq-success" />}
            </div>
            <div className="flex flex-wrap items-center gap-x-1.5 gap-y-0.5 text-[11px] text-dq-secondary">
              {catName && (
                <span className="inline-flex items-center gap-[3px]">
                  <Folder className="h-[10px] w-[10px]" />
                  {catName}
                </span>
              )}
              {row.completionRequired === false && (
                <span className="rounded-full border border-dq-line/80 bg-dq-canvas px-[5px] py-[1px] text-[10.5px]">
                  {t('按需完成', 'Optional')}
                </span>
              )}
              {row.carryOver > 0 && (
                <span className="dq-tabular rounded-full bg-dq-soft px-[5px] py-[1px] text-dq-accent">
                  {t(`结转 +${row.carryOver} ${unit}`, `+${row.carryOver} ${unit} carried`)}
                </span>
              )}
              {(row.advanceReceived ?? 0) > 0 && (
                <span className="dq-tabular inline-flex items-center gap-0.5 text-dq-success">
                  <ArrowDownRight className="h-3 w-3" />
                  {t(`昨日预付 ${row.advanceReceived} ${unit}`, `Prepaid ${row.advanceReceived} ${unit}`)}
                </span>
              )}
              {(row.advanceSent ?? 0) > 0 && (
                <span className="dq-tabular inline-flex items-center gap-0.5 text-dq-success">
                  <ArrowUpRight className="h-3 w-3" />
                  {t(`已延顺 ${row.advanceSent} ${unit}`, `Advanced ${row.advanceSent} ${unit}`)}
                </span>
              )}
              {row.optionProgress && row.optionProgress.length > 0 && (
                <span className="dq-tabular rounded-full bg-dq-soft px-[5px] py-[1px] text-dq-accent">
                  {row.optionProgress.map((o) => `${o.title} ${o.completed}`).join(' · ')}
                </span>
              )}
            </div>
            {notes[0] && (
              <p className="line-clamp-2 text-[11px] text-dq-secondary">
                <LinkifiedText text={notes[0].content} />
              </p>
            )}
          </div>
        </div>

        <div className="flex items-center justify-between gap-2 pl-[30px] sm:contents">
          <div className="flex min-w-[110px] sm:w-[110px] shrink-0 flex-col items-start sm:items-end gap-[2px]">
            <div className="dq-tabular text-left sm:text-right">
              <span className="text-[13px] font-semibold text-dq-ink">{hasProgress ? row.completed : '—'}</span>
              <span className="text-[11px] text-dq-secondary">
                {' / '}
                {totalTarget} {unit}
              </span>
            </div>
            <ProgressBar value={progress} tint={barTint} />
            {totalGoal != null && (
              <div
                className={`dq-tabular inline-flex items-center gap-[3px] text-[10px] font-medium ${
                  goalMet ? 'text-dq-success' : 'text-dq-secondary'
                }`}
              >
                <Crosshair className="h-[9.5px] w-[9.5px]" />
                <span>
                  {t('目标', 'Goal')} {totalGoal} {unit}
                </span>
              </div>
            )}
          </div>

          <div className="flex shrink-0 items-center gap-0.5">
            {notes.length > 0 && (
              <div ref={noteBtnRef} className="relative">
                <DQIconButton
                  active
                  onClick={() => {
                    setMenuOpen(false)
                    setNoteOpen((v) => !v)
                  }}
                  title={t('查看当天备注', 'View day note')}
                >
                  <StickyNote className="h-3.5 w-3.5" />
                </DQIconButton>
                <AnchoredPopover open={noteOpen} anchorRef={noteBtnRef} onClose={() => setNoteOpen(false)} align="right" minWidth={296}>
                  <div className="w-80 space-y-2 rounded-[10px] border border-dq-line bg-dq-surface p-3 shadow-xl">
                    <div className="text-[12px] font-semibold text-dq-ink">{t('当天备注', 'Day note')}</div>
                    <div className="max-h-60 space-y-2 overflow-y-auto text-[12px] text-dq-secondary select-text">
                      {notes.map((n) => (
                        <div key={n.id}>
                          <MarkdownRenderer markdown={n.content} compact />
                        </div>
                      ))}
                    </div>
                  </div>
                </AnchoredPopover>
              </div>
            )}
            {canEdit && (
              <div ref={menuBtnRef} className="relative">
                <DQIconButton
                  onClick={() => {
                    setNoteOpen(false)
                    setMenuOpen((v) => !v)
                  }}
                  title={t('更多操作', 'More actions')}
                >
                  <MoreHorizontal className="h-3.5 w-3.5" />
                </DQIconButton>
                <AnchoredPopover open={menuOpen} anchorRef={menuBtnRef} onClose={() => setMenuOpen(false)} align="right" minWidth={160}>
                  <div className="w-40 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] shadow-xl">
                    <button
                      type="button"
                      onClick={() => {
                        setMenuOpen(false)
                        onBackfill()
                      }}
                      className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-dq-ink hover:bg-dq-hover cursor-pointer"
                    >
                      <CalendarClock className="h-3.5 w-3.5 text-dq-secondary" />
                      {t('补记这一天…', 'Backfill this day…')}
                    </button>
                    <div className="my-1 h-px bg-dq-line" />
                    <button
                      type="button"
                      onClick={() => {
                        setMenuOpen(false)
                        setConfirmDelete(true)
                      }}
                      className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-dq-danger hover:bg-dq-hover cursor-pointer"
                    >
                      <Trash2 className="h-3.5 w-3.5" />
                      {t('删除当天记录', 'Delete day record')}
                    </button>
                  </div>
                </AnchoredPopover>
              </div>
            )}
          </div>
        </div>
      </div>

      <DQDialog
        open={confirmDelete}
        title={t(`删除「${row.title}」当天的学习记录？`, `Delete record for "${row.title}"?`)}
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
                try {
                  const res = await quotaApi.deleteHistoryRecord(dayKey, row.id)
                  applyWorkspace(res.workspace)
                  showToast(t('已删除当天记录并更新统计与结转', 'Daily record deleted'))
                  onDeleted()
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
            `将删除 ${dayKey} 的这条记录及备注，并更新月历、统计和相关结转。`,
            `Removes this record and note for ${dayKey} and updates calendar, stats and carryover.`,
          )}
        </p>
      </DQDialog>
    </>
  )
}
