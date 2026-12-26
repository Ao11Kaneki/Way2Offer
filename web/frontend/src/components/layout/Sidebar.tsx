import { BooksIcon, NoteIcon } from '@/components/dq/NavigationIcons'
import { useState, type ReactNode } from 'react'
import { motion } from 'framer-motion'
import {
  Crosshair,
  Folder,
  LayoutGrid,
  MessagesSquare,
  Moon,
  Pencil,
  Plus,
  SlidersHorizontal,
  Sun,
  Table2,
  Trash2,
} from 'lucide-react'
import { BrandIcon, DQButton, DQDialog, DQIconButton, DQ_SPRING, ProgressBar } from '@/components/dq'
import { SortableItem, SortableList } from '@/components/dq/SortableList'
import { quotaApi } from '@/lib/quotaApi'
import { routeKey, useAppStore, useT, type Route } from '@/stores/useAppStore'
import { useQuickNotesStore } from '@/stores/useQuickNotesStore'
import { useQuotaStore } from '@/stores/useQuotaStore'
import { hasActiveUpdateBadge, useUpdateStore } from '@/stores/useUpdateStore'
import { PWAInstallAction } from './PWAInstallAction'

export function Sidebar() {
  const route = useAppStore((s) => s.route)
  const setRoute = useAppStore((s) => s.setRoute)
  const appVersion = useAppStore((s) => s.version)
  const categories = useAppStore((s) => s.categories)
  const undoneBaselineCount = useAppStore((s) => s.undoneBaselineCount)
  const totalBaselineCount = useAppStore((s) => s.totalBaselineCount)
  const todayProgress = useAppStore((s) => s.todayProgress)
  const notesCount = useQuickNotesStore((s) => s.notes.length)
  const setSheet = useQuotaStore((s) => s.setSheet)
  const runQuota = useQuotaStore((s) => s.run)
  const hasActiveGoal = useQuotaStore((s) => Boolean(s.workspace?.selectedGoalID))
  const updateInfo = useUpdateStore((s) => s.info)
  const ignoredVersion = useUpdateStore((s) => s.ignoredVersion)
  const syncAttentionCount = useUpdateStore((s) => s.syncAttentionCount)
  const t = useT()
  const [confirmDeleteCat, setConfirmDeleteCat] = useState<{ id: string; name: string } | null>(null)
  const settingsBadgeCount =
    (hasActiveUpdateBadge({ info: updateInfo, ignoredVersion }, appVersion) ? 1 : 0) + syncAttentionCount

  const doneCount = Math.max(0, totalBaselineCount - undoneBaselineCount)

  return (
    <aside className="flex h-full w-[220px] md:w-[180px] shrink-0 flex-col bg-dq-surface select-none">
      <div className="flex flex-col items-center gap-[5px] pt-[32px] md:pt-[65px] pb-[20px]">
        <BrandIcon size={76} />
        <span className="dq-brand-name text-[15px] text-dq-ink">Way2Offer</span>
      </div>

      <nav className="flex flex-col gap-0" aria-label="Main navigation">
        <SidebarItem
          title={t('学习目标', 'Goals')}
          icon={<Crosshair className="h-[17px] w-[17px] stroke-[1.7]" />}
          route={{ kind: 'goals' }}
          shortcutHelp={t('学习目标 (⌘1)', 'Goals (⌘1)')}
        />
        <SidebarItem
          title={t('每日任务', 'Daily tasks')}
          icon={<LayoutGrid className="h-[17px] w-[17px] stroke-[1.7]" />}
          route={{ kind: 'workspace' }}
          count={undoneBaselineCount}
          shortcutHelp={t('每日任务 (⌘2)', 'Daily tasks (⌘2)')}
        />
        <SidebarItem
          title={t('知识库', 'Library')}
          icon={<BooksIcon className="h-[17px] w-[17px] stroke-[1.7]" />}
          route={{ kind: 'library' }}
          shortcutHelp={t('知识库 (⌘3)', 'Library (⌘3)')}
        />
        <SidebarItem
          title={t('投递进度', 'Applications')}
          icon={<Table2 className="h-[17px] w-[17px] stroke-[1.7]" />}
          route={{ kind: 'applications' }}
          shortcutHelp={t('投递进度 (⌘4)', 'Applications (⌘4)')}
        />
        <SidebarItem
          title={t('模拟面试', 'Interview')}
          icon={<MessagesSquare className="h-[17px] w-[17px] stroke-[1.7]" />}
          route={{ kind: 'interview' }}
          shortcutHelp={t('模拟面试 (⌘5)', 'Interview (⌘5)')}
        />
        <SidebarItem
          title={t('便签', 'Notes')}
          icon={<NoteIcon className="h-[17px] w-[17px] stroke-[1.7]" />}
          route={{ kind: 'notes' }}
          count={notesCount}
          shortcutHelp={t('便签 (⌘6)', 'Notes (⌘6)')}
        />
      </nav>

      <div className="flex items-center justify-between pt-[24px] pr-[14px] pb-[7px] pl-[25px]">
        <span className="text-[11px] font-semibold tracking-[0.6px] text-dq-secondary uppercase">
          {t('待办集合', 'COLLECTIONS')}
        </span>
        <DQIconButton
          disabled={!hasActiveGoal}
          onClick={() => setSheet({ kind: 'newCategory' })}
          title={t('新建集合 (⇧⌘N)', 'New collection (⇧⌘N)')}
          aria-label={t('新建集合', 'New collection')}
        >
          <Plus className="h-[12px] w-[12px] stroke-[2.2]" />
        </DQIconButton>
      </div>

      <div className="flex-1 overflow-y-auto">
        <div className="flex flex-col gap-[2px]">
          <SortableList
            ids={categories.map((c) => c.id)}
            onReorder={(nextIDs) => void runQuota(() => quotaApi.reorderCategories(nextIDs))}
          >
            {categories.map((cat) => {
              const isSelectedCat = route.kind === 'category' && route.id === cat.id
              return (
              <SortableItem key={cat.id} id={cat.id} className="group/cat relative">
                <SidebarItem
                  title={cat.name}
                  icon={<Folder className="h-[17px] w-[17px] stroke-[1.7]" />}
                  route={{ kind: 'category', id: cat.id }}
                  count={cat.count}
                  reserveTrailingOnMobile
                />
                <div
                  className={[
                    'absolute right-[14px] top-1/2 flex -translate-y-1/2 items-center gap-0.5 rounded-[6px] px-0.5 shadow-sm md:hidden md:group-hover/cat:flex md:group-focus-within/cat:flex',
                    isSelectedCat ? 'bg-dq-soft/95' : 'bg-dq-surface/95',
                  ].join(' ')}
                  onPointerDown={(e) => e.stopPropagation()}
                >
                  <button
                    type="button"
                    onClick={() => setSheet({ kind: 'renameCategory', categoryId: cat.id })}
                    title={t('重命名', 'Rename')}
                    aria-label={t(`重命名 ${cat.name}`, `Rename ${cat.name}`)}
                    className="rounded p-1 text-dq-secondary hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
                  >
                    <Pencil className="h-3 w-3" />
                  </button>
                  <button
                    type="button"
                    onClick={() => setConfirmDeleteCat({ id: cat.id, name: cat.name })}
                    title={t('删除集合（保留待办）', 'Delete collection (keep tasks)')}
                    aria-label={t(`删除 ${cat.name}`, `Delete ${cat.name}`)}
                    className="rounded p-1 text-dq-danger hover:bg-dq-hover cursor-pointer"
                  >
                    <Trash2 className="h-3 w-3" />
                  </button>
                </div>
              </SortableItem>
              )
            })}
          </SortableList>
        </div>
      </div>

      {route.kind !== 'workspace' && totalBaselineCount > 0 && (
        <button
          type="button"
          onClick={() => setRoute({ kind: 'workspace' })}
          title={t('返回工作台', 'Back to workspace')}
          className="mx-[12px] mb-[12px] rounded-[9px] border border-dq-line bg-dq-canvas p-[10px] text-left shadow-[var(--dq-card-shadow)] transition-colors hover:bg-dq-hover cursor-pointer"
        >
          <div className="mb-[7px] flex items-center justify-between text-[12px] font-medium">
            <span className="text-dq-ink">{t('今日进度', 'Today')}</span>
            <span className="dq-tabular text-dq-secondary">
              {doneCount}/{totalBaselineCount}
            </span>
          </div>
          <ProgressBar
            value={todayProgress}
            tint={doneCount === totalBaselineCount ? 'var(--dq-success)' : 'var(--dq-accent)'}
          />
        </button>
      )}

      <div className="mx-[24px] mb-[10px] h-px bg-dq-line" />
      <div className="px-[10px] pb-[6px]">
        <AppearanceToggle />
      </div>
      <div className="space-y-0.5 pb-[16px]">
        <PWAInstallAction variant="sidebar" />
        <SidebarItem
          title={t('设置', 'Settings')}
          icon={<SlidersHorizontal className="h-[17px] w-[17px] stroke-[1.7]" />}
          route={{ kind: 'settings' }}
          count={settingsBadgeCount}
          shortcutHelp={t('设置 (⌘,)', 'Settings (⌘,)')}
        />
      </div>

      <DQDialog
        open={confirmDeleteCat !== null}
        title={t(`删除集合「${confirmDeleteCat?.name ?? ''}」？`, `Delete collection "${confirmDeleteCat?.name ?? ''}"?`)}
        onClose={() => setConfirmDeleteCat(null)}
        width={380}
        footer={
          <>
            <DQButton onClick={() => setConfirmDeleteCat(null)}>{t('取消', 'Cancel')}</DQButton>
            <DQButton
              prominent
              destructive
              onClick={async () => {
                if (!confirmDeleteCat) return
                const target = confirmDeleteCat
                setConfirmDeleteCat(null)
                if (route.kind === 'category' && route.id === target.id) setRoute({ kind: 'workspace' })
                await runQuota(() => quotaApi.deleteCategory(target.id), t('已删除集合（待办移至未分类）', 'Collection deleted'))
              }}
            >
              {t('删除集合', 'Delete collection')}
            </DQButton>
          </>
        }
      >
        <p className="text-[13px] text-dq-secondary">
          {t('集合内的待办不会被删除，将自动移至「未分类」。', 'Tasks in this collection will be kept and moved to Uncategorized.')}
        </p>
      </DQDialog>
    </aside>
  )
}

