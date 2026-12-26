import { useRef, useState } from 'react'
import {
  BadgeCheck,
  BookText,
  Calendar,
  CheckCircle2,
  Crosshair,
  Flag,
  ListChecks,
  MoreHorizontal,
  Pencil,
  Plus,
  RotateCcw,
  Trash2,
  X,
} from 'lucide-react'
import { DQButton, DQCard, DQDialog, DQIconButton, DQInput, DQSegmented, EmptyState, PageHeader } from '@/components/dq'
import { AnchoredPopover } from '@/components/dq/AnchoredPopover'
import { QuickNoteEntryButton } from '@/features/notes/QuickNoteEntryButton'
import { quotaApi } from '@/lib/quotaApi'
import { appleTimeToDate, formatLocalDayKey, type GoalPhase, type GoalSummary } from '@/lib/quotaTypes'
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
    <div className="h-full overflow-y-auto bg-dq-canvas">
      <div className="mx-auto flex max-w-[1080px] flex-col gap-[18px] p-[22px]">
        <PageHeader
          title={t('学习目标', 'Learning goals')}
          subtitle={t(`${activeCount} 个进行中 · ${completedCount} 个已完成`, `${activeCount} active · ${completedCount} completed`)}
          trailing={
            <div className="flex flex-wrap items-center gap-2.5">
              <DQSegmented
                value={tab}
                onChange={setTab}
                options={[
                  { value: 'active', title: t('进行中', 'Active') },
                  { value: 'completed', title: t('已完成', 'Completed') },
                ]}
              />
              <QuickNoteEntryButton />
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
              button={tab === 'completed' ? undefined : t('新建目标', 'New goal')}
              onAction={tab === 'completed' ? undefined : () => setSheet({ kind: 'newGoal' })}
            />
          </DQCard>
        ) : (
          <div className="space-y-[18px]">
            <div className="grid grid-cols-[repeat(auto-fill,minmax(min(240px,100%),1fr))] gap-3">
              {visible.map((goal) => {
                const selected = goal.id === workspace?.selectedGoalID
                const inspected = goal.id === inspectedGoal?.id
                return (
                  <div
                    key={goal.id}
                    onClick={() => setInspectedGoalID(goal.id)}
                    className={[
                      'relative flex min-h-[164px] flex-col justify-between gap-4 rounded-[14px] border p-4 shadow-[var(--dq-card-shadow)] transition-colors cursor-pointer',
                      selected
                        ? 'bg-[color-mix(in_srgb,var(--dq-soft)_55%,var(--dq-surface))] border-[color-mix(in_srgb,var(--dq-accent)_32%,var(--dq-line))]'
                        : 'bg-dq-surface border-dq-line hover:bg-dq-hover/35',
                      inspected ? 'ring-1 ring-[color-mix(in_srgb,var(--dq-accent)_48%,transparent)]' : '',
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
                      <div className="min-w-0 flex-1 pt-0.5 space-y-1">
                        <div className="text-[16px] font-semibold leading-snug text-dq-ink line-clamp-2">
                          {goal.title}
                        </div>
                        {selected && !goal.isComplete && (
                          <span className="inline-flex items-center gap-1 rounded-full bg-[color-mix(in_srgb,var(--dq-accent)_14%,transparent)] px-2 py-[1px] text-[10px] font-semibold text-dq-accent">
                            <span className="h-1.5 w-1.5 rounded-full bg-dq-accent" />
                            {t('当前目标', 'Active goal')}
                          </span>
                        )}
                      </div>
                      <GoalCardMenu
                        goal={goal}
                        currentDayKey={workspace?.currentDayKey}
                        onEdit={() => setSheet({ kind: 'editGoal', goalId: goal.id })}
                        onRecords={(anchorDay) =>
                          setSheet({
                            kind: 'learningRecords',
                            goalId: goal.id,
                            anchorDay,
                            selectedDay: null,
                          })
                        }
                        onComplete={() => setConfirmComplete(goal)}
                        onDelete={() => setConfirmDelete(goal)}
                      />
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
                        !selected && (
                          <DQButton
                            onClick={async () => {
                              await run(() => quotaApi.selectGoal(goal.id))
                              setRoute({ kind: 'workspace' })
                            }}
                          >
                            {t('切换进入', 'Switch & open')}
                          </DQButton>
                        )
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
  const run = useQuotaStore((s) => s.run)
  const workspace = useQuotaStore((s) => s.workspace)
  const t = useT()

  const [adding, setAdding] = useState(false)
  const [newName, setNewName] = useState('')
  const [newNote, setNewNote] = useState('')
  const [activateNew, setActivateNew] = useState(true)
  const [editingId, setEditingId] = useState<string | null>(null)
  const [editName, setEditName] = useState('')
  const [editNote, setEditNote] = useState('')
  const [confirmDeletePhase, setConfirmDeletePhase] = useState<GoalPhase | null>(null)

  const isEditable = isSelectedGoal && !goal.isComplete
  const activePhases = goal.phases
    .filter((p) => !p.endedAt)
    .sort((a, b) => (a.id === goal.activePhaseID ? 0 : 1) - (b.id === goal.activePhaseID ? 0 : 1))
  const endedPhases = goal.phases.filter((p) => Boolean(p.endedAt))
  const totals = isSelectedGoal ? workspace?.statusCounts : undefined

  const createPhase = async () => {
    if (!newName.trim()) return
    const ok = await run(() => quotaApi.addPhase(newName, newNote || null, activateNew))
    if (ok) {
      setNewName('')
      setNewNote('')
      setAdding(false)
    }
  }

  return (
    <div className="space-y-3.5 rounded-[14px] border border-dq-line bg-dq-surface/65 p-[18px] shadow-[var(--dq-card-shadow)]">
      {/* Header matching GoalPhaseDashboard.swift */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="space-y-1">
          <div className="flex items-center gap-2">
            <h2 className="text-[15px] font-semibold text-dq-ink">
              {t(`${goal.title} 学习状态`, `${goal.title} Phases`)}
            </h2>
            {!isEditable && !goal.isComplete && (
              <span className="rounded-full bg-dq-soft px-2 py-0.5 text-[10.5px] text-dq-secondary">
                {t('只读 · 切换为当前目标后可编辑', 'Read-only · Open goal to edit')}
              </span>
            )}
          </div>
          <div className="dq-tabular flex flex-wrap items-center gap-2 text-[11.5px] text-dq-secondary">
            <span className="text-dq-accent">
              {t(`累计已学 ${goal.studiedDays} 天`, `${goal.studiedDays} study days`)}
            </span>
            {totals && (
              <>
                <span>·</span>
                <span>
                  {t(
                    `达标 ${totals.met} · 优秀 ${totals.excellent} · 未达标 ${totals.missed}`,
                    `Met ${totals.met} · Exc ${totals.excellent} · Missed ${totals.missed}`,
                  )}
                </span>
              </>
            )}
          </div>
        </div>
        {isEditable && (
          <DQButton
            icon={adding ? <X className="h-3.5 w-3.5" /> : <Plus className="h-3.5 w-3.5" />}
            onClick={() => setAdding((v) => !v)}
          >
            {adding ? t('收起', 'Close') : t('新建状态', 'New phase')}
          </DQButton>
        )}
      </div>

      {/* Inline Add Bar */}
      {adding && isEditable && (
        <div className="flex flex-wrap items-center gap-2 rounded-[10px] border border-dq-line bg-dq-canvas p-3">
          <DQInput
            autoFocus
            value={newName}
            onChange={(e) => setNewName(e.target.value)}
            onKeyDown={(e) => e.key === 'Enter' && void createPhase()}
            placeholder={t('输入自定义状态名（如：实习中、秋招冲刺）', 'Custom phase name (e.g. Internship)')}
            className="min-w-[180px] flex-1"
          />
          <DQInput
            value={newNote}
            onChange={(e) => setNewNote(e.target.value)}
            onKeyDown={(e) => e.key === 'Enter' && void createPhase()}
            placeholder={t('备注', 'Note')}
            className="!w-full sm:!w-[200px]"
          />
          <label className="inline-flex items-center gap-1.5 text-[12px] text-dq-secondary whitespace-nowrap cursor-pointer">
            <input
              type="checkbox"
              checked={activateNew}
              onChange={(e) => setActivateNew(e.target.checked)}
              className="accent-dq-accent"
            />
            {t('立即切换', 'Activate now')}
          </label>
          <DQButton prominent disabled={!newName.trim()} onClick={() => void createPhase()}>
            {t('添加', 'Add')}
          </DQButton>
        </div>
      )}

      {goal.phases.length === 0 ? (
        <div className="flex items-center gap-3 rounded-[10px] bg-dq-canvas/60 p-3.5">
          <Flag className="h-[18px] w-[18px] shrink-0 text-dq-secondary" />
          <div className="space-y-0.5">
            <div className="text-[13px] font-medium text-dq-ink">{t('尚未设置阶段状态', 'No phases yet')}</div>
            <div className="text-[11.5px] text-dq-secondary">
              {t('按阶段划分待办，非当前阶段自动免结转。', 'Bind tasks to phases; off-phase tasks skip carryover.')}
            </div>
          </div>
        </div>
      ) : (
        <div className="space-y-3">
          {activePhases.length > 0 && (
            <div className="grid grid-cols-1 gap-3 md:grid-cols-2">
              {activePhases.map((p) => {
                const isCurrent = p.id === goal.activePhaseID
                const st = goal.phaseStats[p.id]
                const isEditing = editingId === p.id
                return (
                  <div
                    key={p.id}
                    className="flex flex-col gap-3 rounded-[12px] p-[14px] shadow-[var(--dq-card-shadow)]"
                    style={{
                      backgroundColor: isCurrent
                        ? 'color-mix(in srgb, var(--dq-soft) 65%, var(--dq-surface))'
                        : 'var(--dq-surface)',
                      border: isCurrent
                        ? '1.2px solid color-mix(in srgb, var(--dq-accent) 45%, transparent)'
                        : '1px solid var(--dq-line)',
                    }}
                  >
                    {isEditing ? (
                      <div className="space-y-2">
                        <div className="flex items-center gap-2">
                          <DQInput value={editName} onChange={(e) => setEditName(e.target.value)} className="flex-1" />
                          <DQButton
                            prominent
                            onClick={async () => {
                              const ok = await run(() => quotaApi.updatePhase(p.id, editName, editNote || null))
                              if (ok) setEditingId(null)
                            }}
                          >
                            {t('保存', 'Save')}
                          </DQButton>
                          <DQButton onClick={() => setEditingId(null)}>{t('取消', 'Cancel')}</DQButton>
                        </div>
                        <DQInput
                          value={editNote}
                          onChange={(e) => setEditNote(e.target.value)}
                          placeholder={t('备注', 'Note')}
                        />
                      </div>
                    ) : (
                      <div className="flex items-center gap-2">
                        <span
                          className="h-2 w-2 shrink-0 rounded-full"
                          style={{
                            backgroundColor: isCurrent
                              ? 'var(--dq-accent)'
                              : 'color-mix(in srgb, var(--dq-secondary) 45%, transparent)',
                          }}
                        />
                        <span className="truncate text-[15px] font-semibold text-dq-ink">{p.name}</span>
                        {p.note && <span className="truncate text-[11.5px] text-dq-secondary">{p.note}</span>}
                        {isCurrent && (
                          <span className="shrink-0 rounded-full bg-[color-mix(in_srgb,var(--dq-accent)_14%,transparent)] px-1.5 py-0.5 text-[10px] font-semibold text-dq-accent">
                            {t('当前状态', 'Current')}
                          </span>
                        )}
                        <span className="flex-1" />
                        {isEditable && (
                          <div className="flex items-center gap-1">
                            {!isCurrent && (
                              <DQButton onClick={() => void run(() => quotaApi.activatePhase(p.id))}>
                                {t('切换', 'Switch')}
                              </DQButton>
                            )}
                            <PhaseCardMenu
                              onEdit={() => {
                                setEditingId(p.id)
                                setEditName(p.name)
                                setEditNote(p.note ?? '')
                              }}
                              onEnd={() => void run(() => quotaApi.endPhase(p.id))}
                              onDelete={() => setConfirmDeletePhase(p)}
                            />
                          </div>
                        )}
                      </div>
                    )}

                    <div className="dq-tabular flex items-center gap-3 text-[11.5px] text-dq-secondary">
                      <span className="inline-flex items-center gap-1">
                        <ListChecks className="h-3.5 w-3.5" />
                        {t(
                          `专属 ${st?.boundTaskCount ?? 0} 项 · 通用 ${st?.generalTaskCount ?? 0} 项`,
                          `${st?.boundTaskCount ?? 0} bound · ${st?.generalTaskCount ?? 0} general`,
                        )}
                      </span>
                    </div>

                    <div className="h-px bg-dq-line" />

                    <div className="flex flex-wrap items-baseline gap-3.5">
                      <div className="space-y-0.5">
                        <div className="dq-tabular text-[19px] font-semibold leading-none text-dq-accent">
                          {st?.studiedDays ?? 0}
                        </div>
                        <div className="text-[10.5px] text-dq-secondary">{t('已学天数', 'Studied')}</div>
                      </div>
                      <span className="flex-1" />
                      <PhaseMetric label={t('达标', 'Met')} value={st?.met ?? 0} color="var(--dq-accent)" />
                      <PhaseMetric label={t('优秀', 'Excellent')} value={st?.excellent ?? 0} color="var(--dq-success)" />
                      <PhaseMetric label={t('未达标', 'Missed')} value={st?.missed ?? 0} color="var(--dq-danger)" />
                      {(st?.leave ?? 0) > 0 && (
                        <PhaseMetric label={t('请假', 'Leave')} value={st!.leave} color="var(--dq-warning)" />
                      )}
                      {(st?.rest ?? 0) > 0 && (
                        <PhaseMetric label={t('休息', 'Rest')} value={st!.rest} color="var(--dq-rest)" />
                      )}
                    </div>
                  </div>
                )
              })}
            </div>
          )}

          {endedPhases.length > 0 && (
            <div className="space-y-2 pt-0.5">
              <div className="text-[11.5px] font-medium text-dq-secondary">{t('已结束状态', 'Ended phases')}</div>
              <div className="flex flex-wrap gap-2">
                {endedPhases.map((p) => (
                  <div
                    key={p.id}
                    className="dq-tabular inline-flex items-center gap-2 rounded-[9px] border border-dq-line bg-dq-surface px-3 py-1.5 text-[11.5px] text-dq-secondary"
                  >
                    <CheckCircle2 className="h-3 w-3" />
                    <span className="font-medium text-dq-ink">{p.name}</span>
                    {p.note && <span className="max-w-[120px] truncate text-[10.5px]">{p.note}</span>}
                    <span>{t(`已学 ${goal.phaseStats[p.id]?.studiedDays ?? 0} 天`, `${goal.phaseStats[p.id]?.studiedDays ?? 0}d`)}</span>
                    <span className="rounded-full bg-dq-line/60 px-1.5 py-[1px] text-[9.5px]">{t('已结束', 'Ended')}</span>
                    {isEditable && (
                      <button
                        type="button"
                        onClick={() => void run(() => quotaApi.reopenPhase(p.id, true))}
                        className="inline-flex items-center gap-0.5 text-[11px] font-medium text-dq-accent hover:underline cursor-pointer"
                      >
                        <RotateCcw className="h-3 w-3" />
                        <span>{t('重启', 'Reopen')}</span>
                      </button>
                    )}
                  </div>
                ))}
              </div>
            </div>
          )}
        </div>
      )}

      <DQDialog
        open={confirmDeletePhase !== null}
        title={t(`删除阶段「${confirmDeletePhase?.name ?? ''}」？`, `Delete phase "${confirmDeletePhase?.name ?? ''}"?`)}
        onClose={() => setConfirmDeletePhase(null)}
        width={380}
        footer={
          <>
            <DQButton onClick={() => setConfirmDeletePhase(null)}>{t('取消', 'Cancel')}</DQButton>
            <DQButton
              prominent
              destructive
              onClick={async () => {
                if (!confirmDeletePhase) return
                const id = confirmDeletePhase.id
                setConfirmDeletePhase(null)
                await run(() => quotaApi.deletePhase(id), t('已删除阶段状态', 'Phase deleted'))
              }}
            >
              {t('删除状态', 'Delete phase')}
            </DQButton>
          </>
        }
      >
        <p className="text-[13px] text-dq-secondary">
          {t('删除后该阶段的专属任务将转为通用任务，历史学习记录保留。', 'Tasks bound to this phase become general tasks; past learning records are kept.')}
        </p>
      </DQDialog>
    </div>
  )
}

function GoalCardMenu({
  goal,
  currentDayKey,
  onEdit,
  onRecords,
  onComplete,
  onDelete,
}: {
  goal: GoalSummary
  currentDayKey?: string
  onEdit: () => void
  onRecords: (anchorDay?: string) => void
  onComplete: () => void
  onDelete: () => void
}) {
  const t = useT()
  const [open, setOpen] = useState(false)
  const anchorRef = useRef<HTMLDivElement>(null)
  return (
    <div ref={anchorRef} className="relative" onClick={(e) => e.stopPropagation()}>
      <DQIconButton onClick={() => setOpen((v) => !v)} title={t('目标操作', 'Goal actions')}>
        <MoreHorizontal className="h-4 w-4" />
      </DQIconButton>
      <AnchoredPopover
        open={open}
        anchorRef={anchorRef}
        onClose={() => setOpen(false)}
        align="right"
        className="w-36 rounded-[10px] border border-dq-line bg-dq-surface p-1 shadow-xl"
      >
        <button
          type="button"
          onClick={() => {
            setOpen(false)
            onEdit()
          }}
          className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-[12px] text-dq-ink hover:bg-dq-hover cursor-pointer"
        >
          <Pencil className="h-3.5 w-3.5 text-dq-secondary" />
          {t('编辑', 'Edit')}
        </button>
        <button
          type="button"
          onClick={() => {
            setOpen(false)
            onRecords(
              goal.completedAt ? formatLocalDayKey(appleTimeToDate(goal.completedAt)) : currentDayKey,
            )
          }}
          className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-[12px] text-dq-ink hover:bg-dq-hover cursor-pointer"
        >
          <Calendar className="h-3.5 w-3.5 text-dq-secondary" />
          {t('学习记录', 'Learning records')}
        </button>
        {!goal.isComplete && (
          <button
            type="button"
            onClick={() => {
              setOpen(false)
              onComplete()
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
            setOpen(false)
            onDelete()
          }}
          className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-[12px] text-dq-danger hover:bg-dq-hover cursor-pointer"
        >
          <Trash2 className="h-3.5 w-3.5" />
          {t('删除', 'Delete')}
        </button>
      </AnchoredPopover>
    </div>
  )
}

function PhaseCardMenu({
  onEdit,
  onEnd,
  onDelete,
}: {
  onEdit: () => void
  onEnd: () => void
  onDelete: () => void
}) {
  const t = useT()
  const [open, setOpen] = useState(false)
  const anchorRef = useRef<HTMLDivElement>(null)
  return (
    <div ref={anchorRef} className="relative">
      <DQIconButton onClick={() => setOpen((v) => !v)} title={t('阶段操作', 'Phase actions')}>
        <MoreHorizontal className="h-3.5 w-3.5" />
      </DQIconButton>
      <AnchoredPopover
        open={open}
        anchorRef={anchorRef}
        onClose={() => setOpen(false)}
        align="right"
        className="w-36 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] shadow-xl"
      >
        <button
          type="button"
          onClick={() => {
            setOpen(false)
            onEdit()
          }}
          className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-dq-ink hover:bg-dq-hover cursor-pointer"
        >
          <Pencil className="h-3.5 w-3.5 text-dq-secondary" />
          {t('编辑名称与备注', 'Edit')}
        </button>
        <button
          type="button"
          onClick={() => {
            setOpen(false)
            onEnd()
          }}
          className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-dq-ink hover:bg-dq-hover cursor-pointer"
        >
          <CheckCircle2 className="h-3.5 w-3.5 text-dq-secondary" />
          {t('标记为已结束', 'End phase')}
        </button>
        <div className="my-1 h-px bg-dq-line" />
        <button
          type="button"
          onClick={() => {
            setOpen(false)
            onDelete()
          }}
          className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-dq-danger hover:bg-dq-hover cursor-pointer"
        >
          <Trash2 className="h-3.5 w-3.5" />
          {t('删除状态', 'Delete')}
        </button>
      </AnchoredPopover>
    </div>
  )
}

function PhaseMetric({ label, value, color }: { label: string; value: number; color: string }) {
  return (
    <div className="space-y-0.5 text-right">
      <div className="dq-tabular text-[14px] font-semibold leading-none" style={{ color }}>
        {value}
      </div>
      <div className="text-[10px] text-dq-secondary">{label}</div>
    </div>
  )
}
