import { useEffect, useState } from 'react'
import { Check } from 'lucide-react'
import { DQButton, FieldError } from '@/components/dq'
import { quotaApi } from '@/lib/quotaApi'
import {
  addDaysLocal,
  type DayLearningRecord,
  type TaskNote,
} from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'
import {
  buildBackfillPayload,
  createInlineBackfillDraft,
  isBackfillDraftValid,
  type InlineBackfillDraft,
} from '@/features/tasks/inlineBackfillDraft'
import { InlineBackfillTaskRow } from '@/features/tasks/InlineBackfillTaskRow'

interface BackfillEditorProps {
  dayKey: string
  currentDayKey?: string
  onChangeDay?: (nextDay: string) => void
  template: DayLearningRecord
  existingNotes: TaskNote[]
  onCancel: () => void
  onSaved: () => void
}

export function BackfillEditor({
  dayKey,
  currentDayKey,
  onChangeDay,
  template,
  existingNotes,
  onCancel,
  onSaved,
}: BackfillEditorProps) {
  const workspace = useQuotaStore((s) => s.workspace)
  const applyWorkspace = useQuotaStore((s) => s.applyWorkspace)
  const showToast = useAppStore((s) => s.showToast)
  const t = useT()

  const [draft, setDraft] = useState<InlineBackfillDraft>(() =>
    createInlineBackfillDraft(dayKey, template, existingNotes, workspace),
  )
  const [saving, setSaving] = useState(false)
  const [err, setErr] = useState<string | null>(null)

  useEffect(() => {
    setDraft(createInlineBackfillDraft(dayKey, template, existingNotes, workspace))
    setErr(null)
  }, [dayKey, template, existingNotes])

  const maxDayKey = currentDayKey ? addDaysLocal(currentDayKey, -1) : undefined

  const handleSave = async () => {
    setErr(null)
    if (!isBackfillDraftValid(draft)) {
      setErr(t('完成量须为 0–1000000 的整数', 'Amounts must be integers between 0 and 1,000,000'))
      return
    }
    const { rows, notes } = buildBackfillPayload(draft)
    setSaving(true)
    try {
      const res = await quotaApi.saveBackfill(dayKey, rows, notes, draft.creditLegacyCarry)
      applyWorkspace(res.workspace)
      showToast(t(`已保存 ${dayKey} 的补记`, `Backfill saved for ${dayKey}`))
      onSaved()
    } catch (e) {
      setErr(e instanceof Error ? e.message : t('保存补记失败', 'Failed to save backfill'))
    } finally {
      setSaving(false)
    }
  }

  return (
    <div className="space-y-3">
      {onChangeDay && maxDayKey && (
        <div className="flex flex-wrap items-center gap-2">
          <input
            type="date"
            value={dayKey}
            max={maxDayKey}
            onChange={(e) => {
              const v = e.target.value
              if (v && v <= maxDayKey) onChangeDay(v)
            }}
            className="dq-input !w-auto !py-1 text-[12px]"
          />
          {dayKey !== maxDayKey && (
            <DQButton onClick={() => onChangeDay(maxDayKey)}>{t('昨天', 'Yesterday')}</DQButton>
          )}
        </div>
      )}

      {template.inferred && !template.skipFreshQuota && (
        <label className="flex items-center gap-2 rounded-[9px] bg-dq-soft/60 px-3 py-1.5 text-[12px] text-dq-ink cursor-pointer">
          <input
            type="checkbox"
            checked={draft.creditLegacyCarry}
            onChange={(e) => setDraft({ ...draft, creditLegacyCarry: e.target.checked, dirty: true })}
            className="accent-dq-accent"
          />
          <span>{t('抵扣已有结转', 'Offset carryover')}</span>
        </label>
      )}

      {err && <FieldError message={err} />}
      {!err && draft.dirty && !isBackfillDraftValid(draft) && (
        <FieldError message={t('存在无效输入：完成量须为 0–1000000 的整数，备注不超过 10000 字', 'Invalid input: amounts must be integers between 0 and 1,000,000')} />
      )}

      {draft.record.tasks.length === 0 ? (
        <div className="rounded-[10px] border border-dashed border-dq-line py-8 text-center text-[12.5px] text-dq-secondary">
          {t('当天没有可补记的任务', 'No tasks to backfill on this day')}
        </div>
      ) : (
        <div className="space-y-[6px]">
          {draft.record.tasks.map((row) => (
            <InlineBackfillTaskRow key={row.id} row={row} draft={draft} onChange={setDraft} />
          ))}
        </div>
      )}

      <div className="flex items-center justify-end gap-2 pt-1">
        <DQButton
          onClick={() => {
            if (draft.dirty && !window.confirm(t('当前补记有未保存的修改，确认放弃？', 'Discard unsaved backfill changes?'))) return
            onCancel()
          }}
        >
          {t('取消', 'Cancel')}
        </DQButton>
        <DQButton
          prominent
          disabled={saving || !isBackfillDraftValid(draft) || !draft.dirty}
          icon={<Check className="h-3.5 w-3.5" />}
          onClick={() => void handleSave()}
        >
          {saving ? t('保存中…', 'Saving…') : t('保存补记', 'Save backfill')}
        </DQButton>
      </div>
    </div>
  )
}
