import { exportPlan } from './interviewExport'
import { useState } from 'react'
import { Bookmark, Copy, Sparkles, TriangleAlert } from 'lucide-react'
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
type SourceMode = 'daily' | 'jd'
type JDExecutionMode = 'direct' | 'external'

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
  initialSource?: SourceMode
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
    (m) => m.day === formatLocalDayKey(new Date()) && m.source_mode !== 'jd',
  )
  const prior = initialMode === 'memorization' ? todayDaily : undefined
  const projects = bank?.projects ?? []
  const experiences = bank?.experiences ?? []
  const [mode, setMode] = useState(initialMode)
  const memo = mode === 'memorization'
  const available = ['项目', '八股']
  if (experiences.length || bank?.questions.some((q) => q.section === '实习/正职')) available.unshift('实习/正职')
  if (memo) available.push('算法')
  const matchedInitialJD =
    (preselectedJdId ? jds.find((j) => j.id === preselectedJdId) : undefined) ?? jds[0]
  const activeAIProfile = aiProfiles?.profiles.find((p) => p.id === aiProfiles.activeID)
  const [role, setRole] = useState(
    (preselectedJdId && matchedInitialJD?.role) || prior?.role || overview?.config.default_role || '后端工程师',
  )
  const [projectIds, setProjects] = useState(prior?.projects ?? projects.map((p) => p.id))
  const [experienceIds, setExperiences] = useState(prior?.experiences ?? experiences.map((p) => p.id))
  const [sections, setSections] = useState(prior?.sections ?? available.filter((s) => s !== '算法'))
  const [source, setSource] = useState<SourceMode>(
    initialMode === 'memorization' && initialSource === 'jd' ? 'jd' : 'daily',
  )
  const [selectedJdId, setSelectedJdId] = useState<string>(matchedInitialJD?.id ?? '__new__')
  const [jdCompany, setJdCompany] = useState(matchedInitialJD?.company ?? '')
  const [jobDescription, setJobDescription] = useState(matchedInitialJD?.content ?? '')
  const [jdMaxTotal, setJdMaxTotal] = useState(20)
  const [jdExecMode, setJdExecMode] = useState<JDExecutionMode>(activeAIProfile?.model ? 'direct' : 'external')
  const [jdExternalResponse, setJdExternalResponse] = useState('')
  const [jdCopiedInfo, setJdCopiedInfo] = useState('')
  const [total, setTotal] = useState(prior?.total || Number(overview?.config.questions_per_session) || 24)
  const [reviews, setReviews] = useState(prior?.review_limit ?? 8)
  const [sprint, setSprint] = useState(prior?.fresh != null)
  const [fresh, setFresh] = useState(prior?.fresh ?? 16)
  const [ratio, setRatio] = useState(Math.round((prior?.ratio ?? 0.5) * 100))
  const [day, setDay] = useState(1)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const count = bank?.memorization_bank_ids?.length ?? 0
  const active = sections.filter((s) => available.includes(s))
  const isJDMode = memo && source === 'jd'
  const isJDExternalMode = isJDMode && jdExecMode === 'external'
  const jdEligibleCount = (bank?.questions ?? []).filter((q) => {
    if (q.status?.toLowerCase() === 'deprecated') return false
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
  async function copyExternalJDPrompt() {
    if (busy || !bank) return
    if (!active.length) return setError('请至少选择一个分区。')
    if (active.includes('项目') && !projectIds.length) return setError('请选择一个项目，或取消项目分区。')
    if (active.includes('实习/正职') && !experienceIds.length)
      return setError('请选择一段经历，或取消实习/正职分区。')
    if (!jobDescription.trim()) return setError('请先选择或粘贴岗位 JD 内容。')
    setError('')
    setBusy(true)
    try {
      const built = await interviewApi.buildJDExternalPrompt({
        jdId: selectedJdId === '__new__' ? '' : selectedJdId,
        company: jdCompany,
        role,
        jobDescription,
        sections: active,
        projectIds,
        experienceIds,
        maxTotal: jdMaxTotal,
      })
      await navigator.clipboard.writeText(built.prompt)
      setJdCopiedInfo(`已复制（${built.candidateCount} 题，${built.charCount} 字）`)
      showToast('已复制 JD 出卷提示词，可粘贴给外部 AI 执行', 'success')
    } catch (e) {
      setError(e instanceof Error ? e.message : '生成外部 AI 提示词失败')
    } finally {
      setBusy(false)
    }
  }
  async function start() {
    if (busy || !bank) return
    if (!active.length) return setError('请至少选择一个分区。')
    if (active.includes('项目') && !projectIds.length) return setError('请选择一个项目，或取消项目分区。')
    if (active.includes('实习/正职') && !experienceIds.length)
      return setError('请选择一段经历，或取消实习/正职分区。')
    if (isJDMode) {
      if (!jobDescription.trim()) return setError('请先选择或粘贴岗位 JD 内容。')
      if (isJDExternalMode && !jdExternalResponse.trim()) return setError('请先粘贴外部 AI 返回的 JSON 结果。')
      setBusy(true)
      try {
        const basePayload = {
          jdId: selectedJdId === '__new__' ? '' : selectedJdId,
          company: jdCompany,
          role,
          jobDescription,
          sections: active,
          projectIds,
          experienceIds,
          maxTotal: jdMaxTotal,
        }
        const ov = isJDExternalMode
          ? await interviewApi.importJDExternalMemorization({ ...basePayload, rawResponse: jdExternalResponse })
          : await interviewApi.createJDMemorization(basePayload)
        store.applyOverview(ov)
        if (ov.memorizationId) viewList(ov.memorizationId)
      } catch (e) {
        setError(e instanceof Error ? e.message : '无法按 JD 生成背诵试卷')
      } finally {
        setBusy(false)
      }
      return
    }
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
        const session = ov.sessions.find((s) => s.session_id === ov.sessionId)
        if (session) exportPlan(session)
        onClose()
        store.setActiveBankSessionId(ov.sessionId)
      }
    } catch (e) {
      setError(e instanceof Error ? e.message : '无法生成练习')
    } finally {
      setBusy(false)
    }
  }
  return (
    <DQDialog
      open
      canvasBody
      hideTitleBar
      title="新练习"
      width={560}
      maxHeight={isJDMode ? 'min(760px, 94dvh)' : 'min(600px, 92dvh)'}
      onClose={() => {
        if (!busy) onClose()
      }}
      footer={
        <div className="flex w-full flex-wrap items-center gap-2">
          <DQButton disabled={busy} onClick={onClose}>
            取消
          </DQButton>
          <span className="flex-1" />
          {busy && isJDMode && (
            <span className="text-[11.5px] text-dq-secondary">正在结合 JD 严格筛选高相关题目…</span>
          )}
          {!busy && memo && today && (
            <DQButton disabled={busy} onClick={() => viewList(today.memorization_id)}>
              查看已有清单
            </DQButton>
          )}
          {!isJDMode && !count ? (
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
                (isJDMode && jdEligibleCount === 0) ||
                (isJDExternalMode && !jdExternalResponse.trim())
              }
              onClick={start}
            >
              {isJDMode
                ? isJDExternalMode
                  ? '解析并生成 JD 背诵试卷'
                  : busy
                    ? '筛选中…'
                    : '生成 JD 背诵试卷'
                : memo
                  ? '生成清单'
                  : '开始面试'}
            </DQButton>
          )}
        </div>
      }
    >
      <fieldset disabled={busy} className="min-w-0 space-y-3.5 text-[13px]" onChange={() => setError('')}>
        <h2 className="text-[20px] font-semibold">新练习</h2>
        <DQSegmented<Mode>
          fill
          value={mode}
          onChange={(m) => {
            setMode(m)
            if (m !== 'memorization' && source === 'jd') setSource('daily')
            setError('')
          }}
          options={[
            { value: 'interview', title: '知识库面试' },
            { value: 'memorization', title: '直接背诵' },
          ]}
        />
        <div className="flex items-center gap-2 rounded-[8px] bg-dq-soft/60 px-3 py-2 text-[11.5px] text-dq-secondary">
          {isJDMode ? (
            jdEligibleCount > 0 ? (
              <>
                <Sparkles className="size-3 shrink-0 text-dq-accent" />
                将从全知识库（当前范围 {jdEligibleCount} 题）严格筛选高度相关题目，宁缺毋滥
              </>
            ) : (
              <>
                <TriangleAlert className="size-3 shrink-0 text-dq-warning" />
                当前所选分区/项目在知识库中暂无可用题目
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
                setError('')
              }}
              options={[
                { value: 'daily', title: '每日出卷' },
                { value: 'jd', title: '按 JD 出卷' },
              ]}
            />
          </div>
        )}
        {isJDMode ? (
          <DQCard radius={10} className="space-y-2.5 p-3">
            <label className="flex items-center justify-between gap-2 text-[12px] text-dq-secondary">
              目标岗位 JD
              <select
                className="max-w-[65%] rounded bg-dq-hover p-1 text-dq-ink"
                value={selectedJdId}
                onChange={(e) => {
                  const id = e.target.value
                  setSelectedJdId(id)
                  setError('')
                  if (id === '__new__') {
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
                <option value="__new__">粘贴新 JD（自动保存）</option>
                {jds.map((j) => (
                  <option key={j.id} value={j.id}>
                    {jdDisplayTitle(j)}{j.content?.trim() ? '' : '（未填 JD）'}
                  </option>
                ))}
              </select>
            </label>
            <DQInput
              aria-label="公司名称"
              placeholder="公司名称，例如：字节跳动"
              value={jdCompany}
              onChange={(e) => setJdCompany(e.target.value)}
            />
            <DQTextarea
              aria-label="岗位 JD 正文"
              rows={5}
              placeholder="粘贴目标岗位职责与任职要求，系统将按 JD 从知识库严格筛选高相关题目（生成后自动保存 JD）…"
              value={jobDescription}
              onChange={(e) => setJobDescription(e.target.value)}
            />
            <div className="flex flex-wrap items-center justify-between gap-2 text-[11px] text-dq-secondary">
              <span>
                {jobDescription.trim()
                  ? `已载入 JD（${jobDescription.trim().length} 字）`
                  : '请粘贴或选择已保存的岗位 JD'}
              </span>
              <span className={activeAIProfile?.model ? 'text-dq-secondary' : 'text-dq-warning'}>
                {activeAIProfile?.model
                  ? `筛选模型：${activeAIProfile.name} · ${activeAIProfile.model}`
                  : '未配置 AI 模型（可切换下方外部 AI 执行）'}
              </span>
            </div>
            <div className="border-t border-dq-line pt-2 space-y-1">
              <Quantity label="题量上限" min={1} max={100} value={jdMaxTotal} change={setJdMaxTotal} />
              <div className="text-[10.5px] text-dq-secondary">
                仅作上限，只选高度相关题目，绝不凑数
              </div>
            </div>
            <div className="border-t border-dq-line pt-2.5 space-y-2">
              <div className="flex items-center justify-between gap-2">
                <FieldLabel>执行方式</FieldLabel>
                {isJDExternalMode && (
                  <span className="text-[10.5px] text-dq-secondary">
                    无需配置 API Key，复制给外部 AI 执行
                  </span>
                )}
              </div>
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
              {isJDExternalMode && (
                <div className="space-y-2 pt-1">
                  <div className="flex flex-wrap items-center gap-2">
                    <DQButton
                      prominent
                      disabled={busy || !jobDescription.trim() || jdEligibleCount === 0}
                      onClick={() => void copyExternalJDPrompt()}
                    >
                      <Copy className="mr-1 inline h-3.5 w-3.5" />
                      1. 复制出卷提示词给外部 AI
                    </DQButton>
                    {jdCopiedInfo && (
                      <span className="text-[11px] font-medium text-dq-success">{jdCopiedInfo}</span>
                    )}
                  </div>
                  <div className="space-y-1">
                    <div className="text-[11px] font-medium text-dq-secondary">
                      2. 粘贴外部 AI 返回的 JSON 结果
                    </div>
                    <DQTextarea
                      aria-label="外部 AI 返回的 JD 出卷 JSON"
                      rows={5}
                      className="font-mono text-[11.5px]"
                      placeholder="把外部 AI 回复的 ```json ... ``` 或 JSON 文本直接粘贴到这里，系统将严格校验题号并生成 JD 背诵试卷…"
                      value={jdExternalResponse}
                      onChange={(e) => setJdExternalResponse(e.target.value)}
                    />
                  </div>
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
