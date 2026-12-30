import { copyText } from './interviewExport'
import { InterviewSetupModal } from './InterviewSetupModal'
import { useEffect, useMemo, useRef, useState } from 'react'
import { Check, ChevronRight, Copy, Download, FileText, FolderOpen, Pencil, Plus, Search, Sparkles, Trash2 } from 'lucide-react'
import {
  DQButton,
  DQCard,
  DQDialog,
  DQIconButton,
  DQInput,
  DQSegmented,
  DQSwitch,
  DQTextarea,
  FieldLabel,
} from '@/components/dq'
import { interviewApi } from '@/lib/interviewApi'
import {
  buildCompanyHintsText,
  extractAskedTitles,
  jdDisplayTitle,
  nextRoundKey,
  previousFreeSessionChain,
  recommendedTopicsForRound,
  type FreeSession,
  type JobDescription,
  type ParsedReceipt,
} from '@/lib/interviewTypes'
import {
  buildExternalInterviewExamScript,
  externalInterviewDisplayTitle,
  personalInterviewDate,
  personalInterviewTitle,
  type ExternalInterviewDetail,
  type PersonalInterview,
} from '@/lib/libraryTypes'
import { useAppStore } from '@/stores/useAppStore'
import { useInterviewStore } from '@/stores/useInterviewStore'
import { useLibraryStore } from '@/stores/useLibraryStore'

export function InterviewModals() {
  const modal = useInterviewStore((s) => s.modal)
  const setModal = useInterviewStore((s) => s.setModal)
  if (!modal) return null

  return (
    <>
      {modal.kind === 'setup' && (
        <InterviewSetupModal
          initialMode={modal.initialMode}
          initialSource={modal.initialSource}
          preselectedJdId={modal.preselectedJdId}
          onClose={() => setModal(null)}
        />
      )}
      {modal.kind === 'jds' && <JobDescriptionsModal initialJdId={modal.initialJdId} onClose={() => setModal(null)} />}
      {modal.kind === 'freeSetup' && (
        <FreeAndExternalSetupModal
          preselectedJdId={modal.preselectedJdId}
          previousSessionId={modal.previousSessionId}
          preselectedExternalInterview={modal.preselectedExternalInterview}
          onClose={() => setModal(null)}
        />
      )}
      {modal.kind === 'importReceipt' && <ExternalReceiptImportModal onClose={() => setModal(null)} />}
    </>
  )
}

