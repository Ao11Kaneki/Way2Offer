import { CollapseIcon, PersonalInterviewIcon } from '@/components/dq/NavigationIcons'
import { useEffect, useMemo, useRef, useState } from 'react'
import {
  ArrowRight,
  Bookmark,
  FileSearch,
  Check,
  ChevronDown,
  ChevronRight,
  Copy,
  ExternalLink,
  Link2,
  Maximize2,
  Minimize2,
  MoreHorizontal,
  Pencil,
  Plus,
  RefreshCw,
  Sparkles,
  Tag,
  Trash2,
  X,
} from 'lucide-react'
import { AnswerEvaluationBlock } from '@/components/AnswerEvaluationBlock'
import { DQButton, DQCard, DQIconButton, DQInput, DQTextarea } from '@/components/dq'
import { copyText } from '@/features/interview/interviewExport'
import { libraryApi } from '@/lib/libraryApi'
import {
  extractImageFilesFromClipboard,
  extractImageFilesFromDrop,
  insertMarkdownAtSelection,
} from '@/lib/markdownImagePaste'
import {
  eligiblePreviousPersonalInterviews,
  followupFrequencyLabel,
  followupPersonalSeenCount,
  isNonTechnicalPersonalItem,
  personalInterviewChain,
  personalInterviewDate,
  personalInterviewTitle,
  resolvedPersonalCategories,
  personalItemFollowups,
  personalItemFollowupsEditable,
  personalItemLinkedIds,
  questionDisplayID,
  questionFollowups,
  type BankQuestion,
  type PersonalInterview,
  type PersonalInterviewItem,
} from '@/lib/libraryTypes'
import { jdDisplayTitle } from '@/lib/interviewTypes'
import { useInterviewStore } from '@/stores/useInterviewStore'
import { detailTabKey, useLibraryStore } from '@/stores/useLibraryStore'
import { AlgorithmNotesSection } from './AlgorithmNotesSection'
import { MarkdownRenderer } from './MarkdownRenderer'
import { PersonalQuestionLinkDialog } from './PersonalQuestionLinkDialog'

function resultBadgeStyle(result?: string) {
  if (result === '通过') {
    return { color: 'var(--dq-success)', bg: 'color-mix(in srgb, var(--dq-success) 13%, transparent)' }
  }
  if (result === '未通过') {
    return { color: 'var(--dq-danger)', bg: 'color-mix(in srgb, var(--dq-danger) 13%, transparent)' }
  }
  return { color: 'var(--dq-warning)', bg: 'color-mix(in srgb, var(--dq-warning) 13%, transparent)' }
}

export function PersonalInterviewListColumn({ onCollapse }: { onCollapse: () => void }) {
  const snapshot = useLibraryStore((s) => s.snapshot)
  const search = useLibraryStore((s) => s.search)
  const activeTabKey = useLibraryStore((s) => s.activeTabKey)
  const openTab = useLibraryStore((s) => s.openTab)
  const setModal = useLibraryStore((s) => s.setModal)
  const run = useLibraryStore((s) => s.run)

  const [categoryFilter, setCategoryFilter] = useState('')
  const [companyFilter, setCompanyFilter] = useState('')
  const [resultFilter, setResultFilter] = useState('')
  const [addingCat, setAddingCat] = useState(false)
  const [newCatDraft, setNewCatDraft] = useState('')
  const [catMenu, setCatMenu] = useState<string | null>(null)

  const UNCAT = '__uncategorized__'
  const rawInterviews = snapshot?.bank.personal_interviews ?? []
  const categories = useMemo(() => resolvedPersonalCategories(snapshot?.bank), [snapshot?.bank])
  const uncategorizedCount = useMemo(
    () => rawInterviews.filter((pi) => !(pi.category ?? '').trim()).length,
    [rawInterviews],
  )
  const matchesCat = (pi: PersonalInterview) => {
    if (!categoryFilter) return true
    const cat = (pi.category ?? '').trim()
    return categoryFilter === UNCAT ? !cat : cat === categoryFilter
  }
  const companies = useMemo(() => {
    const s = new Set<string>()
    for (const pi of rawInterviews) {
      if (!matchesCat(pi)) continue
      if (pi.company?.trim()) s.add(pi.company.trim())
    }
    return Array.from(s).sort()
  }, [rawInterviews, categoryFilter])

  const commitAddCat = async () => {
    const clean = newCatDraft.trim()
    if (!clean) return
    const next = categories.includes(clean) ? categories : [...categories, clean]
    const ok = await run(
      () => libraryApi.updatePersonalInterviewCategories({ categories: next }),
      `已新建分类「${clean}」`,
    )
    if (ok) {
      setCategoryFilter(clean)
      setNewCatDraft('')
      setAddingCat(false)
    }
  }

  const list = useMemo(() => {
    const qMap = new Map((snapshot?.bank.questions ?? []).map((q) => [q.id, q]))
    const needle = search.trim().toLowerCase()
    const filtered = rawInterviews.filter((pi) => {
      if (!matchesCat(pi)) return false
      if (companyFilter && (pi.company?.trim() ?? '') !== companyFilter) return false
      if (resultFilter && (pi.result?.trim() || '待结果') !== resultFilter) return false
      if (!needle) return true
      const fields = [
        pi.company ?? '',
        pi.category ?? '',
        pi.role ?? '',
        pi.round ?? '',
        personalInterviewDate(pi),
        pi.result ?? '',
        pi.notes ?? '',
        pi.source_name ?? '',
        ...(pi.items ?? []).flatMap((it) => {
          const linked = personalItemLinkedIds(it)
            .map((id) => qMap.get(id))
            .filter((q): q is BankQuestion => Boolean(q))
          const fups = personalItemFollowups(it)
          return [
            it.raw_question ?? '',
            ...fups.flatMap((f) => [f.q, f.a ?? '']),
            it.note ?? '',
            ...linked.flatMap((q) => [q.id, questionDisplayID(q), q.title]),
          ]
        }),
      ]
      return fields.some((s) => s.toLowerCase().includes(needle))
    })
    return [...filtered].sort((a, b) => {
      const ka = `${personalInterviewDate(a) || '0000-00-00'}|${a.created_at ?? ''}|${a.id}`
      const kb = `${personalInterviewDate(b) || '0000-00-00'}|${b.created_at ?? ''}|${b.id}`
      return kb.localeCompare(ka)
    })
  }, [rawInterviews, snapshot?.bank.questions, search, categoryFilter, companyFilter, resultFilter])

  return (
    <div className="flex h-full flex-col bg-dq-canvas/60">
      <div className="space-y-1.5 border-b border-dq-line bg-dq-canvas px-3 py-2">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex items-baseline gap-1.5 whitespace-nowrap">
            <h2 className="text-[13px] font-semibold text-dq-ink">个人面经</h2>
            <span className="dq-tabular text-[11px] text-dq-secondary">{list.length} 场</span>
          </div>
          <div className="flex items-center gap-1">
            <DQButton
              icon={<Plus className="h-3.5 w-3.5" />}
              onClick={() => setModal({ kind: 'newPersonalInterview' })}
              className="!px-2.5 !py-1 !text-[12px]"
            >
              导入面经
            </DQButton>
            <DQIconButton onClick={onCollapse} title="折叠面经列表">
              <CollapseIcon className="size-3" />
            </DQIconButton>
          </div>
        </div>
        <div className="space-y-1.5">
          <div className="flex items-center gap-1 overflow-x-auto pb-0.5 [scrollbar-width:none]">
            <button
              type="button"
              onClick={() => setCategoryFilter('')}
              className={`shrink-0 inline-flex items-center gap-1 rounded-full border px-2.5 py-0.5 text-[11px] font-medium transition-colors cursor-pointer ${
                !categoryFilter
                  ? 'border-dq-accent/45 bg-dq-soft text-dq-accent font-semibold'
                  : 'border-dq-line bg-dq-surface text-dq-ink hover:bg-dq-hover'
              }`}
            >
              <span>全部</span>
              <span className="dq-tabular text-[10px] opacity-80">{rawInterviews.length}</span>
            </button>
            {categories.map((cat) => {
              const cnt = rawInterviews.filter((p) => (p.category ?? '').trim() === cat).length
              const active = categoryFilter === cat
              return (
                <button
                  key={cat}
                  type="button"
                  onClick={() => setCategoryFilter(active ? '' : cat)}
                  onContextMenu={(e) => {
                    e.preventDefault()
                    setCatMenu(catMenu === cat ? null : cat)
                  }}
                  title="点击筛选 · 右键可重命名或删除该分类"
                  className={`shrink-0 inline-flex items-center gap-1 rounded-full border px-2.5 py-0.5 text-[11px] font-medium transition-colors cursor-pointer ${
                    active
                      ? 'border-dq-accent/45 bg-dq-soft text-dq-accent font-semibold'
                      : 'border-dq-line bg-dq-surface text-dq-ink hover:bg-dq-hover'
                  }`}
                >
                  <span>{cat}</span>
                  {cnt > 0 && <span className="dq-tabular text-[10px] opacity-80">{cnt}</span>}
                </button>
              )
            })}
            {uncategorizedCount > 0 && (
              <button
                type="button"
                onClick={() => setCategoryFilter(categoryFilter === UNCAT ? '' : UNCAT)}
                className={`shrink-0 inline-flex items-center gap-1 rounded-full border px-2.5 py-0.5 text-[11px] font-medium transition-colors cursor-pointer ${
                  categoryFilter === UNCAT
                    ? 'border-dq-accent/45 bg-dq-soft text-dq-accent font-semibold'
                    : 'border-dq-line bg-dq-surface text-dq-secondary hover:bg-dq-hover'
                }`}
              >
                <span>未分类</span>
                <span className="dq-tabular text-[10px] opacity-80">{uncategorizedCount}</span>
              </button>
            )}
            <button
              type="button"
              title="新建分类（如：日常实习、暑期实习、秋招；右键分类胶囊可重命名或删除）"
              onClick={() => {
                setAddingCat((v) => !v)
                setCatMenu(null)
              }}
              className="shrink-0 inline-flex h-[22px] w-[22px] items-center justify-center rounded-full border border-dq-line bg-dq-surface text-dq-secondary hover:border-dq-accent/40 hover:text-dq-accent cursor-pointer"
            >
              <Plus className="h-3 w-3" />
            </button>
          </div>
          {addingCat && (
            <div className="flex items-center gap-1.5">
              <DQInput
                value={newCatDraft}
                onChange={(e) => setNewCatDraft(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === 'Enter') void commitAddCat()
                  if (e.key === 'Escape') {
                    setAddingCat(false)
                    setNewCatDraft('')
                  }
                }}
                placeholder="新分类名，如：秋招提前批"
                className="!py-1 text-[11.5px]"
                autoFocus
              />
              <DQButton prominent className="!px-2 !py-1 !text-[11px] shrink-0" onClick={() => void commitAddCat()}>
                创建
              </DQButton>
            </div>
          )}
          {catMenu && (
            <div className="flex items-center justify-between gap-2 rounded-[8px] border border-dq-line bg-dq-surface px-2.5 py-1.5 text-[11.5px]">
              <span className="truncate font-medium text-dq-ink">分类「{catMenu}」</span>
              <div className="flex shrink-0 items-center gap-2">
                <button
                  type="button"
                  onClick={() => {
                    const target = catMenu
                    const nextName = window.prompt(`重命名分类「${target}」：`, target)?.trim()
                    setCatMenu(null)
                    if (!nextName || nextName === target) return
                    if (categoryFilter === target) setCategoryFilter(nextName)
                    void run(
                      () => libraryApi.updatePersonalInterviewCategories({ rename: { from: target, to: nextName } }),
                      `已重命名为「${nextName}」`,
                    )
                  }}
                  className="text-dq-accent hover:underline cursor-pointer"
                >
                  重命名
                </button>
                <button
                  type="button"
                  onClick={() => {
                    const target = catMenu
                    setCatMenu(null)
                    if (!window.confirm(`确定删除分类「${target}」？原分类下的面经将保留为未分类。`)) return
                    if (categoryFilter === target) setCategoryFilter('')
                    void run(
                      () => libraryApi.updatePersonalInterviewCategories({ delete: target }),
                      `已删除分类「${target}」`,
                    )
                  }}
                  className="text-dq-danger hover:underline cursor-pointer"
                >
                  删除
                </button>
                <button
                  type="button"
                  onClick={() => setCatMenu(null)}
                  className="text-dq-secondary hover:text-dq-ink cursor-pointer"
                >
                  <X className="h-3 w-3" />
                </button>
              </div>
            </div>
          )}
        </div>
        {rawInterviews.length > 0 && (
          <div className="flex items-center gap-1.5">
            <select
              aria-label="按公司筛选个人面经"
              value={companyFilter}
              onChange={(e) => setCompanyFilter(e.target.value)}
              className="min-w-0 flex-1 rounded-[7px] border border-dq-line bg-dq-surface px-2 py-1 text-[11.5px] text-dq-ink outline-none"
            >
              <option value="">全部公司</option>
              {companies.map((c) => (
                <option key={c} value={c}>
                  {c}
                </option>
              ))}
            </select>
            <select
              aria-label="按结果筛选个人面经"
              value={resultFilter}
              onChange={(e) => setResultFilter(e.target.value)}
              className="w-[84px] shrink-0 rounded-[7px] border border-dq-line bg-dq-surface px-2 py-1 text-[11.5px] text-dq-ink outline-none"
            >
              <option value="">全部结果</option>
              {['待结果', '通过', '挂', 'Offer'].map((r) => (
                <option key={r} value={r}>
                  {r}
                </option>
              ))}
            </select>
          </div>
        )}
      </div>

      <div className="min-h-0 flex-1 overflow-y-auto p-2.5 space-y-1.5">
        {list.length === 0 ? (
          <div className="flex h-full flex-col items-center text-center text-[12px] text-dq-secondary">
            <div className="flex flex-1 flex-col items-center justify-center gap-2">
              <PersonalInterviewIcon className="size-8" />
              <strong className="text-[16px] text-dq-ink">
                {snapshot?.bank.personal_interviews?.length ? '没有匹配的场次' : '还没有个人面经'}
              </strong>
            </div>
            <DQButton prominent onClick={() => setModal({ kind: 'newPersonalInterview' })}>
              导入个人面经
            </DQButton>
          </div>
        ) : (
          list.map((pi) => {
            const selected = activeTabKey === detailTabKey({ kind: 'personalInterview', id: pi.id })
            const rs = resultBadgeStyle(pi.result)
            const catPrefix = !categoryFilter && pi.category?.trim() ? pi.category.trim() : ''
            const sub = [catPrefix, pi.role, personalInterviewDate(pi)].filter(Boolean).join(' · ')
            return (
              <div
                key={pi.id}
                onClick={() => openTab({ kind: 'personalInterview', id: pi.id })}
                onDoubleClick={() => openTab({ kind: 'personalInterview', id: pi.id }, { newTab: true })}
                title="单击切换 · 双击在新标签页打开"
                className={[
                  'rounded-[8px] border px-2.5 py-2 transition-colors cursor-pointer select-none',
                  selected
                    ? 'border-dq-accent bg-dq-accent-fill text-white'
                    : 'border-dq-line bg-dq-surface text-dq-ink hover:bg-dq-hover',
                ].join(' ')}
              >
                <div className="flex items-center justify-between gap-2">
                  <span className="truncate text-[13px] font-semibold">
                    {personalInterviewTitle(pi)}
                  </span>
                  <div className="flex shrink-0 items-center gap-1">
                    {pi.project_review_status === 'pending' && (
                      <span
                        className="rounded-full px-1.5 py-0.5 text-[10px] font-medium"
                        style={
                          selected
                            ? { backgroundColor: 'rgba(255,255,255,0.22)', color: '#fff' }
                            : {
                                backgroundColor: 'color-mix(in srgb, var(--dq-warning) 16%, transparent)',
                                color: 'var(--dq-warning)',
                              }
                        }
                      >
                        待标项目
                      </span>
                    )}
                    <span
                      className="rounded-full px-2 py-0.5 text-[10px] font-medium"
                      style={
                        selected
                          ? { backgroundColor: 'rgba(255,255,255,0.2)', color: '#fff' }
                          : { backgroundColor: rs.bg, color: rs.color }
                      }
                    >
                      {pi.result || '待结果'}
                    </span>
                  </div>
                </div>
                <div
                  className={`mt-1 flex items-center justify-between text-[11px] ${
                    selected ? 'text-white/80' : 'text-dq-secondary'
                  }`}
                >
                  <span className="truncate">{sub || '—'}</span>
                  <span className="dq-tabular shrink-0">
                    {(pi.items ?? []).length > 0 ? `${(pi.items ?? []).length} 题` : '仅记录'}
                  </span>
                </div>
              </div>
            )
          })
        )}
      </div>
    </div>
  )
}

