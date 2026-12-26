import {
  questionSeenCount,
  type BankQuestion,
  type PersonalInterview,
} from './libraryTypes'

export interface CompanyFamily {
  name: string
  queryAliases: string[]
  keywords: string[]
  relatedSummary: string
}

export interface CompanyOption {
  name: string
  questionCount: number
  sourceCount: number
  relatedSummary: string
}

export interface CompanyQueryResolution {
  rawQuery: string
  displayName: string
  family: CompanyFamily | null
  parentFamily: CompanyFamily | null
  keywords: string[]
}

export interface CompanyQuestionMatch {
  question: BankQuestion
  matchedSources: string[]
  matchedPersonalCount: number
  companySeenCount: number
}

export interface CompanyQueryResult {
  resolution: CompanyQueryResolution
  matches: CompanyQuestionMatch[]
  uniqueSourceCount: number
}

export const COMPANY_FAMILIES: CompanyFamily[] = [
  {
    name: '腾讯',
    queryAliases: ['腾讯', 'tencent'],
    keywords: ['腾讯', '腾娱', '天美', '光子', '微信', '微众', '阅文', 'tencent', 'tme', 'wxg', 'ieg', 'cdg', 'csig', 'teg', 'pcg', 'qq'],
    relatedSummary: '腾娱/IEG、TME/腾讯音乐、WXG/微信、腾讯云智、天美、CDG/CSIG/TEG 等',
  },
  {
    name: '字节跳动',
    queryAliases: ['字节跳动', '字节', 'bytedance'],
    keywords: ['字节', 'bytedance', 'tiktok', '抖音', '飞书', '今日头条', '头条', '番茄小说', '火山引擎', '懂车帝', '剪映', '小荷健康', '扣子', '豆包', 'lark'],
    relatedSummary: '字节、TikTok、抖音、飞书、番茄小说、火山引擎、小荷健康等',
  },
  {
    name: '阿里巴巴',
    queryAliases: ['阿里巴巴', '阿里', 'alibaba'],
    keywords: ['阿里', 'alibaba', '淘天', '淘宝', '天猫', '高德', '饿了么', '钉钉', '菜鸟', '夸克', '盒马', '优酷', '灵犀互娱', '飞猪', '闲鱼', '达摩院', '平头哥', 'lazada'],
    relatedSummary: '淘天/淘宝天猫、阿里云、高德、饿了么、钉钉、菜鸟、夸克等',
  },
  {
    name: '蚂蚁集团',
    queryAliases: ['蚂蚁集团', '蚂蚁', '支付宝', 'antgroup'],
    keywords: ['蚂蚁', '支付宝', 'antgroup', 'oceanbase'],
    relatedSummary: '蚂蚁、支付宝、OceanBase 等',
  },
  { name: '美团', queryAliases: ['美团', 'meituan'], keywords: ['美团', '大众点评', 'meituan'], relatedSummary: '美团、大众点评等' },
  { name: '百度', queryAliases: ['百度', 'baidu'], keywords: ['百度', 'baidu'], relatedSummary: '' },
  { name: '京东', queryAliases: ['京东'], keywords: ['京东', 'jdy'], relatedSummary: '京东、京东云、京东科技、JDY 等' },
  { name: '快手', queryAliases: ['快手', 'kuaishou'], keywords: ['快手', 'kuaishou'], relatedSummary: '' },
  { name: '拼多多', queryAliases: ['拼多多', 'pdd', 'temu'], keywords: ['拼多多', 'pdd', 'temu'], relatedSummary: '拼多多、PDD、Temu 等' },
  { name: '小红书', queryAliases: ['小红书', 'xhs', 'rednote'], keywords: ['小红书', 'xhs', 'rednote'], relatedSummary: '' },
  { name: '滴滴', queryAliases: ['滴滴', '滴滴出行', 'didi'], keywords: ['滴滴', 'didi'], relatedSummary: '' },
  { name: '华为', queryAliases: ['华为', 'huawei'], keywords: ['华为', 'huawei', '海思'], relatedSummary: '华为、海思等' },
  { name: '虾皮', queryAliases: ['虾皮', 'shopee'], keywords: ['虾皮', 'shopee'], relatedSummary: '' },
  { name: '携程', queryAliases: ['携程', 'ctrip'], keywords: ['携程', 'ctrip'], relatedSummary: '' },
  { name: '小米', queryAliases: ['小米', 'xiaomi'], keywords: ['小米', 'xiaomi'], relatedSummary: '' },
  { name: '网易', queryAliases: ['网易', 'netease'], keywords: ['网易', 'netease', '雷火', '有道'], relatedSummary: '网易、雷火、有道等' },
  { name: '哔哩哔哩', queryAliases: ['哔哩哔哩', 'bilibili', 'b站'], keywords: ['哔哩哔哩', 'bilibili', 'b站'], relatedSummary: '' },
  { name: '蔚来', queryAliases: ['蔚来', 'nio'], keywords: ['蔚来'], relatedSummary: '' },
  { name: '得物', queryAliases: ['得物', 'poizon'], keywords: ['得物', 'poizon'], relatedSummary: '' },
  { name: '科大讯飞', queryAliases: ['科大讯飞', '讯飞'], keywords: ['科大讯飞', '讯飞'], relatedSummary: '' },
  { name: '度小满', queryAliases: ['度小满'], keywords: ['度小满'], relatedSummary: '' },
  { name: '米哈游', queryAliases: ['米哈游', 'mihoyo'], keywords: ['米哈游', 'mihoyo'], relatedSummary: '' },
  { name: '去哪儿', queryAliases: ['去哪儿'], keywords: ['去哪儿'], relatedSummary: '' },
  { name: '猿辅导', queryAliases: ['猿辅导'], keywords: ['猿辅导'], relatedSummary: '' },
  { name: '用友', queryAliases: ['用友'], keywords: ['用友'], relatedSummary: '用友、用友金融等' },
  { name: '顺丰', queryAliases: ['顺丰'], keywords: ['顺丰'], relatedSummary: '' },
  { name: '美图', queryAliases: ['美图'], keywords: ['美图'], relatedSummary: '' },
  { name: '比亚迪', queryAliases: ['比亚迪', 'byd'], keywords: ['比亚迪', 'byd'], relatedSummary: '' },
  { name: '荣耀', queryAliases: ['荣耀'], keywords: ['荣耀'], relatedSummary: '' },
  { name: '金山', queryAliases: ['金山'], keywords: ['金山', 'wps'], relatedSummary: '金山、WPS 等' },
  { name: '微博', queryAliases: ['微博', '新浪'], keywords: ['微博', '新浪'], relatedSummary: '' },
  { name: '贝壳', queryAliases: ['贝壳', '链家'], keywords: ['贝壳', '链家'], relatedSummary: '' },
  { name: '微软', queryAliases: ['微软', 'microsoft'], keywords: ['微软', 'microsoft'], relatedSummary: '' },
  { name: '亚马逊', queryAliases: ['亚马逊', 'amazon'], keywords: ['亚马逊', 'amazon', 'aws'], relatedSummary: '亚马逊、AWS 等' },
  { name: '谷歌', queryAliases: ['谷歌', 'google'], keywords: ['谷歌', 'google'], relatedSummary: '' },
  { name: '智谱', queryAliases: ['智谱', 'zhipu'], keywords: ['智谱', 'zhipu'], relatedSummary: '' },
  { name: '月之暗面', queryAliases: ['月之暗面', 'kimi'], keywords: ['月之暗面', 'kimi'], relatedSummary: '' },
  { name: 'DeepSeek', queryAliases: ['deepseek', '深度求索'], keywords: ['deepseek', '深度求索'], relatedSummary: '' },
]

