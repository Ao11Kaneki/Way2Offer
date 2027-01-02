import { useEffect, useMemo, useState } from 'react'
import {
  BadgeCheck,
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  CircleAlert,
  CircleHelp,
  Eye,
  Keyboard,
  Plus,
  Send,
  Sparkles,
} from 'lucide-react'
import { AnswerEvaluationBlock } from '@/components/AnswerEvaluationBlock'
import { DQButton, DQCard, DQDialog, DQIconButton } from '@/components/dq'
import { MarkdownRenderer } from '@/features/library/MarkdownRenderer'
import type { BankSessionEvent } from '@/lib/interviewTypes'
import { questionDisplayID, questionFollowups } from '@/lib/libraryTypes'
import { useT } from '@/stores/useAppStore'
import { useDailyQuizStore } from '@/stores/useDailyQuizStore'

function eventTone(ev: BankSessionEvent): 'known' | 'vague' | 'unknown' | 'pending' {
  if (!ev.disposition || ev.disposition === 'skipped') return 'pending'
  if (ev.disposition === 'known') return 'known'
  if (ev.disposition === 'vague') return 'vague'
  if (ev.disposition === 'unknown') return 'unknown'
  const sc = ev.score ?? 80
  return sc >= 80 ? 'known' : sc >= 60 ? 'vague' : 'unknown'
}

