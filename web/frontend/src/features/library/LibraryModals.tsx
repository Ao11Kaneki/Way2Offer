import {NewProjectModal,NewExperienceModal} from './EntityRegistration'
import { useEffect, useMemo, useRef, useState } from 'react'
import { AlertTriangle, Copy, Eye, GripVertical, ImagePlus, Link2, Pencil, Plus, RefreshCw, Sparkles, Trash2, Upload, X } from 'lucide-react'
import { DQButton, DQDialog, DQIconButton, DQInput, DQTextarea, FieldError, FieldLabel } from '@/components/dq'
import { SortableItem, SortableList } from '@/components/dq/SortableList'
import { copyText } from '@/features/interview/interviewExport'
import { libraryApi } from '@/lib/libraryApi'
import {
  extractImageFilesFromClipboard,
  extractImageFilesFromDrop,
  insertMarkdownAtSelection,
} from '@/lib/markdownImagePaste'
import {
  followupFrequencyLabel,
  nextPersonalRoundLabel,
  personalInterviewDate,
  personalInterviewTitle,
  resolvedPersonalCategories,
  personalItemFollowupsEditable,
  personalItemLinkedIds,
  questionDisplayID,
  questionRawFollowups,
  topicSubcategoryFor,
  type BankQuestion,
  type DuplicateMatch,
  type PersonalInterviewItem,
  type QuestionFollowup,
} from '@/lib/libraryTypes'
import { jdDisplayTitle } from '@/lib/interviewTypes'
import { formatLocalDayKey } from '@/lib/quotaTypes'
import { useInterviewStore } from '@/stores/useInterviewStore'
import { useLibraryStore } from '@/stores/useLibraryStore'
import { ImportWorkbenchModal } from './ImportWorkbenchModal'
import { MarkdownRenderer } from './MarkdownRenderer'
import { PersonalQuestionLinkDialog } from './PersonalQuestionLinkDialog'

export function LibraryModals() {
  const modal = useLibraryStore((s) => s.modal)
  const setModal = useLibraryStore((s) => s.setModal)
  const snapshot = useLibraryStore((s) => s.snapshot)

  if (!snapshot || !modal) return null

  return (
    <>
      {(modal.kind === 'newQuestion' || modal.kind === 'editQuestion') && (
        <QuestionEditorModal
          editingQuestion={
            modal.kind === 'editQuestion'
              ? snapshot.bank.questions.find((q) => q.id === modal.questionId) ?? null
              : null
          }
          defaultSection={modal.kind === 'newQuestion' ? modal.defaultSection : undefined}
          defaultEntityId={modal.kind === 'newQuestion' ? modal.defaultEntityId : undefined}
          defaultTopic={modal.kind === 'newQuestion' ? modal.defaultTopic : undefined}
          defaultTitle={modal.kind === 'newQuestion' ? modal.defaultTitle : undefined}
          defaultAnswer={modal.kind === 'newQuestion' ? modal.defaultAnswer : undefined}
          onCreated={modal.kind === 'newQuestion' ? modal.onCreated : undefined}
          onClose={() => setModal(null)}
        />
      )}
      {modal.kind === 'topicManager' && <TopicManagerModal onClose={() => setModal(null)} />}
      {modal.kind === 'newProject' && <NewProjectModal onClose={() => setModal(null)} />}
      {modal.kind === 'newExperience' && <NewExperienceModal onClose={() => setModal(null)} />}
      {modal.kind === 'newDoc' && (
        <NewDocModal docKind={modal.docKind} defaultEntityId={modal.defaultEntityId} onClose={() => setModal(null)} />
      )}
      {modal.kind === 'newPersonalInterview' && (
        <NewPersonalInterviewModal
          initialPreviousInterviewId={modal.previousInterviewId}
          onClose={() => setModal(null)}
        />
      )}
      {modal.kind === 'importWorkbench' && (
        <ImportWorkbenchModal
          open
          initialScenario={modal.scenario ?? (modal.optimize ? 'project' : 'interview')}
          personal={modal.personal}
          onClose={() => setModal(null)}
        />
      )}
    </>
  )
}

