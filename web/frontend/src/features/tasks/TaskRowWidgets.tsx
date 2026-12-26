import { useState, useRef, type RefObject } from 'react'
import { Check, ChevronDown, Minus, Plus } from 'lucide-react'
import { DQButton, DQIconButton, FieldError } from '@/components/dq'
import { AnchoredPopover } from '@/components/dq/AnchoredPopover'
import { quotaApi } from '@/lib/quotaApi'
import { formatUnitLabel, unitKeyOf, type TaskView } from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'

// Exact DQOptionPalette from TaskOptionAccumulatedView.swift
const OPTION_PALETTE_LIGHT = [
  '#165A9E',
  '#1D7A6C',
  '#8F6A3E',
  '#6A5ACD',
  '#C25E7A',
  '#2F8592',
  '#9C6B30',
  '#5C7A47',
]
const OPTION_PALETTE_DARK = [
  '#5EB7F2',
  '#4CC3AE',
  '#C9A270',
  '#9B8AFB',
  '#E68AA5',
  '#5CC2D0',
  '#D9A462',
  '#8CB86E',
]

export function optionPaletteColor(index: number, dark: boolean): string {
  const arr = dark ? OPTION_PALETTE_DARK : OPTION_PALETTE_LIGHT
  return arr[Math.abs(index) % arr.length]
}

export function TaskOptionsBar({ task }: { task: TaskView }) {
  const run = useQuotaStore((s) => s.run)
  const language = useAppStore((s) => s.language)
  const t = useT()
  const [open, setOpen] = useState(false)
  const ref = useRef<HTMLDivElement>(null)

  const options = task.options ?? []
  const selected = options.find((o) => o.id === task.selectedOptionID) ?? options[0]
  if (!selected) return null

  const selectedCount = task.optionCompleted?.[selected.id] ?? 0
  const unit = formatUnitLabel(task.unit, task.countUnit, language)

  return (
    <div ref={ref} className="relative">
      <button
        type="button"
        onClick={() => setOpen((v) => !v)}
        title={t('切换当前执行方式', 'Switch task option')}
        className="inline-flex h-[23px] max-w-[148px] items-center gap-1 rounded-[5px] px-[5px] text-[11px] font-medium text-dq-secondary transition-colors hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
      >
        <span className="truncate">{selected.title}</span>
        {selectedCount > 0 && (
          <span className="dq-tabular rounded-full bg-dq-soft px-[4px] py-[0.5px] text-[10px] font-semibold text-dq-accent">
            {selectedCount}
          </span>
        )}
        <ChevronDown className="h-[10px] w-[10px] shrink-0 stroke-[2.2]" />
      </button>

      <AnchoredPopover open={open} anchorRef={ref} onClose={() => setOpen(false)} align="right" minWidth={154}>
        <div className="rounded-[10px] border border-dq-line bg-dq-surface p-1 shadow-xl">
          {options.map((opt) => {
            const count = task.optionCompleted?.[opt.id] ?? 0
            const isSel = opt.id === selected.id
            return (
              <button
                key={opt.id}
                type="button"
                onClick={() => {
                  setOpen(false)
                  void run(() => quotaApi.selectOption(task.id, opt.id))
                }}
                className="flex w-full items-center gap-2 rounded-[7px] px-2 py-1.5 text-left text-[12px] text-dq-ink hover:bg-dq-hover cursor-pointer"
              >
                <span className="w-3 shrink-0 text-dq-accent">
                  {isSel && <Check className="h-3 w-3 stroke-[2.5]" />}
                </span>
                <span className="flex-1 truncate">{opt.title}</span>
                {count > 0 && (
                  <span className="dq-tabular text-[11px] text-dq-secondary">
                    {count} {unit}
                  </span>
                )}
              </button>
            )
          })}
        </div>
      </AnchoredPopover>
    </div>
  )
}

