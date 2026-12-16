import { useRef, useState, type ReactNode } from 'react'
import { FileText, XCircle } from 'lucide-react'
import { DQDialog, DQInput, DQButton, DQSegmented, FieldLabel } from '@/components/dq'
import { useAppStore } from '@/stores/useAppStore'
import { useLibraryStore } from '@/stores/useLibraryStore'
import { libraryApi } from '@/lib/libraryApi'
import type { LibrarySnapshot } from '@/lib/libraryTypes'

type Kind = 'project' | 'experience'
type Document = { mode: 'linked'; path: string } | { mode: 'copied'; file: File }
const docLabel = (doc: Document) => (doc.mode === 'copied' ? doc.file.name : doc.path)

function TextField({
  label,
  value,
  change,
  placeholder,
}: {
  label: string
  value: string
  change: (value: string) => void
  placeholder?: string
}) {
  return (
    <label className="block min-w-0">
      <FieldLabel>{label}</FieldLabel>
      <DQInput value={value} onChange={(e) => change(e.target.value)} placeholder={placeholder} />
    </label>
  )
}

function RegistrationDocuments({
  kind,
  docs,
  setDocs,
  fixedMode,
}: {
  kind: Kind
  docs: Document[]
  setDocs: (docs: Document[]) => void
  fixedMode?: Document['mode']
}) {
  const [selectedMode, setMode] = useState<Document['mode']>('linked')
  const mode = fixedMode ?? selectedMode
  const [path, setPath] = useState('')
  const fileInput = useRef<HTMLInputElement>(null)
  function add(items: Document[]) {
    const next = [...docs]
    for (const item of items) {
      if (!next.some((doc) => doc.mode === item.mode && docLabel(doc) === docLabel(item))) next.push(item)
    }
    setDocs(next)
  }
  return (
    <div className="space-y-2">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <span className="text-[12px] text-dq-secondary">
          {kind === 'project' ? '项目学习文档' : '已有实习/正职文档'}（可选，Markdown）
        </span>
        {!fixedMode && (
          <DQSegmented
            value={mode}
            onChange={setMode}
            options={[
              { value: 'linked', title: '关联源文件' },
              { value: 'copied', title: '复制到资料库' },
            ]}
          />
        )}
      </div>
      <div className="flex flex-wrap items-center gap-2">
        {mode === 'linked' ? (
          <>
            <DQInput
              className="min-w-40 flex-1"
              aria-label="服务端 Markdown 文件路径"
              placeholder="服务端 Markdown 文件绝对路径"
              value={path}
              onChange={(e) => setPath(e.target.value)}
            />
            <DQButton
              disabled={!path.trim()}
              onClick={() => {
                add([{ mode: 'linked', path: path.trim() }])
                setPath('')
              }}
            >
              添加路径
            </DQButton>
          </>
        ) : (
          <>
            <DQButton onClick={() => fileInput.current?.click()}>选择文档…</DQButton>
            <input
              ref={fileInput}
              type="file"
              multiple
              accept=".md,.markdown"
              hidden
              onChange={(e) => {
                add(Array.from(e.currentTarget.files ?? []).map((file) => ({ mode: 'copied', file })))
                e.currentTarget.value = ''
              }}
            />
          </>
        )}
        <span className="text-[11px] text-dq-secondary">
          {docs.length ? `已选择 ${docs.length} 份 Markdown` : '未选择文档'}
        </span>
      </div>
      {docs.map((doc, index) => (
        <div
          key={doc.mode + docLabel(doc)}
          className="flex items-center gap-2 rounded-md bg-dq-surface px-2 py-1 text-[11px]"
        >
          <FileText className="size-3 shrink-0 text-dq-accent" />
          <span className="min-w-0 flex-1 truncate" title={docLabel(doc)}>
            {docLabel(doc)}
          </span>
          <button
            type="button"
            aria-label={`移除 ${docLabel(doc)}`}
            onClick={() => setDocs(docs.filter((_, i) => i !== index))}
          >
            <XCircle className="size-3 text-dq-secondary" />
          </button>
        </div>
      ))}
    </div>
  )
}