function QuestionEditorModal({
  editingQuestion,
  defaultSection,
  defaultEntityId,
  defaultTopic,
  defaultTitle,
  defaultAnswer,
  onCreated,
  onClose,
}: {
  editingQuestion: BankQuestion | null
  defaultSection?: string
  defaultEntityId?: string
  defaultTopic?: string
  defaultTitle?: string
  defaultAnswer?: string
  onCreated?: (questionId: string) => void
  onClose: () => void
}) {
  const snapshot = useLibraryStore((s) => s.snapshot)!
  const run = useLibraryStore((s) => s.run)
  const openTab = useLibraryStore((s) => s.openTab)

  const catalog = snapshot.bank.topic_catalog ?? {}
  const families = Object.keys(catalog)
  const projects = snapshot.bank.projects ?? []
  const experiences = snapshot.bank.experiences ?? []

  const initialSection = editingQuestion?.section || defaultSection || '八股'
  const [section, setSection] = useState(initialSection)
  const [title, setTitle] = useState(editingQuestion?.title || defaultTitle || '')
  const [projectId, setProjectId] = useState(
    editingQuestion?.project_id || (section === '项目' ? defaultEntityId : '') || projects[0]?.id || '',
  )
  const [experienceId, setExperienceId] = useState(
    editingQuestion?.experience_id || (section === '实习/正职' ? defaultEntityId : '') || experiences[0]?.id || '',
  )
  const [topic, setTopic] = useState(
    editingQuestion?.topic || defaultTopic || (families[0] ? catalog[families[0]]?.[0] || families[0] : ''),
  )
  const [algorithmSet, setAlgorithmSet] = useState(editingQuestion?.algorithm_set || '')
  const [leetcodeId, setLeetcodeId] = useState(editingQuestion?.leetcode_id || '')
  const [difficulty, setDifficulty] = useState(editingQuestion?.difficulty || '中等')
  const [slug, setSlug] = useState(editingQuestion?.slug || '')
  const [memorizationAnswer, setMemorizationAnswer] = useState(editingQuestion?.memorization_answer || '')
  const [answer, setAnswer] = useState(editingQuestion?.answer || defaultAnswer || '')
  const [aliasesText, setAliasesText] = useState((editingQuestion?.aliases ?? []).join('\n'))
  const fupSeqRef = useRef(0)
  const makeFup = (f?: QuestionFollowup) => ({
    uid: `fup-${++fupSeqRef.current}`,
    q: f?.q ?? '',
    a: f?.a ?? '',
    ...(f?.seen_in?.length ? { seen_in: [...f.seen_in] } : {}),
    ...(f?.personal_seen_in?.length ? { personal_seen_in: [...f.personal_seen_in] } : {}),
  })
  const [followups, setFollowups] = useState<Array<QuestionFollowup & { uid: string }>>(() => {
    const existing = editingQuestion ? questionRawFollowups(editingQuestion).map((f) => makeFup(f)) : []
    const scoped = initialSection === '项目' || initialSection === '实习/正职'
    if (scoped) {
      const padded = [...existing]
      while (padded.length < 2) padded.push(makeFup())
      return padded
    }
    return existing
  })
  const plSeqRef = useRef(0)
  const makePracticeLink = (pl?: {
    kind?: 'project' | 'experience'
    entity_id?: string
    entity_name?: string
    content?: string
    oral_hook?: string
    question_ids?: string[]
  }) => {
    const defaultKind: 'project' | 'experience' =
      pl?.kind ?? (projects.length > 0 ? 'project' : experiences.length > 0 ? 'experience' : 'project')
    const defaultEnt =
      defaultKind === 'experience' ? experiences[0] : projects[0]
    return {
      uid: `pl-${++plSeqRef.current}`,
      kind: defaultKind,
      entity_id: pl?.entity_id ?? defaultEnt?.id ?? '',
      entity_name: pl?.entity_name ?? defaultEnt?.name ?? '',
      content: pl?.content ?? '',
      oral_hook: pl?.oral_hook ?? '',
      question_ids_text: (pl?.question_ids ?? []).join(', '),
    }
  }
  const [practiceLinks, setPracticeLinks] = useState(() =>
    (editingQuestion?.practice_links ?? []).map((pl) => makePracticeLink(pl)),
  )
  const [addToMemo, setAddToMemo] = useState(false)
  const [dups, setDups] = useState<DuplicateMatch[]>([])
  const [err, setErr] = useState<string | null>(null)
  const [imgNotice, setImgNotice] = useState<string | null>(null)
  const [uploadingImg, setUploadingImg] = useState(false)
  const [previewAnswer, setPreviewAnswer] = useState(false)
  const answerRef = useRef<HTMLTextAreaElement>(null)
  const imgInputRef = useRef<HTMLInputElement>(null)
  const [submitting, setSubmitting] = useState(false)
  const [generatingAI, setGeneratingAI] = useState(false)
  const submittingRef = useRef(false)
  const [topicManagerOpen, setTopicManagerOpen] = useState(false)

  const isDirty =
    title !== (editingQuestion?.title || defaultTitle || '') ||
    answer !== (editingQuestion?.answer || defaultAnswer || '') ||
    memorizationAnswer !== (editingQuestion?.memorization_answer || '')

  const requestClose = () => {
    if (submitting || generatingAI) return
    if (isDirty && !window.confirm('有未保存的编辑内容，确定放弃并关闭吗？')) return
    onClose()
  }

  const handleGenerateWithAI = async () => {
    if (generatingAI) return
    if (!title.trim()) {
      setErr('请先填写题干，再让 AI 生成答案')
      return
    }
    setErr(null)
    setImgNotice(null)
    setGeneratingAI(true)
    try {
      const res = await libraryApi.generateQuestionAnswer({
        title: title.trim(),
        section,
        topic: topic.trim(),
        projectId: section === '项目' ? projectId : undefined,
        experienceId: section === '实习/正职' ? experienceId : undefined,
        existingDraft: answer.trim() || undefined,
      })
      if (res.memorization_answer?.trim()) setMemorizationAnswer(res.memorization_answer.trim())
      if (res.answer?.trim()) setAnswer(res.answer.trim())
      if (res.aliases?.length && !aliasesText.trim()) setAliasesText(res.aliases.join('\n'))
      const genFups: Array<{ q: string; a: string }> = []
      if (res.followup1?.trim() && res.followupAnswer1?.trim()) {
        genFups.push({ q: res.followup1.trim(), a: res.followupAnswer1.trim() })
      }
      if (res.followup2?.trim() && res.followupAnswer2?.trim()) {
        genFups.push({ q: res.followup2.trim(), a: res.followupAnswer2.trim() })
      }
      if (genFups.length > 0 && followups.every((f) => !f.q.trim() && !f.a.trim())) {
        setFollowups(genFups.map((g) => makeFup(g)))
      }
      setImgNotice('AI 已生成口述速答、详细解析与追问初稿，可核对修改后保存。')
    } catch (e) {
      setErr(e instanceof Error ? e.message : 'AI 生成答案失败')
    } finally {
      setGeneratingAI(false)
    }
  }

  const handleCopySkillPrompt = () => {
    const rootDir = snapshot.libraryDir || 'Way2Offer 资料库'
    const projName = projects.find((p) => p.id === projectId)?.name || projectId
    const expName = experiences.find((e) => e.id === experienceId)?.name || experienceId
    const targetDesc =
      section === '项目'
        ? `项目题（所属项目：${projName}，主题：${topic}）`
        : section === '实习/正职'
          ? `实习/正职题（所属经历：${expName}，主题：${topic}）`
          : `${section}题（主题：${topic}）`
    const linkageLine =
      section === '八股' && projects.length > 0
        ? `\n- 项目联动：若该八股考点命中已登记项目（${projects.map((p) => p.name).join('、')}）的真实源码或文档落点，请在答案末尾追加 2–4 句「**项目实战联动（<项目名>）**」，未命中则不强行添加。`
        : ''
    const prompt = [
      `在 Way2Offer 资料库目录「${rootDir}」内，使用内置 way2offer-import Skill 为以下题目编写双层答案（\`memorization_answer\` 口述速答 + \`answer\` 详细解析）并入库（或输出 Markdown 供我粘贴）：`,
      `- 题干：${title.trim() || '（请补充题干）'}\n- 分类：${targetDesc}${linkageLine}`,
    ].join('\n\n')
    void copyText(prompt, '已复制内置 Skill 写题指令')
  }

  const uploadAndInsertImages = async (
    files: File[],
    el: HTMLTextAreaElement | null,
    applyValue: (updater: (prev: string) => string) => void,
  ) => {
    if (files.length === 0) return
    setUploadingImg(true)
    setErr(null)
    try {
      const uploaded = await Promise.all(files.map((f) => libraryApi.uploadQuestionAsset(f)))
      const mdLines = uploaded.map((u) => `![图片](${u.relativePath})`)
      applyValue((prev) => insertMarkdownAtSelection(el, prev, mdLines).nextValue)
      setImgNotice(`已插入 ${uploaded.length} 张图片，可点击「预览」查看显示效果。`)
    } catch (e) {
      setErr((e as Error).message || '图片上传失败')
    } finally {
      setUploadingImg(false)
    }
  }

  useEffect(() => {
    const trimmed = title.trim()
    if (trimmed.length < 2) {
      setDups([])
      return
    }
    const timer = window.setTimeout(() => {
      libraryApi
        .checkDuplicates(trimmed, editingQuestion?.id ?? '')
        .then((res) => setDups(res.matches ?? []))
        .catch(() => {})
    }, 260)
    return () => window.clearTimeout(timer)
  }, [title, editingQuestion?.id])

  const isScoped = section === '项目' || section === '实习/正职'
  const isAlgo = section === '算法'

  const handleSubmit = async () => {
    setErr(null)
    if (!title.trim()) {
      setErr('请填写题干')
      return
    }
    if (section === '项目' && !projectId) {
      setErr('请先新建并选择归属项目')
      return
    }
    if (section === '实习/正职' && !experienceId) {
      setErr('请先新建并选择归属实习/正职经历')
      return
    }
    const trimmedFollowups = followups.map((f) => {
      const out: QuestionFollowup = { q: f.q.trim(), a: f.a.trim() }
      if (f.seen_in?.length) out.seen_in = f.seen_in
      if (f.personal_seen_in?.length) out.personal_seen_in = f.personal_seen_in
      return out
    })
    const cleanFollowups = trimmedFollowups.filter((f) => f.q || f.a)
    if (cleanFollowups.some((f) => !f.q || !f.a)) {
      setErr('每条追问的问题与回答都需要填写完整')
      return
    }
    if (isScoped && cleanFollowups.length < 2) {
      setErr('项目与实习/正职题目须至少包含 2 组完整追问（问题 + 答案）')
      return
    }

    const aliases = aliasesText
      .split(/\r?\n/)
      .map((s) => s.trim())
      .filter(Boolean)

    const cleanPracticeLinks = practiceLinks
      .map((pl) => {
        const content = pl.content.trim()
        const oral_hook = pl.oral_hook.trim()
        const question_ids = Array.from(
          new Set(
            pl.question_ids_text
              .split(/[\s,，、;；]+/)
              .map((s) => s.trim())
              .filter(Boolean),
          ),
        )
        return {
          kind: pl.kind,
          ...(pl.entity_id.trim() ? { entity_id: pl.entity_id.trim() } : {}),
          ...(pl.entity_name.trim() ? { entity_name: pl.entity_name.trim() } : {}),
          content,
          ...(oral_hook ? { oral_hook } : {}),
          ...(question_ids.length ? { question_ids } : {}),
        }
      })
      .filter((pl) => pl.content.length > 0)
    const linkedProjIDs = Array.from(
      new Set(cleanPracticeLinks.filter((pl) => pl.kind === 'project' && pl.entity_id).map((pl) => pl.entity_id!)),
    )
    const linkedExpIDs = Array.from(
      new Set(cleanPracticeLinks.filter((pl) => pl.kind === 'experience' && pl.entity_id).map((pl) => pl.entity_id!)),
    )

    const payload: Partial<BankQuestion> = {
      section,
      title: title.trim(),
      topic: topic.trim() || '未分类',
      project_id: section === '项目' ? projectId : null,
      experience_id: section === '实习/正职' ? experienceId : null,
      aliases,
      ...(isAlgo
        ? {
            algorithm_set: algorithmSet.trim().slice(0, 80),
            leetcode_id: leetcodeId.trim(),
            difficulty,
            slug: slug.trim(),
          }
        : {
            answer,
            ...(memorizationAnswer.trim()
              ? { memorization_answer: memorizationAnswer.trim() }
              : editingQuestion?.memorization_answer
                ? { memorization_answer: '' }
                : {}),
            practice_links: cleanPracticeLinks.length > 0 ? cleanPracticeLinks : null,
            linked_project_ids: linkedProjIDs.length > 0 ? linkedProjIDs : null,
            linked_experience_ids: linkedExpIDs.length > 0 ? linkedExpIDs : null,
            followups: cleanFollowups,
          }),
    }

    if (submittingRef.current) return
    submittingRef.current = true
    setSubmitting(true)
    try {
      const snap = editingQuestion
        ? await run(() => libraryApi.updateQuestion(editingQuestion.id, payload), '已保存修改')
        : await run(() => libraryApi.createQuestion(payload, addToMemo), '已创建题目')
      if (snap) {
        if (snap.createdId) {
          if (onCreated) onCreated(snap.createdId)
          else openTab({ kind: 'question', id: snap.createdId }, { newTab: true })
        }
        onClose()
      }
    } finally {
      submittingRef.current = false
      setSubmitting(false)
    }
  }

  return (
    <>
    <DQDialog
      open
      title={editingQuestion ? `编辑题目 · ${questionDisplayID(editingQuestion)}` : '新建题目'}
      onClose={requestClose}
      width={680}
      canvasBody
      footer={
        <>
          {!editingQuestion && (
            <label className="mr-auto flex items-center gap-1.5 text-[12px] text-dq-secondary cursor-pointer">
              <input
                type="checkbox"
                checked={addToMemo}
                onChange={(e) => setAddToMemo(e.target.checked)}
                className="accent-dq-accent"
              />
              <span>同时加入背诵题库</span>
            </label>
          )}
          <DQButton disabled={submitting} onClick={requestClose}>取消</DQButton>
          <DQButton prominent disabled={submitting} onClick={() => void handleSubmit()}>
            {editingQuestion ? '保存修改' : '创建题目'}
          </DQButton>
        </>
      }
    >
      <div className="space-y-4">
        {/* Section + Entity / Topic Row */}
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
          <div>
            <FieldLabel>题库板块</FieldLabel>
            <select
              value={section}
              disabled={Boolean(editingQuestion)}
              onChange={(e) => {
                const next = e.target.value
                setSection(next)
                if (next === '项目' || next === '实习/正职') {
                  setFollowups((list) => {
                    const padded = [...list]
                    while (padded.length < 2) padded.push(makeFup())
                    return padded
                  })
                }
              }}
              className="w-full rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-[13px] text-dq-ink outline-none"
            >
              <option value="八股">八股</option>
              <option value="项目">项目</option>
              <option value="实习/正职">实习/正职</option>
              <option value="算法">算法</option>
            </select>
          </div>

          {section === '项目' && (
            <div className="sm:col-span-2">
              <FieldLabel>归属项目</FieldLabel>
              <select
                value={projectId}
                onChange={(e) => setProjectId(e.target.value)}
                className="w-full rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-[13px] text-dq-ink outline-none"
              >
                {projects.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.name}
                  </option>
                ))}
              </select>
            </div>
          )}

          {section === '实习/正职' && (
            <div className="sm:col-span-2">
              <FieldLabel>归属经历</FieldLabel>
              <select
                value={experienceId}
                onChange={(e) => setExperienceId(e.target.value)}
                className="w-full rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-[13px] text-dq-ink outline-none"
              >
                {experiences.map((e) => (
                  <option key={e.id} value={e.id}>
                    {e.name}
                  </option>
                ))}
              </select>
            </div>
          )}

          {section === '八股' && (
            <div className="sm:col-span-2">
              <div className="flex items-center justify-between">
                <FieldLabel>八股小类</FieldLabel>
                <button
                  type="button"
                  onClick={() => setTopicManagerOpen(true)}
                  className="text-[11px] text-dq-accent hover:underline cursor-pointer"
                >
                  管理八股分类…
                </button>
              </div>
              <DQInput
                list="w2o-topic-options"
                value={topic}
                onChange={(e) => setTopic(e.target.value)}
                placeholder="如：计算机网络/TCP、RocketMQ、MySQL/事务与锁"
              />
              <datalist id="w2o-topic-options">
                {families.flatMap((fam) => catalog[fam] ?? []).map((t) => (
                  <option key={t} value={t} />
                ))}
              </datalist>
            </div>
          )}

          {section === '算法' && (
            <div className="sm:col-span-2">
              <FieldLabel>算法分类</FieldLabel>
              <DQInput
                value={topic}
                onChange={(e) => setTopic(e.target.value)}
                placeholder="如：动态规划、链表、双指针"
              />
            </div>
          )}
        </div>

        {/* Title + Live Duplicate Alert */}
        <div>
          <FieldLabel>题干</FieldLabel>
          <DQInput
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            placeholder="输入核心面试问题…"
            autoFocus
          />
          {dups.length > 0 && (
            <div className="mt-2 space-y-1 rounded-[9px] border border-dq-warning/35 bg-dq-warning/10 p-2.5 text-[12px]">
              <div className="flex items-center gap-1.5 font-semibold text-dq-warning">
                <AlertTriangle className="h-3.5 w-3.5" />
                <span>{dups[0].exact ? '题库中已存在完全相同的题目' : '检测到相似题目，避免重复录入'}</span>
              </div>
              {dups.map((d) => (
                <div key={d.id} className="flex items-center justify-between gap-2 text-dq-ink">
                  <span className="truncate">
                    <span className="font-mono text-dq-accent">{d.displayID}</span> · {d.title}
                  </span>
                  <button
                    type="button"
                    onClick={() => {
                      openTab({ kind: 'question', id: d.id }, { newTab: true })
                      onClose()
                    }}
                    className="shrink-0 text-[11.5px] font-medium text-dq-accent hover:underline cursor-pointer"
                  >
                    查看原题
                  </button>
                </div>
              ))}
            </div>
          )}
        </div>

        {isScoped && (
          <div>
            <FieldLabel>所属主题 / 模块</FieldLabel>
            <DQInput value={topic} onChange={(e) => setTopic(e.target.value)} placeholder="如：并发扣减与幂等" />
          </div>
        )}

        {isAlgo ? (
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
            <div>
              <FieldLabel>LeetCode 题号</FieldLabel>
              <DQInput value={leetcodeId} onChange={(e) => setLeetcodeId(e.target.value)} placeholder="如：146" />
            </div>
            <div>
              <FieldLabel>难度</FieldLabel>
              <select
                value={difficulty}
                onChange={(e) => setDifficulty(e.target.value)}
                className="w-full rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-[13px] text-dq-ink outline-none"
              >
                <option value="简单">简单</option>
                <option value="中等">中等</option>
                <option value="困难">困难</option>
              </select>
            </div>
            <div>
              <FieldLabel>题单标签</FieldLabel>
              <DQInput value={algorithmSet} onChange={(e) => setAlgorithmSet(e.target.value)} placeholder="自定义题单" />
            </div>
            <div className="sm:col-span-3">
              <FieldLabel>LeetCode Slug</FieldLabel>
              <DQInput value={slug} onChange={(e) => setSlug(e.target.value)} placeholder="如：lru-cache" />
            </div>
          </div>
        ) : (
          <>
            <div>
              <FieldLabel>口述速答（可选，约 1 分钟面试口语版）</FieldLabel>
              <DQTextarea
                rows={4}
                value={memorizationAnswer}
                onChange={(e) => setMemorizationAnswer(e.target.value)}
                placeholder="约 220–320 字口语当量、第一人称自然口语：1 句总括结论 + 核心机制与关键细节串联 + 1 句自然收口或留追问钩子…"
              />
            </div>

            <div>
              <div className="mb-1 flex flex-wrap items-center justify-between gap-2">
                <span className="text-[11.5px] font-medium text-dq-secondary">详细解析</span>
                <div className="flex items-center gap-1.5">
                  <input
                    ref={imgInputRef}
                    type="file"
                    multiple
                    accept=".png,.jpg,.jpeg,.webp,.gif,.svg"
                    className="hidden"
                    onChange={(e) => {
                      const list = e.target.files ? Array.from(e.target.files) : []
                      if (list.length > 0) void uploadAndInsertImages(list, answerRef.current, setAnswer)
                      e.target.value = ''
                    }}
                  />
                  <DQIconButton
                    disabled={generatingAI || !title.trim()}
                    onClick={() => void handleGenerateWithAI()}
                    title="调用当前配置的 AI 模型生成口述速答、详细解析与追问"
                  >
                    <Sparkles className="h-3.5 w-3.5 text-dq-accent" />
                    <span>{generatingAI ? '生成中…' : 'AI 写答案'}</span>
                  </DQIconButton>
                  <DQIconButton
                    onClick={handleCopySkillPrompt}
                    title="复制给 Claude Code / Codex 等外部 Agent 按内置 Skill 写题"
                  >
                    <Copy className="h-3.5 w-3.5" />
                    <span>Skill 指令</span>
                  </DQIconButton>
                  <DQIconButton
                    disabled={uploadingImg}
                    onClick={() => imgInputRef.current?.click()}
                    title="选择图片插入答案（也支持在输入框内直接粘贴截图或拖入图片）"
                  >
                    <ImagePlus className="h-3.5 w-3.5" />
                    <span>{uploadingImg ? '上传中…' : '插图'}</span>
                  </DQIconButton>
                  <DQIconButton
                    active={previewAnswer}
                    onClick={() => setPreviewAnswer((v) => !v)}
                    title={previewAnswer ? '返回编辑' : '预览排版与图片显示效果'}
                  >
                    {previewAnswer ? <Pencil className="h-3.5 w-3.5" /> : <Eye className="h-3.5 w-3.5" />}
                    <span>{previewAnswer ? '编辑' : '预览'}</span>
                  </DQIconButton>
                </div>
              </div>
              {imgNotice && <div className="mb-1.5 text-[11.5px] text-dq-accent">{imgNotice}</div>}
              {previewAnswer ? (
                <div className="min-h-[212px] max-h-[300px] overflow-y-auto rounded-[9px] border border-dq-line bg-dq-surface p-3">
                  {answer.trim() ? (
                    <MarkdownRenderer markdown={answer} className="w2o-question-md" />
                  ) : (
                    <span className="text-[12.5px] text-dq-secondary">（答案为空）</span>
                  )}
                </div>
              ) : (
                <textarea
                  ref={answerRef}
                  rows={9}
                  value={answer}
                  onChange={(e) => setAnswer(e.target.value)}
                  onPaste={(e) => {
                    const imgs = extractImageFilesFromClipboard(e)
                    if (imgs.length === 0) return
                    e.preventDefault()
                    void uploadAndInsertImages(imgs, e.currentTarget, setAnswer)
                  }}
                  onDragOver={(e) => e.preventDefault()}
                  onDrop={(e) => {
                    const imgs = extractImageFilesFromDrop(e)
                    if (imgs.length === 0) return
                    e.preventDefault()
                    void uploadAndInsertImages(imgs, e.currentTarget, setAnswer)
                  }}
                  placeholder="结论先行 + 分点原理解析 + 注意/边界…"
                  className="w-full resize-y rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-[13px] leading-[1.6] text-dq-ink outline-none placeholder:text-dq-secondary/70 focus:border-dq-accent"
                />
              )}
            </div>

            <div>
              <FieldLabel>别名</FieldLabel>
              <DQTextarea
                rows={2}
                value={aliasesText}
                onChange={(e) => setAliasesText(e.target.value)}
                placeholder="换个问法也能搜索命中…"
              />
            </div>

            {!isAlgo && (section === '八股' || practiceLinks.length > 0) && (
              <div className="space-y-2.5">
                <div className="flex items-center justify-between">
                  <div>
                    <FieldLabel>实战联动（可选，按需随项目/经历导出）</FieldLabel>
                  </div>
                  <DQIconButton onClick={() => setPracticeLinks((list) => [...list, makePracticeLink()])}>
                    <Plus className="h-3 w-3" />
                    <span>添加实战联动</span>
                  </DQIconButton>
                </div>
                {practiceLinks.map((pl) => (
                  <div key={pl.uid} className="space-y-2 rounded-[10px] border border-dq-line bg-dq-surface p-3">
                    <div className="flex flex-wrap items-center gap-2">
                      <select
                        value={pl.kind}
                        onChange={(e) => {
                          const nextKind = e.target.value === 'experience' ? 'experience' : 'project'
                          const firstEnt = nextKind === 'experience' ? experiences[0] : projects[0]
                          setPracticeLinks((list) =>
                            list.map((it) =>
                              it.uid === pl.uid
                                ? { ...it, kind: nextKind, entity_id: firstEnt?.id ?? '', entity_name: firstEnt?.name ?? '' }
                                : it,
                            ),
                          )
                        }}
                        className="rounded-[7px] border border-dq-line bg-dq-canvas px-2 py-1 text-[12px] text-dq-ink"
                      >
                        <option value="project">项目</option>
                        <option value="experience">实习/正职</option>
                      </select>
                      {(pl.kind === 'experience' ? experiences : projects).length > 0 && (
                        <select
                          value={pl.entity_id}
                          onChange={(e) => {
                            const eid = e.target.value
                            const pool = pl.kind === 'experience' ? experiences : projects
                            const hit = pool.find((x) => x.id === eid)
                            setPracticeLinks((list) =>
                              list.map((it) =>
                                it.uid === pl.uid
                                  ? { ...it, entity_id: eid, entity_name: hit?.name ?? it.entity_name }
                                  : it,
                              ),
                            )
                          }}
                          className="min-w-[140px] flex-1 rounded-[7px] border border-dq-line bg-dq-canvas px-2 py-1 text-[12px] text-dq-ink"
                        >
                          <option value="">自定义名称</option>
                          {(pl.kind === 'experience' ? experiences : projects).map((ent) => (
                            <option key={ent.id} value={ent.id}>
                              {ent.name}
                            </option>
                          ))}
                        </select>
                      )}
                      <DQInput
                        value={pl.entity_name}
                        onChange={(e) =>
                          setPracticeLinks((list) =>
                            list.map((it) => (it.uid === pl.uid ? { ...it, entity_name: e.target.value } : it)),
                          )
                        }
                        placeholder="展示名称（如项目名）"
                        className="min-w-[120px] flex-1 !py-1 text-[12px]"
                      />
                      <DQIconButton onClick={() => setPracticeLinks((list) => list.filter((it) => it.uid !== pl.uid))}>
                        <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
                      </DQIconButton>
                    </div>
                    <DQTextarea
                      rows={3}
                      value={pl.content}
                      onChange={(e) =>
                        setPracticeLinks((list) =>
                          list.map((it) => (it.uid === pl.uid ? { ...it, content: e.target.value } : it)),
                        )
                      }
                      placeholder="详细实战联动（2–4 句：业务场景 + 真实配置/参数 + 兜底方案）"
                    />
                    <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                      <DQInput
                        value={pl.oral_hook}
                        onChange={(e) =>
                          setPracticeLinks((list) =>
                            list.map((it) => (it.uid === pl.uid ? { ...it, oral_hook: e.target.value } : it)),
                          )
                        }
                        placeholder="口述实战收口（可选，1 句口语衔接）"
                        className="!py-1.5 text-[12px]"
                      />
                      <DQInput
                        value={pl.question_ids_text}
                        onChange={(e) =>
                          setPracticeLinks((list) =>
                            list.map((it) => (it.uid === pl.uid ? { ...it, question_ids_text: e.target.value } : it)),
                          )
                        }
                        placeholder="关联项目/经历题号（如 OF-003, OF-008）"
                        className="!py-1.5 font-mono text-[12px]"
                      />
                    </div>
                  </div>
                ))}
              </div>
            )}

            {!isAlgo && (
              <div className="space-y-2.5">
                <div className="flex items-center justify-between">
                  <FieldLabel>深度追问</FieldLabel>
                  <DQIconButton onClick={() => setFollowups((list) => [...list, makeFup()])}>
                    <Plus className="h-3 w-3" />
                    <span>添加追问</span>
                  </DQIconButton>
                </div>
                <SortableList
                  ids={followups.map((f) => f.uid)}
                  disabled={followups.length <= 1}
                  onReorder={(nextIDs) =>
                    setFollowups((list) => {
                      const byID = new Map(list.map((it) => [it.uid, it]))
                      return nextIDs.map((id) => byID.get(id)!).filter(Boolean)
                    })
                  }
                >
                  {followups.map((f, idx) => (
                    <SortableItem key={f.uid} id={f.uid} disabled={followups.length <= 1}>
                      {({ attributes, listeners }) => (
                        <div className="space-y-1.5 rounded-[10px] border border-dq-line bg-dq-surface p-3">
                          <div className="flex items-center gap-2">
                            {followups.length > 1 && (
                              <button
                                type="button"
                                {...attributes}
                                {...listeners}
                                title="拖拽调整追问顺序"
                                className="cursor-grab rounded p-0.5 text-dq-secondary hover:bg-dq-hover active:cursor-grabbing"
                              >
                                <GripVertical className="h-3.5 w-3.5" />
                              </button>
                            )}
                            <DQInput
                              value={f.q}
                              onChange={(e) =>
                                setFollowups((list) =>
                                  list.map((it) => (it.uid === f.uid ? { ...it, q: e.target.value } : it)),
                                )
                              }
                              placeholder={`追问 ${idx + 1} 问题`}
                            />
                            {followupFrequencyLabel(f) && (
                              <span
                                title="展示时将按个人面经频次和总频次优先排序"
                                className="dq-tabular shrink-0 rounded-full bg-dq-soft px-2 py-0.5 text-[10.5px] font-medium text-dq-accent"
                              >
                                {followupFrequencyLabel(f)}
                              </span>
                            )}
                            {(!isScoped || followups.length > 2) && (
                              <DQIconButton
                                onClick={() => setFollowups((list) => list.filter((it) => it.uid !== f.uid))}
                              >
                                <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
                              </DQIconButton>
                            )}
                          </div>
                          <DQTextarea
                            rows={3}
                            value={f.a}
                            onChange={(e) =>
                              setFollowups((list) =>
                                list.map((it) => (it.uid === f.uid ? { ...it, a: e.target.value } : it)),
                              )
                            }
                            onPaste={(e) => {
                              const imgs = extractImageFilesFromClipboard(e)
                              if (imgs.length === 0) return
                              e.preventDefault()
                              const el = e.currentTarget
                              void uploadAndInsertImages(imgs, el, (updater) =>
                                setFollowups((list) =>
                                  list.map((it) => (it.uid === f.uid ? { ...it, a: updater(it.a) } : it)),
                                ),
                              )
                            }}
                            onDragOver={(e) => e.preventDefault()}
                            onDrop={(e) => {
                              const imgs = extractImageFilesFromDrop(e)
                              if (imgs.length === 0) return
                              e.preventDefault()
                              const el = e.currentTarget
                              void uploadAndInsertImages(imgs, el, (updater) =>
                                setFollowups((list) =>
                                  list.map((it) => (it.uid === f.uid ? { ...it, a: updater(it.a) } : it)),
                                ),
                              )
                            }}
                            placeholder={`追问 ${idx + 1} 回答`}
                          />
                        </div>
                      )}
                    </SortableItem>
                  ))}
                </SortableList>
              </div>
            )}
          </>
        )}

        {err && <FieldError message={err} />}
      </div>
    </DQDialog>
    {topicManagerOpen && <TopicManagerModal onClose={() => setTopicManagerOpen(false)} />}
    </>
  )
}

