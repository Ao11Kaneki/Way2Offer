import type { BankQuestion } from './libraryTypes'

export type APIProtocol = 'responses' | 'chatCompletions' | 'anthropicMessages'

export interface AIProviderPreset {
  id: string
  title: string
  defaultProtocol: APIProtocol
  defaultEndpoint: string
  defaultModel: string
}

export interface AIProfile {
  id: string
  name: string
  endpoint: string
  model: string
  apiProtocol: APIProtocol
  useFullURL: boolean
  cachedModels: string[]
  hasApiKey: boolean
  maskedKey?: string
}

export interface AIProfilesResponse {
  presets: AIProviderPreset[]
  profiles: AIProfile[]
  activeID: string
}

export interface JobDescription {
  id: string
  company: string
  role: string
  content: string
  createdAt: string
  updatedAt: string
}

export interface InterviewPlan {
  id: string
  title: string
  items: string[]
  reviews: string[]
}

export interface BankSessionEvent {
  event_id: string
  question_id?: string
  parent_question_id?: string
  title: string
  section: string
  topic?: string
  project_id?: string
  asked_at?: string
  reference_snapshot?: BankQuestion
  reference_answer?: string
  disposition: '' | 'answered' | 'known' | 'unknown' | 'skipped'
  answer_text?: string
  assessed_at?: string
  grading_source?: string
  score?: number
  feedback?: string
  missed?: string[]
  improved?: string
  graded_at?: string
  grading_rubric?: string
  grading_model?: string
}

export interface BankSession {
  record_version?: number
  session_id: string
  study_day?: number
  status: 'active' | 'finished'
  created_at: string
  finished_at?: string
  role: string
  mode?: string
  plan?: { title: string; items: string[]; reviews: string[] }
  summary?: string
  events: BankSessionEvent[]
}

export interface JDQuestionMatch {
  score: number
  requirement?: string
  reason: string
}

export interface MemorizationList {
  record_version?: number
  memorization_id: string
  source_mode?: string
  title?: string
  jd_id?: string
  jd_title?: string
  jd_summary?: string
  jd_requirements?: string[]
  jd_gaps?: string[]
  jd_matches?: Record<string, JDQuestionMatch>
  max_total?: number
  candidate_count?: number
  projects?: string[]
  experiences?: string[]
  sections?: string[]
  review_limit?: number
  plan_id?: string
  fresh?: number
  ratio?: number
  day: string
  created_at: string
  role: string
  total: number
  reviews: string[]
  questions: BankQuestion[]
}

export interface FreeTurn {
  id: string
  role: 'assistant' | 'user'
  content: string
  createdAt: string
}

export interface FreeFollowUpAnswer {
  question: string
  answer: string
}

export interface FreeQuestionReview {
  id: string
  title: string
  topic?: string
  score?: number
  askedQuestion?: string
  followUps?: string[]
  followUpAnswers?: FreeFollowUpAnswer[]
  coveredPoints?: string[]
  answerSummary?: string
  feedback?: string
  missed?: string[]
  referenceAnswer?: string
  improved?: string
  mastered?: boolean
}

export interface FreeWeakNote {
  id: string
  question: string
  keyPoints: string
}

export interface FreeResultSummary {
  overallScore?: number
  jdMatchScore?: number
  hireRecommendation?: string
  summary?: string
  jdMatchedHighlights?: string[]
  jdGapItems?: string[]
  questions?: FreeQuestionReview[]
  weakNotes?: FreeWeakNote[]
}

export interface FreeSession {
  id: string
  createdAt: string
  finishedAt?: string
  role: string
  roundTitle: string
  questionCount: number
  topicsSummary: string
  resumeTitle?: string
  profileID: string
  providerName: string
  modelName: string
  systemPrompt: string
  messages: FreeTurn[]
  active: boolean
  companyName?: string
  jobDescriptionID?: string
  jobDescription?: string
  resultSummary?: FreeResultSummary
  source?: 'inApp' | 'externalReceipt'
}

export interface DueItem {
  questionID: string
  displayID: string
  title: string
  section: string
  topic: string
  dueDate: string
  lastScore: number
  attempts: number
  average: number
}

export interface WeakItem {
  source: 'bank' | 'free' | 'external'
  id: string
  displayID?: string
  sessionID?: string
  sessionTitle?: string
  sessionDate?: string
  title: string
  section?: string
  topic?: string
  score: number
  attempts?: number
  freeReview?: FreeQuestionReview
}

export interface SectionProgress {
  section: string
  practiced: number
  total: number
}

export interface InterviewOverview {
  config: {
    default_role?: string
    questions_per_session?: number
    pass_score?: number
    [k: string]: unknown
  }
  plans: InterviewPlan[]
  sessions: BankSession[]
  memorizations: MemorizationList[]
  freeSessions: FreeSession[]
  jobDescriptions: JobDescription[]
  due: DueItem[]
  weak: WeakItem[]
  progress: {
    usingMemorizationBank: boolean
    practiced: number
    total: number
    sections: SectionProgress[]
  }
  sessionId?: string
  session?: BankSession
  memorizationId?: string
  freeSession?: FreeSession
  importedSessionId?: string
  savedJdId?: string
}

export interface ParsedReceipt {
  format: 'way2offerReceipt' | 'json' | 'markdownReport' | 'rawTranscript'
  company: string
  role: string
  round: string
  questionCount: number
  cleanMarkdown: string
  summary: FreeResultSummary
}

export function bankSessionAverage(sess: BankSession): number | null {
  const scores = (sess.events ?? [])
    .filter((e) => (e.disposition === 'answered' || e.disposition === 'unknown') && typeof e.score === 'number')
    .map((e) => e.score as number)
  if (scores.length === 0) return null
  return Math.round((scores.reduce((a, b) => a + b, 0) / scores.length) * 10) / 10
}

export function stripReceiptFence(md: string): string {
  return md
    .replace(/(?:\n#{1,4}\s*[^\n]*导入回执[^\n]*\s*)?```\s*way2offer-receipt[\s\S]*?```\s*/gi, '\n')
    .trim()
}

export function extractProgressTag(messages: FreeTurn[]): string | null {
  for (let i = messages.length - 1; i >= 0; i--) {
    if (messages[i].role !== 'assistant') continue
    const firstLine = messages[i].content.trim().split(/\r?\n/)[0] ?? ''
    const m = firstLine.match(/\[[^\]]*第[^\]]*\]/)
    if (m) return m[0]
  }
  return null
}

export function jdDisplayTitle(jd: JobDescription): string {
  return jd.company?.trim() ? `${jd.company.trim()} · ${jd.role.trim()}` : jd.role.trim()
}