export function TaskOptionAccumulatedStrip({
  task,
  onOpenOverview,
  onOpenAllocate,
}: {
  task: TaskView
  onOpenOverview: () => void
  onOpenAllocate: () => void
}) {
  const language = useAppStore((s) => s.language)
  const dark = useAppStore((s) => s.resolvedDark)
  const t = useT()

  const breakdowns = task.accumulatedWork.optionBreakdowns ?? []
  if (breakdowns.length === 0) return null
  const currentKey = unitKeyOf(task.unit, task.countUnit)
  const primary = breakdowns.find((b) => b.id === currentKey) ?? breakdowns[0]
  if (!primary) return null

  const hasOptions = (task.options ?? []).length > 0
  const showUnassigned = primary.remainingUnattributed > 0 && hasOptions
  const nonZero = (primary.items ?? [])
    .map((item, idx) => ({ item, idx }))
    .filter(({ item }) => item.total > 0)
  const extraUnits = Math.max(0, breakdowns.length - 1)
  const unit = formatUnitLabel(primary.unit, primary.countUnit, language)

  if (nonZero.length === 0 && !showUnassigned) return null

  const limit = showUnassigned ? 2 : 3
  const visible = nonZero.slice(0, limit)
  const overflow = Math.max(0, nonZero.length - visible.length)

  return (
    <div className="flex items-center justify-end gap-[5px]">
      {visible.map(({ item, idx }) => (
        <button
          key={item.id}
          type="button"
          onClick={onOpenOverview}
          title={`${item.title} ${item.total} ${unit}`}
          className="inline-flex items-center gap-[3.5px] rounded-full border border-dq-line/85 bg-dq-canvas/75 px-[6px] py-[2px] text-[10px] leading-none hover:bg-dq-hover cursor-pointer"
        >
          <span
            className="h-[4.5px] w-[4.5px] shrink-0 rounded-full"
            style={{ backgroundColor: optionPaletteColor(idx, dark) }}
          />
          <span className="max-w-[56px] truncate text-dq-secondary">{item.title}</span>
          <span className="dq-tabular font-semibold text-dq-ink/90">
            {extraUnits > 0 ? `${item.total}${unit}` : item.total}
          </span>
        </button>
      ))}
      {showUnassigned && (
        <button
          type="button"
          onClick={onOpenAllocate}
          title={t(
            `点击将 ${primary.remainingUnattributed} ${unit} 历史累计分配到各选项`,
            `Click to assign ${primary.remainingUnattributed} ${unit} to options`,
          )}
          className="inline-flex items-center gap-[3.5px] rounded-full border border-dashed border-dq-warning/55 bg-dq-warning/[0.08] px-[6px] py-[2px] text-[10px] leading-none text-dq-warning cursor-pointer hover:bg-dq-warning/15"
        >
          <span className="h-[4.5px] w-[4.5px] shrink-0 rounded-full border border-dq-warning" />
          <span>{t('未归属', 'Unassigned')}</span>
          <span className="dq-tabular font-semibold">{primary.remainingUnattributed}</span>
        </button>
      )}
      {overflow > 0 && (
        <button
          type="button"
          onClick={onOpenOverview}
          className="dq-tabular rounded-full border border-dq-line/85 bg-dq-canvas/75 px-[5px] py-[2px] text-[9.5px] font-semibold text-dq-secondary hover:bg-dq-hover cursor-pointer"
        >
          +{overflow}
        </button>
      )}
    </div>
  )
}