function TopicManagerModal({ onClose }: { onClose: () => void }) {
  const snapshot = useLibraryStore((s) => s.snapshot)!
  const run = useLibraryStore((s) => s.run)

  const catalog = snapshot.bank.topic_catalog ?? {}
  const families = Object.keys(catalog)
  const [selectedFamily, setSelectedFamily] = useState(families[0] ?? '')
  const [newFamily, setNewFamily] = useState('')
  const [newTopic, setNewTopic] = useState('')
  const [renamingFamily, setRenamingFamily] = useState(false)
  const [familyDraft, setFamilyDraft] = useState('')
  const [renamingTopic, setRenamingTopic] = useState<string | null>(null)
  const [topicDraft, setTopicDraft] = useState('')

  const activeFamily = families.includes(selectedFamily) ? selectedFamily : families[0] ?? ''
  const topics = catalog[activeFamily] ?? []

  const topicCounts = useMemo(() => {
    const m = new Map<string, number>()
    for (const q of snapshot.bank.questions ?? []) {
      if (q.section !== '八股') continue
      const sub = topicSubcategoryFor(q.topic ?? '', catalog)
      if (sub) m.set(sub, (m.get(sub) ?? 0) + 1)
    }
    return m
  }, [snapshot.bank.questions, catalog])

  const addFamily = async () => {
    const name = newFamily.trim()
    if (!name || catalog[name]) return
    const next = { ...catalog, [name]: [] }
    const ok = await run(() => libraryApi.updateTopics({ topicCatalog: next }), `已添加大类「${name}」`)
    if (ok) {
      setSelectedFamily(name)
      setNewFamily('')
    }
  }

  const commitRenameFamily = async () => {
    const nextName = familyDraft.trim()
    if (!activeFamily || !nextName || nextName === activeFamily || catalog[nextName]) {
      setRenamingFamily(false)
      return
    }
    const next: Record<string, string[]> = {}
    for (const [k, v] of Object.entries(catalog)) {
      next[k === activeFamily ? nextName : k] = v
    }
    const ok = await run(() => libraryApi.updateTopics({ topicCatalog: next }), `已重命名大类为「${nextName}」`)
    if (ok) {
      setSelectedFamily(nextName)
      setRenamingFamily(false)
    }
  }

  const removeFamily = async (fam: string) => {
    const next = { ...catalog }
    delete next[fam]
    await run(() => libraryApi.updateTopics({ topicCatalog: next }), `已删除大类「${fam}」`)
  }

  const addTopic = async () => {
    const name = newTopic.trim()
    if (!name || !activeFamily || topics.includes(name)) return
    const next = { ...catalog, [activeFamily]: [...topics, name] }
    const ok = await run(() => libraryApi.updateTopics({ topicCatalog: next }), `已添加主题「${name}」`)
    if (ok) setNewTopic('')
  }

  const commitRenameTopic = async (from: string) => {
    const to = topicDraft.trim()
    if (!to || to === from) {
      setRenamingTopic(null)
      return
    }
    const ok = await run(() => libraryApi.updateTopics({ renameTopic: { from, to } }), `已将主题「${from}」重命名为「${to}」`)
    if (ok) setRenamingTopic(null)
  }

  const moveTopic = async (tp: string, targetFamily: string) => {
    if (!activeFamily || !targetFamily || targetFamily === activeFamily) return
    const next: Record<string, string[]> = {
      ...catalog,
      [activeFamily]: topics.filter((x) => x !== tp),
      [targetFamily]: [...(catalog[targetFamily] ?? []).filter((x) => x !== tp), tp],
    }
    await run(() => libraryApi.updateTopics({ topicCatalog: next }), `已将「${tp}」移至「${targetFamily}」`)
  }

  const removeTopic = async (tp: string) => {
    const count = topicCounts.get(tp) ?? 0
    if (count > 0) return
    const next = { ...catalog, [activeFamily]: topics.filter((x) => x !== tp) }
    await run(() => libraryApi.updateTopics({ topicCatalog: next }), `已移除主题「${tp}」`)
  }

  return (
    <DQDialog open title="管理八股分类目录" onClose={onClose} width={760}>
      <div className="grid min-h-[400px] grid-cols-1 gap-4 sm:grid-cols-[220px_1fr]">
        <div className="flex flex-col gap-2 border-r border-dq-line pr-3">
          <div className="flex gap-1.5">
            <DQInput
              value={newFamily}
              onChange={(e) => setNewFamily(e.target.value)}
              placeholder="新增大类"
              className="!py-1.5 text-[12px]"
            />
            <DQButton prominent disabled={!newFamily.trim()} onClick={() => void addFamily()}>
              添加
            </DQButton>
          </div>
          <div className="flex-1 space-y-1 overflow-y-auto">
            {families.map((fam) => {
              const famTotal = (catalog[fam] ?? []).reduce((acc, tp) => acc + (topicCounts.get(tp) ?? 0), 0)
              return (
                <div
                  key={fam}
                  onClick={() => {
                    setSelectedFamily(fam)
                    setRenamingFamily(false)
                    setRenamingTopic(null)
                  }}
                  className={`flex items-center justify-between gap-2 rounded-[7px] px-2.5 py-1.5 text-[12.5px] cursor-pointer ${
                    fam === activeFamily
                      ? 'bg-dq-soft font-semibold text-dq-accent'
                      : 'text-dq-ink hover:bg-dq-hover'
                  }`}
                >
                  <span className="truncate">{fam}</span>
                  <span className="dq-tabular shrink-0 text-[11px] text-dq-secondary">
                    {(catalog[fam] ?? []).length} 类 · {famTotal} 题
                  </span>
                </div>
              )
            })}
          </div>
        </div>

        <div className="flex flex-col gap-3">
          {activeFamily ? (
            <>
              <div className="flex flex-wrap items-center justify-between gap-2">
                {renamingFamily ? (
                  <div className="flex flex-1 items-center gap-1.5">
                    <DQInput
                      autoFocus
                      value={familyDraft}
                      onChange={(e) => setFamilyDraft(e.target.value)}
                      onKeyDown={(e) => {
                        if (e.key === 'Enter') void commitRenameFamily()
                        if (e.key === 'Escape') setRenamingFamily(false)
                      }}
                      className="!py-1 text-[13px]"
                    />
                    <DQButton prominent onClick={() => void commitRenameFamily()}>
                      保存
                    </DQButton>
                    <DQButton onClick={() => setRenamingFamily(false)}>取消</DQButton>
                  </div>
                ) : (
                  <div className="flex items-center gap-2">
                    <div className="text-[14px] font-semibold text-dq-ink">{activeFamily}</div>
                    <DQIconButton
                      onClick={() => {
                        setFamilyDraft(activeFamily)
                        setRenamingFamily(true)
                      }}
                      title="重命名大类"
                    >
                      <Pencil className="h-3 w-3" />
                    </DQIconButton>
                  </div>
                )}
                {topics.length === 0 && !renamingFamily && (
                  <DQButton destructive onClick={() => void removeFamily(activeFamily)}>
                    删除空大类
                  </DQButton>
                )}
              </div>
              <div className="flex gap-2">
                <DQInput
                  value={newTopic}
                  onChange={(e) => setNewTopic(e.target.value)}
                  onKeyDown={(e) => {
                    if (e.key === 'Enter') void addTopic()
                  }}
                  placeholder={`在「${activeFamily}」下新增具体小类（如 计算机网络、RocketMQ）…`}
                />
                <DQButton prominent disabled={!newTopic.trim()} onClick={() => void addTopic()}>
                  添加小类
                </DQButton>
              </div>
              <div className="space-y-1.5 overflow-y-auto max-h-[290px] pr-1">
                {topics.map((tp) => {
                  const count = topicCounts.get(tp) ?? 0
                  const isEditingThis = renamingTopic === tp
                  return (
                    <div
                      key={tp}
                      className="flex flex-wrap items-center justify-between gap-2 rounded-[8px] border border-dq-line bg-dq-canvas px-2.5 py-1.5 text-[12px]"
                    >
                      {isEditingThis ? (
                        <div className="flex flex-1 items-center gap-1.5">
                          <DQInput
                            autoFocus
                            value={topicDraft}
                            onChange={(e) => setTopicDraft(e.target.value)}
                            onKeyDown={(e) => {
                              if (e.key === 'Enter') void commitRenameTopic(tp)
                              if (e.key === 'Escape') setRenamingTopic(null)
                            }}
                            className="!py-0.5 text-[12px]"
                          />
                          <DQButton prominent onClick={() => void commitRenameTopic(tp)}>
                            保存
                          </DQButton>
                          <DQButton onClick={() => setRenamingTopic(null)}>取消</DQButton>
                        </div>
                      ) : (
                        <>
                          <div className="flex min-w-0 items-center gap-2">
                            <span className="truncate font-medium text-dq-ink">{tp}</span>
                            <span className="dq-tabular rounded-full bg-dq-surface px-1.5 py-0.5 text-[10.5px] text-dq-secondary">
                              {count} 题
                            </span>
                          </div>
                          <div className="flex items-center gap-1.5">
                            {families.length > 1 && (
                              <select
                                aria-label={`移动主题 ${tp} 到其他大类`}
                                value={activeFamily}
                                onChange={(e) => void moveTopic(tp, e.target.value)}
                                className="max-w-[110px] truncate rounded-[6px] border border-dq-line bg-dq-surface px-1.5 py-0.5 text-[11px] text-dq-secondary outline-none"
                                title="移动到其他大类"
                              >
                                {families.map((f) => (
                                  <option key={f} value={f}>
                                    {f === activeFamily ? '移至…' : f}
                                  </option>
                                ))}
                              </select>
                            )}
                            <DQIconButton
                              onClick={() => {
                                setRenamingTopic(tp)
                                setTopicDraft(tp)
                              }}
                              title="重命名主题（同步更新该主题下所有题目）"
                            >
                              <Pencil className="h-3 w-3" />
                            </DQIconButton>
                            <DQIconButton
                              disabled={count > 0}
                              onClick={() => void removeTopic(tp)}
                              title={count > 0 ? `该主题下仍有 ${count} 道题，请先改名或迁移题目` : '删除空主题'}
                            >
                              <Trash2 className={`h-3 w-3 ${count > 0 ? 'text-dq-secondary/40' : 'text-dq-danger'}`} />
                            </DQIconButton>
                          </div>
                        </>
                      )}
                    </div>
                  )
                })}
              </div>
            </>
          ) : (
            <p className="text-[13px] text-dq-secondary">请先新增一个八股大类。</p>
          )}
        </div>
      </div>
    </DQDialog>
  )
}

