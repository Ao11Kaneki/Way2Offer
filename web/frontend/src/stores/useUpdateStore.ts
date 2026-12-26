import { create } from 'zustand'
import { api, type AppUpdateInfo } from '@/lib/api'
import { syncApi, type SyncStatus } from '@/lib/syncApi'
import { useAppStore } from './useAppStore'

const KEY_DISMISSED_POPUP = 'way2offer.update.dismissedPopupVersion'
const KEY_IGNORED_VERSION = 'way2offer.update.ignoredVersion'
const KEY_SUPPRESS_POPUP = 'way2offer.update.suppressPopup'
const KEY_LAST_CHECK = 'way2offer.update.lastCheckAt'
const KEY_CACHED_INFO = 'way2offer.update.cached'
const AUTO_CHECK_INTERVAL_MS = 6 * 60 * 60 * 1000

const SYNC_ALERT_STATES = new Set([
  'auth_required',
  'epoch_mismatch',
  'upgrade_required',
  'quota_exceeded',
])

export function computeSyncAttentionCount(status?: SyncStatus | null): number {
  if (!status?.enabled) return 0
  let count = Math.max(0, status.conflictCount || 0)
  if (SYNC_ALERT_STATES.has(status.state)) count += 1
  if (status.pendingVerification || status.state === 'pending_verification') count += 1
  return count
}

function readStr(key: string): string {
  try {
    return localStorage.getItem(key) ?? ''
  } catch {
    return ''
  }
}

function writeStr(key: string, value: string) {
  try {
    if (value) localStorage.setItem(key, value)
    else localStorage.removeItem(key)
  } catch {
    // ignore storage errors
  }
}

function loadCachedInfo(): AppUpdateInfo | null {
  try {
    const raw = localStorage.getItem(KEY_CACHED_INFO)
    if (!raw) return null
    const parsed = JSON.parse(raw) as AppUpdateInfo
    return parsed?.latestVersion ? parsed : null
  } catch {
    return null
  }
}

interface UpdateStoreState {
  info: AppUpdateInfo | null
  checking: boolean
  modalOpen: boolean
  dismissedPopupVersion: string
  ignoredVersion: string
  suppressPopup: boolean
  syncAttentionCount: number

  checkForUpdates: (manual?: boolean) => Promise<void>
  openModal: () => void
  dismissPopup: () => void
  ignoreCurrentUpdate: () => void
  setSuppressPopup: (suppress: boolean) => void
  setSyncStatus: (status?: SyncStatus | null) => void
  refreshSyncAttention: () => Promise<void>
}

export const useUpdateStore = create<UpdateStoreState>((set, get) => ({
  info: loadCachedInfo(),
  checking: false,
  modalOpen: false,
  dismissedPopupVersion: readStr(KEY_DISMISSED_POPUP),
  ignoredVersion: readStr(KEY_IGNORED_VERSION),
  suppressPopup: readStr(KEY_SUPPRESS_POPUP) === '1',
  syncAttentionCount: 0,

  checkForUpdates: async (manual = false) => {
    if (get().checking) return
    const currentAppVersion = useAppStore.getState().version
    if (!manual) {
      const last = Number(readStr(KEY_LAST_CHECK) || '0')
      const cached = get().info
      if (cached && cached.currentVersion === currentAppVersion && Date.now() - last < AUTO_CHECK_INTERVAL_MS) {
        return
      }
    }
    set({ checking: true })
    try {
      const info = await api.checkUpdate(manual)
      writeStr(KEY_LAST_CHECK, String(Date.now()))
      writeStr(KEY_CACHED_INFO, JSON.stringify(info))
      set({ info })
      if (manual) {
        if (info.hasUpdate) {
          set({ modalOpen: true })
        } else {
          useAppStore.getState().showToast(
            useAppStore.getState().language === 'en' ? 'Already up to date' : '已是最新版本',
            'success',
          )
        }
      }
    } catch (err) {
      if (manual) {
        const msg = err instanceof Error ? err.message : '检查更新失败'
        useAppStore.getState().showToast(msg, 'failure')
      }
    } finally {
      set({ checking: false })
    }
  },

  openModal: () => set({ modalOpen: true }),

  dismissPopup: () => {
    const latest = get().info?.latestVersion ?? ''
    if (latest) {
      writeStr(KEY_DISMISSED_POPUP, latest)
      set({ dismissedPopupVersion: latest, modalOpen: false })
    } else {
      set({ modalOpen: false })
    }
  },

  ignoreCurrentUpdate: () => {
    const latest = get().info?.latestVersion ?? ''
    if (latest) {
      writeStr(KEY_IGNORED_VERSION, latest)
      writeStr(KEY_DISMISSED_POPUP, latest)
      set({ ignoredVersion: latest, dismissedPopupVersion: latest, modalOpen: false })
    }
  },

  setSuppressPopup: (suppress) => {
    writeStr(KEY_SUPPRESS_POPUP, suppress ? '1' : '')
    set({ suppressPopup: suppress })
  },

  setSyncStatus: (status) => {
    set({ syncAttentionCount: computeSyncAttentionCount(status) })
  },

  refreshSyncAttention: async () => {
    try {
      const res = await syncApi.getStatus()
      set({ syncAttentionCount: computeSyncAttentionCount(res.status) })
    } catch {
      // ignore offline errors
    }
  },
}))

export function hasActiveUpdateBadge(state: Pick<UpdateStoreState, 'info' | 'ignoredVersion'>, appVersion: string): boolean {
  const { info, ignoredVersion } = state
  if (!info?.hasUpdate) return false
  if (appVersion && info.currentVersion !== appVersion) return false
  return ignoredVersion !== info.latestVersion
}
