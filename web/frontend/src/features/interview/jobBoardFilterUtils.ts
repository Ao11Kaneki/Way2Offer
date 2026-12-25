import type { JobApplication, JobBoard, JobBoardFilter, JobBoardFilterOp, JobBoardOption } from '@/lib/interviewTypes'
import {
  normalizeTimelineDate,
  resolveDisplayStatus,
  resolveMultiOptions,
  resolveOption,
  resolveStatusOption,
  resolveTimelineColumnDisplay,
  resolvedLocationOptions,
  stableColorForLabel,
} from './jobBoardUtils'

export interface FilterColumnMeta {
  key: string
  title: string
  isOption: boolean
  isDate: boolean
  isNumber: boolean
}

export interface JobBoardFilterChoice {
  id: string
  label: string
  color?: string
  count: number
}

const DEFAULT_TITLES: Record<string, string> = {
  company: '公司 / 部门',
  role: '岗位',
  status: '进度',
  location: '地点',
  channel: '来源',
  appliedDate: '时间',
  url: '投递链接',
  notes: '备注',
}

export function filterOpUsesMultiValues(op: JobBoardFilterOp): boolean {
  return op === 'in' || op === 'not_in'
}

export function filterOpUsesTextValue(op: JobBoardFilterOp): boolean {
  return op === 'contains' || op === 'not_contains' || op === 'equals' || op === 'gte' || op === 'lte'
}

export function getFilterOpLabel(op: JobBoardFilterOp, meta: FilterColumnMeta): string {
  switch (op) {
    case 'in':
      return meta.isOption ? '属于所选' : '选已有值'
    case 'not_in':
      return meta.isOption ? '排除所选' : '排除已有值'
    case 'contains':
      return meta.isOption ? '包含文本' : '包含'
    case 'not_contains':
      return meta.isOption ? '不包含文本' : '不包含'
    case 'equals':
      return meta.isDate ? '等于某天' : '等于'
    case 'gte':
      return meta.isDate ? '晚于等于' : meta.isNumber ? '大于等于' : '≥'
    case 'lte':
      return meta.isDate ? '早于等于' : meta.isNumber ? '小于等于' : '≤'
    case 'is_empty':
      return '为空'
    case 'is_not_empty':
      return '非空'
  }
}

export function getFilterColumnMeta(board: JobBoard, key: string): FilterColumnMeta {
  if (key.startsWith('cf:')) {
    const fid = key.slice(3)
    const field = board.customFields.find((f) => f.id === fid)
    const kind = field?.kind ?? 'text'
    return {
      key,
      title: field?.name ?? '自定义字段',
      isOption: kind === 'select' || kind === 'multi_select',
      isDate: kind === 'date',
      isNumber: kind === 'number',
    }
  }
  const title = board.columnLabels?.[key]?.trim() || DEFAULT_TITLES[key] || key
  return {
    key,
    title,
    isOption: key === 'status' || key === 'location' || key === 'channel',
    isDate: key === 'appliedDate',
    isNumber: false,
  }
}

export function getSupportedFilterOps(board: JobBoard, key: string): JobBoardFilterOp[] {
  const meta = getFilterColumnMeta(board, key)
  if (meta.isOption) return ['in', 'not_in', 'contains', 'not_contains', 'is_empty', 'is_not_empty']
  if (meta.isDate) return ['contains', 'gte', 'lte', 'equals', 'is_empty', 'is_not_empty']
  if (meta.isNumber) return ['equals', 'gte', 'lte', 'contains', 'is_empty', 'is_not_empty']
  return ['contains', 'not_contains', 'equals', 'in', 'not_in', 'is_empty', 'is_not_empty']
}

export function getDefaultFilterOp(board: JobBoard, key: string): JobBoardFilterOp {
  return getSupportedFilterOps(board, key)[0] ?? 'contains'
}

export function sanitizeJobBoardFilter(f: JobBoardFilter): JobBoardFilter | null {
  const column = f.column.trim()
  const op = f.op
  if (!column || !op) return null
  const id = f.id.trim() || `flt-${Date.now().toString(36).slice(-5)}`
  if (op === 'is_empty' || op === 'is_not_empty') {
    return { id, column, op }
  }
  if (op === 'in' || op === 'not_in') {
    const seen = new Set<string>()
    const values: string[] = []
    for (const raw of f.values ?? []) {
      const v = raw.trim()
      if (v && !seen.has(v)) {
        seen.add(v)
        values.push(v)
      }
    }
    return values.length > 0 ? { id, column, op, values } : null
  }
  const value = (f.value ?? '').trim()
  return value ? { id, column, op, value } : null
}

