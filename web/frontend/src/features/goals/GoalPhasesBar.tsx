import { CheckCircle2, Settings2 } from 'lucide-react'
import { DQIconButton } from '@/components/dq'
import { quotaApi } from '@/lib/quotaApi'
import { useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'

export function GoalPhasesBar() {
  const workspace = useQuotaStore((s) => s.workspace)
  const run = useQuotaStore((s) => s.run)
  const setSheet = useQuotaStore((s) => s.setSheet)
  const t = useT()

  const phases = workspace?.phases ?? []
  if (phases.length === 0) return null

  const activeID = workspace?.activePhaseID
  const ordered = [...phases].sort((a, b) => {
    const rank = (p: typeof a) => (p.id === activeID ? 0 : p.endedAt ? 2 : 1)
    return rank(a) - rank(b)
  })

  return (
    <div className="flex items-center gap-2 overflow-x-auto py-[1px]">
      {ordered.map((phase) => {
        const isActive = phase.id === activeID && !phase.endedAt
        const studied = workspace?.phaseStats[phase.id]?.studiedDays ?? 0
        if (phase.endedAt) {
          return (
            <button
              key={phase.id}
              type="button"
              onClick={() => setSheet({ kind: 'managePhases' })}
              title={t(`${phase.name}（已结束 · 已学 ${studied} 天）`, `${phase.name} (Ended · ${studied}d)`)}
              className="inline-flex shrink-0 items-center gap-1 rounded-full border border-dq-line/70 bg-dq-soft/55 px-2 py-1 text-[10.5px] text-dq-secondary cursor-pointer hover:bg-dq-hover"
            >
              <CheckCircle2 className="h-[10px] w-[10px] opacity-75" />
              <span className="font-medium">{phase.name}</span>
              {phase.note && <span className="max-w-[90px] truncate text-[9.5px] opacity-80">{phase.note}</span>}
              <span className="rounded-full bg-dq-line/60 px-1.5 py-[1px] text-[9px]">{t('已结束', 'Ended')}</span>
            </button>
          )
        }
        if (isActive) {
          return (
            <button
              key={phase.id}
              type="button"
              onClick={() => setSheet({ kind: 'managePhases' })}
              className="flex shrink-0 flex-col items-start gap-[2px] rounded-[10px] border border-[color-mix(in_srgb,var(--dq-accent)_45%,transparent)] bg-[color-mix(in_srgb,var(--dq-accent)_11%,transparent)] px-3 py-1.5 text-left cursor-pointer"
            >
              <div className="flex items-center gap-1.5">
                <span className="h-[6px] w-[6px] rounded-full bg-dq-accent" />
                <span className="text-[13px] font-semibold text-dq-ink">{phase.name}</span>
                {phase.note && <span className="max-w-[120px] truncate text-[10.5px] text-dq-secondary">{phase.note}</span>}
              </div>
              <span className="dq-tabular text-[10.5px] font-medium text-dq-accent">
                {t(`当前状态 · 已学 ${studied} 天`, `Active · ${studied} study days`)}
              </span>
            </button>
          )
        }
        return (
          <button
            key={phase.id}
            type="button"
            onClick={() => void run(() => quotaApi.activatePhase(phase.id), t(`已切换到「${phase.name}」`, `Switched to "${phase.name}"`))}
            title={t(`点击切换到「${phase.name}」`, `Switch to "${phase.name}"`)}
            className="flex shrink-0 flex-col items-start gap-[2px] rounded-[9px] border border-dq-line bg-dq-surface px-2.5 py-[5px] text-left cursor-pointer transition-colors hover:bg-dq-hover"
          >
            <div className="flex items-center gap-1.5">
              <span className="text-[12px] font-medium text-dq-ink">{phase.name}</span>
              {phase.note && <span className="max-w-[100px] truncate text-[10px] text-dq-secondary">{phase.note}</span>}
            </div>
            <span className="dq-tabular text-[10px] text-dq-secondary">
              {t(`已学 ${studied} 天`, `${studied} study days`)}
            </span>
          </button>
        )
      })}
      <DQIconButton
        onClick={() => setSheet({ kind: 'managePhases' })}
        title={t('管理目标状态', 'Manage phases')}
        className="shrink-0"
      >
        <Settings2 className="h-3.5 w-3.5" />
      </DQIconButton>
    </div>
  )
}
