import { useEffect, useMemo, useState } from 'react'
import { Check, Copy } from 'lucide-react'
import { DQButton, DQCard, DQDialog, DQInput, DQSegmented, DQTextarea, FieldLabel } from '@/components/dq'
import { quickNoteDisplayTitle } from '@/lib/libraryTypes'
import { useAppStore } from '@/stores/useAppStore'
import { useLibraryStore } from '@/stores/useLibraryStore'
import { useQuickNotesStore } from '@/stores/useQuickNotesStore'

type AnswerStyle = 'interviewDeepDive' | 'intuitiveExplain' | 'sourceCodeVerify' | 'conciseMemory'

const STYLE_OPTIONS: Array<{ id: AnswerStyle; title: string; desc: string; instruction: string }> = [
  {
    id: 'interviewDeepDive',
    title: '面试实战深挖',
    desc: '结论先行 + 底层原理 + 高频追问与线上权衡',
    instruction: '按真实技术面试高分口径作答：先给清晰结论，再拆解核心原理与工程落地，并补充面试官常问的权衡与边界。',
  },
  {
    id: 'intuitiveExplain',
    title: '通俗原理拆解',
    desc: '先讲清直觉与类比，再过渡到关键机制',
    instruction: '先用通俗直观的逻辑讲清「为什么这样设计」，再逐步展开底层数据结构、流程与关键细节。',
  },
  {
    id: 'sourceCodeVerify',
    title: '源码与工程核验',
    desc: '结合项目代码与配置给出精准核验依据',
    instruction: '结合关联项目/经历源码与技术栈细节逐条核验，指出可能存在的理解偏差、实现陷阱与可验证指标。',
  },
  {
    id: 'conciseMemory',
    title: '背诵速记版',
    desc: '高度浓缩要点，便于考前快速复述',
    instruction: '提炼结构化背诵要点，每条控制在 1-2 句话内，保留高频关键词与数字指标，方便口述复述。',
  },
]

const DEFAULT_KNOWLEDGE_TOPICS = [
  'Java 基础', 'Java 并发', 'JVM', 'MySQL', 'Redis',
  '计算机网络', '操作系统', '分布式与微服务', '消息队列', '系统设计',
]

