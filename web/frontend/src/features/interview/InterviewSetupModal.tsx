import { useEffect, useRef, useState } from 'react'
import { Bookmark, Copy, FolderOpen, Sparkles, TriangleAlert } from 'lucide-react'
import {
  DQButton,
  DQCard,
  DQDialog,
  DQInput,
  DQSegmented,
  DQSwitch,
  DQTextarea,
  FieldLabel,
} from '@/components/dq'
import { interviewApi } from '@/lib/interviewApi'
import { jdDisplayTitle } from '@/lib/interviewTypes'
import { formatLocalDayKey } from '@/lib/quotaTypes'
import { useAppStore } from '@/stores/useAppStore'
import { useInterviewStore } from '@/stores/useInterviewStore'
import { useLibraryStore } from '@/stores/useLibraryStore'

type Mode = 'interview' | 'memorization'
type SourceMode = 'daily' | 'ai'
type InitialSource = 'daily' | 'jd' | 'ai'
type GenerationMode = 'select' | 'generate'
type CandidatePool = 'all' | 'memorization' | 'starred' | 'none'
type JDExecutionMode = 'direct' | 'external'

const CUSTOM_PRESETS = [
  { label: '八股拷打项目', text: '结合底层八股原理，围绕已选项目出连环深挖题，每题优先联动项目实现与相关底层考点。' },
  { label: '高频原理深挖', text: '聚焦高频核心考点与底层实现机制，重点考察边界条件、性能权衡与故障兜底。' },
  { label: '标星变式追问', text: '围绕已标记重点题进行变式延伸与连环追问，强化薄弱环节。' },
  { label: '岗位业务扩充', text: '围绕目标岗位核心职责与业务场景，结合我已选项目的技术栈，系统扩充核心技术方案、架构设计与面试应对思路，不重复基础八股。' },
] as const

interface TargetedDraft {
  role: string
  projectIds: string[]
  experienceIds: string[]
  sections: string[]
  source: SourceMode
  generationMode: GenerationMode
  customPool: CandidatePool
  selectedJdId: string
  jdCompany: string
  jobDescription: string
  customTitle: string
  customRequirement: string
  aiTargetCount: number
  touchedTargetCount: boolean
  jdExecMode: JDExecutionMode
  jdCopiedInfo: string
}

let lastTargetedDraft: TargetedDraft | null = null

function detectExternalGenerationMode(raw: string, fallback: GenerationMode): GenerationMode {
  const clean = raw.replace(/^\uFEFF/, '').trim()
  if (!clean) return fallback
  const fenced = clean.match(/```(?:json)?\s*([\s\S]*?)```/i)
  const candidate = fenced ? fenced[1].trim() : clean
  const start = candidate.indexOf('{')
  const end = candidate.lastIndexOf('}')
  if (start < 0 || end <= start) return fallback
  try {
    const obj = JSON.parse(candidate.slice(start, end + 1)) as Record<string, unknown>
    const hasGen = Array.isArray(obj.questions) && obj.questions.length > 0
    const hasSel =
      (Array.isArray(obj.selected) && obj.selected.length > 0) ||
      (Array.isArray(obj.selected_ids) && obj.selected_ids.length > 0)
    if (hasGen && !hasSel) return 'generate'
    if (hasSel && !hasGen) return 'select'
  } catch {
    // Incomplete or non-JSON paste while editing; keep current mode.
  }
  return fallback
}

function Choices({
  label,
  options,
  selected,
  change,
}: {
  label: string
  options: { id: string; name: string }[]
  selected: string[]
  change: (ids: string[]) => void
}) {
  if (!options.length) return null
  return (
    <div className="min-w-0">
      <FieldLabel>{label}</FieldLabel>
      <DQCard radius={10} className="space-y-1.5 p-3">
        {options.map(({ id, name }) => (
          <label key={id} className="flex cursor-pointer items-center gap-1.5">
            <input
              type="checkbox"
              className="size-4 shrink-0 accent-dq-accent"
              checked={selected.includes(id)}
              onChange={(e) => change(e.target.checked ? [...selected, id] : selected.filter((x) => x !== id))}
            />
            <span className="break-words">{name}</span>
          </label>
        ))}
      </DQCard>
    </div>
  )
}

