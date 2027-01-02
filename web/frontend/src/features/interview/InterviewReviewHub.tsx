import { bankReport, copyText, downloadMarkdown, exportPlan, freeReport, studyText } from './interviewExport'
import { useEffect, useMemo, useState } from 'react'
import {
  ArrowRight,
  CheckCircle2,
  ChevronDown,
  ChevronRight,
  Clock,
  Copy,
  Download,
  Play,
  RotateCcw,
  Search,
  Trash2,
  TriangleAlert,
  X,
} from 'lucide-react'
import { AnswerEvaluationBlock } from '@/components/AnswerEvaluationBlock'
import { DQButton, DQCard, DQIconButton, DQSegmented } from '@/components/dq'
import { AlgorithmNotesSection } from '@/features/library/AlgorithmNotesSection'
import { MarkdownRenderer } from '@/features/library/MarkdownRenderer'
import { interviewApi } from '@/lib/interviewApi'
import {
  bankSessionAverage,
  dailyQuizDisplayTitle,
  dailyQuizMasteryCounts,
  dailyQuizMasterySummary,
  interviewAttentionCount,
  isDailyQuizCompleted,
  isDailyQuizSession,
  nextRoundButtonTitle,
  stripReceiptFence,
  type BankSession,
  type FreeQuestionReview,
  type FreeSession,
  type MemorizationList,
} from '@/lib/interviewTypes'
import {
  followupFrequencyLabel,
  followupPersonalSeenCount,
  questionDisplayID,
  questionFollowups,
  type BankQuestion,
} from '@/lib/libraryTypes'
import { useAppStore } from '@/stores/useAppStore'
import { useInterviewStore } from '@/stores/useInterviewStore'
import { useLibraryStore } from '@/stores/useLibraryStore'

type HistoryRow =
  | {
      key: string
      kind: 'bank'
      createdAt: string
      title: string
      subtitle: string
      badge: string
      data: BankSession
    }
  | {
      key: string
      kind: 'free'
      createdAt: string
      title: string
      subtitle: string
      badge: string
      data: FreeSession
    }
  | {
      key: string
      kind: 'mem'
      createdAt: string
      title: string
      subtitle: string
      badge: string
      data: MemorizationList
    }

export function InterviewReviewHub() {
  const overview = useInterviewStore((s) => s.overview)
  const reviewSubTab = useInterviewStore((s) => s.reviewSubTab)
  const setReviewSubTab = useInterviewStore((s) => s.setReviewSubTab)
  const setModal = useInterviewStore((s) => s.setModal)

  if (!overview) return null
  const attentionCount = interviewAttentionCount(overview)

  return (
    <div className="flex h-full flex-col overflow-hidden">
      <div className="flex flex-wrap items-center justify-between gap-2 pb-3">
        <DQSegmented<'records' | 'review'>
          value={reviewSubTab}
          onChange={setReviewSubTab}
          options={[
            { value: 'records', title: '历史场次' },
            { value: 'review', title: attentionCount > 0 ? `到期与薄弱 (${attentionCount})` : '到期与薄弱' },
          ]}
        />
        {reviewSubTab === 'records' && (
          <DQButton
            icon={<Download className="h-3.5 w-3.5" />}
            onClick={() => setModal({ kind: 'importReceipt' })}
          >
            导入外部回执
          </DQButton>
        )}
      </div>

      <div className="min-h-0 flex-1 overflow-hidden">
        {reviewSubTab === 'records' ? <HistoryRecordsSplit /> : <DueAndWeakPanel />}
      </div>
    </div>
  )
}