function Registration({
  kind,
  onClose,
  title,
  action,
  valid,
  create,
  children,
}: {
  kind: Kind
  onClose: () => void
  title: string
  action: string
  valid: boolean
  create: () => Promise<LibrarySnapshot>
  children: ReactNode
}) {
  const [docs, setDocs] = useState<Document[]>([])
  const [createdId, setCreatedId] = useState<string>()
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const applySnapshot = useLibraryStore((s) => s.applySnapshot)
  async function submit() {
    setBusy(true)
    setError('')
    let id = createdId
    try {
      if (!id) {
        const snapshot = await create()
        applySnapshot(snapshot)
        id = snapshot.createdId
        if (!id) throw new Error('服务未返回登记编号，请刷新资料库。')
        setCreatedId(id)
      }
      for (const doc of docs) {
        const snapshot =
          doc.mode === 'linked'
            ? await libraryApi.linkDoc(kind, id, doc.path)
            : await libraryApi.uploadDocFile(kind, id, doc.file)
        applySnapshot(snapshot)
        setDocs((remaining) => remaining.filter((item) => item !== doc))
      }
      onClose()
    } catch (err) {
      setError((id ? '登记已保存，可重试剩余文档。' : '') + (err instanceof Error ? err.message : '保存失败'))
    } finally {
      setBusy(false)
    }
  }
  return (
    <DQDialog
      open
      title={title}
      width={kind === 'project' ? 520 : 580}
      workspace
      canvasBody
      fitContent={kind === 'project'}
      headingSize={18}
      maxHeight={`min(${kind === 'project' ? 580 : 640}px, 94dvh)`}
      onClose={() => {
        if (!busy) onClose()
      }}
      footer={
        <>
          <DQButton disabled={busy} onClick={onClose}>
            {createdId ? '关闭' : '取消'}
          </DQButton>
          <DQButton prominent disabled={busy || !valid} onClick={() => void submit()}>
            {busy ? '保存中…' : createdId ? '保存剩余文档' : action}
          </DQButton>
        </>
      }
    >
      {error && (
        <p role="alert" className="mb-3 text-[12px] text-dq-danger">
          {error}
        </p>
      )}
      <fieldset className="space-y-3" disabled={busy || !!createdId}>
        {children}
      </fieldset>
      <fieldset className="mt-3" disabled={busy}>
        <RegistrationDocuments kind={kind} docs={docs} setDocs={setDocs} />
      </fieldset>
    </DQDialog>
  )
}

export function NewProjectModal({ onClose }: { onClose: () => void }) {
  const [name, setName] = useState('')
  const [prefix, setPrefix] = useState('')
  const [sourceRoot, setSourceRoot] = useState('')
  return (
    <Registration
      kind="project"
      title="登记我的项目"
      action="登记项目"
      onClose={onClose}
      valid={!!(name.trim() && prefix.trim())}
      create={() => libraryApi.createProject({ name, prefix, sourceRoot })}
    >
      <TextField
        label="项目名称"
        value={name}
        change={setName}
        placeholder="例如：OrderFlow / 个人微服务项目"
      />
      <TextField
        label="题号前缀（大写字母/数字，如 OF、MP）"
        value={prefix}
        change={setPrefix}
        placeholder="例如：OF"
      />
      <TextField
        label="源码目录（可选）"
        value={sourceRoot}
        change={setSourceRoot}
        placeholder="服务端源码目录绝对路径"
      />
    </Registration>
  )
}

