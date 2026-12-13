import { useMemo, useRef, useState } from 'react'
import { Check, Copy, FileJson, FileText, ImagePlus, Sparkles, Upload } from 'lucide-react'
import {
  DQButton,
  DQCard,
  DQDialog,
  DQInput,
  DQSegmented,
  DQSwitch,
  DQTextarea,
  FieldLabel,
} from '@/components/dq'
import {
  backupApi,
  type ImportBundlePreviewResponse,
} from '@/lib/backupApi'
import { useAppStore } from '@/stores/useAppStore'
import { useLibraryStore } from '@/stores/useLibraryStore'

type WorkbenchTab = 'json' | 'markdown' | 'prompt'
type PromptScenario = 'interview' | 'project' | 'experience' | 'existingBank'

const SAMPLE_BUNDLE = JSON.stringify(
  {
    questions: [
      {
        title: 'Redis 缓存穿透、缓存击穿与缓存雪崩的成因与治理方案',
        section: '八股',
        topic: 'Redis',
        answer:
          '**1. 缓存穿透**：查询不存在的 key 直达 DB。方案：布隆过滤器拦截 + 缓存空值（短 TTL）。\n**2. 缓存击穿**：热点 key 过期瞬间大量并发回源。方案：互斥锁（SETNX）重建或逻辑过期异步刷新。\n**3. 缓存雪崩**：大面积 key 同刻失效或节点宕机。方案：TTL 加随机抖动 + 多级缓存 + 集群高可用与限流降级。',
        follow_ups: ['布隆过滤器误判率如何估算？删除元素怎么办？', '逻辑过期如何避免返回过旧数据？'],
      },
    ],
    personal_interview: {
      company: '示例公司',
      position: '后端研发工程师',
      round: '技术一面',
      result: '待定',
      summary: '重点考察高并发缓存与项目防超卖设计。',
    },
  },
  null,
  2,
)