function SidebarItem({
  title,
  icon,
  route,
  count,
  shortcutHelp,
  reserveTrailingOnMobile,
}: {
  title: string
  icon: ReactNode
  route: Route
  count?: number
  shortcutHelp?: string
  reserveTrailingOnMobile?: boolean
}) {
  const current = useAppStore((s) => s.route)
  const setRoute = useAppStore((s) => s.setRoute)
  const selected = routeKey(current) === routeKey(route)

  return (
    <div className="px-[10px]">
      <button
        type="button"
        onClick={() => setRoute(route)}
        title={shortcutHelp ?? title}
        aria-current={selected ? 'page' : undefined}
        className={[
          'flex w-full items-center gap-[10px] rounded-[8px] py-[7px] pl-[11px] text-[13px] leading-[1.3] cursor-pointer transition-colors duration-120 ease-out',
          reserveTrailingOnMobile ? 'pr-[56px] md:pr-[11px]' : 'pr-[11px]',
          selected
            ? 'bg-dq-soft font-medium text-dq-accent'
            : 'bg-transparent font-normal text-dq-ink hover:bg-dq-hover',
        ].join(' ')}
      >
        <span className="flex w-[19px] shrink-0 items-center justify-center">{icon}</span>
        <span className="min-w-0 flex-1 truncate text-left">{title}</span>
        {typeof count === 'number' && count > 0 && (
          <span
            className={[
              'dq-tabular shrink-0 rounded-full px-[6px] py-[2px] text-[11px] font-semibold leading-none',
              selected
                ? 'bg-[color-mix(in_srgb,var(--dq-accent)_14%,transparent)] text-dq-accent'
                : 'bg-dq-line text-dq-ink',
            ].join(' ')}
          >
            {count}
          </span>
        )}
      </button>
    </div>
  )
}

