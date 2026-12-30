import type {
  JobApplication,
  JobApplicationTimelineEntry,
  JobBoard,
  JobBoardColor,
  JobBoardField,
  JobBoardFieldKind,
  JobBoardOption,
  JobBoardSheet,
  JobBoardStage,
  TimelineOutcome,
} from '@/lib/interviewTypes'

export const TODAY_TOKEN = '@today'
export const OFFER_DECLINED_STATUS_TOKEN = '__offer_declined__'

export function statusMenuOptions(board: JobBoard): JobBoardOption[] {
  const hasCustom = board.statusOptions.some((o) => {
    const l = o.label.toLowerCase()
    return (l.includes('offer') || l.includes('录用')) && l.includes('拒')
  })
  if (hasCustom) return board.statusOptions
  const out: JobBoardOption[] = []
  let inserted = false
  for (const opt of board.statusOptions) {
    out.push(opt)
    if (!inserted && resolveOptionStage(opt) === 'offer') {
      out.push({ id: OFFER_DECLINED_STATUS_TOKEN, label: `${opt.label}·已拒绝`, color: 'gray', stage: 'offer' })
      inserted = true
    }
  }
  if (!inserted) {
    out.push({ id: OFFER_DECLINED_STATUS_TOKEN, label: 'Offer·已拒绝', color: 'gray', stage: 'offer' })
  }
  return out
}

export function sortTimelineEntries<T extends { date: string; label: string; statusId?: string; outcome?: string }>(
  board: JobBoard | undefined,
  timeline: T[],
): T[] {
  if (timeline.length <= 1) return [...timeline]
  const entryRank = (e: T): number | null => {
    const opt = board ? resolveEntryStatusOption(board, e) : undefined
    if (opt) {
      const st = resolveOptionStage(opt)
      if (st === 'planned') return 0
      if (st === 'applied') return 10
      if (st === 'in_progress') return board && isWrittenTestEntry(board, e, opt) ? 25 : 20
      if (st === 'interview') {
        if (opt.id === 'interview_1') return 31
        if (opt.id === 'interview_2') return 32
        if (opt.id === 'interview_3') return 33
        if (opt.id === 'hr') return 34
        return 35
      }
      if (st === 'offer') return 50
      if (st === 'closed') return 60
    }
    const sid = (e.statusId ?? '').trim()
    const l = e.label.trim().toLowerCase()
    if (sid === 'planned' || l.includes('待投递')) return 0
    if (sid === 'applied' || l.includes('投递')) return 10
    if (sid === 'written_test' || l.includes('笔试') || l.includes('测评') || l.includes('机试')) return 25
    if (l.includes('初筛') || l.includes('评估')) return 20
    if (sid === 'interview_1' || l.includes('一面')) return 31
    if (sid === 'interview_2' || l.includes('二面') || l.includes('复试')) return 32
    if (sid === 'interview_3' || l.includes('三面') || l.includes('终面')) return 33
    if (sid === 'hr' || l.includes('hr')) return 34
    if (l.includes('面试') || l.includes('技术面') || l.includes('主管面') || l.includes('加面')) return 35
    if (sid === 'offer' || l.includes('offer') || l.includes('录用') || l.includes('意向')) return 50
    if (sid === 'rejected' || l.includes('已结束') || l.includes('未通过') || l.includes('淘汰')) return 60
    return null
  }
  const metas = timeline.map((entry) => {
    const s = entry.date.trim()
    const dayKey = s.length >= 10 ? s.slice(0, 10) : s
    let timeMinutes: number | null = null
    if (s.length > 10) {
      const sp = s.indexOf(' ')
      if (sp >= 0) {
        const [hs, ms] = s.slice(sp + 1).trim().split(':')
        const h = Number(hs)
        const m = Number(ms)
        if (Number.isInteger(h) && Number.isInteger(m) && h >= 0 && h <= 23 && m >= 0 && m <= 59) {
          timeMinutes = h * 60 + m
        }
      }
    }
    return { entry, dayKey, timeMinutes, rank: entryRank(entry) }
  })
  const days = Array.from(new Set(metas.map((m) => m.dayKey))).sort()
  const out: T[] = []
  for (const day of days) {
    const group = metas.filter((m) => m.dayKey === day)
    if (group.length <= 1 || !group.some((m) => m.timeMinutes !== null)) {
      for (const m of group) out.push(m.entry)
      continue
    }
    const virtuals = group.map((m, idx) => {
      if (m.timeMinutes !== null) return m.timeMinutes
      if (m.rank !== null && m.rank <= 20) return -100 + m.rank
      if (m.rank !== null && m.rank >= 50) return 1500 + m.rank
      const afterCandidates =
        m.rank !== null
          ? group.filter((t) => t.timeMinutes !== null && t.rank !== null && t.rank < m.rank!).map((t) => t.timeMinutes!)
          : []
      const beforeCandidates =
        m.rank !== null
          ? group.filter((t) => t.timeMinutes !== null && t.rank !== null && t.rank > m.rank!).map((t) => t.timeMinutes!)
          : []
      const afterTimed = afterCandidates.length ? Math.max(...afterCandidates) : undefined
      const beforeTimed = beforeCandidates.length ? Math.min(...beforeCandidates) : undefined
      if (afterTimed !== undefined && beforeTimed !== undefined && afterTimed < beforeTimed) {
        return (afterTimed + beforeTimed) / 2
      }
      if (afterTimed !== undefined) return afterTimed + 0.5
      if (beforeTimed !== undefined) return beforeTimed - 0.5
      for (let p = idx - 1; p >= 0; p--) {
        if (group[p].timeMinutes !== null) return group[p].timeMinutes! + 0.5
      }
      for (let f = idx + 1; f < group.length; f++) {
        if (group[f].timeMinutes !== null) return group[f].timeMinutes! - 0.5
      }
      return 720
    })
    const orderedIdx = group.map((_, i) => i).sort((a, b) => (virtuals[a] !== virtuals[b] ? virtuals[a] - virtuals[b] : a - b))
    for (const i of orderedIdx) out.push(group[i].entry)
  }
  return out
}

export const FEISHU_COLORS: Array<{
  id: JobBoardColor
  label: string
  dot: string
  pillClass: string
  activeRingClass: string
}> = [
  {
    id: 'blue',
    label: '飞书蓝',
    dot: '#1456F0',
    pillClass: 'bg-[#E8F1FF] text-[#1456F0] border-[#1456F0]/20 dark:bg-[#172D52] dark:text-[#73A8FF] dark:border-[#73A8FF]/25',
    activeRingClass: 'border-[#1456F0]/60 dark:border-[#73A8FF]/60',
  },
  {
    id: 'teal',
    label: '青碧',
    dot: '#0A7E78',
    pillClass: 'bg-[#E4F7F5] text-[#0A7E78] border-[#0A7E78]/20 dark:bg-[#13383B] dark:text-[#5AD6CC] dark:border-[#5AD6CC]/25',
    activeRingClass: 'border-[#0A7E78]/60 dark:border-[#5AD6CC]/60',
  },
  {
    id: 'green',
    label: '翡翠绿',
    dot: '#1F7A3E',
    pillClass: 'bg-[#E7F8EE] text-[#1F7A3E] border-[#1F7A3E]/20 dark:bg-[#143828] dark:text-[#5ED389] dark:border-[#5ED389]/25',
    activeRingClass: 'border-[#1F7A3E]/60 dark:border-[#5ED389]/60',
  },
  {
    id: 'amber',
    label: '琥珀黄',
    dot: '#9C6500',
    pillClass: 'bg-[#FDF4DC] text-[#9C6500] border-[#9C6500]/20 dark:bg-[#3B2F13] dark:text-[#F0C05A] dark:border-[#F0C05A]/25',
    activeRingClass: 'border-[#9C6500]/60 dark:border-[#F0C05A]/60',
  },
  {
    id: 'orange',
    label: '暖阳橙',
    dot: '#C2510A',
    pillClass: 'bg-[#FFEDE0] text-[#C2510A] border-[#C2510A]/20 dark:bg-[#402414] dark:text-[#FF9D5C] dark:border-[#FF9D5C]/25',
    activeRingClass: 'border-[#C2510A]/60 dark:border-[#FF9D5C]/60',
  },
  {
    id: 'red',
    label: '珊瑚红',
    dot: '#C9353F',
    pillClass: 'bg-[#FDE9EB] text-[#C9353F] border-[#C9353F]/20 dark:bg-[#421C24] dark:text-[#FF7D85] dark:border-[#FF7D85]/25',
    activeRingClass: 'border-[#C9353F]/60 dark:border-[#FF7D85]/60',
  },
  {
    id: 'pink',
    label: '莓果粉',
    dot: '#C22D74',
    pillClass: 'bg-[#FDEAF3] text-[#C22D74] border-[#C22D74]/20 dark:bg-[#401B32] dark:text-[#FF82BE] dark:border-[#FF82BE]/25',
    activeRingClass: 'border-[#C22D74]/60 dark:border-[#FF82BE]/60',
  },
  {
    id: 'purple',
    label: '葡萄紫',
    dot: '#6E38D5',
    pillClass: 'bg-[#F1ECFD] text-[#6E38D5] border-[#6E38D5]/20 dark:bg-[#2B1F4D] dark:text-[#B692FF] dark:border-[#B692FF]/25',
    activeRingClass: 'border-[#6E38D5]/60 dark:border-[#B692FF]/60',
  },
  {
    id: 'indigo',
    label: '靛青',
    dot: '#3A4CD1',
    pillClass: 'bg-[#ECEFFE] text-[#3A4CD1] border-[#3A4CD1]/20 dark:bg-[#1E2652] dark:text-[#8E9EFF] dark:border-[#8E9EFF]/25',
    activeRingClass: 'border-[#3A4CD1]/60 dark:border-[#8E9EFF]/60',
  },
  {
    id: 'gray',
    label: '高级灰',
    dot: '#55657D',
    pillClass: 'bg-[#EDF0F5] text-[#4E5969] border-[#4E5969]/15 dark:bg-[#1F2B3F] dark:text-[#9AA8BC] dark:border-[#9AA8BC]/25',
    activeRingClass: 'border-[#4E5969]/55 dark:border-[#9AA8BC]/55',
  },
]

