import { useEffect, useState } from 'react'

interface BeforeInstallPromptEvent extends Event {
  prompt: () => Promise<void>
  userChoice: Promise<{ outcome: 'accepted' | 'dismissed'; platform: string }>
}

// Capture beforeinstallprompt at module load so Settings / Sidebar never miss early browser events.
let deferredPrompt: BeforeInstallPromptEvent | null = null
const listeners = new Set<() => void>()

function notify() {
  for (const fn of listeners) fn()
}

if (typeof window !== 'undefined') {
  window.addEventListener('beforeinstallprompt', (e) => {
    e.preventDefault()
    deferredPrompt = e as BeforeInstallPromptEvent
    notify()
  })
  window.addEventListener('appinstalled', () => {
    deferredPrompt = null
    notify()
  })
}

function detectStandalone(): boolean {
  if (typeof window === 'undefined') return false
  return (
    window.matchMedia('(display-mode: standalone)').matches ||
    (window.navigator as Navigator & { standalone?: boolean }).standalone === true
  )
}

export function usePWAInstall() {
  const [, setTick] = useState(0)
  const [isStandalone, setIsStandalone] = useState<boolean>(detectStandalone)

  useEffect(() => {
    const bump = () => {
      setIsStandalone(detectStandalone())
      setTick((n) => n + 1)
    }
    listeners.add(bump)
    const mq = window.matchMedia('(display-mode: standalone)')
    mq.addEventListener?.('change', bump)
    return () => {
      listeners.delete(bump)
      mq.removeEventListener?.('change', bump)
    }
  }, [])

  const triggerInstall = async (): Promise<'accepted' | 'dismissed' | 'manual'> => {
    if (!deferredPrompt) return 'manual'
    const ev = deferredPrompt
    deferredPrompt = null
    notify()
    await ev.prompt()
    const choice = await ev.userChoice
    return choice.outcome
  }

  return {
    isStandalone,
    canNativePrompt: deferredPrompt !== null,
    triggerInstall,
  }
}