const CORPORATE_SUFFIXES = ['股份有限公司', '有限责任公司', '科技有限公司', '科技集团', '有限公司', '集团', '公司']

function stripCorporateSuffix(value: string): string {
  for (const suffix of CORPORATE_SUFFIXES) {
    if (value.endsWith(suffix) && value.length > suffix.length) {
      return value.slice(0, -suffix.length).trim()
    }
  }
  return value
}

function isASCIIWord(lowered: string): boolean {
  return lowered.length > 0 && /^[a-z0-9]+$/.test(lowered)
}

function isASCIIAlnum(ch: string | undefined): boolean {
  return ch !== undefined && /^[a-zA-Z0-9]$/.test(ch)
}

function matchesPreparedKeyword(lowered: string, kw: string, ascii: boolean): boolean {
  if (!ascii) return lowered.includes(kw)
  let pos = 0
  while (pos < lowered.length) {
    const idx = lowered.indexOf(kw, pos)
    if (idx < 0) return false
    const beforeOK = idx === 0 || !isASCIIAlnum(lowered[idx - 1])
    const afterOK = idx + kw.length >= lowered.length || !isASCIIAlnum(lowered[idx + kw.length])
    if (beforeOK && afterOK) return true
    pos = idx + 1
  }
  return false
}

export function matchesCompanyKeyword(text: string, keyword: string): boolean {
  const kw = keyword.trim().toLowerCase()
  if (!kw) return false
  return matchesPreparedKeyword(text.toLowerCase(), kw, isASCIIWord(kw))
}

export function resolveCompanyQuery(rawQuery: string): CompanyQueryResolution | null {
  const trimmed = rawQuery.trim()
  if (!trimmed) return null
  const core = stripCorporateSuffix(trimmed)
  const coreNoTech = core.endsWith('科技') && core.length > 2 ? core.slice(0, -2) : core
  const probes = new Set([trimmed.toLowerCase(), core.toLowerCase(), coreNoTech.toLowerCase()])
  const family = COMPANY_FAMILIES.find((f) =>
    f.queryAliases.some((a) => probes.has(a.toLowerCase())),
  )
  if (family) {
    return { rawQuery: trimmed, displayName: family.name, family, parentFamily: null, keywords: family.keywords }
  }
  const parentFamily =
    COMPANY_FAMILIES.find((f) => f.keywords.some((kw) => probes.has(kw.toLowerCase()))) ?? null
  return { rawQuery: trimmed, displayName: core, family: null, parentFamily, keywords: [core] }
}

