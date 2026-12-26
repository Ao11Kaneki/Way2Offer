import { useEffect, useMemo, useState } from 'react'
import DOMPurify from 'dompurify'
import hljs from 'highlight.js/lib/common'
import {
  Check,
  ChevronDown,
  ChevronRight,
  Copy,
  Eye,
  EyeOff,
  Pencil,
  Plus,
  RefreshCw,
  Sparkles,
  Terminal,
  Trash2,
} from 'lucide-react'
import { DQButton, DQCard, DQIconButton, DQInput, DQTextarea } from '@/components/dq'
import { interviewApi } from '@/lib/interviewApi'
import { libraryApi } from '@/lib/libraryApi'
import {
  extractImageFilesFromClipboard,
  extractImageFilesFromDrop,
  insertMarkdownAtSelection,
} from '@/lib/markdownImagePaste'
import { questionLeetCodeSlug, type AlgorithmSolution, type BankQuestion } from '@/lib/libraryTypes'
import { useAppStore } from '@/stores/useAppStore'
import { useLibraryStore } from '@/stores/useLibraryStore'
import { MarkdownRenderer } from './MarkdownRenderer'

interface AlgorithmNotesSectionProps {
  question: BankQuestion
  readOnly?: boolean
}

function escapeHtml(s: string): string {
  return s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
}

/** Split hljs HTML by newline while properly closing & reopening multiline <span> tags per table row. */
function splitHighlightedLines(html: string): string[] {
  const rawLines = html.split('\n')
  const openStack: string[] = []
  return rawLines.map((line) => {
    const prefix = openStack.join('')
    const tagRe = /<(\/?)span([^>]*)>/g
    let m: RegExpExecArray | null
    while ((m = tagRe.exec(line)) !== null) {
      if (m[1] === '/') {
        openStack.pop()
      } else {
        openStack.push(`<span${m[2]}>`)
      }
    }
    const suffix = '</span>'.repeat(openStack.length)
    return prefix + line + suffix
  })
}

async function copyCodeText(text: string): Promise<boolean> {
  try {
    if (navigator.clipboard?.writeText) {
      await navigator.clipboard.writeText(text)
      return true
    }
  } catch {
    // fallback below for HTTP LAN deployments
  }
  const ta = document.createElement('textarea')
  ta.value = text
  ta.style.position = 'fixed'
  ta.style.opacity = '0'
  document.body.appendChild(ta)
  ta.select()
  const ok = document.execCommand('copy')
  document.body.removeChild(ta)
  return ok
}

