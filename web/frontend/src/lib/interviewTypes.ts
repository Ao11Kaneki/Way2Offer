import { queryCompanyQuestions } from './companyCatalog'
import type { BankQuestion, PersonalInterview } from './libraryTypes'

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

export type JobBoardColor =
  | 'blue'
  | 'teal'
  | 'green'
  | 'amber'
  | 'orange'
  | 'red'
  | 'pink'
  | 'purple'
  | 'indigo'
  | 'gray'

export type JobBoardStage = 'planned' | 'applied' | 'in_progress' | 'interview' | 'offer' | 'closed'
export type JobBoardFieldKind = 'text' | 'note' | 'select' | 'multi_select' | 'date' | 'number' | 'url'

export interface JobBoardOption {
  id: string
  label: string
  color: string
  stage?: string
}

export interface JobBoardSheet {
  id: string
  name: string
  color: string
  defaultJobType?: string
  defaults?: Record<string, string>
}

export interface JobBoardField {
  id: string
  name: string
  kind: JobBoardFieldKind
  sheetId?: string
  defaultValue?: string
  options?: JobBoardOption[]
}

export type TimelineOutcome = '' | 'pending' | 'pass' | 'fail' | 'declined'

export interface JobApplicationTimelineEntry {
  id: string
  date: string
  label: string
  statusId?: string
  outcome?: TimelineOutcome
  note?: string
  personalInterviewId?: string
}

export interface JobApplication {
  id: string
  sheetId: string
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
  createdAt: string
  updatedAt: string
}

export type JobBoardRowDensity = 'compact' | 'normal' | 'tall'

export type JobBoardFilterOp =
  | 'in'
  | 'not_in'
  | 'contains'
  | 'not_contains'
  | 'equals'
  | 'gte'
  | 'lte'
  | 'is_empty'
  | 'is_not_empty'

export interface JobBoardFilter {
  id: string
  column: string
  op: JobBoardFilterOp
  values?: string[]
  value?: string
}

export interface JobBoard {
  schemaVersion: number
  sheets: JobBoardSheet[]
  statusOptions: JobBoardOption[]
  channelOptions: JobBoardOption[]
  locationOptions?: JobBoardOption[]
  jobTypeOptions: JobBoardOption[]
  customFields: JobBoardField[]
  records?: JobApplication[]
  columnLabels?: Record<string, string>
  hiddenColumns?: string[]
  columnWidths?: Record<string, number>
  columnOrder?: string[]
  rowDensity?: JobBoardRowDensity
  sortKey?: string
  sortAscending?: boolean
  filters?: JobBoardFilter[]
  updatedAt?: string
}

export interface JobDescription {
  id: string
  company: string
  role: string
  content: string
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
  disposition: '' | 'answered' | 'known' | 'vague' | 'unknown' | 'skipped'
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
  quiz_day?: string
  status: 'active' | 'finished'
  created_at: string
  finished_at?: string
  role: string
  mode?: string
  plan?: { title: string; items: string[]; reviews: string[] }
  summary?: string
  events: BankSessionEvent[]
}

export function isDailyQuizSession(s: Pick<BankSession, 'mode'> | null | undefined): boolean {
  return s?.mode === 'daily_quiz' || s?.mode === 'daily_quiz_extra'
}

export function isDailyQuizCompleted(s: BankSession | null | undefined): boolean {
  if (!s) return false
  if (!isDailyQuizSession(s)) return s.status === 'finished'
  const main = (s.events ?? []).filter((e) => e.section !== '追问')
  return s.status === 'finished' && main.length > 0 && main.every((e) => Boolean(e.disposition))
}

export function dailyQuizDisplayTitle(s: Pick<BankSession, 'mode' | 'plan' | 'role'>): string {
  if (!isDailyQuizSession(s)) return s.role || '知识库面试'
  if (s.mode === 'daily_quiz_extra') {
    if (s.plan?.title?.includes('薄弱专项')) return '每日小测 · 薄弱专项'
    return '每日小测 · 加练'
  }
  return '每日小测'
}

export function dailyQuizMasteryCounts(s: Pick<BankSession, 'events'>): {
  total: number
  known: number
  vague: number
  unknown: number
} {
  const main = (s.events ?? []).filter((e) => e.section !== '追问')
  let known = 0
  let vague = 0
  let unknown = 0
  for (const ev of main) {
    if (ev.disposition === 'known') known += 1
    else if (ev.disposition === 'vague') vague += 1
    else if (ev.disposition === 'unknown') unknown += 1
    else if (ev.disposition === 'answered') {
      if (typeof ev.score === 'number') {
        if (ev.score >= 80) known += 1
        else if (ev.score >= 60) vague += 1
        else unknown += 1
      } else {
        known += 1
      }
    }
  }
  return { total: main.length, known, vague, unknown }
}

