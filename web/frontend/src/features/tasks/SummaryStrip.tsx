import { Check, Coffee, Moon } from 'lucide-react'
import {
  dayRecordHasProgress,
  dayTaskTotalGoal,
  dayTaskTotalTarget,
  type LearningHistoryDay,
} from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'
import { draftCurrentCompleted, type InlineBackfillDraft } from './inlineBackfillDraft'

export function StudyDaysSummary() {
  const workspace = useQuotaStore((s) => s.workspace)
  const language = useAppStore((s) => s.language)
  const t = useT()

  if (!workspace) return null
  const { statusCounts: c, learningPeriod: p } = workspace
  const [y, m, d] = p.startDay.split('-').map(Number)
  const startLabel =
    y && m && d
      ? new Date(y, m - 1, d).toLocaleDateString(language === 'en' ? 'en-US' : 'zh-CN', {
          year: 'numeric',
          month: 'short',
          day: 'numeric',
        })
      : p.startDay

  return (
    <div
      title={t(
        '至今包含开始当天和今天。已学习按有实际完成量的日期计数。',
        'Elapsed days include start date and today. Study days count dates with recorded progress.',
      )}
      className="flex min-h-[44px] flex-1 flex-wrap items-center gap-x-3 gap-y-1 rounded-[12px] bg-[color-mix(in_srgb,var(--dq-soft)_58%,transparent)] px-3 py-1.5"
    >
      <div className="flex items-baseline gap-1 text-[11px] font-medium text-dq-secondary whitespace-nowrap">
        <span className="pr-1.5">{t(`从 ${startLabel} 起`, `Started ${startLabel}`)}</span>
        <span>{t('至今', 'Day')}</span>
        <span className="dq-tabular text-[15px] font-semibold text-dq-ink">{p.days}</span>
        {language === 'zh' && <span>天</span>}
      </div>

      <span className="hidden h-[22px] w-px bg-dq-line sm:inline-block" />

      <div className="flex flex-wrap items-baseline gap-x-3 gap-y-0.5">
        <CountItem label={t('已学习', 'Studied')} value={c.studied} color="var(--dq-ink)" size={19} />
        <CountItem label={t('达标', 'Met')} value={c.met} color="var(--dq-accent)" />
        <CountItem label={t('优秀', 'Excellent')} value={c.excellent} color="var(--dq-success)" />
        <CountItem label={t('未达标', 'Missed')} value={c.missed} color="var(--dq-danger)" />
        <CountItem label={t('请假', 'Leave')} value={c.leave} color="var(--dq-warning)" />
        <CountItem label={t('休息', 'Rest')} value={c.rest} color="var(--dq-rest)" />
      </div>
    </div>
  )
}

function CountItem({
  label,
  value,
  color,
  size = 14,
}: {
  label: string
  value: number
  color: string
  size?: number
}) {
  return (
    <span className="inline-flex items-baseline gap-1 whitespace-nowrap">
      <span className="text-[11px] text-dq-secondary">{label}</span>
      <span className="dq-tabular font-semibold leading-none" style={{ color, fontSize: size }}>
        {value}
      </span>
    </span>
  )
}