function NewDocModal({
  docKind,
  defaultEntityId,
  onClose,
}: {
  docKind: 'project' | 'experience'
  defaultEntityId?: string
  onClose: () => void
}) {
  const snapshot = useLibraryStore((s) => s.snapshot)!
  const run = useLibraryStore((s) => s.run)
  const openTab = useLibraryStore((s) => s.openTab)

  const entities = docKind === 'project' ? snapshot.bank.projects ?? [] : snapshot.bank.experiences ?? []
  const [entityId, setEntityId] = useState(defaultEntityId || entities[0]?.id || '')
  const [title, setTitle] = useState('')
  const [file, setFile] = useState<File | null>(null)
  const fileRef = useRef<HTMLInputElement>(null)

  const handleSubmit = async () => {
    if (!entityId) return
    const snap = file
      ? await run(
          () => libraryApi.uploadDocFile(docKind, entityId, file, title.trim() || undefined),
          '已上传全景文档',
        )
      : await run(
          () =>
            libraryApi.createDoc(
              docKind,
              entityId,
              title.trim() || '全景学习文档',
              `# ${title.trim() || '全景学习文档'}\n\n## 一、核心架构与链路\n\n`,
            ),
          '已创建全景文档',
        )
    if (snap?.createdDocId) {
      openTab(
        { kind: docKind === 'project' ? 'projectDoc' : 'experienceDoc', id: snap.createdDocId },
        { newTab: true },
      )
      onClose()
    }
  }

  return (
    <DQDialog
      open
      title={docKind === 'project' ? '新建 / 上传项目文档' : '新建 / 上传实习正职文档'}
      onClose={onClose}
      width={440}
      footer={
        <>
          <DQButton onClick={onClose}>取消</DQButton>
          <DQButton prominent disabled={!entityId || (!title.trim() && !file)} onClick={() => void handleSubmit()}>
            {file ? '上传并打开' : '创建并打开'}
          </DQButton>
        </>
      }
    >
      <div className="space-y-3">
        <div>
          <FieldLabel>{docKind === 'project' ? '归属项目' : '归属经历'}</FieldLabel>
          {entities.length === 0 ? (
            <p className="text-[12.5px] text-dq-danger">请先在左侧分类栏创建一个项目或经历。</p>
          ) : (
            <select
              value={entityId}
              onChange={(e) => setEntityId(e.target.value)}
              className="w-full rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-[13px] text-dq-ink outline-none"
            >
              {entities.map((e) => (
                <option key={e.id} value={e.id}>
                  {e.name}
                </option>
              ))}
            </select>
          )}
        </div>
        <div>
          <FieldLabel>文档标题</FieldLabel>
          <DQInput value={title} onChange={(e) => setTitle(e.target.value)} placeholder="如：OrderFlow 全景架构与压测复盘" />
        </div>
        <div>
          <FieldLabel>上传本地 Markdown 文件</FieldLabel>
          <input
            ref={fileRef}
            type="file"
            accept=".md,.markdown,.txt"
            className="hidden"
            onChange={(e) => {
              const f = e.target.files?.[0] ?? null
              setFile(f)
              if (f && !title.trim()) setTitle(f.name.replace(/\.[^.]+$/, ''))
            }}
          />
          <DQButton icon={<Upload className="h-3.5 w-3.5" />} onClick={() => fileRef.current?.click()}>
            {file ? `已选择：${file.name}` : '选择 .md 文件'}
          </DQButton>
        </div>
      </div>
    </DQDialog>
  )
}

