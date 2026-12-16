import { ApiError } from '@/lib/api'

export interface SyncStatus {
  state: string
  enabled: boolean
  paused: boolean
  autoSync: boolean
  provider?: string
  remoteSummary?: string
  repoID?: string
  epoch?: number
  deviceID?: string
  deviceName?: string
  hasPassword: boolean
  hasPassphrase: boolean
  lastCheckAtMs?: number
  lastSuccessAtMs?: number
  pendingCount: number
  conflictCount: number
  pendingVerification?: boolean
  degradedMode?: string
  backoffUntilMs?: number
  activeSnapshotID?: string
  lastSnapshotAtMs?: number
  errorCode?: string
  lastError?: string
  scopeNotice: string
}

export interface SyncProbeResult {
  ok: boolean
  provider: string
  supportsList: boolean
  supportsIfNoneMatch: boolean
  supportsConditionalWrite: boolean
  supportsDelete: boolean
  latencyMs: number
  warnings?: string[]
  error?: string
}

export interface SyncConnectInput {
  provider: 'webdav' | 'folder'
  baseURL?: string
  username?: string
  password?: string
  remoteDir?: string
  folderPath?: string
  passphrase?: string
  recoveryKey?: string
  deviceName?: string
  strategy?: 'merge' | 'replace_local'
}

export interface SyncConnectPreview {
  previewID: string
  mode: 'init_empty' | 'join_existing'
  provider: string
  repoID?: string
  epoch: number
  strategy: string
  localDigest: string
  localTaskCount: number
  remoteVector: Record<string, number>
  estimatedBytes: number
  scopeNotice: string
  encryptionNotice: string
  probe: SyncProbeResult
}

export interface SyncConnectResult {
  status: SyncStatus
  recoveryKey?: string
  backupPath?: string
}

async function reqSync<T>(path: string, method = 'GET', body?: unknown): Promise<T> {
  const res = await fetch(path, {
    method,
    credentials: 'same-origin',
    headers: { 'Content-Type': 'application/json' },
    ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
  })
  const text = await res.text()
  const data = text ? JSON.parse(text) : {}
  if (!res.ok) {
    throw new ApiError(res.status, data.error || `HTTP ${res.status}`)
  }
  return data as T
}

export interface SyncConflictRow {
  conflictID: string
  repoID: string
  uid: string
  base: string
  variants: string
  variantsDigest?: string
  resolution: string
}

export interface SyncConflictResolvePayload {
  conflictID?: string
  expectedVariantsDigest?: string
  variantKey?: string
  chosenValue?: number
  chosenFields?: Record<string, unknown>
  restore?: boolean
  keepDeleted?: boolean
}

export interface SyncDeviceInfo {
  deviceID: string
  isSelf: boolean
  appliedSeq: number
  seenHead: number
}

export interface SyncHistoryRow {
  id: number
  timestampMs: number
  durationMs: number
  pushedTxs: number
  pulledTxs: number
  objectsUploaded: number
  objectsDownloaded: number
  bytesUp: number
  bytesDown: number
  requests: number
  ok: boolean
  errorCode?: string
  errorSummary?: string
}

export interface SyncRecoveryDrillResult {
  ok: boolean
  usedKeyType: string
  repoID: string
  epoch: number
  snapshotID?: string
  snapshotFallback: boolean
  replayedTxs: number
  verifiedObjects: number
  taskCount: number
  noteCount: number
  questionCount: number
  sessionCount: number
  conflictCount: number
  workspaceDigest?: string
  libraryDigest?: string
  durationMs: number
}

export const syncApi = {
  getStatus: () => reqSync<{ status: SyncStatus; localRevision: string }>('/api/sync/status'),
  test: (input: SyncConnectInput) => reqSync<{ probe: SyncProbeResult }>('/api/sync/test', 'POST', input),
  preview: (input: SyncConnectInput) => reqSync<{ preview: SyncConnectPreview }>('/api/sync/preview', 'POST', input),
  connect: (previewID: string, strategy: 'merge' | 'replace_local' = 'merge') =>
    reqSync<SyncConnectResult>('/api/sync/connect', 'POST', { previewID, strategy, autoSync: true }),
  runNow: () => reqSync<{ jobID: string; status: SyncStatus }>('/api/sync/run?wait=1', 'POST'),
  pause: () => reqSync<{ status: SyncStatus }>('/api/sync/pause', 'POST'),
  resume: () => reqSync<{ status: SyncStatus }>('/api/sync/resume', 'POST'),
  disconnect: () => reqSync<{ pendingUnsent: number; status: SyncStatus }>('/api/sync/disconnect', 'POST'),
  getDevices: () => reqSync<{ devices: SyncDeviceInfo[] }>('/api/sync/devices'),
  getHistory: (limit = 20) => reqSync<{ history: SyncHistoryRow[] }>(`/api/sync/history?limit=${limit}`),
  getConflicts: () => reqSync<{ conflicts: SyncConflictRow[] }>('/api/sync/conflicts'),
  resolveConflict: (conflictID: string, payload: SyncConflictResolvePayload) =>
    reqSync<{ status: SyncStatus }>(
      `/api/sync/conflicts/${encodeURIComponent(conflictID)}/resolve`,
      'POST',
      { conflictID, ...payload }
    ),
  runRecoveryDrill: (payload?: { passphrase?: string; recoveryKey?: string }) =>
    reqSync<{ drill: SyncRecoveryDrillResult }>('/api/sync/recovery-drill', 'POST', payload ?? {}),
  createSnapshot: () =>
    reqSync<{ snapshot: { snapshotID: string }; status: SyncStatus }>('/api/sync/snapshot', 'POST', {}),
  rebuildEpoch: (passphrase?: string) =>
    reqSync<{ oldEpoch: number; newEpoch: number; recoveryKey: string; snapshotID: string; status: SyncStatus }>(
      '/api/sync/rebuild-epoch', 'POST', { passphrase }
    ),
  rejoinEpoch: (payload?: { passphrase?: string; recoveryKey?: string }) =>
    reqSync<{ replayedOfflineOps: number; status: SyncStatus }>('/api/sync/rejoin-epoch', 'POST', payload ?? {}),
  changesAfter: (after: string) =>
    reqSync<{ currentRevision: string; changes: Array<{ revision: string; scopes: string[]; ids?: string[] }> }>(
      `/api/changes?after=${encodeURIComponent(after)}`
    ),
}
