import { useEffect, useState } from 'react'
import { CornerDownRight, Leaf, Moon } from 'lucide-react'
import {
  ChoiceButton,
  DQButton,
  DQDialog,
  DQInput,
  DQSegmented,
  FieldError,
  FieldLabel,
  FormHeading,
} from '@/components/dq'
import { quotaApi } from '@/lib/quotaApi'
import {
  addDaysLocal,
  appleTimeToDate,
  formatLocalDayKey,
  leaveForDay,
  parseLocalDayKey,
} from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'

export function LeaveModal() {
  const sheet = useQuotaStore((s) => s.sheet)
  const setSheet = useQuotaStore((s) => s.setSheet)
  const workspace = useQuotaStore((s) => s.workspace)
  const run = useQuotaStore((s) => s.run)
  const language = useAppStore((s) => s.language)
  const t = useT()

  const isOpen = sheet?.kind === 'leave'
  const todayKey = workspace?.currentDayKey ?? formatLocalDayKey(new Date())

  const [mode, setMode] = useState<'leave' | 'rest'>('leave')
  const [startDay, setStartDay] = useState(todayKey)
  const [days, setDays] = useState('1')
  const [reason, setReason] = useState('')
  const [carryForward, setCarryForward] = useState(true)
  const [error, setError] = useState<string | null>(null)
  const [submitting, setSubmitting] = useState(false)

  useEffect(() => {
    if (!isOpen) return
    setMode('leave')
    setStartDay(sheet?.kind === 'leave' && sheet.startDay ? sheet.startDay : todayKey)
    setDays('1')
    setReason('')
    setCarryForward(true)
    setError(null)
    setSubmitting(false)
  }, [isOpen, sheet, todayKey])

  if (!workspace) return null

  const isBackdated = startDay < todayKey
  const parsedDays = /^\d+$/.test(days.trim()) ? Number(days.trim()) : NaN
  const validDays = !Number.isNaN(parsedDays) && parsedDays >= 1 && parsedDays <= 365
  const valid = validDays && (mode === 'rest' || reason.trim().length > 0)

  const headingTitle =
    mode === 'leave'
      ? isBackdated
        ? t('补请假', 'Record past leave')
        : t('请假', 'Take leave')
      : isBackdated
        ? t('补记休息', 'Record past rest')
        : t('安排休息', 'Schedule rest')

  const confirmTitle =
    mode === 'leave'
      ? isBackdated
        ? t('确认补请假', 'Record leave')
        : t('确认请假', 'Schedule leave')
      : isBackdated
        ? t('确认补记休息', 'Record rest')
        : t('确认休息', 'Schedule rest')

  const scheduledLeaves = workspace.leaves
    .filter((lv) => {
      const s = appleTimeToDate(lv.start)
      const endKey = formatLocalDayKey(new Date(s.getFullYear(), s.getMonth(), s.getDate() + lv.days))
      return endKey > todayKey
    })
    .sort((a, b) => a.start - b.start)

  const scheduledRestDays = workspace.restDays.filter((k) => k >= todayKey).sort()

  const handleConfirm = async () => {
    if (!valid || submitting) return
    setError(null)
    setSubmitting(true)
    try {
      const ws =
        mode === 'leave'
          ? await quotaApi.addLeave(startDay, parsedDays, reason.trim(), carryForward)
          : await quotaApi.addRest(startDay, parsedDays)
      useQuotaStore.getState().applyWorkspace(ws)
      useAppStore
        .getState()
        .showToast(
          mode === 'leave' ? t('已保存请假记录', 'Leave saved') : t('已安排休息日', 'Rest scheduled'),
          'success',
        )
      setSheet(null)
    } catch (e) {
      setError(
        e instanceof Error && e.message
          ? e.message
          : mode === 'leave'
            ? t('请假日期与已有记录重叠。', 'These dates overlap an existing leave.')
            : t('所选日期包含已有请假或休息记录。', 'Selected dates overlap existing leave or rest days.'),
      )
    } finally {
      setSubmitting(false)
    }
  }

  return (
    <DQDialog
      open={isOpen}
      title={t('请假 / 休息', 'Leave / Rest')}
      onClose={() => setSheet(null)}
      width={420}
      canvasBody
      hideTitleBar
      footer={
        <>
          <DQButton onClick={() => setSheet(null)}>{t('取消', 'Cancel')}</DQButton>
          <DQButton prominent disabled={!valid || submitting} onClick={() => void handleConfirm()}>
            {submitting ? t('保存中…', 'Saving…') : confirmTitle}
          </DQButton>
        </>
      }
    >
      <div className="space-y-4 pt-1">
        <div className="flex items-center justify-between gap-3">
          <FormHeading title={headingTitle} />
          <DQSegmented<'leave' | 'rest'>
            value={mode}
            onChange={(m) => {
              setMode(m)
              setError(null)
            }}
            options={[
              { value: 'leave', title: t('请假', 'Leave') },
              { value: 'rest', title: t('休息', 'Rest') },
            ]}
          />
        </div>

        {/* Scheduled leaves or rest days */}
        {mode === 'leave' && scheduledLeaves.length > 0 && (
          <div className="space-y-2">
            {scheduledLeaves.map((lv) => {
              const s = appleTimeToDate(lv.start)
              const coversToday = leaveForDay(todayKey, [lv]) !== null && lv.days > 1
              return (
                <div
                  key={lv.id}
                  className="flex items-center justify-between gap-3 rounded-[10px] border border-dq-line bg-dq-surface p-3"
                >
                  <div className="min-w-0 space-y-0.5">
                    <div className="dq-tabular text-[12px] font-medium text-dq-ink">
                      {s.toLocaleDateString(language === 'en' ? 'en-US' : 'zh-CN', {
                        month: 'short',
                        day: 'numeric',
                      })}{' '}
                      · {t(`${lv.days} 天`, `${lv.days} days`)}
                    </div>
                    <div className="truncate text-[12px] text-dq-secondary">{lv.reason}</div>
                  </div>
                  <DQButton
                    onClick={() =>
                      void run(
                        () => quotaApi.cancelRemainingLeave(lv.id),
                        t('已撤销剩余请假', 'Leave cancelled'),
                      )
                    }
                  >
                    {coversToday ? t('撤销剩余', 'Cancel remaining') : t('撤销请假', 'Cancel leave')}
                  </DQButton>
                </div>
              )
            })}
          </div>
        )}

        {mode === 'rest' && scheduledRestDays.length > 0 && (
          <div className="space-y-2">
            {scheduledRestDays.map((dayKey) => (
              <div
                key={dayKey}
                className="flex items-center justify-between gap-3 rounded-[10px] border border-dq-line bg-dq-surface p-3"
              >
                <span className="dq-tabular inline-flex items-center gap-1.5 text-[12px] font-medium text-dq-ink">
                  <Moon className="h-3.5 w-3.5 text-dq-rest" />
                  {parseLocalDayKey(dayKey).toLocaleDateString(language === 'en' ? 'en-US' : 'zh-CN', {
                    year: 'numeric',
                    month: 'short',
                    day: 'numeric',
                    weekday: 'short',
                  })}
                </span>
                <DQButton
                  onClick={() =>
                    void run(() => quotaApi.cancelRestDay(dayKey), t('已撤销休息日', 'Rest cancelled'))
                  }
                >
                  {t('撤销休息', 'Cancel rest')}
                </DQButton>
              </div>
            ))}
          </div>
        )}

        {/* Start Date + Days */}
        <div className="flex items-start gap-3.5">
          <div className="flex-1 space-y-2">
            <FieldLabel title={t('开始日期', 'START DATE')} />
            <DQInput
              type="date"
              value={startDay}
              onChange={(e) => {
                setStartDay(e.target.value)
                setError(null)
              }}
            />
            <div className="flex flex-wrap items-center gap-1.5">
              <DQButton onClick={() => setStartDay(addDaysLocal(todayKey, -1))}>
                {t('昨天', 'Yesterday')}
              </DQButton>
              <DQButton onClick={() => setStartDay(todayKey)}>{t('今天', 'Today')}</DQButton>
              <DQButton onClick={() => setStartDay(addDaysLocal(todayKey, 1))}>
                {t('明天', 'Tomorrow')}
              </DQButton>
            </div>
          </div>

          <div className="w-[120px] space-y-2">
            <FieldLabel title={mode === 'leave' ? t('请假天数', 'DAYS AWAY') : t('休息天数', 'REST DAYS')} />
            <DQInput
              type="number"
              min={1}
              max={365}
              value={days}
              onChange={(e) => {
                setDays(e.target.value)
                setError(null)
              }}
              className="dq-tabular"
            />
          </div>
        </div>

        {mode === 'leave' ? (
          <>
            <div className="space-y-1.5">
              <FieldLabel title={t('原因 *', 'Reason *')} />
              <textarea
                rows={2}
                value={reason}
                onChange={(e) => setReason(e.target.value)}
                placeholder={t('记录这次请假的原因', 'What are you taking time off for?')}
                className="dq-input resize-none"
              />
            </div>

            <div className="space-y-2">
              <FieldLabel title={t('请假期间的基本量', 'BASELINE DURING LEAVE')} />
              <div className="grid grid-cols-2 gap-2.5">
                <ChoiceButton
                  title={t('往后结转', 'Carry forward')}
                  icon={<CornerDownRight className="h-3.5 w-3.5" />}
                  selected={carryForward}
                  onClick={() => setCarryForward(true)}
                />
                <ChoiceButton
                  title={t('直接跳过', 'Skip')}
                  icon={<Leaf className="h-3.5 w-3.5" />}
                  selected={!carryForward}
                  onClick={() => setCarryForward(false)}
                />
              </div>
            </div>
          </>
        ) : null}

        {error && <FieldError message={error} />}
      </div>
    </DQDialog>
  )
}