function buildPersonalCompanyMap(personalInterviews: PersonalInterview[]): Map<string, string> {
  const map = new Map<string, string>()
  for (const pi of personalInterviews) {
    const src = (pi.source_name ?? pi.name ?? '').trim()
    const comp = (pi.company ?? '').trim()
    if (src && comp) map.set(src, comp)
  }
  return map
}

export function queryCompanyQuestions(
  rawQuery: string,
  questions: BankQuestion[],
  personalInterviews: PersonalInterview[] = [],
): CompanyQueryResult | null {
  const resolution = resolveCompanyQuery(rawQuery)
  if (!resolution) return null
  const prepared = resolution.keywords
    .map((k) => k.trim().toLowerCase())
    .filter(Boolean)
    .map((kw) => ({ kw, ascii: isASCIIWord(kw) }))
  if (prepared.length === 0) return null
  const companyBySource = buildPersonalCompanyMap(personalInterviews)
  const sourceMatchCache = new Map<string, boolean>()
  const matches: CompanyQuestionMatch[] = []
  const uniqueSources = new Set<string>()
  const stdCmp = (a: string, b: string) => a.localeCompare(b, undefined, { numeric: true })

  for (const q of questions) {
    if (q.status?.toLowerCase() === 'deprecated' || q.section === '算法') continue
    const seenSet = new Set<string>()
    const orderedSources: string[] = []
    for (const s of [...(q.seen_in ?? []), ...(q.personal_seen_in ?? [])]) {
      const clean = s.trim()
      if (clean && !seenSet.has(clean)) {
        seenSet.add(clean)
        orderedSources.push(clean)
      }
    }
    if (orderedSources.length === 0) continue
    const matched: string[] = []
    for (const src of orderedSources) {
      let hit = sourceMatchCache.get(src)
      if (hit === undefined) {
        const loweredSrc = src.toLowerCase()
        const loweredLinked = companyBySource.get(src)?.toLowerCase()
        hit = prepared.some(
          (p) =>
            matchesPreparedKeyword(loweredSrc, p.kw, p.ascii) ||
            (loweredLinked ? matchesPreparedKeyword(loweredLinked, p.kw, p.ascii) : false),
        )
        sourceMatchCache.set(src, hit)
      }
      if (hit) matched.push(src)
    }
    if (matched.length === 0) continue
    const personalSet = new Set((q.personal_seen_in ?? []).map((s) => s.trim()))
    const matchedPersonalCount = matched.filter((s) => personalSet.has(s)).length
    for (const src of matched) uniqueSources.add(src)
    matches.push({ question: q, matchedSources: matched, matchedPersonalCount, companySeenCount: matched.length })
  }

  matches.sort((a, b) => {
    if (a.matchedPersonalCount !== b.matchedPersonalCount) return b.matchedPersonalCount - a.matchedPersonalCount
    if (a.companySeenCount !== b.companySeenCount) return b.companySeenCount - a.companySeenCount
    const sa = questionSeenCount(a.question)
    const sb = questionSeenCount(b.question)
    if (sa !== sb) return sb - sa
    return stdCmp(a.question.id, b.question.id)
  })
  return { resolution, matches, uniqueSourceCount: uniqueSources.size }
}

export function discoverAvailableCompanies(
  questions: BankQuestion[],
  personalInterviews: PersonalInterview[] = [],
): CompanyOption[] {
  const options: CompanyOption[] = []
  const covered = new Set<string>()
  for (const fam of COMPANY_FAMILIES) {
    const res = queryCompanyQuestions(fam.name, questions, personalInterviews)
    if (res && res.matches.length > 0) {
      options.push({
        name: fam.name,
        questionCount: res.matches.length,
        sourceCount: res.uniqueSourceCount,
        relatedSummary: fam.relatedSummary,
      })
      covered.add(fam.name.toLowerCase())
    }
  }
  for (const pi of personalInterviews) {
    const comp = (pi.company ?? '').trim()
    if (!comp) continue
    const resolved = resolveCompanyQuery(comp)
    if (!resolved || resolved.family || covered.has(resolved.displayName.toLowerCase())) continue
    const res = queryCompanyQuestions(resolved.displayName, questions, personalInterviews)
    if (res && res.matches.length > 0) {
      covered.add(resolved.displayName.toLowerCase())
      options.push({
        name: resolved.displayName,
        questionCount: res.matches.length,
        sourceCount: res.uniqueSourceCount,
        relatedSummary: '',
      })
    }
  }
  return options.sort((a, b) => {
    if (a.questionCount !== b.questionCount) return b.questionCount - a.questionCount
    if (a.sourceCount !== b.sourceCount) return b.sourceCount - a.sourceCount
    return a.name.localeCompare(b.name, undefined, { numeric: true })
  })
}