function JobDescriptionsModal({ initialJdId, onClose }: { initialJdId?: string; onClose: () => void }) {
  const overview = useInterviewStore((s) => s.overview)
  const run = useInterviewStore((s) => s.run)
  const setModal = useInterviewStore((s) => s.setModal)
  const openHistoryItem = useInterviewStore((s) => s.openHistoryItem)
  const libSnapshot = useLibraryStore((s) => s.snapshot)
  const setLibScope = useLibraryStore((s) => s.setScope)
  const setSelectedPersonalInterviewId = useLibraryStore((s) => s.setSelectedPersonalInterviewId)
  const setRoute = useAppStore((s) => s.setRoute)
  const showToast = useAppStore((s) => s.showToast)

  const jds = overview?.jobDescriptions ?? []
  const freeSessions = overview?.freeSessions ?? []
  const personalInterviews = libSnapshot?.bank.personal_interviews ?? []

  const [query, setQuery] = useState('')
  const [selectedId, setSelectedId] = useState<string | null>(initialJdId ?? jds[0]?.id ?? null)

  useEffect(() => {
    if (initialJdId && jds.some((j) => j.id === initialJdId)) {
      setSelectedId(initialJdId)
    }
  }, [initialJdId, jds])
  const [editing, setEditing] = useState<'new' | 'edit' | null>(null)
  const [company, setCompany] = useState('')
  const [role, setRole] = useState('')
  const [content, setContent] = useState('')

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase()
    if (!q) return jds
    return jds.filter(
      (j) =>
        j.company.toLowerCase().includes(q) ||
        j.role.toLowerCase().includes(q) ||
        j.content.toLowerCase().includes(q),
    )
  }, [jds, query])

  const activeJD: JobDescription | null = jds.find((j) => j.id === selectedId) ?? filtered[0] ?? null

  const linkedSessions = (jd: JobDescription) =>
    freeSessions.filter(
      (s) => s.jobDescriptionID === jd.id || (jd.company && s.companyName === jd.company && s.role === jd.role),
    )

  const linkedPersonalInterviews = (jd: JobDescription) =>
    personalInterviews
      .filter((pi) => pi.jd_id && pi.jd_id === jd.id)
      .sort((a, b) => {
        const ka = `${personalInterviewDate(a) || '0000-00-00'}|${a.created_at ?? ''}|${a.id}`
        const kb = `${personalInterviewDate(b) || '0000-00-00'}|${b.created_at ?? ''}|${b.id}`
        return kb.localeCompare(ka)
      })

  const formatPersonalSummary = (pi: PersonalInterview, jd: JobDescription) => {
    const parts: string[] = []
    if (pi.company && pi.company !== jd.company) parts.push(pi.company)
    if (pi.round) parts.push(pi.round)
    parts.push(`${(pi.items ?? []).length} 题`)
    if (pi.result) parts.push(pi.result)
    return parts.length > 0 ? parts.join(' · ') : personalInterviewTitle(pi)
  }

  const formatFreeSummary = (s: FreeSession) => {
    if (s.active) {
      const userTurns = (s.messages ?? []).filter((m) => m.role === 'user').length
      return `进行中 · ${userTurns} 轮对话`
    }
    const parts: string[] = []
    const qCount = s.resultSummary?.questions?.length || s.questionCount || 0
    if (qCount > 0) parts.push(`${qCount} 题`)
    if (s.resultSummary?.overallScore != null) parts.push(`${s.resultSummary.overallScore}分`)
    if (s.resultSummary?.jdMatchScore != null) parts.push(`匹配 ${s.resultSummary.jdMatchScore}%`)
    if (s.resultSummary?.hireRecommendation) parts.push(s.resultSummary.hireRecommendation)
    if (parts.length === 0 && s.roundTitle) parts.push(s.roundTitle)
    return parts.join(' · ')
  }

  const startNew = () => {
    setCompany('')
    setRole(String(overview?.config.default_role || '后端工程师'))
    setContent('')
    setEditing('new')
  }

  const startEdit = (jd: JobDescription) => {
    setCompany(jd.company)
    setRole(jd.role)
    setContent(jd.content)
    setEditing('edit')
  }

  const handleSave = async () => {
    if (!role.trim() || !content.trim()) return
    const ov =
      editing === 'edit' && activeJD
        ? await run(() => interviewApi.updateJD(activeJD.id, { company, role, content }), '已更新岗位 JD')
        : await run(() => interviewApi.createJD({ company, role, content }), '已保存岗位 JD')
    if (ov) {
      if (ov.savedJdId) setSelectedId(ov.savedJdId)
      setEditing(null)
    }
  }

  return (
    <DQDialog open title={`岗位 JD 管理（${jds.length}）`} onClose={onClose} width={900} canvasBody>
      <div className="grid min-h-[480px] grid-cols-1 gap-4 md:grid-cols-[270px_1fr]">
        {/* Left List */}
        <div className="flex flex-col gap-2">
          <div className="flex gap-1.5">
            <div className="relative flex-1">
              <Search className="pointer-events-none absolute left-2.5 top-2.5 h-3.5 w-3.5 text-dq-secondary" />
              <DQInput
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder="搜索公司/岗位…"
                className="!pl-8 !py-1.5 text-[12px]"
              />
            </div>
            <DQButton prominent icon={<Plus className="h-3.5 w-3.5" />} onClick={startNew}>
              新建
            </DQButton>
          </div>

          <DQCard className="min-h-0 flex-1 overflow-y-auto p-1.5 space-y-1">
            {filtered.length === 0 ? (
              <div className="py-10 text-center text-[12px] text-dq-secondary">暂无保存的岗位 JD</div>
            ) : (
              filtered.map((jd) => {
                const sel = activeJD?.id === jd.id && editing !== 'new'
                return (
                  <button
                    key={jd.id}
                    type="button"
                    onClick={() => {
                      setSelectedId(jd.id)
                      setEditing(null)
                    }}
                    className={`block w-full rounded-[8px] px-2.5 py-2 text-left cursor-pointer ${
                      sel ? 'bg-dq-accent-fill text-white' : 'text-dq-ink hover:bg-dq-hover'
                    }`}
                  >
                    <div className="truncate text-[13px] font-semibold">{jdDisplayTitle(jd)}</div>
                    <div
                      className={`dq-tabular mt-0.5 flex items-center justify-between text-[10.5px] ${sel ? 'text-white/80' : 'text-dq-secondary'}`}
                    >
                      <span>
                        {jd.content.length} 字 · {jd.updatedAt.slice(0, 10)}
                      </span>
                    </div>
                  </button>
                )
              })
            )}
          </DQCard>
        </div>

        {/* Right Detail / Editor */}
        <DQCard className="flex flex-col p-4">
          {editing ? (
            <div className="flex flex-1 flex-col gap-3">
              <div className="text-[14px] font-semibold text-dq-ink">
                {editing === 'new' ? '新建岗位 JD' : '编辑岗位 JD'}
              </div>
              <div className="grid grid-cols-2 gap-2">
                <div>
                  <FieldLabel>目标公司</FieldLabel>
                  <DQInput
                    value={company}
                    onChange={(e) => setCompany(e.target.value)}
                    placeholder="如：字节跳动"
                  />
                </div>
                <div>
                  <FieldLabel>目标岗位</FieldLabel>
                  <DQInput
                    value={role}
                    onChange={(e) => setRole(e.target.value)}
                    placeholder="如：后端研发工程师"
                  />
                </div>
              </div>
              <div className="flex flex-1 flex-col">
                <FieldLabel>岗位 JD 正文</FieldLabel>
                <DQTextarea
                  rows={12}
                  value={content}
                  onChange={(e) => setContent(e.target.value)}
                  placeholder="粘贴岗位职责与任职要求…"
                  className="flex-1"
                />
              </div>
              <div className="flex justify-end gap-2">
                <DQButton onClick={() => setEditing(null)}>取消</DQButton>
                <DQButton prominent disabled={!role.trim() || !content.trim()} onClick={() => void handleSave()}>
                  保存 JD
                </DQButton>
              </div>
            </div>
          ) : activeJD ? (
            <div className="flex flex-1 flex-col gap-3">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div>
                  <div className="text-[16px] font-semibold text-dq-ink">{jdDisplayTitle(activeJD)}</div>
                  <div className="dq-tabular text-[11px] text-dq-secondary">
                    {activeJD.content.length} 字 · 更新于 {activeJD.updatedAt.slice(0, 10)}
                  </div>
                </div>
                <div className="flex items-center gap-1.5">
                  <DQIconButton
                    onClick={async () => {
                      await navigator.clipboard.writeText(activeJD.content)
                      showToast('已复制 JD 正文', 'success')
                    }}
                    title="复制 JD"
                  >
                    <Copy className="h-3.5 w-3.5" />
                  </DQIconButton>
                  <DQButton icon={<Pencil className="h-3.5 w-3.5" />} onClick={() => startEdit(activeJD)}>
                    编辑
                  </DQButton>
                  <DQButton
                    icon={<FileText className="h-3.5 w-3.5" />}
                    onClick={() =>
                      setModal({
                        kind: 'setup',
                        initialMode: 'memorization',
                        initialSource: 'jd',
                        preselectedJdId: activeJD.id,
                      })
                    }
                  >
                    背诵试卷
                  </DQButton>
                  <DQButton
                    prominent
                    icon={<Sparkles className="h-3.5 w-3.5" />}
                    onClick={() => setModal({ kind: 'freeSetup', preselectedJdId: activeJD.id })}
                  >
                    用此 JD 开始自由面试
                  </DQButton>
                  <DQIconButton
                    onClick={() => {
                      if (confirm('删除该岗位 JD？'))
                        void run(() => interviewApi.deleteJD(activeJD.id), '已删除 JD')
                    }}
                    title="删除 JD"
                  >
                    <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
                  </DQIconButton>
                </div>
              </div>

              <div className="min-h-0 max-h-[420px] flex-1 space-y-3 overflow-y-auto pr-1">
                {linkedPersonalInterviews(activeJD).length > 0 && (
                  <div className="space-y-1.5">
                    <div className="text-[12px] font-semibold text-dq-secondary">
                      关联个人面试（{linkedPersonalInterviews(activeJD).length} 场）
                    </div>
                    <div className="space-y-1.5">
                      {linkedPersonalInterviews(activeJD).map((pi) => (
                        <button
                          key={pi.id}
                          type="button"
                          onClick={() => {
                            onClose()
                            setLibScope({ kind: 'personalInterviews' })
                            setSelectedPersonalInterviewId(pi.id)
                            setRoute({ kind: 'library' })
                          }}
                          className="flex w-full items-center gap-2 rounded-[8px] border border-dq-line bg-dq-surface px-3 py-2 text-left transition-colors hover:bg-dq-hover cursor-pointer"
                        >
                          <span className="shrink-0 rounded-full bg-dq-soft px-2 py-0.5 text-[10.5px] font-semibold text-dq-accent">
                            个人面试
                          </span>
                          {personalInterviewDate(pi) && (
                            <span className="dq-tabular shrink-0 text-[11.5px] text-dq-secondary">
                              {personalInterviewDate(pi)}
                            </span>
                          )}
                          <span className="min-w-0 flex-1 truncate text-[12px] font-medium text-dq-ink">
                            {formatPersonalSummary(pi, activeJD)}
                          </span>
                          <ChevronRight className="h-3.5 w-3.5 shrink-0 text-dq-secondary" />
                        </button>
                      ))}
                    </div>
                  </div>
                )}

                {linkedSessions(activeJD).length > 0 && (
                  <div className="space-y-1.5">
                    <div className="text-[12px] font-semibold text-dq-secondary">
                      关联模拟面试（{linkedSessions(activeJD).length} 场）
                    </div>
                    <div className="space-y-1.5">
                      {linkedSessions(activeJD).map((s) => (
                        <button
                          key={s.id}
                          type="button"
                          onClick={() => {
                            onClose()
                            openHistoryItem(`free:${s.id}`)
                          }}
                          className="flex w-full items-center gap-2 rounded-[8px] border border-dq-line bg-dq-surface px-3 py-2 text-left transition-colors hover:bg-dq-hover cursor-pointer"
                        >
                          <span className="shrink-0 rounded-full bg-dq-soft px-2 py-0.5 text-[10.5px] font-semibold text-dq-accent">
                            {s.source === 'externalReceipt' ? '外部 AI' : '自由 AI'}
                          </span>
                          <span className="dq-tabular shrink-0 text-[11.5px] text-dq-secondary">
                            {s.createdAt.slice(0, 10)}
                          </span>
                          <span className="min-w-0 flex-1 truncate text-[12px] font-medium text-dq-ink">
                            {formatFreeSummary(s)}
                          </span>
                          <ChevronRight className="h-3.5 w-3.5 shrink-0 text-dq-secondary" />
                        </button>
                      ))}
                    </div>
                  </div>
                )}

                <div className="rounded-[9px] border border-dq-line bg-dq-canvas p-3 text-[12.5px] leading-relaxed text-dq-ink whitespace-pre-wrap">
                  {activeJD.content}
                </div>
              </div>
            </div>
          ) : (
            <div className="flex flex-1 flex-col items-center justify-center gap-2 text-[13px] text-dq-secondary">
              <span>选择一份岗位 JD 或点击「新建」添加目标岗位要求</span>
            </div>
          )}
        </DQCard>
      </div>
    </DQDialog>
  )
}