function HistoryRecordsSplit() {
  const overview = useInterviewStore((s) => s.overview)!
  const selectedKey = useInterviewStore((s) => s.selectedHistoryKey)
  const openHistoryItem = useInterviewStore((s) => s.openHistoryItem)
  const setActiveBankSessionId = useInterviewStore((s) => s.setActiveBankSessionId)
  const setActiveFreeSessionId = useInterviewStore((s) => s.setActiveFreeSessionId)
  const run = useInterviewStore((s) => s.run)

  const rows: HistoryRow[] = useMemo(() => {
    const out: HistoryRow[] = []
    for (const s of overview.sessions) {
      const isQuiz = isDailyQuizSession(s)
      if (isQuiz && !isDailyQuizCompleted(s)) continue
      const avg = isQuiz ? null : bankSessionAverage(s)
      out.push({
        key: `bank:${s.session_id}`,
        kind: 'bank',
        createdAt: s.created_at || s.session_id,
        title: isQuiz ? dailyQuizDisplayTitle(s) : s.role || '知识库面试',
        subtitle: isQuiz
          ? dailyQuizMasterySummary(s)
          : `${(s.events ?? []).length} 题${avg !== null ? ` · 均分 ${avg}` : ''}${s.status === 'active' ? ' · 进行中' : ''}`,
        badge: '知识库',
        data: s,
      })
    }
    for (const f of overview.freeSessions) {
      const isExt = f.source === 'externalReceipt'
      const sc = f.resultSummary?.overallScore
      out.push({
        key: `free:${f.id}`,
        kind: 'free',
        createdAt: f.createdAt || f.id,
        title: f.companyName ? `${f.companyName} · ${f.role}` : f.role,
        subtitle: `${isExt ? '外部回执 · ' : ''}${f.roundTitle}${sc != null ? ` · ${sc} 分` : f.active ? ' · 进行中' : ''}`,
        badge: 'AI 面试',
        data: f,
      })
    }
    for (const m of overview.memorizations) {
      const sm = m.source_mode ?? ''
      const isGen = sm === 'ai_generate'
      const isTargeted = isGen || sm === 'ai_select' || sm === 'jd' || sm === 'custom'
      const hasJD = Boolean(m.jd_id) || sm === 'jd'
      out.push({
        key: `mem:${m.memorization_id}`,
        kind: 'mem',
        createdAt: m.created_at || m.day,
        title: isTargeted ? m.jd_title || m.title || `${m.role} 试卷` : `${m.role} 背诵清单`,
        subtitle: isGen
          ? `${(m.questions ?? []).length} 题 · AI 出题`
          : isTargeted
            ? `${(m.questions ?? []).length} 题 · ${hasJD ? 'JD 精选' : '题库精选'}`
            : `${(m.questions ?? []).length} 题 · 每日背诵`,
        badge: '背诵',
        data: m,
      })
    }
    return out.sort((a, b) => b.createdAt.localeCompare(a.createdAt))
  }, [overview])

  const [search, setSearch] = useState('')
  const [kindFilter, setKindFilter] = useState<'all' | 'bank' | 'free' | 'mem'>('all')

  const filteredRows = useMemo(() => {
    const q = search.trim().toLowerCase()
    return rows.filter((r) => {
      if (kindFilter !== 'all' && r.kind !== kindFilter) return false
      if (!q) return true
      return (
        r.title.toLowerCase().includes(q) ||
        r.subtitle.toLowerCase().includes(q) ||
        r.badge.toLowerCase().includes(q) ||
        r.createdAt.toLowerCase().includes(q)
      )
    })
  }, [rows, search, kindFilter])

  useEffect(() => {
    if (!selectedKey) return
    if (rows.some((r) => r.key === selectedKey) && !filteredRows.some((r) => r.key === selectedKey)) {
      setKindFilter('all')
      setSearch('')
    }
  }, [selectedKey, rows, filteredRows])

  const activeRow = filteredRows.find((r) => r.key === selectedKey) ?? filteredRows[0] ?? null

  if (rows.length === 0) {
    return (
      <DQCard className="flex h-full items-center justify-center text-[13px] text-dq-secondary">
        暂无历史场次，去「练习」发起第一场模拟面试或背诵清单吧。
      </DQCard>
    )
  }

  return (
    <div className="grid h-full grid-cols-1 grid-rows-[minmax(120px,28%)_minmax(0,1fr)] gap-4 md:grid-rows-1 md:grid-cols-[248px_minmax(0,1fr)]">
      {/* Left History List */}
      <div className="flex min-h-0 flex-col gap-2">
        <div className="flex items-center gap-1.5 rounded-[8px] border border-dq-line bg-dq-surface px-2.5 py-1.5">
          <Search className="h-3.5 w-3.5 shrink-0 text-dq-secondary" />
          <input
            type="text"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="搜索公司、岗位或日期…"
            className="min-w-0 flex-1 bg-transparent text-[12px] text-dq-ink outline-none placeholder:text-dq-secondary"
          />
          {search && (
            <button
              type="button"
              onClick={() => setSearch('')}
              className="text-dq-secondary hover:text-dq-ink cursor-pointer"
              aria-label="清空搜索"
            >
              <X className="h-3.5 w-3.5" />
            </button>
          )}
        </div>
        <div className="flex flex-wrap items-center gap-1">
          {(
            [
              ['all', '全部'],
              ['bank', '知识库'],
              ['free', 'AI 面试'],
              ['mem', '背诵'],
            ] as const
          ).map(([k, label]) => (
            <button
              key={k}
              type="button"
              onClick={() => setKindFilter(k)}
              className={`rounded-full px-2.5 py-0.5 text-[11px] transition-colors cursor-pointer ${
                kindFilter === k
                  ? 'bg-dq-soft font-semibold text-dq-accent'
                  : 'text-dq-secondary hover:bg-dq-hover hover:text-dq-ink'
              }`}
            >
              {label}
            </button>
          ))}
        </div>
        <div className="min-h-0 flex-1 overflow-y-auto space-y-1">
          {filteredRows.length === 0 ? (
            <div className="py-8 text-center text-[12px] text-dq-secondary">无匹配记录</div>
          ) : (
            filteredRows.map((row) => {
              const selected = row.key === activeRow?.key
              const ts = row.createdAt.replace('T', ' ').slice(0, 16)
              return (
                <button
                  key={row.key}
                  type="button"
                  onClick={() => openHistoryItem(row.key)}
                  className={`block w-full rounded-[8px] px-2.5 py-2 text-left transition-colors cursor-pointer ${
                    selected ? 'bg-dq-accent-fill text-white' : 'text-dq-ink hover:bg-dq-hover'
                  }`}
                >
                  <div className="flex items-center justify-between gap-1.5">
                    <span
                      className={`rounded-full px-1.5 py-[1px] text-[10px] font-medium ${
                        selected ? 'bg-white/20 text-white' : 'bg-dq-soft text-dq-accent'
                      }`}
                    >
                      {row.badge}
                    </span>
                    <span className={`dq-tabular text-[10px] ${selected ? 'text-white/75' : 'text-dq-secondary'}`}>
                      {ts}
                    </span>
                  </div>
                  <div className="mt-1 truncate text-[12.5px] font-semibold">{row.title}</div>
                  <div className={`truncate text-[11px] ${selected ? 'text-white/80' : 'text-dq-secondary'}`}>
                    {row.subtitle}
                  </div>
                </button>
              )
            })
          )}
        </div>
      </div>

      {/* Right Detail Pane */}
      <div key={activeRow?.key} className="min-h-0 overflow-y-auto break-words pr-2">
        {activeRow?.kind === 'bank' && (
          <BankSessionReview
            session={activeRow.data}
            onResume={() => setActiveBankSessionId(activeRow.data.session_id)}
            onDelete={() =>
              void run(() => interviewApi.deleteBankSession(activeRow.data.session_id), '已删除面试记录')
            }
          />
        )}
        {activeRow?.kind === 'free' && (
          <FreeSessionReview
            session={activeRow.data}
            onResume={() => setActiveFreeSessionId(activeRow.data.id)}
            onDelete={() =>
              void run(() => interviewApi.deleteFreeSession(activeRow.data.id), '已删除自由面试记录')
            }
          />
        )}
        {activeRow?.kind === 'mem' && (
          <MemorizationListReview
            list={activeRow.data}
            onDelete={() =>
              void run(() => interviewApi.deleteMemorization(activeRow.data.memorization_id), '已删除背诵清单')
            }
          />
        )}
      </div>
    </div>
  )
}

function ReportActions({ name, make }: { name: string; make: () => string }) {
  return (
    <>
      <DQIconButton title="复制内容" onClick={() => void copyText(make())}>
        <Copy className="size-4" />
      </DQIconButton>
      <DQIconButton title="导出 Markdown" onClick={() => downloadMarkdown(name, make())}>
        <Download className="size-4" />
      </DQIconButton>
    </>
  )
}

