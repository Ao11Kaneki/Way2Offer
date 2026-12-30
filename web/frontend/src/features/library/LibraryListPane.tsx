import { CollapseIcon } from '@/components/dq/NavigationIcons'
import { useEffect, useMemo, useState } from 'react'
import {
  ArrowUpDown,
  ArrowUpRight,
  Bookmark,
  Building2,
  Check,
  ChevronDown,
  ChevronRight,
  ChevronUp,
  ExternalLink,
  FileText,
  Flame,
  Folder,
  GripVertical,
  MoreHorizontal,
  Pin,
  RefreshCw,
  Search,
  SlidersHorizontal,
  Star,
  X,
} from 'lucide-react'
import { DQButton, DQIconButton, DQInput } from '@/components/dq'
import { SortableItem, SortableList } from '@/components/dq/SortableList'
import {
  discoverAvailableCompanies,
  queryCompanyQuestions,
  type CompanyQueryResult,
} from '@/lib/companyCatalog'
import { libraryApi } from '@/lib/libraryApi'
import {
  applyPinnedOrder,
  groupIDOfQuestion,
  matchesQuestionSearch,
  questionDisplayID,
  questionFrequencyLabel,
  questionSeenCount,
  rankQuestions,
  reorderSubset,
  topicFamilyFor,
  topicSubcategoryFor,
  type BankQuestion,
} from '@/lib/libraryTypes'
import { useAppStore } from '@/stores/useAppStore'
import { detailTabKey, useLibraryStore } from '@/stores/useLibraryStore'

interface LibraryListPaneProps {
  visibleQuestions: BankQuestion[]
  scopeTitle: string
  companyResult: CompanyQueryResult | null
  availableCompanies?: ReturnType<typeof discoverAvailableCompanies>
  onCollapse: () => void
}

const MEMO_SECTIONS = ['全部', '实习/正职', '项目', '八股', '算法']
const CODETOP_PRESETS = [50, 100, 150, 200, 300, 500]

