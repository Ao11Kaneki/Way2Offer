import { ApiError } from '@/lib/api'
import type { BankSession } from '@/lib/interviewTypes'
import type { DailyQuizSpec, WorkspaceSnapshot } from '@/lib/quotaTypes'
import { recordKnownRevision } from '@/lib/syncEvents'

export interface DailyQuizSectionMastery {
  section: string
  total: number
  mastered: number
  learning: number
  attention: number
  unseen: number
}

export interface DailyQuizDayStat {
  day: string
  answered: number
  known: number
  vague: number
  unknown: number
  masteryRate: number
}

export interface DailyQuizWeakTopic {
  section: string
  topic: string
  weakCount: number
  totalCount: number
  questionIds: string[]
}

export interface DailyQuizAnalytics {
  usingMemorizationBank: boolean
  availableBySection: Record<string, number>
  streakDays: number
  totalQuizDays: number
  totalAnswered: number
  sections: DailyQuizSectionMastery[]
  recentDays: DailyQuizDayStat[]
  weakTopics: DailyQuizWeakTopic[]
}

export interface DailyQuizOverview {
  dayKey: string
  defaultSpec: DailyQuizSpec
  spec: DailyQuizSpec
  enabled: boolean
  configured: boolean
  taskId: string
  todaySession?: BankSession | null
  extraSessions: BankSession[]
  todayCountsBySection: Record<string, number>
  analytics: DailyQuizAnalytics
  projects: Array<{ id: string; name: string }>
  experiences: Array<{ id: string; name: string }>
  algorithmDescriptions: Record<string, string>
}

export interface DailyQuizMutationResponse {
  workspace: WorkspaceSnapshot
  dailyQuiz: DailyQuizOverview
  session?: BankSession
  revision?: string
}

async function reqQuiz<T extends { revision?: string }>(path: string, method: string, body?: unknown): Promise<T> {
  let tz = ''
  try {
    tz = Intl.DateTimeFormat().resolvedOptions().timeZone || ''
  } catch {
    tz = ''
  }
  const res = await fetch(path, {
    method,
    credentials: 'same-origin',
    headers: { 'Content-Type': 'application/json', ...(tz ? { 'X-Client-TZ': tz } : {}) },
    ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
  })
  const text = await res.text()
  const data = text ? JSON.parse(text) : {}
  if (!res.ok) throw new ApiError(res.status, data.error || `HTTP ${res.status}`)
  recordKnownRevision(data.revision)
  return data as T
}

export const dailyQuizApi = {
  getOverview: () => reqQuiz<DailyQuizMutationResponse>('/api/daily-quiz/overview', 'GET'),
  updateConfig: (payload: {
    enabled: boolean
    completionRequired: boolean
    spec: DailyQuizSpec
    categoryId?: string | null
    phaseIds?: string[]
    regenerateToday?: boolean
  }) => reqQuiz<DailyQuizMutationResponse>('/api/daily-quiz/config', 'PUT', payload),
  startQuiz: (payload?: { extra?: boolean; questionIds?: string[]; title?: string }) =>
    reqQuiz<DailyQuizMutationResponse>('/api/daily-quiz/start', 'POST', payload ?? {}),
  answerQuestion: (
    sessionId: string,
    payload: {
      eventId: string
      disposition: 'known' | 'vague' | 'unknown' | 'answered' | 'skipped'
      answerText?: string
      gradeWithAI?: boolean
    },
  ) => reqQuiz<DailyQuizMutationResponse>(`/api/daily-quiz/sessions/${sessionId}/answer`, 'POST', payload),
}