export function BaselineSummary({
  dayRecord = null,
  backfillDraft = null,
}: {
  dayRecord?: LearningHistoryDay | null
  backfillDraft?: InlineBackfillDraft | null
}) {
  const workspace = useQuotaStore((s) => s.workspace)
  const t = useT()

  if (!workspace) return null

  let done = workspace.baselineDone
  let total = workspace.baselineTotal
  let progress = workspace.baselineProgress
  let tint = 'var(--dq-accent)'
  let subtitle = t('今日基本量', "Today's baseline")
  let iconKind: 'check' | 'leave' | 'rest' | 'percent' = 'percent'
  let tintSubtitle = false

  if (!dayRecord) {
    const isExtra = workspace.todayStatus === 'extra'
    const allDone = total > 0 && done === total
    tint = isExtra ? 'var(--dq-success)' : 'var(--dq-accent)'
    subtitle =
      total === 0
        ? t('今日按需安排', 'Work as needed today')
        : isExtra
          ? t('今日优秀', 'Excellent today')
          : allDone
            ? t('今日达标', 'Goal met today')
            : t('今日基本量', "Today's baseline")
    iconKind = isExtra || allDone ? 'check' : 'percent'

    if (workspace.todayLeave) {
      tint = 'var(--dq-warning)'
      subtitle = t('今日请假', 'On leave')
      iconKind = 'leave'
    } else if (workspace.isRestToday) {
      tint = 'var(--dq-rest)'
      subtitle = t('今日休息', 'Rest day')
      iconKind = 'rest'
    }
    tintSubtitle = iconKind !== 'percent'
  } else {
    const rec = backfillDraft?.record ?? dayRecord.record
    const required = (rec?.tasks ?? []).filter(
      (r) => r.completionRequired !== false && (r.baseline > 0 || dayTaskTotalTarget(r) > 0),
    )
    const completedFor = (r: (typeof required)[number]): number | null => {
      if (backfillDraft) return draftCurrentCompleted(backfillDraft, r)
      if (!rec || !dayRecordHasProgress(rec, r)) return null
      return r.completed
    }
    total = required.length
    done = required.filter((r) => {
      const c = completedFor(r)
      return c !== null && c >= dayTaskTotalTarget(r)
    }).length
    progress =
      required.length === 0
        ? 0
        : required.reduce((sum, r) => {
            const c = completedFor(r)
            if (c === null) return sum
            return sum + Math.min(1, c / Math.max(1, dayTaskTotalTarget(r)))
          }, 0) / required.length

    let st = dayRecord.status
    if (backfillDraft && st !== 'leave' && st !== 'rest') {
      if (required.length === 0) {
        st = 'neutral'
      } else if (done === required.length) {
        const goalRows = required.filter((r) => dayTaskTotalGoal(r) !== null)
        const allGoalsMet =
          goalRows.length > 0 &&
          goalRows.every((r) => (completedFor(r) ?? 0) >= (dayTaskTotalGoal(r) ?? Number.MAX_SAFE_INTEGER))
        st = allGoalsMet ? 'extra' : 'complete'
      } else {
        st = 'missed'
      }
    }
    if (st === 'extra') {
      tint = 'var(--dq-success)'
      subtitle = t('当日优秀', 'Excellent')
      iconKind = 'check'
    } else if (st === 'complete') {
      tint = 'var(--dq-accent)'
      subtitle = t('当日达标', 'Goal met')
      iconKind = 'check'
    } else if (st === 'missed') {
      tint = 'var(--dq-danger)'
      subtitle = t('当日未达标', 'Missed')
      iconKind = 'percent'
    } else if (st === 'leave') {
      tint = 'var(--dq-warning)'
      subtitle = t('当日请假', 'On leave')
      iconKind = 'leave'
    } else if (st === 'rest') {
      tint = 'var(--dq-rest)'
      subtitle = t('当日休息', 'Rest day')
      iconKind = 'rest'
    } else {
      tint = 'var(--dq-secondary)'
      subtitle = required.length === 0 ? t('当日按需安排', 'As needed') : t('历史记录', 'History')
      iconKind = 'percent'
    }
    tintSubtitle = iconKind !== 'percent' || st === 'missed'
  }

  const percent = Math.round(progress * 100)
  const r = 15
  const circ = 2 * Math.PI * r
  const offset = circ * (1 - Math.min(1, Math.max(0, progress)))

  return (
    <div className="flex shrink-0 items-center gap-2.5 rounded-[22px] border border-dq-line bg-dq-surface py-[5px] pr-3 pl-1.5 shadow-[var(--dq-card-shadow)]">
      <div className="relative flex h-[34px] w-[34px] items-center justify-center">
        <svg className="h-[34px] w-[34px] -rotate-90" viewBox="0 0 34 34">
          <circle cx="17" cy="17" r={r} fill="none" stroke={tint} strokeOpacity={0.14} strokeWidth="3.5" />
          <circle
            cx="17"
            cy="17"
            r={r}
            fill="none"
            stroke={tint}
            strokeWidth="3.5"
            strokeLinecap="round"
            strokeDasharray={circ}
            strokeDashoffset={offset}
            className="transition-[stroke-dashoffset] duration-200 ease-out"
          />
        </svg>
        <div className="absolute inset-0 flex items-center justify-center" style={{ color: tint }}>
          {iconKind === 'check' && <Check className="h-3.5 w-3.5 stroke-[2.8]" />}
          {iconKind === 'leave' && <Coffee className="h-3 w-3 stroke-[2.2]" />}
          {iconKind === 'rest' && <Moon className="h-3 w-3 stroke-[2.2]" />}
          {iconKind === 'percent' && <span className="dq-tabular text-[10px] font-semibold">{percent}</span>}
        </div>
      </div>

      <div className="leading-tight">
        <div className="dq-tabular text-[13px] font-semibold text-dq-ink">
          {(iconKind === 'leave' || iconKind === 'rest') && done === 0 ? subtitle : `${done} / ${total}`}
        </div>
        <div
          className="text-[11px]"
          style={{ color: tintSubtitle ? tint : 'var(--dq-secondary)' }}
        >
          {(iconKind === 'leave' || iconKind === 'rest') && done === 0
            ? t('今日免计考核', 'Excused today')
            : subtitle}
        </div>
      </div>
    </div>
  )
}