function NewPersonalInterviewModal({
  initialPreviousInterviewId,
  onClose,
}: {
  initialPreviousInterviewId?: string
  onClose: () => void
}) {
  const snapshot = useLibraryStore((s) => s.snapshot)!
  const run = useLibraryStore((s) => s.run)
  const setSelectedPI = useLibraryStore((s) => s.setSelectedPersonalInterviewId)
  const setScope = useLibraryStore((s) => s.setScope)
  const openTab = useLibraryStore((s) => s.openTab)
  const aiProfiles = useInterviewStore((s) => s.aiProfiles)
  const interviewOverview = useInterviewStore((s) => s.overview)
  const interviewLoading = useInterviewStore((s) => s.loading)
  const loadInterview = useInterviewStore((s) => s.load)
  const activeAIProfile = aiProfiles?.profiles.find((p) => p.id === aiProfiles.activeID)
  const modelReady = Boolean(activeAIProfile?.model)
  const jobDescriptions = interviewOverview?.jobDescriptions ?? []
  const existingPersonalInterviews = snapshot.bank.personal_interviews ?? []
  const initialPrev = initialPreviousInterviewId
    ? existingPersonalInterviews.find((p) => p.id === initialPreviousInterviewId)
    : undefined

  useEffect(() => {
    if (!interviewOverview && !interviewLoading) {
      void loadInterview()
    }
  }, [interviewOverview, interviewLoading, loadInterview])

  const categories = resolvedPersonalCategories(snapshot.bank)
  const [step, setStep] = useState<1 | 2>(1)
  const [company, setCompany] = useState(initialPrev?.company ?? '')
  const [role, setRole] = useState(initialPrev?.role || '后端研发')
  const [round, setRound] = useState(initialPrev ? nextPersonalRoundLabel(initialPrev.round) : '一面')
  const [date, setDate] = useState(() => formatLocalDayKey(new Date()))
  const [category, setCategory] = useState(initialPrev?.category || categories[0] || '日常实习')
  const [result, setResult] = useState('待结果')
  const [jdId, setJdId] = useState(initialPrev?.jd_id ?? '')
  const [previousInterviewId, setPreviousInterviewId] = useState(initialPrev?.id ?? '')
  const [notes, setNotes] = useState('')
  const [rawText, setRawText] = useState('')
  const [items, setItems] = useState<PersonalInterviewItem[]>([])
  const [extracting, setExtracting] = useState(false)
  const [rematching, setRematching] = useState(false)
  const [error, setError] = useState('')
  const [linkingIdx, setLinkingIdx] = useState<number | null>(null)

  const qMap = new Map(snapshot.bank.questions.map((q) => [q.id, q]))

  const handleExtract = async (useAi: boolean) => {
    if (!rawText.trim()) return setError('请先粘贴个人面经原文')
    setError('')
    setExtracting(true)
    try {
      const res = await libraryApi.extractPersonalInterview(rawText, useAi)
      if (!res.items || res.items.length === 0) {
        setError('未从原文中提取到有效问题，可直接点「直接保存记录」保留原文，或检查内容')
        return
      }
      setItems(res.items)
      setStep(2)
    } catch (e) {
      setError(e instanceof Error ? e.message : '提取题目失败')
    } finally {
      setExtracting(false)
    }
  }

  const handleRematch = async () => {
    setError('')
    setRematching(true)
    try {
      const res = await libraryApi.rematchPersonalInterview(items)
      setItems(res.items ?? items)
    } catch (e) {
      setError(e instanceof Error ? e.message : '重新匹配失败')
    } finally {
      setRematching(false)
    }
  }

  const canSaveDirectly = Boolean((company.trim() || round.trim()) && (rawText.trim() || notes.trim()))

  const handleSave = async (overrideItems?: PersonalInterviewItem[]) => {
    const sourceItems = overrideItems ?? items
    const cleanItems = sourceItems.filter((it) => it.raw_question.trim().length > 0)
    if (cleanItems.length === 0 && !rawText.trim() && !notes.trim()) {
      return setError('请填写原始面经原文、整体复盘笔记，或至少保留一道题目')
    }
    if (!company.trim() && !round.trim()) {
      return setError('请填写企业名称或面试轮次')
    }
    const snap = await run(
      () =>
        libraryApi.createPersonalInterview({
          company,
          role,
          round,
          date,
          category,
          result,
          jdId,
          previousInterviewId,
          notes,
          rawText,
          projectReviewStatus: 'confirmed',
          items: cleanItems,
        }),
      cleanItems.length > 0 ? '已导入个人面经并更新关联题个人面经次数' : '已保存个人面经记录',
    )
    if (snap) {
      setScope({ kind: 'personalInterviews' })
      if (snap.savedId) {
        setSelectedPI(snap.savedId)
        openTab({ kind: 'personalInterview', id: snap.savedId }, { newTab: true })
      }
      onClose()
    }
  }

  const requestClose = () => {
    if (extracting) return
    if ((rawText.trim() || notes.trim() || items.length > 0) && !window.confirm('当前面经内容尚未保存，确定放弃并关闭吗？')) return
    onClose()
  }

  return (
    <>
      <DQDialog
        open
        title={step === 1 ? '导入个人面经（1/2 · 录入与提取）' : '导入个人面经（2/2 · 标记项目并关联知识库）'}
        onClose={requestClose}
        width={680}
        canvasBody
        footer={
          step === 1 ? (
            <div className="flex w-full flex-wrap items-center gap-2">
              <DQButton disabled={extracting} onClick={requestClose}>
                取消
              </DQButton>
              <span className="flex-1" />
              {extracting && <span className="text-[11.5px] text-dq-secondary">正在提取题目…</span>}
              <DQButton
                disabled={extracting || !canSaveDirectly}
                title="不提取题目，直接保存原始面经原文与复盘笔记"
                onClick={() => void handleSave([])}
              >
                直接保存记录
              </DQButton>
              <DQButton
                prominent={!modelReady}
                disabled={extracting || !rawText.trim() || (!company.trim() && !round.trim())}
                onClick={() => void handleExtract(false)}
              >
                快速本地提取
              </DQButton>
              {modelReady && (
                <DQButton
                  prominent
                  icon={<Sparkles className="h-3.5 w-3.5" />}
                  disabled={extracting || !rawText.trim() || (!company.trim() && !round.trim())}
                  onClick={() => void handleExtract(true)}
                >
                  AI 智能提取题目
                </DQButton>
              )}
            </div>
          ) : (
            <div className="flex w-full flex-wrap items-center gap-2">
              <DQButton onClick={() => setStep(1)}>上一步</DQButton>
              <DQButton
                icon={<Plus className="h-3.5 w-3.5" />}
                onClick={() =>
                  setItems((prev) => [
                    ...prev,
                    { id: `item-${prev.length + 1}`, raw_question: '', linked_question_ids: [], project_ids: [], experience_ids: [] },
                  ])
                }
              >
                手动加一题
              </DQButton>
              <span className="flex-1" />
              <DQButton
                prominent
                disabled={items.every((it) => !it.raw_question.trim()) && !canSaveDirectly}
                onClick={() => void handleSave()}
              >
                确认项目标记并保存
              </DQButton>
            </div>
          )
        }
      >
        <div className="space-y-3">
          <div className="rounded-[8px] bg-dq-soft/65 px-3 py-2 text-[11.5px] text-dq-secondary">
            所有问题全部独立保留在个人面经模块，仅关联知识库已有题（不新建题库题）；被关联题自动累计个人面经次数并在排序中优先级最高。
          </div>

          {step === 1 ? (
            <>
              <div className="grid grid-cols-3 gap-2">
                <div>
                  <FieldLabel>企业名称</FieldLabel>
                  <DQInput value={company} onChange={(e) => setCompany(e.target.value)} placeholder="如：字节跳动" autoFocus />
                </div>
                <div>
                  <FieldLabel>面试岗位</FieldLabel>
                  <DQInput value={role} onChange={(e) => setRole(e.target.value)} />
                </div>
                <div>
                  <FieldLabel>轮次</FieldLabel>
                  <DQInput value={round} onChange={(e) => setRound(e.target.value)} placeholder="一面/二面/HR" />
                </div>
              </div>
              <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
                <div>
                  <FieldLabel>面试日期</FieldLabel>
                  <DQInput type="date" value={date} onChange={(e) => setDate(e.target.value)} />
                </div>
                <div>
                  <FieldLabel>分类</FieldLabel>
                  <select
                    value={category}
                    onChange={(e) => setCategory(e.target.value)}
                    className="w-full rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-[13px] text-dq-ink outline-none"
                  >
                    <option value="">未分类</option>
                    {categories.map((cat) => (
                      <option key={cat} value={cat}>
                        {cat}
                      </option>
                    ))}
                  </select>
                </div>
                <div>
                  <FieldLabel>面试结果</FieldLabel>
                  <select
                    value={result}
                    onChange={(e) => setResult(e.target.value)}
                    className="w-full rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-[13px] text-dq-ink outline-none"
                  >
                    <option value="待结果">待结果</option>
                    <option value="通过">通过</option>
                    <option value="未通过">未通过</option>
                  </select>
                </div>
                <div>
                  <FieldLabel>关联岗位 JD（可选）</FieldLabel>
                  <select
                    value={jdId}
                    disabled={jobDescriptions.length === 0}
                    onChange={(e) => {
                      const nextId = e.target.value
                      setJdId(nextId)
                      const jd = jobDescriptions.find((j) => j.id === nextId)
                      if (jd) {
                        if (!company.trim() && jd.company) setCompany(jd.company)
                        if ((!role.trim() || role === '后端研发') && jd.role) setRole(jd.role)
                      }
                    }}
                    className="w-full rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-[13px] text-dq-ink outline-none disabled:opacity-60"
                  >
                    <option value="">{jobDescriptions.length === 0 ? '暂无已保存 JD' : '不关联'}</option>
                    {jobDescriptions.map((jd) => (
                      <option key={jd.id} value={jd.id}>
                        {jdDisplayTitle(jd)}
                      </option>
                    ))}
                  </select>
                </div>
              </div>
              {existingPersonalInterviews.length > 0 && (
                <div>
                  <FieldLabel>衔接上一轮面试（可选）</FieldLabel>
                  <select
                    value={previousInterviewId}
                    onChange={(e) => {
                      const nextId = e.target.value
                      setPreviousInterviewId(nextId)
                      const prev = existingPersonalInterviews.find((p) => p.id === nextId)
                      if (prev) {
                        if (!company.trim() && prev.company) setCompany(prev.company)
                        if ((!role.trim() || role === '后端研发') && prev.role) setRole(prev.role)
                        if (!round.trim() || round === '一面') setRound(nextPersonalRoundLabel(prev.round))
                        if (!jdId && prev.jd_id) setJdId(prev.jd_id)
                        if (prev.category) setCategory(prev.category)
                      }
                    }}
                    className="w-full rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-[13px] text-dq-ink outline-none"
                  >
                    <option value="">不串联（新面试流程）</option>
                    {existingPersonalInterviews.map((prev) => (
                      <option key={prev.id} value={prev.id}>
                        {personalInterviewTitle(prev)}
                        {personalInterviewDate(prev) ? ` (${personalInterviewDate(prev)})` : ''}
                      </option>
                    ))}
                  </select>
                </div>
              )}
              <div>
                <FieldLabel>原始面经原文</FieldLabel>
                <DQTextarea
                  rows={8}
                  value={rawText}
                  onChange={(e) => setRawText(e.target.value)}
                  placeholder="粘贴真实面试问题清单、录音转写或速记…"
                />
              </div>
              <div>
                <FieldLabel>整体复盘笔记</FieldLabel>
                <DQTextarea rows={2} value={notes} onChange={(e) => setNotes(e.target.value)} placeholder="记录回答亮点与薄弱环节…" />
              </div>
            </>
          ) : (
            <div className="space-y-2.5">
              <div className="flex flex-wrap items-center justify-between gap-2 rounded-[8px] border border-dq-accent/25 bg-dq-surface px-3 py-2 text-[12px]">
                <span className="text-dq-ink">
                  已提取 <strong>{items.length}</strong> 题：请逐题标记关联的项目/经历，再核对关联的知识库题
                </span>
                <DQButton
                  disabled={rematching}
                  icon={<RefreshCw className="h-3.5 w-3.5" />}
                  onClick={() => void handleRematch()}
                >
                  按已标项目重新匹配题库
                </DQButton>
              </div>

              <div className="max-h-[400px] space-y-2.5 overflow-y-auto pr-1">
                {items.map((item, idx) => {
                  const linked = personalItemLinkedIds(item)
                    .map((id) => qMap.get(id))
                    .filter((q): q is BankQuestion => Boolean(q))
                  return (
                    <div
                      key={item.id || idx}
                      className="space-y-2 rounded-[10px] border border-dq-line bg-dq-surface p-3"
                    >
                      <div className="flex items-center gap-2">
                        <span className="dq-tabular shrink-0 rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-semibold text-dq-accent">
                          {String(idx + 1).padStart(2, '0')}
                        </span>
                        <DQInput
                          value={item.raw_question}
                          onChange={(e) =>
                            setItems((prev) =>
                              prev.map((it, i) => (i === idx ? { ...it, raw_question: e.target.value } : it)),
                            )
                          }
                          placeholder="面试官主问（问题点）"
                        />
                        <DQIconButton
                          title="移除本题"
                          onClick={() => setItems((prev) => prev.filter((_, i) => i !== idx))}
                        >
                          <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
                        </DQIconButton>
                      </div>

                      <div className="space-y-2 pl-2">
                        {personalItemFollowupsEditable(item).map((fu, fIdx) => (
                          <div key={fIdx} className="space-y-1">
                            <div className="flex items-center gap-1.5">
                              <span className="dq-tabular w-11 shrink-0 text-[10.5px] font-medium text-dq-secondary">
                                追问 {fIdx + 1}
                              </span>
                              <DQInput
                                value={fu.q}
                                onChange={(e) =>
                                  setItems((prev) =>
                                    prev.map((it, i) => {
                                      if (i !== idx) return it
                                      const nextF = personalItemFollowupsEditable(it)
                                      nextF[fIdx] = { ...nextF[fIdx], q: e.target.value }
                                      return { ...it, followups: nextF }
                                    }),
                                  )
                                }
                                placeholder="输入现场追问…"
                                className="!py-1 text-[12px]"
                              />
                              <DQIconButton
                                title="删除该条追问"
                                onClick={() =>
                                  setItems((prev) =>
                                    prev.map((it, i) =>
                                      i !== idx
                                        ? it
                                        : { ...it, followups: personalItemFollowupsEditable(it).filter((_, j) => j !== fIdx) },
                                    ),
                                  )
                                }
                              >
                                <X className="h-3 w-3 text-dq-secondary" />
                              </DQIconButton>
                            </div>
                            <div className="pl-12">
                              <DQInput
                                value={fu.a ?? ''}
                                onChange={(e) =>
                                  setItems((prev) =>
                                    prev.map((it, i) => {
                                      if (i !== idx) return it
                                      const nextF = personalItemFollowupsEditable(it)
                                      nextF[fIdx] = { ...nextF[fIdx], a: e.target.value }
                                      return { ...it, followups: nextF }
                                    }),
                                  )
                                }
                                placeholder="追问回答（可选）…"
                                className="!py-1 text-[11.5px]"
                              />
                            </div>
                          </div>
                        ))}
                        <button
                          type="button"
                          onClick={() =>
                            setItems((prev) =>
                              prev.map((it, i) =>
                                i !== idx ? it : { ...it, followups: [...personalItemFollowupsEditable(it), { q: '', a: '' }] },
                              ),
                            )
                          }
                          className="inline-flex items-center gap-1 text-[11px] font-medium text-dq-accent hover:underline cursor-pointer"
                        >
                          <Plus className="h-3 w-3" />
                          添加现场追问
                        </button>
                      </div>

                      {(snapshot.bank.projects.length > 0 || snapshot.bank.experiences.length > 0) && (
                        <div className="space-y-1">
                          <div className="text-[10.5px] text-dq-secondary">
                            关联项目 / 实习正职
                          </div>
                          <div className="flex flex-wrap gap-1.5">
                            {snapshot.bank.projects.map((p) => {
                              const on = (item.project_ids ?? []).includes(p.id)
                              return (
                                <button
                                  key={p.id}
                                  type="button"
                                  onClick={() =>
                                    setItems((prev) =>
                                      prev.map((it, i) =>
                                        i !== idx
                                          ? it
                                          : {
                                              ...it,
                                              project_ids: on
                                                ? (it.project_ids ?? []).filter((x) => x !== p.id)
                                                : [...(it.project_ids ?? []), p.id],
                                            },
                                      ),
                                    )
                                  }
                                  className={`rounded-full border px-2.5 py-0.5 text-[11px] cursor-pointer ${
                                    on
                                      ? 'border-dq-accent/50 bg-dq-accent/15 font-semibold text-dq-accent'
                                      : 'border-dq-line bg-dq-canvas text-dq-ink/80 hover:bg-dq-hover'
                                  }`}
                                >
                                  项目 · {p.name}
                                </button>
                              )
                            })}
                            {snapshot.bank.experiences.map((e) => {
                              const on = (item.experience_ids ?? []).includes(e.id)
                              return (
                                <button
                                  key={e.id}
                                  type="button"
                                  onClick={() =>
                                    setItems((prev) =>
                                      prev.map((it, i) =>
                                        i !== idx
                                          ? it
                                          : {
                                              ...it,
                                              experience_ids: on
                                                ? (it.experience_ids ?? []).filter((x) => x !== e.id)
                                                : [...(it.experience_ids ?? []), e.id],
                                            },
                                      ),
                                    )
                                  }
                                  className={`rounded-full border px-2.5 py-0.5 text-[11px] cursor-pointer ${
                                    on
                                      ? 'border-dq-accent/50 bg-dq-accent/15 font-semibold text-dq-accent'
                                      : 'border-dq-line bg-dq-canvas text-dq-ink/80 hover:bg-dq-hover'
                                  }`}
                                >
                                  经历 · {e.name}
                                </button>
                              )
                            })}
                          </div>
                        </div>
                      )}

                      <div className="flex flex-wrap items-center justify-between gap-2 text-[11.5px]">
                        <span className={linked.length ? 'font-medium text-dq-accent' : 'text-dq-secondary'}>
                          {linked.length
                            ? '已关联：' + linked.map((q) => `${questionDisplayID(q)} ${q.title}`).join('；')
                            : '知识库关联：无（仅个人面经单独保留）'}
                        </span>
                        <DQButton
                          icon={<Link2 className="h-3 w-3" />}
                          className="!px-2.5 !py-1 !text-[11px]"
                          onClick={() => setLinkingIdx(idx)}
                        >
                          {linked.length ? '修改关联' : '关联知识库题'}
                        </DQButton>
                      </div>

                      <DQInput
                        value={item.note ?? ''}
                        onChange={(e) =>
                          setItems((prev) =>
                            prev.map((it, i) => (i === idx ? { ...it, note: e.target.value } : it)),
                          )
                        }
                        placeholder="可选备注 / 追问记录…"
                      />
                    </div>
                  )
                })}
              </div>
            </div>
          )}

          {error && <FieldError message={error} />}
        </div>
      </DQDialog>

      {linkingIdx !== null && items[linkingIdx] && (
        <PersonalQuestionLinkDialog
          questions={snapshot.bank.questions}
          rawQuestion={items[linkingIdx].raw_question}
          projectIds={items[linkingIdx].project_ids ?? []}
          experienceIds={items[linkingIdx].experience_ids ?? []}
          initialSelectedIds={personalItemLinkedIds(items[linkingIdx])}
          onClose={() => setLinkingIdx(null)}
          onSave={(picked) => {
            setItems((prev) =>
              prev.map((it, i) => {
                if (i !== linkingIdx) return it
                const nextProj = new Set(it.project_ids ?? [])
                const nextExp = new Set(it.experience_ids ?? [])
                for (const qid of picked) {
                  const q = qMap.get(qid)
                  if (q?.section === '项目' && q.project_id) nextProj.add(q.project_id)
                  if (q?.section === '实习/正职' && q.experience_id) nextExp.add(q.experience_id)
                }
                return {
                  ...it,
                  question_id: picked[0] ?? '',
                  linked_question_ids: picked,
                  project_ids: Array.from(nextProj),
                  experience_ids: Array.from(nextExp),
                }
              }),
            )
          }}
        />
      )}
    </>
  )
}
