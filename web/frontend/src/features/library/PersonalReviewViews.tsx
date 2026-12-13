import { useEffect, useMemo, useState } from 'react'
import {
  Bookmark,
  Check,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  ExternalLink,
  Maximize2,
  Minimize2,
  Pencil,
  Plus,
  Trash2,
} from 'lucide-react'
import { DQButton, DQCard, DQIconButton, DQInput, DQTextarea } from '@/components/dq'
import { libraryApi } from '@/lib/libraryApi'
import {
  personalInterviewDate,
  personalInterviewTitle,
  questionDisplayID,
  questionFollowups,
  type BankQuestion,
  type PersonalInterview,
} from '@/lib/libraryTypes'
import { useLibraryStore } from '@/stores/useLibraryStore'
import { AlgorithmNotesSection } from './AlgorithmNotesSection'
import { MarkdownRenderer } from './MarkdownRenderer'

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
  const selectedId = useLibraryStore((s) => s.selectedPersonalInterviewId)
  const setSelectedId = useLibraryStore((s) => s.setSelectedPersonalInterviewId)
  const setModal = useLibraryStore((s) => s.setModal)

  const list = useMemo(() => {
    const raw = snapshot?.bank.personal_interviews ?? []
    const qMap = new Map((snapshot?.bank.questions ?? []).map((q) => [q.id, q]))
    const needle = search.trim().toLowerCase()
    const filtered = needle
      ? raw.filter((pi) => {
          const fields = [
            pi.company ?? '',
            pi.role ?? '',
            pi.round ?? '',
            personalInterviewDate(pi),
            pi.result ?? '',
            pi.notes ?? '',
            pi.source_name ?? '',
            ...(pi.items ?? []).flatMap((it) => [
              it.raw_question ?? '',
              it.question_id ? qMap.get(it.question_id)?.title ?? '' : '',
            ]),
          ]
          return fields.some((s) => s.toLowerCase().includes(needle))
        })
      : raw
    return [...filtered].sort((a, b) => {
      const ka = `${personalInterviewDate(a) || '0000-00-00'}|${a.created_at ?? ''}|${a.id}`
      const kb = `${personalInterviewDate(b) || '0000-00-00'}|${b.created_at ?? ''}|${b.id}`
      return kb.localeCompare(ka)
    })
  }, [snapshot, search])

  return (
    <div className="flex h-full flex-col bg-dq-canvas/60">
      <div className="flex flex-wrap items-center justify-between gap-2 border-b border-dq-line bg-dq-surface/65 px-3 py-2.5">
        <div className="flex items-baseline gap-1.5 whitespace-nowrap">
          <h2 className="text-[13px] font-semibold text-dq-ink">个人面经</h2>
          <span className="dq-tabular text-[11px] text-dq-secondary">{list.length} 场</span>
        </div>
        <div className="flex items-center gap-1">
          <DQButton
            prominent
            icon={<Plus className="h-3.5 w-3.5" />}
            onClick={() => setModal({ kind: 'newPersonalInterview' })}
            className="!px-2.5 !py-1 !text-[12px]"
          >
            记录面经
          </DQButton>
          <DQIconButton onClick={onCollapse} title="折叠面经列表">
            <ChevronLeft className="h-3.5 w-3.5" />
          </DQIconButton>
        </div>
      </div>

      <div className="min-h-0 flex-1 overflow-y-auto p-2.5 space-y-1.5">
        {list.length === 0 ? (
          <div className="py-14 text-center text-[12.5px] text-dq-secondary">
            暂无个人面经记录，点击「记录面经」开始沉淀复盘。
          </div>
        ) : (
          list.map((pi) => {
            const selected = pi.id === selectedId
            const rs = resultBadgeStyle(pi.result)
            const sub = [pi.role, personalInterviewDate(pi)].filter(Boolean).join(' · ')
            return (
              <div
                key={pi.id}
                onClick={() => setSelectedId(pi.id)}
                className={[
                  'rounded-[8px] border px-2.5 py-2 transition-colors cursor-pointer',
                  selected
                    ? 'border-dq-accent bg-dq-accent-fill text-white'
                    : 'border-dq-line bg-dq-surface text-dq-ink hover:bg-dq-hover',
                ].join(' ')}
              >
                <div className="flex items-center justify-between gap-2">
                  <span className="truncate text-[13px] font-semibold">
                    {personalInterviewTitle(pi)}
                  </span>
                  <span
                    className="shrink-0 rounded-full px-2 py-0.5 text-[10px] font-medium"
                    style={
                      selected
                        ? { backgroundColor: 'rgba(255,255,255,0.2)', color: '#fff' }
                        : { backgroundColor: rs.bg, color: rs.color }
                    }
                  >
                    {pi.result || '待结果'}
                  </span>
                </div>
                <div
                  className={`mt-1 flex items-center justify-between text-[11px] ${
                    selected ? 'text-white/80' : 'text-dq-secondary'
                  }`}
                >
                  <span className="truncate">{sub || '—'}</span>
                  <span className="dq-tabular shrink-0">{(pi.items ?? []).length} 题</span>
                </div>
              </div>
            )
          })
        )}
      </div>
    </div>
  )
}