export function getActiveJobBoardFilters(
  board: JobBoard,
  visibleCustomFieldIds?: Set<string>,
): JobBoardFilter[] {
  const out: JobBoardFilter[] = []
  for (const raw of board.filters ?? []) {
    const clean = sanitizeJobBoardFilter(raw)
    if (!clean) continue
    if (clean.column.startsWith('cf:')) {
      const fid = clean.column.slice(3)
      if (!board.customFields.some((f) => f.id === fid)) continue
      if (visibleCustomFieldIds && !visibleCustomFieldIds.has(fid)) continue
    }
    out.push(clean)
  }
  return out
}

export function matchesAllJobBoardFilters(
  board: JobBoard,
  filters: JobBoardFilter[],
  item: JobApplication,
): boolean {
  for (const f of filters) {
    if (!matchesJobBoardFilter(board, f, item)) return false
  }
  return true
}

function matchMultiPairs(
  pairs: Array<[string, string]>,
  raw: string,
  op: JobBoardFilterOp,
  wantedLower: Set<string>,
  qLower: string,
): boolean {
  const joined = pairs.map((p) => p[1]).join(' / ')
  switch (op) {
    case 'is_empty':
      return pairs.length === 0
    case 'is_not_empty':
      return pairs.length > 0
    case 'in':
      return pairs.some(([id, lbl]) => wantedLower.has(id.toLowerCase()) || wantedLower.has(lbl.toLowerCase()))
    case 'not_in':
      return !pairs.some(([id, lbl]) => wantedLower.has(id.toLowerCase()) || wantedLower.has(lbl.toLowerCase()))
    case 'contains':
      return joined.toLowerCase().includes(qLower) || raw.toLowerCase().includes(qLower)
    case 'not_contains':
      return !joined.toLowerCase().includes(qLower) && !raw.toLowerCase().includes(qLower)
    case 'equals':
      return (
        joined.toLowerCase() === qLower ||
        pairs.some(([id, lbl]) => id.toLowerCase() === qLower || lbl.toLowerCase() === qLower)
      )
    default:
      return true
  }
}

function matchText(raw: string, op: JobBoardFilterOp, wantedLower: Set<string>, qLower: string): boolean {
  const clean = raw.trim()
  const lower = clean.toLowerCase()
  switch (op) {
    case 'is_empty':
      return !clean
    case 'is_not_empty':
      return Boolean(clean)
    case 'in':
      return Boolean(clean) && wantedLower.has(lower)
    case 'not_in':
      return !clean || !wantedLower.has(lower)
    case 'contains':
      return lower.includes(qLower)
    case 'not_contains':
      return !lower.includes(qLower)
    case 'equals':
      return lower === qLower
    case 'gte':
      return Boolean(clean) && clean.localeCompare(qLower, 'zh-CN', { numeric: true }) >= 0
    case 'lte':
      return Boolean(clean) && clean.localeCompare(qLower, 'zh-CN', { numeric: true }) <= 0
  }
}

function matchDate(sortDate: string, displayText: string, op: JobBoardFilterOp, q: string): boolean {
  const clean = sortDate.trim()
  const qLower = q.toLowerCase()
  switch (op) {
    case 'is_empty':
      return !clean
    case 'is_not_empty':
      return Boolean(clean)
    case 'contains':
      return clean.toLowerCase().includes(qLower) || displayText.toLowerCase().includes(qLower)
    case 'not_contains':
      return !clean.toLowerCase().includes(qLower) && !displayText.toLowerCase().includes(qLower)
    case 'equals': {
      if (!clean) return false
      const target = normalizeTimelineDate(q)
      if (target.length > 10) return clean === target
      return clean.slice(0, 10) === target.slice(0, 10) || displayText === q
    }
    case 'gte': {
      if (!clean) return false
      const target = normalizeTimelineDate(q)
      const lhs = target.length > 10 ? clean : clean.slice(0, 10)
      return lhs >= target
    }
    case 'lte': {
      if (!clean) return false
      const target = normalizeTimelineDate(q)
      const lhs = target.length > 10 ? clean : clean.slice(0, 10)
      return lhs <= target
    }
    default:
      return true
  }
}