export function LibraryListPane({
  visibleQuestions,
  scopeTitle,
  companyResult,
  availableCompanies: sharedCompanies,
  onCollapse,
}: LibraryListPaneProps) {
  const snapshot = useLibraryStore((s) => s.snapshot)
  const scope = useLibraryStore((s) => s.scope)
  const selectedSubtopic = useLibraryStore((s) => s.selectedSubtopic)
  const setSelectedSubtopic = useLibraryStore((s) => s.setSelectedSubtopic)
  const selectSubtopic = useLibraryStore((s) => s.selectSubtopic)
  const memorizationOnly = useLibraryStore((s) => s.memorizationOnly)
  const setMemorizationOnly = useLibraryStore((s) => s.setMemorizationOnly)
  const starredOnly = useLibraryStore((s) => s.starredOnly)
  const setStarredOnly = useLibraryStore((s) => s.setStarredOnly)
  const algoSolvedFilter = useLibraryStore((s) => s.algoSolvedFilter)
  const setAlgoSolvedFilter = useLibraryStore((s) => s.setAlgoSolvedFilter)
  const memoSectionFilter = useLibraryStore((s) => s.memoSectionFilter)
  const setMemoSectionFilter = useLibraryStore((s) => s.setMemoSectionFilter)
  const search = useLibraryStore((s) => s.search)
  const companyQuery = useLibraryStore((s) => s.companyQuery)
  const setCompanyQuery = useLibraryStore((s) => s.setCompanyQuery)
  const companyGroupFilter = useLibraryStore((s) => s.companyGroupFilter)
  const setCompanyGroupFilter = useLibraryStore((s) => s.setCompanyGroupFilter)
  const setScope = useLibraryStore((s) => s.setScope)
  const editMode = useLibraryStore((s) => s.editMode)
  const activeTabKey = useLibraryStore((s) => s.activeTabKey)
  const activeCompanyId = useLibraryStore((s) => s.activeCodeTopCompanyId)
  const companyCatalogs = useLibraryStore((s) => s.companyCatalogs)
  const companyTopN = useLibraryStore((s) => s.companyTopN)
  const setActiveCodeTopCompany = useLibraryStore((s) => s.setActiveCodeTopCompany)
  const setCompanyTopN = useLibraryStore((s) => s.setCompanyTopN)
  const openTab = useLibraryStore((s) => s.openTab)
  const setModal = useLibraryStore((s) => s.setModal)
  const run = useLibraryStore((s) => s.run)

  const [ctPopoverPos, setCtPopoverPos] = useState<{ left: number; top: number } | null>(null)
  const [companyMenuOpen, setCompanyMenuOpen] = useState(false)
  const [companyPickerOpen, setCompanyPickerOpen] = useState(false)
  const [companyCategoryOpen, setCompanyCategoryOpen] = useState(false)
  const [hotMenuOpen, setHotMenuOpen] = useState(false)
  const [customTopN, setCustomTopN] = useState('100')
  const [refreshing, setRefreshing] = useState(false)
  const [collapsedGroups, setCollapsedGroups] = useState<Record<string, boolean>>({})
  const [ctxMenu, setCtxMenu] = useState<{ x: number; y: number; q: BankQuestion } | null>(null)
  const [ctxSubmenu, setCtxSubmenu] = useState<'move' | 'reorder' | null>(null)
  const [ctxMoveFamily, setCtxMoveFamily] = useState<string | null>(null)

  useEffect(() => {
    if (!ctxMenu && !companyMenuOpen && !companyPickerOpen && !companyCategoryOpen && !hotMenuOpen) return
    const close = () => {
      setCtxMenu(null)
      setCtxSubmenu(null)
      setCtxMoveFamily(null)
      setCompanyMenuOpen(false)
      setCompanyPickerOpen(false)
      setCompanyCategoryOpen(false)
      setHotMenuOpen(false)
    }
    window.addEventListener('click', close)
    return () => window.removeEventListener('click', close)
  }, [ctxMenu, companyMenuOpen, companyPickerOpen, companyCategoryOpen, hotMenuOpen])

  const bank = snapshot?.bank
  const memoSet = useMemo(() => new Set(bank?.memorization_bank_ids ?? []), [bank?.memorization_bank_ids])
  const pinnedIdsAll = useMemo(() => bank?.pinned_question_ids ?? [], [bank?.pinned_question_ids])
  const pinnedSet = useMemo(() => new Set(pinnedIdsAll), [pinnedIdsAll])
  const starredSet = useMemo(() => new Set(bank?.starred_question_ids ?? []), [bank?.starred_question_ids])
  const availableCompanies = useMemo(
    () =>
      sharedCompanies ??
      (bank ? discoverAvailableCompanies(bank.questions ?? [], bank.personal_interviews ?? []) : []),
    [sharedCompanies, bank],
  )
  const companyMatchById = useMemo(
    () => new Map((companyResult?.matches ?? []).map((m) => [m.question.id, m])),
    [companyResult],
  )
  const parentCompanyCount = useMemo(() => {
    const parent = companyResult?.resolution.parentFamily
    if (!parent || !bank) return 0
    return (
      queryCompanyQuestions(parent.name, bank.questions ?? [], bank.personal_interviews ?? [])
        ?.matches.length ?? 0
    )
  }, [companyResult, bank])

  const allSearchMatchesCount = useMemo(() => {
    if (!search.trim() || !bank) return 0
    return bank.questions.filter((q) => matchesQuestionSearch(q, search)).length
  }, [search, bank])

  const companyCategoryOptions = useMemo(() => {
    if (!snapshot || !companyResult) return []
    const catalog = snapshot.bank.topic_catalog ?? {}
    const counts = new Map<string, number>()
    for (const m of companyResult.matches) {
      const gid = groupIDOfQuestion(m.question, catalog)
      counts.set(gid, (counts.get(gid) ?? 0) + 1)
    }
    const ordered: Array<{ id: string; title: string; count: number }> = []
    for (const g of snapshot.groups) {
      const c = counts.get(g.id)
      if (c) {
        ordered.push({ id: g.id, title: g.title, count: c })
        counts.delete(g.id)
      }
    }
    for (const [id, count] of counts) {
      ordered.push({ id, title: id.split(':')[1] || id, count })
    }
    return ordered
  }, [snapshot, companyResult])

  const groupedQuestions = useMemo(() => {
    if (!snapshot || (scope.kind !== 'hot100' && scope.kind !== 'all' && scope.kind !== 'company')) return []
    const labels = new Map(snapshot.groups.map((group) => [group.id, group.title]))
    const groups = new Map<string, BankQuestion[]>()
    if (scope.kind !== 'hot100') {
      for (const g of snapshot.groups) groups.set(g.id, [])
    }
    for (const q of visibleQuestions) {
      const id = scope.kind === 'hot100'
        ? q.hot100_group?.trim() || q.topic?.trim() || '其他'
        : groupIDOfQuestion(q, snapshot.bank.topic_catalog ?? {})
      const items = groups.get(id) ?? []
      items.push(q)
      groups.set(id, items)
    }
    return Array.from(groups)
      .filter(([, items]) => items.length > 0)
      .map(([id, items]) => {
        const orderedItems =
          scope.kind === 'hot100'
            ? applyPinnedOrder(
                [...items].sort((a, b) => (a.hot100_rank ?? 9999) - (b.hot100_rank ?? 9999)),
                pinnedIdsAll,
              )
            : scope.kind === 'company'
              ? applyPinnedOrder(items, pinnedIdsAll)
              : items
        const name = scope.kind === 'hot100' ? id : labels.get(id) || orderedItems[0].section
        return { key: scope.kind + ':' + id, name, items: orderedItems }
      })
  }, [scope.kind, snapshot, visibleQuestions, pinnedIdsAll])

  if (!snapshot || !bank) return null

  const visibleIds = visibleQuestions.map((q) => q.id)
  const allBookmarked = visibleIds.length > 0 && visibleIds.every((id) => memoSet.has(id))

  const activeGroup = scope.kind === 'group' ? snapshot.groups.find((g) => g.id === scope.id) : null
  const customOrderGroupId =
    scope.kind === 'group' && (bank.question_order?.[scope.id]?.length ?? 0) > 0
      ? scope.id
      : scope.kind === 'algorithms' &&
          activeCompanyId == null &&
          (bank.question_order?.['算法:算法']?.length ?? 0) > 0
        ? '算法:算法'
        : null
  const scopedEntityDoc = (() => {
    if (!activeGroup) return null
    if (activeGroup.section === '项目') {
      const pid = activeGroup.id.replace(/^project:/, '')
      return snapshot.projectDocs.find((d) => d.project_id === pid)
        ? { kind: 'projectDoc' as const, id: snapshot.projectDocs.find((d) => d.project_id === pid)!.id, entityId: pid }
        : { kind: 'projectDoc' as const, id: null, entityId: pid }
    }
    if (activeGroup.section === '实习/正职') {
      const eid = activeGroup.id.replace(/^experience:/, '')
      return snapshot.experienceDocs.find((d) => d.experience_id === eid)
        ? { kind: 'experienceDoc' as const, id: snapshot.experienceDocs.find((d) => d.experience_id === eid)!.id, entityId: eid }
        : { kind: 'experienceDoc' as const, id: null, entityId: eid }
    }
    return null
  })()

  const activeCompany = activeCompanyId != null ? snapshot.codetopCompanies.find((c) => c.id === activeCompanyId) : null
  const activeCompanyCat = activeCompanyId != null ? companyCatalogs[activeCompanyId] : null
  const companyRankMap = new Map<string, { rank: number; freq: number }>()
  if (activeCompanyCat) {
    for (const e of activeCompanyCat.questions) {
      if (e.leetcode_id) companyRankMap.set(`lc:${e.leetcode_id}`, { rank: e.codetop_rank, freq: e.frequency ?? 0 })
      if (e.slug) companyRankMap.set(`slug:${e.slug}`, { rank: e.codetop_rank, freq: e.frequency ?? 0 })
    }
  }

  const saveUnpinnedGroupOrder = (groupID: string, nextUnpinnedIDs: string[]) => {
    const existing = bank.question_order?.[groupID] ?? []
    const merged = existing.length > 0 ? reorderSubset(nextUnpinnedIDs, existing) : nextUnpinnedIDs
    void run(() => libraryApi.updateOrder({ questionOrder: { [groupID]: merged } }))
  }

  const swapAndSave = (ids: string[], idx: number, delta: number, onSave: (next: string[]) => void) => {
    const target = idx + delta
    if (target < 0 || target >= ids.length) return
    const next = [...ids]
    ;[next[idx], next[target]] = [next[target], next[idx]]
    onSave(next)
  }

  type RowReorderCfg = {
    ids: string[]
    showArrows: boolean
    onMove: (next: string[]) => void
  }

  // Row renderer
  const renderRow = (
    q: BankQuestion,
    idx: number,
    showPos: number,
    isPinned: boolean,
    reorder?: RowReorderCfg | null,
  ) => {
    const isSelected = activeTabKey === detailTabKey({ kind: 'question', id: q.id })
    const isAlgo = q.section === '算法'
    const isBookmarked = memoSet.has(q.id)
    const isStarred = starredSet.has(q.id)

    let subtitle = ''
    if (!isAlgo) {
      const cMatch = scope.kind === 'company' ? companyMatchById.get(q.id) : undefined
      if (cMatch && companyResult) {
        const companyPart =
          cMatch.matchedPersonalCount > 0
            ? `${companyResult.resolution.displayName} ${cMatch.companySeenCount} 次（含个人 ${cMatch.matchedPersonalCount} 次）`
            : `${companyResult.resolution.displayName} ${cMatch.companySeenCount} 次`
        subtitle = [
          questionDisplayID(q),
          companyPart,
          `总 ${questionSeenCount(q)} 次`,
          q.topic ?? '',
        ]
          .filter(Boolean)
          .join(' · ')
      } else if (q.section === '八股') {
        const sub = topicSubcategoryFor(q.topic ?? '', bank.topic_catalog ?? {})
        subtitle = [questionDisplayID(q), sub, questionFrequencyLabel(q)].filter(Boolean).join(' · ')
      } else {
        subtitle = `${questionDisplayID(q)} · ${questionFrequencyLabel(q)}`
      }
    } else {
      const cInfo =
        (q.leetcode_id && companyRankMap.get(`lc:${q.leetcode_id}`)) ||
        (q.slug && companyRankMap.get(`slug:${q.slug}`))
      const rankTag = cInfo
        ? `${activeCompany?.name ?? ''} #${cInfo.rank}${cInfo.freq ? ` · 考 ${cInfo.freq} 次` : ''}`
        : q.codetop_rank
          ? `CodeTop #${q.codetop_rank}`
          : q.hot100_rank
            ? `Hot 100 #${q.hot100_rank}`
            : questionDisplayID(q)
      const solCount = (q.solutions ?? []).length
      subtitle = [
        rankTag,
        q.leetcode_id ? `LC ${q.leetcode_id}` : '',
        q.difficulty ?? '',
        solCount > 0 ? `${solCount} 种解法` : '',
      ]
        .filter(Boolean)
        .join(' · ')
    }

    return (
      <div
        key={q.id}
        onClick={() => openTab({ kind: 'question', id: q.id })}
        onDoubleClick={() => openTab({ kind: 'question', id: q.id }, { newTab: true })}
        onContextMenu={(e) => {
          e.preventDefault()
          setCtxSubmenu(null)
          setCtxMoveFamily(null)
          setCtxMenu({ x: e.clientX, y: e.clientY, q })
        }}
        className={[
          'group flex items-start gap-2 border-b border-dq-line px-2.5 py-[10px] transition-colors cursor-pointer select-none',
          isSelected
            ? 'bg-dq-accent-fill text-white'
            : 'text-dq-ink hover:bg-dq-hover',
        ].join(' ')}
      >
        {reorder && (
          <span
            title={isPinned ? '拖动调整置顶顺序' : '拖动或点击右侧箭头调整顺序'}
            className="mt-1 shrink-0"
          >
            <GripVertical
              className={`h-3.5 w-3.5 opacity-50 group-hover:opacity-90 ${
                isSelected ? 'text-white' : 'text-dq-secondary'
              }`}
            />
          </span>
        )}
        <span
          className={`dq-tabular mt-0.5 min-w-[22px] shrink-0 text-right text-[11px] font-semibold ${
            isSelected ? 'text-white/90' : 'text-dq-accent'
          }`}
        >
          {showPos}
        </span>
        <div className="min-w-0 flex-1 space-y-0.5">
          <div className="line-clamp-2 text-[13px] font-medium leading-[1.45]">{q.title}</div>
          <div
            className={`dq-tabular truncate text-[11.5px] leading-[1.35] ${
              isSelected ? 'text-white/80' : 'text-dq-secondary'
            }`}
          >
            {subtitle}
          </div>
        </div>
        <div
          className="flex shrink-0 items-center gap-1"
          onClick={(e) => e.stopPropagation()}
          onPointerDown={(e) => e.stopPropagation()}
        >
          {isPinned && (
            <button
              type="button"
              title="已置顶（点击取消置顶）"
              onClick={() => void run(() => libraryApi.togglePinned(q.id, false), '已取消置顶')}
              className={`mt-0.5 flex h-4 w-4 items-center justify-center rounded cursor-pointer ${
                isSelected ? 'hover:bg-white/20 text-white' : 'hover:bg-dq-surface text-dq-accent'
              }`}
            >
              <Pin className="h-3 w-3 fill-current" />
            </button>
          )}
          {(isStarred || (isBookmarked && !reorder?.showArrows)) && (
            <QuestionMarkBadge
              isBookmarked={isBookmarked}
              isStarred={isStarred}
              isSelected={isSelected}
            />
          )}
          {reorder?.showArrows && (
            <div className="flex flex-col gap-0.5">
              <button
                type="button"
                disabled={idx === 0}
                title={isPinned ? '置顶上移' : '上移一题'}
                onClick={() => swapAndSave(reorder.ids, idx, -1, reorder.onMove)}
                className={`flex h-4 w-4 items-center justify-center rounded disabled:opacity-30 cursor-pointer ${
                  isSelected ? 'hover:bg-white/20 text-white' : 'hover:bg-dq-surface text-dq-secondary'
                }`}
              >
                <ChevronUp className="h-3 w-3" />
              </button>
              <button
                type="button"
                disabled={idx === reorder.ids.length - 1}
                title={isPinned ? '置顶下移' : '下移一题'}
                onClick={() => swapAndSave(reorder.ids, idx, 1, reorder.onMove)}
                className={`flex h-4 w-4 items-center justify-center rounded disabled:opacity-30 cursor-pointer ${
                  isSelected ? 'hover:bg-white/20 text-white' : 'hover:bg-dq-surface text-dq-secondary'
                }`}
              >
                <ChevronDown className="h-3 w-3" />
              </button>
            </div>
          )}
        </div>
      </div>
    )
  }

  const renderQuestionBlock = (
    items: BankQuestion[],
    opts: {
      unpinnedGroupId?: string
      allowUnpinnedReorder?: boolean
      posFor?: (q: BankQuestion, totalIdx: number) => number
    } = {},
  ) => {
    const pinned = items.filter((q) => pinnedSet.has(q.id))
    const unpinned = items.filter((q) => !pinnedSet.has(q.id))
    const pinnedIds = pinned.map((q) => q.id)
    const unpinnedIds = unpinned.map((q) => q.id)
    const canReorderPinned = !search.trim() && pinnedIds.length > 1
    const canReorderUnpinned =
      Boolean(opts.allowUnpinnedReorder) &&
      editMode &&
      !search.trim() &&
      Boolean(opts.unpinnedGroupId) &&
      unpinnedIds.length > 1
    const posFor = opts.posFor ?? ((_: BankQuestion, totalIdx: number) => totalIdx + 1)

    return (
      <>
        {pinned.length > 0 && (
          <SortableList
            ids={pinnedIds}
            disabled={!canReorderPinned}
            onReorder={(next) => void run(() => libraryApi.reorderPinned(next), '置顶顺序已更新')}
          >
            {pinned.map((q, i) => {
              const row = renderRow(
                q,
                i,
                posFor(q, i),
                true,
                canReorderPinned
                  ? {
                      ids: pinnedIds,
                      showArrows: editMode,
                      onMove: (next) => void run(() => libraryApi.reorderPinned(next), '置顶顺序已更新'),
                    }
                  : null,
              )
              return canReorderPinned ? (
                <SortableItem key={q.id} id={q.id}>
                  {row}
                </SortableItem>
              ) : (
                row
              )
            })}
          </SortableList>
        )}
        {unpinned.length > 0 && (
          <SortableList
            ids={unpinnedIds}
            disabled={!canReorderUnpinned}
            onReorder={(next) => {
              if (opts.unpinnedGroupId) saveUnpinnedGroupOrder(opts.unpinnedGroupId, next)
            }}
          >
            {unpinned.map((q, i) => {
              const totalIdx = pinned.length + i
              const row = renderRow(
                q,
                i,
                posFor(q, totalIdx),
                false,
                canReorderUnpinned && opts.unpinnedGroupId
                  ? {
                      ids: unpinnedIds,
                      showArrows: true,
                      onMove: (next) => saveUnpinnedGroupOrder(opts.unpinnedGroupId!, next),
                    }
                  : null,
              )
              return canReorderUnpinned ? (
                <SortableItem key={q.id} id={q.id}>
                  {row}
                </SortableItem>
              ) : (
                row
              )
            })}
          </SortableList>
        )}
      </>
    )
  }

  return (
    <div className="flex h-full flex-col bg-dq-canvas/60">
      {/* Middle List Header */}
      <div className="space-y-2 border-b border-dq-line bg-dq-canvas px-3 py-2">
        <div className="flex items-center justify-between gap-2">
          <div className="min-w-0">
            <div className="flex min-w-0 items-baseline gap-1.5">
              <h2 className="truncate text-[13px] font-semibold text-dq-ink">{scopeTitle}</h2>
              <span className="dq-tabular shrink-0 text-[11px] text-dq-secondary">
                {scope.kind === 'company' && !companyResult
                  ? `${availableCompanies.length} 家公司`
                  : `${visibleQuestions.length} 题`}
              </span>
            </div>
            {scope.kind === 'company' && companyResult && (
              <div className="truncate text-[10.5px] text-dq-secondary">
                {companyResult.resolution.family?.relatedSummary
                  ? `含 ${companyResult.resolution.family.relatedSummary} · `
                  : ''}
                命中 {companyResult.uniqueSourceCount} 场面经
              </div>
            )}
          </div>
          <DQIconButton onClick={onCollapse} title="折叠题目列表">
            <CollapseIcon className="size-3" />
          </DQIconButton>
        </div>

        {/* Quick Filters: Memorization-only exit, custom order reset, Starred filter, Algorithm solved filter */}
        {(starredSet.size > 0 ||
          starredOnly ||
          (memorizationOnly && scope.kind === 'group') ||
          customOrderGroupId !== null ||
          scope.kind === 'algorithms' ||
          scope.kind === 'hot100') && (
          <div className="flex flex-wrap items-center gap-1.5">
            {memorizationOnly && scope.kind === 'group' && (
              <button
                type="button"
                onClick={() => setMemorizationOnly(false)}
                className="inline-flex items-center gap-1 rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-medium text-dq-accent hover:bg-dq-accent/20 cursor-pointer"
                title="点击切回全部题库范围"
              >
                <Bookmark className="h-2.5 w-2.5 fill-dq-accent" />
                <span>仅看背诵库</span>
                <X className="h-2.5 w-2.5" />
              </button>
            )}
            {customOrderGroupId && (
              <button
                type="button"
                onClick={() =>
                  void run(
                    () => libraryApi.updateOrder({ resetGroup: customOrderGroupId }),
                    '已恢复本组默认顺序',
                  )
                }
                className="inline-flex items-center gap-1 rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-medium text-dq-accent hover:bg-dq-accent/20 cursor-pointer"
                title="本组当前使用手动题序，点击恢复默认排序"
              >
                <ArrowUpDown className="h-2.5 w-2.5" />
                <span>手动排序</span>
                <X className="h-2.5 w-2.5" />
              </button>
            )}
            {(starredSet.size > 0 || starredOnly) && (
              <button
                type="button"
                onClick={() => setStarredOnly(!starredOnly)}
                className={`inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-[11px] font-medium transition-colors cursor-pointer ${
                  starredOnly
                    ? 'bg-amber-500/15 text-amber-600 dark:text-amber-400'
                    : 'bg-dq-surface text-dq-secondary hover:bg-dq-hover hover:text-dq-ink'
                }`}
                title="仅查看已标星题目"
              >
                <Star className={`h-2.5 w-2.5 ${starredOnly ? 'fill-current' : ''}`} />
                <span>已标记</span>
              </button>
            )}
            {(scope.kind === 'algorithms' || scope.kind === 'hot100') && (
              <div className="inline-flex items-center rounded-full bg-dq-surface p-0.5 text-[11px]">
                {(
                  [
                    ['all', '全部'],
                    ['solved', '已有解法'],
                    ['unsolved', '未做'],
                  ] as const
                ).map(([k, label]) => (
                  <button
                    key={k}
                    type="button"
                    onClick={() => setAlgoSolvedFilter(k)}
                    className={`rounded-full px-2 py-[1px] transition-colors cursor-pointer ${
                      algoSolvedFilter === k
                        ? 'bg-dq-soft font-semibold text-dq-accent'
                        : 'text-dq-secondary hover:text-dq-ink'
                    }`}
                  >
                    {label}
                  </button>
                ))}
              </div>
            )}
          </div>
        )}

        {/* Company Query Picker + Free-text Search */}
        {scope.kind === 'company' && (
          <div className="space-y-1.5">
            <div className="flex items-center gap-1.5">
              <div className="relative shrink-0" onClick={(e) => e.stopPropagation()}>
                <DQIconButton
                  active={companyResult !== null}
                  onClick={() => setCompanyPickerOpen((v) => !v)}
                >
                  <Building2 className="h-3 w-3" />
                  <span>{companyResult?.resolution.displayName ?? '选择公司'}</span>
                  <ChevronDown className="h-2.5 w-2.5" />
                </DQIconButton>
                {companyPickerOpen && (
                  <div className="absolute left-0 top-full z-40 mt-1 max-h-[280px] w-52 overflow-y-auto rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] shadow-xl">
                    <button
                      type="button"
                      onClick={() => {
                        setCompanyPickerOpen(false)
                        setCompanyQuery('')
                      }}
                      className={`flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer ${
                        !companyQuery.trim() ? 'font-semibold text-dq-accent' : 'text-dq-ink'
                      }`}
                    >
                      全部公司总览
                    </button>
                    {availableCompanies.length > 0 && <div className="my-1 h-px bg-dq-line" />}
                    {availableCompanies.map((c) => (
                      <button
                        key={c.name}
                        type="button"
                        onClick={() => {
                          setCompanyPickerOpen(false)
                          setCompanyQuery(c.name)
                        }}
                        className={`flex w-full items-center justify-between gap-2 rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer ${
                          companyResult?.resolution.displayName === c.name
                            ? 'font-semibold text-dq-accent'
                            : 'text-dq-ink'
                        }`}
                      >
                        <span className="truncate">{c.name}</span>
                        <span className="dq-tabular shrink-0 text-[10.5px] text-dq-secondary">
                          {c.questionCount}题·{c.sourceCount}场
                        </span>
                      </button>
                    ))}
                  </div>
                )}
              </div>

              <div className="flex min-w-0 flex-1 items-center gap-1.5 rounded-[7px] border border-dq-line bg-dq-surface px-2 py-[4px]">
                <Search className="h-3 w-3 shrink-0 text-dq-secondary" />
                <input
                  value={companyQuery}
                  onChange={(e) => setCompanyQuery(e.target.value)}
                  placeholder="输入公司名，如 腾讯、腾娱…"
                  className="min-w-0 flex-1 bg-transparent text-[11.5px] text-dq-ink placeholder:text-dq-secondary focus:outline-none"
                />
                {companyQuery && (
                  <button
                    type="button"
                    onClick={() => setCompanyQuery('')}
                    className="text-dq-secondary hover:text-dq-ink cursor-pointer"
                    title="清除公司筛选"
                  >
                    <X className="h-3 w-3" />
                  </button>
                )}
              </div>
            </div>

            {companyResult && (visibleIds.length > 0 || companyResult.resolution.parentFamily || companyCategoryOptions.length > 1) && (
              <div className="flex flex-wrap items-center gap-1.5">
                {companyCategoryOptions.length > 1 && (
                  <div className="relative shrink-0" onClick={(e) => e.stopPropagation()}>
                    <DQIconButton
                      active={companyGroupFilter !== null}
                      onClick={() => setCompanyCategoryOpen((v) => !v)}
                    >
                      <Folder className="h-3 w-3" />
                      <span>
                        {companyGroupFilter
                          ? (companyCategoryOptions.find((c) => c.id === companyGroupFilter)?.title ?? '全部分类')
                          : '全部分类'}
                      </span>
                      <ChevronDown className="h-2.5 w-2.5" />
                    </DQIconButton>
                    {companyCategoryOpen && (
                      <div className="absolute left-0 top-full z-40 mt-1 max-h-[260px] w-48 overflow-y-auto rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] shadow-xl">
                        <button
                          type="button"
                          onClick={() => {
                            setCompanyCategoryOpen(false)
                            setCompanyGroupFilter(null)
                          }}
                          className={`flex w-full items-center justify-between gap-2 rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer ${
                            companyGroupFilter === null ? 'font-semibold text-dq-accent' : 'text-dq-ink'
                          }`}
                        >
                          <span>全部分类</span>
                          <span className="dq-tabular text-[10.5px] text-dq-secondary">
                            {companyResult.matches.length} 题
                          </span>
                        </button>
                        <div className="my-1 h-px bg-dq-line" />
                        {companyCategoryOptions.map((cat) => (
                          <button
                            key={cat.id}
                            type="button"
                            onClick={() => {
                              setCompanyCategoryOpen(false)
                              setCompanyGroupFilter(cat.id)
                            }}
                            className={`flex w-full items-center justify-between gap-2 rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer ${
                              companyGroupFilter === cat.id ? 'font-semibold text-dq-accent' : 'text-dq-ink'
                            }`}
                          >
                            <span className="truncate">{cat.title}</span>
                            <span className="dq-tabular shrink-0 text-[10.5px] text-dq-secondary">
                              {cat.count} 题
                            </span>
                          </button>
                        ))}
                      </div>
                    )}
                  </div>
                )}
                {companyResult.resolution.parentFamily && (
                  <DQIconButton
                    onClick={() => setCompanyQuery(companyResult.resolution.parentFamily!.name)}
                  >
                    <ArrowUpRight className="h-3 w-3" />
                    <span>
                      查看全部「{companyResult.resolution.parentFamily.name}」系
                      {parentCompanyCount > 0 ? `（${parentCompanyCount} 题）` : ''}
                    </span>
                  </DQIconButton>
                )}
                {visibleIds.length > 0 && (
                  <DQIconButton
                    onClick={() =>
                      void run(
                        () => libraryApi.toggleMemorization(visibleIds, !allBookmarked),
                        allBookmarked ? '已移出背诵题库' : '已全单加入背诵题库',
                      )
                    }
                  >
                    <Bookmark className="h-3 w-3" />
                    <span>{allBookmarked ? '移出背诵' : '全单背诵'}</span>
                  </DQIconButton>
                )}
              </div>
            )}
          </div>
        )}

        {/* Memorization capsule filter row */}
        {scope.kind === 'memorization' && (
          <div className="flex flex-wrap gap-1">
            {MEMO_SECTIONS.map((sec) => {
              const active = memoSectionFilter === sec
              return (
                <button
                  key={sec}
                  type="button"
                  onClick={() => setMemoSectionFilter(sec)}
                  className={[
                    'rounded-full px-2 py-[3px] text-[11px] font-medium transition-colors cursor-pointer',
                    active
                      ? 'bg-dq-accent-fill text-white'
                      : 'bg-dq-canvas text-dq-secondary hover:bg-dq-hover hover:text-dq-ink',
                  ].join(' ')}
                >
                  {sec}
                </button>
              )
            })}
          </div>
        )}

        {/* Knowledge subcategory filter pills + batch bookmark */}
        {activeGroup && activeGroup.section === '八股' && (() => {
          const catalog = bank.topic_catalog ?? {}
          const poolBase = memorizationOnly
            ? bank.questions.filter((q) => memoSet.has(q.id))
            : bank.questions
          const familyQs = poolBase.filter((q) => groupIDOfQuestion(q, catalog) === activeGroup.id)
          const subCountMap = new Map<string, { name: string; count: number }>()
          for (const q of familyQs) {
            const sub = topicSubcategoryFor(q.topic ?? '', catalog)
            const key = sub.trim().toLowerCase()
            const prev = subCountMap.get(key)
            subCountMap.set(key, { name: prev?.name ?? sub, count: (prev?.count ?? 0) + 1 })
          }
          const orderedSubs: Array<{ name: string; count: number }> = []
          const seen = new Set<string>()
          for (const configured of catalog[activeGroup.title] ?? []) {
            const key = configured.trim().toLowerCase()
            if (seen.has(key)) continue
            seen.add(key)
            const count = subCountMap.get(key)?.count ?? 0
            if (count > 0 || (!memorizationOnly && editMode)) {
              orderedSubs.push({ name: configured, count })
            }
          }
          for (const [key, entry] of subCountMap) {
            if (!seen.has(key)) orderedSubs.push({ name: entry.name, count: entry.count })
          }
          const targetAllQs = bank.questions.filter((q) => {
            if (groupIDOfQuestion(q, catalog) !== activeGroup.id) return false
            if (!selectedSubtopic) return true
            return (
              topicSubcategoryFor(q.topic ?? '', catalog).trim().toLowerCase() ===
              selectedSubtopic.trim().toLowerCase()
            )
          })
          const targetIds = targetAllQs.map((q) => q.id)
          const targetAllMemo = targetIds.length > 0 && targetIds.every((id) => memoSet.has(id))
          return (
            <div className="space-y-1.5">
              {targetIds.length > 0 && (
                <div className="flex flex-wrap items-center gap-1.5">
                  <DQIconButton
                    onClick={() =>
                      void run(
                        () => libraryApi.toggleMemorization(targetIds, !targetAllMemo),
                        targetAllMemo ? '已移出背诵题库' : '已加入背诵题库',
                      )
                    }
                  >
                    <Bookmark className="h-3 w-3" />
                    <span>{targetAllMemo ? '移出背诵' : selectedSubtopic ? '本小类背诵' : '全类背诵'}</span>
                  </DQIconButton>
                </div>
              )}
              {orderedSubs.length > 0 && (
                <div className="flex flex-wrap gap-1">
                  <button
                    type="button"
                    onClick={() => setSelectedSubtopic(null)}
                    className={[
                      'dq-tabular rounded-full px-2 py-[3px] text-[11px] font-medium transition-colors cursor-pointer',
                      !selectedSubtopic
                        ? 'bg-dq-accent-fill text-white'
                        : 'bg-dq-canvas text-dq-secondary hover:bg-dq-hover hover:text-dq-ink',
                    ].join(' ')}
                  >
                    全部 {familyQs.length}
                  </button>
                  {orderedSubs.map((sub) => {
                    const active =
                      selectedSubtopic?.trim().toLowerCase() === sub.name.trim().toLowerCase()
                    return (
                      <button
                        key={sub.name}
                        type="button"
                        onClick={() =>
                          active ? setSelectedSubtopic(null) : selectSubtopic(activeGroup.id, sub.name)
                        }
                        className={[
                          'dq-tabular rounded-full px-2 py-[3px] text-[11px] font-medium transition-colors cursor-pointer',
                          active
                            ? 'bg-dq-accent-fill text-white'
                            : 'bg-dq-canvas text-dq-secondary hover:bg-dq-hover hover:text-dq-ink',
                        ].join(' ')}
                      >
                        {sub.name} {sub.count}
                      </button>
                    )
                  })}
                </div>
              )}
            </div>
          )
        })()}

        {/* Project / Experience quick Doc + batch bookmark */}
        {scopedEntityDoc && (
          <div className="flex flex-wrap items-center gap-1.5">
            <DQIconButton
              active={Boolean(scopedEntityDoc.id)}
              onClick={() => {
                if (scopedEntityDoc.id) {
                  openTab({ kind: scopedEntityDoc.kind, id: scopedEntityDoc.id }, { newTab: true })
                } else {
                  setModal({
                    kind: 'newDoc',
                    docKind: scopedEntityDoc.kind === 'projectDoc' ? 'project' : 'experience',
                    defaultEntityId: scopedEntityDoc.entityId,
                  })
                }
              }}
            >
              <FileText className="h-3 w-3" />
              <span>{scopedEntityDoc.id ? '打开文档' : '新建文档'}</span>
            </DQIconButton>
            {visibleIds.length > 0 && (
              <DQIconButton
                onClick={() =>
                  void run(
                    () => libraryApi.toggleMemorization(visibleIds, !allBookmarked),
                    allBookmarked ? '已移出背诵题库' : '已全类加入背诵题库',
                  )
                }
              >
                <Bookmark className="h-3 w-3" />
                <span>{allBookmarked ? '移出背诵' : '全类背诵'}</span>
              </DQIconButton>
            )}
          </div>
        )}

        {/* CodeTop Company Picker + Top-N Popover */}
        {scope.kind === 'algorithms' && (
          <div className="relative flex flex-wrap items-center gap-1.5">
            <div className="relative" onClick={(e) => e.stopPropagation()}>
              <DQIconButton
                active={activeCompanyId !== null}
                onClick={() => setCompanyMenuOpen((v) => !v)}
              >
                <Building2 className="h-3 w-3" />
                <span>{activeCompany?.name ?? '全部企业'}</span>
                <ChevronDown className="h-2.5 w-2.5" />
              </DQIconButton>
              {companyMenuOpen && (
                <div className="absolute left-0 top-full z-40 mt-1 max-h-[280px] w-40 overflow-y-auto rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] shadow-xl">
                  <button
                    type="button"
                    onClick={() => {
                      setCompanyMenuOpen(false)
                      void setActiveCodeTopCompany(null)
                    }}
                    className={`flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer ${
                      activeCompanyId === null ? 'font-semibold text-dq-accent' : 'text-dq-ink'
                    }`}
                  >
                    全部企业
                  </button>
                  <div className="my-1 h-px bg-dq-line" />
                  {snapshot.codetopCompanies.map((c) => (
                    <button
                      key={c.id}
                      type="button"
                      onClick={() => {
                        setCompanyMenuOpen(false)
                        void setActiveCodeTopCompany(c.id)
                      }}
                      className={`flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer ${
                        activeCompanyId === c.id ? 'font-semibold text-dq-accent' : 'text-dq-ink'
                      }`}
                    >
                      {c.name}
                    </button>
                  ))}
                </div>
              )}
            </div>

            <div className="relative">
              <DQIconButton
                active={ctPopoverPos !== null}
                onClick={(e) => {
                  if (ctPopoverPos) {
                    setCtPopoverPos(null)
                    return
                  }
                  const rect = e.currentTarget.getBoundingClientRect()
                  setCtPopoverPos({
                    left: Math.max(12, Math.min(window.innerWidth - 332, rect.left)),
                    top: Math.min(window.innerHeight - 280, rect.bottom + 6),
                  })
                }}
              >
                <SlidersHorizontal className="h-3 w-3" />
                <span>
                  {activeCompanyId != null
                    ? companyTopN[activeCompanyId]
                      ? `前 ${companyTopN[activeCompanyId]} 名`
                      : '全部排名'
                    : bank.codetop_top_n
                      ? `前 ${bank.codetop_top_n} 名`
                      : '引入 Top-N'}
                </span>
              </DQIconButton>

              {ctPopoverPos && (
                <>
                  <div className="fixed inset-0 z-[65]" onClick={() => setCtPopoverPos(null)} />
                  <div
                    style={{ left: ctPopoverPos.left, top: ctPopoverPos.top }}
                    className="fixed z-[70] w-[320px] space-y-3 rounded-[12px] border border-dq-line bg-dq-surface p-3.5 shadow-2xl"
                  >
                    <div className="flex items-center justify-between gap-2">
                      <div className="min-w-0">
                        <div className="text-[13px] font-semibold text-dq-ink">
                          {activeCompany ? `${activeCompany.name} · CodeTop 筛选` : '引入 CodeTop 算法题单'}
                        </div>
                        <div className="text-[10.5px] text-dq-secondary">
                          共 {activeCompanyCat?.questions.length ?? snapshot.codetopMeta.totalCount} 题 · 更新于{' '}
                          {activeCompanyCat?.updated_at ?? snapshot.codetopMeta.updatedAt}
                        </div>
                      </div>
                      <DQIconButton
                        disabled={refreshing}
                        onClick={async () => {
                          setRefreshing(true)
                          try {
                            if (activeCompany) {
                              const res = await libraryApi.getCodeTopCompany(activeCompany.id, true)
                              useLibraryStore.setState((s) => ({
                                companyCatalogs: { ...s.companyCatalogs, [activeCompany.id]: res.catalog },
                              }))
                            } else {
                              await run(() => libraryApi.refreshCodeTop(), '已更新 CodeTop 排名')
                            }
                          } finally {
                            setRefreshing(false)
                          }
                        }}
                        title="在线更新最新排名"
                      >
                        <RefreshCw className={`h-3 w-3 ${refreshing ? 'animate-spin' : ''}`} />
                      </DQIconButton>
                    </div>

                    <div className="grid grid-cols-3 gap-1.5">
                      {CODETOP_PRESETS.map((n) => (
                        <button
                          key={n}
                          type="button"
                          onClick={async () => {
                            if (activeCompanyId != null) {
                              setCompanyTopN(activeCompanyId, n)
                            } else {
                              await run(() => libraryApi.applyCodeTop(n), `已同步 CodeTop 前 ${n} 名`)
                            }
                            setCtPopoverPos(null)
                          }}
                          className="dq-tabular whitespace-nowrap rounded-[7px] border border-dq-line bg-dq-canvas py-1.5 text-[12px] font-medium text-dq-ink hover:border-dq-accent hover:bg-dq-soft hover:text-dq-accent cursor-pointer"
                        >
                          前 {n} 名
                        </button>
                      ))}
                    </div>

                    <div className="flex items-center gap-2">
                      <DQInput
                        value={customTopN}
                        onChange={(e) => setCustomTopN(e.target.value)}
                        inputMode="numeric"
                        className="dq-tabular !w-[80px] !py-1 text-center text-[12px]"
                      />
                      <DQButton
                        prominent
                        onClick={async () => {
                          const n = parseInt(customTopN, 10)
                          if (Number.isNaN(n) || n < 0) return
                          if (activeCompanyId != null) {
                            setCompanyTopN(activeCompanyId, n)
                          } else {
                            await run(() => libraryApi.applyCodeTop(n), `已应用 CodeTop 前 ${n} 名`)
                          }
                          setCtPopoverPos(null)
                        }}
                      >
                        应用
                      </DQButton>
                      {activeCompanyId != null && (
                        <DQButton
                          onClick={() => {
                            setCompanyTopN(activeCompanyId, 0)
                            setCtPopoverPos(null)
                          }}
                        >
                          不限
                        </DQButton>
                      )}
                    </div>
                  </div>
                </>
              )}
            </div>

            {visibleIds.length > 0 && (
              <DQIconButton
                onClick={() =>
                  void run(
                    () => libraryApi.toggleMemorization(visibleIds, !allBookmarked),
                    allBookmarked ? '已移出背诵' : '已全部加入背诵',
                  )
                }
              >
                <Bookmark className="h-3 w-3" />
                <span>{allBookmarked ? '移出背诵' : '全类背诵'}</span>
              </DQIconButton>
            )}
          </div>
        )}

        {/* Hot 100 Controls */}
        {scope.kind === 'hot100' && (
          <div className="flex flex-wrap items-center gap-1.5">
            {!bank.hot100_enabled ? (
              <DQButton
                prominent
                icon={<Flame className="h-3.5 w-3.5" />}
                onClick={() => void run(() => libraryApi.toggleHot100(true), '已引入 LeetCode Hot 100')}
              >
                引入 Hot 100（{snapshot.hot100Meta.totalCount} 题）
              </DQButton>
            ) : (
              <>
                {visibleIds.length > 0 && (
                  <DQIconButton
                    onClick={() =>
                      void run(
                        () => libraryApi.toggleMemorization(visibleIds, !allBookmarked),
                        allBookmarked ? '已移出背诵' : '已全部加入背诵',
                      )
                    }
                  >
                    <Bookmark className="h-3 w-3" />
                    <span>{allBookmarked ? '移出背诵' : '全类背诵'}</span>
                  </DQIconButton>
                )}
                <DQIconButton
                  disabled={refreshing}
                  onClick={async () => {
                    setRefreshing(true)
                    try {
                      await run(() => libraryApi.refreshHot100(), '已更新 Hot 100 题单')
                    } finally {
                      setRefreshing(false)
                    }
                  }}
                >
                  <RefreshCw className={`h-3 w-3 ${refreshing ? 'animate-spin' : ''}`} />
                  <span>更新</span>
                </DQIconButton>
                <div className="relative" onClick={(e) => e.stopPropagation()}>
                  <DQIconButton onClick={() => setHotMenuOpen((v) => !v)}>
                    <MoreHorizontal className="h-3.5 w-3.5" />
                  </DQIconButton>
                  {hotMenuOpen && (
                    <div className="absolute right-0 top-full z-40 mt-1 w-40 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] shadow-xl">
                      <a
                        href="https://leetcode.cn/studyplan/top-100-liked/"
                        target="_blank"
                        rel="noopener noreferrer"
                        className="flex items-center justify-between rounded-[6px] px-2.5 py-1.5 text-dq-ink hover:bg-dq-hover"
                      >
                        <span>在力扣官网查看</span>
                        <ExternalLink className="h-3 w-3 text-dq-secondary" />
                      </a>
                      <button
                        type="button"
                        onClick={() => {
                          setHotMenuOpen(false)
                          void run(() => libraryApi.toggleHot100(false), '已移除未作答的 Hot 100 题目')
                        }}
                        className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left text-dq-danger hover:bg-dq-hover cursor-pointer"
                      >
                        移除 Hot 100
                      </button>
                    </div>
                  )}
                </div>
              </>
            )}
          </div>
        )}
      </div>

      {/* Scrollable Question List */}
      <div className="min-h-0 flex-1 overflow-y-auto">
        {scope.kind === 'company' && !companyQuery.trim() ? (
          availableCompanies.length === 0 ? (
            <div className="flex flex-col items-center gap-1.5 px-4 py-12 text-center text-[12.5px] text-dq-secondary">
              <span>暂无可按公司汇总的面经来源</span>
              <span className="text-[11px]">导入带公司名称的面经后即可按公司查看专属题单。</span>
            </div>
          ) : (
            <div className="space-y-1.5 p-2.5">
              <div className="px-1 text-[11px] text-dq-secondary">
                点击公司进入专属题单，或在上方输入任意公司名查询（自动汇总关联子公司与事业群）
              </div>
              {availableCompanies.map((item) => (
                <button
                  key={item.name}
                  type="button"
                  onClick={() => setCompanyQuery(item.name)}
                  className="flex w-full items-center justify-between gap-2 rounded-[8px] border border-dq-line bg-dq-surface px-2.5 py-2 text-left transition-colors hover:border-dq-accent/50 hover:bg-dq-hover cursor-pointer"
                >
                  <div className="min-w-0">
                    <div className="truncate text-[13px] font-semibold text-dq-ink">{item.name}</div>
                    {item.relatedSummary && (
                      <div className="truncate text-[10.5px] text-dq-secondary">
                        含 {item.relatedSummary}
                      </div>
                    )}
                  </div>
                  <div className="dq-tabular shrink-0 text-right">
                    <div className="text-[12px] font-semibold text-dq-accent">{item.questionCount} 题</div>
                    <div className="text-[10px] text-dq-secondary">{item.sourceCount} 场面经</div>
                  </div>
                </button>
              ))}
            </div>
          )
        ) : visibleQuestions.length === 0 ? (
          <div className="flex flex-col items-center gap-2 px-4 py-12 text-center text-[12.5px] text-dq-secondary">
            <span>
              {scope.kind === 'company'
                ? search.trim()
                  ? '当前公司题单无匹配搜索结果'
                  : `未找到「${companyQuery.trim()}」的关联题`
                : search.trim()
                  ? '当前分类下无匹配题目'
                  : '暂无题目'}
            </span>
            {scope.kind === 'company' && companyResult?.resolution.parentFamily && parentCompanyCount > 0 && (
              <DQButton
                prominent
                onClick={() => setCompanyQuery(companyResult.resolution.parentFamily!.name)}
              >
                查看所属「{companyResult.resolution.parentFamily.name}」系（{parentCompanyCount} 题）
              </DQButton>
            )}
            {search.trim() && scope.kind !== 'all' && allSearchMatchesCount > 0 && (
              <DQButton onClick={() => setScope({ kind: 'all' })}>
                在全部题库中查看（{allSearchMatchesCount} 题）
              </DQButton>
            )}
            {scope.kind === 'algorithms' && !search.trim() && (
              <DQButton
                prominent
                onClick={() => void run(() => libraryApi.applyCodeTop(100), '已引入 CodeTop 前 100 名')}
              >
                一键引入 CodeTop 前 100 名
              </DQButton>
            )}
          </div>
        ) : groupedQuestions.length > 0 ? (
          <div className="space-y-2">
            {groupedQuestions.map((grp) => {
              const collapsed = !search.trim() && Boolean(collapsedGroups[grp.key])
              const grpIds = grp.items.map((q) => q.id)
              const grpAllMemo = grpIds.every((id) => memoSet.has(id))
              return (
                <div key={grp.key} className="space-y-0.5">
                  <div className="flex items-center justify-between border-b border-dq-line bg-dq-surface/40 px-2 py-1.5 text-[11.5px] font-semibold text-dq-secondary">
                    <button
                      type="button"
                      onClick={() =>
                        setCollapsedGroups((m) => ({ ...m, [grp.key]: !m[grp.key] }))
                      }
                      className="flex flex-1 items-center gap-1 text-left cursor-pointer"
                    >
                      {collapsed ? (
                        <ChevronRight className="h-3 w-3" />
                      ) : (
                        <ChevronDown className="h-3 w-3" />
                      )}
                      <span>{grp.name}</span>
                      <span className="dq-tabular text-[10.5px] opacity-70">{grp.items.length}</span>
                    </button>
                    <button
                      type="button"
                      onClick={() =>
                        void run(() => libraryApi.toggleMemorization(grpIds, !grpAllMemo))
                      }
                      title={grpAllMemo ? '移出本组背诵' : '整组加入背诵'}
                      className="rounded p-0.5 hover:bg-dq-hover cursor-pointer"
                    >
                      <Bookmark
                        className={`h-3 w-3 ${grpAllMemo ? 'fill-dq-accent text-dq-accent' : ''}`}
                      />
                    </button>
                  </div>
                  {!collapsed &&
                    renderQuestionBlock(grp.items, {
                      unpinnedGroupId: scope.kind === 'all' ? grp.key.slice('all:'.length) : undefined,
                      allowUnpinnedReorder: scope.kind === 'all',
                      posFor: (q, i) => (scope.kind === 'hot100' ? q.hot100_rank ?? i + 1 : i + 1),
                    })}
                </div>
              )
            })}
          </div>
        ) : (
          renderQuestionBlock(visibleQuestions, {
            unpinnedGroupId:
              scope.kind === 'group'
                ? scope.id
                : scope.kind === 'algorithms' && activeCompanyId == null
                  ? '算法:算法'
                  : undefined,
            allowUnpinnedReorder:
              scope.kind === 'group' || (scope.kind === 'algorithms' && activeCompanyId == null),
          })
        )}
      </div>

      {ctxMenu && (() => {
        const q = ctxMenu.q
        const catalog = bank.topic_catalog ?? {}
        const currentFamily = q.section === '八股' ? topicFamilyFor(q.topic ?? '', catalog) : ''
        const currentBaseTopic = (q.topic ?? '').split('/')[0].trim()
        const orderRank = new Map((bank.group_order ?? []).map((id, i) => [id, i]))
        const orderedFamilies = Object.entries(catalog)
          .filter(([, topics]) => topics.length > 0)
          .sort(([a], [b]) => {
            const ra = orderRank.get(`八股:${a}`) ?? 99999
            const rb = orderRank.get(`八股:${b}`) ?? 99999
            return ra !== rb ? ra - rb : a.localeCompare(b)
          })
        const activeFamily =
          ctxMoveFamily && catalog[ctxMoveFamily]?.length
            ? ctxMoveFamily
            : currentFamily && catalog[currentFamily]?.length
              ? currentFamily
              : orderedFamilies[0]?.[0] ?? null
        const canMove =
          q.section === '八股' ||
          (q.section === '项目' && (bank.projects ?? []).length > 1) ||
          (q.section === '实习/正职' && (bank.experiences ?? []).length > 1)
        const flipSubmenuLeft = ctxMenu.x > window.innerWidth - 360
        const subPosClass = flipSubmenuLeft ? 'right-full mr-1' : 'left-full ml-1'

        const reorderTarget = (() => {
          if (!editMode || search.trim() || starredOnly) return null
          if (scope.kind === 'company' || scope.kind === 'hot100') return null
          if (scope.kind === 'algorithms' && activeCompanyId != null) return null
          const isPinned = pinnedSet.has(q.id)
          let groupId: string | null = null
          let pool: BankQuestion[] = []
          if (scope.kind === 'group') {
            groupId = scope.id
            pool = visibleQuestions
          } else if (scope.kind === 'algorithms') {
            groupId = '算法:算法'
            pool = visibleQuestions
          } else if (scope.kind === 'all') {
            groupId = groupIDOfQuestion(q, catalog)
            pool = visibleQuestions.filter((item) => groupIDOfQuestion(item, catalog) === groupId)
          } else {
            return null
          }
          const slice = pool.filter((item) => pinnedSet.has(item.id) === isPinned).map((item) => item.id)
          const idx = slice.indexOf(q.id)
          if (slice.length <= 1 || idx < 0) return null
          return {
            ids: slice,
            idx,
            isPinned,
            groupId,
            save: (next: string[]) => {
              if (isPinned) void run(() => libraryApi.reorderPinned(next), '置顶顺序已更新')
              else if (groupId) saveUnpinnedGroupOrder(groupId, next)
            },
          }
        })()

        const retargetTopic = (base: string) => {
          const slash = (q.topic ?? '').indexOf('/')
          const suffix = slash >= 0 ? (q.topic ?? '').slice(slash + 1).trim() : ''
          return suffix && suffix.toLowerCase() !== base.toLowerCase() ? `${base}/${suffix}` : base
        }

        const copyTitle = () => {
          const done = () => useAppStore.getState().showToast('已复制题干')
          if (navigator.clipboard?.writeText) {
            navigator.clipboard.writeText(q.title).then(done).catch(() => {
              const ta = document.createElement('textarea')
              ta.value = q.title
              ta.style.position = 'fixed'
              ta.style.opacity = '0'
              document.body.appendChild(ta)
              ta.select()
              document.execCommand('copy')
              document.body.removeChild(ta)
              done()
            })
          } else {
            const ta = document.createElement('textarea')
            ta.value = q.title
            ta.style.position = 'fixed'
            ta.style.opacity = '0'
            document.body.appendChild(ta)
            ta.select()
            document.execCommand('copy')
            document.body.removeChild(ta)
            done()
          }
        }

        const closeCtx = () => {
          setCtxMenu(null)
          setCtxSubmenu(null)
          setCtxMoveFamily(null)
        }

        return (
          <div
            style={{
              left: Math.max(8, Math.min(ctxMenu.x, window.innerWidth - 184)),
              top: Math.max(8, Math.min(ctxMenu.y, window.innerHeight - (editMode ? 360 : 185))),
            }}
            onClick={(e) => e.stopPropagation()}
            className="fixed z-50 w-44 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] text-dq-ink shadow-xl"
          >
            <button
              type="button"
              onClick={() => {
                openTab({ kind: 'question', id: q.id }, { newTab: true })
                closeCtx()
              }}
              className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
            >
              在新标签页中打开
            </button>
            <button
              type="button"
              onClick={() => {
                void run(
                  () => libraryApi.togglePinned(q.id, !pinnedSet.has(q.id)),
                  pinnedSet.has(q.id) ? '已取消置顶' : '已置顶题目',
                )
                closeCtx()
              }}
              className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
            >
              {pinnedSet.has(q.id) ? '取消置顶' : '置顶此题'}
            </button>
            <button
              type="button"
              onClick={() => {
                void run(
                  () => libraryApi.toggleStarred(q.id, !starredSet.has(q.id)),
                  starredSet.has(q.id) ? '已取消标记' : '已标记题目',
                )
                closeCtx()
              }}
              className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
            >
              {starredSet.has(q.id) ? '取消标记' : '标记此题'}
            </button>
            <button
              type="button"
              onClick={() => {
                void run(
                  () => libraryApi.toggleMemorization([q.id], !memoSet.has(q.id)),
                  memoSet.has(q.id) ? '已移出背诵题库' : '已加入背诵题库',
                )
                closeCtx()
              }}
              className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
            >
              {memoSet.has(q.id) ? '移出背诵题库' : '加入背诵题库'}
            </button>
            {editMode && (
              <>
                <div className="my-1 h-px bg-dq-line" />
                <button
                  type="button"
                  onMouseEnter={() => setCtxSubmenu(null)}
                  onClick={() => {
                    setModal({ kind: 'editQuestion', questionId: q.id })
                    closeCtx()
                  }}
                  className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
                >
                  编辑此题…
                </button>
                {canMove && (
                  <div
                    className="relative"
                    onMouseEnter={() => setCtxSubmenu('move')}
                  >
                    <button
                      type="button"
                      onClick={() => setCtxSubmenu((cur) => (cur === 'move' ? null : 'move'))}
                      className={`flex w-full items-center justify-between rounded-[6px] px-2.5 py-1.5 text-left cursor-pointer ${
                        ctxSubmenu === 'move' ? 'bg-dq-hover' : 'hover:bg-dq-hover'
                      }`}
                    >
                      <span>
                        {q.section === '项目'
                          ? '移动到项目'
                          : q.section === '实习/正职'
                            ? '移动到实习/正职'
                            : '移动分类'}
                      </span>
                      <ChevronRight className="h-3 w-3 text-dq-secondary" />
                    </button>
                    {ctxSubmenu === 'move' && (
                      <div
                        className={`absolute top-0 ${subPosClass} z-50 flex rounded-[10px] border border-dq-line bg-dq-surface shadow-xl`}
                      >
                        {q.section === '八股' ? (
                          <>
                            <div className="max-h-72 w-40 overflow-y-auto p-1">
                              {orderedFamilies.map(([fam]) => {
                                const isCurFam = fam === currentFamily
                                const isSelectedFam = fam === activeFamily
                                return (
                                  <button
                                    key={fam}
                                    type="button"
                                    onMouseEnter={() => setCtxMoveFamily(fam)}
                                    onClick={() => setCtxMoveFamily(fam)}
                                    className={`flex w-full items-center justify-between gap-1 rounded-[6px] px-2 py-1.5 text-left cursor-pointer ${
                                      isSelectedFam ? 'bg-dq-hover font-medium' : 'hover:bg-dq-hover'
                                    }`}
                                  >
                                    <span className="flex min-w-0 items-center gap-1.5">
                                      <Check
                                        className={`h-3 w-3 shrink-0 text-dq-accent ${
                                          isCurFam ? 'opacity-100' : 'opacity-0'
                                        }`}
                                      />
                                      <span className="truncate">{fam}</span>
                                    </span>
                                    <ChevronRight className="h-3 w-3 shrink-0 text-dq-secondary" />
                                  </button>
                                )
                              })}
                              <div className="my-1 h-px bg-dq-line" />
                              <button
                                type="button"
                                onClick={() => {
                                  setModal({ kind: 'topicManager' })
                                  closeCtx()
                                }}
                                className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left text-dq-secondary hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
                              >
                                管理八股分类…
                              </button>
                            </div>
                            {activeFamily && catalog[activeFamily] && (
                              <div className="max-h-72 w-40 overflow-y-auto border-l border-dq-line p-1">
                                {catalog[activeFamily].map((topic) => {
                                  const isCur = topic.toLowerCase() === currentBaseTopic.toLowerCase()
                                  return (
                                    <button
                                      key={topic}
                                      type="button"
                                      disabled={isCur}
                                      onClick={() => {
                                        void run(
                                          () => libraryApi.updateQuestion(q.id, { topic: retargetTopic(topic) }),
                                          `已移至「${activeFamily} / ${topic}」`,
                                        )
                                        closeCtx()
                                      }}
                                      className="flex w-full items-center gap-1.5 rounded-[6px] px-2 py-1.5 text-left hover:bg-dq-hover disabled:opacity-50 cursor-pointer disabled:cursor-default"
                                    >
                                      <Check
                                        className={`h-3 w-3 shrink-0 text-dq-accent ${
                                          isCur ? 'opacity-100' : 'opacity-0'
                                        }`}
                                      />
                                      <span className="truncate">{topic}</span>
                                    </button>
                                  )
                                })}
                              </div>
                            )}
                          </>
                        ) : q.section === '项目' ? (
                          <div className="max-h-64 w-44 overflow-y-auto p-1">
                            {(bank.projects ?? []).map((proj) => {
                              const isCur = proj.id === q.project_id
                              return (
                                <button
                                  key={proj.id}
                                  type="button"
                                  disabled={isCur}
                                  onClick={() => {
                                    void run(
                                      () => libraryApi.updateQuestion(q.id, { project_id: proj.id }),
                                      `已移至「${proj.name}」`,
                                    )
                                    closeCtx()
                                  }}
                                  className="flex w-full items-center gap-1.5 rounded-[6px] px-2 py-1.5 text-left hover:bg-dq-hover disabled:opacity-50 cursor-pointer disabled:cursor-default"
                                >
                                  <Check className={`h-3 w-3 shrink-0 text-dq-accent ${isCur ? 'opacity-100' : 'opacity-0'}`} />
                                  <span className="truncate">{proj.name}</span>
                                </button>
                              )
                            })}
                          </div>
                        ) : (
                          <div className="max-h-64 w-44 overflow-y-auto p-1">
                            {(bank.experiences ?? []).map((exp) => {
                              const isCur = exp.id === q.experience_id
                              return (
                                <button
                                  key={exp.id}
                                  type="button"
                                  disabled={isCur}
                                  onClick={() => {
                                    void run(
                                      () => libraryApi.updateQuestion(q.id, { experience_id: exp.id }),
                                      `已移至「${exp.name}」`,
                                    )
                                    closeCtx()
                                  }}
                                  className="flex w-full items-center gap-1.5 rounded-[6px] px-2 py-1.5 text-left hover:bg-dq-hover disabled:opacity-50 cursor-pointer disabled:cursor-default"
                                >
                                  <Check className={`h-3 w-3 shrink-0 text-dq-accent ${isCur ? 'opacity-100' : 'opacity-0'}`} />
                                  <span className="truncate">{exp.name}</span>
                                </button>
                              )
                            })}
                          </div>
                        )}
                      </div>
                    )}
                  </div>
                )}
                {reorderTarget && (
                  <div
                    className="relative"
                    onMouseEnter={() => setCtxSubmenu('reorder')}
                  >
                    <button
                      type="button"
                      onClick={() => setCtxSubmenu((cur) => (cur === 'reorder' ? null : 'reorder'))}
                      className={`flex w-full items-center justify-between rounded-[6px] px-2.5 py-1.5 text-left cursor-pointer ${
                        ctxSubmenu === 'reorder' ? 'bg-dq-hover' : 'hover:bg-dq-hover'
                      }`}
                    >
                      <span>调整顺序</span>
                      <ChevronRight className="h-3 w-3 text-dq-secondary" />
                    </button>
                    {ctxSubmenu === 'reorder' && (
                      <div
                        className={`absolute top-0 ${subPosClass} z-50 w-36 rounded-[10px] border border-dq-line bg-dq-surface p-1 shadow-xl`}
                      >
                        <button
                          type="button"
                          disabled={reorderTarget.idx === 0}
                          onClick={() => {
                            const next = [...reorderTarget.ids]
                            const [moved] = next.splice(reorderTarget.idx, 1)
                            next.unshift(moved)
                            reorderTarget.save(next)
                            closeCtx()
                          }}
                          className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover disabled:opacity-40 cursor-pointer disabled:cursor-default"
                        >
                          移到顶部
                        </button>
                        <button
                          type="button"
                          disabled={reorderTarget.idx === 0}
                          onClick={() => {
                            swapAndSave(reorderTarget.ids, reorderTarget.idx, -1, reorderTarget.save)
                            closeCtx()
                          }}
                          className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover disabled:opacity-40 cursor-pointer disabled:cursor-default"
                        >
                          上移一位
                        </button>
                        <button
                          type="button"
                          disabled={reorderTarget.idx >= reorderTarget.ids.length - 1}
                          onClick={() => {
                            swapAndSave(reorderTarget.ids, reorderTarget.idx, 1, reorderTarget.save)
                            closeCtx()
                          }}
                          className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover disabled:opacity-40 cursor-pointer disabled:cursor-default"
                        >
                          下移一位
                        </button>
                        <button
                          type="button"
                          disabled={reorderTarget.idx >= reorderTarget.ids.length - 1}
                          onClick={() => {
                            const next = [...reorderTarget.ids]
                            const [moved] = next.splice(reorderTarget.idx, 1)
                            next.push(moved)
                            reorderTarget.save(next)
                            closeCtx()
                          }}
                          className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover disabled:opacity-40 cursor-pointer disabled:cursor-default"
                        >
                          移到底部
                        </button>
                        {!reorderTarget.isPinned &&
                          reorderTarget.groupId &&
                          bank.question_order?.[reorderTarget.groupId] && (
                            <>
                              <div className="my-1 h-px bg-dq-line" />
                              <button
                                type="button"
                                onClick={() => {
                                  void run(
                                    () => libraryApi.updateOrder({ resetGroup: reorderTarget.groupId! }),
                                    '已恢复本组默认顺序',
                                  )
                                  closeCtx()
                                }}
                                className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left text-dq-secondary hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
                              >
                                恢复本组默认顺序
                              </button>
                            </>
                          )}
                      </div>
                    )}
                  </div>
                )}
                <button
                  type="button"
                  onMouseEnter={() => setCtxSubmenu(null)}
                  onClick={() => {
                    setModal({
                      kind: 'newQuestion',
                      defaultSection: q.section,
                      defaultEntityId:
                        q.section === '项目'
                          ? q.project_id ?? undefined
                          : q.section === '实习/正职'
                            ? q.experience_id ?? undefined
                            : undefined,
                      defaultTopic: q.section === '八股' ? currentBaseTopic : q.topic ?? undefined,
                    })
                    closeCtx()
                  }}
                  className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
                >
                  在此分类新建题目…
                </button>
                <button
                  type="button"
                  onMouseEnter={() => setCtxSubmenu(null)}
                  onClick={() => {
                    copyTitle()
                    closeCtx()
                  }}
                  className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
                >
                  复制题干
                </button>
                <div className="my-1 h-px bg-dq-line" />
                <button
                  type="button"
                  onMouseEnter={() => setCtxSubmenu(null)}
                  onClick={() => {
                    closeCtx()
                    if (window.confirm(`确定删除题目「${q.title}」？此操作无法撤销。`)) {
                      void run(() => libraryApi.deleteQuestion(q.id), '已删除题目')
                    }
                  }}
                  className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left text-dq-danger hover:bg-dq-hover cursor-pointer"
                >
                  删除题目
                </button>
              </>
            )}
          </div>
        )
      })()}
    </div>
  )
}

