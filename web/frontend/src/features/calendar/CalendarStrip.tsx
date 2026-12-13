import { useEffect, useState } from 'react'
import { BarChart2 } from 'lucide-react'
import { DQCard, DQIconButton, DQPager, StatusLegend } from '@/components/dq'
import {
  formatLocalDayKey,
  leaveForDay,
  parseLocalDayKey,
  statusForDay,
} from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'
import { CalendarCell, dayStatusLabel } from './CalendarCell'

interface CalendarStripProps {
  selectedDayKey: string
  onSelectDay: (dayKey: string) => void
}

export function CalendarStrip({ selectedDayKey, onSelectDay }: CalendarStripProps) {
  const workspace = useQuotaStore((s) => s.workspace)
  const setSheet = useQuotaStore((s) => s.setSheet)
  const language = useAppStore((s) => s.language)
  const t = useT()

  const [month, setMonth] = useState<Date>(() => parseLocalDayKey(selectedDayKey))

  useEffect(() => {
    const sel = parseLocalDayKey(selectedDayKey)
    if (sel.getFullYear() !== month.getFullYear() || sel.getMonth() !== month.getMonth()) {
      setMonth(new Date(sel.getFullYear(), sel.getMonth(), 1))
    }
  }, [selectedDayKey])

  if (!workspace) return null

  const year = month.getFullYear()
  const monthIdx = month.getMonth()
  const daysInMonth = new Date(year, monthIdx + 1, 0).getDate()
  const todayDate = parseLocalDayKey(workspace.currentDayKey)
  const isCurrentMonth =
    year === todayDate.getFullYear() && monthIdx === todayDate.getMonth()

  const monthTitle = new Date(year, monthIdx, 1).toLocaleDateString(
    language === 'en' ? 'en-US' : 'zh-CN',
    { year: 'numeric', month: 'long' },
  )

  const shiftMonth = (delta: number) => {
    setMonth(new Date(year, monthIdx + delta, 1))
  }

  return (
    <DQCard className="space-y-2 px-3 py-2.5">
      <div className="flex items-center justify-between gap-2">
        <DQPager
          title={monthTitle}
          currentTitle={t('本月', 'This month')}
          isCurrent={isCurrentMonth}
          titleWidth={language === 'zh' ? 84 : 116}
          previousHelp={t('上月', 'Previous month')}
          nextHelp={t('下月', 'Next month')}
          onPrevious={() => shiftMonth(-1)}
          onNext={() => shiftMonth(1)}
          onCurrent={() => {
            setMonth(new Date(todayDate.getFullYear(), todayDate.getMonth(), 1))
            onSelectDay(workspace.currentDayKey)
          }}
        />
        <DQIconButton
          onClick={() =>
            setSheet({
              kind: 'learningRecords',
              goalId: workspace.selectedGoalID,
              anchorDay: isCurrentMonth
                ? workspace.currentDayKey
                : formatLocalDayKey(new Date(year, monthIdx, 1)),
              selectedDay: null,
            })
          }
          title={t('日历与统计', 'Calendar and statistics')}
        >
          <BarChart2 className="h-3.5 w-3.5" />
          <span>{t('学习记录', 'Learning records')}</span>
        </DQIconButton>
      </div>

      <div className="overflow-x-auto pb-0.5">
        <div
          className="grid min-w-[540px] gap-[3px]"
          style={{ gridTemplateColumns: `repeat(${daysInMonth}, minmax(0, 1fr))` }}
        >
        {Array.from({ length: daysInMonth }, (_, i) => {
          const dayNum = i + 1
          const d = new Date(year, monthIdx, dayNum)
          const key = formatLocalDayKey(d)
          const isToday = key === workspace.currentDayKey
          const isFuture = key > workspace.currentDayKey
          const status = statusForDay(
            key,
            workspace.currentDayKey,
            workspace.todayStatus,
            workspace.history,
            workspace.leaves,
            workspace.restDays,
          )
          const lv = leaveForDay(key, workspace.leaves)
          const dateLabel = d.toLocaleDateString(language === 'en' ? 'en-US' : 'zh-CN', {
            month: 'short',
            day: 'numeric',
            weekday: 'short',
          })
          return (
            <CalendarCell
              key={key}
              dayNumber={dayNum}
              status={status}
              isToday={isToday}
              isFuture={isFuture}
              selected={key === selectedDayKey}
              compact
              title={`${dateLabel} · ${lv ? lv.reason : dayStatusLabel(status, isToday, language)}`}
              onClick={() => {
                if (key <= workspace.currentDayKey) {
                  onSelectDay(key)
                } else {
                  setSheet({
                    kind: 'learningRecords',
                    goalId: workspace.selectedGoalID,
                    anchorDay: key,
                    selectedDay: key,
                  })
                }
              }}
            />
          )
        })}
        </div>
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
    </DQCard>
  )
}
