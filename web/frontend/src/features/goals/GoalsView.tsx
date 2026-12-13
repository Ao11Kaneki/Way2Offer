import { useState } from 'react'
import {
  BadgeCheck,
  BookText,
  Calendar,
  CheckCircle2,
  Crosshair,
  ListChecks,
  MoreHorizontal,
  Pencil,
  Plus,
  Settings2,
  Trash2,
} from 'lucide-react'
import { DQButton, DQCard, DQDialog, DQIconButton, DQSegmented, EmptyState, PageHeader } from '@/components/dq'
import { quotaApi } from '@/lib/quotaApi'
import type { GoalSummary } from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'

export function GoalsView() {
  const workspace = useQuotaStore((s) => s.workspace)
  const run = useQuotaStore((s) => s.run)
  const setSheet = useQuotaStore((s) => s.setSheet)
  const setRoute = useAppStore((s) => s.setRoute)
  const t = useT()

  const [tab, setTab] = useState<'active' | 'completed'>('active')
  const [inspectedGoalID, setInspectedGoalID] = useState<string | null>(null)
  const [menuGoalID, setMenuGoalID] = useState<string | null>(null)
  const [confirmComplete, setConfirmComplete] = useState<GoalSummary | null>(null)
  const [confirmDelete, setConfirmDelete] = useState<GoalSummary | null>(null)

  const goals = workspace?.goals ?? []
  const activeCount = goals.filter((g) => !g.isComplete).length
  const completedCount = goals.filter((g) => g.isComplete).length
  const visible = goals.filter((g) => (tab === 'completed' ? g.isComplete : !g.isComplete))

  const inspectedGoal =
    visible.find((g) => g.id === inspectedGoalID) ??
    (tab === 'active' ? visible.find((g) => g.id === workspace?.selectedGoalID) : undefined) ??
    visible[0] ??
    null

  return (
    <div className="h-full overflow-y-auto bg-dq-canvas" onClick={() => setMenuGoalID(null)}>
      <div className="mx-auto flex max-w-[1080px] flex-col gap-[18px] p-[22px]">
        <PageHeader
          title={t('学习目标', 'Learning goals')}
          subtitle={t(`${activeCount} 个进行中 · ${completedCount} 个已完成`, `${activeCount} active · ${completedCount} completed`)}
          trailing={
            <div className="flex items-center gap-2.5">
              <DQSegmented
                value={tab}
                onChange={setTab}
                options={[
                  { value: 'active', title: t('进行中', 'Active') },
                  { value: 'completed', title: t('已完成', 'Completed') },
                ]}
              />
              <DQButton prominent icon={<Plus className="h-3.5 w-3.5" />} onClick={() => setSheet({ kind: 'newGoal' })}>
                {t('新建目标', 'New goal')}
              </DQButton>
            </div>
          }
        />

        {visible.length === 0 ? (
          <DQCard>
            <EmptyState
              icon={<Crosshair className="h-[22px] w-[22px] stroke-[1.6]" />}
              title={tab === 'completed' ? t('暂无已完成目标', 'No completed goals') : t('设定下一个学习目标', 'Set your next learning goal')}
              button={t('新建目标', 'New goal')}
              onAction={() => setSheet({ kind: 'newGoal' })}
            />
          </DQCard>
        ) : (
          <div className="space-y-[18px]">
            <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
              {visible.map((goal) => {
                const selected = goal.id === workspace?.selectedGoalID
                const inspected = goal.id === inspectedGoal?.id
                return (
                  <div
                    key={goal.id}
                    onClick={() => setInspectedGoalID(goal.id)}
                    className={[
                      'relative flex flex-col justify-between gap-4 rounded-[14px] border p-4 shadow-[var(--dq-card-shadow)] transition-colors cursor-pointer',
                      selected
                        ? 'bg-[color-mix(in_srgb,var(--dq-soft)_50%,var(--dq-surface))] border-[color-mix(in_srgb,var(--dq-accent)_32%,var(--dq-line))]'
                        : inspected
                          ? 'bg-dq-surface border-[color-mix(in_srgb,var(--dq-accent)_40%,var(--dq-line))]'
                          : 'bg-dq-surface border-dq-line hover:bg-dq-hover/35',
                    ].join(' ')}
                  >
                    <div className="flex items-start gap-2.5">
                      <div
                        className={`flex h-9 w-9 shrink-0 items-center justify-center rounded-[11px] bg-dq-soft ${
                          goal.isComplete ? 'text-dq-success' : 'text-dq-accent'
                        }`}
                      >
                        {goal.isComplete ? <BadgeCheck className="h-5 w-5" /> : <Crosshair className="h-5 w-5" />}
                      </div>
                      <div className="min-w-0 flex-1 pt-1 text-[16px] font-semibold leading-snug text-dq-ink line-clamp-2">
                        {goal.title}
                      </div>
                      <div className="relative" onClick={(e) => e.stopPropagation()}>
                        <DQIconButton
                          onClick={() => setMenuGoalID(menuGoalID === goal.id ? null : goal.id)}
                          title={t('目标操作', 'Goal actions')}
                        >
                          <MoreHorizontal className="h-4 w-4" />
                        </DQIconButton>
                        {menuGoalID === goal.id && (
                          <div className="absolute right-0 top-full z-20 mt-1 w-36 rounded-[10px] border border-dq-line bg-dq-surface p-1 shadow-xl">
                            <button
                              type="button"
                              onClick={() => {
                                setMenuGoalID(null)
                                setSheet({ kind: 'editGoal', goalId: goal.id })
                              }}
                              className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-[12px] text-dq-ink hover:bg-dq-hover cursor-pointer"
                            >
                              <Pencil className="h-3.5 w-3.5 text-dq-secondary" />
                              {t('编辑', 'Edit')}
                            </button>
                            {!goal.isComplete && (
                              <button
                                type="button"
                                onClick={() => {
                                  setMenuGoalID(null)
                                  setConfirmComplete(goal)
                                }}
                                className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-[12px] text-dq-ink hover:bg-dq-hover cursor-pointer"
                              >
                                <BadgeCheck className="h-3.5 w-3.5 text-dq-success" />
                                {t('完成目标', 'Complete goal')}
                              </button>
                            )}
                            <div className="my-1 h-px bg-dq-line" />
                            <button
                              type="button"
                              onClick={() => {
                                setMenuGoalID(null)
                                setConfirmDelete(goal)
                              }}
                              className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-[12px] text-dq-danger hover:bg-dq-hover cursor-pointer"
                            >
                              <Trash2 className="h-3.5 w-3.5" />
                              {t('删除', 'Delete')}
                            </button>
                          </div>
                        )}
                      </div>
                    </div>

                    <div className="flex flex-wrap items-center gap-3 text-[12px] text-dq-secondary">
                      <span className="dq-tabular inline-flex items-center gap-1">
                        <Calendar className="h-3.5 w-3.5" />
                        {t(`${goal.studiedDays} 天`, `${goal.studiedDays} days`)}
                      </span>
                      <span className="dq-tabular inline-flex items-center gap-1">
                        <ListChecks className="h-3.5 w-3.5" />
                        {t(`${goal.activeTaskCount} 项待办`, `${goal.activeTaskCount} tasks`)}
                      </span>
                      {goal.activePhaseName && (
                        <span className="truncate rounded-full bg-[color-mix(in_srgb,var(--dq-accent)_12%,transparent)] px-2 py-0.5 text-[10.5px] font-medium text-dq-accent">
                          {goal.activePhaseName}
                        </span>
                      )}
                    </div>

                    <div className="h-px bg-dq-line" />

                    <div className="flex items-center justify-between gap-2" onClick={(e) => e.stopPropagation()}>
                      <DQIconButton onClick={() => setSheet({ kind: 'goalJournal', goalId: goal.id })}>
                        <BookText className="h-3.5 w-3.5" />
                        <span>{t('目标日志', 'Goal journal')}</span>
                      </DQIconButton>
                      {!goal.isComplete ? (
                        <DQButton
                          prominent
                          onClick={async () => {
                            await run(() => quotaApi.selectGoal(goal.id))
                            setRoute({ kind: 'workspace' })
                          }}
                        >
                          {selected ? t('当前目标', 'Current goal') : t('进入目标', 'Open goal')}
                        </DQButton>
                      ) : (
                        <span className="text-[12px] font-medium text-dq-success">{t('已完成', 'Completed')}</span>
                      )}
                    </div>
                  </div>
                )
              })}
            </div>

            {inspectedGoal && (
              <GoalPhaseDashboardCard
                goal={inspectedGoal}
                isSelectedGoal={inspectedGoal.id === workspace?.selectedGoalID}
              />
            )}
          </div>
        )}
      </div>

      <DQDialog
        open={confirmComplete !== null}
        title={t(`完成目标「${confirmComplete?.title ?? ''}」？`, `Complete "${confirmComplete?.title ?? ''}"?`)}
        onClose={() => setConfirmComplete(null)}
        width={400}
        footer={
          <>
            <DQButton onClick={() => setConfirmComplete(null)}>{t('取消', 'Cancel')}</DQButton>
            <DQButton
              prominent
              onClick={async () => {
                if (!confirmComplete) return
                const id = confirmComplete.id
                setConfirmComplete(null)
                await run(() => quotaApi.completeGoal(id), t('目标已标记完成并冻结历史', 'Goal completed & frozen'))
              }}
            >
              {t('完成目标', 'Complete goal')}
            </DQButton>
          </>
        }
      >
        <p className="text-[13px] text-dq-secondary">
          {t(
            '保留全部学习记录，停止此目标后续的每日任务与结转。',
            'Keep all learning records and stop future daily quotas and carryover for this goal.',
          )}
        </p>
      </DQDialog>

      <DQDialog
        open={confirmDelete !== null}
        title={t(`删除目标「${confirmDelete?.title ?? ''}」？`, `Delete "${confirmDelete?.title ?? ''}"?`)}
        onClose={() => setConfirmDelete(null)}
        width={400}
        footer={
          <>
            <DQButton onClick={() => setConfirmDelete(null)}>{t('取消', 'Cancel')}</DQButton>
            <DQButton
              prominent
              destructive
              onClick={async () => {
                if (!confirmDelete) return
                const id = confirmDelete.id
                setConfirmDelete(null)
                await run(() => quotaApi.deleteGoal(id), t('已删除目标及其全部数据', 'Goal deleted'))
              }}
            >
              {t('删除目标及其数据', 'Delete goal and data')}
            </DQButton>
          </>
        }
      >
        <p className="text-[13px] text-dq-secondary">
          {t(
            '此目标内的待办、学习记录和备注会一并删除，无法撤销。',
            "This deletes the goal's tasks, learning history and notes. This cannot be undone.",
          )}
        </p>
      </DQDialog>
    </div>
  )
}

