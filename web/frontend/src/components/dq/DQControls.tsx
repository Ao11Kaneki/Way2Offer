import { useId } from 'react'
import { motion } from 'framer-motion'
import { ChevronLeft, ChevronRight } from 'lucide-react'
import { DQIconButton } from './DQButton'

export const DQ_SPRING = { type: 'spring' as const, stiffness: 520, damping: 38 }

export interface SegmentedOption<T extends string> {
  value: T
  title: string
}

interface DQSegmentedProps<T extends string> {
  value: T
  onChange: (value: T) => void
  options: SegmentedOption<T>[]
  fill?: boolean
  animateSelection?: boolean
  className?: string
}

export function DQSegmented<T extends string>({
  value,
  onChange,
  options,
  fill = false,
  animateSelection = true,
  className = '',
}: DQSegmentedProps<T>) {
  const pillId = useId()
  return (
    <div
      role="tablist"
      className={`inline-flex items-center gap-[2px] rounded-[8px] bg-dq-track p-[2px] ${fill ? 'w-full' : ''} ${className}`}
    >
      {options.map((opt) => {
        const selected = opt.value === value
        return (
          <button
            key={opt.value}
            role="tab"
            type="button"
            aria-selected={selected}
            onClick={() => onChange(opt.value)}
            className={[
              'relative inline-flex h-[24px] items-center justify-center rounded-[6px] px-[12px] text-[12px] leading-[1.2] whitespace-nowrap select-none cursor-pointer transition-colors duration-120',
              fill ? 'flex-1' : '',
              selected ? 'font-semibold text-dq-ink' : 'font-medium text-dq-secondary hover:text-dq-ink',
            ].join(' ')}
          >
            {selected &&
              (animateSelection ? (
                <motion.span
                  layoutId={`dq-seg-${pillId}`}
                  transition={DQ_SPRING}
                  className="absolute inset-0 rounded-[6px] bg-dq-surface shadow-[var(--dq-pill-shadow)]"
                />
              ) : (
                <span className="absolute inset-0 rounded-[6px] bg-dq-surface shadow-[var(--dq-pill-shadow)]" />
              ))}
            <span className="relative z-10">{opt.title}</span>
          </button>
        )
      })}
    </div>
  )
}

interface DQPagerProps {
  title: string
  currentTitle: string
  isCurrent?: boolean
  canGoForward?: boolean
  titleWidth?: number
  previousHelp?: string
  nextHelp?: string
  onPrevious: () => void
  onNext: () => void
  onCurrent: () => void
}

export function DQPager({
  title,
  currentTitle,
  isCurrent = false,
  canGoForward = true,
  titleWidth,
  previousHelp,
  nextHelp,
  onPrevious,
  onNext,
  onCurrent,
}: DQPagerProps) {
  return (
    <div className="inline-flex items-center gap-1">
      <DQIconButton onClick={onPrevious} title={previousHelp} aria-label={previousHelp}>
        <ChevronLeft className="h-[14px] w-[14px]" />
      </DQIconButton>
      <span
        className="dq-tabular text-center text-[12px] font-semibold text-dq-ink truncate"
        style={titleWidth ? { minWidth: titleWidth, width: titleWidth } : undefined}
      >
        {title}
      </span>
      <DQIconButton onClick={onNext} disabled={!canGoForward} title={nextHelp} aria-label={nextHelp}>
        <ChevronRight className="h-[14px] w-[14px]" />
      </DQIconButton>
      <DQIconButton onClick={onCurrent} disabled={isCurrent} title={currentTitle}>
        <span className="text-[11px] font-medium">{currentTitle}</span>
      </DQIconButton>
    </div>
  )
}

interface ProgressBarProps {
  value: number
  tint?: string
  height?: number
}

export function ProgressBar({ value, tint = 'var(--dq-accent)', height = 4 }: ProgressBarProps) {
  const clamped = Math.min(1, Math.max(0, value))
  return (
    <div
      className="relative w-full overflow-hidden rounded-full bg-dq-line"
      style={{ height }}
      aria-hidden="true"
    >
      <div
        className="h-full rounded-full transition-[width] duration-200 ease-out"
        style={{
          width: clamped > 0 ? `max(${height}px, ${clamped * 100}%)` : '0%',
          backgroundColor: tint,
        }}
      />
    </div>
  )
}

export type DayStatusKey = 'complete' | 'excellent' | 'missed' | 'leave' | 'rest' | 'neutral'

export const DAY_STATUS_COLORS: Record<DayStatusKey, string> = {
  complete: 'var(--dq-accent)',
  excellent: 'var(--dq-success)',
  missed: 'var(--dq-danger)',
  leave: 'var(--dq-warning)',
  rest: 'var(--dq-rest)',
  neutral: 'var(--dq-secondary)',
}

export function StatusLegend({ items }: { items: Array<{ status: DayStatusKey; label: string }> }) {
  return (
    <div className="flex flex-wrap items-center gap-[14px] text-[10px] text-dq-secondary">
      {items.map((item) => (
        <span key={item.status} className="inline-flex items-center gap-[5px]">
          <span
            className="inline-block h-[8px] w-[8px] rounded-[2px] opacity-85"
            style={{ backgroundColor: DAY_STATUS_COLORS[item.status] }}
          />
          {item.label}
        </span>
      ))}
    </div>
  )
}