export const STAGE_LABELS: Array<{ id: JobBoardStage; label: string }> = [
  { id: 'planned', label: '待投递' },
  { id: 'applied', label: '已投递' },
  { id: 'in_progress', label: '筛评 / 笔试' },
  { id: 'interview', label: '面试中' },
  { id: 'offer', label: 'Offer' },
  { id: 'closed', label: '未通过' },
]

export const FIELD_KIND_LABELS: Array<{ id: JobBoardFieldKind; label: string }> = [
  { id: 'text', label: '单行文本' },
  { id: 'note', label: '多行备注' },
  { id: 'select', label: '单选标签' },
  { id: 'multi_select', label: '多选标签' },
  { id: 'date', label: '日期时间' },
  { id: 'number', label: '数字' },
  { id: 'url', label: '跳转链接' },
]

export const DEFAULT_LOCATION_OPTIONS: JobBoardOption[] = [
  { id: '北京', label: '北京', color: 'orange' },
  { id: '上海', label: '上海', color: 'blue' },
  { id: '深圳', label: '深圳', color: 'teal' },
  { id: '杭州', label: '杭州', color: 'green' },
  { id: '广州', label: '广州', color: 'amber' },
  { id: '成都', label: '成都', color: 'purple' },
  { id: '南京', label: '南京', color: 'pink' },
  { id: '武汉', label: '武汉', color: 'indigo' },
  { id: '西安', label: '西安', color: 'red' },
  { id: '远程', label: '远程', color: 'gray' },
]

export function getColorMeta(color?: string) {
  const key = (color ?? '').trim().toLowerCase()
  return FEISHU_COLORS.find((c) => c.id === key) ?? FEISHU_COLORS[0]
}

export function stableColorForLabel(seed: string): JobBoardColor {
  const choices: JobBoardColor[] = ['blue', 'teal', 'green', 'amber', 'orange', 'red', 'pink', 'purple', 'indigo']
  let hash = 5381 >>> 0
  for (const ch of seed) {
    hash = (Math.imul(hash, 31) + (ch.codePointAt(0) ?? 0)) >>> 0
  }
  return choices[hash % choices.length]
}

export function todayDateKey(): string {
  const d = new Date()
  const y = d.getFullYear()
  const m = String(d.getMonth() + 1).padStart(2, '0')
  const day = String(d.getDate()).padStart(2, '0')
  return `${y}-${m}-${day}`
}

export function resolveDefaultToken(raw?: string): string {
  const clean = (raw ?? '').trim()
  return clean === TODAY_TOKEN ? todayDateKey() : clean
}

export function defaultJobBoard(): JobBoard {
  return {
    schemaVersion: 1,
    sheets: [
      {
        id: 'sheet-summer',
        name: '暑期实习',
        color: 'blue',
        defaultJobType: 'summer_intern',
        defaults: { status: 'applied', appliedDate: TODAY_TOKEN },
      },
      {
        id: 'sheet-daily',
        name: '日常实习',
        color: 'teal',
        defaultJobType: 'daily_intern',
        defaults: { status: 'applied', appliedDate: TODAY_TOKEN },
      },
      {
        id: 'sheet-autumn',
        name: '秋招',
        color: 'purple',
        defaultJobType: 'autumn_campus',
        defaults: { status: 'applied', appliedDate: TODAY_TOKEN },
      },
    ],
    statusOptions: [
      { id: 'planned', label: '待投递', color: 'gray', stage: 'planned' },
      { id: 'applied', label: '已投递', color: 'blue', stage: 'applied' },
      { id: 'written_test', label: '笔试测评', color: 'indigo', stage: 'in_progress' },
      { id: 'interview_1', label: '一面', color: 'purple', stage: 'interview' },
      { id: 'interview_2', label: '二面', color: 'pink', stage: 'interview' },
      { id: 'interview_3', label: '三面', color: 'orange', stage: 'interview' },
      { id: 'hr', label: 'HR面', color: 'amber', stage: 'interview' },
      { id: 'offer', label: 'Offer', color: 'green', stage: 'offer' },
      { id: 'rejected', label: '未通过', color: 'red', stage: 'closed' },
    ],
    channelOptions: [
      { id: '官网', label: '官网', color: 'blue' },
      { id: '内推', label: '内推', color: 'green' },
      { id: 'Boss直聘', label: 'Boss直聘', color: 'teal' },
      { id: '实习僧', label: '实习僧', color: 'orange' },
      { id: '牛客', label: '牛客', color: 'purple' },
      { id: '猎聘', label: '猎聘', color: 'amber' },
    ],
    locationOptions: DEFAULT_LOCATION_OPTIONS,
    jobTypeOptions: [
      { id: 'summer_intern', label: '暑期实习', color: 'blue' },
      { id: 'daily_intern', label: '日常实习', color: 'teal' },
      { id: 'autumn_campus', label: '秋招', color: 'purple' },
      { id: 'spring_campus', label: '春招', color: 'pink' },
      { id: 'social', label: '社招', color: 'orange' },
      { id: 'other', label: '其他', color: 'gray' },
    ],
    customFields: [],
    records: [],
  }
}

