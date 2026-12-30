import { type ReactNode, useEffect, useRef, useState } from 'react'
import { Calendar, Check, ChevronDown, ChevronLeft, ChevronRight, ExternalLink, GripVertical, Link2, Plus, Trash2, X } from 'lucide-react'
import { DQButton, DQDialog, DQInput, DQSegmented, FieldLabel } from '@/components/dq'
import type {
  JobBoard,
  JobBoardField,
  JobBoardFieldKind,
  JobBoardOption,
  JobBoardSheet,
  JobBoardStage,
  TimelineOutcome,
} from '@/lib/interviewTypes'
import {
  type EditableStatusOutcomeContext,
  FEISHU_COLORS,
  FIELD_KIND_LABELS,
  STAGE_LABELS,
  TODAY_TOKEN,
  formatDateTimeParts,
  formatMultiValues,
  getColorMeta,
  normalizeExternalUrl,
  parseDateTimeParts,
  parseMultiValues,
  resolveOptionStage,
  resolvedLocationOptions,
  shortUrlHost,
} from './jobBoardUtils'

export function FeishuOptionPill({
  label,
  color,
  showDot = false,
  dotColor,
  showChevron = false,
  compact = false,
  onRemove,
}: {
  label: string
  color?: string
  showDot?: boolean
  dotColor?: string
  showChevron?: boolean
  compact?: boolean
  onRemove?: () => void
}) {
  const meta = getColorMeta(color)
  const resolvedDot = dotColor ? getColorMeta(dotColor).dot : meta.dot
  return (
    <span
      className={`inline-flex items-center gap-1 rounded-full font-medium leading-none whitespace-nowrap ${meta.pillClass} ${
        compact ? 'px-[7.5px] py-[4px] text-[11.5px]' : 'px-[9.5px] py-[4.5px] text-[12px]'
      }`}
    >
      {(showDot || dotColor) && (
        <span className="h-[5.5px] w-[5.5px] shrink-0 rounded-full" style={{ backgroundColor: resolvedDot }} />
      )}
      <span className="truncate max-w-[126px]">{label}</span>
      {showChevron && <ChevronDown className="h-2.5 w-2.5 shrink-0 opacity-70" />}
      {onRemove && (
        <button
          type="button"
          onClick={(e) => {
            e.stopPropagation()
            onRemove()
          }}
          className="ml-0.5 inline-flex items-center opacity-65 hover:opacity-100 cursor-pointer"
        >
          <X className="h-2.5 w-2.5" />
        </button>
      )}
    </span>
  )
}

function estimatePillPx(label: string): number {
  let px = 0
  for (const ch of label) {
    px += (ch.codePointAt(0) ?? 0) > 0x7f ? 11.6 : 6.6
  }
  return Math.ceil(px) + 15.5
}

export function FeishuMultiOptionPills({
  options,
  maxWidth = null,
  onRemove,
}: {
  options: JobBoardOption[]
  maxWidth?: number | null
  onRemove?: (id: string) => void
}) {
  if (maxWidth === null) {
    return (
      <div className="flex flex-wrap items-center gap-1">
        {options.map((opt) => (
          <FeishuOptionPill
            key={opt.id}
            label={opt.label}
            color={opt.color}
            compact
            onRemove={onRemove ? () => onRemove(opt.id) : undefined}
          />
        ))}
      </div>
    )
  }
  const spacing = 4
  const widths = options.map((o) => estimatePillPx(o.label))
  const totalAll = widths.reduce((a, b) => a + b, 0) + spacing * Math.max(0, widths.length - 1)
  let shown: JobBoardOption[]
  if (totalAll <= maxWidth) {
    shown = options
  } else {
    shown = []
    let used = 0
    for (let i = 0; i < options.length; i++) {
      const w = widths[i]
      const gap = shown.length === 0 ? 0 : spacing
      const remainAfter = options.length - (i + 1)
      const badgeSpace = remainAfter > 0 ? spacing + (String(remainAfter).length * 6.5 + 19) : 0
      if (shown.length === 0 || used + gap + w + badgeSpace <= maxWidth) {
        shown.push(options[i])
        used += gap + w
      } else {
        break
      }
    }
  }
  const hiddenCount = Math.max(0, options.length - shown.length)
  return (
    <div className="flex items-center gap-1 overflow-hidden">
      {shown.map((opt) => (
        <FeishuOptionPill key={opt.id} label={opt.label} color={opt.color} compact />
      ))}
      {hiddenCount > 0 && (
        <span className="dq-tabular shrink-0 rounded-full bg-dq-canvas px-[6px] py-[3.5px] text-[11px] font-medium leading-none text-dq-secondary">
          +{hiddenCount}
        </span>
      )}
    </div>
  )
}

export function FeishuLinkPill({ rawUrl }: { rawUrl?: string }) {
  const safe = normalizeExternalUrl(rawUrl)
  if (!safe) {
    return <span className="text-[11.5px] text-dq-secondary/60 truncate">{rawUrl?.trim() || '—'}</span>
  }
  return (
    <a
      href={safe}
      target="_blank"
      rel="noopener noreferrer"
      title={safe}
      onClick={(e) => e.stopPropagation()}
      className="inline-flex max-w-full items-center gap-1 rounded-[6px] bg-dq-soft px-[7px] py-[3px] text-[11px] font-medium text-dq-accent hover:bg-dq-accent/15 transition-colors"
    >
      <Link2 className="h-3 w-3 shrink-0" />
      <span className="truncate">{shortUrlHost(rawUrl)}</span>
      <ExternalLink className="h-2.5 w-2.5 shrink-0 opacity-75" />
    </a>
  )
}

export function ColorPickerDots({ value, onChange }: { value: string; onChange: (c: string) => void }) {
  return (
    <div className="flex flex-wrap items-center gap-1.5">
      {FEISHU_COLORS.map((c) => {
        const active = (value || 'blue') === c.id
        return (
          <button
            key={c.id}
            type="button"
            title={c.label}
            onClick={() => onChange(c.id)}
            className={`flex h-5 w-5 items-center justify-center rounded-full border transition-transform cursor-pointer ${
              active ? 'scale-110 ring-2 ring-dq-accent/40' : 'opacity-80 hover:opacity-100'
            } ${c.pillClass}`}
          >
            <span className="h-2.5 w-2.5 rounded-full" style={{ backgroundColor: c.dot }} />
          </button>
        )
      })}
    </div>
  )
}

