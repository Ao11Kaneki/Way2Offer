import { useState } from 'react'
import { Check, Sparkles } from 'lucide-react'
import { DQButton, DQCard, DQIconButton, DQInput, FieldError } from '@/components/dq'
import { quotaApi } from '@/lib/quotaApi'
import {
  dayRecordHasProgress,
  dayTaskTotalTarget,
  formatUnitLabel,
  type BackfillNoteInput,
  type BackfillRowInput,
  type DayLearningRecord,
  type TaskNote,
} from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'

interface BackfillEditorProps {
  dayKey: string
  template: DayLearningRecord
  existingNotes: TaskNote[]
  onCancel: () => void
  onSaved: () => void
}

export function BackfillEditor({
  dayKey,
  template,
  existingNotes,
  onCancel,
  onSaved,
}: BackfillEditorProps) {
  const applyWorkspace = useQuotaStore((s) => s.applyWorkspace)
  const showToast = useAppStore((s) => s.showToast)
  const language = useAppStore((s) => s.language)
  const t = useT()

  const [inputs, setInputs] = useState<Record<string, string>>(() => {
    const map: Record<string, string> = {}
    for (const r of template.tasks) {
      map[r.id] = dayRecordHasProgress(template, r) ? String(r.completed) : ''
    }
    return map
  })
  const [notes, setNotes] = useState<Record<string, string>>(() => {
    const map: Record<string, string> = {}
    for (const n of existingNotes) map[n.taskID] = n.content
    return map
  })
  const [creditLegacy, setCreditLegacy] = useState(false)
  const [saving, setSaving] = useState(false)
  const [err, setErr] = useState<string | null>(null)

  const handleSave = async () => {
    setErr(null)
    const rows: BackfillRowInput[] = []
    for (const r of template.tasks) {
      const raw = (inputs[r.id] ?? '').trim()
      if (raw === '') {
        rows.push({ taskID: r.id, completed: null })
      } else if (/^\d+$/.test(raw) && Number(raw) <= 1_000_000) {
        rows.push({ taskID: r.id, completed: Number(raw) })
      } else {
        setErr(t(`「${r.title}」的完成量须为 0–1000000 的整数`, `"${r.title}" must be an integer 0–1,000,000`))
        return
      }
    }
    const noteInputs: BackfillNoteInput[] = template.tasks.map((r) => ({
      taskID: r.id,
      title: r.title,
      content: notes[r.id] ?? '',
    }))
    setSaving(true)
    try {
      const res = await quotaApi.saveBackfill(dayKey, rows, noteInputs, creditLegacy)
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
      {template.inferred && !template.skipFreshQuota && (
        <label className="flex items-center gap-2 rounded-[9px] bg-dq-soft/60 px-3 py-2 text-[12px] text-dq-ink cursor-pointer">
          <input
            type="checkbox"
            checked={creditLegacy}
            onChange={(e) => setCreditLegacy(e.target.checked)}
            className="accent-dq-accent"
          />
          <span>{t('抵扣已有结转（仅在原欠账仍在时勾选）', 'Offset existing carryover')}</span>
        </label>
      )}

      {err && <FieldError message={err} />}

      {template.tasks.length === 0 ? (
        <div className="rounded-[10px] border border-dashed border-dq-line py-8 text-center text-[12.5px] text-dq-secondary">
          {t('当天没有可补记的任务', 'No tasks to backfill on this day')}
        </div>
      ) : (
        <div className="space-y-2">
          {template.tasks.map((row) => {
            const unit = formatUnitLabel(row.unit, row.countUnit, language)
            const totalTarget = dayTaskTotalTarget(row)
            return (
              <DQCard key={row.id} radius={11} className="space-y-2 p-3">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="min-w-0">
                    <div className="truncate text-[13px] font-semibold text-dq-ink">{row.title}</div>
                    <div className="dq-tabular text-[11px] text-dq-secondary">
                      {t(`配额 ${totalTarget} ${unit}`, `Quota ${totalTarget} ${unit}`)}
                      {row.carryOver > 0 ? ` · ${t(`含结转 ${row.carryOver}`, `incl. carry ${row.carryOver}`)}` : ''}
                    </div>
                  </div>
                  <div className="flex items-center gap-1.5">
                    <DQInput
                      type="text"
                      inputMode="numeric"
                      value={inputs[row.id] ?? ''}
                      onChange={(e) => setInputs((m) => ({ ...m, [row.id]: e.target.value }))}
                      placeholder={t('留空=未记', 'blank')}
                      className="dq-tabular !w-[84px] !py-1.5 text-right text-[12.5px]"
                    />
                    <span className="text-[11.5px] text-dq-secondary">{unit}</span>
                    {totalTarget > 0 && (
                      <DQIconButton
                        active
                        onClick={() => setInputs((m) => ({ ...m, [row.id]: String(totalTarget) }))}
                        title={t('一键补齐基本量', 'Fill baseline')}
                      >
                        <Sparkles className="h-3 w-3" />
                        <span>{t('补齐', 'Fill')}</span>
                      </DQIconButton>
                    )}
                  </div>
                </div>
                <DQInput
                  value={notes[row.id] ?? ''}
                  onChange={(e) => setNotes((m) => ({ ...m, [row.id]: e.target.value }))}
                  placeholder={t('当天学习备注（选填）', 'Note for this day (optional)')}
                  className="!py-1.5 text-[12px]"
                />
              </DQCard>
            )
          })}
        </div>
      )}

      <div className="flex items-center justify-end gap-2 pt-1">
        <DQButton onClick={onCancel}>{t('取消', 'Cancel')}</DQButton>
        <DQButton
          prominent
          disabled={saving || template.tasks.length === 0}
          icon={<Check className="h-3.5 w-3.5" />}
          onClick={() => void handleSave()}
        >
          {saving ? t('保存中…', 'Saving…') : t('保存补记', 'Save backfill')}
        </DQButton>
      </div>
    </div>
  )
}
