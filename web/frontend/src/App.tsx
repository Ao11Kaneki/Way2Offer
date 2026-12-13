import { useEffect } from 'react'
import { Menu } from 'lucide-react'
import { DQIconButton, DQToastHost } from '@/components/dq'
import { AuthGate } from '@/components/layout/AuthGate'
import { Sidebar } from '@/components/layout/Sidebar'
import { SettingsPage } from '@/features/settings/SettingsPage'
import { PlaceholderRoutePage, WorkspaceShellPage } from '@/features/shell/ShellPages'
import { useAppStore } from '@/stores/useAppStore'

export function App() {
  const ready = useAppStore((s) => s.ready)
  const authRequired = useAppStore((s) => s.authRequired)
  const authenticated = useAppStore((s) => s.authenticated)
  const route = useAppStore((s) => s.route)
  const visited = useAppStore((s) => s.visited)
  const mobileSidebarOpen = useAppStore((s) => s.mobileSidebarOpen)
  const setMobileSidebarOpen = useAppStore((s) => s.setMobileSidebarOpen)
  const init = useAppStore((s) => s.init)
  const setRoute = useAppStore((s) => s.setRoute)
  const syncSystemDark = useAppStore((s) => s.syncSystemDark)

  useEffect(() => {
    void init()
  }, [init])

  useEffect(() => {
    const mq = window.matchMedia('(prefers-color-scheme: dark)')
    const onChange = (e: MediaQueryListEvent) => syncSystemDark(e.matches)
    mq.addEventListener('change', onChange)
    return () => mq.removeEventListener('change', onChange)
  }, [syncSystemDark])

  // Global keyboard shortcuts matching macOS Way2Offer (⌘/Ctrl + 1..5, ⌘/Ctrl + ,)
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (!(e.metaKey || e.ctrlKey) || e.altKey || e.shiftKey) return
      const map: Record<string, () => void> = {
        '1': () => setRoute({ kind: 'goals' }),
        '2': () => setRoute({ kind: 'workspace' }),
        '3': () => setRoute({ kind: 'interview' }),
        '4': () => setRoute({ kind: 'library' }),
        '5': () => setRoute({ kind: 'notes' }),
        ',': () => setRoute({ kind: 'settings' }),
      }
      const action = map[e.key]
      if (action) {
        e.preventDefault()
        action()
      }
    }
    window.addEventListener('keydown', onKeyDown)
    return () => window.removeEventListener('keydown', onKeyDown)
  }, [setRoute])

  if (!ready) {
    return (
      <div className="flex h-full w-full items-center justify-center bg-dq-canvas text-[12px] text-dq-secondary">
        Way2Offer…
      </div>
    )
  }

  if (authRequired && !authenticated) {
    return (
      <>
        <AuthGate />
        <DQToastHost />
      </>
    )
  }

  const isTasksRoute = route.kind === 'workspace' || route.kind === 'category'

  return (
    <div className="flex h-full w-full overflow-hidden bg-dq-canvas text-dq-ink">
      {/* Desktop fixed 180px Sidebar */}
      <div className="hidden h-full md:flex">
        <Sidebar />
        <div className="h-full w-px shrink-0 bg-dq-line" />
      </div>

      {/* Mobile slide-over Sidebar */}
      {mobileSidebarOpen && (
        <div className="fixed inset-0 z-30 flex md:hidden">
          <div className="relative z-10 flex h-full shadow-xl">
            <Sidebar />
            <div className="h-full w-px shrink-0 bg-dq-line" />
          </div>
          <div
            className="flex-1 bg-black/35"
            onClick={() => setMobileSidebarOpen(false)}
          />
        </div>
      )}

      {/* Main Content Stage with KeepAlive Panes (exact mirror of ContentView.swift) */}
      <main className="relative flex min-w-0 flex-1 flex-col overflow-hidden bg-dq-canvas">
        <div className="flex items-center gap-2 border-b border-dq-line bg-dq-surface px-3 py-2 md:hidden">
          <DQIconButton onClick={() => setMobileSidebarOpen(true)} aria-label="Menu">
            <Menu className="h-4 w-4" />
          </DQIconButton>
          <span className="text-[14px] font-semibold tracking-[-0.3px] text-dq-ink">Way2Offer</span>
        </div>

        <div className="relative min-h-0 flex-1 overflow-hidden">
          {route.kind === 'goals' && (
            <div className="absolute inset-0 z-10 bg-dq-canvas">
              <PlaceholderRoutePage kind="goals" />
            </div>
          )}

          {route.kind === 'settings' && (
            <div className="absolute inset-0 z-10 bg-dq-canvas">
              <SettingsPage />
            </div>
          )}

          {(visited.workspace || isTasksRoute) && (
            <KeepAlivePane visible={isTasksRoute}>
              <WorkspaceShellPage />
            </KeepAlivePane>
          )}

          {(visited.interview || route.kind === 'interview') && (
            <KeepAlivePane visible={route.kind === 'interview'}>
              <PlaceholderRoutePage kind="interview" />
            </KeepAlivePane>
          )}

          {(visited.library || route.kind === 'library') && (
            <KeepAlivePane visible={route.kind === 'library'}>
              <PlaceholderRoutePage kind="library" />
            </KeepAlivePane>
          )}

          {(visited.notes || route.kind === 'notes') && (
            <KeepAlivePane visible={route.kind === 'notes'}>
              <PlaceholderRoutePage kind="notes" />
            </KeepAlivePane>
          )}
        </div>
      </main>

      <DQToastHost />
    </div>
  )
}

function KeepAlivePane({ visible, children }: { visible: boolean; children: React.ReactNode }) {
  return (
    <div
      aria-hidden={!visible}
      className={[
        'absolute inset-0 bg-dq-canvas',
        visible ? 'z-10 opacity-100 pointer-events-auto' : 'z-0 opacity-0 pointer-events-none invisible',
      ].join(' ')}
    >
      {children}
    </div>
  )
}