export function FeishuOptionCell({
  selectedOption,
  dotColor,
  placeholder = '—',
  options,
  allowClear = true,
  showStageOnCreate = false,
  triggerOnDoubleClick = false,
  fillCell = false,
  outcomeContext = null,
  onSelectOutcome,
  onSelect,
  onAddOption,
}: {
  selectedOption: JobBoardOption | null
  dotColor?: string
  placeholder?: string
  options: JobBoardOption[]
  allowClear?: boolean
  showStageOnCreate?: boolean
  triggerOnDoubleClick?: boolean
  fillCell?: boolean
  outcomeContext?: EditableStatusOutcomeContext | null
  onSelectOutcome?: (outcome: TimelineOutcome) => void
  onSelect: (val: string) => void
  onAddOption?: (opt: JobBoardOption) => void
}) {
  const [open, setOpen] = useState(false)
  const [newLabel, setNewLabel] = useState('')
  const [newColor, setNewColor] = useState('blue')
  const [newStage, setNewStage] = useState<JobBoardStage>('in_progress')
  const ref = useRef<HTMLDivElement>(null)

  useEffect(() => {
    if (!open) return
    const onDown = (e: MouseEvent) => {
      if (ref.current && !ref.current.contains(e.target as Node)) setOpen(false)
    }
    document.addEventListener('mousedown', onDown)
    return () => document.removeEventListener('mousedown', onDown)
  }, [open])

  const triggerInner = selectedOption ? (
    <FeishuOptionPill label={selectedOption.label} color={selectedOption.color} dotColor={dotColor} compact />
  ) : (
    <span className="px-1.5 py-0.5 text-[11.5px] text-dq-secondary/60 hover:text-dq-secondary">
      {placeholder}
    </span>
  )

  return (
    <div
      ref={ref}
      className={`relative ${fillCell ? 'block w-full' : 'inline-block'}`}
      onClick={(e) => e.stopPropagation()}
    >
      {triggerOnDoubleClick ? (
        <div
          title="双击编辑"
          onDoubleClick={(e) => {
            e.stopPropagation()
            setOpen(true)
          }}
          className={`flex min-h-[24px] items-center select-none ${fillCell ? 'w-full' : ''}`}
        >
          <span className="inline-flex items-center rounded-[7px] px-0.5 py-0.5 hover:bg-dq-hover/75 transition-colors">
            {triggerInner}
          </span>
        </div>
      ) : (
        <button
          type="button"
          onClick={() => setOpen((v) => !v)}
          className="inline-flex items-center cursor-pointer rounded-[7px] px-0.5 py-0.5 hover:bg-dq-hover/75 transition-colors"
        >
          {triggerInner}
        </button>
      )}

      {open && (
        <div className="absolute left-0 top-full z-40 mt-1 w-[264px] rounded-[10px] border border-dq-line bg-dq-surface p-2.5 shadow-xl">
          {outcomeContext && onSelectOutcome && (
            <div className="mb-2 border-b border-dq-line pb-2">
              <div className="mb-1.5 text-[10.5px] font-semibold text-dq-secondary">
                {outcomeContext.stageLabel}结果
              </div>
              <div className="flex flex-wrap gap-1">
                {(outcomeContext.isOfferStage
                  ? ([
                      { id: '', label: '已获', color: 'green' },
                      { id: 'pending', label: '待审批', color: 'amber' },
                      { id: 'pass', label: '已接受', color: 'green' },
                      { id: 'fail', label: '未过', color: 'red' },
                      { id: 'declined', label: '已拒绝', color: 'gray' },
                    ] as const)
                  : ([
                      ...(outcomeContext.isAutoAwaiting
                        ? []
                        : [{ id: '' as const, label: '进行中', color: 'gray' }]),
                      { id: 'pending' as const, label: '待结果', color: 'amber' },
                      { id: 'pass' as const, label: '通过', color: 'green' },
                      { id: 'fail' as const, label: '挂', color: 'red' },
                      { id: 'declined' as const, label: '已拒绝', color: 'gray' },
                    ] as const)
                ).map((it) => {
                  const active = outcomeContext.effectiveOutcome === it.id
                  const meta = getColorMeta(it.color)
                  return (
                    <button
                      key={it.id || 'neutral'}
                      type="button"
                      onClick={() => {
                        onSelectOutcome(it.id)
                        setOpen(false)
                      }}
                      className={`rounded-full px-2 py-0.5 text-[11px] cursor-pointer transition-colors ${
                        active
                          ? `${meta.pillClass} font-semibold`
                          : 'bg-dq-canvas font-medium text-dq-secondary hover:bg-dq-hover hover:text-dq-ink'
                      }`}
                    >
                      {it.label}
                    </button>
                  )
                })}
              </div>
            </div>
          )}
          <div className="mb-1.5 text-[10.5px] font-semibold text-dq-secondary">
            {outcomeContext ? '切换阶段' : '选择选项'}
          </div>
          <div className={`${outcomeContext ? 'max-h-[176px]' : 'max-h-[210px]'} space-y-0.5 overflow-y-auto`}>
            {allowClear && (
              <button
                type="button"
                onClick={() => {
                  onSelect('')
                  setOpen(false)
                }}
                className="flex w-full items-center justify-between rounded-[6px] px-2 py-1 text-[11.5px] text-dq-secondary hover:bg-dq-hover cursor-pointer"
              >
                <span>清空 / 未设置</span>
                {!selectedOption && <Check className="h-3 w-3 text-dq-accent" />}
              </button>
            )}
            {options.map((opt) => {
              const active = selectedOption?.id === opt.id
              return (
                <button
                  key={opt.id}
                  type="button"
                  onClick={() => {
                    onSelect(opt.id)
                    setOpen(false)
                  }}
                  className={`flex w-full items-center justify-between rounded-[6px] px-1.5 py-1 hover:bg-dq-hover cursor-pointer ${
                    active ? 'bg-dq-hover' : ''
                  }`}
                >
                  <FeishuOptionPill label={opt.label} color={opt.color} compact />
                  {active && <Check className="h-3.5 w-3.5 text-dq-accent" />}
                </button>
              )
            })}
          </div>
          {onAddOption && (
            <div className="mt-2 space-y-2 border-t border-dq-line pt-2">
              <div className="text-[10.5px] font-semibold text-dq-secondary">快捷新增选项</div>
              <div className="flex items-center gap-1.5">
                <DQInput
                  value={newLabel}
                  onChange={(e) => setNewLabel(e.target.value)}
                  placeholder="新选项名称…"
                  className="!py-1 !text-[11.5px]"
                />
                <DQButton
                  prominent
                  disabled={!newLabel.trim()}
                  onClick={() => {
                    const clean = newLabel.trim()
                    if (!clean) return
                    const opt: JobBoardOption = {
                      id: showStageOnCreate ? `st-${Date.now().toString(36).slice(-5)}` : clean,
                      label: clean,
                      color: newColor,
                      stage: showStageOnCreate ? newStage : undefined,
                    }
                    onAddOption(opt)
                    onSelect(opt.id)
                    setNewLabel('')
                    setOpen(false)
                  }}
                >
                  添加
                </DQButton>
              </div>
              <ColorPickerDots value={newColor} onChange={setNewColor} />
              {showStageOnCreate && (
                <div className="flex items-center gap-2 text-[11px] text-dq-secondary">
                  <span className="shrink-0">漏斗归类</span>
                  <select
                    value={newStage}
                    onChange={(e) => setNewStage(e.target.value as JobBoardStage)}
                    className="flex-1 rounded-[6px] border border-dq-line bg-dq-canvas px-2 py-1 text-[11px] text-dq-ink outline-none"
                  >
                    {STAGE_LABELS.map((s) => (
                      <option key={s.id} value={s.id}>
                        {s.label}
                      </option>
                    ))}
                  </select>
                </div>
              )}
            </div>
          )}
        </div>
      )}
    </div>
  )
}