export function DailyQuizSessionModal() {
  const t = useT()
  const modal = useDailyQuizStore((s) => s.modal)
  const setModal = useDailyQuizStore((s) => s.setModal)
  const overview = useDailyQuizStore((s) => s.overview)
  const session = useDailyQuizStore((s) => s.activeSession) ?? overview?.todaySession ?? null
  const busy = useDailyQuizStore((s) => s.busy)
  const submitAnswer = useDailyQuizStore((s) => s.submitAnswer)
  const startOrResume = useDailyQuizStore((s) => s.startOrResume)

  const open = modal === 'quiz' && session !== null
  const events = useMemo(() => (session?.events ?? []).filter((e) => e.section !== '追问'), [session?.events])
  const reviewSet = useMemo(() => new Set(session?.plan?.reviews ?? []), [session?.plan?.reviews])

  const [cursor, setCursor] = useState(0)
  const [showSummary, setShowSummary] = useState(false)
  const [revealed, setRevealed] = useState(false)
  const [typingMode, setTypingMode] = useState(false)
  const [draftAnswer, setDraftAnswer] = useState('')
  const [localAlgoHtml, setLocalAlgoHtml] = useState<Record<string, string>>({})

  useEffect(() => {
    if (!open || !session) return
    const firstPending = events.findIndex((e) => !e.disposition)
    if (firstPending >= 0) {
      setCursor(firstPending)
      setShowSummary(false)
      setRevealed(false)
    } else {
      setCursor(0)
      setShowSummary(true)
      setRevealed(true)
    }
    setTypingMode(false)
    setDraftAnswer('')
  }, [open, session?.session_id])

  const curEvent = events[cursor] ?? null
  const snap = curEvent?.reference_snapshot
  const algoSlug = snap?.slug?.trim() ?? ''
  const algoHtml = (algoSlug && (overview?.algorithmDescriptions[algoSlug] || localAlgoHtml[algoSlug])) || ''

  useEffect(() => {
    if (!open || !algoSlug || algoHtml) return
    let cancelled = false
    fetch(`/api/library/leetcode/${encodeURIComponent(algoSlug)}`, { credentials: 'same-origin' })
      .then((r) => (r.ok ? r.json() : null))
      .then((d) => {
        if (!cancelled && d?.html) setLocalAlgoHtml((prev) => ({ ...prev, [algoSlug]: d.html }))
      })
      .catch(() => {})
    return () => {
      cancelled = true
    }
  }, [open, algoSlug, algoHtml])

  useEffect(() => {
    if (!curEvent) return
    setRevealed(Boolean(curEvent.disposition))
    setTypingMode(curEvent.disposition === 'answered')
    setDraftAnswer(curEvent.answer_text ?? '')
  }, [cursor, curEvent?.event_id])

  const handleAssess = async (
    disposition: 'known' | 'vague' | 'unknown' | 'answered',
    gradeWithAI = false,
  ) => {
    if (!session || !curEvent || busy) return
    const updated = await submitAnswer(session.session_id, {
      eventId: curEvent.event_id,
      disposition,
      answerText: disposition === 'answered' ? draftAnswer.trim() : undefined,
      gradeWithAI,
    })
    if (!updated) return
    const nextEvents = (updated.events ?? []).filter((e) => e.section !== '追问')
    if (disposition === 'answered' && gradeWithAI) {
      setRevealed(true)
      return
    }
    const nextPending = nextEvents.findIndex((e, idx) => idx > cursor && !e.disposition)
    const fallbackPending = nextEvents.findIndex((e) => !e.disposition)
    const targetIdx = nextPending >= 0 ? nextPending : fallbackPending
    if (targetIdx >= 0) {
      setCursor(targetIdx)
      setRevealed(false)
      setTypingMode(false)
      setDraftAnswer('')
    } else {
      setShowSummary(true)
    }
  }

  useEffect(() => {
    if (!open || showSummary || !curEvent) return
    const onKey = (e: KeyboardEvent) => {
      const tag = (e.target as HTMLElement | null)?.tagName
      if (tag === 'TEXTAREA' || tag === 'INPUT') return
      if (e.code === 'Space' && !revealed) {
        e.preventDefault()
        setRevealed(true)
      } else if (revealed && !busy) {
        if (e.key === '1') void handleAssess('unknown')
        else if (e.key === '2') void handleAssess('vague')
        else if (e.key === '3') void handleAssess('known')
      }
      if (e.key === 'ArrowLeft' && cursor > 0) setCursor((c) => c - 1)
      if (e.key === 'ArrowRight' && cursor < events.length - 1) setCursor((c) => c + 1)
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  })

  if (!open || !session) return null

  const counts = events.reduce(
    (acc, ev) => {
      const tone = eventTone(ev)
      acc[tone]++
      return acc
    },
    { known: 0, vague: 0, unknown: 0, pending: 0 },
  )
  const answeredTotal = events.length - counts.pending
  const masteryPct = answeredTotal > 0 ? Math.round((counts.known * 100) / answeredTotal) : 0
  const followups = snap ? questionFollowups(snap) : []
  const isReview = Boolean(curEvent?.question_id && reviewSet.has(curEvent.question_id))
  const isAlgo = curEvent?.section === '算法'

  return (
    <DQDialog
      open={open}
      canvasBody
      workspace
      fitContent
      title={session.plan?.title || t('每日小测', 'Daily Quiz')}
      onClose={() => setModal(null)}
      width={720}
      maxHeight="88vh"
    >
      <div className="space-y-3.5">
        <div className="flex flex-wrap items-center justify-between gap-2 border-b border-dq-line pb-2.5">
          <div className="flex flex-wrap items-center gap-1">
            {events.map((ev, i) => {
              const tone = eventTone(ev)
              const active = !showSummary && i === cursor
              const cls =
                tone === 'known'
                  ? 'border-dq-success/45 bg-dq-success/12 text-dq-success'
                  : tone === 'vague'
                    ? 'border-dq-warning/45 bg-dq-warning/12 text-dq-warning'
                    : tone === 'unknown'
                      ? 'border-dq-danger/45 bg-dq-danger/12 text-dq-danger'
                      : 'border-dq-line bg-dq-canvas text-dq-secondary'
              return (
                <button
                  key={ev.event_id}
                  type="button"
                  onClick={() => {
                    setShowSummary(false)
                    setCursor(i)
                  }}
                  className={`dq-tabular h-6 min-w-[26px] rounded-[6px] border px-1.5 text-[11.5px] font-semibold cursor-pointer ${cls} ${
                    active ? 'ring-2 ring-dq-accent/55' : ''
                  }`}
                >
                  {i + 1}
                </button>
              )
            })}
          </div>
          {counts.pending === 0 && (
            <DQButton onClick={() => setShowSummary((v) => !v)}>
              {showSummary ? t('返回看题', 'Cards') : t('本场总结', 'Summary')}
            </DQButton>
          )}
        </div>

        {showSummary ? (
          <div className="space-y-4 py-2">
            <div className="flex flex-col items-center gap-1.5 rounded-[12px] border border-dq-line bg-dq-canvas py-5 text-center">
              <BadgeCheck className="h-8 w-8 text-dq-success" />
              <div className="text-[16px] font-semibold text-dq-ink">{t('本场小测已完成', 'Quiz Completed')}</div>
              <div className="dq-tabular text-[12.5px] text-dq-secondary">
                {t(
                  `熟练 ${counts.known} · 模糊 ${counts.vague} · 不会 ${counts.unknown}（熟练率 ${masteryPct}%）`,
                  `Mastered ${counts.known} · Fuzzy ${counts.vague} · Unknown ${counts.unknown} (${masteryPct}%)`,
                )}
              </div>
            </div>

            {events.some((e) => eventTone(e) !== 'known') && (
              <div className="space-y-1.5">
                <div className="text-[12px] font-semibold text-dq-secondary">
                  {t('待巩固题目', 'Flagged for Review')}
                </div>
                {events
                  .map((ev, idx) => ({ ev, idx }))
                  .filter(({ ev }) => eventTone(ev) !== 'known')
                  .map(({ ev, idx }) => (
                    <button
                      key={ev.event_id}
                      type="button"
                      onClick={() => {
                        setCursor(idx)
                        setShowSummary(false)
                      }}
                      className="flex w-full items-center justify-between gap-2 rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-left text-[12.5px] hover:bg-dq-hover cursor-pointer"
                    >
                      <span className="truncate font-medium text-dq-ink">
                        {idx + 1}. [{ev.section}] {ev.title}
                      </span>
                      <span
                        className={`shrink-0 rounded-full px-2 py-0.5 text-[11px] font-semibold ${
                          eventTone(ev) === 'unknown' ? 'bg-dq-danger/15 text-dq-danger' : 'bg-dq-warning/15 text-dq-warning'
                        }`}
                      >
                        {eventTone(ev) === 'unknown' ? t('不会', 'Unknown') : t('模糊', 'Fuzzy')}
                      </span>
                    </button>
                  ))}
              </div>
            )}

            <div className="flex items-center justify-end gap-2 pt-1">
              <DQButton disabled={busy} icon={<Plus className="h-3.5 w-3.5" />} onClick={() => void startOrResume({ extra: true })}>
                {t('再加练一组', 'Extra Round')}
              </DQButton>
              <DQButton prominent onClick={() => setModal(null)}>
                {t('完成并返回待办', 'Done')}
              </DQButton>
            </div>
          </div>
        ) : curEvent ? (
          <div className="space-y-3">
            <DQCard radius={12} className="space-y-2.5 p-4">
              <div className="flex flex-wrap items-center justify-between gap-2 text-[11.5px]">
                <div className="flex flex-wrap items-center gap-1.5">
                  <span className="rounded-[5px] bg-dq-soft px-2 py-0.5 font-semibold text-dq-accent">{curEvent.section}</span>
                  {curEvent.topic && <span className="text-dq-secondary">{curEvent.topic}</span>}
                  {snap && <span className="dq-tabular text-dq-secondary/75">{questionDisplayID(snap)}</span>}
                  {isReview && (
                    <span className="rounded-full bg-dq-warning/15 px-2 py-0.5 font-medium text-dq-warning">
                      {t('到期/错题复测', 'Review')}
                    </span>
                  )}
                  {snap?.difficulty && (
                    <span className="rounded-full border border-dq-line px-2 py-0.5 text-dq-secondary">{snap.difficulty}</span>
                  )}
                  {snap?.codetop_rank != null && snap.codetop_rank > 0 && (
                    <span className="dq-tabular rounded-full border border-dq-line px-2 py-0.5 text-dq-secondary">
                      CodeTop #{snap.codetop_rank}
                    </span>
                  )}
                </div>
                <div className="flex items-center gap-1">
                  <DQIconButton disabled={cursor <= 0} onClick={() => setCursor((c) => c - 1)}>
                    <ChevronLeft className="h-3.5 w-3.5" />
                  </DQIconButton>
                  <DQIconButton disabled={cursor >= events.length - 1} onClick={() => setCursor((c) => c + 1)}>
                    <ChevronRight className="h-3.5 w-3.5" />
                  </DQIconButton>
                </div>
              </div>

              <div className="text-[16px] font-semibold leading-[1.5] text-dq-ink">{curEvent.title}</div>

              {isAlgo && algoHtml && (
                <details className="rounded-[9px] border border-dq-line bg-dq-canvas px-3 py-2 text-[12.5px]" open={!revealed}>
                  <summary className="cursor-pointer font-medium text-dq-secondary">{t('题目描述', 'Problem Statement')}</summary>
                  <div
                    className="prose prose-sm mt-2 max-w-none text-dq-ink dark:prose-invert overflow-x-auto"
                    dangerouslySetInnerHTML={{ __html: algoHtml }}
                  />
                </details>
              )}
            </DQCard>

            {!revealed ? (
              <div className="space-y-2.5">
                {typingMode ? (
                  <DQCard radius={12} className="space-y-2 p-3">
                    <textarea
                      rows={4}
                      value={draftAnswer}
                      onChange={(e) => setDraftAnswer(e.target.value)}
                      placeholder={t('写下你的核心回答要点…', 'Type your key points…')}
                      className="w-full resize-none bg-transparent text-[13px] leading-[1.6] text-dq-ink outline-none"
                      autoFocus
                    />
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <DQButton onClick={() => setTypingMode(false)}>{t('改用直接翻卡自评', 'Use flashcard flip')}</DQButton>
                      <div className="flex items-center gap-1.5">
                        <DQButton
                          disabled={!draftAnswer.trim() || busy}
                          icon={<Send className="h-3.5 w-3.5" />}
                          onClick={() => void handleAssess('answered', false)}
                        >
                          {t('提交并对照答案', 'Save & Reveal')}
                        </DQButton>
                        <DQButton
                          prominent
                          disabled={!draftAnswer.trim() || busy}
                          icon={<Sparkles className="h-3.5 w-3.5" />}
                          onClick={() => void handleAssess('answered', true)}
                        >
                          {t('提交并 AI 判分', 'AI Grade')}
                        </DQButton>
                      </div>
                    </div>
                  </DQCard>
                ) : (
                  <div className="flex flex-wrap items-center justify-center gap-2.5 rounded-[12px] border border-dashed border-dq-line bg-dq-canvas/65 py-7">
                    <DQButton prominent icon={<Eye className="h-4 w-4" />} onClick={() => setRevealed(true)}>
                      {t('揭晓答案 (Space)', 'Reveal Answer (Space)')}
                    </DQButton>
                    {!isAlgo && (
                      <DQButton icon={<Keyboard className="h-3.5 w-3.5" />} onClick={() => setTypingMode(true)}>
                        {t('先写简答', 'Type Answer First')}
                      </DQButton>
                    )}
                  </div>
                )}
              </div>
            ) : (
              <div className="space-y-3">
                {curEvent.answer_text && (
                  <div className="rounded-[11px] border border-dq-accent/25 bg-dq-soft/45 p-3 space-y-1.5">
                    <div className="flex items-center justify-between text-[11.5px]">
                      <span className="font-semibold text-dq-accent">{t('你的作答', 'Your Answer')}</span>
                      {curEvent.score != null && (
                        <span className="dq-tabular font-semibold text-dq-accent">{curEvent.score} 分</span>
                      )}
                    </div>
                    <div className="whitespace-pre-wrap text-[13px] text-dq-ink">{curEvent.answer_text}</div>
                    {curEvent.feedback && <div className="text-[12px] text-dq-secondary">{curEvent.feedback}</div>}
                    <AnswerEvaluationBlock missed={curEvent.missed} />
                  </div>
                )}

                <div className="max-h-[42vh] space-y-2.5 overflow-y-auto rounded-[11px] border border-dq-line bg-dq-surface p-3.5">
                  {isAlgo ? (
                    (snap?.solutions ?? []).map((sol, si) => (
                      <div key={sol.id || si} className="space-y-1.5">
                        <div className="text-[12.5px] font-semibold text-dq-accent">{sol.name || `解法 ${si + 1}`}</div>
                        {sol.note && <MarkdownRenderer markdown={sol.note} compact />}
                        {sol.code && <MarkdownRenderer markdown={`\`\`\`\n${sol.code}\n\`\`\``} compact />}
                      </div>
                    ))
                  ) : (
                    <>
                      {snap?.memorization_answer?.trim() && (
                        <div className="space-y-1 rounded-[9px] bg-dq-soft/40 p-2.5">
                          <div className="text-[11px] font-semibold text-dq-accent">{t('口述背诵精要', 'Oral Key Points')}</div>
                          <MarkdownRenderer markdown={snap.memorization_answer} compact />
                        </div>
                      )}
                      {(snap?.answer?.trim() || curEvent.reference_answer) && (
                        <details open={!snap?.memorization_answer?.trim()}>
                          <summary className="cursor-pointer text-[12px] font-medium text-dq-secondary">
                            {t('完整参考答案', 'Full Reference Answer')}
                          </summary>
                          <div className="mt-1.5">
                            <MarkdownRenderer markdown={snap?.answer || curEvent.reference_answer || ''} compact />
                          </div>
                        </details>
                      )}
                      {followups.length > 0 && (
                        <details>
                          <summary className="cursor-pointer text-[12px] font-medium text-dq-secondary">
                            {t(`关联追问 (${followups.length})`, `Follow-ups (${followups.length})`)}
                          </summary>
                          <div className="mt-1.5 space-y-2">
                            {followups.map((f, fi) => (
                              <div key={fi} className="rounded-[8px] bg-dq-canvas p-2.5 space-y-1">
                                <div className="text-[12.5px] font-semibold text-dq-ink">Q: {f.q}</div>
                                {f.a && <MarkdownRenderer markdown={f.a} compact />}
                              </div>
                            ))}
                          </div>
                        </details>
                      )}
                    </>
                  )}
                </div>

                <div className="grid grid-cols-3 gap-2 pt-0.5">
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void handleAssess('unknown')}
                    className="flex items-center justify-center gap-1.5 rounded-[10px] border border-dq-danger/35 bg-dq-danger/10 py-2.5 text-[13px] font-semibold text-dq-danger hover:bg-dq-danger/18 disabled:opacity-45 cursor-pointer"
                  >
                    <CircleAlert className="h-4 w-4" />
                    <span>{t('1 · 不会', '1 · Unknown')}</span>
                  </button>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void handleAssess('vague')}
                    className="flex items-center justify-center gap-1.5 rounded-[10px] border border-dq-warning/40 bg-dq-warning/10 py-2.5 text-[13px] font-semibold text-dq-warning hover:bg-dq-warning/18 disabled:opacity-45 cursor-pointer"
                  >
                    <CircleHelp className="h-4 w-4" />
                    <span>{t('2 · 模糊', '2 · Fuzzy')}</span>
                  </button>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void handleAssess('known')}
                    className="flex items-center justify-center gap-1.5 rounded-[10px] border border-dq-success/40 bg-dq-success/12 py-2.5 text-[13px] font-semibold text-dq-success hover:bg-dq-success/20 disabled:opacity-45 cursor-pointer"
                  >
                    <CheckCircle2 className="h-4 w-4" />
                    <span>{t('3 · 熟练', '3 · Mastered')}</span>
                  </button>
                </div>
              </div>
            )}
          </div>
        ) : null}
      </div>
    </DQDialog>
  )
}
