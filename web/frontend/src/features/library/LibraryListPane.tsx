import { CollapseIcon } from '@/components/dq/NavigationIcons'
import { useEffect, useMemo, useState } from 'react'
import {
  Bookmark,
  Building2,
  ChevronDown,
  ChevronRight,
  ChevronUp,
  ExternalLink,
  FileText,
  Flame,
  MoreHorizontal,
  RefreshCw,
  SlidersHorizontal,
} from 'lucide-react'
import { DQButton, DQIconButton, DQInput } from '@/components/dq'
import { libraryApi } from '@/lib/libraryApi'
import {
  groupIDOfQuestion,
  matchesQuestionSearch,
  questionDisplayID,
  questionFrequencyLabel,
  rankQuestions,
  type BankQuestion,
} from '@/lib/libraryTypes'
import { detailTabKey, useLibraryStore } from '@/stores/useLibraryStore'

interface LibraryListPaneProps {
  visibleQuestions: BankQuestion[]
  scopeTitle: string
  onCollapse: () => void
}

const MEMO_SECTIONS = ['全部', '实习/正职', '项目', '八股', '算法']
const CODETOP_PRESETS = [50, 100, 150, 200, 300, 500]

export function LibraryListPane({ visibleQuestions, scopeTitle, onCollapse }: LibraryListPaneProps) {
  const snapshot = useLibraryStore((s) => s.snapshot)
  const scope = useLibraryStore((s) => s.scope)
  const memoSectionFilter = useLibraryStore((s) => s.memoSectionFilter)
  const setMemoSectionFilter = useLibraryStore((s) => s.setMemoSectionFilter)
  const search = useLibraryStore((s) => s.search)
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
  const [hotMenuOpen, setHotMenuOpen] = useState(false)
  const [customTopN, setCustomTopN] = useState('100')
  const [refreshing, setRefreshing] = useState(false)
  const [collapsedGroups, setCollapsedGroups] = useState<Record<string, boolean>>({})
  const [ctxMenu, setCtxMenu] = useState<{ x: number; y: number; q: BankQuestion } | null>(null)

  useEffect(() => {
    if (!ctxMenu && !companyMenuOpen && !hotMenuOpen) return
    const close = () => {
      setCtxMenu(null)
      setCompanyMenuOpen(false)
      setHotMenuOpen(false)
    }
    window.addEventListener('click', close)
    return () => window.removeEventListener('click', close)
  }, [ctxMenu, companyMenuOpen, hotMenuOpen])

  const bank = snapshot?.bank
  const memoSet = useMemo(() => new Set(bank?.memorization_bank_ids ?? []), [bank?.memorization_bank_ids])

  const allSearchMatchesCount = useMemo(() => {
    if (!search.trim() || !bank) return 0
    return bank.questions.filter((q) => matchesQuestionSearch(q, search)).length
  }, [search, bank])

  const groupedQuestions = useMemo(() => {
    if (!snapshot || (scope.kind !== 'hot100' && scope.kind !== 'all')) return []
    const labels = new Map(snapshot.groups.map((group) => [group.id, group.title]))
    const groups = new Map<string, BankQuestion[]>()
    for (const q of visibleQuestions) {
      const id = scope.kind === 'hot100'
        ? q.hot100_group?.trim() || q.topic?.trim() || '其他'
        : groupIDOfQuestion(q, snapshot.bank.topic_catalog ?? {})
      const items = groups.get(id) ?? []
      items.push(q)
      groups.set(id, items)
    }
    return Array.from(groups, ([id, items]) => {
      if (scope.kind === 'hot100') items.sort((a, b) => (a.hot100_rank ?? 9999) - (b.hot100_rank ?? 9999))
      const name = scope.kind === 'hot100' ? id : labels.get(id) || items[0].section
      return { key: scope.kind + ':' + id, name, items }
    })
  }, [scope.kind, snapshot, visibleQuestions])

  if (!snapshot || !bank) return null

  const visibleIds = visibleQuestions.map((q) => q.id)
  const allBookmarked = visibleIds.length > 0 && visibleIds.every((id) => memoSet.has(id))

  const activeGroup = scope.kind === 'group' ? snapshot.groups.find((g) => g.id === scope.id) : null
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

  const moveQuestionInGroup = (idx: number, delta: number) => {
    if (scope.kind !== 'group') return
    const target = idx + delta
    if (target < 0 || target >= visibleIds.length) return
    const next = [...visibleIds]
    ;[next[idx], next[target]] = [next[target], next[idx]]
    void run(() => libraryApi.updateOrder({ questionOrder: { [scope.id]: next } }))
  }

  // Hot 100 grouped list
  const renderRow = (q: BankQuestion, idx: number, showPos: number) => {
    const isSelected = activeTabKey === detailTabKey({ kind: 'question', id: q.id })
    const isAlgo = q.section === '算法'
    const isBookmarked = memoSet.has(q.id)

    let subtitle = ''
    if (!isAlgo) {
      subtitle = `${questionDisplayID(q)} · ${questionFrequencyLabel(q)}`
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
          setCtxMenu({ x: e.clientX, y: e.clientY, q })
        }}
        className={[
          'group flex items-start gap-2 border-b border-dq-line px-2.5 py-[10px] transition-colors cursor-pointer select-none',
          isSelected
            ? 'bg-dq-accent-fill text-white'
            : 'text-dq-ink hover:bg-dq-hover',
        ].join(' ')}
      >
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
        {editMode && scope.kind === 'group' ? (
          <div className="flex shrink-0 flex-col gap-0.5" onClick={(e) => e.stopPropagation()}>
            <button
              type="button"
              disabled={idx === 0}
              onClick={() => moveQuestionInGroup(idx, -1)}
              className={`flex h-4 w-4 items-center justify-center rounded disabled:opacity-30 cursor-pointer ${
                isSelected ? 'hover:bg-white/20 text-white' : 'hover:bg-dq-surface text-dq-secondary'
              }`}
            >
              <ChevronUp className="h-3 w-3" />
            </button>
            <button
              type="button"
              disabled={idx === visibleQuestions.length - 1}
              onClick={() => moveQuestionInGroup(idx, 1)}
              className={`flex h-4 w-4 items-center justify-center rounded disabled:opacity-30 cursor-pointer ${
                isSelected ? 'hover:bg-white/20 text-white' : 'hover:bg-dq-surface text-dq-secondary'
              }`}
            >
              <ChevronDown className="h-3 w-3" />
            </button>
          </div>
        ) : isBookmarked ? (
          <Bookmark
            className={`mt-1 h-3 w-3 shrink-0 ${
              isSelected ? 'fill-white text-white' : 'fill-dq-accent text-dq-accent'
            }`}
          />
        ) : null}
      </div>
    )
  }

  return (
    <div className="flex h-full flex-col bg-dq-canvas/60">
      {/* Middle List Header */}
      <div className="space-y-2 border-b border-dq-line bg-dq-canvas px-3 py-2">
        <div className="flex items-center justify-between gap-2">
          <div className="flex min-w-0 items-baseline gap-1.5">
            <h2 className="truncate text-[13px] font-semibold text-dq-ink">{scopeTitle}</h2>
            <span className="dq-tabular shrink-0 text-[11px] text-dq-secondary">
              {visibleQuestions.length} 题
            </span>
          </div>
          <DQIconButton onClick={onCollapse} title="折叠题目列表">
            <CollapseIcon className="size-3" />
          </DQIconButton>
        </div>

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
        {visibleQuestions.length === 0 ? (
          <div className="flex flex-col items-center gap-2 py-12 text-center text-[12.5px] text-dq-secondary">
            <span>{search.trim() ? '当前分类下无匹配题目' : '暂无题目'}</span>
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
              const collapsed = Boolean(collapsedGroups[grp.key])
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
                    grp.items.map((q, i) => renderRow(q, i, scope.kind === 'hot100' ? q.hot100_rank ?? i + 1 : i + 1))}
                </div>
              )
            })}
          </div>
        ) : (
          visibleQuestions.map((q, idx) => renderRow(q, idx, idx + 1))
        )}
      </div>

      {ctxMenu && (
        <div
          style={{ left: ctxMenu.x, top: ctxMenu.y }}
          className="fixed z-50 w-40 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] text-dq-ink shadow-xl"
        >
          <button
            type="button"
            onClick={() => openTab({ kind: 'question', id: ctxMenu.q.id }, { newTab: true })}
            className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
          >
            在新标签页中打开
          </button>
          <button
            type="button"
            onClick={() =>
              void run(
                () =>
                  libraryApi.toggleMemorization([ctxMenu.q.id], !memoSet.has(ctxMenu.q.id)),
                memoSet.has(ctxMenu.q.id) ? '已移出背诵题库' : '已加入背诵题库',
              )
            }
            className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
          >
            {memoSet.has(ctxMenu.q.id) ? '移出背诵题库' : '加入背诵题库'}
          </button>
          {editMode && (
            <>
              <div className="my-1 h-px bg-dq-line" />
              <button
                type="button"
                onClick={() => setModal({ kind: 'editQuestion', questionId: ctxMenu.q.id })}
                className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
              >
                编辑此题…
              </button>
              <button
                type="button"
                onClick={() => void run(() => libraryApi.deleteQuestion(ctxMenu.q.id), '已删除题目')}
                className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left text-dq-danger hover:bg-dq-hover cursor-pointer"
              >
                删除题目
              </button>
            </>
          )}
        </div>
      )}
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
): { questions: BankQuestion[]; title: string } {
  const { bank, groups, codetopCompanies } = snapshot
  const memoSet = new Set(bank.memorization_bank_ids ?? [])
  const catalog = bank.topic_catalog ?? {}
  const base = memorizationOnly ? bank.questions.filter((q) => memoSet.has(q.id)) : bank.questions

  let scoped: BankQuestion[] = []
  let title = '全部题目'
  let customOrder: string[] = []

  if (scope.kind === 'all') {
    const buckets = new Map(groups.map((group) => [group.id, [] as BankQuestion[]]))
    for (const q of base) {
      const id = groupIDOfQuestion(q, catalog)
      const items = buckets.get(id) ?? []
      items.push(q)
      buckets.set(id, items)
    }
    scoped = Array.from(buckets, ([id, items]) =>
      rankQuestions(items, bank.question_order?.[id] ?? [])
    ).flat()
    title = '全部题目'
  } else if (scope.kind === 'memorization') {
    scoped = bank.questions.filter(
      (q) => memoSet.has(q.id) && (memoSectionFilter === '全部' || q.section === memoSectionFilter),
    )
    title = '背诵题库'
  } else if (scope.kind === 'algorithms') {
    const algos = base.filter((q) => q.section === '算法')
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
        scoped = algos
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
          })
      } else {
        scoped = algos
      }
    } else {
      title = bank.codetop_top_n ? `CodeTop 前 ${bank.codetop_top_n} 名` : 'CodeTop 算法'
      scoped = algos.filter((q) => q.codetop_rank != null || q.hot100_rank == null)
    }
  } else if (scope.kind === 'hot100') {
    title = 'LeetCode Hot 100'
    scoped = base.filter((q) => q.section === '算法' && q.hot100_rank != null)
  } else if (scope.kind === 'group') {
    const grp = groups.find((g) => g.id === scope.id)
    title = grp?.title ?? scope.id
    scoped = base.filter((q) => groupIDOfQuestion(q, catalog) === scope.id)
    customOrder = bank.question_order?.[scope.id] ?? []
  }

  const ranked =
    scope.kind === 'all' || (scope.kind === 'algorithms' && activeCompanyId != null)
      ? scoped
      : rankQuestions(scoped, customOrder)
  const searched = search.trim() ? ranked.filter((q) => matchesQuestionSearch(q, search)) : ranked
  return { questions: searched, title }
}
