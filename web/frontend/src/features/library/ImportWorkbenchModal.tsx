import { useEffect, useState } from 'react'
import { Check, Copy, ChevronDown, ChevronUp, Download, FolderOpen, Trash2, Plus } from 'lucide-react'
import { DQDialog, DQButton, DQCard, DQSegmented, DQInput, DQSwitch, FieldLabel } from '@/components/dq'
import type { LibrarySnapshot } from '@/lib/libraryTypes'
import { libraryApi, type AgentWorkspace } from '@/lib/libraryApi'
import { useLibraryStore } from '@/stores/useLibraryStore'
import { useAppStore } from '@/stores/useAppStore'
import { useHorizontalMouseScroll } from '@/lib/useHorizontalMouseScroll'
import { MarkdownRenderer } from './MarkdownRenderer'
import { copyText } from '../interview/interviewExport'
import { CopyDocumentsModal, NewProjectModal, NewExperienceModal } from './EntityRegistration'
import { ManualImport } from './ManualImport'
import {
  defaults,
  importDefaults,
  knowledgeDefaults,
  promptFor,
  domains,
  stages,
  type Scenario,
} from './agentPrompts'

function Select({
  label,
  value,
  options,
  onChange,
}: {
  label: string
  value: string
  options: Record<string, string>
  onChange: (v: string) => void
}) {
  return (
    <label className="block min-w-0">
      <FieldLabel>{label}</FieldLabel>
      <select
        aria-label={label}
        className="w-full rounded-lg border border-dq-line bg-dq-surface p-2 text-[13px]"
        value={value}
        onChange={(e) => onChange(e.target.value)}
      >
        {Object.entries(options).map(([v, t]) => (
          <option key={v} value={v}>
            {t}
          </option>
        ))}
      </select>
    </label>
  )
}
function Count({
  label,
  value,
  min,
  max,
  step = 1,
  change,
}: {
  label: string
  value: number
  min: number
  max: number
  step?: number
  change: (v: number) => void
}) {
  return (
    <div className="inline-flex items-center gap-2 text-[12px]">
      <span className="text-dq-secondary">{label}</span>
      <span className="font-semibold tabular-nums">{value} 题</span>
      <span className="flex flex-col overflow-hidden rounded-[5px] bg-dq-hover">
        <button
          aria-label={label + '增加'}
          disabled={value >= max}
          onClick={() => change(Math.min(max, value + step))}
          className="disabled:opacity-30"
        >
          <ChevronUp className="h-3 w-5" />
        </button>
        <button
          aria-label={label + '减少'}
          disabled={value <= min}
          onClick={() => change(Math.max(min, value - step))}
          className="disabled:opacity-30"
        >
          <ChevronDown className="h-3 w-5" />
        </button>
      </span>
    </div>
  )
}
function Pills({
  value,
  options,
  onChange,
  onContextMenu,
}: {
  value: string
  options: Record<string, string>
  onChange: (id: string) => void
  onContextMenu?: (id: string) => void
}) {
  const hScroll = useHorizontalMouseScroll<HTMLDivElement>(true)
  return (
    <div
      ref={hScroll.ref}
      onMouseDown={hScroll.onMouseDown}
      onClickCapture={hScroll.onClickCapture}
      className="flex gap-1.5 overflow-x-auto pb-0.5"
    >
      {Object.entries(options).map(([id, label]) => (
        <button
          key={id}
          type="button"
          aria-pressed={value === id}
          onClick={() => onChange(id)}
          onContextMenu={
            id && onContextMenu
              ? (event) => {
                  event.preventDefault()
                  onContextMenu(id)
                }
              : undefined
          }
          className={
            'shrink-0 rounded-full border px-[9px] py-[4px] text-[12px] leading-[1.25] ' +
            (value === id
              ? 'border-dq-accent/40 bg-dq-soft font-semibold text-dq-accent'
              : 'border-dq-line bg-dq-canvas font-medium text-dq-secondary')
          }
        >
          {label}
        </button>
      ))}
    </div>
  )
}
function Toggle({
  label,
  checked,
  onChange,
}: {
  label: string
  checked: boolean
  onChange: (v: boolean) => void
}) {
  return (
    <div className="flex items-center gap-2 text-[12px]">
      <span>{label}</span>
      <DQSwitch ariaLabel={label} checked={checked} onChange={onChange} />
    </div>
  )
}

function defaultDocumentMode(snapshot: LibrarySnapshot | null, kind: 'project' | 'experience', id = '') {
  const entities = kind === 'project' ? snapshot?.bank.projects : snapshot?.bank.experiences
  const docs = kind === 'project' ? snapshot?.projectDocs : snapshot?.experienceDocs
  const targets = entities?.filter((entity) => !id || id === entity.id) ?? []
  return targets.length &&
    targets.every((entity) =>
      docs?.some((doc) => ('project_id' in doc ? doc.project_id : doc.experience_id) === entity.id),
    )
    ? '仅题库'
    : '文档 + 题库'
}

