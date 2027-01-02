import { recordKnownRevision } from './syncEvents'
import type {
  BankQuestion,
  CodeTopCatalog,
  DuplicateMatch,
  ExternalInterviewDetail,
  ExternalInterviewSummary,
  LibrarySnapshot,
  PersonalInterviewItem,
} from './libraryTypes'

async function req<T>(url: string, method = 'GET', body?: unknown): Promise<T> {
  const res = await fetch(url, {
    method,
    credentials: 'same-origin',
    headers: body !== undefined ? { 'Content-Type': 'application/json' } : undefined,
    body: body !== undefined ? JSON.stringify(body) : undefined,
  })
  const data = await res.json().catch(() => ({}))
  if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`)
  if (typeof data?.revision === 'string') recordKnownRevision(data.revision)
  return data as T
}

export type AgentWorkspace = { root: string; skills: Record<string, string>; pending: boolean; outdated: boolean }
export const libraryApi = {
  packet: (input: {
    action: 'preview' | 'commit' | 'finalize'
    packet?: string
    previewToken?: string
    personal?: boolean
    projectIDs?: string[]
    experienceIDs?: string[]
  }) => req<{ message: string; previewToken?: string }>('/api/library/packet', 'POST', input),
  agentWorkspace: (update = false) => req<AgentWorkspace>('/api/library/agent', update ? 'PUT' : 'POST'),
  getSnapshot: () => req<LibrarySnapshot>('/api/library'),
  checkDuplicates: (title: string, excludeId = '') => {
    const qs = new URLSearchParams({ title })
    if (excludeId) qs.set('excludeId', excludeId)
    return req<{ matches: DuplicateMatch[] }>(`/api/library/duplicates?${qs.toString()}`)
  },
  createQuestion: (question: Partial<BankQuestion>, addToMemorization: boolean) =>
    req<LibrarySnapshot>('/api/library/questions', 'POST', { question, addToMemorization }),
  generateQuestionAnswer: (payload: {
    title: string
    section: string
    topic?: string
    projectId?: string
    experienceId?: string
    existingDraft?: string
  }) =>
    req<{
      answer: string
      memorization_answer?: string
      aliases?: string[]
      followup1?: string
      followupAnswer1?: string
      followup2?: string
      followupAnswer2?: string
    }>('/api/library/questions/generate-answer', 'POST', payload),
  updateQuestion: (id: string, question: Partial<BankQuestion>) =>
    req<LibrarySnapshot>(`/api/library/questions/${encodeURIComponent(id)}`, 'PUT', { question }),
  deleteQuestion: (id: string) =>
    req<LibrarySnapshot>(`/api/library/questions/${encodeURIComponent(id)}`, 'DELETE'),
  toggleMemorization: (ids: string[], add: boolean) =>
    req<LibrarySnapshot>('/api/library/memorization/toggle', 'POST', { ids, add }),
  updateOrder: (payload: {
    groupOrder?: string[]
    questionOrder?: Record<string, string[]>
    resetGroup?: string
    pinnedQuestionIds?: string[]
    togglePin?: { id: string; pinned: boolean }
    reorderPinned?: string[]
  }) => req<LibrarySnapshot>('/api/library/order', 'PUT', payload),
  togglePinned: (id: string, pinned: boolean) =>
    req<LibrarySnapshot>('/api/library/order', 'PUT', { togglePin: { id, pinned } }),
  toggleStarred: (id: string, starred: boolean) =>
    req<LibrarySnapshot>('/api/library/star/toggle', 'POST', { id, starred }),
  reorderPinned: (ids: string[]) =>
    req<LibrarySnapshot>('/api/library/order', 'PUT', { reorderPinned: ids }),
  updateTopics: (payload: {
    topicCatalog?: Record<string, string[]>
    renameTopic?: { from: string; to: string }
  }) => req<LibrarySnapshot>('/api/library/topics', 'PUT', payload),
  createProject: (payload: { name: string; prefix?: string; techStack?: string; sourceRoot?: string }) =>
    req<LibrarySnapshot>('/api/library/projects', 'POST', payload),
  createExperience: (payload: {
    name: string
    kind: string
    workspaceRoot?: string
    team?: string
    ownership?: string
    confidentiality?: string
    techStack?: string
    company?: string
    role?: string
    period?: string
    prefix?: string
  }) => req<LibrarySnapshot>('/api/library/experiences', 'POST', payload),

  initializeExperienceWorkspace: (path: string) =>
    req<{ message: string }>('/api/library/experience-workspace', 'POST', { path }),
  setDocOptions: (kind: 'project' | 'experience', linkQuestions: boolean) =>
    req<LibrarySnapshot>('/api/library/doc-options/' + kind, 'PUT', { linkQuestions }),
  linkDoc: (kind: 'project' | 'experience', entityID: string, sourcePath: string, id?: string) =>
    req<LibrarySnapshot>('/api/library/doc-link/' + kind, 'POST', { entityID, sourcePath, id }),
  relocateEntity: (kind: 'project' | 'experience', id: string, path: string) =>
    req<LibrarySnapshot>('/api/library/entities/' + kind + '/' + encodeURIComponent(id), 'PUT', { path }),
  removeEntity: (kind: 'project' | 'experience', id: string) =>
    req<LibrarySnapshot>('/api/library/entities/' + kind + '/' + encodeURIComponent(id), 'DELETE'),
  // Panoramic Docs
  getDoc: (kind: 'project' | 'experience', id: string) =>
    req<{ doc: unknown; content: string; missing: boolean; assetBase: string; assetBaseUrl?: string }>(
      `/api/library/docs/${kind}/${encodeURIComponent(id)}`,
    ),
  createDoc: (kind: 'project' | 'experience', entityId: string, title: string, content: string) =>
    req<LibrarySnapshot>(`/api/library/docs/${kind}`, 'POST', { entityId, title, content }),
  uploadDocFile: async (kind: 'project' | 'experience', entityId: string, file: File, title?: string) => {
    const fd = new FormData()
    fd.append('entityId', entityId)
    if (title) fd.append('title', title)
    fd.append('file', file)
    const res = await fetch(`/api/library/docs/${kind}`, { method: 'POST', credentials: 'same-origin', body: fd })
    const data = await res.json().catch(() => ({}))
    if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`)
    if (typeof data?.revision === 'string') recordKnownRevision(data.revision)
    return data as LibrarySnapshot
  },
  updateDoc: (kind: 'project' | 'experience', id: string, patch: { title?: string; content?: string }) =>
    req<LibrarySnapshot>(`/api/library/docs/${kind}/${encodeURIComponent(id)}`, 'PUT', patch),
  deleteDoc: (kind: 'project' | 'experience', id: string) =>
    req<LibrarySnapshot>(`/api/library/docs/${kind}/${encodeURIComponent(id)}`, 'DELETE'),
  reorderDocs: (kind: 'project' | 'experience', ids: string[]) =>
    req<LibrarySnapshot>(`/api/library/docs/${kind}/reorder`, 'PUT', { ids }),
  uploadDocAsset: async (kind: 'project' | 'experience', id: string, file: File) => {
    const fd = new FormData()
    fd.append('file', file)
    const res = await fetch(`/api/library/docs/${kind}/${encodeURIComponent(id)}/assets`, {
      method: 'POST',
      credentials: 'same-origin',
      body: fd,
    })
    const data = await res.json().catch(() => ({}))
    if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`)
    return data as { relativePath: string; url: string; filename: string }
  },
  uploadQuestionAsset: async (file: File) => {
    const fd = new FormData()
    fd.append('file', file)
    const res = await fetch('/api/library/question-assets', {
      method: 'POST',
      credentials: 'same-origin',
      body: fd,
    })
    const data = await res.json().catch(() => ({}))
    if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`)
    return data as { relativePath: string; url: string; filename: string }
  },

  // Resumes
  uploadResume: async (file: File, title?: string) => {
    const fd = new FormData()
    fd.append('file', file)
    if (title) fd.append('title', title)
    const res = await fetch('/api/library/resumes', { method: 'POST', credentials: 'same-origin', body: fd })
    const data = await res.json().catch(() => ({}))
    if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`)
    if (typeof data?.revision === 'string') recordKnownRevision(data.revision)
    return data as LibrarySnapshot
  },
  renameResume: (id: string, title: string) =>
    req<LibrarySnapshot>(`/api/library/resumes/${encodeURIComponent(id)}`, 'PATCH', { title }),
  reorderResumes: (ids: string[]) => req<LibrarySnapshot>('/api/library/resumes/reorder', 'PUT', { ids }),
  deleteResume: (id: string) => req<LibrarySnapshot>(`/api/library/resumes/${encodeURIComponent(id)}`, 'DELETE'),

  // Personal Interviews
  extractPersonalInterview: (rawText: string, useAi = false) =>
    req<{ items: PersonalInterviewItem[]; usedAi: boolean }>('/api/library/personal-interviews/extract', 'POST', {
      rawText,
      useAi,
    }),
  rematchPersonalInterview: (items: PersonalInterviewItem[]) =>
    req<{ items: PersonalInterviewItem[] }>('/api/library/personal-interviews/rematch', 'POST', { items }),
  generatePersonalAnswer: (payload: {
    rawQuestion: string
    followups?: Array<string | { q: string; a?: string }>
    existingDraft?: string
    company?: string
    role?: string
    round?: string
    projectIds?: string[]
    experienceIds?: string[]
    linkedQuestionIds?: string[]
  }) => req<{ answer: string }>('/api/library/personal-interviews/generate-answer', 'POST', payload),
  createPersonalInterview: (payload: {
    company: string
    role?: string
    round?: string
    date?: string
    category?: string
    result?: string
    jdId?: string
    previousInterviewId?: string
    notes?: string
    rawText?: string
    projectReviewStatus?: 'pending' | 'confirmed'
    items?: PersonalInterviewItem[]
  }) => req<LibrarySnapshot>('/api/library/personal-interviews', 'POST', payload),
  updatePersonalInterview: (
    id: string,
    payload: {
      company?: string
      role?: string
      round?: string
      date?: string
      category?: string
      result?: string
      jdId?: string
      previousInterviewId?: string
      notes?: string
      rawText?: string
      projectReviewStatus?: 'pending' | 'confirmed'
      items?: PersonalInterviewItem[]
    },
  ) => req<LibrarySnapshot>(`/api/library/personal-interviews/${encodeURIComponent(id)}`, 'PUT', payload),
  updatePersonalInterviewCategories: (payload: {
    categories?: string[]
    rename?: { from: string; to: string }
    delete?: string
  }) => req<LibrarySnapshot>('/api/library/personal-interview-categories', 'PUT', payload),
  deletePersonalInterview: (id: string) =>
    req<LibrarySnapshot>(`/api/library/personal-interviews/${encodeURIComponent(id)}`, 'DELETE'),
  listExternalInterviews: () =>
    req<{ interviews: ExternalInterviewSummary[] }>('/api/library/external-interviews'),
  getExternalInterview: (id: string) =>
    req<{ interview: ExternalInterviewDetail }>(
      `/api/library/external-interviews/${encodeURIComponent(id)}`,
    ),
  adjustExternalInterviewPractice: (id: string, delta: number) =>
    req<{ id: string; practiceCount: number; revision?: string }>(
      `/api/library/external-interviews/${encodeURIComponent(id)}/practice`,
      'POST',
      { delta },
    ),

  // Algorithms
  applyCodeTop: (topN: number) => req<LibrarySnapshot>('/api/library/algorithms/codetop/apply', 'POST', { topN }),
  refreshCodeTop: (companyId?: number, companyName?: string) =>
    req<LibrarySnapshot & { catalog?: CodeTopCatalog }>('/api/library/algorithms/codetop/refresh', 'POST', {
      companyId: companyId ?? 0,
      companyName: companyName ?? '',
    }),
  getCodeTopCompany: (companyId: number, refresh = false) =>
    req<{ catalog: CodeTopCatalog }>(
      `/api/library/algorithms/codetop/company/${companyId}${refresh ? '?refresh=1' : ''}`,
    ),
  toggleHot100: (enabled: boolean) =>
    req<LibrarySnapshot>('/api/library/algorithms/hot100/toggle', 'POST', { enabled }),
  refreshHot100: () => req<LibrarySnapshot>('/api/library/algorithms/hot100/refresh', 'POST'),
  getLeetCodeDescription: (slug: string, refresh = false) =>
    req<{ slug: string; html: string; cached: boolean }>(
      `/api/library/algorithms/leetcode/${encodeURIComponent(slug)}${refresh ? '?refresh=1' : ''}`,
    ),
}
