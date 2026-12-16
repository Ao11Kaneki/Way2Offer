export interface AlgorithmSolution {
  id: string
  name: string
  note?: string
  code: string
  acm_code?: string
}

export interface QuestionFollowup {
  q: string
  a: string
}

export interface BankQuestion {
  id: string
  title: string
  section: '实习/正职' | '项目' | '八股' | '算法' | string
  project_id?: string | null
  experience_id?: string | null
  topic?: string
  answer?: string
  memorization_answer?: string
  answer_optimized?: boolean
  answer_optimized_at?: string
  status?: string
  algorithm_set?: string
  codetop_rank?: number
  hot100_rank?: number
  hot100_group?: string
  leetcode_id?: string
  difficulty?: string
  slug?: string
  external_url?: string
  solutions?: AlgorithmSolution[]
  key_points?: string[]
  boundaries?: string[]
  aliases?: string[]
  related_ids?: string[]
  seen_in?: string[]
  personal_seen_in?: string[]
  priority?: string
  display_number?: number
  interview_rank?: number
  followups?: Array<string | QuestionFollowup>
  [key: string]: unknown
}

export interface BankProject {
  id: string
  name: string
  prefix?: string
  tech_stack?: string[] | string
  source_root?: string
  [key: string]: unknown
}

export interface BankExperience {
  id: string
  name: string
  kind?: 'internship' | 'full_time' | string
  company?: string
  team?: string
  role?: string
  period?: string
  prefix?: string
  tech_stack?: string[] | string
  workspace_root?: string
  [key: string]: unknown
}

export interface PersonalInterviewItem {
  id?: string
  raw_question: string
  question_id?: string
  linked_question_ids?: string[]
  project_ids?: string[]
  experience_ids?: string[]
  note?: string
}

export function personalItemLinkedIds(item: PersonalInterviewItem): string[] {
  const out: string[] = []
  for (const id of item.linked_question_ids ?? []) {
    if (id && !out.includes(id)) out.push(id)
  }
  if (item.question_id && !out.includes(item.question_id)) {
    out.unshift(item.question_id)
  }
  return out
}

export interface PersonalInterview {
  id: string
  source_name?: string
  name?: string
  company?: string
  role?: string
  round?: string
  date?: string
  interview_date?: string
  result?: string
  project_ids?: string[]
  experience_ids?: string[]
  project_review_status?: 'pending' | 'confirmed'
  notes?: string
  raw_text?: string
  created_at?: string
  items?: PersonalInterviewItem[]
}

export interface BankData {
  schema_version?: number
  projects: BankProject[]
  experiences: BankExperience[]
  topic_catalog: Record<string, string[]>
  memorization_bank_ids: string[]
  codetop_top_n?: number
  codetop_seeded_version?: number
  hot100_enabled?: boolean
  group_order: string[]
  question_order: Record<string, string[]>
  questions: BankQuestion[]
  interviews?: unknown[]
  personal_interviews: PersonalInterview[]
}

export interface BankGroup {
  id: string
  section: string
  title: string
}

export interface ProjectDoc {
  id: string
  project_id: string
  title: string
  mode: 'copied' | 'linked' | string
  source_path?: string | null
  stored_file?: string | null
  added_at: string
}

export interface ExperienceDoc {
  id: string
  experience_id: string
  title: string
  mode: 'copied' | 'linked' | string
  source_path?: string | null
  stored_file?: string | null
  added_at: string
}

export interface ResumeItem {
  id: string
  title: string
  stored_file: string
  file_extension: string
  added_at: string
}

export interface CodeTopCompany {
  id: number
  name: string
}

export interface CodeTopEntry {
  codetop_rank: number
  leetcode_id: string
  title: string
  difficulty: string
  topic: string
  slug?: string
  external_url?: string
  frequency?: number
}

export interface CodeTopCatalog {
  version: number
  source: string
  updated_at: string
  company_id?: number
  company_name?: string
  total_count?: number
  questions: CodeTopEntry[]
}

