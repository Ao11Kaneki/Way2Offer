import { NoteIcon } from '@/components/dq/NavigationIcons'
import { useEffect, useMemo, useRef, useState } from 'react'
import {
  CheckSquare,
  ChevronLeft,
  ExternalLink,
  Plus,
  Search,
  Sparkles,
  Square,
  Trash2,
  X,
} from 'lucide-react'
import { DQButton, DQIconButton, EmptyState } from '@/components/dq'
import { quickNoteDisplayTitle, quickNotePreview, type QuickNote } from '@/lib/libraryTypes'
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
  const todayCount = useQuickNotesStore((s) => s.todayCount)
  const floatingWindows = useQuickNotesStore((s) => s.floatingWindows)
  const load = useQuickNotesStore((s) => s.load)
  const createNote = useQuickNotesStore((s) => s.createNote)
  const updateNote = useQuickNotesStore((s) => s.updateNoteLocalAndSave)
  const retrySaveNote = useQuickNotesStore((s) => s.retrySaveNote)
  const saveStatus = useQuickNotesStore((s) => s.saveStatus)
  const deleteNote = useQuickNotesStore((s) => s.deleteNote)
  const batchDelete = useQuickNotesStore((s) => s.batchDelete)
  const openFloating = useQuickNotesStore((s) => s.openFloating)
  const openAgentPrompt = useQuickNotesStore((s) => s.openAgentPrompt)

  const [search, setSearch] = useState('')
  const [filterDay, setFilterDay] = useState('')
  const [editingOnMobile, setEditingOnMobile] = useState(false)
  const [selectedId, setSelectedId] = useState<string | null>(null)
  const [checkedIds, setCheckedIds] = useState<string[]>([])
  const bodyRef = useRef<HTMLTextAreaElement>(null)

  useEffect(() => {
    void load()
  }, [load])

  const allDayKeys = useMemo(
    () => Array.from(new Set(notes.map((n) => n.dayKey))).sort((a, b) => b.localeCompare(a)),
    [notes],
  )

  const filteredNotes = useMemo(() => {
    const q = search.trim().toLowerCase()
    return notes.filter((n) => {
      if (filterDay && n.dayKey !== filterDay) return false
      if (!q) return true
      return (
        n.title.toLowerCase().includes(q) ||
        n.content.toLowerCase().includes(q) ||
        n.dayKey.includes(q)
      )
    })
  }, [notes, search, filterDay])

  const dayGroups = useMemo(() => {
    const map = new Map<string, QuickNote[]>()
    for (const n of filteredNotes) {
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
    notes.find((n) => n.id === selectedId) ?? filteredNotes[0] ?? null
  const showEditor = editingOnMobile && activeNote != null

  const toggleCheck = (id: string) => {
    setCheckedIds((prev) => (prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id]))
  }

  const handleCreate = async (dayKey?: string) => {
    const created = await createNote({ dayKey })
    if (created) {
      setSearch('')
      if (filterDay !== created.dayKey) setFilterDay('')
      setSelectedId(created.id)
      setEditingOnMobile(true)
    }
  }

  const isFloatingOpen = (id: string) => floatingWindows.some((w) => w.noteId === id)

  return (
    <div className="flex h-full flex-col overflow-hidden bg-dq-canvas">
      {/* Header Bar matching QuickNotesView.swift */}
      <div className="flex flex-wrap items-center justify-between gap-2.5 border-b border-dq-line bg-dq-canvas px-[22px] pt-[14px] pb-[12px]">
        <div className="flex flex-wrap items-center gap-3">
          <div className="flex items-baseline gap-2">
            <h1 className="text-[16px] font-semibold tracking-[-0.4px] text-dq-ink">便签</h1>
            <span className="dq-tabular text-[11.5px] text-dq-secondary">
              共 {notes.length} 条 · 今日 {todayCount} 条
            </span>
          </div>

          <div className="flex h-[30px] w-[200px] lg:w-[260px] items-center gap-1.5 rounded-[8px] border border-dq-line bg-dq-surface px-2.5 focus-within:border-dq-accent">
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

          {allDayKeys.length > 0 && (
            <select
              value={filterDay}
              onChange={(e) => {
                setSelectedId(null)
                setEditingOnMobile(false)
                setFilterDay(e.target.value)
              }}
              className="h-[30px] w-[148px] rounded-[8px] border border-dq-line bg-dq-surface px-2 text-[12px] text-dq-ink outline-none"
            >
              <option value="">全部日期</option>
              {allDayKeys.map((dk) => (
                <option key={dk} value={dk}>
                  {formatDayGroupTitle(dk, todayKey)}
                </option>
              ))}
            </select>
          )}
        </div>

        <div className="flex items-center gap-2">
          <DQButton
            icon={<Sparkles className="h-3.5 w-3.5 text-dq-accent" />}
            onClick={() =>
              openAgentPrompt(
                checkedIds.length > 0
                  ? { scope: 'selected', selectedIds: checkedIds }
                  : filterDay
                    ? { scope: 'day', dayKey: filterDay }
                    : { scope: 'all' },
              )
            }
          >
            问外部 Agent{checkedIds.length > 0 ? ` (${checkedIds.length})` : ''}
          </DQButton>
          <DQButton
            prominent
            icon={<Plus className="h-3.5 w-3.5" />}
            onClick={() => void handleCreate(filterDay || undefined)}
          >
            新建便签
          </DQButton>
        </div>
      </div>

      {/* Conditional Batch Selection Banner */}
      {checkedIds.length > 0 && (
        <div className="flex flex-wrap items-center justify-between gap-2 border-b border-dq-line bg-[color-mix(in_srgb,var(--dq-soft)_55%,transparent)] px-[22px] py-2 text-[12px]">
          <span className="font-semibold text-dq-accent">已勾选 {checkedIds.length} 条便签</span>
          <div className="flex flex-wrap items-center gap-1.5">
            <DQIconButton onClick={() => setCheckedIds(filteredNotes.map((n) => n.id))}>
              全选当前列表
            </DQIconButton>
            <DQIconButton onClick={() => setCheckedIds([])}>清空勾选</DQIconButton>
            <DQButton
              prominent
              icon={<Sparkles className="h-3.5 w-3.5" />}
              onClick={() => openAgentPrompt({ scope: 'selected', selectedIds: checkedIds })}
              className="!py-1 !text-[12px]"
            >
              用已勾选问 Agent
            </DQButton>
            <DQButton
              destructive
              icon={<Trash2 className="h-3.5 w-3.5" />}
              onClick={async () => {
                const ids = [...checkedIds]
                setCheckedIds([])
                await batchDelete(ids)
              }}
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
            {dayGroups.length === 0 ? (
              <div className="py-12 text-center text-[12.5px] text-dq-secondary">
                {search || filterDay ? '没有匹配的便签' : '暂无便签，点击「新建便签」随时记下灵感'}
              </div>
            ) : (
              dayGroups.map((grp) => (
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

                  {grp.notes.map((n) => {
                    const selected = activeNote?.id === n.id
                    const checked = checkedIds.includes(n.id)
                    const floating = isFloatingOpen(n.id)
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
                              {formatTimeHM(n.updatedAt)}
                            </span>
                          </div>
                          <div className="line-clamp-2 text-[11.5px] leading-snug text-dq-secondary">
                            {quickNotePreview(n)}
                          </div>
                        </div>
                        <button
                          type="button"
                          onClick={(e) => {
                            e.stopPropagation()
                            openFloating(n.id)
                          }}
                          title={floating ? '前置悬浮便签窗口' : '在独立悬浮窗中打开'}
                          className={`mt-0.5 shrink-0 rounded p-1 transition-colors cursor-pointer ${
                            floating
                              ? 'text-dq-accent'
                              : 'text-dq-secondary hover:text-dq-accent'
                          }`}
                        >
                          <ExternalLink className="h-3 w-3" />
                        </button>
                      </div>
                    )
                  })}
                </div>
              ))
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
                  <input
                    type="date"
                    value={activeNote.dayKey}
                    onChange={(e) => {
                      if (e.target.value) updateNote(activeNote.id, { dayKey: e.target.value })
                    }}
                    className="dq-tabular rounded-[8px] border border-dq-line bg-dq-canvas px-2.5 py-1 text-[12px] text-dq-ink outline-none focus:border-dq-accent"
                  />
                </div>
                <div className="flex items-center gap-1.5">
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
                    onClick={async () => {
                      const id = activeNote.id
                      setEditingOnMobile(false)
                      setSelectedId(null)
                      await deleteNote(id)
                    }}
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
                    bodyRef.current?.focus()
                  }
                }}
                placeholder="无标题便签"
                className="bg-transparent px-[22px] pt-[18px] pb-[10px] text-[20px] font-semibold text-dq-ink outline-none placeholder:text-dq-secondary/50"
              />
              <div className="mx-[22px] h-px bg-dq-line" />
              <textarea
                ref={bodyRef}
                value={activeNote.content}
                onChange={(e) => {
                  setSelectedId(activeNote.id)
                  updateNote(activeNote.id, { content: e.target.value })
                }}
                placeholder="写下你的学习想法、面试复盘问题或待查知识点…"
                className="min-h-0 flex-1 resize-none bg-transparent px-[22px] py-3.5 text-[14px] leading-[1.7] text-dq-ink outline-none placeholder:text-dq-secondary/45"
              />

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
    </div>
  )
}
