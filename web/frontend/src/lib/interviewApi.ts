import { recordKnownRevision } from './syncEvents'
import type {
  AIProfilesResponse,
  APIProtocol,
  FreeSession,
  InterviewOverview,
  JobApplicationTimelineEntry,
  JobBoard,
  ParsedReceipt,
} from './interviewTypes'

const tzHeader = () => ({
  'X-Client-TZ': Intl.DateTimeFormat().resolvedOptions().timeZone || 'Asia/Shanghai',
})

async function req<T>(url: string, method = 'GET', body?: unknown): Promise<T> {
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
  if (typeof data?.revision === 'string') recordKnownRevision(data.revision)
  return data as T
}

export interface FreePromptInput {
  profileId?: string
  modelOverride?: string
  company?: string
  role?: string
  round?: string
  topics?: string[]
  questionCount?: number
  followupDepth?: string
  feedbackMode?: string
  extraFocus?: string
  pressureVerify?: boolean
  resumeId?: string
  jobDescriptionId?: string
  jobDescription?: string
  projectIds?: string[]
  experienceIds?: string[]
  previousSessionId?: string
  companyHintsContext?: string
  realInterviewTitle?: string
  realInterviewScript?: string
}

export const interviewApi = {
  // AI Profiles
  getAIProfiles: () => req<AIProfilesResponse>('/api/ai/profiles'),
  createAIProfile: (payload: {
    name: string
    endpoint: string
    model: string
    apiProtocol: APIProtocol
    useFullURL: boolean
    apiKey: string
    activate?: boolean
  }) => req<AIProfilesResponse>('/api/ai/profiles', 'POST', payload),
  updateAIProfile: (
    id: string,
    payload: {
      name?: string
      endpoint?: string
      model?: string
      apiProtocol?: APIProtocol
      useFullURL?: boolean
      apiKey?: string
      clearApiKey?: boolean
    },
  ) => req<AIProfilesResponse>(`/api/ai/profiles/${encodeURIComponent(id)}`, 'PUT', payload),
  activateAIProfile: (id: string) =>
    req<AIProfilesResponse>(`/api/ai/profiles/${encodeURIComponent(id)}/activate`, 'POST'),
  deleteAIProfile: (id: string) =>
    req<AIProfilesResponse>(`/api/ai/profiles/${encodeURIComponent(id)}`, 'DELETE'),
  fetchAIModels: (id: string) =>
    req<{ models: string[] }>(`/api/ai/profiles/${encodeURIComponent(id)}/models`, 'POST'),
  testAIProfile: (id: string, modelOverride?: string) =>
    req<{ ok: boolean; reply: string; latencyMs: number }>(
      `/api/ai/profiles/${encodeURIComponent(id)}/test`,
      'POST',
      modelOverride?.trim() ? { modelOverride: modelOverride.trim() } : undefined,
    ),
  generateACMCode: (payload: {
    title: string
    methodName: string
    coreCode: string
    description?: string
  }) => req<{ acmCode: string }>('/api/ai/generate-acm', 'POST', payload),

  // Overview & Config
  getOverview: () => req<InterviewOverview>('/api/interview/overview'),
  updateConfig: (patch: Record<string, unknown>) =>
    req<InterviewOverview>('/api/interview/config', 'PUT', patch),

  // Job Descriptions & Application Board
  createJD: (payload: {
    company: string
    role: string
    content?: string
    sheetId?: string
    department?: string
    jobType?: string
    location?: string
    status?: string
    appliedDate?: string
    nextInterviewDate?: string
    channel?: string
    url?: string
    notes?: string
    customFields?: Record<string, string>
  }) => req<InterviewOverview>('/api/interview/jds', 'POST', payload),
  updateJD: (
    id: string,
    payload: {
      company: string
      role: string
      content?: string
      sheetId?: string
      department?: string
      jobType?: string
      location?: string
      status?: string
      appliedDate?: string
      nextInterviewDate?: string
      channel?: string
      url?: string
      notes?: string
      customFields?: Record<string, string>
    },
  ) => req<InterviewOverview>(`/api/interview/jds/${encodeURIComponent(id)}`, 'PUT', payload),
  deleteJD: (id: string) =>
    req<InterviewOverview>(`/api/interview/jds/${encodeURIComponent(id)}`, 'DELETE'),
  updateJobBoard: (board: JobBoard) =>
    req<InterviewOverview>('/api/interview/job-board', 'PUT', board),
  createJobApplication: (payload: {
    sheetId?: string
    company: string
    department?: string
    role: string
    location?: string
    status?: string
    appliedDate?: string
    nextInterviewDate?: string
    channel?: string
    url?: string
    notes?: string
    jdId?: string
    customFields?: Record<string, string>
    timeline?: JobApplicationTimelineEntry[]
  }) => req<InterviewOverview>('/api/interview/job-applications', 'POST', payload),
  updateJobApplication: (
    id: string,
    payload: {
      sheetId?: string
      company: string
      department?: string
      role: string
      location?: string
      status?: string
      appliedDate?: string
      nextInterviewDate?: string
      channel?: string
      url?: string
      notes?: string
      jdId?: string
      customFields?: Record<string, string>
      timeline?: JobApplicationTimelineEntry[]
    },
  ) => req<InterviewOverview>(`/api/interview/job-applications/${encodeURIComponent(id)}`, 'PUT', payload),
  deleteJobApplication: (id: string) =>
    req<InterviewOverview>(`/api/interview/job-applications/${encodeURIComponent(id)}`, 'DELETE'),
  deletePlan: (id: string) =>
    req<InterviewOverview>(`/api/interview/plans/${encodeURIComponent(id)}`, 'DELETE'),

  // Bank Interview Sessions
  startBankSession: (payload: {
    role?: string
    mode?: 'daily' | 'plan' | 'review'
    planId?: string
    customItems?: string[]
    sections?: string[]
    projectIds?: string[]
    experienceIds?: string[]
    total?: number
    newCount?: number
    reviewLimit?: number
    practicalRatio?: number
    studyDay?: number
    savePlan?: boolean
  }) => req<InterviewOverview>('/api/interview/sessions', 'POST', payload),
  answerBankSession: (
    id: string,
    payload: { disposition: 'answered' | 'known' | 'unknown' | 'skipped'; answerText?: string },
  ) => req<InterviewOverview>(`/api/interview/sessions/${encodeURIComponent(id)}/answer`, 'POST', payload),
  nextBankQuestion: (id: string, extra = false) =>
    req<InterviewOverview>(`/api/interview/sessions/${encodeURIComponent(id)}/next${extra ? '?extra=1' : ''}`, 'POST'),
  addBankFollowup: (
    id: string,
    payload: { question: string; referenceAnswer?: string; parentQuestionId?: string },
  ) => req<InterviewOverview>(`/api/interview/sessions/${encodeURIComponent(id)}/followup`, 'POST', payload),
  finishBankSession: (id: string, gradeWithAI: boolean) =>
    req<InterviewOverview>(`/api/interview/sessions/${encodeURIComponent(id)}/finish`, 'POST', {
      gradeWithAI,
    }),
  deleteBankSession: (id: string) =>
    req<InterviewOverview>(`/api/interview/sessions/${encodeURIComponent(id)}`, 'DELETE'),

  // Direct Memorization
  createMemorization: (payload: {
    role?: string
    planId?: string
    sections?: string[]
    projectIds?: string[]
    experienceIds?: string[]
    total?: number
    newCount?: number
    reviewLimit?: number
    practicalRatio?: number
  }) => req<InterviewOverview>('/api/interview/memorizations', 'POST', payload),
  createJDMemorization: (payload: {
    jdId?: string
    company?: string
    role?: string
    jobDescription: string
    sections: string[]
    projectIds: string[]
    experienceIds: string[]
    maxTotal: number
  }) => req<InterviewOverview>('/api/interview/memorizations/jd', 'POST', payload),
  buildJDExternalPrompt: (payload: {
    jdId?: string
    company?: string
    role?: string
    jobDescription: string
    sections: string[]
    projectIds: string[]
    experienceIds: string[]
    maxTotal: number
  }) =>
    req<{ prompt: string; candidateCount: number; totalEligibleCount: number; charCount: number }>(
      '/api/interview/memorizations/jd/prompt',
      'POST',
      payload,
    ),
  importJDExternalMemorization: (payload: {
    rawResponse: string
    jdId?: string
    company?: string
    role?: string
    jobDescription: string
    sections: string[]
    projectIds: string[]
    experienceIds: string[]
    maxTotal: number
  }) => req<InterviewOverview>('/api/interview/memorizations/jd/import', 'POST', payload),
  createCustomMemorization: (payload: {
    generationMode?: 'select' | 'generate'
    title?: string
    jdId?: string
    company?: string
    role?: string
    jobDescription?: string
    requirement?: string
    candidatePool?: 'all' | 'memorization' | 'starred' | 'none'
    sections: string[]
    projectIds: string[]
    experienceIds: string[]
    maxTotal: number
  }) => req<InterviewOverview>('/api/interview/memorizations/custom', 'POST', payload),
  buildCustomExternalPrompt: (payload: {
    generationMode?: 'select' | 'generate'
    title?: string
    jdId?: string
    company?: string
    role?: string
    jobDescription?: string
    requirement?: string
    candidatePool?: 'all' | 'memorization' | 'starred' | 'none'
    sections: string[]
    projectIds: string[]
    experienceIds: string[]
    maxTotal: number
  }) =>
    req<{ prompt: string; candidateCount: number; totalEligibleCount: number; charCount: number; matchedCount?: number }>(
      '/api/interview/memorizations/custom/prompt',
      'POST',
      payload,
    ),
  importCustomExternalMemorization: (payload: {
    rawResponse: string
    generationMode?: 'select' | 'generate'
    title?: string
    jdId?: string
    company?: string
    role?: string
    jobDescription?: string
    requirement?: string
    candidatePool?: 'all' | 'memorization' | 'starred' | 'none'
    sections: string[]
    projectIds: string[]
    experienceIds: string[]
    maxTotal: number
  }) => req<InterviewOverview>('/api/interview/memorizations/custom/import', 'POST', payload),
  deleteMemorization: (id: string) =>
    req<InterviewOverview>(`/api/interview/memorizations/${encodeURIComponent(id)}`, 'DELETE'),

  // Free AI & External Receipt
  buildFreePrompt: (payload: FreePromptInput) =>
    req<{ prompt: string; charCount: number; resumeTitle: string; topicsSummary: string }>(
      '/api/interview/free/prompt',
      'POST',
      payload,
    ),
  createFreeSession: (payload: FreePromptInput) =>
    req<InterviewOverview>('/api/interview/free/sessions', 'POST', payload),
  finishFreeSession: (id: string) =>
    req<InterviewOverview>(`/api/interview/free/sessions/${encodeURIComponent(id)}/finish`, 'POST'),
  setFreeQuestionMastered: (id: string, questionId: string, mastered: boolean) =>
    req<InterviewOverview>(`/api/interview/free/sessions/${encodeURIComponent(id)}/mastered`, 'POST', {
      questionId,
      mastered,
    }),
  deleteFreeSession: (id: string) =>
    req<InterviewOverview>(`/api/interview/free/sessions/${encodeURIComponent(id)}`, 'DELETE'),

  previewExternalReceipt: (rawText: string) =>
    req<{ parsed: ParsedReceipt }>('/api/interview/external/preview-receipt', 'POST', { rawText }),
  importExternalReceipt: (payload: {
    providerName: string
    company: string
    role: string
    roundTitle: string
    questionCount: number
    topicsSummary: string
    resumeTitle?: string
    jobDescriptionId?: string
    jobDescription?: string
    previousSessionId?: string
    rawText: string
  }) => req<InterviewOverview>('/api/interview/external/import-receipt', 'POST', payload),

  // Native Fetch SSE Streamer for Free AI Interview
  streamFreeSession: async (
    id: string,
    payload: { message?: string; messageId?: string; markFinishedAfterReply?: boolean },
    callbacks: {
      onDelta: (delta: string) => void
      onDone: (session: FreeSession) => void
      onError: (msg: string) => void
    },
    signal?: AbortSignal,
  ) => {
    const res = await fetch(`/api/interview/free/sessions/${encodeURIComponent(id)}/stream`, {
      method: 'POST',
      credentials: 'same-origin',
      headers: { ...tzHeader(), 'Content-Type': 'application/json' },
      body: JSON.stringify(payload),
      signal,
    })
    if (!res.ok) {
      const data = await res.json().catch(() => ({}))
      callbacks.onError(data.error || `HTTP ${res.status}`)
      return
    }
    const reader = res.body?.getReader()
    if (!reader) {
      callbacks.onError('浏览器不支持流式读取')
      return
    }
    const decoder = new TextDecoder()
    let buf = ''
    let currentEvent = 'message'

    while (true) {
      const { value, done } = await reader.read()
      if (done) break
      buf += decoder.decode(value, { stream: true })
      const lines = buf.split('\n')
      buf = lines.pop() ?? ''
      for (const rawLine of lines) {
        const line = rawLine.trim()
        if (!line) {
          currentEvent = 'message'
          continue
        }
        if (line.startsWith('event:')) {
          currentEvent = line.slice(6).trim()
        } else if (line.startsWith('data:')) {
          const dataStr = line.slice(5).trim()
          try {
            const parsed = JSON.parse(dataStr)
            if (currentEvent === 'delta' && typeof parsed.delta === 'string') {
              callbacks.onDelta(parsed.delta)
            } else if (currentEvent === 'done' && parsed.session) {
              if (typeof parsed.revision === 'string') recordKnownRevision(parsed.revision)
              callbacks.onDone(parsed.session as FreeSession)
            } else if (currentEvent === 'error') {
              callbacks.onError(parsed.error || '流式生成失败')
            }
          } catch {
            // ignore malformed heartbeat
          }
        }
      }
    }
  },
}
