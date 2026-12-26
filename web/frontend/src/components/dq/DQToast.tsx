import { useEffect } from 'react'
import { AnimatePresence, motion } from 'framer-motion'
import { AlertTriangle, CheckCircle2, X } from 'lucide-react'
import { useAppStore, useT } from '@/stores/useAppStore'
import { DQIconButton } from './DQButton'
import { DQ_SPRING } from './DQControls'

export function DQToastHost() {
  const toast = useAppStore((s) => s.toast)
  const dismissToast = useAppStore((s) => s.dismissToast)
  const t = useT()

  useEffect(() => {
    if (!toast) return
    const timer = window.setTimeout(() => {
      dismissToast()
    }, toast.action ? 4200 : 3000)
    return () => window.clearTimeout(timer)
  }, [toast, dismissToast])

  return (
    <div className="pointer-events-none fixed inset-x-0 top-3.5 z-[110] flex justify-center px-4">
      <AnimatePresence>
        {toast && (
          <motion.div
            key={toast.id}
            initial={{ opacity: 0, y: -14, scale: 0.98 }}
            animate={{ opacity: 1, y: 0, scale: 1 }}
            exit={{ opacity: 0, y: -12, scale: 0.98 }}
            transition={DQ_SPRING}
            onClick={dismissToast}
            role="status"
            className="pointer-events-auto flex max-w-[520px] cursor-pointer items-center gap-2.5 rounded-[10px] border border-dq-line bg-dq-surface px-4 py-[11px] text-dq-ink shadow-[var(--dq-toast-shadow)]"
          >
            {toast.kind === 'success' ? (
              <CheckCircle2 className="h-[15px] w-[15px] shrink-0 text-dq-success" />
            ) : (
              <AlertTriangle className="h-[15px] w-[15px] shrink-0 text-dq-danger" />
            )}
            <span className="line-clamp-3 text-[13px] font-medium">{toast.text}</span>
            {toast.action && (
              <button
                type="button"
                onClick={(e) => {
                  e.stopPropagation()
                  const fn = toast.action?.onClick
                  dismissToast()
                  fn?.()
                }}
                className="shrink-0 rounded-[6px] bg-dq-soft px-2.5 py-1 text-[12px] font-semibold text-dq-accent hover:bg-dq-accent/15 cursor-pointer"
              >
                {toast.action.label}
              </button>
            )}
            <DQIconButton
              onClick={(e) => {
                e.stopPropagation()
                dismissToast()
              }}
              title={t('关闭', 'Close')}
              aria-label={t('关闭', 'Close')}
            >
              <X className="h-3 w-3 stroke-[2.25]" />
            </DQIconButton>
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  )
}