export function FeishuMultiOptionCell({
  selectedValues,
  resolvedSelected,
  placeholder = '—',
  options,
  maxWidth = null,
  bordered = false,
  triggerOnDoubleClick = false,
  fillCell = false,
  onChange,
  onAddOption,
}: {
  selectedValues: string[]
  resolvedSelected: JobBoardOption[]
  placeholder?: string
  options: JobBoardOption[]
  maxWidth?: number | null
  bordered?: boolean
  triggerOnDoubleClick?: boolean
  fillCell?: boolean
  onChange: (nextValues: string[]) => void
  onAddOption?: (opt: JobBoardOption) => void
}) {
  const [open, setOpen] = useState(false)
  const [newLabel, setNewLabel] = useState('')
  const [newColor, setNewColor] = useState('blue')
  const ref = useRef<HTMLDivElement>(null)

  useEffect(() => {
    if (!open) return
    const onDown = (e: MouseEvent) => {
      if (ref.current && !ref.current.contains(e.target as Node)) setOpen(false)
    }
    document.addEventListener('mousedown', onDown)
    return () => document.removeEventListener('mousedown', onDown)
  }, [open])

  const mergedOptions = [...options]
  for (const sel of resolvedSelected) {
    if (!mergedOptions.some((o) => o.id === sel.id || o.label === sel.label)) {
      mergedOptions.push(sel)
    }
  }

  const isSelected = (opt: JobBoardOption) =>
    selectedValues.some((v) => v === opt.id || v === opt.label)

  const toggle = (opt: JobBoardOption) => {
    if (isSelected(opt)) {
      onChange(selectedValues.filter((v) => v !== opt.id && v !== opt.label))
    } else {
      onChange([...selectedValues, opt.id])
    }
  }

  const triggerInner =
    resolvedSelected.length > 0 ? (
      <FeishuMultiOptionPills options={resolvedSelected} maxWidth={maxWidth} />
    ) : (
      <span className="px-1 py-0.5 text-[11.5px] text-dq-secondary/60">{placeholder}</span>
    )

  const titleText = resolvedSelected.length
    ? `${resolvedSelected.map((o) => o.label).join(' / ')}${triggerOnDoubleClick ? '（双击编辑）' : ''}`
    : triggerOnDoubleClick
      ? '双击选择或新增选项'
      : '点击选择或新增选项'

  return (
    <div
      ref={ref}
      className={`relative ${bordered || fillCell ? 'block w-full' : 'inline-block max-w-full'}`}
      onClick={(e) => e.stopPropagation()}
    >
      {triggerOnDoubleClick ? (
        <div
          title={titleText}
          onDoubleClick={(e) => {
            e.stopPropagation()
            setOpen(true)
          }}
          className={`flex min-h-[24px] items-center select-none ${fillCell ? 'w-full' : 'max-w-full'}`}
        >
          <span className="inline-flex max-w-full items-center rounded-[8px] px-0.5 py-0.5 hover:bg-dq-hover/75 transition-colors">
            {triggerInner}
          </span>
        </div>
      ) : (
        <button
          type="button"
          title={titleText}
          onClick={() => setOpen((v) => !v)}
          className={`flex items-center text-left cursor-pointer rounded-[8px] transition-colors ${
            bordered
              ? 'w-full min-h-[34px] border border-dq-line bg-dq-surface px-2.5 py-1 hover:border-dq-accent/50'
              : 'max-w-full px-0.5 py-0.5 hover:bg-dq-hover/75'
          }`}
        >
          {triggerInner}
        </button>
      )}

      {open && (
        <div className="absolute left-0 top-full z-40 mt-1 w-[278px] rounded-[10px] border border-dq-line bg-dq-surface p-2.5 shadow-xl">
          <div className="mb-1.5 flex items-center justify-between text-[10.5px] font-semibold text-dq-secondary">
            <span>选择选项</span>
            {selectedValues.length > 0 && (
              <button
                type="button"
                onClick={() => onChange([])}
                className="font-normal text-dq-secondary hover:text-dq-ink cursor-pointer"
              >
                清空
              </button>
            )}
          </div>
          {resolvedSelected.length > 0 && (
            <div className="mb-2 rounded-[7px] bg-dq-canvas p-1.5">
              <FeishuMultiOptionPills
                options={resolvedSelected}
                maxWidth={null}
                onRemove={(id) => {
                  const target = resolvedSelected.find((o) => o.id === id)
                  if (target) toggle(target)
                }}
              />
            </div>
          )}
          <div className="max-h-[200px] space-y-0.5 overflow-y-auto">
            {mergedOptions.map((opt) => {
              const active = isSelected(opt)
              return (
                <button
                  key={opt.id}
                  type="button"
                  onClick={() => toggle(opt)}
                  className={`flex w-full items-center justify-between rounded-[6px] px-1.5 py-1 hover:bg-dq-hover cursor-pointer ${
                    active ? 'bg-dq-hover' : ''
                  }`}
                >
                  <FeishuOptionPill label={opt.label} color={opt.color} compact />
                  {active && <Check className="h-3.5 w-3.5 text-dq-accent" />}
                </button>
              )
            })}
          </div>
          {onAddOption && (
            <div className="mt-2 space-y-2 border-t border-dq-line pt-2">
              <div className="text-[10.5px] font-semibold text-dq-secondary">快捷新增选项</div>
              <div className="flex items-center gap-1.5">
                <DQInput
                  value={newLabel}
                  onChange={(e) => setNewLabel(e.target.value)}
                  placeholder="新选项名称…"
                  className="!py-1 !text-[11.5px]"
                />
                <DQButton
                  prominent
                  disabled={!newLabel.trim()}
                  onClick={() => {
                    const clean = newLabel.trim()
                    if (!clean) return
                    const opt: JobBoardOption = { id: clean, label: clean, color: newColor }
                    onAddOption(opt)
                    if (!isSelected(opt)) onChange([...selectedValues, opt.id])
                    setNewLabel('')
                  }}
                >
                  添加
                </DQButton>
              </div>
              <ColorPickerDots value={newColor} onChange={setNewColor} />
            </div>
          )}
        </div>
      )}
    </div>
  )
}

