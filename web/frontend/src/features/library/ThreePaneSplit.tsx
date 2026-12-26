import { useEffect, useRef, useState, type ReactNode } from 'react'
import { ChevronLeft, ChevronRight } from 'lucide-react'

const RAIL_WIDTH = 22
const DIVIDER_WIDTH = 1
const LEFT_MIN = 140
const LEFT_MAX = 300
const MIDDLE_MIN = 175
const MIDDLE_MAX = 500
const RIGHT_MIN = 240

function clamp(v: number, lo: number, hi: number): number {
  const high = Math.max(0, hi)
  const low = Math.min(lo, high)
  return Math.min(Math.max(v, low), high)
}

interface LayoutResult {
  leftWidth: number
  middleWidth: number
  rightWidth: number
  showLeftDivider: boolean
  showRightDivider: boolean
}

function computeThreePaneLayout(
  totalWidth: number,
  preferredLeft: number | null,
  preferredMiddle: number | null,
  leftCollapsed: boolean,
  middleCollapsed: boolean,
  rightCollapsed: boolean,
): LayoutResult {
  const total = Math.max(0, Math.floor(totalWidth))
  const fixedDividers = 2 * DIVIDER_WIDTH
  const collapsedRails =
    (leftCollapsed ? RAIL_WIDTH : 0) +
    (middleCollapsed ? RAIL_WIDTH : 0) +
    (rightCollapsed ? RAIL_WIDTH : 0)
  const available = Math.max(0, total - fixedDividers - collapsedRails)

  const targetLeft = preferredLeft ?? clamp(Math.round(total * 0.19), 165, 250)
  const targetMiddle = preferredMiddle ?? clamp(Math.round(total * 0.28), 210, 380)

  if (!leftCollapsed && middleCollapsed && rightCollapsed) {
    return { leftWidth: available, middleWidth: RAIL_WIDTH, rightWidth: RAIL_WIDTH, showLeftDivider: false, showRightDivider: false }
  }
  if (leftCollapsed && !middleCollapsed && rightCollapsed) {
    return { leftWidth: RAIL_WIDTH, middleWidth: available, rightWidth: RAIL_WIDTH, showLeftDivider: false, showRightDivider: false }
  }
  if (leftCollapsed && middleCollapsed && !rightCollapsed) {
    return { leftWidth: RAIL_WIDTH, middleWidth: RAIL_WIDTH, rightWidth: available, showLeftDivider: false, showRightDivider: false }
  }
  if (!leftCollapsed && !middleCollapsed && rightCollapsed) {
    const lMax = Math.min(LEFT_MAX, Math.max(LEFT_MIN, available - MIDDLE_MIN))
    const l = clamp(targetLeft, LEFT_MIN, lMax)
    return { leftWidth: l, middleWidth: Math.max(0, available - l), rightWidth: RAIL_WIDTH, showLeftDivider: true, showRightDivider: false }
  }
  if (!leftCollapsed && middleCollapsed && !rightCollapsed) {
    const lMax = Math.min(LEFT_MAX, Math.max(LEFT_MIN, available - RIGHT_MIN))
    const l = clamp(targetLeft, LEFT_MIN, lMax)
    return { leftWidth: l, middleWidth: RAIL_WIDTH, rightWidth: Math.max(0, available - l), showLeftDivider: true, showRightDivider: false }
  }
  if (leftCollapsed && !middleCollapsed && !rightCollapsed) {
    const mMax = Math.min(MIDDLE_MAX, Math.max(MIDDLE_MIN, available - RIGHT_MIN))
    const m = clamp(targetMiddle, MIDDLE_MIN, mMax)
    return { leftWidth: RAIL_WIDTH, middleWidth: m, rightWidth: Math.max(0, available - m), showLeftDivider: false, showRightDivider: true }
  }
  if (!leftCollapsed && !middleCollapsed && !rightCollapsed) {
    const lMax = Math.min(LEFT_MAX, Math.max(LEFT_MIN, available - MIDDLE_MIN - RIGHT_MIN))
    const l = clamp(targetLeft, LEFT_MIN, lMax)
    const mMax = Math.min(MIDDLE_MAX, Math.max(MIDDLE_MIN, available - l - RIGHT_MIN))
    const m = clamp(targetMiddle, MIDDLE_MIN, mMax)
    return { leftWidth: l, middleWidth: m, rightWidth: Math.max(0, available - l - m), showLeftDivider: true, showRightDivider: true }
  }
  return { leftWidth: RAIL_WIDTH, middleWidth: RAIL_WIDTH, rightWidth: Math.max(RAIL_WIDTH, total - 2 * RAIL_WIDTH), showLeftDivider: false, showRightDivider: false }
}

