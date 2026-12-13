import { useEffect, useMemo, useState } from 'react'
import {
  Check,
  Copy,
  Download,
  FileText,
  Pencil,
  Play,
  Plus,
  Search,
  Sparkles,
  Trash2,
} from 'lucide-react'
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
import { jdDisplayTitle, type JobDescription, type ParsedReceipt } from '@/lib/interviewTypes'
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
        <InterviewSetupModal initialMode={modal.initialMode} onClose={() => setModal(null)} />
      )}
      {modal.kind === 'plans' && <SavedPlansModal onClose={() => setModal(null)} />}
      {modal.kind === 'jds' && <JobDescriptionsModal onClose={() => setModal(null)} />}
      {modal.kind === 'freeSetup' && (
        <FreeAndExternalSetupModal
          preselectedJdId={modal.preselectedJdId}
          onClose={() => setModal(null)}
        />
      )}
      {modal.kind === 'importReceipt' && <ExternalReceiptImportModal onClose={() => setModal(null)} />}
    </>
  )
}

function InterviewSetupModal({
  initialMode,
  onClose,
}: {
  initialMode: 'interview' | 'memorization'
  onClose: () => void
}) {
  const overview = useInterviewStore((s) => s.overview)
  const run = useInterviewStore((s) => s.run)
  const setActiveBankSessionId = useInterviewStore((s) => s.setActiveBankSessionId)
  const openHistoryItem = useInterviewStore((s) => s.openHistoryItem)
  const snapshot = useLibraryStore((s) => s.snapshot)

  const [mode, setMode] = useState<'interview' | 'memorization'>(initialMode)
  const [role, setRole] = useState(String(overview?.config.default_role || '后端工程师'))
  const [planSource, setPlanSource] = useState<'daily' | 'plan'>('daily')
  const [planId, setPlanId] = useState(overview?.plans[0]?.id ?? '')
  const [sections, setSections] = useState<string[]>(
    initialMode === 'memorization' ? ['实习/正职', '项目', '八股', '算法'] : ['实习/正职', '项目', '八股'],
  )
  const [total, setTotal] = useState(String(overview?.config.questions_per_session || 12))
  const [reviewLimit, setReviewLimit] = useState('4')
  const [ratioPct, setRatioPct] = useState('50')

  const sectionOpts = mode === 'memorization' ? ['实习/正职', '项目', '八股', '算法'] : ['实习/正职', '项目', '八股']
  const toggleSection = (s: string) =>
    setSections((prev) => (prev.includes(s) ? prev.filter((x) => x !== s) : [...prev, s]))

  const handleStart = async () => {
    const tNum = Math.max(1, Math.min(100, parseInt(total, 10) || 12))
    const rNum = Math.max(0, Math.min(100, parseInt(reviewLimit, 10) || 0))
    const ratio = Math.max(0, Math.min(100, parseInt(ratioPct, 10) || 50)) / 100
    const activeSections = sections.filter((s) => sectionOpts.includes(s))

    if (mode === 'memorization') {
      const ov = await run(
        () =>
          interviewApi.createMemorization({
            role,
            planId: planSource === 'plan' ? planId : '',
            sections: activeSections,
            total: tNum,
            reviewLimit: rNum,
            practicalRatio: ratio,
          }),
        '已生成当日背诵清单',
      )
      if (ov?.memorizationId) {
        onClose()
        openHistoryItem(`mem:${ov.memorizationId}`)
      }
      return
    }

    const ov = await run(
      () =>
        interviewApi.startBankSession({
          role,
          mode: planSource,
          planId: planSource === 'plan' ? planId : '',
          sections: activeSections,
          total: tNum,
          reviewLimit: rNum,
          practicalRatio: ratio,
          savePlan: true,
        }),
      '模拟面试已开始',
    )
    if (ov?.sessionId) {
      onClose()
      setActiveBankSessionId(ov.sessionId)
    }
  }

  return (
    <DQDialog
      open
      title={mode === 'interview' ? '配置知识库模拟面试' : '生成直接背诵清单'}
      onClose={onClose}
      width={540}
      canvasBody
      footer={
        <>
          <DQButton onClick={onClose}>取消</DQButton>
          <DQButton prominent icon={<Play className="h-3.5 w-3.5" />} onClick={() => void handleStart()}>
            {mode === 'interview' ? '开始模拟面试' : '生成背诵清单'}
          </DQButton>
        </>
      }
    >
      <div className="space-y-4">
        <DQSegmented<'interview' | 'memorization'>
          fill
          value={mode}
          onChange={setMode}
          options={[
            { value: 'interview', title: '知识库面试' },
            { value: 'memorization', title: '直接背诵' },
          ]}
        />

        <div className="rounded-[10px] border border-dq-line bg-dq-soft/55 px-3 py-2 text-[12px] text-dq-accent">
          {(snapshot?.bank.memorization_bank_ids?.length ?? 0) > 0
            ? `当前优先从背诵题库（${snapshot?.bank.memorization_bank_ids.length} 题）出题`
            : `背诵题库为空，将从全部已准备题库（${snapshot?.bank.questions.length ?? 0} 题）出题`}
        </div>

        <div>
          <FieldLabel>目标岗位</FieldLabel>
          <DQInput value={role} onChange={(e) => setRole(e.target.value)} placeholder="后端工程师" />
        </div>

        {(overview?.plans?.length ?? 0) > 0 && (
          <div className="space-y-2">
            <FieldLabel>出卷方式</FieldLabel>
            <DQSegmented<'daily' | 'plan'>
              value={planSource}
              onChange={setPlanSource}
              options={[
                { value: 'daily', title: '每日智能出卷' },
                { value: 'plan', title: '使用已存试卷' },
              ]}
            />
            {planSource === 'plan' && (
              <select
                value={planId}
                onChange={(e) => setPlanId(e.target.value)}
                className="w-full rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2 text-[12.5px] text-dq-ink outline-none"
              >
                {(overview?.plans ?? []).map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.title}
                  </option>
                ))}
              </select>
            )}
          </div>
        )}

        {planSource === 'daily' && (
          <>
            <div>
              <FieldLabel>考察板块</FieldLabel>
              <div className="flex flex-wrap gap-1.5">
                {sectionOpts.map((sec) => {
                  const on = sections.includes(sec)
                  return (
                    <button
                      key={sec}
                      type="button"
                      onClick={() => toggleSection(sec)}
                      className={`rounded-full px-3 py-1 text-[12px] font-medium cursor-pointer transition-colors ${
                        on
                          ? 'bg-dq-accent-fill text-white'
                          : 'border border-dq-line bg-dq-surface text-dq-ink hover:bg-dq-hover'
                      }`}
                    >
                      {sec}
                    </button>
                  )
                })}
              </div>
            </div>

            <div className="grid grid-cols-3 gap-2.5">
              <div>
                <FieldLabel>目标题量</FieldLabel>
                <DQInput
                  type="number"
                  min={1}
                  max={100}
                  value={total}
                  onChange={(e) => setTotal(e.target.value)}
                  className="dq-tabular"
                />
              </div>
              <div>
                <FieldLabel>到期复述上限</FieldLabel>
                <DQInput
                  type="number"
                  min={0}
                  max={100}
                  value={reviewLimit}
                  onChange={(e) => setReviewLimit(e.target.value)}
                  className="dq-tabular"
                />
              </div>
              <div>
                <FieldLabel>项目/经历占比 %</FieldLabel>
                <DQInput
                  type="number"
                  min={0}
                  max={100}
                  step={5}
                  value={ratioPct}
                  onChange={(e) => setRatioPct(e.target.value)}
                  className="dq-tabular"
                />
              </div>
            </div>
          </>
        )}
      </div>
    </DQDialog>
  )
}