function matchNumber(raw: string, op: JobBoardFilterOp, q: string): boolean {
  const clean = raw.trim()
  switch (op) {
    case 'is_empty':
      return !clean
    case 'is_not_empty':
      return Boolean(clean)
    case 'contains':
      return clean.toLowerCase().includes(q.toLowerCase())
    case 'not_contains':
      return !clean.toLowerCase().includes(q.toLowerCase())
    case 'equals': {
      const a = Number(clean)
      const b = Number(q)
      if (clean && q && !Number.isNaN(a) && !Number.isNaN(b)) return a === b
      return clean.toLowerCase() === q.toLowerCase()
    }
    case 'gte': {
      if (!clean) return false
      const a = Number(clean)
      const b = Number(q)
      return !Number.isNaN(a) && !Number.isNaN(b) && a >= b
    }
    case 'lte': {
      if (!clean) return false
      const a = Number(clean)
      const b = Number(q)
      return !Number.isNaN(a) && !Number.isNaN(b) && a <= b
    }
    default:
      return true
  }
}

export function matchesJobBoardFilter(board: JobBoard, filter: JobBoardFilter, item: JobApplication): boolean {
  const clean = sanitizeJobBoardFilter(filter)
  if (!clean) return true
  const { op, column: col } = clean
  const wanted = clean.values ?? []
  const wantedLower = new Set(wanted.map((v) => v.toLowerCase()))
  const q = (clean.value ?? '').trim()
  const qLower = q.toLowerCase()

  if (col === 'status') {
    const base = resolveStatusOption(board, item.status)
    const display = resolveDisplayStatus(board, item).option
    switch (op) {
      case 'is_empty':
        return !(item.status ?? '').trim()
      case 'is_not_empty':
        return Boolean((item.status ?? '').trim())
      case 'in':
      case 'not_in': {
        const hit = wanted.some((v) => {
          if (v.startsWith('label:')) {
            return display.label.toLowerCase() === v.slice(6).toLowerCase()
          }
          const vl = v.toLowerCase()
          return base.id.toLowerCase() === vl || base.label.toLowerCase() === vl || display.label.toLowerCase() === vl
        })
        return op === 'in' ? hit : !hit
      }
      case 'contains':
        return display.label.toLowerCase().includes(qLower) || base.label.toLowerCase().includes(qLower)
      case 'not_contains':
        return !display.label.toLowerCase().includes(qLower) && !base.label.toLowerCase().includes(qLower)
      case 'equals':
        return display.label.toLowerCase() === qLower || base.label.toLowerCase() === qLower
      default:
        return true
    }
  }
  if (col === 'location') {
    const opts = resolveMultiOptions(resolvedLocationOptions(board), item.location)
    return matchMultiPairs(
      opts.map((o) => [o.id, o.label]),
      item.location ?? '',
      op,
      wantedLower,
      qLower,
    )
  }
  if (col === 'channel') {
    const opt = resolveOption(board.channelOptions, item.channel)
    return matchMultiPairs(opt ? [[opt.id, opt.label]] : [], opt?.label ?? '', op, wantedLower, qLower)
  }
  if (col === 'company') {
    const comp = item.company.trim()
    const dept = (item.department ?? '').trim()
    const combined = dept ? `${comp} ${dept}` : comp
    switch (op) {
      case 'is_empty':
        return !comp && !dept
      case 'is_not_empty':
        return Boolean(comp || dept)
      case 'in':
      case 'not_in': {
        const hit = (Boolean(comp) && wantedLower.has(comp.toLowerCase())) || (Boolean(dept) && wantedLower.has(dept.toLowerCase()))
        return op === 'in' ? hit : !hit
      }
      case 'contains':
        return combined.toLowerCase().includes(qLower)
      case 'not_contains':
        return !combined.toLowerCase().includes(qLower)
      case 'equals':
        return comp.toLowerCase() === qLower || dept.toLowerCase() === qLower || combined.toLowerCase() === qLower
      default:
        return true
    }
  }
  if (col === 'appliedDate') {
    const info = resolveTimelineColumnDisplay(board, item)
    const hasDate = Boolean((item.appliedDate ?? '').trim() || (item.timeline ?? []).length > 0)
    return matchDate(hasDate ? info.sortDate : '', hasDate ? info.primaryText : '', op, q)
  }
  if (col.startsWith('cf:')) {
    const fid = col.slice(3)
    const field = board.customFields.find((f) => f.id === fid)
    if (!field) return true
    const raw = (item.customFields?.[fid] ?? '').trim()
    if (field.kind === 'select') {
      const opt = resolveOption(field.options ?? [], raw)
      const pairs: Array<[string, string]> = opt ? [[opt.id, opt.label]] : raw ? [[raw, raw]] : []
      return matchMultiPairs(pairs, opt?.label ?? raw, op, wantedLower, qLower)
    }
    if (field.kind === 'multi_select') {
      const opts = resolveMultiOptions(field.options ?? [], raw)
      return matchMultiPairs(
        opts.map((o) => [o.id, o.label]),
        raw,
        op,
        wantedLower,
        qLower,
      )
    }
    if (field.kind === 'date') {
      return matchDate(raw ? normalizeTimelineDate(raw) : '', raw, op, q)
    }
    if (field.kind === 'number') {
      return matchNumber(raw, op, q)
    }
    return matchText(raw, op, wantedLower, qLower)
  }
  const raw = col === 'role' ? item.role : col === 'url' ? (item.url ?? '') : col === 'notes' ? (item.notes ?? '') : ''
  return matchText(raw, op, wantedLower, qLower)
}

