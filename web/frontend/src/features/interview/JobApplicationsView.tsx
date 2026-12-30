import { useEffect, useMemo, useRef, useState } from 'react'
import {
  ArrowDown,
  ArrowLeft,
  ArrowRight,
  ArrowUp,
  BarChart3,
  Briefcase,
  Building2,
  Calendar,
  Check,
  ChevronRight,
  Copy,
  Download,
  ExternalLink,
  EyeOff,
  Filter,
  Flag,
  FolderInput,
  Hash,
  Link2,
  ListChecks,
  MapPin,
  Maximize2,
  Minimize2,
  Palette,
  Pencil,
  Plus,
  RefreshCw,
  RotateCcw,
  Rows3,
  Search,
  Send,
  Settings,
  SlidersHorizontal,
  Table2,
  Tag,
  Text,
  Trash2,
  Type,
  X,
} from 'lucide-react'
import { DQButton, DQCard, DQIconButton } from '@/components/dq'
import { QuickNoteEntryButton } from '@/features/notes/QuickNoteEntryButton'
import { interviewApi } from '@/lib/interviewApi'
import type {
  JobApplication,
  JobBoard,
  JobBoardField,
  JobBoardFieldKind,
  JobBoardFilter,
  JobBoardOption,
  JobBoardRowDensity,
  JobBoardSheet,
  TimelineOutcome,
} from '@/lib/interviewTypes'
import { useAppStore } from '@/stores/useAppStore'
import { useInterviewStore } from '@/stores/useInterviewStore'
import { useLibraryStore } from '@/stores/useLibraryStore'
import { JobApplicationInspector } from './JobApplicationInspector'
import { JobBoardFilterPopover, type JobBoardFilterPopoverState } from './JobBoardFilterPopover'
import {
  formatFilterPillSummary,
  getActiveJobBoardFilters,
  getFilterColumnMeta,
  matchesAllJobBoardFilters,
  sanitizeJobBoardFilter,
} from './jobBoardFilterUtils'
import {
  ColumnRenameModal,
  FeishuDateTimePicker,
  FeishuInlineTextCell,
  FeishuInlineUrlCell,
  FeishuMultiOptionCell,
  FeishuOptionCell,
  FieldEditorModal,
  OptionsManagerModal,
  SheetEditorModal,
} from './JobBoardModals'
import {
  applyInlineDateEdit,
  applyStatusOutcome,
  applyStatusSelection,
  buildSummaryStatusPills,
  deriveStatusIdFromTimeline,
  editableStatusOutcomeContext,
  exportJobBoardCSV,
  formatMultiValues,
  getColorMeta,
  normalizeBoard,
  normalizeExternalUrl,
  orderedColumnKeys,
  parseMultiValues,
  resolveDisplayStatus,
  resolveMultiOptions,
  resolveOption,
  resolveOptionStage,
  resolveSheetId,
  resolveStatusOption,
  resolveTimelineColumnDisplay,
  resolvedLocationOptions,
  statusMenuOptions,
  todayDateKey,
  visibleCustomFields,
} from './jobBoardUtils'

function FieldKindIcon({ kind }: { kind: JobBoardFieldKind }) {
  const cls = 'h-3 w-3 shrink-0 text-dq-secondary/80'
  switch (kind) {
    case 'select':
      return <Tag className={cls} />
    case 'multi_select':
      return <ListChecks className={cls} />
    case 'date':
      return <Calendar className={cls} />
    case 'number':
      return <Hash className={cls} />
    case 'url':
      return <Link2 className={cls} />
    case 'note':
      return <Text className={cls} />
    default:
      return <Type className={cls} />
  }
}

const DEFAULT_COL_TITLES: Record<string, string> = {
  company: '公司 / 部门',
  role: '岗位',
  status: '进度',
  location: '地点',
  channel: '来源',
  appliedDate: '时间',
  url: '投递链接',
  notes: '备注',
}

