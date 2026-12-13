import { useEffect, useRef, useState } from 'react'
import { Check, ChevronDown, Crosshair, Plus, SlidersHorizontal } from 'lucide-react'
import { quotaApi } from '@/lib/quotaApi'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'

export function GoalContextPicker() {
  const workspace = useQuotaStore((s) => s.workspace)
  const run = useQuotaStore((s) => s.run)
  const setSheet = useQuotaStore((s) => s.setSheet)
  const setRoute = useAppStore((s) => s.setRoute)
  const t = useT()

  const [open, setOpen] = useState(false)
  const ref = useRef<HTMLDivElement>(null)

  useEffect(() => {
    if (!open) return
    const onDoc = (e: MouseEvent) => {
      if (ref.current && !ref.current.contains(e.target as Node)) setOpen(false)
    }
    document.addEventListener('mousedown', onDoc)
    return () => document.removeEventListener('mousedown', onDoc)
  }, [open])

  const activeGoals = (workspace?.goals ?? []).filter((g) => !g.isComplete)
  const activeGoal = workspace?.goals.find((g) => g.id === workspace.selectedGoalID)
  const title = activeGoal?.title ?? t('选择目标', 'Choose a goal')

  return (
    <div ref={ref} className="relative">
      <button
        type="button"
        onClick={() => setOpen((v) => !v)}
        title={t(`${title} · 切换学习目标`, `${title} · Switch learning goal`)}
        className="inline-flex max-w-[260px] items-center gap-2 rounded-full border border-[color-mix(in_srgb,var(--dq-accent)_14%,transparent)] bg-[linear-gradient(90deg,var(--dq-soft),color-mix(in_srgb,var(--dq-accent)_4%,transparent))] py-[3px] pr-[11px] pl-[6px] cursor-pointer transition-colors hover:border-[color-mix(in_srgb,var(--dq-accent)_30%,transparent)]"
      >
        <span className="flex h-[20px] w-[20px] shrink-0 items-center justify-center rounded-full bg-[linear-gradient(135deg,var(--dq-accent-fill),color-mix(in_srgb,var(--dq-accent-fill)_75%,transparent))] text-white">
          <Crosshair className="h-[10px] w-[10px] stroke-[2.2]" />
        </span>
        <span className="truncate text-[16px] font-semibold tracking-[-0.5px] text-dq-goal-title">
          {title}
        </span>
        <ChevronDown className="h-[11px] w-[11px] shrink-0 text-dq-secondary" />
      </button>

      {open && (
        <div className="absolute left-0 top-[calc(100%+6px)] z-30 min-w-[200px] rounded-[10px] border border-dq-line bg-dq-surface p-1 shadow-xl">
          {activeGoals.map((goal) => {
            const selected = goal.id === activeGoal?.id
            return (
              <button
                key={goal.id}
                type="button"
                onClick={async () => {
                  setOpen(false)
                  if (!selected) {
                    setSheet(null)
                    await run(() => quotaApi.selectGoal(goal.id))
                    setRoute({ kind: 'workspace' })
                  }
                }}
                className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-[12.5px] text-dq-ink hover:bg-dq-hover cursor-pointer"
              >
                <span className="w-3.5 shrink-0 text-dq-accent">
                  {selected && <Check className="h-3.5 w-3.5 stroke-[2.4]" />}
                </span>
                <span className="truncate flex-1">{goal.title}</span>
              </button>
            )
          })}
          {activeGoals.length > 0 && <div className="my-1 h-px bg-dq-line" />}
          <button
            type="button"
            onClick={() => {
              setOpen(false)
              setSheet({ kind: 'newGoal' })
            }}
            className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-[12.5px] text-dq-ink hover:bg-dq-hover cursor-pointer"
          >
            <Plus className="h-3.5 w-3.5 text-dq-secondary" />
            <span>{t('新建目标', 'New goal')}</span>
          </button>
          <button
            type="button"
            onClick={() => {
              setOpen(false)
              setRoute({ kind: 'goals' })
            }}
            className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-[12.5px] text-dq-ink hover:bg-dq-hover cursor-pointer"
          >
            <SlidersHorizontal className="h-3.5 w-3.5 text-dq-secondary" />
            <span>{t('管理目标', 'Manage goals')}</span>
          </button>
        </div>
      )}
    </div>
  )
}
