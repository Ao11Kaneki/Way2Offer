import { CollapseIcon } from '@/components/dq/NavigationIcons'
import { useEffect, useMemo, useRef, useState } from 'react'
import {
  ChevronDown,
  ChevronUp,
  Download,
  ExternalLink,
  FileImage,
  FileText,
  GripVertical,
  Maximize2,
  Minimize2,
  Pencil,
  Plus,
  Trash2,
  Upload,
} from 'lucide-react'
import { DQButton, DQDialog, DQIconButton, DQInput } from '@/components/dq'
import { SortableItem, SortableList } from '@/components/dq/SortableList'
import { libraryApi } from '@/lib/libraryApi'
import type { ResumeItem } from '@/lib/libraryTypes'
import { detailTabKey, useLibraryStore } from '@/stores/useLibraryStore'
import { MarkdownRenderer } from './MarkdownRenderer'

const TEXT_EXTS = new Set(['md', 'markdown', 'txt'])
const IMG_EXTS = new Set(['png', 'jpg', 'jpeg', 'webp'])

export function ResumeListColumn({ onCollapse }: { onCollapse: () => void }) {
  const snapshot = useLibraryStore((s) => s.snapshot)
  const search = useLibraryStore((s) => s.search)
  const activeTabKey = useLibraryStore((s) => s.activeTabKey)
  const openTab = useLibraryStore((s) => s.openTab)
  const run = useLibraryStore((s) => s.run)

  const fileInputRef = useRef<HTMLInputElement>(null)
  const [dragOver, setDragOver] = useState(false)
  const [renaming, setRenaming] = useState<ResumeItem | null>(null)
  const [renameTitle, setRenameTitle] = useState('')
  const [deleting, setDeleting] = useState<ResumeItem | null>(null)

  const allResumes = snapshot?.resumes ?? []
  const resumes = useMemo(() => {
    const q = search.trim().toLowerCase()
    if (!q) return allResumes
    return allResumes.filter((r) =>
      `${r.title} ${r.file_extension} ${r.added_at ?? ''}`.toLowerCase().includes(q),
    )
  }, [allResumes, search])

  const uploadFiles = async (files: FileList | File[]) => {
    for (const file of Array.from(files)) {
      const snap = await run(() => libraryApi.uploadResume(file), `已导入简历「${file.name}」`)
      if (snap?.createdResumeId) openTab({ kind: 'resume', id: snap.createdResumeId }, { newTab: true })
    }
  }

  const move = (idx: number, delta: number) => {
    const target = idx + delta
    if (target < 0 || target >= resumes.length) return
    const ids = resumes.map((r) => r.id)
    ;[ids[idx], ids[target]] = [ids[target], ids[idx]]
    void run(() => libraryApi.reorderResumes(ids))
  }

  return (
    <div
      onDragOver={(e) => {
        e.preventDefault()
        setDragOver(true)
      }}
      onDragLeave={() => setDragOver(false)}
      onDrop={(e) => {
        e.preventDefault()
        setDragOver(false)
        if (e.dataTransfer.files?.length) void uploadFiles(e.dataTransfer.files)
      }}
      className={`flex h-full flex-col bg-dq-canvas/60 transition-colors ${
        dragOver ? 'ring-2 ring-inset ring-dq-accent' : ''
      }`}
    >
      <div className="flex flex-wrap items-center justify-between gap-2 border-b border-dq-line bg-dq-canvas px-3 py-2">
        <div className="flex items-baseline gap-1.5 whitespace-nowrap">
          <h2 className="text-[13px] font-semibold text-dq-ink">个人简历</h2>
          <span className="dq-tabular text-[11px] text-dq-secondary">{resumes.length} 份</span>
        </div>
        <div className="flex items-center gap-1">
          <input
            ref={fileInputRef}
            type="file"
            multiple
            accept=".pdf,.md,.markdown,.txt,.png,.jpg,.jpeg,.webp"
            className="hidden"
            onChange={(e) => {
              if (e.target.files?.length) void uploadFiles(e.target.files)
              e.target.value = ''
            }}
          />
          <DQButton
            icon={<Plus className="h-3.5 w-3.5" />}
            onClick={() => fileInputRef.current?.click()}
            className="!px-2.5 !py-1 !text-[12px]"
          >
            导入简历
          </DQButton>
          <DQIconButton onClick={onCollapse} title="折叠简历列表">
            <CollapseIcon className="size-3" />
          </DQIconButton>
        </div>
      </div>

      <div className="min-h-0 flex-1 overflow-y-auto p-2 space-y-1">
        {resumes.length === 0 ? (
          <div className="flex flex-col items-center gap-2.5 py-14 text-center text-[12.5px] text-dq-secondary">
            <Upload className="h-6 w-6 text-dq-accent/70" />
            <span>拖拽 PDF / Markdown / 图片到此，或点击「导入简历」</span>
          </div>
        ) : (
          <SortableList
            ids={resumes.map((r) => r.id)}
            onReorder={(nextIDs) => void run(() => libraryApi.reorderResumes(nextIDs))}
          >
            {resumes.map((r, idx) => {
              const selected = activeTabKey === detailTabKey({ kind: 'resume', id: r.id })
              const ext = r.file_extension.toLowerCase()
              const fmt = ext.toUpperCase()
              const dateStr = (r.added_at || '').slice(0, 10)
              return (
                <SortableItem key={r.id} id={r.id}>
                  <div
                    onClick={() => openTab({ kind: 'resume', id: r.id })}
                    onDoubleClick={() => openTab({ kind: 'resume', id: r.id }, { newTab: true })}
                    title="单击切换 · 双击在新标签页打开"
                    className={[
                      'group flex items-start gap-2 rounded-[8px] px-2.5 py-2 transition-colors cursor-pointer select-none',
                      selected ? 'bg-dq-accent-fill text-white' : 'text-dq-ink hover:bg-dq-hover',
                    ].join(' ')}
                  >
                    {resumes.length > 1 && (
                      <GripVertical
                        className={`mt-0.5 h-3.5 w-3.5 shrink-0 opacity-45 group-hover:opacity-80 ${
                          selected ? 'text-white' : 'text-dq-secondary'
                        }`}
                      />
                    )}
                    <span className={`mt-0.5 shrink-0 ${selected ? 'text-white' : 'text-dq-accent'}`}>
                      {IMG_EXTS.has(ext) ? (
                        <FileImage className="h-4 w-4" />
                      ) : (
                        <FileText className="h-4 w-4" />
                      )}
                    </span>
                    <div className="min-w-0 flex-1 space-y-0.5">
                      <div className="line-clamp-2 text-[13px] font-medium leading-snug">{r.title}</div>
                      <div className={`dq-tabular text-[11px] ${selected ? 'text-white/80' : 'text-dq-secondary'}`}>
                        {fmt} {dateStr ? `· ${dateStr}` : ''}
                      </div>
                    </div>
                    <div
                      className="flex shrink-0 items-center gap-0.5 opacity-0 group-hover:opacity-100 transition-opacity"
                      onClick={(e) => e.stopPropagation()}
                      onPointerDown={(e) => e.stopPropagation()}
                    >
                  <button
                    type="button"
                    disabled={idx === 0}
                    onClick={() => move(idx, -1)}
                    className="rounded p-0.5 hover:bg-black/10 disabled:opacity-30 cursor-pointer"
                  >
                    <ChevronUp className="h-3 w-3" />
                  </button>
                  <button
                    type="button"
                    disabled={idx === resumes.length - 1}
                    onClick={() => move(idx, 1)}
                    className="rounded p-0.5 hover:bg-black/10 disabled:opacity-30 cursor-pointer"
                  >
                    <ChevronDown className="h-3 w-3" />
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      setRenaming(r)
                      setRenameTitle(r.title)
                    }}
                    title="重命名"
                    className="rounded p-0.5 hover:bg-black/10 cursor-pointer"
                  >
                    <Pencil className="h-3 w-3" />
                  </button>
                  <button
                    type="button"
                    onClick={() => setDeleting(r)}
                    title="删除"
                    className="rounded p-0.5 hover:bg-black/10 cursor-pointer"
                  >
                    <Trash2 className="h-3 w-3" />
                    </button>
                  </div>
                </div>
              </SortableItem>
              )
            })}
          </SortableList>
        )}
      </div>

      <DQDialog
        open={renaming !== null}
        title="重命名简历"
        onClose={() => setRenaming(null)}
        width={380}
        footer={
          <>
            <DQButton onClick={() => setRenaming(null)}>取消</DQButton>
            <DQButton
              prominent
              disabled={!renameTitle.trim()}
              onClick={async () => {
                if (!renaming) return
                const ok = await run(() => libraryApi.renameResume(renaming.id, renameTitle.trim()), '已重命名简历')
                if (ok) setRenaming(null)
              }}
            >
              保存
            </DQButton>
          </>
        }
      >
        <DQInput value={renameTitle} onChange={(e) => setRenameTitle(e.target.value)} autoFocus />
      </DQDialog>

      <DQDialog
        open={deleting !== null}
        title={`删除简历「${deleting?.title ?? ''}」？`}
        onClose={() => setDeleting(null)}
        width={380}
        footer={
          <>
            <DQButton onClick={() => setDeleting(null)}>取消</DQButton>
            <DQButton
              prominent
              destructive
              onClick={async () => {
                if (!deleting) return
                const id = deleting.id
                setDeleting(null)
                await run(() => libraryApi.deleteResume(id), '已删除简历')
              }}
            >
              删除简历
            </DQButton>
          </>
        }
      >
        <p className="text-[13px] text-dq-secondary">将同时删除磁盘上保存的简历文件副本，无法撤销。</p>
      </DQDialog>
    </div>
  )
}