function BankSessionReview({
  session,
  onResume,
  onDelete,
}: {
  session: BankSession
  onResume: () => void
  onDelete: () => void
}) {
  const [openRefs, setOpenRefs] = useState<Record<string, boolean>>({})
  const passScore = Number(useInterviewStore((s) => s.overview?.config.pass_score ?? 60))
  const isQuiz = isDailyQuizSession(session)
  const avg = isQuiz ? null : bankSessionAverage(session)
  const events = session.events ?? []
  const mastery = isQuiz ? dailyQuizMasteryCounts(session) : null
  const weakCount = events.filter(
    (ev) => typeof ev.score === 'number' && ev.score < passScore && ev.disposition !== 'known' && ev.disposition !== 'skipped',
  ).length

  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="text-[20px] font-semibold text-dq-ink">
            {isQuiz ? dailyQuizDisplayTitle(session) : `${session.role} · 知识库模拟面试`}
          </h2>
          <div className="dq-tabular mt-1 text-[12px] text-dq-secondary">
            {session.created_at.replace('T', ' ').slice(0, 16)} ·{' '}
            {isQuiz
              ? dailyQuizMasterySummary(session)
              : `共 ${events.length} 题${avg !== null ? ` · 均分 ${avg} 分` : ''}`}
          </div>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          {session.status === 'finished' && (
            <ReportActions
              name={isQuiz ? dailyQuizDisplayTitle(session) : session.role + ' · 面试复盘'}
              make={() => bankReport(session)}
            />
          )}
          <DQButton onClick={() => exportPlan(session)}>导出背诵清单</DQButton>
          {session.status === 'active' && !isQuiz && (
            <DQButton prominent icon={<Play className="h-3.5 w-3.5" />} onClick={onResume}>
              继续面试
            </DQButton>
          )}
          <DQIconButton
            onClick={() => {
              if (window.confirm('确定删除这条记录？此操作无法撤销。')) onDelete()
            }}
            title="删除记录"
          >
            <Trash2 className="h-4 w-4 text-dq-danger" />
          </DQIconButton>
        </div>
      </div>

      {session.status === 'finished' && isQuiz && mastery ? (
        <div className="rounded-[12px] border border-dq-line bg-dq-surface p-4">
          <div className="flex flex-wrap gap-x-6 gap-y-2">
            <div>
              <div className="text-[11px] text-dq-secondary">熟练率</div>
              <div className="dq-tabular text-[20px] font-semibold text-dq-accent">
                {mastery.total > 0 ? Math.round((mastery.known * 100) / mastery.total) : 0}%
              </div>
            </div>
            <div>
              <div className="text-[11px] text-dq-secondary">总题数</div>
              <div className="dq-tabular text-[20px] font-semibold text-dq-ink">{mastery.total} 题</div>
            </div>
            <div>
              <div className="text-[11px] text-dq-secondary">熟练</div>
              <div className="dq-tabular text-[20px] font-semibold text-dq-success">{mastery.known} 题</div>
            </div>
            <div>
              <div className="text-[11px] text-dq-secondary">模糊</div>
              <div className="dq-tabular text-[20px] font-semibold text-dq-warning">{mastery.vague} 题</div>
            </div>
            <div>
              <div className="text-[11px] text-dq-secondary">不会</div>
              <div className={`dq-tabular text-[20px] font-semibold ${mastery.unknown > 0 ? 'text-dq-danger' : 'text-dq-secondary'}`}>
                {mastery.unknown} 题
              </div>
            </div>
          </div>
        </div>
      ) : (
        session.status === 'finished' && (avg !== null || session.summary) && (
          <div className="rounded-[12px] border border-dq-line bg-dq-surface p-4 space-y-3">
            <div className="flex flex-wrap gap-x-6 gap-y-2">
              {avg !== null && (
                <div>
                  <div className="text-[11px] text-dq-secondary">综合得分</div>
                  <div className="dq-tabular text-[20px] font-semibold text-dq-accent">{Math.round(avg)}</div>
                </div>
              )}
              <div>
                <div className="text-[11px] text-dq-secondary">总提问数</div>
                <div className="dq-tabular text-[20px] font-semibold text-dq-ink">{events.length} 题</div>
              </div>
              {weakCount > 0 && (
                <div>
                  <div className="text-[11px] text-dq-secondary">薄弱题</div>
                  <div className="dq-tabular text-[20px] font-semibold text-dq-warning">{weakCount} 题</div>
                </div>
              )}
            </div>
            {session.summary && (
              <p className="text-[13px] leading-relaxed text-dq-ink whitespace-pre-wrap">{session.summary}</p>
            )}
          </div>
        )
      )}

      <div className="space-y-3">
        {events.map((ev, idx) => {
          const isFollowup = ev.section === '追问'
          const dispLabel =
            ev.disposition === 'known'
              ? { text: '自评熟练', cls: 'bg-dq-success/15 text-dq-success' }
              : ev.disposition === 'vague'
                ? { text: '自评模糊（短期复测）', cls: 'bg-dq-warning/15 text-dq-warning' }
                : ev.disposition === 'unknown'
                  ? { text: '自评不会（0 分 · 次日复习）', cls: 'bg-dq-danger/15 text-dq-danger' }
                  : ev.disposition === 'skipped'
                    ? { text: '已跳过', cls: 'bg-dq-surface text-dq-secondary' }
                    : null
          const refSnapshot = ev.reference_snapshot
          const hasRef = Boolean(
            (isFollowup && ev.reference_answer) ||
              refSnapshot?.memorization_answer?.trim() ||
              refSnapshot?.answer?.trim() ||
              ev.reference_answer,
          )
          return (
          <div key={ev.event_id} className="space-y-2 rounded-[10px] border border-dq-line bg-dq-canvas/55 p-3.5">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="flex items-center gap-2">
                <span className="dq-tabular rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-semibold text-dq-accent">
                  Q{String(idx + 1).padStart(2, '0')}
                </span>
                <span className="text-[11.5px] text-dq-secondary">
                  {ev.section} · {ev.topic}
                </span>
              </div>
              <div className="flex items-center gap-1.5">
                {dispLabel && (
                  <span className={`rounded-full px-2 py-0.5 text-[11px] font-medium ${dispLabel.cls}`}>
                    {dispLabel.text}
                  </span>
                )}
                {typeof ev.score === 'number' && (
                  <span
                    className={`dq-tabular rounded-full px-2.5 py-0.5 text-[11.5px] font-semibold ${
                      ev.score >= 80
                        ? 'bg-dq-success/15 text-dq-success'
                        : ev.score >= passScore
                          ? 'bg-dq-soft text-dq-accent'
                          : 'bg-dq-danger/15 text-dq-danger'
                    }`}
                  >
                    {ev.score} 分
                  </span>
                )}
              </div>
            </div>
            <div className="text-[14.5px] font-semibold text-dq-ink">{ev.title}</div>
            {ev.answer_text && (
              <div className="rounded-[8px] bg-dq-surface p-2.5 text-[12.5px] text-dq-ink whitespace-pre-wrap">
                <span className="font-semibold text-dq-secondary">你的作答：</span>
                {ev.answer_text}
              </div>
            )}
            {ev.feedback && (
              <div className="text-[12.5px] text-dq-ink">
                <span className="font-semibold text-dq-accent">评分依据：</span>
                {ev.feedback}
              </div>
            )}
            {(ev.missed ?? []).length > 0 && (
              <div className="text-[12px] text-dq-danger">遗漏点：{(ev.missed ?? []).join('；')}</div>
            )}
            {ev.improved && (
              <div className="rounded-[8px] bg-dq-soft/50 p-2.5 text-[12.5px] text-dq-ink">
                <span className="font-semibold text-dq-accent">改进说法：</span>
                {ev.improved}
              </div>
            )}
            {hasRef && (
              <div>
                <button
                  type="button"
                  onClick={() => setOpenRefs((m) => ({ ...m, [ev.event_id]: !m[ev.event_id] }))}
                  className="inline-flex items-center gap-1 text-[11.5px] font-medium text-dq-secondary hover:text-dq-accent cursor-pointer"
                >
                  {openRefs[ev.event_id] ? (
                    <ChevronDown className="h-3 w-3" />
                  ) : (
                    <ChevronRight className="h-3 w-3" />
                  )}
                  {isFollowup && ev.reference_answer ? '追问参考答案' : '参考答案与边界'}
                </button>
                {openRefs[ev.event_id] && (
                  <div className="mt-2 rounded-[8px] border border-dq-line bg-dq-surface p-3 space-y-2.5">
                    {!isFollowup && refSnapshot?.memorization_answer?.trim() ? (
                      <>
                        <div className="text-[11.5px] font-semibold text-dq-accent">口述速答</div>
                        <MarkdownRenderer markdown={refSnapshot.memorization_answer} compact />
                        {refSnapshot.answer?.trim() && (
                          <details className="rounded-[8px] border border-dq-line bg-dq-canvas/60 px-3 py-2">
                            <summary className="cursor-pointer text-[12px] font-medium text-dq-secondary select-none">
                              展开详细解析
                            </summary>
                            <div className="mt-2">
                              <MarkdownRenderer markdown={refSnapshot.answer} compact />
                            </div>
                          </details>
                        )}
                      </>
                    ) : (
                      <MarkdownRenderer
                        markdown={
                          (isFollowup && ev.reference_answer
                            ? ev.reference_answer
                            : refSnapshot?.answer || ev.reference_answer) || ''
                        }
                        compact
                      />
                    )}
                  </div>
                )}
              </div>
            )}
          </div>
          )
        })}
      </div>
    </div>
  )
}

