import { useEffect, useMemo, useRef, useState } from 'react'
import {
  BookText,
  Check,
  Pencil,
  Plus,
  RotateCw,
  Sparkles,
  SlidersHorizontal,
  RotateCcw,
  Search,
  Settings2,
  Upload,
  X,
} from 'lucide-react'
import { DQButton, DQIconButton } from '@/components/dq'
import { QuickNoteEntryButton } from '@/features/notes/QuickNoteEntryButton'
import { discoverAvailableCompanies } from '@/lib/companyCatalog'
import { libraryApi } from '@/lib/libraryApi'
import { useAppStore } from '@/stores/useAppStore'
import { detailTabKey, useLibraryStore } from '@/stores/useLibraryStore'
import { DetailTabBar } from './DetailTabBar'
import { ExternalInterviewDetailColumn, ExternalInterviewListColumn } from './ExternalInterviewViews'
import { computeScopedQuestions, LibraryListPane } from './LibraryListPane'
import { LibraryModals } from './LibraryModals'
import { LibrarySidebarPane } from './LibrarySidebarPane'
import { PanoramicDocPane } from './PanoramicDocPane'
import { PersonalInterviewDetailColumn, PersonalInterviewListColumn } from './PersonalReviewViews'
import { QuestionDetailPane } from './QuestionDetailPane'
import { ResumeDetailColumn, ResumeListColumn } from './ResumeViews'
import { ThreePaneSplit } from './ThreePaneSplit'