function SavedPlansModal({ onClose }: { onClose: () => void }) {
  const overview = useInterviewStore((s) => s.overview)
  const run = useInterviewStore((s) => s.run)
  const setActiveBankSessionId = useInterviewStore((s) => s.setActiveBankSessionId)
  const plans = overview?.plans ?? []

  return (
    <DQDialog open title={`已存试卷（${plans.length}）`} onClose={onClose} width={500} canvasBody>
      {plans.length === 0 ? (
        <div className="py-10 text-center text-[13px] text-dq-secondary">
          暂无已存试卷，发起每日模拟面试时会自动保存试卷。
        </div>
      ) : (
        <div className="space-y-2">
          {plans.map((p) => (
            <DQCard key={p.id} radius={10} className="flex items-center justify-between gap-2 p-3">
              <div className="min-w-0">
                <div className="truncate text-[13px] font-semibold text-dq-ink">{p.title}</div>
                <div className="dq-tabular text-[11px] text-dq-secondary">
                  {p.items.length} 题 · 复述 {p.reviews.length} 题
                </div>
              </div>
              <div className="flex items-center gap-1">
                <DQButton
                  prominent
                  onClick={async () => {
                    const ov = await run(
                      () => interviewApi.startBankSession({ mode: 'plan', planId: p.id }),
                      '已按此试卷开始模拟面试',
                    )
                    if (ov?.sessionId) {
                      onClose()
                      setActiveBankSessionId(ov.sessionId)
                    }
                  }}
                >
                  开考
                </DQButton>
                <DQIconButton
                  onClick={() => void run(() => interviewApi.deletePlan(p.id), '已删除试卷')}
                  title="删除试卷"
                >
                  <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
                </DQIconButton>
              </div>
            </DQCard>
          ))}
        </div>
      )}
    </DQDialog>
  )
}

