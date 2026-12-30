import { useEffect, useMemo, useRef, useState } from 'react'
import {
  BookOpen,
  Building2,
  Calendar,
  Check,
  ChevronDown,
  ChevronRight,
  Copy,
  ExternalLink,
  FileSearch,
  Flag,
  Maximize2,
  Minimize2,
  Minus,
  Play,
  Plus,
  Shuffle,
} from 'lucide-react'
import { DQButton, DQCard, DQIconButton } from '@/components/dq'
import { CollapseIcon } from '@/components/dq/NavigationIcons'
import { copyText } from '@/features/interview/interviewExport'
import {
  externalInterviewDisplayTitle,
  externalInterviewSubtitle,
  questionDisplayID,
  questionFollowups,
  type BankQuestion,
  type ExternalInterviewDetail,
  type ExternalInterviewSummary,
} from '@/lib/libraryTypes'
import { useAppStore } from '@/stores/useAppStore'
import { useInterviewStore } from '@/stores/useInterviewStore'
import { detailTabKey, useLibraryStore } from '@/stores/useLibraryStore'
import { MarkdownRenderer } from './MarkdownRenderer'

export function ExternalInterviewListColumn({ onCollapse }: { onCollapse?: () => void }) {
  const snapshot = useLibraryStore((s) => s.snapshot)
  const interviews = useLibraryStore((s) => s.externalInterviews)
  const loaded = useLibraryStore((s) => s.externalInterviewsLoaded)
  const loadExternalInterviews = useLibraryStore((s) => s.loadExternalInterviews)
  const search = useLibraryStore((s) => s.search)
  const tabs = useLibraryStore((s) => s.tabs)
  const activeTabKey = useLibraryStore((s) => s.activeTabKey)
  const openTab = useLibraryStore((s) => s.openTab)

  const [companyFilter, setCompanyFilter] = useState('')
  const [roundFilter, setRoundFilter] = useState('')
  const [companyPickerOpen, setCompanyPickerOpen] = useState(false)
  const [roundPickerOpen, setRoundPickerOpen] = useState(false)

  useEffect(() => {
    if (!loaded) void loadExternalInterviews()
  }, [loaded, loadExternalInterviews])

  useEffect(() => {
    if (!companyPickerOpen && !roundPickerOpen) return
    const close = () => {
      setCompanyPickerOpen(false)
      setRoundPickerOpen(false)
    }
    window.addEventListener('click', close)
    return () => window.removeEventListener('click', close)
  }, [companyPickerOpen, roundPickerOpen])

  const questionsById = useMemo(
    () => new Map((snapshot?.bank.questions ?? []).map((q) => [q.id, q])),
    [snapshot?.bank.questions],
  )
  const activeTab = tabs.find((t) => detailTabKey(t) === activeTabKey)
  const selectedId = activeTab?.kind === 'externalInterview' ? activeTab.id : null

  const companies = useMemo(() => {
    const counts = new Map<string, number>()
    for (const iv of interviews) {
      const k = iv.company || '未知'
      counts.set(k, (counts.get(k) ?? 0) + 1)
    }
    return Array.from(counts.entries())
      .map(([name, count]) => ({ name, count }))
      .sort((a, b) => {
        if (a.name === '未知' && b.name !== '未知') return 1
        if (b.name === '未知' && a.name !== '未知') return -1
        return a.count !== b.count ? b.count - a.count : a.name.localeCompare(b.name)
      })
  }, [interviews])

  const qTitleById = useMemo(() => {
    const m = new Map<string, string>()
    const qs = useLibraryStore.getState().snapshot?.bank.questions ?? []
    for (const q of qs) {
      m.set(q.id, q.title)
      m.set(questionDisplayID(q), q.title)
    }
    return m
  }, [interviews])

  const filtered = useMemo(() => {
    const q = search.trim().toLowerCase()
    return interviews.filter((iv) => {
      if (companyFilter && iv.company !== companyFilter) return false
      if (roundFilter) {
        if (roundFilter === '其他') {
          if (iv.round.includes('一面') || iv.round.includes('二面') || iv.round.includes('三面')) return false
        } else if (!iv.round.includes(roundFilter)) {
          return false
        }
      }
      if (!q) return true
      const title = externalInterviewDisplayTitle(iv)
      const linkedTitles = iv.linkedQuestionIds.map((id) => qTitleById.get(id) ?? '').join(' ')
      const hay = `${title} ${iv.name} ${iv.company} ${iv.role} ${iv.round} ${iv.searchText} ${iv.linkedQuestionIds.join(' ')} ${linkedTitles}`.toLowerCase()
      return hay.includes(q)
    })
  }, [interviews, companyFilter, roundFilter, search, qTitleById])

  const pickRandom = () => {
    if (filtered.length === 0) return
    const chosen = filtered[Math.floor(Math.random() * filtered.length)]
    openTab({ kind: 'externalInterview', id: chosen.id })
  }

  return (
    <div className="flex h-full flex-col bg-dq-canvas">
      <div className="flex items-center gap-2 border-b border-dq-line px-3.5 py-2.5">
        <span className="text-[13px] font-semibold text-dq-ink">外部面经</span>
        <span className="dq-tabular text-[11px] text-dq-secondary">{filtered.length} 场</span>
        <div className="flex-1" />
        <DQButton
          disabled={filtered.length === 0}
          icon={<Shuffle className="h-3 w-3" />}
          onClick={pickRandom}
          title="从当前筛选结果中随机抽取一场真实面经"
        >
          随机抽场
        </DQButton>
        {onCollapse && (
          <DQIconButton onClick={onCollapse} title="收起面经列表">
            <CollapseIcon className="size-3" />
          </DQIconButton>
        )}
      </div>

      {/* Company & Round Pickers matching LibraryListPane company picker style */}
      <div className="flex flex-wrap items-center gap-1.5 border-b border-dq-line px-3 py-2">
        <div className="relative shrink-0" onClick={(e) => e.stopPropagation()}>
          <DQIconButton
            active={!!companyFilter}
            onClick={() => {
              setRoundPickerOpen(false)
              setCompanyPickerOpen((v) => !v)
            }}
          >
            <Building2 className="h-3 w-3" />
            <span>{companyFilter || '选择公司'}</span>
            <ChevronDown className="h-2.5 w-2.5" />
          </DQIconButton>
          {companyPickerOpen && (
            <div className="absolute left-0 top-full z-40 mt-1 max-h-[280px] w-52 overflow-y-auto rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] shadow-xl">
              <button
                type="button"
                onClick={() => {
                  setCompanyPickerOpen(false)
                  setCompanyFilter('')
                }}
                className={`flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer ${
                  !companyFilter ? 'font-semibold text-dq-accent' : 'text-dq-ink'
                }`}
              >
                全部公司（{interviews.length}）
              </button>
              {companies.length > 0 && <div className="my-1 h-px bg-dq-line" />}
              {companies.slice(0, 40).map((c) => (
                <button
                  key={c.name}
                  type="button"
                  onClick={() => {
                    setCompanyPickerOpen(false)
                    setCompanyFilter(c.name)
                  }}
                  className={`flex w-full items-center justify-between gap-2 rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer ${
                    companyFilter === c.name ? 'font-semibold text-dq-accent' : 'text-dq-ink'
                  }`}
                >
                  <span className="truncate">{c.name}</span>
                  <span className="dq-tabular shrink-0 text-[10.5px] text-dq-secondary">{c.count}场</span>
                </button>
              ))}
            </div>
          )}
        </div>

        <div className="relative shrink-0" onClick={(e) => e.stopPropagation()}>
          <DQIconButton
            active={!!roundFilter}
            onClick={() => {
              setCompanyPickerOpen(false)
              setRoundPickerOpen((v) => !v)
            }}
          >
            <span>{roundFilter || '全部轮次'}</span>
            <ChevronDown className="h-2.5 w-2.5" />
          </DQIconButton>
          {roundPickerOpen && (
            <div className="absolute left-0 top-full z-40 mt-1 w-32 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] shadow-xl">
              {['', '一面', '二面', '三面', '其他'].map((r) => (
                <button
                  key={r || 'all'}
                  type="button"
                  onClick={() => {
                    setRoundPickerOpen(false)
                    setRoundFilter(r)
                  }}
                  className={`flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer ${
                    roundFilter === r ? 'font-semibold text-dq-accent' : 'text-dq-ink'
                  }`}
                >
                  {r || '全部轮次'}
                </button>
              ))}
            </div>
          )}
        </div>

        {(companyFilter || roundFilter) && (
          <button
            type="button"
            onClick={() => {
              setCompanyFilter('')
              setRoundFilter('')
            }}
            className="ml-auto cursor-pointer text-[11px] text-dq-secondary hover:text-dq-accent"
          >
            重置
          </button>
        )}
      </div>

      {filtered.length === 0 ? (
        <div className="flex flex-1 flex-col items-center justify-center gap-2 px-6 text-center">
          <FileSearch className="h-7 w-7 text-dq-secondary/70" />
          <div className="text-[14px] font-medium text-dq-ink">
            {!loaded ? '正在加载外部面经…' : interviews.length === 0 ? '还没有外部面经' : '没有匹配的场次'}
          </div>
          <div className="text-[12px] text-dq-secondary">
            {interviews.length === 0
              ? '通过「导入面经」录入真实面经后，可在此完整阅读自测或一键开考。'
              : '调整公司/轮次筛选条件或搜索词试试。'}
          </div>
        </div>
      ) : (
        <div className="min-h-0 flex-1 overflow-y-auto p-2.5 space-y-1.5">
          {filtered.map((item) => {
            const activeLinked = item.linkedQuestionIds.filter((qid) => questionsById.has(qid)).length
            return (
              <ExternalInterviewRow
                key={item.id}
                item={item}
                linkedCount={activeLinked}
                active={selectedId === item.id}
                onSelect={() => openTab({ kind: 'externalInterview', id: item.id })}
                onOpenNewTab={() => openTab({ kind: 'externalInterview', id: item.id }, { newTab: true })}
              />
            )
          })}
        </div>
      )}
    </div>
  )
}

