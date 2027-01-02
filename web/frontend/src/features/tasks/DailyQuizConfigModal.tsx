import { useEffect, useState } from 'react'
import { Check, Minus, Plus } from 'lucide-react'
import { DQButton, DQDialog, DQIconButton, DQSwitch } from '@/components/dq'
import type { DailyQuizSpec } from '@/lib/quotaTypes'
import { useT } from '@/stores/useAppStore'
import { useDailyQuizStore } from '@/stores/useDailyQuizStore'
import { useQuotaStore } from '@/stores/useQuotaStore'

const SEC_META = [
  { key: 'projectQuota', sec: '项目', color: '#165A9E' },
  { key: 'knowledgeQuota', sec: '八股', color: '#1D7A6C' },
  { key: 'algorithmQuota', sec: '算法', color: '#6A5ACD' },
  { key: 'experienceQuota', sec: '实习/正职', color: '#C25E7A' },
] as const

export function DailyQuizConfigModal() {
  const t = useT()
  const modal = useDailyQuizStore((s) => s.modal)
  const setModal = useDailyQuizStore((s) => s.setModal)
  const overview = useDailyQuizStore((s) => s.overview)
  const busy = useDailyQuizStore((s) => s.busy)
  const saveConfig = useDailyQuizStore((s) => s.saveConfig)
  const workspace = useQuotaStore((s) => s.workspace)

  const open = modal === 'config'
  const existingTask =
    workspace?.tasks.find((x) => x.dailyQuiz != null) ??
    workspace?.archivedTasks.find((x) => x.dailyQuiz != null) ??
    null

  const [enabled, setEnabled] = useState(true)
  const [completionRequired, setCompletionRequired] = useState(true)
  const [regenerateToday, setRegenerateToday] = useState(false)
  const [spec, setSpec] = useState<DailyQuizSpec>(() => ({
    projectQuota: 3,
    knowledgeQuota: 5,
    algorithmQuota: 2,
    experienceQuota: 0,
    reviewRatioCap: 0.4,
    onlyMemorizationBank: true,
    projectIDs: [],
    experienceIDs: [],
  }))

  useEffect(() => {
    if (!open) return
    const base = existingTask?.dailyQuiz ?? overview?.spec ?? overview?.defaultSpec
    if (base) {
      setSpec({
        projectQuota: base.projectQuota,
        knowledgeQuota: base.knowledgeQuota,
        algorithmQuota: base.algorithmQuota,
        experienceQuota: base.experienceQuota,
        reviewRatioCap: base.reviewRatioCap ?? 0.4,
        onlyMemorizationBank: base.onlyMemorizationBank ?? true,
        projectIDs: base.projectIDs ?? [],
        experienceIDs: base.experienceIDs ?? [],
      })
    }
    setEnabled(existingTask ? existingTask.learningState == null : true)
    setCompletionRequired(existingTask?.completionRequired ?? true)
    setRegenerateToday(false)
  }, [open, existingTask, overview])

  if (!open) return null

  const total = spec.projectQuota + spec.knowledgeQuota + spec.algorithmQuota + spec.experienceQuota
  const avail = overview?.analytics.availableBySection ?? {}
  const hasTodayStarted = Boolean(overview?.todaySession?.events?.some((e) => Boolean(e.disposition)))

  const toggleID = (list: string[] | undefined, id: string) => {
    const cur = list ?? []
    return cur.includes(id) ? cur.filter((x) => x !== id) : [...cur, id]
  }

  return (
    <DQDialog
      open={open}
      canvasBody
      workspace
      fitContent
      title={t('每日小测配比设置', 'Daily Quiz Configuration')}
      onClose={() => setModal(null)}
      width={500}
    >
      <div className="space-y-4">
        <div className="flex items-center justify-between rounded-[10px] border border-dq-line bg-dq-canvas px-3.5 py-2.5">
          <div className="text-[13px] font-semibold text-dq-ink">{t('在每日任务中固定每日小测', 'Pin Daily Quiz in Daily Tasks')}</div>
          <DQSwitch checked={enabled} onChange={setEnabled} />
        </div>

        <div className="space-y-2">
          <div className="flex items-center justify-between text-[12px]">
            <span className="font-semibold text-dq-ink">{t('各分区每日抽题数', 'Questions per Section')}</span>
            <span className="dq-tabular font-semibold text-dq-accent">
              {t(`每日共 ${total} 题`, `Total ${total} Qs`)}
            </span>
          </div>

          <div className="space-y-1.5 rounded-[11px] border border-dq-line bg-dq-surface p-2.5">
            {SEC_META.map((m) => {
              const val = spec[m.key]
              const av = avail[m.sec] ?? 0
              const pct = total > 0 ? Math.round((val * 100) / total) : 0
              return (
                <div key={m.key} className="flex items-center justify-between gap-2 py-1">
                  <div className="flex items-center gap-2 min-w-0">
                    <span className="h-2.5 w-2.5 shrink-0 rounded-full" style={{ backgroundColor: m.color }} />
                    <span className="text-[13px] font-medium text-dq-ink">{m.sec}</span>
                    <span className="dq-tabular text-[11px] text-dq-secondary">
                      {t(`可用 ${av} 题`, `${av} avail`)} · {pct}%
                    </span>
                  </div>
                  <div className="flex items-center gap-1.5">
                    <DQIconButton
                      disabled={val <= 0}
                      onClick={() => setSpec({ ...spec, [m.key]: Math.max(0, val - 1) })}
                    >
                      <Minus className="h-3 w-3" />
                    </DQIconButton>
                    <input
                      type="number"
                      min={0}
                      max={100}
                      value={val}
                      onChange={(e) => {
                        const n = Math.max(0, Math.min(100, Number(e.target.value) || 0))
                        setSpec({ ...spec, [m.key]: n })
                      }}
                      className="dq-tabular w-12 rounded-[6px] border border-dq-line bg-dq-canvas py-0.5 text-center text-[12.5px] font-semibold text-dq-ink outline-none"
                    />
                    <DQIconButton
                      disabled={val >= 100}
                      onClick={() => setSpec({ ...spec, [m.key]: Math.min(100, val + 1) })}
                    >
                      <Plus className="h-3 w-3" />
                    </DQIconButton>
                  </div>
                </div>
              )
            })}

            {total > 0 && (
              <div className="mt-1 flex h-2 w-full overflow-hidden rounded-full bg-dq-canvas">
                {SEC_META.filter((m) => spec[m.key] > 0).map((m) => (
                  <div
                    key={m.key}
                    style={{ width: `${(spec[m.key] / total) * 100}%`, backgroundColor: m.color }}
                  />
                ))}
              </div>
            )}
          </div>
        </div>

        <div className="space-y-2.5 rounded-[11px] border border-dq-line bg-dq-surface p-3 text-[12.5px]">
          <div className="flex items-center justify-between">
            <span>{t('仅从背诵题库抽题', 'Draw from Memorization Bank only')}</span>
            <DQSwitch
              checked={spec.onlyMemorizationBank}
              onChange={(v) => setSpec({ ...spec, onlyMemorizationBank: v })}
            />
          </div>
          <div className="flex items-center justify-between">
            <span>{t('计入每日达标底线', 'Count toward daily baseline')}</span>
            <DQSwitch checked={completionRequired} onChange={setCompletionRequired} />
          </div>
          <div className="flex items-center justify-between gap-2">
            <span>{t('复习题上限', 'Review cap')}</span>
            <div className="flex items-center gap-1">
              {[0.2, 0.4, 0.6].map((r) => (
                <button
                  key={r}
                  type="button"
                  onClick={() => setSpec({ ...spec, reviewRatioCap: r })}
                  className={`dq-tabular rounded-[6px] px-2 py-0.5 text-[11.5px] font-medium cursor-pointer ${
                    Math.abs(spec.reviewRatioCap - r) < 0.05
                      ? 'bg-dq-accent-fill text-white'
                      : 'border border-dq-line bg-dq-canvas text-dq-secondary hover:bg-dq-hover'
                  }`}
                >
                  {Math.round(r * 100)}%
                </button>
              ))}
            </div>
          </div>
        </div>

        {(overview?.projects.length ?? 0) > 1 && spec.projectQuota > 0 && (
          <div className="space-y-1.5">
            <div className="text-[11.5px] font-medium text-dq-secondary">{t('限定项目', 'Filter projects')}</div>
            <div className="flex flex-wrap gap-1.5">
              {overview!.projects.map((p) => {
                const sel = (spec.projectIDs ?? []).includes(p.id)
                return (
                  <button
                    key={p.id}
                    type="button"
                    onClick={() => setSpec({ ...spec, projectIDs: toggleID(spec.projectIDs, p.id) })}
                    className={`rounded-full border px-2.5 py-1 text-[11.5px] cursor-pointer ${
                      sel ? 'border-dq-accent bg-dq-soft text-dq-accent font-medium' : 'border-dq-line bg-dq-canvas text-dq-secondary'
                    }`}
                  >
                    {p.name}
                  </button>
                )
              })}
            </div>
          </div>
        )}

        {hasTodayStarted && (
          <label className="flex items-center gap-2 text-[12px] text-dq-secondary cursor-pointer">
            <input
              type="checkbox"
              checked={regenerateToday}
              onChange={(e) => setRegenerateToday(e.target.checked)}
              className="accent-dq-accent"
            />
            <span>{t('重置今日小测卷', 'Regenerate today’s quiz')}</span>
          </label>
        )}

        <div className="flex items-center justify-end gap-2 pt-1 pb-2">
          <DQButton
            prominent
            disabled={busy || total < 1 || total > 100}
            icon={<Check className="h-3.5 w-3.5" />}
            onClick={async () => {
              const ok = await saveConfig({ enabled, completionRequired, spec, regenerateToday })
              if (ok) setModal(null)
            }}
          >
            {t('保存配比', 'Save')}
          </DQButton>
        </div>
      </div>
    </DQDialog>
  )
}