function GoalPhaseDashboardCard({ goal, isSelectedGoal }: { goal: GoalSummary; isSelectedGoal: boolean }) {
  const setSheet = useQuotaStore((s) => s.setSheet)
  const run = useQuotaStore((s) => s.run)
  const t = useT()

  const activePhases = goal.phases.filter((p) => !p.endedAt)
  const endedPhases = goal.phases.filter((p) => Boolean(p.endedAt))

  return (
    <DQCard className="space-y-3 p-4">
      <div className="flex items-center justify-between gap-2">
        <div>
          <h2 className="text-[14px] font-semibold text-dq-ink">
            {t(`目标阶段 · ${goal.title}`, `Goal Phases · ${goal.title}`)}
          </h2>
          <p className="text-[11.5px] text-dq-secondary">
            {t(
              '为不同阶段分组管理待办，非当前阶段的待办不会产生每日结转欠账。',
              'Organize tasks by phase. Off-phase tasks never accrue daily carryover.',
            )}
          </p>
        </div>
        {isSelectedGoal && !goal.isComplete && (
          <DQButton icon={<Settings2 className="h-3.5 w-3.5" />} onClick={() => setSheet({ kind: 'managePhases' })}>
            {t('管理阶段', 'Manage phases')}
          </DQButton>
        )}
      </div>

      {goal.phases.length === 0 ? (
        <div className="rounded-[10px] border border-dashed border-dq-line bg-dq-canvas/60 px-4 py-5 text-center text-[12px] text-dq-secondary">
          {t('尚未设置阶段；所有待办均按统一每日目标结算。', 'No phases yet; all tasks settle under one unified schedule.')}
        </div>
      ) : (
        <div className="space-y-2.5">
          <div className="grid grid-cols-1 gap-2.5 sm:grid-cols-2">
            {activePhases.map((p) => {
              const isCurrent = p.id === goal.activePhaseID
              const st = goal.phaseStats[p.id]
              return (
                <div
                  key={p.id}
                  className={`rounded-[11px] border p-3 ${
                    isCurrent
                      ? 'border-[color-mix(in_srgb,var(--dq-accent)_45%,transparent)] bg-[color-mix(in_srgb,var(--dq-accent)_8%,var(--dq-surface))]'
                      : 'border-dq-line bg-dq-canvas/50'
                  }`}
                >
                  <div className="flex items-center justify-between gap-2">
                    <div className="flex items-center gap-1.5 min-w-0">
                      {isCurrent && <span className="h-2 w-2 rounded-full bg-dq-accent shrink-0" />}
                      <span className="truncate text-[13px] font-semibold text-dq-ink">{p.name}</span>
                      {p.note && <span className="truncate text-[11px] text-dq-secondary">· {p.note}</span>}
                    </div>
                    {isSelectedGoal && !goal.isComplete && !isCurrent && (
                      <DQIconButton onClick={() => void run(() => quotaApi.activatePhase(p.id))}>
                        {t('切换', 'Activate')}
                      </DQIconButton>
                    )}
                  </div>
                  <div className="dq-tabular mt-2 flex flex-wrap gap-3 text-[11px] text-dq-secondary">
                    <span>{t(`已学 ${st?.studiedDays ?? 0} 天`, `${st?.studiedDays ?? 0}d studied`)}</span>
                    <span>{t(`达标 ${st?.met ?? 0}`, `Met ${st?.met ?? 0}`)}</span>
                    <span>{t(`优秀 ${st?.excellent ?? 0}`, `Exc ${st?.excellent ?? 0}`)}</span>
                    <span>{t(`专属 ${st?.boundTaskCount ?? 0} 项`, `${st?.boundTaskCount ?? 0} bound`)}</span>
                  </div>
                </div>
              )
            })}
          </div>
          {endedPhases.length > 0 && (
            <div className="flex flex-wrap gap-2">
              {endedPhases.map((p) => (
                <span
                  key={p.id}
                  className="dq-tabular inline-flex items-center gap-1.5 rounded-full border border-dq-line bg-dq-soft/50 px-2.5 py-1 text-[11px] text-dq-secondary"
                >
                  <CheckCircle2 className="h-3 w-3" />
                  {p.name} · {t(`已学 ${goal.phaseStats[p.id]?.studiedDays ?? 0} 天`, `${goal.phaseStats[p.id]?.studiedDays ?? 0}d`)}
                </span>
              ))}
            </div>
          )}
        </div>
      )}
    </DQCard>
  )
}