export function NewExperienceModal({ onClose }: { onClose: () => void }) {
  const [form, setForm] = useState({
    name: '',
    prefix: '',
    company: '',
    team: '',
    role: '',
    period: '',
    workspaceRoot: '',
    ownership: '',
    techStack: '',
  })
  const [initializing, setInitializing] = useState(false)
  const [kind, setKind] = useState<'internship' | 'full_time'>('internship')
  const [confidentiality, setConfidentiality] = useState<'strict' | 'sanitized' | 'open'>('sanitized')
  const field = (key: keyof typeof form, label: string, placeholder?: string) => (
    <TextField
      label={label}
      value={form[key]}
      change={(value) => setForm({ ...form, [key]: value })}
      placeholder={placeholder}
    />
  )
  return (
    <Registration
      kind="experience"
      title="登记实习 / 正职"
      action={kind === 'internship' ? '登记实习' : '登记正职'}
      onClose={onClose}
      valid={!!(form.name.trim() && form.prefix.trim())}
      create={() => libraryApi.createExperience({ ...form, kind, confidentiality })}
    >
      <div>
        <FieldLabel>经历类型（必填）</FieldLabel>
        <DQSegmented
          fill
          value={kind}
          onChange={setKind}
          options={[
            { value: 'internship', title: '实习' },
            { value: 'full_time', title: '正职' },
          ]}
        />
      </div>
      <div className="grid gap-2.5 sm:grid-cols-[1fr_150px]">
        {field('name', '经历名称（建议脱敏展示名）', '例如：XX科技-搜索推荐实习')}
        {field('prefix', '题号前缀（大写字母/数字）', '例如：SX1 / WK')}
      </div>
      <div className="grid gap-2.5 sm:grid-cols-2">
        {field('company', '公司 / 组织（选填）')}
        {field('team', '部门 / 团队（选填）')}
      </div>
      <div className="grid gap-2.5 sm:grid-cols-[1fr_180px]">
        {field('role', '岗位角色（选填）')}
        {field('period', '起止时间（选填）')}
      </div>
      <div>
        <FieldLabel>脱敏等级</FieldLabel>
        <DQSegmented
          fill
          value={confidentiality}
          onChange={setConfidentiality}
          options={[
            { value: 'strict', title: '严格脱敏' },
            { value: 'sanitized', title: '常规脱敏' },
            { value: 'open', title: '公开可展示' },
          ]}
        />
      </div>
      <div className="flex items-end gap-2">
        <div className="min-w-0 flex-1">
          {field('workspaceRoot', '素材工作区目录（可选）', '服务端工作区目录绝对路径')}
        </div>
        <DQButton
          disabled={initializing || !form.workspaceRoot.trim()}
          onClick={async () => {
            setInitializing(true)
            const toast = useAppStore.getState().showToast
            try {
              const result = await libraryApi.initializeExperienceWorkspace(form.workspaceRoot)
              toast(result.message, 'success')
            } catch (err) {
              toast(err instanceof Error ? err.message : '初始化工作区失败', 'failure')
            } finally {
              setInitializing(false)
            }
          }}
        >
          {initializing ? '正在初始化…' : '初始化目录'}
        </DQButton>
      </div>
      {field('ownership', '个人职责（选填）')}
      {field('techStack', '核心技术栈（选填，逗号分隔）', '如：Go, Redis, Kafka, ClickHouse')}
    </Registration>
  )
}

export function CopyDocumentsModal({
  kind,
  entityId,
  onClose,
}: {
  kind: Kind
  entityId: string
  onClose: () => void
}) {
  const [docs, setDocs] = useState<Document[]>([])
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const applySnapshot = useLibraryStore((state) => state.applySnapshot)
  async function save() {
    setBusy(true)
    setError('')
    try {
      for (const doc of docs) {
        if (doc.mode !== 'copied') continue
        applySnapshot(await libraryApi.uploadDocFile(kind, entityId, doc.file))
        setDocs((remaining) => remaining.filter((item) => item !== doc))
      }
      onClose()
    } catch (err) {
      setError(err instanceof Error ? err.message : '保存文档失败')
    } finally {
      setBusy(false)
    }
  }
  return (
    <DQDialog
      open
      workspace
      fitContent
      canvasBody
      headingSize={18}
      title="复制到资料库"
      width={520}
      onClose={() => {
        if (!busy) onClose()
      }}
      footer={
        <>
          <DQButton disabled={busy} onClick={onClose}>
            取消
          </DQButton>
          <DQButton prominent disabled={busy || !docs.length} onClick={() => void save()}>
            {busy ? '正在复制…' : '添加文档'}
          </DQButton>
        </>
      }
    >
      {error && (
        <p role="alert" className="mb-3 text-[12px] text-dq-danger">
          {error}
        </p>
      )}
      <fieldset disabled={busy}>
        <RegistrationDocuments kind={kind} docs={docs} setDocs={setDocs} fixedMode="copied" />
      </fieldset>
    </DQDialog>
  )
}
