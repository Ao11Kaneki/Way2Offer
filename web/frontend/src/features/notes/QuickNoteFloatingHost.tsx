import { useEffect, useRef, useState } from 'react'
import { ChevronDown, ChevronUp, Code2, Eye, Pencil, Pin, Sparkles, Trash2, X } from 'lucide-react'
import { MarkdownRenderer } from '@/features/library/MarkdownRenderer'
import { quickNoteDisplayTitle } from '@/lib/libraryTypes'
import { handleMarkdownTabKey, insertCodeFenceAtCursor } from '@/lib/markdownEditorUtils'
import { useQuickNotesStore, type FloatingNoteWindow } from '@/stores/useQuickNotesStore'

export function QuickNoteFloatingHost() {
  const floatingWindows = useQuickNotesStore((s) => s.floatingWindows)
  const notes = useQuickNotesStore((s) => s.notes)
  const clampAllFloating = useQuickNotesStore((s) => s.clampAllFloating)

  useEffect(() => {
    clampAllFloating()
    const onResize = () => clampAllFloating()
    window.addEventListener('resize', onResize)
    return () => window.removeEventListener('resize', onResize)
  }, [clampAllFloating])

  if (floatingWindows.length === 0) return null

  return (
    <>
      {floatingWindows.map((win) => {
        const note = notes.find((n) => n.id === win.noteId)
        if (!note) return null
        return <FloatingNoteCard key={win.noteId} win={win} />
      })}
    </>
  )
}

