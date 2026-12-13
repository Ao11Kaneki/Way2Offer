import { useEffect, useRef, useState } from 'react'
import {
  DndContext,
  PointerSensor,
  closestCenter,
  useSensor,
  useSensors,
  type DragEndEvent,
} from '@dnd-kit/core'
import { SortableContext, arrayMove, verticalListSortingStrategy } from '@dnd-kit/sortable'
import { Archive, BadgeCheck, ChevronLeft, ChevronRight, Coffee, Plus, Search, SquarePen, X } from 'lucide-react'
import { DQButton, DQCard, DQIconButton, DQSegmented, EmptyState, StatusLegend } from '@/components/dq'
import { GoalContextPicker } from '@/features/goals/GoalContextPicker'
import { GoalPhasesBar } from '@/features/goals/GoalPhasesBar'
import { quotaApi } from '@/lib/quotaApi'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'
import { BaselineSummary, StudyDaysSummary } from './SummaryStrip'
import { TaskRow } from './TaskRow'

export function TaskListView() {
  const route = useAppStore((s) => s.route)
  const language = useAppStore((s) => s.language)
  const showToast = useAppStore((s) => s.showToast)
  const workspace = useQuotaStore((s) => s.workspace)
  const run = useQuotaStore((s) => s.run)
  const setSheet = useQuotaStore((s) => s.setSheet)
  const t = useT()

  const [filter, setFilter] = useState<'all' | 'incomplete'>('all')
  const [query, setQuery] = useState('')
  const [searchFocused, setSearchFocused] = useState(false)
  const searchRef = useRef<HTMLInputElement>(null)

  const sensors = useSensors(useSensor(PointerSensor, { activationConstraint: { distance: 6 } }))

  useEffect(() => {
    setFilter('all')
    setQuery('')
  }, [route])

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'f') {
        if (route.kind === 'workspace' || route.kind === 'category') {
          e.preventDefault()
          searchRef.current?.focus()
        }
      }
      if ((e.metaKey || e.ctrlKey) && !e.shiftKey && e.key.toLowerCase() === 'n') {
        if (route.kind === 'workspace' || route.kind === 'category') {
          e.preventDefault()
          setSheet({ kind: 'newTask', defaultCategoryId: route.kind === 'category' ? route.id : null })
        }
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [route, setSheet])

  if (!workspace) {
    return (
      <div className="flex h-full items-center justify-center bg-dq-canvas text-[12px] text-dq-secondary">
        {t('正在加载学习工作区…', 'Loading workspace…')}
      </div>
    )
  }

  const isCategory = route.kind === 'category'
  const sectionTitle = isCategory
    ? workspace.categories.find((c) => c.id === route.id)?.name ?? t('集合', 'Collection')
    : t('每日任务', 'Daily tasks')

  const baseTasks = isCategory
    ? workspace.tasks.filter((task) => task.categoryID === route.id)
    : workspace.tasks.filter((task) => task.isActionable)

  const trimmed = query.trim().toLowerCase()
  const shown = baseTasks.filter(
    (task) =>
      (filter === 'all' || !task.isDone) &&
      (!trimmed || task.title.toLowerCase().includes(trimmed)),
  )

  const hasActivePhase = !isCategory && Boolean(workspace.activePhaseID)
  const primaryTasks = hasActivePhase ? shown.filter((x) => x.isActiveInPhase) : shown
  const offPhaseTasks = hasActivePhase ? shown.filter((x) => !x.isActiveInPhase) : []

  const primaryIds = primaryTasks.map((x) => x.id)
  const offPhaseIds = offPhaseTasks.map((x) => x.id)

  const handleDragEnd = (event: DragEndEvent) => {
    const { active, over } = event
    if (!over || active.id === over.id) return
    const oldIdx = primaryIds.indexOf(String(active.id))
    const newIdx = primaryIds.indexOf(String(over.id))
    if (oldIdx < 0 || newIdx < 0) return
    const nextOrder = arrayMove(primaryIds, oldIdx, newIdx)
    void run(() => quotaApi.reorderTasks(nextOrder))
  }

  const handleMoveOrder = (ids: string[], id: string, dir: 'up' | 'down' | 'top' | 'bottom') => {
    const idx = ids.indexOf(id)
    if (idx < 0) return
    const dest =
      dir === 'up'
        ? Math.max(0, idx - 1)
        : dir === 'down'
          ? Math.min(ids.length - 1, idx + 1)
          : dir === 'top'
            ? 0
            : ids.length - 1
    if (dest === idx) return
    const next = [...ids]
    next.splice(idx, 1)
    next.splice(dest, 0, id)
    void run(() => quotaApi.reorderTasks(next))
  }

  const [y, m, d] = workspace.currentDayKey.split('-').map(Number)
  const todayLabel =
    y && m && d
      ? new Date(y, m - 1, d).toLocaleDateString(language === 'en' ? 'en-US' : 'zh-CN', {
          month: 'long',
          day: 'numeric',
          weekday: 'long',
        })
      : workspace.currentDayKey

  const archiveCount = workspace.archivedTasks.length

  return (
    <div className="flex h-full flex-col overflow-hidden bg-dq-canvas">
      <div className="mx-auto flex h-full w-full max-w-[1080px] flex-col gap-[10px] px-[22px] py-[16px]">
        {/* Exact macOS Header: GoalContextPicker + Section Title + < Date > + Actions */}
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="flex flex-wrap items-center gap-x-3 gap-y-1 min-w-0">
            <div className="flex items-center gap-[10px] min-w-0">
              <GoalContextPicker />
              <h1 className="truncate text-[16px] font-semibold tracking-[-0.5px] text-dq-ink">
                {sectionTitle}
              </h1>
            </div>

            {!isCategory ? (
              <div className="inline-flex items-center gap-1">
                <DQIconButton
                  onClick={() =>
                    showToast(t('历史日期切换与内联补记将在 Step 3 接入', 'Past day browsing & inline backfill ship in Step 3'))
                  }
                  title={t('查看前一天', 'Previous day')}
                >
                  <ChevronLeft className="h-[13px] w-[13px] stroke-[2.2]" />
                </DQIconButton>
                <span className="dq-tabular text-[12px] text-dq-secondary whitespace-nowrap">
                  {todayLabel}
                </span>
                <DQIconButton disabled title={t('查看后一天', 'Next day')}>
                  <ChevronRight className="h-[13px] w-[13px] stroke-[2.2]" />
                </DQIconButton>
              </div>
            ) : (
              <span className="dq-tabular text-[12px] text-dq-secondary whitespace-nowrap">
                {todayLabel}
              </span>
            )}
          </div>

          <div className="flex items-center gap-[10px] shrink-0">
            <DQButton
              icon={<Coffee className="h-3.5 w-3.5" />}
              onClick={() =>
                showToast(t('请假与休息日交互将在 Step 3 月历模块中上线', 'Leave & Rest arrive in Step 3'))
              }
            >
              {t('请假/休息', 'Leave / Rest')}
            </DQButton>
            <DQButton
              prominent
              icon={<Plus className="h-3.5 w-3.5" />}
              onClick={() =>
                setSheet({ kind: 'newTask', defaultCategoryId: isCategory ? route.id : null })
              }
            >
              {t('新建待办', 'New task')}
            </DQButton>
          </div>
        </div>

        {!isCategory && (
          <>
            <GoalPhasesBar />
            <div className="flex flex-wrap items-center gap-[10px]">
              <StudyDaysSummary />
              <BaselineSummary />
            </div>
          </>
        )}

        {/* Exact macOS listToolbar: Search first -> Segmented (全部/未完成) -> Spacer -> Archive */}
        <div className="flex items-center gap-2 text-[12px]">
          <div
            className={[
              'flex h-[28px] w-[186px] items-center gap-[5px] rounded-[8px] border bg-dq-surface px-[9px] transition-colors duration-120',
              searchFocused
                ? 'border-[color-mix(in_srgb,var(--dq-accent)_60%,transparent)]'
                : 'border-dq-line',
            ].join(' ')}
          >
            <Search className="h-[11.5px] w-[11.5px] shrink-0 text-dq-secondary" />
            <input
              ref={searchRef}
              value={query}
              onFocus={() => setSearchFocused(true)}
              onBlur={() => setSearchFocused(false)}
              onKeyDown={(e) => {
                if (e.key === 'Escape') {
                  setQuery('')
                  searchRef.current?.blur()
                }
              }}
              onChange={(e) => setQuery(e.target.value)}
              placeholder={t('搜索 (⌘F)', 'Search (⌘F)')}
              className="w-full bg-transparent text-[12px] text-dq-ink outline-none placeholder:text-dq-secondary/75"
            />
            {query && (
              <button
                type="button"
                onClick={() => setQuery('')}
                className="text-dq-secondary hover:text-dq-ink cursor-pointer"
              >
                <X className="h-3 w-3" />
              </button>
            )}
          </div>

          <DQSegmented
            value={filter}
            onChange={setFilter}
            options={[
              { value: 'all', title: t('全部', 'All') },
              { value: 'incomplete', title: t('未完成', 'Open') },
            ]}
          />

          <div className="flex-1" />

          <DQIconButton
            onClick={() => setSheet({ kind: 'taskArchive' })}
            title={t('暂停和已学完的任务', 'Paused and finished tasks')}
          >
            <Archive className="h-3.5 w-3.5" />
            <span>
              {t('任务归档', 'Archive')}
              {archiveCount > 0 ? ` (${archiveCount})` : ''}
            </span>
          </DQIconButton>
        </div>

        {/* Scrollable Task List */}
        <div className="min-h-0 flex-1 overflow-y-auto px-[1px] py-[2px]">
          {baseTasks.length === 0 ? (
            <EmptyState
              icon={<SquarePen className="h-[22px] w-[22px] stroke-[1.6]" />}
              title={t('暂无任务', 'No tasks')}
              subtitle={t(
                '设定一个每日基本量，坚持完成就能点亮日历。',
                'Set a daily baseline. Each day you meet it lights up the calendar.',
              )}
              button={t('新建待办', 'New task')}
              onAction={() =>
                setSheet({ kind: 'newTask', defaultCategoryId: isCategory ? route.id : null })
              }
            />
          ) : shown.length === 0 ? (
            <div className="space-y-1.5">
              <div className="flex flex-col items-center gap-2 py-8 text-[13px] text-dq-secondary">
                {trimmed ? (
                  <>
                    <Search className="h-5 w-5" />
                    <span>{t(`没有匹配「${trimmed}」的待办`, `No tasks match "${trimmed}"`)}</span>
                    <DQIconButton active onClick={() => setQuery('')}>
                      {t('清除搜索', 'Clear search')}
                    </DQIconButton>
                  </>
                ) : (
                  <>
                    <BadgeCheck className="h-[26px] w-[26px] text-dq-success" />
                    <span>{t('当前清单已全部完成。', 'Everything in this list is complete.')}</span>
                    <DQIconButton active onClick={() => setFilter('all')}>
                      {t('显示全部', 'Show all')}
                    </DQIconButton>
                  </>
                )}
              </div>
              <AddTaskRow
                onClick={() =>
                  setSheet({ kind: 'newTask', defaultCategoryId: isCategory ? route.id : null })
                }
              />
            </div>
          ) : (
            <div className="space-y-[6px] pb-2">
              <DndContext sensors={sensors} collisionDetection={closestCenter} onDragEnd={handleDragEnd}>
                <SortableContext items={primaryIds} strategy={verticalListSortingStrategy}>
                  {primaryTasks.map((task) => (
                    <TaskRow
                      key={task.id}
                      task={task}
                      sortable={primaryIds.length > 1}
                      visibleIds={primaryIds}
                      onMoveOrder={(id, dir) => handleMoveOrder(primaryIds, id, dir)}
                    />
                  ))}
                </SortableContext>
              </DndContext>

              {offPhaseTasks.length > 0 && (
                <>
                  <div className="flex items-center gap-2 px-1 pt-2 pb-0.5">
                    <span className="text-[11px] font-medium text-dq-secondary whitespace-nowrap">
                      {t('其他阶段 · 免结转', 'Other phases · No carryover')}
                    </span>
                    <div className="h-px flex-1 bg-dq-line" />
                  </div>
                  {offPhaseTasks.map((task) => (
                    <TaskRow
                      key={task.id}
                      task={task}
                      isOffPhase
                      visibleIds={offPhaseIds}
                      onMoveOrder={(id, dir) => handleMoveOrder(offPhaseIds, id, dir)}
                    />
                  ))}
                </>
              )}

              <AddTaskRow
                onClick={() =>
                  setSheet({ kind: 'newTask', defaultCategoryId: isCategory ? route.id : null })
                }
              />
            </div>
          )}
        </div>

        {/* Bottom strip placeholder until Step 3 interactive CalendarStrip */}
        {!isCategory && (
          <DQCard className="flex items-center justify-between px-3 py-2.5">
            <StatusLegend
              items={[
                { status: 'complete', label: t('达标', 'Met') },
                { status: 'excellent', label: t('优秀', 'Excellent') },
                { status: 'missed', label: t('未达标', 'Missed') },
                { status: 'leave', label: t('请假', 'Leave') },
                { status: 'rest', label: t('休息', 'Rest') },
              ]}
            />
            <span className="text-[10.5px] text-dq-secondary">
              {t('完整紧凑月历与周/月/年统计将在 Step 3 接入', 'Interactive calendar & stats ship in Step 3')}
            </span>
          </DQCard>
        )}
      </div>
    </div>
  )
}

function AddTaskRow({ onClick }: { onClick: () => void }) {
  const t = useT()
  return (
    <button
      type="button"
      onClick={onClick}
      className="flex h-[40px] w-full items-center justify-start gap-1.5 rounded-[12px] border border-dashed border-dq-line bg-transparent px-[14px] text-[13px] font-normal text-dq-secondary transition-all duration-120 hover:border-[color-mix(in_srgb,var(--dq-accent)_40%,transparent)] hover:bg-[color-mix(in_srgb,var(--dq-soft)_60%,transparent)] hover:font-medium hover:text-dq-accent cursor-pointer"
    >
      <Plus className="h-3.5 w-3.5" />
      {t('添加待办', 'Add a task')}
    </button>
  )
}