export function ImportWorkbenchModal({
  open,
  onClose,
  initialScenario = 'interview',
  personal = false,
}: {
  open: boolean
  onClose: () => void
  initialScenario?: 'project' | 'experience' | 'knowledge' | 'interview' | 'existingBank'
  personal?: boolean
}) {
  const snapshot = useLibraryStore((s) => s.snapshot)
  const load = useLibraryStore((s) => s.load)
  const bootstrap =
    initialScenario === 'project' || initialScenario === 'experience' || initialScenario === 'knowledge'
  const [tab, setTab] = useState<Scenario>(initialScenario === 'existingBank' ? 'bulk' : initialScenario)
  const projectSettings = useState(() => ({ ...defaults(), mode: defaultDocumentMode(snapshot, 'project') }))
  const experienceSettings = useState(defaults(true))
  const [b, setB] = tab === 'experience' ? experienceSettings : projectSettings
  const interviewOptions = useState(importDefaults)
  const bulkOptions = useState(importDefaults)
  const refactorOptions = useState(importDefaults)
  const [i, setI] = tab === 'bulk' ? bulkOptions : tab === 'refactor' ? refactorOptions : interviewOptions
  const [k, setK] = useState({
    ...knowledgeDefaults,
    mode: (snapshot?.bank.questions.some((q) => q.section === '八股') ? 'optimize' : 'new') as
      | 'optimize'
      | 'oral'
      | 'new',
  })
  const [mine, setMine] = useState(personal)
  const [preview, setPreview] = useState(false)
  const [workspace, setWorkspace] = useState<AgentWorkspace | null>(null)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const [register, setRegister] = useState<'project' | 'experience' | null>(null)
  const [manual, setManual] = useState(false)
  const [copyTarget, setCopyTarget] = useState<{ kind: 'project' | 'experience'; id: string } | null>(null)
  const [copied, setCopied] = useState(false)
  const [link, setLink] = useState<null | { entity: string; id?: string }>(null)
  const [linkPath, setLinkPath] = useState('')
  const [relocate, setRelocate] = useState(false)
  const [manageEntity, setManageEntity] = useState('')
  const [removeEntity, setRemoveEntity] = useState(false)
  const [removing, setRemoving] = useState(false)
  const run = useLibraryStore((s) => s.run)
  const [rootVisible, setRootVisible] = useState(false)
  async function finalize() {
    setBusy(true)
    try {
      const res = await libraryApi.packet({ action: 'finalize' })
      useAppStore.getState().showToast(res.message, 'success')
      await refresh()
    } catch (e) {
      setError(e instanceof Error ? e.message : '核验未通过')
    } finally {
      setBusy(false)
    }
  }
  async function refresh(update = false) {
    setBusy(true)
    setError('')
    try {
      setWorkspace(await libraryApi.agentWorkspace(update))
      await load()
    } catch (e) {
      setError(e instanceof Error ? e.message : '加载失败')
    } finally {
      setBusy(false)
    }
  }
  useEffect(() => {
    if (open) void refresh()
  }, [open])
  if (!open || !snapshot) return null
  const { bank } = snapshot
  const prompt = promptFor(snapshot, tab, b, i, k, mine)
  const entities = tab === 'experience' ? bank.experiences : bank.projects
  const docs = tab === 'experience' ? snapshot.experienceDocs : snapshot.projectDocs

  const title = bootstrap ? '建库与 Skill' : '导入面经与资料'
  function choose(t: Scenario) {
    setTab(t)
    setManageEntity('')
    setPreview(false)
    setCopied(false)
  }
  async function copy() {
    if (await copyText(prompt)) {
      setCopied(true)
      setTimeout(() => setCopied(false), 1800)
    }
  }
  const ids = (items: { id: string; name: string; prefix?: string }[], label: string) => {
    const selected = items.filter((item) => i.ids.includes(item.id))
    return (
      <div className="space-y-2">
        <div className="flex items-center gap-2 text-[12px] text-dq-secondary">
          <span>{label}</span>
          <span className="ml-auto">{selected.length ? `已选 ${selected.length} 项` : '未选择'}</span>
          {!!selected.length && (
            <button
              className="text-dq-accent"
              onClick={() =>
                setI({
                  ...i,
                  ids: i.ids.filter((id) => !items.some((item) => item.id === id)),
                })
              }
            >
              清空
            </button>
          )}
        </div>
        <div className="flex flex-wrap gap-1.5">
          {items.map((item) => {
            const active = i.ids.includes(item.id)
            return (
              <button
                type="button"
                key={item.id}
                aria-pressed={active}
                className={
                  'inline-flex items-center gap-1 rounded-full border px-2.5 py-1 text-[12px] ' +
                  (active
                    ? 'border-dq-accent/40 bg-dq-soft text-dq-accent'
                    : 'border-dq-line bg-dq-canvas text-dq-secondary')
                }
                onClick={() =>
                  setI({ ...i, ids: active ? i.ids.filter((id) => id !== item.id) : [...i.ids, item.id] })
                }
              >
                {active && <Check className="size-3" />}
                {item.name}
                {item.prefix ? '（' + item.prefix + '）' : ''}
              </button>
            )
          })}
        </div>
      </div>
    )
  }
  const promptActions = (
    <>
      {' '}
      <div className="flex flex-wrap items-center gap-2">
        <DQButton
          prominent
          disabled={!workspace || busy || workspace.pending}
          onClick={() => void copy()}
          icon={<Copy className="size-3.5" />}
        >
          {(copied ? '已复制' : '一键复制') +
            (bootstrap
              ? '「' +
                (tab === 'knowledge'
                  ? k.mode === 'new'
                    ? '从 0 生成岗位八股'
                    : k.mode === 'oral'
                      ? '补齐口述速答'
                      : '优化已有八股 · 联动项目'
                  : b.stage) +
                '」'
              : '') +
            '指令'}
        </DQButton>
        <span className="flex-1" />
        <button
          className="inline-flex items-center gap-2 text-[12px] text-dq-secondary"
          onClick={() => setPreview(!preview)}
        >
          {preview ? <ChevronUp className="size-3.5" /> : <ChevronDown className="size-3.5" />}
          {preview ? '收起指令原文' : '预览指令原文'}
        </button>
      </div>
      {preview && (
        <pre className="max-h-72 overflow-auto whitespace-pre-wrap break-words rounded-lg border border-dq-line bg-dq-surface p-3 text-[12px] leading-relaxed">
          {prompt}
        </pre>
      )}
    </>
  )
  return (
    <>
      <DQDialog
        open={!manual && !copyTarget && !register && !link && !relocate && !removeEntity}
        title={title}
        workspace
        navigation={
          <div className="overflow-x-auto">
            <DQSegmented
              value={tab}
              onChange={choose}
              fill
              options={(bootstrap
                ? [
                    ['project', '项目建库'],
                    ['experience', '实习/正职建库'],
                    ['knowledge', '八股建库'],
                  ]
                : [
                    ['interview', '导入面经'],
                    ['bulk', '批量导入存量题库'],
                    ['refactor', '改造已有学习文档'],
                  ]
              ).map(([value, title]) => ({ value: value as Scenario, title }))}
            />
          </div>
        }
        onClose={onClose}
        width={bootstrap ? 720 : 680}
        maxHeight={bootstrap ? 'min(660px,94dvh)' : 'min(680px,94dvh)'}
        canvasBody
        footer={
          <div className="flex w-full flex-wrap gap-2">
            <DQButton onClick={() => setRootVisible(!rootVisible)}>打开资料库</DQButton>
            <DQButton disabled={busy} onClick={() => void refresh()}>
              刷新题库
            </DQButton>
            <span className="flex-1" />
            {!bootstrap && <DQButton onClick={() => setManual(true)}>手动上传…</DQButton>}
            <DQButton onClick={onClose}>关闭</DQButton>
          </div>
        }
      >
        <div className="space-y-3.5 text-dq-ink">
          {rootVisible && (
            <DQCard className="flex items-center gap-2 p-3">
              <code className="min-w-0 flex-1 break-all text-[11px]">{snapshot.libraryDir}</code>
              <DQButton onClick={() => void copyText(snapshot.libraryDir)}>复制路径</DQButton>
            </DQCard>
          )}
          {error && (
            <div role="alert" className="text-[13px] text-dq-danger">
              {error}
            </div>
          )}
          {workspace?.pending && (
            <div
              role="status"
              className="rounded-lg border border-dq-warning/40 bg-dq-warning/10 p-3 text-[12px] text-dq-warning"
            >
              待核验期间暂停题库编辑。
              <DQButton disabled={busy} onClick={() => void finalize()}>
                已核对，完成核验
              </DQButton>
            </div>
          )}
          {workspace?.outdated && (
            <div className="flex flex-wrap items-center gap-3 text-[12px] text-dq-warning">
              内置规则有新版本
              <DQButton disabled={busy || workspace.pending} onClick={() => void refresh(true)}>
                更新规则模板
              </DQButton>
            </div>
          )}
          {!bootstrap && (
            <div className="space-y-2">
              <h3 className="text-[14px] font-semibold">1. 在资料库目录建立外部 Agent 工作区</h3>
              <div className="flex gap-2 rounded-lg border border-dq-line bg-dq-surface p-3">
                <code className="min-w-0 flex-1 break-all text-[12px]">
                  {workspace?.root || snapshot.libraryDir}
                </code>
                <DQButton
                  title="复制资料库路径"
                  onClick={() => void copyText(workspace?.root || snapshot.libraryDir)}
                >
                  <Copy className="size-3.5" />
                </DQButton>
              </div>
            </div>
          )}
          {(tab === 'project' || tab === 'experience') && (
            <>
              <DQCard radius={12} className="space-y-3 p-4">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <h3 className="font-semibold text-[14px]">
                    {tab === 'project' ? '项目源码建库' : '实习/正职建库'}
                  </h3>
                  <DQButton onClick={() => setRegister(tab)}>
                    {tab === 'project' ? '登记项目…' : '登记实习/正职…'}
                  </DQButton>
                </div>
                {!!entities.length && (
                  <div className="relative flex items-center gap-1.5">
                    <Pills
                      value={b.id}
                      onContextMenu={(id) => setManageEntity(id)}
                      onChange={(id) => {
                        setManageEntity('')
                        setB({
                          ...b,
                          id,
                          mode: tab === 'project' ? defaultDocumentMode(snapshot, tab, id) : b.mode,
                        })
                      }}
                      options={{
                        '': tab === 'project' ? '全部项目' : '全部经历',
                        ...Object.fromEntries(
                          entities.map((e) => [e.id, e.prefix ? e.name + ' · ' + e.prefix : e.name]),
                        ),
                      }}
                    />
                    {!!b.id && (
                      <button
                        type="button"
                        aria-expanded={!!manageEntity}
                        title={tab === 'project' ? '管理项目' : '管理经历'}
                        aria-label={tab === 'project' ? '管理项目' : '管理经历'}
                        className="rounded-md px-2 text-dq-secondary hover:bg-dq-hover"
                        onClick={() => setManageEntity(manageEntity ? '' : b.id)}
                      >
                        ⋯
                      </button>
                    )}
                    {!!manageEntity && (
                      <div className="absolute top-full z-20 mt-1 min-w-48 rounded-lg border border-dq-line bg-dq-surface p-1 shadow-xl">
                        <div className="px-2 py-1 text-[11px] text-dq-secondary">
                          {entities.find((e) => e.id === manageEntity)?.name}
                        </div>
                        <button
                          type="button"
                          className="block w-full rounded px-2 py-1.5 text-left text-[12px] hover:bg-dq-hover"
                          onClick={() => {
                            setLinkPath(
                              String(
                                entities.find((e) => e.id === manageEntity)?.[
                                  tab === 'project' ? 'source_root' : 'workspace_root'
                                ] || '',
                              ),
                            )
                            setRelocate(true)
                          }}
                        >
                          重新定位{tab === 'project' ? '本地源码' : '工作区'}目录…
                        </button>
                        <button
                          type="button"
                          className="block w-full rounded px-2 py-1.5 text-left text-[12px] text-dq-danger hover:bg-dq-hover"
                          onClick={() => setRemoveEntity(true)}
                        >
                          删除{tab === 'project' ? '项目' : '经历'}…
                        </button>
                        <button
                          type="button"
                          className="block w-full rounded px-2 py-1.5 text-left text-[12px] text-dq-secondary hover:bg-dq-hover"
                          onClick={() => setManageEntity('')}
                        >
                          关闭菜单
                        </button>
                      </div>
                    )}
                  </div>
                )}
                <div className="space-y-1.5">
                  <div className="text-[11px] text-dq-secondary">
                    {tab === 'project' ? '项目领域' : '领域与题型配比'}
                  </div>
                  <Pills value={b.domain} options={domains} onChange={(domain) => setB({ ...b, domain })} />
                  {tab === 'experience' && (
                    <DQSegmented
                      fill
                      value={b.mix}
                      onChange={(mix) => setB({ ...b, mix })}
                      options={['实战均衡', '技术深挖', '业务与推进'].map((v) => ({ value: v, title: v }))}
                    />
                  )}
                </div>
                <div className="space-y-1.5">
                  <div className="text-[11px] text-dq-secondary">执行阶段</div>
                  <div className="overflow-x-auto">
                    <DQSegmented
                      fill
                      value={b.stage}
                      onChange={(stage) => setB({ ...b, stage })}
                      options={stages.map((v) => ({ value: v, title: v }))}
                    />
                  </div>
                </div>
                {b.stage === stages[3] && (
                  <DQSegmented
                    fill
                    value={b.mode}
                    onChange={(mode) => setB({ ...b, mode })}
                    options={['文档 + 题库', '仅题库', '仅文档'].map((v) => ({ value: v, title: v }))}
                  />
                )}
                <div className="flex flex-wrap items-center gap-3.5">
                  {b.stage !== stages[1] && (
                    <Count
                      label="目标题量"
                      value={b.count}
                      min={5}
                      max={30}
                      change={(count) => setB({ ...b, count })}
                    />
                  )}
                  {tab === 'experience' && (
                    <Toggle
                      label="核对简历防穿帮"
                      checked={b.resume}
                      onChange={(resume) => setB({ ...b, resume })}
                    />
                  )}
                  {(b.stage === stages[0] || b.stage === stages[1] || (b.stage === stages[3] && b.mode !== '仅题库')) && (
                    <Toggle label="生成动画 SVG" checked={b.svg} onChange={(svg) => setB({ ...b, svg })} />
                  )}
                </div>
                <DQInput
                  aria-label="补充考察重点"
                  placeholder={
                    tab === 'project'
                      ? '例如：重点梳理 Agent 调度与容错恢复'
                      : '例如：重点挖异步批处理重构与线上 OOM 排障'
                  }
                  value={b.focus}
                  onChange={(e) => setB({ ...b, focus: e.target.value })}
                />
                {promptActions}
              </DQCard>
            </>
          )}
          {tab === 'knowledge' && (
            <DQCard radius={12} className="space-y-3 p-4">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <h3 className="font-semibold text-[14px]">八股建库与项目实战联动</h3>
                <span className="text-[11px] text-dq-secondary">
                  {bank.projects.length
                    ? `可联动 ${b.id ? 1 : bank.projects.length} 个已登记项目`
                    : '尚未登记项目（仅通用八股）'}
                </span>
              </div>
              <div className="overflow-x-auto">
                <DQSegmented
                  fill
                  value={k.mode}
                  onChange={(v) => setK({ ...k, mode: v as 'optimize' | 'oral' | 'new' })}
                  options={[
                    { value: 'optimize', title: '优化已有八股 · 联动项目' },
                    { value: 'oral', title: '补齐口述速答' },
                    { value: 'new', title: '从 0 生成岗位八股' },
                  ]}
                />
              </div>
              {k.mode === 'new' ? (
                <div className="flex flex-wrap items-center gap-2.5">
                  <DQInput
                    className="min-w-48 flex-1"
                    aria-label="目标岗位"
                    value={k.role}
                    placeholder="目标岗位 / 方向"
                    onChange={(e) => setK({ ...k, role: e.target.value })}
                  />
                  <Count
                    label="目标题量"
                    value={k.count}
                    min={10}
                    max={80}
                    step={5}
                    change={(count) => setK({ ...k, count })}
                  />
                </div>
              ) : (
                <div className="flex flex-wrap items-center gap-4">
                  <Toggle
                    label={k.mode === 'oral' ? '仅处理背诵题库中的八股' : '仅优化背诵题库中的八股'}
                    checked={k.memo}
                    onChange={(memo) => setK({ ...k, memo })}
                  />
                  <Toggle
                    label={k.mode === 'oral' ? '跳过已有口述速答' : '跳过已优化题目'}
                    checked={k.skip}
                    onChange={(skip) => setK({ ...k, skip })}
                  />
                </div>
              )}
              <DQInput
                aria-label="补充联动重点"
                value={k.focus}
                placeholder={k.mode === 'oral' ? '补充口述风格偏好或指定重写题号' : '补充联动重点或指定重写题号'}
                onChange={(e) => setK({ ...k, focus: e.target.value })}
              />
              {promptActions}
            </DQCard>
          )}
          {(tab === 'interview' || tab === 'bulk') && (
            <DQCard radius={10} className="space-y-4 p-3">
              {tab === 'interview' && (
                <DQSegmented
                  fill
                  value={mine ? 'personal' : 'others'}
                  onChange={(v) => {
                    setMine(v === 'personal')
                    setCopied(false)
                  }}
                  options={[
                    { value: 'others', title: '他人面经（通用八股）' },
                    { value: 'personal', title: '我的真实面经' },
                  ]}
                />
              )}
              {tab === 'interview' && mine && (
                <div className="flex flex-wrap items-center justify-between gap-2 rounded-[8px] border border-dq-accent/25 bg-dq-soft/65 p-3">
                  <div className="min-w-0 space-y-0.5">
                    <div className="text-[12.5px] font-semibold text-dq-ink">
                      个人面经独立保留 · 仅关联知识库已有题
                    </div>
                    <div className="text-[11px] text-dq-secondary">
                      导入后先提取全部题目，再由你逐题标记关联的项目并关联知识库题（不新建题库题，被关联题最高优先级置顶）。
                    </div>
                  </div>
                  <DQButton
                    prominent
                    onClick={() => {
                      useLibraryStore.getState().setModal({ kind: 'newPersonalInterview' })
                    }}
                  >
                    软件内导入个人面经
                  </DQButton>
                </div>
              )}
              {(tab === 'bulk' || (tab === 'interview' && mine)) && (
                <>
                  {!!bank.projects.length && ids(bank.projects, '涉及项目')}
                  {!!bank.experiences.length && ids(bank.experiences, '涉及实习/正职')}
                </>
              )}
              {(tab === 'bulk' || !mine) && (
                <div className="flex flex-wrap items-center gap-x-4 gap-y-2 border-t border-dq-line pt-3">
                  {tab === 'interview' ? (
                    <Toggle
                      label="先给我看匹配预览，批准后再入库"
                      checked={i.preview}
                      onChange={(preview) => setI({ ...i, preview })}
                    />
                  ) : (
                    <Toggle
                      label="尽量保留原笔记正确内容"
                      checked={i.preserve}
                      onChange={(preserve) => setI({ ...i, preserve })}
                    />
                  )}
                  {!!(bank.projects.length + bank.experiences.length) && (
                    <Toggle
                      label={tab === 'interview' ? '八股答案自动联动项目与实习/正职实战' : '八股联动已登记实战'}
                      checked={i.link}
                      onChange={(link) => setI({ ...i, link })}
                    />
                  )}
                  {tab === 'bulk' && (
                    <div className="ml-auto">
                      <Count
                        label="单批上限"
                        min={10}
                        max={40}
                        step={5}
                        value={i.batch}
                        change={(batch) => setI({ ...i, batch })}
                      />
                    </div>
                  )}
                </div>
              )}
            </DQCard>
          )}
          {tab === 'refactor' && (
            <DQCard radius={10} className="space-y-4 p-3">
              <Select
                label="目标项目"
                value={i.project}
                onChange={(project) => setI({ ...i, project })}
                options={{ '': '自动识别', ...Object.fromEntries(bank.projects.map((p) => [p.id, p.name])) }}
              />
              <Toggle
                label="缺失考点一并补入题库"
                checked={i.missing}
                onChange={(missing) => setI({ ...i, missing })}
              />
              <Toggle label="补充手写动画 SVG" checked={i.svg} onChange={(svg) => setI({ ...i, svg })} />
            </DQCard>
          )}
          {!bootstrap && (
            <h3 className="font-semibold text-[14px]">
              2. 复制指令并附上{tab === 'interview' ? '面经' : tab === 'bulk' ? '存量笔记' : '学习文档'}
            </h3>
          )}
          {!bootstrap && (
            <div className="flex items-start gap-2">
              <pre className="min-w-0 flex-1 whitespace-pre-wrap break-words rounded-md border border-dq-line bg-dq-hover px-2.5 py-2 font-sans text-[12px] leading-relaxed text-dq-secondary">
                {prompt}
              </pre>
              <DQButton
                title={copied ? '已复制导入指令' : '复制导入指令'}
                aria-label={copied ? '已复制导入指令' : '复制导入指令'}
                disabled={!workspace || busy || workspace.pending}
                onClick={() => void copy()}
              >
                {copied ? <Check className="size-3.5" /> : <Copy className="size-3.5" />}
              </DQButton>
            </div>
          )}
          {(tab === 'project' || tab === 'experience') && (
            <DQCard className="space-y-3 p-4">
              <div className="flex flex-wrap items-center gap-2.5">
                <h3 className="text-[14px] font-semibold">
                  {tab === 'project' ? '项目文档' : '实习/正职文档'}
                </h3>
                <span className="flex-1" />
                <Toggle
                  label="题号转双链"
                  checked={
                    (tab === 'project'
                      ? snapshot.projectDocsLinkQuestions
                      : snapshot.experienceDocsLinkQuestions) !== false
                  }
                  onChange={(v) => void run(() => libraryApi.setDocOptions(tab, v))}
                />
                {!!entities.length && (
                  <details className="relative">
                    <summary className="flex cursor-pointer list-none items-center gap-1 text-[12px] text-dq-accent">
                      <Plus className="size-3.5" />
                      添加文档…
                      <ChevronDown className="size-3" />
                    </summary>
                    <div className="absolute right-0 z-20 mt-2 w-60 rounded-lg border border-dq-line bg-dq-surface p-2 shadow-xl">
                      {entities
                        .filter((e) => !b.id || e.id === b.id)
                        .map((e) => (
                          <div key={e.id}>
                            <div className="px-2 py-1 text-[11px] text-dq-secondary">{e.name}</div>
                            <button
                              className="block w-full rounded p-2 text-left text-[12px] hover:bg-dq-hover"
                              onClick={(ev) => {
                                ev.currentTarget.closest('details')?.removeAttribute('open')
                                setLinkPath('')
                                setLink({ entity: e.id })
                              }}
                            >
                              关联本地源文件（不复制）
                            </button>
                            <button
                              className="block w-full rounded p-2 text-left text-[12px] hover:bg-dq-hover"
                              onClick={(ev) => {
                                ev.currentTarget.closest('details')?.removeAttribute('open')
                                setCopyTarget({ kind: tab, id: e.id })
                              }}
                            >
                              复制到资料库本地管理
                            </button>
                          </div>
                        ))}
                    </div>
                  </details>
                )}
              </div>
              {docs
                .filter((d) => !b.id || ('project_id' in d ? d.project_id : d.experience_id) === b.id)
                .map((d) => {
                  const file = snapshot.docFiles?.[tab + '/' + d.id]
                  const missing = file?.available === false
                  return (
                    <div
                      key={d.id}
                      className="flex items-center gap-2 rounded-[10px] border border-dq-line bg-dq-canvas px-3 py-[9px]"
                    >
                      <div className="min-w-0 flex-1">
                        <div className="flex items-center gap-1.5">
                          <button
                            className="truncate text-[13px] font-medium text-dq-ink"
                            onClick={() => {
                              onClose()
                              useAppStore.getState().setRoute({ kind: 'library' })
                              useLibraryStore
                                .getState()
                                .openTab(
                                  { kind: tab === 'project' ? 'projectDoc' : 'experienceDoc', id: d.id },
                                  { newTab: true },
                                )
                            }}
                          >
                            {d.title}
                          </button>
                          <span className="shrink-0 rounded-full bg-dq-soft px-1.5 py-0.5 text-[10px] font-medium text-dq-accent">
                            {
                              entities.find(
                                (e) => e.id === ('project_id' in d ? d.project_id : d.experience_id),
                              )?.name
                            }
                          </span>
                          <span className="shrink-0 rounded-full bg-dq-track px-1.5 py-0.5 text-[10px] text-dq-secondary">
                            {d.mode === 'linked' ? '关联源文件' : '本地副本'}
                          </span>
                          {missing && (
                            <span className="shrink-0 rounded-full bg-dq-warning/10 px-1.5 py-0.5 text-[10px] text-dq-warning">
                              源文件缺失
                            </span>
                          )}
                        </div>
                        {(file?.path || d.source_path || d.stored_file) && (
                          <div
                            className="truncate font-mono text-[10px] text-dq-secondary"
                            title={file?.path}
                          >
                            {file?.path || d.source_path || d.stored_file}
                          </div>
                        )}
                      </div>
                      {missing ? (
                        <DQButton
                          onClick={() => {
                            setLinkPath(d.source_path || '')
                            setLink({ entity: 'project_id' in d ? d.project_id : d.experience_id, id: d.id })
                          }}
                        >
                          重新定位…
                        </DQButton>
                      ) : file?.path ? (
                        <DQButton
                          title="复制文件路径"
                          aria-label="复制文件路径"
                          className="!border-0 !bg-transparent !px-1.5 !shadow-none"
                          onClick={async () => {
                            if (await copyText(file.path))
                              useAppStore.getState().showToast('已复制文件路径', 'success')
                          }}
                        >
                          <FolderOpen className="size-3.5" />
                        </DQButton>
                      ) : null}
                      <DQButton
                        title="从登记清单移除"
                        className="!border-0 !bg-transparent !px-1.5 !shadow-none"
                        onClick={() => {
                          if (window.confirm('从登记清单移除「' + d.title + '」？源文件不会改动。'))
                            void run(() => libraryApi.deleteDoc(tab, d.id))
                        }}
                      >
                        <Trash2 className="size-3.5" />
                      </DQButton>
                    </div>
                  )
                })}
              {!docs.some((d) => !b.id || ('project_id' in d ? d.project_id : d.experience_id) === b.id) && (
                <p className="text-[12px] text-dq-secondary">
                  {entities.length
                    ? '暂无文档，可点右上角「添加文档…」关联，或用上方指令生成。'
                    : '请先登记项目或经历。'}
                </p>
              )}
            </DQCard>
          )}
          {bootstrap && (
            <DQCard radius={12} className="space-y-2 p-4">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <h3 className="text-[14px] font-semibold">内置 Skills</h3>
                <div className="flex items-center gap-2">
                  <DQButton disabled={busy || workspace?.pending} onClick={() => void refresh(true)}>
                    更新内置规则
                  </DQButton>
                  <a
                    className="inline-flex items-center gap-1.5 text-[12px] text-dq-accent"
                    href="/api/library/agent/skills"
                    download
                    title="解压后放入 Agent 的 skills 目录"
                  >
                    <Download className="size-3.5" />
                    下载 Skills
                  </a>
                </div>
              </div>
              {Object.entries(workspace?.skills ?? {}).map(([name, content]) => (
                <details key={name} className="border-t border-dq-line py-2 text-[13px]">
                  <summary className="cursor-pointer">{name}</summary>
                  <div className="mt-2">
                    <div className="flex items-center gap-3">
                      <DQButton onClick={() => void copyText(content)}>复制 Skill 原文</DQButton>
                      <a
                        className="text-[12px] text-dq-accent"
                        href={`/api/library/agent/skills?skill=${encodeURIComponent(name)}`}
                        download
                      >
                        下载 Skill
                      </a>
                    </div>
                    <div className="mt-3">
                      <MarkdownRenderer markdown={content} compact />
                    </div>
                  </div>
                </details>
              ))}
            </DQCard>
          )}
        </div>
      </DQDialog>
      {(link || relocate) && (
        <DQDialog
          open
          title={relocate ? '重新定位目录' : link?.id ? '重新定位源文件' : '关联本地源文件'}
          onClose={() => {
            setLink(null)
            setRelocate(false)
          }}
          width={520}
          footer={
            <>
              <DQButton
                onClick={() => {
                  setLink(null)
                  setRelocate(false)
                }}
              >
                取消
              </DQButton>
              <DQButton
                prominent
                disabled={!linkPath.trim()}
                onClick={async () => {
                  if (tab !== 'project' && tab !== 'experience') return
                  const ok = await run(() =>
                    relocate
                      ? libraryApi.relocateEntity(tab, manageEntity, linkPath)
                      : libraryApi.linkDoc(tab, link!.entity, linkPath, link!.id),
                  )
                  if (ok) {
                    setLink(null)
                    setRelocate(false)
                    setManageEntity('')
                  }
                }}
              >
                确认
              </DQButton>
            </>
          }
        >
          <div className="space-y-3">
            <FieldLabel>服务端{relocate ? '目录' : 'Markdown 文件'}绝对路径</FieldLabel>
            <DQInput
              autoFocus
              aria-label="服务端路径"
              value={linkPath}
              onChange={(e) => setLinkPath(e.target.value)}
            />
          </div>
        </DQDialog>
      )}
      {removeEntity && (tab === 'project' || tab === 'experience') && (
        <DQDialog
          workspace
          fitContent
          canvasBody
          open
          title={tab === 'project' ? '删除项目' : '删除经历'}
          onClose={() => {
            if (!removing) setRemoveEntity(false)
          }}
          footer={
            <>
              <DQButton disabled={removing} onClick={() => setRemoveEntity(false)}>
                取消
              </DQButton>
              <DQButton
                destructive
                disabled={removing}
                onClick={async () => {
                  setRemoving(true)
                  const result = await run(
                    () => libraryApi.removeEntity(tab, manageEntity),
                    '已移除登记及关联题目',
                  )
                  setRemoving(false)
                  if (!result) return
                  if (b.id === manageEntity) setB({ ...b, id: '', mode: '文档 + 题库' })
                  setRemoveEntity(false)
                  setManageEntity('')
                }}
              >
                {removing ? '正在删除…' : '删除'}
              </DQButton>
            </>
          }
        >
          <p className="text-[13px] text-dq-secondary">
            将删除「{entities.find((e) => e.id === manageEntity)?.name}」及其关联的
            {
              bank.questions.filter((q) =>
                tab === 'project'
                  ? q.section === '项目' && q.project_id === manageEntity
                  : q.section === '实习/正职' && q.experience_id === manageEntity,
              ).length
            }
            道题、
            {docs.filter((d) => ('project_id' in d ? d.project_id : d.experience_id) === manageEntity).length}
            份文档登记，并清理相关引用。源文件和本地副本会保留。
          </p>
        </DQDialog>
      )}
      {register === 'project' && <NewProjectModal onClose={() => setRegister(null)} />}
      {register === 'experience' && <NewExperienceModal onClose={() => setRegister(null)} />}
      {copyTarget && (
        <CopyDocumentsModal
          kind={copyTarget.kind}
          entityId={copyTarget.id}
          onClose={() => setCopyTarget(null)}
        />
      )}
      {manual && (
        <ManualImport
          personal={mine && tab === 'interview'}
          selected={tab === 'interview' && mine ? i.ids : []}
          refresh={refresh}
          onDocumentOpened={onClose}
          onClose={() => setManual(false)}
        />
      )}
    </>
  )
}