function FreeSessionReview({
  session,
  onResume,
  onDelete,
}: {
  session: FreeSession
  onResume: () => void
  onDelete: () => void
}) {
  const [rawOpen, setRawOpen] = useState(false)
  const sum = session.resultSummary
  const passScore = Number(useInterviewStore((s) => s.overview?.config.pass_score ?? 60))
  const freeSessions = useInterviewStore((s) => s.overview?.freeSessions ?? [])
  const run = useInterviewStore((s) => s.run)
  const openHistoryItem = useInterviewStore((s) => s.openHistoryItem)
  const setModal = useInterviewStore((s) => s.setModal)
  const prevSession = session.previousSessionID
    ? freeSessions.find((s) => s.id === session.previousSessionID)
    : undefined

  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <div className="flex flex-wrap items-center gap-2">
            <span className="rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-semibold text-dq-accent">
              {session.source === 'externalReceipt' ? 'AI 面试 · 外部回执' : 'AI 面试'}
            </span>
            <span className="text-[11.5px] text-dq-secondary">
              {session.providerName} · {session.roundTitle}
            </span>
            {prevSession && (
              <button
                type="button"
                onClick={() => openHistoryItem(`free:${prevSession.id}`)}
                className="rounded-full bg-dq-soft/75 px-2 py-0.5 text-[11px] font-medium text-dq-accent hover:bg-dq-soft cursor-pointer"
                title="查看上一轮复盘"
              >
                续面自 · {prevSession.roundTitle}
              </button>
            )}
          </div>
          <h2 className="mt-1 text-[20px] font-semibold text-dq-ink">
            {session.companyName ? `${session.companyName} · ${session.role}` : session.role}
          </h2>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <ReportActions name={session.role + ' · 自由面试'} make={() => freeReport(session)} />
          {session.active ? (
            <DQButton prominent icon={<Play className="h-3.5 w-3.5" />} onClick={onResume}>
              继续面试
            </DQButton>
          ) : (
            <DQButton
              icon={<ArrowRight className="h-3.5 w-3.5" />}
              onClick={() => setModal({ kind: 'freeSetup', previousSessionId: session.id })}
            >
              {nextRoundButtonTitle(session.roundTitle)}
            </DQButton>
          )}
          <DQIconButton
            onClick={() => {
              if (window.confirm('确定删除这条记录？此操作无法撤销。')) onDelete()
            }}
            title="删除记录"
          >
            <Trash2 className="h-4 w-4 text-dq-danger" />
          </DQIconButton>
        </div>
      </div>

      {session.jobDescription && (
        <details className="rounded-[10px] border border-dq-line bg-dq-surface p-3 text-[13px]">
          <summary className="cursor-pointer">本场岗位 JD（{session.jobDescription.length} 字）</summary>
          <p className="mt-2 whitespace-pre-wrap">{session.jobDescription}</p>
        </details>
      )}
      {sum && (
        <div className="rounded-[12px] border border-dq-line bg-dq-surface p-4 space-y-3">
          <div className="flex flex-wrap gap-x-6 gap-y-2">
            {[
              ['综合得分', sum.overallScore, 'text-dq-accent'],
              ['JD 匹配度', sum.jdMatchScore != null ? sum.jdMatchScore + '%' : null, 'text-dq-success'],
              ['录用倾向', sum.hireRecommendation, 'text-dq-ink'],
              ['逐题复盘', (sum.questions ?? []).length + ' 题', 'text-dq-ink'],
              [
                '薄弱题',
                (sum.questions ?? []).filter((q) => q.score != null && q.score < passScore && !q.mastered).length +
                  ' 题',
                'text-dq-warning',
              ],
            ].map(
              ([label, value, color]) =>
                value != null && (
                  <div key={label}>
                    <div className="text-[11px] text-dq-secondary">{label}</div>
                    <div className={'dq-tabular text-[20px] font-semibold ' + color}>{value}</div>
                  </div>
                ),
            )}
          </div>
          {sum.summary && <p className="text-[13px] leading-relaxed whitespace-pre-wrap">{sum.summary}</p>}
        </div>
      )}
      {((sum?.jdMatchedHighlights ?? []).length > 0 || (sum?.jdGapItems ?? []).length > 0) && (
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          {(sum?.jdMatchedHighlights ?? []).length > 0 && (
            <div className="rounded-[10px] border border-dq-success/25 bg-dq-success/8 p-3 space-y-1">
              <div className="text-[11.5px] font-semibold text-dq-success">JD 契合亮点</div>
              {(sum?.jdMatchedHighlights ?? []).map((x, i) => (
                <div key={i} className="text-[12.5px] text-dq-ink">
                  · {x}
                </div>
              ))}
            </div>
          )}
          {(sum?.jdGapItems ?? []).length > 0 && (
            <div className="rounded-[10px] border border-dq-warning/25 bg-dq-warning/10 p-3 space-y-1">
              <div className="text-[11.5px] font-semibold text-dq-warning">JD 能力缺口</div>
              {(sum?.jdGapItems ?? []).map((x, i) => (
                <div key={i} className="text-[12.5px] text-dq-ink">
                  · {x}
                </div>
              ))}
            </div>
          )}
        </div>
      )}

      {(sum?.questions ?? []).length > 0 && (
        <div className="space-y-3">
          <h3 className="text-[14px] font-semibold text-dq-ink">逐题复盘</h3>
          {(sum?.questions ?? []).map((qr, i) => (
            <FreeQuestionCard
              key={qr.id || i}
              review={qr}
              index={i + 1}
              passScore={passScore}
              onToggleMastered={(mastered) =>
                void run(
                  () => interviewApi.setFreeQuestionMastered(session.id, qr.id, mastered),
                  mastered ? '已标记为掌握并移出薄弱列表' : '已恢复到薄弱题列表',
                )
              }
            />
          ))}
        </div>
      )}

      {/* Collapsible Full Conversation / Report */}
      {session.messages.length > 0 && (
        <div className="rounded-[10px] border border-dq-line bg-dq-canvas/55 overflow-hidden">
          <button
            type="button"
            onClick={() => setRawOpen((v) => !v)}
            className="flex w-full items-center gap-1.5 px-3.5 py-2.5 text-[12.5px] font-medium text-dq-secondary hover:text-dq-ink cursor-pointer"
          >
            {rawOpen ? <ChevronDown className="h-3.5 w-3.5" /> : <ChevronRight className="h-3.5 w-3.5" />}
            <span>查看完整对话与复盘原文（{session.messages.length} 条消息）</span>
          </button>
          {rawOpen && (
            <div className="space-y-3 border-t border-dq-line p-4">
              {session.messages.map((m) => (
                <div key={m.id} className="space-y-1">
                  <div className="text-[11px] font-semibold text-dq-accent">
                    {m.role === 'assistant' ? '面试官' : '我'}
                  </div>
                  <MarkdownRenderer markdown={stripReceiptFence(m.content)} compact />
                </div>
              ))}
            </div>
          )}
        </div>
      )}
    </div>
  )
}

