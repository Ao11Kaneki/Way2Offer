import { BooksIcon } from '@/components/dq/NavigationIcons'
import { useEffect, useMemo, useState } from 'react'
import {
  ArrowUpRight,
  BookText,
  GalleryVerticalEnd,
  Briefcase,
  ChevronRight,
  History,
  Download,
  MessageSquareQuote,
  MessagesSquare,
  Play,
  RefreshCw,
  Sparkles,
} from 'lucide-react'
import { DQButton, DQCard, DQIconButton, DQSegmented, ProgressBar } from '@/components/dq'
import { ImportWorkbenchModal } from '@/features/library/ImportWorkbenchModal'
import { QuickNoteEntryButton } from '@/features/notes/QuickNoteEntryButton'
import { bankSessionAverage } from '@/lib/interviewTypes'
import { useAppStore } from '@/stores/useAppStore'
import { useInterviewStore } from '@/stores/useInterviewStore'
import { useLibraryStore } from '@/stores/useLibraryStore'
import { BankSessionView } from './BankSessionView'
import { FreeAISessionView } from './FreeAISessionView'
import { InterviewModals } from './InterviewModals'
import { InterviewReviewHub } from './InterviewReviewHub'
import { JobApplicationsView } from './JobApplicationsView'

export function InterviewView() {
  const overview = useInterviewStore((s) => s.overview)
  const loading = useInterviewStore((s) => s.loading)
  const busyLabel = useInterviewStore((s) => s.busyLabel)
  const load = useInterviewStore((s) => s.load)
  const mainTab = useInterviewStore((s) => s.mainTab)
  const setMainTab = useInterviewStore((s) => s.setMainTab)
  const setReviewSubTab = useInterviewStore((s) => s.setReviewSubTab)
  const openHistoryItem = useInterviewStore((s) => s.openHistoryItem)
  const activeBankSessionId = useInterviewStore((s) => s.activeBankSessionId)
  const activeFreeSessionId = useInterviewStore((s) => s.activeFreeSessionId)
  const setActiveBankSessionId = useInterviewStore((s) => s.setActiveBankSessionId)
  const setActiveFreeSessionId = useInterviewStore((s) => s.setActiveFreeSessionId)
  const setModal = useInterviewStore((s) => s.setModal)

  const libSnapshot = useLibraryStore((s) => s.snapshot)
  const loadLib = useLibraryStore((s) => s.load)
  const setRoute = useAppStore((s) => s.setRoute)
  const [workbench, setWorkbench] = useState<'project' | 'interview' | null>(null)

  useEffect(() => {
    if (!overview && !loading) void load()
    if (!libSnapshot) void loadLib()
  }, [overview, loading, load, libSnapshot, loadLib])

  const activeBankSession = useMemo(
    () =>
      activeBankSessionId
        ? (overview?.sessions.find((s) => s.status === 'active' && s.session_id === activeBankSessionId) ?? null)
        : null,
    [overview?.sessions, activeBankSessionId],
  )
  const activeFreeSession = useMemo(
    () =>
      activeFreeSessionId ? (overview?.freeSessions.find((s) => s.id === activeFreeSessionId) ?? null) : null,
    [overview?.freeSessions, activeFreeSessionId],
  )

  const resumableBank = overview?.sessions.find((s) => s.status === 'active') ?? null
  const resumableFree = overview?.freeSessions.find((s) => s.active) ?? null

  const recentRecords = useMemo(() => {
    if (!overview) return []
    const items: Array<{
      key: string
      badge: string
      title: string
      meta: string
      date: string
      sortKey: string
    }> = []
    for (const s of overview.sessions) {
      if (s.status !== 'finished') continue
      const avg = bankSessionAverage(s)
      const ts = s.finished_at || s.created_at
      items.push({
        key: `bank:${s.session_id}`,
        badge: '知识库',
        title: s.role,
        meta: `${(s.events ?? []).length} 题${avg !== null ? ` · ${avg} 分` : ''}`,
        date: ts.slice(5, 10),
        sortKey: ts,
      })
    }
    for (const f of overview.freeSessions) {
      if (f.active) continue
      const ts = f.finishedAt || f.createdAt
      items.push({
        key: `free:${f.id}`,
        badge: f.source === 'externalReceipt' ? '外部 AI' : '自由 AI',
        title: f.companyName ? `${f.companyName} · ${f.role}` : f.role,
        meta: `${f.roundTitle}${f.resultSummary?.overallScore != null ? ` · ${f.resultSummary.overallScore} 分` : ''}`,
        date: ts.slice(5, 10),
        sortKey: ts,
      })
    }
    for (const m of overview.memorizations) {
      const sm = m.source_mode ?? ''
      const isGen = sm === 'ai_generate'
      const isTargeted = isGen || sm === 'ai_select' || sm === 'jd' || sm === 'custom'
      const hasJD = Boolean(m.jd_id) || sm === 'jd'
      items.push({
        key: `mem:${m.memorization_id}`,
        badge: isGen ? 'AI 出题' : isTargeted ? 'AI 精选' : '背诵',
        title: isTargeted ? m.jd_title || m.title || `${m.role} 试卷` : `${m.role} 背诵清单`,
        meta: isGen
          ? `${(m.questions ?? []).length} 题 · 联动出题`
          : isTargeted
            ? `${(m.questions ?? []).length} 题 · ${hasJD ? 'JD 精选' : '题库精选'}`
            : `${(m.questions ?? []).length} 题`,
        date: m.day.slice(5, 10),
        sortKey: m.created_at || m.day,
      })
    }
    return items.sort((a, b) => b.sortKey.localeCompare(a.sortKey)).slice(0, 5)
  }, [overview])

  const questionCount = libSnapshot?.bank.questions.length ?? 0
  const freeWeakCount = (overview?.weak ?? []).filter((w) => w.source !== 'bank').length
  const attentionCount = (overview?.due.length ?? 0) + freeWeakCount
  const sections = (overview?.progress.sections ?? [])
    .filter((s) => s.total > 0 || s.section !== '实习/正职')
    .map((s) => ({ ...s, label: s.section === '实习/正职' ? s.section : s.section + '题' }))
  const memoIds = new Set(libSnapshot?.bank.memorization_bank_ids)
  const dueCount =
    overview?.due.filter((item) => !overview.progress.usingMemorizationBank || memoIds.has(item.questionID))
      .length ?? 0
  const overallRatio =
    overview && overview.progress.total > 0 ? overview.progress.practiced / overview.progress.total : 0

  return (
    <div className="relative flex h-full flex-col overflow-hidden bg-dq-canvas">
      {/* Top Header matching macOS InterviewView.swift */}
      <div className="flex flex-wrap items-center justify-between gap-2.5 border-b border-dq-line px-[22px] pt-[16px] pb-[12px]">
        <DQSegmented<'practice' | 'applications' | 'history'>
          value={mainTab}
          onChange={setMainTab}
          options={[
            { value: 'practice', title: '练习' },
            { value: 'applications', title: '投递进度' },
            { value: 'history', title: '复盘' },
          ]}
        />

        <div className="flex items-center flex-wrap gap-2">
          <QuickNoteEntryButton />
          {mainTab === 'practice' && (
            <>
              <DQButton
                icon={<BookText className="h-3.5 w-3.5" />}
                onClick={() => setModal({ kind: 'setup', initialMode: 'memorization' })}
              >
                直接背诵
              </DQButton>
              <DQButton
                prominent
                icon={<MessagesSquare className="h-3.5 w-3.5" />}
                onClick={() => setModal({ kind: 'setup', initialMode: 'interview' })}
              >
                知识库面试
              </DQButton>
            </>
          )}
          <DQIconButton
            disabled={loading}
            onClick={() => {
              void load()
              void loadLib()
            }}
            title="刷新"
          >
            <RefreshCw className={`h-3.5 w-3.5 ${loading ? 'animate-spin' : ''}`} />
            <span>刷新</span>
          </DQIconButton>
        </div>
      </div>

      {/* Main Content */}
      <div
        className={`min-h-0 flex-1 px-[22px] pt-[18px] pb-[22px] ${
          (mainTab === 'practice' && (activeBankSession || activeFreeSession)) || mainTab === 'applications'
            ? 'overflow-hidden'
            : 'overflow-y-auto'
        }`}
      >
        {activeBankSession && (
          <div hidden={mainTab !== 'practice'} className="h-full">
            <BankSessionView key={activeBankSession.session_id} session={activeBankSession} />
          </div>
        )}
        {activeFreeSession && (
          <div hidden={mainTab !== 'practice'} className="h-full">
            <FreeAISessionView key={activeFreeSession.id} initialSession={activeFreeSession} />
          </div>
        )}
        {!overview ? (
          <div className="flex h-full items-center justify-center text-[12.5px] text-dq-secondary">
            正在加载模拟面试中心…
          </div>
        ) : mainTab === 'applications' ? (
          <div className="h-full">
            <JobApplicationsView />
          </div>
        ) : mainTab === 'history' ? (
          <div className="h-full">
            <InterviewReviewHub />
          </div>
        ) : activeBankSession || activeFreeSession ? null : (
          <div className="flex min-h-full flex-col gap-[14px]">
            {/* Resume Banners */}
            {resumableBank && (
              <div className="flex flex-wrap items-center justify-between gap-2 rounded-[12px] border border-dq-accent/20 bg-[color-mix(in_srgb,var(--dq-soft)_60%,var(--dq-surface))] px-4 py-2.5">
                <div className="flex items-center gap-2 text-[13px] text-dq-ink">
                  <span className="h-2 w-2 rounded-full bg-dq-success" />
                  <span>
                    有一场进行中的知识库面试：<strong>{resumableBank.role}</strong>（第{' '}
                    {(resumableBank.events ?? []).length} 题）
                  </span>
                </div>
                <DQButton
                  prominent
                  icon={<Play className="h-3.5 w-3.5" />}
                  onClick={() => setActiveBankSessionId(resumableBank.session_id)}
                >
                  继续面试
                </DQButton>
              </div>
            )}

            {resumableFree && (
              <div className="flex flex-wrap items-center justify-between gap-2 rounded-[12px] border border-dq-accent/20 bg-[color-mix(in_srgb,var(--dq-soft)_60%,var(--dq-surface))] px-4 py-2.5">
                <div className="flex items-center gap-2 text-[13px] text-dq-ink">
                  <span className="h-2 w-2 rounded-full bg-dq-accent" />
                  <span>
                    有一场暂存的自由 AI 面试：<strong>{resumableFree.role}</strong>（已对话{' '}
                    {Math.ceil(resumableFree.messages.length / 2)} 轮）
                  </span>
                </div>
                <DQButton
                  prominent
                  icon={<Play className="h-3.5 w-3.5" />}
                  onClick={() => setActiveFreeSessionId(resumableFree.id)}
                >
                  继续面试
                </DQButton>
              </div>
            )}

            {/* Hero Card */}
            <DQCard radius={13} className="flex flex-wrap items-center justify-between gap-4 px-[18px] py-[13px]">
              <div className="flex items-center gap-3">
                <div className="flex h-[38px] w-[38px] shrink-0 items-center justify-center rounded-[11px] bg-dq-soft text-dq-accent">
                  <MessageSquareQuote className="h-[19px] w-[19px]" />
                </div>
                <h1 className="text-[19px] font-semibold tracking-[-0.4px] text-dq-ink">把学过的，讲清楚。</h1>
              </div>

              <div className="flex flex-wrap items-center gap-2">
                <button
                  type="button"
                  onClick={() => setRoute({ kind: 'library' })}
                  className="dq-tabular inline-flex items-center gap-1.5 rounded-full border border-dq-line bg-dq-canvas px-3 py-1.5 text-[12px] font-medium text-dq-ink hover:bg-dq-hover cursor-pointer"
                >
                  <BooksIcon className="h-3.5 w-3.5 text-dq-secondary" />
                  <span>{questionCount} 道题库</span>
                </button>
                <button
                  type="button"
                  onClick={() => {
                    setMainTab('history')
                    setReviewSubTab('review')
                  }}
                  className={`dq-tabular inline-flex items-center gap-1.5 rounded-full border px-3 py-1.5 text-[12px] font-medium cursor-pointer transition-colors ${
                    attentionCount > 0
                      ? 'border-dq-accent/30 bg-dq-soft text-dq-accent'
                      : 'border-dq-line bg-dq-canvas text-dq-secondary hover:bg-dq-hover'
                  }`}
                >
                  <History className="h-3.5 w-3.5" />
                  <span>
                    {attentionCount > 0 ? `${attentionCount} 道待巩固` : `${overview.due.length} 道到期复述`}
                  </span>
                </button>
              </div>
            </DQCard>

            {/* 3 Primary Mode Cards (exact 184px height, 40x40 icon box) */}
            <div className="grid grid-cols-1 gap-[14px] md:grid-cols-3">
              <PrimaryModeCard
                icon={<MessagesSquare className="h-5 w-5" />}
                title="知识库面试"
                subtitle="从背诵题库抽题问答，生成 AI 评分与复盘"
                cta="配置并开始面试"
                disabled={questionCount === 0}
                onClick={() => setModal({ kind: 'setup', initialMode: 'interview' })}
              />
              <PrimaryModeCard
                icon={<GalleryVerticalEnd className="h-5 w-5" />}
                title="自由 AI 面试"
                subtitle="结合简历、JD 与项目依据直连或外部 AI 面试"
                cta="配置并开始自由面试"
                onClick={() => setModal({ kind: 'freeSetup' })}
              />
              <PrimaryModeCard
                icon={<BookText className="h-5 w-5" />}
                title="直接背诵"
                subtitle="按每日配比或岗位 JD 生成背诵清单"
                cta="生成背诵清单"
                disabled={questionCount === 0}
                onClick={() => setModal({ kind: 'setup', initialMode: 'memorization' })}
              />
            </div>

            {/* 3 Secondary Entry Cards (exact 124px height, 34x34 icon box) */}
            <div className="grid grid-cols-1 gap-[14px] md:grid-cols-3">
              <SecondaryModeCard
                icon={<Download className="h-4 w-4" />}
                title="导入面经"
                subtitle="整理面经与存量题库，通过 Agent 核验入库"
                onClick={() => setWorkbench('interview')}
              />
              <SecondaryModeCard
                icon={<Briefcase className="h-4 w-4" />}
                title="岗位 JD 管理"
                subtitle="维护目标岗位要求，一键发起针对性面试"
                onClick={() => setModal({ kind: 'jds' })}
              />
              <SecondaryModeCard
                icon={<Sparkles className="h-4 w-4" />}
                title="建库内置 Skill"
                subtitle="从项目源码或实习经历生成全景文档与题库"
                onClick={() => setWorkbench('project')}
              />
            </div>

            {/* 2-Column Overview Panel */}
            <div className="mt-auto grid grid-cols-1 gap-[14px] md:grid-cols-2">
              {/* Left: 背诵题库进度 */}
              <DQCard radius={11} className="space-y-3 p-[14px]">
                <div className="flex items-center justify-between">
                  <span className="text-[13px] font-semibold text-dq-ink">
                    {overview.progress.usingMemorizationBank ? '背诵题库进度' : '总题库练习进度'}
                  </span>
                  <button
                    type="button"
                    onClick={() => setRoute({ kind: 'library' })}
                    className="inline-flex items-center gap-0.5 text-[11.5px] font-medium text-dq-accent hover:underline cursor-pointer"
                  >
                    查看题库 <ChevronRight className="h-3 w-3" />
                  </button>
                </div>

                <div className="space-y-1.5">
                  <div className="dq-tabular flex items-baseline justify-between text-[12px]">
                    <span className="font-semibold text-dq-ink">
                      已练 {overview.progress.practiced} / {overview.progress.total} 题
                    </span>
                    <span className="text-dq-accent font-semibold">{Math.round(overallRatio * 100)}%</span>
                  </div>
                  <ProgressBar value={overallRatio} height={5} />
                </div>

                <div className="flex flex-wrap gap-1.5">
                  {[...sections, { label: '到期复述', total: dueCount }].map((item) => (
                    <div key={item.label} className="min-w-[60px] flex-1 rounded-[8px] bg-dq-canvas px-2 py-1.5">
                      <div className="dq-tabular text-[15px] font-semibold text-dq-ink">{item.total}</div>
                      <div className="text-[10px] text-dq-secondary">{item.label}</div>
                    </div>
                  ))}
                </div>
                <div className="space-y-1.5 rounded-[8px] bg-dq-canvas p-2">
                  {sections.map((sec) => (
                    <div
                      key={sec.section}
                      className="dq-tabular flex items-center gap-2 text-[11px] text-dq-secondary"
                    >
                      <span className="w-14">{sec.label}</span>
                      <div className="flex-1">
                        <ProgressBar value={sec.total ? sec.practiced / sec.total : 0} height={4} />
                      </div>
                      <span className="min-w-12 text-right">
                        {sec.practiced}/{sec.total}
                      </span>
                    </div>
                  ))}
                </div>
              </DQCard>

              {/* Right: 最近练习记录 */}
              <DQCard radius={11} className="flex flex-col space-y-2.5 p-[14px]">
                <div className="flex items-center justify-between">
                  <span className="text-[13px] font-semibold text-dq-ink">最近练习记录</span>
                  <button
                    type="button"
                    onClick={() => {
                      setMainTab('history')
                      setReviewSubTab('records')
                    }}
                    className="inline-flex items-center gap-0.5 text-[11.5px] font-medium text-dq-accent hover:underline cursor-pointer"
                  >
                    全部复盘 <ChevronRight className="h-3 w-3" />
                  </button>
                </div>

                {recentRecords.length === 0 ? (
                  <div className="flex flex-1 items-center justify-center py-8 text-[12px] text-dq-secondary">
                    完成面试或背诵清单后，这里会展示最近 5 条记录。
                  </div>
                ) : (
                  <div className="space-y-1">
                    {recentRecords.map((rec) => (
                      <button
                        key={rec.key}
                        type="button"
                        onClick={() => openHistoryItem(rec.key)}
                        className="flex w-full items-center gap-2 rounded-[8px] px-2.5 py-2 text-left transition-colors hover:bg-dq-hover cursor-pointer"
                      >
                        <span className="shrink-0 rounded-full bg-dq-soft px-2 py-0.5 text-[10.5px] font-medium text-dq-accent">
                          {rec.badge}
                        </span>
                        <span className="min-w-0 flex-1 truncate text-[12.5px] font-medium text-dq-ink">
                          {rec.title}
                        </span>
                        <span className="dq-tabular shrink-0 text-[11px] text-dq-secondary">{rec.meta}</span>
                        <span className="dq-tabular shrink-0 text-[10.5px] text-dq-secondary/75">{rec.date}</span>
                      </button>
                    ))}
                  </div>
                )}
              </DQCard>
            </div>
          </div>
        )}
      </div>

      <InterviewModals />
      {busyLabel && <BusyOverlay label={busyLabel} />}
      {workbench && <ImportWorkbenchModal open initialScenario={workbench} onClose={() => setWorkbench(null)} />}
    </div>
  )
}