function JobDescriptionsModal({ onClose }: { onClose: () => void }) {
  const overview = useInterviewStore((s) => s.overview)
  const run = useInterviewStore((s) => s.run)
  const setModal = useInterviewStore((s) => s.setModal)
  const openHistoryItem = useInterviewStore((s) => s.openHistoryItem)
  const showToast = useAppStore((s) => s.showToast)

  const jds = overview?.jobDescriptions ?? []
  const freeSessions = overview?.freeSessions ?? []

  const [query, setQuery] = useState('')
  const [selectedId, setSelectedId] = useState<string | null>(jds[0]?.id ?? null)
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

  const activeJD: JobDescription | null =
    jds.find((j) => j.id === selectedId) ?? filtered[0] ?? null

  const linkedSessions = (jd: JobDescription) =>
    freeSessions.filter(
      (s) =>
        s.jobDescriptionID === jd.id ||
        (jd.company && s.companyName === jd.company && s.role === jd.role),
    )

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
        ? await run(
            () => interviewApi.updateJD(activeJD.id, { company, role, content }),
            '已更新岗位 JD',
          )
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
                const count = linkedSessions(jd).length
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
                    <div className={`dq-tabular mt-0.5 flex items-center justify-between text-[10.5px] ${sel ? 'text-white/80' : 'text-dq-secondary'}`}>
                      <span>{jd.content.length} 字 · {jd.updatedAt.slice(0, 10)}</span>
                      {count > 0 && <span>{count} 场面试</span>}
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
                  <FieldLabel>目标公司（选填）</FieldLabel>
                  <DQInput value={company} onChange={(e) => setCompany(e.target.value)} placeholder="如：字节跳动" />
                </div>
                <div>
                  <FieldLabel>目标岗位</FieldLabel>
                  <DQInput value={role} onChange={(e) => setRole(e.target.value)} placeholder="如：后端研发工程师" />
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
                    prominent
                    icon={<Sparkles className="h-3.5 w-3.5" />}
                    onClick={() => setModal({ kind: 'freeSetup', preselectedJdId: activeJD.id })}
                  >
                    用此 JD 开始自由面试
                  </DQButton>
                  <DQIconButton
                    onClick={() => void run(() => interviewApi.deleteJD(activeJD.id), '已删除 JD')}
                    title="删除 JD"
                  >
                    <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
                  </DQIconButton>
                </div>
              </div>

              <div className="max-h-[260px] flex-1 overflow-y-auto rounded-[9px] border border-dq-line bg-dq-canvas p-3 text-[12.5px] leading-relaxed text-dq-ink whitespace-pre-wrap">
                {activeJD.content}
              </div>

              {linkedSessions(activeJD).length > 0 && (
                <div className="space-y-1.5">
                  <div className="text-[12px] font-semibold text-dq-secondary">
                    关联模拟面试（{linkedSessions(activeJD).length} 场）
                  </div>
                  <div className="flex flex-wrap gap-1.5">
                    {linkedSessions(activeJD).map((s) => (
                      <button
                        key={s.id}
                        type="button"
                        onClick={() => {
                          onClose()
                          openHistoryItem(`free:${s.id}`)
                        }}
                        className="rounded-full bg-dq-soft px-2.5 py-1 text-[11.5px] font-medium text-dq-accent hover:bg-dq-accent hover:text-white cursor-pointer"
                      >
                        {s.roundTitle} · {s.createdAt.slice(0, 10)}
                        {s.resultSummary?.overallScore != null ? ` (${s.resultSummary.overallScore}分)` : ''}
                      </button>
                    ))}
                  </div>
                </div>
              )}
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
  onClose,
}: {
  preselectedJdId?: string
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
  const initialJD = preselectedJdId ? jds.find((j) => j.id === preselectedJdId) : undefined

  const [company, setCompany] = useState(initialJD?.company ?? '')
  const [role, setRole] = useState(initialJD?.role ?? String(overview?.config.default_role || '后端工程师'))
  const [round, setRound] = useState('firstRound')
  const [topics, setTopics] = useState<string[]>(['project', 'fundamentals', 'systemDesign'])
  const [qCount, setQCount] = useState(8)
  const [followupDepth, setFollowupDepth] = useState('standard')
  const [feedbackMode, setFeedbackMode] = useState('endSummary')
  const [pressureVerify, setPressureVerify] = useState(false)
  const [resumeId, setResumeId] = useState(resumes[0]?.id ?? '')
  const [jdId, setJdId] = useState(initialJD?.id ?? '')
  const [jdText, setJdText] = useState(initialJD?.content ?? '')
  const [projectIds, setProjectIds] = useState<string[]>(projects.map((p) => p.id))
  const [experienceIds, setExperienceIds] = useState<string[]>(experiences.map((e) => e.id))

  const [prompt, setPrompt] = useState('')
  const [copied, setCopied] = useState(false)

  const hasModel = (aiProfiles?.profiles?.length ?? 0) > 0

  useEffect(() => {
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
          resumeId,
          jobDescriptionId: jdId,
          jobDescription: jdText,
          projectIds,
          experienceIds,
        })
        .then((res) => setPrompt(res.prompt))
        .catch(() => {})
    }, 180)
    return () => window.clearTimeout(timer)
  }, [company, role, round, topics, qCount, followupDepth, feedbackMode, pressureVerify, resumeId, jdId, jdText, projectIds, experienceIds])

  const toggle = (list: string[], id: string, setter: (v: string[]) => void) =>
    setter(list.includes(id) ? list.filter((x) => x !== id) : [...list, id])

  const handleCopyExternal = async () => {
    if (!prompt) return
    await navigator.clipboard.writeText(prompt)
    setCopied(true)
    showToast('已复制外部 AI 面试提示词（完成后可点「导入外部回执」）', 'success')
    window.setTimeout(() => setCopied(false), 1800)
  }

  const handleStartInApp = async () => {
    const ov = await run(
      () =>
        interviewApi.createFreeSession({
          company,
          role,
          round,
          topics,
          questionCount: qCount,
          followupDepth,
          feedbackMode,
          pressureVerify,
          resumeId,
          jobDescriptionId: jdId,
          jobDescription: jdText,
          projectIds,
          experienceIds,
        }),
      '自由 AI 面试已开启',
    )
    if (ov?.freeSession?.id) {
      onClose()
      setActiveFreeSessionId(ov.freeSession.id)
    }
  }

  return (
    <DQDialog
      open
      title="配置自由 AI 面试（直连流式 / 外部 AI 通用）"
      onClose={onClose}
      width={920}
      canvasBody
      footer={
        <>
          <DQButton icon={<Download className="h-3.5 w-3.5" />} onClick={() => setModal({ kind: 'importReceipt' })}>
            导入外部回执
          </DQButton>
          <DQButton
            icon={copied ? <Check className="h-3.5 w-3.5 text-dq-success" /> : <Copy className="h-3.5 w-3.5" />}
            onClick={() => void handleCopyExternal()}
          >
            {copied ? '已复制提示词' : '复制给外部 AI'}
          </DQButton>
          <DQButton
            prominent
            disabled={!hasModel}
            title={hasModel ? '使用当前默认 AI 模型流式对话' : '请先在「设置」中配置至少一个 AI 模型'}
            icon={<Sparkles className="h-3.5 w-3.5" />}
            onClick={() => void handleStartInApp()}
          >
            {hasModel ? '在软件内开始面试' : '请先在设置中配置 AI 模型'}
          </DQButton>
        </>
      }
    >
      <div className="grid grid-cols-1 gap-4 md:grid-cols-[360px_1fr]">
        {/* Left Config */}
        <div className="space-y-3">
          <DQCard radius={10} className="space-y-2.5 p-3">
            <div className="grid grid-cols-2 gap-2">
              <div>
                <FieldLabel>目标公司（选填）</FieldLabel>
                <DQInput value={company} onChange={(e) => setCompany(e.target.value)} placeholder="字节跳动" />
              </div>
              <div>
                <FieldLabel>目标岗位</FieldLabel>
                <DQInput value={role} onChange={(e) => setRole(e.target.value)} />
              </div>
            </div>

            <div>
              <FieldLabel>面试轮次</FieldLabel>
              <DQSegmented
                fill
                value={round}
                onChange={setRound}
                options={[
                  { value: 'firstRound', title: '一面' },
                  { value: 'secondRound', title: '二面' },
                  { value: 'pressure', title: '压力面' },
                  { value: 'coaching', title: '引导' },
                ]}
              />
            </div>

            <div>
              <FieldLabel>考察模块</FieldLabel>
              <div className="flex flex-wrap gap-1.5">
                {[
                  ['project', '项目深挖'],
                  ['fundamentals', '八股基础'],
                  ['systemDesign', '系统设计'],
                  ['algorithm', '手撕算法'],
                ].map(([k, label]) => {
                  const on = topics.includes(k)
                  return (
                    <button
                      key={k}
                      type="button"
                      onClick={() => toggle(topics, k, setTopics)}
                      className={`rounded-full px-2.5 py-1 text-[11.5px] cursor-pointer ${
                        on ? 'bg-dq-accent-fill text-white' : 'bg-dq-canvas text-dq-ink hover:bg-dq-hover'
                      }`}
                    >
                      {label}
                    </button>
                  )
                })}
              </div>
            </div>

            <div className="flex items-center justify-between gap-2">
              <FieldLabel>总题数</FieldLabel>
              <div className="flex items-center gap-1">
                {[5, 8, 12, 15].map((n) => (
                  <button
                    key={n}
                    type="button"
                    onClick={() => setQCount(n)}
                    className={`dq-tabular rounded-full px-2.5 py-0.5 text-[11.5px] cursor-pointer ${
                      qCount === n ? 'bg-dq-accent-fill text-white' : 'bg-dq-canvas text-dq-secondary hover:bg-dq-hover'
                    }`}
                  >
                    {n} 题
                  </button>
                ))}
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
              <span className="text-[12px] text-dq-secondary">开启压力验真（反问压测细节）</span>
              <DQSwitch checked={pressureVerify} onChange={setPressureVerify} />
            </div>
          </DQCard>

          <DQCard radius={10} className="space-y-2.5 p-3">
            <div>
              <FieldLabel>关联个人简历（可选）</FieldLabel>
              <select
                value={resumeId}
                onChange={(e) => setResumeId(e.target.value)}
                className="w-full rounded-[8px] border border-dq-line bg-dq-canvas px-2.5 py-1.5 text-[12px] text-dq-ink outline-none"
              >
                <option value="">不附带简历</option>
                {resumes.map((r) => (
                  <option key={r.id} value={r.id}>
                    {r.title} ({r.file_extension.toUpperCase()})
                  </option>
                ))}
              </select>
            </div>

            <div>
              <FieldLabel>关联岗位 JD（可选）</FieldLabel>
              {jds.length > 0 && (
                <select
                  value={jdId}
                  onChange={(e) => {
                    const id = e.target.value
                    setJdId(id)
                    const found = jds.find((j) => j.id === id)
                    if (found) {
                      setJdText(found.content)
                      if (found.company) setCompany(found.company)
                      if (found.role) setRole(found.role)
                    }
                  }}
                  className="mb-1.5 w-full rounded-[8px] border border-dq-line bg-dq-canvas px-2.5 py-1.5 text-[12px] text-dq-ink outline-none"
                >
                  <option value="">手动粘贴或留空…</option>
                  {jds.map((j) => (
                    <option key={j.id} value={j.id}>
                      {jdDisplayTitle(j)}
                    </option>
                  ))}
                </select>
              )}
              <DQTextarea
                rows={3}
                value={jdText}
                onChange={(e) => {
                  setJdText(e.target.value)
                  setJdId('')
                }}
                placeholder="粘贴目标岗位 JD，面试官将做 JD × 简历交叉提问…"
              />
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
        <div className="flex min-h-[460px] flex-col rounded-[10px] border border-dq-line bg-dq-surface p-3">
          <div className="mb-2 flex items-center justify-between gap-3 text-[12px] font-semibold text-dq-secondary">
            <span className="min-w-0 truncate">系统面试指令预览（含 way2offer-receipt 自动回执协议）</span>
            <span className="dq-tabular shrink-0 whitespace-nowrap text-[11px]">{prompt.length} 字</span>
          </div>
          <pre className="min-h-0 flex-1 overflow-auto rounded-[8px] bg-dq-canvas p-3 font-mono text-[11.5px] leading-[1.6] text-dq-ink whitespace-pre-wrap">
            {prompt}
          </pre>
        </div>
      </div>
    </DQDialog>
  )
}