export function ImportWorkbenchModal({ open, onClose }: { open: boolean; onClose: () => void }) {
  const snapshot = useLibraryStore((s) => s.snapshot)
  const applySnapshot = useLibraryStore((s) => s.applySnapshot)
  const openTab = useLibraryStore((s) => s.openTab)
  const setRoute = useAppStore((s) => s.setRoute)
  const showToast = useAppStore((s) => s.showToast)

  const [tab, setTab] = useState<WorkbenchTab>('json')

  // Tab 1: JSON Bundle Import
  const jsonFileRef = useRef<HTMLInputElement>(null)
  const [jsonText, setJsonText] = useState('')
  const [dupStrategy, setDupStrategy] = useState<'skip' | 'update' | 'create'>('skip')
  const [addToMemo, setAddToMemo] = useState(true)
  const [preview, setPreview] = useState<ImportBundlePreviewResponse | null>(null)
  const [jsonErr, setJsonErr] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)

  // Tab 2: Bulk Markdown + Companion Assets Upload
  const projects = snapshot?.bank.projects ?? []
  const experiences = snapshot?.bank.experiences ?? []
  const [docKind, setDocKind] = useState<'project' | 'experience'>('project')
  const [entityId, setEntityId] = useState(projects[0]?.id ?? '')
  const [docTitle, setDocTitle] = useState('')
  const [mdFile, setMdFile] = useState<File | null>(null)
  const [assetFiles, setAssetFiles] = useState<File[]>([])
  const mdInputRef = useRef<HTMLInputElement>(null)
  const assetsInputRef = useRef<HTMLInputElement>(null)

  // Tab 3: AI Prompt Generator
  const [scenario, setScenario] = useState<PromptScenario>('interview')
  const [selectedProjIds, setSelectedProjIds] = useState<string[]>(projects.map((p) => p.id))
  const [selectedExpIds, setSelectedExpIds] = useState<string[]>(experiences.map((e) => e.id))
  const [copiedPrompt, setCopiedPrompt] = useState(false)

  const activeEntities = docKind === 'project' ? projects : experiences
  const resolvedEntityId = activeEntities.some((e) => e.id === entityId) ? entityId : activeEntities[0]?.id ?? ''

  const generatedPrompt = useMemo(() => {
    const pNames = projects.filter((p) => selectedProjIds.includes(p.id)).map((p) => `${p.name}（id: ${p.id}, 前缀: ${p.prefix || 'P'}）`)
    const eNames = experiences.filter((e) => selectedExpIds.includes(e.id)).map((e) => `${e.name}（id: ${e.id}, 前缀: ${e.prefix || 'E'}）`)
    const entityBlock = [
      pNames.length ? `- 已登记项目：${pNames.join('、')}` : '',
      eNames.length ? `- 已登记实习/正职：${eNames.join('、')}` : '',
    ]
      .filter(Boolean)
      .join('\n')

    const goalMap: Record<PromptScenario, string> = {
      interview: '请将我接下来粘贴的面经逐题拆解、去重并提炼为可直接导入 Way2Offer Web 端的 JSON 导入包（包含 questions 与可选 personal_interview）。',
      project: '请阅读我提供的项目源码，提炼核心架构决策、高并发/数据一致性边界与追问链路，输出可直接导入 Way2Offer Web 端的项目题库 JSON 导入包（section 填 "项目"，project_id 对应下方 id）。',
      experience: '请基于我提供的实习/正职工作复盘素材（注意脱敏），按 STAR + 技术方案权衡提炼面试题与追问，输出可直接导入 Way2Offer Web 端的 JSON 导入包（section 填 "实习/正职"，experience_id 对应下方 id）。',
      existingBank: '请将我粘贴的存量学习笔记整理为结构清晰的面试问答，尽量保留原笔记正确要点并补全边界条件与追问，输出可直接导入 Way2Offer Web 端的 JSON 导入包。',
    }
    return `# Way2Offer Web 独立建库 / 面经导入指令\n\n${goalMap[scenario]}\n${entityBlock ? `\n## 关联档案\n${entityBlock}\n` : ''}\n## 输出格式（严格输出单个 JSON 代码块，可直接粘贴进 Way2Offer「导入题库 JSON」）\n\n\`\`\`json\n{\n  "questions": [\n    {\n      "title": "明确的一句话面试题干",\n      "section": "项目 | 实习/正职 | 八股 | 算法",\n      "topic": "如 Redis / MySQL / Go / 分布式 / 项目模块",\n      "project_id": "项目题填写对应 id，其他可省略",\n      "experience_id": "经历题填写对应 id，其他可省略",\n      "answer": "结论先行 + 关键原理 + 量化指标/边界条件（支持 Markdown 与 LaTeX）",\n      "follow_ups": ["追问 1", "追问 2"]\n    }\n  ],\n  "personal_interview": {\n    "company": "公司名（若为个人面经填写，否则省略）",\n    "position": "岗位",\n    "round": "技术一面",\n    "result": "通过 / 挂 / 待定",\n    "summary": "整场考察重点与失分复盘"\n  }\n}\n\`\`\`\n\n请先等待我发送原始素材，或直接解析我附在下方的内容。`
  }, [scenario, projects, experiences, selectedProjIds, selectedExpIds])

  const parseBundle = (): Record<string, unknown> | null => {
    const cleaned = jsonText
      .trim()
      .replace(/^```(?:json)?\s*/i, '')
      .replace(/\s*```$/i, '')
      .trim()
    if (!cleaned) {
      setJsonErr('请先粘贴或上传 JSON 导入包')
      return null
    }
    try {
      const obj = JSON.parse(cleaned)
      if (!obj || typeof obj !== 'object') {
        setJsonErr('JSON 根节点必须是对象（包含 questions 等字段）')
        return null
      }
      setJsonErr(null)
      return obj as Record<string, unknown>
    } catch (e) {
      setJsonErr(`JSON 解析失败：${e instanceof Error ? e.message : String(e)}`)
      return null
    }
  }

  const handlePreviewJSON = async () => {
    const obj = parseBundle()
    if (!obj) return
    setBusy(true)
    try {
      const res = await backupApi.importBundlePreview({
        ...obj,
        duplicateStrategy: dupStrategy,
        addToMemorization: addToMemo,
      })
      setPreview(res)
    } catch (e) {
      setJsonErr(e instanceof Error ? e.message : '预览校验失败')
    } finally {
      setBusy(false)
    }
  }

  const handleCommitJSON = async () => {
    const obj = parseBundle()
    if (!obj) return
    setBusy(true)
    try {
      const res = await backupApi.importBundleCommit({
        ...obj,
        duplicateStrategy: dupStrategy,
        addToMemorization: addToMemo,
      })
      applySnapshot(res.snapshot)
      showToast(
        `入库成功：新增 ${res.added} 题${res.updated ? ` · 更新 ${res.updated} 题` : ''}${res.skipped ? ` · 跳过重复 ${res.skipped} 题` : ''}`,
        'success',
      )
      setPreview(null)
      setJsonText('')
      onClose()
      setRoute({ kind: 'library' })
    } catch (e) {
      setJsonErr(e instanceof Error ? e.message : '入库失败')
    } finally {
      setBusy(false)
    }
  }

  const handleUploadMarkdown = async () => {
    if (!mdFile || !resolvedEntityId) return
    setBusy(true)
    try {
      const res = await backupApi.importMarkdownBundle({
        kind: docKind,
        entityId: resolvedEntityId,
        title: docTitle,
        markdown: mdFile,
        assets: assetFiles,
      })
      applySnapshot(res.snapshot)
      showToast(`已上传全景文档「${res.title}」（含 ${res.assetCount} 个配图资源）`, 'success')
      setMdFile(null)
      setAssetFiles([])
      setDocTitle('')
      onClose()
      setRoute({ kind: 'library' })
      openTab({ kind: docKind === 'project' ? 'projectDoc' : 'experienceDoc', id: res.docId }, { newTab: true })
    } catch (e) {
      showToast(e instanceof Error ? e.message : '上传文档失败', 'failure')
    } finally {
      setBusy(false)
    }
  }

  const toggleId = (list: string[], id: string, setter: (v: string[]) => void) =>
    setter(list.includes(id) ? list.filter((x) => x !== id) : [...list, id])

  return (
    <DQDialog
      open={open}
      title="建库与面经导入工作台"
      onClose={onClose}
      width={880}
      canvasBody
      footer={
        tab === 'json' ? (
          <>
            <DQButton onClick={onClose}>关闭</DQButton>
            <DQButton disabled={busy || !jsonText.trim()} onClick={() => void handlePreviewJSON()}>
              {busy ? '校验中…' : '预览与去重校验'}
            </DQButton>
            <DQButton
              prominent
              disabled={busy || !jsonText.trim()}
              icon={<Upload className="h-3.5 w-3.5" />}
              onClick={() => void handleCommitJSON()}
            >
              确认入库
            </DQButton>
          </>
        ) : tab === 'markdown' ? (
          <>
            <DQButton onClick={onClose}>关闭</DQButton>
            <DQButton
              prominent
              disabled={busy || !mdFile || !resolvedEntityId}
              icon={<Upload className="h-3.5 w-3.5" />}
              onClick={() => void handleUploadMarkdown()}
            >
              {busy ? '上传中…' : '上传文档并打开'}
            </DQButton>
          </>
        ) : (
          <>
            <DQButton onClick={onClose}>关闭</DQButton>
            <DQButton
              prominent
              icon={copiedPrompt ? <Check className="h-3.5 w-3.5" /> : <Copy className="h-3.5 w-3.5" />}
              onClick={async () => {
                await navigator.clipboard.writeText(generatedPrompt)
                setCopiedPrompt(true)
                showToast('已复制建库/面经导入 Prompt，可将 AI 输出粘贴到「导入 JSON」', 'success')
                window.setTimeout(() => setCopiedPrompt(false), 1800)
              }}
            >
              {copiedPrompt ? '已复制 Prompt' : '复制 AI 导入指令'}
            </DQButton>
          </>
        )
      }
    >
      <div className="space-y-4">
        <DQSegmented<WorkbenchTab>
          value={tab}
          onChange={setTab}
          fill
          options={[
            { value: 'json', title: '导入题库 / 面经 JSON' },
            { value: 'markdown', title: '上传全景文档与配图' },
            { value: 'prompt', title: 'AI 建库 Prompt 助手' },
          ]}
        />

        {tab === 'json' && (
          <div className="space-y-3">
            <DQCard radius={10} className="flex flex-wrap items-center justify-between gap-3 p-3 text-[12px]">
              <div className="flex flex-wrap items-center gap-2">
                <DQButton
                  icon={<FileJson className="h-3.5 w-3.5" />}
                  onClick={() => jsonFileRef.current?.click()}
                >
                  选择导入包 .json
                </DQButton>
                <input
                  ref={jsonFileRef}
                  type="file"
                  accept=".json,application/json"
                  className="hidden"
                  onChange={async (e) => {
                    const f = e.target.files?.[0]
                    if (!f) return
                    setJsonText(await f.text())
                    setPreview(null)
                    setJsonErr(null)
                    e.target.value = ''
                  }}
                />
                <DQButton
                  onClick={() => {
                    setJsonText(SAMPLE_BUNDLE)
                    setPreview(null)
                    setJsonErr(null)
                  }}
                >
                  载入示例模板
                </DQButton>
              </div>

              <div className="flex flex-wrap items-center gap-3">
                <div className="flex items-center gap-1.5">
                  <span className="text-dq-secondary">重复题处理</span>
                  <select
                    value={dupStrategy}
                    onChange={(e) => {
                      setDupStrategy(e.target.value as 'skip' | 'update' | 'create')
                      setPreview(null)
                    }}
                    className="rounded-[7px] border border-dq-line bg-dq-canvas px-2 py-1 text-[12px] text-dq-ink outline-none"
                  >
                    <option value="skip">跳过重复</option>
                    <option value="update">覆盖更新答案</option>
                    <option value="create">强制新建</option>
                  </select>
                </div>
                <label className="flex items-center gap-1.5 text-dq-ink">
                  <DQSwitch checked={addToMemo} onChange={setAddToMemo} />
                  <span>加入背诵题库</span>
                </label>
              </div>
            </DQCard>

            <div>
              <FieldLabel>粘贴 JSON 导入包（支持直接粘贴 AI 输出的 ```json``` 代码块）</FieldLabel>
              <DQTextarea
                rows={10}
                value={jsonText}
                onChange={(e) => {
                  setJsonText(e.target.value)
                  setPreview(null)
                }}
                placeholder='{"questions": [{"title": "...", "section": "八股", "topic": "Redis", "answer": "..."}]}'
                className="font-mono text-[12px]"
              />
            </div>

            {jsonErr && (
              <div className="rounded-[9px] border border-dq-danger/30 bg-dq-danger/10 px-3 py-2 text-[12px] text-dq-danger">
                {jsonErr}
              </div>
            )}

            {preview && (
              <DQCard radius={10} className="space-y-2 p-3 text-[12px]">
                <div className="dq-tabular flex flex-wrap items-center gap-3 font-medium">
                  <span className="text-dq-success">新增 {preview.addCount} 题</span>
                  <span className="text-dq-accent">更新 {preview.updateCount} 题</span>
                  <span className="text-dq-secondary">跳过重复 {preview.skipCount} 题</span>
                  {preview.invalidCount > 0 && (
                    <span className="text-dq-danger">无效 {preview.invalidCount} 条</span>
                  )}
                  {preview.hasPersonalReview && (
                    <span className="rounded-full bg-dq-soft px-2 py-0.5 text-[11px] text-dq-accent">
                      含 1 条个人面经归档
                    </span>
                  )}
                </div>
                <div className="max-h-[180px] space-y-1 overflow-y-auto">
                  {preview.previews.map((p) => (
                    <div
                      key={p.index}
                      className="flex items-center justify-between gap-2 rounded-[7px] bg-dq-canvas px-2.5 py-1.5"
                    >
                      <div className="min-w-0 flex-1 truncate text-dq-ink">
                        <span className="mr-1.5 text-dq-secondary">#{p.index}</span>
                        {p.title || p.reason}
                      </div>
                      <span
                        className={`shrink-0 rounded-full px-2 py-0.5 text-[10.5px] font-medium ${
                          p.action === 'add'
                            ? 'bg-dq-success/15 text-dq-success'
                            : p.action === 'update'
                              ? 'bg-dq-soft text-dq-accent'
                              : p.action === 'skip'
                                ? 'bg-dq-warning/15 text-dq-warning'
                                : 'bg-dq-danger/15 text-dq-danger'
                        }`}
                      >
                        {p.action === 'add'
                          ? '新增'
                          : p.action === 'update'
                            ? `更新 ${p.matchedDisplayId}`
                            : p.action === 'skip'
                              ? `重复跳过 (${p.matchedDisplayId})`
                              : '无效'}
                      </span>
                    </div>
                  ))}
                </div>
              </DQCard>
            )}
          </div>
        )}

        {tab === 'markdown' && (
          <DQCard radius={10} className="space-y-3.5 p-4 text-[12.5px]">
            <p className="text-[12px] text-dq-secondary">
              上传 Markdown 全景学习文档及配套 SVG / PNG / JPG 架构图，系统将自动存入资料库 `_assets` 并重写相对图片路径，实现开箱即渲染。
            </p>
            <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
              <div>
                <FieldLabel>文档类型</FieldLabel>
                <DQSegmented<'project' | 'experience'>
                  value={docKind}
                  onChange={setDocKind}
                  fill
                  options={[
                    { value: 'project', title: '项目全景文档' },
                    { value: 'experience', title: '实习/正职全景文档' },
                  ]}
                />
              </div>
              <div>
                <FieldLabel>{docKind === 'project' ? '关联项目' : '关联实习/正职'}</FieldLabel>
                <select
                  value={resolvedEntityId}
                  onChange={(e) => setEntityId(e.target.value)}
                  className="dq-input"
                >
                  {activeEntities.length === 0 ? (
                    <option value="">请先在知识库新建对应项目/经历</option>
                  ) : (
                    activeEntities.map((e) => (
                      <option key={e.id} value={e.id}>
                        {e.name}
                      </option>
                    ))
                  )}
                </select>
              </div>
            </div>

            <div>
              <FieldLabel>文档标题（留空默认取文件名）</FieldLabel>
              <DQInput
                value={docTitle}
                onChange={(e) => setDocTitle(e.target.value)}
                placeholder="如：OrderFlow 高并发架构全景复盘"
              />
            </div>

            <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
              <div className="rounded-[10px] border border-dashed border-dq-line bg-dq-canvas p-3.5 space-y-2">
                <div className="flex items-center gap-2 font-medium text-dq-ink">
                  <FileText className="h-4 w-4 text-dq-accent" />
                  <span>Markdown 主文档（必选）</span>
                </div>
                <DQButton onClick={() => mdInputRef.current?.click()}>
                  {mdFile ? `已选：${mdFile.name}` : '选择 .md 文件…'}
                </DQButton>
                <input
                  ref={mdInputRef}
                  type="file"
                  accept=".md,.markdown,text/markdown"
                  className="hidden"
                  onChange={(e) => setMdFile(e.target.files?.[0] ?? null)}
                />
              </div>

              <div className="rounded-[10px] border border-dashed border-dq-line bg-dq-canvas p-3.5 space-y-2">
                <div className="flex items-center gap-2 font-medium text-dq-ink">
                  <ImagePlus className="h-4 w-4 text-dq-accent" />
                  <span>配套配图 / SVG（可多选）</span>
                </div>
                <DQButton onClick={() => assetsInputRef.current?.click()}>
                  {assetFiles.length > 0 ? `已选 ${assetFiles.length} 个配图` : '选择图片 / SVG…'}
                </DQButton>
                <input
                  ref={assetsInputRef}
                  type="file"
                  multiple
                  accept=".svg,.png,.jpg,.jpeg,.webp,.gif,image/*"
                  className="hidden"
                  onChange={(e) => setAssetFiles(Array.from(e.target.files ?? []))}
                />
              </div>
            </div>
          </DQCard>
        )}

        {tab === 'prompt' && (
          <div className="space-y-3">
            <DQCard radius={10} className="space-y-3 p-3.5">
              <div className="flex items-center gap-2 text-[12px] text-dq-secondary">
                <Sparkles className="h-3.5 w-3.5 text-dq-accent" />
                <span>生成给 Claude Code / Cursor / Codex / ChatGPT 的建库指令，拿到 JSON 后直接切到第一个标签页一键入库。</span>
              </div>
              <DQSegmented<PromptScenario>
                value={scenario}
                onChange={setScenario}
                fill
                options={[
                  { value: 'interview', title: '导入面经' },
                  { value: 'project', title: '项目源码建库' },
                  { value: 'experience', title: '实习/正职复盘' },
                  { value: 'existingBank', title: '整理存量笔记' },
                ]}
              />
              {projects.length > 0 && (
                <div className="flex flex-wrap items-center gap-1.5 text-[11.5px]">
                  <span className="text-dq-secondary">关联项目：</span>
                  {projects.map((p) => {
                    const on = selectedProjIds.includes(p.id)
                    return (
                      <button
                        key={p.id}
                        type="button"
                        onClick={() => toggleId(selectedProjIds, p.id, setSelectedProjIds)}
                        className={`rounded-full px-2.5 py-0.5 cursor-pointer ${
                          on ? 'bg-dq-accent-fill text-white' : 'bg-dq-canvas text-dq-ink'
                        }`}
                      >
                        {p.name}
                      </button>
                    )
                  })}
                </div>
              )}
              {experiences.length > 0 && (
                <div className="flex flex-wrap items-center gap-1.5 text-[11.5px]">
                  <span className="text-dq-secondary">关联经历：</span>
                  {experiences.map((e) => {
                    const on = selectedExpIds.includes(e.id)
                    return (
                      <button
                        key={e.id}
                        type="button"
                        onClick={() => toggleId(selectedExpIds, e.id, setSelectedExpIds)}
                        className={`rounded-full px-2.5 py-0.5 cursor-pointer ${
                          on ? 'bg-dq-accent-fill text-white' : 'bg-dq-canvas text-dq-ink'
                        }`}
                      >
                        {e.name}
                      </button>
                    )
                  })}
                </div>
              )}
            </DQCard>

            <pre className="max-h-[300px] overflow-auto rounded-[10px] border border-dq-line bg-dq-surface p-3.5 font-mono text-[11.5px] leading-[1.6] text-dq-ink whitespace-pre-wrap">
              {generatedPrompt}
            </pre>
          </div>
        )}
      </div>
    </DQDialog>
  )
}
