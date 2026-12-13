import { useMemo, useState } from 'react'
import {
  Check,
  CheckCircle2,
  ChevronDown,
  ChevronRight,
  Clock,
  Copy,
  Download,
  Play,
  RotateCcw,
  Trash2,
  XCircle,
} from 'lucide-react'
import { DQButton, DQCard, DQIconButton, DQSegmented } from '@/components/dq'
import { AlgorithmNotesSection } from '@/features/library/AlgorithmNotesSection'
import { MarkdownRenderer } from '@/features/library/MarkdownRenderer'
import { interviewApi } from '@/lib/interviewApi'
import {
  bankSessionAverage,
  stripReceiptFence,
  type BankSession,
  type FreeQuestionReview,
  type FreeSession,
  type MemorizationList,
} from '@/lib/interviewTypes'
import { questionDisplayID, questionFollowups } from '@/lib/libraryTypes'
import { useAppStore } from '@/stores/useAppStore'
import { useInterviewStore } from '@/stores/useInterviewStore'
import { useLibraryStore } from '@/stores/useLibraryStore'

type HistoryRow =
  | { key: string; kind: 'bank'; createdAt: string; title: string; subtitle: string; badge: string; data: BankSession }
  | { key: string; kind: 'free'; createdAt: string; title: string; subtitle: string; badge: string; data: FreeSession }
  | { key: string; kind: 'mem'; createdAt: string; title: string; subtitle: string; badge: string; data: MemorizationList }