export function SheetEditorModal({
  board,
  editingSheet,
  onSave,
  onClose,
}: {
  board: JobBoard
  editingSheet: JobBoardSheet | null
  onSave: (sheet: JobBoardSheet) => void
  onClose: () => void
}) {
  const d = editingSheet?.defaults ?? {}
  const [name, setName] = useState(editingSheet?.name ?? '')
  const [color, setColor] = useState(editingSheet?.color ?? 'blue')
  const [defStatus, setDefStatus] = useState(d.status ?? (editingSheet ? '' : 'applied'))
  const [defAppliedToday, setDefAppliedToday] = useState(
    editingSheet ? d.appliedDate === TODAY_TOKEN : true,
  )
  const [defAppliedDate, setDefAppliedDate] = useState(
    d.appliedDate && d.appliedDate !== TODAY_TOKEN ? d.appliedDate : '',
  )
  const [defChannel, setDefChannel] = useState(d.channel ?? '')
  const [defLocation, setDefLocation] = useState(d.location ?? '')
  const [defDepartment, setDefDepartment] = useState(d.department ?? '')
  const [defUrl, setDefUrl] = useState(d.url ?? '')
  const [defNotes, setDefNotes] = useState(d.notes ?? '')

  const handleSave = () => {
    const cleanName = name.trim()
    if (!cleanName) return
    const defaults: Record<string, string> = {}
    const put = (k: string, v: string) => {
      const t = v.trim()
      if (t) defaults[k] = t
    }
    put('status', defStatus)
    if (defAppliedToday) defaults.appliedDate = TODAY_TOKEN
    else put('appliedDate', defAppliedDate)
    put('channel', defChannel)
    put('location', defLocation)
    put('department', defDepartment)
    put('url', defUrl)
    put('notes', defNotes)
    onSave({
      id: editingSheet?.id ?? `sheet-${Date.now().toString(36)}`,
      name: cleanName,
      color,
      defaultJobType: editingSheet?.defaultJobType,
      defaults: Object.keys(defaults).length ? defaults : undefined,
    })
    onClose()
  }

  return (
    <DQDialog
      open
      title={editingSheet ? '分表与默认值设置' : '新建分表'}
      onClose={onClose}
      width={560}
      canvasBody
      footer={
        <div className="flex w-full items-center justify-between">
          <DQButton onClick={onClose}>取消</DQButton>
          <DQButton prominent disabled={!name.trim()} onClick={handleSave}>
            保存分表
          </DQButton>
        </div>
      }
    >
      <div className="space-y-3">
        <div className="space-y-2 rounded-[10px] border border-dq-line bg-dq-surface p-3">
          <FieldLabel>分表名称与标识色</FieldLabel>
          <DQInput
            value={name}
            onChange={(e) => setName(e.target.value)}
            placeholder="例如：暑期实习 / 日常实习 / 秋招 / 大厂冲刺"
          />
          <ColorPickerDots value={color} onChange={setColor} />
        </div>

        <div className="space-y-2.5 rounded-[10px] border border-dq-line bg-dq-surface p-3">
          <FieldLabel>新建记录默认属性</FieldLabel>
          <div className="grid grid-cols-2 gap-2">
            <div>
              <div className="mb-1 text-[11px] text-dq-secondary">默认进度</div>
              <select
                value={defStatus}
                onChange={(e) => setDefStatus(e.target.value)}
                className="w-full rounded-[7px] border border-dq-line bg-dq-canvas px-2 py-1.5 text-[12px] text-dq-ink outline-none"
              >
                <option value="">不预设</option>
                {board.statusOptions.map((o) => (
                  <option key={o.id} value={o.id}>{o.label}</option>
                ))}
              </select>
            </div>
            <div>
              <div className="mb-1 text-[11px] text-dq-secondary">默认来源</div>
              <select
                value={defChannel}
                onChange={(e) => setDefChannel(e.target.value)}
                className="w-full rounded-[7px] border border-dq-line bg-dq-canvas px-2 py-1.5 text-[12px] text-dq-ink outline-none"
              >
                <option value="">不预设</option>
                {board.channelOptions.map((o) => (
                  <option key={o.id} value={o.id}>{o.label}</option>
                ))}
              </select>
            </div>
          </div>
          <div className="flex flex-wrap items-center gap-3">
            <label className="inline-flex items-center gap-1.5 text-[12px] text-dq-ink cursor-pointer">
              <input
                type="checkbox"
                checked={defAppliedToday}
                onChange={(e) => setDefAppliedToday(e.target.checked)}
              />
              <span>投递时间自动填入当天</span>
            </label>
            {!defAppliedToday && (
              <div className="flex-1">
                <FeishuDateTimePicker
                  value={defAppliedDate}
                  placeholder="选择默认日期"
                  onChange={setDefAppliedDate}
                />
              </div>
            )}
          </div>
          <div className="grid grid-cols-2 gap-2">
            <div>
              <div className="mb-1 text-[11px] text-dq-secondary">默认地点</div>
              <DQInput value={defLocation} onChange={(e) => setDefLocation(e.target.value)} placeholder="如：北京 / 上海" />
            </div>
            <div>
              <div className="mb-1 text-[11px] text-dq-secondary">默认部门</div>
              <DQInput value={defDepartment} onChange={(e) => setDefDepartment(e.target.value)} placeholder="如：基础架构部" />
            </div>
          </div>
          <div>
            <div className="mb-1 text-[11px] text-dq-secondary">默认投递链接</div>
            <DQInput value={defUrl} onChange={(e) => setDefUrl(e.target.value)} placeholder="如：https://jobs.mi.com" />
          </div>
          <div>
            <div className="mb-1 text-[11px] text-dq-secondary">默认备注模板</div>
            <DQInput value={defNotes} onChange={(e) => setDefNotes(e.target.value)} placeholder="如：内推人：/ 投递账号：" />
          </div>
        </div>
      </div>
    </DQDialog>
  )
}

