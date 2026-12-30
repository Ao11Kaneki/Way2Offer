import { CollapseIcon } from '@/components/dq/NavigationIcons'
import { BooksIcon, PersonalInterviewIcon } from '@/components/dq/NavigationIcons'
import { useEffect, useMemo, useState } from 'react'
import {
  Bookmark,
  Briefcase,
  Building2,
  ChevronDown,
  ChevronRight,
  ChevronUp,
  Box,
  FileSearch,
  FileText,
  Flame,
  Folder,
  GripVertical,
  ListOrdered,
  Plus,
  Settings2,
  Sparkles,
} from 'lucide-react'
import { DQIconButton } from '@/components/dq'
import { SortableItem, SortableList } from '@/components/dq/SortableList'
import { discoverAvailableCompanies, queryCompanyQuestions } from '@/lib/companyCatalog'
import { libraryApi } from '@/lib/libraryApi'
import { groupIDOfQuestion, topicSubcategoryFor, type BankGroup } from '@/lib/libraryTypes'
import { detailTabKey, useLibraryStore, type LibraryScope } from '@/stores/useLibraryStore'

interface LibrarySidebarPaneProps {
  onCollapse: () => void
  availableCompanies?: ReturnType<typeof discoverAvailableCompanies>
}

export function LibrarySidebarPane({ onCollapse, availableCompanies: sharedCompanies }: LibrarySidebarPaneProps) {
  const snapshot = useLibraryStore((s) => s.snapshot)
  const externalInterviews = useLibraryStore((s) => s.externalInterviews)
  const scope = useLibraryStore((s) => s.scope)
  const selectedSubtopic = useLibraryStore((s) => s.selectedSubtopic)
  const expandedKnowledgeFamilies = useLibraryStore((s) => s.expandedKnowledgeFamilies)
  const memorizationOnly = useLibraryStore((s) => s.memorizationOnly)
  const editMode = useLibraryStore((s) => s.editMode)
  const activeTabKey = useLibraryStore((s) => s.activeTabKey)
  const activeCompanyId = useLibraryStore((s) => s.activeCodeTopCompanyId)
  const companyQuery = useLibraryStore((s) => s.companyQuery)
  const setScope = useLibraryStore((s) => s.setScope)
  const selectSubtopic = useLibraryStore((s) => s.selectSubtopic)
  const toggleKnowledgeFamily = useLibraryStore((s) => s.toggleKnowledgeFamily)
  const openTab = useLibraryStore((s) => s.openTab)
  const setModal = useLibraryStore((s) => s.setModal)
  const run = useLibraryStore((s) => s.run)

  const [ctxMenu, setCtxMenu] = useState<{ x: number; y: number; qIds: string[]; label?: string } | null>(null)

  useEffect(() => {
    if (!ctxMenu) return
    const close = () => setCtxMenu(null)
    window.addEventListener('click', close)
    return () => window.removeEventListener('click', close)
  }, [ctxMenu])

  const computedCompanies = useMemo(
    () =>
      sharedCompanies ??
      (snapshot
        ? discoverAvailableCompanies(snapshot.bank.questions ?? [], snapshot.bank.personal_interviews ?? [])
        : []),
    [sharedCompanies, snapshot],
  )
  const availableCompanies = computedCompanies
  const activeCompanyQueryResult = useMemo(
    () =>
      snapshot && companyQuery.trim()
        ? queryCompanyQuestions(companyQuery, snapshot.bank.questions ?? [], snapshot.bank.personal_interviews ?? [])
        : null,
    [snapshot, companyQuery],
  )

  if (!snapshot) return null
  const { bank, groups, projectDocs, experienceDocs, resumes, codetopCompanies } = snapshot
  const memoSet = new Set(bank.memorization_bank_ids ?? [])
  const catalog = bank.topic_catalog ?? {}
  const questions = bank.questions ?? []

  const activeMemoCount = questions.reduce((acc, q) => (memoSet.has(q.id) ? acc + 1 : acc), 0)
  const filteredQuestions = memorizationOnly ? questions.filter((q) => memoSet.has(q.id)) : questions
  const countByGroup = new Map<string, number>()
  const idsByGroup = new Map<string, string[]>()
  const subCountsByGroup = new Map<string, Map<string, { name: string; count: number }>>()
  const allSubIdsByGroup = new Map<string, Map<string, string[]>>()
  for (const q of questions) {
    if (q.section !== '八股') continue
    const gid = groupIDOfQuestion(q, catalog)
    const sub = topicSubcategoryFor(q.topic ?? '', catalog)
    const key = sub.trim().toLowerCase()
    const subMap = allSubIdsByGroup.get(gid) ?? new Map<string, string[]>()
    const arr = subMap.get(key) ?? []
    arr.push(q.id)
    subMap.set(key, arr)
    allSubIdsByGroup.set(gid, subMap)
  }
  for (const q of filteredQuestions) {
    const gid = groupIDOfQuestion(q, catalog)
    countByGroup.set(gid, (countByGroup.get(gid) ?? 0) + 1)
    const list = idsByGroup.get(gid) ?? []
    list.push(q.id)
    idsByGroup.set(gid, list)
    if (q.section === '八股') {
      const sub = topicSubcategoryFor(q.topic ?? '', catalog)
      const key = sub.trim().toLowerCase()
      const subMap = subCountsByGroup.get(gid) ?? new Map<string, { name: string; count: number }>()
      const prev = subMap.get(key)
      subMap.set(key, { name: prev?.name ?? sub, count: (prev?.count ?? 0) + 1 })
      subCountsByGroup.set(gid, subMap)
    }
  }

  const subcategoriesForGroup = (g: BankGroup): Array<{ name: string; count: number; allIds: string[] }> => {
    const counts = subCountsByGroup.get(g.id) ?? new Map<string, { name: string; count: number }>()
    const allIdsMap = allSubIdsByGroup.get(g.id) ?? new Map<string, string[]>()
    const out: Array<{ name: string; count: number; allIds: string[] }> = []
    const seen = new Set<string>()
    for (const configured of catalog[g.title] ?? []) {
      const key = configured.trim().toLowerCase()
      if (seen.has(key)) continue
      seen.add(key)
      const count = counts.get(key)?.count ?? 0
      if (count > 0 || (!memorizationOnly && editMode)) {
        out.push({ name: configured, count, allIds: allIdsMap.get(key) ?? [] })
      }
    }
    for (const [key, entry] of counts) {
      if (!seen.has(key)) {
        out.push({ name: entry.name, count: entry.count, allIds: allIdsMap.get(key) ?? [] })
      }
    }
    return out
  }

  const expGroups = groups.filter((g) => g.section === '实习/正职')
  const projGroups = groups.filter((g) => g.section === '项目')
  const bgGroups = groups.filter((g) => g.section === '八股')

  const codetopQs = questions.filter(
    (q) => q.section === '算法' && (q.codetop_rank != null || q.hot100_rank == null),
  )
  const hot100Qs = questions.filter((q) => q.section === '算法' && q.hot100_rank != null)

  const activeCompanyName =
    activeCompanyId != null ? codetopCompanies.find((c) => c.id === activeCompanyId)?.name : null
  const codetopLabel = activeCompanyName
    ? `CodeTop · ${activeCompanyName}`
    : bank.codetop_top_n && bank.codetop_top_n > 0
      ? `CodeTop 前 ${bank.codetop_top_n} 名`
      : 'CodeTop 算法'

  const scopeMatches = (target: LibraryScope): boolean => {
    if (scope.kind !== target.kind) return false
    if (scope.kind === 'group' && target.kind === 'group') return scope.id === target.id
    return true
  }

  const moveGroup = (list: BankGroup[], idx: number, delta: number) => {
    const targetIdx = idx + delta
    if (targetIdx < 0 || targetIdx >= list.length) return
    const nextOrder = groups.map((g) => g.id)
    const idA = list[idx].id
    const idB = list[targetIdx].id
    const posA = nextOrder.indexOf(idA)
    const posB = nextOrder.indexOf(idB)
    if (posA < 0 || posB < 0) return
    nextOrder[posA] = idB
    nextOrder[posB] = idA
    void run(() => libraryApi.updateOrder({ groupOrder: nextOrder }))
  }

  const reorderSectionGroups = (list: BankGroup[], nextSectionIDs: string[]) => {
    const sectionSet = new Set(list.map((g) => g.id))
    const others = groups.map((g) => g.id).filter((id) => !sectionSet.has(id))
    void run(() => libraryApi.updateOrder({ groupOrder: [...others, ...nextSectionIDs] }))
  }

  const navBtnClass = (selected: boolean) =>
    [
      'group flex w-full items-center gap-2 rounded-[7px] px-2 py-[6px] text-left text-[12.5px] leading-[17px] transition-colors cursor-pointer',
      selected
        ? 'bg-dq-soft text-dq-accent font-semibold [&>svg]:text-dq-accent'
        : 'text-dq-ink hover:bg-dq-hover',
    ].join(' ')

  return (
    <div className="flex h-full flex-col bg-dq-canvas">
      <div className="flex items-center justify-between border-b border-dq-line px-3 py-2">
        <span className="text-[11.5px] font-semibold text-dq-secondary">分类</span>
        <DQIconButton onClick={onCollapse} title="折叠分类栏">
          <CollapseIcon className="size-3" />
        </DQIconButton>
      </div>

      <div className="min-h-0 flex-1 overflow-y-auto px-2 py-1 space-y-0.5">
        {/* 4 Pinned Top Items matching macOS InterviewLibraryViews.swift */}
        <button type="button" onClick={() => setScope({ kind: 'all' })} className={navBtnClass(scopeMatches({ kind: 'all' }))}>
          <BooksIcon className="h-[15px] w-[15px] shrink-0 text-dq-secondary" />
          <span className="flex-1 truncate">全部题目</span>
          <span className="dq-tabular text-[11px] text-dq-secondary">{questions.length}</span>
        </button>

        <button
          type="button"
          onClick={() => setScope({ kind: 'memorization' })}
          className={navBtnClass(scopeMatches({ kind: 'memorization' }))}
        >
          <Bookmark
            className={`h-[15px] w-[15px] shrink-0 ${
              memorizationOnly ? 'fill-dq-accent text-dq-accent' : 'text-dq-secondary'
            }`}
          />
          <span className="flex-1 truncate">背诵题库</span>
          <span className="dq-tabular text-[11px] text-dq-secondary">{activeMemoCount}</span>
        </button>

        <button
          type="button"
          onClick={() => setScope({ kind: 'company' })}
          onContextMenu={(e) => {
            if (!activeCompanyQueryResult || activeCompanyQueryResult.matches.length === 0) return
            e.preventDefault()
            setCtxMenu({
              x: e.clientX,
              y: e.clientY,
              qIds: activeCompanyQueryResult.matches.map((m) => m.question.id),
            })
          }}
          className={navBtnClass(scopeMatches({ kind: 'company' }))}
        >
          <Building2 className="h-[15px] w-[15px] shrink-0 text-dq-secondary" />
          <span className="flex-1 truncate">
            {activeCompanyQueryResult ? `公司题单 · ${activeCompanyQueryResult.resolution.displayName}` : '公司题单'}
          </span>
          <span className="dq-tabular text-[11px] text-dq-secondary">
            {activeCompanyQueryResult ? activeCompanyQueryResult.matches.length : availableCompanies.length}
          </span>
        </button>

        <button
          type="button"
          onClick={() => setScope({ kind: 'personalInterviews' })}
          className={navBtnClass(scopeMatches({ kind: 'personalInterviews' }))}
        >
          <PersonalInterviewIcon className="h-[15px] w-[15px] shrink-0 text-dq-secondary" />
          <span className="flex-1 truncate">个人面经</span>
          <span className="dq-tabular text-[11px] text-dq-secondary">
            {(bank.personal_interviews ?? []).length}
          </span>
        </button>

        <button
          type="button"
          onClick={() => setScope({ kind: 'externalInterviews' })}
          className={navBtnClass(scopeMatches({ kind: 'externalInterviews' }))}
        >
          <FileSearch className="h-[15px] w-[15px] shrink-0 text-dq-secondary" />
          <span className="flex-1 truncate">外部面经</span>
          <span className="dq-tabular text-[11px] text-dq-secondary">{externalInterviews.length}</span>
        </button>

        <button
          type="button"
          onClick={() => setScope({ kind: 'resumes' })}
          className={navBtnClass(scopeMatches({ kind: 'resumes' }))}
        >
          <FileText className="h-[15px] w-[15px] shrink-0 text-dq-secondary" />
          <span className="flex-1 truncate">个人简历</span>
          <span className="dq-tabular text-[11px] text-dq-secondary">{resumes.length}</span>
        </button>


        <SectionHeader
          title={memorizationOnly ? '背诵 · 实习/正职' : '实习/正职'}
          count={expGroups.length}
          action={
            <div className="flex items-center gap-0.5">
              <button
                type="button"
                onClick={() => setModal({ kind: 'newExperience' })}
                title="登记实习/正职并初始化素材目录"
                className="rounded p-0.5 text-dq-secondary hover:bg-dq-hover hover:text-dq-accent cursor-pointer"
              >
                <Plus className="h-3 w-3" />
              </button>
              <button
                type="button"
                onClick={() => setModal({ kind: 'importWorkbench', scenario: 'experience' })}
                title="打开实习/正职建库与复盘 Skill"
                className="rounded p-0.5 text-dq-secondary hover:bg-dq-hover hover:text-dq-accent cursor-pointer"
              >
                <Sparkles className="h-3 w-3" />
              </button>
            </div>
          }
        />
        {expGroups.length === 0 && !memorizationOnly && (
          <button
            type="button"
            onClick={() =>
              setModal(
                (bank.experiences ?? []).length === 0
                  ? { kind: 'newExperience' }
                  : { kind: 'importWorkbench', scenario: 'experience' },
              )
            }
            className="flex w-full items-center gap-1.5 rounded-[7px] px-2.5 py-[5px] text-left text-[11.5px] text-dq-secondary hover:bg-dq-hover hover:text-dq-accent cursor-pointer"
          >
            {(bank.experiences ?? []).length === 0 ? (
              <Plus className="h-3 w-3 shrink-0" />
            ) : (
              <Sparkles className="h-3 w-3 shrink-0" />
            )}
            <span className="truncate">
              {(bank.experiences ?? []).length === 0 ? '登记 / 初始化实习正职…' : 'AI 生成实习复盘与题库…'}
            </span>
          </button>
        )}
        <SortableList
          ids={expGroups.map((g) => g.id)}
          onReorder={(nextIDs) => reorderSectionGroups(expGroups, nextIDs)}
        >
          {expGroups.map((g, idx) => (
            <SortableItem key={g.id} id={g.id} disabled={expGroups.length <= 1}>
              <GroupNavRow
                icon={<Briefcase className="h-[15px] w-[15px] shrink-0 text-dq-secondary" />}
                title={g.title}
                count={countByGroup.get(g.id) ?? 0}
                selected={scopeMatches({ kind: 'group', id: g.id })}
                editMode={editMode}
                canDrag={expGroups.length > 1}
                canUp={idx > 0}
                canDown={idx < expGroups.length - 1}
                onUp={() => moveGroup(expGroups, idx, -1)}
                onDown={() => moveGroup(expGroups, idx, 1)}
                onClick={() => setScope({ kind: 'group', id: g.id })}
                onContextMenu={(e) => {
                  e.preventDefault()
                  setCtxMenu({ x: e.clientX, y: e.clientY, qIds: idsByGroup.get(g.id) ?? [] })
                }}
              />
            </SortableItem>
          ))}
        </SortableList>

        {/* 2. 实习/正职文档 */}
        {(experienceDocs.length > 0 || (bank.experiences ?? []).length > 0 || editMode) && (
          <>
            <SectionHeader
              title="实习/正职文档"
              count={experienceDocs.length}
              action={
                <button
                  type="button"
                  onClick={() => setModal({ kind: 'newDoc', docKind: 'experience' })}
                  title="新建或上传复盘文档"
                  className="rounded p-0.5 text-dq-secondary hover:bg-dq-hover hover:text-dq-accent cursor-pointer"
                >
                  <Plus className="h-3 w-3" />
                </button>
              }
            />
            <SortableList
              ids={experienceDocs.map((d) => d.id)}
              onReorder={(nextIDs) => void run(() => libraryApi.reorderDocs('experience', nextIDs))}
            >
              {experienceDocs.map((doc) => {
                const tabKey = detailTabKey({ kind: 'experienceDoc', id: doc.id })
                return (
                  <SortableItem key={doc.id} id={doc.id} disabled={experienceDocs.length <= 1}>
                    <button
                      type="button"
                      onClick={() => openTab({ kind: 'experienceDoc', id: doc.id })}
                      onDoubleClick={() => openTab({ kind: 'experienceDoc', id: doc.id }, { newTab: true })}
                      title={`${doc.title}（单击切换 · 双击在新标签页打开）`}
                      className={navBtnClass(activeTabKey === tabKey)}
                    >
                      {editMode && experienceDocs.length > 1 && (
                        <GripVertical className="h-3 w-3 shrink-0 text-dq-secondary/60" />
                      )}
                      <Briefcase className="h-[15px] w-[15px] shrink-0 text-dq-secondary" />
                      <span className="flex-1 truncate">{doc.title}</span>
                    </button>
                  </SortableItem>
                )
              })}
            </SortableList>
          </>
        )}

        {/* 3. 项目 */}
        <SectionHeader
          title={memorizationOnly ? '背诵 · 项目' : '项目'}
          count={projGroups.length}
          action={
            <div className="flex items-center gap-0.5">
              <button
                type="button"
                onClick={() => setModal({ kind: 'newProject' })}
                title="登记项目源码目录"
                className="rounded p-0.5 text-dq-secondary hover:bg-dq-hover hover:text-dq-accent cursor-pointer"
              >
                <Plus className="h-3 w-3" />
              </button>
              <button
                type="button"
                onClick={() => setModal({ kind: 'importWorkbench', scenario: 'project' })}
                title="打开项目源码建库 Skill"
                className="rounded p-0.5 text-dq-secondary hover:bg-dq-hover hover:text-dq-accent cursor-pointer"
              >
                <Sparkles className="h-3 w-3" />
              </button>
            </div>
          }
        />
        {projGroups.length === 0 && !memorizationOnly && (
          <button
            type="button"
            onClick={() =>
              setModal(
                (bank.projects ?? []).length === 0
                  ? { kind: 'newProject' }
                  : { kind: 'importWorkbench', scenario: 'project' },
              )
            }
            className="flex w-full items-center gap-1.5 rounded-[7px] px-2.5 py-[5px] text-left text-[11.5px] text-dq-secondary hover:bg-dq-hover hover:text-dq-accent cursor-pointer"
          >
            {(bank.projects ?? []).length === 0 ? (
              <Plus className="h-3 w-3 shrink-0" />
            ) : (
              <Sparkles className="h-3 w-3 shrink-0" />
            )}
            <span className="truncate">
              {(bank.projects ?? []).length === 0 ? '登记项目…' : 'AI 生成项目文档与题库…'}
            </span>
          </button>
        )}
        <SortableList
          ids={projGroups.map((g) => g.id)}
          onReorder={(nextIDs) => reorderSectionGroups(projGroups, nextIDs)}
        >
          {projGroups.map((g, idx) => (
            <SortableItem key={g.id} id={g.id} disabled={projGroups.length <= 1}>
              <GroupNavRow
                icon={<Box className="h-[15px] w-[15px] shrink-0 text-dq-secondary" />}
                title={g.title}
                count={countByGroup.get(g.id) ?? 0}
                selected={scopeMatches({ kind: 'group', id: g.id })}
                editMode={editMode}
                canDrag={projGroups.length > 1}
                canUp={idx > 0}
                canDown={idx < projGroups.length - 1}
                onUp={() => moveGroup(projGroups, idx, -1)}
                onDown={() => moveGroup(projGroups, idx, 1)}
                onClick={() => setScope({ kind: 'group', id: g.id })}
                onContextMenu={(e) => {
                  e.preventDefault()
                  setCtxMenu({ x: e.clientX, y: e.clientY, qIds: idsByGroup.get(g.id) ?? [] })
                }}
              />
            </SortableItem>
          ))}
        </SortableList>

        {/* 4. 项目文档 */}
        <SectionHeader
          title="项目文档"
          count={projectDocs.length}
          action={
            <button
              type="button"
              onClick={() => setModal({ kind: 'newDoc', docKind: 'project' })}
              title="新建或上传项目全景文档"
              className="rounded p-0.5 text-dq-secondary hover:bg-dq-hover hover:text-dq-accent cursor-pointer"
            >
              <Plus className="h-3 w-3" />
            </button>
          }
        />
        <SortableList
          ids={projectDocs.map((d) => d.id)}
          onReorder={(nextIDs) => void run(() => libraryApi.reorderDocs('project', nextIDs))}
        >
          {projectDocs.map((doc) => {
            const tabKey = detailTabKey({ kind: 'projectDoc', id: doc.id })
            return (
              <SortableItem key={doc.id} id={doc.id} disabled={projectDocs.length <= 1}>
                <button
                  type="button"
                  onClick={() => openTab({ kind: 'projectDoc', id: doc.id })}
                  onDoubleClick={() => openTab({ kind: 'projectDoc', id: doc.id }, { newTab: true })}
                  title={`${doc.title}（单击切换 · 双击在新标签页打开）`}
                  className={navBtnClass(activeTabKey === tabKey)}
                >
                  {editMode && projectDocs.length > 1 && (
                    <GripVertical className="h-3 w-3 shrink-0 text-dq-secondary/60" />
                  )}
                  <FileText className="h-[15px] w-[15px] shrink-0 text-dq-secondary" />
                  <span className="flex-1 truncate">{doc.title}</span>
                </button>
              </SortableItem>
            )
          })}
        </SortableList>

        {/* 5. 八股 */}
        <SectionHeader
          title={memorizationOnly ? '背诵 · 八股' : '八股'}
          count={bgGroups.length}
          action={
            <button
              type="button"
              onClick={() => setModal({ kind: 'topicManager' })}
              className="inline-flex items-center gap-0.5 rounded px-1 py-0.5 text-[10.5px] text-dq-secondary hover:bg-dq-hover hover:text-dq-accent cursor-pointer"
            >
              <Settings2 className="h-2.5 w-2.5" />
              管理
            </button>
          }
        />
        <SortableList
          ids={bgGroups.map((g) => g.id)}
          onReorder={(nextIDs) => reorderSectionGroups(bgGroups, nextIDs)}
        >
          {bgGroups.map((g, idx) => {
            const subs = subcategoriesForGroup(g)
            const isExpanded = Boolean(expandedKnowledgeFamilies[g.id])
            const isFamilyScope = scopeMatches({ kind: 'group', id: g.id })
            const isFamilySelected = isFamilyScope && !selectedSubtopic
            const isFamilyTinted = isFamilyScope && Boolean(selectedSubtopic)
            return (
              <SortableItem key={g.id} id={g.id} disabled={bgGroups.length <= 1}>
                <div>
                  <div className="flex items-center gap-0.5">
                    {subs.length > 0 ? (
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation()
                          toggleKnowledgeFamily(g.id)
                        }}
                        onPointerDown={(e) => e.stopPropagation()}
                        title={isExpanded ? '收起小类' : '展开小类'}
                        className="flex h-6 w-4 shrink-0 items-center justify-center rounded text-dq-secondary hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
                      >
                        {isExpanded ? <ChevronDown className="h-3 w-3" /> : <ChevronRight className="h-3 w-3" />}
                      </button>
                    ) : (
                      <span className="w-4 shrink-0" />
                    )}
                    <div className="min-w-0 flex-1">
                      <GroupNavRow
                        icon={<Folder className={`h-[15px] w-[15px] shrink-0 ${isFamilyTinted ? 'text-dq-accent' : 'text-dq-secondary'}`} />}
                        title={g.title}
                        count={countByGroup.get(g.id) ?? 0}
                        selected={isFamilySelected}
                        activeTint={isFamilyTinted}
                        editMode={editMode}
                        canDrag={bgGroups.length > 1}
                        canUp={idx > 0}
                        canDown={idx < bgGroups.length - 1}
                        onUp={() => moveGroup(bgGroups, idx, -1)}
                        onDown={() => moveGroup(bgGroups, idx, 1)}
                        onClick={() => setScope({ kind: 'group', id: g.id })}
                        onContextMenu={(e) => {
                          e.preventDefault()
                          setCtxMenu({ x: e.clientX, y: e.clientY, qIds: idsByGroup.get(g.id) ?? [] })
                        }}
                      />
                    </div>
                  </div>
                  {isExpanded && subs.length > 0 && (
                    <div className="mt-0.5 space-y-0.5 pl-6">
                      {subs.map((sub) => {
                        const isSubSelected =
                          isFamilyScope &&
                          selectedSubtopic?.trim().toLowerCase() === sub.name.trim().toLowerCase()
                        return (
                          <button
                            key={sub.name}
                            type="button"
                            onClick={() => selectSubtopic(g.id, sub.name)}
                            onContextMenu={(e) => {
                              e.preventDefault()
                              setCtxMenu({ x: e.clientX, y: e.clientY, qIds: sub.allIds, label: '本小类' })
                            }}
                            className={[
                              'group flex w-full items-center gap-2 rounded-[6px] px-2 py-[4.5px] text-left text-[12px] leading-[16px] transition-colors cursor-pointer',
                              isSubSelected
                                ? 'bg-dq-soft text-dq-accent font-semibold'
                                : 'text-dq-ink/90 hover:bg-dq-hover',
                            ].join(' ')}
                          >
                            <span
                              className={`h-1.5 w-1.5 shrink-0 rounded-full ${
                                isSubSelected ? 'bg-dq-accent' : 'bg-dq-secondary/45'
                              }`}
                            />
                            <span className="min-w-0 flex-1 truncate">{sub.name}</span>
                            <span className="dq-tabular text-[10.5px] text-dq-secondary">{sub.count}</span>
                          </button>
                        )
                      })}
                    </div>
                  )}
                </div>
              </SortableItem>
            )
          })}
        </SortableList>

        {/* 6. 算法 (CodeTop + Hot 100) */}
        <SectionHeader title="算法" />
        <button
          type="button"
          onClick={() => setScope({ kind: 'algorithms' })}
          onContextMenu={(e) => {
            e.preventDefault()
            setCtxMenu({ x: e.clientX, y: e.clientY, qIds: codetopQs.map((q) => q.id) })
          }}
          className={navBtnClass(scopeMatches({ kind: 'algorithms' }))}
        >
          <ListOrdered className="h-[15px] w-[15px] shrink-0 text-dq-secondary" />
          <span className="flex-1 truncate">{codetopLabel}</span>
          <span className="dq-tabular text-[11px] text-dq-secondary">{codetopQs.length}</span>
        </button>

        <button
          type="button"
          onClick={() => setScope({ kind: 'hot100' })}
          onContextMenu={(e) => {
            e.preventDefault()
            setCtxMenu({ x: e.clientX, y: e.clientY, qIds: hot100Qs.map((q) => q.id) })
          }}
          className={navBtnClass(scopeMatches({ kind: 'hot100' }))}
        >
          <Flame className="h-[15px] w-[15px] shrink-0 text-dq-secondary" />
          <span className="flex-1 truncate">LeetCode Hot 100</span>
          <span className="dq-tabular text-[11px] text-dq-secondary">{hot100Qs.length}</span>
        </button>
      </div>

      {ctxMenu && ctxMenu.qIds.length > 0 && (
        <div
          style={{
            left: Math.max(8, Math.min(ctxMenu.x, window.innerWidth - 188)),
            top: Math.max(8, Math.min(ctxMenu.y, window.innerHeight - 104)),
          }}
          className="fixed z-50 w-44 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] text-dq-ink shadow-xl"
        >
          <button
            type="button"
            onClick={() => void run(() => libraryApi.toggleMemorization(ctxMenu.qIds, true), '已加入背诵题库')}
            className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
          >
            将{ctxMenu.label ?? '本类'}全部加入背诵题库
          </button>
          <button
            type="button"
            onClick={() => void run(() => libraryApi.toggleMemorization(ctxMenu.qIds, false), '已移出背诵题库')}
            className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left text-dq-danger hover:bg-dq-hover cursor-pointer"
          >
            移出{ctxMenu.label ?? '本类'}所有背诵题目
          </button>
        </div>
      )}
    </div>
  )
}

