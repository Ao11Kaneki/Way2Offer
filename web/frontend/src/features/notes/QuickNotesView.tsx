import { NoteIcon } from '@/components/dq/NavigationIcons'
import { useEffect, useMemo, useRef, useState } from 'react'
import {
  Calendar,
  CheckSquare,
  ChevronLeft,
  Code2,
  ExternalLink,
  Pin,
  Plus,
  Search,
  Sparkles,
  Square,
  Trash2,
  X,
} from 'lucide-react'
import { DQButton, DQDialog, DQIconButton, EmptyState } from '@/components/dq'
import { MarkdownRenderer } from '@/features/library/MarkdownRenderer'
import { quickNoteDisplayTitle, quickNotePreview, type QuickNote } from '@/lib/libraryTypes'
import { handleMarkdownTabKey, insertCodeFenceAtCursor, shouldEnterMarkdownEdit } from '@/lib/markdownEditorUtils'
import { addDaysLocal, formatLocalDayKey, parseLocalDayKey } from '@/lib/quotaTypes'
import { useQuickNotesStore } from '@/stores/useQuickNotesStore'

function formatDayGroupTitle(dayKey: string, todayKey: string): string {
  if (dayKey === todayKey) return `今天 · ${dayKey}`
  if (todayKey && dayKey === addDaysLocal(todayKey, -1)) return `昨天 · ${dayKey}`
  const d = parseLocalDayKey(dayKey)
  const wk = d.toLocaleDateString('zh-CN', { weekday: 'short' })
  return `${dayKey} ${wk}`
}

function formatTimeHM(iso: string): string {
  const d = new Date(iso)
  if (Number.isNaN(d.getTime())) return ''
  return d.toLocaleTimeString('zh-CN', { hour: '2-digit', minute: '2-digit', hour12: false })
}

function formatShortDateTime(iso: string): string {
  const d = new Date(iso)
  if (Number.isNaN(d.getTime())) return ''
  return d.toLocaleString('zh-CN', { month: 'numeric', day: 'numeric', hour: '2-digit', minute: '2-digit', hour12: false })
}