export function FieldEditorModal({
  board,
  activeSheetId,
  editingField,
  onSave,
  onDelete,
  onClose,
}: {
  board: JobBoard
  activeSheetId: string | null
  editingField: JobBoardField | null
  onSave: (field: JobBoardField) => void
  onDelete?: (field: JobBoardField) => void
  onClose: () => void
}) {
  const [name, setName] = useState(editingField?.name ?? '')
  const [kind, setKind] = useState<JobBoardFieldKind>(editingField?.kind ?? 'select')
  const [scopeSheetId, setScopeSheetId] = useState(editingField?.sheetId ?? activeSheetId ?? '')
  const [dateDefaultToday, setDateDefaultToday] = useState(editingField?.defaultValue === TODAY_TOKEN)
  const [defaultValue, setDefaultValue] = useState(
    editingField?.defaultValue && editingField.defaultValue !== TODAY_TOKEN ? editingField.defaultValue : '',
  )
  const [options, setOptions] = useState<JobBoardOption[]>(editingField?.options ?? [])
  const [newOptLabel, setNewOptLabel] = useState('')
  const [newOptColor, setNewOptColor] = useState('blue')
  const [dragFieldOptId, setDragFieldOptId] = useState<string | null>(null)

  const handleSave = () => {
    const clean = name.trim()
    if (!clean) return
    const dv =
      kind === 'date' && dateDefaultToday
        ? TODAY_TOKEN
        : defaultValue.trim() || undefined
    onSave({
      id: editingField?.id ?? `cf-${Date.now().toString(36)}`,
      name: clean,
      kind,
      sheetId: scopeSheetId || undefined,
      defaultValue: dv,
      options: kind === 'select' || kind === 'multi_select' ? options : undefined,
    })
    onClose()
  }

  return (
    <DQDialog
      open
      title={editingField ? '编辑自定义字段' : '新增自定义字段'}
      onClose={onClose}
      width={520}
      canvasBody
      footer={
        <div className="flex w-full items-center justify-between gap-2">
          <div className="flex items-center gap-2">
            {editingField && onDelete && (
              <DQButton
                destructive
                onClick={() => {
                  onDelete(editingField)
                  onClose()
                }}
              >
                删除字段
              </DQButton>
            )}
            <DQButton onClick={onClose}>取消</DQButton>
          </div>
          <DQButton prominent disabled={!name.trim()} onClick={handleSave}>
            保存字段
          </DQButton>
        </div>
      }
    >
      <div className="space-y-3">
        <div className="space-y-2.5 rounded-[10px] border border-dq-line bg-dq-surface p-3">
          <FieldLabel>字段名称与类型</FieldLabel>
          <DQInput
            value={name}
            onChange={(e) => setName(e.target.value)}
            placeholder="例如：薪资预期 / 面试形式 / 内推码 / 优先级"
          />
          <div className="grid grid-cols-2 gap-2">
            <div>
              <div className="mb-1 text-[11px] text-dq-secondary">字段类型</div>
              <select
                value={kind}
                onChange={(e) => setKind(e.target.value as JobBoardFieldKind)}
                className="w-full rounded-[7px] border border-dq-line bg-dq-canvas px-2 py-1.5 text-[12px] text-dq-ink outline-none"
              >
                {FIELD_KIND_LABELS.map((k) => (
                  <option key={k.id} value={k.id}>{k.label}</option>
                ))}
              </select>
            </div>
            <div>
              <div className="mb-1 text-[11px] text-dq-secondary">显示范围</div>
              <select
                value={scopeSheetId}
                onChange={(e) => setScopeSheetId(e.target.value)}
                className="w-full rounded-[7px] border border-dq-line bg-dq-canvas px-2 py-1.5 text-[12px] text-dq-ink outline-none"
              >
                <option value="">所有分表共用</option>
                {board.sheets.map((s) => (
                  <option key={s.id} value={s.id}>仅「{s.name}」</option>
                ))}
              </select>
            </div>
          </div>
        </div>

        {(kind === 'select' || kind === 'multi_select') && (
          <div className="space-y-2 rounded-[10px] border border-dq-line bg-dq-surface p-3">
            <FieldLabel>{kind === 'multi_select' ? '多选标签选项' : '单选标签选项'}</FieldLabel>
            {options.length > 0 && (
              <div className="space-y-1">
                {options.map((o) => (
                  <div
                    key={o.id}
                    draggable
                    onDragStart={() => setDragFieldOptId(o.id)}
                    onDragOver={(e) => {
                      e.preventDefault()
                      if (!dragFieldOptId || dragFieldOptId === o.id) return
                      setOptions((prev) => {
                        const from = prev.findIndex((x) => x.id === dragFieldOptId)
                        const to = prev.findIndex((x) => x.id === o.id)
                        if (from < 0 || to < 0) return prev
                        const next = [...prev]
                        const [moved] = next.splice(from, 1)
                        next.splice(to, 0, moved)
                        return next
                      })
                    }}
                    onDragEnd={() => setDragFieldOptId(null)}
                    className={`flex items-center justify-between rounded-[7px] bg-dq-canvas px-2.5 py-1.5 cursor-grab active:cursor-grabbing ${
                      dragFieldOptId === o.id ? 'opacity-45' : ''
                    }`}
                  >
                    <div className="flex items-center gap-1.5">
                      <GripVertical className="h-3.5 w-3.5 text-dq-secondary/60" />
                      <FeishuOptionPill label={o.label} color={o.color} compact />
                    </div>
                    <button
                      type="button"
                      onClick={() => {
                        setOptions((prev) => prev.filter((x) => x.id !== o.id))
                        if (kind === 'multi_select') {
                          setDefaultValue(formatMultiValues(parseMultiValues(defaultValue).filter((x) => x !== o.id)))
                        } else if (defaultValue === o.id) {
                          setDefaultValue('')
                        }
                      }}
                      className="rounded p-1 text-dq-secondary hover:text-dq-danger cursor-pointer"
                    >
                      <Trash2 className="h-3.5 w-3.5" />
                    </button>
                  </div>
                ))}
              </div>
            )}
            <div className="flex items-center gap-1.5">
              <DQInput
                value={newOptLabel}
                onChange={(e) => setNewOptLabel(e.target.value)}
                placeholder="新增选项名…"
              />
              <DQButton
                disabled={!newOptLabel.trim()}
                icon={<Plus className="h-3.5 w-3.5" />}
                onClick={() => {
                  const t = newOptLabel.trim()
                  if (!t) return
                  setOptions((prev) => [...prev, { id: t, label: t, color: newOptColor }])
                  setNewOptLabel('')
                }}
              >
                添加
              </DQButton>
            </div>
            <ColorPickerDots value={newOptColor} onChange={setNewOptColor} />
          </div>
        )}

        <div className="space-y-2 rounded-[10px] border border-dq-line bg-dq-surface p-3">
          <FieldLabel>默认值</FieldLabel>
          {kind === 'select' ? (
            <select
              value={defaultValue}
              onChange={(e) => setDefaultValue(e.target.value)}
              className="w-full rounded-[7px] border border-dq-line bg-dq-canvas px-2 py-1.5 text-[12px] text-dq-ink outline-none"
            >
              <option value="">不设默认值</option>
              {options.map((o) => (
                <option key={o.id} value={o.id}>{o.label}</option>
              ))}
            </select>
          ) : kind === 'multi_select' ? (
            options.length === 0 ? (
              <div className="text-[11.5px] text-dq-secondary">暂无选项</div>
            ) : (
              <div className="flex flex-wrap gap-1.5">
                {options.map((o) => {
                  const picked = parseMultiValues(defaultValue)
                  const active = picked.includes(o.id)
                  return (
                    <button
                      key={o.id}
                      type="button"
                      onClick={() => {
                        const next = active ? picked.filter((x) => x !== o.id) : [...picked, o.id]
                        setDefaultValue(formatMultiValues(next))
                      }}
                      className={`rounded-full cursor-pointer transition-opacity ${
                        active ? 'ring-1 ring-dq-accent/70' : 'opacity-45 hover:opacity-80'
                      }`}
                    >
                      <FeishuOptionPill label={o.label} color={o.color} compact />
                    </button>
                  )
                })}
              </div>
            )
          ) : kind === 'date' ? (
            <div className="space-y-2">
              <label className="inline-flex items-center gap-1.5 text-[12px] text-dq-ink cursor-pointer">
                <input
                  type="checkbox"
                  checked={dateDefaultToday}
                  onChange={(e) => setDateDefaultToday(e.target.checked)}
                />
                <span>自动填入当天日期</span>
              </label>
              {!dateDefaultToday && (
                <FeishuDateTimePicker
                  value={defaultValue}
                  placeholder="选择默认日期 / 时间"
                  onChange={setDefaultValue}
                />
              )}
            </div>
          ) : (
            <DQInput
              value={defaultValue}
              onChange={(e) => setDefaultValue(e.target.value)}
              placeholder={kind === 'url' ? 'https://...' : '默认值'}
            />
          )}
        </div>
      </div>
    </DQDialog>
  )
}