function ExternalInterviewRow({
  item,
  linkedCount,
  active,
  onSelect,
  onOpenNewTab,
}: {
  item: ExternalInterviewSummary
  linkedCount: number
  active: boolean
  onSelect: () => void
  onOpenNewTab: () => void
}) {
  return (
    <div
      role="button"
      tabIndex={0}
      onClick={onSelect}
      onDoubleClick={onOpenNewTab}
      onKeyDown={(e) => {
        if (e.key === 'Enter' || e.key === ' ') {
          e.preventDefault()
          onSelect()
        }
      }}
      title="单击切换 · 双击在新标签页打开"
      className={[
        'cursor-pointer rounded-[8px] border px-2.5 py-2 transition-colors',
        active
          ? 'border-dq-accent/30 bg-dq-soft'
          : 'border-dq-line/60 bg-dq-surface/60 hover:bg-dq-hover',
      ].join(' ')}
    >
      <div className="flex items-center gap-2">
        <div
          className={[
            'min-w-0 flex-1 truncate text-[13px]',
            active ? 'font-semibold text-dq-accent' : 'font-medium text-dq-ink',
          ].join(' ')}
        >
          {externalInterviewDisplayTitle(item)}
        </div>
        <span
          className={[
            'dq-tabular shrink-0 text-[11px]',
            (item.practiceCount ?? 0) > 0
              ? 'font-medium text-dq-accent'
              : 'text-dq-secondary/75',
          ].join(' ')}
        >
          已练 {item.practiceCount ?? 0} 次
        </span>
      </div>
      <div className="mt-1 flex items-center gap-2 text-[11px] text-dq-secondary">
        <span className="flex-1 truncate">{externalInterviewSubtitle(item)}</span>
        <span className="dq-tabular shrink-0">{linkedCount > 0 ? `${linkedCount} 题关联` : '原文'}</span>
      </div>
    </div>
  )
}

