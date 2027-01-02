import { BooksIcon } from '@/components/dq/NavigationIcons'
import { useEffect, useMemo } from 'react'
import {
  ArrowUpRight,
  BookText,
  GalleryVerticalEnd,
  Briefcase,
  ChevronRight,
  History,
  MessageSquareQuote,
  MessagesSquare,
  Play,
  RefreshCw,
  TrendingUp,
} from 'lucide-react'
import { DQButton, DQCard, DQIconButton, DQSegmented, ProgressBar } from '@/components/dq'
import { QuickNoteEntryButton } from '@/features/notes/QuickNoteEntryButton'
import {
  bankSessionAverage,
  dailyQuizDisplayTitle,
  dailyQuizMasterySummary,
  interviewAttentionCount,
  isDailyQuizCompleted,
  isDailyQuizSession,
  jdDisplayTitle,
} from '@/lib/interviewTypes'
import { useAppStore } from '@/stores/useAppStore'
import { useInterviewStore } from '@/stores/useInterviewStore'
import { useLibraryStore } from '@/stores/useLibraryStore'
import { BankSessionView } from './BankSessionView'
import { FreeAISessionView } from './FreeAISessionView'
import { InterviewReviewHub } from './InterviewReviewHub'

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

  const resumableBank = overview?.sessions.find((s) => s.status === 'active' && !isDailyQuizSession(s)) ?? null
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
      const isQuiz = isDailyQuizSession(s)
      if (isQuiz && !isDailyQuizCompleted(s)) continue
      const avg = isQuiz ? null : bankSessionAverage(s)
      const ts = s.finished_at || s.created_at
      items.push({
        key: `bank:${s.session_id}`,
        badge: '知识库',
        title: isQuiz ? dailyQuizDisplayTitle(s) : s.role,
        meta: isQuiz ? dailyQuizMasterySummary(s) : `${(s.events ?? []).length} 题${avg !== null ? ` · ${avg} 分` : ''}`,
        date: ts.slice(5, 10),
        sortKey: ts,
      })
    }
    for (const f of overview.freeSessions) {
      if (f.active) continue
      const ts = f.finishedAt || f.createdAt
      const isExt = f.source === 'externalReceipt'
      items.push({
        key: `free:${f.id}`,
        badge: 'AI 面试',
        title: f.companyName ? `${f.companyName} · ${f.role}` : f.role,
        meta: `${isExt ? '外部回执 · ' : ''}${f.roundTitle}${f.resultSummary?.overallScore != null ? ` · ${f.resultSummary.overallScore} 分` : ''}`,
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
        badge: '背诵',
        title: isTargeted ? m.jd_title || m.title || `${m.role} 试卷` : `${m.role} 背诵清单`,
        meta: isGen
          ? `${(m.questions ?? []).length} 题 · AI 出题`
          : isTargeted
            ? `${(m.questions ?? []).length} 题 · ${hasJD ? 'JD 精选' : '题库精选'}`
            : `${(m.questions ?? []).length} 题 · 每日背诵`,
        date: m.day.slice(5, 10),
        sortKey: m.created_at || m.day,
      })
    }
    return items.sort((a, b) => b.sortKey.localeCompare(a.sortKey)).slice(0, 5)
  }, [overview])

  const questionCount = libSnapshot?.bank.questions.length ?? 0
  const attentionCount = interviewAttentionCount(overview)
  const passScore = overview?.config?.pass_score ?? 60
  const reviewBreakdown = useMemo(() => {
    if (!overview) return { due: 0, weak: 0 }
    const dueIds = new Set(overview.due.map((d) => d.questionID))
    const weak = overview.weak.filter((w) => w.source !== 'bank' || !dueIds.has(w.id)).length
    return { due: overview.due.length, weak }
  }, [overview])
  const topJDs = useMemo(() => {
    const list = [...(overview?.jobDescriptions ?? [])]
    return list.sort((a, b) => {
      const aHas = Boolean(a.content?.trim()) ? 1 : 0
      const bHas = Boolean(b.content?.trim()) ? 1 : 0
      if (aHas !== bHas) return bHas - aHas
      return (b.updatedAt || b.createdAt || '').localeCompare(a.updatedAt || a.createdAt || '')
    })
  }, [overview?.jobDescriptions])
  const scorePoints = useMemo(() => {
    if (!overview) return [] as number[]
    const rows: Array<{ sortKey: string; score: number }> = []
    for (const s of overview.sessions) {
      if (s.status !== 'finished' || isDailyQuizSession(s)) continue
      const avg = bankSessionAverage(s)
      if (avg !== null) rows.push({ sortKey: s.finished_at || s.created_at, score: Math.min(Math.max(avg, 0), 100) })
    }
    for (const f of overview.freeSessions) {
      if (f.active) continue
      const score = f.resultSummary?.overallScore
      if (typeof score === 'number') {
        rows.push({ sortKey: f.finishedAt || f.createdAt, score: Math.min(Math.max(score, 0), 100) })
      }
    }
    return rows
      .sort((a, b) => a.sortKey.localeCompare(b.sortKey))
      .slice(-10)
      .map((r) => r.score)
  }, [overview])
  const avgScore =
    scorePoints.length > 0 ? Math.round(scorePoints.reduce((a, b) => a + b, 0) / scorePoints.length) : null
  const passCount = scorePoints.filter((v) => v >= passScore).length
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
        <DQSegmented<'practice' | 'history'>
          value={mainTab}
          onChange={setMainTab}
          options={[
            { value: 'practice', title: '练习' },
            { value: 'history', title: '复盘' },
          ]}
        />

        <div className="flex items-center flex-wrap gap-2">
          <QuickNoteEntryButton />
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
          mainTab === 'practice' && (activeBankSession || activeFreeSession)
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

            {/* 3 Monochrome Native-Style Cards (134px height, aligned with page design language) */}
            <div className="grid grid-cols-1 gap-[14px] md:grid-cols-3">
              <SecondaryCardShell
                icon={<Briefcase className="h-4 w-4" />}
                title="岗位 JD 管理"
                meta={topJDs.length > 0 ? `${topJDs.length} 份` : '新建'}
                onClick={() => setModal({ kind: 'jds' })}
              >
                {topJDs.length === 0 ? (
                  <div className="grid h-full grid-cols-2 gap-2">
                    <MetricBox value="0" label="目标岗位" />
                    <MetricBox value="—" label="定向题单" />
                  </div>
                ) : (
                  <div className="flex flex-col gap-1.5">
                    {topJDs.slice(0, 2).map((jd) => (
                      <button
                        key={jd.id}
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation()
                          setModal({ kind: 'jds', initialJdId: jd.id })
                        }}
                        title={`打开「${jdDisplayTitle(jd)}」`}
                        className="flex w-full items-center gap-2 rounded-[8px] bg-dq-canvas px-2.5 py-[6.5px] text-left transition-colors hover:bg-dq-soft/70 cursor-pointer"
                      >
                        <span className="min-w-0 flex-1 truncate text-[12px] font-medium text-dq-ink">
                          {jdDisplayTitle(jd)}
                        </span>
                        <ChevronRight className="h-3 w-3 shrink-0 text-dq-secondary/65" />
                      </button>
                    ))}
                  </div>
                )}
              </SecondaryCardShell>

              <SecondaryCardShell
                icon={<History className="h-4 w-4" />}
                title="待巩固复盘"
                meta={`${attentionCount} 题`}
                onClick={() => {
                  setMainTab('history')
                  setReviewSubTab('review')
                }}
              >
                <div className="grid h-full grid-cols-2 gap-2">
                  <MetricBox value={String(reviewBreakdown.due)} label="到期复述" accent={reviewBreakdown.due > 0} />
                  <MetricBox value={String(reviewBreakdown.weak)} label="低分薄弱" accent={reviewBreakdown.weak > 0} />
                </div>
              </SecondaryCardShell>

              <SecondaryCardShell
                icon={<TrendingUp className="h-4 w-4" />}
                title="近期面试表现"
                meta={scorePoints.length === 0 ? '暂无' : `${scorePoints.length} 场`}
                onClick={() => {
                  setMainTab('history')
                  setReviewSubTab('records')
                }}
              >
                {scorePoints.length === 0 ? (
                  <div className="grid h-full grid-cols-2 gap-2">
                    <MetricBox value="—" label="最新得分" />
                    <MetricBox value="0/0" label="达标场次" />
                  </div>
                ) : scorePoints.length === 1 ? (
                  <div className="flex h-full flex-col gap-2">
                    <div className="grid flex-1 grid-cols-2 gap-2">
                      <MetricBox value={`${Math.round(scorePoints[0])} 分`} label="最新得分" accent />
                      <MetricBox value={`${passCount}/1`} label="达标场次" />
                    </div>
                    <ProgressBar value={Math.min(Math.max(scorePoints[0] / 100, 0), 1)} height={4} />
                  </div>
                ) : (
                  <div className="flex h-full gap-2">
                    <div className="w-[96px] shrink-0">
                      <MetricBox
                        value={`${Math.round(scorePoints[scorePoints.length - 1])} 分`}
                        label={`均分 ${avgScore}`}
                        accent
                      />
                    </div>
                    <div className="flex min-w-0 flex-1 items-center rounded-[8px] bg-dq-canvas px-1">
                      <ScoreSparkline points={scorePoints} passScore={passScore} height={52} />
                    </div>
                  </div>
                )}
              </SecondaryCardShell>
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

      {busyLabel && <BusyOverlay label={busyLabel} />}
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