export function AlgorithmNotesSection({ question, readOnly = false }: AlgorithmNotesSectionProps) {
  const run = useLibraryStore((s) => s.run)
  const setDirtyTabKey = useLibraryStore((s) => s.setDirtyTabKey)
  const showToast = useAppStore((s) => s.showToast)

  const solutions = question.solutions ?? []
  const slug = questionLeetCodeSlug(question)

  const [descOpen, setDescOpen] = useState(false)
  const [descHtml, setDescHtml] = useState<string | null>(null)
  const [descLoading, setDescLoading] = useState(false)
  const [descErr, setDescErr] = useState<string | null>(null)

  const [selectedSolId, setSelectedSolId] = useState<string | null>(solutions[0]?.id ?? null)
  const [showACM, setShowACM] = useState(false)
  const [hideCode, setHideCode] = useState(false)
  const [copied, setCopied] = useState(false)
  const [genACM, setGenACM] = useState(false)

  const [editing, setEditing] = useState<{ mode: 'add' | 'edit'; solId?: string } | null>(null)
  const [draftName, setDraftName] = useState('')
  const [draftNote, setDraftNote] = useState('')
  const [draftCode, setDraftCode] = useState('')
  const [draftACM, setDraftACM] = useState('')

  useEffect(() => {
    setSelectedSolId((prev) =>
      prev && solutions.some((s) => s.id === prev) ? prev : solutions[0]?.id ?? null,
    )
    setShowACM(false)
    setHideCode(false)
    setEditing(null)
  }, [question.id])

  useEffect(() => {
    if (readOnly) return
    setDirtyTabKey(editing ? `question:${question.id}` : null)
    return () => {
      if (useLibraryStore.getState().dirtyTabKey === `question:${question.id}`) {
        setDirtyTabKey(null)
      }
    }
  }, [editing, question.id, readOnly, setDirtyTabKey])

  useEffect(() => {
    setDescHtml(null)
    setDescErr(null)
    setDescOpen(false)
  }, [slug])

  const loadDescription = async (force = false) => {
    if (!slug) return
    setDescLoading(true)
    setDescErr(null)
    try {
      const res = await libraryApi.getLeetCodeDescription(slug, force)
      setDescHtml(
        DOMPurify.sanitize(res.html, {
          ADD_TAGS: ['sup', 'sub', 'pre', 'code', 'img', 'table', 'thead', 'tbody', 'tr', 'th', 'td'],
        }),
      )
    } catch (e) {
      setDescErr(e instanceof Error ? e.message : '加载题目描述失败')
    } finally {
      setDescLoading(false)
    }
  }

  const activeSol = solutions.find((s) => s.id === selectedSolId) ?? solutions[0] ?? null

  const startAdd = () => {
    setDraftName('')
    setDraftNote('')
    setDraftCode('')
    setDraftACM('')
    setEditing({ mode: 'add' })
  }

  const startEdit = (sol: AlgorithmSolution) => {
    setDraftName(sol.name)
    setDraftNote(sol.note ?? '')
    setDraftCode(sol.code)
    setDraftACM(sol.acm_code ?? '')
    setEditing({ mode: 'edit', solId: sol.id })
  }

  const handleSaveSolution = async () => {
    const name = draftName.trim()
    if (!name) return
    const nextSol: AlgorithmSolution = {
      id: editing?.mode === 'edit' && editing.solId ? editing.solId : crypto.randomUUID(),
      name,
      code: draftCode,
      ...(draftNote.trim() ? { note: draftNote.trim() } : {}),
      ...(draftACM.trim() ? { acm_code: draftACM } : {}),
    }
    const nextList =
      editing?.mode === 'edit'
        ? solutions.map((s) => (s.id === nextSol.id ? nextSol : s))
        : [...solutions, nextSol]
    const ok = await run(
      () => libraryApi.updateQuestion(question.id, { solutions: nextList }),
      editing?.mode === 'edit' ? '已更新解法' : '已添加解法',
    )
    if (ok) {
      setSelectedSolId(nextSol.id)
      setEditing(null)
    }
  }

  const handleDeleteSolution = async (solId: string) => {
    if (!window.confirm('确定删除这个解法？此操作无法撤销。')) return
    const nextList = solutions.filter((s) => s.id !== solId)
    const ok = await run(
      () => libraryApi.updateQuestion(question.id, { solutions: nextList }),
      '已删除解法',
    )
    if (ok) {
      setSelectedSolId(nextList[0]?.id ?? null)
    }
  }

  const displayedCode = showACM ? activeSol?.acm_code ?? '' : activeSol?.code ?? ''

  const highlightedLines = useMemo(() => {
    if (!displayedCode) return []
    try {
      const html = hljs.highlightAuto(displayedCode).value
      return splitHighlightedLines(html)
    } catch {
      return escapeHtml(displayedCode).split('\n')
    }
  }, [displayedCode])

  const copyCode = async () => {
    if (!displayedCode) return
    const ok = await copyCodeText(displayedCode)
    if (!ok) {
      showToast('复制失败，请手动选中代码复制', 'failure')
      return
    }
    setCopied(true)
    showToast('已复制代码', 'success')
    window.setTimeout(() => setCopied(false), 1500)
  }

  return (
    <div className="space-y-4">
      {/* Collapsible LeetCode Problem Description */}
      {slug && (
        <DQCard radius={10} className="overflow-hidden">
          <div className="flex items-center justify-between px-3 py-2">
            <button
              type="button"
              onClick={() => {
                const next = !descOpen
                setDescOpen(next)
                if (next && !descHtml && !descLoading) void loadDescription(false)
              }}
              className="flex flex-1 items-center gap-1.5 text-left text-[12.5px] font-semibold text-dq-ink cursor-pointer"
            >
              {descOpen ? <ChevronDown className="h-3.5 w-3.5" /> : <ChevronRight className="h-3.5 w-3.5" />}
              <span>题目描述（LeetCode）</span>
            </button>
            {descOpen && (
              <DQIconButton
                disabled={descLoading}
                onClick={() => void loadDescription(true)}
                title="重新拉取题面"
              >
                <RefreshCw className={`h-3 w-3 ${descLoading ? 'animate-spin' : ''}`} />
              </DQIconButton>
            )}
          </div>
          {descOpen && (
            <div className="border-t border-dq-line px-4 py-3 text-[13px] leading-relaxed text-dq-ink">
              {descLoading ? (
                <div className="py-4 text-center text-[12px] text-dq-secondary">正在从力扣加载题面…</div>
              ) : descErr ? (
                <div className="text-[12px] text-dq-danger">{descErr}</div>
              ) : descHtml ? (
                <div
                  className="w2o-doc-root w2o-compact [&_pre]:rounded-[8px] [&_pre]:bg-dq-track/75 [&_pre]:font-mono [&_pre]:text-[12px] [&_img]:max-h-[260px] [&_img]:max-w-[480px] [&_img]:bg-white [&_img]:p-2"
                  dangerouslySetInnerHTML={{ __html: descHtml }}
                />
              ) : null}
            </div>
          )}
        </DQCard>
      )}

      {/* Multi-solution Notes Section */}
      <div className="space-y-2.5">
        <div className="flex items-center justify-between gap-2">
          <div className="flex items-center gap-2">
            <h3 className="text-[14px] font-semibold text-dq-ink">解题笔记</h3>
            <span className="dq-tabular rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-medium text-dq-accent">
              {solutions.length} 种解法
            </span>
          </div>
          {!readOnly && !editing && (
            <DQButton icon={<Plus className="h-3.5 w-3.5" />} onClick={startAdd}>
              添加解法
            </DQButton>
          )}
        </div>

        {editing ? (
          <DQCard radius={10} className="space-y-3 p-3.5">
            <div className="text-[12.5px] font-semibold text-dq-ink">
              {editing.mode === 'add' ? '新增解法' : '编辑解法'}
            </div>
            <DQInput
              value={draftName}
              onChange={(e) => setDraftName(e.target.value)}
              placeholder="方法名称（如：双指针、滑动窗口、单调栈）"
            />
            <DQTextarea
              rows={2}
              value={draftNote}
              onChange={(e) => setDraftNote(e.target.value)}
              onPaste={async (e) => {
                const imgs = extractImageFilesFromClipboard(e)
                if (imgs.length === 0) return
                e.preventDefault()
                const el = e.currentTarget
                try {
                  const uploaded = await Promise.all(imgs.map((f) => libraryApi.uploadQuestionAsset(f)))
                  const lines = uploaded.map((u) => `![图片](${u.relativePath})`)
                  setDraftNote((prev) => insertMarkdownAtSelection(el, prev, lines).nextValue)
                } catch (err) {
                  showToast(err instanceof Error ? err.message : '图片上传失败', 'failure')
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
                  setDraftNote((prev) => insertMarkdownAtSelection(el, prev, lines).nextValue)
                } catch (err) {
                  showToast(err instanceof Error ? err.message : '图片上传失败', 'failure')
                }
              }}
              placeholder="思路与时间/空间复杂度要点"
            />
            <div className="space-y-1">
              <div className="text-[11px] font-medium text-dq-secondary">解题代码</div>
              <textarea
                rows={10}
                spellCheck={false}
                value={draftCode}
                onChange={(e) => setDraftCode(e.target.value)}
                placeholder="// 粘贴核心解法代码…"
                className="w-full rounded-[9px] border border-dq-line bg-dq-canvas px-3 py-2 font-mono text-[12.5px] leading-[1.55] text-dq-ink outline-none focus:border-dq-accent"
              />
            </div>
            <div className="space-y-1">
              <div className="text-[11px] font-medium text-dq-secondary">ACM 完整可运行代码</div>
              <textarea
                rows={5}
                spellCheck={false}
                value={draftACM}
                onChange={(e) => setDraftACM(e.target.value)}
                placeholder="// 含标准输入输出 main() 的 ACM 版本"
                className="w-full rounded-[9px] border border-dq-line bg-dq-canvas px-3 py-2 font-mono text-[12px] leading-[1.5] text-dq-ink outline-none focus:border-dq-accent"
              />
            </div>
            <div className="flex justify-end gap-2">
              <DQButton onClick={() => setEditing(null)}>取消</DQButton>
              <DQButton prominent disabled={!draftName.trim()} onClick={() => void handleSaveSolution()}>
                保存解法
              </DQButton>
            </div>
          </DQCard>
        ) : solutions.length === 0 ? (
          <DQCard radius={10} className="py-8 text-center text-[12.5px] text-dq-secondary">
            暂无解题笔记，点击「添加解法」记录思路与代码模板。
          </DQCard>
        ) : activeSol ? (
          <DQCard radius={10} className="space-y-3 p-3">
            {/* Solution Tabs + Action Bar */}
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="flex flex-wrap items-center gap-1.5">
                {solutions.map((s) => {
                  const active = s.id === activeSol.id
                  return (
                    <button
                      key={s.id}
                      type="button"
                      onClick={() => {
                        setSelectedSolId(s.id)
                        setShowACM(false)
                      }}
                      className={[
                        'rounded-full px-2.5 py-1 text-[12px] font-medium transition-colors cursor-pointer',
                        active
                          ? 'bg-dq-accent-fill text-white'
                          : 'bg-dq-canvas text-dq-secondary hover:bg-dq-hover hover:text-dq-ink',
                      ].join(' ')}
                    >
                      {s.name}
                    </button>
                  )
                })}
              </div>

              <div className="flex flex-wrap items-center gap-1">
                <DQIconButton
                  active={showACM}
                  onClick={() => setShowACM((v) => !v)}
                  title="切换 ACM 标准输入输出模式"
                >
                  <Terminal className="h-3 w-3" />
                  <span>ACM</span>
                  {activeSol.acm_code?.trim() && (
                    <span className="h-[5px] w-[5px] rounded-full bg-dq-accent" />
                  )}
                </DQIconButton>
                <DQIconButton
                  active={hideCode}
                  onClick={() => setHideCode((v) => !v)}
                  title={hideCode ? '显示代码' : '隐藏代码主动回忆背诵'}
                >
                  {hideCode ? <Eye className="h-3 w-3" /> : <EyeOff className="h-3 w-3" />}
                  <span>{hideCode ? '显示代码' : '隐藏背诵'}</span>
                </DQIconButton>
                <DQIconButton onClick={() => void copyCode()} title="复制代码">
                  {copied ? <Check className="h-3 w-3 text-dq-success" /> : <Copy className="h-3 w-3" />}
                  <span>{copied ? '已复制' : '复制'}</span>
                </DQIconButton>
                {!readOnly && (
                  <>
                    <DQIconButton onClick={() => startEdit(activeSol)} title="编辑解法">
                      <Pencil className="h-3 w-3" />
                    </DQIconButton>
                    <DQIconButton
                      onClick={() => void handleDeleteSolution(activeSol.id)}
                      title="删除解法"
                    >
                      <Trash2 className="h-3 w-3 text-dq-danger" />
                    </DQIconButton>
                  </>
                )}
              </div>
            </div>

            {/* Complexity & Approach Note */}
            {activeSol.note?.trim() && (
              <div className="rounded-[8px] bg-[color-mix(in_srgb,var(--dq-soft)_55%,transparent)] px-3 py-2">
                <div className="mb-1 text-[11px] font-semibold text-dq-accent">思路与复杂度</div>
                <MarkdownRenderer markdown={activeSol.note} compact />
              </div>
            )}

            {/* Highlighted Code Block with Line-Number Gutter or Active Recall Box */}
            {hideCode ? (
              <button
                type="button"
                onClick={() => setHideCode(false)}
                className="flex w-full flex-col items-center justify-center gap-1.5 rounded-[9px] border border-dashed border-dq-line bg-dq-canvas/60 py-7 text-[12.5px] text-dq-secondary hover:border-dq-accent hover:text-dq-accent cursor-pointer"
              >
                <EyeOff className="h-5 w-5" />
                <span>代码已隐藏（主动回忆背诵模式 · 点击显示）</span>
              </button>
            ) : showACM && !activeSol.acm_code?.trim() ? (
              <div className="flex flex-col items-center gap-2 rounded-[9px] border border-dashed border-dq-line bg-dq-canvas/50 py-6 text-[12px] text-dq-secondary">
                <span>尚未填写此解法的 ACM 完整代码。</span>
                {!readOnly && (
                  <div className="flex flex-wrap items-center gap-2">
                    <DQButton
                      prominent
                      disabled={genACM || !activeSol.code.trim()}
                      icon={<Sparkles className="h-3.5 w-3.5" />}
                      onClick={async () => {
                        setGenACM(true)
                        try {
                          const res = await interviewApi.generateACMCode({
                            title: question.title,
                            methodName: activeSol.name,
                            coreCode: activeSol.code,
                            description: descHtml ? descHtml.replace(/<[^>]+>/g, ' ').slice(0, 1500) : '',
                          })
                          const nextList = solutions.map((s) =>
                            s.id === activeSol.id ? { ...s, acm_code: res.acmCode } : s,
                          )
                          await run(
                            () => libraryApi.updateQuestion(question.id, { solutions: nextList }),
                            'AI 已生成并保存 ACM 代码',
                          )
                        } catch (e) {
                          showToast(e instanceof Error ? e.message : '生成 ACM 代码失败', 'failure')
                        } finally {
                          setGenACM(false)
                        }
                      }}
                    >
                      {genACM ? 'AI 生成中…' : 'AI 生成 ACM 代码'}
                    </DQButton>
                    <DQButton onClick={() => startEdit(activeSol)}>手动填写 ACM 代码</DQButton>
                  </div>
                )}
              </div>
            ) : (
              <div className="w2o-code overflow-x-auto rounded-[9px] border border-dq-line bg-dq-canvas/75 font-mono text-[12.5px] leading-[1.6]">
                <table className="w-full border-collapse">
                  <tbody>
                    {highlightedLines.map((lineHtml, i) => (
                      <tr key={i} className="hover:bg-dq-hover/35">
                        <td className="dq-tabular w-10 select-none border-r border-dq-line px-2.5 text-right text-[11px] text-dq-secondary/70">
                          {i + 1}
                        </td>
                        <td
                          className="whitespace-pre px-3 text-dq-ink"
                          dangerouslySetInnerHTML={{ __html: lineHtml || ' ' }}
                        />
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </DQCard>
        ) : null}
      </div>
    </div>
  )
}