function PrimaryModeCard({
  icon,
  title,
  subtitle,
  cta,
  disabled = false,
  onClick,
}: {
  icon: React.ReactNode
  title: string
  subtitle: string
  cta: string
  disabled?: boolean
  onClick: () => void
}) {
  return (
    <button
      type="button"
      disabled={disabled}
      onClick={onClick}
      className="group flex min-h-[184px] flex-col justify-between rounded-[14px] border border-dq-line bg-dq-surface p-[22px] text-left shadow-[var(--dq-card-shadow)] transition-all hover:border-[color-mix(in_srgb,var(--dq-accent)_40%,transparent)] hover:bg-[color-mix(in_srgb,var(--dq-soft)_35%,var(--dq-surface))] disabled:opacity-50 disabled:cursor-not-allowed cursor-pointer"
    >
      <div className="flex items-start justify-between">
        <div className="flex h-[40px] w-[40px] items-center justify-center rounded-[11px] bg-dq-soft text-dq-accent">
          {icon}
        </div>
        <ArrowUpRight className="h-4 w-4 text-dq-secondary transition-transform group-hover:translate-x-0.5 group-hover:-translate-y-0.5 group-hover:text-dq-accent" />
      </div>
      <div className="space-y-1">
        <div className="text-[16px] font-semibold text-dq-ink">{title}</div>
        <div className="text-[12px] leading-relaxed text-dq-secondary">{subtitle}</div>
      </div>
      <div className="text-[12px] font-semibold text-dq-accent">{cta} →</div>
    </button>
  )
}

