import { useCallback, useEffect, useRef } from 'react'

/**
 * Enables vertical mouse-wheel-to-horizontal scrolling and optional left-button drag panning
 * on 1D horizontal overflow strips (`overflow-x-auto`) for desktop mouse users.
 */
export function useHorizontalMouseScroll<T extends HTMLElement = HTMLDivElement>(allowDragPan = true) {
  const elRef = useRef<T | null>(null)
  const dragState = useRef<{ active: boolean; moved: boolean; startX: number; startLeft: number }>({
    active: false,
    moved: false,
    startX: 0,
    startLeft: 0,
  })

  useEffect(() => {
    const el = elRef.current
    if (!el) return

    const onWheel = (e: WheelEvent) => {
      const maxX = el.scrollWidth - el.clientWidth
      if (maxX <= 1) return
      if (Math.abs(e.deltaY) > Math.abs(e.deltaX) && Math.abs(e.deltaY) > 0.5) {
        const prev = el.scrollLeft
        const next = Math.min(maxX, Math.max(0, prev + e.deltaY))
        if (Math.abs(next - prev) > 0.5) {
          el.scrollLeft = next
          e.preventDefault()
        }
      }
    }

    el.addEventListener('wheel', onWheel, { passive: false })
    return () => el.removeEventListener('wheel', onWheel)
  }, [])

  const onMouseDown = useCallback(
    (e: React.MouseEvent<T>) => {
      if (!allowDragPan || e.button !== 0) return
      const el = elRef.current
      if (!el || el.scrollWidth - el.clientWidth <= 1) return
      dragState.current = { active: true, moved: false, startX: e.clientX, startLeft: el.scrollLeft }

      const onMove = (ev: MouseEvent) => {
        if (!dragState.current.active || !elRef.current) return
        const dx = ev.clientX - dragState.current.startX
        if (!dragState.current.moved && Math.abs(dx) > 5) {
          dragState.current.moved = true
          document.body.style.cursor = 'grabbing'
          document.body.style.userSelect = 'none'
        }
        if (dragState.current.moved) {
          elRef.current.scrollLeft = dragState.current.startLeft - dx
        }
      }

      const onUp = () => {
        window.removeEventListener('mousemove', onMove)
        window.removeEventListener('mouseup', onUp)
        dragState.current.active = false
        document.body.style.cursor = ''
        document.body.style.userSelect = ''
        if (dragState.current.moved) {
          window.setTimeout(() => {
            dragState.current.moved = false
          }, 0)
        }
      }

      window.addEventListener('mousemove', onMove)
      window.addEventListener('mouseup', onUp)
    },
    [allowDragPan],
  )

  const onClickCapture = useCallback((e: React.MouseEvent<T>) => {
    if (dragState.current.moved) {
      e.preventDefault()
      e.stopPropagation()
      dragState.current.moved = false
    }
  }, [])

  return { ref: elRef, onMouseDown, onClickCapture }
}
