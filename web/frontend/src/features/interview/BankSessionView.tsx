import { exportPlan } from './interviewExport'
import { useEffect, useRef, useState } from 'react'
import {
  ArrowRight,
  CheckCircle2,
  ChevronDown,
  MessageSquareQuote,
  MoreHorizontal,
  ArrowUp,
  Sparkles,
  Trash2,
} from 'lucide-react'
import { DQButton, DQCard, DQIconButton } from '@/components/dq'
import { MarkdownRenderer } from '@/features/library/MarkdownRenderer'
import { interviewApi } from '@/lib/interviewApi'
import type { BankSession } from '@/lib/interviewTypes'
import { questionFollowups } from '@/lib/libraryTypes'
import { useInterviewStore } from '@/stores/useInterviewStore'

export function BankSessionView({ session }: { session: BankSession }) {
  const run = useInterviewStore((s) => s.run)
  const setActiveBankSessionId = useInterviewStore((s) => s.setActiveBankSessionId)
  const openHistoryItem = useInterviewStore((s) => s.openHistoryItem)

  const pendingId = session.events?.find((e) => !e.disposition)?.event_id
  const draftKey = pendingId ? `interview:${session.session_id}:${pendingId}` : ''
  const [answer, setAnswer] = useState(() => (draftKey ? sessionStorage.getItem(draftKey) ?? '' : ''))
  useEffect(() => {
    setAnswer(draftKey ? sessionStorage.getItem(draftKey) ?? '' : '')
  }, [draftKey])
  function updateAnswer(value: string) {
    setAnswer(value)
    if (!draftKey) return
    if (value) sessionStorage.setItem(draftKey, value)
    else sessionStorage.removeItem(draftKey)
  }
  const [submitting, setSubmitting] = useState(false)
  const [menuOpen, setMenuOpen] = useState(false)
  const [followupMenuOpen, setFollowupMenuOpen] = useState(false)
  const scrollRef = useRef<HTMLDivElement>(null)

  const events = session.events ?? []
  const pending = events.find((e) => !e.disposition) ?? null
  const questions = events.filter((e) => e.section !== '追问')
  const lastEvent = questions.at(-1)
  const numbers = new Map(questions.map((q, i) => [q.event_id, i + 1]))
  const planTotal = session.plan?.items?.length ?? 0
  const reviewSet = new Set(session.plan?.reviews ?? [])

  const askedIds = new Set(events.map((e) => e.question_id).filter(Boolean))
  const hasMoreInPlan = planTotal > 0 && (session.plan?.items ?? []).some((id) => !askedIds.has(id))
  const cardFollowups =
    lastEvent && !pending && lastEvent.reference_snapshot
      ? questionFollowups(lastEvent.reference_snapshot).filter(
          (f) =>
            !events.some(
              (e) => e.section === '追问' && e.parent_question_id === lastEvent.question_id && e.title === f.q,
            ),
        )
      : []

  useEffect(() => {
    scrollRef.current?.scrollTo({ top: scrollRef.current.scrollHeight, behavior: 'smooth' })
  }, [events.length, pending?.event_id])

  useEffect(() => {
    if (!menuOpen && !followupMenuOpen) return
    const close = () => {
      setMenuOpen(false)
      setFollowupMenuOpen(false)
    }
    window.addEventListener('click', close)
    return () => window.removeEventListener('click', close)
  }, [menuOpen, followupMenuOpen])

  const submitAnswer = async (disposition: 'answered' | 'known' | 'unknown' | 'skipped') => {
    if (disposition === 'answered' && !answer.trim()) return
    setSubmitting(true)
    try {
      const ov = await run(() =>
        interviewApi.answerBankSession(session.session_id, {
          disposition,
          answerText: disposition === 'answered' ? answer.trim() : '',
        }),
      )
      if (ov) updateAnswer('')
    } finally {
      setSubmitting(false)
    }
  }

  const handleNext = async (extra = false) => {
    setSubmitting(true)
    try {
      await run(() => interviewApi.nextBankQuestion(session.session_id, extra))
    } finally {
      setSubmitting(false)
    }
  }

  const handleFinish = async (gradeWithAI: boolean) => {
    if (!gradeWithAI) {
      const empty = !events.some((e) => e.disposition)
      if (
        !window.confirm(
          empty ? '尚未作答，结束后将删除本场。确定结束？' : '确定不评分并结束本场？未作答的问题不会保存。',
        )
      )
        return
      if (empty) {
        if (await run(() => interviewApi.deleteBankSession(session.session_id))) {
          updateAnswer('')
          setActiveBankSessionId(null)
        }
        return
      }
    }
    const ov = await run(
      () => interviewApi.finishBankSession(session.session_id, gradeWithAI),
      gradeWithAI ? '本场评分与复盘已生成' : '本场记录已保存',
      gradeWithAI ? '正在生成评分与复盘…' : undefined,
    )
    if (ov) {
      updateAnswer('')
      openHistoryItem(`bank:${session.session_id}`)
    }
  }

  return (
    <div className="flex h-full flex-col overflow-hidden bg-dq-canvas">
      {/* Header Bar */}
      <div className="flex flex-wrap items-center justify-between gap-2 pb-4">
        <div className="flex items-center gap-2.5 min-w-0">
          <span className="h-2 w-2 shrink-0 rounded-full bg-dq-success" />
          <span className="truncate text-[13.5px] font-semibold text-dq-ink">{session.role}</span>
          <span className="dq-tabular rounded-full bg-dq-soft px-2.5 py-0.5 text-[11px] font-medium text-dq-accent">
            {planTotal > 0 ? `${questions.length} / ${planTotal} 题` : `第 ${questions.length} 题`}
          </span>
        </div>

        <div className="flex items-center gap-2">
          <DQButton onClick={() => setActiveBankSessionId(null)}>暂存退出</DQButton>
          <DQButton
            disabled={!!pending || submitting}
            icon={<Sparkles className="h-3.5 w-3.5" />}
            onClick={() => void handleFinish(true)}
          >
            结束并评分
          </DQButton>

          <div className="relative" onClick={(e) => e.stopPropagation()}>
            <DQIconButton onClick={() => setMenuOpen((v) => !v)} title="更多操作">
              <MoreHorizontal className="h-4 w-4" />
            </DQIconButton>
            {menuOpen && (
              <div className="absolute right-0 top-full z-40 mt-1 w-44 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] text-dq-ink shadow-xl">
                <button
                  type="button"
                  onClick={() => {
                    setMenuOpen(false)
                    exportPlan(session)
                  }}
                  className="flex w-full rounded-[6px] px-2.5 py-1.5 hover:bg-dq-hover cursor-pointer"
                >
                  导出背诵清单
                </button>
                {!pending && (
                  <button
                    type="button"
                    onClick={() => {
                      setMenuOpen(false)
                      void handleNext(true)
                    }}
                    className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
                  >
                    追加一题
                  </button>
                )}
                <button
                  type="button"
                  onClick={() => {
                    setMenuOpen(false)
                    void handleFinish(false)
                  }}
                  className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
                >
                  不评分，结束并保存
                </button>
                <div className="my-1 h-px bg-dq-line" />
                <button
                  type="button"
                  onClick={async () => {
                    setMenuOpen(false)
                    if (
                      window.confirm('放弃并删除本场面试？此操作无法撤销。') &&
                      (await run(() => interviewApi.deleteBankSession(session.session_id), '已放弃并删除本场面试'))
                    ) {
                      updateAnswer('')
                      setActiveBankSessionId(null)
                    }
                  }}
                  className="flex w-full items-center gap-1.5 rounded-[6px] px-2.5 py-1.5 text-left text-dq-danger hover:bg-dq-hover cursor-pointer"
                >
                  <Trash2 className="h-3.5 w-3.5" />
                  放弃并删除本场
                </button>
              </div>
            )}
          </div>
        </div>
      </div>

      {/* Conversation Transcript */}
      <div ref={scrollRef} className="min-h-0 flex-1 overflow-y-auto px-0.5 py-3">
        <div className="w-full space-y-6">
          {events.map((ev) => {
            const isFollowup = ev.section === '追问'
            const isReview = Boolean(ev.question_id && reviewSet.has(ev.question_id))
            const respLabel =
              ev.disposition === 'answered'
                ? ev.answer_text
                : ev.disposition === 'known'
                  ? '熟练（自评已掌握）'
                  : ev.disposition === 'unknown'
                    ? '不会（已记入待复习）'
                    : ev.disposition === 'skipped'
                      ? '已跳过'
                      : ''
            return (
              <div key={ev.event_id} className="space-y-3">
                {/* Interviewer Question Bubble */}
                <div className="flex items-start gap-3">
                  <div className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full bg-dq-soft text-dq-accent">
                    <MessageSquareQuote className="h-3.5 w-3.5" />
                  </div>
                  <DQCard radius={14} className="min-w-0 max-w-[90%] space-y-2 p-3.5">
                    <div className="flex flex-wrap items-center gap-1.5 text-[11px]">
                      <span className="font-semibold text-dq-accent">
                        {isFollowup
                          ? '题卡追问'
                          : `问题 ${numbers.get(ev.event_id)}${isReview ? ' · 到期复述' : ''}`}
                      </span>
                    </div>
                    <div className="text-[15px] font-normal leading-[1.55] text-dq-ink">{ev.title}</div>
                  </DQCard>
                </div>

                {/* Candidate Response Bubble */}
                {ev.disposition && (
                  <div className="flex justify-end pl-16">
                    <div
                      className="max-w-full rounded-[14px] border border-dq-accent/20 px-4 py-2.5 text-[13.5px] leading-[1.6] text-dq-ink whitespace-pre-wrap"
                      style={{ backgroundColor: 'color-mix(in srgb, var(--dq-accent) 10%, var(--dq-surface))' }}
                    >
                      {respLabel}
                    </div>
                  </div>
                )}

                {ev.disposition &&
                  ((ev.section === '追问' && ev.reference_answer) ||
                    ev.reference_snapshot?.answer ||
                    ev.reference_answer) && (
                    <details className="ml-10 text-[12px] text-dq-secondary" open={ev.disposition === 'unknown'}>
                      <summary className="cursor-pointer">
                        {ev.section === '追问' && ev.reference_answer ? '追问参考答案' : '参考答案'}
                      </summary>
                      <div className="mt-2 rounded-[10px] border border-dq-line bg-dq-surface p-3">
                        <MarkdownRenderer
                          markdown={
                            (ev.section === '追问' && ev.reference_answer
                              ? ev.reference_answer
                              : ev.reference_snapshot?.answer || ev.reference_answer) || ''
                          }
                          compact
                        />
                      </div>
                    </details>
                  )}
              </div>
            )
          })}
        </div>
      </div>

      {/* Bottom Input / Next Bar */}
      <div className="pt-4">
        <div className="w-full">
          {pending ? (
            <DQCard radius={14} className="p-3 space-y-2">
              <textarea
                rows={4}
                value={answer}
                onChange={(e) => updateAnswer(e.target.value)}
                onKeyDown={(e) => {
                  if ((e.metaKey || e.ctrlKey) && e.key === 'Enter' && answer.trim() && !submitting) {
                    e.preventDefault()
                    void submitAnswer('answered')
                  }
                }}
                placeholder="输入你的回答…"
                className="w-full resize-none bg-transparent text-[13.5px] leading-[1.6] text-dq-ink outline-none placeholder:text-dq-secondary/60"
                autoFocus
              />
              <div className="flex flex-wrap items-center justify-between gap-2 pt-1">
                <div className="flex items-center gap-1.5">
                  <DQButton disabled={submitting} onClick={() => void submitAnswer('known')}>
                    <CheckCircle2 className="h-3.5 w-3.5 text-dq-success" />
                    熟练
                  </DQButton>
                  <DQButton disabled={submitting} onClick={() => void submitAnswer('unknown')}>
                    不会
                  </DQButton>
                  <DQButton disabled={submitting} onClick={() => void submitAnswer('skipped')}>
                    跳过
                  </DQButton>
                </div>
                <button
                  type="button"
                  disabled={!answer.trim() || submitting}
                  onClick={() => void submitAnswer('answered')}
                  title="发送回答 (⌘/Ctrl + Enter)"
                  className="flex h-[32px] w-[32px] items-center justify-center rounded-full bg-dq-accent-fill text-white shadow-sm hover:opacity-90 disabled:opacity-40 cursor-pointer"
                >
                  <ArrowUp className="h-3.5 w-3.5" />
                </button>
              </div>
            </DQCard>
          ) : (
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="relative" onClick={(e) => e.stopPropagation()}>
                {cardFollowups.length > 0 && (
                  <>
                    <DQButton onClick={() => setFollowupMenuOpen((v) => !v)}>
                      <span>题卡追问（{cardFollowups.length}）</span>
                      <ChevronDown className="h-3.5 w-3.5 text-dq-secondary" />
                    </DQButton>
                    {followupMenuOpen && (
                      <div className="absolute bottom-full left-0 z-40 mb-1.5 max-h-[40vh] overflow-y-auto w-[min(360px,75vw)] rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] shadow-2xl">
                        {cardFollowups.map((f, i) => (
                          <button
                            key={i}
                            type="button"
                            onClick={async () => {
                              setFollowupMenuOpen(false)
                              await run(() =>
                                interviewApi.addBankFollowup(session.session_id, {
                                  question: f.q,
                                  referenceAnswer: f.a,
                                  parentQuestionId: lastEvent?.question_id,
                                }),
                              )
                            }}
                            className="block w-full rounded-[7px] px-2.5 py-2 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                          >
                            {f.q}
                          </button>
                        ))}
                      </div>
                    )}
                  </>
                )}
              </div>

              <div className="flex items-center gap-2">
                {hasMoreInPlan ? (
                  <DQButton
                    prominent
                    disabled={submitting}
                    icon={<ArrowRight className="h-3.5 w-3.5" />}
                    onClick={() => void handleNext()}
                  >
                    下一题
                  </DQButton>
                ) : (
                  <>
                    <DQButton
                      prominent
                      icon={<Sparkles className="h-3.5 w-3.5" />}
                      onClick={() => void handleFinish(true)}
                    >
                      结束并评分
                    </DQButton>
                  </>
                )}
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  )
}