export function normalizeBoard(raw?: JobBoard): JobBoard {
  const def = defaultJobBoard()
  if (!raw) return def
  const out: JobBoard = {
    schemaVersion: raw.schemaVersion || 1,
    sheets: raw.sheets?.length ? raw.sheets : def.sheets,
    statusOptions: (raw.statusOptions?.length ? raw.statusOptions : def.statusOptions).map((opt) =>
      opt.id === 'rejected' && opt.label === '已结束' ? { ...opt, label: '未通过' } : opt,
    ),
    channelOptions: raw.channelOptions?.length ? raw.channelOptions : def.channelOptions,
    locationOptions: raw.locationOptions?.length ? raw.locationOptions : def.locationOptions,
    jobTypeOptions: raw.jobTypeOptions?.length ? raw.jobTypeOptions : def.jobTypeOptions,
    customFields: raw.customFields ?? [],
    records: raw.records ?? [],
    columnLabels: raw.columnLabels,
    hiddenColumns: raw.hiddenColumns,
    columnWidths: raw.columnWidths,
    columnOrder: raw.columnOrder,
    rowDensity: raw.rowDensity,
    sortKey: raw.sortKey,
    sortAscending: raw.sortAscending,
    filters: raw.filters,
    updatedAt: raw.updatedAt,
  }
  // Reconcile same-day timeline inversions, declined-offer stage, and unbound custom labels.
  out.records = (out.records ?? []).map((rec) => {
    if (!rec.timeline?.length) return rec
    const sorted = sortTimelineEntries(out, rec.timeline)
    const orderChanged = sorted.some((e, i) => e.id !== rec.timeline![i].id)
    if (orderChanged) {
      const healed = autoPassPrecedingTimelineNodes(out, sorted)
      const nextStatus = deriveStatusIdFromTimeline(out, healed, rec.status ?? 'applied')
      const nextStage = resolveOptionStage(resolveStatusOption(out, nextStatus))
      return {
        ...rec,
        timeline: healed,
        status: nextStatus,
        nextInterviewDate: nextStage === 'offer' || nextStage === 'closed' ? '' : rec.nextInterviewDate,
      }
    }
    const last = sorted[sorted.length - 1]
    if (!last) return rec
    const curStage = resolveOptionStage(resolveStatusOption(out, rec.status))
    if (last.outcome === 'declined') {
      const lastOpt = resolveEntryStatusOption(out, last)
      if (lastOpt && resolveOptionStage(lastOpt) === 'offer' && curStage === 'closed') {
        return { ...rec, status: lastOpt.id }
      }
    }
    if ((last.statusId ?? '').trim()) return rec
    if (curStage === 'closed' || curStage === 'offer') return rec
    if (inferStatusIdFromTimeline(out, last.label, last.outcome)) {
      const nextStatus = deriveStatusIdFromTimeline(out, sorted, rec.status ?? 'applied')
      if (nextStatus !== rec.status) return { ...rec, status: nextStatus }
    }
    return rec
  })
  return out
}

export function resolveSheetId(board: JobBoard, item: JobApplication): string {
  if (item.sheetId && board.sheets.some((s) => s.id === item.sheetId)) return item.sheetId
  return board.sheets[0]?.id ?? ''
}

export function resolveOptionStage(opt: JobBoardOption): JobBoardStage {
  const s = (opt.stage ?? '').trim() as JobBoardStage
  if (STAGE_LABELS.some((x) => x.id === s)) return s
  if (opt.id === 'applied') return 'applied'
  if (opt.id === 'written_test') return 'in_progress'
  if (['interview_1', 'interview_2', 'interview_3', 'hr'].includes(opt.id)) return 'interview'
  if (opt.id === 'offer') return 'offer'
  if (opt.id === 'rejected') return 'closed'
  return 'planned'
}

export function resolveStatusOption(board: JobBoard, raw?: string): JobBoardOption {
  const key = (raw ?? '').trim()
  if (key) {
    const hit = board.statusOptions.find((o) => o.id === key || o.label === key)
    if (hit) return hit
  }
  return board.statusOptions[0] ?? { id: 'planned', label: '待投递', color: 'gray', stage: 'planned' }
}

export function resolveEntryStatusOption(
  board: JobBoard,
  entry: { statusId?: string; label: string },
): JobBoardOption | undefined {
  if (entry.statusId) {
    const hit = board.statusOptions.find((o) => o.id === entry.statusId)
    if (hit) return hit
  }
  const lbl = entry.label.trim()
  const exact = board.statusOptions.find((o) => o.label === lbl || o.id === lbl)
  if (exact) return exact
  const inferred = inferStatusIdFromTimeline(board, lbl)
  return inferred ? board.statusOptions.find((o) => o.id === inferred) : undefined
}

export function deriveStatusIdFromTimeline(
  board: JobBoard,
  timeline: Array<{ date: string; label: string; statusId?: string; outcome?: string }>,
  fallback: string,
): string {
  const sorted = sortTimelineEntries(board, timeline)
  if (!sorted.length) return fallback
  const closedId = board.statusOptions.find((o) => resolveOptionStage(o) === 'closed')?.id ?? 'rejected'
  for (let i = sorted.length - 1; i >= 0; i--) {
    const e = sorted[i]
    const opt = resolveEntryStatusOption(board, e)
    const st = opt ? resolveOptionStage(opt) : undefined
    if (opt && st === 'closed') return opt.id
    if (e.outcome === 'fail') return closedId
    if (e.outcome === 'declined') {
      if (opt && st === 'offer') return opt.id
      return closedId
    }
    if (opt) return opt.id
  }
  return fallback
}

export function isWrittenTestEntry(
  board: JobBoard,
  entry: { statusId?: string; label: string },
  opt?: JobBoardOption,
): boolean {
  const resolved = opt ?? resolveEntryStatusOption(board, entry)
  if (resolved?.id === 'written_test') return true
  return entry.label.includes('笔试') || entry.label.includes('测评') || entry.label.includes('机试')
}

export function isTimelineEntryAwaitingResult(
  board: JobBoard,
  entry: { date: string; label: string; statusId?: string; outcome?: string },
  stageOverride?: JobBoardStage,
  now = new Date(),
): boolean {
  if (entry.outcome === 'pending') return true
  if (entry.outcome) return false
  const opt = resolveEntryStatusOption(board, entry)
  const stage = stageOverride ?? (opt ? resolveOptionStage(opt) : undefined)
  if (stage !== 'interview' && !(stage === 'in_progress' && isWrittenTestEntry(board, entry, opt))) {
    return false
  }
  const d = entry.date.trim()
  if (!d) return false
  const y = now.getFullYear()
  const m = String(now.getMonth() + 1).padStart(2, '0')
  const day = String(now.getDate()).padStart(2, '0')
  const today = `${y}-${m}-${day}`
  const nowFull = `${today} ${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`
  return d.length > 10 ? d < nowFull : d < today
}

function formatFailedStageLabel(rawLabel: string, opt?: JobBoardOption): string {
  const trimmed = rawLabel.trim()
  if (
    trimmed === '已投递' ||
    trimmed === '投递' ||
    (opt && resolveOptionStage(opt) === 'applied' && (!trimmed || trimmed === opt.label))
  ) {
    return '投递挂'
  }
  return trimmed.endsWith('挂') ? trimmed : `${trimmed}挂`
}

export function resolveTimelineEntryBadge(
  board: JobBoard,
  entry: { date: string; label: string; statusId?: string; outcome?: string },
  now = new Date(),
): { label: string; color: string; dotColor?: string } {
  const opt = resolveEntryStatusOption(board, entry)
  const rawLbl = entry.label.trim()
  const normalizedLbl =
    rawLbl === '已结束' && (entry.statusId === 'rejected' || opt?.id === 'rejected')
      ? opt?.label || '未通过'
      : rawLbl
  const base = normalizedLbl || opt?.label || '进度'
  if (entry.outcome === 'declined') {
    return { label: base.includes('拒绝') ? base : `${base}·已拒绝`, color: 'gray' }
  }
  if (entry.outcome === 'fail') {
    if ((opt && resolveOptionStage(opt) === 'closed') || base === '未通过' || base === '已结束') {
      return { label: base, color: 'red' }
    }
    return { label: formatFailedStageLabel(base, opt), color: 'red' }
  }
  const color = resolveTimelineColor(board, entry)
  if (entry.outcome === 'pass') {
    if (opt && resolveOptionStage(opt) === 'offer') {
      return { label: base.includes('接受') ? base : `${base}·已接受`, color, dotColor: 'green' }
    }
    return { label: base.endsWith('通过') ? base : `${base}通过`, color, dotColor: 'green' }
  }
  if (isTimelineEntryAwaitingResult(board, entry, undefined, now)) {
    return { label: base.includes('待结果') ? base : `${base}·待结果`, color, dotColor: 'amber' }
  }
  return { label: base, color }
}