interface ThreePaneSplitProps {
  leftCollapsed: boolean
  middleCollapsed: boolean
  rightCollapsed: boolean
  onExpandLeft: () => void
  onExpandMiddle: () => void
  onExpandRight: () => void
  fullRight?: boolean
  detailKey?: string | null
  scopeKey?: string
  leftTitle: string
  middleTitle: string
  rightTitle: string
  left: ReactNode
  middle: ReactNode
  right: ReactNode
}

export function ThreePaneSplit({
  leftCollapsed,
  middleCollapsed,
  rightCollapsed,
  onExpandLeft,
  onExpandMiddle,
  onExpandRight,
  fullRight = false,
  detailKey = null,
  scopeKey,
  leftTitle,
  middleTitle,
  rightTitle,
  left,
  middle,
  right,
}: ThreePaneSplitProps) {
  const containerRef = useRef<HTMLDivElement>(null)
  const [totalWidth, setTotalWidth] = useState(1100)
  const [leftPref, setLeftPref] = useState<number | null>(null)
  const [middlePref, setMiddlePref] = useState<number | null>(null)

  useEffect(() => {
    const el = containerRef.current
    if (!el) return
    const ro = new ResizeObserver((entries) => {
      const w = entries[0]?.contentRect.width
      if (w && w > 0) setTotalWidth(w)
    })
    ro.observe(el)
    setTotalWidth(el.clientWidth || 1100)
    return () => ro.disconnect()
  }, [])

  const [mobilePane, setMobilePane] = useState<'left' | 'middle' | 'right'>('middle')
  const prevDetailKeyRef = useRef<string | null>(detailKey)
  const prevScopeKeyRef = useRef<string | undefined>(scopeKey)

  useEffect(() => {
    if (scopeKey !== prevScopeKeyRef.current) {
      prevScopeKeyRef.current = scopeKey
      setMobilePane('middle')
    }
    if (detailKey && detailKey !== prevDetailKeyRef.current) {
      setMobilePane('right')
    }
    prevDetailKeyRef.current = detailKey
  }, [detailKey, scopeKey])

  const layout = computeThreePaneLayout(
    totalWidth,
    leftPref,
    middlePref,
    leftCollapsed,
    middleCollapsed,
    rightCollapsed,
  )

  const isMobile = totalWidth < 680

  return (
    <div
      ref={containerRef}
      className={isMobile ? 'flex min-h-0 flex-1 flex-col overflow-hidden' : 'flex min-h-0 flex-1 overflow-hidden'}
    >
      {isMobile ? (
        <>
          <div className="flex items-center gap-1 border-b border-dq-line bg-dq-surface/80 px-2.5 py-1.5">
            {([
              ['left', leftTitle],
              ['middle', middleTitle],
              ['right', rightTitle],
            ] as const).map(([key, label]) => (
              <button
                key={key}
                type="button"
                onClick={() => setMobilePane(key)}
                className={`flex-1 rounded-[7px] py-1 text-[12px] font-medium cursor-pointer ${
                  mobilePane === key
                    ? 'bg-dq-accent-fill text-white'
                    : 'text-dq-secondary hover:bg-dq-hover hover:text-dq-ink'
                }`}
              >
                {label}
              </button>
            ))}
          </div>
          <div className="min-h-0 flex-1 overflow-hidden">
            {mobilePane === 'left' ? left : mobilePane === 'middle' ? middle : right}
          </div>
        </>
      ) : (
        <>
          {!fullRight && (
        <>
          {leftCollapsed ? (
            <CollapsedPaneRail title={leftTitle} direction="right" onClick={onExpandLeft} />
          ) : (
            <div style={{ width: layout.leftWidth }} className="h-full shrink-0 overflow-hidden">
              {left}
            </div>
          )}

          {layout.showLeftDivider ? (
            <SplitDivider
              currentWidth={layout.leftWidth}
              onDrag={(nextW) => {
                const maxAllowed = Math.min(
                  LEFT_MAX,
                  Math.max(
                    LEFT_MIN,
                    totalWidth - (middleCollapsed ? 0 : MIDDLE_MIN) - (rightCollapsed ? RAIL_WIDTH : RIGHT_MIN),
                  ),
                )
                setLeftPref(clamp(nextW, LEFT_MIN, maxAllowed))
              }}
              onReset={() => setLeftPref(null)}
            />
          ) : (
            <div className="h-full w-px shrink-0 bg-dq-line" />
          )}

          {middleCollapsed ? (
            <CollapsedPaneRail title={middleTitle} direction="right" onClick={onExpandMiddle} />
          ) : (
            <div style={{ width: layout.middleWidth }} className="h-full shrink-0 overflow-hidden">
              {middle}
            </div>
          )}

          {layout.showRightDivider ? (
            <SplitDivider
              currentWidth={layout.middleWidth}
              onDrag={(nextW) => {
                const maxAllowed = Math.min(
                  MIDDLE_MAX,
                  Math.max(MIDDLE_MIN, totalWidth - layout.leftWidth - RIGHT_MIN),
                )
                setMiddlePref(clamp(nextW, MIDDLE_MIN, maxAllowed))
              }}
              onReset={() => setMiddlePref(null)}
            />
          ) : (
            <div className="h-full w-px shrink-0 bg-dq-line" />
          )}
        </>
      )}

      {!fullRight && rightCollapsed ? (
        <CollapsedPaneRail title={rightTitle} direction="left" onClick={onExpandRight} />
      ) : (
        <div
          style={{ width: fullRight ? '100%' : layout.rightWidth }}
          className="h-full min-w-0 flex-1 overflow-hidden"
        >
          {right}
        </div>
      )}
        </>
      )}
    </div>
  )
}

