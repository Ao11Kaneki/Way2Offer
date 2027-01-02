import { CollapseIcon } from '@/components/dq/NavigationIcons'
import { useEffect, useMemo, useRef } from 'react'
import {
  Bookmark,
  ExternalLink,
  Maximize2,
  Minimize2,
  Pencil,
  Pin,
  Star,
  Trash2,
} from 'lucide-react'
import { DQButton, DQCard, DQIconButton } from '@/components/dq'
import { libraryApi } from '@/lib/libraryApi'
import {
  followupFrequencyLabel,
  followupPersonalSeenCount,
  questionDisplayID,
  questionFollowups,
  questionFrequencyLabel,
  questionLeetCodeURL,
  type BankQuestion,
} from '@/lib/libraryTypes'
import { useLibraryStore } from '@/stores/useLibraryStore'
import { AlgorithmNotesSection } from './AlgorithmNotesSection'
import { MarkdownRenderer } from './MarkdownRenderer'

interface QuestionDetailPaneProps {
  question: BankQuestion
  position?: { index: number; total: number } | null
  companySources?: { name: string; sources: string[] } | null
  onCollapse: () => void
}

export function QuestionDetailPane({ question, position, companySources, onCollapse }: QuestionDetailPaneProps) {
  const snapshot = useLibraryStore((s) => s.snapshot)
  const editMode = useLibraryStore((s) => s.editMode)
  const focusDetail = useLibraryStore((s) => s.focusDetail)
  const setFocusDetail = useLibraryStore((s) => s.setFocusDetail)
  const setModal = useLibraryStore((s) => s.setModal)
  const openQuestionByDisplayID = useLibraryStore((s) => s.openQuestionByDisplayID)
  const run = useLibraryStore((s) => s.run)
  const scrollRef = useRef<HTMLDivElement>(null)
  const tabKey = `question:${question.id}`

  useEffect(() => {
    const el = scrollRef.current
    if (!el) return
    const saved = useLibraryStore.getState().tabScrollPositions[tabKey]
    if (typeof saved === 'number' && saved > 0) {
      requestAnimationFrame(() => {
        if (scrollRef.current) scrollRef.current.scrollTop = saved
      })
    }
  }, [tabKey])

  const knownIDs = useMemo(() => {
    const s = new Set<string>()
    for (const q of snapshot?.bank.questions ?? []) {
      s.add(q.id.toUpperCase())
      s.add(questionDisplayID(q).toUpperCase())
    }
    return s
  }, [snapshot?.bank.questions])

  if (!snapshot) return null
  const memoSet = new Set(snapshot.bank.memorization_bank_ids ?? [])
  const isBookmarked = memoSet.has(question.id)
  const isPinned = (snapshot.bank.pinned_question_ids ?? []).includes(question.id)
  const isStarred = (snapshot.bank.starred_question_ids ?? []).includes(question.id)
  const isAlgo = question.section === '算法'
  const lcUrl = questionLeetCodeURL(question)
  const did = questionDisplayID(question)
  const isOptimized =
    !isAlgo && (question.answer_optimized === true || Boolean(question.answer_optimized_at?.trim()))
  const hasOral = !isAlgo && Boolean(question.memorization_answer?.trim())
  const hasLegacyBoundaries = !isAlgo && (question.boundaries ?? []).length > 0
  const followups = questionFollowups(question)
  const activeRelatedIDs = (question.related_ids ?? []).filter((rid) => knownIDs.has(rid.toUpperCase()))

  const diffStyle = (diff?: string) => {
    if (diff === '简单') return { color: 'var(--dq-success)', bg: 'color-mix(in srgb, var(--dq-success) 12%, transparent)' }
    if (diff === '困难') return { color: 'var(--dq-danger)', bg: 'color-mix(in srgb, var(--dq-danger) 12%, transparent)' }
    return { color: 'var(--dq-warning)', bg: 'color-mix(in srgb, var(--dq-warning) 12%, transparent)' }
  }

  return (
    <div className="flex h-full flex-col bg-dq-canvas">
      {/* Detail Top Toolbar */}
      <div className="flex items-center justify-between gap-2 border-b border-dq-line px-3.5 py-2.5">
        <div className="flex flex-wrap items-center gap-1.5">
          <DQButton
            icon={<Bookmark className={`h-3.5 w-3.5 ${isBookmarked ? 'fill-dq-accent text-dq-accent' : ''}`} />}
            onClick={() =>
              void run(
                () => libraryApi.toggleMemorization([question.id], !isBookmarked),
                isBookmarked ? '已移出背诵题库' : '已加入背诵题库',
              )
            }
          >
            {isBookmarked ? '已在背诵库' : '加入背诵'}
          </DQButton>

          <DQButton
            icon={<Pin className={`h-3.5 w-3.5 ${isPinned ? 'fill-dq-accent text-dq-accent' : ''}`} />}
            onClick={() =>
              void run(
                () => libraryApi.togglePinned(question.id, !isPinned),
                isPinned ? '已取消置顶' : '已置顶题目',
              )
            }
          >
            {isPinned ? '取消置顶' : '置顶'}
          </DQButton>

          <DQButton
            icon={
              <Star
                className={`h-3.5 w-3.5 ${
                  isStarred ? 'fill-amber-400 text-amber-400' : ''
                }`}
              />
            }
            onClick={() =>
              void run(
                () => libraryApi.toggleStarred(question.id, !isStarred),
                isStarred ? '已取消标记' : '已标记题目',
              )
            }
          >
            {isStarred ? '已标记' : '标记'}
          </DQButton>

          {isAlgo && lcUrl && (
            <a
              href={lcUrl}
              target="_blank"
              rel="noopener noreferrer"
              className="inline-flex items-center gap-1.5 rounded-[8px] border border-dq-line bg-dq-surface px-3 py-[6px] text-[12.5px] font-medium text-dq-ink hover:bg-dq-hover"
            >
              <span>力扣原题</span>
              <ExternalLink className="h-3.5 w-3.5 text-dq-secondary" />
            </a>
          )}

          {editMode && (
            <>
              <DQButton
                icon={<Pencil className="h-3.5 w-3.5" />}
                onClick={() => setModal({ kind: 'editQuestion', questionId: question.id })}
              >
                编辑此题
              </DQButton>
              <DQIconButton
                onClick={() => {
                  if (window.confirm(`确定删除题目「${question.title}」？此操作无法撤销。`)) {
                    void run(() => libraryApi.deleteQuestion(question.id), '已删除题目')
                  }
                }}
                title="删除题目"
              >
                <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
              </DQIconButton>
            </>
          )}
        </div>

        <div className="flex items-center gap-1">
          <DQIconButton
            active={focusDetail}
            onClick={() => setFocusDetail(!focusDetail)}
            title={focusDetail ? '退出专注阅读' : '全宽专注阅读（支持 ↑/↓ 切题）'}
          >
            {focusDetail ? <Minimize2 className="h-3.5 w-3.5" /> : <Maximize2 className="h-3.5 w-3.5" />}
          </DQIconButton>
          {!focusDetail && (
            <DQIconButton onClick={onCollapse} title="折叠详情栏">
              <CollapseIcon className="size-3" />
            </DQIconButton>
          )}
        </div>
      </div>

      {/* Scrollable Body */}
      <div
        ref={scrollRef}
        onScroll={(e) => useLibraryStore.getState().setTabScrollPosition(tabKey, e.currentTarget.scrollTop)}
        className="min-h-0 flex-1 overflow-y-auto px-4 py-5 sm:px-6"
      >
        <div className="mx-auto max-w-[47rem] space-y-4">
          {/* Badge Strip */}
          <div className="flex flex-wrap items-center gap-1.5 text-[11px]">
            {!isAlgo && position && (
              <span className="dq-tabular rounded-full bg-dq-accent-fill px-2.5 py-[3px] font-semibold text-white">
                第 {position.index} / {position.total} 题
              </span>
            )}
            {isAlgo ? (
              <>
                {question.codetop_rank && (
                  <span className="dq-tabular rounded-full bg-dq-soft px-2 py-[3px] font-semibold text-dq-accent">
                    CodeTop #{question.codetop_rank}
                  </span>
                )}
                {question.hot100_rank && (
                  <span className="dq-tabular rounded-full bg-dq-warning/15 px-2 py-[3px] font-semibold text-dq-warning">
                    Hot 100 #{question.hot100_rank}
                  </span>
                )}
                <span className="dq-tabular rounded-full bg-dq-canvas px-2 py-[3px] font-mono text-dq-secondary">
                  {question.leetcode_id ? `LC ${question.leetcode_id}` : did}
                </span>
                {question.difficulty && (
                  <span
                    className="rounded-full px-2 py-[3px] font-semibold"
                    style={{
                      color: diffStyle(question.difficulty).color,
                      backgroundColor: diffStyle(question.difficulty).bg,
                    }}
                  >
                    {question.difficulty}
                  </span>
                )}
                {(question.hot100_group || question.topic) && (
                  <span className="rounded-full bg-dq-canvas px-2 py-[3px] text-dq-secondary">
                    {question.hot100_group || question.topic}
                  </span>
                )}
              </>
            ) : (
              <>
                <span className="dq-tabular rounded-full bg-dq-soft px-2 py-[3px] font-mono font-semibold text-dq-accent">
                  {did}
                </span>
                <span className="rounded-full bg-dq-canvas px-2 py-[3px] text-dq-secondary">
                  {question.section}
                </span>
                {question.topic && (
                  <span className="rounded-full bg-dq-canvas px-2 py-[3px] text-dq-secondary">
                    {question.topic}
                  </span>
                )}
                {isOptimized && (
                  <span className="rounded-full bg-dq-success/15 px-2 py-[3px] font-medium text-dq-success">
                    已优化
                  </span>
                )}
                <span className="rounded-full bg-dq-canvas px-2 py-[3px] text-dq-secondary">
                  {questionFrequencyLabel(question)}
                </span>
              </>
            )}
          </div>

          {/* Question Title */}
          <h1 className="text-pretty text-[17px] font-semibold leading-[1.4] sm:text-[19px] text-dq-ink">{question.title}</h1>

          {companySources && companySources.sources.length > 0 && (
            <div className="rounded-[8px] bg-[color-mix(in_srgb,var(--dq-soft)_65%,transparent)] px-2.5 py-1.5 text-[11.5px] font-medium text-dq-secondary">
              {companySources.name} 面经来源（{companySources.sources.length} 场）：
              {companySources.sources.join('、')}
            </div>
          )}

          <div className="h-px bg-dq-line" />

          {/* Main Body */}
          {isAlgo ? (
            <AlgorithmNotesSection question={question} />
          ) : (
            <div className="space-y-4">
              {(() => {
                const practiceLinks = (question.practice_links ?? []).filter((pl) => pl.content?.trim())
                const oralHooks = practiceLinks.filter((pl) => pl.oral_hook?.trim())
                const projNameMap = new Map((snapshot.bank.projects ?? []).map((p) => [p.id, p.name]))
                const expNameMap = new Map((snapshot.bank.experiences ?? []).map((e) => [e.id, e.name]))
                const linkLabel = (pl: { kind?: string; entity_id?: string; entity_name?: string }) => {
                  const n =
                    pl.entity_name?.trim() ||
                    (pl.entity_id
                      ? (pl.kind === 'experience' ? expNameMap.get(pl.entity_id) : projNameMap.get(pl.entity_id)) ||
                        pl.entity_id
                      : '')
                  return n || (pl.kind === 'experience' ? '实习/正职' : '项目')
                }
                return (
                  <>
                    {hasOral && (
                      <div className="rounded-[11px] border border-dq-accent/20 bg-[color-mix(in_srgb,var(--dq-soft)_65%,transparent)] p-3.5 space-y-2">
                        <div className="text-[12px] font-semibold text-dq-accent">口述速答</div>
                        <MarkdownRenderer
                          markdown={question.memorization_answer!}
                          compact
                          knownQuestionIDs={knownIDs}
                          onOpenQuestion={openQuestionByDisplayID}
                        />
                        {oralHooks.length > 0 && (
                          <div className="space-y-1.5 border-t border-dq-accent/15 pt-2">
                            {oralHooks.map((pl, idx) => (
                              <div key={idx} className="space-y-0.5 text-[12.5px]">
                                <span className="inline-block rounded-full bg-dq-surface/90 px-2 py-0.5 text-[10.5px] font-semibold text-dq-accent">
                                  实战收口 · {linkLabel(pl)}
                                </span>
                                <MarkdownRenderer
                                  markdown={pl.oral_hook!}
                                  compact
                                  knownQuestionIDs={knownIDs}
                                  onOpenQuestion={openQuestionByDisplayID}
                                />
                              </div>
                            ))}
                          </div>
                        )}
                      </div>
                    )}

                    {hasOral && <div className="text-[12px] font-semibold text-dq-secondary">详细解析</div>}
                    {question.answer?.trim() ? (
                      <MarkdownRenderer
                        markdown={question.answer}
                        className="w2o-question-md"
                        knownQuestionIDs={knownIDs}
                        onOpenQuestion={openQuestionByDisplayID}
                      />
                    ) : (
                      <p className="text-[13px] text-dq-secondary">暂无标准回答，点击「编辑题库 → 编辑此题」补充。</p>
                    )}

                    {practiceLinks.length > 0 && (
                      <div className="space-y-2 pt-1">
                        <div className="text-[12px] font-semibold text-dq-secondary">
                          实战联动（{practiceLinks.length}）
                        </div>
                        {practiceLinks.map((pl, idx) => {
                          const isExp = pl.kind === 'experience'
                          const activeQIDs = (pl.question_ids ?? []).filter((qid) => knownIDs.has(qid.toUpperCase()))
                          return (
                            <DQCard key={idx} radius={10} className="space-y-2 border-dq-accent/20 bg-dq-canvas/55 p-3.5">
                              <div className="flex flex-wrap items-center gap-1.5">
                                <span className="rounded-full bg-dq-soft px-2 py-[2px] text-[10.5px] font-semibold text-dq-accent">
                                  {isExp ? '实习/正职实战联动' : '项目实战联动'}
                                </span>
                                <span className="text-[12.5px] font-semibold text-dq-ink">{linkLabel(pl)}</span>
                                {activeQIDs.map((qid) => (
                                  <button
                                    key={qid}
                                    type="button"
                                    onClick={() => openQuestionByDisplayID(qid)}
                                    className="rounded-full border border-dq-accent/25 bg-dq-surface px-2 py-0.5 font-mono text-[10.5px] font-semibold text-dq-accent hover:bg-dq-accent hover:text-white cursor-pointer transition-colors"
                                  >
                                    {qid}
                                  </button>
                                ))}
                              </div>
                              <MarkdownRenderer
                                markdown={pl.content}
                                compact
                                knownQuestionIDs={knownIDs}
                                onOpenQuestion={openQuestionByDisplayID}
                              />
                            </DQCard>
                          )
                        })}
                      </div>
                    )}
                  </>
                )
              })()}

              {hasLegacyBoundaries && (
                <div className="space-y-1.5 rounded-[10px] border border-dq-line bg-dq-canvas/60 p-3.5">
                  <div className="text-[12px] font-semibold text-dq-secondary">边界与取舍</div>
                  <ul className="space-y-1 text-[13px] text-dq-ink">
                    {(question.boundaries ?? []).map((b, i) => (
                      <li key={i} className="flex gap-1.5">
                        <span className="text-dq-accent">·</span>
                        <span>{b}</span>
                      </li>
                    ))}
                  </ul>
                </div>
              )}

              {/* Followups */}
              {followups.length > 0 && (
                <div className="space-y-2.5 pt-2">
                  <div className="h-px bg-dq-line" />
                  <div className="text-[13px] font-semibold text-dq-ink">
                    深度追问（{followups.length}）
                  </div>
                  {followups.map((f, i) => {
                    const freqLabel = followupFrequencyLabel(f)
                    const isPersonal = followupPersonalSeenCount(f) > 0
                    return (
                      <DQCard key={i} radius={10} className="space-y-2 p-3.5">
                        <div className="flex flex-wrap items-center gap-2">
                          <div className="text-[13.5px] font-semibold text-dq-accent">
                            追问 {i + 1} · {f.q}
                          </div>
                          {freqLabel && (
                            <span
                              title={(f.seen_in ?? []).join('、')}
                              className={
                                isPersonal
                                  ? 'dq-tabular rounded-full bg-dq-soft px-2 py-[2px] text-[11px] font-semibold text-dq-accent'
                                  : 'dq-tabular rounded-full bg-dq-canvas px-2 py-[2px] text-[11px] font-medium text-dq-secondary'
                              }
                            >
                              {freqLabel}
                            </span>
                          )}
                        </div>
                        {f.a && (
                          <MarkdownRenderer
                            markdown={f.a}
                            compact
                            knownQuestionIDs={knownIDs}
                            onOpenQuestion={openQuestionByDisplayID}
                          />
                        )}
                      </DQCard>
                    )
                  })}
                </div>
              )}

              {/* Related Question Pills */}
              {activeRelatedIDs.length > 0 && (
                <div className="flex flex-wrap items-center gap-1.5 pt-2 text-[12px] text-dq-secondary">
                  <span>关联题：</span>
                  {activeRelatedIDs.map((rid) => (
                    <button
                      key={rid}
                      type="button"
                      onClick={() => openQuestionByDisplayID(rid)}
                      className="rounded-full border border-dq-accent/25 bg-dq-soft px-2.5 py-0.5 font-mono text-[11.5px] font-semibold text-dq-accent hover:bg-dq-accent hover:text-white cursor-pointer transition-colors"
                    >
                      {rid}
                    </button>
                  ))}
                </div>
              )}
            </div>
          )}
        </div>
      </div>
    </div>
  )
}