function FreeQuestionCard({
  review,
  index,
  passScore = 60,
  onToggleMastered,
}: {
  review: FreeQuestionReview
  index: number
  passScore?: number
  onToggleMastered?: (mastered: boolean) => void
}) {
  const showToast = useAppStore((s) => s.showToast)
  const followUpItems =
    review.followUpAnswers && review.followUpAnswers.length > 0
      ? review.followUpAnswers
      : (review.followUps ?? []).map((question) => ({ question, answer: '' }))
  const canToggleMastered = Boolean(
    onToggleMastered && (review.mastered || (review.score != null && review.score < passScore)),
  )
  const mainReference = (review.referenceAnswer || review.improved || '').trim()
  const asked = (review.askedQuestion ?? '').trim()
  const trimmedTitle = review.title.trim()
  const hasCoveredOrMissed = (review.coveredPoints ?? []).length > 0 || (review.missed ?? []).length > 0
  const hasEvalBlock = hasCoveredOrMissed || Boolean(review.answerSummary?.trim()) || Boolean(review.feedback?.trim())

  return (
    <div className="space-y-3 rounded-[10px] border border-dq-line/75 bg-dq-surface/65 p-[18px]">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex flex-wrap items-center gap-1.5 min-w-0">
          <span className="dq-tabular shrink-0 rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-semibold text-dq-accent">
            {String(index).padStart(2, '0')}
          </span>
          {review.topic && (
            <span className="shrink-0 rounded-full border border-dq-line bg-dq-canvas px-2 py-0.5 text-[11px] font-medium text-dq-secondary">
              {review.topic}
            </span>
          )}
        </div>
        <div className="flex shrink-0 items-center gap-1.5">
          {canToggleMastered && onToggleMastered && (
            <button
              type="button"
              onClick={() => onToggleMastered(!review.mastered)}
              title={review.mastered ? '点击恢复到薄弱题列表' : '标记为已掌握并移出薄弱题列表'}
              className={`inline-flex items-center gap-1 rounded-full border px-2 py-0.5 text-[11px] font-medium transition-colors cursor-pointer ${
                review.mastered
                  ? 'border-dq-success/35 bg-dq-success/12 text-dq-success'
                  : 'border-dq-line bg-dq-canvas text-dq-secondary hover:border-dq-accent/40 hover:text-dq-accent'
              }`}
            >
              <CheckCircle2 className="h-3 w-3" />
              {review.mastered ? '已掌握' : '标记已掌握'}
            </button>
          )}
          {review.score != null && (
            <span
              className={`dq-tabular shrink-0 rounded-full px-2.5 py-0.5 text-[11.5px] font-semibold ${
                review.score >= 80
                  ? 'bg-dq-success/15 text-dq-success'
                  : review.score >= passScore || review.mastered
                    ? 'bg-dq-soft text-dq-accent'
                    : 'bg-amber-500/15 text-amber-600 dark:text-amber-400'
              }`}
            >
              {review.score} 分
            </span>
          )}
        </div>
      </div>

      <div className="space-y-1.5">
        <div className="break-words text-[15px] font-semibold leading-snug text-dq-ink">{review.title}</div>
        {asked && asked !== trimmedTitle && (
          <div className="text-[13px] leading-relaxed text-dq-secondary">{asked}</div>
        )}
      </div>

      {hasEvalBlock && (
        <div className="space-y-2 border-t border-dq-line/70 pt-3">
          {hasCoveredOrMissed ? (
            <AnswerEvaluationBlock coveredPoints={review.coveredPoints} missed={review.missed} />
          ) : (
            review.answerSummary?.trim() && <p className="text-[13px] text-dq-secondary">{review.answerSummary}</p>
          )}
          {review.feedback?.trim() && (
            <div className="text-[12.5px] leading-relaxed text-dq-secondary">{review.feedback}</div>
          )}
        </div>
      )}

      {mainReference && (
        <div className="space-y-2 border-t border-dq-line/70 pt-3">
          <div className="flex items-center justify-between gap-2">
            <span className="text-[11px] font-semibold text-dq-secondary">
              {followUpItems.length > 0 ? '主问题参考回答' : '参考回答'}
            </span>
            <DQIconButton
              title="复制参考回答"
              onClick={async () => {
                await navigator.clipboard.writeText(mainReference)
                showToast('已复制参考回答', 'success')
              }}
            >
              <Copy className="h-3 w-3" />
            </DQIconButton>
          </div>
          <MarkdownRenderer markdown={mainReference} />
        </div>
      )}

      {followUpItems.map((fu, fIdx) => (
        <div key={fIdx} className="space-y-2.5 border-t border-dq-line/75 pt-3">
          <div className="flex items-center justify-between gap-2">
            <span className="dq-tabular shrink-0 rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-semibold text-dq-accent">
              追问 {fIdx + 1}
            </span>
            {fu.answer?.trim() && (
              <DQIconButton
                title="复制追问参考回答"
                onClick={async () => {
                  await navigator.clipboard.writeText(fu.answer)
                  showToast('已复制追问参考回答', 'success')
                }}
              >
                <Copy className="h-3 w-3" />
              </DQIconButton>
            )}
          </div>
          <div className="break-words text-[15px] font-semibold leading-snug text-dq-ink">{fu.question}</div>
          {fu.answer?.trim() && <MarkdownRenderer markdown={fu.answer} />}
        </div>
      ))}
    </div>
  )
}

