import { useState } from 'react'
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
      return 0.15
    case 'rest':
      return 0.14
    case 'missed':
      return 0.13
    case 'leave':
      return 0.1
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
  dayNumber: number
  status: DayStatus
  isToday: boolean
  isFuture: boolean
  selected: boolean
  compact?: boolean
  title?: string
  onClick: () => void
}

export function CalendarCell({
  dayNumber,
  status,
  isToday,
  isFuture,
  selected,
  compact = false,
  title,
  onClick,
}: CalendarCellProps) {
  const [hovering, setHovering] = useState(false)
  const displayStatus: DayStatus = isToday && status === 'missed' ? 'neutral' : status
  const color = dayStatusColor(displayStatus)
  const fillPct = Math.round((dayStatusFillOpacity(displayStatus) + (hovering ? 0.1 : 0)) * 100)

  const bg =
    displayStatus === 'neutral'
      ? hovering
        ? 'var(--dq-hover)'
        : 'var(--dq-canvas)'
      : `color-mix(in srgb, ${color} ${fillPct}%, transparent)`

  const textColor =
    isToday && displayStatus === 'neutral'
      ? 'var(--dq-accent)'
      : displayStatus === 'neutral'
        ? isFuture
          ? 'color-mix(in srgb, var(--dq-ink) 40%, transparent)'
          : 'var(--dq-ink)'
        : color

  const borderStyle =
    displayStatus === 'leave' && !selected
      ? `0.7px dashed color-mix(in srgb, var(--dq-warning) 42%, transparent)`
      : selected
        ? '1px solid color-mix(in srgb, var(--dq-accent) 65%, transparent)'
        : isToday
          ? '1px solid color-mix(in srgb, var(--dq-accent) 35%, transparent)'
          : '1px solid transparent'

  return (
    <button
      type="button"
      onClick={onClick}
      onMouseEnter={() => setHovering(true)}
      onMouseLeave={() => setHovering(false)}
      title={title}
      aria-pressed={selected}
      style={{
        height: compact ? 22 : 30,
        fontSize: compact ? 10 : 12,
        fontWeight: isToday ? 700 : 500,
        backgroundColor: bg,
        color: textColor,
        border: borderStyle,
        transform: hovering ? 'scale(1.06)' : 'scale(1)',
      }}
      className="dq-tabular relative flex w-full items-center justify-center rounded-[5px] transition-all duration-120 ease-out cursor-pointer select-none"
    >
      {dayNumber}
      {isToday && (
        <span className="absolute bottom-[2px] h-[3px] w-[3px] rounded-full bg-dq-accent" />
      )}
    </button>
  )
}
