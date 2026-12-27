import { NoteIcon } from '@/components/dq/NavigationIcons'
import { useEffect, useMemo, useRef, useState } from 'react'
import { ExternalLink, Pin, Plus, Search, Sparkles, X } from 'lucide-react'
import { DQButton, DQIconButton, DQInput } from '@/components/dq'
import { AnchoredPopover } from '@/components/dq/AnchoredPopover'
import { quickNoteDisplayTitle, quickNotePreview, type QuickNote } from '@/lib/libraryTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuickNotesStore } from '@/stores/useQuickNotesStore'

export function QuickNoteEntryButton() {
  const t = useT()
  const notes = useQuickNotesStore((s) => s.notes)
  const todayKey = useQuickNotesStore((s) => s.todayKey)
  const floatingWindows = useQuickNotesStore((s) => s.floatingWindows)
  const load = useQuickNotesStore((s) => s.load)
  const createNote = useQuickNotesStore((s) => s.createNote)
  const togglePinned = useQuickNotesStore((s) => s.togglePinned)
  const openFloating = useQuickNotesStore((s) => s.openFloating)
  const openAgentPrompt = useQuickNotesStore((s) => s.openAgentPrompt)
  const setRoute = useAppStore((s) => s.setRoute)

  const anchor = useRef<HTMLDivElement>(null)
  const [open, setOpen] = useState(false)
  const [query, setQuery] = useState('')

  useEffect(() => {
    if (!open) return
    void load()
  }, [open, load])

  const openNoteIds = useMemo(() => new Set(floatingWindows.map((w) => w.noteId)), [floatingWindows])

  const { pinnedNotes, dayGroups } = useMemo(() => {
    const q = query.trim().toLowerCase()
    const filtered = notes.filter((n) => {
      if (!q) return true
      return (
        n.title.toLowerCase().includes(q) ||
        n.content.toLowerCase().includes(q) ||
        n.dayKey.includes(q)
      )
    })
    const pinned: QuickNote[] = []
    const map = new Map<string, QuickNote[]>()
    for (const n of filtered) {
      if (n.pinned) {
        pinned.push(n)
        continue
      }
      const list = map.get(n.dayKey) ?? []
      list.push(n)
      map.set(n.dayKey, list)
    }
    pinned.sort((a, b) => b.updatedAt.localeCompare(a.updatedAt))
    return {
      pinnedNotes: pinned,
      dayGroups: [...map.entries()].sort((a, b) => b[0].localeCompare(a[0])),
    }
  }, [notes, query])

  return (
    <div ref={anchor} className="relative">
      <DQButton
        aria-expanded={open}
        onClick={() => setOpen((v) => !v)}
        title={t('打开或新建独立便签窗口（不切换当前页面）', 'Open or create a floating note without leaving this page')}
      >
        <NoteIcon className="h-3.5 w-3.5" />
        <span className="hidden md:inline">{t('便签', 'Notes')}</span>
        {floatingWindows.length > 0 && <span className="h-[6px] w-[6px] rounded-full bg-dq-accent" />}
      </DQButton>

      <AnchoredPopover
        open={open}
        anchorRef={anchor}
        onClose={() => setOpen(false)}
        align="right"
        className="max-h-[calc(100dvh-24px)] w-[340px] max-w-[calc(100vw-24px)] overflow-y-auto space-y-2.5 rounded-[12px] border border-dq-line bg-dq-surface p-3 shadow-2xl"
      >
            <div className="flex items-center gap-2">
              <span className="text-[13.5px] font-semibold text-dq-ink">快捷便签</span>
              <span className="dq-tabular text-[11px] font-medium text-dq-secondary">{notes.length}</span>
              <span className="flex-1" />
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
              <DQIconButton
                onClick={() => {
                  setOpen(false)
                  setRoute({ kind: 'notes' })
                }}
                title="切换到便签管理页"
              >
                <ExternalLink className="h-3.5 w-3.5" />
              </DQIconButton>
            </div>

            <div className="relative">
              <Search className="pointer-events-none absolute left-2.5 top-2 h-3.5 w-3.5 text-dq-secondary" />
              <DQInput
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder="搜索便签标题、内容或日期"
                className="!py-1.5 !pl-8 !pr-7 text-[12px]"
              />
              {query && (
                <button
                  type="button"
                  onClick={() => setQuery('')}
                  className="absolute right-2 top-2 text-dq-secondary hover:text-dq-ink cursor-pointer"
                >
                  <X className="h-3.5 w-3.5" />
                </button>
              )}
            </div>

            <div className="max-h-[300px] space-y-2 overflow-y-auto">
              {pinnedNotes.length === 0 && dayGroups.length === 0 ? (
                <div className="py-8 text-center text-[12px] text-dq-secondary">
                  {query.trim() ? '没有匹配的便签' : '还没有便签'}
                </div>
              ) : (() => {
                const renderItem = (n: QuickNote) => {
                  const isOpen = openNoteIds.has(n.id)
                  const isPinned = Boolean(n.pinned)
                  return (
                    <div
                      key={n.id}
                      onClick={() => {
                        openFloating(n.id)
                        setOpen(false)
                      }}
                      className={`group flex items-start gap-2 rounded-[8px] px-2.5 py-2 transition-colors cursor-pointer ${
                        isOpen ? 'bg-dq-soft/60' : 'hover:bg-dq-hover'
                      }`}
                    >
                      <div className="min-w-0 flex-1">
                        <div className="flex items-center gap-1.5">
                          <span className="truncate text-[12.5px] font-medium text-dq-ink">
                            {quickNoteDisplayTitle(n)}
                          </span>
                          {isOpen && (
                            <span className="shrink-0 rounded-full bg-dq-soft px-1.5 py-[1px] text-[9.5px] font-medium text-dq-accent">
                              已打开
                            </span>
                          )}
                        </div>
                        <div className="mt-0.5 truncate text-[11px] text-dq-secondary">
                          {quickNotePreview(n)}
                        </div>
                      </div>
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation()
                          void togglePinned(n.id)
                        }}
                        title={isPinned ? '取消置顶' : '置顶此便签'}
                        className={`shrink-0 rounded p-1 transition-all cursor-pointer ${
                          isPinned
                            ? 'text-dq-accent opacity-100'
                            : 'text-dq-secondary opacity-0 group-hover:opacity-100 hover:bg-dq-hover hover:text-dq-accent'
                        }`}
                      >
                        <Pin className={`h-3 w-3 ${isPinned ? 'fill-current' : ''}`} />
                      </button>
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation()
                          setOpen(false)
                          openAgentPrompt({ scope: 'single', noteId: n.id })
                        }}
                        title="用这条便签向外部 Agent 提问"
                        className="shrink-0 rounded p-1 text-dq-secondary opacity-70 hover:bg-dq-hover hover:text-dq-accent hover:opacity-100 cursor-pointer"
                      >
                        <Sparkles className="h-3 w-3" />
                      </button>
                    </div>
                  )
                }
                return (
                  <>
                    {pinnedNotes.length > 0 && (
                      <div className="space-y-1">
                        <div className="flex items-center gap-1 px-1 text-[10.5px] font-semibold text-dq-accent">
                          <Pin className="h-2.5 w-2.5 fill-current" />
                          <span>置顶</span>
                          <span className="dq-tabular text-dq-secondary opacity-75">{pinnedNotes.length}</span>
                        </div>
                        {pinnedNotes.map(renderItem)}
                      </div>
                    )}
                    {dayGroups.map(([dk, items]) => (
                      <div key={dk} className="space-y-1">
                        <div className="flex items-center gap-1.5 px-1 text-[10.5px] font-semibold text-dq-secondary">
                          <span>{dk === todayKey ? `今天 · ${dk}` : dk}</span>
                          <span className="dq-tabular opacity-75">{items.length}</span>
                        </div>
                        {items.map(renderItem)}
                      </div>
                    ))}
                  </>
                )
              })()}
            </div>
      </AnchoredPopover>
    </div>
  )
}
