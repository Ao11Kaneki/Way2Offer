import { CollapseIcon } from '@/components/dq/NavigationIcons'
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import {
  Check,
  Columns2,
  Eye,
  ImagePlus,
  ListTree,
  Maximize2,
  Minimize2,
  Pencil,
  Trash2,
} from 'lucide-react'
import { DQButton, DQIconButton, DQInput } from '@/components/dq'
import { libraryApi } from '@/lib/libraryApi'
import { extractImageFilesFromClipboard } from '@/lib/markdownImagePaste'
import { questionDisplayID } from '@/lib/libraryTypes'
import { useAppStore } from '@/stores/useAppStore'
import { detailTabKey, useLibraryStore } from '@/stores/useLibraryStore'
import { MarkdownRenderer, type TocHeading } from './MarkdownRenderer'

interface PanoramicDocPaneProps {
  kind: 'project' | 'experience'
  docId: string
  onCollapse: () => void
}

export function PanoramicDocPane({ kind, docId, onCollapse }: PanoramicDocPaneProps) {
  const snapshot = useLibraryStore((s) => s.snapshot)
  const focusDetail = useLibraryStore((s) => s.focusDetail)
  const setFocusDetail = useLibraryStore((s) => s.setFocusDetail)
  const closeTab = useLibraryStore((s) => s.closeTab)
  const openQuestionByDisplayID = useLibraryStore((s) => s.openQuestionByDisplayID)
  const run = useLibraryStore((s) => s.run)
  const showToast = useAppStore((s) => s.showToast)

  const docMeta =
    kind === 'project'
      ? snapshot?.projectDocs.find((d) => d.id === docId)
      : snapshot?.experienceDocs.find((d) => d.id === docId)
  const linkQuestions =
    (kind === 'project' ? snapshot?.projectDocsLinkQuestions : snapshot?.experienceDocsLinkQuestions) !== false

  const [content, setContent] = useState('')
  const [assetBase, setAssetBase] = useState('')
  const [serverAssetBaseUrl, setServerAssetBaseUrl] = useState('')
  const [missing, setMissing] = useState(false)
  const [loading, setLoading] = useState(true)
  const [mode, setMode] = useState<'read' | 'split' | 'edit'>('read')
  const [draftTitle, setDraftTitle] = useState('')
  const [draftContent, setDraftContent] = useState('')
  const [saving, setSaving] = useState(false)
  const [tocPos, setTocPos] = useState<{ left: number; top: number } | null>(null)
  const [headings, setHeadings] = useState<TocHeading[]>([])
  const fileInputRef = useRef<HTMLInputElement>(null)
  const editorRef = useRef<HTMLTextAreaElement>(null)
  const scrollRef = useRef<HTMLDivElement>(null)
  const loadSeqRef = useRef(0)
  const loadedDocKeyRef = useRef<string | null>(null)
  const docKey = `${kind}:${docId}`
  const tabKey = detailTabKey({ kind: kind === 'project' ? 'projectDoc' : 'experienceDoc', id: docId })
  const setDirtyTabKey = useLibraryStore((s) => s.setDirtyTabKey)

  const knownIDs = useMemo(() => {
    const s = new Set<string>()
    for (const q of snapshot?.bank.questions ?? []) {
      s.add(q.id.toUpperCase())
      s.add(questionDisplayID(q).toUpperCase())
    }
    return s
  }, [snapshot?.bank.questions])

  const loadDoc = useCallback(async (silent = false) => {
    const seq = ++loadSeqRef.current
    const targetKey = `${kind}:${docId}`
    if (!silent) {
      loadedDocKeyRef.current = null
      setLoading(true)
      setContent('')
      setDraftContent('')
      setAssetBase('')
      setServerAssetBaseUrl('')
      setMissing(false)
    }
    try {
      const res = await libraryApi.getDoc(kind, docId)
      if (loadSeqRef.current !== seq) return
      loadedDocKeyRef.current = targetKey
      setContent(res.content || '')
      setDraftContent(res.content || '')
      setAssetBase(res.assetBase || '')
      setServerAssetBaseUrl(res.assetBaseUrl || '')
      setMissing(res.missing)
    } catch {
      if (loadSeqRef.current !== seq) return
      loadedDocKeyRef.current = targetKey
      setMissing(true)
    } finally {
      if (loadSeqRef.current === seq) {
        setLoading(false)
      }
    }
  }, [kind, docId])

  useEffect(() => {
    setMode('read')
    setTocPos(null)
    setDraftTitle(docMeta?.title ?? '')
    void loadDoc(false)
  }, [kind, docId, loadDoc])

  // Refresh doc content silently when SSE snapshot updates while reading
  const docUpdatedAt = docMeta?.updated_at
  const firstSnapRef = useRef(true)
  useEffect(() => {
    if (firstSnapRef.current) {
      firstSnapRef.current = false
      return
    }
    if (mode === 'read' && loadedDocKeyRef.current === docKey) {
      void loadDoc(true)
    }
  }, [snapshot, docUpdatedAt])

  // Restore scroll position after doc content finishes loading
  useEffect(() => {
    if (loading || mode !== 'read') return
    const saved = useLibraryStore.getState().tabScrollPositions[tabKey]
    if (typeof saved === 'number' && saved > 0) {
      requestAnimationFrame(() => {
        if (scrollRef.current) scrollRef.current.scrollTop = saved
      })
    }
  }, [loading, mode, tabKey])

  // Track unsaved dirty state
  const isDirty = mode !== 'read' && (draftContent !== content || draftTitle.trim() !== (docMeta?.title ?? '').trim())
  useEffect(() => {
    setDirtyTabKey(isDirty ? tabKey : null)
    return () => {
      if (useLibraryStore.getState().dirtyTabKey === tabKey) setDirtyTabKey(null)
    }
  }, [isDirty, tabKey, setDirtyTabKey])

  useEffect(() => {
    if (docMeta?.title) setDraftTitle(docMeta.title)
  }, [docMeta?.title])

  const assetBaseUrl =
    serverAssetBaseUrl ||
    (assetBase ? `/api/library/doc-assets/${kind}/${assetBase}` : `/api/library/doc-assets/${kind}`)

  const handleSave = async () => {
    if (saving || loading || loadedDocKeyRef.current !== docKey) return
    const targetKind = kind
    const targetDocId = docId
    const targetKey = docKey
    const savedContent = draftContent
    const savedTitle = draftTitle.trim() || docMeta?.title
    setSaving(true)
    try {
      const ok = await run(
        () => libraryApi.updateDoc(targetKind, targetDocId, { title: savedTitle, content: savedContent }),
        '文档已保存',
      )
      if (ok && loadedDocKeyRef.current === targetKey) {
        setContent(savedContent)
        setMissing(false)
        setMode('read')
      }
    } finally {
      setSaving(false)
    }
  }

  const handleUploadAsset = async (file: File) => {
    try {
      const res = await libraryApi.uploadDocAsset(kind, docId, file)
      const snippet = `\n![${res.filename.replace(/\.[^.]+$/, '')}](${res.relativePath})\n`
      setDraftContent((prev) => {
        const el = editorRef.current
        if (!el) return prev + snippet
        const pos = el.selectionStart ?? prev.length
        return prev.slice(0, pos) + snippet + prev.slice(pos)
      })
      if (mode === 'read') setMode('split')
      showToast(`已上传配图 ${res.filename}`, 'success')
    } catch (e) {
      showToast(e instanceof Error ? e.message : '上传图片失败', 'failure')
    }
  }

  const jumpToHeading = (id: string) => {
    const el = document.getElementById(id)
    if (!el) return
    el.scrollIntoView({ behavior: 'smooth', block: 'start' })
    el.classList.remove('heading-flash')
    void el.offsetWidth
    el.classList.add('heading-flash')
    setTocPos(null)
  }

  const handleDelete = async () => {
    if (!window.confirm(`确定删除文档「${docMeta?.title ?? '全景文档'}」？本地托管副本将同时从磁盘移除，无法撤销。`)) {
      return
    }
    const ok = await run(() => libraryApi.deleteDoc(kind, docId), '已删除文档')
    if (ok) {
      closeTab(tabKey)
    }
  }

  // ⌘/Ctrl+S saves when editing
  useEffect(() => {
    if (mode === 'read') return
    const onKey = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 's') {
        e.preventDefault()
        void handleSave()
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  })

  return (
    <div className="flex h-full flex-col bg-dq-canvas">
      {/* Toolbar */}
      <div className="relative flex flex-wrap items-center justify-between gap-2 border-b border-dq-line px-3.5 py-2">
        <div className="flex min-w-0 items-center gap-2">
          {mode !== 'read' ? (
            <DQInput
              value={draftTitle}
              onChange={(e) => setDraftTitle(e.target.value)}
              className="!h-[28px] !w-[240px] text-[13px] font-semibold"
            />
          ) : (
            <span className="truncate text-[13.5px] font-semibold text-dq-ink">
              {docMeta?.title ?? '全景文档'}
            </span>
          )}
          <span className="shrink-0 rounded-full bg-dq-soft px-2 py-0.5 text-[10.5px] font-medium text-dq-accent">
            {kind === 'project' ? '项目文档' : '实习/正职文档'}
          </span>
        </div>

        <div className="flex items-center gap-1.5">
          {mode === 'read' ? (
            <>
              <div className="relative">
                <DQIconButton
                  active={tocPos !== null}
                  disabled={headings.length === 0}
                  onClick={(e) => {
                    if (tocPos) {
                      setTocPos(null)
                      return
                    }
                    const rect = e.currentTarget.getBoundingClientRect()
                    setTocPos({
                      left: Math.max(12, Math.min(window.innerWidth - 276, rect.right - 260)),
                      top: Math.min(window.innerHeight - 300, rect.bottom + 6),
                    })
                  }}
                  title="文档目录"
                >
                  <ListTree className="h-3.5 w-3.5" />
                  <span>目录</span>
                </DQIconButton>
                {tocPos && headings.length > 0 && (
                  <>
                    <div className="fixed inset-0 z-[65]" onClick={() => setTocPos(null)} />
                    <div
                      style={{ left: tocPos.left, top: tocPos.top }}
                      className="fixed z-[70] max-h-[380px] w-[260px] overflow-y-auto rounded-[10px] border border-dq-line bg-dq-surface p-1.5 shadow-2xl"
                    >
                      {headings.map((h) => (
                        <button
                          key={h.id}
                          type="button"
                          onClick={() => jumpToHeading(h.id)}
                          style={{ paddingLeft: `${8 + (h.level - 1) * 12}px` }}
                          className="block w-full truncate rounded-[6px] py-1.5 pr-2 text-left text-[12px] text-dq-ink hover:bg-dq-hover hover:text-dq-accent cursor-pointer"
                        >
                          {h.text}
                        </button>
                      ))}
                    </div>
                  </>
                )}
              </div>
              <DQButton
                disabled={loading || loadedDocKeyRef.current !== docKey}
                icon={<Pencil className="h-3.5 w-3.5" />}
                onClick={() => setMode('split')}
              >
                编辑
              </DQButton>
              <DQIconButton onClick={() => void handleDelete()} title="删除文档">
                <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
              </DQIconButton>
            </>
          ) : (
            <>
              <input
                ref={fileInputRef}
                type="file"
                accept=".svg,.png,.jpg,.jpeg,.webp,.gif"
                className="hidden"
                onChange={(e) => {
                  const f = e.target.files?.[0]
                  if (f) void handleUploadAsset(f)
                  e.target.value = ''
                }}
              />
              <DQIconButton onClick={() => fileInputRef.current?.click()} title="上传 SVG/图片并插入 Markdown">
                <ImagePlus className="h-3.5 w-3.5" />
                <span>插图</span>
              </DQIconButton>
              <DQIconButton
                active={mode === 'split'}
                onClick={() => setMode(mode === 'split' ? 'edit' : 'split')}
                title="切换分屏实时预览"
              >
                {mode === 'split' ? <Eye className="h-3.5 w-3.5" /> : <Columns2 className="h-3.5 w-3.5" />}
                <span>{mode === 'split' ? '纯编辑' : '分屏'}</span>
              </DQIconButton>
              <DQButton
                onClick={() => {
                  setDraftTitle(docMeta?.title ?? '')
                  setDraftContent(content)
                  setMode('read')
                }}
              >
                取消
              </DQButton>
              <DQButton
                prominent
                disabled={saving}
                icon={<Check className="h-3.5 w-3.5" />}
                onClick={() => void handleSave()}
              >
                {saving ? '保存中…' : '保存'}
              </DQButton>
            </>
          )}

          <DQIconButton
            active={focusDetail}
            onClick={() => setFocusDetail(!focusDetail)}
            title={focusDetail ? '退出专注阅读' : '全宽专注阅读'}
          >
            {focusDetail ? <Minimize2 className="h-3.5 w-3.5" /> : <Maximize2 className="h-3.5 w-3.5" />}
          </DQIconButton>
          {!focusDetail && (
            <DQIconButton onClick={onCollapse} title="折叠文档栏">
              <CollapseIcon className="size-3" />
            </DQIconButton>
          )}
        </div>
      </div>

      {/* Body */}
      <div className="min-h-0 flex-1 overflow-hidden">
        {loading ? (
          <div className="flex h-full items-center justify-center text-[12.5px] text-dq-secondary">
            正在加载文档…
          </div>
        ) : mode === 'read' ? (
          <div
            ref={scrollRef}
            onScroll={(e) => useLibraryStore.getState().setTabScrollPosition(tabKey, e.currentTarget.scrollTop)}
            className="h-full overflow-y-auto px-7 py-5"
          >
            {missing && !content ? (
              <div className="flex flex-col items-center gap-3 py-16 text-[13px] text-dq-secondary">
                <span>文档源文件缺失或内容为空。</span>
                <DQButton prominent onClick={() => setMode('split')}>
                  在线编写文档内容
                </DQButton>
              </div>
            ) : (
              <div className="mx-auto max-w-[920px] pb-12">
                <MarkdownRenderer
                  markdown={content}
                  assetBaseUrl={assetBaseUrl}
                  knownQuestionIDs={linkQuestions ? knownIDs : undefined}
                  onOpenQuestion={openQuestionByDisplayID}
                  onHeadingsChange={setHeadings}
                />
              </div>
            )}
          </div>
        ) : (
          <div className={`grid h-full ${mode === 'split' ? 'grid-cols-2 divide-x divide-dq-line' : 'grid-cols-1'}`}>
            <textarea
              ref={editorRef}
              value={draftContent}
              onChange={(e) => setDraftContent(e.target.value)}
              onPaste={(e) => {
                const imgs = extractImageFilesFromClipboard(e)
                if (imgs.length > 0) {
                  e.preventDefault()
                  for (const img of imgs) void handleUploadAsset(img)
                }
              }}
              onDragOver={(e) => e.preventDefault()}
              onDrop={(e) => {
                const file = e.dataTransfer.files?.[0]
                if (file && /\.(svg|png|jpe?g|webp|gif)$/i.test(file.name)) {
                  e.preventDefault()
                  void handleUploadAsset(file)
                }
              }}
              placeholder="编写全景文档…"
              className="h-full min-w-0 w-full resize-none bg-dq-canvas/60 p-4 font-mono text-[13px] leading-[1.65] text-dq-ink outline-none"
            />
            {mode === 'split' && (
              <div className="h-full min-w-0 overflow-y-auto break-words px-5 py-4">
                <MarkdownRenderer
                  markdown={draftContent}
                  assetBaseUrl={assetBaseUrl}
                  knownQuestionIDs={linkQuestions ? knownIDs : undefined}
                  onOpenQuestion={openQuestionByDisplayID}
                />
              </div>
            )}
          </div>
        )}
      </div>
    </div>
  )
}