function FloatingNoteCard({ win }: { win: FloatingNoteWindow }) {
  const note = useQuickNotesStore((s) => s.notes.find((n) => n.id === win.noteId))
  const saveStatus = useQuickNotesStore((s) => s.saveStatus[win.noteId])
  const updateNote = useQuickNotesStore((s) => s.updateNoteLocalAndSave)
  const togglePinned = useQuickNotesStore((s) => s.togglePinned)
  const retrySaveNote = useQuickNotesStore((s) => s.retrySaveNote)
  const deleteNote = useQuickNotesStore((s) => s.deleteNote)
  const closeFloating = useQuickNotesStore((s) => s.closeFloating)
  const focusFloating = useQuickNotesStore((s) => s.focusFloating)
  const updateFloating = useQuickNotesStore((s) => s.updateFloating)
  const openAgentPrompt = useQuickNotesStore((s) => s.openAgentPrompt)
  const dragRef = useRef<{ sx: number; sy: number; ox: number; oy: number } | null>(null)
  const bodyRef = useRef<HTMLTextAreaElement>(null)
  const [confirmingDelete, setConfirmingDelete] = useState(false)
  const [previewMarkdown, setPreviewMarkdown] = useState(false)

  if (!note) return null

  const startDrag = (e: React.PointerEvent) => {
    if ((e.target as HTMLElement).closest('button')) return
    e.preventDefault()
    focusFloating(win.noteId)
    dragRef.current = { sx: e.clientX, sy: e.clientY, ox: win.x, oy: win.y }
    const onMove = (ev: PointerEvent) => {
      if (!dragRef.current) return
      const nx = dragRef.current.ox + (ev.clientX - dragRef.current.sx)
      const ny = dragRef.current.oy + (ev.clientY - dragRef.current.sy)
      updateFloating(win.noteId, { x: nx, y: ny })
    }
    const onUp = () => {
      dragRef.current = null
      window.removeEventListener('pointermove', onMove)
      window.removeEventListener('pointerup', onUp)
      window.removeEventListener('pointercancel', onUp)
    }
    window.addEventListener('pointermove', onMove)
    window.addEventListener('pointerup', onUp)
    window.addEventListener('pointercancel', onUp)
  }

  const startResize = (e: React.PointerEvent) => {
    e.preventDefault()
    e.stopPropagation()
    focusFloating(win.noteId)
    const sx = e.clientX
    const sy = e.clientY
    const sw = win.width
    const sh = win.height
    const onMove = (ev: PointerEvent) => {
      updateFloating(win.noteId, {
        width: Math.max(260, Math.min(720, sw + (ev.clientX - sx))),
        height: Math.max(220, Math.min(700, sh + (ev.clientY - sy))),
      })
    }
    const onUp = () => {
      window.removeEventListener('pointermove', onMove)
      window.removeEventListener('pointerup', onUp)
      window.removeEventListener('pointercancel', onUp)
    }
    window.addEventListener('pointermove', onMove)
    window.addEventListener('pointerup', onUp)
    window.addEventListener('pointercancel', onUp)
  }

  return (
    <div
      onPointerDown={() => focusFloating(win.noteId)}
      style={{
        left: win.x,
        top: win.y,
        width: win.collapsed ? Math.min(Math.max(220, Math.min(win.width, 320)), window.innerWidth - 16) : win.width,
        height: win.collapsed ? 40 : win.height,
        maxWidth: 'calc(100vw - 16px)',
        maxHeight: 'calc(100dvh - 16px)',
        zIndex: win.zIndex,
      }}
      className="fixed flex flex-col overflow-hidden rounded-[12px] border border-dq-line bg-dq-surface shadow-[0_14px_38px_rgba(0,0,0,0.22)]"
    >
      {/* 40px Draggable Title Bar mirroring QuickNoteWindowManager.swift */}
      <div
        onPointerDown={startDrag}
        className="flex h-[40px] shrink-0 touch-none cursor-grab items-center justify-between gap-2 border-b border-dq-line bg-dq-canvas/80 px-2.5 active:cursor-grabbing select-none"
      >
        <div className="flex min-w-0 items-center gap-1">
          <button
            type="button"
            onClick={() => closeFloating(win.noteId)}
            title="关闭独立窗口"
            className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full text-dq-secondary hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
          >
            <X className="h-3.5 w-3.5" />
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirmingDelete(false)
              updateFloating(win.noteId, { collapsed: !win.collapsed })
            }}
            title={win.collapsed ? '展开便签' : '折叠为标题条'}
            className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full text-dq-secondary hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
          >
            {win.collapsed ? <ChevronDown className="h-3.5 w-3.5" /> : <ChevronUp className="h-3.5 w-3.5" />}
          </button>
          {win.collapsed ? (
            <span className="truncate text-[12px] font-medium text-dq-ink">
              {quickNoteDisplayTitle(note)}
            </span>
          ) : (
            <span className="dq-tabular rounded-full bg-dq-soft px-2 py-0.5 text-[10.5px] font-medium text-dq-accent">
              {note.dayKey}
            </span>
          )}
        </div>

        <div className="flex shrink-0 items-center gap-0.5">
          {confirmingDelete ? (
            <>
              <button
                type="button"
                onClick={() => void deleteNote(note.id)}
                className="flex h-6 items-center rounded-[6px] bg-dq-danger px-2 text-[11px] font-medium text-white hover:opacity-90 cursor-pointer"
              >
                确认删除
              </button>
              <button
                type="button"
                onClick={() => setConfirmingDelete(false)}
                className="flex h-6 items-center rounded-[6px] px-1.5 text-[11px] text-dq-secondary hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
              >
                取消
              </button>
            </>
          ) : (
            <>
              {!win.collapsed && (
                <>
                  <button
                    type="button"
                    onClick={() => void togglePinned(note.id)}
                    title={note.pinned ? '取消置顶' : '置顶便签'}
                    className={`flex h-6 w-6 items-center justify-center rounded-[6px] cursor-pointer ${
                      note.pinned ? 'text-dq-accent bg-dq-soft' : 'text-dq-secondary hover:bg-dq-hover hover:text-dq-ink'
                    }`}
                  >
                    <Pin className={`h-3 w-3 ${note.pinned ? 'fill-current' : ''}`} />
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      if (previewMarkdown) {
                        setPreviewMarkdown(false)
                        requestAnimationFrame(() =>
                          insertCodeFenceAtCursor(bodyRef.current, note.content, (next) =>
                            updateNote(note.id, { content: next }),
                          ),
                        )
                      } else {
                        insertCodeFenceAtCursor(bodyRef.current, note.content, (next) =>
                          updateNote(note.id, { content: next }),
                        )
                      }
                    }}
                    title="插入代码块"
                    className="flex h-6 w-6 items-center justify-center rounded-[6px] text-dq-secondary hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
                  >
                    <Code2 className="h-3 w-3" />
                  </button>
                  <button
                    type="button"
                    onClick={() => setPreviewMarkdown((v) => !v)}
                    title={previewMarkdown ? '返回编辑' : '预览 Markdown'}
                    className={`flex h-6 w-6 items-center justify-center rounded-[6px] cursor-pointer ${
                      previewMarkdown ? 'text-dq-accent bg-dq-soft' : 'text-dq-secondary hover:bg-dq-hover hover:text-dq-ink'
                    }`}
                  >
                    {previewMarkdown ? <Pencil className="h-3 w-3" /> : <Eye className="h-3 w-3" />}
                  </button>
                </>
              )}
              <button
                type="button"
                onClick={() => openAgentPrompt({ scope: 'single', noteId: note.id })}
                title="问外部 Agent（此条）"
                className="flex h-6 items-center gap-1 rounded-[6px] px-1.5 text-[11px] text-dq-accent hover:bg-dq-soft cursor-pointer"
              >
                <Sparkles className="h-3 w-3" />
                {!win.collapsed && <span>问 Agent</span>}
              </button>
              {!win.collapsed && (
                <button
                  type="button"
                  onClick={() => setConfirmingDelete(true)}
                  title="删除便签"
                  className="flex h-6 w-6 items-center justify-center rounded-[6px] text-dq-secondary hover:bg-dq-hover hover:text-dq-danger cursor-pointer"
                >
                  <Trash2 className="h-3 w-3" />
                </button>
              )}
            </>
          )}
        </div>
      </div>

      {!win.collapsed && (
        <div className="relative flex min-h-0 flex-1 flex-col">
          <input
            value={note.title}
            onChange={(e) => updateNote(note.id, { title: e.target.value })}
            placeholder="便签标题…"
            className="border-b border-dq-line/60 bg-transparent px-3 py-2 text-[15px] font-semibold text-dq-ink outline-none placeholder:text-dq-secondary/60"
          />
          {previewMarkdown ? (
            <div className="min-h-0 flex-1 overflow-y-auto px-3 py-2">
              {note.content.trim() ? (
                <MarkdownRenderer markdown={note.content} compact />
              ) : (
                <p className="text-[13px] text-dq-secondary/50">暂无内容</p>
              )}
            </div>
          ) : (
            <textarea
              ref={bodyRef}
              value={note.content}
              onChange={(e) => updateNote(note.id, { content: e.target.value })}
              onKeyDown={(e) =>
                handleMarkdownTabKey(e, note.content, (next) => updateNote(note.id, { content: next }))
              }
              placeholder="支持 Markdown 与 ``` 代码块，随手记录灵感或待核查知识点…"
              className="min-h-0 flex-1 resize-none bg-transparent px-3 py-2 text-[13px] leading-[1.6] text-dq-ink outline-none placeholder:text-dq-secondary/50"
            />
          )}
          {saveStatus === 'error' && (
            <div className="flex items-center justify-between border-t border-dq-line bg-dq-warning/10 px-3 py-1 text-[11px] text-dq-danger">
              <span>保存失败</span>
              <button type="button" onClick={() => void retrySaveNote(note.id)} className="hover:underline cursor-pointer">
                重试
              </button>
            </div>
          )}
          <div
            onPointerDown={startResize}
            title="拖拽缩放"
            className="absolute bottom-0 right-0 flex h-5 w-5 touch-none cursor-nwse-resize items-end justify-end p-1 text-dq-secondary/45 hover:text-dq-secondary/85"
          >
            <svg viewBox="0 0 10 10" className="h-2.5 w-2.5" aria-hidden="true">
              <path d="M9 1L1 9M9 5L5 9" stroke="currentColor" strokeWidth="1.4" strokeLinecap="round" />
            </svg>
          </div>
        </div>
      )}
    </div>
  )
}
