import type { AppLanguage } from '@/lib/api'
import type { DayStatus } from '@/lib/quotaTypes'

export function dayStatusColor(status: DayStatus): string {
  switch (status) {
    case 'complete':
      return 'var(--dq-accent)'
    case 'extra':
      return 'var(--dq-success)'
    case 'missed':
      return 'var(--dq-danger)'
    case 'leave':
      return 'var(--dq-warning)'
    case 'rest':
      return 'var(--dq-rest)'
    default:
      return 'var(--dq-secondary)'
  }
}

export function dayStatusFillOpacity(status: DayStatus): number {
  switch (status) {
    case 'extra':
      return 0.22
    case 'complete':
      return 0.16
    case 'rest':
      return 0.16
    case 'missed':
      return 0.15
    case 'leave':
      return 0.16
    default:
      return 0.04
  }
}

export function dayStatusLabel(status: DayStatus, isToday: boolean, lang: AppLanguage): string {
  if (isToday && status === 'missed') return lang === 'en' ? 'In progress' : '进行中'
  switch (status) {
    case 'complete':
      return lang === 'en' ? 'Complete' : '达标'
    case 'extra':
      return lang === 'en' ? 'Excellent' : '优秀'
    case 'missed':
      return lang === 'en' ? 'Missed' : '未达标'
    case 'leave':
      return lang === 'en' ? 'On leave' : '请假'
    case 'rest':
      return lang === 'en' ? 'Rest' : '休息'
    default:
      return lang === 'en' ? 'No record' : '暂无记录'
  }
}

interface CalendarCellProps {
  dayKey?: string
  dayNumber: number
  status: DayStatus
  isToday: boolean
  isFuture: boolean
  isWeekend?: boolean
  selected: boolean
  compact?: boolean
  title?: string
  onClick: () => void
}

export function CalendarCell({
  dayKey,
  dayNumber,
  status,
  isToday,
  isFuture,
  isWeekend = false,
  selected,
  compact = false,
  title,
  onClick,
}: CalendarCellProps) {
  const displayStatus: DayStatus = isToday && status === 'missed' ? 'neutral' : status
  const color = dayStatusColor(displayStatus)
  const fillPct = Math.round(dayStatusFillOpacity(displayStatus) * 100)

  const bg =
    displayStatus === 'neutral'
      ? isWeekend
        ? 'color-mix(in srgb, var(--dq-secondary) 7%, var(--dq-canvas))'
        : 'var(--dq-canvas)'
      : `color-mix(in srgb, ${color} ${fillPct}%, transparent)`

  const textColor =
    isToday && displayStatus === 'neutral'
      ? 'var(--dq-accent)'
      : displayStatus === 'neutral'
        ? isFuture
          ? 'color-mix(in srgb, var(--dq-ink) 52%, transparent)'
          : 'var(--dq-ink)'
        : color

  const borderStyle = selected
    ? '1.5px solid var(--dq-accent)'
    : displayStatus === 'leave'
      ? '1px dashed color-mix(in srgb, var(--dq-warning) 55%, transparent)'
      : isToday
        ? '1px solid color-mix(in srgb, var(--dq-accent) 42%, transparent)'
        : '1px solid transparent'

  return (
    <button
      type="button"
      data-day-key={dayKey}
      onClick={onClick}
      title={title}
      aria-pressed={selected}
      style={{
        height: compact ? 26 : 30,
        fontSize: compact ? 11 : 12,
        fontWeight: isToday || selected ? 700 : 500,
        backgroundColor: bg,
        color: textColor,
        border: borderStyle,
        boxShadow: selected ? '0 0 0 1px color-mix(in srgb, var(--dq-accent) 28%, transparent)' : undefined,
      }}
      className="dq-tabular relative flex w-full items-center justify-center rounded-[5px] transition-all duration-120 ease-out cursor-pointer select-none [@media(hover:hover)]:hover:scale-[1.06] [@media(hover:hover)]:hover:brightness-95 dark:[@media(hover:hover)]:hover:brightness-125"
    >
      {dayNumber}
      {isToday && (
        <span className="absolute bottom-[2px] h-[3px] w-[3px] rounded-full bg-dq-accent" />
      )}
    </button>
  )
}
