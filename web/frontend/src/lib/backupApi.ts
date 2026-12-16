import type { LibrarySnapshot } from './libraryTypes'

async function req<T>(url: string, init?: RequestInit): Promise<T> {
  const isForm = typeof FormData !== 'undefined' && init?.body instanceof FormData
  const res = await fetch(url, {
    credentials: 'same-origin',
    ...init,
    headers: {
      'X-Client-TZ': Intl.DateTimeFormat().resolvedOptions().timeZone || 'Asia/Shanghai',
      ...(!isForm && init?.body !== undefined ? { 'Content-Type': 'application/json' } : {}),
      ...(init?.headers ?? {}),
    },
  })
  const data = await res.json().catch(() => ({}))
  if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`)
  return data as T
}

export interface BackupOptions {
  includeWorkspace: boolean
  includeQuickNotes: boolean
  includeInterviewLibrary: boolean
  includePreferences: boolean
  excludeSensitive: boolean
}

export interface BackupManifest {
  schemaVersion: number
  appVersion: string
  exportedAt: string
  includedScopes: string[]
  sanitizedExport: boolean
  checksums: Record<string, string>
}

export interface BackupInspection {
  manifest: BackupManifest
  containsWorkspace: boolean
  containsQuickNotes: boolean
  containsInterviewLibrary: boolean
  containsPreferences: boolean
  fileCount: number
}

export interface BackupImportResult {
  restoredScopes: string[]
  missingLocalPaths: string[]
  requiresAPIKeyReentry: boolean
  rollbackBackupFile?: string
}

export interface BackupSnapshotInfo {
  filename: string
  size: number
  modTime: string
}

export interface ObsidianSyncStats {
  totalFiles: number
  syncedFiles: number
  prunedFiles: number
  targetDir?: string
}

export interface ImportQuestionPreview {
  index: number
  title: string
  section: string
  topic: string
  action: 'add' | 'update' | 'skip' | 'invalid'
  matchedId?: string
  matchedDisplayId?: string
  matchedTitle?: string
  score?: number
  reason?: string
}

export interface ImportBundlePreviewResponse {
  dryRun: true
  addCount: number
  updateCount: number
  skipCount: number
  invalidCount: number
  projectsCount: number
  experiencesCount: number
  hasPersonalReview: boolean
  previews: ImportQuestionPreview[]
}

export interface ImportBundleCommitResponse {
  added: number
  updated: number
  skipped: number
  invalid: number
  addedIds: string[]
  updatedIds: string[]
  snapshot: LibrarySnapshot
}

export interface ImportMarkdownResponse {
  docId: string
  kind: 'project' | 'experience'
  title: string
  assetCount: number
  snapshot: LibrarySnapshot
}

export const backupApi = {
  exportURL(opts: BackupOptions): string {
    const q = new URLSearchParams({
      workspace: opts.includeWorkspace ? '1' : '0',
      quickNotes: opts.includeQuickNotes ? '1' : '0',
      interview: opts.includeInterviewLibrary ? '1' : '0',
      preferences: opts.includePreferences ? '1' : '0',
      excludeSensitive: opts.excludeSensitive ? '1' : '0',
    })
    return `/api/backup/export?${q.toString()}`
  },

  async inspect(file: File): Promise<BackupInspection> {
    const fd = new FormData()
    fd.append('file', file)
    return req<BackupInspection>('/api/backup/inspect', {
      method: 'POST',
      body: fd,
    })
  },

  async importArchive(
    file: File,
    scopes: Pick<BackupOptions, 'includeWorkspace' | 'includeQuickNotes' | 'includeInterviewLibrary' | 'includePreferences'>,
  ): Promise<BackupImportResult> {
    const fd = new FormData()
    fd.append('file', file)
    fd.append('workspace', scopes.includeWorkspace ? 'true' : 'false')
    fd.append('quickNotes', scopes.includeQuickNotes ? 'true' : 'false')
    fd.append('interview', scopes.includeInterviewLibrary ? 'true' : 'false')
    fd.append('preferences', scopes.includePreferences ? 'true' : 'false')
    return req<BackupImportResult>('/api/backup/import', {
      method: 'POST',
      body: fd,
    })
  },

  listSnapshots: () => req<{ snapshots: BackupSnapshotInfo[] }>('/api/backup/snapshots'),

  obsidianContent: () =>
    req<{ directory: string; counts: number[]; canPickDirectory?: boolean }>('/api/obsidian/content'),

  setObsidianDirectory: (directory: string) =>
    req<{ directory: string; obsidianConfigured: boolean }>('/api/obsidian/directory', {
      method: 'PUT',
      body: JSON.stringify({ directory }),
    }),

  pickObsidianDirectory: () =>
    req<{ canceled?: boolean; directory: string; obsidianConfigured?: boolean }>(
      '/api/obsidian/pick-directory',
      { method: 'POST' },
    ),

  obsidianZipURL: (folders: number[]) => `/api/obsidian/export-zip?folders=${folders.join(',')}`,

  syncObsidian: (folders: number[]) =>
    req<ObsidianSyncStats>(`/api/obsidian/sync?folders=${folders.join(',')}`, { method: 'POST' }),

  importBundlePreview: (payload: Record<string, unknown>) =>
    req<ImportBundlePreviewResponse>('/api/library/import-bundle', {
      method: 'POST',
      body: JSON.stringify({ ...payload, dryRun: true }),
    }),

  importBundleCommit: (payload: Record<string, unknown>) =>
    req<ImportBundleCommitResponse>('/api/library/import-bundle', {
      method: 'POST',
      body: JSON.stringify({ ...payload, dryRun: false }),
    }),

  async importMarkdownBundle(params: {
    kind: 'project' | 'experience'
    entityId: string
    title: string
    markdown: File
    assets: File[]
  }): Promise<ImportMarkdownResponse> {
    const fd = new FormData()
    fd.append('kind', params.kind)
    fd.append('entityId', params.entityId)
    if (params.title.trim()) fd.append('title', params.title.trim())
    fd.append('markdown', params.markdown)
    for (const a of params.assets) {
      fd.append('assets', a)
    }
    return req<ImportMarkdownResponse>('/api/library/import-markdown', {
      method: 'POST',
      body: fd,
    })
  },
}