function buildOptionChoices(
  configured: JobBoardOption[],
  rows: JobApplication[],
  extract: (item: JobApplication) => Array<{ id: string; label: string; color: string }>,
): JobBoardFilterChoice[] {
  const counts = new Map<string, number>()
  const extras = new Map<string, { label: string; color: string; count: number }>()
  const configuredIds = new Set(configured.map((o) => o.id))
  for (const r of rows) {
    const seen = new Set<string>()
    for (const entry of extract(r)) {
      if (seen.has(entry.id)) continue
      seen.add(entry.id)
      if (configuredIds.has(entry.id)) {
        counts.set(entry.id, (counts.get(entry.id) ?? 0) + 1)
      } else {
        const prev = extras.get(entry.id)
        extras.set(entry.id, { label: entry.label, color: entry.color, count: (prev?.count ?? 0) + 1 })
      }
    }
  }
  const out: JobBoardFilterChoice[] = configured.map((o) => ({
    id: o.id,
    label: o.label,
    color: o.color,
    count: counts.get(o.id) ?? 0,
  }))
  const sortedExtras = [...extras.entries()].sort((a, b) =>
    b[1].count !== a[1].count ? b[1].count - a[1].count : a[1].label.localeCompare(b[1].label, 'zh-CN'),
  )
  for (const [id, info] of sortedExtras) {
    out.push({ id, label: info.label, color: info.color, count: info.count })
  }
  return out
}

