import { useRef, useState } from 'react'
import {
  BarChart3,
  Check,
  MoreHorizontal,
  PauseCircle,
  Plus,
  Repeat,
  RotateCcw,
  SlidersHorizontal,
  Sparkles,
  X,
} from 'lucide-react'
import { DQButton, DQIconButton, ProgressBar } from '@/components/dq'
import { AnchoredPopover } from '@/components/dq/AnchoredPopover'
import type { TaskView } from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useDailyQuizStore } from '@/stores/useDailyQuizStore'
import { optionPaletteColor } from './TaskRowWidgets'

const SECTION_INDEX: Record<string, number> = {
  项目: 0,
  八股: 1,
  算法: 3,
  '实习/正职': 4,
}

export function DailyQuizTaskCard({
  task,
  alignWithReorderHandle = false,
  onDismissInvite,
}: {
  task: TaskView | null
  alignWithReorderHandle?: boolean
  onDismissInvite?: () => void
}) {
  const t = useT()
  const dark = useAppStore((s) => s.resolvedDark)
  const overview = useDailyQuizStore((s) => s.overview)
  const busy = useDailyQuizStore((s) => s.busy)
  const setModal = useDailyQuizStore((s) => s.setModal)
  const setActiveSession = useDailyQuizStore((s) => s.setActiveSession)
  const startOrResume = useDailyQuizStore((s) => s.startOrResume)
  const saveConfig = useDailyQuizStore((s) => s.saveConfig)

  const [menuOpen, setMenuOpen] = useState(false)
  const menuRef = useRef<HTMLDivElement>(null)

  if (!task) {
    return (
      <div className="flex flex-wrap items-center justify-between gap-2.5 rounded-[12px] border border-dashed border-dq-line bg-dq-surface/65 px-[14px] py-2">
        <div className="flex items-center gap-2.5 min-w-0">
          <Sparkles className="h-3.5 w-3.5 shrink-0 text-dq-secondary" />
          <span className="text-[13px] font-medium text-dq-ink">{t('每日小测', 'Daily Quiz')}</span>
          <span className="truncate text-[11.5px] text-dq-secondary">
            {t('按自定义配比从背诵题库抽题', 'Custom daily recall from your memorization bank')}
          </span>
        </div>
        <div className="flex items-center gap-1.5">
          <DQButton onClick={() => setModal('config')}>{t('开启', 'Enable')}</DQButton>
          {onDismissInvite && (
            <DQIconButton
              onClick={onDismissInvite}
              title={t('关闭', 'Dismiss')}
              aria-label={t('关闭每日小测提示', 'Dismiss Daily Quiz prompt')}
            >
              <X className="h-3.5 w-3.5" />
            </DQIconButton>
          )}
        </div>
      </div>
    )
  }

  const spec = task.dailyQuiz ?? overview?.spec
  const counts = overview?.todayCountsBySection ?? {}
  const quotas: Array<{ sec: string; want: number; got: number }> = [
    { sec: '项目', want: spec?.projectQuota ?? 0, got: counts['项目'] ?? 0 },
    { sec: '八股', want: spec?.knowledgeQuota ?? 0, got: counts['八股'] ?? 0 },
    { sec: '算法', want: spec?.algorithmQuota ?? 0, got: counts['算法'] ?? 0 },
    { sec: '实习/正职', want: spec?.experienceQuota ?? 0, got: counts['实习/正职'] ?? 0 },
  ].filter((x) => x.want > 0 || x.got > 0)

  const todaySess = overview?.todaySession
  const sessEvents = (todaySess?.events ?? []).filter((e) => e.section !== '追问')
  const answeredInSess = sessEvents.filter((e) => Boolean(e.disposition)).length
  const dueInSess = todaySess?.plan?.reviews?.length ?? 0
  const streak = overview?.analytics.streakDays ?? 0
  const totalAnswered = overview?.analytics.totalAnswered ?? task.completed
  const barTint = task.isDone ? 'var(--dq-success)' : 'var(--dq-accent)'
  const ringR = 6.2
  const ringCirc = 2 * Math.PI * ringR
  const ringOffset = ringCirc * (1 - Math.min(1, Math.max(0, task.progress)))

  const isFinishedToday = Boolean(todaySess && todaySess.status === 'finished')
  const ctaLabel = isFinishedToday
    ? t('再加练', 'Extra')
    : todaySess && answeredInSess > 0
      ? t('继续小测', 'Resume')
      : t('开始小测', 'Start')

  const handlePrimaryClick = () => {
    if (isFinishedToday) {
      void startOrResume({ extra: true })
    } else {
      void startOrResume()
    }
  }

  const handlePauseQuiz = () => {
    if (!spec) return
    setMenuOpen(false)
    void saveConfig({
      enabled: false,
      completionRequired: task.isRequired,
      spec,
    })
  }

  return (
    <div
      className={[
        'group relative flex flex-col gap-2 rounded-[12px] px-3 py-2.5 sm:flex-row sm:items-center sm:gap-3 sm:px-[14px] transition-all duration-150',
        task.isDone
          ? 'min-h-[62px] sm:py-[6px] border border-dq-line/80 bg-dq-surface/75 shadow-[var(--dq-card-shadow)] hover:border-[color-mix(in_srgb,var(--dq-accent)_38%,transparent)] hover:bg-dq-surface'
          : 'min-h-[62px] sm:py-[6px] border border-dq-line bg-dq-surface shadow-[var(--dq-card-shadow)] hover:border-[color-mix(in_srgb,var(--dq-accent)_38%,transparent)] hover:shadow-[0_2px_8px_rgba(0,0,0,0.08)]',
      ].join(' ')}
    >
      {task.isDone && (
        <span
          className="absolute left-[1px] top-[14px] bottom-[14px] w-[3px] rounded-full"
          style={{ backgroundColor: barTint }}
        />
      )}

      {alignWithReorderHandle && (
        <span className="hidden sm:block -ml-2 h-6 w-3.5 shrink-0" aria-hidden="true" />
      )}

      {/* Row 1: Checkbox + Title & Metadata (exact match to TaskRow) */}
      <div className="flex min-w-0 items-start gap-2.5 sm:contents">
        <button
          type="button"
          disabled={busy}
          onClick={() => {
            if (isFinishedToday && todaySess) {
              setActiveSession(todaySess)
              setModal('quiz')
            } else {
              void startOrResume()
            }
          }}
          title={isFinishedToday ? t('查看今日复盘', 'Review today') : t('开始今日小测', 'Start Daily Quiz')}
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

        <div className="min-w-0 flex-1 space-y-[5px]">
          <div className="flex items-center gap-1.5">
            <button
              type="button"
              onClick={() => setModal('config')}
              title={t('配置每日小测配比', 'Configure Daily Quiz')}
              className={[
                'truncate text-left text-[14px] font-semibold cursor-pointer hover:underline',
                task.isDone ? 'text-dq-secondary line-through decoration-dq-secondary/50' : 'text-dq-ink',
              ].join(' ')}
            >
              {task.title}
            </button>
          </div>

          <div className="flex flex-wrap items-center gap-x-1.5 gap-y-0.5 text-[11px] text-dq-secondary">
            <span className="inline-flex items-center gap-[3px]">
              <Sparkles className="h-[10px] w-[10px]" />
              {spec?.onlyMemorizationBank === false ? t('总题库', 'All Bank') : t('背诵题库', 'Memorization')}
            </span>
            <span>·</span>
            <span className="inline-flex items-center gap-[3px]">
              <Repeat className="h-[10px] w-[10px]" />
              {t('每天', 'Daily')}
            </span>
            {!task.isRequired && (
              <span className="rounded-full border border-dq-line/80 bg-dq-canvas px-[5px] py-[1px] text-[10.5px]">
                {t('按需完成', 'Optional')}
              </span>
            )}
            {dueInSess > 0 && !task.isDone && (
              <span className="dq-tabular rounded-full bg-dq-soft px-[5px] py-[1px] text-dq-accent">
                {t(`含复测 ${dueInSess} 题`, `${dueInSess} due`)}
              </span>
            )}
          </div>
        </div>
      </div>

      {/* Middle-right section pills (exact TaskOptionAccumulatedStrip style) */}
      {quotas.length > 0 && (
        <div className="flex flex-wrap items-center justify-between gap-1.5 pl-[30px] sm:pl-0 sm:shrink-0 sm:flex-col sm:items-end sm:gap-1">
          {streak > 0 && (
            <button
              type="button"
              onClick={() => setModal('analytics')}
              className="dq-tabular inline-flex h-[23px] items-center rounded-[5px] px-[5px] text-[11px] font-medium text-dq-secondary hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
            >
              {t(`连续 ${streak} 天`, `${streak}d streak`)}
            </button>
          )}
          <div className="flex flex-wrap items-center justify-end gap-[5px]">
            {quotas.map((q) => (
              <button
                key={q.sec}
                type="button"
                onClick={() => setModal('config')}
                title={t('调整配比', 'Adjust quotas')}
                className="inline-flex items-center gap-[3.5px] rounded-full border border-dq-line/85 bg-dq-canvas/75 px-[6px] py-[2px] text-[10px] leading-none hover:bg-dq-hover cursor-pointer"
              >
                <span
                  className="h-[4.5px] w-[4.5px] shrink-0 rounded-full"
                  style={{ backgroundColor: optionPaletteColor(SECTION_INDEX[q.sec] ?? 0, dark) }}
                />
                <span className="text-dq-secondary">{q.sec}</span>
                <span className={`dq-tabular font-semibold ${q.want > 0 && q.got >= q.want ? 'text-dq-success' : 'text-dq-ink/90'}`}>
                  {q.want > 0 ? `${q.got}/${q.want}` : `+${q.got}`}
                </span>
              </button>
            ))}
          </div>
        </div>
      )}

      {/* Row 2: Progress Column + Quick Action + Icons (exact alignment with TaskRow) */}
      <div className="flex items-center justify-between gap-2 pl-[30px] sm:contents">
        <div className="relative flex min-w-[110px] sm:w-[110px] shrink-0 flex-col items-start sm:items-end gap-[2px]">
          <button
            type="button"
            disabled={busy}
            onClick={() => {
              if (isFinishedToday && todaySess) {
                setActiveSession(todaySess)
                setModal('quiz')
              } else {
                void startOrResume()
              }
            }}
            className="dq-tabular -ml-[7px] sm:ml-0 sm:-mr-[7px] rounded-[6px] px-[7px] py-[2px] text-left sm:text-right transition-colors hover:bg-dq-hover cursor-pointer"
          >
            <span className="text-[13px] font-semibold text-dq-ink">{task.completed}</span>
            <span className="text-[11px] text-dq-secondary">
              {' / '}
              {task.totalTarget} {t('题', 'Q')}
            </span>
          </button>

          <ProgressBar value={task.progress} tint={barTint} />

          <button
            type="button"
            onClick={() => setModal('analytics')}
            title={t('查看掌握度看板', 'View mastery dashboard')}
            className="dq-tabular w-full truncate text-left sm:text-right text-[10px] font-medium text-dq-secondary hover:text-dq-ink cursor-pointer"
          >
            {t(`累计 ${totalAnswered} 题`, `Total ${totalAnswered}`)}
          </button>
        </div>

        <div className="flex shrink-0 items-center gap-1.5 sm:contents">
          <div className="flex shrink-0 items-center gap-1">
            <span className="hidden sm:block h-[28px] w-[24px] shrink-0" aria-hidden="true" />
            <button
              type="button"
              disabled={busy}
              onClick={handlePrimaryClick}
              className="dq-tabular flex h-[30px] w-[58px] shrink-0 items-center justify-center rounded-[8px] bg-dq-soft text-[11px] font-semibold text-dq-accent transition-all duration-120 hover:bg-dq-accent hover:text-white active:scale-[0.92] cursor-pointer disabled:opacity-40"
            >
              {ctaLabel}
            </button>
          </div>

          <div className="flex shrink-0 items-center gap-0">
            <DQIconButton onClick={() => setModal('analytics')} title={t('掌握度看板', 'Mastery dashboard')}>
              <BarChart3 className="h-[13px] w-[13px]" />
            </DQIconButton>

            <div ref={menuRef} className="relative">
              <DQIconButton
                onClick={() => setMenuOpen((v) => !v)}
                title={t('更多操作', 'More actions')}
                aria-label={t('更多操作', 'More actions')}
              >
                <MoreHorizontal className="h-3.5 w-3.5" />
              </DQIconButton>

              <AnchoredPopover open={menuOpen} anchorRef={menuRef} onClose={() => setMenuOpen(false)} align="right" minWidth={160}>
                <div className="w-[164px] rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] shadow-xl">
                  <button
                    type="button"
                    onClick={() => {
                      setMenuOpen(false)
                      setModal('config')
                    }}
                    className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                  >
                    <SlidersHorizontal className="h-3.5 w-3.5 text-dq-secondary" />
                    <span>{t('配比设置', 'Quotas')}</span>
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      setMenuOpen(false)
                      setModal('analytics')
                    }}
                    className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                  >
                    <BarChart3 className="h-3.5 w-3.5 text-dq-secondary" />
                    <span>{t('掌握度看板', 'Mastery stats')}</span>
                  </button>
                  {todaySess && (
                    <button
                      type="button"
                      onClick={() => {
                        setMenuOpen(false)
                        setActiveSession(todaySess)
                        setModal('quiz')
                      }}
                      className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                    >
                      <RotateCcw className="h-3.5 w-3.5 text-dq-secondary" />
                      <span>{t('查看今日题目', 'View today')}</span>
                    </button>
                  )}
                  <button
                    type="button"
                    onClick={() => {
                      setMenuOpen(false)
                      void startOrResume({ extra: true })
                    }}
                    className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                  >
                    <Plus className="h-3.5 w-3.5 text-dq-secondary" />
                    <span>{t('加练一组', 'Extra round')}</span>
                  </button>
                  <div className="my-1 h-px bg-dq-line" />
                  <button
                    type="button"
                    onClick={handlePauseQuiz}
                    className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-secondary hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
                  >
                    <PauseCircle className="h-3.5 w-3.5" />
                    <span>{t('暂停每日小测', 'Pause Daily Quiz')}</span>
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