function SplitDivider({
  currentWidth,
  onDrag,
  onReset,
}: {
  currentWidth: number
  onDrag: (w: number) => void
  onReset: () => void
}) {
  const [dragging, setDragging] = useState(false)

  const handleMouseDown = (e: React.MouseEvent) => {
    e.preventDefault()
    const startX = e.clientX
    const startW = currentWidth
    setDragging(true)
    const onMove = (ev: MouseEvent) => onDrag(startW + (ev.clientX - startX))
    const onUp = () => {
      setDragging(false)
      window.removeEventListener('mousemove', onMove)
      window.removeEventListener('mouseup', onUp)
    }
    window.addEventListener('mousemove', onMove)
    window.addEventListener('mouseup', onUp)
  }

  return (
    <div
      onMouseDown={handleMouseDown}
      onDoubleClick={onReset}
      title="拖拽调整宽度，双击恢复默认"
      className="group relative z-10 h-full w-px shrink-0 cursor-col-resize bg-dq-line select-none"
    >
      <div
        className={`absolute inset-y-0 -left-[3px] w-[7px] transition-colors ${
          dragging ? 'bg-dq-accent/40' : 'group-hover:bg-dq-accent/25'
        }`}
      />
    </div>
  )
}

function CollapsedPaneRail({
  title,
  direction,
  onClick,
}: {
  title: string
  direction: 'left' | 'right'
  onClick: () => void
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      title={`展开${title}`}
      className="group flex h-full w-[22px] shrink-0 flex-col items-center justify-center gap-2 bg-dq-surface/60 text-dq-secondary transition-colors hover:bg-dq-soft/60 hover:text-dq-accent cursor-pointer"
    >
      {direction === 'right' ? (
        <ChevronRight className="h-3 w-3 stroke-[2.4]" />
      ) : (
        <ChevronLeft className="h-3 w-3 stroke-[2.4]" />
      )}
      <span className="h-[42px] w-[4px] rounded-full bg-dq-secondary/40 transition-colors group-hover:bg-dq-accent" />
      <span className="flex flex-col items-center text-[10px] font-medium leading-[1.2]">
        {Array.from(title).map((ch, idx) => (
          <span key={idx}>{ch}</span>
        ))}
      </span>
    </button>
  )
}
