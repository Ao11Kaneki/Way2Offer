import { useState } from 'react'
import { ChevronDown, ChevronRight } from 'lucide-react'
import { DQCard, DQIconButton, DQPager, StatusLegend } from '@/components/dq'
import {
  appleTimeToDate,
  formatLocalDayKey,
  parseLocalDayKey,
  statusForDay,
  type DayStatus,
  type LeaveRecord,
} from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { CalendarCell, dayStatusLabel } from './CalendarCell'

interface MonthCalendarCardProps {
  monthAnchorDay: string
  selectedDayKey: string
  currentDayKey: string
  todayStatus: DayStatus
  history: Record<string, DayStatus>
  leaves: LeaveRecord[]
  restDays: string[]
  canEdit: boolean
  onMonthChange: (anchorDay: string) => void
  onSelectDay: (dayKey: string) => void
  onCancelRemainingLeave?: (leaveId: string) => void
}

export function MonthCalendarCard({
  monthAnchorDay,
  selectedDayKey,
  currentDayKey,
  todayStatus,
  history,
  leaves,
  restDays,
  canEdit,
  onMonthChange,
  onSelectDay,
  onCancelRemainingLeave,
}: MonthCalendarCardProps) {
  const language = useAppStore((s) => s.language)
  const t = useT()
  const [leavesExpanded, setLeavesExpanded] = useState(() => leaves.length <= 3)

  const anchor = parseLocalDayKey(monthAnchorDay)
  const year = anchor.getFullYear()
  const monthIdx = anchor.getMonth()
  const firstDay = new Date(year, monthIdx, 1)
  const daysInMonth = new Date(year, monthIdx + 1, 0).getDate()
  // Monday-first offset: Sun(0)->6, Mon(1)->0, ...
  const leadingBlanks = (firstDay.getDay() + 6) % 7
  const todayDate = parseLocalDayKey(currentDayKey)
  const isCurrentMonth =
    year === todayDate.getFullYear() && monthIdx === todayDate.getMonth()

  const monthTitle = firstDay.toLocaleDateString(language === 'en' ? 'en-US' : 'zh-CN', {
    year: 'numeric',
    month: 'long',
  })

  const weekdays = language === 'en' ? ['M', 'T', 'W', 'T', 'F', 'S', 'S'] : ['一', '二', '三', '四', '五', '六', '日']
  const sortedLeaves = [...leaves].sort((a, b) => b.start - a.start)

  return (
    <DQCard className="space-y-2.5 p-[14px]">
      <DQPager
        title={monthTitle}
        currentTitle={t('本月', 'This month')}
        isCurrent={isCurrentMonth}
        previousHelp={t('上月', 'Previous month')}
        nextHelp={t('下月', 'Next month')}
        onPrevious={() => onMonthChange(formatLocalDayKey(new Date(year, monthIdx - 1, 1)))}
        onNext={() => onMonthChange(formatLocalDayKey(new Date(year, monthIdx + 1, 1)))}
        onCurrent={() => {
          onMonthChange(currentDayKey)
          onSelectDay(currentDayKey)
        }}
      />

      <div className="grid grid-cols-7 gap-1">
        {weekdays.map((w, idx) => (
          <div
            key={idx}
            className="flex h-4 items-center justify-center text-[10px] font-medium text-dq-secondary"
          >
            {w}
          </div>
        ))}
        {Array.from({ length: leadingBlanks }, (_, i) => (
          <div key={`blank-${i}`} className="h-[30px]" />
        ))}
        {Array.from({ length: daysInMonth }, (_, i) => {
          const dayNum = i + 1
          const d = new Date(year, monthIdx, dayNum)
          const key = formatLocalDayKey(d)
          const isToday = key === currentDayKey
          const isFuture = key > currentDayKey
          const dow = d.getDay()
          const isWeekend = dow === 0 || dow === 6
          const status = statusForDay(key, currentDayKey, todayStatus, history, leaves, restDays)
          return (
            <CalendarCell
              key={key}
              dayNumber={dayNum}
              status={status}
              isToday={isToday}
              isFuture={isFuture}
              isWeekend={isWeekend}
              selected={key === selectedDayKey}
              title={dayStatusLabel(status, isToday, language)}
              onClick={() => onSelectDay(key)}
            />
          )
        })}
      </div>

      <StatusLegend
        items={[
          { status: 'complete', label: t('达标', 'Met') },
          { status: 'excellent', label: t('优秀', 'Excellent') },
          { status: 'missed', label: t('未达标', 'Missed') },
          { status: 'leave', label: t('请假', 'Leave') },
          { status: 'rest', label: t('休息', 'Rest') },
        ]}
      />

      {sortedLeaves.length > 0 && (
        <div className="border-t border-dq-line pt-2 text-[11px]">
          <button
            type="button"
            onClick={() => setLeavesExpanded((v) => !v)}
            className="flex items-center gap-1 font-medium text-dq-secondary hover:text-dq-ink cursor-pointer"
          >
            {leavesExpanded ? <ChevronDown className="h-3 w-3" /> : <ChevronRight className="h-3 w-3" />}
            {t('请假记录', 'Leave records')} ({sortedLeaves.length})
          </button>
          {leavesExpanded && (
            <div className="mt-2 max-h-[180px] space-y-2 overflow-y-auto pr-0.5">
              {sortedLeaves.map((lv) => {
                const startDate = appleTimeToDate(lv.start)
                const endDate = new Date(startDate.getFullYear(), startDate.getMonth(), startDate.getDate() + lv.days)
                const endKey = formatLocalDayKey(endDate)
                const canCancel = canEdit && endKey > currentDayKey && onCancelRemainingLeave
                return (
                  <div key={lv.id} className="space-y-0.5 rounded-[8px] bg-dq-canvas/60 px-2.5 py-2">
                    <div className="flex items-center gap-2 text-dq-ink">
                      <span className="dq-tabular font-medium">
                        {startDate.toLocaleDateString(language === 'en' ? 'en-US' : 'zh-CN', {
                          month: 'short',
                          day: 'numeric',
                        })}
                      </span>
                      <span className="dq-tabular">{t(`${lv.days} 天`, `${lv.days} days`)}</span>
                      <span className="flex-1" />
                      <span className="text-dq-secondary">
                        {lv.carryForward ? t('结转', 'Carry') : t('跳过', 'Skip')}
                      </span>
                      {canCancel && (
                        <DQIconButton
                          onClick={() => onCancelRemainingLeave(lv.id)}
                          title={t('撤销今天及之后的请假', 'Cancel leave from today onward')}
                          className="!text-[11px]"
                        >
                          {t('撤销', 'Cancel')}
                        </DQIconButton>
                      )}
                    </div>
                    {lv.reason && <p className="break-words text-dq-secondary">{lv.reason}</p>}
                  </div>
                )
              })}
            </div>
          )}
        </div>
      )}
    </DQCard>
  )
}