function SectionHeader({
  title,
  count,
  action,
}: {
  title: string
  count?: number
  action?: React.ReactNode
}) {
  return (
    <div className="flex items-center justify-between px-2 pt-2.5 pb-0.5">
      <div className="flex items-center gap-1.5">
        <span className="text-[11px] font-semibold text-dq-secondary">{title}</span>
        {count !== undefined && (
          <span className="dq-tabular text-[10px] text-dq-secondary/75">{count}</span>
        )}
      </div>
      {action}
    </div>
  )
}

function GroupNavRow({
  icon,
  title,
  count,
  selected,
  activeTint = false,
  editMode,
  canDrag,
  canUp,
  canDown,
  onUp,
  onDown,
  onClick,
  onContextMenu,
}: {
  icon: React.ReactNode
  title: string
  count: number
  selected: boolean
  activeTint?: boolean
  editMode: boolean
  canDrag: boolean
  canUp: boolean
  canDown: boolean
  onUp: () => void
  onDown: () => void
  onClick: () => void
  onContextMenu: (e: React.MouseEvent) => void
}) {
  return (
    <div
      onClick={onClick}
      onContextMenu={onContextMenu}
      title={canDrag ? '拖拽调整分类顺序' : undefined}
      className={[
        'group flex w-full items-center gap-1.5 rounded-[7px] px-2 py-[6px] text-[12.5px] leading-[17px] transition-colors cursor-pointer select-none',
        selected
          ? 'bg-dq-soft text-dq-accent font-semibold [&>svg]:text-dq-accent'
          : activeTint
            ? 'text-dq-accent font-semibold hover:bg-dq-hover'
            : 'text-dq-ink hover:bg-dq-hover',
      ].join(' ')}
    >
      {editMode && canDrag && <GripVertical className="h-3 w-3 shrink-0 text-dq-secondary/60" />}
      {icon}
      <span className="min-w-0 flex-1 truncate">{title}</span>
      <span className="dq-tabular text-[11px] text-dq-secondary">{count}</span>
      {editMode && canDrag && (
        <span
          className="flex items-center gap-0.5"
          onClick={(e) => e.stopPropagation()}
          onPointerDown={(e) => e.stopPropagation()}
        >
          <button
            type="button"
            disabled={!canUp}
            onClick={onUp}
            className="flex h-4 w-4 items-center justify-center rounded hover:bg-dq-surface disabled:opacity-30 cursor-pointer"
          >
            <ChevronUp className="h-3 w-3" />
          </button>
          <button
            type="button"
            disabled={!canDown}
            onClick={onDown}
            className="flex h-4 w-4 items-center justify-center rounded hover:bg-dq-surface disabled:opacity-30 cursor-pointer"
          >
            <ChevronDown className="h-3 w-3" />
          </button>
        </span>
      )}
    </div>
  )
}
