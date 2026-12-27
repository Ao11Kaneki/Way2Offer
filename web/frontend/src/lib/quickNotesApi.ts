import { recordKnownRevision } from './syncEvents'
import type { QuickNote } from './libraryTypes'

const tzHeader = () => ({
  'X-Client-TZ': Intl.DateTimeFormat().resolvedOptions().timeZone || 'Asia/Shanghai',
})

export interface QuickNotesResponse {
  notes: QuickNote[]
  todayKey: string
  todayCount: number
  note?: QuickNote
  revision?: string
}

async function reqQN(url: string, method = 'GET', body?: unknown): Promise<QuickNotesResponse> {
  const res = await fetch(url, {
    method,
    credentials: 'same-origin',
    headers: {
      ...tzHeader(),
      ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}),
    },
    body: body !== undefined ? JSON.stringify(body) : undefined,
  })
  const data = await res.json().catch(() => ({}))
  if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`)
  recordKnownRevision(data.revision)
  return data as QuickNotesResponse
}

export const quickNotesApi = {
  list: () => reqQN('/api/quick-notes'),
  create: (payload: { title?: string; content?: string; dayKey?: string; pinned?: boolean }) =>
    reqQN('/api/quick-notes', 'POST', payload),
  update: (id: string, payload: { title?: string; content?: string; dayKey?: string; pinned?: boolean }) =>
    reqQN(`/api/quick-notes/${encodeURIComponent(id)}`, 'PATCH', payload),
  remove: (id: string) => reqQN(`/api/quick-notes/${encodeURIComponent(id)}`, 'DELETE'),
  batchDelete: (ids: string[]) => reqQN('/api/quick-notes/batch-delete', 'POST', { ids }),
}