export function computeScopedQuestions(
  snapshot: NonNullable<ReturnType<typeof useLibraryStore.getState>['snapshot']>,
  scope: ReturnType<typeof useLibraryStore.getState>['scope'],
  memorizationOnly: boolean,
  memoSectionFilter: string,
  search: string,
  activeCompanyId: number | null,
  companyCatalogs: ReturnType<typeof useLibraryStore.getState>['companyCatalogs'],
  companyTopN: Record<number, number>,
  companyQuery = '',
  companyGroupFilter: string | null = null,
  starredOnly = false,
  algoSolvedFilter: 'all' | 'solved' | 'unsolved' = 'all',
  selectedSubtopic: string | null = null,
): { questions: BankQuestion[]; title: string; companyResult: CompanyQueryResult | null } {
  const { bank, groups, codetopCompanies } = snapshot
  const memoSet = new Set(bank.memorization_bank_ids ?? [])
  const starredSet = new Set(bank.starred_question_ids ?? [])
  const pinnedIDs = bank.pinned_question_ids ?? []
  const catalog = bank.topic_catalog ?? {}
  const base = memorizationOnly ? bank.questions.filter((q) => memoSet.has(q.id)) : bank.questions

  let scoped: BankQuestion[] = []
  let title = '全部题目'
  let customOrder: string[] = []
  let companyResult: CompanyQueryResult | null = null

  if (scope.kind === 'all') {
    const buckets = new Map(groups.map((group) => [group.id, [] as BankQuestion[]]))
    for (const q of base) {
      const id = groupIDOfQuestion(q, catalog)
      const items = buckets.get(id) ?? []
      items.push(q)
      buckets.set(id, items)
    }
    scoped = Array.from(buckets, ([id, items]) =>
      rankQuestions(items, bank.question_order?.[id] ?? [], pinnedIDs)
    ).flat()
    title = '全部题目'
  } else if (scope.kind === 'memorization') {
    scoped = bank.questions.filter(
      (q) => memoSet.has(q.id) && (memoSectionFilter === '全部' || q.section === memoSectionFilter),
    )
    title = '背诵题库'
  } else if (scope.kind === 'company') {
    companyResult = queryCompanyQuestions(companyQuery, bank.questions, bank.personal_interviews ?? [])
    if (companyResult) {
      const buckets = new Map(groups.map((g) => [g.id, [] as BankQuestion[]]))
      for (const m of companyResult.matches) {
        const gid = groupIDOfQuestion(m.question, catalog)
        if (companyGroupFilter && gid !== companyGroupFilter) continue
        const items = buckets.get(gid) ?? []
        items.push(m.question)
        buckets.set(gid, items)
      }
      scoped = Array.from(buckets.values(), (items) => applyPinnedOrder(items, pinnedIDs)).flat()
    }
    title = companyResult ? `${companyResult.resolution.displayName} · 公司题单` : '公司题单'
  } else if (scope.kind === 'algorithms') {
    const algos = bank.questions.filter((q) => q.section === '算法')
    if (activeCompanyId != null) {
      const compName = codetopCompanies.find((c) => c.id === activeCompanyId)?.name ?? '企业'
      title = `CodeTop · ${compName}`
      const cat = companyCatalogs[activeCompanyId]
      if (cat) {
        const limit = companyTopN[activeCompanyId] ?? 0
        const entries = limit > 0 ? cat.questions.slice(0, limit) : cat.questions
        const rankByKey = new Map<string, number>()
        entries.forEach((e) => {
          if (e.leetcode_id) rankByKey.set(`lc:${e.leetcode_id}`, e.codetop_rank)
          if (e.slug) rankByKey.set(`slug:${e.slug}`, e.codetop_rank)
        })
        scoped = applyPinnedOrder(
          algos
            .filter(
              (q) =>
                (q.leetcode_id && rankByKey.has(`lc:${q.leetcode_id}`)) ||
                (q.slug && rankByKey.has(`slug:${q.slug}`)),
            )
            .sort((a, b) => {
              const ra =
                (a.leetcode_id ? rankByKey.get(`lc:${a.leetcode_id}`) : undefined) ??
                (a.slug ? rankByKey.get(`slug:${a.slug}`) : undefined) ??
                99999
              const rb =
                (b.leetcode_id ? rankByKey.get(`lc:${b.leetcode_id}`) : undefined) ??
                (b.slug ? rankByKey.get(`slug:${b.slug}`) : undefined) ??
                99999
              return ra - rb
            }),
          pinnedIDs,
        )
      } else {
        scoped = applyPinnedOrder(algos, pinnedIDs)
      }
    } else {
      title = bank.codetop_top_n ? `CodeTop 前 ${bank.codetop_top_n} 名` : 'CodeTop 算法'
      scoped = algos.filter((q) => q.codetop_rank != null || q.hot100_rank == null)
      customOrder = bank.question_order?.['算法:算法'] ?? []
    }
  } else if (scope.kind === 'hot100') {
    title = 'LeetCode Hot 100'
    scoped = bank.questions.filter((q) => q.section === '算法' && q.hot100_rank != null)
  } else if (scope.kind === 'group') {
    const grp = groups.find((g) => g.id === scope.id)
    const baseTitle = grp?.title ?? scope.id
    title = selectedSubtopic && scope.id.startsWith('八股:') ? `${baseTitle} · ${selectedSubtopic}` : baseTitle
    scoped = base.filter((q) => {
      if (groupIDOfQuestion(q, catalog) !== scope.id) return false
      if (selectedSubtopic && scope.id.startsWith('八股:')) {
        return (
          topicSubcategoryFor(q.topic ?? '', catalog).trim().toLowerCase() ===
          selectedSubtopic.trim().toLowerCase()
        )
      }
      return true
    })
    customOrder = bank.question_order?.[scope.id] ?? []
  }

  const ranked =
    scope.kind === 'all' ||
    scope.kind === 'company' ||
    (scope.kind === 'algorithms' && activeCompanyId != null)
      ? scoped
      : rankQuestions(scoped, customOrder, pinnedIDs)
  const starFiltered = starredOnly ? ranked.filter((q) => starredSet.has(q.id)) : ranked
  const algoFiltered =
    (scope.kind === 'algorithms' || scope.kind === 'hot100') && algoSolvedFilter !== 'all'
      ? starFiltered.filter((q) =>
          algoSolvedFilter === 'solved' ? (q.solutions?.length ?? 0) > 0 : (q.solutions?.length ?? 0) === 0,
        )
      : starFiltered
  const searched = search.trim() ? algoFiltered.filter((q) => matchesQuestionSearch(q, search)) : algoFiltered
  return { questions: searched, title, companyResult }
}