function SecondaryModeCard({
  icon,
  title,
  subtitle,
  onClick,
}: {
  icon: React.ReactNode
  title: string
  subtitle: string
  onClick: () => void
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      className="group flex min-h-[124px] flex-col gap-2 rounded-[13px] border border-dq-line bg-dq-surface p-[18px] text-left shadow-[var(--dq-card-shadow)] transition-all hover:border-[color-mix(in_srgb,var(--dq-accent)_35%,transparent)] hover:bg-[color-mix(in_srgb,var(--dq-soft)_30%,var(--dq-surface))] cursor-pointer"
    >
      <div className="flex items-center gap-2.5">
        <div className="flex h-[34px] w-[34px] items-center justify-center rounded-[9px] bg-dq-soft text-dq-accent">
          {icon}
        </div>
        <span className="flex-1 text-[14px] font-semibold text-dq-ink">{title}</span>
        <ChevronRight className="h-4 w-4 text-dq-secondary group-hover:text-dq-accent" />
      </div>
      <div className="space-y-0.5">
        <div className="text-[11.5px] leading-relaxed text-dq-secondary">{subtitle}</div>
      </div>
    </button>
  )
}

function BusyOverlay({ label }: { label: string }) {
  return (
    <div className="fixed inset-0 z-[100] flex items-center justify-center bg-black/25 backdrop-blur-[3px]">
      <div className="flex flex-col items-center gap-3 rounded-[16px] border border-dq-line bg-dq-surface/95 px-8 py-7 shadow-2xl">
        <RefreshCw className="h-6 w-6 animate-spin text-dq-accent" />
        <div className="text-[13.5px] font-medium text-dq-ink">{label}</div>
      </div>
    </div>
  )
}