export function ExternalInterviewDetailColumn({
  interviewId,
  onCollapse,
}: {
  interviewId: string
  onCollapse?: () => void
}) {
  const snapshot = useLibraryStore((s) => s.snapshot)
  const detail = useLibraryStore((s) => s.externalInterviewDetails[interviewId] ?? null)
  const loadDetail = useLibraryStore((s) => s.loadExternalInterviewDetail)
  const adjustPracticeCount = useLibraryStore((s) => s.adjustExternalInterviewPracticeCount)
  const focusDetail = useLibraryStore((s) => s.focusDetail)
  const setFocusDetail = useLibraryStore((s) => s.setFocusDetail)
  const openTab = useLibraryStore((s) => s.openTab)

  const [loading, setLoading] = useState(!detail)
  const [expandedIds, setExpandedIds] = useState<Set<string>>(() => new Set())
  const [copiedRaw, setCopiedRaw] = useState(false)
  const scrollRef = useRef<HTMLDivElement>(null)
  const tabKey = detailTabKey({ kind: 'externalInterview', id: interviewId })
  const detailReady = Boolean(detail)

  useEffect(() => {
    setExpandedIds(new Set())
    setCopiedRaw(false)
    if (detail) {
      setLoading(false)
      return
    }
    let cancelled = false
    setLoading(true)
    void loadDetail(interviewId).finally(() => {
      if (!cancelled) setLoading(false)
    })
    return () => {
      cancelled = true
    }
  }, [interviewId, detail, loadDetail])

  useEffect(() => {
    if (!detailReady) return
    const saved = useLibraryStore.getState().tabScrollPositions[tabKey]
    if (typeof saved === 'number' && saved > 0) {
      requestAnimationFrame(() => {
        if (scrollRef.current) scrollRef.current.scrollTop = saved
      })
    }
  }, [tabKey, detailReady])

  const questionsById = useMemo(
    () => new Map((snapshot?.bank.questions ?? []).map((q) => [q.id, q])),
    [snapshot?.bank.questions],
  )

  const handleStartExam = (iv: ExternalInterviewDetail) => {
    useInterviewStore.getState().setModal({ kind: 'freeSetup', preselectedExternalInterview: iv })
    useInterviewStore.getState().setMainTab('practice')
    useAppStore.getState().setRoute({ kind: 'interview' })
  }

  if (loading && !detail) {
    return (
      <div className="flex h-full items-center justify-center text-[12.5px] text-dq-secondary">
        正在加载场次详情…
      </div>
    )
  }

  if (!detail) {
    return (
      <div className="flex h-full flex-col items-center justify-center gap-2 px-6 text-center text-dq-secondary">
        <FileSearch className="h-8 w-8" />
        <span className="text-[15px] font-semibold text-dq-ink">选择一场外部面经</span>
        <span className="text-[12px]">完整阅读真实面经原文并在下方按需展开关联题库参考，或一键开考。</span>
      </div>
    )
  }

  const linkedQuestions = detail.linkedQuestionIds
    .map((qid) => questionsById.get(qid))
    .filter((q): q is BankQuestion => !!q && q.status?.toLowerCase() !== 'deprecated')
  const allExpanded = linkedQuestions.length > 0 && linkedQuestions.every((q) => expandedIds.has(q.id))

  return (
    <div
      ref={scrollRef}
      onScroll={(e) => useLibraryStore.getState().setTabScrollPosition(tabKey, e.currentTarget.scrollTop)}
      className="h-full overflow-y-auto bg-dq-canvas p-5 space-y-4"
    >
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0 flex-1 space-y-2.5">
          <h2 className="text-[20px] font-semibold leading-snug text-dq-ink">
            {externalInterviewDisplayTitle(detail)}
          </h2>
          <div className="flex flex-wrap items-center gap-1.5 text-[11px]">
            {detail.company && detail.company !== '未知' && (
              <span className="inline-flex items-center gap-1 rounded-full border border-dq-line bg-dq-surface px-2 py-0.5 text-dq-secondary">
                <Building2 className="h-3 w-3" /> {detail.company}
              </span>
            )}
            {detail.interviewDate && !detail.interviewDate.startsWith('未知') && (
              <span className="inline-flex items-center gap-1 rounded-full border border-dq-line bg-dq-surface px-2 py-0.5 text-dq-secondary">
                <Calendar className="h-3 w-3" /> {detail.interviewDate}
              </span>
            )}
            {detail.round && (
              <span className="inline-flex items-center gap-1 rounded-full border border-dq-line bg-dq-surface px-2 py-0.5 text-dq-secondary">
                <Flag className="h-3 w-3" /> {detail.round}
              </span>
            )}
            {linkedQuestions.length > 0 && (
              <span className="dq-tabular inline-flex items-center gap-1 rounded-full border border-dq-line bg-dq-surface px-2 py-0.5 text-dq-secondary">
                <BookOpen className="h-3 w-3" /> 关联 {linkedQuestions.length} 道题库题
              </span>
            )}
          </div>
        </div>

        <div className="flex shrink-0 items-start gap-2">
          <DQButton
            disabled={!detail.rawText}
            icon={copiedRaw ? <Check className="h-3.5 w-3.5 text-dq-success" /> : <Copy className="h-3.5 w-3.5" />}
            onClick={async () => {
              if (await copyText(detail.rawText, '已复制面经原文')) {
                setCopiedRaw(true)
                window.setTimeout(() => setCopiedRaw(false), 1800)
              }
            }}
          >
            {copiedRaw ? '已复制原文' : '复制原文'}
          </DQButton>

          <div className="inline-flex shrink-0 flex-col items-stretch gap-1.5">
            <DQButton
              icon={<Play className="h-3.5 w-3.5" />}
              onClick={() => handleStartExam(detail)}
              title="把这场完整真实面经载入自由 AI / 外部 AI 模拟面试"
            >
              用这场面经开考
            </DQButton>
            {(() => {
              const practiceCount = detail.practiceCount ?? 0
              if (practiceCount === 0) {
                return (
                  <DQButton
                    onClick={() => void adjustPracticeCount(detail.id, 1)}
                    title="累计练习次数（用这场面经开考会自动 +1，点击手动 +1）"
                    className="dq-tabular"
                  >
                    <span>已练 0 次</span>
                    <Plus className="h-3.5 w-3.5" />
                  </DQButton>
                )
              }
              return (
                <div
                  title="累计练习次数（用这场面经开考会自动 +1，也可手动增减）"
                  className="dq-tabular inline-flex items-center overflow-hidden rounded-[8px] border border-dq-line bg-dq-surface text-[13px] font-medium leading-[1.25] shadow-[var(--dq-card-shadow)] select-none"
                >
                  <button
                    type="button"
                    aria-label="练习次数减一"
                    title="练习次数 -1"
                    onClick={() => void adjustPracticeCount(detail.id, -1)}
                    className="inline-flex h-full cursor-pointer items-center justify-center px-2 py-[6px] text-dq-secondary transition-colors hover:bg-dq-hover hover:text-dq-ink"
                  >
                    <Minus className="h-3.5 w-3.5" />
                  </button>
                  <button
                    type="button"
                    aria-label="练习次数加一"
                    title="练习次数 +1"
                    onClick={() => void adjustPracticeCount(detail.id, 1)}
                    className="inline-flex flex-1 cursor-pointer items-center justify-center gap-1.5 py-[6px] pr-2.5 text-dq-accent transition-colors hover:bg-dq-hover"
                  >
                    <span>已练 {practiceCount} 次</span>
                    <Plus className="h-3.5 w-3.5" />
                  </button>
                </div>
              )
            })()}
          </div>

          <DQIconButton
            onClick={() => setFocusDetail(!focusDetail)}
            title={focusDetail ? '还原三栏视图' : '宽屏专注查看'}
          >
            {focusDetail ? <Minimize2 className="h-3.5 w-3.5" /> : <Maximize2 className="h-3.5 w-3.5" />}
          </DQIconButton>
          {onCollapse && !focusDetail && (
            <DQIconButton onClick={onCollapse} title="收起详情栏">
              <CollapseIcon className="size-3" />
            </DQIconButton>
          )}
        </div>
      </div>

      {/* Complete verbatim raw interview text */}
      <DQCard radius={10} className="p-4">
        {detail.rawText ? (
          <MarkdownRenderer markdown={detail.rawText} />
        ) : (
          <div className="py-10 text-center text-[12.5px] text-dq-secondary">
            暂无原文内容（{detail.rawFile || '未关联原文文件'}）
          </div>
        )}
      </DQCard>

      {/* Collapsible verified bank reference answers */}
      {linkedQuestions.length > 0 && (
        <div className="space-y-2.5">
          <div className="flex flex-wrap items-center gap-2">
            <span className="text-[13.5px] font-semibold text-dq-ink">本场关联题库参考</span>
            <span className="dq-tabular text-[11.5px] text-dq-secondary">{linkedQuestions.length} 题</span>
            <div className="flex-1" />
            <DQButton
              onClick={() =>
                setExpandedIds(allExpanded ? new Set() : new Set(linkedQuestions.map((q) => q.id)))
              }
            >
              {allExpanded ? '全部收起答案' : '全部展开答案'}
            </DQButton>
          </div>

          {linkedQuestions.map((q, idx) => (
            <LinkedBankQuestionCard
              key={q.id}
              q={q}
              index={idx + 1}
              expanded={expandedIds.has(q.id)}
              onToggle={() =>
                setExpandedIds((prev) => {
                  const next = new Set(prev)
                  if (next.has(q.id)) next.delete(q.id)
                  else next.add(q.id)
                  return next
                })
              }
              onJump={() => openTab({ kind: 'question', id: q.id }, { newTab: true })}
            />
          ))}
        </div>
      )}
    </div>
  )
}

