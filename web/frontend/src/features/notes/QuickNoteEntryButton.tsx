import { useEffect, useState } from 'react'
import { ExternalLink, Plus, Search, Sparkles, StickyNote } from 'lucide-react'
import { DQButton, DQIconButton, DQInput } from '@/components/dq'
import { quickNoteDisplayTitle, quickNotePreview } from '@/lib/libraryTypes'
import { useAppStore } from '@/stores/useAppStore'
import { useQuickNotesStore } from '@/stores/useQuickNotesStore'

export function QuickNoteEntryButton() {
  const notes = useQuickNotesStore((s) => s.notes)
  const floatingWindows = useQuickNotesStore((s) => s.floatingWindows)
  const load = useQuickNotesStore((s) => s.load)
  const createNote = useQuickNotesStore((s) => s.createNote)
  const openFloating = useQuickNotesStore((s) => s.openFloating)
  const openAgentPrompt = useQuickNotesStore((s) => s.openAgentPrompt)
  const setRoute = useAppStore((s) => s.setRoute)

  const [open, setOpen] = useState(false)
  const [query, setQuery] = useState('')

  useEffect(() => {
    if (!open) return
    void load()
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setOpen(false)
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [open, load])

  const filtered = notes.filter((n) => {
    const q = query.trim().toLowerCase()
    if (!q) return true
    return (
      n.title.toLowerCase().includes(q) ||
      n.content.toLowerCase().includes(q) ||
      n.dayKey.includes(q)
    )
  })

  return (
    <div className="relative">
      <DQIconButton
        active={open || floatingWindows.length > 0}
        onClick={() => setOpen((v) => !v)}
        title="随手便签（快速悬浮窗）"
      >
        <span className="relative flex items-center gap-1">
          <StickyNote className="h-3.5 w-3.5" />
          {floatingWindows.length > 0 && (
            <span className="absolute -right-1 -top-1 h-[6px] w-[6px] rounded-full bg-dq-accent" />
          )}
        </span>
      </DQIconButton>

      {open && (
        <>
          <div className="fixed inset-0 z-40" onClick={() => setOpen(false)} />
          <div className="absolute right-0 top-full z-50 mt-1.5 w-[340px] space-y-2.5 rounded-[12px] border border-dq-line bg-dq-surface p-3 shadow-2xl">
            <div className="flex items-center justify-between gap-2">
              <span className="text-[13px] font-semibold text-dq-ink">随手便签</span>
              <DQButton
                prominent
                icon={<Plus className="h-3 w-3" />}
                className="!px-2.5 !py-1 !text-[11.5px]"
                onClick={async () => {
                  const created = await createNote()
                  if (created) {
                    openFloating(created.id)
                    setOpen(false)
                  }
                }}
              >
                新建独立窗口
              </DQButton>
            </div>

            <div className="relative">
              <Search className="pointer-events-none absolute left-2.5 top-2 h-3.5 w-3.5 text-dq-secondary" />
              <DQInput
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder="搜索便签…"
                className="!py-1.5 !pl-8 text-[12px]"
              />
            </div>

            <div className="max-h-[260px] space-y-1 overflow-y-auto">
              {filtered.length === 0 ? (
                <div className="py-8 text-center text-[12px] text-dq-secondary">暂无便签</div>
              ) : (
                filtered.slice(0, 20).map((n) => (
                  <button
                    key={n.id}
                    type="button"
                    onClick={() => {
                      openFloating(n.id)
                      setOpen(false)
                    }}
                    className="block w-full rounded-[8px] px-2.5 py-2 text-left transition-colors hover:bg-dq-hover cursor-pointer"
                  >
                    <div className="flex items-center justify-between gap-2">
                      <span className="truncate text-[12.5px] font-medium text-dq-ink">
                        {quickNoteDisplayTitle(n)}
                      </span>
                      <span className="dq-tabular shrink-0 text-[10.5px] text-dq-secondary">
                        {n.dayKey}
                      </span>
                    </div>
                    <div className="mt-0.5 truncate text-[11px] text-dq-secondary">
                      {quickNotePreview(n)}
                    </div>
                  </button>
                ))
              )}
            </div>

            <div className="flex items-center justify-between border-t border-dq-line pt-2">
              <DQIconButton
                onClick={() => {
                  setOpen(false)
                  setRoute({ kind: 'notes' })
                }}
              >
                <ExternalLink className="h-3 w-3" />
                <span>打开便签页</span>
              </DQIconButton>
              <DQIconButton
                active
                onClick={() => {
                  setOpen(false)
                  openAgentPrompt({ scope: 'all' })
                }}
              >
                <Sparkles className="h-3 w-3" />
                <span>问外部 Agent</span>
              </DQIconButton>
            </div>
          </div>
        </>
      )}
    </div>
  )
}