function MemorizationListReview({ list, onDelete }: { list: MemorizationList; onDelete: () => void }) {
  const bankQuestions = useLibraryStore((s) => s.snapshot?.bank.questions ?? [])
  const bankLookup = useMemo(() => new Map(bankQuestions.map((q) => [q.id, q])), [bankQuestions])
  const [expandedLinked, setExpandedLinked] = useState<Set<string>>(() => new Set())
  const sm = list.source_mode ?? ''
  const isGen = sm === 'ai_generate'
  const isTargeted = isGen || sm === 'ai_select' || sm === 'jd' || sm === 'custom'
  const heading =
    list.title ||
    (isGen
      ? `${list.jd_title || list.role} · AI 联动试卷`
      : isTargeted
        ? `${list.jd_title || list.role} · AI 精选试卷`
        : '当日背诵清单')
  const matches = list.jd_matches ?? {}
  const toggleLinked = (key: string) =>
    setExpandedLinked((prev) => {
      const next = new Set(prev)
      if (next.has(key)) next.delete(key)
      else next.add(key)
      return next
    })
  return (
    <div className="space-y-5">
      <div className="flex items-start justify-between gap-3">
        <h2 className="text-[22px] font-medium text-dq-ink">{heading}</h2>
        <div className="flex gap-2">
          <ReportActions
            name={
              isGen
                ? `${list.day} · ${list.jd_title || list.role} · AI联动试卷`
                : isTargeted
                  ? `${list.day} · ${list.jd_title || list.role} · AI精选试卷`
                  : list.day + ' · 背诵清单'
            }
            make={() =>
              studyText(
                isTargeted ? `${list.day} · ${heading}` : list.day + ' · ' + list.role,
                list.questions,
                list.reviews,
                isTargeted
                  ? {
                      summary: list.jd_summary,
                      requirements: list.jd_requirements,
                      gaps: list.jd_gaps,
                      matches: list.jd_matches,
                    }
                  : undefined,
              )
            }
          />
          <DQIconButton
            onClick={() => {
              if (window.confirm('确定删除这条记录？此操作无法撤销。')) onDelete()
            }}
            title="删除背诵清单"
          >
            <Trash2 className="h-4 w-4 text-dq-danger" />
          </DQIconButton>
        </div>
      </div>

      {isTargeted && (list.jd_summary || list.jd_requirements?.length || list.jd_gaps?.length) && (
        <DQCard radius={10} className="space-y-2 p-3 text-[12px]">
          {list.jd_summary && <div className="text-[13px] text-dq-ink">{list.jd_summary}</div>}
          {!!list.jd_requirements?.length && (
            <div className="text-dq-secondary">考察维度：{list.jd_requirements.join(' · ')}</div>
          )}
          {!!list.jd_gaps?.length && (
            <div className="flex items-start gap-1.5 text-dq-secondary">
              <TriangleAlert className="mt-0.5 h-3.5 w-3.5 shrink-0 text-dq-warning" />
              <span>建议补充：{list.jd_gaps.join('、')}</span>
            </div>
          )}
        </DQCard>
      )}

      <div className="divide-y divide-dq-line">
        {(list.questions ?? []).map((q, i) => {
          const match = matches[q.id]
          const linked = (q.related_ids ?? [])
            .map((id) => bankLookup.get(id))
            .filter((x): x is NonNullable<typeof x> => Boolean(x))
          return (
            <div key={q.id || i} className="py-5 first:pt-0 space-y-2.5">
              <div className="text-[11px] font-medium text-dq-accent">
                {String(i + 1).padStart(2, '0')} · {questionDisplayID(q)} · {q.section} · {q.topic || '未分类'}
              </div>
              <h3 className="text-[16px] font-medium text-dq-ink">{q.title}</h3>
              {match && (
                <div className="rounded-[8px] bg-dq-soft/75 px-2.5 py-1.5 text-[11.5px] text-dq-accent">
                  契合 {match.score} · {match.requirement ? `命中「${match.requirement}」 · ` : ''}
                  {match.reason}
                </div>
              )}
              {linked.length > 0 && (
                <div className="space-y-2">
                  <div className="flex flex-wrap items-center gap-1.5">
                    <span className="text-[11px] font-medium text-dq-secondary">联动原题</span>
                    {linked.map((lq) => {
                      const key = `${q.id}|${lq.id}`
                      const open = expandedLinked.has(key)
                      return (
                        <button
                          key={lq.id}
                          type="button"
                          title={lq.title}
                          onClick={() => toggleLinked(key)}
                          className={`inline-flex items-center gap-1 rounded-full border px-2 py-0.5 text-[11px] font-medium transition-colors cursor-pointer ${
                            open
                              ? 'border-dq-accent/45 bg-dq-soft text-dq-accent'
                              : 'border-dq-line bg-dq-surface text-dq-ink hover:bg-dq-hover'
                          }`}
                        >
                          <span>
                            {questionDisplayID(lq)} · {lq.title.slice(0, 20)}
                          </span>
                          {open ? <ChevronDown className="h-3 w-3" /> : <ChevronRight className="h-3 w-3" />}
                        </button>
                      )
                    })}
                  </div>
                  {linked
                    .filter((lq) => expandedLinked.has(`${q.id}|${lq.id}`))
                    .map((lq) => (
                      <div key={lq.id} className="rounded-[9px] border border-dq-line bg-dq-canvas p-3 space-y-2">
                        <div className="flex items-center justify-between gap-2">
                          <span className="text-[10.5px] font-semibold text-dq-accent">
                            {questionDisplayID(lq)} · {lq.section} · {lq.topic || '未分类'}
                          </span>
                          <button
                            type="button"
                            onClick={() => toggleLinked(`${q.id}|${lq.id}`)}
                            className="text-[11px] text-dq-secondary hover:text-dq-ink cursor-pointer"
                          >
                            收起
                          </button>
                        </div>
                        <div className="text-[13.5px] font-medium text-dq-ink">{lq.title}</div>
                        <MarkdownRenderer markdown={lq.answer || lq.memorization_answer || '答案待补充。'} compact />
                      </div>
                    ))}
                </div>
              )}
              {q.section === '算法' ? (
                <AlgorithmNotesSection question={q} readOnly />
              ) : (
                <>
                  {q.memorization_answer?.trim() ? (
                    <div className="space-y-2">
                      <div className="text-[11.5px] font-semibold text-dq-accent">口述速答</div>
                      <MarkdownRenderer markdown={q.memorization_answer} compact />
                      {q.answer?.trim() && (
                        <details className="rounded-[8px] border border-dq-line bg-dq-canvas/60 px-3 py-2">
                          <summary className="cursor-pointer text-[12px] font-medium text-dq-secondary select-none">
                            展开详细解析
                          </summary>
                          <div className="mt-2">
                            <MarkdownRenderer markdown={q.answer} compact />
                          </div>
                        </details>
                      )}
                    </div>
                  ) : (
                    q.answer && <MarkdownRenderer markdown={q.answer} compact />
                  )}
                  {questionFollowups(q).map((f, fi) => {
                    const freqLabel = followupFrequencyLabel(f)
                    const isPersonal = followupPersonalSeenCount(f) > 0
                    return (
                      <div key={fi} className="rounded-[9px] bg-dq-canvas p-3 text-[12.5px]">
                        <div className="flex flex-wrap items-center gap-1.5">
                          <div className="font-semibold text-dq-accent">
                            追问 {fi + 1} · {f.q}
                          </div>
                          {freqLabel && (
                            <span
                              className={
                                isPersonal
                                  ? 'dq-tabular rounded-full bg-dq-soft px-2 py-[1px] text-[10.5px] font-semibold text-dq-accent'
                                  : 'dq-tabular rounded-full bg-dq-surface px-2 py-[1px] text-[10.5px] font-medium text-dq-secondary'
                              }
                            >
                              {freqLabel}
                            </span>
                          )}
                        </div>
                        {f.a && <p className="mt-1 text-dq-ink whitespace-pre-wrap">{f.a}</p>}
                      </div>
                    )
                  })}
                </>
              )}
            </div>
          )
        })}
      </div>
    </div>
  )
}