export interface CatalogMeta {
  source: string
  updatedAt: string
  totalCount: number
}

export interface LibrarySnapshot {
  bank: BankData
  groups: BankGroup[]
  projectDocs: ProjectDoc[]
  experienceDocs: ExperienceDoc[]
  resumes: ResumeItem[]
  codetopCompanies: CodeTopCompany[]
  codetopMeta: CatalogMeta
  hot100Meta: CatalogMeta
  docFiles?: Record<string, { path: string; available: boolean }>
  projectDocsLinkQuestions?: boolean
  experienceDocsLinkQuestions?: boolean
  libraryDir: string
  createdId?: string
  createdDocId?: string
  createdResumeId?: string
  savedId?: string
}

export interface DuplicateMatch {
  id: string
  displayID: string
  title: string
  section: string
  exact: boolean
  score: number
}

export interface QuickNote {
  id: string
  title: string
  content: string
  dayKey: string
  createdAt: string
  updatedAt: string
}

// --- Domain display & sorting helpers matching macOS InterviewModels.swift & InterviewBankCatalog.swift ---

export function questionDisplayID(q: BankQuestion): string {
  if ((q.section === '项目' || q.section === '实习/正职') && q.display_number && q.display_number > 0) {
    const idx = q.id.lastIndexOf('-')
    if (idx >= 0) {
      return q.id.slice(0, idx + 1) + String(q.display_number).padStart(3, '0')
    }
  }
  return q.id
}

export function questionSeenCount(q: BankQuestion): number {
  if (q.section === '算法') return 0
  return new Set(q.seen_in ?? []).size
}

export function questionPersonalSeenCount(q: BankQuestion): number {
  if (q.section === '算法') return 0
  return new Set(q.personal_seen_in ?? []).size
}

export function questionFrequencyLabel(q: BankQuestion): string {
  if (q.section === '算法') return ''
  const seen = questionSeenCount(q)
  const pseen = questionPersonalSeenCount(q)
  if (seen === 0) return pseen > 0 ? `个人面经 ${pseen} 次` : '待累计面经'
  if (pseen > 0) return `面经 ${seen} 次（含个人 ${pseen} 次）`
  return `面经 ${seen} 次`
}

export function questionLeetCodeURL(q: BankQuestion): string {
  if (q.external_url?.trim()) return q.external_url.trim()
  if (q.slug?.trim()) return `https://leetcode.cn/problems/${q.slug.trim()}/`
  return ''
}