export function QuickNoteAgentPromptModal() {
  const req = useQuickNotesStore((s) => s.agentPrompt)
  const close = () => useQuickNotesStore.getState().openAgentPrompt(null)
  const notes = useQuickNotesStore((s) => s.notes)
  const snapshot = useLibraryStore((s) => s.snapshot)
  const loadLibrary = useLibraryStore((s) => s.load)
  const showToast = useAppStore((s) => s.showToast)

  const [scope, setScope] = useState<'single' | 'selected' | 'day' | 'all'>('all')
  const [singleId, setSingleId] = useState('')
  const [selectedIds, setSelectedIds] = useState<string[]>([])
  const [dayKey, setDayKey] = useState('')
  const [projectIds, setProjectIds] = useState<string[]>([])
  const [experienceIds, setExperienceIds] = useState<string[]>([])
  const [topics, setTopics] = useState<string[]>([])
  const [includeAlgorithm, setIncludeAlgorithm] = useState(false)
  const [includeLibraryPath, setIncludeLibraryPath] = useState(true)
  const [style, setStyle] = useState<AnswerStyle>('interviewDeepDive')
  const [numberByNote, setNumberByNote] = useState(true)
  const [includeFollowUps, setIncludeFollowUps] = useState(true)
  const [includePitfalls, setIncludePitfalls] = useState(true)
  const [suggestBankAdditions, setSuggestBankAdditions] = useState(false)
  const [targetRole, setTargetRole] = useState('软件研发工程师')
  const [extraInstruction, setExtraInstruction] = useState('')
  const [copied, setCopied] = useState(false)

  const allDayKeys = useMemo(
    () => Array.from(new Set(notes.map((n) => n.dayKey))).sort((a, b) => b.localeCompare(a)),
    [notes],
  )

  useEffect(() => {
    if (!req) return
    if (!snapshot) void loadLibrary()
    setScope(req.scope)
    setSingleId(req.noteId || notes[0]?.id || '')
    setSelectedIds(req.selectedIds ?? [])
    setDayKey(req.dayKey || allDayKeys[0] || '')
    setCopied(false)
  }, [req])

  const projects = snapshot?.bank.projects ?? []
  const experiences = snapshot?.bank.experiences ?? []
  const knowledgeTopicOptions = useMemo(() => {
    const fams = (snapshot?.groups ?? []).filter((g) => g.section === '八股').map((g) => g.title)
    return fams.length > 0 ? fams : DEFAULT_KNOWLEDGE_TOPICS
  }, [snapshot?.groups])

  const includedNotes = useMemo(() => {
    if (scope === 'single') return notes.filter((n) => n.id === singleId)
    if (scope === 'selected') {
      const set = new Set(selectedIds)
      return notes.filter((n) => set.has(n.id))
    }
    if (scope === 'day') return notes.filter((n) => n.dayKey === dayKey)
    return notes
  }, [scope, singleId, selectedIds, dayKey, notes])

  const promptText = useMemo(() => {
    const role = targetRole.trim() || '软件研发工程师'
    const lines: string[] = [
      `你是一位资深技术面试官与工程导师。我的目标岗位为「${role}」，请结合以下背景与我的学习便签，逐条给出准确、可落地的解答与复盘建议。`,
    ]

    const contextSections: string[] = []
    if (projectIds.length > 0) {
      const chosen = projects.filter((p) => projectIds.includes(p.id))
      if (chosen.length > 0) {
        contextSections.push(
          '### 关联项目\n' +
            chosen
              .map((p) => {
                const bits = [p.name, p.tech_stack ? `技术栈：${p.tech_stack}` : '', p.source_root ? `源码路径：${p.source_root}` : ''].filter(Boolean)
                return `- ${bits.join(' ｜ ')}`
              })
              .join('\n'),
        )
      }
    }
    if (experienceIds.length > 0) {
      const chosen = experiences.filter((e) => experienceIds.includes(e.id))
      if (chosen.length > 0) {
        contextSections.push(
          '### 关联实习 / 正职经历\n' +
            chosen
              .map((e) => {
                const kindTitle = e.kind === 'full_time' ? '正职' : '实习'
                const meta = [e.company, e.team, e.role, e.period].filter(Boolean).join(' · ')
                return `- [${kindTitle}] ${e.name}${meta ? `（${meta}）` : ''}`
              })
              .join('\n'),
        )
      }
    }
    if (topics.length > 0) {
      contextSections.push(`### 关联八股专题\n- ${topics.join('、')}`)
    }
    if (includeAlgorithm) {
      contextSections.push('### 关联算法视角\n- 涉及算法或数据结构时，请给出时间/空间复杂度分析、边界条件与常见变体。')
    }
    if (includeLibraryPath && snapshot?.libraryDir) {
      contextSections.push(`### 本地 Way2Offer 资料库参考\n- 资料库根目录：\`${snapshot.libraryDir}\``)
    }

    if (contextSections.length > 0) {
      lines.push('', '## 一、关联背景与核验依据', '', contextSections.join('\n\n'))
    }

    const styleObj = STYLE_OPTIONS.find((s) => s.id === style) ?? STYLE_OPTIONS[0]
    const reqBullets = [`- **回答风格（${styleObj.title}）**：${styleObj.instruction}`]
    if (numberByNote) reqBullets.push('- 请按下方「[便签 i]」编号逐条对应解答，不要漏项。')
    if (includeFollowUps) reqBullets.push('- 每条解答后补充 1–2 个面试官高频追问及答题思路。')
    if (includePitfalls) reqBullets.push('- 明确指出常见误区、边界条件或线上踩坑点。')
    if (suggestBankAdditions) reqBullets.push('- 若某条便签适合沉淀进 Way2Offer 面试题库，请在末尾给出建议归属分类与精炼题干。')
    if (extraInstruction.trim()) reqBullets.push(`- 额外要求：${extraInstruction.trim()}`)

    lines.push('', '## 二、回答要求', '', reqBullets.join('\n'))

    const scopeLabel =
      scope === 'single' ? '单条便签' : scope === 'selected' ? '已勾选便签' : scope === 'day' ? `日期 ${dayKey}` : '全部便签'
    lines.push('', `## 三、待解答便签（范围：${scopeLabel}，共 ${includedNotes.length} 条）`, '')
    if (includedNotes.length === 0) {
      lines.push('（当前筛选范围下暂无便签）')
    } else {
      includedNotes.forEach((n, idx) => {
        lines.push(`### [便签 ${idx + 1}] ${quickNoteDisplayTitle(n)}（日期：${n.dayKey}）`)
        lines.push(n.content.trim() || '（仅标题，无正文）')
        lines.push('')
      })
    }
    return lines.join('\n').trim()
  }, [
    targetRole, projectIds, projects, experienceIds, experiences, topics,
    includeAlgorithm, includeLibraryPath, snapshot?.libraryDir, style,
    numberByNote, includeFollowUps, includePitfalls, suggestBankAdditions,
    extraInstruction, scope, dayKey, includedNotes,
  ])

  const toggleItem = (list: string[], id: string, setter: (v: string[]) => void) => {
    setter(list.includes(id) ? list.filter((x) => x !== id) : [...list, id])
  }

  const copyPrompt = async () => {
    try {
      if (navigator.clipboard?.writeText) {
        await navigator.clipboard.writeText(promptText)
      } else {
        throw new Error('clipboard unavailable')
      }
    } catch {
      const ta = document.createElement('textarea')
      ta.value = promptText
      ta.style.position = 'fixed'
      ta.style.opacity = '0'
      document.body.appendChild(ta)
      ta.select()
      const ok = document.execCommand('copy')
      document.body.removeChild(ta)
      if (!ok) {
        showToast('复制失败，请手动选中预览区文本复制', 'failure')
        return
      }
    }
    setCopied(true)
    showToast('已复制 Agent 提示词到剪贴板', 'success')
    window.setTimeout(() => setCopied(false), 1800)
  }

  return (
    <DQDialog
      open={req !== null}
      title="组装外部 Agent 提问提示词"
      onClose={close}
      width={920}
      canvasBody
      footer={
        <>
          <span className="dq-tabular mr-auto text-[11.5px] text-dq-secondary">
            含 {includedNotes.length} 条便签 · {promptText.length} 字
          </span>
          <DQButton onClick={close}>关闭</DQButton>
          <DQButton
            prominent
            disabled={includedNotes.length === 0}
            icon={copied ? <Check className="h-3.5 w-3.5" /> : <Copy className="h-3.5 w-3.5" />}
            onClick={() => void copyPrompt()}
          >
            {copied ? '已复制提示词' : '一键复制提示词'}
          </DQButton>
        </>
      }
    >
      <div className="grid grid-cols-1 gap-4 md:grid-cols-[360px_1fr]">
        {/* Left Config Column */}
        <div className="space-y-3">
          <DQCard radius={10} className="space-y-2.5 p-3">
            <FieldLabel>1. 便签范围</FieldLabel>
            <DQSegmented<'single' | 'selected' | 'day' | 'all'>
              fill
              value={scope}
              onChange={setScope}
              className="[&>button]:!px-1.5 [&>button]:!text-[11.5px]"
              options={[
                { value: 'single', title: '单个' },
                { value: 'selected', title: `已勾选(${selectedIds.length})` },
                { value: 'day', title: '按日期' },
                { value: 'all', title: `全部(${notes.length})` },
              ]}
            />
            {scope === 'single' && (
              <select
                value={singleId}
                onChange={(e) => setSingleId(e.target.value)}
                className="w-full rounded-[8px] border border-dq-line bg-dq-canvas px-2.5 py-1.5 text-[12px] text-dq-ink outline-none"
              >
                {notes.map((n) => (
                  <option key={n.id} value={n.id}>
                    {n.dayKey} · {quickNoteDisplayTitle(n)}
                  </option>
                ))}
              </select>
            )}
            {scope === 'day' && (
              <select
                value={dayKey}
                onChange={(e) => setDayKey(e.target.value)}
                className="w-full rounded-[8px] border border-dq-line bg-dq-canvas px-2.5 py-1.5 text-[12px] text-dq-ink outline-none"
              >
                {allDayKeys.map((d) => (
                  <option key={d} value={d}>
                    {d}
                  </option>
                ))}
              </select>
            )}
            {scope === 'selected' && (
              <div className="space-y-1.5">
                <div className="flex items-center justify-end gap-2 text-[11px]">
                  <button
                    type="button"
                    onClick={() => setSelectedIds(notes.map((n) => n.id))}
                    className="text-dq-accent hover:underline cursor-pointer"
                  >
                    全选
                  </button>
                  <button
                    type="button"
                    onClick={() => setSelectedIds([])}
                    className="text-dq-secondary hover:underline cursor-pointer"
                  >
                    清空
                  </button>
                </div>
                <div className="max-h-[110px] space-y-1 overflow-y-auto rounded-[8px] border border-dq-line bg-dq-canvas p-1.5">
                  {notes.map((n) => (
                    <label key={n.id} className="flex items-center gap-1.5 px-1 py-0.5 text-[11.5px] cursor-pointer">
                      <input
                        type="checkbox"
                        checked={selectedIds.includes(n.id)}
                        onChange={() => toggleItem(selectedIds, n.id, setSelectedIds)}
                        className="accent-dq-accent"
                      />
                      <span className="min-w-0 flex-1 truncate text-dq-ink">{quickNoteDisplayTitle(n)}</span>
                      <span className="dq-tabular shrink-0 text-[10px] text-dq-secondary">{n.dayKey}</span>
                    </label>
                  ))}
                </div>
              </div>
            )}
          </DQCard>

          <DQCard radius={10} className="space-y-2.5 p-3">
            <FieldLabel>2. 关联上下文</FieldLabel>
            {projects.length > 0 && (
              <div className="space-y-1">
                <div className="text-[11px] text-dq-secondary">项目</div>
                <div className="flex flex-wrap gap-1">
                  {projects.map((p) => {
                    const on = projectIds.includes(p.id)
                    return (
                      <button
                        key={p.id}
                        type="button"
                        onClick={() => toggleItem(projectIds, p.id, setProjectIds)}
                        className={`rounded-full px-2.5 py-0.5 text-[11px] cursor-pointer transition-colors ${
                          on ? 'bg-dq-accent-fill text-white' : 'bg-dq-canvas text-dq-ink hover:bg-dq-hover'
                        }`}
                      >
                        {p.name}
                      </button>
                    )
                  })}
                </div>
              </div>
            )}
            {experiences.length > 0 && (
              <div className="space-y-1">
                <div className="text-[11px] text-dq-secondary">实习 / 正职</div>
                <div className="flex flex-wrap gap-1">
                  {experiences.map((e) => {
                    const on = experienceIds.includes(e.id)
                    return (
                      <button
                        key={e.id}
                        type="button"
                        onClick={() => toggleItem(experienceIds, e.id, setExperienceIds)}
                        className={`rounded-full px-2.5 py-0.5 text-[11px] cursor-pointer transition-colors ${
                          on ? 'bg-dq-accent-fill text-white' : 'bg-dq-canvas text-dq-ink hover:bg-dq-hover'
                        }`}
                      >
                        {e.name}
                      </button>
                    )
                  })}
                </div>
              </div>
            )}
            <div className="space-y-1">
              <div className="text-[11px] text-dq-secondary">八股专题</div>
              <div className="flex flex-wrap gap-1">
                {knowledgeTopicOptions.map((tp) => {
                  const on = topics.includes(tp)
                  return (
                    <button
                      key={tp}
                      type="button"
                      onClick={() => toggleItem(topics, tp, setTopics)}
                      className={`rounded-full px-2 py-0.5 text-[11px] cursor-pointer transition-colors ${
                        on ? 'bg-dq-accent-fill text-white' : 'bg-dq-canvas text-dq-secondary hover:bg-dq-hover hover:text-dq-ink'
                      }`}
                    >
                      {tp}
                    </button>
                  )
                })}
              </div>
            </div>
            <div className="flex flex-wrap gap-3 pt-1 text-[11.5px] text-dq-ink">
              <label className="flex items-center gap-1.5 cursor-pointer">
                <input type="checkbox" checked={includeAlgorithm} onChange={(e) => setIncludeAlgorithm(e.target.checked)} className="accent-dq-accent" />
                结合算法视角
              </label>
              <label className="flex items-center gap-1.5 cursor-pointer">
                <input type="checkbox" checked={includeLibraryPath} onChange={(e) => setIncludeLibraryPath(e.target.checked)} className="accent-dq-accent" />
                附带资料库路径
              </label>
            </div>
          </DQCard>

          <DQCard radius={10} className="space-y-2 p-3">
            <FieldLabel>3. 回答风格与增强选项</FieldLabel>
            <div className="grid grid-cols-2 gap-1.5">
              {STYLE_OPTIONS.map((opt) => (
                <button
                  key={opt.id}
                  type="button"
                  onClick={() => setStyle(opt.id)}
                  className={`rounded-[8px] border p-2 text-left transition-colors cursor-pointer ${
                    style === opt.id
                      ? 'border-dq-accent bg-dq-soft text-dq-accent'
                      : 'border-dq-line bg-dq-canvas text-dq-ink hover:bg-dq-hover'
                  }`}
                >
                  <div className="text-[12px] font-semibold">{opt.title}</div>
                  <div className="mt-0.5 text-[10.5px] text-dq-secondary line-clamp-2">{opt.desc}</div>
                </button>
              ))}
            </div>
            <div className="grid grid-cols-2 gap-1.5 pt-1 text-[11.5px] text-dq-ink">
              <label className="flex items-center gap-1.5 cursor-pointer">
                <input type="checkbox" checked={numberByNote} onChange={(e) => setNumberByNote(e.target.checked)} className="accent-dq-accent" />
                按便签编号逐条答
              </label>
              <label className="flex items-center gap-1.5 cursor-pointer">
                <input type="checkbox" checked={includeFollowUps} onChange={(e) => setIncludeFollowUps(e.target.checked)} className="accent-dq-accent" />
                补充高频追问
              </label>
              <label className="flex items-center gap-1.5 cursor-pointer">
                <input type="checkbox" checked={includePitfalls} onChange={(e) => setIncludePitfalls(e.target.checked)} className="accent-dq-accent" />
                指出误区与边界
              </label>
              <label className="flex items-center gap-1.5 cursor-pointer">
                <input type="checkbox" checked={suggestBankAdditions} onChange={(e) => setSuggestBankAdditions(e.target.checked)} className="accent-dq-accent" />
                建议沉淀入题库
              </label>
            </div>
          </DQCard>

          <DQCard radius={10} className="space-y-2 p-3">
            <FieldLabel>4. 目标岗位与额外要求</FieldLabel>
            <DQInput value={targetRole} onChange={(e) => setTargetRole(e.target.value)} placeholder="目标岗位" />
            <DQTextarea
              rows={2}
              value={extraInstruction}
              onChange={(e) => setExtraInstruction(e.target.value)}
              placeholder="补充额外约束…"
            />
          </DQCard>
        </div>

        {/* Right Live Preview Column */}
        <div className="flex max-h-[360px] flex-col rounded-[10px] border border-dq-line bg-dq-surface p-3 md:sticky md:top-0 md:max-h-[calc(86vh-140px)]">
          <div className="mb-2 flex items-center justify-between text-[12px] font-semibold text-dq-secondary">
            <span>实时提示词预览（Markdown）</span>
            <span className="dq-tabular text-[11px]">{promptText.length} 字</span>
          </div>
          <pre className="min-h-0 flex-1 overflow-auto rounded-[8px] bg-dq-canvas p-3 font-mono text-[12px] leading-[1.6] text-dq-ink whitespace-pre-wrap">
            {promptText}
          </pre>
        </div>
      </div>
    </DQDialog>
  )
}
