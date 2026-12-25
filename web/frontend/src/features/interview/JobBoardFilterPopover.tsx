import { useEffect, useMemo, useRef, useState } from 'react'
import { Check, Filter, Search, X } from 'lucide-react'
import { DQButton } from '@/components/dq'
import type { JobApplication, JobBoard, JobBoardFilter, JobBoardFilterOp } from '@/lib/interviewTypes'
import { getColorMeta } from './jobBoardUtils'
import {
  filterOpUsesMultiValues,
  filterOpUsesTextValue,
  formatFilterPillSummary,
  getDefaultFilterOp,
  getFilterChoices,
  getFilterColumnMeta,
  getFilterOpLabel,
  getSupportedFilterOps,
  sanitizeJobBoardFilter,
} from './jobBoardFilterUtils'

interface ColumnFilterEditorProps {
  board: JobBoard
  sheetRows: JobApplication[]
  columnOptions?: Array<{ key: string; title: string }>
  initialColumn: string
  existingFilter?: JobBoardFilter | null
  onApply: (next: JobBoardFilter) => void
  onClear?: () => void
}

function ColumnFilterEditor({
  board,
  sheetRows,
  columnOptions,
  initialColumn,
  existingFilter,
  onApply,
  onClear,
}: ColumnFilterEditorProps) {
  const [selectedColumn, setSelectedColumn] = useState(existingFilter?.column ?? initialColumn)
  const [selectedOp, setSelectedOp] = useState<JobBoardFilterOp>(
    existingFilter?.op ?? getDefaultFilterOp(board, existingFilter?.column ?? initialColumn),
  )
  const [selectedValues, setSelectedValues] = useState<string[]>(existingFilter?.values ?? [])
  const [textValue, setTextValue] = useState(existingFilter?.value ?? '')
  const [choiceSearch, setChoiceSearch] = useState('')

  useEffect(() => {
    const col = existingFilter?.column ?? initialColumn
    setSelectedColumn(col)
    setSelectedOp(existingFilter?.op ?? getDefaultFilterOp(board, col))
    setSelectedValues(existingFilter?.values ?? [])
    setTextValue(existingFilter?.value ?? '')
    setChoiceSearch('')
  }, [existingFilter, initialColumn, board])

  const meta = useMemo(() => getFilterColumnMeta(board, selectedColumn), [board, selectedColumn])
  const supportedOps = useMemo(() => getSupportedFilterOps(board, selectedColumn), [board, selectedColumn])
  const allChoices = useMemo(() => getFilterChoices(board, selectedColumn, sheetRows), [board, selectedColumn, sheetRows])
  const choices = useMemo(() => {
    const q = choiceSearch.trim().toLowerCase()
    return q ? allChoices.filter((c) => c.label.toLowerCase().includes(q)) : allChoices
  }, [allChoices, choiceSearch])

  const usesMulti = filterOpUsesMultiValues(selectedOp)
  const usesText = filterOpUsesTextValue(selectedOp)
  const canApply = usesMulti
    ? selectedValues.length > 0
    : usesText
      ? textValue.trim().length > 0
      : true

  const submit = () => {
    const draft: JobBoardFilter = {
      id: existingFilter?.id ?? `flt-${Date.now().toString(36).slice(-5)}${Math.random().toString(36).slice(2, 5)}`,
      column: selectedColumn,
      op: selectedOp,
      values: usesMulti ? selectedValues : undefined,
      value: usesText ? textValue : undefined,
    }
    const clean = sanitizeJobBoardFilter(draft)
    if (clean) onApply(clean)
  }

  const toggleVal = (id: string) => {
    setSelectedValues((prev) => (prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id]))
  }

  return (
    <div className="space-y-2.5">
      <div className="flex items-center justify-between gap-2">
        {columnOptions ? (
          <select
            value={selectedColumn}
            onChange={(e) => {
              const newCol = e.target.value
              setSelectedColumn(newCol)
              const ops = getSupportedFilterOps(board, newCol)
              if (!ops.includes(selectedOp)) setSelectedOp(ops[0] ?? 'contains')
              setSelectedValues([])
              setTextValue('')
              setChoiceSearch('')
            }}
            className="max-w-[140px] truncate rounded-[6px] border border-dq-line bg-dq-canvas px-2 py-1 text-[11.5px] font-medium text-dq-ink outline-none cursor-pointer"
          >
            {columnOptions.map((c) => (
              <option key={c.key} value={c.key}>
                {c.title}
              </option>
            ))}
          </select>
        ) : (
          <span className="truncate text-[12px] font-semibold text-dq-ink">筛选「{meta.title}」</span>
        )}
        <select
          value={selectedOp}
          onChange={(e) => setSelectedOp(e.target.value as JobBoardFilterOp)}
          className="rounded-[6px] border border-dq-line bg-dq-canvas px-2 py-1 text-[11.5px] text-dq-ink outline-none cursor-pointer"
        >
          {supportedOps.map((op) => (
            <option key={op} value={op}>
              {getFilterOpLabel(op, meta)}
            </option>
          ))}
        </select>
      </div>

      {usesMulti && (
        <div className="space-y-1.5">
          {allChoices.length > 6 && (
            <div className="flex items-center gap-1.5 rounded-[6px] border border-dq-line/85 bg-dq-canvas px-2 py-1">
              <Search className="h-3 w-3 shrink-0 text-dq-secondary" />
              <input
                value={choiceSearch}
                onChange={(e) => setChoiceSearch(e.target.value)}
                placeholder="过滤选项…"
                className="min-w-0 flex-1 bg-transparent text-[11.5px] text-dq-ink outline-none placeholder:text-dq-secondary/70"
              />
              {choiceSearch && (
                <button type="button" onClick={() => setChoiceSearch('')} className="text-dq-secondary hover:text-dq-ink cursor-pointer">
                  <X className="h-3 w-3" />
                </button>
              )}
            </div>
          )}
          {choices.length === 0 ? (
            <div className="py-2.5 text-center text-[11.5px] text-dq-secondary">
              {allChoices.length === 0 ? '当前分表暂无可选值，可切换为「包含」自定义输入' : '无匹配选项'}
            </div>
          ) : (
            <div className="max-h-[210px] space-y-0.5 overflow-y-auto pr-0.5">
              {choices.map((c) => {
                const checked = selectedValues.includes(c.id)
                const colorMeta = c.color ? getColorMeta(c.color) : null
                return (
                  <button
                    key={c.id}
                    type="button"
                    onClick={() => toggleVal(c.id)}
                    className={`flex w-full items-center justify-between gap-2 rounded-[6px] px-2 py-1 text-left transition-colors cursor-pointer ${
                      checked ? 'bg-dq-soft/75' : 'hover:bg-dq-hover'
                    }`}
                  >
                    <span className="flex min-w-0 items-center gap-2">
                      <span
                        className={`inline-flex h-3.5 w-3.5 shrink-0 items-center justify-center rounded-[3px] border ${
                          checked
                            ? 'border-dq-accent bg-dq-accent text-white'
                            : 'border-dq-line bg-dq-surface'
                        }`}
                      >
                        {checked && <Check className="h-2.5 w-2.5 stroke-[3]" />}
                      </span>
                      {colorMeta ? (
                        <span
                          className={`inline-flex max-w-[160px] items-center truncate rounded-full border px-2 py-0.5 text-[11px] font-medium ${colorMeta.pillClass}`}
                        >
                          {c.label}
                        </span>
                      ) : (
                        <span className="truncate text-[12px] text-dq-ink">{c.label}</span>
                      )}
                    </span>
                    <span className="dq-tabular shrink-0 text-[10.5px] text-dq-secondary">{c.count}</span>
                  </button>
                )
              })}
            </div>
          )}
        </div>
      )}

      {usesText && (
        <input
          autoFocus
          value={textValue}
          onChange={(e) => setTextValue(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === 'Enter' && canApply) {
              e.preventDefault()
              submit()
            }
          }}
          placeholder={meta.isDate ? '如 12-24 或 2026-12-24' : meta.isNumber ? '输入数字…' : '输入筛选关键字…'}
          className="w-full rounded-[7px] border border-dq-line bg-dq-canvas px-2.5 py-1.5 text-[12px] text-dq-ink outline-none focus:border-dq-accent placeholder:text-dq-secondary/70"
        />
      )}

      <div className="flex items-center justify-between pt-0.5">
        {onClear ? (
          <button
            type="button"
            onClick={onClear}
            className="text-[11.5px] text-dq-danger hover:underline cursor-pointer"
          >
            移除此条件
          </button>
        ) : usesMulti && selectedValues.length > 0 ? (
          <button
            type="button"
            onClick={() => setSelectedValues([])}
            className="text-[11.5px] text-dq-secondary hover:text-dq-ink cursor-pointer"
          >
            清空勾选
          </button>
        ) : (
          <span />
        )}
        <DQButton prominent disabled={!canApply} onClick={submit}>
          {existingFilter ? '更新筛选' : '应用筛选'}
        </DQButton>
      </div>
    </div>
  )
}