export function resolveDisplayStatus(
  board: JobBoard,
  item: JobApplication,
  now = new Date(),
): { option: JobBoardOption; dotColor?: string } {
  const base = resolveStatusOption(board, item.status)
  const stage = resolveOptionStage(base)
  const tl = sortTimelineEntries(board, item.timeline ?? [])
  if (stage === 'closed') {
    const declined = [...tl].reverse().find((e) => e.outcome === 'declined')
    if (declined) {
      const lbl = declined.label.trim()
      const display = !lbl ? '已拒绝' : lbl.includes('拒绝') ? lbl : `${lbl}·已拒绝`
      return { option: { ...base, label: display, color: 'gray' } }
    }
    const failed = [...tl].reverse().find((e) => {
      if (e.outcome !== 'fail') return false
      const opt = resolveEntryStatusOption(board, e)
      if (opt && resolveOptionStage(opt) === 'closed') return false
      const lbl = e.label.trim()
      return Boolean(lbl) && lbl !== base.label && lbl !== '已结束' && lbl !== '未通过'
    })
    if (failed) {
      const opt = resolveEntryStatusOption(board, failed)
      return { option: { ...base, label: formatFailedStageLabel(failed.label, opt) } }
    }
    if (base.id === 'rejected') {
      const prev = [...tl].reverse().find((e) => {
        const opt = resolveEntryStatusOption(board, e)
        if (opt) {
          const st = resolveOptionStage(opt)
          return st === 'in_progress' || st === 'interview'
        }
        const lbl = e.label.trim()
        return Boolean(lbl) && lbl !== base.label && lbl !== '已结束' && lbl !== '未通过'
      })
      if (prev) {
        const opt = resolveEntryStatusOption(board, prev)
        const lbl = prev.label.trim()
        if (lbl && lbl !== base.label) {
          return { option: { ...base, label: formatFailedStageLabel(lbl, opt) } }
        }
      }
      const hasAppliedStage =
        tl.some((e) => {
          const opt = resolveEntryStatusOption(board, e)
          return Boolean(opt && resolveOptionStage(opt) === 'applied')
        }) || Boolean((item.appliedDate ?? '').trim())
      if (hasAppliedStage) {
        return { option: { ...base, label: '投递挂' } }
      }
    }
  } else if (stage === 'offer') {
    const last = tl[tl.length - 1]
    if (last) {
      const lbl = last.label.trim() || base.label
      if (last.outcome === 'declined') {
        const text = lbl.includes('拒绝') ? lbl : `${lbl}·已拒绝`
        return { option: { ...base, id: OFFER_DECLINED_STATUS_TOKEN, label: text, color: 'gray' } }
      }
      if (last.outcome === 'pass') {
        const text = lbl.includes('接受') ? lbl : `${lbl}·已接受`
        return { option: { ...base, label: text }, dotColor: 'green' }
      }
      if (last.outcome === 'pending') {
        const text = lbl.includes('待结果') ? lbl : `${lbl}·待结果`
        return { option: { ...base, label: text }, dotColor: 'amber' }
      }
    }
  } else {
    const last = tl[tl.length - 1]
    if (last) {
      const lbl = last.label.trim()
      const lastOpt = resolveEntryStatusOption(board, last)
      const unbound = !(last.statusId ?? '').trim()
      const isAligned = lastOpt?.id === base.id || last.label === base.label
      const isUnmapped = !lastOpt
      if (lbl && (isAligned || unbound || isUnmapped)) {
        const target = (unbound ? lastOpt : undefined) ?? base
        const targetStage = resolveOptionStage(target)
        if (targetStage !== 'closed' && targetStage !== 'offer' && (isUnmapped || targetStage !== 'planned')) {
          if (last.outcome === 'pass') {
            return { option: { ...target, label: lbl.endsWith('通过') ? lbl : `${lbl}通过` }, dotColor: 'green' }
          }
          if (isTimelineEntryAwaitingResult(board, last, targetStage, now)) {
            return {
              option: { ...target, label: lbl.includes('待结果') ? lbl : `${lbl}·待结果` },
              dotColor: 'amber',
            }
          }
          if (lbl !== target.label) {
            return { option: { ...target, label: lbl } }
          }
          if (target.id !== base.id) {
            return { option: target }
          }
        }
      }
    } else if (stage === 'interview' && item.nextInterviewDate?.trim()) {
      const synthetic = {
        date: normalizeTimelineDate(item.nextInterviewDate),
        label: base.label,
        statusId: base.id,
      }
      if (isTimelineEntryAwaitingResult(board, synthetic, 'interview', now)) {
        return { option: { ...base, label: `${base.label}·待结果` }, dotColor: 'amber' }
      }
    }
  }
  return { option: base }
}

export interface SummaryStatusPill {
  id: string
  label: string
  color: string
  count: number
  filterValues: string[]
}

export function isWrittenTestOption(opt: JobBoardOption): boolean {
  if (opt.id === 'written_test') return true
  return opt.label.includes('笔试') || opt.label.includes('测评') || opt.label.includes('机试')
}

export function isScreeningStatusOption(opt: JobBoardOption): boolean {
  return resolveOptionStage(opt) === 'in_progress' && !isWrittenTestOption(opt)
}

export function buildSummaryStatusPills(board: JobBoard, rows: JobApplication[]): SummaryStatusPill[] {
  const allScreeningOpts = board.statusOptions.filter(isScreeningStatusOption)
  const allScreeningIds = allScreeningOpts.map((o) => o.id)
  const countsById = new Map<string, number>()
  for (const r of rows) {
    const sid = resolveStatusOption(board, r.status).id
    countsById.set(sid, (countsById.get(sid) ?? 0) + 1)
  }
  const activeScreening = allScreeningOpts.filter((o) => (countsById.get(o.id) ?? 0) > 0)
  const screeningTotal = activeScreening.reduce((acc, o) => acc + (countsById.get(o.id) ?? 0), 0)

  const out: SummaryStatusPill[] = []
  let emittedScreening = false
  for (const opt of board.statusOptions) {
    if (isScreeningStatusOption(opt)) {
      if (emittedScreening) continue
      emittedScreening = true
      if (screeningTotal <= 0 || !activeScreening.length) continue
      const firstActive = activeScreening[0]
      let label: string
      if (activeScreening.length === 1) {
        label = firstActive.label
      } else if (
        activeScreening.length === 2 &&
        activeScreening[0].label.length <= 3 &&
        activeScreening[1].label.length <= 3
      ) {
        label = `${activeScreening[0].label}/${activeScreening[1].label}`
      } else {
        const hasEval = activeScreening.some((o) => o.label.includes('评'))
        const hasScreen = activeScreening.some((o) => o.label.includes('筛'))
        label = hasEval && hasScreen ? '初筛/评估' : hasScreen ? '简历筛选' : `${firstActive.label}/筛评`
      }
      out.push({
        id: 'group:screening',
        label,
        color: firstActive.color,
        count: screeningTotal,
        filterValues: allScreeningIds,
      })
    } else {
      const count = countsById.get(opt.id) ?? 0
      if (count > 0) {
        out.push({ id: opt.id, label: opt.label, color: opt.color, count, filterValues: [opt.id] })
      }
    }
  }
  return out
}

export function isDeclinedOfferRecord(board: JobBoard, item: JobApplication): boolean {
  if (resolveOptionStage(resolveStatusOption(board, item.status)) !== 'offer') return false
  const tl = sortTimelineEntries(board, item.timeline ?? [])
  return tl[tl.length - 1]?.outcome === 'declined'
}

export function resolveDisplayStatusOption(board: JobBoard, item: JobApplication): JobBoardOption {
  return resolveDisplayStatus(board, item).option
}

export function autoPassPrecedingTimelineNodes(
  board: JobBoard,
  timeline: JobApplicationTimelineEntry[],
): JobApplicationTimelineEntry[] {
  const tl = sortTimelineEntries(
    board,
    timeline.map((e) => ({ ...e })),
  )
  if (tl.length < 2) return tl
  let hasActiveSuccessor = false
  for (let i = tl.length - 1; i >= 0; i--) {
    const opt = resolveEntryStatusOption(board, tl[i])
    const stage = opt ? resolveOptionStage(opt) : undefined
    if (
      hasActiveSuccessor &&
      (!tl[i].outcome || tl[i].outcome === 'pending') &&
      stage !== 'closed' &&
      stage !== 'offer' &&
      stage !== 'planned'
    ) {
      tl[i] = { ...tl[i], outcome: 'pass' }
    }
    if (stage === 'offer' || (stage !== 'closed' && stage !== 'planned' && tl[i].outcome !== 'declined')) {
      hasActiveSuccessor = true
    }
  }
  return tl
}