export function questionLeetCodeSlug(q: BankQuestion): string {
  if (q.slug?.trim()) return q.slug.trim()
  const ext = q.external_url?.trim() ?? ''
  const m = ext.match(/leetcode\.(?:cn|com)\/problems\/([^/?#]+)/i)
  return m?.[1] ?? ''
}

export function questionFollowups(q: BankQuestion): QuestionFollowup[] {
  return (q.followups ?? [])
    .map((f) => (typeof f === 'string' ? { q: f, a: '' } : { q: f.q ?? '', a: f.a ?? '' }))
    .filter((f) => f.q.trim().length > 0)
}

export function topicFamilyFor(topic: string, catalog: Record<string, string[]>): string {
  const trimmed = (topic ?? '').trim()
  if (!trimmed) return '其他'
  const primary = trimmed.split('/')[0]?.trim().toLowerCase() ?? ''
  for (const [fam, subs] of Object.entries(catalog)) {
    if (fam.trim().toLowerCase() === primary) return fam
    if (subs.some((s) => s.trim().toLowerCase() === primary)) return fam
  }
  return '其他'
}

export function groupIDOfQuestion(q: BankQuestion, catalog: Record<string, string[]>): string {
  if (q.section === '实习/正职') return `experience:${q.experience_id ?? ''}`
  if (q.section === '项目') return `project:${q.project_id ?? ''}`
  if (q.section === '八股') return `八股:${topicFamilyFor(q.topic ?? '未分类', catalog)}`
  return `${q.section}:${q.section}`
}

export function rankQuestions(questions: BankQuestion[], customOrder: string[] = []): BankQuestion[] {
  const stdCmp = (a: string, b: string) => a.localeCompare(b, undefined, { numeric: true })
  const sorted = [...questions].sort((a, b) => {
    const aAlg = a.section === '算法'
    const bAlg = b.section === '算法'
    if (aAlg && bAlg) {
      const ca = a.codetop_rank ?? Number.MAX_SAFE_INTEGER
      const cb = b.codetop_rank ?? Number.MAX_SAFE_INTEGER
      if (ca !== cb) return ca - cb
      const ha = a.hot100_rank ?? Number.MAX_SAFE_INTEGER
      const hb = b.hot100_rank ?? Number.MAX_SAFE_INTEGER
      return ha !== hb ? ha - hb : stdCmp(a.id, b.id)
    }
    const pa = questionPersonalSeenCount(a)
    const pb = questionPersonalSeenCount(b)
    if (pa !== pb) return pb - pa
    const sa = questionSeenCount(a)
    const sb = questionSeenCount(b)
    if (sa !== sb) return sb - sa
    if ((a.section === '项目' || a.section === '实习/正职') && a.section === b.section) {
      const na = a.display_number ?? a.interview_rank ?? Number.MAX_SAFE_INTEGER
      const nb = b.display_number ?? b.interview_rank ?? Number.MAX_SAFE_INTEGER
      if (na !== nb) return na - nb
    }
    return stdCmp(a.id, b.id)
  })
  if (customOrder.length === 0) return sorted
  const byId = new Map(sorted.map((q) => [q.id, q]))
  const placed = new Set<string>()
  const out: BankQuestion[] = []
  for (const id of customOrder) {
    const q = byId.get(id)
    if (q && !placed.has(id)) {
      placed.add(id)
      out.push(q)
    }
  }
  for (const q of sorted) {
    if (!placed.has(q.id)) out.push(q)
  }
  return out
}

export function matchesQuestionSearch(q: BankQuestion, query: string): boolean {
  const needle = query.trim().toLowerCase()
  if (!needle) return true
  const hay = [
    q.id,
    questionDisplayID(q),
    q.title,
    q.topic ?? '',
    q.algorithm_set ?? '',
    q.codetop_rank ? `codetop #${q.codetop_rank}` : '',
    q.hot100_rank ? `hot 100 #${q.hot100_rank}` : '',
    q.hot100_group ?? '',
    q.leetcode_id ? `lc ${q.leetcode_id}` : '',
    q.difficulty ?? '',
    q.answer ?? '',
    q.memorization_answer ?? '',
    ...(q.aliases ?? []),
    ...questionFollowups(q).flatMap((f) => [f.q, f.a]),
    ...(q.solutions ?? []).flatMap((s) => [s.name, s.note ?? '']),
  ]
  return hay.some((s) => s.toLowerCase().includes(needle))
}

export function personalInterviewTitle(pi: PersonalInterview): string {
  const parts = [pi.company?.trim(), pi.round?.trim()].filter(Boolean)
  if (parts.length > 0) return parts.join(' · ')
  return pi.source_name?.trim() || pi.name?.trim() || '未命名面经'
}

export function personalInterviewDate(pi: PersonalInterview): string {
  return (pi.date ?? pi.interview_date ?? '').trim()
}

export function quickNoteDisplayTitle(note: QuickNote): string {
  const t = note.title.trim()
  if (t) return t
  const firstLine = note.content
    .trim()
    .split(/\r?\n/)
    .find((l) => l.trim().length > 0)
    ?.trim()
  if (firstLine) return firstLine.slice(0, 36)
  return '无标题便签'
}

export function quickNotePreview(note: QuickNote): string {
  const flat = note.content.trim().replace(/\s+/g, ' ')
  return flat ? flat.slice(0, 100) : '暂无内容'
}