const EXT_PROVIDERS = ['ChatGPT', 'Claude', 'DeepSeek', 'Gemini', '豆包', '外部 AI']

function ExternalReceiptImportModal({ onClose }: { onClose: () => void }) {
  const overview = useInterviewStore((s) => s.overview)
  const run = useInterviewStore((s) => s.run)
  const openHistoryItem = useInterviewStore((s) => s.openHistoryItem)

  const [providerName, setProviderName] = useState('ChatGPT')
  const [company, setCompany] = useState('')
  const [role, setRole] = useState(String(overview?.config.default_role || '后端工程师'))
  const [roundTitle, setRoundTitle] = useState('技术一面')
  const [qCount, setQCount] = useState(8)
  const [rawText, setRawText] = useState('')
  const [parsed, setParsed] = useState<ParsedReceipt | null>(null)

  useEffect(() => {
    if (!rawText.trim()) {
      setParsed(null)
      return
    }
    const timer = window.setTimeout(() => {
      interviewApi
        .previewExternalReceipt(rawText)
        .then((res) => {
          setParsed(res.parsed)
          if (res.parsed.company && !company.trim()) setCompany(res.parsed.company)
          if (res.parsed.role) setRole(res.parsed.role)
          if (res.parsed.round) setRoundTitle(res.parsed.round)
          if (res.parsed.questionCount > 0) setQCount(res.parsed.questionCount)
        })
        .catch(() => {})
    }, 220)
    return () => window.clearTimeout(timer)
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
          topicsSummary: '',
          rawText,
        }),
      '外部 AI 复盘回执已导入',
    )
    if (ov?.importedSessionId) {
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
          <DQButton prominent disabled={!rawText.trim()} icon={<FileText className="h-3.5 w-3.5" />} onClick={() => void handleImport()}>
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
                    providerName === p ? 'bg-dq-accent-fill text-white' : 'bg-dq-canvas text-dq-ink hover:bg-dq-hover'
                  }`}
                >
                  {p}
                </button>
              ))}
            </div>
          </div>
          <div>
            <FieldLabel>公司（自动从回执识别或手填）</FieldLabel>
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
            <FieldLabel>粘贴外部 AI 的完整复盘报告或 ```way2offer-receipt``` JSON</FieldLabel>
            <DQTextarea
              rows={11}
              value={rawText}
              onChange={(e) => setRawText(e.target.value)}
              placeholder="直接粘贴 ChatGPT / Claude / DeepSeek 输出的复盘报告即可自动提取分数、JD 匹配度与逐题薄弱点…"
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
