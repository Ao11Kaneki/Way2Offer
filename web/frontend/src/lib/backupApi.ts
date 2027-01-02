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

export type BackupPartId =
  | 'workspace'
  | 'quick_notes'
  | 'knowledge_bank'
  | 'algorithm_bank'
  | 'project_bank'
  | 'project_docs'
  | 'experience_bank'
  | 'experience_docs'
  | 'personal_interviews'
  | 'external_interviews'
  | 'interview_sessions'
  | 'free_sessions'
  | 'memorization_lists'
  | 'interview_plans'
  | 'resumes'
  | 'job_descriptions'
  | 'job_board'
  | 'preferences'
  | 'coach_config'

export interface BackupPartMeta {
  id: BackupPartId
  zh: string
  en: string
  isConfig?: boolean
}

export interface BackupPartGroupMeta {
  id: string
  zh: string
  en: string
  parts: BackupPartMeta[]
}

export const BACKUP_PART_GROUPS: BackupPartGroupMeta[] = [
  {
    id: 'workspace',
    zh: '学习与便签',
    en: 'Workspace & Notes',
    parts: [
      { id: 'workspace', zh: '学习工作区', en: 'Workspace' },
      { id: 'quick_notes', zh: '随手便签', en: 'Quick Notes' },
    ],
  },
  {
    id: 'knowledge',
    zh: '知识库',
    en: 'Knowledge Base',
    parts: [
      { id: 'knowledge_bank', zh: '八股题库', en: 'Fundamentals' },
      { id: 'algorithm_bank', zh: '算法题库', en: 'Algorithms' },
      { id: 'project_bank', zh: '项目题库', en: 'Project Q&A' },
      { id: 'project_docs', zh: '项目文档', en: 'Project Docs' },
      { id: 'experience_bank', zh: '实习/正职题库', en: 'Experience Q&A' },
      { id: 'experience_docs', zh: '实习/正职文档', en: 'Experience Docs' },
      { id: 'personal_interviews', zh: '个人面经', en: 'Personal Interviews' },
      { id: 'external_interviews', zh: '外部面经与原文', en: 'External Interviews' },
    ],
  },
  {
    id: 'practice',
    zh: '模拟面试与复盘',
    en: 'Mock & Reviews',
    parts: [
      { id: 'interview_sessions', zh: '题库模拟复盘', en: 'Mock Reviews' },
      { id: 'free_sessions', zh: '自由模拟复盘', en: 'Free AI Reviews' },
      { id: 'memorization_lists', zh: '每日背诵清单', en: 'Study Lists' },
      { id: 'interview_plans', zh: '专项组卷/试卷', en: 'Exam Plans' },
    ],
  },
  {
    id: 'career',
    zh: '求职与投递',
    en: 'Resume & Jobs',
    parts: [
      { id: 'resumes', zh: '个人简历', en: 'Resumes' },
      { id: 'job_descriptions', zh: '岗位 JD 库', en: 'Job Descriptions' },
      { id: 'job_board', zh: '投递进度看板', en: 'Job Tracker' },
    ],
  },
  {
    id: 'settings',
    zh: '应用配置',
    en: 'Preferences',
    parts: [
      { id: 'preferences', zh: '外观与 AI 配置', en: 'Appearance & AI', isConfig: true },
      { id: 'coach_config', zh: '题库与同步偏好', en: 'Library Prefs', isConfig: true },
    ],
  },
]

export const ALL_BACKUP_PARTS: BackupPartId[] = BACKUP_PART_GROUPS.flatMap((g) => g.parts.map((p) => p.id))
export const BACKUP_PART_META_MAP: Record<BackupPartId, BackupPartMeta> = Object.fromEntries(
  BACKUP_PART_GROUPS.flatMap((g) => g.parts.map((p) => [p.id, p])),
) as Record<BackupPartId, BackupPartMeta>

export interface BackupOptions {
  includeWorkspace?: boolean
  includeQuickNotes?: boolean
  includeInterviewLibrary?: boolean
  includePreferences?: boolean
  excludeSensitive: boolean
  shareMode?: boolean
  includeUnexportedPracticeLinks?: boolean
  parts?: BackupPartId[]
}

export interface BackupLinkageStats {
  projectLinkedQuestions: number
  experienceLinkedQuestions: number
  personalSeenQuestions: number
}

export interface BackupManifest {
  schemaVersion: number
  appVersion: string
  exportedAt: string
  includedScopes: string[]
  includedParts?: BackupPartId[]
  partCounts?: Record<string, number>
  sanitizedExport: boolean
  checksums: Record<string, string>
}

export interface BackupInspection {
  manifest: BackupManifest
  containsWorkspace: boolean
  containsQuickNotes: boolean
  containsInterviewLibrary: boolean
  containsPreferences: boolean
  availableParts: BackupPartId[]
  partCounts: Record<string, number>
  isLegacyFullInterview?: boolean
  fileCount: number
}

export interface BackupImportResult {
  restoredScopes: string[]
  restoredParts?: BackupPartId[]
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
  content: () =>
    req<{ counts: Record<string, number>; linkageStats?: BackupLinkageStats }>('/api/backup/content'),

  exportURL(opts: BackupOptions): string {
    const q = new URLSearchParams({
      excludeSensitive: opts.excludeSensitive ? '1' : '0',
    })
    if (opts.shareMode) q.set('shareMode', '1')
    if (opts.includeUnexportedPracticeLinks) q.set('includeUnexportedPracticeLinks', '1')
    if (opts.parts && opts.parts.length > 0) {
      q.set('parts', opts.parts.join(','))
    } else {
      q.set('workspace', opts.includeWorkspace ? '1' : '0')
      q.set('quickNotes', opts.includeQuickNotes ? '1' : '0')
      q.set('interview', opts.includeInterviewLibrary ? '1' : '0')
      q.set('preferences', opts.includePreferences ? '1' : '0')
    }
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
    parts: BackupPartId[],
  ): Promise<BackupImportResult> {
    const fd = new FormData()
    fd.append('file', file)
    fd.append('parts', parts.join(','))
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