export function ProgressPopover({
  task,
  anchorRef,
  onClose,
}: {
  task: TaskView
  anchorRef: RefObject<HTMLElement | null>
  onClose: () => void
}) {
  const run = useQuotaStore((s) => s.run)
  const language = useAppStore((s) => s.language)
  const t = useT()

  const options = task.options ?? []
  const hasOptions = options.length > 0
  const unit = formatUnitLabel(task.unit, task.countUnit, language)
  const step = task.unit === 'minutes' ? 5 : 1

  const [valueInput, setValueInput] = useState(() => String(task.completed))
  const [optInputs, setOptInputs] = useState<Record<string, string>>(() => {
    const map: Record<string, string> = {}
    for (const o of options) map[o.id] = String(task.optionCompleted?.[o.id] ?? 0)
    return map
  })

  const parsedTotal = (() => {
    if (hasOptions) {
      let sum = 0
      for (const o of options) {
        const raw = (optInputs[o.id] ?? '0').trim()
        if (!raw) continue
        if (!/^\d+$/.test(raw)) return null
        const n = Number(raw)
        if (n > 1_000_000) return null
        sum += n
        if (sum > 1_000_000) return null
      }
      return sum
    }
    const raw = valueInput.trim()
    if (!/^\d+$/.test(raw)) return null
    const n = Number(raw)
    return n <= 1_000_000 ? n : null
  })()

  const commit = async () => {
    if (parsedTotal === null) return
    if (hasOptions) {
      const vals: Record<string, number> = {}
      for (const o of options) vals[o.id] = Number((optInputs[o.id] ?? '0').trim() || '0')
      await run(() => quotaApi.setOptionProgress(task.id, vals), undefined, { queueKey: task.id })
    } else {
      await run(() => quotaApi.setProgress(task.id, parsedTotal), undefined, { queueKey: task.id })
    }
    onClose()
  }

  const selectedOpt = options.find((o) => o.id === task.selectedOptionID) ?? options[0]
  const quickIncrements = task.unit === 'count' ? [1, 5, 10] : [5, 15, 30]
  const goalVal = task.totalGoalTarget ?? task.recommendedTarget ?? null
  const curVal = parsedTotal ?? task.completed

  return (
    <AnchoredPopover
      open
      anchorRef={anchorRef}
      onClose={onClose}
      align="right"
      minWidth={hasOptions ? 286 : 262}
    >
      <div
        style={{ width: hasOptions ? 286 : 262 }}
        className="space-y-3 rounded-[12px] border border-dq-line bg-dq-surface p-4 text-left shadow-2xl"
      >
        <div className="flex items-center justify-between">
          <span className="text-[13.5px] font-semibold text-dq-ink">{t('完成量', 'Progress')}</span>
          <span className="dq-tabular text-[11px] text-dq-secondary">
            {t(`基本 ${task.totalTarget} ${unit}`, `Baseline ${task.totalTarget} ${unit}`)}
          </span>
        </div>

        {hasOptions ? (
          <>
            <div className="space-y-2">
              {options.map((opt) => {
                const isSel = opt.id === selectedOpt?.id
                const cur = Number((optInputs[opt.id] ?? '0').trim() || '0') || 0
                return (
                  <div key={opt.id} className="flex items-center gap-1.5">
                    <span
                      className={`min-w-0 flex-1 truncate text-[12px] ${
                        isSel ? 'font-semibold text-dq-accent' : 'text-dq-ink'
                      }`}
                    >
                      {opt.title}
                    </span>
                    <DQIconButton
                      disabled={cur <= 0}
                      onClick={() =>
                        setOptInputs((m) => ({ ...m, [opt.id]: String(Math.max(0, cur - step)) }))
                      }
                    >
                      <Minus className="h-3 w-3" />
                    </DQIconButton>
                    <input
                      autoFocus={isSel}
                      type="text"
                      inputMode="numeric"
                      value={optInputs[opt.id] ?? '0'}
                      onChange={(e) => setOptInputs((m) => ({ ...m, [opt.id]: e.target.value }))}
                      onKeyDown={(e) => {
                        if (e.key === 'Enter') void commit()
                      }}
                      className="dq-tabular w-[54px] rounded-[7px] border border-dq-line bg-dq-canvas px-2 py-1 text-right text-[12.5px] font-medium text-dq-ink outline-none focus:border-dq-accent"
                    />
                    <DQIconButton
                      onClick={() =>
                        setOptInputs((m) => ({ ...m, [opt.id]: String(Math.min(1_000_000, cur + step)) }))
                      }
                    >
                      <Plus className="h-3 w-3" />
                    </DQIconButton>
                  </div>
                )
              })}
            </div>
            <div className="flex flex-wrap items-center justify-between gap-1 text-[11px]">
              <span className="dq-tabular font-medium text-dq-secondary">
                {t(
                  `合计 ${parsedTotal ?? '—'} / ${task.totalTarget} ${unit}`,
                  `Total ${parsedTotal ?? '—'} / ${task.totalTarget} ${unit}`,
                )}
              </span>
              <div className="flex items-center gap-1">
                {selectedOpt && parsedTotal !== null && parsedTotal < task.totalTarget && (
                  <DQIconButton
                    active
                    onClick={() => {
                      const curSel = Number((optInputs[selectedOpt.id] ?? '0').trim() || '0') || 0
                      setOptInputs((m) => ({
                        ...m,
                        [selectedOpt.id]: String(Math.min(1_000_000, curSel + (task.totalTarget - parsedTotal))),
                      }))
                    }}
                    className="!text-[11px]"
                  >
                    {t('补齐基本', 'Fill base')}
                  </DQIconButton>
                )}
                {selectedOpt && goalVal != null && goalVal > task.totalTarget && parsedTotal !== null && parsedTotal < goalVal && (
                  <DQIconButton
                    onClick={() => {
                      const curSel = Number((optInputs[selectedOpt.id] ?? '0').trim() || '0') || 0
                      setOptInputs((m) => ({
                        ...m,
                        [selectedOpt.id]: String(Math.min(1_000_000, curSel + (goalVal - parsedTotal))),
                      }))
                    }}
                    className="!text-[11px] !text-dq-success"
                  >
                    {t(`冲目标 ${goalVal}`, `Goal ${goalVal}`)}
                  </DQIconButton>
                )}
              </div>
            </div>
          </>
        ) : (
          <>
            <div className="flex items-center gap-1.5">
              <DQIconButton
                disabled={curVal <= 0}
                onClick={() => setValueInput(String(Math.max(0, curVal - step)))}
                title={t(`减 ${step}`, `Minus ${step}`)}
              >
                <Minus className="h-3 w-3" />
              </DQIconButton>
              <input
                autoFocus
                type="text"
                inputMode="numeric"
                value={valueInput}
                onChange={(e) => setValueInput(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === 'Enter') void commit()
                }}
                className="dq-input dq-tabular !py-1.5 text-right"
              />
              <span className="shrink-0 text-[12px] text-dq-secondary">{unit}</span>
            </div>
            <div className="flex flex-wrap items-center gap-1">
              {quickIncrements.map((amt) => (
                <DQIconButton
                  key={amt}
                  onClick={() => setValueInput(String(Math.min(1_000_000, curVal + amt)))}
                  className="dq-tabular !text-[11px]"
                >
                  +{amt}
                </DQIconButton>
              ))}
              <span className="flex-1" />
              {curVal < task.totalTarget && (
                <DQIconButton
                  active
                  onClick={() => setValueInput(String(task.totalTarget))}
                  className="!text-[11px]"
                >
                  {t('填满', 'Fill')}
                </DQIconButton>
              )}
              {goalVal != null && goalVal > task.totalTarget && curVal < goalVal && (
                <DQIconButton
                  onClick={() => setValueInput(String(goalVal))}
                  className="!text-[11px] !text-dq-success"
                >
                  {t(`目标 ${goalVal}`, `Goal ${goalVal}`)}
                </DQIconButton>
              )}
            </div>
          </>
        )}

        {parsedTotal === null && (
          <FieldError message={t('请输入 0 ~ 1000000 的整数', 'Enter a whole number from 0 to 1,000,000')} />
        )}

        <div className="flex items-center justify-end gap-2 pt-0.5">
          <DQButton onClick={onClose}>{t('取消', 'Cancel')}</DQButton>
          <DQButton prominent disabled={parsedTotal === null} onClick={() => void commit()}>
            {t('保存', 'Save')}
          </DQButton>
        </div>
      </div>
    </AnchoredPopover>
  )
}