export function JobApplicationsView() {
  const overview = useInterviewStore((s) => s.overview)
  const loading = useInterviewStore((s) => s.loading)
  const loadInterview = useInterviewStore((s) => s.load)
  const run = useInterviewStore((s) => s.run)
  const setModal = useInterviewStore((s) => s.setModal)
  const libSnapshot = useLibraryStore((s) => s.snapshot)
  const loadLibrary = useLibraryStore((s) => s.load)
  const setLibScope = useLibraryStore((s) => s.setScope)
  const openLibTab = useLibraryStore((s) => s.openTab)
  const setRoute = useAppStore((s) => s.setRoute)

  useEffect(() => {
    if (!overview && !loading) void loadInterview()
    if (!libSnapshot) void loadLibrary()
  }, [overview, loading, loadInterview, libSnapshot, loadLibrary])

  const board = useMemo(() => normalizeBoard(overview?.jobBoard), [overview?.jobBoard])
  const allRecords = board.records ?? []
  const jds = overview?.jobDescriptions ?? []
  const personalInterviews = libSnapshot?.bank.personal_interviews ?? []

  const [activeSheetId, setActiveSheetId] = useState<string | null>(null)
  const [search, setSearch] = useState('')
  const [filterPopover, setFilterPopover] = useState<JobBoardFilterPopoverState | null>(null)
  const [showSummary, setShowSummary] = useState(true)
  const [expandedTable, setExpandedTable] = useState(false)
  const rawSortKey = (board.sortKey ?? '').trim()
  const missingCustomSort =
    rawSortKey.startsWith('cf:') && !board.customFields.some((f) => `cf:${f.id}` === rawSortKey)
  const sortKey = !rawSortKey || missingCustomSort ? 'updated' : rawSortKey
  const sortAsc = missingCustomSort ? false : Boolean(board.sortAscending)
  const [settingsOpen, setSettingsOpen] = useState(false)
  const settingsRef = useRef<HTMLDivElement>(null)
  const [colMenu, setColMenu] = useState<{
    x: number
    y: number
    key: string
    defaultTitle: string
    isCustom: boolean
    customField?: JobBoardField
    canHide?: boolean
    optionsGroup?: 'status' | 'location' | 'channel'
    canMoveLeft?: boolean
    canMoveRight?: boolean
  } | null>(null)
  const colMenuRef = useRef<HTMLDivElement>(null)
  const [rowMenu, setRowMenu] = useState<{ x: number; y: number; item: JobApplication } | null>(null)
  const rowMenuRef = useRef<HTMLDivElement>(null)

  const [selectedId, setSelectedId] = useState<string | null>(null)
  const [showInspector, setShowInspector] = useState(false)
  const [inspectorEditing, setInspectorEditing] = useState(false)
  const [inspectorWidth, setInspectorWidth] = useState(375)
  const [liveWidths, setLiveWidths] = useState<Record<string, number>>({})
  const [checkedIds, setCheckedIds] = useState<Set<string>>(() => new Set())
  const lastCheckedRef = useRef<string | null>(null)

  const [sheetModal, setSheetModal] = useState<{ open: boolean; editing: JobBoardSheet | null }>({
    open: false,
    editing: null,
  })
  const [fieldModal, setFieldModal] = useState<{ open: boolean; editing: JobBoardField | null }>({
    open: false,
    editing: null,
  })
  const [optionsModal, setOptionsModal] = useState<{ open: boolean; group: 'status' | 'location' | 'channel' }>({
    open: false,
    group: 'status',
  })
  const [renameTarget, setRenameTarget] = useState<{ key: string; defaultTitle: string; currentTitle: string } | null>(
    null,
  )

  useEffect(() => {
    if (!settingsOpen && !colMenu && !rowMenu) return
    const onDown = (e: MouseEvent) => {
      if (settingsOpen && settingsRef.current && !settingsRef.current.contains(e.target as Node)) setSettingsOpen(false)
      if (colMenu && colMenuRef.current && !colMenuRef.current.contains(e.target as Node)) setColMenu(null)
      if (rowMenu && rowMenuRef.current && !rowMenuRef.current.contains(e.target as Node)) setRowMenu(null)
    }
    document.addEventListener('mousedown', onDown)
    return () => document.removeEventListener('mousedown', onDown)
  }, [settingsOpen, colMenu, rowMenu])

  const sheetRows = useMemo(
    () => (activeSheetId ? allRecords.filter((r) => resolveSheetId(board, r) === activeSheetId) : allRecords),
    [allRecords, board, activeSheetId],
  )

  const customCols = useMemo(() => visibleCustomFields(board, activeSheetId), [board, activeSheetId])
  const activeFilters = useMemo(
    () => getActiveJobBoardFilters(board, new Set(customCols.map((c) => c.id))),
    [board, customCols],
  )

  const filteredRows = useMemo(() => {
    const q = search.trim().toLowerCase()
    const list = sheetRows.filter((item) => {
      if (!matchesAllJobBoardFilters(board, activeFilters, item)) return false
      if (!q) return true
      const hay = [
        item.company,
        item.role,
        item.department,
        item.location,
        item.channel,
        item.notes,
        item.url,
        ...Object.values(item.customFields ?? {}),
      ]
      return hay.some((v) => (v ?? '').toLowerCase().includes(q))
    })
    const cmpText = (a: string, b: string, numeric = false) => {
      const ca = a.trim()
      const cb = b.trim()
      if (!ca && !cb) return 0
      if (!ca) return 1
      if (!cb) return -1
      if (numeric) {
        const na = Number(ca)
        const nb = Number(cb)
        if (!Number.isNaN(na) && !Number.isNaN(nb)) return sortAsc ? na - nb : nb - na
      }
      const d = ca.localeCompare(cb, 'zh-CN', { numeric: true })
      return sortAsc ? d : -d
    }
    const statusOrder = new Map(board.statusOptions.map((o, i) => [o.id, i]))
    const channelOrder = new Map(board.channelOptions.map((o, i) => [o.id, i]))
    return [...list].sort((a, b) => {
      if (sortKey.startsWith('cf:')) {
        const fid = sortKey.slice(3)
        const field = board.customFields.find((f) => f.id === fid)
        const va = a.customFields?.[fid] ?? ''
        const vb = b.customFields?.[fid] ?? ''
        if (field?.kind === 'select') {
          if (!va && !vb) return 0
          if (!va) return 1
          if (!vb) return -1
          const ord = new Map((field.options ?? []).map((o, i) => [o.id, i]))
          const d = (ord.get(va) ?? 999) - (ord.get(vb) ?? 999)
          return sortAsc ? d : -d
        }
        return cmpText(va, vb, field?.kind === 'number')
      }
      switch (sortKey) {
        case 'appliedDate':
          return cmpText(
            resolveTimelineColumnDisplay(board, a).sortDate,
            resolveTimelineColumnDisplay(board, b).sortDate,
          )
        case 'status': {
          const d =
            (statusOrder.get(resolveStatusOption(board, a.status).id) ?? 999) -
            (statusOrder.get(resolveStatusOption(board, b.status).id) ?? 999)
          return sortAsc ? d : -d
        }
        case 'company':
          return cmpText(a.company || '', b.company || '')
        case 'role':
          return cmpText(a.role || '', b.role || '')
        case 'location':
          return cmpText(a.location || '', b.location || '')
        case 'channel': {
          const va = a.channel ?? ''
          const vb = b.channel ?? ''
          if (!va && !vb) return 0
          if (!va) return 1
          if (!vb) return -1
          const d = (channelOrder.get(va) ?? 999) - (channelOrder.get(vb) ?? 999)
          return d !== 0 ? (sortAsc ? d : -d) : cmpText(va, vb)
        }
        case 'url':
          return cmpText(a.url || '', b.url || '')
        case 'notes':
          return cmpText(a.notes || '', b.notes || '')
        default: {
          const d = (a.updatedAt || '').localeCompare(b.updatedAt || '')
          return sortAsc ? d : -d
        }
      }
    })
  }, [sheetRows, board, activeFilters, search, sortKey, sortAsc])

  const selectedItem = useMemo(() => allRecords.find((r) => r.id === selectedId) ?? null, [allRecords, selectedId])

  const saveBoard = async (next: JobBoard, toast?: string) => {
    await run(() => interviewApi.updateJobBoard(next), toast)
  }

  const saveFilters = (nextFilters: JobBoardFilter[]) => {
    const cleaned = nextFilters.map(sanitizeJobBoardFilter).filter((x): x is JobBoardFilter => x !== null)
    void saveBoard({ ...board, filters: cleaned.length > 0 ? cleaned : undefined })
  }

  const upsertFilter = (flt: JobBoardFilter) => {
    const clean = sanitizeJobBoardFilter(flt)
    if (!clean) return
    const list = [...(board.filters ?? [])]
    const idx = list.findIndex((f) => f.id === clean.id)
    if (idx >= 0) list[idx] = clean
    else list.push(clean)
    saveFilters(list)
  }

  const removeFilter = (id: string) => {
    saveFilters((board.filters ?? []).filter((f) => f.id !== id))
  }

  const removeFiltersForColumn = (colKey: string) => {
    saveFilters((board.filters ?? []).filter((f) => f.column !== colKey))
  }

  const clearAllFilters = () => saveFilters([])

  const isSummaryPillActive = (column: string, values: string[]) => {
    if (!values.length) return false
    return activeFilters.some((f) => {
      if (f.column !== column || f.op !== 'in') return false
      const cur = new Set(f.values ?? [])
      return values.every((v) => cur.has(v))
    })
  }

  const toggleSummaryPillFilter = (column: string, values: string[]) => {
    if (!values.length) return
    const list = [...(board.filters ?? [])]
    const idx = list.findIndex((f) => f.column === column && f.op === 'in')
    if (idx >= 0) {
      const cur = [...(list[idx].values ?? [])]
      const allPresent = values.every((v) => cur.includes(v))
      if (allPresent) {
        const removeSet = new Set(values)
        const next = cur.filter((v) => !removeSet.has(v))
        if (next.length === 0) list.splice(idx, 1)
        else list[idx] = { ...list[idx], values: next }
      } else {
        for (const v of values) {
          if (!cur.includes(v)) cur.push(v)
        }
        list[idx] = { ...list[idx], values: cur }
      }
    } else {
      list.push({
        id: `flt-${Date.now().toString(36).slice(-5)}${Math.random().toString(36).slice(2, 5)}`,
        column,
        op: 'in',
        values,
      })
    }
    saveFilters(list)
  }

  const isStatusSetActive = (values: string[]) => {
    if (!values.length) return false
    const wanted = new Set(values)
    return activeFilters.some((f) => {
      if (f.column !== 'status' || f.op !== 'in') return false
      const cur = f.values ?? []
      return cur.length === wanted.size && cur.every((v) => wanted.has(v))
    })
  }

  const toggleStatusSetFilter = (values: string[]) => {
    if (!values.length) return
    const list = [...(board.filters ?? [])]
    const idx = list.findIndex((f) => f.column === 'status' && f.op === 'in')
    if (isStatusSetActive(values)) {
      if (idx >= 0) list.splice(idx, 1)
    } else if (idx >= 0) {
      list[idx] = { ...list[idx], values }
    } else {
      list.push({
        id: `flt-${Date.now().toString(36).slice(-5)}${Math.random().toString(36).slice(2, 5)}`,
        column: 'status',
        op: 'in',
        values,
      })
    }
    saveFilters(list)
  }

  const setSort = (key: string, asc: boolean) => {
    const isDefault = key === 'updated' && !asc
    void saveBoard({
      ...board,
      sortKey: isDefault ? undefined : key,
      sortAscending: isDefault ? undefined : asc,
    })
  }

  const patchRow = async (item: JobApplication, patch: Partial<JobApplication>, toast?: string) => {
    await run(
      () =>
        interviewApi.updateJobApplication(item.id, {
          sheetId: patch.sheetId ?? item.sheetId ?? resolveSheetId(board, item),
          company: patch.company ?? item.company,
          department: patch.department ?? item.department,
          role: patch.role ?? item.role,
          location: patch.location ?? item.location,
          status: patch.status ?? item.status,
          appliedDate: patch.appliedDate ?? item.appliedDate,
          nextInterviewDate: patch.nextInterviewDate ?? item.nextInterviewDate,
          channel: patch.channel ?? item.channel,
          url: patch.url ?? item.url,
          notes: patch.notes ?? item.notes,
          jdId: patch.jdId ?? item.jdId,
          customFields: patch.customFields ?? item.customFields,
          timeline: patch.timeline !== undefined ? patch.timeline : item.timeline,
        }),
      toast,
    )
  }

  const updateInlineStatus = (item: JobApplication, statusId: string) => {
    const patch = applyStatusSelection(board, item, statusId, todayDateKey())
    void patchRow(item, {
      status: patch.status,
      appliedDate: patch.appliedDate,
      nextInterviewDate: patch.nextInterviewDate,
      timeline: patch.timeline,
    })
  }

  const updateInlineStatusOutcome = (item: JobApplication, outcome: TimelineOutcome) => {
    const patch = applyStatusOutcome(board, item, outcome, todayDateKey())
    if (!patch) return
    void patchRow(item, patch)
  }

  const addOptionToGroup = (group: string, opt: JobBoardOption) => {
    const appendUnique = (arr: JobBoardOption[]) =>
      arr.some((x) => x.id === opt.id || x.label === opt.label) ? arr : [...arr, opt]
    const locOpts = resolvedLocationOptions(board)
    const next: JobBoard = {
      ...board,
      statusOptions: group === 'status' ? appendUnique(board.statusOptions) : board.statusOptions,
      channelOptions: group === 'channel' ? appendUnique(board.channelOptions) : board.channelOptions,
      locationOptions: group === 'location' ? appendUnique(locOpts) : board.locationOptions,
      customFields:
        group !== 'status' && group !== 'channel' && group !== 'location'
          ? board.customFields.map((f) =>
              f.id === group ? { ...f, options: appendUnique(f.options ?? []) } : f,
            )
          : board.customFields,
    }
    void saveBoard(next)
  }

  const deleteSheet = async (target: JobBoardSheet) => {
    if (board.sheets.length <= 1) return
    if (!confirm(`确定删除分表「${target.name}」吗？该表下的投递记录将保留并迁入默认分表。`)) return
    const remaining = board.sheets.filter((s) => s.id !== target.id)
    const fallbackId = remaining[0]?.id ?? ''
    const nextRecords = allRecords.map((r) => (r.sheetId === target.id ? { ...r, sheetId: fallbackId } : r))
    await saveBoard({ ...board, sheets: remaining, records: nextRecords }, `已删除分表「${target.name}」`)
    if (activeSheetId === target.id) setActiveSheetId(null)
  }

  const total = sheetRows.length
  const activeStatuses = buildSummaryStatusPills(board, sheetRows)
  const inProgressIds = board.statusOptions
    .filter((o) => {
      const st = resolveOptionStage(o)
      return st === 'in_progress' || st === 'interview'
    })
    .map((o) => o.id)
  const offerIds = board.statusOptions.filter((o) => resolveOptionStage(o) === 'offer').map((o) => o.id)
  const inProgress = sheetRows.filter((r) => {
    const st = resolveOptionStage(resolveStatusOption(board, r.status))
    return st === 'in_progress' || st === 'interview'
  }).length
  const offers = sheetRows.filter(
    (r) => resolveOptionStage(resolveStatusOption(board, r.status)) === 'offer',
  ).length
  const hasAnyFilter = activeFilters.length > 0 || Boolean(search.trim())
  const activeChannels = board.channelOptions
    .map((opt) => ({
      opt,
      count: sheetRows.filter((r) => (r.channel ?? '') === opt.id || (r.channel ?? '') === opt.label).length,
    }))
    .filter((x) => x.count > 0)

  const currentSheet = board.sheets.find((s) => s.id === activeSheetId) ?? board.sheets[0] ?? null
  const rowDensity: JobBoardRowDensity = board.rowDensity ?? 'normal'
  const customColsById = useMemo(
    () => Object.fromEntries(customCols.map((c) => [c.id, c])),
    [customCols],
  )
  const orderedKeys = useMemo(() => orderedColumnKeys(board, customCols), [board, customCols])
  const filterableColumns = useMemo(
    () =>
      ['company', 'role', ...orderedKeys].map((key) => ({
        key,
        title: getFilterColumnMeta(board, key).title,
      })),
    [board, orderedKeys],
  )

  const defaultColWidth = (key: string): number => {
    if (key.startsWith('cf:')) {
      return customColsById[key.slice(3)]?.kind === 'multi_select' ? 160 : 122
    }
    const map: Record<string, number> = {
      company: 170,
      role: 195,
      status: 120,
      location: 156,
      channel: 104,
      appliedDate: 132,
      url: 136,
      notes: 150,
    }
    return map[key] ?? 122
  }

  const getColWidth = (key: string): number => {
    if (liveWidths[key] !== undefined) return liveWidths[key]
    const saved = board.columnWidths?.[key]
    return saved && saved >= 60 && saved <= 560 ? saved : defaultColWidth(key)
  }

  const startColResize = (key: string, e: React.MouseEvent) => {
    e.preventDefault()
    e.stopPropagation()
    const startX = e.clientX
    const startW = getColWidth(key)
    let latestW = startW
    document.body.style.cursor = 'col-resize'
    document.body.style.userSelect = 'none'
    const onMove = (ev: MouseEvent) => {
      latestW = Math.min(480, Math.max(68, Math.round(startW + (ev.clientX - startX))))
      setLiveWidths((prev) => ({ ...prev, [key]: latestW }))
    }
    const onUp = () => {
      document.removeEventListener('mousemove', onMove)
      document.removeEventListener('mouseup', onUp)
      document.body.style.cursor = ''
      document.body.style.userSelect = ''
      setLiveWidths((prev) => {
        const next = { ...prev }
        delete next[key]
        return next
      })
      if (latestW !== startW) {
        void saveBoard({ ...board, columnWidths: { ...(board.columnWidths ?? {}), [key]: latestW } })
      }
    }
    document.addEventListener('mousemove', onMove)
    document.addEventListener('mouseup', onUp)
  }

  const resetColWidth = (key: string) => {
    if (!board.columnWidths?.[key]) return
    const nextMap = { ...board.columnWidths }
    delete nextMap[key]
    void saveBoard({ ...board, columnWidths: Object.keys(nextMap).length ? nextMap : undefined })
  }

  const startInspectorResize = (e: React.MouseEvent) => {
    e.preventDefault()
    const startX = e.clientX
    const startW = inspectorWidth
    document.body.style.cursor = 'col-resize'
    document.body.style.userSelect = 'none'
    const onMove = (ev: MouseEvent) => {
      setInspectorWidth(Math.min(580, Math.max(300, Math.round(startW - (ev.clientX - startX)))))
    }
    const onUp = () => {
      document.removeEventListener('mousemove', onMove)
      document.removeEventListener('mouseup', onUp)
      document.body.style.cursor = ''
      document.body.style.userSelect = ''
    }
    document.addEventListener('mousemove', onMove)
    document.addEventListener('mouseup', onUp)
  }

  const moveColumn = (key: string, delta: number) => {
    const order = [...orderedKeys]
    const idx = order.indexOf(key)
    const target = idx + delta
    if (idx < 0 || target < 0 || target >= order.length) return
    ;[order[idx], order[target]] = [order[target], order[idx]]
    void saveBoard({ ...board, columnOrder: order })
  }

  const toggleRowCheck = (id: string, shiftKey: boolean) => {
    setCheckedIds((prev) => {
      const next = new Set(prev)
      if (shiftKey && lastCheckedRef.current) {
        const i1 = filteredRows.findIndex((r) => r.id === lastCheckedRef.current)
        const i2 = filteredRows.findIndex((r) => r.id === id)
        if (i1 >= 0 && i2 >= 0) {
          for (let i = Math.min(i1, i2); i <= Math.max(i1, i2); i++) next.add(filteredRows[i].id)
          return next
        }
      }
      if (next.has(id)) next.delete(id)
      else next.add(id)
      return next
    })
    lastCheckedRef.current = id
  }

  const batchUpdateRecords = (
    ids: Set<string>,
    transform: (r: JobApplication) => JobApplication,
    toast: string,
  ) => {
    const now = new Date().toISOString()
    const nextRecords = allRecords.map((r) => (ids.has(r.id) ? { ...transform(r), updatedAt: now } : r))
    void saveBoard({ ...board, records: nextRecords }, toast)
  }

  const duplicateRecords = (ids: string[]) => {
    const now = new Date().toISOString()
    const copies: JobApplication[] = []
    for (const id of ids) {
      const src = allRecords.find((r) => r.id === id)
      if (!src) continue
      copies.push({
        ...src,
        id: `app-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 6)}`,
        createdAt: now,
        updatedAt: now,
        timeline: src.timeline?.map((t, idx) => ({
          ...t,
          id: `tl-${Date.now().toString(36)}-${idx}-${Math.random().toString(36).slice(2, 5)}`,
        })),
      })
    }
    if (!copies.length) return
    void saveBoard({ ...board, records: [...copies, ...allRecords] }, `已复制 ${copies.length} 条记录`)
  }

  const handleExportCSV = () => {
    const csv = exportJobBoardCSV(board, filteredRows, orderedKeys, customColsById)
    const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' })
    const url = URL.createObjectURL(blob)
    const a = document.createElement('a')
    a.href = url
    a.download = `投递进度-${currentSheet && activeSheetId ? currentSheet.name : '全部'}-${todayDateKey()}.csv`
    a.click()
    URL.revokeObjectURL(url)
  }

  return (
    <div className="flex h-full min-h-0 flex-col gap-2.5">
      {/* Row 1: Sheet Tabs + Single Settings Menu + New Record */}
      {!expandedTable && (
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex flex-wrap items-center gap-1.5">
          <SheetTabPill
            label="全部"
            count={allRecords.length}
            dotColor="var(--dq-accent)"
            selected={activeSheetId === null}
            onClick={() => setActiveSheetId(null)}
          />
          {board.sheets.map((sheet) => {
            const count = allRecords.filter((r) => resolveSheetId(board, r) === sheet.id).length
            const meta = getColorMeta(sheet.color)
            return (
              <div key={sheet.id} className="inline-flex items-center">
                <SheetTabPill
                  label={sheet.name}
                  count={count}
                  dotColor={meta.dot}
                  selected={activeSheetId === sheet.id}
                  onClick={() => setActiveSheetId(sheet.id)}
                />
                {activeSheetId === sheet.id && board.sheets.length > 1 && (
                  <button
                    type="button"
                    title="删除此分表"
                    onClick={() => void deleteSheet(sheet)}
                    className="ml-0.5 rounded p-1 text-dq-secondary hover:bg-dq-hover hover:text-dq-danger cursor-pointer"
                  >
                    <Trash2 className="h-3 w-3" />
                  </button>
                )}
              </div>
            )
          })}
          <button
            type="button"
            title="新建分表"
            onClick={() => setSheetModal({ open: true, editing: null })}
            className="inline-flex h-[28px] w-[28px] items-center justify-center rounded-[7px] border border-dashed border-dq-line bg-dq-canvas/60 text-dq-secondary hover:border-dq-accent/50 hover:text-dq-accent cursor-pointer"
          >
            <Plus className="h-3.5 w-3.5" />
          </button>
        </div>

        <div className="flex items-center gap-1.5">
          <div ref={settingsRef} className="relative">
            <DQButton icon={<Settings className="h-3.5 w-3.5" />} onClick={() => setSettingsOpen((v) => !v)}>
              表设置
            </DQButton>
            {settingsOpen && (
              <div className="absolute right-0 top-full z-30 mt-1 w-[210px] rounded-[10px] border border-dq-line bg-dq-surface p-1.5 shadow-xl text-[12px]">
                {currentSheet && (
                  <button
                    type="button"
                    onClick={() => {
                      setSettingsOpen(false)
                      setSheetModal({ open: true, editing: currentSheet })
                    }}
                    className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                  >
                    <SlidersHorizontal className="h-3.5 w-3.5 text-dq-secondary" />
                    <span className="truncate">「{currentSheet.name}」默认值…</span>
                  </button>
                )}
                <button
                  type="button"
                  onClick={() => {
                    setSettingsOpen(false)
                    setOptionsModal({ open: true, group: 'status' })
                  }}
                  className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                >
                  <Palette className="h-3.5 w-3.5 text-dq-secondary" />
                  <span>管理进度 / 地点 / 来源配色…</span>
                </button>
                <button
                  type="button"
                  onClick={() => {
                    setSettingsOpen(false)
                    setFieldModal({ open: true, editing: null })
                  }}
                  className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                >
                  <Plus className="h-3.5 w-3.5 text-dq-secondary" />
                  <span>新增自定义字段…</span>
                </button>
                <button
                  type="button"
                  onClick={() => {
                    setSettingsOpen(false)
                    handleExportCSV()
                  }}
                  className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                >
                  <Download className="h-3.5 w-3.5 text-dq-secondary" />
                  <span>导出当前表为 CSV…</span>
                </button>
                {(board.columnWidths && Object.keys(board.columnWidths).length > 0) && (
                  <button
                    type="button"
                    onClick={() => {
                      setSettingsOpen(false)
                      setLiveWidths({})
                      void saveBoard({ ...board, columnWidths: undefined }, '已重置所有列宽')
                    }}
                    className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                  >
                    <RotateCcw className="h-3.5 w-3.5 text-dq-secondary" />
                    <span>重置所有列宽</span>
                  </button>
                )}
                {(board.columnOrder && board.columnOrder.length > 0) && (
                  <button
                    type="button"
                    onClick={() => {
                      setSettingsOpen(false)
                      void saveBoard({ ...board, columnOrder: undefined }, '已恢复默认列顺序')
                    }}
                    className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                  >
                    <RotateCcw className="h-3.5 w-3.5 text-dq-secondary" />
                    <span>恢复默认列顺序</span>
                  </button>
                )}
                {(board.hiddenColumns ?? []).length > 0 && (
                  <>
                    <div className="my-1 h-px bg-dq-line" />
                    <div className="px-2.5 py-1 text-[10.5px] font-semibold text-dq-secondary">恢复已隐藏列</div>
                    {(board.hiddenColumns ?? []).map((ck) => (
                      <button
                        key={ck}
                        type="button"
                        onClick={() => {
                          setSettingsOpen(false)
                          const nextHidden = (board.hiddenColumns ?? []).filter((x) => x !== ck)
                          void saveBoard({ ...board, hiddenColumns: nextHidden.length ? nextHidden : undefined })
                        }}
                        className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                      >
                        <span>显示「{DEFAULT_COL_TITLES[ck] ?? ck}」</span>
                      </button>
                    ))}
                  </>
                )}
                <div className="my-1 h-px bg-dq-line" />
                <button
                  type="button"
                  onClick={() => {
                    setSettingsOpen(false)
                    setShowSummary((v) => !v)
                  }}
                  className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                >
                  <BarChart3 className="h-3.5 w-3.5 text-dq-secondary" />
                  <span>{showSummary ? '隐藏顶部统计条' : '显示顶部统计条'}</span>
                </button>
              </div>
            )}
          </div>
          <QuickNoteEntryButton />
          <DQIconButton
            disabled={loading}
            onClick={() => {
              void loadInterview()
              void loadLibrary()
            }}
            title="刷新"
          >
            <RefreshCw className={`h-3.5 w-3.5 ${loading ? 'animate-spin' : ''}`} />
          </DQIconButton>
          <DQButton
            prominent
            icon={<Plus className="h-3.5 w-3.5" />}
            onClick={() => {
              setSelectedId(null)
              setInspectorEditing(true)
              setShowInspector(true)
            }}
          >
            新增投递
          </DQButton>
        </div>
      </div>
      )}

      {/* Row 2: Single Sleek Collapsible Summary Strip */}
      {!expandedTable && showSummary && (
        <DQCard radius={10} className="flex flex-wrap items-center justify-between gap-3 px-3.5 py-2">
          <div className="flex flex-wrap items-center gap-2.5">
            <InlineStat
              label="总投递"
              value={String(total)}
              color="blue"
              title={hasAnyFilter ? `点击清除筛选，查看全部 ${total} 条记录` : `当前分表共 ${total} 条投递记录`}
              onClick={
                hasAnyFilter
                  ? () => {
                      setSearch('')
                      clearAllFilters()
                    }
                  : undefined
              }
            />
            <InlineStat
              label="推进中"
              value={String(inProgress)}
              color="purple"
              active={isStatusSetActive(inProgressIds)}
              title="点击筛选全部推进中（笔试/测评与面试中）记录"
              onClick={
                inProgress > 0 || isStatusSetActive(inProgressIds)
                  ? () => toggleStatusSetFilter(inProgressIds)
                  : undefined
              }
            />
            <InlineStat
              label="Offer"
              value={String(offers)}
              color="green"
              active={isStatusSetActive(offerIds)}
              title="点击筛选全部 Offer 记录"
              onClick={offers > 0 || isStatusSetActive(offerIds) ? () => toggleStatusSetFilter(offerIds) : undefined}
            />
            {(activeStatuses.length > 0 || activeChannels.length > 0) && (
              <>
                <span className="h-3.5 w-px bg-dq-line" />
                <div className="flex flex-wrap items-center gap-1.5">
                  {activeStatuses.map((pill) => {
                    const meta = getColorMeta(pill.color)
                    const active = isSummaryPillActive('status', pill.filterValues)
                    return (
                      <button
                        key={pill.id}
                        type="button"
                        onClick={() => toggleSummaryPillFilter('status', pill.filterValues)}
                        className={`inline-flex items-center gap-1.5 rounded-[6px] border px-2 py-0.5 text-[11px] transition-colors cursor-pointer ${
                          active
                            ? `${meta.pillClass} ${meta.activeRingClass} font-semibold`
                            : 'border-dq-line bg-dq-canvas text-dq-ink hover:bg-dq-hover'
                        }`}
                      >
                        <span className="h-1.5 w-1.5 rounded-full" style={{ backgroundColor: meta.dot }} />
                        <span>{pill.label}</span>
                        <span className="dq-tabular font-semibold">{pill.count}</span>
                      </button>
                    )
                  })}
                  {activeChannels.length > 0 && <span className="mx-0.5 h-3.5 w-px bg-dq-line" />}
                  {activeChannels.map(({ opt, count }) => {
                    const meta = getColorMeta(opt.color)
                    const active = isSummaryPillActive('channel', [opt.id])
                    return (
                      <button
                        key={opt.id}
                        type="button"
                        onClick={() => toggleSummaryPillFilter('channel', [opt.id])}
                        className={`inline-flex items-center gap-1 rounded-full border px-2 py-0.5 text-[11px] font-medium cursor-pointer ${
                          meta.pillClass
                        } ${active ? 'ring-2 ring-dq-accent/40' : 'opacity-80 hover:opacity-100'}`}
                      >
                        <span>{opt.label}</span>
                        <span className="dq-tabular font-semibold">{count}</span>
                      </button>
                    )
                  })}
                </div>
              </>
            )}
          </div>
          {activeFilters.length > 0 && (
            <button
              type="button"
              onClick={clearAllFilters}
              className="text-[11px] font-medium text-dq-accent hover:underline cursor-pointer"
            >
              清除筛选
            </button>
          )}
        </DQCard>
      )}

      {/* Main Split: Feishu Table Card (with integrated slim search/sort top bar) + Right Inspector */}
      <div className="flex min-h-0 flex-1 overflow-hidden rounded-[11px] border border-dq-line bg-dq-surface">
        <div className="flex min-w-0 flex-1 flex-col">
          {/* Integrated Slim Search / Batch Action Bar */}
          <div className="flex flex-wrap items-center justify-between gap-2 border-b border-dq-line px-3 py-2">
            {checkedIds.size > 0 ? (
              <>
                <div className="flex flex-wrap items-center gap-1.5 text-[11.5px]">
                  <span className="dq-tabular rounded-full bg-dq-soft px-2.5 py-0.5 font-semibold text-dq-accent">
                    已选 {checkedIds.size} 条
                  </span>
                  <select
                    value=""
                    onChange={(e) => {
                      const statusId = e.target.value
                      if (!statusId) return
                      const today = todayDateKey()
                      let label = statusId
                      batchUpdateRecords(
                        checkedIds,
                        (r) => {
                          const patch = applyStatusSelection(board, r, statusId, today)
                          label = patch.displayLabel
                          return {
                            ...r,
                            status: patch.status,
                            appliedDate: patch.appliedDate,
                            nextInterviewDate: patch.nextInterviewDate,
                            timeline: patch.timeline,
                          }
                        },
                        `已将 ${checkedIds.size} 条改为「${
                          statusMenuOptions(board).find((o) => o.id === statusId)?.label ?? label
                        }」`,
                      )
                    }}
                    className="rounded-[6px] border border-dq-line bg-dq-canvas px-2 py-1 text-[11.5px] text-dq-ink outline-none cursor-pointer"
                  >
                    <option value="">批量改进度…</option>
                    {statusMenuOptions(board).map((o) => (
                      <option key={o.id} value={o.id}>{o.label}</option>
                    ))}
                  </select>
                  <select
                    value=""
                    onChange={(e) => {
                      const sid = e.target.value
                      if (!sid) return
                      const target = board.sheets.find((s) => s.id === sid)
                      batchUpdateRecords(
                        checkedIds,
                        (r) => ({ ...r, sheetId: sid }),
                        `已将 ${checkedIds.size} 条移至「${target?.name ?? ''}」`,
                      )
                    }}
                    className="rounded-[6px] border border-dq-line bg-dq-canvas px-2 py-1 text-[11.5px] text-dq-ink outline-none cursor-pointer"
                  >
                    <option value="">批量移分表…</option>
                    {board.sheets.map((s) => (
                      <option key={s.id} value={s.id}>{s.name}</option>
                    ))}
                  </select>
                  <select
                    value=""
                    onChange={(e) => {
                      const ch = e.target.value
                      if (!ch) return
                      const val = ch === '__clear__' ? '' : ch
                      batchUpdateRecords(
                        checkedIds,
                        (r) => ({ ...r, channel: val || undefined }),
                        val ? `已将 ${checkedIds.size} 条来源改为「${val}」` : `已清空 ${checkedIds.size} 条来源`,
                      )
                    }}
                    className="rounded-[6px] border border-dq-line bg-dq-canvas px-2 py-1 text-[11.5px] text-dq-ink outline-none cursor-pointer"
                  >
                    <option value="">批量改来源…</option>
                    <option value="__clear__">清空来源</option>
                    {board.channelOptions.map((o) => (
                      <option key={o.id} value={o.id}>{o.label}</option>
                    ))}
                  </select>
                  <DQButton
                    icon={<Copy className="h-3 w-3" />}
                    onClick={() => {
                      const ids = filteredRows.map((r) => r.id).filter((id) => checkedIds.has(id))
                      duplicateRecords(ids)
                      setCheckedIds(new Set())
                    }}
                  >
                    复制
                  </DQButton>
                  <DQButton
                    destructive
                    icon={<Trash2 className="h-3 w-3" />}
                    onClick={() => {
                      if (!confirm(`确定删除选中的 ${checkedIds.size} 条投递记录吗？`)) return
                      const ids = checkedIds
                      void saveBoard(
                        { ...board, records: allRecords.filter((r) => !ids.has(r.id)) },
                        `已删除 ${ids.size} 条投递记录`,
                      )
                      if (selectedId && ids.has(selectedId)) {
                        setSelectedId(null)
                        setShowInspector(false)
                      }
                      setCheckedIds(new Set())
                    }}
                  >
                    删除
                  </DQButton>
                </div>
                <button
                  type="button"
                  onClick={() => setCheckedIds(new Set())}
                  className="text-[11.5px] text-dq-secondary hover:text-dq-ink cursor-pointer"
                >
                  取消选择
                </button>
              </>
            ) : (
              <>
                <div className="flex flex-wrap items-center gap-2">
                  <div className="flex w-full max-w-[260px] items-center gap-1.5 rounded-[7px] border border-dq-line/85 bg-dq-canvas px-2.5 py-1">
                    <Search className="h-3.5 w-3.5 shrink-0 text-dq-secondary" />
                    <input
                      value={search}
                      onChange={(e) => setSearch(e.target.value)}
                      placeholder="搜索公司、部门、岗位、地点、来源、备注…"
                      className="min-w-0 flex-1 bg-transparent text-[12px] text-dq-ink outline-none placeholder:text-dq-secondary/70"
                    />
                    {search && (
                      <button type="button" onClick={() => setSearch('')} className="text-dq-secondary hover:text-dq-ink cursor-pointer">
                        <X className="h-3.5 w-3.5" />
                      </button>
                    )}
                  </div>
                </div>
                <div className="flex flex-wrap items-center gap-1.5">
                  {(activeFilters.length <= 3 ? activeFilters : activeFilters.slice(0, 2)).map((flt) => (
                    <span
                      key={flt.id}
                      className="inline-flex items-center gap-1 rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-medium text-dq-accent"
                    >
                      <button
                        type="button"
                        title="点击修改筛选条件"
                        onClick={(e) => {
                          const rect = e.currentTarget.getBoundingClientRect()
                          setFilterPopover({
                            mode: 'column',
                            column: flt.column,
                            filter: flt,
                            x: rect.left,
                            y: rect.bottom + 6,
                          })
                        }}
                        className="inline-flex max-w-[170px] items-center gap-1 hover:opacity-85 cursor-pointer"
                      >
                        <Filter className="h-2.5 w-2.5 shrink-0" />
                        <span className="truncate">{formatFilterPillSummary(board, flt)}</span>
                      </button>
                      <button
                        type="button"
                        title="移除此筛选"
                        onClick={() => removeFilter(flt.id)}
                        className="rounded-full p-0.5 hover:bg-dq-accent/15 cursor-pointer"
                      >
                        <X className="h-3 w-3" />
                      </button>
                    </span>
                  ))}
                  {activeFilters.length > 3 && (
                    <span className="inline-flex items-center gap-1 rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-medium text-dq-accent">
                      <button
                        type="button"
                        onClick={(e) => {
                          const rect = e.currentTarget.getBoundingClientRect()
                          setFilterPopover({ mode: 'toolbar', x: rect.left, y: rect.bottom + 6 })
                        }}
                        className="hover:opacity-85 cursor-pointer"
                      >
                        +{activeFilters.length - 2} 项筛选
                      </button>
                      <button
                        type="button"
                        title="清空全部筛选"
                        onClick={clearAllFilters}
                        className="rounded-full p-0.5 hover:bg-dq-accent/15 cursor-pointer"
                      >
                        <X className="h-3 w-3" />
                      </button>
                    </span>
                  )}
                  {(sortKey !== 'updated' || sortAsc) && (
                    <button
                      type="button"
                      title="点击取消排序，恢复按最近更新"
                      onClick={() => setSort('updated', false)}
                      className="inline-flex items-center gap-1 rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-medium text-dq-accent hover:opacity-85 cursor-pointer"
                    >
                      {sortAsc ? <ArrowUp className="h-3 w-3" /> : <ArrowDown className="h-3 w-3" />}
                      <span>
                        按
                        {sortKey.startsWith('cf:')
                          ? (board.customFields.find((f) => f.id === sortKey.slice(3))?.name ?? '字段')
                          : (board.columnLabels?.[sortKey] || DEFAULT_COL_TITLES[sortKey] || sortKey)}
                      </span>
                      <X className="h-3 w-3" />
                    </button>
                  )}
                  <div className="inline-flex items-center gap-1 rounded-[6px] bg-dq-canvas px-1.5 py-0.5 text-[11px] text-dq-secondary">
                    <Rows3 className="h-3 w-3" />
                    <select
                      title="切换表格行高"
                      value={rowDensity}
                      onChange={(e) => {
                        const v = e.target.value as JobBoardRowDensity
                        void saveBoard({ ...board, rowDensity: v === 'normal' ? undefined : v })
                      }}
                      className="bg-transparent text-[11px] font-medium text-dq-secondary outline-none cursor-pointer"
                    >
                      <option value="compact">紧凑</option>
                      <option value="normal">适中</option>
                      <option value="tall">宽松</option>
                    </select>
                  </div>
                  <button
                    type="button"
                    title={expandedTable ? '恢复顶部栏（显示分表与统计条）' : '放大表格（隐藏顶部栏）'}
                    onClick={() => setExpandedTable((v) => !v)}
                    className={`inline-flex h-[22px] w-[24px] items-center justify-center rounded-[6px] transition-colors cursor-pointer ${
                      expandedTable
                        ? 'bg-dq-soft text-dq-accent'
                        : 'bg-dq-canvas text-dq-secondary hover:text-dq-ink'
                    }`}
                  >
                    {expandedTable ? <Minimize2 className="h-3 w-3" /> : <Maximize2 className="h-3 w-3" />}
                  </button>
                  <span className="dq-tabular text-[11.5px] text-dq-secondary">
                    {filteredRows.length !== sheetRows.length
                      ? `${filteredRows.length} / ${sheetRows.length} 条`
                      : `共 ${filteredRows.length} 条`}
                  </span>
                </div>
              </>
            )}
          </div>

          <div className="min-h-0 flex-1 overflow-auto">
            {filteredRows.length === 0 ? (
              <div className="flex h-full min-h-[240px] flex-col items-center justify-center gap-3 p-6 text-center">
                <Table2 className="h-8 w-8 text-dq-secondary/55" />
                <div className="text-[13.5px] font-medium text-dq-secondary">
                  {sheetRows.length === 0 ? '当前分表还没有投递记录' : '没有符合筛选条件的记录'}
                </div>
                {sheetRows.length > 0 && (activeFilters.length > 0 || search.trim()) ? (
                  <DQButton
                    prominent
                    icon={<X className="h-3.5 w-3.5" />}
                    onClick={() => {
                      setSearch('')
                      clearAllFilters()
                    }}
                  >
                    清除筛选条件
                  </DQButton>
                ) : (
                  <DQButton
                    prominent
                    icon={<Plus className="h-3.5 w-3.5" />}
                    onClick={() => {
                      setSelectedId(null)
                      setInspectorEditing(true)
                      setShowInspector(true)
                    }}
                  >
                    新增第一条投递
                  </DQButton>
                )}
              </div>
            ) : (
              <table
                className="table-fixed border-collapse text-left"
                style={{
                  width:
                    40 +
                    getColWidth('company') +
                    getColWidth('role') +
                    orderedKeys.reduce((acc, k) => acc + getColWidth(k), 0) +
                    46,
                }}
              >
                <thead className="sticky top-0 z-10 bg-dq-canvas text-[11.5px] font-semibold text-dq-secondary">
                  <tr className="border-b border-dq-line">
                    <th style={{ width: 40 }} className="border-r border-dq-line/70 px-2 py-2 text-center group">
                      {(() => {
                        const allChecked =
                          filteredRows.length > 0 && filteredRows.every((r) => checkedIds.has(r.id))
                        return (
                          <input
                            type="checkbox"
                            title={allChecked ? '取消全选' : '全选当前列表'}
                            checked={allChecked}
                            onChange={() => {
                              setCheckedIds((prev) => {
                                const next = new Set(prev)
                                if (allChecked) filteredRows.forEach((r) => next.delete(r.id))
                                else filteredRows.forEach((r) => next.add(r.id))
                                return next
                              })
                            }}
                            className="h-3.5 w-3.5 accent-dq-accent cursor-pointer align-middle"
                          />
                        )
                      })()}
                    </th>
                    {(
                      [
                        { key: 'company', icon: <Building2 className="h-3 w-3 shrink-0" />, canHide: false },
                        { key: 'role', icon: <Briefcase className="h-3 w-3 shrink-0" />, canHide: false },
                      ] as const
                    ).map((col) => {
                      const defTitle = DEFAULT_COL_TITLES[col.key]
                      const label = board.columnLabels?.[col.key] || defTitle
                      const sorted = sortKey === col.key
                      const colFlt = activeFilters.find((f) => f.column === col.key)
                      const isFiltered = Boolean(colFlt)
                      return (
                        <th
                          key={col.key}
                          style={{ width: getColWidth(col.key) }}
                          title="点击漏斗可筛选；拖拽右边缘可调列宽；右键可排序、筛选或修改列设置"
                          onContextMenu={(e) => {
                            e.preventDefault()
                            setColMenu({
                              x: Math.min(e.clientX, window.innerWidth - 220),
                              y: Math.min(e.clientY, window.innerHeight - 310),
                              key: col.key,
                              defaultTitle: defTitle,
                              isCustom: false,
                              canHide: false,
                            })
                          }}
                          className={`group/th relative border-r border-dq-line/70 px-2.5 py-2 select-none hover:bg-dq-hover/50 transition-colors ${
                            sorted || isFiltered ? 'text-dq-accent' : ''
                          }`}
                        >
                          <span className="flex items-center justify-between gap-1">
                            <span className="inline-flex items-center gap-1 min-w-0">
                              {col.icon}
                              <span className="truncate">{label}</span>
                            </span>
                            <span className="inline-flex shrink-0 items-center gap-0.5">
                              {sorted && (sortAsc ? <ArrowUp className="h-3 w-3 shrink-0" /> : <ArrowDown className="h-3 w-3 shrink-0" />)}
                              <button
                                type="button"
                                title={isFiltered ? `编辑「${label}」筛选条件` : `按「${label}」筛选`}
                                onClick={(e) => {
                                  e.stopPropagation()
                                  const rect = e.currentTarget.getBoundingClientRect()
                                  setFilterPopover({
                                    mode: 'column',
                                    column: col.key,
                                    filter: colFlt,
                                    x: rect.left - 120,
                                    y: rect.bottom + 6,
                                  })
                                }}
                                className={`rounded p-0.5 transition-opacity cursor-pointer ${
                                  isFiltered
                                    ? 'text-dq-accent opacity-100'
                                    : 'text-dq-secondary opacity-0 hover:text-dq-ink group-hover/th:opacity-100'
                                }`}
                              >
                                <Filter className="h-2.5 w-2.5" />
                              </button>
                            </span>
                          </span>
                          <div
                            title="拖拽调节列宽，双击恢复默认"
                            onMouseDown={(e) => startColResize(col.key, e)}
                            onDoubleClick={(e) => {
                              e.stopPropagation()
                              resetColWidth(col.key)
                            }}
                            className="absolute right-[-3px] top-0 bottom-0 z-20 w-[7px] cursor-col-resize hover:bg-dq-accent/55 transition-colors"
                          />
                        </th>
                      )
                    })}
                    {orderedKeys.map((colKey, colIdx) => {
                      const canMoveLeft = colIdx > 0
                      const canMoveRight = colIdx + 1 < orderedKeys.length
                      const isCustom = colKey.startsWith('cf:')
                      const cf = isCustom ? customColsById[colKey.slice(3)] : undefined
                      const defTitle = isCustom ? (cf?.name ?? colKey) : DEFAULT_COL_TITLES[colKey]
                      const label = isCustom ? defTitle : (board.columnLabels?.[colKey] || defTitle)
                      const sorted = sortKey === colKey
                      const colFlt = activeFilters.find((f) => f.column === colKey)
                      const isFiltered = Boolean(colFlt)
                      const optGroup: 'status' | 'location' | 'channel' | undefined =
                        colKey === 'status' || colKey === 'location' || colKey === 'channel' ? colKey : undefined
                      const icon = isCustom && cf ? (
                        <FieldKindIcon kind={cf.kind} />
                      ) : colKey === 'status' ? (
                        <Flag className="h-3 w-3 shrink-0" />
                      ) : colKey === 'location' ? (
                        <MapPin className="h-3 w-3 shrink-0" />
                      ) : colKey === 'channel' ? (
                        <Send className="h-3 w-3 shrink-0" />
                      ) : colKey === 'appliedDate' ? (
                        <Calendar className="h-3 w-3 shrink-0" />
                      ) : colKey === 'url' ? (
                        <Link2 className="h-3 w-3 shrink-0" />
                      ) : (
                        <Text className="h-3 w-3 shrink-0" />
                      )
                      return (
                        <th
                          key={colKey}
                          style={{ width: getColWidth(colKey) }}
                          title="点击漏斗可筛选；拖拽右边缘可调列宽；右键可排序、筛选、移动或修改列设置"
                          onContextMenu={(e) => {
                            e.preventDefault()
                            setColMenu({
                              x: Math.min(e.clientX, window.innerWidth - 220),
                              y: Math.min(e.clientY, window.innerHeight - 330),
                              key: colKey,
                              defaultTitle: defTitle,
                              isCustom,
                              customField: cf,
                              canHide: !isCustom,
                              optionsGroup: optGroup,
                              canMoveLeft,
                              canMoveRight,
                            })
                          }}
                          className={`group/th relative border-r border-dq-line/70 px-2.5 py-2 select-none hover:bg-dq-hover/50 transition-colors ${
                            sorted || isFiltered ? 'text-dq-accent' : ''
                          }`}
                        >
                          <span className="flex items-center justify-between gap-1">
                            <span className="inline-flex items-center gap-1 min-w-0">
                              {icon}
                              <span className="truncate">{label}</span>
                            </span>
                            <span className="inline-flex shrink-0 items-center gap-0.5">
                              {sorted && (sortAsc ? <ArrowUp className="h-3 w-3 shrink-0" /> : <ArrowDown className="h-3 w-3 shrink-0" />)}
                              <button
                                type="button"
                                title={isFiltered ? `编辑「${label}」筛选条件` : `按「${label}」筛选`}
                                onClick={(e) => {
                                  e.stopPropagation()
                                  const rect = e.currentTarget.getBoundingClientRect()
                                  setFilterPopover({
                                    mode: 'column',
                                    column: colKey,
                                    filter: colFlt,
                                    x: rect.left - 120,
                                    y: rect.bottom + 6,
                                  })
                                }}
                                className={`rounded p-0.5 transition-opacity cursor-pointer ${
                                  isFiltered
                                    ? 'text-dq-accent opacity-100'
                                    : 'text-dq-secondary opacity-0 hover:text-dq-ink group-hover/th:opacity-100'
                                }`}
                              >
                                <Filter className="h-2.5 w-2.5" />
                              </button>
                            </span>
                          </span>
                          <div
                            title="拖拽调节列宽，双击恢复默认"
                            onMouseDown={(e) => startColResize(colKey, e)}
                            onDoubleClick={(e) => {
                              e.stopPropagation()
                              resetColWidth(colKey)
                            }}
                            className="absolute right-[-3px] top-0 bottom-0 z-20 w-[7px] cursor-col-resize hover:bg-dq-accent/55 transition-colors"
                          />
                        </th>
                      )
                    })}
                    <th style={{ width: 46 }} className="px-1.5 py-2 text-center">
                      <button
                        type="button"
                        onClick={() => setFieldModal({ open: true, editing: null })}
                        title="新增自定义字段列"
                        className="inline-flex items-center justify-center text-dq-accent hover:opacity-80 cursor-pointer"
                      >
                        <Plus className="h-3.5 w-3.5" />
                      </button>
                    </th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-dq-line/60 text-[12px]">
                  {filteredRows.map((item, idx) => {
                    const statusDisplay = resolveDisplayStatus(board, item)
                    const channelOpt = resolveOption(board.channelOptions, item.channel)
                    const sheet = board.sheets.find((s) => s.id === resolveSheetId(board, item))
                    const selected = showInspector && selectedId === item.id
                    const checked = checkedIds.has(item.id)
                    const padY = rowDensity === 'compact' ? 'py-1' : rowDensity === 'tall' ? 'py-2.5' : 'py-1.5'
                    const clampLines: 1 | 2 = rowDensity === 'tall' ? 2 : 1

                    return (
                      <tr
                        key={item.id}
                        onContextMenu={(e) => {
                          e.preventDefault()
                          setRowMenu({
                            x: Math.min(e.clientX, window.innerWidth - 200),
                            y: Math.min(e.clientY, window.innerHeight - 220),
                            item,
                          })
                        }}
                        className={`group transition-colors ${
                          checked
                            ? 'bg-dq-soft/65'
                            : selected
                              ? 'bg-dq-soft/80'
                              : 'hover:bg-dq-hover/65'
                        }`}
                      >
                        <td
                          onClick={(e) => {
                            e.stopPropagation()
                            toggleRowCheck(item.id, e.shiftKey)
                          }}
                          className={`dq-tabular border-r border-dq-line/50 px-2 ${padY} text-center text-[11px] text-dq-secondary`}
                        >
                          <input
                            type="checkbox"
                            checked={checked}
                            onChange={() => {}}
                            className={`h-3.5 w-3.5 accent-dq-accent cursor-pointer align-middle ${
                              checked || checkedIds.size > 0 ? 'inline-block' : 'hidden group-hover:inline-block'
                            }`}
                          />
                          <span className={checked || checkedIds.size > 0 ? 'hidden' : 'group-hover:hidden'}>
                            {idx + 1}
                          </span>
                        </td>
                        <td className={`border-r border-dq-line/50 px-2.5 ${padY} overflow-hidden`}>
                          <div className="flex items-center gap-1.5 min-w-0">
                            {activeSheetId === null && sheet && (
                              <span
                                title={`分表：${sheet.name}`}
                                className="h-1.5 w-1.5 shrink-0 rounded-full"
                                style={{ backgroundColor: getColorMeta(sheet.color).dot }}
                              />
                            )}
                            <div className="min-w-0 flex-1">
                              <FeishuInlineTextCell
                                value={item.company}
                                placeholder="未填公司"
                                className="font-semibold text-dq-ink"
                                compactHeight={rowDensity !== 'compact' && Boolean(item.department)}
                                onCommit={(v) => v && void patchRow(item, { company: v })}
                              />
                            </div>
                          </div>
                          {rowDensity !== 'compact' && item.department && (
                            <FeishuInlineTextCell
                              value={item.department}
                              placeholder="部门"
                              className="text-[10.5px] text-dq-secondary"
                              compactHeight
                              onCommit={(v) => void patchRow(item, { department: v })}
                            />
                          )}
                        </td>
                        <td className={`border-r border-dq-line/50 px-2.5 ${padY} overflow-hidden`}>
                          <FeishuInlineTextCell
                            value={item.role}
                            placeholder="未命名岗位"
                            className="font-medium text-dq-ink"
                            clampLines={clampLines}
                            onCommit={(v) => v && void patchRow(item, { role: v })}
                          />
                        </td>
                        {orderedKeys.map((colKey) => {
                          const colW = getColWidth(colKey)
                          if (colKey.startsWith('cf:')) {
                            const col = customColsById[colKey.slice(3)]
                            if (!col) return null
                            const val = item.customFields?.[col.id] ?? ''
                            const hasPopover = col.kind === 'select' || col.kind === 'multi_select' || col.kind === 'date'
                            return (
                              <td key={colKey} className={`border-r border-dq-line/50 px-2.5 ${padY} ${hasPopover ? '' : 'overflow-hidden'}`}>
                                {col.kind === 'select' ? (
                                  <FeishuOptionCell
                                    selectedOption={resolveOption(col.options ?? [], val)}
                                    options={col.options ?? []}
                                    triggerOnDoubleClick
                                    fillCell
                                    onSelect={(v) => {
                                      const nextMap = { ...(item.customFields ?? {}) }
                                      if (v) nextMap[col.id] = v
                                      else delete nextMap[col.id]
                                      void patchRow(item, { customFields: nextMap })
                                    }}
                                    onAddOption={(opt) => addOptionToGroup(col.id, opt)}
                                  />
                                ) : col.kind === 'multi_select' ? (
                                  <FeishuMultiOptionCell
                                    selectedValues={parseMultiValues(val)}
                                    resolvedSelected={resolveMultiOptions(col.options ?? [], val)}
                                    options={col.options ?? []}
                                    maxWidth={Math.max(48, colW - 24)}
                                    triggerOnDoubleClick
                                    fillCell
                                    onChange={(vals) => {
                                      const nextMap = { ...(item.customFields ?? {}) }
                                      const formatted = formatMultiValues(vals)
                                      if (formatted) nextMap[col.id] = formatted
                                      else delete nextMap[col.id]
                                      void patchRow(item, { customFields: nextMap })
                                    }}
                                    onAddOption={(opt) => addOptionToGroup(col.id, opt)}
                                  />
                                ) : col.kind === 'date' ? (
                                  <FeishuDateTimePicker
                                    value={val}
                                    placeholder="—"
                                    bordered={false}
                                    triggerOnDoubleClick
                                    fillCell
                                    onChange={(v) => {
                                      const nextMap = { ...(item.customFields ?? {}) }
                                      if (v) nextMap[col.id] = v
                                      else delete nextMap[col.id]
                                      void patchRow(item, { customFields: nextMap })
                                    }}
                                  />
                                ) : col.kind === 'url' ? (
                                  <FeishuInlineUrlCell
                                    value={val}
                                    onCommit={(v) => {
                                      const nextMap = { ...(item.customFields ?? {}) }
                                      if (v) nextMap[col.id] = v
                                      else delete nextMap[col.id]
                                      void patchRow(item, { customFields: nextMap })
                                    }}
                                  />
                                ) : (
                                  <FeishuInlineTextCell
                                    value={val}
                                    className="text-dq-ink"
                                    clampLines={clampLines}
                                    onCommit={(v) => {
                                      const nextMap = { ...(item.customFields ?? {}) }
                                      if (v) nextMap[col.id] = v
                                      else delete nextMap[col.id]
                                      void patchRow(item, { customFields: nextMap })
                                    }}
                                  />
                                )}
                              </td>
                            )
                          }
                          if (colKey === 'status') {
                            return (
                              <td key={colKey} className={`border-r border-dq-line/50 px-2.5 ${padY}`}>
                                <FeishuOptionCell
                                  selectedOption={statusDisplay.option}
                                  dotColor={statusDisplay.dotColor}
                                  options={statusMenuOptions(board)}
                                  allowClear={false}
                                  showStageOnCreate
                                  triggerOnDoubleClick
                                  fillCell
                                  outcomeContext={editableStatusOutcomeContext(board, item)}
                                  onSelectOutcome={(outcome) => updateInlineStatusOutcome(item, outcome)}
                                  onSelect={(v) => v && updateInlineStatus(item, v)}
                                  onAddOption={(opt) => addOptionToGroup('status', opt)}
                                />
                              </td>
                            )
                          }
                          if (colKey === 'location') {
                            return (
                              <td key={colKey} className={`border-r border-dq-line/50 px-2.5 ${padY}`}>
                                <FeishuMultiOptionCell
                                  selectedValues={parseMultiValues(item.location)}
                                  resolvedSelected={resolveMultiOptions(resolvedLocationOptions(board), item.location)}
                                  options={resolvedLocationOptions(board)}
                                  maxWidth={Math.max(48, colW - 24)}
                                  triggerOnDoubleClick
                                  fillCell
                                  onChange={(vals) => void patchRow(item, { location: formatMultiValues(vals) })}
                                  onAddOption={(opt) => addOptionToGroup('location', opt)}
                                />
                              </td>
                            )
                          }
                          if (colKey === 'channel') {
                            return (
                              <td key={colKey} className={`border-r border-dq-line/50 px-2.5 ${padY}`}>
                                <FeishuOptionCell
                                  selectedOption={channelOpt}
                                  options={board.channelOptions}
                                  triggerOnDoubleClick
                                  fillCell
                                  onSelect={(v) => void patchRow(item, { channel: v })}
                                  onAddOption={(opt) => addOptionToGroup('channel', opt)}
                                />
                              </td>
                            )
                          }
                          if (colKey === 'appliedDate') {
                            const info = resolveTimelineColumnDisplay(board, item)
                            return (
                              <td key={colKey} className={`dq-tabular border-r border-dq-line/50 px-2.5 ${padY}`}>
                                <FeishuDateTimePicker
                                  value={info.sortDate}
                                  placeholder="—"
                                  defaultIncludeTime={info.sortDate.length > 10}
                                  allowClear={!info.targetTimelineEntryId}
                                  bordered={false}
                                  triggerOnDoubleClick
                                  fillCell
                                  tooltip={info.tooltip ? `${info.tooltip}（双击编辑时间）` : '双击编辑时间'}
                                  renderTrigger={() =>
                                    info.isUpcoming ? (
                                      <span className="inline-flex max-w-full items-center gap-1 rounded-full bg-[#FFEDE0] px-2 py-0.5 text-[11px] font-semibold text-[#C2510A] dark:bg-[#402414] dark:text-[#FF9D5C]">
                                        <span className="h-1.5 w-1.5 shrink-0 rounded-full bg-[#C2510A] dark:bg-[#FF9D5C]" />
                                        <span className="truncate">
                                          {info.upcomingLabel ? `${info.primaryText} ${info.upcomingLabel}` : info.primaryText}
                                        </span>
                                      </span>
                                    ) : (
                                      <span
                                        className={`rounded-[6px] px-1 py-0.5 text-[12px] hover:bg-dq-hover/75 transition-colors ${
                                          info.isClosed ? 'text-dq-secondary/75' : 'text-dq-ink'
                                        }`}
                                      >
                                        {info.primaryText || '—'}
                                      </span>
                                    )
                                  }
                                  onChange={(nextDate) => {
                                    const patch = applyInlineDateEdit(board, item, info.targetTimelineEntryId, nextDate)
                                    if (Object.keys(patch).length > 0) void patchRow(item, patch)
                                  }}
                                />
                              </td>
                            )
                          }
                          if (colKey === 'url') {
                            return (
                              <td key={colKey} className={`border-r border-dq-line/50 px-2.5 ${padY} overflow-hidden`}>
                                <FeishuInlineUrlCell
                                  value={item.url ?? ''}
                                  onCommit={(v) => void patchRow(item, { url: v })}
                                />
                              </td>
                            )
                          }
                          return (
                            <td key={colKey} className={`border-r border-dq-line/50 px-2.5 ${padY} text-[11.5px] overflow-hidden`}>
                              <FeishuInlineTextCell
                                value={item.notes ?? ''}
                                className="text-dq-secondary"
                                clampLines={clampLines}
                                onCommit={(v) => void patchRow(item, { notes: v })}
                              />
                            </td>
                          )
                        })}
                        <td className={`px-1.5 ${padY} text-center`}>
                          <button
                            type="button"
                            title="打开右侧详情栏"
                            onClick={() => {
                              setSelectedId(item.id)
                              setInspectorEditing(false)
                              setShowInspector(true)
                            }}
                            className={`inline-flex h-6 w-7 items-center justify-center rounded-[6px] transition-colors cursor-pointer ${
                              selected
                                ? 'bg-dq-accent/15 text-dq-accent'
                                : 'text-dq-secondary hover:bg-dq-accent/15 hover:text-dq-accent'
                            }`}
                          >
                            <ChevronRight className="h-3.5 w-3.5" />
                          </button>
                        </td>
                      </tr>
                    )
                  })}
                  <tr>
                    <td colSpan={4 + orderedKeys.length} className="p-0">
                      <button
                        type="button"
                        onClick={() => {
                          setSelectedId(null)
                          setInspectorEditing(true)
                          setShowInspector(true)
                        }}
                        className="flex w-full items-center gap-1.5 bg-dq-canvas/35 px-3.5 py-2 text-[12px] font-medium text-dq-secondary hover:bg-dq-hover hover:text-dq-accent cursor-pointer"
                      >
                        <Plus className="h-3.5 w-3.5" /> 新增一条投递记录
                      </button>
                    </td>
                  </tr>
                </tbody>
              </table>
            )}
          </div>
        </div>

        {showInspector && (
          <>
            <div
              title="拖拽调节详情面板宽度，双击重置"
              onMouseDown={startInspectorResize}
              onDoubleClick={() => setInspectorWidth(375)}
              className="w-[5px] shrink-0 cursor-col-resize bg-transparent hover:bg-dq-accent/55 transition-colors"
            />
            <div style={{ width: inspectorWidth }} className="shrink-0">
            <JobApplicationInspector
              board={board}
              jds={jds}
              personalInterviews={personalInterviews}
              item={selectedItem}
              activeSheetId={activeSheetId}
              isFilteredOut={
                Boolean(selectedItem) && hasAnyFilter && !filteredRows.some((r) => r.id === selectedItem?.id)
              }
              onClearFilters={() => {
                setSearch('')
                clearAllFilters()
              }}
              isEditing={inspectorEditing}
              setIsEditing={setInspectorEditing}
              onSave={async (payload) => {
                if (payload.id) {
                  await run(() => interviewApi.updateJobApplication(payload.id!, payload), '已更新投递记录')
                  setSelectedId(payload.id)
                } else {
                  const ov = await run(() => interviewApi.createJobApplication(payload), '已新增投递记录')
                  if (ov?.savedApplicationId) setSelectedId(ov.savedApplicationId)
                }
              }}
              onDelete={(rec) => {
                if (!confirm(`确定删除投递记录「${rec.company || rec.role}」吗？`)) return
                void run(() => interviewApi.deleteJobApplication(rec.id), '已删除投递记录').then(() => {
                  if (selectedId === rec.id) {
                    setSelectedId(null)
                    setShowInspector(false)
                  }
                })
              }}
              onClose={() => {
                setShowInspector(false)
                setInspectorEditing(false)
              }}
              onInlineStatus={updateInlineStatus}
              onInlineStatusOutcome={updateInlineStatusOutcome}
              onInlineLocation={(rec, nextLoc) => void patchRow(rec, { location: nextLoc })}
              onUpdateTimeline={(rec, nextTimeline) => {
                const derivedStatus = deriveStatusIdFromTimeline(board, nextTimeline, rec.status ?? 'applied')
                const derivedStage = resolveOptionStage(resolveStatusOption(board, derivedStatus))
                const appliedNode =
                  nextTimeline.find((e) => e.statusId === 'applied' || e.label.includes('投递')) ?? nextTimeline[0]
                void patchRow(rec, {
                  timeline: nextTimeline,
                  status: derivedStatus,
                  appliedDate: appliedNode?.date ? appliedNode.date.slice(0, 10) : rec.appliedDate,
                  nextInterviewDate:
                    derivedStage === 'offer' || derivedStage === 'closed' ? '' : rec.nextInterviewDate,
                })
              }}
              onAddOption={addOptionToGroup}
              onOpenJobDescription={(jdId) => setModal({ kind: 'jds', initialJdId: jdId })}
              onOpenPersonalInterview={(piId) => {
                setLibScope({ kind: 'personalInterviews' })
                openLibTab({ kind: 'personalInterview', id: piId }, { newTab: true })
                setRoute({ kind: 'library' })
              }}
            />
            </div>
          </>
        )}
      </div>

      {sheetModal.open && (
        <SheetEditorModal
          board={board}
          editingSheet={sheetModal.editing}
          onSave={(sheet) => {
            const exists = board.sheets.some((s) => s.id === sheet.id)
            const nextSheets = exists
              ? board.sheets.map((s) => (s.id === sheet.id ? sheet : s))
              : [...board.sheets, sheet]
            void saveBoard({ ...board, sheets: nextSheets }, exists ? '已保存分表设置' : `已新建分表「${sheet.name}」`)
            if (!exists) setActiveSheetId(sheet.id)
          }}
          onClose={() => setSheetModal({ open: false, editing: null })}
        />
      )}

      {fieldModal.open && (
        <FieldEditorModal
          board={board}
          activeSheetId={activeSheetId}
          editingField={fieldModal.editing}
          onSave={(field) => {
            const exists = board.customFields.some((f) => f.id === field.id)
            const nextFields = exists
              ? board.customFields.map((f) => (f.id === field.id ? field : f))
              : [...board.customFields, field]
            void saveBoard({ ...board, customFields: nextFields }, exists ? '已更新字段' : `已新增字段「${field.name}」`)
          }}
          onDelete={(field) => {
            void saveBoard(
              { ...board, customFields: board.customFields.filter((f) => f.id !== field.id) },
              `已删除字段「${field.name}」`,
            )
          }}
          onClose={() => setFieldModal({ open: false, editing: null })}
        />
      )}

      {optionsModal.open && (
        <OptionsManagerModal
          board={board}
          initialGroup={optionsModal.group}
          onSaveBoard={(next) => void saveBoard(next)}
          onClose={() => setOptionsModal({ open: false, group: 'status' })}
        />
      )}

      {renameTarget && (
        <ColumnRenameModal
          defaultTitle={renameTarget.defaultTitle}
          currentTitle={renameTarget.currentTitle}
          onSave={(newTitle) => {
            const nextLabels = { ...(board.columnLabels ?? {}) }
            if (!newTitle || newTitle === renameTarget.defaultTitle) delete nextLabels[renameTarget.key]
            else nextLabels[renameTarget.key] = newTitle
            void saveBoard({
              ...board,
              columnLabels: Object.keys(nextLabels).length ? nextLabels : undefined,
            })
          }}
          onClose={() => setRenameTarget(null)}
        />
      )}

      {colMenu && (
        <div
          ref={colMenuRef}
          style={{ left: colMenu.x, top: colMenu.y }}
          className="fixed z-50 w-[210px] rounded-[10px] border border-dq-line bg-dq-surface p-1.5 shadow-xl text-[12px]"
        >
          <button
            type="button"
            onClick={() => {
              const target = colMenu
              const existing = activeFilters.find((f) => f.column === target.key)
              setColMenu(null)
              setFilterPopover({
                mode: 'column',
                column: target.key,
                filter: existing,
                x: target.x,
                y: target.y,
              })
            }}
            className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
          >
            <Filter className="h-3.5 w-3.5 text-dq-secondary" />
            <span>按此列筛选…</span>
          </button>
          {activeFilters.some((f) => f.column === colMenu.key) && (
            <button
              type="button"
              onClick={() => {
                removeFiltersForColumn(colMenu.key)
                setColMenu(null)
              }}
              className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-secondary hover:bg-dq-hover cursor-pointer"
            >
              <X className="h-3.5 w-3.5" />
              <span>清除此列筛选</span>
            </button>
          )}
          <div className="my-1 h-px bg-dq-line" />
          <button
            type="button"
            onClick={() => {
              setSort(colMenu.key, true)
              setColMenu(null)
            }}
            className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
          >
            <ArrowUp className="h-3.5 w-3.5 text-dq-secondary" />
            <span>{colMenu.key === 'appliedDate' ? '按时间从早到晚（升序）' : '升序排列'}</span>
          </button>
          <button
            type="button"
            onClick={() => {
              setSort(colMenu.key, false)
              setColMenu(null)
            }}
            className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
          >
            <ArrowDown className="h-3.5 w-3.5 text-dq-secondary" />
            <span>{colMenu.key === 'appliedDate' ? '按时间从晚到早（降序）' : '降序排列'}</span>
          </button>
          {sortKey === colMenu.key && (
            <button
              type="button"
              onClick={() => {
                setSort('updated', false)
                setColMenu(null)
              }}
              className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-secondary hover:bg-dq-hover cursor-pointer"
            >
              <X className="h-3.5 w-3.5" />
              <span>取消排序（恢复默认）</span>
            </button>
          )}
          {(colMenu.canMoveLeft || colMenu.canMoveRight || board.columnWidths?.[colMenu.key]) && (
            <>
              <div className="my-1 h-px bg-dq-line" />
              {colMenu.canMoveLeft && (
                <button
                  type="button"
                  onClick={() => {
                    moveColumn(colMenu.key, -1)
                    setColMenu(null)
                  }}
                  className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                >
                  <ArrowLeft className="h-3.5 w-3.5 text-dq-secondary" />
                  <span>向左移动此列</span>
                </button>
              )}
              {colMenu.canMoveRight && (
                <button
                  type="button"
                  onClick={() => {
                    moveColumn(colMenu.key, 1)
                    setColMenu(null)
                  }}
                  className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                >
                  <ArrowRight className="h-3.5 w-3.5 text-dq-secondary" />
                  <span>向右移动此列</span>
                </button>
              )}
              {board.columnWidths?.[colMenu.key] && (
                <button
                  type="button"
                  onClick={() => {
                    resetColWidth(colMenu.key)
                    setColMenu(null)
                  }}
                  className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                >
                  <RotateCcw className="h-3.5 w-3.5 text-dq-secondary" />
                  <span>重置此列宽度</span>
                </button>
              )}
            </>
          )}
          <div className="my-1 h-px bg-dq-line" />
          {colMenu.isCustom && colMenu.customField ? (
            <>
              <button
                type="button"
                onClick={() => {
                  const target = colMenu.customField!
                  setColMenu(null)
                  setFieldModal({ open: true, editing: target })
                }}
                className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
              >
                <Pencil className="h-3.5 w-3.5 text-dq-secondary" />
                <span>编辑字段…</span>
              </button>
              <button
                type="button"
                onClick={() => {
                  const target = colMenu.customField!
                  const delKey = `cf:${target.id}`
                  setColMenu(null)
                  const nextFilters = (board.filters ?? []).filter((f) => f.column !== delKey)
                  void saveBoard(
                    {
                      ...board,
                      customFields: board.customFields.filter((f) => f.id !== target.id),
                      sortKey: board.sortKey === delKey ? undefined : board.sortKey,
                      sortAscending: board.sortKey === delKey ? undefined : board.sortAscending,
                      filters: nextFilters.length > 0 ? nextFilters : undefined,
                    },
                    `已删除字段「${target.name}」`,
                  )
                }}
                className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-danger hover:bg-dq-hover cursor-pointer"
              >
                <Trash2 className="h-3.5 w-3.5" />
                <span>删除此字段</span>
              </button>
            </>
          ) : (
            <>
              <button
                type="button"
                onClick={() => {
                  const cur = board.columnLabels?.[colMenu.key] || colMenu.defaultTitle
                  setRenameTarget({ key: colMenu.key, defaultTitle: colMenu.defaultTitle, currentTitle: cur })
                  setColMenu(null)
                }}
                className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
              >
                <Pencil className="h-3.5 w-3.5 text-dq-secondary" />
                <span>重命名此列…</span>
              </button>
              {colMenu.optionsGroup && (
                <button
                  type="button"
                  onClick={() => {
                    const g = colMenu.optionsGroup!
                    setColMenu(null)
                    setOptionsModal({ open: true, group: g })
                  }}
                  className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                >
                  <Palette className="h-3.5 w-3.5 text-dq-secondary" />
                  <span>管理选项与配色…</span>
                </button>
              )}
              {currentSheet && (
                <button
                  type="button"
                  onClick={() => {
                    setColMenu(null)
                    setSheetModal({ open: true, editing: currentSheet })
                  }}
                  className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                >
                  <SlidersHorizontal className="h-3.5 w-3.5 text-dq-secondary" />
                  <span>设置当前分表默认值…</span>
                </button>
              )}
              {colMenu.canHide && (
                <>
                  <div className="my-1 h-px bg-dq-line" />
                  <button
                    type="button"
                    onClick={() => {
                      const nextHidden = Array.from(new Set([...(board.hiddenColumns ?? []), colMenu.key]))
                      setColMenu(null)
                      void saveBoard({ ...board, hiddenColumns: nextHidden })
                    }}
                    className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                  >
                    <EyeOff className="h-3.5 w-3.5 text-dq-secondary" />
                    <span>隐藏此列</span>
                  </button>
                </>
              )}
            </>
          )}
        </div>
      )}

      {rowMenu && (
        <div
          ref={rowMenuRef}
          style={{ left: rowMenu.x, top: rowMenu.y }}
          className="fixed z-50 w-[196px] rounded-[10px] border border-dq-line bg-dq-surface p-1.5 shadow-xl text-[12px]"
        >
          <button
            type="button"
            onClick={() => {
              const target = rowMenu.item
              setRowMenu(null)
              setSelectedId(target.id)
              setInspectorEditing(false)
              setShowInspector(true)
            }}
            className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
          >
            <Pencil className="h-3.5 w-3.5 text-dq-secondary" />
            <span>查看 / 编辑详情</span>
          </button>
          <button
            type="button"
            onClick={() => {
              const id = rowMenu.item.id
              setRowMenu(null)
              duplicateRecords([id])
            }}
            className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
          >
            <Copy className="h-3.5 w-3.5 text-dq-secondary" />
            <span>复制此条记录</span>
          </button>
          {(() => {
            const safeRowUrl = normalizeExternalUrl(rowMenu.item.url ?? '')
            return safeRowUrl ? (
              <a
                href={safeRowUrl}
                target="_blank"
                rel="noopener noreferrer"
                onClick={() => setRowMenu(null)}
                className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-ink hover:bg-dq-hover"
              >
                <ExternalLink className="h-3.5 w-3.5 text-dq-secondary" />
                <span>打开投递链接</span>
              </a>
            ) : null
          })()}
          <div className="my-1 h-px bg-dq-line" />
          <div className="px-2.5 py-1 text-[10.5px] font-semibold text-dq-secondary">快捷修改进度</div>
          <div className="max-h-[180px] space-y-0.5 overflow-y-auto">
            {(() => {
              const curId = resolveDisplayStatus(board, rowMenu.item).option.id
              return statusMenuOptions(board).map((opt) => {
                const active = curId === opt.id
                return (
                  <button
                    key={opt.id}
                    type="button"
                    onClick={() => {
                      const target = rowMenu.item
                      setRowMenu(null)
                      updateInlineStatus(target, opt.id)
                    }}
                    className={`flex w-full items-center justify-between gap-2 rounded-[7px] px-2.5 py-1 text-left text-dq-ink hover:bg-dq-hover cursor-pointer ${
                      active ? 'bg-dq-hover font-semibold' : ''
                    }`}
                  >
                    <span className="inline-flex items-center gap-1.5 truncate">
                      <span
                        className="h-1.5 w-1.5 shrink-0 rounded-full"
                        style={{ backgroundColor: getColorMeta(opt.color).dot }}
                      />
                      <span className="truncate">{opt.label}</span>
                    </span>
                    {active && <Check className="h-3 w-3 shrink-0 text-dq-accent" />}
                  </button>
                )
              })
            })()}
          </div>
          {board.sheets.length > 1 && (
            <>
              <div className="my-1 h-px bg-dq-line" />
              <div className="px-2.5 py-1 text-[10.5px] font-semibold text-dq-secondary">移动到分表</div>
              {board.sheets
                .filter((s) => s.id !== resolveSheetId(board, rowMenu.item))
                .map((s) => (
                  <button
                    key={s.id}
                    type="button"
                    onClick={() => {
                      const target = rowMenu.item
                      setRowMenu(null)
                      void patchRow(target, { sheetId: s.id }, `已移至「${s.name}」`)
                    }}
                    className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1 text-left text-dq-ink hover:bg-dq-hover cursor-pointer"
                  >
                    <FolderInput className="h-3.5 w-3.5 text-dq-secondary" />
                    <span className="truncate">{s.name}</span>
                  </button>
                ))}
            </>
          )}
          <div className="my-1 h-px bg-dq-line" />
          <button
            type="button"
            onClick={() => {
              const target = rowMenu.item
              setRowMenu(null)
              if (!confirm(`确定删除投递记录「${target.company || target.role}」吗？`)) return
              void run(() => interviewApi.deleteJobApplication(target.id), '已删除投递记录').then(() => {
                if (selectedId === target.id) {
                  setSelectedId(null)
                  setShowInspector(false)
                }
              })
            }}
            className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-left text-dq-danger hover:bg-dq-hover cursor-pointer"
          >
            <Trash2 className="h-3.5 w-3.5" />
            <span>删除记录…</span>
          </button>
        </div>
      )}

      {filterPopover && (
        <JobBoardFilterPopover
          state={filterPopover}
          board={board}
          sheetRows={sheetRows}
          columnOptions={filterableColumns}
          activeFilters={activeFilters}
          onUpsertFilter={upsertFilter}
          onRemoveFilter={removeFilter}
          onClearAll={clearAllFilters}
          onClose={() => setFilterPopover(null)}
        />
      )}
    </div>
  )
}