export interface JobBoardFilterPopoverState {
  mode: 'toolbar' | 'column'
  x: number
  y: number
  column?: string
  filter?: JobBoardFilter
}

interface JobBoardFilterPopoverProps {
  state: JobBoardFilterPopoverState
  board: JobBoard
  sheetRows: JobApplication[]
  columnOptions: Array<{ key: string; title: string }>
  activeFilters: JobBoardFilter[]
  onUpsertFilter: (next: JobBoardFilter) => void
  onRemoveFilter: (id: string) => void
  onClearAll: () => void
  onClose: () => void
}

export function JobBoardFilterPopover({
  state,
  board,
  sheetRows,
  columnOptions,
  activeFilters,
  onUpsertFilter,
  onRemoveFilter,
  onClearAll,
  onClose,
}: JobBoardFilterPopoverProps) {
  const ref = useRef<HTMLDivElement>(null)
  const [editing, setEditing] = useState<JobBoardFilter | null>(state.filter ?? null)

  useEffect(() => {
    setEditing(state.filter ?? null)
  }, [state.filter, state.column, state.mode])

  useEffect(() => {
    const onDown = (e: MouseEvent) => {
      if (ref.current && !ref.current.contains(e.target as Node)) onClose()
    }
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose()
    }
    document.addEventListener('mousedown', onDown)
    document.addEventListener('keydown', onKey)
    return () => {
      document.removeEventListener('mousedown', onDown)
      document.removeEventListener('keydown', onKey)
    }
  }, [onClose])

  const width = state.mode === 'toolbar' ? 312 : 292
  const left = Math.max(12, Math.min(state.x, window.innerWidth - width - 12))
  const top = Math.max(12, Math.min(state.y, window.innerHeight - 390))

  const defaultCol =
    state.column ??
    editing?.column ??
    columnOptions.find((c) => c.key === 'status')?.key ??
    columnOptions[0]?.key ??
    'company'

  return (
    <div
      ref={ref}
      style={{ left, top, width }}
      className="fixed z-50 rounded-[11px] border border-dq-line bg-dq-surface p-3 shadow-2xl"
    >
      {state.mode === 'toolbar' && activeFilters.length > 0 && (
        <div className="mb-2.5 space-y-1.5 border-b border-dq-line pb-2.5">
          <div className="flex items-center justify-between">
            <span className="text-[11px] font-semibold text-dq-secondary">
              已生效筛选（{activeFilters.length}）
            </span>
            <button
              type="button"
              onClick={() => {
                onClearAll()
                onClose()
              }}
              className="text-[11px] font-medium text-dq-accent hover:underline cursor-pointer"
            >
              清空全部
            </button>
          </div>
          <div className="space-y-1">
            {activeFilters.map((flt) => {
              const selected = editing?.id === flt.id
              return (
                <div
                  key={flt.id}
                  className={`flex items-center justify-between gap-1 rounded-[7px] border px-2 py-1 text-[11.5px] ${
                    selected
                      ? 'border-dq-accent/45 bg-dq-soft text-dq-accent'
                      : 'border-dq-line/80 bg-dq-canvas text-dq-ink'
                  }`}
                >
                  <button
                    type="button"
                    onClick={() => setEditing(flt)}
                    className="flex min-w-0 flex-1 items-center gap-1.5 text-left font-medium cursor-pointer"
                  >
                    <Filter className="h-3 w-3 shrink-0" />
                    <span className="truncate">{formatFilterPillSummary(board, flt)}</span>
                  </button>
                  <button
                    type="button"
                    title="移除此筛选"
                    onClick={() => {
                      if (editing?.id === flt.id) setEditing(null)
                      onRemoveFilter(flt.id)
                    }}
                    className="rounded p-0.5 text-dq-secondary hover:text-dq-ink cursor-pointer"
                  >
                    <X className="h-3 w-3" />
                  </button>
                </div>
              )
            })}
          </div>
        </div>
      )}

      <ColumnFilterEditor
        board={board}
        sheetRows={sheetRows}
        columnOptions={state.mode === 'toolbar' ? columnOptions : undefined}
        initialColumn={defaultCol}
        existingFilter={state.mode === 'toolbar' ? editing : (state.filter ?? null)}
        onApply={(next) => {
          onUpsertFilter(next)
          if (state.mode === 'column') {
            onClose()
          } else {
            setEditing(null)
          }
        }}
        onClear={
          state.mode === 'column' && state.filter
            ? () => {
                onRemoveFilter(state.filter!.id)
                onClose()
              }
            : state.mode === 'toolbar' && editing
              ? () => {
                  onRemoveFilter(editing.id)
                  setEditing(null)
                }
              : undefined
        }
      />
    </div>
  )
}
