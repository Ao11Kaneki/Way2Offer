import { useRef, useState } from 'react'
import { FileJson, FileText, ImagePlus, Upload } from 'lucide-react'
import { DQButton, DQCard, DQDialog, DQInput, DQSegmented, DQTextarea, FieldLabel } from '@/components/dq'
import { backupApi } from '@/lib/backupApi'
import { libraryApi } from '@/lib/libraryApi'
import { useAppStore } from '@/stores/useAppStore'
import { useLibraryStore } from '@/stores/useLibraryStore'

type WorkbenchTab = 'json' | 'markdown'
export function ManualImport({
  onClose,
  onDocumentOpened,
  kind,
  id,
  personal,
  selected,
  refresh,
}: {
  onClose: () => void
  onDocumentOpened: () => void
  kind?: 'project' | 'experience'
  id?: string
  personal: boolean
  selected: string[]
  refresh: () => Promise<void>
}) {
  const snapshot = useLibraryStore((s) => s.snapshot)
  const applySnapshot = useLibraryStore((s) => s.applySnapshot)
  const openTab = useLibraryStore((s) => s.openTab)
  const setRoute = useAppStore((s) => s.setRoute)
  const showToast = useAppStore((s) => s.showToast)

  const [tab, setTab] = useState<WorkbenchTab>(kind ? 'markdown' : 'json')

  // Tab 1: JSON Bundle Import
  const jsonFileRef = useRef<HTMLInputElement>(null)
  const [jsonText, setJsonText] = useState('')
  const [preview, setPreview] = useState<{ message: string; previewToken?: string } | null>(null)
  const [jsonErr, setJsonErr] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)

  // Tab 2: Bulk Markdown + Companion Assets Upload
  const projects = snapshot?.bank.projects ?? []
  const experiences = snapshot?.bank.experiences ?? []
  const [docKind, setDocKind] = useState<'project' | 'experience'>(kind ?? 'project')
  const [entityId, setEntityId] = useState(id || projects[0]?.id || '')
  const [docTitle, setDocTitle] = useState('')
  const [mdFile, setMdFile] = useState<File | null>(null)
  const [assetFiles, setAssetFiles] = useState<File[]>([])
  const mdInputRef = useRef<HTMLInputElement>(null)
  const assetsInputRef = useRef<HTMLInputElement>(null)

  const activeEntities = docKind === 'project' ? projects : experiences
  const resolvedEntityId = activeEntities.some((e) => e.id === entityId) ? entityId : (activeEntities[0]?.id ?? '')

  const projectIDs = projects.filter((p) => selected.includes(p.id)).map((p) => p.id)
  const experienceIDs = experiences.filter((e) => selected.includes(e.id)).map((e) => e.id)
  async function submit(action: 'preview' | 'commit') {
    setBusy(true)
    setJsonErr(null)
    try {
      const source = JSON.parse(jsonText)?.source
      if (source?.is_personal && !personal)
        throw new Error('此包属于个人面经，请在导入面经中选择「我的真实面经」和本场归属。')
      const result = await libraryApi.packet({
        packet: jsonText,
        action,
        previewToken: preview?.previewToken,
        personal,
        projectIDs,
        experienceIDs,
      })
      if (action === 'preview') setPreview(result)
      else {
        showToast('已导入并备份，请核对后完成核验', 'success')
        await refresh()
        onClose()
      }
    } catch (e) {
      setPreview(null)
      setJsonErr(e instanceof Error ? e.message : '导入失败')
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
      onDocumentOpened()
      setRoute({ kind: 'library' })
      openTab({ kind: docKind === 'project' ? 'projectDoc' : 'experienceDoc', id: res.docId }, { newTab: true })
    } catch (e) {
      showToast(e instanceof Error ? e.message : '上传文档失败', 'failure')
    } finally {
      setBusy(false)
    }
  }

  return (
    <DQDialog
      open
      title="手动上传"
      onClose={() => {
        if (!busy) onClose()
      }}
      width={880}
      canvasBody
      footer={
        tab === 'json' ? (
          <>
            <DQButton disabled={busy} onClick={onClose}>
              关闭
            </DQButton>
            <DQButton disabled={busy || !jsonText.trim()} onClick={() => void submit('preview')}>
              {busy ? '校验中…' : '预览与去重校验'}
            </DQButton>
            <DQButton
              prominent
              disabled={busy || !preview?.previewToken}
              icon={<Upload className="h-3.5 w-3.5" />}
              onClick={() => void submit('commit')}
            >
              确认入库
            </DQButton>
          </>
        ) : (
          <>
            <DQButton disabled={busy} onClick={onClose}>
              关闭
            </DQButton>
            <DQButton
              prominent
              disabled={busy || !mdFile || !resolvedEntityId}
              icon={<Upload className="h-3.5 w-3.5" />}
              onClick={() => void handleUploadMarkdown()}
            >
              {busy ? '上传中…' : '上传文档并打开'}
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
            { value: 'json', title: '面经导入包' },
            { value: 'markdown', title: '上传全景文档与配图' },
          ]}
        />

        {tab === 'json' && (
          <fieldset disabled={busy} className="min-w-0 space-y-3">
            <DQCard radius={10} className="flex flex-wrap items-center justify-between gap-3 p-3 text-[12px]">
              <div className="flex flex-wrap items-center gap-2">
                <DQButton icon={<FileJson className="h-3.5 w-3.5" />} onClick={() => jsonFileRef.current?.click()}>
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
                    const input = e.currentTarget
                    setJsonText(await f.text())
                    setPreview(null)
                    setJsonErr(null)
                    input.value = ''
                  }}
                />
              </div>
              <span>
                {personal ? '我的真实面经' : '他人面经'}{' '}
                {[...projects, ...experiences]
                  .filter((e) => selected.includes(e.id))
                  .map((e) => e.name)
                  .join('、')}
              </span>
            </DQCard>
            <div>
              <FieldLabel>面经导入包（workflow_version 2）</FieldLabel>
              <DQTextarea
                rows={10}
                value={jsonText}
                onChange={(e) => {
                  setJsonText(e.target.value)
                  setPreview(null)
                }}
                placeholder="粘贴按 templates/导入包.json 生成的完整 JSON"
                className="font-mono text-[12px]"
              />
            </div>

            {jsonErr && (
              <div className="rounded-[9px] border border-dq-danger/30 bg-dq-danger/10 px-3 py-2 text-[12px] text-dq-danger">
                {jsonErr}
              </div>
            )}

            {preview && <pre className="whitespace-pre-wrap break-words text-[13px]">{preview.message}</pre>}
          </fieldset>
        )}
        {tab === 'markdown' && (
          <DQCard radius={10} className="space-y-3.5 p-4 text-[12.5px]">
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
      </div>
    </DQDialog>
  )
}