export function applyStatusSelection(
  board: JobBoard,
  item: JobApplication,
  statusToken: string,
  today: string,
): Pick<JobApplication, 'status' | 'appliedDate' | 'nextInterviewDate' | 'timeline'> & { displayLabel: string } {
  if (statusToken === OFFER_DECLINED_STATUS_TOKEN) {
    const offerOpt =
      board.statusOptions.find((o) => resolveOptionStage(o) === 'offer') ?? {
        id: 'offer',
        label: 'Offer',
        color: 'green',
        stage: 'offer',
      }
    const nextApplied = !(item.appliedDate ?? '').trim() ? today : item.appliedDate
    const tl = sortTimelineEntries(board, item.timeline ?? [])
    const last = tl[tl.length - 1]
    const lastOpt = last ? resolveEntryStatusOption(board, last) : undefined
    let nextTimeline: JobApplicationTimelineEntry[]
    if (last && lastOpt && resolveOptionStage(lastOpt) === 'offer') {
      const copy = [...tl]
      copy[copy.length - 1] = { ...last, outcome: 'declined' }
      nextTimeline = autoPassPrecedingTimelineNodes(board, copy)
    } else {
      const lastDay = last?.date.trim().slice(0, 10) ?? ''
      const effDay = lastDay > today ? lastDay : today
      nextTimeline = autoPassPrecedingTimelineNodes(board, [
        ...tl,
        {
          id: `tl-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 5)}`,
          date: effDay,
          label: offerOpt.label,
          statusId: offerOpt.id,
          outcome: 'declined',
        },
      ])
    }
    return {
      status: offerOpt.id,
      appliedDate: nextApplied,
      nextInterviewDate: '',
      timeline: nextTimeline,
      displayLabel: `${offerOpt.label}·已拒绝`,
    }
  }
  const opt = resolveStatusOption(board, statusToken)
  const stage = resolveOptionStage(opt)
  const nextApplied = stage !== 'planned' && !(item.appliedDate ?? '').trim() ? today : item.appliedDate
  const nextInterviewDate = stage === 'offer' || stage === 'closed' ? '' : item.nextInterviewDate
  if (stage === 'offer' && item.timeline?.length) {
    const tl = sortTimelineEntries(board, item.timeline)
    const last = tl[tl.length - 1]
    const lastOpt = last ? resolveEntryStatusOption(board, last) : undefined
    if (last && lastOpt && resolveOptionStage(lastOpt) === 'offer' && last.outcome === 'declined') {
      const copy = [...tl]
      copy[copy.length - 1] = { ...last, outcome: undefined }
      return {
        status: opt.id,
        appliedDate: nextApplied,
        nextInterviewDate,
        timeline: copy,
        displayLabel: opt.label,
      }
    }
  }
  const nextTimeline =
    item.status !== opt.id ? syncTimelineForStatusChange(board, item.timeline, opt, today) : item.timeline
  return {
    status: opt.id,
    appliedDate: nextApplied,
    nextInterviewDate,
    timeline: nextTimeline,
    displayLabel: opt.label,
  }
}

export interface EditableStatusOutcomeContext {
  targetEntryId: string | null
  stageLabel: string
  isOfferStage: boolean
  currentOutcome: TimelineOutcome
  effectiveOutcome: TimelineOutcome
  isAutoAwaiting: boolean
}

function isTimelineEntryPastAwaiting(
  board: JobBoard,
  entry: { date: string; label: string; statusId?: string; outcome?: string },
  stageOverride?: JobBoardStage,
  now = new Date(),
): boolean {
  return isTimelineEntryAwaitingResult(board, { ...entry, outcome: undefined }, stageOverride, now)
}

export function editableStatusOutcomeContext(
  board: JobBoard,
  item: JobApplication,
  now = new Date(),
): EditableStatusOutcomeContext | null {
  const base = resolveStatusOption(board, item.status)
  const baseStage = resolveOptionStage(base)
  if (baseStage === 'planned') return null
  const tl = sortTimelineEntries(board, item.timeline ?? [])

  if (baseStage === 'closed') {
    const last = tl[tl.length - 1]
    if (!last) return null
    const lastOpt = resolveEntryStatusOption(board, last)
    const lastStage = lastOpt ? resolveOptionStage(lastOpt) : undefined
    if (lastStage === 'closed') return null
    if (last.outcome !== 'fail' && last.outcome !== 'declined') return null
    const lbl = last.label.trim()
    const autoAwaiting = isTimelineEntryPastAwaiting(board, last, lastStage, now)
    const currentOutcome: TimelineOutcome = last.outcome ?? ''
    return {
      targetEntryId: last.id,
      stageLabel: lbl || lastOpt?.label || base.label,
      isOfferStage: lastStage === 'offer',
      currentOutcome,
      effectiveOutcome: currentOutcome || (autoAwaiting ? 'pending' : ''),
      isAutoAwaiting: autoAwaiting,
    }
  }

  if (baseStage === 'offer') {
    const last = tl[tl.length - 1]
    const lastOpt = last ? resolveEntryStatusOption(board, last) : undefined
    if (last && ((lastOpt && resolveOptionStage(lastOpt) === 'offer') || last.label === base.label)) {
      const lbl = last.label.trim()
      const currentOutcome: TimelineOutcome = last.outcome ?? ''
      return {
        targetEntryId: last.id,
        stageLabel: lbl || base.label,
        isOfferStage: true,
        currentOutcome,
        effectiveOutcome: currentOutcome,
        isAutoAwaiting: false,
      }
    }
    return {
      targetEntryId: null,
      stageLabel: base.label,
      isOfferStage: true,
      currentOutcome: '',
      effectiveOutcome: '',
      isAutoAwaiting: false,
    }
  }

  const last = tl[tl.length - 1]
  if (last) {
    const lbl = last.label.trim()
    const lastOpt = resolveEntryStatusOption(board, last)
    const unbound = !(last.statusId ?? '').trim()
    const isAligned = lastOpt?.id === base.id || last.label === base.label
    const isUnmapped = !lastOpt
    if (lbl && (isAligned || unbound || isUnmapped)) {
      const target = (unbound ? lastOpt : undefined) ?? base
      const targetStage = resolveOptionStage(target)
      if (targetStage !== 'closed' && targetStage !== 'offer' && (isUnmapped || targetStage !== 'planned')) {
        const autoAwaiting = isTimelineEntryPastAwaiting(board, last, targetStage, now)
        const currentOutcome: TimelineOutcome = last.outcome ?? ''
        return {
          targetEntryId: last.id,
          stageLabel: lbl,
          isOfferStage: false,
          currentOutcome,
          effectiveOutcome: currentOutcome || (autoAwaiting ? 'pending' : ''),
          isAutoAwaiting: autoAwaiting,
        }
      }
    }
  }

  let autoAwaiting = false
  if (baseStage === 'interview' && (item.nextInterviewDate ?? '').trim()) {
    autoAwaiting = isTimelineEntryPastAwaiting(
      board,
      {
        date: normalizeTimelineDate(item.nextInterviewDate ?? ''),
        label: base.label,
        statusId: base.id,
      },
      'interview',
      now,
    )
  }
  return {
    targetEntryId: null,
    stageLabel: base.label,
    isOfferStage: false,
    currentOutcome: '',
    effectiveOutcome: autoAwaiting ? 'pending' : '',
    isAutoAwaiting: autoAwaiting,
  }
}