function FreeAndExternalSetupModal({
  preselectedJdId,
  previousSessionId: initialPreviousSessionId,
  preselectedExternalInterview,
  onClose,
}: {
  preselectedJdId?: string
  previousSessionId?: string
  preselectedExternalInterview?: ExternalInterviewDetail
  onClose: () => void
}) {
  const overview = useInterviewStore((s) => s.overview)
  const aiProfiles = useInterviewStore((s) => s.aiProfiles)
  const run = useInterviewStore((s) => s.run)
  const setActiveFreeSessionId = useInterviewStore((s) => s.setActiveFreeSessionId)
  const setModal = useInterviewStore((s) => s.setModal)
  const snapshot = useLibraryStore((s) => s.snapshot)
  const showToast = useAppStore((s) => s.showToast)

  const jds = overview?.jobDescriptions ?? []
  const resumes = snapshot?.resumes ?? []
  const projects = snapshot?.bank.projects ?? []
  const experiences = snapshot?.bank.experiences ?? []
  const completedFreeSessions = useMemo(
    () => (overview?.freeSessions ?? []).filter((s) => !s.active),
    [overview?.freeSessions],
  )
  const initialPrev = initialPreviousSessionId
    ? completedFreeSessions.find((s) => s.id === initialPreviousSessionId)
    : undefined
  const initialJD = preselectedJdId
    ? jds.find((j) => j.id === preselectedJdId)
    : initialPrev?.jobDescriptionID
      ? jds.find((j) => j.id === initialPrev.jobDescriptionID)
      : undefined
  const initialExtRound = preselectedExternalInterview
    ? preselectedExternalInterview.round.includes('三面') ||
      preselectedExternalInterview.round.includes('终面') ||
      preselectedExternalInterview.round.includes('主管') ||
      preselectedExternalInterview.round.includes('总监')
      ? 'thirdRound'
      : preselectedExternalInterview.round.includes('二面')
        ? 'secondRound'
        : 'firstRound'
    : undefined
  const initialRound = initialExtRound ?? (initialPrev ? nextRoundKey(initialPrev.roundTitle) : 'firstRound')
  const initialExtScript = preselectedExternalInterview
    ? buildExternalInterviewExamScript(preselectedExternalInterview)
    : null

  const [activeExternalInterview, setActiveExternalInterview] = useState<ExternalInterviewDetail | null>(
    preselectedExternalInterview ?? null,
  )
  const countedExamIdsRef = useRef<Set<string>>(new Set())
  const recordExternalPracticeIfNeeded = () => {
    if (!activeExternalInterview || countedExamIdsRef.current.has(activeExternalInterview.id)) return
    countedExamIdsRef.current.add(activeExternalInterview.id)
    void useLibraryStore.getState().adjustExternalInterviewPracticeCount(activeExternalInterview.id, 1)
  }
  const [selectedPreviousId, setSelectedPreviousId] = useState(initialPrev?.id ?? '')
  const [useCompanyHints, setUseCompanyHints] = useState(!preselectedExternalInterview)
  const [company, setCompany] = useState(
    (preselectedExternalInterview?.company && preselectedExternalInterview.company !== '未知'
      ? preselectedExternalInterview.company
      : '') ||
      initialPrev?.companyName ||
      initialJD?.company ||
      '',
  )
  const [role, setRole] = useState(
    preselectedExternalInterview?.role ||
      initialPrev?.role ||
      initialJD?.role ||
      String(overview?.config.default_role || '后端工程师'),
  )
  const [round, setRound] = useState<string>(initialRound)
  const [topics, setTopics] = useState<string[]>(
    preselectedExternalInterview
      ? ['project', 'fundamentals']
      : initialPrev
        ? recommendedTopicsForRound(initialRound)
        : ['project', 'fundamentals'],
  )
  const [qCount, setQCount] = useState(initialExtScript?.suggestedCount ?? 8)
  const [followupDepth, setFollowupDepth] = useState('standard')
  const [feedbackMode, setFeedbackMode] = useState('endSummary')
  const [pressureVerify, setPressureVerify] = useState(false)
  const readable = resumes.filter((r) => ['md', 'markdown', 'txt'].includes(r.file_extension.toLowerCase()))
  const matchedPrevResume = initialPrev?.resumeTitle
    ? readable.find((r) => r.title === initialPrev.resumeTitle)
    : undefined
  const [resumeId, setResumeId] = useState(matchedPrevResume?.id ?? readable[0]?.id ?? '')
  const [jdId, setJdId] = useState(
    initialJD?.id ?? (initialPrev?.jobDescription?.trim() ? 'manual' : ''),
  )
  const [jdText, setJdText] = useState(initialJD?.content ?? initialPrev?.jobDescription ?? '')
  const [projectIds, setProjectIds] = useState<string[]>(projects.map((p) => p.id))
  const [experienceIds, setExperienceIds] = useState<string[]>(experiences.map((e) => e.id))

  const [prompt, setPrompt] = useState('')
  const [promptMeta, setPromptMeta] = useState<{ resumeTitle: string; topicsSummary: string }>({
    resumeTitle: '',
    topicsSummary: '',
  })
  const [extraFocus, setExtraFocus] = useState('')
  const [copied, setCopied] = useState(false)
  const [jdManagerOpen, setJdManagerOpen] = useState(false)

  const [profileId, setProfileId] = useState(aiProfiles?.activeID || aiProfiles?.profiles[0]?.id || '')
  const profile = aiProfiles?.profiles.find((p) => p.id === profileId)
  const [modelOverride, setModelOverride] = useState(profile?.model ?? '')
  const effectiveModel = modelOverride.trim() || profile?.model.trim() || ''
  const hasModel = !!effectiveModel && !!profile?.endpoint.trim()
  const [testing, setTesting] = useState(false)
  const [testMessage, setTestMessage] = useState('')
  const [starting, setStarting] = useState(false)
  const [promptError, setPromptError] = useState('')
  const [resumeSource, setResumeSource] = useState<'inApp' | 'manualUpload'>('inApp')

  const prevChain = useMemo(
    () => (selectedPreviousId ? previousFreeSessionChain(completedFreeSessions, selectedPreviousId, 2) : []),
    [completedFreeSessions, selectedPreviousId],
  )
  const companyHints = useMemo(
    () =>
      buildCompanyHintsText(
        company,
        snapshot?.bank.questions ?? [],
        snapshot?.bank.personal_interviews ?? [],
        extractAskedTitles(prevChain),
      ),
    [company, snapshot?.bank.questions, snapshot?.bank.personal_interviews, prevChain],
  )

  const applyPreviousSession = (id: string) => {
    setSelectedPreviousId(id)
    const prev = completedFreeSessions.find((s) => s.id === id)
    if (!prev) return
    if (prev.companyName?.trim()) setCompany(prev.companyName.trim())
    if (prev.role?.trim()) setRole(prev.role.trim())
    const next = nextRoundKey(prev.roundTitle)
    setRound(next)
    setTopics(recommendedTopicsForRound(next))
    const foundJd = prev.jobDescriptionID ? jds.find((j) => j.id === prev.jobDescriptionID) : undefined
    if (foundJd) {
      setJdId(foundJd.id)
      setJdText(foundJd.content)
    } else if (prev.jobDescription?.trim()) {
      setJdId('manual')
      setJdText(prev.jobDescription)
    }
    if (prev.resumeTitle) {
      const matched = readable.find((r) => r.title === prev.resumeTitle)
      if (matched) {
        setResumeId(matched.id)
        setResumeSource('inApp')
      }
    }
  }

  const activeExtScript = useMemo(
    () => (activeExternalInterview ? buildExternalInterviewExamScript(activeExternalInterview) : null),
    [activeExternalInterview],
  )

  useEffect(() => {
    let cancelled = false
    setPrompt('')
    const timer = window.setTimeout(() => {
      interviewApi
        .buildFreePrompt({
          company,
          role,
          round,
          topics,
          questionCount: qCount,
          followupDepth,
          feedbackMode,
          pressureVerify,
          extraFocus: extraFocus.trim() || undefined,
          resumeId: resumeSource === 'inApp' ? resumeId : '',
          jobDescriptionId: jdId === 'manual' ? '' : jdId,
          jobDescription: jdText,
          projectIds,
          experienceIds,
          previousSessionId: selectedPreviousId || undefined,
          companyHintsContext: !activeExternalInterview && useCompanyHints ? companyHints.text : undefined,
          realInterviewTitle: activeExternalInterview
            ? externalInterviewDisplayTitle(activeExternalInterview)
            : undefined,
          realInterviewScript: activeExtScript?.script,
        })
        .then((res) => {
          if (!cancelled) {
            setPrompt(res.prompt)
            setPromptMeta({ resumeTitle: res.resumeTitle || '', topicsSummary: res.topicsSummary || '' })
            setPromptError('')
          }
        })
        .catch((e) => {
          if (!cancelled) {
            setPrompt('')
            setPromptError(e instanceof Error ? e.message : '无法生成提示词')
          }
        })
    }, 180)
    return () => {
      cancelled = true
      window.clearTimeout(timer)
    }
  }, [
    company,
    role,
    round,
    topics,
    qCount,
    followupDepth,
    feedbackMode,
    pressureVerify,
    extraFocus,
    resumeId,
    jdId,
    jdText,
    projectIds,
    experienceIds,
    resumeSource,
    selectedPreviousId,
    useCompanyHints,
    companyHints.text,
    activeExternalInterview,
    activeExtScript,
  ])

  const toggle = (list: string[], id: string, setter: (v: string[]) => void) =>
    setter(list.includes(id) ? list.filter((x) => x !== id) : [...list, id])

  const handleCopyExternal = async () => {
    if (!prompt) return
    let effectiveJdId = jdId === 'manual' ? '' : jdId
    if (jdText.trim() && jdId === 'manual') {
      const ov = await run(() => interviewApi.createJD({ company, role, content: jdText }))
      if (!ov) return
      effectiveJdId = ov.savedJdId ?? ''
      setJdId(ov.savedJdId ?? 'manual')
    }
    if (!(await copyText(prompt, '已复制面试提示词'))) return
    try {
      const roundLabel =
        {
          firstRound: '技术一面',
          secondRound: '技术二面',
          thirdRound: '技术三面',
          pressure: '压力深挖',
          coaching: '温和引导',
        }[round] ?? '技术一面'
      sessionStorage.setItem(
        EXTERNAL_INTERVIEW_DRAFT_KEY,
        JSON.stringify({
          company,
          role,
          roundTitle: roundLabel,
          questionCount: qCount,
          topicsSummary: promptMeta.topicsSummary,
          resumeTitle: promptMeta.resumeTitle,
          jobDescriptionId: effectiveJdId,
          jobDescription: jdText,
          previousSessionId: selectedPreviousId || undefined,
        }),
      )
    } catch {
      // ignore storage quota errors
    }
    recordExternalPracticeIfNeeded()
    setCopied(true)

    window.setTimeout(() => setCopied(false), 1800)
  }

  const handleStartInApp = async () => {
    if (starting) return
    if (!topics.length) {
      showToast('请至少选择一个面试内容', 'failure')
      return
    }
    setStarting(true)
    const ov = await run(
      () =>
        interviewApi.createFreeSession({
          profileId,
          modelOverride: effectiveModel || undefined,
          company,
          role,
          round,
          topics,
          questionCount: qCount,
          followupDepth,
          feedbackMode,
          pressureVerify,
          extraFocus: extraFocus.trim() || undefined,
          resumeId: resumeSource === 'inApp' ? resumeId : '',
          jobDescriptionId: jdId === 'manual' ? '' : jdId,
          jobDescription: jdText,
          projectIds,
          experienceIds,
          previousSessionId: selectedPreviousId || undefined,
          companyHintsContext: !activeExternalInterview && useCompanyHints ? companyHints.text : undefined,
          realInterviewTitle: activeExternalInterview
            ? externalInterviewDisplayTitle(activeExternalInterview)
            : undefined,
          realInterviewScript: activeExtScript?.script,
        }),
      '自由 AI 面试已开启',
    )
    setStarting(false)
    if (ov?.freeSession?.id) {
      recordExternalPracticeIfNeeded()
      onClose()
      setActiveFreeSessionId(ov.freeSession.id)
    }
  }

  return (
    <>
    <DQDialog
      open
      title="自由 AI 模拟面试"
      onClose={onClose}
      width={900}
      maxHeight="min(700px, 92dvh)"
      canvasBody
      footer={
        <div className="flex w-full flex-wrap items-center gap-2">
          <DQButton onClick={onClose}>关闭</DQButton>
          <span className="flex-1" />
          <DQButton
            icon={<Download className="h-3.5 w-3.5" />}
            onClick={() => setModal({ kind: 'importReceipt' })}
          >
            导入外部回执
          </DQButton>
          <DQButton
            disabled={!prompt || !!promptError || !topics.length}
            icon={copied ? <Check className="h-3.5 w-3.5 text-dq-success" /> : <Copy className="h-3.5 w-3.5" />}
            onClick={() => void handleCopyExternal()}
          >
            {copied ? '已复制提示词' : '复制给外部 AI'}
          </DQButton>
          <DQButton
            prominent
            disabled={!hasModel || !topics.length || starting || resumeSource === 'manualUpload'}
            title={hasModel ? '使用所选模型流式对话' : '请先在「设置」中配置至少一个 AI 模型'}
            icon={<Sparkles className="h-3.5 w-3.5" />}
            onClick={() => void handleStartInApp()}
          >
            在软件内开始面试
          </DQButton>
        </div>
      }
    >
      <div className="grid gap-4 md:h-[min(536px,70dvh)] md:grid-cols-[minmax(320px,43%)_minmax(0,1fr)]">
        {/* Left Config */}
        <div className="min-w-0 min-h-0 space-y-3 md:overflow-y-auto md:pr-1">
          {activeExternalInterview && (
            <div className="space-y-1.5 rounded-[10px] border border-dq-accent/30 bg-dq-soft/60 p-3">
              <div className="flex items-center justify-between gap-2 text-[12px]">
                <span className="font-semibold text-dq-accent">真实面经整场开考</span>
                <button
                  type="button"
                  onClick={() => setActiveExternalInterview(null)}
                  className="cursor-pointer text-[11px] text-dq-secondary hover:text-dq-accent"
                >
                  取消挂载
                </button>
              </div>
              <div className="text-[12.5px] font-medium text-dq-ink">
                {externalInterviewDisplayTitle(activeExternalInterview)}
              </div>
              <div className="text-[11px] text-dq-secondary">
                已载入本场完整脱敏原文作为面试剧本：AI 将自动忽略背景与时间线、把对方项目段替换为拷打你的简历与项目，并按真实提问顺序逐题考察。
              </div>
            </div>
          )}
          <DQCard radius={10} className="space-y-2 p-3">
            <div className="flex items-center justify-between text-[12px] text-dq-secondary">
              软件内直连模型
              <button
                className="cursor-pointer text-dq-accent"
                onClick={() => {
                  onClose()
                  useAppStore.getState().setRoute({ kind: 'settings', section: 'interview' })
                }}
              >
                管理模型配置…
              </button>
            </div>
            <select
              aria-label="面试模型"
              value={profileId}
              className="max-w-full rounded-md bg-dq-soft px-2 py-1 text-dq-accent"
              onChange={(e) => {
                const nextId = e.target.value
                setProfileId(nextId)
                const nextProfile = aiProfiles?.profiles.find((p) => p.id === nextId)
                setModelOverride(nextProfile?.model ?? '')
                setTestMessage('')
              }}
            >
              {!aiProfiles?.profiles.length && <option value="">尚未配置模型</option>}
              {aiProfiles?.profiles.map((p) => (
                <option key={p.id} value={p.id}>
                  {p.name}
                </option>
              ))}
            </select>
            <div className="flex items-center gap-2">
              <div className="min-w-0 flex-1">
                <input
                  aria-label="本场模型名称"
                  list="free-interview-model-options"
                  value={modelOverride}
                  placeholder={profile?.model || '输入模型名称'}
                  onChange={(e) => {
                    setModelOverride(e.target.value)
                    setTestMessage('')
                  }}
                  className="w-full rounded-[7px] border border-dq-line bg-dq-canvas px-2 py-1 text-[12px] text-dq-ink outline-none focus:border-dq-accent"
                />
                {profile?.cachedModels && profile.cachedModels.length > 0 && (
                  <datalist id="free-interview-model-options">
                    {profile.cachedModels.map((m) => (
                      <option key={m} value={m} />
                    ))}
                  </datalist>
                )}
              </div>
              <DQButton
                disabled={!hasModel || testing}
                onClick={async () => {
                  setTesting(true)
                  try {
                    const result = await interviewApi.testAIProfile(profileId, effectiveModel)
                    setTestMessage('连接成功 · ' + result.latencyMs + ' ms')
                  } catch (e) {
                    setTestMessage(e instanceof Error ? e.message : '连接失败')
                  } finally {
                    setTesting(false)
                  }
                }}
              >
                {testing ? '测试中…' : '测试连接'}
              </DQButton>
            </div>
            {testMessage && <div className="break-words text-[11px] text-dq-secondary">{testMessage}</div>}
          </DQCard>
          {completedFreeSessions.length > 0 && (
            <DQCard radius={10} className="space-y-1.5 p-3">
              <div className="flex items-center justify-between">
                <FieldLabel>衔接上一轮面评</FieldLabel>
                {prevChain.length > 0 && (
                  <span className="text-[11px] font-semibold text-dq-accent">已载入前 {prevChain.length} 轮</span>
                )}
              </div>
              <select
                value={selectedPreviousId}
                onChange={(e) => applyPreviousSession(e.target.value)}
                className="w-full rounded-[8px] border border-dq-line bg-dq-canvas px-2.5 py-1.5 text-[12px] text-dq-ink outline-none"
              >
                <option value="">不衔接（新开一轮）</option>
                {completedFreeSessions.slice(0, 20).map((s) => (
                  <option key={s.id} value={s.id}>
                    {(s.companyName ? `${s.companyName} · ` : '') + s.role} · {s.roundTitle}
                    {s.resultSummary?.overallScore != null ? ` · ${s.resultSummary.overallScore}分` : ''}
                  </option>
                ))}
              </select>
              {prevChain.length > 0 && (
                <div className="text-[11px] text-dq-secondary">
                  自动带入前序面评交接单：已通过考点不原题重复，薄弱点换场景复核。
                </div>
              )}
            </DQCard>
          )}
          <DQCard radius={10} className="space-y-2.5 p-3">
            <div className="grid grid-cols-2 gap-2">
              <div>
                <FieldLabel>目标公司</FieldLabel>
                <DQInput value={company} onChange={(e) => setCompany(e.target.value)} placeholder="字节跳动" />
              </div>
              <div>
                <FieldLabel>目标岗位</FieldLabel>
                <DQInput value={role} onChange={(e) => setRole(e.target.value)} />
              </div>
            </div>

            {!activeExternalInterview && companyHints.questionCount > 0 && (
              <label className="flex items-start gap-2 rounded-[8px] bg-dq-canvas px-2.5 py-2 text-[12px] cursor-pointer">
                <input
                  type="checkbox"
                  className="mt-0.5 size-3.5 accent-dq-accent"
                  checked={useCompanyHints}
                  onChange={(e) => setUseCompanyHints(e.target.checked)}
                />
                <span className="min-w-0 flex-1 leading-snug">
                  <span className="font-medium text-dq-ink">参考「{companyHints.displayName}」题单高频考点</span>
                  <span className="block text-[11px] text-dq-secondary">
                    {companyHints.includedCount > 0
                      ? `命中 ${companyHints.sourceCount} 场面经 · ${companyHints.questionCount} 题，精选 Top ${companyHints.includedCount} 考点（已避开前序已问）`
                      : `命中 ${companyHints.sourceCount} 场面经 · ${companyHints.questionCount} 题（当前均与前序已问重合）`}
                  </span>
                </span>
              </label>
            )}

            <div>
              <div className="flex items-center justify-between">
                <FieldLabel>岗位 JD</FieldLabel>
                <button
                  type="button"
                  className="text-[11px] text-dq-accent cursor-pointer"
                  onClick={() => setJdManagerOpen(true)}
                >
                  管理 JD…
                </button>
              </div>

              <select
                value={jdId}
                onChange={(e) => {
                  const id = e.target.value
                  setJdId(id)
                  const found = jds.find((j) => j.id === id)
                  if (!found) setJdText('')
                  if (found) {
                    setJdText(found.content)
                    if (found.company) setCompany(found.company)
                    if (found.role) setRole(found.role)
                  }
                }}
                className="mb-1.5 w-full rounded-[8px] border border-dq-line bg-dq-canvas px-2.5 py-1.5 text-[12px] text-dq-ink outline-none"
              >
                <option value="">不附加 JD</option>
                <option value="manual">手动粘贴…</option>
                {jds.map((j) => (
                  <option key={j.id} value={j.id}>
                    {jdDisplayTitle(j)}{j.content?.trim() ? '' : '（未填 JD）'}
                  </option>
                ))}
              </select>
              {jdId === 'manual' ? (
                <DQTextarea
                  rows={3}
                  value={jdText}
                  onChange={(e) => {
                    setJdText(e.target.value)
                  }}
                  placeholder="粘贴目标岗位 JD，面试官将做 JD × 简历交叉提问…"
                />
              ) : jdId && jdText.trim() ? (
                <div className="rounded-[8px] border border-dq-line/80 bg-dq-canvas px-2.5 py-2 text-[11.5px] leading-relaxed text-dq-secondary">
                  <div className="mb-1 flex items-center justify-between text-[11px] font-medium text-dq-ink">
                    <span>已载入 JD 内容</span>
                    <span className="dq-tabular text-dq-secondary">{jdText.trim().length} 字</span>
                  </div>
                  <div className="max-h-20 overflow-y-auto whitespace-pre-wrap break-words">{jdText.trim()}</div>
                </div>
              ) : null}
            </div>

            <div>
              <FieldLabel>面试轮次</FieldLabel>
              <DQSegmented
                fill
                value={round}
                onChange={setRound}
                options={[
                  { value: 'firstRound', title: '技术一面' },
                  { value: 'secondRound', title: '技术二面' },
                  { value: 'thirdRound', title: '技术三面' },
                  { value: 'pressure', title: '压力深挖' },
                  { value: 'coaching', title: '温和引导' },
                ]}
              />
            </div>

            <div className="space-y-2">
              <div className="flex items-center justify-between text-[12px] text-dq-secondary">
                题目数量
                <input
                  aria-label="自由面试题数"
                  type="number"
                  min={3}
                  max={30}
                  className="w-16 rounded-md bg-dq-canvas px-2 py-1 text-right text-dq-ink"
                  value={qCount}
                  onChange={(e) => setQCount(Number(e.target.value))}
                  onBlur={() => setQCount(Math.min(30, Math.max(3, Math.round(qCount) || 8)))}
                />
              </div>
              <div className="flex items-center gap-1">
                {[5, 8, 12, 15].map((n) => (
                  <button
                    key={n}
                    type="button"
                    onClick={() => setQCount(n)}
                    className={`dq-tabular rounded-full px-2.5 py-0.5 text-[11.5px] cursor-pointer ${
                      qCount === n
                        ? 'bg-dq-accent-fill text-white'
                        : 'bg-dq-canvas text-dq-secondary hover:bg-dq-hover'
                    }`}
                  >
                    {n} 题
                  </button>
                ))}
              </div>
            </div>

            <div>
              <FieldLabel>面试内容</FieldLabel>
              <div className="grid grid-cols-2 gap-1.5">
                {[
                  ['project', '项目深挖'],
                  ['fundamentals', '八股基础'],
                  ['systemDesign', '场景与系统设计'],
                  ['algorithm', '手撕算法'],
                ].map(([k, label]) => {
                  const on = topics.includes(k)
                  return (
                    <label key={k} className="flex items-center gap-1.5 text-[12px] cursor-pointer">
                      <input
                        type="checkbox"
                        className="size-3.5 accent-dq-accent"
                        checked={on}
                        onChange={() => toggle(topics, k, setTopics)}
                      />
                      {label}
                    </label>
                  )
                })}
              </div>
            </div>

            <div className="grid grid-cols-2 gap-2">
              <div>
                <FieldLabel>追问深度</FieldLabel>
                <select
                  value={followupDepth}
                  onChange={(e) => setFollowupDepth(e.target.value)}
                  className="w-full rounded-[8px] border border-dq-line bg-dq-canvas px-2 py-1.5 text-[12px] text-dq-ink outline-none"
                >
                  <option value="light">精简（≤1 轮）</option>
                  <option value="standard">标准（≤2 轮）</option>
                  <option value="deep">深挖（≤3 轮）</option>
                </select>
              </div>
              <div>
                <FieldLabel>反馈节奏</FieldLabel>
                <select
                  value={feedbackMode}
                  onChange={(e) => setFeedbackMode(e.target.value)}
                  className="w-full rounded-[8px] border border-dq-line bg-dq-canvas px-2 py-1.5 text-[12px] text-dq-ink outline-none"
                >
                  <option value="endSummary">结束统一复盘</option>
                  <option value="perQuestion">每题简评 + 总复盘</option>
                </select>
              </div>
            </div>

            <div className="flex items-center justify-between pt-0.5">
              <span className="text-[12px] text-dq-secondary">开启压力验真</span>
              <DQSwitch checked={pressureVerify} onChange={setPressureVerify} />
            </div>

            <div>
              <FieldLabel>补充考察重点（可选）</FieldLabel>
              <DQInput
                value={extraFocus}
                onChange={(e) => setExtraFocus(e.target.value)}
                placeholder="如：重点深挖高并发缓存一致性、分布式事务…"
              />
            </div>
          </DQCard>

          <DQCard radius={10} className="space-y-2.5 p-3">
            <div>
              <FieldLabel>简历来源</FieldLabel>
              <DQSegmented
                fill
                value={resumeSource}
                onChange={setResumeSource}
                options={[
                  { value: 'inApp', title: '软件内简历' },
                  { value: 'manualUpload', title: '自行上传给外部 AI' },
                ]}
              />
              <select
                disabled={resumeSource === 'manualUpload'}
                value={resumeId}
                onChange={(e) => setResumeId(e.target.value)}
                className="w-full rounded-[8px] border border-dq-line bg-dq-canvas px-2.5 py-1.5 text-[12px] text-dq-ink outline-none"
              >
                <option value="">不附带简历</option>
                {resumes.map((r) => (
                  <option disabled={!readable.includes(r)} key={r.id} value={r.id}>
                    {r.title} ({r.file_extension.toUpperCase()}){!readable.includes(r) && ' · 需外部上传'}
                  </option>
                ))}
              </select>
            </div>

            {projects.length > 0 && (
              <div>
                <FieldLabel>附带项目依据</FieldLabel>
                <div className="flex flex-wrap gap-1">
                  {projects.map((p) => {
                    const on = projectIds.includes(p.id)
                    return (
                      <button
                        key={p.id}
                        type="button"
                        onClick={() => toggle(projectIds, p.id, setProjectIds)}
                        className={`rounded-full px-2.5 py-0.5 text-[11px] cursor-pointer ${
                          on ? 'bg-dq-accent-fill text-white' : 'bg-dq-canvas text-dq-ink'
                        }`}
                      >
                        {p.name}
                      </button>
                    )
                  })}
                </div>
              </div>
            )}

            {experiences.length > 0 && (
              <div>
                <FieldLabel>附带实习 / 正职依据</FieldLabel>
                <div className="flex flex-wrap gap-1">
                  {experiences.map((e) => {
                    const on = experienceIds.includes(e.id)
                    return (
                      <button
                        key={e.id}
                        type="button"
                        onClick={() => toggle(experienceIds, e.id, setExperienceIds)}
                        className={`rounded-full px-2.5 py-0.5 text-[11px] cursor-pointer ${
                          on ? 'bg-dq-accent-fill text-white' : 'bg-dq-canvas text-dq-ink'
                        }`}
                      >
                        {e.name}
                      </button>
                    )
                  })}
                </div>
              </div>
            )}
          </DQCard>
        </div>

        {/* Right Live Prompt Preview */}
        <div className="flex min-w-0 min-h-0 flex-col rounded-[10px] border border-dq-line bg-dq-surface p-3">
          <div className="mb-2 flex items-center justify-between gap-3 text-[12px] font-semibold text-dq-secondary">
            <span className="min-w-0 truncate">实时提示词预览</span>
            <span className="dq-tabular shrink-0 whitespace-nowrap text-[11px]">{prompt.length} 字</span>
          </div>
          <pre className="min-h-48 md:min-h-0 max-h-[55vh] md:max-h-none flex-1 overflow-auto break-words rounded-[8px] bg-dq-canvas p-3 font-sans text-[12px] leading-[1.6] text-dq-ink whitespace-pre-wrap">
            {promptError || prompt}
          </pre>
        </div>
      </div>
    </DQDialog>
    {jdManagerOpen && <JobDescriptionsModal onClose={() => setJdManagerOpen(false)} />}
    </>
  )
}