function QuestionMarkBadge({
  isBookmarked,
  isStarred,
  isSelected,
}: {
  isBookmarked: boolean
  isStarred: boolean
  isSelected: boolean
}) {
  const starColor = isSelected ? '#FDE047' : '#F5A81F'
  if (isStarred && isBookmarked) {
    return (
      <svg
        viewBox="0 0 16 16"
        className="mt-0.5 h-4 w-4 shrink-0"
        aria-label="已标记 · 已加入背诵题库"
      >
        <title>已标记 · 已加入背诵题库</title>
        <polygon
          points="8,0.7 10.44,4.94 15.32,5.92 11.95,9.58 12.53,14.53 8,12.45 3.47,14.53 4.05,9.58 0.68,5.92 5.56,4.94"
          fill={starColor}
          stroke={starColor}
          strokeWidth="0.9"
          strokeLinejoin="round"
        />
        <path d="M6.1 5.55 H9.9 V11.15 L8 9.75 L6.1 11.15 Z" fill="#1D4ED8" />
      </svg>
    )
  }
  if (isStarred) {
    return (
      <span title="已标记题目" className="mt-0.5 inline-flex h-4 w-4 shrink-0 items-center justify-center">
        <Star
          className="h-3.5 w-3.5"
          style={{ color: starColor, fill: starColor }}
        />
      </span>
    )
  }
  if (isBookmarked) {
    return (
      <Bookmark
        aria-label="已加入背诵题库"
        className={`mt-1 h-3 w-3 shrink-0 ${
          isSelected ? 'fill-white text-white' : 'fill-dq-accent text-dq-accent'
        }`}
      />
    )
  }
  return null
}