export function dailyQuizMasterySummary(s: Pick<BankSession, 'events'>): string {
  const c = dailyQuizMasteryCounts(s)
  return `${c.total} 题 · 熟练 ${c.known} / 模糊 ${c.vague} / 不会 ${c.unknown}`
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
  previousSessionID?: string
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
  jobBoard?: JobBoard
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
  savedApplicationId?: string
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
    .replace(/^\s*(?:\d+\.\s*)?(?:\*\*)?导入回执[^\n]*\n*\s*$/gm, '')
    .trim()
}

export function stripStreamingReceipt(md: string): { text: string; generatingReceipt: boolean } {
  const closed = stripReceiptFence(md)
  const openMatch = closed.match(/(?:\n[^\n]*导入回执[^\n]*\s*)?```\s*way2offer-receipt[\s\S]*$/i)
  if (!openMatch || openMatch.index === undefined) {
    return { text: closed, generatingReceipt: false }
  }
  return {
    text: closed.slice(0, openMatch.index).trim(),
    generatingReceipt: true,
  }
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

export function nextRoundKey(roundTitle: string): 'secondRound' | 'thirdRound' | 'pressure' {
  if (roundTitle.includes('一面')) return 'secondRound'
  if (roundTitle.includes('二面')) return 'thirdRound'
  if (roundTitle.includes('三面')) return 'pressure'
  return 'secondRound'
}

export function nextRoundButtonTitle(roundTitle: string): string {
  const map = { secondRound: '技术二面', thirdRound: '技术三面', pressure: '压力深挖' } as const
  return `进入${map[nextRoundKey(roundTitle)]}`
}

export function recommendedTopicsForRound(roundKey: string): string[] {
  if (roundKey === 'secondRound') return ['project', 'systemDesign', 'fundamentals']
  if (roundKey === 'thirdRound') return ['project', 'systemDesign']
  if (roundKey === 'pressure') return ['project', 'fundamentals', 'systemDesign']
  return ['project', 'fundamentals']
}

export function previousFreeSessionChain(sessions: FreeSession[], startId: string, maxDepth = 2): FreeSession[] {
  const byId = new Map(sessions.map((s) => [s.id, s]))
  const rev: FreeSession[] = []
  const visited = new Set<string>()
  let cur: string | undefined = startId.trim()
  while (cur && rev.length < maxDepth && !visited.has(cur)) {
    const s = byId.get(cur)
    if (!s) break
    visited.add(cur)
    rev.push(s)
    cur = s.previousSessionID?.trim()
  }
  return rev.reverse()
}

export function extractAskedTitles(chain: FreeSession[]): string[] {
  const out: string[] = []
  for (const s of chain) {
    const qs = s.resultSummary?.questions ?? []
    if (qs.length > 0) {
      for (const q of qs) {
        if (q.title?.trim()) out.push(q.title.trim())
        if (q.askedQuestion?.trim()) out.push(q.askedQuestion.trim())
      }
      continue
    }
    for (const m of s.messages ?? []) {
      if (m.role !== 'assistant') continue
      const lines = m.content.split(/\r?\n/).map((l) => l.trim()).filter(Boolean)
      if (lines[0]?.startsWith('[第') && !lines[0].includes('追问')) {
        out.push((lines[1] || lines[0]).slice(0, 90))
      }
    }
  }
  return out
}

function normalizeHintKey(raw: string): string {
  return raw.toLowerCase().replace(/[^a-z0-9\u4e00-\u9fff]+/g, '')
}

export function buildCompanyHintsText(
  company: string,
  questions: BankQuestion[],
  personalInterviews: PersonalInterview[] = [],
  excludeTitles: string[] = [],
  maxItems = 15,
): { text: string; questionCount: number; sourceCount: number; includedCount: number; displayName: string } {
  const trimmed = company.trim()
  if (!trimmed) return { text: '', questionCount: 0, sourceCount: 0, includedCount: 0, displayName: '' }
  const res = queryCompanyQuestions(trimmed, questions, personalInterviews)
  if (!res || res.matches.length === 0) {
    return { text: '', questionCount: 0, sourceCount: 0, includedCount: 0, displayName: '' }
  }
  const exKeys = excludeTitles.map(normalizeHintKey).filter((k) => k.length >= 4)
  const filtered = res.matches.filter((m) => {
    const key = normalizeHintKey(m.question.title)
    if (!key) return false
    return !exKeys.some((ex) => ex === key || (key.length >= 4 && (ex.includes(key) || key.includes(ex))))
  })
  const picked = filtered.slice(0, maxItems)
  const text = picked
    .map((m) => `- [${m.question.topic || '未分类'}] ${m.question.title}（${res.resolution.displayName}面经出现 ${m.companySeenCount} 次）`)
    .join('\n')
  return {
    text,
    questionCount: res.matches.length,
    sourceCount: res.uniqueSourceCount,
    includedCount: picked.length,
    displayName: res.resolution.displayName,
  }
}

export function interviewAttentionCount(overview: Pick<InterviewOverview, 'due' | 'weak'> | null | undefined): number {
  if (!overview) return 0
  const dueIds = new Set(overview.due.map((d) => d.questionID))
  const extraWeak = overview.weak.filter((w) => w.source !== 'bank' || !dueIds.has(w.id)).length
  return overview.due.length + extraWeak
}
