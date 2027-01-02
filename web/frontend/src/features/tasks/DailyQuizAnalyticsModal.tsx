import { Flame, Play, SlidersHorizontal, Target, TrendingUp } from 'lucide-react'
import { DQButton, DQCard, DQDialog } from '@/components/dq'
import { useT } from '@/stores/useAppStore'
import { useDailyQuizStore } from '@/stores/useDailyQuizStore'

export function DailyQuizAnalyticsModal() {
  const t = useT()
  const modal = useDailyQuizStore((s) => s.modal)
  const setModal = useDailyQuizStore((s) => s.setModal)
  const overview = useDailyQuizStore((s) => s.overview)
  const busy = useDailyQuizStore((s) => s.busy)
  const startOrResume = useDailyQuizStore((s) => s.startOrResume)

  const open = modal === 'analytics'
  if (!open || !overview) return null

  const { analytics } = overview
  const totals = analytics.sections.reduce(
    (acc, s) => ({
      total: acc.total + s.total,
      mastered: acc.mastered + s.mastered,
      learning: acc.learning + s.learning,
      attention: acc.attention + s.attention,
      unseen: acc.unseen + s.unseen,
    }),
    { total: 0, mastered: 0, learning: 0, attention: 0, unseen: 0 },
  )
  const coveredCount = totals.total - totals.unseen
  const coveredPct = totals.total > 0 ? Math.round((coveredCount * 100) / totals.total) : 0
  const maxDayAnswered = Math.max(1, ...analytics.recentDays.map((d) => d.answered))

  return (
    <DQDialog
      open={open}
      canvasBody
      workspace
      fitContent
      title={t('每日小测掌握度看板', 'Daily Quiz Mastery Dashboard')}
      onClose={() => setModal(null)}
      width={680}
      maxHeight="86vh"
    >
      <div className="space-y-4">
        <div className="grid grid-cols-2 gap-2.5 sm:grid-cols-4">
          <DQCard radius={10} className="p-3">
            <div className="flex items-center gap-1 text-[11px] text-dq-secondary">
              <Flame className="h-3.5 w-3.5 text-dq-warning" />
              <span>{t('连续小测', 'Streak')}</span>
            </div>
            <div className="dq-tabular mt-1 text-[19px] font-semibold text-dq-ink">
              {analytics.streakDays} {t('天', 'd')}
            </div>
          </DQCard>
          <DQCard radius={10} className="p-3">
            <div className="flex items-center gap-1 text-[11px] text-dq-secondary">
              <TrendingUp className="h-3.5 w-3.5 text-dq-accent" />
              <span>{t('累计抽考', 'Total Tested')}</span>
            </div>
            <div className="dq-tabular mt-1 text-[19px] font-semibold text-dq-ink">
              {analytics.totalAnswered} {t('题次', 'Qs')}
            </div>
          </DQCard>
          <DQCard radius={10} className="p-3">
            <div className="flex items-center gap-1 text-[11px] text-dq-secondary">
              <Target className="h-3.5 w-3.5 text-dq-success" />
              <span>{analytics.usingMemorizationBank ? t('背诵库覆盖率', 'Memo Coverage') : t('题库覆盖率', 'Coverage')}</span>
            </div>
            <div className="dq-tabular mt-1 text-[19px] font-semibold text-dq-accent">
              {coveredPct}% <span className="text-[11.5px] font-normal text-dq-secondary">({coveredCount}/{totals.total})</span>
            </div>
          </DQCard>
          <DQCard radius={10} className="p-3">
            <div className="text-[11px] text-dq-secondary">{t('待复测 / 薄弱', 'Due & Weak')}</div>
            <div className="dq-tabular mt-1 text-[19px] font-semibold text-dq-warning">
              {totals.attention} {t('题', 'Qs')}
            </div>
          </DQCard>
        </div>

        <DQCard radius={12} className="space-y-3 p-3.5">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="text-[13px] font-semibold text-dq-ink">
              {t('各分区掌握度分布', 'Section Mastery Breakdown')}
            </div>
            <div className="flex flex-wrap items-center gap-2.5 text-[11px] text-dq-secondary">
              <span className="inline-flex items-center gap-1"><i className="h-2 w-2 rounded-full bg-dq-success inline-block" />{t('已稳固 (≥7d)', 'Mastered')}</span>
              <span className="inline-flex items-center gap-1"><i className="h-2 w-2 rounded-full bg-dq-accent inline-block" />{t('熟悉中', 'Learning')}</span>
              <span className="inline-flex items-center gap-1"><i className="h-2 w-2 rounded-full bg-dq-warning inline-block" />{t('待复测/薄弱', 'Attention')}</span>
              <span className="inline-flex items-center gap-1"><i className="h-2 w-2 rounded-full bg-dq-line inline-block" />{t('未覆盖', 'Unseen')}</span>
            </div>
          </div>

          <div className="space-y-2.5">
            {analytics.sections
              .filter((s) => s.total > 0 || s.section !== '实习/正职')
              .map((s) => {
                const denom = Math.max(1, s.total)
                return (
                  <div key={s.section} className="space-y-1">
                    <div className="flex items-center justify-between text-[12px]">
                      <span className="font-medium text-dq-ink">{s.section}</span>
                      <span className="dq-tabular text-[11.5px] text-dq-secondary">
                        {t(
                          `稳固 ${s.mastered} · 熟悉 ${s.learning} · 待巩固 ${s.attention} / 共 ${s.total} 题`,
                          `${s.mastered} mastered · ${s.learning} learning · ${s.attention} due / ${s.total}`,
                        )}
                      </span>
                    </div>
                    <div className="flex h-2.5 w-full overflow-hidden rounded-full bg-dq-canvas">
                      {s.mastered > 0 && <div className="bg-dq-success" style={{ width: `${(s.mastered / denom) * 100}%` }} />}
                      {s.learning > 0 && <div className="bg-dq-accent" style={{ width: `${(s.learning / denom) * 100}%` }} />}
                      {s.attention > 0 && <div className="bg-dq-warning" style={{ width: `${(s.attention / denom) * 100}%` }} />}
                    </div>
                  </div>
                )
              })}
          </div>
        </DQCard>

        <DQCard radius={12} className="space-y-2.5 p-3.5">
          <div className="flex items-center justify-between text-[13px] font-semibold text-dq-ink">
            <span>{t('近 14 天小测趋势', '14-Day Activity')}</span>
            <div className="flex items-center gap-2.5 text-[11px] font-normal text-dq-secondary">
              <span className="inline-flex items-center gap-1"><i className="h-2 w-2 rounded-full bg-dq-success inline-block" />{t('熟练', 'Mastered')}</span>
              <span className="inline-flex items-center gap-1"><i className="h-2 w-2 rounded-full bg-dq-warning inline-block" />{t('模糊', 'Fuzzy')}</span>
              <span className="inline-flex items-center gap-1"><i className="h-2 w-2 rounded-full bg-dq-danger inline-block" />{t('不会', 'Unknown')}</span>
            </div>
          </div>
          <div
            className="grid gap-1.5 pt-2 items-end h-[96px]"
            style={{ gridTemplateColumns: 'repeat(14, minmax(0, 1fr))' }}
          >
            {analytics.recentDays.map((d) => {
              const hPct = d.answered > 0 ? Math.max(14, Math.round((d.answered / maxDayAnswered) * 68)) : 4
              return (
                <div key={d.day} className="flex flex-col items-center gap-1" title={`${d.day}: ${d.answered} 题 (熟练率 ${d.masteryRate}%)`}>
                  <div className="flex w-full max-w-[18px] flex-col-reverse overflow-hidden rounded-[4px] bg-dq-canvas" style={{ height: `${hPct}px` }}>
                    {d.answered > 0 ? (
                      <>
                        {d.known > 0 && <div className="bg-dq-success" style={{ flexGrow: d.known }} />}
                        {d.vague > 0 && <div className="bg-dq-warning" style={{ flexGrow: d.vague }} />}
                        {d.unknown > 0 && <div className="bg-dq-danger" style={{ flexGrow: d.unknown }} />}
                      </>
                    ) : (
                      <div className="h-full w-full bg-dq-line/50" />
                    )}
                  </div>
                  <span className="dq-tabular text-[9.5px] text-dq-secondary">{d.day.slice(8)}</span>
                </div>
              )
            })}
          </div>
        </DQCard>

        {analytics.weakTopics.length > 0 && (
          <DQCard radius={12} className="space-y-2 p-3.5">
            <div className="text-[13px] font-semibold text-dq-ink">{t('薄弱主题', 'Weak Topics')}</div>
            <div className="grid grid-cols-1 gap-1.5 sm:grid-cols-2">
              {analytics.weakTopics.map((wt) => (
                <div
                  key={`${wt.section}:${wt.topic}`}
                  className="flex items-center justify-between gap-2 rounded-[9px] border border-dq-line bg-dq-canvas px-2.5 py-2 text-[12px]"
                >
                  <div className="min-w-0">
                    <div className="truncate font-medium text-dq-ink">[{wt.section}] {wt.topic}</div>
                    <div className="dq-tabular text-[11px] text-dq-warning">
                      {t(`薄弱 ${wt.weakCount} / ${wt.totalCount} 题`, `${wt.weakCount}/${wt.totalCount} weak`)}
                    </div>
                  </div>
                  <DQButton
                    disabled={busy}
                    icon={<Play className="h-3 w-3" />}
                    onClick={() =>
                      void startOrResume({
                        questionIds: wt.questionIds,
                        title: `${wt.topic} · 薄弱专项加练`,
                      })
                    }
                  >
                    {t('突击', 'Drill')}
                  </DQButton>
                </div>
              ))}
            </div>
          </DQCard>
        )}

        <div className="flex items-center justify-end pt-1 pb-2">
          <DQButton icon={<SlidersHorizontal className="h-3.5 w-3.5" />} onClick={() => setModal('config')}>
            {t('调整每日配比', 'Adjust Quotas')}
          </DQButton>
        </div>
      </div>
    </DQDialog>
  )
}
