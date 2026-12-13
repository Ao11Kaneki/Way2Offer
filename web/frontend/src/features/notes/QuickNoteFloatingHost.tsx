import { useRef } from 'react'
import { ChevronDown, ChevronUp, Sparkles, Trash2, X } from 'lucide-react'
import { quickNoteDisplayTitle } from '@/lib/libraryTypes'
import { useQuickNotesStore, type FloatingNoteWindow } from '@/stores/useQuickNotesStore'

export function QuickNoteFloatingHost() {
  const floatingWindows = useQuickNotesStore((s) => s.floatingWindows)
  const notes = useQuickNotesStore((s) => s.notes)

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
  const updateNote = useQuickNotesStore((s) => s.updateNoteLocalAndSave)
  const deleteNote = useQuickNotesStore((s) => s.deleteNote)
  const closeFloating = useQuickNotesStore((s) => s.closeFloating)
  const focusFloating = useQuickNotesStore((s) => s.focusFloating)
  const updateFloating = useQuickNotesStore((s) => s.updateFloating)
  const openAgentPrompt = useQuickNotesStore((s) => s.openAgentPrompt)
  const dragRef = useRef<{ sx: number; sy: number; ox: number; oy: number } | null>(null)

  if (!note) return null

  const startDrag = (e: React.MouseEvent) => {
    if ((e.target as HTMLElement).closest('button')) return
    e.preventDefault()
    focusFloating(win.noteId)
    dragRef.current = { sx: e.clientX, sy: e.clientY, ox: win.x, oy: win.y }
    const onMove = (ev: MouseEvent) => {
      if (!dragRef.current) return
      const nx = Math.max(8, Math.min(window.innerWidth - 160, dragRef.current.ox + (ev.clientX - dragRef.current.sx)))
      const ny = Math.max(8, Math.min(window.innerHeight - 48, dragRef.current.oy + (ev.clientY - dragRef.current.sy)))
      updateFloating(win.noteId, { x: nx, y: ny })
    }
    const onUp = () => {
      dragRef.current = null
      window.removeEventListener('mousemove', onMove)
      window.removeEventListener('mouseup', onUp)
    }
    window.addEventListener('mousemove', onMove)
    window.addEventListener('mouseup', onUp)
  }

  const startResize = (e: React.MouseEvent) => {
    e.preventDefault()
    e.stopPropagation()
    focusFloating(win.noteId)
    const sx = e.clientX
    const sy = e.clientY
    const sw = win.width
    const sh = win.height
    const onMove = (ev: MouseEvent) => {
      updateFloating(win.noteId, {
        width: Math.max(320, Math.min(720, sw + (ev.clientX - sx))),
        height: Math.max(260, Math.min(700, sh + (ev.clientY - sy))),
      })
    }
    const onUp = () => {
      window.removeEventListener('mousemove', onMove)
      window.removeEventListener('mouseup', onUp)
    }
    window.addEventListener('mousemove', onMove)
    window.addEventListener('mouseup', onUp)
  }

  return (
    <div
      onMouseDown={() => focusFloating(win.noteId)}
      style={{
        left: win.x,
        top: win.y,
        width: win.collapsed ? Math.max(260, Math.min(win.width, 320)) : win.width,
        height: win.collapsed ? 40 : win.height,
        zIndex: win.zIndex,
      }}
      className="fixed flex flex-col overflow-hidden rounded-[12px] border border-dq-line bg-dq-surface shadow-[0_14px_38px_rgba(0,0,0,0.22)]"
    >
      {/* 40px Draggable Title Bar mirroring QuickNoteWindowManager.swift */}
      <div
        onMouseDown={startDrag}
        className="flex h-[40px] shrink-0 cursor-grab items-center justify-between gap-2 border-b border-dq-line bg-dq-canvas/80 px-2.5 active:cursor-grabbing select-none"
      >
        <div className="flex min-w-0 items-center gap-1.5">
          <button
            type="button"
            onClick={() => closeFloating(win.noteId)}
            title="关闭独立窗口"
            className="flex h-5 w-5 shrink-0 items-center justify-center rounded-full text-dq-secondary hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
          >
            <X className="h-3 w-3" />
          </button>
          <button
            type="button"
            onClick={() => updateFloating(win.noteId, { collapsed: !win.collapsed })}
            title={win.collapsed ? '展开便签' : '折叠为标题条'}
            className="flex h-5 w-5 shrink-0 items-center justify-center rounded-full text-dq-secondary hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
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
          <button
            type="button"
            onClick={() => openAgentPrompt({ scope: 'single', noteId: note.id })}
            title="问外部 Agent（此条）"
            className="flex h-6 items-center gap-1 rounded-[6px] px-1.5 text-[11px] text-dq-accent hover:bg-dq-soft cursor-pointer"
          >
            <Sparkles className="h-3 w-3" />
            {!win.collapsed && <span>问 Agent</span>}
          </button>
          <button
            type="button"
            onClick={() => void deleteNote(note.id)}
            title="删除便签"
            className="flex h-6 w-6 items-center justify-center rounded-[6px] text-dq-secondary hover:bg-dq-hover hover:text-dq-danger cursor-pointer"
          >
            <Trash2 className="h-3 w-3" />
          </button>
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
          <textarea
            value={note.content}
            onChange={(e) => updateNote(note.id, { content: e.target.value })}
            placeholder="随手记录灵感、面试问题或待核查知识点…"
            className="min-h-0 flex-1 resize-none bg-transparent px-3 py-2 text-[13px] leading-[1.6] text-dq-ink outline-none placeholder:text-dq-secondary/50"
          />
          <div
            onMouseDown={startResize}
            title="拖拽缩放"
            className="absolute bottom-0 right-0 h-3.5 w-3.5 cursor-nwse-resize"
          />
        </div>
      )}
    </div>
  )
}