export function OptionsManagerModal({
  board,
  initialGroup = 'status',
  onSaveBoard,
  onClose,
}: {
  board: JobBoard
  initialGroup?: 'status' | 'location' | 'channel'
  onSaveBoard: (next: JobBoard) => void
  onClose: () => void
}) {
  const [group, setGroup] = useState<'status' | 'location' | 'channel' | 'jobType'>(initialGroup)
  const [newLabel, setNewLabel] = useState('')
  const [newColor, setNewColor] = useState('blue')
  const [newStage, setNewStage] = useState<JobBoardStage>('in_progress')
  const [dragOptId, setDragOptId] = useState<string | null>(null)
  const [dragList, setDragList] = useState<JobBoardOption[] | null>(null)

  const locOpts = resolvedLocationOptions(board)
  const list =
    group === 'channel'
      ? board.channelOptions
      : group === 'location'
        ? locOpts
        : group === 'jobType'
          ? board.jobTypeOptions
          : board.statusOptions
  const displayList = dragList ?? list

  const commit = (updater: (arr: JobBoardOption[]) => JobBoardOption[]) => {
    const next: JobBoard = {
      ...board,
      statusOptions: group === 'status' ? updater(board.statusOptions) : board.statusOptions,
      locationOptions: group === 'location' ? updater(locOpts) : board.locationOptions,
      channelOptions: group === 'channel' ? updater(board.channelOptions) : board.channelOptions,
      jobTypeOptions: group === 'jobType' ? updater(board.jobTypeOptions) : board.jobTypeOptions,
    }
    onSaveBoard(next)
  }

  return (
    <DQDialog
      open
      title="选项与配色管理"
      onClose={onClose}
      width={500}
      canvasBody
      footer={<DQButton prominent onClick={onClose}>完成</DQButton>}
    >
      <div className="space-y-3">
        <DQSegmented
          fill
          value={group}
          onChange={setGroup}
          options={[
            { value: 'status', title: '进度选项' },
            { value: 'location', title: '地点选项' },
            { value: 'channel', title: '来源选项' },
          ]}
        />
        <div className="max-h-[240px] space-y-1.5 overflow-y-auto pr-0.5">
          {displayList.map((opt) => (
            <div
              key={opt.id}
              draggable
              onDragStart={() => {
                setDragOptId(opt.id)
                setDragList(list)
              }}
              onDragOver={(e) => {
                e.preventDefault()
                if (!dragOptId || dragOptId === opt.id) return
                setDragList((prev) => {
                  const arr = prev ?? list
                  const from = arr.findIndex((x) => x.id === dragOptId)
                  const to = arr.findIndex((x) => x.id === opt.id)
                  if (from < 0 || to < 0 || from === to) return arr
                  const next = [...arr]
                  const [moved] = next.splice(from, 1)
                  next.splice(to, 0, moved)
                  return next
                })
              }}
              onDragEnd={() => {
                if (dragList && dragList.some((x, i) => x.id !== list[i]?.id)) {
                  const finalList = dragList
                  commit(() => finalList)
                }
                setDragOptId(null)
                setDragList(null)
              }}
              className={`flex items-center justify-between gap-2 rounded-[8px] border bg-dq-surface px-2.5 py-1.5 cursor-grab active:cursor-grabbing ${
                dragOptId === opt.id ? 'border-dq-accent/50 shadow-sm' : 'border-dq-line'
              }`}
            >
              <div className="flex items-center gap-2 min-w-0">
                <GripVertical className="h-3.5 w-3.5 shrink-0 text-dq-secondary/60" />
                <FeishuOptionPill label={opt.label} color={opt.color} compact />
                {group === 'status' && (
                  <span className="text-[11px] text-dq-secondary">
                    · {STAGE_LABELS.find((s) => s.id === resolveOptionStage(opt))?.label}
                  </span>
                )}
              </div>
              <div className="flex items-center gap-1.5 shrink-0">
                <select
                  value={opt.color}
                  onChange={(e) =>
                    commit((arr) => arr.map((x) => (x.id === opt.id ? { ...x, color: e.target.value } : x)))
                  }
                  className="rounded-[6px] border border-dq-line bg-dq-canvas px-1.5 py-0.5 text-[11px] text-dq-ink outline-none"
                >
                  {FEISHU_COLORS.map((c) => (
                    <option key={c.id} value={c.id}>{c.label}</option>
                  ))}
                </select>
                {list.length > 1 && (
                  <button
                    type="button"
                    onClick={() => commit((arr) => arr.filter((x) => x.id !== opt.id))}
                    className="rounded p-1 text-dq-secondary hover:text-dq-danger cursor-pointer"
                  >
                    <Trash2 className="h-3.5 w-3.5" />
                  </button>
                )}
              </div>
            </div>
          ))}
        </div>
        <div className="space-y-2 rounded-[10px] border border-dq-line bg-dq-surface p-3">
          <FieldLabel>新增选项</FieldLabel>
          <div className="flex items-center gap-1.5">
            <DQInput
              value={newLabel}
              onChange={(e) => setNewLabel(e.target.value)}
              placeholder="输入新选项名称…"
            />
            {group === 'status' && (
              <select
                value={newStage}
                onChange={(e) => setNewStage(e.target.value as JobBoardStage)}
                className="w-[108px] rounded-[7px] border border-dq-line bg-dq-canvas px-2 py-1.5 text-[11.5px] text-dq-ink outline-none"
              >
                {STAGE_LABELS.map((s) => (
                  <option key={s.id} value={s.id}>{s.label}</option>
                ))}
              </select>
            )}
            <DQButton
              prominent
              disabled={!newLabel.trim()}
              onClick={() => {
                const label = newLabel.trim()
                if (!label) return
                const id = group === 'status' ? `st-${Date.now().toString(36).slice(-5)}` : label
                commit((arr) =>
                  arr.some((x) => x.id === id || x.label === label)
                    ? arr
                    : [...arr, { id, label, color: newColor, stage: group === 'status' ? newStage : undefined }],
                )
                setNewLabel('')
              }}
            >
              添加
            </DQButton>
          </div>
          <ColorPickerDots value={newColor} onChange={setNewColor} />
        </div>
      </div>
    </DQDialog>
  )
}

export function ColumnRenameModal({
  defaultTitle,
  currentTitle,
  onSave,
  onClose,
}: {
  defaultTitle: string
  currentTitle: string
  onSave: (title: string) => void
  onClose: () => void
}) {
  const [title, setTitle] = useState(currentTitle)
  return (
    <DQDialog
      open
      title="重命名字段"
      onClose={onClose}
      width={380}
      canvasBody
      footer={
        <div className="flex w-full items-center justify-between gap-2">
          <DQButton
            onClick={() => {
              onSave('')
              onClose()
            }}
          >
            恢复默认
          </DQButton>
          <div className="flex items-center gap-2">
            <DQButton onClick={onClose}>取消</DQButton>
            <DQButton
              prominent
              onClick={() => {
                onSave(title.trim())
                onClose()
              }}
            >
              保存
            </DQButton>
          </div>
        </div>
      }
    >
      <div className="space-y-2">
        <div className="text-[11.5px] text-dq-secondary">默认名称：{defaultTitle}</div>
        <DQInput
          value={title}
          onChange={(e) => setTitle(e.target.value)}
          placeholder="输入自定义列名，留空恢复默认"
        />
      </div>
    </DQDialog>
  )
}

export function FeishuInlineTextCell({
  value,
  placeholder = '—',
  className = '',
  clampLines = 1,
  compactHeight = false,
  onCommit,
}: {
  value: string
  placeholder?: string
  className?: string
  clampLines?: 1 | 2
  compactHeight?: boolean
  onCommit: (nextValue: string) => void
}) {
  const [editing, setEditing] = useState(false)
  const [draft, setDraft] = useState(value)
  const inputRef = useRef<HTMLInputElement>(null)
  const committedRef = useRef(false)

  useEffect(() => {
    if (!editing) return
    committedRef.current = false
    const el = inputRef.current
    if (el) {
      el.focus()
      const len = el.value.length
      el.setSelectionRange(len, len)
    }
  }, [editing])

  const commit = (save: boolean) => {
    if (committedRef.current) return
    committedRef.current = true
    setEditing(false)
    if (!save) return
    const trimmed = draft.trim()
    if (trimmed !== value) onCommit(trimmed)
  }

  if (editing) {
    return (
      <input
        ref={inputRef}
        value={draft}
        onClick={(e) => e.stopPropagation()}
        onDoubleClick={(e) => e.stopPropagation()}
        onChange={(e) => setDraft(e.target.value)}
        onBlur={() => commit(true)}
        onKeyDown={(e) => {
          if (e.nativeEvent.isComposing) return
          if (e.key === 'Enter') {
            e.preventDefault()
            commit(true)
          } else if (e.key === 'Escape') {
            e.preventDefault()
            commit(false)
          }
        }}
        className="w-full rounded-[5px] border border-dq-accent bg-dq-surface px-1.5 py-0.5 text-[12px] text-dq-ink outline-none"
      />
    )
  }

  return (
    <div
      title="双击编辑"
      onDoubleClick={(e) => {
        e.stopPropagation()
        setDraft(value)
        setEditing(true)
      }}
      className={`w-full select-none ${compactHeight ? '' : 'flex min-h-[24px] items-center'}`}
    >
      <span
        className={`block w-full ${clampLines === 2 ? 'line-clamp-2 break-words' : 'truncate'} ${
          value ? className : 'text-dq-secondary/50'
        }`}
      >
        {value || placeholder}
      </span>
    </div>
  )
}