export function getFilterChoices(board: JobBoard, column: string, rows: JobApplication[]): JobBoardFilterChoice[] {
  if (column === 'status') {
    const baseCounts = new Map<string, number>()
    const displayExtras = new Map<string, { color: string; count: number }>()
    const configuredLabels = new Set(board.statusOptions.map((o) => o.label))
    for (const r of rows) {
      const base = resolveStatusOption(board, r.status)
      baseCounts.set(base.id, (baseCounts.get(base.id) ?? 0) + 1)
      const disp = resolveDisplayStatus(board, r).option
      if (!configuredLabels.has(disp.label)) {
        const prev = displayExtras.get(disp.label)
        displayExtras.set(disp.label, { color: disp.color, count: (prev?.count ?? 0) + 1 })
      }
    }
    const out: JobBoardFilterChoice[] = board.statusOptions.map((o) => ({
      id: o.id,
      label: o.label,
      color: o.color,
      count: baseCounts.get(o.id) ?? 0,
    }))
    const sortedExtras = [...displayExtras.entries()].sort((a, b) =>
      b[1].count !== a[1].count ? b[1].count - a[1].count : a[0].localeCompare(b[0], 'zh-CN'),
    )
    for (const [lbl, info] of sortedExtras) {
      out.push({ id: `label:${lbl}`, label: lbl, color: info.color, count: info.count })
    }
    return out
  }
  if (column === 'location') {
    const locOpts = resolvedLocationOptions(board)
    return buildOptionChoices(locOpts, rows, (r) => resolveMultiOptions(locOpts, r.location))
  }
  if (column === 'channel') {
    return buildOptionChoices(board.channelOptions, rows, (r) => {
      const o = resolveOption(board.channelOptions, r.channel)
      return o ? [o] : []
    })
  }
  if (column.startsWith('cf:')) {
    const fid = column.slice(3)
    const field = board.customFields.find((f) => f.id === fid)
    if (field?.kind === 'select') {
      return buildOptionChoices(field.options ?? [], rows, (r) => {
        const raw = (r.customFields?.[fid] ?? '').trim()
        if (!raw) return []
        const o = resolveOption(field.options ?? [], raw)
        return [o ?? { id: raw, label: raw, color: stableColorForLabel(raw) }]
      })
    }
    if (field?.kind === 'multi_select') {
      return buildOptionChoices(field.options ?? [], rows, (r) => resolveMultiOptions(field.options ?? [], r.customFields?.[fid]))
    }
  }
  const counts = new Map<string, number>()
  for (const r of rows) {
    const raw = column.startsWith('cf:')
      ? (r.customFields?.[column.slice(3)] ?? '')
      : column === 'company'
        ? r.company
        : column === 'role'
          ? r.role
          : column === 'url'
            ? (r.url ?? '')
            : column === 'notes'
              ? (r.notes ?? '')
              : ''
    const clean = raw.trim()
    if (clean) counts.set(clean, (counts.get(clean) ?? 0) + 1)
  }
  return [...counts.entries()]
    .sort((a, b) => (b[1] !== a[1] ? b[1] - a[1] : a[0].localeCompare(b[0], 'zh-CN', { numeric: true })))
    .map(([val, count]) => ({ id: val, label: val, count }))
}

export function getFilterChoiceLabel(board: JobBoard, column: string, storedValue: string): string {
  if (column === 'status') {
    if (storedValue.startsWith('label:')) return storedValue.slice(6)
    return board.statusOptions.find((o) => o.id === storedValue || o.label === storedValue)?.label ?? storedValue
  }
  if (column === 'location') {
    return resolvedLocationOptions(board).find((o) => o.id === storedValue || o.label === storedValue)?.label ?? storedValue
  }
  if (column === 'channel') {
    return board.channelOptions.find((o) => o.id === storedValue || o.label === storedValue)?.label ?? storedValue
  }
  if (column.startsWith('cf:')) {
    const field = board.customFields.find((f) => f.id === column.slice(3))
    const opt = field?.options?.find((o) => o.id === storedValue || o.label === storedValue)
    if (opt) return opt.label
  }
  return storedValue
}

export function formatFilterPillSummary(board: JobBoard, filter: JobBoardFilter): string {
  const { title } = getFilterColumnMeta(board, filter.column)
  let raw = ''
  switch (filter.op) {
    case 'is_empty':
      raw = `${title} 为空`
      break
    case 'is_not_empty':
      raw = `${title} 非空`
      break
    case 'in':
    case 'not_in': {
      const labels = (filter.values ?? []).map((v) => getFilterChoiceLabel(board, filter.column, v))
      const preview = labels.length <= 2 ? labels.join('、') : `${labels[0]}、${labels[1]} +${labels.length - 2}`
      raw = filter.op === 'in' ? `${title}: ${preview}` : `${title} ≠ ${preview}`
      break
    }
    case 'contains':
      raw = `${title} 包含 ${filter.value ?? ''}`
      break
    case 'not_contains':
      raw = `${title} 不含 ${filter.value ?? ''}`
      break
    case 'equals':
      raw = `${title} = ${filter.value ?? ''}`
      break
    case 'gte':
      raw = `${title} ≥ ${filter.value ?? ''}`
      break
    case 'lte':
      raw = `${title} ≤ ${filter.value ?? ''}`
      break
  }
  return raw.length > 18 ? `${raw.slice(0, 17)}…` : raw
}
