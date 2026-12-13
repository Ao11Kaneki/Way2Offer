import { useEffect } from 'react'
import { Check, ExternalLink, Plus, RefreshCw } from 'lucide-react'
import { DQCard, DQIconButton, ProgressBar } from '@/components/dq'
import { quotaApi } from '@/lib/quotaApi'
import { useQuotaStore } from '@/stores/useQuotaStore'

/**
 * Compact WidgetKit-style daily progress card served at /widget.
 * Suitable as a pinned browser tab, PWA mini-window, or dashboard iframe.
 */
export function WidgetView() {
  const workspace = useQuotaStore((s) => s.workspace)
  const loading = useQuotaStore((s) => s.loading)
  const load = useQuotaStore((s) => s.load)
  const run = useQuotaStore((s) => s.run)

  useEffect(() => {
    void load()
  }, [load])

  const goal = workspace?.goals.find((g) => g.id === workspace.selectedGoalID) ?? null
  const phase = workspace?.phases.find((p) => p.id === workspace.activePhaseID) ?? null
  const activeTasks = (workspace?.tasks ?? []).filter((t) => t.isActionable && !t.learningState)
  const doneCount = workspace?.baselineDone ?? 0
  const totalCount = workspace?.baselineTotal ?? 0
  const ratio = workspace?.baselineProgress ?? 0

  return (
    <div className="flex min-h-full w-full items-center justify-center bg-dq-canvas p-4">
      <DQCard radius={16} className="w-full max-w-[380px] space-y-3.5 p-4 shadow-lg">
        <div className="flex items-start justify-between gap-2">
          <div className="min-w-0">
            <div className="flex items-center gap-1.5">
              <img src="/way2offer-icon.png" alt="Way2Offer" className="h-4 w-4 rounded-[4px]" />
              <span className="truncate text-[14px] font-semibold text-dq-ink">
                {goal ? goal.title : 'Way2Offer 今日配额'}
              </span>
            </div>
            <div className="dq-tabular mt-0.5 text-[11px] text-dq-secondary">
              {workspace?.currentDayKey || '今日'}
              {phase ? ` · ${phase.name}` : ''}
            </div>
          </div>

          <div className="flex shrink-0 items-center gap-1">
            <DQIconButton onClick={() => void load()} disabled={loading} title="刷新">
              <RefreshCw className={`h-3.5 w-3.5 ${loading ? 'animate-spin' : ''}`} />
            </DQIconButton>
            <DQIconButton onClick={() => (window.location.href = '/')} title="打开完整工作台">
              <ExternalLink className="h-3.5 w-3.5" />
            </DQIconButton>
          </div>
        </div>

        <div className="space-y-1.5">
          <div className="dq-tabular flex items-baseline justify-between text-[12px]">
            <span className="font-medium text-dq-ink">
              今日必做 {doneCount} / {totalCount} 项
            </span>
            <span className="font-semibold text-dq-accent">{Math.round(ratio * 100)}%</span>
          </div>
          <ProgressBar value={ratio} height={6} />
        </div>

        {activeTasks.length === 0 ? (
          <div className="py-6 text-center text-[12px] text-dq-secondary">
            暂无进行中的每日配额任务
          </div>
        ) : (
          <div className="max-h-[260px] space-y-1.5 overflow-y-auto pr-0.5">
            {activeTasks.map((task) => {
              const unitText = task.unit === 'minutes' ? '分钟' : task.countUnit || '项'
              return (
                <div
                  key={task.id}
                  className="flex items-center justify-between gap-2 rounded-[9px] border border-dq-line bg-dq-canvas px-2.5 py-2"
                >
                  <button
                    type="button"
                    onClick={() => void run(() => quotaApi.toggleComplete(task.id))}
                    className={`flex h-[18px] w-[18px] shrink-0 items-center justify-center rounded-full border cursor-pointer ${
                      task.isDone
                        ? 'border-dq-success bg-dq-success text-white'
                        : 'border-dq-secondary/50 bg-dq-surface hover:border-dq-accent'
                    }`}
                    title={task.isDone ? '取消完成' : '标记达标'}
                  >
                    {task.isDone && <Check className="h-3 w-3 stroke-[2.5]" />}
                  </button>
                  <span
                    className={`min-w-0 flex-1 truncate text-[12.5px] ${
                      task.isDone ? 'text-dq-secondary line-through' : 'font-medium text-dq-ink'
                    }`}
                  >
                    {task.title}
                  </span>
                  <span className="dq-tabular shrink-0 text-[11px] text-dq-secondary">
                    {task.completed}/{task.totalTarget} {unitText}
                  </span>
                  <button
                    type="button"
                    onClick={() => void run(() => quotaApi.incrementTask(task.id))}
                    className="flex h-[22px] w-[22px] shrink-0 items-center justify-center rounded-[6px] border border-dq-line bg-dq-surface text-dq-accent hover:bg-dq-soft cursor-pointer"
                    title="+1"
                  >
                    <Plus className="h-3 w-3" />
                  </button>
                </div>
              )
            })}
          </div>
        )}
      </DQCard>
    </div>
  )
}
