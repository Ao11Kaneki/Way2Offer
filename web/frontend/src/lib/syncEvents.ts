import { interviewApi } from '@/lib/interviewApi'
import { libraryApi } from '@/lib/libraryApi'
import { quickNotesApi } from '@/lib/quickNotesApi'
import { quotaApi } from '@/lib/quotaApi'
import { syncApi } from '@/lib/syncApi'
import { useInterviewStore } from '@/stores/useInterviewStore'
import { useDailyQuizStore } from '@/stores/useDailyQuizStore'
import { useLibraryStore } from '@/stores/useLibraryStore'
import { useQuickNotesStore } from '@/stores/useQuickNotesStore'
import { useQuotaStore } from '@/stores/useQuotaStore'
import { useUpdateStore } from '@/stores/useUpdateStore'

type RefreshBucket = 'workspace' | 'quick_notes' | 'library' | 'interview'

let latestRevision = 0n
let pendingRevision = 0n
const pendingBuckets = new Set<RefreshBucket>()

function parseRev(rev?: string): bigint {
  if (!rev) return 0n
  try {
    return BigInt(rev)
  } catch {
    return 0n
  }
}

export function recordKnownRevision(rev?: string) {
  const parsed = parseRev(rev)
  if (parsed > latestRevision && pendingBuckets.size === 0) {
    latestRevision = parsed
  } else if (parsed > pendingRevision) {
    pendingRevision = parsed
  }
}

async function refreshWorkspaceIfStale(): Promise<boolean> {
  try {
    const ws = await quotaApi.getWorkspace()
    useQuotaStore.getState().applyWorkspace(ws)
    if (useDailyQuizStore.getState().overview !== null) {
      void useDailyQuizStore.getState().load(true)
    }
    return true
  } catch {
    return false
  }
}

async function refreshQuickNotesIfStale(): Promise<boolean> {
  try {
    const res = await quickNotesApi.list()
    useQuickNotesStore.getState().applyList(res)
    return true
  } catch {
    return false
  }
}

async function refreshLibraryIfStale(): Promise<boolean> {
  try {
    if (useLibraryStore.getState().snapshot !== null) {
      const snap = await libraryApi.getSnapshot()
      useLibraryStore.getState().applySnapshot(snap)
      await useLibraryStore.getState().loadExternalInterviews(true)
    }
    return true
  } catch {
    return false
  }
}

async function refreshInterviewIfStale(): Promise<boolean> {
  try {
    if (useInterviewStore.getState().overview !== null) {
      const ov = await interviewApi.getOverview()
      useInterviewStore.getState().applyOverview(ov)
    }
    if (useDailyQuizStore.getState().overview !== null) {
      await useDailyQuizStore.getState().load(true)
    }
    return true
  } catch {
    return false
  }
}

function scopesToBuckets(scopes?: string[]): RefreshBucket[] {
  const out = new Set<RefreshBucket>()
  for (const s of scopes ?? []) {
    if (s === 'tasks' || s === 'history') out.add('workspace')
    else if (s === 'quick_notes') out.add('quick_notes')
    else if (s === 'library') out.add('library')
    else if (s === 'interview') out.add('interview')
  }
  return Array.from(out)
}

async function refreshBuckets(buckets: RefreshBucket[], targetRev?: string) {
  const rev = parseRev(targetRev)
  if (rev > pendingRevision) pendingRevision = rev
  for (const b of buckets) pendingBuckets.add(b)
  const toRun = Array.from(pendingBuckets)
  if (toRun.length === 0) {
    if (rev > latestRevision) latestRevision = rev
    return
  }
  const results = await Promise.all(
    toRun.map(async (b) => {
      const ok =
        b === 'workspace'
          ? await refreshWorkspaceIfStale()
          : b === 'quick_notes'
            ? await refreshQuickNotesIfStale()
            : b === 'library'
              ? await refreshLibraryIfStale()
              : await refreshInterviewIfStale()
      return [b, ok] as const
    }),
  )
  for (const [b, ok] of results) {
    if (ok) pendingBuckets.delete(b)
  }
  if (pendingBuckets.size === 0 && pendingRevision > latestRevision) {
    latestRevision = pendingRevision
  }
  void useUpdateStore.getState().refreshSyncAttention()
}

async function catchUpChanges() {
  if (latestRevision === 0n) {
    await refreshBuckets(['workspace', 'quick_notes', 'library', 'interview'])
    return
  }
  try {
    const res = await syncApi.changesAfter(latestRevision.toString())
    const allScopes = res.changes.flatMap((c) => c.scopes)
    await refreshBuckets(scopesToBuckets(allScopes), res.currentRevision)
  } catch {
    await refreshBuckets(['workspace', 'quick_notes', 'library', 'interview'])
  }
}

export function startRealtimeSyncBridge(): () => void {
  let closed = false
  let es: EventSource | null = null
  let reconnectTimer: number | undefined

  const connect = () => {
    if (closed) return
    const qs = latestRevision > 0n ? `?after=${latestRevision.toString()}` : ''
    es = new EventSource(`/api/events${qs}`, { withCredentials: true })

    es.addEventListener('connected', (evt) => {
      try {
        const d = JSON.parse((evt as MessageEvent).data) as { revision?: string }
        recordKnownRevision(d.revision)
      } catch {
        // ignore
      }
    })

    es.addEventListener('data.changed', (evt) => {
      try {
        const d = JSON.parse((evt as MessageEvent).data) as { revision?: string; scopes?: string[] }
        const incoming = parseRev(d.revision)
        if (incoming > 0n && incoming <= latestRevision && pendingBuckets.size === 0) return
        void refreshBuckets(scopesToBuckets(d.scopes), d.revision)
      } catch {
        void refreshBuckets(['workspace'])
      }
    })

    es.addEventListener('resync.required', () => {
      void refreshBuckets(['workspace', 'quick_notes', 'library', 'interview'])
    })

    es.onerror = () => {
      es?.close()
      es = null
      if (!closed) {
        reconnectTimer = window.setTimeout(() => {
          void catchUpChanges()
          connect()
        }, 3000)
      }
    }
  }

  const onWake = () => {
    if (document.visibilityState === 'visible') {
      void catchUpChanges()
    }
  }
  const onOnline = () => {
    void catchUpChanges()
  }

  connect()
  document.addEventListener('visibilitychange', onWake)
  window.addEventListener('online', onOnline)

  return () => {
    closed = true
    if (reconnectTimer) window.clearTimeout(reconnectTimer)
    es?.close()
    document.removeEventListener('visibilitychange', onWake)
    window.removeEventListener('online', onOnline)
  }
}
