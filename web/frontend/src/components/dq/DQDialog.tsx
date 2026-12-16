import { useEffect, type ReactNode } from 'react'
import { createPortal } from 'react-dom'
import { AnimatePresence, motion } from 'framer-motion'
import { X } from 'lucide-react'
import { DQIconButton } from './DQButton'
import { DQ_SPRING } from './DQControls'

interface DQDialogProps {
  open: boolean
  title: string
  onClose: () => void
  width?: number
  maxHeight?: string
  /** Matches macOS Subwindow style: canvas body + surface footer, form heading inside body */
  canvasBody?: boolean
  hideTitleBar?: boolean
  workspace?: boolean
  fitContent?: boolean
  headingSize?: number
  navigation?: ReactNode
  children: ReactNode
  footer?: ReactNode
}

const openDialogStack: symbol[] = []

export function DQDialog({
  open,
  title,
  onClose,
  width = 480,
  maxHeight = '86vh',
  canvasBody = false,
  hideTitleBar = false,
  workspace = false,
  fitContent = false,
  headingSize,
  navigation,
  children,
  footer,
}: DQDialogProps) {
  useEffect(() => {
    if (!open) return
    const token = Symbol('DQDialog')
    openDialogStack.push(token)
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && openDialogStack[openDialogStack.length - 1] === token) {
        e.stopPropagation()
        onClose()
      }
    }
    window.addEventListener('keydown', onKey)
    return () => {
      const idx = openDialogStack.lastIndexOf(token)
      if (idx >= 0) openDialogStack.splice(idx, 1)
      window.removeEventListener('keydown', onKey)
    }
  }, [open, onClose])

  const content = (
    <AnimatePresence>
      {open && (
        <div className="fixed inset-0 z-[90] flex items-center justify-center p-4">
          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ duration: 0.14 }}
            onClick={onClose}
            className="absolute inset-0 bg-black/30 backdrop-blur-[2px]"
          />
          <motion.div
            initial={{ opacity: 0, scale: 0.97, y: 8 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={{ opacity: 0, scale: 0.97, y: 8 }}
            transition={DQ_SPRING}
            role="dialog"
            aria-modal="true"
            aria-label={title}
            className={[
              'relative z-10 flex w-full flex-col overflow-hidden rounded-[14px] border border-dq-line shadow-2xl',
              canvasBody ? 'bg-dq-canvas' : 'bg-dq-surface',
            ].join(' ')}
            style={{ maxWidth: width, maxHeight, ...(workspace && !fitContent ? { height: maxHeight } : {}) }}
          >
            {!hideTitleBar && (
              <div
                className={
                  workspace
                    ? 'flex shrink-0 items-center justify-between bg-dq-canvas px-[22px] pb-[14px] pt-[22px]'
                    : 'flex items-center justify-between border-b border-dq-line bg-dq-surface px-5 py-3'
                }
              >
                <h3
                  style={{ fontSize: headingSize }}
                  className={
                    workspace
                      ? 'text-[20px] font-semibold text-dq-ink'
                      : 'text-[14px] font-semibold text-dq-ink'
                  }
                >
                  {title}
                </h3>
                <DQIconButton onClick={onClose} aria-label="关闭窗口">
                  <X className="h-3.5 w-3.5" />
                </DQIconButton>
              </div>
            )}
            {navigation && <div className="shrink-0 px-[22px] pb-[14px]">{navigation}</div>}
            <div
              className={
                workspace ? 'min-h-0 flex-1 overflow-y-auto px-[22px]' : 'flex-1 overflow-y-auto px-5 py-4'
              }
            >
              {children}
            </div>
            {footer && (
              <div
                className={
                  workspace
                    ? 'flex shrink-0 items-center justify-end gap-2 bg-dq-canvas px-[22px] pb-[22px] pt-[14px]'
                    : 'flex items-center justify-end gap-2 border-t border-dq-line bg-dq-surface px-5 py-3.5'
                }
              >
                {footer}
              </div>
            )}
          </motion.div>
        </div>
      )}
    </AnimatePresence>
  )

  return typeof document !== 'undefined' ? createPortal(content, document.body) : content
}
