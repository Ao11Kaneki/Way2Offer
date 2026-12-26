import { useEffect } from 'react'
import { Menu } from 'lucide-react'
import { DQIconButton, DQToastHost } from '@/components/dq'
import { AuthGate } from '@/components/layout/AuthGate'
import { Sidebar } from '@/components/layout/Sidebar'
import { GoalAndCategoryModals } from '@/features/goals/GoalModals'
import { GoalsView } from '@/features/goals/GoalsView'
import { LearningRecordsModal } from '@/features/history/LearningRecordsModal'
import { InterviewModals } from '@/features/interview/InterviewModals'
import { InterviewView } from '@/features/interview/InterviewView'
import { JobApplicationsView } from '@/features/interview/JobApplicationsView'
import { LeaveModal } from '@/features/leave/LeaveModal'
import { LibraryView } from '@/features/library/LibraryView'
import { QuickNoteAgentPromptModal } from '@/features/notes/QuickNoteAgentPromptModal'
import { QuickNoteFloatingHost } from '@/features/notes/QuickNoteFloatingHost'
import { QuickNotesView } from '@/features/notes/QuickNotesView'
import { AppUpdateModal } from '@/features/settings/AppUpdateModal'
import { SettingsPage } from '@/features/settings/SettingsPage'
import { TaskActionModals } from '@/features/tasks/TaskActionModals'
import { TaskEditorModal } from '@/features/tasks/TaskEditorModal'
import { TaskListView } from '@/features/tasks/TaskListView'
import { quotaApi } from '@/lib/quotaApi'
import { startRealtimeSyncBridge } from '@/lib/syncEvents'
import { useAppStore } from '@/stores/useAppStore'
import { useQuickNotesStore } from '@/stores/useQuickNotesStore'
import { useQuotaStore } from '@/stores/useQuotaStore'
import { useUpdateStore } from '@/stores/useUpdateStore'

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
  const loadWorkspace = useQuotaStore((s) => s.load)
  const applyWorkspace = useQuotaStore((s) => s.applyWorkspace)
  const setQuotaSheet = useQuotaStore((s) => s.setSheet)
  const hasActiveGoal = useQuotaStore((s) => Boolean(s.workspace?.selectedGoalID))

  const loadQuickNotes = useQuickNotesStore((s) => s.load)
  const checkForUpdates = useUpdateStore((s) => s.checkForUpdates)
  const refreshSyncAttention = useUpdateStore((s) => s.refreshSyncAttention)

  useEffect(() => {
    void init()
  }, [init])

  useEffect(() => {
    if (!ready || (authRequired && !authenticated)) return
    void loadWorkspace()
    void loadQuickNotes()
    void refreshSyncAttention()
    const updateTimer = window.setTimeout(() => {
      void checkForUpdates(false)
    }, 2000)
    const stopBridge = startRealtimeSyncBridge()
    return () => {
      window.clearTimeout(updateTimer)
      stopBridge()
    }
  }, [ready, authRequired, authenticated, loadWorkspace, loadQuickNotes, refreshSyncAttention, checkForUpdates])

  // Zero-polling day boundary monitor: single timer to next local midnight + visibilitychange/focus check
  useEffect(() => {
    if (!ready || (authRequired && !authenticated)) return
    let timer: number | undefined
    const scheduleMidnight = () => {
      const now = new Date()
      const nextMidnight = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1, 0, 0, 2)
      const delay = Math.max(1000, nextMidnight.getTime() - now.getTime())
      timer = window.setTimeout(async () => {
        try {
          const ws = await quotaApi.settleDay()
          applyWorkspace(ws)
        } catch {
          // ignore transient offline errors
        }
        scheduleMidnight()
      }, delay)
    }
    const onWake = () => {
      if (document.visibilityState !== 'visible') return
      const ws = useQuotaStore.getState().workspace
      const now = new Date()
      const localDayKey = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`
      if (!ws || ws.currentDayKey !== localDayKey) {
        void quotaApi.settleDay().then(applyWorkspace).catch(() => {})
      }
    }
    scheduleMidnight()
    document.addEventListener('visibilitychange', onWake)
    window.addEventListener('focus', onWake)
    return () => {
      if (timer) window.clearTimeout(timer)
      document.removeEventListener('visibilitychange', onWake)
      window.removeEventListener('focus', onWake)
    }
  }, [ready, authRequired, authenticated, applyWorkspace])

  useEffect(() => {
    const mq = window.matchMedia('(prefers-color-scheme: dark)')
    const onChange = (e: MediaQueryListEvent) => syncSystemDark(e.matches)
    mq.addEventListener('change', onChange)
    return () => mq.removeEventListener('change', onChange)
  }, [syncSystemDark])

  // Global keyboard shortcuts matching macOS Way2Offer (⌘/Ctrl + 1..6, ⌘/Ctrl + ,, ⇧⌘/Ctrl + N)
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (!(e.metaKey || e.ctrlKey) || e.altKey) return
      if (e.shiftKey && e.key.toLowerCase() === 'n') {
        e.preventDefault()
        setQuotaSheet({ kind: 'newCategory' })
        return
      }
      if (e.shiftKey) return
      const map: Record<string, () => void> = {
        '1': () => setRoute({ kind: 'goals' }),
        '2': () => setRoute({ kind: 'workspace' }),
        '3': () => setRoute({ kind: 'library' }),
        '4': () => setRoute({ kind: 'applications' }),
        '5': () => setRoute({ kind: 'interview' }),
        '6': () => setRoute({ kind: 'notes' }),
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
  }, [setRoute, setQuotaSheet])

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

  const isTasksRoute = (route.kind === 'workspace' || route.kind === 'category') && hasActiveGoal
  const showGoalsFallback = (route.kind === 'workspace' || route.kind === 'category') && !hasActiveGoal && useQuotaStore.getState().workspace !== null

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
      <main className="relative flex min-w-0 flex-1 flex-col overflow-hidden bg-dq-canvas md:pt-[33px]">
        <div className="flex items-center gap-2 border-b border-dq-line bg-dq-surface px-3 py-2 md:hidden">
          <DQIconButton onClick={() => setMobileSidebarOpen(true)} aria-label="Menu">
            <Menu className="h-4 w-4" />
          </DQIconButton>
          <span className="dq-brand-name text-[14px] text-dq-ink">Way2Offer</span>
        </div>

        <div className="relative min-h-0 flex-1 overflow-hidden">
          {(route.kind === 'goals' || showGoalsFallback) && (
            <div className="absolute inset-0 z-10 bg-dq-canvas">
              <GoalsView />
            </div>
          )}

          {route.kind === 'settings' && (
            <div className="absolute inset-0 z-10 bg-dq-canvas">
              <SettingsPage />
            </div>
          )}

          {(visited.workspace || isTasksRoute) && (
            <KeepAlivePane visible={isTasksRoute}>
              <TaskListView />
            </KeepAlivePane>
          )}

          {(visited.applications || route.kind === 'applications') && (
            <KeepAlivePane visible={route.kind === 'applications'}>
              <div className="h-full px-[22px] pt-[16px] pb-[18px]">
                <JobApplicationsView />
              </div>
            </KeepAlivePane>
          )}

          {(visited.interview || route.kind === 'interview') && (
            <KeepAlivePane visible={route.kind === 'interview'}>
              <InterviewView />
            </KeepAlivePane>
          )}

          {(visited.library || route.kind === 'library') && (
            <KeepAlivePane visible={route.kind === 'library'}>
              <LibraryView />
            </KeepAlivePane>
          )}

          {(visited.notes || route.kind === 'notes') && (
            <KeepAlivePane visible={route.kind === 'notes'}>
              <QuickNotesView />
            </KeepAlivePane>
          )}
        </div>
      </main>

      <GoalAndCategoryModals />
      <TaskEditorModal />
      <TaskActionModals />
      <LeaveModal />
      <LearningRecordsModal />
      <InterviewModals />
      <QuickNoteAgentPromptModal />
      <QuickNoteFloatingHost />
      <AppUpdateModal />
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
