import { useEffect, useLayoutEffect, useRef, useState, type ReactNode, type RefObject } from 'react'
import { createPortal } from 'react-dom'

interface AnchoredPopoverProps {
  open: boolean
  anchorRef: RefObject<HTMLElement | null>
  onClose: () => void
  align?: 'left' | 'right'
  minWidth?: number
  className?: string
  children: ReactNode
}

export function AnchoredPopover({
  open,
  anchorRef,
  onClose,
  align = 'right',
  minWidth,
  className = '',
  children,
}: AnchoredPopoverProps) {
  const popRef = useRef<HTMLDivElement>(null)
  const [pos, setPos] = useState<{ top: number; left: number; ready: boolean }>({
    top: 0,
    left: 0,
    ready: false,
  })

  useLayoutEffect(() => {
    if (!open) {
      setPos((p) => (p.ready ? { ...p, ready: false } : p))
      return
    }
    const update = () => {
      const anchor = anchorRef.current
      const pop = popRef.current
      if (!anchor || !pop) return
      const aRect = anchor.getBoundingClientRect()
      const pRect = pop.getBoundingClientRect()
      const vw = window.innerWidth
      const vh = window.innerHeight
      const pad = 8
      const w = Math.max(pRect.width, minWidth ?? 0)
      const h = pRect.height

      let left = align === 'right' ? aRect.right - w : aRect.left
      left = Math.max(pad, Math.min(left, vw - w - pad))

      const spaceBelow = vh - aRect.bottom - pad
      const spaceAbove = aRect.top - pad
      const placeAbove = spaceBelow < h + 6 && spaceAbove > spaceBelow
      let top = placeAbove ? aRect.top - h - 6 : aRect.bottom + 6
      top = Math.max(pad, Math.min(top, vh - h - pad))

      setPos({ top, left, ready: true })
    }
    update()
    window.addEventListener('resize', update)
    window.addEventListener('scroll', update, true)
    return () => {
      window.removeEventListener('resize', update)
      window.removeEventListener('scroll', update, true)
    }
  }, [open, anchorRef, align, minWidth])

  useEffect(() => {
    if (!open) return
    const onDown = (e: MouseEvent) => {
      const target = e.target as Node
      if (popRef.current?.contains(target)) return
      if (anchorRef.current?.contains(target)) return
      onClose()
    }
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        e.preventDefault()
        e.stopImmediatePropagation()
        onClose()
      }
    }
    document.addEventListener('mousedown', onDown)
    window.addEventListener('keydown', onKey, true)
    return () => {
      document.removeEventListener('mousedown', onDown)
      window.removeEventListener('keydown', onKey, true)
    }
  }, [open, anchorRef, onClose])

  if (!open) return null

  return createPortal(
    <div
      ref={popRef}
      style={{
        position: 'fixed',
        top: pos.top,
        left: pos.left,
        minWidth,
        visibility: pos.ready ? 'visible' : 'hidden',
      }}
      className={`z-[90] max-h-[calc(100vh-16px)] max-w-[calc(100vw-16px)] overflow-y-auto ${className}`}
    >
      {children}
    </div>,
    document.body,
  )
}