function Quantity({
  label,
  value,
  change,
  min = 0,
  max = 100,
}: {
  label: string
  value: number
  change: (n: number) => void
  min?: number
  max?: number
}) {
  return (
    <label className="flex items-center justify-between gap-2 text-[12px] text-dq-secondary">
      {label}
      <span className="flex items-center gap-1 text-[13px] font-medium text-dq-ink">
        {label === '背诵日程' ? 'D' : label === '到期复述上限' ? '最多' : ''}
        <input
          aria-label={label}
          type="number"
          min={min}
          max={max}
          value={Number.isNaN(value) ? '' : value}
          className="dq-tabular w-16 rounded-md border border-dq-line bg-dq-canvas px-1.5 py-1 text-right"
          onChange={(e) => change(e.target.valueAsNumber)}
          onBlur={() => change(Number.isFinite(value) ? Math.min(max, Math.max(min, Math.round(value))) : min)}
        />
        {label !== '背诵日程' && '题'}
      </span>
    </label>
  )
}

export function InterviewSetupModal({
  initialMode,
  initialSource,
  preselectedJdId,
  onClose,
}: {
  initialMode: Mode
  initialSource?: InitialSource
  preselectedJdId?: string
  onClose: () => void
}) {
  const overview = useInterviewStore((s) => s.overview)
  const aiProfiles = useInterviewStore((s) => s.aiProfiles)
  const bank = useLibraryStore((s) => s.snapshot?.bank)
  const showToast = useAppStore((s) => s.showToast)
  const jds = overview?.jobDescriptions ?? []
  const today = overview?.memorizations.find((m) => m.day === formatLocalDayKey(new Date()))
  const todayDaily = overview?.memorizations.find(
    (m) =>
      m.day === formatLocalDayKey(new Date()) &&
      !['jd', 'custom', 'ai_select', 'ai_generate'].includes(m.source_mode ?? ''),
  )
  const prior = initialMode === 'memorization' ? todayDaily : undefined
  const projects = bank?.projects ?? []
  const experiences = bank?.experiences ?? []
  const memo = initialMode === 'memorization'
  const available = ['项目', '八股']
  if (experiences.length || bank?.questions.some((q) => q.section === '实习/正职')) available.unshift('实习/正职')
  if (memo) available.push('算法')
  const matchedInitialJD = preselectedJdId
    ? jds.find((j) => j.id === preselectedJdId)
    : initialSource === 'jd'
      ? jds[0]
      : undefined
  const activeAIProfile = aiProfiles?.profiles.find((p) => p.id === aiProfiles.activeID)
  const restoreDraft = memo && !preselectedJdId && initialSource !== 'jd' ? lastTargetedDraft : null
  const [role, setRole] = useState(
    restoreDraft?.role ||
      (matchedInitialJD?.role && (preselectedJdId || initialSource === 'jd') ? matchedInitialJD.role : '') ||
      prior?.role ||
      overview?.config.default_role ||
      '后端工程师',
  )
  const [projectIds, setProjects] = useState(restoreDraft?.projectIds ?? prior?.projects ?? projects.map((p) => p.id))
  const [experienceIds, setExperiences] = useState(
    restoreDraft?.experienceIds ?? prior?.experiences ?? experiences.map((p) => p.id),
  )
  const [sections, setSections] = useState(
    restoreDraft?.sections ?? prior?.sections ?? available.filter((s) => s !== '算法'),
  )
  const [source, setSource] = useState<SourceMode>(
    memo && (initialSource === 'jd' || initialSource === 'ai' || Boolean(preselectedJdId))
      ? 'ai'
      : (restoreDraft?.source ?? 'daily'),
  )
  const [generationMode, setGenerationMode] = useState<GenerationMode>(restoreDraft?.generationMode ?? 'select')
  const [selectedJdId, setSelectedJdId] = useState<string>(
    restoreDraft
      ? restoreDraft.selectedJdId
      : preselectedJdId
        ? (matchedInitialJD?.id ?? '__new__')
        : initialSource === 'jd'
          ? (matchedInitialJD?.id ?? '__new__')
          : '__none__',
  )
  const [jdCompany, setJdCompany] = useState(restoreDraft?.jdCompany ?? matchedInitialJD?.company ?? '')
  const [jobDescription, setJobDescription] = useState(restoreDraft?.jobDescription ?? matchedInitialJD?.content ?? '')
  const [customTitle, setCustomTitle] = useState(restoreDraft?.customTitle ?? '')
  const [customRequirement, setCustomRequirement] = useState(restoreDraft?.customRequirement ?? '')
  const [customPool, setCustomPool] = useState<CandidatePool>(restoreDraft?.customPool ?? 'all')
  const [aiTargetCount, setAiTargetCount] = useState(restoreDraft?.aiTargetCount ?? 20)
  const [touchedTargetCount, setTouchedTargetCount] = useState(restoreDraft?.touchedTargetCount ?? false)
  const [jdExecMode, setJdExecMode] = useState<JDExecutionMode>(
    restoreDraft?.jdExecMode ?? (activeAIProfile?.model ? 'direct' : 'external'),
  )
  const [jdExternalResponse, setJdExternalResponse] = useState('')
  const [importedFileName, setImportedFileName] = useState('')
  const [jdCopiedInfo, setJdCopiedInfo] = useState(restoreDraft?.jdCopiedInfo ?? '')
  const fileInputRef = useRef<HTMLInputElement | null>(null)
  const [total, setTotal] = useState(prior?.total || Number(overview?.config.questions_per_session) || 24)
  const [reviews, setReviews] = useState(prior?.review_limit ?? 8)
  const [sprint, setSprint] = useState(prior?.fresh != null)
  const [fresh, setFresh] = useState(prior?.fresh ?? 16)
  const [ratio, setRatio] = useState(Math.round((prior?.ratio ?? 0.5) * 100))
  const [day, setDay] = useState(1)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const count = bank?.memorization_bank_ids?.length ?? 0
  const starredSet = new Set(bank?.starred_question_ids ?? [])
  const memoSet = new Set(bank?.memorization_bank_ids ?? [])
  const active = sections.filter((s) => available.includes(s))
  const isAIMode = memo && source === 'ai'
  const isExternalMode = isAIMode && jdExecMode === 'external'
  const skipCatalog = isAIMode && generationMode === 'generate' && customPool === 'none'
  const activeJDText = selectedJdId === '__none__' ? '' : jobDescription.trim()
  const hasTargetedInput = Boolean(activeJDText || customRequirement.trim())
  const eligibleCount = skipCatalog
    ? 0
    : (bank?.questions ?? []).filter((q) => {
        if (q.status?.toLowerCase() === 'deprecated') return false
        if (customPool === 'memorization' && !memoSet.has(q.id)) return false
        if (customPool === 'starred' && !starredSet.has(q.id)) return false
        const prepared = q.section === '算法' ? (q.solutions?.length ?? 0) > 0 : Boolean(q.answer?.trim())
        if (!prepared || !active.includes(q.section)) return false
        if (q.section === '项目' && !projectIds.includes(q.project_id ?? '')) return false
        if (q.section === '实习/正职' && experiences.length > 0 && !experienceIds.includes(q.experience_id ?? ''))
          return false
        return true
      }).length
  const store = useInterviewStore.getState()
  function viewList(id: string) {
    onClose()
    store.openHistoryItem('mem:' + id)
  }
  function targetedPayload() {
    return {
      generationMode,
      title: customTitle,
      jdId: selectedJdId === '__none__' || selectedJdId === '__new__' ? '' : selectedJdId,
      company: selectedJdId === '__none__' ? '' : jdCompany,
      role,
      jobDescription: activeJDText,
      requirement: customRequirement,
      candidatePool: customPool,
      sections: active,
      projectIds,
      experienceIds,
      maxTotal: aiTargetCount,
    }
  }
  useEffect(() => {
    if (!memo || source !== 'ai') return
    lastTargetedDraft = {
      role,
      projectIds,
      experienceIds,
      sections,
      source,
      generationMode,
      customPool,
      selectedJdId,
      jdCompany,
      jobDescription,
      customTitle,
      customRequirement,
      aiTargetCount,
      touchedTargetCount,
      jdExecMode,
      jdCopiedInfo,
    }
  }, [
    memo,
    source,
    role,
    projectIds,
    experienceIds,
    sections,
    generationMode,
    customPool,
    selectedJdId,
    jdCompany,
    jobDescription,
    customTitle,
    customRequirement,
    aiTargetCount,
    touchedTargetCount,
    jdExecMode,
    jdCopiedInfo,
  ])

  function handleExternalResponseChange(next: string, fileName?: string) {
    setJdExternalResponse(next)
    if (fileName !== undefined) setImportedFileName(fileName)
    const detected = detectExternalGenerationMode(next, generationMode)
    if (detected !== generationMode) setGenerationMode(detected)
    if (next.trim()) setError('')
  }

  async function handleImportJSONFile(file: File | undefined) {
    if (!file) return
    try {
      const content = (await file.text()).replace(/^\uFEFF/, '')
      if (!content.trim()) {
        setError('所选文件内容为空。')
        return
      }
      handleExternalResponseChange(content, file.name)
    } catch (e) {
      setError(e instanceof Error ? `读取 JSON 文件失败：${e.message}` : '读取 JSON 文件失败')
    }
  }

  async function copyExternalPrompt() {
    if (busy || !bank) return
    if (!skipCatalog) {
      if (!active.length) return setError('请至少选择一个分区。')
      if (active.includes('项目') && !projectIds.length) return setError('请选择一个项目，或取消项目分区。')
      if (active.includes('实习/正职') && !experienceIds.length)
        return setError('请选择一段经历，或取消实习/正职分区。')
    }
    if (!hasTargetedInput) return setError('请至少选择/填写目标岗位 JD 或个性化需求之一。')
    setError('')
    setBusy(true)
    try {
      const built = await interviewApi.buildCustomExternalPrompt(targetedPayload())
      await navigator.clipboard.writeText(built.prompt)
      const matched = built.matchedCount ?? 0
      if (built.candidateCount === 0) {
        setJdCopiedInfo(`已复制（仅带项目背景，${built.charCount} 字）`)
      } else if (matched > 0) {
        setJdCopiedInfo(`已复制（参考 ${built.candidateCount} 题，高相关 ${matched} 题，${built.charCount} 字）`)
      } else {
        setJdCopiedInfo(`已复制（参考 ${built.candidateCount} 题，${built.charCount} 字）`)
      }
      showToast('已复制出卷提示词，可粘贴给外部 AI 执行', 'success')
    } catch (e) {
      setError(e instanceof Error ? e.message : '生成外部 AI 提示词失败')
    } finally {
      setBusy(false)
    }
  }
  async function start() {
    if (busy || !bank) return
    if (isAIMode) {
      if (isExternalMode) {
        if (!jdExternalResponse.trim()) return setError('请先粘贴外部 AI 返回的 JSON，或导入 JSON 文件。')
      } else {
        if (!skipCatalog) {
          if (!active.length) return setError('请至少选择一个分区。')
          if (active.includes('项目') && !projectIds.length) return setError('请选择一个项目，或取消项目分区。')
          if (active.includes('实习/正职') && !experienceIds.length)
            return setError('请选择一段经历，或取消实习/正职分区。')
        }
        if (!hasTargetedInput) return setError('请至少选择/填写目标岗位 JD 或个性化需求之一。')
      }
      setBusy(true)
      try {
        const basePayload = targetedPayload()
        const ov = isExternalMode
          ? await interviewApi.importCustomExternalMemorization({ ...basePayload, rawResponse: jdExternalResponse })
          : await interviewApi.createCustomMemorization(basePayload)
        if (lastTargetedDraft) lastTargetedDraft = { ...lastTargetedDraft, jdCopiedInfo: '' }
        store.applyOverview(ov)
        if (ov.memorizationId) viewList(ov.memorizationId)
      } catch (e) {
        setError(e instanceof Error ? e.message : '无法生成 AI 专项试卷')
      } finally {
        setBusy(false)
      }
      return
    }
    if (!active.length) return setError('请至少选择一个分区。')
    if (active.includes('项目') && !projectIds.length) return setError('请选择一个项目，或取消项目分区。')
    if (active.includes('实习/正职') && !experienceIds.length)
      return setError('请选择一段经历，或取消实习/正职分区。')
    const payload = {
      role,
      projectIds,
      experienceIds,
      sections: active,
      planId: '',
      total,
      reviewLimit: reviews,
      ...(sprint ? { newCount: fresh, practicalRatio: ratio / 100 } : {}),
    }
    setBusy(true)
    try {
      const ov = memo
        ? await interviewApi.createMemorization(payload)
        : await interviewApi.startBankSession({
            ...payload,
            mode: 'daily',
            studyDay: day,
            savePlan: true,
          })
      store.applyOverview(ov)
      if (ov.memorizationId) viewList(ov.memorizationId)
      if (ov.sessionId) {
        onClose()
        store.setActiveBankSessionId(ov.sessionId)
      }
    } catch (e) {
      setError(e instanceof Error ? e.message : '无法生成练习')
    } finally {
      setBusy(false)
    }
  }
  const modalTitle = memo ? '直接背诵' : '知识库面试'
  return (
    <DQDialog
      open
      canvasBody
      hideTitleBar
      title={modalTitle}
      width={560}
      maxHeight={isAIMode ? 'min(780px, 94dvh)' : 'min(580px, 92dvh)'}
      onClose={() => {
        if (!busy) onClose()
      }}
      footer={
        <div className="flex w-full flex-wrap items-center gap-2">
          <DQButton disabled={busy} onClick={onClose}>
            取消
          </DQButton>
          <span className="flex-1" />
          {busy && isAIMode && (
            <span className="text-[11.5px] text-dq-secondary">
              {generationMode === 'generate' ? 'AI 出题中…' : '组卷中…'}
            </span>
          )}
          {!busy && memo && today && (
            <DQButton disabled={busy} onClick={() => viewList(today.memorization_id)}>
              查看已有清单
            </DQButton>
          )}
          {!isAIMode && !count ? (
            <DQButton
              prominent
              onClick={() => {
                onClose()
                useLibraryStore.getState().setScope({ kind: 'all' })
                useAppStore.getState().setRoute({ kind: 'library' })
              }}
            >
              前往知识库
            </DQButton>
          ) : (
            <DQButton
              prominent
              disabled={
                busy ||
                (isAIMode && !isExternalMode && ((!skipCatalog && eligibleCount === 0) || !hasTargetedInput)) ||
                (isExternalMode && !jdExternalResponse.trim())
              }
              onClick={start}
            >
              {isAIMode
                ? isExternalMode
                  ? '解析并生成试卷'
                  : busy
                    ? generationMode === 'generate'
                      ? 'AI 出题中…'
                      : '组卷中…'
                    : generationMode === 'generate'
                      ? 'AI 生成联动试卷'
                      : '生成专项试卷'
                : memo
                  ? '生成清单'
                  : '开始面试'}
            </DQButton>
          )}
        </div>
      }
    >
      <fieldset disabled={busy} className="min-w-0 space-y-3.5 text-[13px]" onChange={() => setError('')}>
        <h2 className="text-[20px] font-semibold">{modalTitle}</h2>
        <div className="flex items-center gap-2 rounded-[8px] bg-dq-soft/60 px-3 py-2 text-[11.5px] text-dq-secondary">
          {isAIMode ? (
            skipCatalog ? (
              <>
                <Sparkles className="size-3 shrink-0 text-dq-accent" />
                仅带岗位与已选项目背景，不附题库目录
              </>
            ) : eligibleCount > 0 ? (
              <>
                <Sparkles className="size-3 shrink-0 text-dq-accent" />
                当前候选范围 {eligibleCount} 题
              </>
            ) : (
              <>
                <TriangleAlert className="size-3 shrink-0 text-dq-warning" />
                当前范围暂无可用题目
              </>
            )
          ) : count ? (
            <>
              <Bookmark className="size-3 fill-dq-accent text-dq-accent" />
              背诵题库已选 {count} 题
            </>
          ) : (
            <>
              <TriangleAlert className="size-3 text-dq-warning" />
              背诵题库为空，请先在知识库加入题目
            </>
          )}
        </div>
        <div>
          <FieldLabel>岗位</FieldLabel>
          <DQInput aria-label="岗位" value={role} onChange={(e) => setRole(e.target.value)} />
        </div>
        <div className="grid gap-3 sm:grid-flow-col sm:auto-cols-fr">
          <Choices
            label="实习/正职"
            options={experiences.map((e) => ({
              ...e,
              name: '[' + (e.kind === 'full_time' ? '正职' : '实习') + '] ' + e.name,
            }))}
            selected={experienceIds}
            change={setExperiences}
          />
          <Choices label="项目" options={projects} selected={projectIds} change={setProjects} />
          <Choices
            label="分区"
            options={available.map((id) => ({ id, name: id }))}
            selected={sections}
            change={setSections}
          />
        </div>
        {memo && (
          <div>
            <FieldLabel>出题方式</FieldLabel>
            <DQSegmented<SourceMode>
              fill
              value={source}
              onChange={(v) => {
                setSource(v)
                setJdCopiedInfo('')
                setError('')
              }}
              options={[
                { value: 'daily', title: '每日出卷' },
                { value: 'ai', title: 'AI 专项出卷' },
              ]}
            />
          </div>
        )}
        {isAIMode ? (
          <DQCard radius={10} className="space-y-2.5 p-3">
            <div>
              <FieldLabel>出题模式</FieldLabel>
              <DQSegmented<GenerationMode>
                fill
                value={generationMode}
                onChange={(v) => {
                  setGenerationMode(v)
                  setJdCopiedInfo('')
                  setError('')
                  if (v === 'select' && customPool === 'none') setCustomPool('all')
                  if (!touchedTargetCount) setAiTargetCount(v === 'generate' ? 8 : 20)
                  else if (v === 'generate' && aiTargetCount > 30) setAiTargetCount(30)
                }}
                options={[
                  { value: 'select', title: '题库精选' },
                  { value: 'generate', title: 'AI 自由出题' },
                ]}
              />
            </div>
            <div>
              <FieldLabel>{generationMode === 'generate' ? '参考题库' : '题库范围'}</FieldLabel>
              <DQSegmented<CandidatePool>
                fill
                value={customPool}
                onChange={(v) => {
                  setCustomPool(v)
                  setJdCopiedInfo('')
                  setError('')
                }}
                options={
                  generationMode === 'generate'
                    ? [
                        { value: 'all', title: '全知识库' },
                        { value: 'memorization', title: '背诵题库' },
                        { value: 'starred', title: '已标记' },
                        { value: 'none', title: '不参考' },
                      ]
                    : [
                        { value: 'all', title: '全知识库' },
                        { value: 'memorization', title: '背诵题库' },
                        { value: 'starred', title: '已标记' },
                      ]
                }
              />
            </div>
            <div className="border-t border-dq-line pt-2.5 space-y-2">
              <label className="flex items-center justify-between gap-2 text-[12px] text-dq-secondary">
                目标岗位 JD
                <select
                  className="max-w-[65%] rounded bg-dq-hover p-1 text-dq-ink"
                  value={selectedJdId}
                  onChange={(e) => {
                    const id = e.target.value
                    setSelectedJdId(id)
                    setJdCopiedInfo('')
                    setError('')
                    if (id === '__none__' || id === '__new__') {
                      setJdCompany('')
                      setJobDescription('')
                    } else {
                      const jd = jds.find((j) => j.id === id)
                      if (jd) {
                        setJdCompany(jd.company)
                        if (jd.role) setRole(jd.role)
                        setJobDescription(jd.content)
                      }
                    }
                  }}
                >
                  <option value="__none__">不限定 JD</option>
                  <option value="__new__">粘贴新 JD</option>
                  {jds.map((j) => (
                    <option key={j.id} value={j.id}>
                      {jdDisplayTitle(j)}{j.content?.trim() ? '' : '（未填 JD）'}
                    </option>
                  ))}
                </select>
              </label>
              {selectedJdId !== '__none__' && (
                <>
                  <DQInput
                    aria-label="公司名称"
                    placeholder="公司名称（选填）"
                    value={jdCompany}
                    onChange={(e) => setJdCompany(e.target.value)}
                  />
                  <DQTextarea
                    aria-label="岗位 JD 正文"
                    rows={4}
                    placeholder="粘贴目标岗位职责与任职要求"
                    value={jobDescription}
                    onChange={(e) => setJobDescription(e.target.value)}
                  />
                </>
              )}
            </div>
            <div className="space-y-1.5">
              <div className="flex flex-wrap items-center justify-between gap-1.5">
                <FieldLabel>个性化需求</FieldLabel>
                <div className="flex flex-wrap items-center gap-1">
                  {CUSTOM_PRESETS.map((p) => (
                    <button
                      key={p.label}
                      type="button"
                      onClick={() => {
                        setCustomRequirement(p.text)
                        if (p.label === '标星变式追问' && starredSet.size > 0) setCustomPool('starred')
                        else if (p.label === '岗位业务扩充') setGenerationMode('generate')
                      }}
                      className="rounded-full bg-dq-soft px-2 py-0.5 text-[10.5px] font-medium text-dq-accent hover:opacity-85 cursor-pointer"
                    >
                      {p.label}
                    </button>
                  ))}
                </div>
              </div>
              <DQTextarea
                aria-label="个性化需求"
                rows={4}
                placeholder="选填，如：侧重高并发场景与底层原理深挖"
                value={customRequirement}
                onChange={(e) => setCustomRequirement(e.target.value)}
              />
            </div>
            <div>
              <FieldLabel>试卷标题</FieldLabel>
              <DQInput
                aria-label="试卷标题"
                placeholder="选填，留空自动生成"
                value={customTitle}
                onChange={(e) => setCustomTitle(e.target.value)}
              />
            </div>
            <div className="border-t border-dq-line pt-2">
              <Quantity
                label="目标题量"
                min={1}
                max={generationMode === 'generate' ? 30 : 100}
                value={aiTargetCount}
                change={(n) => {
                  setAiTargetCount(n)
                  setTouchedTargetCount(true)
                }}
              />
            </div>
            <div className="border-t border-dq-line pt-2.5 space-y-2">
              <FieldLabel>执行方式</FieldLabel>
              <DQSegmented<JDExecutionMode>
                fill
                value={jdExecMode}
                onChange={(v) => {
                  setJdExecMode(v)
                  setError('')
                }}
                options={[
                  { value: 'direct', title: '软件内直连 AI' },
                  { value: 'external', title: '外部 AI 执行' },
                ]}
              />
              {isExternalMode && (
                <div className="space-y-2 pt-1">
                  <input
                    ref={fileInputRef}
                    type="file"
                    accept=".json,.txt,.md,application/json,text/plain"
                    className="hidden"
                    onChange={(e) => {
                      const f = e.target.files?.[0]
                      e.target.value = ''
                      void handleImportJSONFile(f)
                    }}
                  />
                  <div className="flex flex-wrap items-center gap-2">
                    <DQButton
                      prominent
                      disabled={busy || !hasTargetedInput || (!skipCatalog && eligibleCount === 0)}
                      onClick={() => void copyExternalPrompt()}
                    >
                      <Copy className="mr-1 inline h-3.5 w-3.5" />
                      1. 复制出卷提示词
                    </DQButton>
                    <DQButton disabled={busy} onClick={() => fileInputRef.current?.click()}>
                      <FolderOpen className="mr-1 inline h-3.5 w-3.5" />
                      导入 JSON 文件
                    </DQButton>
                    {jdExternalResponse && (
                      <DQButton
                        disabled={busy}
                        onClick={() => {
                          setJdExternalResponse('')
                          setImportedFileName('')
                          setError('')
                        }}
                      >
                        清空
                      </DQButton>
                    )}
                  </div>
                  {jdCopiedInfo && <div className="text-[11px] font-medium text-dq-success">{jdCopiedInfo}</div>}
                  {importedFileName && (
                    <div className="text-[11px] font-medium text-dq-secondary">已读取：{importedFileName}</div>
                  )}
                  <DQTextarea
                    aria-label="外部 AI 返回的 JSON"
                    rows={4}
                    className="font-mono text-[11.5px]"
                    placeholder="2. 粘贴外部 AI 返回的 JSON，或点击上方「导入 JSON 文件」读取"
                    value={jdExternalResponse}
                    onChange={(e) => handleExternalResponseChange(e.target.value, '')}
                  />
                </div>
              )}
            </div>
          </DQCard>
        ) : (
          <DQCard radius={10} className="space-y-2 p-3.5">
            <div className="flex items-center justify-between font-medium">
              冲刺配比
              <DQSwitch
                ariaLabel="冲刺配比"
                checked={sprint}
                onChange={(v) => {
                  setSprint(v)
                  if (!v) setReviews(Math.min(100, reviews))
                }}
              />
            </div>
            {sprint ? (
              <Quantity label="新题数量" value={fresh} change={setFresh} />
            ) : (
              <Quantity label="目标题量" min={1} value={total} change={setTotal} />
            )}
            <Quantity label="到期复述上限" max={sprint ? 200 : 100} value={reviews} change={setReviews} />
            {sprint && (
              <label className="block text-[12px] text-dq-secondary">
                新题项目占比 <span className="float-right">{ratio}%</span>
                <input
                  type="range"
                  className="w-full accent-dq-accent"
                  step={5}
                  value={ratio}
                  onChange={(e) => setRatio(Number(e.target.value))}
                />
              </label>
            )}
          </DQCard>
        )}
        {!memo && (
          <DQCard radius={10} className="p-3">
            <Quantity label="背诵日程" min={1} max={365} value={day} change={setDay} />
          </DQCard>
        )}
        {error && (
          <div role="alert" className="text-dq-danger">
            {error}
          </div>
        )}
      </fieldset>
    </DQDialog>
  )
}