export function PersonalInterviewDetailColumn({
  interviewId,
  onCollapse,
}: {
  interviewId?: string
  onCollapse: () => void
}) {
  const snapshot = useLibraryStore((s) => s.snapshot)
  const selectedId = useLibraryStore((s) => s.selectedPersonalInterviewId)
  const focusDetail = useLibraryStore((s) => s.focusDetail)
  const setFocusDetail = useLibraryStore((s) => s.setFocusDetail)
  const openTab = useLibraryStore((s) => s.openTab)
  const closeTab = useLibraryStore((s) => s.closeTab)
  const setModal = useLibraryStore((s) => s.setModal)
  const run = useLibraryStore((s) => s.run)
  const interviewOverview = useInterviewStore((s) => s.overview)
  const interviewLoading = useInterviewStore((s) => s.loading)
  const loadInterview = useInterviewStore((s) => s.load)

  useEffect(() => {
    if (!interviewOverview && !interviewLoading) {
      void loadInterview()
    }
  }, [interviewOverview, interviewLoading, loadInterview])

  const jobDescriptions = interviewOverview?.jobDescriptions ?? []

  const allPersonalInterviews = snapshot?.bank.personal_interviews ?? []
  const targetId = interviewId ?? selectedId
  const pi: PersonalInterview | null =
    allPersonalInterviews.find((p) => p.id === targetId) ?? null
  const scrollRef = useRef<HTMLDivElement>(null)
  const tabKey = pi ? detailTabKey({ kind: 'personalInterview', id: pi.id }) : null

  useEffect(() => {
    if (!tabKey) return
    const saved = useLibraryStore.getState().tabScrollPositions[tabKey]
    if (typeof saved === 'number' && saved > 0) {
      requestAnimationFrame(() => {
        if (scrollRef.current) scrollRef.current.scrollTop = saved
      })
    }
  }, [tabKey])

  const [editing, setEditing] = useState(false)
  const [editingItems, setEditingItems] = useState(false)
  const [headerMenuOpen, setHeaderMenuOpen] = useState(false)
  const [draftItems, setDraftItems] = useState<PersonalInterviewItem[]>([])
  const [linkingIdx, setLinkingIdx] = useState<number | null>(null)
  const [openMenuIdx, setOpenMenuIdx] = useState<number | null>(null)
  const [editingNoteIdx, setEditingNoteIdx] = useState<number | null>(null)
  const [noteDraft, setNoteDraft] = useState('')
  const [coveredDraft, setCoveredDraft] = useState('')
  const [missedDraft, setMissedDraft] = useState('')
  const [editingFollowupKey, setEditingFollowupKey] = useState<string | null>(null)
  const [followupAnswerDraft, setFollowupAnswerDraft] = useState('')
  const [generatingNoteAI, setGeneratingNoteAI] = useState(false)
  const [noteNotice, setNoteNotice] = useState<string | null>(null)
  const [noteErr, setNoteErr] = useState<string | null>(null)
  const [rematching, setRematching] = useState(false)
  const [company, setCompany] = useState('')
  const [role, setRole] = useState('')
  const [round, setRound] = useState('')
  const [date, setDate] = useState('')
  const [category, setCategory] = useState('')
  const [result, setResult] = useState('待结果')
  const [jdId, setJdId] = useState('')
  const [previousInterviewId, setPreviousInterviewId] = useState('')
  const [notes, setNotes] = useState('')
  const [rawTextDraft, setRawTextDraft] = useState('')
  const [rawOpen, setRawOpen] = useState(false)
  const [expandedLinked, setExpandedLinked] = useState<Record<string, boolean>>({})

  useEffect(() => {
    setEditing(false)
    setEditingItems(false)
    setHeaderMenuOpen(false)
    setDraftItems([])
    setLinkingIdx(null)
    setOpenMenuIdx(null)
    setEditingNoteIdx(null)
    setNoteDraft('')
    setCoveredDraft('')
    setMissedDraft('')
    setEditingFollowupKey(null)
    setFollowupAnswerDraft('')
    setGeneratingNoteAI(false)
    setNoteNotice(null)
    setNoteErr(null)
    setRawOpen(false)
    setExpandedLinked({})
    if (!pi) return
    setCompany(pi.company ?? '')
    setRole(pi.role ?? '')
    setRound(pi.round ?? '')
    setDate(personalInterviewDate(pi))
    setCategory(pi.category ?? '')
    setResult(pi.result ?? '待结果')
    setJdId(pi.jd_id ?? '')
    setPreviousInterviewId(pi.previous_interview_id ?? '')
    setNotes(pi.notes ?? '')
    setRawTextDraft(pi.raw_text ?? '')
  }, [pi?.id])

  const setDirtyTabKey = useLibraryStore((s) => s.setDirtyTabKey)
  const piTabKey = pi ? `personalInterview:${pi.id}` : ''
  const piDirty = editing || editingItems || editingNoteIdx !== null
  useEffect(() => {
    if (!piTabKey) return
    setDirtyTabKey(piDirty ? piTabKey : null)
    return () => {
      if (useLibraryStore.getState().dirtyTabKey === piTabKey) setDirtyTabKey(null)
    }
  }, [piDirty, piTabKey, setDirtyTabKey])

  if (!snapshot || !pi) {
    return (
      <div className="flex h-full flex-col items-center justify-center gap-2 bg-dq-canvas text-[16px] font-semibold text-dq-ink">
        <FileSearch className="size-8 stroke-[1.4] text-dq-secondary" />
        选择一场个人面经
      </div>
    )
  }

  const qMap = new Map<string, BankQuestion>(snapshot.bank.questions.map((q) => [q.id, q]))
  const projNames = new Map(snapshot.bank.projects.map((p) => [p.id, p.name]))
  const expNames = new Map(snapshot.bank.experiences.map((e) => [e.id, e.name]))
  const memoSet = new Set(snapshot.bank.memorization_bank_ids ?? [])
  const activeItems = editingItems ? draftItems : (pi.items ?? [])
  const nonAlgoIds = Array.from(
    new Set(
      (pi.items ?? [])
        .flatMap((it) => personalItemLinkedIds(it))
        .map((id) => qMap.get(id))
        .filter((q): q is BankQuestion => Boolean(q && q.section !== '算法'))
        .map((q) => q.id),
    ),
  )
  const allBatchMemo = nonAlgoIds.length > 0 && nonAlgoIds.every((id) => memoSet.has(id))
  const rs = resultBadgeStyle(pi.result)

  const categories = resolvedPersonalCategories(snapshot.bank)
  const linkedJD = jobDescriptions.find((j) => j.id === pi.jd_id) ?? null
  const prevCandidates = eligiblePreviousPersonalInterviews(allPersonalInterviews, pi)
  const linkedPrev = allPersonalInterviews.find((p) => p.id === pi.previous_interview_id) ?? null
  const series = personalInterviewChain(allPersonalInterviews, pi.id)

  const saveEdit = async () => {
    const ok = await run(
      () =>
        libraryApi.updatePersonalInterview(pi.id, {
          company,
          role,
          round,
          date,
          category,
          result,
          jdId,
          previousInterviewId,
          notes,
          rawText: rawTextDraft,
        }),
      '已更新面经复盘',
    )
    if (ok) setEditing(false)
  }

  const updateCategory = async (nextCategory: string) => {
    if (nextCategory === '__new__') {
      const created = window.prompt('输入新分类名称（如：日常实习、暑期实习、秋招）：')?.trim()
      if (!created) return
      setCategory(created)
      await run(
        () => libraryApi.updatePersonalInterview(pi.id, { category: created }),
        `已新建并归入分类「${created}」`,
      )
      return
    }
    setCategory(nextCategory)
    await run(
      () => libraryApi.updatePersonalInterview(pi.id, { category: nextCategory }),
      nextCategory ? `已归入分类「${nextCategory}」` : '已移出分类',
    )
  }

  const updateLinkedJD = async (nextJdId: string) => {
    setJdId(nextJdId)
    await run(
      () => libraryApi.updatePersonalInterview(pi.id, { jdId: nextJdId }),
      nextJdId ? '已更新关联岗位 JD' : '已取消关联岗位 JD',
    )
  }

  const updateLinkedPrev = async (nextPrevId: string) => {
    setPreviousInterviewId(nextPrevId)
    await run(
      () => libraryApi.updatePersonalInterview(pi.id, { previousInterviewId: nextPrevId }),
      nextPrevId ? '已串联上一轮面试' : '已取消上一轮面试串联',
    )
  }

  const saveItems = async (nextItems: PersonalInterviewItem[], reviewStatus?: 'pending' | 'confirmed') => {
    const ok = await run(
      () =>
        libraryApi.updatePersonalInterview(pi.id, {
          items: nextItems,
          projectReviewStatus: reviewStatus ?? 'confirmed',
        }),
      '已更新项目标记与题库关联',
    )
    if (ok) {
      setEditingItems(false)
      setDraftItems([])
    }
  }

  const handleRematch = async () => {
    setRematching(true)
    try {
      const res = await libraryApi.rematchPersonalInterview(draftItems)
      setDraftItems(res.items ?? draftItems)
    } finally {
      setRematching(false)
    }
  }

  return (
    <div className="flex h-full flex-col bg-dq-canvas">
      {/* Scrollable Body */}
      <div
        key={pi.id}
        ref={scrollRef}
        onScroll={(e) => {
          if (tabKey) useLibraryStore.getState().setTabScrollPosition(tabKey, e.currentTarget.scrollTop)
        }}
        className="min-h-0 flex-1 overflow-y-auto p-6"
      >
        <div className="mx-auto max-w-[820px] space-y-5">
          <div className="space-y-2.5">
            <div className="flex items-center justify-between gap-3">
              <h1 className="text-[20px] font-semibold text-dq-ink">{personalInterviewTitle(pi)}</h1>
              <div className="flex shrink-0 items-center gap-1.5">
                <DQIconButton
                  active={focusDetail}
                  onClick={() => setFocusDetail(!focusDetail)}
                  title={focusDetail ? '退出专注' : '全宽阅读'}
                >
                  {focusDetail ? <Minimize2 className="h-3.5 w-3.5" /> : <Maximize2 className="h-3.5 w-3.5" />}
                </DQIconButton>
                {!focusDetail && (
                  <DQIconButton onClick={onCollapse} title="折叠详情栏">
                    <CollapseIcon className="size-3" />
                  </DQIconButton>
                )}
                <div className="relative">
                  <button
                    type="button"
                    onClick={() => setHeaderMenuOpen((v) => !v)}
                    className="inline-flex items-center gap-1.5 rounded-[7px] border border-dq-line bg-dq-surface px-2.5 py-1 text-[12px] font-medium text-dq-ink hover:bg-dq-hover cursor-pointer"
                    title="更多操作：整场背诵库、标记项目与关联、编辑复盘、删除"
                  >
                    <MoreHorizontal className="h-3.5 w-3.5" />
                    <span>操作</span>
                  </button>
                  {headerMenuOpen && (
                    <>
                      <div className="fixed inset-0 z-30" onClick={() => setHeaderMenuOpen(false)} />
                      <div className="absolute right-0 top-full z-40 mt-1 w-48 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] shadow-xl">
                        {nonAlgoIds.length > 0 && (
                          <button
                            type="button"
                            onClick={() => {
                              setHeaderMenuOpen(false)
                              void run(
                                () => libraryApi.toggleMemorization(nonAlgoIds, !allBatchMemo),
                                allBatchMemo ? '已移出本场背诵题目' : '已整场加入背诵库',
                              )
                            }}
                            className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                          >
                            <Bookmark className={`h-3.5 w-3.5 text-dq-secondary ${allBatchMemo ? 'fill-current' : ''}`} />
                            <span>{allBatchMemo ? '整场移出背诵库' : '整场加入背诵库'}</span>
                          </button>
                        )}
                        <button
                          type="button"
                          onClick={() => {
                            setHeaderMenuOpen(false)
                            if (editingItems) {
                              setEditingItems(false)
                              setDraftItems([])
                            } else {
                              setDraftItems((pi.items ?? []).map((it) => ({ ...it })))
                              setEditingItems(true)
                            }
                          }}
                          className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                        >
                          <Tag className="h-3.5 w-3.5 text-dq-secondary" />
                          <span>{editingItems ? '退出标记项目与关联' : '标记项目与关联'}</span>
                        </button>
                        <button
                          type="button"
                          onClick={() => {
                            setHeaderMenuOpen(false)
                            if (!editing) {
                              setJdId(linkedJD?.id ?? '')
                              setPreviousInterviewId(linkedPrev?.id ?? '')
                              setRawTextDraft(pi.raw_text ?? '')
                            }
                            setEditing((v) => !v)
                          }}
                          className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                        >
                          <Pencil className="h-3.5 w-3.5 text-dq-secondary" />
                          <span>{editing ? '取消编辑场次' : '编辑场次与复盘'}</span>
                        </button>
                        {(pi.items ?? []).length > 0 && (
                          <button
                            type="button"
                            onClick={() => {
                              setHeaderMenuOpen(false)
                              const rootDir = snapshot.libraryDir || 'Way2Offer 资料库'
                              const prompt = [
                                `在 Way2Offer 资料库目录「${rootDir}」内，请读取 data/bank.json 中个人面经 id=${pi.id}（${personalInterviewTitle(pi)}），逐题结合原问、涉及项目/经历文档与源码、个人简历及已关联八股，为缺失或待完善的题项补写第一人称口述版参考回答（写入对应 item.note）。`,
                                '要求：第一人称口述直答风（250-600 字，忌大纲体），每段用 **加粗** 标出核心结论与量化指标，类名/配置用反引号，严禁编造不存在的项目事实。',
                              ].join('\n\n')
                              void copyText(prompt, '已复制 Agent 写整场口述回答指令')
                            }}
                            className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                          >
                            <Copy className="h-3.5 w-3.5 text-dq-secondary" />
                            <span>复制 Agent 写整场口述指令</span>
                          </button>
                        )}
                        {series.length <= 1 && (
                          <button
                            type="button"
                            onClick={() => {
                              setHeaderMenuOpen(false)
                              setModal({ kind: 'newPersonalInterview', previousInterviewId: pi.id })
                            }}
                            className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                          >
                            <Plus className="h-3.5 w-3.5 text-dq-secondary" />
                            <span>续录下一轮</span>
                          </button>
                        )}
                        <div className="my-1 h-px bg-dq-line" />
                        <button
                          type="button"
                          onClick={() => {
                            setHeaderMenuOpen(false)
                            if (!window.confirm(`确定删除个人面经「${personalInterviewTitle(pi)}」？此操作无法撤销。`)) {
                              return
                            }
                            const delId = pi.id
                            closeTab(`personalInterview:${delId}`)
                            void run(() => libraryApi.deletePersonalInterview(delId), '已删除个人面经')
                          }}
                          className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 text-left text-dq-danger hover:bg-dq-hover cursor-pointer"
                        >
                          <Trash2 className="h-3.5 w-3.5" />
                          <span>删除本场个人面经</span>
                        </button>
                      </div>
                    </>
                  )}
                </div>
              </div>
            </div>
            {/* Row 1: status pill + quiet inline metadata */}
            <div className="flex flex-wrap items-center gap-x-2 gap-y-1 text-[12px] text-dq-secondary">
              <span
                className="rounded-full px-2.5 py-0.5 text-[11px] font-semibold"
                style={{ backgroundColor: rs.bg, color: rs.color }}
              >
                {pi.result || '待结果'}
              </span>
              <span className="dq-tabular">
                {[
                  pi.role,
                  personalInterviewDate(pi),
                  (pi.items ?? []).length > 0 ? `共 ${(pi.items ?? []).length} 题` : '',
                  nonAlgoIds.length > 0
                    ? allBatchMemo
                      ? `已全在背诵库（${nonAlgoIds.length} 题）`
                      : `关联 ${nonAlgoIds.length} 道题库卡`
                    : '',
                ]
                  .filter(Boolean)
                  .join(' · ')}
              </span>
            </div>
            {/* Row 2: uniform interactive dropdown controls */}
            <div className="flex flex-wrap items-center gap-1.5 text-[11.5px]">
              <select
                aria-label="个人面经分类"
                value={pi.category?.trim() ?? ''}
                onChange={(e) => void updateCategory(e.target.value)}
                className={`max-w-[160px] truncate rounded-[7px] border px-2.5 py-1 text-[11.5px] font-medium outline-none cursor-pointer ${
                  pi.category?.trim()
                    ? 'border-dq-accent/30 bg-dq-soft text-dq-accent'
                    : 'border-dq-line bg-dq-surface text-dq-secondary'
                }`}
                title={pi.category?.trim() ? `当前分类：${pi.category}（点击切换或新建）` : '设置个人面经分类'}
              >
                <option value="">{pi.category?.trim() ? '移出分类（未分类）' : '设置分类'}</option>
                {categories.map((cat) => (
                  <option key={cat} value={cat}>
                    分类 · {cat}
                  </option>
                ))}
                <option value="__new__">+ 新建分类…</option>
              </select>
              {jobDescriptions.length > 0 && (
                <select
                  aria-label="关联岗位 JD"
                  value={linkedJD?.id ?? ''}
                  onChange={(e) => void updateLinkedJD(e.target.value)}
                  className={`max-w-[230px] truncate rounded-[7px] border px-2.5 py-1 text-[11.5px] font-medium outline-none cursor-pointer ${
                    linkedJD
                      ? 'border-dq-accent/30 bg-dq-soft text-dq-accent'
                      : 'border-dq-line bg-dq-surface text-dq-secondary'
                  }`}
                  title={linkedJD ? `已关联岗位 JD：${jdDisplayTitle(linkedJD)}` : '关联已有的岗位 JD'}
                >
                  <option value="">{linkedJD ? '不关联岗位 JD' : '关联 JD'}</option>
                  {jobDescriptions.map((jd) => (
                    <option key={jd.id} value={jd.id}>
                      JD · {jdDisplayTitle(jd)}
                    </option>
                  ))}
                </select>
              )}
              {prevCandidates.length > 0 && (
                <select
                  aria-label="串联上一轮面试"
                  value={linkedPrev?.id ?? ''}
                  onChange={(e) => void updateLinkedPrev(e.target.value)}
                  className={`max-w-[200px] truncate rounded-[7px] border px-2.5 py-1 text-[11.5px] font-medium outline-none cursor-pointer ${
                    linkedPrev
                      ? 'border-dq-accent/30 bg-dq-soft text-dq-accent'
                      : 'border-dq-line bg-dq-surface text-dq-secondary'
                  }`}
                  title={linkedPrev ? `已串联上一轮：${personalInterviewTitle(linkedPrev)}` : '关联上一轮面试，串联 1→2→3 面流程'}
                >
                  <option value="">{linkedPrev ? '不串联上一轮' : '串联上一轮'}</option>
                  {prevCandidates.map((cand) => (
                    <option key={cand.id} value={cand.id}>
                      上一轮 · {personalInterviewTitle(cand)}
                      {personalInterviewDate(cand) ? ` (${personalInterviewDate(cand)})` : ''}
                    </option>
                  ))}
                </select>
              )}
              {series.length <= 1 && (
                <button
                  type="button"
                  onClick={() => setModal({ kind: 'newPersonalInterview', previousInterviewId: pi.id })}
                  className="inline-flex items-center gap-1 rounded-[7px] border border-dq-line bg-dq-surface px-2.5 py-1 text-[11.5px] font-medium text-dq-secondary hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
                  title="以本场为上一轮导入下一轮个人面经"
                >
                  <Plus className="h-3 w-3" />
                  <span>续录下一轮</span>
                </button>
              )}
            </div>
          </div>

          {series.length > 1 && (
            <div className="space-y-2 rounded-[10px] border border-dq-line bg-[color-mix(in_srgb,var(--dq-soft)_45%,transparent)] p-3">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div className="flex items-center gap-1.5 text-[12px] font-semibold text-dq-secondary">
                  <Link2 className="h-3.5 w-3.5" />
                  <span>面试流程串联（{series.length} 轮）</span>
                </div>
                <DQButton
                  icon={<Plus className="h-3 w-3" />}
                  className="!px-2.5 !py-1 !text-[11.5px]"
                  onClick={() =>
                    setModal({
                      kind: 'newPersonalInterview',
                      previousInterviewId: series[series.length - 1]?.id ?? pi.id,
                    })
                  }
                >
                  续录下一轮
                </DQButton>
              </div>
              <div className="flex flex-wrap items-center gap-1.5">
                {series.map((node, idx) => {
                  const active = node.id === pi.id
                  const label = node.round?.trim() || personalInterviewTitle(node)
                  const detailBits = [node.result?.trim(), `${(node.items ?? []).length} 题`].filter(Boolean).join(' · ')
                  return (
                    <div key={node.id} className="flex items-center gap-1.5">
                      {idx > 0 && <ArrowRight className="h-3 w-3 text-dq-secondary/75" />}
                      <button
                        type="button"
                        onClick={() => {
                          if (!active) openTab({ kind: 'personalInterview', id: node.id }, { newTab: true })
                        }}
                        title={
                          personalInterviewDate(node)
                            ? `${personalInterviewTitle(node)} · ${personalInterviewDate(node)}`
                            : personalInterviewTitle(node)
                        }
                        className={`inline-flex items-center gap-1.5 rounded-[8px] border px-2.5 py-1 text-[12px] transition-colors cursor-pointer ${
                          active
                            ? 'border-dq-accent bg-dq-accent-fill font-semibold text-white'
                            : 'border-dq-line bg-dq-surface font-medium text-dq-ink hover:bg-dq-hover'
                        }`}
                      >
                        <span>{label}</span>
                        {detailBits && (
                          <span className={`text-[10.5px] ${active ? 'text-white/85' : 'text-dq-secondary'}`}>
                            {detailBits}
                          </span>
                        )}
                      </button>
                    </div>
                  )
                })}
              </div>
            </div>
          )}

          {editing ? (
            <div className="space-y-3 rounded-[10px] border border-dq-accent/25 bg-[color-mix(in_srgb,var(--dq-soft)_55%,transparent)] p-3.5">
              <div className="grid grid-cols-1 gap-2 sm:grid-cols-3">
                <DQInput value={company} onChange={(e) => setCompany(e.target.value)} placeholder="企业名称" />
                <DQInput value={role} onChange={(e) => setRole(e.target.value)} placeholder="面试岗位" />
                <DQInput value={round} onChange={(e) => setRound(e.target.value)} placeholder="轮次（如：一面）" />
              </div>
              <div className="flex flex-wrap items-center gap-2">
                <DQInput
                  value={date}
                  onChange={(e) => setDate(e.target.value)}
                  placeholder="面试时间 (YYYY-MM-DD)"
                  className="dq-tabular !w-[180px]"
                />
                <select
                  value={category}
                  onChange={(e) => setCategory(e.target.value)}
                  className="rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-[13px] text-dq-ink outline-none"
                >
                  <option value="">未分类</option>
                  {categories.map((cat) => (
                    <option key={cat} value={cat}>
                      {cat}
                    </option>
                  ))}
                </select>
                <select
                  value={result}
                  onChange={(e) => setResult(e.target.value)}
                  className="rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-[13px] text-dq-ink outline-none"
                >
                  <option value="待结果">待结果</option>
                  <option value="通过">通过</option>
                  <option value="未通过">未通过</option>
                </select>
                <select
                  value={jobDescriptions.some((j) => j.id === jdId) ? jdId : ''}
                  onChange={(e) => setJdId(e.target.value)}
                  disabled={jobDescriptions.length === 0}
                  className="min-w-[180px] flex-1 rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-[13px] text-dq-ink outline-none disabled:opacity-60"
                >
                  <option value="">{jobDescriptions.length === 0 ? '暂无已保存 JD' : '不关联岗位 JD'}</option>
                  {jobDescriptions.map((jd) => (
                    <option key={jd.id} value={jd.id}>
                      {jdDisplayTitle(jd)}
                    </option>
                  ))}
                </select>
                <select
                  value={prevCandidates.some((c) => c.id === previousInterviewId) ? previousInterviewId : ''}
                  onChange={(e) => setPreviousInterviewId(e.target.value)}
                  disabled={prevCandidates.length === 0}
                  className="min-w-[180px] flex-1 rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-[13px] text-dq-ink outline-none disabled:opacity-60"
                >
                  <option value="">{prevCandidates.length === 0 ? '暂无可串联场次' : '不串联上一轮面试'}</option>
                  {prevCandidates.map((cand) => (
                    <option key={cand.id} value={cand.id}>
                      {personalInterviewTitle(cand)}
                      {personalInterviewDate(cand) ? ` (${personalInterviewDate(cand)})` : ''}
                    </option>
                  ))}
                </select>
              </div>
              <DQTextarea
                rows={4}
                value={rawTextDraft}
                onChange={(e) => setRawTextDraft(e.target.value)}
                placeholder="原始面经原文…"
              />
              <DQTextarea
                rows={4}
                value={notes}
                onChange={(e) => setNotes(e.target.value)}
                placeholder="整体复盘笔记…"
              />
              <div className="flex justify-end">
                <DQButton prominent icon={<Check className="h-3.5 w-3.5" />} onClick={() => void saveEdit()}>
                  保存修改
                </DQButton>
              </div>
            </div>
          ) : pi.notes?.trim() ? (
            <div className="rounded-[10px] border border-dq-line bg-dq-surface/65 p-3.5 space-y-1.5">
              <div className="text-[11.5px] font-semibold text-dq-secondary">整体复盘笔记</div>
              <MarkdownRenderer markdown={pi.notes} compact />
            </div>
          ) : null}

          {pi.project_review_status === 'pending' && (
            <div className="flex flex-wrap items-center justify-between gap-2 rounded-[10px] border border-dq-warning/40 bg-dq-warning/10 p-3">
              <div className="space-y-0.5">
                <div className="text-[12.5px] font-semibold text-dq-ink">待标记项目关联</div>
                <div className="text-[11.5px] text-dq-secondary">
                  请为下方提取出的每道题标记关联的项目/经历并核对知识库关联，完成后点击确认。
                </div>
              </div>
              <DQButton
                prominent
                onClick={() => void saveItems(editingItems ? draftItems : (pi.items ?? []), 'confirmed')}
              >
                确认完成标记
              </DQButton>
            </div>
          )}

          {/* Numbered Questions Review or Direct Raw-Text Display */}
          {activeItems.length === 0 && !editingItems ? (
            pi.raw_text?.trim() ? (
              <div className="space-y-2">
                <h2 className="text-[13px] font-semibold text-dq-secondary">面试记录</h2>
                <div className="rounded-[10px] border border-dq-line bg-dq-surface p-4">
                  <MarkdownRenderer markdown={pi.raw_text} compact />
                </div>
              </div>
            ) : !pi.notes?.trim() ? (
              <p className="text-[12.5px] text-dq-secondary">仅记录场次信息，未拆分具体题目（可在右上角「操作」中补充题目或编辑原文）。</p>
            ) : null
          ) : (
          <div className="space-y-3">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h2 className="text-[13.5px] font-semibold text-dq-secondary">本场题目（{activeItems.length}）</h2>
              {editingItems && (
                <div className="flex flex-wrap items-center gap-1.5">
                  <DQButton
                    icon={<Plus className="h-3.5 w-3.5" />}
                    onClick={() =>
                      setDraftItems((prev) => [
                        ...prev,
                        {
                          id: `item-${Date.now()}`,
                          raw_question: '',
                          question_id: '',
                          linked_question_ids: [],
                          project_ids: [],
                          experience_ids: [],
                        },
                      ])
                    }
                  >
                    补录遗漏题
                  </DQButton>
                  <DQButton
                    disabled={rematching}
                    icon={<RefreshCw className="h-3.5 w-3.5" />}
                    onClick={() => void handleRematch()}
                  >
                    按已标项目重新匹配
                  </DQButton>
                  <DQButton
                    onClick={() => {
                      setEditingItems(false)
                      setDraftItems([])
                    }}
                  >
                    取消
                  </DQButton>
                  <DQButton prominent onClick={() => void saveItems(draftItems, 'confirmed')}>
                    保存标记与关联
                  </DQButton>
                </div>
              )}
            </div>
            {activeItems.length === 0 ? (
              <p className="text-[12.5px] text-dq-secondary">本场暂无题目记录。</p>
            ) : (
              activeItems.map((item, idx) => {
                const linkedIds = personalItemLinkedIds(item)
                const linkedQs = linkedIds.map((id) => qMap.get(id)).filter((q): q is BankQuestion => Boolean(q))
                return (
                  <DQCard key={item.id || idx} radius={10} className="space-y-2.5 p-4">
                    <div className="flex items-start justify-between gap-2">
                      <div className="flex min-w-0 flex-1 items-baseline gap-2">
                        <span className="dq-tabular shrink-0 rounded-full bg-dq-accent-fill px-2 py-0.5 text-[11px] font-semibold text-white">
                          {String(idx + 1).padStart(2, '0')}
                        </span>
                        {editingItems ? (
                          <DQInput
                            value={item.raw_question}
                            onChange={(e) =>
                              setDraftItems((prev) =>
                                prev.map((it, i) => (i === idx ? { ...it, raw_question: e.target.value } : it)),
                              )
                            }
                            placeholder="输入或修改面试官主问（问题点）…"
                            className="!py-1 text-[13.5px] font-medium"
                          />
                        ) : (
                          <div className="text-[15px] font-semibold text-dq-ink">
                            {item.raw_question || linkedQs[0]?.title || '未命名问题'}
                          </div>
                        )}
                      </div>
                      <div className="relative flex shrink-0 items-center gap-1">
                        {editingItems && (
                          <button
                            type="button"
                            title="删除本题"
                            onClick={() => setDraftItems((prev) => prev.filter((_, i) => i !== idx))}
                            className="inline-flex h-[24px] w-[26px] items-center justify-center rounded-[6px] border border-dq-line bg-dq-canvas text-dq-danger hover:bg-dq-hover cursor-pointer"
                          >
                            <Trash2 className="h-3 w-3" />
                          </button>
                        )}
                        <button
                          type="button"
                          title="本题操作"
                          onClick={() => setOpenMenuIdx((cur) => (cur === idx ? null : idx))}
                          className="inline-flex h-[24px] w-[28px] items-center justify-center rounded-[6px] border border-dq-line bg-dq-canvas text-dq-ink hover:bg-dq-hover cursor-pointer"
                        >
                          <MoreHorizontal className="h-3.5 w-3.5" />
                        </button>
                        {openMenuIdx === idx && (
                          <>
                            <div
                              className="fixed inset-0 z-30"
                              onClick={() => setOpenMenuIdx(null)}
                            />
                            <div className="absolute right-0 top-full z-40 mt-1 w-36 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] shadow-xl">
                              <button
                                type="button"
                                disabled={generatingNoteAI}
                                onClick={() => {
                                  setOpenMenuIdx(null)
                                  if (editingNoteIdx === idx) {
                                    setEditingNoteIdx(null)
                                    setNoteNotice(null)
                                    setNoteErr(null)
                                  } else {
                                    setEditingNoteIdx(idx)
                                    setNoteDraft(item.note ?? '')
                                    setCoveredDraft((item.covered_points ?? []).join('\n'))
                                    setMissedDraft((item.missed ?? []).join('\n'))
                                    setNoteNotice(null)
                                    setNoteErr(null)
                                  }
                                }}
                                className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer disabled:opacity-50"
                              >
                                <Pencil className="h-3 w-3 text-dq-secondary" />
                                <span>{editingNoteIdx === idx ? '收起编辑' : item.note?.trim() ? '编辑回答' : '写回答'}</span>
                              </button>
                              <button
                                type="button"
                                disabled={generatingNoteAI || !item.raw_question.trim()}
                                onClick={() => {
                                  setOpenMenuIdx(null)
                                  setEditingNoteIdx(idx)
                                  const existing = item.note ?? ''
                                  setNoteDraft(existing)
                                  setCoveredDraft((item.covered_points ?? []).join('\n'))
                                  setMissedDraft((item.missed ?? []).join('\n'))
                                  setGeneratingNoteAI(true)
                                  setNoteNotice(null)
                                  setNoteErr(null)
                                  void libraryApi
                                    .generatePersonalAnswer({
                                      rawQuestion: item.raw_question,
                                      followups: item.followups,
                                      existingDraft: existing,
                                      company: pi.company,
                                      role: pi.role,
                                      round: pi.round,
                                      projectIds: item.project_ids,
                                      experienceIds: item.experience_ids,
                                      linkedQuestionIds: personalItemLinkedIds(item),
                                    })
                                    .then((res) => {
                                      setNoteDraft(res.answer)
                                      setNoteNotice('已结合问题、涉及项目与相关八股生成口述初稿，可修改后保存。')
                                    })
                                    .catch((e: Error) => setNoteErr(e.message || 'AI 生成失败'))
                                    .finally(() => setGeneratingNoteAI(false))
                                }}
                                className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer disabled:opacity-50"
                              >
                                <Sparkles className="h-3 w-3 text-dq-secondary" />
                                <span>AI 帮写口述回答</span>
                              </button>
                              <button
                                type="button"
                                onClick={() => {
                                  setOpenMenuIdx(null)
                                  const pids = item.project_ids ?? []
                                  const eids = item.experience_ids ?? []
                                  const defaultSection =
                                    pids.length === 1 && eids.length === 0
                                      ? '项目'
                                      : eids.length === 1 && pids.length === 0
                                        ? '实习/正职'
                                        : '八股'
                                  const defaultEntityId =
                                    defaultSection === '项目' ? pids[0] : defaultSection === '实习/正职' ? eids[0] : undefined
                                  setModal({
                                    kind: 'newQuestion',
                                    defaultSection,
                                    defaultEntityId,
                                    defaultTitle: item.raw_question,
                                    defaultAnswer: item.note ?? '',
                                    onCreated: (newId) => {
                                      const next = activeItems.map((it, i) => {
                                        if (i !== idx) return it
                                        const existing = personalItemLinkedIds(it)
                                        const merged = existing.includes(newId) ? existing : [...existing, newId]
                                        return { ...it, linked_question_ids: merged, question_id: merged[0] ?? '' }
                                      })
                                      if (editingItems) {
                                        setDraftItems(next)
                                      } else {
                                        void saveItems(next, pi.project_review_status ?? 'confirmed')
                                      }
                                    },
                                  })
                                }}
                                className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                              >
                                <Plus className="h-3 w-3 text-dq-secondary" />
                                <span>转为题库题</span>
                              </button>
                              <button
                                type="button"
                                onClick={() => {
                                  setOpenMenuIdx(null)
                                  const rootDir = snapshot.libraryDir || 'Way2Offer 资料库'
                                  const cleanFups = personalItemFollowups(item)
                                  const fupBlock = cleanFups.length
                                    ? `；现场追问：${cleanFups.map((f, fi) => `${fi + 1}. ${f.q}`).join(' ')}`
                                    : ''
                                  const prompt = [
                                    `在 Way2Offer 资料库目录「${rootDir}」内，请读取 data/bank.json 中个人面经 id=${pi.id}（${personalInterviewTitle(pi)}）的第 ${idx + 1} 题（主问：${item.raw_question}${fupBlock}），结合涉及项目/经历文档与源码、个人简历和已关联八股，为本题撰写第一人称口述版参考回答并写入该 item.note（或直接输出供粘贴）。`,
                                    '要求：第一人称自然口述直答（250-550 字），每段用 **加粗** 标出核心结论与量化指标，类名/配置用反引号。',
                                  ].join('\n\n')
                                  void copyText(prompt, '已复制 Agent 写本题口述回答指令')
                                }}
                                className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                              >
                                <Copy className="h-3 w-3 text-dq-secondary" />
                                <span>复制 Agent 写口述指令</span>
                              </button>
                              <button
                                type="button"
                                onClick={() => {
                                  setOpenMenuIdx(null)
                                  setLinkingIdx(idx)
                                }}
                                className="flex w-full items-center gap-2 rounded-[6px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                              >
                                <Link2 className="h-3 w-3 text-dq-secondary" />
                                <span>{linkedQs.length === 0 ? '关联题库题' : '修改关联'}</span>
                              </button>
                            </div>
                          </>
                        )}
                      </div>
                    </div>

                    {editingItems && (
                      <div className="space-y-2 pl-2">
                        {personalItemFollowupsEditable(item).map((fu, fIdx) => (
                          <div key={fIdx} className="space-y-1">
                            <div className="flex items-center gap-1.5">
                              <span className="dq-tabular w-11 shrink-0 text-[11px] font-medium text-dq-secondary">
                                追问 {fIdx + 1}
                              </span>
                              <DQInput
                                value={fu.q}
                                onChange={(e) =>
                                  setDraftItems((prev) =>
                                    prev.map((it, i) => {
                                      if (i !== idx) return it
                                      const nextF = personalItemFollowupsEditable(it)
                                      nextF[fIdx] = { ...nextF[fIdx], q: e.target.value }
                                      return { ...it, followups: nextF }
                                    }),
                                  )
                                }
                                placeholder="输入现场追问…"
                                className="!py-1 text-[12.5px]"
                              />
                              <button
                                type="button"
                                title="删除该条追问"
                                onClick={() =>
                                  setDraftItems((prev) =>
                                    prev.map((it, i) =>
                                      i !== idx
                                        ? it
                                        : { ...it, followups: personalItemFollowupsEditable(it).filter((_, j) => j !== fIdx) },
                                    ),
                                  )
                                }
                                className="inline-flex h-[24px] w-[24px] shrink-0 items-center justify-center rounded-[6px] border border-dq-line bg-dq-canvas text-dq-secondary hover:bg-dq-hover cursor-pointer"
                              >
                                <X className="h-3 w-3" />
                              </button>
                            </div>
                            <div className="pl-12">
                              <DQInput
                                value={fu.a ?? ''}
                                onChange={(e) =>
                                  setDraftItems((prev) =>
                                    prev.map((it, i) => {
                                      if (i !== idx) return it
                                      const nextF = personalItemFollowupsEditable(it)
                                      nextF[fIdx] = { ...nextF[fIdx], a: e.target.value }
                                      return { ...it, followups: nextF }
                                    }),
                                  )
                                }
                                placeholder="追问回答（可选，详情页支持富文本与 AI 帮写）…"
                                className="!py-1 text-[12px]"
                              />
                            </div>
                          </div>
                        ))}
                        <button
                          type="button"
                          onClick={() =>
                            setDraftItems((prev) =>
                              prev.map((it, i) =>
                                i !== idx ? it : { ...it, followups: [...personalItemFollowupsEditable(it), { q: '', a: '' }] },
                              ),
                            )
                          }
                          className="inline-flex items-center gap-1 text-[11.5px] font-medium text-dq-accent hover:underline cursor-pointer"
                        >
                          <Plus className="h-3 w-3" />
                          添加现场追问
                        </button>
                      </div>
                    )}

                    {editingItems ? (
                      (snapshot.bank.projects.length > 0 || snapshot.bank.experiences.length > 0) && (
                        <div className="space-y-1.5">
                          <div className="text-[11px] text-dq-secondary">
                            关联项目 / 实习正职
                          </div>
                          <div className="flex flex-wrap gap-1.5">
                            {snapshot.bank.projects.map((p) => {
                              const on = (item.project_ids ?? []).includes(p.id)
                              return (
                                <button
                                  key={p.id}
                                  type="button"
                                  onClick={() =>
                                    setDraftItems((prev) =>
                                      prev.map((it, i) =>
                                        i !== idx
                                          ? it
                                          : {
                                              ...it,
                                              project_ids: on
                                                ? (it.project_ids ?? []).filter((x) => x !== p.id)
                                                : [...(it.project_ids ?? []), p.id],
                                            },
                                      ),
                                    )
                                  }
                                  className={`rounded-full border px-2.5 py-0.5 text-[11px] cursor-pointer ${
                                    on
                                      ? 'border-dq-accent/50 bg-dq-accent/15 font-semibold text-dq-accent'
                                      : 'border-dq-line bg-dq-canvas text-dq-ink/80 hover:bg-dq-hover'
                                  }`}
                                >
                                  项目 · {p.name}
                                </button>
                              )
                            })}
                            {snapshot.bank.experiences.map((e) => {
                              const on = (item.experience_ids ?? []).includes(e.id)
                              return (
                                <button
                                  key={e.id}
                                  type="button"
                                  onClick={() =>
                                    setDraftItems((prev) =>
                                      prev.map((it, i) =>
                                        i !== idx
                                          ? it
                                          : {
                                              ...it,
                                              experience_ids: on
                                                ? (it.experience_ids ?? []).filter((x) => x !== e.id)
                                                : [...(it.experience_ids ?? []), e.id],
                                            },
                                      ),
                                    )
                                  }
                                  className={`rounded-full border px-2.5 py-0.5 text-[11px] cursor-pointer ${
                                    on
                                      ? 'border-dq-accent/50 bg-dq-accent/15 font-semibold text-dq-accent'
                                      : 'border-dq-line bg-dq-canvas text-dq-ink/80 hover:bg-dq-hover'
                                  }`}
                                >
                                  经历 · {e.name}
                                </button>
                              )
                            })}
                          </div>
                        </div>
                      )
                    ) : (
                      ((item.project_ids?.length ?? 0) > 0 || (item.experience_ids?.length ?? 0) > 0) && (
                        <div className="flex flex-wrap gap-1.5">
                          {(item.project_ids ?? []).map((pid) => (
                            <span
                              key={pid}
                              className="rounded-full bg-dq-soft px-2.5 py-0.5 text-[11px] font-medium text-dq-accent"
                            >
                              项目 · {projNames.get(pid) ?? pid}
                            </span>
                          ))}
                          {(item.experience_ids ?? []).map((eid) => (
                            <span
                              key={eid}
                              className="rounded-full bg-dq-soft px-2.5 py-0.5 text-[11px] font-medium text-dq-accent"
                            >
                              经历 · {expNames.get(eid) ?? eid}
                            </span>
                          ))}
                        </div>
                      )
                    )}

                    {editingNoteIdx === idx ? (
                      <div className="space-y-2 rounded-[9px] border border-dq-line bg-dq-canvas p-3">
                        <div className="flex flex-wrap items-center justify-between gap-2">
                          <span className="text-[12px] font-medium text-dq-secondary">
                            个人回答 / 复盘笔记
                          </span>
                          <DQButton
                            icon={<Sparkles className="h-3 w-3" />}
                            className="!px-2.5 !py-1 !text-[11.5px]"
                            disabled={generatingNoteAI || !item.raw_question.trim()}
                            onClick={() => {
                              setGeneratingNoteAI(true)
                              setNoteNotice(null)
                              setNoteErr(null)
                              void libraryApi
                                .generatePersonalAnswer({
                                  rawQuestion: item.raw_question,
                                  followups: item.followups,
                                  existingDraft: noteDraft,
                                  company: pi.company,
                                  role: pi.role,
                                  round: pi.round,
                                  projectIds: item.project_ids,
                                  experienceIds: item.experience_ids,
                                  linkedQuestionIds: personalItemLinkedIds(item),
                                })
                                .then((res) => {
                                  setNoteDraft(res.answer)
                                  setNoteNotice('已结合问题、涉及项目与相关八股生成口述初稿，可修改后保存。')
                                })
                                .catch((e: Error) => setNoteErr(e.message || 'AI 生成失败'))
                                .finally(() => setGeneratingNoteAI(false))
                            }}
                          >
                            {generatingNoteAI ? '正在生成…' : 'AI 帮写口述回答'}
                          </DQButton>
                        </div>
                        {noteNotice && <div className="text-[11.5px] text-dq-accent">{noteNotice}</div>}
                        {noteErr && <div className="text-[11.5px] text-dq-danger">{noteErr}</div>}
                        <DQTextarea
                          rows={6}
                          value={noteDraft}
                          onChange={(e) => setNoteDraft(e.target.value)}
                          onPaste={async (e) => {
                            const imgs = extractImageFilesFromClipboard(e)
                            if (imgs.length === 0) return
                            e.preventDefault()
                            const el = e.currentTarget
                            try {
                              const uploaded = await Promise.all(imgs.map((f) => libraryApi.uploadQuestionAsset(f)))
                              const lines = uploaded.map((u) => `![图片](${u.relativePath})`)
                              setNoteDraft((prev) => insertMarkdownAtSelection(el, prev, lines).nextValue)
                              setNoteNotice(`已粘贴 ${uploaded.length} 张图片`)
                              setNoteErr(null)
                            } catch (err) {
                              setNoteErr((err as Error).message || '图片上传失败')
                            }
                          }}
                          onDragOver={(e) => e.preventDefault()}
                          onDrop={async (e) => {
                            const imgs = extractImageFilesFromDrop(e)
                            if (imgs.length === 0) return
                            e.preventDefault()
                            const el = e.currentTarget
                            try {
                              const uploaded = await Promise.all(imgs.map((f) => libraryApi.uploadQuestionAsset(f)))
                              const lines = uploaded.map((u) => `![图片](${u.relativePath})`)
                              setNoteDraft((prev) => insertMarkdownAtSelection(el, prev, lines).nextValue)
                              setNoteNotice(`已插入 ${uploaded.length} 张图片`)
                              setNoteErr(null)
                            } catch (err) {
                              setNoteErr((err as Error).message || '图片上传失败')
                            }
                          }}
                          placeholder="写下你的口述回答或复盘要点…"
                        />
                        <div className="space-y-1.5">
                          <div className="text-[11px] font-medium text-dq-secondary">
                            原回答解析（可选，每行一条；均留空时显示“无原文”）
                          </div>
                          <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                            <div className="space-y-1">
                              <div className="text-[11px] font-semibold text-dq-success">答到的点</div>
                              <DQTextarea
                                rows={3}
                                value={coveredDraft}
                                onChange={(e) => setCoveredDraft(e.target.value)}
                                placeholder="每行一条答到的亮点…"
                              />
                            </div>
                            <div className="space-y-1">
                              <div className="text-[11px] font-semibold text-amber-600 dark:text-amber-400">
                                答错与遗漏
                              </div>
                              <DQTextarea
                                rows={3}
                                value={missedDraft}
                                onChange={(e) => setMissedDraft(e.target.value)}
                                placeholder="每行一条答错或遗漏点…"
                              />
                            </div>
                          </div>
                        </div>
                        <div className="flex items-center justify-between gap-2">
                          {noteDraft.trim() || coveredDraft.trim() || missedDraft.trim() ? (
                            <button
                              type="button"
                              onClick={() => {
                                setNoteDraft('')
                                setCoveredDraft('')
                                setMissedDraft('')
                              }}
                              className="text-[11.5px] text-dq-danger hover:underline cursor-pointer"
                            >
                              清空
                            </button>
                          ) : (
                            <span />
                          )}
                          <div className="flex items-center gap-1.5">
                            <DQButton
                              disabled={generatingNoteAI}
                              onClick={() => {
                                setEditingNoteIdx(null)
                                setNoteNotice(null)
                                setNoteErr(null)
                              }}
                            >
                              取消
                            </DQButton>
                            <DQButton
                              prominent
                              disabled={generatingNoteAI}
                              onClick={() => {
                                const cleaned = noteDraft.trim()
                                const cleanLines = (raw: string) =>
                                  raw
                                    .split(/\r?\n/)
                                    .map((s) => s.trim())
                                    .filter(Boolean)
                                const coveredPoints = cleanLines(coveredDraft)
                                const missedPoints = cleanLines(missedDraft)
                                const next = activeItems.map((it, i) =>
                                  i === idx
                                    ? {
                                        ...it,
                                        note: cleaned,
                                        covered_points: coveredPoints.length > 0 ? coveredPoints : undefined,
                                        missed: missedPoints.length > 0 ? missedPoints : undefined,
                                      }
                                    : it,
                                )
                                if (editingItems) {
                                  setDraftItems(next)
                                  setEditingNoteIdx(null)
                                } else {
                                  void saveItems(next, pi.project_review_status ?? 'confirmed').then(() => {
                                    setEditingNoteIdx(null)
                                  })
                                }
                                setNoteNotice(null)
                                setNoteErr(null)
                              }}
                            >
                              保存回答
                            </DQButton>
                          </div>
                        </div>
                      </div>
                    ) : (
                      <>
                        {!editingItems &&
                          ((item.covered_points?.length ?? 0) > 0 ||
                            (item.missed?.length ?? 0) > 0 ||
                            !isNonTechnicalPersonalItem(item)) && (
                            <div className="border-t border-dq-line/70 pt-3">
                              <AnswerEvaluationBlock
                                coveredPoints={item.covered_points}
                                missed={item.missed}
                                emptyPlaceholder={isNonTechnicalPersonalItem(item) ? undefined : '无原文'}
                              />
                            </div>
                          )}
                        {item.note?.trim() && (
                          <div className="border-t border-dq-line/70 pt-3">
                            <MarkdownRenderer markdown={item.note} />
                          </div>
                        )}
                      </>
                    )}

                    {!editingItems &&
                      personalItemFollowups(item).map((fu, fIdx) => {
                        const fKey = `${idx}:${fIdx}`
                        const isEditingFu = editingFollowupKey === fKey
                        return (
                          <div key={fKey} className="space-y-2.5 border-t border-dq-line/75 pt-3">
                            <div className="flex items-start justify-between gap-2">
                              <div className="flex min-w-0 flex-1 items-baseline gap-2">
                                <span className="dq-tabular shrink-0 rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-semibold text-dq-accent">
                                  追问 {fIdx + 1}
                                </span>
                                <div className="text-[15px] font-semibold text-dq-ink">{fu.q}</div>
                              </div>
                              <button
                                type="button"
                                disabled={generatingNoteAI}
                                title={isEditingFu ? '收起编辑' : fu.a?.trim() ? '编辑追问回答' : '写追问回答'}
                                onClick={() => {
                                  if (isEditingFu) {
                                    setEditingFollowupKey(null)
                                    setNoteNotice(null)
                                    setNoteErr(null)
                                  } else {
                                    setEditingNoteIdx(null)
                                    setEditingFollowupKey(fKey)
                                    setFollowupAnswerDraft(fu.a ?? '')
                                    setNoteNotice(null)
                                    setNoteErr(null)
                                  }
                                }}
                                className="inline-flex h-[24px] w-[26px] shrink-0 items-center justify-center rounded-[6px] border border-dq-line bg-dq-canvas text-dq-secondary hover:bg-dq-hover cursor-pointer disabled:opacity-50"
                              >
                                {isEditingFu ? <X className="h-3 w-3" /> : <Pencil className="h-3 w-3" />}
                              </button>
                            </div>
                            {isEditingFu ? (
                              <div className="space-y-2 rounded-[9px] border border-dq-line bg-dq-canvas p-3">
                                <div className="flex flex-wrap items-center justify-between gap-2">
                                  <span className="text-[12px] font-medium text-dq-secondary">
                                    追问 {fIdx + 1} 回答
                                  </span>
                                  <DQButton
                                    icon={<Sparkles className="h-3 w-3" />}
                                    className="!px-2.5 !py-1 !text-[11.5px]"
                                    disabled={generatingNoteAI}
                                    onClick={() => {
                                      setGeneratingNoteAI(true)
                                      setNoteNotice(null)
                                      setNoteErr(null)
                                      void libraryApi
                                        .generatePersonalAnswer({
                                          rawQuestion: `【主问背景：${item.raw_question}】\n请重点直接回答这条追问：${fu.q}`,
                                          existingDraft: followupAnswerDraft,
                                          company: pi.company,
                                          role: pi.role,
                                          round: pi.round,
                                          projectIds: item.project_ids,
                                          experienceIds: item.experience_ids,
                                          linkedQuestionIds: personalItemLinkedIds(item),
                                        })
                                        .then((res) => {
                                          setFollowupAnswerDraft(res.answer)
                                          setNoteNotice('已生成追问口述初稿，可修改后保存。')
                                        })
                                        .catch((e: Error) => setNoteErr(e.message || 'AI 生成失败'))
                                        .finally(() => setGeneratingNoteAI(false))
                                    }}
                                  >
                                    {generatingNoteAI ? '正在生成…' : 'AI 帮写追问回答'}
                                  </DQButton>
                                </div>
                                {noteNotice && <div className="text-[11.5px] text-dq-accent">{noteNotice}</div>}
                                {noteErr && <div className="text-[11.5px] text-dq-danger">{noteErr}</div>}
                                <DQTextarea
                                  rows={5}
                                  value={followupAnswerDraft}
                                  onChange={(e) => setFollowupAnswerDraft(e.target.value)}
                                  placeholder="写下这条追问的第一人称口述回答…"
                                />
                                <div className="flex items-center justify-end gap-1.5">
                                  <DQButton
                                    disabled={generatingNoteAI}
                                    onClick={() => {
                                      setEditingFollowupKey(null)
                                      setNoteNotice(null)
                                      setNoteErr(null)
                                    }}
                                  >
                                    取消
                                  </DQButton>
                                  <DQButton
                                    prominent
                                    disabled={generatingNoteAI}
                                    onClick={() => {
                                      const cleaned = followupAnswerDraft.trim()
                                      const next = activeItems.map((it, i) => {
                                        if (i !== idx) return it
                                        const nextF = personalItemFollowups(it)
                                        if (fIdx < nextF.length) {
                                          nextF[fIdx] = cleaned ? { q: nextF[fIdx].q, a: cleaned } : { q: nextF[fIdx].q }
                                        }
                                        return { ...it, followups: nextF }
                                      })
                                      void saveItems(next, pi.project_review_status ?? 'confirmed').then(() => {
                                        setEditingFollowupKey(null)
                                      })
                                      setNoteNotice(null)
                                      setNoteErr(null)
                                    }}
                                  >
                                    保存回答
                                  </DQButton>
                                </div>
                              </div>
                            ) : (
                              fu.a?.trim() && <MarkdownRenderer markdown={fu.a} />
                            )}
                          </div>
                        )
                      })}

                    {linkedQs.length > 0 && (
                      <div className="space-y-2 border-t border-dq-line/55 pt-2.5">
                        <div className="flex flex-wrap items-center gap-1.5">
                          <span className="text-[11px] font-medium text-dq-secondary">关联题库</span>
                          {linkedQs.map((q) => {
                            const cKey = `${idx}:${q.id}`
                            const expanded = Boolean(expandedLinked[cKey])
                            const did = questionDisplayID(q)
                            const shortTitle = q.title.length > 20 ? q.title.slice(0, 20) + '…' : q.title
                            return (
                              <span
                                key={q.id}
                                className="inline-flex items-center rounded-full border border-dq-accent/25 bg-dq-soft/75 text-[11.5px]"
                              >
                                <button
                                  type="button"
                                  title={`${did} · ${q.section} · ${q.topic}\n${q.title}`}
                                  onClick={() => openTab({ kind: 'question', id: q.id }, { newTab: true })}
                                  className="inline-flex items-center gap-1.5 pl-2.5 pr-1.5 py-0.5 hover:text-dq-accent cursor-pointer"
                                >
                                  <span className="font-mono text-[11px] font-semibold text-dq-accent">{did}</span>
                                  <span className="font-medium text-dq-ink/90">{shortTitle}</span>
                                  <ExternalLink className="h-2.5 w-2.5 text-dq-accent/80" />
                                </button>
                                <button
                                  type="button"
                                  title={expanded ? '收起就地预览' : '就地展开标准答案'}
                                  onClick={() => setExpandedLinked((m) => ({ ...m, [cKey]: !m[cKey] }))}
                                  className="border-l border-dq-accent/20 px-1.5 py-0.5 text-dq-secondary hover:text-dq-accent cursor-pointer"
                                >
                                  {expanded ? <ChevronDown className="h-3 w-3" /> : <ChevronRight className="h-3 w-3" />}
                                </button>
                              </span>
                            )
                          })}
                        </div>

                        {linkedQs
                          .filter((q) => Boolean(expandedLinked[`${idx}:${q.id}`]))
                          .map((q) => {
                            const cKey = `${idx}:${q.id}`
                            const inMemo = memoSet.has(q.id)
                            return (
                              <div
                                key={q.id}
                                className="space-y-2 rounded-[8px] border border-dq-line bg-dq-canvas/85 p-3"
                              >
                                <div className="flex flex-wrap items-center justify-between gap-2 text-[12px]">
                                  <div className="min-w-0">
                                    <span className="font-mono font-semibold text-dq-accent">{questionDisplayID(q)}</span>{' '}
                                    <span className="text-dq-secondary">· {q.section} · {q.topic || '未分类'}</span>
                                    <span className="ml-1.5 font-medium text-dq-ink">{q.title}</span>
                                  </div>
                                  <div className="flex items-center gap-1">
                                    {q.section !== '算法' && (
                                      <DQIconButton
                                        active={inMemo}
                                        onClick={() => void run(() => libraryApi.toggleMemorization([q.id], !inMemo))}
                                      >
                                        <Bookmark className={`h-3 w-3 ${inMemo ? 'fill-current' : ''}`} />
                                        <span>{inMemo ? '已背诵' : '背诵'}</span>
                                      </DQIconButton>
                                    )}
                                    <DQIconButton onClick={() => setExpandedLinked((m) => ({ ...m, [cKey]: false }))}>
                                      <span>收起</span>
                                    </DQIconButton>
                                  </div>
                                </div>
                                {q.section === '算法' ? (
                                  <AlgorithmNotesSection question={q} readOnly />
                                ) : (
                                  <div className="space-y-3">
                                    {q.answer && <MarkdownRenderer markdown={q.answer} compact />}
                                    {questionFollowups(q).map((f, fi) => {
                                      const freqLabel = followupFrequencyLabel(f)
                                      const isPersonal = followupPersonalSeenCount(f) > 0
                                      return (
                                        <div key={fi} className="rounded-[8px] bg-dq-surface p-2.5 text-[12.5px]">
                                          <div className="flex flex-wrap items-center gap-1.5">
                                            <div className="font-semibold text-dq-secondary">
                                              追问 {fi + 1} · {f.q}
                                            </div>
                                            {freqLabel && (
                                              <span
                                                className={
                                                  isPersonal
                                                    ? 'dq-tabular rounded-full bg-dq-soft px-2 py-[1px] text-[10.5px] font-semibold text-dq-accent'
                                                    : 'dq-tabular rounded-full bg-dq-canvas px-2 py-[1px] text-[10.5px] font-medium text-dq-secondary'
                                                }
                                              >
                                                {freqLabel}
                                              </span>
                                            )}
                                          </div>
                                          {f.a && (
                                            <div className="mt-1">
                                              <MarkdownRenderer markdown={f.a} compact />
                                            </div>
                                          )}
                                        </div>
                                      )
                                    })}
                                  </div>
                                )}
                              </div>
                            )
                          })}
                      </div>
                    )}
                  </DQCard>
                )
              })
            )}
          </div>
          )}

          {(activeItems.length > 0 || editingItems) && pi.raw_text?.trim() && (
            <DQCard radius={8} className="overflow-hidden">
              <button
                type="button"
                onClick={() => setRawOpen((v) => !v)}
                className="flex w-full items-center gap-1.5 px-3 py-2 text-[12.5px] font-medium text-dq-secondary hover:text-dq-ink cursor-pointer"
              >
                {rawOpen ? <ChevronDown className="h-3.5 w-3.5" /> : <ChevronRight className="h-3.5 w-3.5" />}
                <span>查看原始面经原文</span>
              </button>
              {rawOpen && (
                <pre className="max-h-[320px] overflow-auto border-t border-dq-line bg-dq-canvas p-3 text-[12px] leading-relaxed text-dq-ink whitespace-pre-wrap">
                  {pi.raw_text}
                </pre>
              )}
            </DQCard>
          )}
        </div>
      </div>

      {linkingIdx !== null && activeItems[linkingIdx] && (
        <PersonalQuestionLinkDialog
          questions={snapshot.bank.questions}
          rawQuestion={activeItems[linkingIdx].raw_question}
          projectIds={activeItems[linkingIdx].project_ids ?? []}
          experienceIds={activeItems[linkingIdx].experience_ids ?? []}
          initialSelectedIds={personalItemLinkedIds(activeItems[linkingIdx])}
          onClose={() => setLinkingIdx(null)}
          onSave={(picked) => {
            const pickedSet = new Set(picked)
            const next = activeItems.map((it, i) => {
              if (i !== linkingIdx) return it
              const nextProj = new Set(it.project_ids ?? [])
              const nextExp = new Set(it.experience_ids ?? [])
              for (const qid of picked) {
                const q = qMap.get(qid)
                if (q?.section === '项目' && q.project_id) nextProj.add(q.project_id)
                if (q?.section === '实习/正职' && q.experience_id) nextExp.add(q.experience_id)
              }
              const keptFollowups = (it.linked_followups ?? []).filter((lf) => pickedSet.has(lf.question_id))
              return {
                ...it,
                question_id: picked[0] ?? '',
                linked_question_ids: picked,
                linked_followups: keptFollowups,
                project_ids: Array.from(nextProj),
                experience_ids: Array.from(nextExp),
              }
            })
            if (editingItems) {
              setDraftItems(next)
            } else {
              void saveItems(next, pi.project_review_status ?? 'confirmed')
            }
          }}
        />
      )}
    </div>
  )
}
