import {
  stripReceiptFence,
  type BankSession,
  type FreeSession,
  type JDQuestionMatch,
} from '@/lib/interviewTypes'
import { questionFollowups, type BankQuestion } from '@/lib/libraryTypes'
import { useLibraryStore } from '@/stores/useLibraryStore'
import { useAppStore } from '@/stores/useAppStore'

export function downloadMarkdown(name: string, text: string) {
  const url = URL.createObjectURL(new Blob([text], { type: 'text/markdown;charset=utf-8' }))
  const a = document.createElement('a')
  a.href = url
  a.download = name.replace(/[\\/:*?"<>|]/g, '-') + '.md'
  a.click()
  setTimeout(() => URL.revokeObjectURL(url), 10000)
}

export async function copyText(text: string, success = '已复制') {
  const toast = useAppStore.getState().showToast
  try {
    await navigator.clipboard.writeText(text)
    toast(success, 'success')
    return true
  } catch {
    toast('无法访问剪贴板，请检查浏览器权限或使用 HTTPS', 'failure')
    return false
  }
}

export function studyText(
  title: string,
  questions: BankQuestion[],
  reviews: string[] = [],
  jdMeta?: {
    summary?: string
    requirements?: string[]
    gaps?: string[]
    matches?: Record<string, JDQuestionMatch>
  },
) {
  const metaLines: string[] = []
  if (jdMeta?.summary) metaLines.push('- 岗位聚焦：' + jdMeta.summary)
  if (jdMeta?.requirements?.length) metaLines.push('- 核心要求：' + jdMeta.requirements.join('、'))
  if (jdMeta?.gaps?.length) metaLines.push('- 知识库未覆盖盲区：' + jdMeta.gaps.join('、'))
  return [
    '# ' + title,
    ...(metaLines.length ? [metaLines.join('\n')] : []),
    ...questions.map((q, i) => {
      const m = jdMeta?.matches?.[q.id]
      const matchLine = m
        ? `> 相关性 ${m.score} · ${m.requirement ? `命中「${m.requirement}」 · ` : ''}${m.reason}`
        : ''
      const oralBase = q.memorization_answer?.trim() || ''
      const links = (q.practice_links ?? []).filter((pl) => pl.content?.trim())
      const hooks = links.map((pl) => pl.oral_hook?.trim()).filter(Boolean)
      const oral = oralBase && hooks.length ? `${oralBase}\n\n${hooks.join('\n\n')}` : oralBase
      const detail = q.answer?.trim() || ''
      const answerBlock = oral && detail ? `**口述速答**\n\n${oral}\n\n**详细解析**\n\n${detail}` : oral || detail
      const practiceBlocks = links.map((pl) => {
        const label = pl.kind === 'experience' ? '实习/正职实战联动' : '项目实战联动'
        const name = pl.entity_name?.trim() || pl.entity_id?.trim() || ''
        const title = name ? `${label}（${name}）` : label
        return `**${title}**：${pl.content.trim()}`
      })
      return [
        '## ' + (i + 1) + '. ' + q.title,
        [q.id, q.section, q.topic, reviews?.includes(q.id) ? '到期复述' : ''].filter(Boolean).join(' · '),
        matchLine,
        answerBlock,
        ...practiceBlocks,
        ...(q.solutions ?? []).map((solution) =>
          ['### ' + solution.name, solution.note, solution.code && '```\n' + solution.code + '\n```']
            .filter(Boolean)
            .join('\n\n'),
        ),
        ...questionFollowups(q).map((f) => '### 追问 · ' + f.q + '\n\n' + (f.a || '')),
      ]
        .filter(Boolean)
        .join('\n\n')
    }),
  ].join('\n\n')
}

export function exportPlan(s: BankSession) {
  const questions = new Map(useLibraryStore.getState().snapshot?.bank.questions.map((q) => [q.id, q]))
  for (const e of s.events)
    if (e.reference_snapshot && e.question_id) questions.set(e.question_id, e.reference_snapshot)
  const ids = new Set([...(s.plan?.items ?? []), ...s.events.map((e) => e.question_id).filter(Boolean)])
  const items = Array.from(ids).flatMap((id) => (id && questions.get(id) ? [questions.get(id)!] : []))
  if (!items.length) return useAppStore.getState().showToast('未找到可导出的题卡', 'failure')
  const name = 'D' + (s.study_day ?? 1) + ' · ' + s.role + ' · 背诵清单'
  downloadMarkdown(name, studyText(name, items, s.plan?.reviews))
}

export function bankReport(s: BankSession) {
  return [
    '# ' + s.role + ' · ' + s.created_at,
    s.summary,
    ...s.events.map((e, i) =>
      [
        '## ' + (i + 1) + '. ' + e.title,
        e.answer_text ||
          ({ known: '熟练', unknown: '不会', skipped: '已跳过' } as Record<string, string>)[e.disposition],
        e.score != null ? e.score + ' 分' : '',
        e.feedback,
        e.missed?.join('、'),
        e.improved,
        e.section === '追问' && e.reference_answer
          ? e.reference_answer
          : e.reference_snapshot?.answer || e.reference_answer,
      ]
        .filter(Boolean)
        .join('\n\n'),
    ),
  ]
    .filter(Boolean)
    .join('\n\n')
}

export function freeReport(s: FreeSession) {
  const r = s.resultSummary
  return [
    '# ' + [s.companyName, s.role, s.roundTitle].filter(Boolean).join(' · '),
    s.createdAt,
    r?.overallScore != null ? '综合得分 ' + r.overallScore : '',
    r?.hireRecommendation,
    r?.summary,
    ...(r?.questions ?? []).map((q) => {
      const fups =
        q.followUpAnswers && q.followUpAnswers.length > 0
          ? q.followUpAnswers
          : (q.followUps ?? []).map((question) => ({ question, answer: '' }))
      return [
        '## ' + q.title,
        q.askedQuestion,
        fups.length > 0 ? '面试官追问：' + fups.map((f) => f.question).join('；') : '',
        q.answerSummary,
        q.score != null ? q.score + ' 分' : '',
        q.feedback,
        q.missed?.join('、'),
        q.referenceAnswer ? '**主问题标准答案**\n\n' + q.referenceAnswer : '',
        ...fups
          .map((f, idx) =>
            f.answer?.trim() ? `**追问 ${idx + 1}（${f.question}）标准答案**\n\n${f.answer}` : '',
          )
          .filter(Boolean),
        q.improved,
      ]
        .filter(Boolean)
        .join('\n\n')
    }),
    ...s.messages.map(
      (m) => '### ' + (m.role === 'assistant' ? '面试官' : '我') + '\n\n' + stripReceiptFence(m.content),
    ),
  ]
    .filter(Boolean)
    .join('\n\n')
}
