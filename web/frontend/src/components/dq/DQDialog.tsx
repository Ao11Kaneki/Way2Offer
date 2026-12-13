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
  children: ReactNode
  footer?: ReactNode
}

export function DQDialog({
  open,
  title,
  onClose,
  width = 480,
  maxHeight = '86vh',
  canvasBody = false,
  hideTitleBar = false,
  children,
  footer,
}: DQDialogProps) {
  useEffect(() => {
    if (!open) return
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose()
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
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
            style={{ maxWidth: width, maxHeight }}
          >
            {!hideTitleBar && (
              <div className="flex items-center justify-between border-b border-dq-line bg-dq-surface px-5 py-3">
                <h3 className="text-[14px] font-semibold text-dq-ink">{title}</h3>
                <DQIconButton onClick={onClose} aria-label="Close">
                  <X className="h-3.5 w-3.5" />
                </DQIconButton>
              </div>
            )}
            <div className="flex-1 overflow-y-auto px-5 py-4">{children}</div>
            {footer && (
              <div className="flex items-center justify-end gap-2 border-t border-dq-line bg-dq-surface px-5 py-3.5">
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