export function LibraryView() {
  const route = useAppStore((s) => s.route)
  const snapshot = useLibraryStore((s) => s.snapshot)
  const externalInterviews = useLibraryStore((s) => s.externalInterviews)
  const loading = useLibraryStore((s) => s.loading)
  const load = useLibraryStore((s) => s.load)
  const scope = useLibraryStore((s) => s.scope)
  const selectedSubtopic = useLibraryStore((s) => s.selectedSubtopic)
  const memorizationOnly = useLibraryStore((s) => s.memorizationOnly)
  const starredOnly = useLibraryStore((s) => s.starredOnly)
  const algoSolvedFilter = useLibraryStore((s) => s.algoSolvedFilter)
  const memoSectionFilter = useLibraryStore((s) => s.memoSectionFilter)
  const search = useLibraryStore((s) => s.search)
  const companyQuery = useLibraryStore((s) => s.companyQuery)
  const companyGroupFilter = useLibraryStore((s) => s.companyGroupFilter)
  const setSearch = useLibraryStore((s) => s.setSearch)
  const editMode = useLibraryStore((s) => s.editMode)
  const setEditMode = useLibraryStore((s) => s.setEditMode)
  const focusDetail = useLibraryStore((s) => s.focusDetail)
  const setFocusDetail = useLibraryStore((s) => s.setFocusDetail)
  const tabs = useLibraryStore((s) => s.tabs)
  const activeTabKey = useLibraryStore((s) => s.activeTabKey)
  const modal = useLibraryStore((s) => s.modal)
  const activeCompanyId = useLibraryStore((s) => s.activeCodeTopCompanyId)
  const companyCatalogs = useLibraryStore((s) => s.companyCatalogs)
  const companyTopN = useLibraryStore((s) => s.companyTopN)
  const selectTab = useLibraryStore((s) => s.selectTab)
  const closeTab = useLibraryStore((s) => s.closeTab)
  const closeOtherTabs = useLibraryStore((s) => s.closeOtherTabs)
  const closeRightTabs = useLibraryStore((s) => s.closeRightTabs)
  const closeAllTabs = useLibraryStore((s) => s.closeAllTabs)
  const moveTab = useLibraryStore((s) => s.moveTab)
  const openTab = useLibraryStore((s) => s.openTab)
  const setModal = useLibraryStore((s) => s.setModal)
  const run = useLibraryStore((s) => s.run)

  const [leftCollapsed, setLeftCollapsed] = useState(false)
  const [middleCollapsed, setMiddleCollapsed] = useState(false)
  const [rightCollapsed, setRightCollapsed] = useState(false)
  const [debouncedSearch, setDebouncedSearch] = useState(search)
  const searchRef = useRef<HTMLInputElement>(null)

  useEffect(() => {
    if (!search.trim()) {
      setDebouncedSearch('')
      return
    }
    const t = window.setTimeout(() => setDebouncedSearch(search), 120)
    return () => window.clearTimeout(t)
  }, [search])

  useEffect(() => {
    if (!snapshot && !loading) {
      void load()
    }
  }, [snapshot, loading, load])

  const availableCompanies = useMemo(
    () =>
      snapshot
        ? discoverAvailableCompanies(snapshot.bank.questions ?? [], snapshot.bank.personal_interviews ?? [])
        : [],
    [snapshot],
  )

  const scopedData = useMemo(() => {
    if (!snapshot) return { questions: [], title: '全部题目', companyResult: null }
    return computeScopedQuestions(
      snapshot,
      scope,
      memorizationOnly,
      memoSectionFilter,
      debouncedSearch,
      activeCompanyId,
      companyCatalogs,
      companyTopN,
      companyQuery,
      companyGroupFilter,
      starredOnly,
      algoSolvedFilter,
      selectedSubtopic,
    )
  }, [
    snapshot,
    scope,
    memorizationOnly,
    memoSectionFilter,
    debouncedSearch,
    activeCompanyId,
    companyCatalogs,
    companyTopN,
    companyQuery,
    companyGroupFilter,
    starredOnly,
    algoSolvedFilter,
    selectedSubtopic,
  ])

  // Up/Down arrow question stepping (works in both normal 3-pane and focus mode) + Esc exits focus mode
  useEffect(() => {
    if (route.kind !== 'library' || modal !== null) return
    const onKey = (e: KeyboardEvent) => {
      const targetEl = e.target as HTMLElement | null
      const tag = targetEl?.tagName
      if (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || targetEl?.isContentEditable) return
      if (e.key === 'Escape' && focusDetail) {
        e.preventDefault()
        setFocusDetail(false)
        return
      }
      if (e.metaKey || e.ctrlKey || e.altKey || e.shiftKey) return
      if (e.key !== 'ArrowUp' && e.key !== 'ArrowDown') return
      const activeTab = tabs.find((t) => detailTabKey(t) === activeTabKey)
      if (!activeTab || activeTab.kind !== 'question') return
      const idx = scopedData.questions.findIndex((q) => q.id === activeTab.id)
      if (idx < 0) return
      const nextIdx = e.key === 'ArrowDown' ? idx + 1 : idx - 1
      const target = scopedData.questions[nextIdx]
      if (target) {
        e.preventDefault()
        openTab({ kind: 'question', id: target.id })
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [route.kind, modal, focusDetail, setFocusDetail, tabs, activeTabKey, scopedData.questions, openTab])

  // ⌘/Ctrl+F focuses library search unless reading a long panoramic doc or external interview (keep browser Find-in-Page)
  useEffect(() => {
    if (route.kind !== 'library') return
    const onKey = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'f') {
        const cur = tabs.find((t) => detailTabKey(t) === activeTabKey)
        if (cur && (cur.kind === 'projectDoc' || cur.kind === 'experienceDoc' || cur.kind === 'externalInterview')) {
          return
        }
        e.preventDefault()
        searchRef.current?.focus()
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [route.kind, tabs, activeTabKey])

  const questionsById = useMemo(
    () => new Map((snapshot?.bank.questions ?? []).map((q) => [q.id, q])),
    [snapshot?.bank.questions],
  )
  const projectDocsById = useMemo(
    () => new Map((snapshot?.projectDocs ?? []).map((d) => [d.id, d])),
    [snapshot?.projectDocs],
  )
  const experienceDocsById = useMemo(
    () => new Map((snapshot?.experienceDocs ?? []).map((d) => [d.id, d])),
    [snapshot?.experienceDocs],
  )
  const personalInterviewsById = useMemo(
    () => new Map((snapshot?.bank.personal_interviews ?? []).map((p) => [p.id, p])),
    [snapshot?.bank.personal_interviews],
  )
  const externalInterviewsById = useMemo(
    () => new Map(externalInterviews.map((e) => [e.id, e])),
    [externalInterviews],
  )
  const resumesById = useMemo(
    () => new Map((snapshot?.resumes ?? []).map((r) => [r.id, r])),
    [snapshot?.resumes],
  )

  const fallbackSeenCount = useMemo(() => {
    const seen = new Set<string>()
    for (const q of snapshot?.bank.questions ?? []) {
      if (q.section === '算法') continue
      for (const s of q.seen_in ?? []) seen.add(s)
    }
    return seen.size
  }, [snapshot?.bank.questions])

  if (!snapshot) {
    return (
      <div className="flex h-full items-center justify-center bg-dq-canvas text-[12.5px] text-dq-secondary">
        正在加载知识资料库…
      </div>
    )
  }

  const personalCount = snapshot.bank.personal_interviews?.length ?? 0
  const importedCount =
    externalInterviews.length > 0 ? personalCount + externalInterviews.length : fallbackSeenCount
  const activeTab = tabs.find((t) => detailTabKey(t) === activeTabKey) ?? null
  const activeQuestion = activeTab?.kind === 'question' ? questionsById.get(activeTab.id) ?? null : null
  const activeQuestionPos = activeQuestion
    ? (() => {
        const i = scopedData.questions.findIndex((q) => q.id === activeQuestion.id)
        return i >= 0 ? { index: i + 1, total: scopedData.questions.length } : null
      })()
    : null

  const middlePane =
    scope.kind === 'resumes' ? (
      <ResumeListColumn onCollapse={() => setMiddleCollapsed(true)} />
    ) : scope.kind === 'personalInterviews' ? (
      <PersonalInterviewListColumn onCollapse={() => setMiddleCollapsed(true)} />
    ) : scope.kind === 'externalInterviews' ? (
      <ExternalInterviewListColumn onCollapse={() => setMiddleCollapsed(true)} />
    ) : (
      <LibraryListPane
        visibleQuestions={scopedData.questions}
        scopeTitle={scopedData.title}
        companyResult={scopedData.companyResult}
        availableCompanies={availableCompanies}
        onCollapse={() => setMiddleCollapsed(true)}
      />
    )

  const rightPane = (
    <div className="flex h-full flex-col bg-dq-canvas">
      <DetailTabBar
        tabs={tabs}
        activeTabKey={activeTabKey}
        questionsById={questionsById}
        projectDocsById={projectDocsById}
        experienceDocsById={experienceDocsById}
        personalInterviewsById={personalInterviewsById}
        externalInterviewsById={externalInterviewsById}
        resumesById={resumesById}
        onSelect={selectTab}
        onClose={closeTab}
        onCloseOthers={closeOtherTabs}
        onCloseRight={closeRightTabs}
        onCloseAll={closeAllTabs}
        onMove={moveTab}
      />
      <div className="min-h-0 flex-1 overflow-hidden">
        {activeTab?.kind === 'projectDoc' ? (
          <PanoramicDocPane
            key={`project-${activeTab.id}`}
            kind="project"
            docId={activeTab.id}
            onCollapse={() => setRightCollapsed(true)}
          />
        ) : activeTab?.kind === 'experienceDoc' ? (
          <PanoramicDocPane
            key={`experience-${activeTab.id}`}
            kind="experience"
            docId={activeTab.id}
            onCollapse={() => setRightCollapsed(true)}
          />
        ) : activeTab?.kind === 'personalInterview' ? (
          <PersonalInterviewDetailColumn
            key={`pi-${activeTab.id}`}
            interviewId={activeTab.id}
            onCollapse={() => setRightCollapsed(true)}
          />
        ) : activeTab?.kind === 'externalInterview' ? (
          <ExternalInterviewDetailColumn
            key={`ext-${activeTab.id}`}
            interviewId={activeTab.id}
            onCollapse={() => setRightCollapsed(true)}
          />
        ) : activeTab?.kind === 'resume' ? (
          <ResumeDetailColumn
            key={`resume-${activeTab.id}`}
            resumeId={activeTab.id}
            onCollapse={() => setRightCollapsed(true)}
          />
        ) : activeQuestion ? (
          <QuestionDetailPane
            key={activeQuestion.id}
            question={activeQuestion}
            position={activeQuestionPos}
            companySources={
              scope.kind === 'company' && scopedData.companyResult
                ? (() => {
                    const m = scopedData.companyResult.matches.find((x) => x.question.id === activeQuestion.id)
                    return m
                      ? { name: scopedData.companyResult.resolution.displayName, sources: m.matchedSources }
                      : null
                  })()
                : null
            }
            onCollapse={() => setRightCollapsed(true)}
          />
        ) : (
          <div className="flex h-full flex-col items-center justify-center gap-2 text-[13px] text-dq-secondary">
            <BookText className="h-8 w-8" />
            <span className="text-[16px] font-semibold text-dq-ink">选择一道题、文档、面经或简历</span>
          </div>
        )}
      </div>
    </div>
  )

  const middleTitle =
    scope.kind === 'resumes'
      ? '简历'
      : scope.kind === 'personalInterviews' || scope.kind === 'externalInterviews'
        ? '面经'
        : '列表'
  const rightTitle =
    scope.kind === 'resumes' ? '预览' : scope.kind === 'personalInterviews' ? '详情' : '详情'

  return (
    <div className="flex h-full flex-col overflow-hidden bg-dq-canvas">
      {/* Top Header matching macOS InterviewLibraryViews.swift topHeader */}
      <div className="flex flex-wrap items-center justify-between gap-2.5 border-b border-dq-line bg-dq-canvas px-[18px] pt-[13px] pb-[13px]">
        <div className="flex flex-wrap items-center gap-2.5 min-w-0">
          <h1 className="text-[16px] font-semibold tracking-[-0.4px] text-dq-ink">知识库</h1>
          <span
            className="dq-tabular text-[12px] text-dq-secondary"
            title={
              externalInterviews.length > 0
                ? `包含个人面经（${personalCount} 场）与外部面经（${externalInterviews.length} 场）`
                : '按题库中的唯一面经来源统计，同一场重复导入不重复计数。'
            }
          >
            已导入 <strong className="rounded-full bg-dq-soft px-1.5 text-[14px] text-dq-accent">{importedCount}</strong> 场面经
          </span>
          <div className="flex h-[30px] w-[220px] sm:w-[270px] xl:w-[320px] items-center gap-1.5 rounded-[8px] border border-dq-line bg-dq-surface px-2.5 focus-within:border-dq-accent">
            <Search className="h-3.5 w-3.5 shrink-0 text-dq-secondary" />
            <input
              ref={searchRef}
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === 'Escape') {
                  setSearch('')
                  searchRef.current?.blur()
                }
              }}
              placeholder="搜索题号、题干、别名或解法"
              className="w-full bg-transparent text-[12px] text-dq-ink outline-none placeholder:text-dq-secondary/75"
            />
            {search && (
              <button
                type="button"
                onClick={() => setSearch('')}
                className="text-dq-secondary hover:text-dq-ink cursor-pointer"
              >
                <X className="h-3 w-3" />
              </button>
            )}
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-1.5">
          <DQButton
            icon={<Plus className="h-3.5 w-3.5" />}
            onClick={() => {
              let defaultSection: string | undefined
              let defaultEntityId: string | undefined
              let defaultTopic: string | undefined
              if (scope.kind === 'algorithms' || scope.kind === 'hot100') {
                defaultSection = '算法'
              } else if (scope.kind === 'group') {
                const grp = snapshot.groups.find((g) => g.id === scope.id)
                if (grp) {
                  defaultSection = grp.section
                  if (grp.section === '项目' && grp.id.startsWith('项目:')) defaultEntityId = grp.id.slice('项目:'.length)
                  if (grp.section === '实习/正职' && grp.id.startsWith('实习/正职:'))
                    defaultEntityId = grp.id.slice('实习/正职:'.length)
                  if (grp.section === '八股') {
                    const catalog = snapshot.bank.topic_catalog ?? {}
                    const topics = catalog[grp.title]
                    defaultTopic = selectedSubtopic ?? topics?.[0] ?? grp.title
                  }
                }
              }
              setModal({ kind: 'newQuestion', defaultSection, defaultEntityId, defaultTopic })
            }}
            className="!text-[13px]"
          >
            新建题目
          </DQButton>

          <DQButton
            icon={editMode ? <Check className="h-3.5 w-3.5 text-dq-success" /> : <Pencil className="h-3.5 w-3.5" />}
            onClick={() => setEditMode(!editMode)}
            className="!text-[13px]"
          >
            {editMode ? '完成编辑' : '编辑题库'}
          </DQButton>

          <DQButton
            icon={<Sparkles className="size-3.5" />}
            title="项目建库、实习/正职建库、八股建库与优化、内置 Skill 管理"
            onClick={() => setModal({ kind: 'importWorkbench', scenario: 'project' })}
            className="!text-[13px]"
          >
            建库与 Skill
          </DQButton>
          <DQButton
            icon={<Upload className="h-3.5 w-3.5" />}
            onClick={() => setModal({ kind: 'importWorkbench' })}
            className="!text-[13px]"
          >
            导入面经
          </DQButton>
          <QuickNoteEntryButton />

          <DQIconButton disabled={loading} onClick={() => void load()} title="刷新资料库">
            <RotateCw className={`h-3.5 w-3.5 ${loading ? 'animate-spin' : ''}`} />
          </DQIconButton>
          <DQIconButton title="设置" onClick={() => useAppStore.getState().setRoute({ kind: 'settings', section: 'library' })}>
            <SlidersHorizontal className="size-3.5" />
          </DQIconButton>
        </div>
      </div>

      {/* Edit Mode Status Banner */}
      {editMode && (
        <div className="flex flex-wrap items-center justify-between gap-2 border-b border-dq-line bg-[color-mix(in_srgb,var(--dq-soft)_65%,transparent)] px-[22px] py-2 text-[12px]">
          <span className="font-semibold text-dq-accent">编辑模式</span>
          <div className="flex flex-wrap items-center gap-2">
            {(snapshot.bank.group_order?.length ?? 0) > 0 && (
              <DQIconButton
                onClick={() =>
                  void run(() => libraryApi.updateOrder({ groupOrder: [] }), '已恢复默认分类顺序')
                }
              >
                <RotateCcw className="h-3 w-3" />
                <span>恢复默认分类顺序</span>
              </DQIconButton>
            )}
            {scope.kind === 'group' && (snapshot.bank.question_order?.[scope.id]?.length ?? 0) > 0 && (
              <DQIconButton
                onClick={() =>
                  void run(() => libraryApi.updateOrder({ resetGroup: scope.id }), '已恢复本类默认题序')
                }
              >
                <RotateCcw className="h-3 w-3" />
                <span>恢复本类默认题序</span>
              </DQIconButton>
            )}
            <DQIconButton onClick={() => setModal({ kind: 'topicManager' })}>
              <Settings2 className="h-3 w-3" />
              <span>管理八股分类…</span>
            </DQIconButton>
          </div>
        </div>
      )}

      {/* Three-Pane Split Stage */}
      <ThreePaneSplit
        leftCollapsed={leftCollapsed}
        middleCollapsed={middleCollapsed}
        rightCollapsed={rightCollapsed}
        onExpandLeft={() => setLeftCollapsed(false)}
        onExpandMiddle={() => setMiddleCollapsed(false)}
        onExpandRight={() => setRightCollapsed(false)}
        fullRight={focusDetail}
        detailKey={activeTabKey}
        scopeKey={scope.kind === 'group' ? `group:${scope.id}` : scope.kind}
        leftTitle="分类"
        middleTitle={middleTitle}
        rightTitle={rightTitle}
        left={
          <LibrarySidebarPane
            onCollapse={() => setLeftCollapsed(true)}
            availableCompanies={availableCompanies}
          />
        }
        middle={middlePane}
        right={rightPane}
      />

      <LibraryModals />
    </div>
  )
}