const EXTERNAL_INTERVIEW_DRAFT_KEY = 'way2offer.external_interview_draft'
const EXT_PROVIDERS = ['ChatGPT', 'Claude', 'DeepSeek', 'Gemini', '豆包', '外部 AI']

interface ExternalDraft {
  company?: string
  role?: string
  roundTitle?: string
  questionCount?: number
  topicsSummary?: string
  resumeTitle?: string
  jobDescriptionId?: string
  jobDescription?: string
  previousSessionId?: string
}

function readExternalDraft(): ExternalDraft | null {
  try {
    const raw = sessionStorage.getItem(EXTERNAL_INTERVIEW_DRAFT_KEY)
    return raw ? (JSON.parse(raw) as ExternalDraft) : null
  } catch {
    return null
  }
}

function ExternalReceiptImportModal({ onClose }: { onClose: () => void }) {
  const overview = useInterviewStore((s) => s.overview)
  const run = useInterviewStore((s) => s.run)
  const openHistoryItem = useInterviewStore((s) => s.openHistoryItem)

  const initialDraft = useMemo(() => readExternalDraft(), [])
  const [providerName, setProviderName] = useState('ChatGPT')
  const [company, setCompany] = useState(initialDraft?.company ?? '')
  const [role, setRole] = useState(
    initialDraft?.role || String(overview?.config.default_role || '后端工程师'),
  )
  const [roundTitle, setRoundTitle] = useState(initialDraft?.roundTitle || '技术一面')
  const [qCount, setQCount] = useState(initialDraft?.questionCount || 8)
  const [rawText, setRawText] = useState('')
  const [importedFileName, setImportedFileName] = useState('')
  const receiptFileRef = useRef<HTMLInputElement | null>(null)
  const [parsed, setParsed] = useState<ParsedReceipt | null>(null)

  useEffect(() => {
    let cancelled = false
    if (!rawText.trim()) {
      setParsed(null)
      return
    }
    const timer = window.setTimeout(() => {
      interviewApi
        .previewExternalReceipt(rawText)
        .then((res) => {
          if (cancelled) return
          setParsed(res.parsed)
          if (res.parsed.company && !company.trim()) setCompany(res.parsed.company)
          if (res.parsed.role) setRole(res.parsed.role)
          if (res.parsed.round) setRoundTitle(res.parsed.round)
          if (res.parsed.questionCount > 0) setQCount(res.parsed.questionCount)
        })
        .catch(() => {})
    }, 220)
    return () => {
      cancelled = true
      window.clearTimeout(timer)
    }
  }, [rawText])

  const handleImport = async () => {
    if (!rawText.trim()) return
    const ov = await run(
      () =>
        interviewApi.importExternalReceipt({
          providerName,
          company,
          role,
          roundTitle,
          questionCount: qCount,
          topicsSummary: initialDraft?.topicsSummary ?? '',
          resumeTitle: initialDraft?.resumeTitle || undefined,
          jobDescriptionId: initialDraft?.jobDescriptionId || undefined,
          jobDescription: initialDraft?.jobDescription || undefined,
          previousSessionId: initialDraft?.previousSessionId || undefined,
          rawText,
        }),
      '外部 AI 复盘回执已导入',
    )
    if (ov?.importedSessionId) {
      try {
        sessionStorage.removeItem(EXTERNAL_INTERVIEW_DRAFT_KEY)
      } catch {
        // ignore
      }
      onClose()
      openHistoryItem(`free:${ov.importedSessionId}`)
    }
  }

  return (
    <DQDialog
      open
      title="导入外部 AI 模拟面试回执"
      onClose={onClose}
      width={900}
      canvasBody
      footer={
        <>
          <DQButton onClick={onClose}>取消</DQButton>
          <DQButton
            prominent
            disabled={!rawText.trim()}
            icon={<FileText className="h-3.5 w-3.5" />}
            onClick={() => void handleImport()}
          >
            导入到历史复盘
          </DQButton>
        </>
      }
    >
      <div className="grid grid-cols-1 gap-4 md:grid-cols-[320px_1fr]">
        <DQCard radius={10} className="space-y-3 p-3.5">
          <div>
            <FieldLabel>外部 AI 平台</FieldLabel>
            <div className="flex flex-wrap gap-1.5">
              {EXT_PROVIDERS.map((p) => (
                <button
                  key={p}
                  type="button"
                  onClick={() => setProviderName(p)}
                  className={`rounded-full px-2.5 py-0.5 text-[11.5px] cursor-pointer ${
                    providerName === p
                      ? 'bg-dq-accent-fill text-white'
                      : 'bg-dq-canvas text-dq-ink hover:bg-dq-hover'
                  }`}
                >
                  {p}
                </button>
              ))}
            </div>
          </div>
          <div>
            <FieldLabel>公司</FieldLabel>
            <DQInput value={company} onChange={(e) => setCompany(e.target.value)} placeholder="如：字节跳动" />
          </div>
          <div>
            <FieldLabel>岗位</FieldLabel>
            <DQInput value={role} onChange={(e) => setRole(e.target.value)} />
          </div>
          <div className="grid grid-cols-2 gap-2">
            <div>
              <FieldLabel>轮次</FieldLabel>
              <DQInput value={roundTitle} onChange={(e) => setRoundTitle(e.target.value)} />
            </div>
            <div>
              <FieldLabel>题数</FieldLabel>
              <DQInput
                type="number"
                min={1}
                max={30}
                value={String(qCount)}
                onChange={(e) => setQCount(parseInt(e.target.value, 10) || 8)}
              />
            </div>
          </div>
        </DQCard>

        <div className="flex flex-col gap-3">
          <div className="flex flex-1 flex-col">
            <input
              ref={receiptFileRef}
              type="file"
              accept=".json,.txt,.md,application/json,text/plain"
              className="hidden"
              onChange={(e) => {
                const f = e.target.files?.[0]
                e.target.value = ''
                if (!f) return
                void f.text().then((text) => {
                  setRawText(text.replace(/^\uFEFF/, ''))
                  setImportedFileName(f.name)
                })
              }}
            />
            <div className="mb-1.5 flex flex-wrap items-center justify-between gap-2">
              <FieldLabel>粘贴或导入外部 AI 复盘报告 / JSON 回执文件</FieldLabel>
              <div className="flex items-center gap-1.5">
                {rawText && (
                  <DQButton
                    onClick={() => {
                      setRawText('')
                      setImportedFileName('')
                    }}
                  >
                    清空
                  </DQButton>
                )}
                <DQButton onClick={() => receiptFileRef.current?.click()}>
                  <FolderOpen className="mr-1 inline h-3.5 w-3.5" />
                  导入文件
                </DQButton>
              </div>
            </div>
            {importedFileName && (
              <div className="mb-1 text-[11px] font-medium text-dq-secondary">已读取：{importedFileName}</div>
            )}
            <DQTextarea
              rows={11}
              value={rawText}
              onChange={(e) => {
                setRawText(e.target.value)
                setImportedFileName('')
              }}
              placeholder="直接粘贴或导入外部 AI 输出的 JSON 回执（.json）、《模拟面试复盘报告》（.md/.txt）即可自动提取分数、JD 匹配度与逐题薄弱点…"
              className="flex-1 font-mono text-[12px]"
            />
          </div>

          {parsed && (
            <DQCard radius={10} className="space-y-1.5 bg-dq-soft/50 p-3 text-[12px]">
              <div className="flex items-center justify-between">
                <span className="font-semibold text-dq-accent">实时解析预览</span>
                <span className="rounded-full bg-dq-surface px-2 py-0.5 text-[10.5px] text-dq-secondary">
                  格式：{parsed.format}
                </span>
              </div>
              <div className="dq-tabular flex flex-wrap gap-3 text-dq-ink">
                <span>综合得分：{parsed.summary.overallScore ?? '—'}</span>
                <span>JD 匹配：{parsed.summary.jdMatchScore ?? '—'}</span>
                <span>录用倾向：{parsed.summary.hireRecommendation || '—'}</span>
                <span>逐题复盘：{(parsed.summary.questions ?? []).length} 题</span>
                <span>
                  追问答案：
                  {(parsed.summary.questions ?? []).reduce(
                    (sum, q) =>
                      sum + (q.followUpAnswers?.filter((f) => f.answer?.trim()).length ?? 0),
                    0,
                  )}{' '}
                  条
                </span>
              </div>
              {parsed.summary.summary && (
                <div className="text-[11.5px] text-dq-secondary line-clamp-2">{parsed.summary.summary}</div>
              )}
            </DQCard>
          )}
        </div>
      </div>
    </DQDialog>
  )
}
