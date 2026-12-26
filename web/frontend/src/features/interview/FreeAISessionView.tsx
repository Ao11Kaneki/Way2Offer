import { useEffect, useRef, useState } from 'react'
import { ArrowRight, Briefcase, CheckCircle2, Copy, MoreHorizontal, Send, Sparkles, Square, Trash2 } from 'lucide-react'
import { DQButton, DQCard, DQIconButton } from '@/components/dq'
import { MarkdownRenderer } from '@/features/library/MarkdownRenderer'
import { interviewApi } from '@/lib/interviewApi'
import {
  extractProgressTag,
  nextRoundButtonTitle,
  stripReceiptFence,
  stripStreamingReceipt,
  type FreeSession,
} from '@/lib/interviewTypes'
import { useAppStore } from '@/stores/useAppStore'
import { useInterviewStore } from '@/stores/useInterviewStore'

export function FreeAISessionView({ initialSession }: { initialSession: FreeSession }) {
  const loadOverview = useInterviewStore((s) => s.load)
  const run = useInterviewStore((s) => s.run)
  const setActiveFreeSessionId = useInterviewStore((s) => s.setActiveFreeSessionId)
  const openHistoryItem = useInterviewStore((s) => s.openHistoryItem)
  const setModal = useInterviewStore((s) => s.setModal)
  const showToast = useAppStore((s) => s.showToast)

  const [session, setSession] = useState<FreeSession>(initialSession)
  const draftKey = `free-interview:${initialSession.id}`
  const [input, setInput] = useState(() => sessionStorage.getItem(draftKey) ?? '')
  const updateInput = (value: string) => {
    setInput(value)
    if (value) sessionStorage.setItem(draftKey, value)
    else sessionStorage.removeItem(draftKey)
  }
  const [streaming, setStreaming] = useState(false)
  const [streamDraft, setStreamDraft] = useState('')
  const [err, setErr] = useState<string | null>(null)
  const [jdOpen, setJdOpen] = useState(false)
  const [menuOpen, setMenuOpen] = useState(false)

  const pendingSendRef = useRef<{ message: string; messageId: string; markFinishedAfterReply: boolean } | null>(null)
  const abortRef = useRef<AbortController | null>(null)
  const scrollRef = useRef<HTMLDivElement>(null)
  const startedRef = useRef<string | null>(null)

  const newClientMsgID = () =>
    typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function'
      ? crypto.randomUUID().toUpperCase()
      : `LOCAL-${Date.now()}-${Math.random().toString(16).slice(2, 10)}`

  useEffect(() => {
    if (!streaming && !pendingSendRef.current) {
      setSession(initialSession)
    }
  }, [initialSession, streaming])

  const sendStream = async (
    message?: string,
    markFinishedAfterReply = false,
    existingMessageId?: string,
  ) => {
    if (streaming) return
    const trimmed = message?.trim() || ''
    const messageId = trimmed ? (existingMessageId ?? newClientMsgID()) : ''
    pendingSendRef.current = { message: trimmed, messageId, markFinishedAfterReply }
    setErr(null)
    setStreaming(true)
    setStreamDraft('')

    if (trimmed) {
      setSession((prev) => {
        if (prev.messages.some((m) => m.id === messageId)) return prev
        return {
          ...prev,
          messages: [
            ...prev.messages,
            {
              id: messageId,
              role: 'user',
              content: trimmed,
              createdAt: new Date().toISOString(),
            },
          ],
        }
      })
    }

    const ctrl = new AbortController()
    abortRef.current = ctrl
    try {
      await interviewApi.streamFreeSession(
        session.id,
        { message: trimmed, messageId: messageId || undefined, markFinishedAfterReply },
        {
          onDelta: (delta) => setStreamDraft((prev) => prev + delta),
          onDone: (updated) => {
            pendingSendRef.current = null
            setSession(updated)
            setStreamDraft('')
            void loadOverview()
          },
          onError: (msg) => setErr(msg),
        },
        ctrl.signal,
      )
    } catch (e) {
      if ((e as Error).name === 'AbortError') setErr('已停止生成')
      else {
        setErr(e instanceof Error ? e.message : '流式连接中断')
      }
    } finally {
      abortRef.current = null
      setStreaming(false)
    }
  }

  // Auto-trigger opening question when newly created with 0 messages
  useEffect(() => {
    if (session.active && session.messages.length === 0 && startedRef.current !== session.id) {
      startedRef.current = session.id
      void sendStream('', false)
    }
  }, [session.id, session.active, session.messages.length])

  useEffect(() => {
    if (!menuOpen) return
    const close = () => setMenuOpen(false)
    window.addEventListener('click', close)
    return () => window.removeEventListener('click', close)
  }, [menuOpen])

  useEffect(() => {
    scrollRef.current?.scrollTo({ top: scrollRef.current.scrollHeight, behavior: 'smooth' })
  }, [session.messages.length, streamDraft])

  const displayTitle = session.companyName ? `${session.companyName} · ${session.role}` : session.role
  const progressTag = extractProgressTag(session.messages)

  const copyTranscript = async () => {
    const text = session.messages
      .map((m) => `### ${m.role === 'assistant' ? '面试官' : '我'}\n\n${stripReceiptFence(m.content)}`)
      .join('\n\n---\n\n')
    await navigator.clipboard.writeText(text)
    showToast('已复制整场对话与复盘记录', 'success')
  }

  return (
    <div className="flex h-full flex-col overflow-hidden bg-dq-canvas">
      {/* Header Bar */}
      <div className="relative flex flex-wrap items-center justify-between gap-3 border-b border-dq-line bg-dq-surface/85 px-5 py-2.5">
        <div className="flex min-w-0 w-full md:flex-1 items-center gap-2 overflow-hidden">
          <span className={`h-2 w-2 shrink-0 rounded-full ${session.active ? 'bg-dq-accent' : 'bg-dq-success'}`} />
          <span className="shrink-0 whitespace-nowrap rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-semibold text-dq-accent">
            自由 AI 面试
          </span>
          <span className="min-w-0 truncate text-[13.5px] font-semibold text-dq-ink">{displayTitle}</span>
          {session.jobDescription && (
            <DQIconButton active={jdOpen} onClick={() => setJdOpen((v) => !v)} title="查看关联 JD">
              <Briefcase className="h-3 w-3" />
              <span>JD</span>
            </DQIconButton>
          )}
          <span className="hidden truncate text-[11.5px] text-dq-secondary lg:inline">
            {session.providerName} · {session.modelName}
          </span>
          {progressTag && (
            <span className="dq-tabular shrink-0 whitespace-nowrap rounded-full border border-dq-accent/25 bg-dq-soft/70 px-2 py-0.5 text-[11px] font-medium text-dq-accent">
              {progressTag}
            </span>
          )}
        </div>

        <div className="flex shrink-0 items-center gap-2">
          <DQButton
            onClick={() => {
              abortRef.current?.abort()
              setActiveFreeSessionId(null)
            }}
          >
            {session.active ? '暂存退出' : '返回首页'}
          </DQButton>
          {session.active && (
            <>
              <DQButton
                disabled={streaming}
                icon={<Sparkles className="h-3.5 w-3.5 text-dq-accent" />}
                onClick={() => {
                  if (window.confirm('确定提前结束并让 AI 生成复盘？')) void sendStream('提前结束', true)
                }}
              >
                提前结束并复盘
              </DQButton>
              <div className="relative" onClick={(e) => e.stopPropagation()}>
                <DQIconButton onClick={() => setMenuOpen((v) => !v)} title="本场更多操作">
                  <MoreHorizontal className="h-4 w-4" />
                </DQIconButton>
                {menuOpen && (
                  <div className="absolute right-0 top-full z-40 mt-1 w-52 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] text-dq-ink shadow-xl">
                    <button
                      type="button"
                      onClick={async () => {
                        setMenuOpen(false)
                        if (!window.confirm('不等待 AI 总结，直接结束并保存到历史复盘？')) return
                        abortRef.current?.abort()
                        const ov = await run(() => interviewApi.finishFreeSession(session.id), '自由 AI 面试已保存到历史复盘')
                        if (ov) {
                          updateInput('')
                          setActiveFreeSessionId(null)
                          openHistoryItem(`free:${session.id}`)
                        }
                      }}
                      className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
                    >
                      直接结束并保存（不等待复盘）
                    </button>
                    <div className="my-1 h-px bg-dq-line" />
                    <button
                      type="button"
                      onClick={async () => {
                        setMenuOpen(false)
                        if (!window.confirm('放弃并删除本场自由 AI 面试？此操作无法撤销。')) return
                        abortRef.current?.abort()
                        const ov = await run(() => interviewApi.deleteFreeSession(session.id), '已放弃并删除本场面试')
                        if (ov) {
                          updateInput('')
                          setActiveFreeSessionId(null)
                        }
                      }}
                      className="flex w-full items-center gap-1.5 rounded-[6px] px-2.5 py-1.5 text-left text-dq-danger hover:bg-dq-hover cursor-pointer"
                    >
                      <Trash2 className="h-3.5 w-3.5" />
                      <span>放弃并删除本场</span>
                    </button>
                  </div>
                )}
              </div>
            </>
          )}
        </div>

        {jdOpen && session.jobDescription && (
          <div className="absolute left-5 top-full z-40 mt-1.5 max-h-[320px] w-[min(420px,80vw)] overflow-y-auto rounded-[12px] border border-dq-line bg-dq-surface p-3.5 text-[12px] leading-relaxed text-dq-ink shadow-2xl whitespace-pre-wrap">
            {session.jobDescription}
          </div>
        )}
      </div>

      {/* Scrollable Conversation */}
      <div ref={scrollRef} className="min-h-0 flex-1 overflow-y-auto px-5 py-6">
        <div className="mx-auto max-w-[840px] space-y-5">
          {session.messages.map((m) =>
            m.role === 'assistant' ? (
              <div key={m.id} className="flex items-start gap-3">
                <div className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full bg-dq-soft text-dq-accent">
                  <Sparkles className="h-3.5 w-3.5" />
                </div>
                <DQCard radius={14} className="min-w-0 flex-1 px-4 py-3">
                  <MarkdownRenderer markdown={stripReceiptFence(m.content)} compact />
                </DQCard>
              </div>
            ) : (
              <div key={m.id} className="flex justify-end pl-16">
                <div
                  className="max-w-full rounded-[14px] border border-dq-accent/20 px-4 py-2.5 text-[13.5px] leading-[1.6] text-dq-ink whitespace-pre-wrap"
                  style={{ backgroundColor: 'color-mix(in srgb, var(--dq-accent) 10%, var(--dq-surface))' }}
                >
                  {m.content}
                </div>
              </div>
            ),
          )}

          {streaming && (() => {
            const stripped = stripStreamingReceipt(streamDraft)
            return (
              <div className="flex items-start gap-3">
                <div className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full bg-dq-soft text-dq-accent">
                  <Sparkles className="h-3.5 w-3.5 animate-pulse" />
                </div>
                <div className="min-w-0 flex-1 space-y-2 rounded-[14px] border border-dq-accent/35 bg-dq-surface px-4 py-3 shadow-[var(--dq-card-shadow)]">
                  {!streamDraft ? (
                    <span className="text-[12.5px] text-dq-secondary">面试官正在思考…</span>
                  ) : (
                    <>
                      {stripped.text && <MarkdownRenderer markdown={stripped.text} compact />}
                      {stripped.generatingReceipt && (
                        <div className="inline-flex items-center gap-1.5 rounded-full bg-dq-soft px-2.5 py-1 text-[11.5px] font-medium text-dq-accent">
                          <Sparkles className="h-3 w-3 animate-pulse" />
                          <span>正在整理结构化复盘回执…</span>
                        </div>
                      )}
                    </>
                  )}
                </div>
              </div>
            )
          })()}

          {err && (
            <div className="flex items-center justify-between gap-2 rounded-[10px] border border-dq-warning/40 bg-dq-warning/10 px-3.5 py-2.5 text-[12.5px] text-dq-warning">
              <span>{err}</span>
              <DQButton
                onClick={() => {
                  const p = pendingSendRef.current
                  void sendStream(p?.message ?? '', p?.markFinishedAfterReply ?? false, p?.messageId || undefined)
                }}
              >
                重试
              </DQButton>
            </div>
          )}
        </div>
      </div>

      {/* Bottom Input / Completed Bar */}
      <div className="border-t border-dq-line bg-dq-surface/85 px-5 py-3">
        <div className="mx-auto max-w-[840px]">
          {session.active ? (
            <DQCard radius={14} className="p-3 space-y-2">
              <textarea
                rows={3}
                value={input}
                onChange={(e) => updateInput(e.target.value)}
                onKeyDown={(e) => {
                  if ((e.metaKey || e.ctrlKey) && e.key === 'Enter' && input.trim() && !streaming) {
                    e.preventDefault()
                    const msg = input
                    updateInput('')
                    void sendStream(msg, false)
                  }
                }}
                placeholder="输入你的回答…"
                className="w-full resize-none bg-transparent text-[13.5px] leading-[1.6] text-dq-ink outline-none placeholder:text-dq-secondary/60"
              />
              <div className="flex items-center justify-between gap-2">
                <div className="flex items-center gap-1.5">
                  <DQButton disabled={streaming} onClick={() => void sendStream('跳过', false)}>
                    跳过
                  </DQButton>
                  <DQButton disabled={streaming} onClick={() => void sendStream('提示', false)}>
                    给点提示
                  </DQButton>
                </div>
                {streaming ? (
                  <DQButton
                    destructive
                    icon={<Square className="h-3 w-3 fill-current" />}
                    onClick={() => abortRef.current?.abort()}
                  >
                    停止生成
                  </DQButton>
                ) : (
                  <button
                    type="button"
                    disabled={!input.trim()}
                    onClick={() => {
                      const msg = input
                      updateInput('')
                      void sendStream(msg, false)
                    }}
                    title="发送 (⌘/Ctrl + Enter)"
                    className="flex h-[32px] w-[32px] items-center justify-center rounded-full bg-dq-accent-fill text-white shadow-sm hover:opacity-90 disabled:opacity-40 cursor-pointer"
                  >
                    <Send className="h-3.5 w-3.5" />
                  </button>
                )}
              </div>
            </DQCard>
          ) : (
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="flex items-center gap-2 text-[13px] font-medium text-dq-success">
                <CheckCircle2 className="h-4 w-4" />
                <span>本场自由 AI 面试已完成并生成复盘报告</span>
              </div>
              <div className="flex flex-wrap items-center gap-2">
                <DQButton icon={<Copy className="h-3.5 w-3.5" />} onClick={() => void copyTranscript()}>
                  复制复盘记录
                </DQButton>
                <DQButton onClick={() => openHistoryItem(`free:${session.id}`)}>
                  查看历史复盘
                </DQButton>
                <DQButton
                  prominent
                  icon={<ArrowRight className="h-3.5 w-3.5" />}
                  onClick={() => {
                    setActiveFreeSessionId(null)
                    setModal({ kind: 'freeSetup', previousSessionId: session.id })
                  }}
                >
                  {nextRoundButtonTitle(session.roundTitle)}
                </DQButton>
                <DQButton onClick={() => setActiveFreeSessionId(null)}>返回首页</DQButton>
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  )
}