export function FeishuInlineUrlCell({
  value,
  placeholder = '—',
  onCommit,
}: {
  value: string
  placeholder?: string
  onCommit: (nextValue: string) => void
}) {
  const [editing, setEditing] = useState(false)
  const [draft, setDraft] = useState(value)
  const inputRef = useRef<HTMLInputElement>(null)
  const committedRef = useRef(false)
  const openTimerRef = useRef<number | null>(null)

  const clearOpenTimer = () => {
    if (openTimerRef.current !== null) {
      window.clearTimeout(openTimerRef.current)
      openTimerRef.current = null
    }
  }

  useEffect(() => () => clearOpenTimer(), [])

  useEffect(() => {
    if (!editing) return
    committedRef.current = false
    const el = inputRef.current
    if (el) {
      el.focus()
      const len = el.value.length
      el.setSelectionRange(len, len)
    }
  }, [editing])

  const commit = (save: boolean) => {
    if (committedRef.current) return
    committedRef.current = true
    setEditing(false)
    if (!save) return
    const trimmed = draft.trim()
    if (trimmed !== value.trim()) onCommit(trimmed)
  }

  const startEdit = () => {
    clearOpenTimer()
    setDraft(value)
    setEditing(true)
  }

  if (editing) {
    return (
      <input
        ref={inputRef}
        value={draft}
        onClick={(e) => e.stopPropagation()}
        onDoubleClick={(e) => e.stopPropagation()}
        onChange={(e) => setDraft(e.target.value)}
        onBlur={() => commit(true)}
        onKeyDown={(e) => {
          if (e.nativeEvent.isComposing) return
          if (e.key === 'Enter') {
            e.preventDefault()
            commit(true)
          } else if (e.key === 'Escape') {
            e.preventDefault()
            commit(false)
          }
        }}
        className="w-full rounded-[5px] border border-dq-accent bg-dq-surface px-1.5 py-0.5 text-[11.5px] text-dq-ink outline-none"
      />
    )
  }

  const safe = normalizeExternalUrl(value)
  const clean = value.trim()
  return (
    <div
      title={safe ? `单击打开：${safe}（双击编辑）` : '双击输入链接'}
      onDoubleClick={(e) => {
        e.stopPropagation()
        startEdit()
      }}
      className="flex min-h-[24px] w-full items-center select-none overflow-hidden"
    >
      {safe ? (
        <button
          type="button"
          title={`单击打开：${safe}（双击编辑）`}
          onClick={(e) => {
            e.stopPropagation()
            clearOpenTimer()
            openTimerRef.current = window.setTimeout(() => {
              openTimerRef.current = null
              window.open(safe, '_blank', 'noopener,noreferrer')
            }, 220)
          }}
          onDoubleClick={(e) => {
            e.stopPropagation()
            startEdit()
          }}
          className="inline-flex max-w-full items-center gap-1 rounded-[6px] bg-dq-soft px-[7px] py-[3px] text-[11px] font-medium text-dq-accent hover:bg-dq-accent/15 transition-colors cursor-pointer"
        >
          <Link2 className="h-3 w-3 shrink-0" />
          <span className="truncate">{shortUrlHost(clean)}</span>
        </button>
      ) : (
        <span className={`truncate text-[11.5px] ${clean ? 'text-dq-secondary' : 'text-dq-secondary/50'}`}>
          {clean || placeholder}
        </span>
      )}
    </div>
  )
}

const WEEKDAYS_CN = ['一', '二', '三', '四', '五', '六', '日']
const QUICK_HOURS: Array<[string, number, number]> = [
  ['10:00', 10, 0],
  ['14:00', 14, 0],
  ['15:00', 15, 0],
  ['16:00', 16, 0],
  ['19:00', 19, 0],
]