export function QuickNotesView() {
  const notes = useQuickNotesStore((s) => s.notes)
  const todayKey = useQuickNotesStore((s) => s.todayKey) || formatLocalDayKey(new Date())
  const floatingWindows = useQuickNotesStore((s) => s.floatingWindows)
  const load = useQuickNotesStore((s) => s.load)
  const createNote = useQuickNotesStore((s) => s.createNote)
  const updateNote = useQuickNotesStore((s) => s.updateNoteLocalAndSave)
  const togglePinned = useQuickNotesStore((s) => s.togglePinned)
  const retrySaveNote = useQuickNotesStore((s) => s.retrySaveNote)
  const saveStatus = useQuickNotesStore((s) => s.saveStatus)
  const deleteNote = useQuickNotesStore((s) => s.deleteNote)
  const batchDelete = useQuickNotesStore((s) => s.batchDelete)
  const openFloating = useQuickNotesStore((s) => s.openFloating)
  const openAgentPrompt = useQuickNotesStore((s) => s.openAgentPrompt)

  const [search, setSearch] = useState('')
  const [editingOnMobile, setEditingOnMobile] = useState(false)
  const [selectedId, setSelectedId] = useState<string | null>(null)
  const [checkedIds, setCheckedIds] = useState<string[]>([])
  const [isEditingBody, setIsEditingBody] = useState(false)
  const [confirmDelete, setConfirmDelete] = useState<{ mode: 'single'; note: QuickNote } | { mode: 'batch'; ids: string[] } | null>(null)
  const bodyRef = useRef<HTMLTextAreaElement>(null)
  const prevActiveNoteIdRef = useRef<string | null>(null)

  const liveNoteIds = useMemo(() => new Set(notes.map((n) => n.id)), [notes])
  const validCheckedIds = useMemo(() => checkedIds.filter((id) => liveNoteIds.has(id)), [checkedIds, liveNoteIds])

  useEffect(() => {
    void load()
  }, [load])

  const filteredNotes = useMemo(() => {
    const q = search.trim().toLowerCase()
    return notes.filter((n) => {
      if (!q) return true
      return (
        n.title.toLowerCase().includes(q) ||
        n.content.toLowerCase().includes(q) ||
        n.dayKey.includes(q)
      )
    })
  }, [notes, search])

  const pinnedNotes = useMemo(
    () =>
      filteredNotes
        .filter((n) => Boolean(n.pinned))
        .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt)),
    [filteredNotes],
  )

  const dayGroups = useMemo(() => {
    const map = new Map<string, QuickNote[]>()
    for (const n of filteredNotes) {
      if (n.pinned) continue
      const list = map.get(n.dayKey) ?? []
      list.push(n)
      map.set(n.dayKey, list)
    }
    return Array.from(map.entries())
      .sort(([a], [b]) => b.localeCompare(a))
      .map(([dayKey, list]) => ({
        dayKey,
        notes: list.sort((a, b) => b.updatedAt.localeCompare(a.updatedAt)),
      }))
  }, [filteredNotes])

  const activeNote =
    notes.find((n) => n.id === selectedId) ?? pinnedNotes[0] ?? dayGroups[0]?.notes[0] ?? filteredNotes[0] ?? null
  const activeNoteId = activeNote?.id ?? null
  const activeNoteHasContent = Boolean(activeNote?.content.trim())
  const showEditor = editingOnMobile && activeNote != null

  useEffect(() => {
    if (activeNoteId !== prevActiveNoteIdRef.current) {
      prevActiveNoteIdRef.current = activeNoteId
      setIsEditingBody(!activeNoteHasContent)
    }
  }, [activeNoteId, activeNoteHasContent])

  const toggleCheck = (id: string) => {
    setCheckedIds((prev) => (prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id]))
  }

  const handleCreate = async (dayKey?: string) => {
    const created = await createNote({ dayKey })
    if (created) {
      setSearch('')
      setSelectedId(created.id)
      setIsEditingBody(true)
      setEditingOnMobile(true)
    }
  }

  const isFloatingOpen = (id: string) => floatingWindows.some((w) => w.noteId === id)

  return (
    <div className="flex h-full flex-col overflow-hidden bg-dq-canvas">
      {/* Header Bar matching QuickNotesView.swift */}
      <div className="flex flex-wrap items-center justify-between gap-2.5 border-b border-dq-line bg-dq-canvas px-3 pt-[14px] pb-[12px] sm:px-[22px]">
        <div className="flex flex-wrap items-center gap-2.5 sm:gap-3 min-w-0 flex-1">
          <h1 className="shrink-0 text-[16px] font-semibold tracking-[-0.4px] text-dq-ink">便签</h1>

          <div className="flex h-[30px] min-w-[150px] flex-1 sm:flex-none sm:w-[200px] lg:w-[260px] items-center gap-1.5 rounded-[8px] border border-dq-line bg-dq-surface px-2.5 focus-within:border-dq-accent">
            <Search className="h-3.5 w-3.5 shrink-0 text-dq-secondary" />
            <input
              value={search}
              onChange={(e) => {
                setSelectedId(null)
                setEditingOnMobile(false)
                setSearch(e.target.value)
              }}
              placeholder="搜索标题、内容或日期"
              className="w-full bg-transparent text-[12px] text-dq-ink outline-none"
            />
            {search && (
              <button type="button" onClick={() => setSearch('')} className="text-dq-secondary hover:text-dq-ink cursor-pointer">
                <X className="h-3 w-3" />
              </button>
            )}
          </div>
        </div>

        <div className="flex shrink-0 items-center gap-2">
          <DQButton
            icon={<Sparkles className="h-3.5 w-3.5 text-dq-accent" />}
            onClick={() =>
              openAgentPrompt(
                validCheckedIds.length > 0
                  ? { scope: 'selected', selectedIds: validCheckedIds }
                  : { scope: 'all' },
              )
            }
          >
            问外部 Agent{validCheckedIds.length > 0 ? ` (${validCheckedIds.length})` : ''}
          </DQButton>
          <DQButton
            prominent
            icon={<Plus className="h-3.5 w-3.5" />}
            onClick={() => void handleCreate()}
          >
            新建便签
          </DQButton>
        </div>
      </div>

      {/* Conditional Batch Selection Banner */}
      {validCheckedIds.length > 0 && (
        <div className="flex flex-wrap items-center justify-between gap-2 border-b border-dq-line bg-[color-mix(in_srgb,var(--dq-soft)_55%,transparent)] px-3 py-2 text-[12px] sm:px-[22px]">
          <span className="font-semibold text-dq-accent">已勾选 {validCheckedIds.length} 条便签</span>
          <div className="flex flex-wrap items-center gap-1.5">
            <DQIconButton onClick={() => setCheckedIds(filteredNotes.map((n) => n.id))}>
              全选当前列表
            </DQIconButton>
            <DQIconButton onClick={() => setCheckedIds([])}>清空勾选</DQIconButton>
            <DQButton
              icon={<Sparkles className="h-3.5 w-3.5 text-dq-accent" />}
              onClick={() => openAgentPrompt({ scope: 'selected', selectedIds: validCheckedIds })}
              className="!py-1 !text-[12px]"
            >
              用已勾选问 Agent
            </DQButton>
            <DQButton
              destructive
              icon={<Trash2 className="h-3.5 w-3.5" />}
              onClick={() => setConfirmDelete({ mode: 'batch', ids: [...validCheckedIds] })}
              className="!py-1 !text-[12px]"
            >
              批量删除
            </DQButton>
          </div>
        </div>
      )}

      {/* Two-Column Body: Full EmptyState when no notes, else 310px Left Day-Grouped List + Right Editor */}
      {notes.length === 0 ? (
        <div className="flex min-h-0 flex-1 items-center justify-center">
          <EmptyState
            icon={<NoteIcon className="h-[22px] w-[22px] stroke-[1.6]" />}
            title="随时记录碎片思考"
            subtitle=""
            button="新建第一条便签"
            onAction={() => void handleCreate()}
          />
        </div>
      ) : (
      <div className="flex min-h-0 flex-1 overflow-hidden">
        {/* Left List Column */}
        <div className={`${showEditor ? 'hidden' : 'flex'} w-full shrink-0 flex-col border-r border-dq-line bg-dq-surface/45 md:flex md:w-[310px]`}>
          <div className="min-h-0 flex-1 overflow-y-auto p-2.5 space-y-3">
            {pinnedNotes.length === 0 && dayGroups.length === 0 ? (
              <div className="py-12 text-center text-[12.5px] text-dq-secondary">
                {search ? '没有匹配的便签' : '暂无便签，点击「新建便签」随时记下灵感'}
              </div>
            ) : (
              <>
                {(() => {
                  const renderNoteCard = (n: QuickNote, showDate: boolean) => {
                    const selected = activeNote?.id === n.id
                    const checked = checkedIds.includes(n.id)
                    const floating = isFloatingOpen(n.id)
                    const isPinned = Boolean(n.pinned)
                    const timeLabel = showDate
                      ? n.dayKey.length >= 10 ? n.dayKey.slice(5) : n.dayKey
                      : formatTimeHM(n.updatedAt)
                    return (
                      <div
                        key={n.id}
                        onClick={() => {
                          setSelectedId(n.id)
                          setEditingOnMobile(true)
                        }}
                        className={[
                          'group flex items-start gap-2 rounded-[9px] border px-2.5 py-2 transition-colors cursor-pointer',
                          selected
                            ? 'border-[color-mix(in_srgb,var(--dq-accent)_40%,transparent)] bg-dq-soft'
                            : 'border-transparent bg-dq-surface hover:border-dq-line hover:bg-dq-hover/50',
                        ].join(' ')}
                      >
                        <button
                          type="button"
                          onClick={(e) => {
                            e.stopPropagation()
                            toggleCheck(n.id)
                          }}
                          className="mt-0.5 shrink-0 text-dq-secondary hover:text-dq-accent cursor-pointer"
                        >
                          {checked ? (
                            <CheckSquare className="h-3.5 w-3.5 text-dq-accent" />
                          ) : (
                            <Square className="h-3.5 w-3.5" />
                          )}
                        </button>
                        <div className="min-w-0 flex-1 space-y-0.5">
                          <div className="flex items-center justify-between gap-1.5">
                            <span className="truncate text-[13px] font-medium text-dq-ink">
                              {quickNoteDisplayTitle(n)}
                            </span>
                            <span className="dq-tabular shrink-0 text-[10.5px] text-dq-secondary">
                              {timeLabel}
                            </span>
                          </div>
                          <div className="line-clamp-2 text-[11.5px] leading-snug text-dq-secondary">
                            {quickNotePreview(n)}
                          </div>
                        </div>
                        <div className="mt-0.5 flex shrink-0 items-center gap-0.5">
                          <button
                            type="button"
                            onClick={(e) => {
                              e.stopPropagation()
                              void togglePinned(n.id)
                            }}
                            title={isPinned ? '取消置顶' : '置顶此便签'}
                            className={`rounded p-1 transition-all cursor-pointer ${
                              isPinned
                                ? 'text-dq-accent opacity-100'
                                : 'text-dq-secondary opacity-0 group-hover:opacity-100 hover:text-dq-accent'
                            }`}
                          >
                            <Pin className={`h-3 w-3 ${isPinned ? 'fill-current' : ''}`} />
                          </button>
                          <button
                            type="button"
                            onClick={(e) => {
                              e.stopPropagation()
                              openFloating(n.id)
                            }}
                            title={floating ? '前置悬浮便签窗口' : '在独立悬浮窗中打开'}
                            className={`rounded p-1 transition-colors cursor-pointer ${
                              floating
                                ? 'text-dq-accent'
                                : 'text-dq-secondary hover:text-dq-accent'
                            }`}
                          >
                            <ExternalLink className="h-3 w-3" />
                          </button>
                        </div>
                      </div>
                    )
                  }
                  return (
                    <>
                      {pinnedNotes.length > 0 && (
                        <div className="space-y-1">
                          <div className="flex items-center gap-1.5 px-1.5 py-0.5 text-[11px] font-semibold text-dq-accent">
                            <Pin className="h-3 w-3 fill-current" />
                            <span>置顶</span>
                            <span className="dq-tabular text-dq-secondary opacity-75">{pinnedNotes.length}</span>
                          </div>
                          {pinnedNotes.map((n) => renderNoteCard(n, true))}
                        </div>
                      )}
                      {dayGroups.map((grp) => (
                        <div key={grp.dayKey} className="space-y-1">
                          <div className="flex items-center justify-between px-1.5 py-0.5 text-[11px] font-semibold text-dq-secondary">
                            <div className="flex items-center gap-1.5">
                              <span>{formatDayGroupTitle(grp.dayKey, todayKey)}</span>
                              <span className="dq-tabular opacity-75">{grp.notes.length}</span>
                            </div>
                            <div className="flex items-center gap-0.5">
                              <button
                                type="button"
                                onClick={() => openAgentPrompt({ scope: 'day', dayKey: grp.dayKey })}
                                title="用这一天的便签问 Agent"
                                className="rounded p-1 hover:bg-dq-hover hover:text-dq-accent cursor-pointer"
                              >
                                <Sparkles className="h-3 w-3" />
                              </button>
                              <button
                                type="button"
                                onClick={() => void handleCreate(grp.dayKey)}
                                title="在这一天新建便签"
                                className="rounded p-1 hover:bg-dq-hover hover:text-dq-accent cursor-pointer"
                              >
                                <Plus className="h-3 w-3" />
                              </button>
                            </div>
                          </div>
                          {grp.notes.map((n) => renderNoteCard(n, false))}
                        </div>
                      ))}
                    </>
                  )
                })()}
              </>
            )}
          </div>
        </div>

        {/* Right Editor Column */}
        <div className={`${showEditor ? 'flex' : 'hidden'} min-w-0 flex-1 flex-col bg-dq-canvas md:flex`}>
          {activeNote ? (
            <>
              {/* Editor Toolbar */}
              <div className="flex flex-wrap items-center justify-between gap-2 border-b border-dq-line bg-dq-surface/60 px-5 py-2.5">
                <div className="flex items-center gap-2">
                  <DQIconButton className="md:hidden" onClick={() => setEditingOnMobile(false)}>
                    <ChevronLeft className="h-4 w-4" />列表
                  </DQIconButton>
                  <span className="dq-tabular inline-flex items-center gap-1.5 rounded-full bg-dq-track/70 px-2.5 py-1 text-[12px] font-medium text-dq-secondary">
                    <Calendar className="h-3 w-3 shrink-0" />
                    {formatDayGroupTitle(activeNote.dayKey, todayKey)}
                  </span>
                </div>
                <div className="flex flex-wrap items-center gap-1.5">
                  <DQButton
                    icon={<Pin className={`h-3.5 w-3.5 ${activeNote.pinned ? 'fill-current text-dq-accent' : ''}`} />}
                    onClick={() => void togglePinned(activeNote.id)}
                    className="!py-1 !text-[12px]"
                  >
                    {activeNote.pinned ? '取消置顶' : '置顶'}
                  </DQButton>
                  <DQButton
                    icon={<Code2 className="h-3.5 w-3.5" />}
                    onMouseDown={(e) => e.preventDefault()}
                    onClick={() => {
                      if (!isEditingBody && activeNote.content.trim()) {
                        setIsEditingBody(true)
                        requestAnimationFrame(() => {
                          insertCodeFenceAtCursor(bodyRef.current, activeNote.content, (next) => {
                            setSelectedId(activeNote.id)
                            updateNote(activeNote.id, { content: next })
                          })
                        })
                      } else {
                        insertCodeFenceAtCursor(bodyRef.current, activeNote.content, (next) => {
                          setSelectedId(activeNote.id)
                          updateNote(activeNote.id, { content: next })
                        })
                      }
                    }}
                    className="!py-1 !text-[12px]"
                  >
                    代码块
                  </DQButton>
                  <DQButton
                    icon={<ExternalLink className="h-3.5 w-3.5" />}
                    onClick={() => openFloating(activeNote.id)}
                    className="!py-1 !text-[12px]"
                  >
                    {isFloatingOpen(activeNote.id) ? '前置悬浮窗' : '独立悬浮窗'}
                  </DQButton>
                  <DQButton
                    icon={<Sparkles className="h-3.5 w-3.5 text-dq-accent" />}
                    onClick={() => openAgentPrompt({ scope: 'single', noteId: activeNote.id })}
                    className="!py-1 !text-[12px]"
                  >
                    问 Agent（此条）
                  </DQButton>
                  <DQIconButton
                    onClick={() => setConfirmDelete({ mode: 'single', note: activeNote })}
                    title="删除便签"
                  >
                    <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
                  </DQIconButton>
                </div>
              </div>

              {/* Borderless Title & Plain Body matching QuickNoteEditorViews.swift */}
              <input
                value={activeNote.title}
                onChange={(e) => {
                  setSelectedId(activeNote.id)
                  updateNote(activeNote.id, { title: e.target.value })
                }}
                onKeyDown={(e) => {
                  if (e.key === 'Enter') {
                    e.preventDefault()
                    setIsEditingBody(true)
                    requestAnimationFrame(() => bodyRef.current?.focus())
                  }
                }}
                placeholder="无标题便签"
                className="bg-transparent px-[22px] pt-[18px] pb-[10px] text-[20px] font-semibold text-dq-ink outline-none placeholder:text-dq-secondary/50"
              />
              <div className="mx-[22px] h-px bg-dq-line" />
              {!isEditingBody && activeNote.content.trim() ? (
                <div
                  onClick={(e) => {
                    if (!shouldEnterMarkdownEdit(e)) return
                    setIsEditingBody(true)
                    requestAnimationFrame(() => bodyRef.current?.focus())
                  }}
                  className="min-h-0 flex-1 cursor-text overflow-y-auto px-[22px] py-3.5"
                >
                  <MarkdownRenderer markdown={activeNote.content} compact />
                </div>
              ) : (
                <textarea
                  ref={bodyRef}
                  value={activeNote.content}
                  onChange={(e) => {
                    setSelectedId(activeNote.id)
                    updateNote(activeNote.id, { content: e.target.value })
                  }}
                  onBlur={() => {
                    if (activeNote.content.trim()) setIsEditingBody(false)
                  }}
                  onKeyDown={(e) => {
                    if (
                      handleMarkdownTabKey(e, activeNote.content, (next) => {
                        setSelectedId(activeNote.id)
                        updateNote(activeNote.id, { content: next })
                      })
                    ) {
                      return
                    }
                    if (e.key === 'Escape' && !e.nativeEvent.isComposing && activeNote.content.trim()) {
                      e.preventDefault()
                      e.currentTarget.blur()
                    }
                  }}
                  placeholder="支持 Markdown 语法与 ``` 代码块，随手记录学习想法或待查知识点…"
                  className="min-h-0 flex-1 resize-none bg-transparent px-[22px] py-3.5 text-[14px] leading-[1.7] text-dq-ink outline-none placeholder:text-dq-secondary/45"
                />
              )}

              {/* Footer */}
              <div className="flex items-center justify-between gap-2 border-t border-dq-line bg-dq-surface/45 px-[22px] py-2 text-[11px] text-dq-secondary dq-tabular">
                <div className="flex items-center gap-2 min-w-0">
                  <span className="truncate">
                    创建于 {formatShortDateTime(activeNote.createdAt)} · 更新于{' '}
                    {formatTimeHM(activeNote.updatedAt)}
                  </span>
                  {saveStatus[activeNote.id] === 'saving' && (
                    <span className="shrink-0 text-dq-accent">保存中…</span>
                  )}
                  {saveStatus[activeNote.id] === 'error' && (
                    <button
                      type="button"
                      onClick={() => void retrySaveNote(activeNote.id)}
                      className="shrink-0 text-dq-danger hover:underline cursor-pointer"
                    >
                      保存失败 · 点击重试
                    </button>
                  )}
                </div>
                <span className="shrink-0">{activeNote.content.trim().length} 字</span>
              </div>
            </>
          ) : (
            <div className="flex h-full items-center justify-center">
              <EmptyState
                icon={<NoteIcon className="h-[22px] w-[22px] stroke-[1.6]" />}
                title="随时记录碎片思考"
                subtitle=""
                button="新建便签"
                onAction={() => void handleCreate()}
              />
            </div>
          )}
        </div>
      </div>
      )}

      <DQDialog
        open={confirmDelete !== null}
        title={
          confirmDelete?.mode === 'batch'
            ? `删除已勾选的 ${confirmDelete.ids.length} 条便签？`
            : `删除便签「${confirmDelete ? quickNoteDisplayTitle(confirmDelete.note) : ''}」？`
        }
        onClose={() => setConfirmDelete(null)}
        width={380}
        footer={
          <>
            <DQButton onClick={() => setConfirmDelete(null)}>取消</DQButton>
            <DQButton
              prominent
              destructive
              onClick={async () => {
                const target = confirmDelete
                setConfirmDelete(null)
                if (!target) return
                if (target.mode === 'batch') {
                  setCheckedIds([])
                  await batchDelete(target.ids)
                } else {
                  setCheckedIds((prev) => prev.filter((id) => id !== target.note.id))
                  setEditingOnMobile(false)
                  setSelectedId(null)
                  await deleteNote(target.note.id)
                }
              }}
            >
              确认删除
            </DQButton>
          </>
        }
      >
        <p className="text-[13px] text-dq-secondary">
          删除后无法撤销，对应已打开的悬浮便签窗口也会同步关闭。
        </p>
      </DQDialog>
    </div>
  )
}