function SecondaryCardShell({
  icon,
  title,
  meta,
  onClick,
  children,
}: {
  icon: React.ReactNode
  title: string
  meta: string
  onClick: () => void
  children: React.ReactNode
}) {
  return (
    <div
      role="button"
      tabIndex={0}
      onClick={onClick}
      onKeyDown={(e) => {
        if (e.key === 'Enter' || e.key === ' ') {
          e.preventDefault()
          onClick()
        }
      }}
      className="group flex min-h-[134px] flex-col gap-3 rounded-[13px] border border-dq-line bg-dq-surface px-4 py-3.5 text-left shadow-[var(--dq-card-shadow)] transition-all hover:border-[color-mix(in_srgb,var(--dq-accent)_32%,transparent)] hover:bg-[color-mix(in_srgb,var(--dq-soft)_24%,var(--dq-surface))] cursor-pointer"
    >
      <div className="flex items-center gap-2.5">
        <div className="flex h-8 w-8 shrink-0 items-center justify-center rounded-[9px] bg-dq-soft text-dq-accent">
          {icon}
        </div>
        <span className="min-w-0 flex-1 truncate text-[14.5px] font-semibold text-dq-ink">{title}</span>
        {meta && <span className="dq-tabular shrink-0 text-[11.5px] font-medium text-dq-secondary">{meta}</span>}
        <ChevronRight className="h-3 w-3 shrink-0 text-dq-secondary/75 transition-colors group-hover:text-dq-accent" />
      </div>
      <div className="flex-1">{children}</div>
    </div>
  )
}