function SheetTabPill({
  label,
  count,
  dotColor,
  selected,
  onClick,
}: {
  label: string
  count: number
  dotColor: string
  selected: boolean
  onClick: () => void
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      className={`inline-flex items-center gap-1.5 rounded-[8px] border px-2.5 py-1.5 text-[12px] transition-all cursor-pointer ${
        selected
          ? 'border-dq-accent/45 bg-dq-surface font-semibold text-dq-ink shadow-xs'
          : 'border-dq-line bg-dq-canvas/55 font-medium text-dq-secondary hover:bg-dq-hover hover:text-dq-ink'
      }`}
    >
      <span className="h-[6.5px] w-[6.5px] rounded-full" style={{ backgroundColor: dotColor }} />
      <span>{label}</span>
      {(count > 0 || selected) && (
        <span className="dq-tabular rounded-full bg-dq-line/65 px-1.5 py-0.5 text-[10px] font-semibold leading-none text-dq-secondary">
          {count}
        </span>
      )}
    </button>
  )
}

function InlineStat({
  label,
  value,
  detail,
  color,
  active = false,
  title,
  onClick,
}: {
  label: string
  value: string
  detail?: string
  color: string
  active?: boolean
  title?: string
  onClick?: () => void
}) {
  const meta = getColorMeta(color)
  const content = (
    <>
      <span className="h-1.5 w-1.5 rounded-full" style={{ backgroundColor: meta.dot }} />
      <span className={`text-[11.5px] ${active ? 'font-semibold' : 'text-dq-secondary'}`}>{label}</span>
      <span className={`dq-tabular text-[13.5px] font-semibold ${active ? '' : 'text-dq-ink'}`}>{value}</span>
      {detail && <span className="dq-tabular text-[10px] font-medium text-dq-secondary">{detail}</span>}
    </>
  )
  if (!onClick) {
    return (
      <div title={title} className="inline-flex items-center gap-1.5 px-1.5 py-0.5">
        {content}
      </div>
    )
  }
  return (
    <button
      type="button"
      title={title}
      onClick={onClick}
      className={`inline-flex items-center gap-1.5 rounded-[6px] border px-1.5 py-0.5 transition-colors cursor-pointer ${
        active
          ? `${meta.pillClass} ${meta.activeRingClass}`
          : 'border-transparent hover:bg-dq-hover'
      }`}
    >
      {content}
    </button>
  )
}