export function InterviewReviewHub() {
  const overview = useInterviewStore((s) => s.overview)
  const reviewSubTab = useInterviewStore((s) => s.reviewSubTab)
  const setReviewSubTab = useInterviewStore((s) => s.setReviewSubTab)
  const setModal = useInterviewStore((s) => s.setModal)

  if (!overview) return null
  const freeWeakCount = overview.weak.filter((w) => w.source !== 'bank').length
  const attentionCount = overview.due.length + freeWeakCount

  return (
    <div className="flex h-full flex-col overflow-hidden">
      <div className="flex flex-wrap items-center justify-between gap-2 pb-3">
        <DQSegmented<'records' | 'review'>
          value={reviewSubTab}
          onChange={setReviewSubTab}
          options={[
            { value: 'records', title: '历史场次' },
            { value: 'review', title: `到期与薄弱 (${attentionCount})` },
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
      const avg = bankSessionAverage(s)
      out.push({
        key: `bank:${s.session_id}`,
        kind: 'bank',
        createdAt: s.created_at || s.session_id,
        title: s.role || '知识库面试',
        subtitle: `${(s.events ?? []).length} 题${avg !== null ? ` · 均分 ${avg}` : s.status === 'active' ? ' · 进行中' : ''}`,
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
        subtitle: `${f.roundTitle}${sc != null ? ` · ${sc} 分` : f.active ? ' · 进行中' : ''}`,
        badge: isExt ? '外部 AI' : '自由 AI',
        data: f,
      })
    }
    for (const m of overview.memorizations) {
      out.push({
        key: `mem:${m.memorization_id}`,
        kind: 'mem',
        createdAt: m.created_at || m.day,
        title: `${m.role} 背诵清单`,
        subtitle: `${(m.questions ?? []).length} 题 · ${m.day}`,
        badge: '背诵',
        data: m,
      })
    }
    return out.sort((a, b) => b.createdAt.localeCompare(a.createdAt))
  }, [overview])

  const activeRow = rows.find((r) => r.key === selectedKey) ?? rows[0] ?? null

  if (rows.length === 0) {
    return (
      <DQCard className="flex h-full items-center justify-center text-[13px] text-dq-secondary">
        暂无历史场次，去「练习」发起第一场模拟面试或背诵清单吧。
      </DQCard>
    )
  }

  return (
    <div className="grid h-full grid-cols-1 gap-3 md:grid-cols-[220px_1fr]">
      {/* Left History List */}
      <DQCard className="min-h-0 overflow-y-auto p-2 space-y-1">
        {rows.map((row) => {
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
        })}
      </DQCard>

      {/* Right Detail Pane */}
      <DQCard className="min-h-0 overflow-y-auto p-5">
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
      </DQCard>
    </div>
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
  const avg = bankSessionAverage(session)

  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="text-[20px] font-semibold text-dq-ink">{session.role} · 知识库模拟面试</h2>
          <div className="dq-tabular mt-1 text-[12px] text-dq-secondary">
            {session.created_at.replace('T', ' ').slice(0, 16)} · 共 {(session.events ?? []).length} 题
            {avg !== null ? ` · 均分 ${avg} 分` : ''}
          </div>
        </div>
        <div className="flex items-center gap-2">
          {session.status === 'active' && (
            <DQButton prominent icon={<Play className="h-3.5 w-3.5" />} onClick={onResume}>
              继续面试
            </DQButton>
          )}
          <DQIconButton onClick={onDelete} title="删除记录">
            <Trash2 className="h-4 w-4 text-dq-danger" />
          </DQIconButton>
        </div>
      </div>

      {session.summary && (
        <div className="rounded-[10px] border border-dq-accent/20 bg-dq-soft/55 p-3.5 space-y-1">
          <div className="text-[11.5px] font-semibold text-dq-accent">AI 整场总评</div>
          <p className="text-[13px] leading-relaxed text-dq-ink whitespace-pre-wrap">{session.summary}</p>
        </div>
      )}

      <div className="space-y-3">
        {(session.events ?? []).map((ev, idx) => (
          <div key={ev.event_id} className="space-y-2 rounded-[10px] border border-dq-line bg-dq-canvas/55 p-3.5">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="flex items-center gap-2">
                <span className="dq-tabular rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-semibold text-dq-accent">
                  Q{String(idx + 1).padStart(2, '0')}
                </span>
                <span className="text-[11.5px] text-dq-secondary">{ev.section} · {ev.topic}</span>
              </div>
              {typeof ev.score === 'number' && (
                <span
                  className={`dq-tabular rounded-full px-2.5 py-0.5 text-[11.5px] font-semibold ${
                    ev.score >= 80
                      ? 'bg-dq-success/15 text-dq-success'
                      : ev.score >= 60
                        ? 'bg-dq-soft text-dq-accent'
                        : 'bg-dq-danger/15 text-dq-danger'
                  }`}
                >
                  {ev.score} 分
                </span>
              )}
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
              <div className="text-[12px] text-dq-danger">
                遗漏点：{(ev.missed ?? []).join('；')}
              </div>
            )}
            {ev.improved && (
              <div className="rounded-[8px] bg-dq-soft/50 p-2.5 text-[12.5px] text-dq-ink">
                <span className="font-semibold text-dq-accent">改进说法：</span>
                {ev.improved}
              </div>
            )}
            {(ev.reference_snapshot?.answer || ev.reference_answer) && (
              <div>
                <button
                  type="button"
                  onClick={() => setOpenRefs((m) => ({ ...m, [ev.event_id]: !m[ev.event_id] }))}
                  className="inline-flex items-center gap-1 text-[11.5px] font-medium text-dq-secondary hover:text-dq-accent cursor-pointer"
                >
                  {openRefs[ev.event_id] ? <ChevronDown className="h-3 w-3" /> : <ChevronRight className="h-3 w-3" />}
                  参考答案与边界
                </button>
                {openRefs[ev.event_id] && (
                  <div className="mt-2 rounded-[8px] border border-dq-line bg-dq-surface p-3">
                    <MarkdownRenderer markdown={ev.reference_snapshot?.answer || ev.reference_answer || ''} compact />
                  </div>
                )}
              </div>
            )}
          </div>
        ))}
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

  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <div className="flex items-center gap-2">
            <span className="rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-semibold text-dq-accent">
              {session.source === 'externalReceipt' ? '外部 AI 回执' : '自由 AI 面试'}
            </span>
            <span className="text-[11.5px] text-dq-secondary">
              {session.providerName} · {session.roundTitle}
            </span>
          </div>
          <h2 className="mt-1 text-[20px] font-semibold text-dq-ink">
            {session.companyName ? `${session.companyName} · ${session.role}` : session.role}
          </h2>
        </div>
        <div className="flex items-center gap-2">
          {session.active && (
            <DQButton prominent icon={<Play className="h-3.5 w-3.5" />} onClick={onResume}>
              继续面试
            </DQButton>
          )}
          <DQIconButton onClick={onDelete} title="删除记录">
            <Trash2 className="h-4 w-4 text-dq-danger" />
          </DQIconButton>
        </div>
      </div>

      {/* Metrics Strip */}
      {sum && (
        <div className="grid grid-cols-2 gap-2.5 sm:grid-cols-4">
          <MetricBox label="综合得分" value={sum.overallScore != null ? `${sum.overallScore}` : '—'} accent />
          <MetricBox label="JD 匹配度" value={sum.jdMatchScore != null ? `${sum.jdMatchScore}` : '—'} />
          <MetricBox label="录用倾向" value={sum.hireRecommendation || '—'} />
          <MetricBox label="逐题复盘" value={`${(sum.questions ?? []).length} 题`} />
        </div>
      )}

      {sum?.summary && (
        <div className="rounded-[10px] border border-dq-accent/20 bg-dq-soft/55 p-3.5 text-[13px] leading-relaxed text-dq-ink">
          {sum.summary}
        </div>
      )}

      {((sum?.jdMatchedHighlights ?? []).length > 0 || (sum?.jdGapItems ?? []).length > 0) && (
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          {(sum?.jdMatchedHighlights ?? []).length > 0 && (
            <div className="rounded-[10px] border border-dq-success/25 bg-dq-success/8 p-3 space-y-1">
              <div className="text-[11.5px] font-semibold text-dq-success">JD 契合亮点</div>
              {(sum?.jdMatchedHighlights ?? []).map((x, i) => (
                <div key={i} className="text-[12.5px] text-dq-ink">· {x}</div>
              ))}
            </div>
          )}
          {(sum?.jdGapItems ?? []).length > 0 && (
            <div className="rounded-[10px] border border-dq-warning/25 bg-dq-warning/10 p-3 space-y-1">
              <div className="text-[11.5px] font-semibold text-dq-warning">JD 能力缺口</div>
              {(sum?.jdGapItems ?? []).map((x, i) => (
                <div key={i} className="text-[12.5px] text-dq-ink">· {x}</div>
              ))}
            </div>
          )}
        </div>
      )}

      {(sum?.questions ?? []).length > 0 && (
        <div className="space-y-3">
          <h3 className="text-[14px] font-semibold text-dq-ink">逐题复盘</h3>
          {(sum?.questions ?? []).map((qr, i) => (
            <FreeQuestionCard key={qr.id || i} review={qr} index={i + 1} />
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

function FreeQuestionCard({ review, index }: { review: FreeQuestionReview; index: number }) {
  const showToast = useAppStore((s) => s.showToast)
  return (
    <div className="space-y-2 rounded-[10px] border border-dq-line bg-dq-canvas/55 p-3.5">
      <div className="flex items-center justify-between gap-2">
        <div className="flex items-center gap-2 min-w-0">
          <span className="dq-tabular rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-semibold text-dq-accent">
            {String(index).padStart(2, '0')}
          </span>
          <span className="truncate text-[14px] font-semibold text-dq-ink">{review.title}</span>
          {review.topic && (
            <span className="shrink-0 rounded-full bg-dq-surface px-2 py-0.5 text-[10.5px] text-dq-secondary">
              {review.topic}
            </span>
          )}
        </div>
        {review.score != null && (
          <span
            className={`dq-tabular shrink-0 rounded-full px-2.5 py-0.5 text-[11.5px] font-semibold ${
              review.score >= 80
                ? 'bg-dq-success/15 text-dq-success'
                : review.score >= 60
                  ? 'bg-dq-soft text-dq-accent'
                  : 'bg-dq-danger/15 text-dq-danger'
            }`}
          >
            {review.score} 分
          </span>
        )}
      </div>

      {review.askedQuestion && (
        <div className="text-[12.5px] text-dq-secondary">提问：{review.askedQuestion}</div>
      )}
      {(review.coveredPoints ?? []).length > 0 && (
        <div className="flex flex-wrap gap-1.5 text-[11.5px]">
          {(review.coveredPoints ?? []).map((p, i) => (
            <span key={i} className="inline-flex items-center gap-1 rounded-full bg-dq-success/12 px-2 py-0.5 text-dq-success">
              <Check className="h-3 w-3" /> {p}
            </span>
          ))}
        </div>
      )}
      {(review.missed ?? []).length > 0 && (
        <div className="flex flex-wrap gap-1.5 text-[11.5px]">
          {(review.missed ?? []).map((p, i) => (
            <span key={i} className="inline-flex items-center gap-1 rounded-full bg-dq-danger/12 px-2 py-0.5 text-dq-danger">
              <XCircle className="h-3 w-3" /> {p}
            </span>
          ))}
        </div>
      )}
      {review.feedback && <div className="text-[12.5px] text-dq-ink">{review.feedback}</div>}
      {review.referenceAnswer && (
        <div className="rounded-[8px] bg-dq-surface p-2.5 space-y-1">
          <div className="flex items-center justify-between">
            <span className="text-[11px] font-semibold text-dq-accent">标准参考答案</span>
            <DQIconButton
              onClick={async () => {
                await navigator.clipboard.writeText(review.referenceAnswer || '')
                showToast('已复制参考答案', 'success')
              }}
            >
              <Copy className="h-3 w-3" />
            </DQIconButton>
          </div>
          <p className="text-[12.5px] leading-relaxed text-dq-ink whitespace-pre-wrap">{review.referenceAnswer}</p>
        </div>
      )}
    </div>
  )
}

function MemorizationListReview({ list, onDelete }: { list: MemorizationList; onDelete: () => void }) {
  return (
    <div className="space-y-5">
      <div className="flex items-start justify-between gap-3">
        <div>
          <h2 className="text-[22px] font-medium text-dq-ink">当日背诵清单</h2>
          <div className="dq-tabular mt-1 text-[12px] text-dq-secondary">
            {list.day} · {list.role} · 共 {(list.questions ?? []).length} 题
          </div>
        </div>
        <DQIconButton onClick={onDelete} title="删除背诵清单">
          <Trash2 className="h-4 w-4 text-dq-danger" />
        </DQIconButton>
      </div>

      <div className="divide-y divide-dq-line">
        {(list.questions ?? []).map((q, i) => (
          <div key={q.id || i} className="py-5 first:pt-0 space-y-2.5">
            <div className="text-[11px] font-medium text-dq-accent">
              {String(i + 1).padStart(2, '0')} · {questionDisplayID(q)} · {q.section} · {q.topic || '未分类'}
            </div>
            <h3 className="text-[16px] font-medium text-dq-ink">{q.title}</h3>
            {q.section === '算法' ? (
              <AlgorithmNotesSection question={q} readOnly />
            ) : (
              <>
                {q.answer && <MarkdownRenderer markdown={q.answer} compact />}
                {questionFollowups(q).map((f, fi) => (
                  <div key={fi} className="rounded-[9px] bg-dq-canvas p-3 text-[12.5px]">
                    <div className="font-semibold text-dq-accent">追问 {fi + 1} · {f.q}</div>
                    {f.a && <p className="mt-1 text-dq-ink whitespace-pre-wrap">{f.a}</p>}
                  </div>
                ))}
              </>
            )}
          </div>
        ))}
      </div>
    </div>
  )
}

function DueAndWeakPanel() {
  const overview = useInterviewStore((s) => s.overview)!
  const run = useInterviewStore((s) => s.run)
  const setActiveBankSessionId = useInterviewStore((s) => s.setActiveBankSessionId)
  const openHistoryItem = useInterviewStore((s) => s.openHistoryItem)
  const snapshot = useLibraryStore((s) => s.snapshot)

  const [sub, setSub] = useState<'due' | 'weak'>('due')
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
          prominent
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
                      <span className={`dq-tabular text-[11px] font-semibold ${sel ? 'text-white' : d.lastScore < passScore ? 'text-dq-warning' : 'text-dq-secondary'}`}>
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
                    <span className={`rounded-full px-1.5 py-[1px] text-[10px] font-medium ${sel ? 'bg-white/20 text-white' : 'bg-dq-soft text-dq-accent'}`}>
                      {w.source === 'bank' ? '题库' : w.source === 'external' ? '外部 AI' : '自由 AI'}
                    </span>
                    <span className={`dq-tabular text-[11px] font-semibold ${sel ? 'text-white' : 'text-dq-warning'}`}>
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

        <DQCard className="min-h-0 overflow-y-auto p-5">
          {sub === 'due' && activeDue ? (
            <div className="space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div className="flex items-center gap-2 text-[12px] text-dq-secondary">
                  <Clock className="h-3.5 w-3.5 text-dq-accent" />
                  <span>到期日 {activeDue.dueDate} · 练过 {activeDue.attempts} 次 · 均分 {activeDue.average}</span>
                </div>
                <DQButton prominent onClick={() => void startReviewSession([activeDue.questionID])}>
                  复述这题
                </DQButton>
              </div>
              <h3 className="text-[17px] font-semibold text-dq-ink">{activeDue.title}</h3>
              {qMap.get(activeDue.questionID)?.answer && (
                <MarkdownRenderer markdown={qMap.get(activeDue.questionID)!.answer!} />
              )}
            </div>
          ) : sub === 'weak' && activeWeak ? (
            activeWeak.source === 'bank' ? (
              <div className="space-y-4">
                <div className="flex items-center justify-between gap-2">
                  <span className="text-[12px] text-dq-warning font-medium">
                    当前均分 {activeWeak.score} 分（低于 {passScore} 分）
                  </span>
                  <DQButton prominent onClick={() => void startReviewSession([activeWeak.id])}>
                    复述这题
                  </DQButton>
                </div>
                <h3 className="text-[17px] font-semibold text-dq-ink">{activeWeak.title}</h3>
                {qMap.get(activeWeak.id)?.answer && (
                  <MarkdownRenderer markdown={qMap.get(activeWeak.id)!.answer!} />
                )}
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
                        prominent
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
      <div className={`dq-tabular font-semibold leading-tight ${large ? 'text-[26px]' : 'text-[20px]'} ${accent ? 'text-dq-accent' : 'text-dq-ink'}`}>
        {value}
      </div>
      <div className="mt-1 whitespace-nowrap text-[11.5px] text-dq-secondary">{label}</div>
    </div>
  )
}