export function ResumeDetailColumn({
  resumeId,
  onCollapse,
}: {
  resumeId?: string
  onCollapse: () => void
}) {
  const snapshot = useLibraryStore((s) => s.snapshot)
  const selectedId = useLibraryStore((s) => s.selectedResumeId)
  const focusDetail = useLibraryStore((s) => s.focusDetail)
  const setFocusDetail = useLibraryStore((s) => s.setFocusDetail)

  const targetId = resumeId ?? selectedId
  const resume = snapshot?.resumes.find((r) => r.id === targetId) ?? null
  const [textContent, setTextContent] = useState('')
  const [textError, setTextError] = useState<string | null>(null)
  const [textLoading, setTextLoading] = useState(false)
  const scrollRef = useRef<HTMLDivElement>(null)
  const tabKey = resume ? detailTabKey({ kind: 'resume', id: resume.id }) : null
  const ext = resume?.file_extension.toLowerCase() ?? ''
  const fileUrl = resume ? `/api/library/resumes/${encodeURIComponent(resume.id)}/file` : ''

  const restoreScroll = () => {
    if (!tabKey) return
    const saved = useLibraryStore.getState().tabScrollPositions[tabKey]
    if (typeof saved === 'number' && saved > 0) {
      requestAnimationFrame(() => {
        if (scrollRef.current) scrollRef.current.scrollTop = saved
      })
    }
  }

  useEffect(() => {
    if (!tabKey || textLoading) return
    restoreScroll()
  }, [tabKey, textLoading, textContent])

  useEffect(() => {
    if (!resume || !TEXT_EXTS.has(ext)) {
      setTextContent('')
      setTextError(null)
      setTextLoading(false)
      return
    }
    let cancelled = false
    setTextLoading(true)
    setTextError(null)
    fetch(fileUrl, { credentials: 'same-origin' })
      .then(async (r) => {
        if (!r.ok) throw new Error('简历文件缺失或无法读取')
        return r.text()
      })
      .then((t) => {
        if (!cancelled) setTextContent(t)
      })
      .catch((e: Error) => {
        if (!cancelled) setTextError(e.message || '无法读取简历内容')
      })
      .finally(() => {
        if (!cancelled) setTextLoading(false)
      })
    return () => {
      cancelled = true
    }
  }, [resume?.id, ext, fileUrl])

  if (!resume) {
    return (
      <div className="flex h-full items-center justify-center bg-dq-surface text-[13px] text-dq-secondary">
        选择或导入一份简历以在线预览
      </div>
    )
  }

  return (
    <div className="flex h-full flex-col bg-dq-canvas">
      <div className="flex items-center justify-between gap-2 border-b border-dq-line px-3.5 py-2.5">
        <div className="flex min-w-0 items-center gap-2">
          <FileText className="h-4 w-4 shrink-0 text-dq-accent" />
          <span className="truncate text-[13px] font-semibold text-dq-ink">{resume.title}</span>
          <span className="shrink-0 rounded-full bg-dq-soft px-2 py-0.5 text-[10.5px] font-semibold uppercase text-dq-accent">
            {ext}
          </span>
        </div>
        <div className="flex items-center gap-1">
          <a
            href={fileUrl}
            download={`${resume.title}.${ext}`}
            className="inline-flex shrink-0 items-center gap-1 whitespace-nowrap rounded-[7px] border border-dq-line bg-dq-surface px-2.5 py-1 text-[12px] text-dq-ink hover:bg-dq-hover"
          >
            <Download className="h-3 w-3 shrink-0 text-dq-secondary" />
            <span>下载</span>
          </a>
          <a
            href={fileUrl}
            target="_blank"
            rel="noopener noreferrer"
            className="inline-flex shrink-0 items-center gap-1 whitespace-nowrap rounded-[7px] border border-dq-line bg-dq-surface px-2.5 py-1 text-[12px] text-dq-ink hover:bg-dq-hover"
          >
            <span>新标签打开</span>
            <ExternalLink className="h-3 w-3 shrink-0 text-dq-secondary" />
          </a>
          <DQIconButton
            active={focusDetail}
            onClick={() => setFocusDetail(!focusDetail)}
            title={focusDetail ? '退出全宽预览' : '全宽预览'}
          >
            {focusDetail ? <Minimize2 className="h-3.5 w-3.5" /> : <Maximize2 className="h-3.5 w-3.5" />}
          </DQIconButton>
          {!focusDetail && (
            <DQIconButton onClick={onCollapse} title="折叠预览栏">
              <CollapseIcon className="size-3" />
            </DQIconButton>
          )}
        </div>
      </div>

      <div key={resume.id} className="min-h-0 flex-1 overflow-hidden bg-dq-canvas/50">
        {ext === 'pdf' ? (
          <iframe
            title={resume.title}
            src={`${fileUrl}#view=FitH`}
            className="h-full w-full border-0"
          />
        ) : IMG_EXTS.has(ext) ? (
          <div
            ref={scrollRef}
            onScroll={(e) => {
              if (tabKey) useLibraryStore.getState().setTabScrollPosition(tabKey, e.currentTarget.scrollTop)
            }}
            className="flex h-full justify-center overflow-y-auto p-5"
          >
            <img
              src={fileUrl}
              alt={resume.title}
              onLoad={restoreScroll}
              className="h-fit max-w-[880px] rounded-[10px] border border-dq-line bg-white shadow-md"
            />
          </div>
        ) : textLoading ? (
          <div className="flex h-full items-center justify-center text-[12.5px] text-dq-secondary">
            正在读取简历内容…
          </div>
        ) : textError ? (
          <div className="flex h-full items-center justify-center text-[13px] text-dq-danger">
            {textError}
          </div>
        ) : (
          <div
            ref={scrollRef}
            onScroll={(e) => {
              if (tabKey) useLibraryStore.getState().setTabScrollPosition(tabKey, e.currentTarget.scrollTop)
            }}
            className="h-full overflow-y-auto p-6"
          >
            <div className="mx-auto max-w-[820px] rounded-[12px] border border-dq-line bg-dq-surface p-6">
              <MarkdownRenderer markdown={textContent} />
            </div>
          </div>
        )}
      </div>
    </div>
  )
}