export function FeishuDateTimePicker({
  value,
  placeholder = '选择日期',
  defaultIncludeTime = false,
  allowClear = true,
  bordered = true,
  compact = false,
  triggerOnDoubleClick = false,
  fillCell = false,
  tooltip,
  renderTrigger,
  onChange,
}: {
  value: string
  placeholder?: string
  defaultIncludeTime?: boolean
  allowClear?: boolean
  bordered?: boolean
  compact?: boolean
  triggerOnDoubleClick?: boolean
  fillCell?: boolean
  tooltip?: string
  renderTrigger?: () => ReactNode
  onChange: (nextValue: string) => void
}) {
  const [open, setOpen] = useState(false)
  const now = new Date()
  const [viewYear, setViewYear] = useState(now.getFullYear())
  const [viewMonth, setViewMonth] = useState(now.getMonth() + 1)
  const [selYear, setSelYear] = useState(now.getFullYear())
  const [selMonth, setSelMonth] = useState(now.getMonth() + 1)
  const [selDay, setSelDay] = useState(now.getDate())
  const [includeTime, setIncludeTime] = useState(defaultIncludeTime)
  const [hour, setHour] = useState(14)
  const [minute, setMinute] = useState(0)
  const ref = useRef<HTMLDivElement>(null)

  useEffect(() => {
    if (!open) return
    const onDown = (e: MouseEvent) => {
      if (ref.current && !ref.current.contains(e.target as Node)) setOpen(false)
    }
    document.addEventListener('mousedown', onDown)
    return () => document.removeEventListener('mousedown', onDown)
  }, [open])

  const openPicker = (forceOpen = false) => {
    if (open && !forceOpen) {
      setOpen(false)
      return
    }
    if (open && forceOpen) return
    const parsed = parseDateTimeParts(value)
    if (parsed) {
      setViewYear(parsed.year)
      setViewMonth(parsed.month)
      setSelYear(parsed.year)
      setSelMonth(parsed.month)
      setSelDay(parsed.day)
      setIncludeTime(parsed.hasTime)
      setHour(parsed.hour)
      setMinute(parsed.minute)
    } else {
      const d = new Date()
      setViewYear(d.getFullYear())
      setViewMonth(d.getMonth() + 1)
      setSelYear(d.getFullYear())
      setSelMonth(d.getMonth() + 1)
      setSelDay(d.getDate())
      setIncludeTime(defaultIncludeTime)
      setHour(14)
      setMinute(0)
    }
    setOpen(true)
  }

  const clean = value.trim()
  const firstDow = (new Date(viewYear, viewMonth - 1, 1).getDay() + 6) % 7
  const daysInMonth = new Date(viewYear, viewMonth, 0).getDate()
  const cells: Array<number | null> = [
    ...Array.from({ length: firstDow }, () => null),
    ...Array.from({ length: daysInMonth }, (_, i) => i + 1),
  ]

  const shiftMonth = (delta: number) => {
    let m = viewMonth + delta
    let y = viewYear
    if (m < 1) {
      m = 12
      y -= 1
    } else if (m > 12) {
      m = 1
      y += 1
    }
    setViewYear(y)
    setViewMonth(m)
  }

  const pickDay = (d: number) => {
    setSelYear(viewYear)
    setSelMonth(viewMonth)
    setSelDay(d)
    onChange(formatDateTimeParts(viewYear, viewMonth, d, includeTime, hour, minute))
  }

  const timeValue = `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`
  const today = new Date()

  return (
    <div
      ref={ref}
      className={`relative ${bordered || fillCell ? 'block w-full' : 'inline-block max-w-full'}`}
      onClick={(e) => e.stopPropagation()}
    >
      {triggerOnDoubleClick ? (
        <div
          title={tooltip || '双击选择日期时间'}
          onDoubleClick={(e) => {
            e.stopPropagation()
            openPicker(true)
          }}
          className={`dq-tabular flex min-h-[24px] items-center select-none ${fillCell ? 'w-full' : ''}`}
        >
          {renderTrigger ? (
            renderTrigger()
          ) : (
            <span
              className={`rounded-[6px] px-1 py-0.5 text-[11.5px] hover:bg-dq-hover/75 transition-colors truncate ${
                clean ? 'text-dq-ink' : 'text-dq-secondary/60'
              }`}
            >
              {clean || placeholder}
            </span>
          )}
        </div>
      ) : (
        <button
          type="button"
          title={tooltip}
          onClick={() => openPicker(false)}
          className={`dq-tabular flex items-center justify-between gap-1.5 text-left cursor-pointer transition-colors ${
            bordered
              ? `w-full rounded-[7px] border bg-dq-canvas ${
                  open ? 'border-dq-accent' : 'border-dq-line hover:border-dq-accent/50'
                } ${compact ? 'px-2 py-1 text-[11.5px]' : 'px-2.5 py-1.5 text-[12px]'}`
              : 'rounded-[6px] px-1 py-0.5 text-[11.5px] hover:bg-dq-hover/75'
          }`}
        >
          {renderTrigger ? (
            renderTrigger()
          ) : (
            <span className={`truncate ${clean ? 'text-dq-ink' : 'text-dq-secondary/60'}`}>
              {clean || placeholder}
            </span>
          )}
          {bordered && <Calendar className="h-3.5 w-3.5 shrink-0 text-dq-secondary/80" />}
        </button>
      )}

      {open && (
        <div className="absolute left-0 top-full z-40 mt-1 w-[264px] rounded-[10px] border border-dq-line bg-dq-surface p-2.5 shadow-xl">
          <div className="mb-2 flex items-center justify-between">
            <button
              type="button"
              onClick={() => shiftMonth(-1)}
              className="rounded p-1 text-dq-secondary hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
            >
              <ChevronLeft className="h-3.5 w-3.5" />
            </button>
            <span className="dq-tabular text-[12px] font-semibold text-dq-ink">
              {viewYear}年{viewMonth}月
            </span>
            <button
              type="button"
              onClick={() => shiftMonth(1)}
              className="rounded p-1 text-dq-secondary hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
            >
              <ChevronRight className="h-3.5 w-3.5" />
            </button>
          </div>
          <div className="mb-1 grid grid-cols-7 text-center text-[10.5px] text-dq-secondary">
            {WEEKDAYS_CN.map((w) => (
              <span key={w} className="py-0.5">{w}</span>
            ))}
          </div>
          <div className="grid grid-cols-7 gap-0.5 text-center text-[11.5px]">
            {cells.map((day, i) => {
              if (day === null) return <span key={`e-${i}`} />
              const isSelected = Boolean(clean) && viewYear === selYear && viewMonth === selMonth && day === selDay
              const isToday =
                viewYear === today.getFullYear() &&
                viewMonth === today.getMonth() + 1 &&
                day === today.getDate()
              return (
                <button
                  key={day}
                  type="button"
                  onClick={() => pickDay(day)}
                  className={`dq-tabular h-7 rounded-[6px] cursor-pointer transition-colors ${
                    isSelected
                      ? 'bg-dq-accent font-semibold text-white'
                      : isToday
                        ? 'bg-dq-soft font-semibold text-dq-accent hover:bg-dq-accent/20'
                        : 'text-dq-ink hover:bg-dq-hover'
                  }`}
                >
                  {day}
                </button>
              )
            })}
          </div>

          <div className="mt-2 space-y-2 border-t border-dq-line pt-2">
            <div className="flex items-center justify-between gap-2">
              <label className="inline-flex items-center gap-1.5 text-[11.5px] text-dq-ink cursor-pointer">
                <input
                  type="checkbox"
                  checked={includeTime}
                  onChange={(e) => {
                    const nextInc = e.target.checked
                    setIncludeTime(nextInc)
                    onChange(formatDateTimeParts(selYear, selMonth, selDay, nextInc, hour, minute))
                  }}
                />
                <span>具体时间</span>
              </label>
              {includeTime && (
                <input
                  type="time"
                  value={timeValue}
                  onChange={(e) => {
                    const [h, m] = e.target.value.split(':').map(Number)
                    if (Number.isFinite(h) && Number.isFinite(m)) {
                      setHour(h)
                      setMinute(m)
                      onChange(formatDateTimeParts(selYear, selMonth, selDay, true, h, m))
                    }
                  }}
                  className="dq-tabular rounded-[6px] border border-dq-line bg-dq-canvas px-1.5 py-0.5 text-[11.5px] text-dq-ink outline-none"
                />
              )}
            </div>
            {includeTime && (
              <div className="flex flex-wrap gap-1">
                {QUICK_HOURS.map(([label, h, m]) => (
                  <button
                    key={label}
                    type="button"
                    onClick={() => {
                      setHour(h)
                      setMinute(m)
                      setIncludeTime(true)
                      onChange(formatDateTimeParts(selYear, selMonth, selDay, true, h, m))
                    }}
                    className={`dq-tabular rounded-full px-2 py-0.5 text-[10.5px] font-medium cursor-pointer ${
                      hour === h && minute === m
                        ? 'bg-dq-soft text-dq-accent'
                        : 'bg-dq-canvas text-dq-secondary hover:text-dq-ink'
                    }`}
                  >
                    {label}
                  </button>
                ))}
              </div>
            )}
            <div className="flex items-center justify-between gap-1.5 pt-0.5">
              <div className="flex items-center gap-1.5">
                <DQButton
                  onClick={() => {
                    const t = new Date()
                    const y = t.getFullYear()
                    const m = t.getMonth() + 1
                    const d = t.getDate()
                    setViewYear(y)
                    setViewMonth(m)
                    setSelYear(y)
                    setSelMonth(m)
                    setSelDay(d)
                    onChange(formatDateTimeParts(y, m, d, includeTime, hour, minute))
                  }}
                >
                  今天
                </DQButton>
                {allowClear && clean && (
                  <DQButton
                    onClick={() => {
                      onChange('')
                      setOpen(false)
                    }}
                  >
                    清空
                  </DQButton>
                )}
              </div>
              <DQButton
                prominent
                onClick={() => {
                  onChange(formatDateTimeParts(selYear, selMonth, selDay, includeTime, hour, minute))
                  setOpen(false)
                }}
              >
                确定
              </DQButton>
            </div>
          </div>
        </div>
      )}
    </div>
  )
}