function AppearanceToggle() {
  const resolvedDark = useAppStore((s) => s.resolvedDark)
  const setAppearance = useAppStore((s) => s.setAppearance)
  const t = useT()

  const options = [
    { key: 'light' as const, title: t('浅色', 'Light'), active: !resolvedDark, Icon: Sun },
    { key: 'dark' as const, title: t('深色', 'Dark'), active: resolvedDark, Icon: Moon },
  ]

  return (
    <div
      role="group"
      aria-label={t('外观模式', 'Appearance')}
      className="flex items-center gap-[2px] rounded-[8px] border border-dq-line/60 bg-dq-track p-[2px]"
    >
      {options.map(({ key, title, active, Icon }) => (
        <button
          key={key}
          type="button"
          aria-pressed={active}
          onClick={() => void setAppearance(key)}
          className="relative flex h-[24px] flex-1 items-center justify-center gap-[5px] rounded-[6px] cursor-pointer"
        >
          {active && (
            <motion.span
              layoutId="dq-appearance-pill"
              transition={DQ_SPRING}
              className="absolute inset-0 rounded-[6px] bg-dq-surface shadow-[var(--dq-pill-shadow)]"
            />
          )}
          <Icon
            className={`relative z-10 h-[11px] w-[11px] stroke-[2] ${
              active ? 'text-dq-accent' : 'text-dq-secondary'
            }`}
          />
          <span
            className={`relative z-10 text-[12px] leading-none ${
              active ? 'font-semibold text-dq-ink' : 'font-medium text-dq-secondary'
            }`}
          >
            {title}
          </span>
        </button>
      ))}
    </div>
  )
}
