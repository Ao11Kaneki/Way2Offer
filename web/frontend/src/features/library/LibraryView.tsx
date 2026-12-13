import { useEffect, useMemo, useRef, useState } from 'react'
import {
  Briefcase,
  Check,
  ChevronDown,
  Cuboid,
  FileText,
  Pencil,
  Plus,
  RefreshCw,
  RotateCcw,
  Search,
  Settings2,
  Upload,
  X,
} from 'lucide-react'
import { DQButton, DQIconButton } from '@/components/dq'
import { QuickNoteEntryButton } from '@/features/notes/QuickNoteEntryButton'
import { libraryApi } from '@/lib/libraryApi'
import { useAppStore } from '@/stores/useAppStore'
import { detailTabKey, useLibraryStore } from '@/stores/useLibraryStore'
import { DetailTabBar } from './DetailTabBar'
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
  const loading = useLibraryStore((s) => s.loading)
  const load = useLibraryStore((s) => s.load)
  const scope = useLibraryStore((s) => s.scope)
  const memorizationOnly = useLibraryStore((s) => s.memorizationOnly)
  const memoSectionFilter = useLibraryStore((s) => s.memoSectionFilter)
  const search = useLibraryStore((s) => s.search)
  const setSearch = useLibraryStore((s) => s.setSearch)
  const editMode = useLibraryStore((s) => s.editMode)
  const setEditMode = useLibraryStore((s) => s.setEditMode)
  const focusDetail = useLibraryStore((s) => s.focusDetail)
  const tabs = useLibraryStore((s) => s.tabs)
  const activeTabKey = useLibraryStore((s) => s.activeTabKey)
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
  const [createMenuOpen, setCreateMenuOpen] = useState(false)
  const searchRef = useRef<HTMLInputElement>(null)

  useEffect(() => {
    if (!snapshot && !loading) {
      void load()
    }
  }, [snapshot, loading, load])

  const scopedData = useMemo(() => {
    if (!snapshot) return { questions: [], title: '全部题目' }
    return computeScopedQuestions(
      snapshot,
      scope,
      memorizationOnly,
      memoSectionFilter,
      search,
      activeCompanyId,
      companyCatalogs,
      companyTopN,
    )
  }, [snapshot, scope, memorizationOnly, memoSectionFilter, search, activeCompanyId, companyCatalogs, companyTopN])

  // Focus-mode Up/Down arrow stepping (exact mirror of FocusModeKeyMonitor in InterviewDetailTabs.swift)
  useEffect(() => {
    if (route.kind !== 'library' || !focusDetail) return
    const onKey = (e: KeyboardEvent) => {
      const tag = (e.target as HTMLElement)?.tagName
      if (tag === 'INPUT' || tag === 'TEXTAREA' || (e.target as HTMLElement)?.isContentEditable) return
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
  }, [route.kind, focusDetail, tabs, activeTabKey, scopedData.questions, openTab])

  // ⌘/Ctrl+F focuses library search when on library route
  useEffect(() => {
    if (route.kind !== 'library') return
    const onKey = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'f') {
        e.preventDefault()
        searchRef.current?.focus()
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [route.kind])

  useEffect(() => {
    if (!createMenuOpen) return
    const close = () => setCreateMenuOpen(false)
    window.addEventListener('click', close)
    return () => window.removeEventListener('click', close)
  }, [createMenuOpen])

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

  if (!snapshot) {
    return (
      <div className="flex h-full items-center justify-center bg-dq-canvas text-[12.5px] text-dq-secondary">
        正在加载知识资料库…
      </div>
    )
  }

  const importedCount =
    (snapshot.bank.interviews?.length ?? 0) + (snapshot.bank.personal_interviews?.length ?? 0)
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
    ) : (
      <LibraryListPane
        visibleQuestions={scopedData.questions}
        scopeTitle={scopedData.title}
        onCollapse={() => setMiddleCollapsed(true)}
      />
    )

  const rightPane =
    scope.kind === 'resumes' ? (
      <ResumeDetailColumn onCollapse={() => setRightCollapsed(true)} />
    ) : scope.kind === 'personalInterviews' ? (
      <PersonalInterviewDetailColumn onCollapse={() => setRightCollapsed(true)} />
    ) : (
      <div className="flex h-full flex-col bg-dq-surface">
        <DetailTabBar
          tabs={tabs}
          activeTabKey={activeTabKey}
          questionsById={questionsById}
          projectDocsById={projectDocsById}
          experienceDocsById={experienceDocsById}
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
              kind="project"
              docId={activeTab.id}
              onCollapse={() => setRightCollapsed(true)}
            />
          ) : activeTab?.kind === 'experienceDoc' ? (
            <PanoramicDocPane
              kind="experience"
              docId={activeTab.id}
              onCollapse={() => setRightCollapsed(true)}
            />
          ) : activeQuestion ? (
            <QuestionDetailPane
              question={activeQuestion}
              position={activeQuestionPos}
              onCollapse={() => setRightCollapsed(true)}
            />
          ) : (
            <div className="flex h-full flex-col items-center justify-center gap-2 text-[13px] text-dq-secondary">
              <span>从左侧列表选择题目或全景文档开始浏览</span>
              <span className="text-[11.5px]">单击替换当前标签页 · 双击在新标签页打开</span>
            </div>
          )}
        </div>
      </div>
    )

  const middleTitle =
    scope.kind === 'resumes' ? '简历' : scope.kind === 'personalInterviews' ? '面经' : '列表'
  const rightTitle =
    scope.kind === 'resumes' ? '预览' : scope.kind === 'personalInterviews' ? '详情' : '详情'

  return (
    <div className="flex h-full flex-col overflow-hidden bg-dq-canvas">
      {/* Top Header matching macOS InterviewLibraryViews.swift topHeader */}
      <div className="flex flex-wrap items-center justify-between gap-2.5 border-b border-dq-line bg-dq-surface/80 px-[18px] pt-[12px] pb-[10px]">
        <div className="flex flex-wrap items-center gap-2.5 min-w-0">
          <h1 className="text-[16px] font-semibold tracking-[-0.4px] text-dq-ink">知识库</h1>
          <span className="dq-tabular rounded-full bg-dq-soft px-2.5 py-0.5 text-[11px] font-medium text-dq-accent">
            已导入 {importedCount} 场面经
          </span>
          <div className="flex h-[30px] w-[220px] sm:w-[270px] items-center gap-1.5 rounded-[8px] border border-dq-line bg-dq-surface px-2.5 focus-within:border-dq-accent">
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
            icon={<Upload className="h-3.5 w-3.5" />}
            onClick={() => setModal({ kind: 'importWorkbench' })}
            className="!px-2.5 !py-1.5 !text-[12.5px]"
          >
            导入
          </DQButton>
          <DQButton
            prominent
            icon={<Plus className="h-3.5 w-3.5" />}
            onClick={() => setModal({ kind: 'newQuestion' })}
            className="!px-2.5 !py-1.5 !text-[12.5px]"
          >
            新建题目
          </DQButton>

          <div className="relative" onClick={(e) => e.stopPropagation()}>
            <DQButton
              onClick={() => setCreateMenuOpen((v) => !v)}
              className="!px-2.5 !py-1.5 !text-[12.5px]"
            >
              <span>新建资料</span>
              <ChevronDown className="h-3 w-3 text-dq-secondary" />
            </DQButton>
            {createMenuOpen && (
              <div className="absolute right-0 top-full z-40 mt-1 w-44 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] text-dq-ink shadow-xl">
                <button
                  type="button"
                  onClick={() => {
                    setCreateMenuOpen(false)
                    setModal({ kind: 'newProject' })
                  }}
                  className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 hover:bg-dq-hover cursor-pointer"
                >
                  <Cuboid className="h-3.5 w-3.5 text-dq-accent" />
                  新建项目
                </button>
                <button
                  type="button"
                  onClick={() => {
                    setCreateMenuOpen(false)
                    setModal({ kind: 'newDoc', docKind: 'project' })
                  }}
                  className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 hover:bg-dq-hover cursor-pointer"
                >
                  <FileText className="h-3.5 w-3.5 text-dq-accent" />
                  新建 / 上传项目文档
                </button>
                <div className="my-1 h-px bg-dq-line" />
                <button
                  type="button"
                  onClick={() => {
                    setCreateMenuOpen(false)
                    setModal({ kind: 'newExperience' })
                  }}
                  className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 hover:bg-dq-hover cursor-pointer"
                >
                  <Briefcase className="h-3.5 w-3.5 text-dq-accent" />
                  新建实习 / 正职经历
                </button>
                <button
                  type="button"
                  onClick={() => {
                    setCreateMenuOpen(false)
                    setModal({ kind: 'newDoc', docKind: 'experience' })
                  }}
                  className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 hover:bg-dq-hover cursor-pointer"
                >
                  <FileText className="h-3.5 w-3.5 text-dq-accent" />
                  新建 / 上传复盘文档
                </button>
              </div>
            )}
          </div>

          <DQButton
            icon={editMode ? <Check className="h-3.5 w-3.5 text-dq-success" /> : <Pencil className="h-3.5 w-3.5" />}
            onClick={() => setEditMode(!editMode)}
            className="!px-2.5 !py-1.5 !text-[12.5px]"
          >
            {editMode ? '完成编辑' : '编辑题库'}
          </DQButton>

          <QuickNoteEntryButton />

          <DQIconButton disabled={loading} onClick={() => void load()} title="刷新资料库">
            <RefreshCw className={`h-3.5 w-3.5 ${loading ? 'animate-spin' : ''}`} />
          </DQIconButton>
        </div>
      </div>

      {/* Edit Mode Status Banner */}
      {editMode && (
        <div className="flex flex-wrap items-center justify-between gap-2 border-b border-dq-line bg-[color-mix(in_srgb,var(--dq-soft)_65%,transparent)] px-[22px] py-2 text-[12px]">
          <span className="font-semibold text-dq-accent">
            编辑模式 · 可调整分类与题序、直接编辑或删除题目
          </span>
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
        leftTitle="分类"
        middleTitle={middleTitle}
        rightTitle={rightTitle}
        left={<LibrarySidebarPane onCollapse={() => setLeftCollapsed(true)} />}
        middle={middlePane}
        right={rightPane}
      />

      <LibraryModals />
    </div>
  )
}