export function PersonalInterviewDetailColumn({ onCollapse }: { onCollapse: () => void }) {
  const snapshot = useLibraryStore((s) => s.snapshot)
  const selectedId = useLibraryStore((s) => s.selectedPersonalInterviewId)
  const focusDetail = useLibraryStore((s) => s.focusDetail)
  const setFocusDetail = useLibraryStore((s) => s.setFocusDetail)
  const openTab = useLibraryStore((s) => s.openTab)
  const setScope = useLibraryStore((s) => s.setScope)
  const run = useLibraryStore((s) => s.run)

  const pi: PersonalInterview | null =
    snapshot?.bank.personal_interviews.find((p) => p.id === selectedId) ?? null

  const [editing, setEditing] = useState(false)
  const [company, setCompany] = useState('')
  const [role, setRole] = useState('')
  const [round, setRound] = useState('')
  const [date, setDate] = useState('')
  const [result, setResult] = useState('待结果')
  const [notes, setNotes] = useState('')
  const [rawOpen, setRawOpen] = useState(false)
  const [collapsedItems, setCollapsedItems] = useState<Record<number, boolean>>({})

  useEffect(() => {
    setEditing(false)
    setRawOpen(false)
    setCollapsedItems({})
    if (!pi) return
    setCompany(pi.company ?? '')
    setRole(pi.role ?? '')
    setRound(pi.round ?? '')
    setDate(personalInterviewDate(pi))
    setResult(pi.result ?? '待结果')
    setNotes(pi.notes ?? '')
  }, [pi?.id])

  if (!snapshot || !pi) {
    return (
      <div className="flex h-full items-center justify-center bg-dq-surface text-[13px] text-dq-secondary">
        选择一场个人面经查看复盘详情
      </div>
    )
  }

  const qMap = new Map<string, BankQuestion>(snapshot.bank.questions.map((q) => [q.id, q]))
  const memoSet = new Set(snapshot.bank.memorization_bank_ids ?? [])
  const nonAlgoIds = (pi.items ?? [])
    .map((it) => (it.question_id ? qMap.get(it.question_id) : undefined))
    .filter((q): q is BankQuestion => Boolean(q && q.section !== '算法'))
    .map((q) => q.id)
  const allBatchMemo = nonAlgoIds.length > 0 && nonAlgoIds.every((id) => memoSet.has(id))
  const rs = resultBadgeStyle(pi.result)

  const saveEdit = async () => {
    const ok = await run(
      () =>
        libraryApi.updatePersonalInterview(pi.id, {
          company,
          role,
          round,
          date,
          result,
          notes,
        }),
      '已更新面经复盘',
    )
    if (ok) setEditing(false)
  }

  return (
    <div className="flex h-full flex-col bg-dq-surface">
      {/* Toolbar */}
      <div className="flex flex-wrap items-center justify-between gap-2 border-b border-dq-line px-4 py-2.5">
        <div className="flex flex-wrap items-center gap-1.5">
          {nonAlgoIds.length > 0 && (
            <DQButton
              prominent={allBatchMemo}
              icon={<Bookmark className={`h-3.5 w-3.5 ${allBatchMemo ? 'fill-current' : ''}`} />}
              onClick={() =>
                void run(
                  () => libraryApi.toggleMemorization(nonAlgoIds, !allBatchMemo),
                  allBatchMemo ? '已移出本场背诵题目' : '已整场加入背诵库',
                )
              }
            >
              {allBatchMemo ? '整场已在背诵库' : '整场加入背诵库'}
            </DQButton>
          )}
          <DQButton
            icon={<Pencil className="h-3.5 w-3.5" />}
            onClick={() => setEditing((v) => !v)}
          >
            {editing ? '取消编辑' : '编辑复盘'}
          </DQButton>
          <DQIconButton
            onClick={() => void run(() => libraryApi.deletePersonalInterview(pi.id), '已删除个人面经')}
            title="删除面经（保留关联题库卡片）"
          >
            <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
          </DQIconButton>
        </div>

        <div className="flex items-center gap-1">
          <DQIconButton
            active={focusDetail}
            onClick={() => setFocusDetail(!focusDetail)}
            title={focusDetail ? '退出专注' : '全宽阅读'}
          >
            {focusDetail ? <Minimize2 className="h-3.5 w-3.5" /> : <Maximize2 className="h-3.5 w-3.5" />}
          </DQIconButton>
          {!focusDetail && (
            <DQIconButton onClick={onCollapse} title="折叠详情栏">
              <ChevronRight className="h-3.5 w-3.5" />
            </DQIconButton>
          )}
        </div>
      </div>

      {/* Scrollable Body */}
      <div className="min-h-0 flex-1 overflow-y-auto p-6">
        <div className="mx-auto max-w-[820px] space-y-5">
          <div className="space-y-2">
            <h1 className="text-[20px] font-semibold text-dq-ink">{personalInterviewTitle(pi)}</h1>
            <div className="flex flex-wrap items-center gap-1.5 text-[11.5px]">
              {pi.company && <span className="rounded-full bg-dq-canvas px-2.5 py-0.5 text-dq-secondary">{pi.company}</span>}
              {pi.role && <span className="rounded-full bg-dq-canvas px-2.5 py-0.5 text-dq-secondary">{pi.role}</span>}
              {pi.round && <span className="rounded-full bg-dq-canvas px-2.5 py-0.5 text-dq-secondary">{pi.round}</span>}
              {personalInterviewDate(pi) && (
                <span className="dq-tabular rounded-full bg-dq-canvas px-2.5 py-0.5 text-dq-secondary">
                  {personalInterviewDate(pi)}
                </span>
              )}
              <span
                className="rounded-full px-2.5 py-0.5 font-semibold"
                style={{ backgroundColor: rs.bg, color: rs.color }}
              >
                {pi.result || '待结果'}
              </span>
              <span className="dq-tabular rounded-full bg-dq-soft px-2.5 py-0.5 font-medium text-dq-accent">
                共 {(pi.items ?? []).length} 题
              </span>
            </div>
          </div>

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
                  value={result}
                  onChange={(e) => setResult(e.target.value)}
                  className="rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-[13px] text-dq-ink outline-none"
                >
                  <option value="待结果">待结果</option>
                  <option value="通过">通过</option>
                  <option value="未通过">未通过</option>
                </select>
              </div>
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
            <div className="rounded-[10px] border border-dq-accent/20 bg-[color-mix(in_srgb,var(--dq-soft)_65%,transparent)] p-3.5 space-y-1">
              <div className="text-[11.5px] font-semibold text-dq-accent">整体复盘笔记</div>
              <p className="text-[13px] leading-relaxed text-dq-ink whitespace-pre-wrap">{pi.notes}</p>
            </div>
          ) : null}

          {/* Numbered Questions Review */}
          <div className="space-y-3">
            <h2 className="text-[14px] font-semibold text-dq-ink">本场题目复盘</h2>
            {(pi.items ?? []).length === 0 ? (
              <p className="text-[12.5px] text-dq-secondary">本场暂未关联题目。</p>
            ) : (
              (pi.items ?? []).map((item, idx) => {
                const q = item.question_id ? qMap.get(item.question_id) : undefined
                const collapsed = Boolean(collapsedItems[idx])
                const inMemo = q ? memoSet.has(q.id) : false
                return (
                  <DQCard key={idx} radius={10} className="space-y-2.5 p-4">
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <div className="flex items-center gap-2">
                        <span className="dq-tabular rounded-full bg-dq-accent-fill px-2 py-0.5 text-[11px] font-semibold text-white">
                          {String(idx + 1).padStart(2, '0')}
                        </span>
                        {q && (
                          <span className="text-[11.5px] text-dq-secondary">
                            {questionDisplayID(q)} · {q.section} · {q.topic || '未分类'}
                          </span>
                        )}
                      </div>
                      {q && (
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
                          <DQIconButton
                            onClick={() => {
                              setScope({ kind: 'all' })
                              openTab({ kind: 'question', id: q.id }, { newTab: true })
                            }}
                          >
                            <ExternalLink className="h-3 w-3" />
                            <span>定位题库</span>
                          </DQIconButton>
                        </div>
                      )}
                    </div>

                    <div className="text-[15px] font-semibold text-dq-ink">
                      {q ? q.title : item.raw_question}
                    </div>

                    {q && item.raw_question && item.raw_question.trim() !== q.title.trim() && (
                      <div className="rounded-[8px] border-l-2 border-dq-accent bg-dq-canvas px-3 py-1.5 text-[12px] text-dq-secondary">
                        面试官原问：{item.raw_question}
                      </div>
                    )}

                    {item.note?.trim() && (
                      <p className="text-[12.5px] text-dq-secondary whitespace-pre-wrap">{item.note}</p>
                    )}

                    {q && (
                      <div className="pt-1">
                        <button
                          type="button"
                          onClick={() =>
                            setCollapsedItems((m) => ({ ...m, [idx]: !m[idx] }))
                          }
                          className="mb-2 inline-flex items-center gap-1 text-[11.5px] font-medium text-dq-accent cursor-pointer"
                        >
                          {collapsed ? <ChevronRight className="h-3 w-3" /> : <ChevronDown className="h-3 w-3" />}
                          <span>{collapsed ? '展开参考答案' : '收起参考答案'}</span>
                        </button>
                        {!collapsed &&
                          (q.section === '算法' ? (
                            <AlgorithmNotesSection question={q} readOnly />
                          ) : (
                            <div className="space-y-3">
                              {q.answer && <MarkdownRenderer markdown={q.answer} compact />}
                              {questionFollowups(q).map((f, fi) => (
                                <div key={fi} className="rounded-[8px] bg-dq-canvas p-2.5 text-[12.5px]">
                                  <div className="font-semibold text-dq-accent">追问 {fi + 1} · {f.q}</div>
                                  {f.a && <p className="mt-1 text-dq-ink whitespace-pre-wrap">{f.a}</p>}
                                </div>
                              ))}
                            </div>
                          ))}
                      </div>
                    )}
                  </DQCard>
                )
              })
            )}
          </div>

          {pi.raw_text?.trim() && (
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
    </div>
  )
}