export function applyStatusOutcome(
  board: JobBoard,
  item: JobApplication,
  outcome: TimelineOutcome,
  today: string,
  now = new Date(),
): Pick<JobApplication, 'status' | 'appliedDate' | 'nextInterviewDate' | 'timeline'> | null {
  const ctx = editableStatusOutcomeContext(board, item, now)
  if (!ctx) return null
  const cleanOutcome: TimelineOutcome | undefined =
    outcome === 'pending' || outcome === 'pass' || outcome === 'fail' || outcome === 'declined' ? outcome : undefined
  const base = resolveStatusOption(board, item.status)
  const baseStage = resolveOptionStage(base)
  let tl = sortTimelineEntries(board, item.timeline ?? [])

  if (ctx.targetEntryId) {
    const idx = tl.findIndex((e) => e.id === ctx.targetEntryId)
    if (idx >= 0) {
      tl = tl.map((e, i) => (i === idx ? { ...e, outcome: cleanOutcome } : e))
    }
  } else {
    const nextRaw = (item.nextInterviewDate ?? '').trim()
    const lastDay = tl[tl.length - 1]?.date.trim().slice(0, 10) ?? ''
    const effDay = lastDay > today ? lastDay : today
    const entryDate =
      nextRaw && (baseStage === 'interview' || baseStage === 'in_progress') ? normalizeTimelineDate(nextRaw) : effDay
    tl = [
      ...tl,
      {
        id: `tl-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 5)}`,
        date: entryDate,
        label: base.label,
        statusId: base.id,
        outcome: cleanOutcome,
      },
    ]
  }

  tl = autoPassPrecedingTimelineNodes(board, tl)
  const fallbackStatus =
    baseStage === 'closed' && cleanOutcome !== 'fail' && cleanOutcome !== 'declined'
      ? (board.statusOptions.find((o) => resolveOptionStage(o) === 'in_progress')?.id ?? 'applied')
      : (item.status ?? 'applied')
  const nextStatus = deriveStatusIdFromTimeline(board, tl, fallbackStatus)
  const nextStage = resolveOptionStage(resolveStatusOption(board, nextStatus))
  const nextInterviewDate = nextStage === 'offer' || nextStage === 'closed' ? '' : item.nextInterviewDate
  let nextApplied = item.appliedDate
  if (nextStage !== 'planned' && !(nextApplied ?? '').trim()) {
    const appliedNode = tl.find((e) => e.statusId === 'applied' || e.label.includes('投递')) ?? tl[0]
    nextApplied = appliedNode?.date ? appliedNode.date.slice(0, 10) : today
  }
  return {
    status: nextStatus,
    appliedDate: nextApplied,
    nextInterviewDate,
    timeline: tl,
  }
}

export function syncTimelineForStatusChange(
  board: JobBoard,
  timeline: JobApplicationTimelineEntry[] | undefined,
  opt: JobBoardOption,
  today: string,
): JobApplicationTimelineEntry[] {
  const tl = sortTimelineEntries(board, timeline ?? [])
  const last = tl[tl.length - 1]
  const lastDay = last?.date.trim().slice(0, 10) ?? ''
  const effDay = lastDay > today ? lastDay : today
  if (last && last.date.startsWith(effDay) && (last.statusId === opt.id || last.label === opt.label)) {
    if (resolveOptionStage(opt) === 'offer' && last.outcome === 'declined') {
      const copy = [...tl]
      copy[copy.length - 1] = { ...last, outcome: undefined }
      return autoPassPrecedingTimelineNodes(board, copy)
    }
    return autoPassPrecedingTimelineNodes(board, tl)
  }
  const optIdx = board.statusOptions.findIndex((o) => o.id === opt.id)
  if (last && last.date === today && !last.outcome && !(last.note ?? '').trim()) {
    const lastOpt = resolveEntryStatusOption(board, last)
    const lastStage = lastOpt ? resolveOptionStage(lastOpt) : undefined
    const lastIdx = lastOpt ? board.statusOptions.findIndex((o) => o.id === lastOpt.id) : -1
    const isRollback = lastIdx >= 0 && optIdx >= 0 && optIdx < lastIdx
    const isSameInProgress = lastStage === 'in_progress' && resolveOptionStage(opt) === 'in_progress'
    if (lastStage !== 'applied' && lastStage !== 'planned' && (isRollback || isSameInProgress)) {
      if (tl.length >= 2) {
        const prev = tl[tl.length - 2]
        if (prev.date.startsWith(today) && (prev.statusId === opt.id || prev.label === opt.label)) {
          const popped = tl.slice(0, -1)
          const tail = popped[popped.length - 1]
          if (tail.outcome === 'pass') popped[popped.length - 1] = { ...tail, outcome: undefined }
          return popped
        }
      }
      const replaced = [...tl]
      replaced[replaced.length - 1] = { id: last.id, date: today, label: opt.label, statusId: opt.id }
      return autoPassPrecedingTimelineNodes(board, replaced)
    }
  }
  return autoPassPrecedingTimelineNodes(board, [
    ...tl,
    {
      id: `tl-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 5)}`,
      date: effDay,
      label: opt.label,
      statusId: opt.id,
    },
  ])
}

export function resolveTimelineColumnDisplay(board: JobBoard, item: JobApplication): {
  primaryText: string
  upcomingLabel?: string
  isUpcoming: boolean
  isClosed: boolean
  sortDate: string
  tooltip: string
  targetTimelineEntryId?: string
} {
  const now = new Date()
  const today = todayDateKey()
  const nowFull = `${today} ${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`
  const tl = sortTimelineEntries(board, item.timeline ?? [])
  const tooltip = tl
    .map((e) => {
      const s =
        e.outcome === 'pending'
          ? '(待结果)'
          : e.outcome === 'pass'
            ? '(通过)'
            : e.outcome === 'fail'
              ? '(挂)'
              : e.outcome === 'declined'
                ? '(已拒绝)'
                : ''
      return `${shortTimelineDate(e.date, today)} ${e.label}${s}`
    })
    .join(' → ')
  const statusStage = resolveOptionStage(resolveStatusOption(board, item.status))
  const isClosed = statusStage === 'closed'

  if (!isClosed && statusStage !== 'offer') {
    let upcoming = tl.find((entry) => {
      if (entry.outcome) return false
      const opt = resolveEntryStatusOption(board, entry)
      const st = opt ? resolveOptionStage(opt) : undefined
      if (st !== 'in_progress' && st !== 'interview') return false
      const d = entry.date.trim()
      return d.length > 10 ? d >= nowFull : d > today
    })
    if (!upcoming && tl.length > 0) {
      const last = tl[tl.length - 1]
      const opt = resolveEntryStatusOption(board, last)
      const st = opt ? resolveOptionStage(opt) : undefined
      if (!last.outcome && st === 'interview' && last.date.trim() === today) {
        upcoming = last
      }
    }
    if (upcoming) {
      return {
        primaryText: shortTimelineDate(upcoming.date, today),
        upcomingLabel: upcoming.label,
        isUpcoming: true,
        isClosed: false,
        sortDate: upcoming.date,
        tooltip,
        targetTimelineEntryId: upcoming.id,
      }
    }
  }
  if (tl.length > 0) {
    const last = tl[tl.length - 1]
    return {
      primaryText: shortTimelineDate(last.date, today),
      isUpcoming: false,
      isClosed,
      sortDate: last.date,
      tooltip,
      targetTimelineEntryId: last.id,
    }
  }
  const fallback = item.appliedDate || item.createdAt.slice(0, 10)
  return {
    primaryText: shortTimelineDate(fallback, today),
    isUpcoming: false,
    isClosed,
    sortDate: fallback,
    tooltip,
    targetTimelineEntryId: undefined,
  }
}

export function applyInlineDateEdit(
  board: JobBoard,
  item: JobApplication,
  targetTimelineEntryId: string | undefined,
  newDate: string,
): Partial<JobApplication> {
  const trimmed = newDate.trim()
  if (targetTimelineEntryId && item.timeline?.some((e) => e.id === targetTimelineEntryId)) {
    if (!trimmed) return {}
    const normalized = normalizeTimelineDate(trimmed)
    const nextTimeline = sortTimelineEntries(
      board,
      item.timeline.map((e) => (e.id === targetTimelineEntryId ? { ...e, date: normalized } : e)),
    )
    const derivedStatus = deriveStatusIdFromTimeline(board, nextTimeline, item.status ?? 'applied')
    const appliedNode =
      nextTimeline.find((e) => e.statusId === 'applied' || e.label.includes('投递')) ?? nextTimeline[0]
    return {
      timeline: nextTimeline,
      status: derivedStatus,
      appliedDate: appliedNode?.date ? appliedNode.date.slice(0, 10) : item.appliedDate,
    }
  }
  return { appliedDate: trimmed ? normalizeTimelineDate(trimmed) : '' }
}

