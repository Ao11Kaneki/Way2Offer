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
  seen_in?: string[]
  personal_seen_in?: string[]
}

export interface PracticeLink {
  kind: 'project' | 'experience'
  entity_id?: string
  entity_name?: string
  content: string
  oral_hook?: string
  question_ids?: string[]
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
  linked_project_ids?: string[] | null
  linked_experience_ids?: string[] | null
  practice_links?: PracticeLink[] | null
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

export interface PersonalInterviewFollowup {
  q: string
  a?: string
}

export interface PersonalInterviewItem {
  id?: string
  raw_question: string
  followups?: Array<string | PersonalInterviewFollowup>
  question_id?: string
  linked_question_ids?: string[]
  linked_followups?: Array<{ question_id: string; q: string }>
  project_ids?: string[]
  experience_ids?: string[]
  covered_points?: string[]
  missed?: string[]
  note?: string
}

const NON_TECH_PERSONAL_MARKERS = [
  '自我介绍', '自我的介绍', '基本情况', '实习安排', '实习时长', '实习时间',
  '到岗时间', '到岗情况', '开始实习', '过往实习', '实习经历', '毕业时间',
  '专业课', '基础课程', '职业规划', '求职意向', '期望薪资', '反问',
  '优缺点', '有什么优点', '有什么缺点', '需求来源', '真实客户需求',
  '出于什么目的', '自己做的吗', '别的项目', '兴趣驱动', '实验室项目还是自己开发',
  '往计算机', '更加擅长',
]

export function isNonTechnicalPersonalItem(item: PersonalInterviewItem): boolean {
  const text = (item.raw_question ?? '').trim()
  if (!text) return false
  return NON_TECH_PERSONAL_MARKERS.some((m) => text.includes(m))
}

export function personalItemFollowups(item: PersonalInterviewItem): PersonalInterviewFollowup[] {
  const out: PersonalInterviewFollowup[] = []
  for (const entry of item.followups ?? []) {
    if (typeof entry === 'string') {
      const q = entry.trim()
      if (q) out.push({ q })
    } else if (entry && typeof entry.q === 'string') {
      const q = entry.q.trim()
      const a = typeof entry.a === 'string' ? entry.a.trim() : ''
      if (q) out.push(a ? { q, a } : { q })
    }
  }
  return out
}

export function personalItemFollowupsEditable(item: PersonalInterviewItem): PersonalInterviewFollowup[] {
  return (item.followups ?? []).map((entry) =>
    typeof entry === 'string' ? { q: entry, a: '' } : { q: entry?.q ?? '', a: entry?.a ?? '' },
  )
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

export const DEFAULT_PERSONAL_CATEGORIES = ['日常实习', '暑期实习', '秋招', '春招', '社招']

export function resolvedPersonalCategories(bank?: BankData): string[] {
  const out: string[] = []
  const base =
    bank && Array.isArray(bank.personal_interview_categories)
      ? bank.personal_interview_categories
      : DEFAULT_PERSONAL_CATEGORIES
  for (const raw of base) {
    const clean = (raw ?? '').trim()
    if (clean && !out.includes(clean)) out.push(clean)
  }
  for (const iv of bank?.personal_interviews ?? []) {
    const clean = (iv.category ?? '').trim()
    if (clean && !out.includes(clean)) out.push(clean)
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
  category?: string
  result?: string
  jd_id?: string
  previous_interview_id?: string
  project_ids?: string[]
  experience_ids?: string[]
  project_review_status?: 'pending' | 'confirmed'
  notes?: string
  raw_text?: string
  created_at?: string
  items?: PersonalInterviewItem[]
}

export interface ExternalInterviewSummary {
  id: string
  name: string
  company: string
  role: string
  round: string
  interviewDate: string
  linkedQuestionIds: string[]
  searchText: string
  practiceCount?: number
}

export interface ExternalInterviewDetail extends ExternalInterviewSummary {
  rawFile: string
  rawText: string
}

export interface BankData {
  schema_version?: number
  projects: BankProject[]
  experiences: BankExperience[]
  topic_catalog: Record<string, string[]>
  memorization_bank_ids: string[]
  pinned_question_ids?: string[]
  starred_question_ids?: string[]
  codetop_top_n?: number
  codetop_seeded_version?: number
  hot100_enabled?: boolean
  group_order: string[]
  question_order: Record<string, string[]>
  questions: BankQuestion[]
  interviews?: unknown[]
  personal_interview_categories?: string[]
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
  updated_at?: string
}

export interface ExperienceDoc {
  id: string
  experience_id: string
  title: string
  mode: 'copied' | 'linked' | string
  source_path?: string | null
  stored_file?: string | null
  added_at: string
  updated_at?: string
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
  pinned?: boolean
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

export function followupSeenCount(f: QuestionFollowup): number {
  return new Set((f.seen_in ?? []).filter(Boolean)).size
}

export function followupPersonalSeenCount(f: QuestionFollowup): number {
  return new Set((f.personal_seen_in ?? []).filter(Boolean)).size
}

export function followupFrequencyLabel(f: QuestionFollowup): string {
  const seen = followupSeenCount(f)
  const pSeen = followupPersonalSeenCount(f)
  if (pSeen > 0 && seen > 0) return `面经 ${seen} 次（含个人 ${pSeen} 次）`
  if (pSeen > 0) return `个人面经 ${pSeen} 次`
  if (seen > 0) return `面经 ${seen} 次`
  return ''
}

export function questionRawFollowups(q: BankQuestion): QuestionFollowup[] {
  return (q.followups ?? [])
    .map((f) => {
      if (typeof f === 'string') return { q: f, a: '' }
      const item: QuestionFollowup = { q: f.q ?? '', a: f.a ?? '' }
      if (f.seen_in && f.seen_in.length > 0) item.seen_in = [...f.seen_in]
      if (f.personal_seen_in && f.personal_seen_in.length > 0) item.personal_seen_in = [...f.personal_seen_in]
      return item
    })
    .filter((f) => f.q.trim().length > 0)
}

export function questionFollowups(q: BankQuestion): QuestionFollowup[] {
  return questionRawFollowups(q)
    .map((f, idx) => ({ f, idx }))
    .sort((a, b) => {
      const pDiff = followupPersonalSeenCount(b.f) - followupPersonalSeenCount(a.f)
      if (pDiff !== 0) return pDiff
      const sDiff = followupSeenCount(b.f) - followupSeenCount(a.f)
      if (sDiff !== 0) return sDiff
      return a.idx - b.idx
    })
    .map((entry) => entry.f)
}

export function topicSubcategoryFor(topic: string, catalog: Record<string, string[]>): string {
  const trimmed = (topic ?? '').trim()
  if (!trimmed) return '其他'
  const primary = trimmed.split('/')[0]?.trim() ?? ''
  if (!primary) return '其他'
  const key = primary.toLowerCase()
  for (const subs of Object.values(catalog)) {
    const match = subs.find((s) => s.trim().toLowerCase() === key)
    if (match) return match
  }
  return primary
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

export function reorderSubset(orderedSubset: string[], fullOrder: string[]): string[] {
  const seen = new Set<string>()
  const deduped: string[] = []
  for (const id of orderedSubset) {
    if (!id || seen.has(id)) continue
    seen.add(id)
    deduped.push(id)
  }
  if (deduped.length === 0) return [...fullOrder]
  const out: string[] = []
  let nextIdx = 0
  for (const id of fullOrder) {
    if (seen.has(id)) {
      if (nextIdx < deduped.length) out.push(deduped[nextIdx++])
    } else {
      out.push(id)
    }
  }
  while (nextIdx < deduped.length) out.push(deduped[nextIdx++])
  return out
}

export function applyPinnedOrder(questions: BankQuestion[], pinnedIDs: string[] = []): BankQuestion[] {
  if (pinnedIDs.length === 0 || questions.length <= 1) return questions
  const byId = new Map(questions.map((q) => [q.id, q]))
  const placed = new Set<string>()
  const out: BankQuestion[] = []
  for (const id of pinnedIDs) {
    const q = byId.get(id)
    if (q && !placed.has(id)) {
      placed.add(id)
      out.push(q)
    }
  }
  if (out.length === 0) return questions
  for (const q of questions) {
    if (!placed.has(q.id)) out.push(q)
  }
  return out
}

export function rankQuestions(
  questions: BankQuestion[],
  customOrder: string[] = [],
  pinnedIDs: string[] = [],
): BankQuestion[] {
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
    const sa = Math.max(questionSeenCount(a), pa)
    const sb = Math.max(questionSeenCount(b), pb)
    if (sa !== sb) return sb - sa
    if ((a.section === '项目' || a.section === '实习/正职') && a.section === b.section) {
      const na = a.display_number ?? a.interview_rank ?? Number.MAX_SAFE_INTEGER
      const nb = b.display_number ?? b.interview_rank ?? Number.MAX_SAFE_INTEGER
      if (na !== nb) return na - nb
    }
    return stdCmp(a.id, b.id)
  })
  let customRanked = sorted
  if (customOrder.length > 0) {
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
    customRanked = out
  }
  return applyPinnedOrder(customRanked, pinnedIDs)
}

export function matchesQuestionSearch(q: BankQuestion, query: string): boolean {
  const needle = query.trim().toLowerCase()
  if (!needle) return true
  const check = (s?: string | null) => Boolean(s && s.toLowerCase().includes(needle))
  if (
    check(q.id) ||
    check(questionDisplayID(q)) ||
    check(q.title) ||
    check(q.topic) ||
    check(q.algorithm_set) ||
    check(q.hot100_group) ||
    check(q.difficulty) ||
    (q.codetop_rank != null && `codetop #${q.codetop_rank}`.includes(needle)) ||
    (q.hot100_rank != null && `hot 100 #${q.hot100_rank}`.includes(needle)) ||
    (q.leetcode_id && `lc ${q.leetcode_id}`.toLowerCase().includes(needle))
  ) {
    return true
  }
  if ((q.aliases ?? []).some(check)) return true
  if (check(q.memorization_answer) || check(q.answer)) return true
  for (const f of q.followups ?? []) {
    if (typeof f === 'string') {
      if (check(f)) return true
    } else if (f && (check(f.q) || check(f.a))) {
      return true
    }
  }
  for (const s of q.solutions ?? []) {
    if (check(s.name) || check(s.note)) return true
  }
  for (const pl of q.practice_links ?? []) {
    if (check(pl.entity_name) || check(pl.content) || check(pl.oral_hook) || (pl.question_ids ?? []).some(check)) {
      return true
    }
  }
  return false
}

export function personalInterviewTitle(pi: PersonalInterview): string {
  const parts = [pi.company?.trim(), pi.round?.trim()].filter(Boolean)
  if (parts.length > 0) return parts.join(' · ')
  return pi.source_name?.trim() || pi.name?.trim() || '未命名面经'
}

export function personalInterviewDate(pi: PersonalInterview): string {
  return (pi.date ?? pi.interview_date ?? '').trim()
}

export function personalInterviewSortKey(pi: PersonalInterview): string {
  const d = personalInterviewDate(pi)
  return `${/^\d{4}-\d{2}-\d{2}$/.test(d) ? d : '0000-00-00'}|${pi.created_at ?? ''}|${pi.id}`
}

export function nextPersonalRoundLabel(round?: string): string {
  const r = (round ?? '').trim()
  if (r.includes('一面')) return r.replace('一面', '二面')
  if (r.includes('二面')) return r.replace('二面', '三面')
  if (r.includes('三面') || r.includes('四面')) return 'HR面'
  if (r.includes('初面')) return '复试'
  if (r.includes('笔试')) return '一面'
  return '二面'
}

export function personalInterviewWouldCycle(list: PersonalInterview[], selfId: string, prevId: string): boolean {
  const target = prevId.trim()
  if (!target) return false
  if (target === selfId) return true
  const byId = new Map(list.map((p) => [p.id, p]))
  const visited = new Set([selfId])
  let cursor = target
  while (cursor) {
    if (visited.has(cursor)) return true
    visited.add(cursor)
    const node = byId.get(cursor)
    if (!node) break
    cursor = (node.previous_interview_id ?? '').trim()
  }
  return false
}

export function personalInterviewChain(list: PersonalInterview[], targetId: string): PersonalInterview[] {
  const byId = new Map(list.map((p) => [p.id, p]))
  let root = byId.get(targetId)
  if (!root) return []
  const visitedUp = new Set([root.id])
  while (root.previous_interview_id?.trim()) {
    const parent = byId.get(root.previous_interview_id.trim())
    if (!parent || visitedUp.has(parent.id)) break
    visitedUp.add(parent.id)
    root = parent
  }
  const childrenByParent = new Map<string, PersonalInterview[]>()
  for (const item of list) {
    const pid = (item.previous_interview_id ?? '').trim()
    if (!pid) continue
    const arr = childrenByParent.get(pid) ?? []
    arr.push(item)
    childrenByParent.set(pid, arr)
  }
  for (const arr of childrenByParent.values()) {
    arr.sort((a, b) => personalInterviewSortKey(a).localeCompare(personalInterviewSortKey(b)))
  }
  const ordered: PersonalInterview[] = []
  const visitedDown = new Set<string>()
  const visit = (node: PersonalInterview) => {
    if (visitedDown.has(node.id)) return
    visitedDown.add(node.id)
    ordered.push(node)
    for (const child of childrenByParent.get(node.id) ?? []) {
      visit(child)
    }
  }
  visit(root)
  return ordered
}

export function eligiblePreviousPersonalInterviews(
  list: PersonalInterview[],
  current?: PersonalInterview | null,
): PersonalInterview[] {
  const filtered = current
    ? list.filter((cand) => !personalInterviewWouldCycle(list, current.id, cand.id))
    : [...list]
  return filtered.sort((a, b) => {
    if (current) {
      const aSameJD = Boolean(current.jd_id && a.jd_id === current.jd_id)
      const bSameJD = Boolean(current.jd_id && b.jd_id === current.jd_id)
      if (aSameJD !== bSameJD) return aSameJD ? -1 : 1
      const aSameCo = Boolean(current.company && a.company === current.company)
      const bSameCo = Boolean(current.company && b.company === current.company)
      if (aSameCo !== bSameCo) return aSameCo ? -1 : 1
    }
    return personalInterviewSortKey(b).localeCompare(personalInterviewSortKey(a))
  })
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

const EXT_COMPANY_ALIASES: Record<string, string[]> = {
  字节跳动: ['字节跳动', '字节', 'bytedance', 'tiktok', '抖音'],
  腾讯: ['腾讯', 'tx', 'wxg', 'cdg', 'ieg', 'pcg', 'teg', 'csig'],
  阿里巴巴: ['阿里巴巴', '阿里', '淘宝', '淘天', 'aliyun', '阿里云'],
  'Shopee（虾皮）': ['shopee（虾皮）', '虾皮（shopee）', 'shopee虾皮', '虾皮shopee', 'shopee', '虾皮'],
  蚂蚁集团: ['蚂蚁集团', '蚂蚁'],
  拼多多: ['拼多多', 'pdd'],
}

function extCompanyAliases(company: string): string[] {
  return EXT_COMPANY_ALIASES[company] ?? (company ? [company] : [])
}

function stripExtCompanyPrefix(rawRole: string, company: string): string {
  let s = rawRole.trim()
  if (!s || !company) return s
  const lower = s.toLowerCase()
  for (const alias of extCompanyAliases(company)) {
    if (lower.startsWith(alias.toLowerCase())) {
      s = s.slice(alias.length).replace(/^[\s\-·—–_/|:：]+/, '')
      break
    }
  }
  return s
}

function cleanExtFallbackName(raw: string): string {
  const s = raw
    .trim()
    .replace(/^(?:20\d{2}[-.\s]?\d{2}(?:[-.\s]?\d{2})?|未知日期)\s*/, '')
    .replace(/🆕|新增场次/g, '')
    .replace(/^[\s\-·—–]+|[\s\-·—–]+$/g, '')
  return s || raw
}

export function externalInterviewDisplayTitle(iv: ExternalInterviewSummary): string {
  const comp = iv.company && iv.company !== '未知' ? iv.company : ''
  const rawRole = (iv.role ?? '').trim()
  const cleanedRole = stripExtCompanyPrefix(rawRole, comp)
  const roleIsGeneric = !cleanedRole || cleanedRole === '面经' || cleanedRole === '凉经'
  const roleContainsCompany =
    !!comp && extCompanyAliases(comp).some((a) => rawRole.toLowerCase().includes(a.toLowerCase()))
  const roleHasRound = !!iv.round && rawRole.toLowerCase().includes(iv.round.toLowerCase())

  if (comp) {
    if (!roleIsGeneric) {
      if (roleContainsCompany && cleanedRole === rawRole) {
        return roleHasRound || !iv.round ? cleanedRole : `${cleanedRole} · ${iv.round}`
      }
      const tail = !iv.round || roleHasRound ? cleanedRole : `${cleanedRole} ${iv.round}`
      return `${comp} · ${tail}`
    }
    if (iv.round) return `${comp} · ${iv.round}`
    return comp
  }
  if (!roleIsGeneric) {
    return !iv.round || roleHasRound ? cleanedRole : `${cleanedRole} · ${iv.round}`
  }
  return cleanExtFallbackName(iv.name)
}

export function externalInterviewSubtitle(iv: ExternalInterviewSummary): string {
  const parts: string[] = []
  if (iv.interviewDate && !iv.interviewDate.startsWith('未知')) parts.push(iv.interviewDate)
  const title = externalInterviewDisplayTitle(iv)
  if (iv.round && !title.toLowerCase().includes(iv.round.toLowerCase())) parts.push(iv.round)
  return parts.length > 0 ? parts.join(' · ') : cleanExtFallbackName(iv.name)
}

export function buildExternalInterviewExamScript(
  iv: ExternalInterviewDetail,
): { script: string; suggestedCount: number } {
  const title = externalInterviewDisplayTitle(iv)
  const lines: string[] = [`来源场次：${title}`]
  if (iv.company && iv.company !== '未知') lines.push(`目标公司：${iv.company}`)
  if (iv.role) lines.push(`面试岗位：${iv.role}`)
  if (iv.round) lines.push(`面试轮次：${iv.round}`)
  lines.push(
    '',
    '以下为完整脱敏面经原文，请自行忽略其中的背景说明、时间线（timeline）与候选人吐槽，按原文中面试官的实际技术提问与追问节奏逐题发问：',
    '',
  )
  const trimmed = (iv.rawText ?? '').trim()
  lines.push(
    trimmed.length > 6000 ? trimmed.slice(0, 6000) + '\n…（原文较长，已截断保留前 6000 字）' : trimmed,
  )
  const suggestedCount = Math.min(Math.max((iv.linkedQuestionIds?.length ?? 0) + 2, 6), 15)
  return { script: lines.join('\n'), suggestedCount }
}