function LinkedBankQuestionCard({
  q,
  index,
  expanded,
  onToggle,
  onJump,
}: {
  q: BankQuestion
  index: number
  expanded: boolean
  onToggle: () => void
  onJump: () => void
}) {
  const [showAllFollowups, setShowAllFollowups] = useState(false)
  const followups = questionFollowups(q)
  const visibleFollowups = showAllFollowups ? followups : followups.slice(0, 4)
  return (
    <DQCard radius={10} className="space-y-2 px-3.5 py-2.5">
      <div className="flex items-center gap-2">
        <button
          type="button"
          onClick={onToggle}
          className="flex min-w-0 flex-1 cursor-pointer items-center gap-1.5 text-left"
        >
          {expanded ? (
            <ChevronDown className="h-3.5 w-3.5 shrink-0 text-dq-secondary" />
          ) : (
            <ChevronRight className="h-3.5 w-3.5 shrink-0 text-dq-secondary" />
          )}
          <span className="dq-tabular shrink-0 text-[12px] font-semibold text-dq-secondary">{index}.</span>
          <span className="shrink-0 rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-semibold text-dq-accent">
            {questionDisplayID(q)}
          </span>
          <span className={`min-w-0 flex-1 text-[13px] font-medium text-dq-ink ${expanded ? '' : 'truncate'}`}>
            {q.title}
          </span>
        </button>
        <button
          type="button"
          onClick={onJump}
          title="在新标签页打开完整题卡"
          className="inline-flex shrink-0 cursor-pointer items-center gap-0.5 text-[11px] text-dq-secondary hover:text-dq-accent"
        >
          题卡 <ExternalLink className="h-2.5 w-2.5" />
        </button>
      </div>

      {expanded && (
        <div className="space-y-2.5 border-t border-dq-line pt-2.5">
          {q.memorization_answer?.trim() && (
            <div className="space-y-1 rounded-[8px] bg-dq-soft/45 p-2.5">
              <div className="text-[10.5px] font-semibold text-dq-accent">口述速答</div>
              <MarkdownRenderer markdown={q.memorization_answer} />
            </div>
          )}
          {q.answer?.trim() && <MarkdownRenderer markdown={q.answer} />}
          {followups.length > 0 && (
            <div className="space-y-1.5 pt-1">
              <div className="flex items-center justify-between gap-2">
                <div className="text-[11px] font-semibold text-dq-secondary">常见追问（{followups.length}）</div>
                {followups.length > 4 && (
                  <button
                    type="button"
                    onClick={() => setShowAllFollowups((v) => !v)}
                    className="text-[11px] font-medium text-dq-accent hover:underline cursor-pointer"
                  >
                    {showAllFollowups ? '收起' : `展开全部 ${followups.length} 条`}
                  </button>
                )}
              </div>
              {visibleFollowups.map((fu, i) => (
                <div key={i} className="space-y-1 text-[12px]">
                  <div className="font-medium text-dq-ink">• {fu.q}</div>
                  {fu.a && <MarkdownRenderer markdown={fu.a} />}
                </div>
              ))}
            </div>
          )}
        </div>
      )}
    </DQCard>
  )
}