export function inferStatusIdFromTimeline(
  board: JobBoard,
  label: string,
  outcome?: string,
): string | undefined {
  const closedId = board.statusOptions.find((o) => resolveOptionStage(o) === 'closed')?.id ?? 'rejected'
  const offerId = board.statusOptions.find((o) => resolveOptionStage(o) === 'offer')?.id ?? 'offer'
  if (outcome === 'fail') return closedId
  const clean = label.trim()
  const lower = clean.toLowerCase()
  const isOfferWord =
    lower.includes('offer') || lower.includes('oc') || lower.includes('录用') || lower.includes('意向')
  if (outcome === 'declined') {
    return isOfferWord ? offerId : closedId
  }
  if (!clean) return undefined
  const exact = board.statusOptions.find((o) => o.label === clean || o.id === clean)
  if (exact) return exact.id
  if (clean.endsWith('挂') || lower.includes('淘汰') || lower.includes('未通过') || lower.includes('不匹配')) {
    return closedId
  }
  if (lower.includes('拒绝') || lower.startsWith('拒')) {
    return isOfferWord ? offerId : closedId
  }
  // Match custom/built-in option labels contained in the node label (longest wins; ties favor later stage).
  let bestSub: { id: string; length: number } | undefined
  for (const opt of board.statusOptions) {
    const optLower = opt.label.trim().toLowerCase()
    if (optLower.length < 2 || !lower.includes(optLower)) continue
    if (!bestSub || optLower.length >= bestSub.length) {
      bestSub = { id: opt.id, length: optLower.length }
    }
  }
  if (bestSub) return bestSub.id
  if (isOfferWord) {
    return offerId
  }
  if (lower.includes('hr')) return board.statusOptions.find((o) => o.id === 'hr')?.id
  if (lower.includes('三面') || lower.includes('终面')) {
    return (
      board.statusOptions.find((o) => o.id === 'interview_3')?.id ??
      board.statusOptions.find((o) => resolveOptionStage(o) === 'interview')?.id
    )
  }
  if (lower.includes('二面') || lower.includes('复试')) {
    return (
      board.statusOptions.find((o) => o.id === 'interview_2')?.id ??
      board.statusOptions.find((o) => resolveOptionStage(o) === 'interview')?.id
    )
  }
  if (
    ['一面', '面试', '技术面', '主管面', '总监面', '交叉面', '群面', '加面', '专业面', '综合面', '业务面', '四面'].some((k) =>
      lower.includes(k),
    )
  ) {
    return (
      board.statusOptions.find((o) => o.id === 'interview_1')?.id ??
      board.statusOptions.find((o) => resolveOptionStage(o) === 'interview')?.id
    )
  }
  if (lower.includes('笔试') || lower.includes('测评') || lower.includes('机试')) {
    return board.statusOptions.find((o) => o.id === 'written_test')?.id
  }
  if (lower.includes('投递') || lower.includes('初筛')) return board.statusOptions.find((o) => o.id === 'applied')?.id
  return undefined
}

export function resolveOption(options: JobBoardOption[], raw?: string): JobBoardOption | null {
  const key = (raw ?? '').trim()
  if (!key) return null
  return options.find((o) => o.id === key || o.label === key) ?? { id: key, label: key, color: stableColorForLabel(key) }
}

const MULTI_DELIM_RE = /[/／,，、|\n]+/

export function parseMultiValues(raw?: string): string[] {
  const clean = (raw ?? '').trim()
  if (!clean) return []
  let items: string[] = []
  if (clean.startsWith('[')) {
    try {
      const parsed = JSON.parse(clean)
      if (Array.isArray(parsed)) items = parsed.map((v) => String(v ?? ''))
    } catch {
      items = clean.split(MULTI_DELIM_RE)
    }
  } else {
    items = clean.split(MULTI_DELIM_RE)
  }
  const seen = new Set<string>()
  const out: string[] = []
  for (const item of items) {
    const t = item.trim()
    if (t && !seen.has(t)) {
      seen.add(t)
      out.push(t)
    }
  }
  return out
}

export function formatMultiValues(values: string[]): string {
  const seen = new Set<string>()
  const cleaned: string[] = []
  for (const item of values) {
    const t = item.trim()
    if (t && !seen.has(t)) {
      seen.add(t)
      cleaned.push(t)
    }
  }
  if (!cleaned.length) return ''
  const needsJSON = cleaned.some((v) => MULTI_DELIM_RE.test(v) || v.startsWith('['))
  return needsJSON ? JSON.stringify(cleaned) : cleaned.join(' / ')
}

export function resolveMultiOptions(options: JobBoardOption[], raw?: string): JobBoardOption[] {
  return parseMultiValues(raw).map(
    (key) =>
      options.find((o) => o.id === key || o.label === key) ?? {
        id: key,
        label: key,
        color: stableColorForLabel(key),
      },
  )
}

export function resolvedLocationOptions(board: JobBoard): JobBoardOption[] {
  return board.locationOptions?.length ? board.locationOptions : DEFAULT_LOCATION_OPTIONS
}

export function visibleCustomFields(board: JobBoard, activeSheetId: string | null): JobBoardField[] {
  if (!activeSheetId) return board.customFields
  return board.customFields.filter((f) => !f.sheetId || f.sheetId === activeSheetId)
}

export function sheetDefaultValue(sheet: JobBoardSheet | undefined, key: string): string {
  if (!sheet) return ''
  const raw = sheet.defaults?.[key]
  if (raw && raw.trim()) return resolveDefaultToken(raw)
  if (key === 'jobType' && sheet.defaultJobType) return sheet.defaultJobType
  return ''
}

export function normalizeExternalUrl(raw?: string): string | null {
  const clean = (raw ?? '').trim()
  if (!clean) return null
  const candidate = clean.includes('://') ? clean : `https://${clean}`
  try {
    const u = new URL(candidate)
    if (u.protocol !== 'http:' && u.protocol !== 'https:') return null
    if (!u.hostname) return null
    return u.toString()
  } catch {
    return null
  }
}

export function shortUrlHost(raw?: string): string {
  const normalized = normalizeExternalUrl(raw)
  if (!normalized) return (raw ?? '').trim()
  try {
    return new URL(normalized).hostname.replace(/^www\./, '') || '打开链接'
  } catch {
    return '打开链接'
  }
}

const KNOWN_CITIES = [
  '北京', '上海', '深圳', '杭州', '广州', '成都', '武汉', '南京', '西安', '苏州',
  '厦门', '重庆', '天津', '合肥', '长沙', '青岛', '大连', '珠海', '福州', '郑州',
  '济南', '远程', '新加坡', '香港',
]

export function extractJDPrefill(jd: {
  company?: string
  role?: string
  content?: string
  department?: string
  location?: string
  url?: string
}): { company: string; department: string; role: string; location: string; url: string } {
  const company = (jd.company ?? '').trim()
  let role = (jd.role ?? '').trim()
  let department = (jd.department ?? '').trim()
  let location = (jd.location ?? '').trim()
  const url = (jd.url ?? '').trim()

  if (!department) {
    const splitMatch = role.match(/^(.+?)\s+[-—–]\s+(.+)$/)
    if (splitMatch) {
      role = splitMatch[1].trim()
      department = splitMatch[2].trim()
    }
  }
  if (!location) {
    const parenMatch = role.match(/^(.+?)[（(]([^（）()]{2,12})[）)]\s*$/)
    if (parenMatch && KNOWN_CITIES.some((c) => parenMatch[2].includes(c))) {
      role = parenMatch[1].trim()
      location = parenMatch[2].trim()
    }
  }
  const body = jd.content ?? ''
  if (!location) {
    const m = body.match(/(?:工作地点|工作城市|办公地点|地点|所在城市|[Bb]ase)\s*[:：]\s*([^\n\r，,;；|]{1,24})/)
    if (m) location = m[1].trim()
  }
  if (!department) {
    const m = body.match(/(?:所属部门|部门|所在团队|业务线)\s*[:：]\s*([^\n\r，,;；]{1,32})/)
    if (m) department = m[1].trim()
  }
  return { company, department, role, location, url }
}