function MetricBox({ value, label, accent = false }: { value: string; label: string; accent?: boolean }) {
  return (
    <div className="flex h-full flex-col justify-center rounded-[8px] bg-dq-canvas px-3 py-2">
      <div className={`dq-tabular truncate text-[16px] font-semibold leading-snug ${accent ? 'text-dq-accent' : 'text-dq-ink'}`}>
        {value}
      </div>
      <div className="truncate text-[11px] text-dq-secondary">{label}</div>
    </div>
  )
}

function ScoreSparkline({ points, passScore, height }: { points: number[]; passScore: number; height: number }) {
  if (points.length < 2) return null
  const width = 180
  const padX = 5
  const padY = 5
  const w = width - padX * 2
  const h = height - padY * 2
  const minVal = Math.min(...points)
  const yMin = Math.max(0, Math.min(passScore - 15, minVal - 10))
  const span = Math.max(100 - yMin, 20)
  const yFor = (val: number) => padY + h * (1 - Math.min(Math.max((val - yMin) / span, 0), 1))
  const passY = yFor(passScore)
  const coords = points.map((score, idx) => ({
    x: padX + (w * idx) / (points.length - 1),
    y: yFor(score),
  }))
  const linePath = coords.map((p, idx) => `${idx === 0 ? 'M' : 'L'}${p.x.toFixed(1)},${p.y.toFixed(1)}`).join(' ')
  const areaPath = `${linePath} L${coords[coords.length - 1].x.toFixed(1)},${(height - padY).toFixed(1)} L${coords[0].x.toFixed(1)},${(height - padY).toFixed(1)} Z`
  const last = coords[coords.length - 1]

  return (
    <svg viewBox={`0 0 ${width} ${height}`} className="block w-full" style={{ height }} aria-hidden="true">
      <defs>
        <linearGradient id="w2o-score-grad" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0%" stopColor="var(--dq-accent)" stopOpacity="0.16" />
          <stop offset="100%" stopColor="var(--dq-accent)" stopOpacity="0" />
        </linearGradient>
      </defs>
      <line
        x1={padX}
        y1={passY}
        x2={width - padX}
        y2={passY}
        stroke="var(--dq-line)"
        strokeWidth="1"
        strokeDasharray="3 3"
      />
      <path d={areaPath} fill="url(#w2o-score-grad)" />
      <path
        d={linePath}
        fill="none"
        stroke="var(--dq-accent)"
        strokeWidth="1.75"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
      <circle cx={last.x} cy={last.y} r={4.5} fill="var(--dq-surface)" />
      <circle cx={last.x} cy={last.y} r={3} fill="var(--dq-accent)" />
    </svg>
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