function BankQuestionDetailBody({ question }: { question?: BankQuestion }) {
  if (!question) return null
  if (question.section === '算法') return <AlgorithmNotesSection question={question} readOnly />
  const followups = questionFollowups(question)
  return (
    <div className="space-y-3">
      {question.memorization_answer?.trim() ? (
        <div className="space-y-2">
          <div className="text-[11.5px] font-semibold text-dq-accent">口述速答</div>
          <MarkdownRenderer markdown={question.memorization_answer} compact />
          {question.answer?.trim() && (
            <details className="rounded-[8px] border border-dq-line bg-dq-canvas/60 px-3 py-2">
              <summary className="cursor-pointer text-[12px] font-medium text-dq-secondary select-none">
                展开详细解析
              </summary>
              <div className="mt-2">
                <MarkdownRenderer markdown={question.answer} compact />
              </div>
            </details>
          )}
        </div>
      ) : (
        question.answer && <MarkdownRenderer markdown={question.answer} />
      )}
      {followups.map((f, fi) => {
        const freqLabel = followupFrequencyLabel(f)
        const isPersonal = followupPersonalSeenCount(f) > 0
        return (
          <div key={fi} className="rounded-[9px] bg-dq-canvas p-3 text-[12.5px]">
            <div className="flex flex-wrap items-center gap-1.5">
              <div className="font-semibold text-dq-accent">
                追问 {fi + 1} · {f.q}
              </div>
              {freqLabel && (
                <span
                  className={
                    isPersonal
                      ? 'dq-tabular rounded-full bg-dq-soft px-2 py-[1px] text-[10.5px] font-semibold text-dq-accent'
                      : 'dq-tabular rounded-full bg-dq-surface px-2 py-[1px] text-[10.5px] font-medium text-dq-secondary'
                  }
                >
                  {freqLabel}
                </span>
              )}
            </div>
            {f.a && <p className="mt-1 text-dq-ink whitespace-pre-wrap">{f.a}</p>}
          </div>
        )
      })}
    </div>
  )
}