export function normalizeTimelineDate(raw: string, refDay = todayDateKey()): string {
  const s = raw.trim()
  if (!s) return refDay
  const [curYear = '2026', curMonth = '01'] = refDay.split('-')
  const [datePart, ...rest] = s.split(/\s+/)
  const timeSuffix = rest.length ? ` ${rest.join(' ').trim()}` : ''
  const dayOnly = datePart.replace(/[号日]/g, '')
  if (/^\d{1,2}$/.test(dayOnly) && /^[0-9号日]+$/.test(datePart)) {
    const d = Number(dayOnly)
    if (d >= 1 && d <= 31) return `${curYear}-${curMonth}-${String(d).padStart(2, '0')}${timeSuffix}`
  }
  const unified = datePart.replace(/[年月./]/g, '-').replace(/[日号]/g, '')
  const nums = unified.split('-').filter(Boolean).map(Number)
  if (nums.length === 2 && nums[0] >= 1 && nums[0] <= 12 && nums[1] >= 1 && nums[1] <= 31) {
    return `${curYear}-${String(nums[0]).padStart(2, '0')}-${String(nums[1]).padStart(2, '0')}${timeSuffix}`
  }
  if (nums.length === 3 && nums[0] >= 2000 && nums[1] >= 1 && nums[1] <= 12 && nums[2] >= 1 && nums[2] <= 31) {
    return `${String(nums[0]).padStart(4, '0')}-${String(nums[1]).padStart(2, '0')}-${String(nums[2]).padStart(2, '0')}${timeSuffix}`
  }
  return s
}

export function shortTimelineDate(raw: string, refDay = todayDateKey()): string {
  const s = raw.trim()
  const prefix = `${refDay.slice(0, 4)}-`
  return s.startsWith(prefix) && s.length >= 10 ? s.slice(5) : s
}

export function resolveTimelineColor(
  board: JobBoard,
  entry: { statusId?: string; label: string; outcome?: string },
): string {
  if (entry.outcome === 'declined') return 'gray'
  if (entry.outcome === 'fail') return 'red'
  if (entry.statusId) {
    const hit = board.statusOptions.find((o) => o.id === entry.statusId)
    if (hit) return hit.color
  }
  const byLabel = board.statusOptions.find((o) => o.label === entry.label || o.id === entry.label)
  if (byLabel) return byLabel.color
  const l = entry.label.toLowerCase()
  if (l.includes('挂') || l.includes('拒') || l.includes('结束') || l.includes('未通过') || l.includes('淘汰')) return 'red'
  const inferred = resolveEntryStatusOption(board, entry)
  if (inferred) return inferred.color
  if (l.includes('offer') || l.includes('oc') || l.includes('录用')) return 'green'
  if (l.includes('hr')) return 'amber'
  if (l.includes('三面') || l.includes('终面')) return 'orange'
  if (l.includes('二面') || l.includes('复试')) return 'pink'
  if (l.includes('一面') || l.includes('面试') || l.includes('约面')) return 'purple'
  if (l.includes('笔试') || l.includes('测评')) return 'indigo'
  return 'blue'
}

export const REORDERABLE_BUILTIN_COLS = ['status', 'location', 'channel', 'appliedDate', 'url', 'notes'] as const

export function orderedColumnKeys(board: JobBoard, customCols: JobBoardField[]): string[] {
  const hidden = new Set(board.hiddenColumns ?? [])
  const builtIns = REORDERABLE_BUILTIN_COLS.filter((k) => !hidden.has(k))
  const customs = customCols.map((c) => `cf:${c.id}`)
  const available = [...builtIns, ...customs]
  const availSet = new Set(available)
  const saved = board.columnOrder ?? []
  if (!saved.length) return available
  const out: string[] = []
  const seen = new Set<string>()
  for (const k of saved) {
    if (availSet.has(k) && !seen.has(k)) {
      seen.add(k)
      out.push(k)
    }
  }
  for (const k of available) {
    if (!seen.has(k)) {
      seen.add(k)
      out.push(k)
    }
  }
  return out
}

export function parseDateTimeParts(raw?: string, refDay = todayDateKey()): {
  year: number
  month: number
  day: number
  hour: number
  minute: number
  hasTime: boolean
} | null {
  const trimmed = (raw ?? '').trim()
  if (!trimmed) return null
  const normalized = normalizeTimelineDate(trimmed, refDay)
  const [datePart, timePart] = normalized.split(/\s+/)
  const nums = (datePart ?? '').split('-').map(Number)
  if (nums.length !== 3 || nums.some((n) => !Number.isFinite(n))) return null
  const [year, month, day] = nums
  if (year < 1970 || month < 1 || month > 12 || day < 1 || day > 31) return null
  let hour = 14
  let minute = 0
  let hasTime = false
  if (timePart) {
    const t = timePart.split(':').map(Number)
    if (t.length >= 2 && t[0] >= 0 && t[0] <= 23 && t[1] >= 0 && t[1] <= 59) {
      hour = t[0]
      minute = t[1]
      hasTime = true
    }
  }
  return { year, month, day, hour, minute, hasTime }
}

export function formatDateTimeParts(
  year: number,
  month: number,
  day: number,
  includeTime: boolean,
  hour = 14,
  minute = 0,
): string {
  const dateStr = `${String(year).padStart(4, '0')}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`
  if (includeTime) {
    return `${dateStr} ${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`
  }
  return dateStr
}

export function csvEscape(raw: string): string {
  if (/[",\n\r]/.test(raw)) return `"${raw.replace(/"/g, '""')}"`
  return raw
}

export function exportJobBoardCSV(
  board: JobBoard,
  rows: JobApplication[],
  orderedKeys: string[],
  customColsById: Record<string, JobBoardField>,
): string {
  const defaultTitles: Record<string, string> = {
    status: board.columnLabels?.status || '进度',
    location: board.columnLabels?.location || '地点',
    channel: board.columnLabels?.channel || '来源',
    appliedDate: board.columnLabels?.appliedDate || '投递/面试时间',
    url: board.columnLabels?.url || '投递链接',
    notes: board.columnLabels?.notes || '备注',
  }
  const headers = ['分表', '公司', '部门', '岗位']
  for (const k of orderedKeys) {
    if (k.startsWith('cf:')) {
      const fid = k.slice(3)
      headers.push(customColsById[fid]?.name ?? fid)
    } else {
      headers.push(defaultTitles[k] ?? k)
    }
  }
  headers.push('进展时间线')
  const locOpts = resolvedLocationOptions(board)
  const lines = [headers.map(csvEscape).join(',')]
  for (const item of rows) {
    const sheetName = board.sheets.find((s) => s.id === resolveSheetId(board, item))?.name ?? ''
    const cols = [sheetName, item.company, item.department ?? '', item.role]
    for (const k of orderedKeys) {
      if (k.startsWith('cf:')) {
        const fid = k.slice(3)
        const raw = item.customFields?.[fid] ?? ''
        const f = customColsById[fid]
        if (f?.kind === 'multi_select') {
          cols.push(resolveMultiOptions(f.options ?? [], raw).map((o) => o.label).join(' / '))
        } else if (f?.kind === 'select') {
          cols.push(resolveOption(f.options ?? [], raw)?.label ?? raw)
        } else {
          cols.push(raw)
        }
      } else if (k === 'status') {
        cols.push(resolveDisplayStatusOption(board, item).label)
      } else if (k === 'location') {
        cols.push(resolveMultiOptions(locOpts, item.location).map((o) => o.label).join(' / '))
      } else if (k === 'channel') {
        cols.push(resolveOption(board.channelOptions, item.channel)?.label ?? '')
      } else if (k === 'appliedDate') {
        const base = item.appliedDate || item.createdAt.slice(0, 10)
        cols.push(item.nextInterviewDate?.trim() ? `${base}（笔面试：${item.nextInterviewDate.trim()}）` : base)
      } else if (k === 'url') {
        cols.push(item.url ?? '')
      } else if (k === 'notes') {
        cols.push(item.notes ?? '')
      } else {
        cols.push('')
      }
    }
    const tl = sortTimelineEntries(board, item.timeline ?? [])
      .map((e) => {
        const opt = resolveEntryStatusOption(board, e)
        const isOffer = opt ? resolveOptionStage(opt) === 'offer' : false
        const suffix =
          e.outcome === 'pending'
            ? '(待结果)'
            : e.outcome === 'pass'
              ? isOffer
                ? '(已接受)'
                : '(通过)'
              : e.outcome === 'fail'
                ? '(挂)'
                : e.outcome === 'declined'
                  ? '(已拒绝)'
                  : ''
        return `${shortTimelineDate(e.date)} ${e.label}${suffix}`
      })
      .join(' → ')
    cols.push(tl)
    lines.push(cols.map(csvEscape).join(','))
  }
  return '\uFEFF' + lines.join('\r\n')
}