function DueAndWeakPanel() {
  const overview = useInterviewStore((s) => s.overview)!
  const run = useInterviewStore((s) => s.run)
  const setActiveBankSessionId = useInterviewStore((s) => s.setActiveBankSessionId)
  const openHistoryItem = useInterviewStore((s) => s.openHistoryItem)
  const snapshot = useLibraryStore((s) => s.snapshot)

  const [sub, setSub] = useState<'due' | 'weak'>(() =>
    overview.due.length === 0 && overview.weak.length > 0 ? 'weak' : 'due',
  )
  const [selectedId, setSelectedId] = useState<string | null>(null)

  const passScore = Number(overview.config.pass_score ?? 60)
  const qMap = useMemo(
    () => new Map((snapshot?.bank.questions ?? []).map((q) => [q.id, q])),
    [snapshot?.bank.questions],
  )

  const startReviewSession = async (ids: string[]) => {
    if (ids.length === 0) return
    const ov = await run(
      () => interviewApi.startBankSession({ mode: 'review', customItems: ids }),
      `已开启 ${ids.length} 题专项复习`,
    )
    if (ov?.sessionId) setActiveBankSessionId(ov.sessionId)
  }

  const dueIds = overview.due.map((d) => d.questionID)
  const bankWeakIds = overview.weak.filter((w) => w.source === 'bank').map((w) => w.id)

  const activeDue = overview.due.find((d) => d.questionID === selectedId) ?? overview.due[0] ?? null
  const activeWeak = overview.weak.find((w) => w.id === selectedId) ?? overview.weak[0] ?? null

  return (
    <div className="flex h-full flex-col gap-3 overflow-hidden">
      {/* Top 3 Metric Cards */}
      <div className="grid grid-cols-3 gap-3 shrink-0">
        <MetricBox label="到期复述" value={`${overview.due.length}`} accent large />
        <MetricBox label="需要巩固" value={`${overview.weak.length}`} large />
        <MetricBox label="已练题目" value={`${overview.progress.practiced}`} large />
      </div>

      {/* Sub-toolbar */}
      <div className="flex flex-wrap items-center justify-between gap-2 shrink-0">
        <DQSegmented<'due' | 'weak'>
          value={sub}
          onChange={(v) => {
            setSub(v)
            setSelectedId(null)
          }}
          options={[
            { value: 'due', title: `到期复述 (${overview.due.length})` },
            { value: 'weak', title: `薄弱题 (${overview.weak.length})` },
          ]}
        />
        <DQButton
          disabled={(sub === 'due' ? dueIds : bankWeakIds).length === 0}
          icon={<RotateCcw className="h-3.5 w-3.5" />}
          onClick={() => void startReviewSession(sub === 'due' ? dueIds : bankWeakIds)}
        >
          开始复习
        </DQButton>
      </div>

      {/* 2-Column List & Detail */}
      <div className="grid min-h-0 flex-1 grid-cols-1 gap-3 md:grid-cols-[260px_1fr]">
        <DQCard className="min-h-0 overflow-y-auto p-2 space-y-1">
          {sub === 'due' ? (
            overview.due.length === 0 ? (
              <div className="py-12 text-center text-[12.5px] text-dq-secondary">今日无到期复述题目</div>
            ) : (
              overview.due.map((d) => {
                const sel = activeDue?.questionID === d.questionID
                return (
                  <button
                    key={d.questionID}
                    type="button"
                    onClick={() => setSelectedId(d.questionID)}
                    className={`block w-full rounded-[8px] px-2.5 py-2 text-left cursor-pointer ${
                      sel ? 'bg-dq-accent-fill text-white' : 'text-dq-ink hover:bg-dq-hover'
                    }`}
                  >
                    <div className="flex items-center justify-between gap-2">
                      <span className={`font-mono text-[10.5px] ${sel ? 'text-white/80' : 'text-dq-accent'}`}>
                        {d.displayID}
                      </span>
                      <span
                        className={`dq-tabular text-[11px] font-semibold ${sel ? 'text-white' : d.lastScore < passScore ? 'text-dq-warning' : 'text-dq-secondary'}`}
                      >
                        {d.lastScore} 分
                      </span>
                    </div>
                    <div className="mt-0.5 line-clamp-2 text-[12.5px] font-medium">{d.title}</div>
                    <div className={`mt-0.5 text-[10.5px] ${sel ? 'text-white/75' : 'text-dq-secondary'}`}>
                      到期 {d.dueDate} · 练过 {d.attempts} 次
                    </div>
                  </button>
                )
              })
            )
          ) : overview.weak.length === 0 ? (
            <div className="py-12 text-center text-[12.5px] text-dq-secondary">暂无低于及格线的薄弱题</div>
          ) : (
            overview.weak.map((w) => {
              const sel = activeWeak?.id === w.id
              return (
                <button
                  key={`${w.source}-${w.id}`}
                  type="button"
                  onClick={() => setSelectedId(w.id)}
                  className={`block w-full rounded-[8px] px-2.5 py-2 text-left cursor-pointer ${
                    sel ? 'bg-dq-accent-fill text-white' : 'text-dq-ink hover:bg-dq-hover'
                  }`}
                >
                  <div className="flex items-center justify-between gap-2">
                    <span
                      className={`rounded-full px-1.5 py-[1px] text-[10px] font-medium ${sel ? 'bg-white/20 text-white' : 'bg-dq-soft text-dq-accent'}`}
                    >
                      {w.source === 'bank' ? '知识库' : 'AI 面试'}
                    </span>
                    <span
                      className={`dq-tabular text-[11px] font-semibold ${sel ? 'text-white' : 'text-dq-warning'}`}
                    >
                      {w.score} 分
                    </span>
                  </div>
                  <div className="mt-1 line-clamp-2 text-[12.5px] font-medium">{w.title}</div>
                  <div className={`mt-0.5 truncate text-[10.5px] ${sel ? 'text-white/75' : 'text-dq-secondary'}`}>
                    {w.topic || w.sessionTitle || '—'}
                  </div>
                </button>
              )
            })
          )}
        </DQCard>

        <DQCard
          key={sub === 'due' ? `due:${activeDue?.questionID ?? ''}` : `weak:${activeWeak?.id ?? ''}`}
          className="min-h-0 overflow-y-auto p-5"
        >
          {sub === 'due' && activeDue ? (
            <div className="space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div className="flex items-center gap-2 text-[12px] text-dq-secondary">
                  <Clock className="h-3.5 w-3.5 text-dq-accent" />
                  <span>
                    到期日 {activeDue.dueDate} · 练过 {activeDue.attempts} 次 · 均分 {activeDue.average}
                  </span>
                </div>
                <DQButton onClick={() => void startReviewSession([activeDue.questionID])}>
                  复述这题
                </DQButton>
              </div>
              <h3 className="text-[17px] font-semibold text-dq-ink">{activeDue.title}</h3>
              <BankQuestionDetailBody question={qMap.get(activeDue.questionID)} />
            </div>
          ) : sub === 'weak' && activeWeak ? (
            activeWeak.source === 'bank' ? (
              <div className="space-y-4">
                <div className="flex items-center justify-between gap-2">
                  <span className="text-[12px] text-dq-warning font-medium">
                    当前均分 {activeWeak.score} 分（低于 {passScore} 分）
                  </span>
                  <DQButton onClick={() => void startReviewSession([activeWeak.id])}>
                    复述这题
                  </DQButton>
                </div>
                <h3 className="text-[17px] font-semibold text-dq-ink">{activeWeak.title}</h3>
                <BankQuestionDetailBody question={qMap.get(activeWeak.id)} />
              </div>
            ) : (
              <div className="space-y-4">
                <div className="flex items-center justify-between gap-3">
                  <div className="min-w-0 truncate text-[12px] text-dq-secondary">
                    来自 {activeWeak.sessionTitle} · {activeWeak.sessionDate}
                  </div>
                  <div className="flex shrink-0 items-center gap-2">
                    {activeWeak.sessionID && (
                      <DQButton onClick={() => openHistoryItem(`free:${activeWeak.sessionID}`)}>
                        查看原场复盘
                      </DQButton>
                    )}
                    {activeWeak.sessionID && (
                      <DQButton
                        icon={<CheckCircle2 className="h-3.5 w-3.5" />}
                        onClick={() =>
                          void run(
                            () => interviewApi.setFreeQuestionMastered(activeWeak.sessionID!, activeWeak.id, true),
                            '已标记为掌握并移出薄弱列表',
                          )
                        }
                      >
                        标记已掌握
                      </DQButton>
                    )}
                  </div>
                </div>
                {activeWeak.freeReview && <FreeQuestionCard review={activeWeak.freeReview} index={1} />}
              </div>
            )
          ) : (
            <div className="flex h-full items-center justify-center text-[13px] text-dq-secondary">
              选择左侧题目查看详情
            </div>
          )}
        </DQCard>
      </div>
    </div>
  )
}

function MetricBox({
  label,
  value,
  accent = false,
  large = false,
}: {
  label: string
  value: string
  accent?: boolean
  large?: boolean
}) {
  return (
    <div className="rounded-[12px] border border-dq-line bg-dq-surface px-4 py-3 shadow-[var(--dq-card-shadow)]">
      <div
        className={`dq-tabular font-semibold leading-tight ${large ? 'text-[26px]' : 'text-[20px]'} ${accent ? 'text-dq-accent' : 'text-dq-ink'}`}
      >
        {value}
      </div>
      <div className="mt-1 whitespace-nowrap text-[11.5px] text-dq-secondary">{label}</div>
    </div>
  )
}
