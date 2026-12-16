import { useEffect, useRef, useState } from 'react'
import { CheckCircle2, RotateCcw, Settings2, StickyNote } from 'lucide-react'
import { DQButton, DQInput } from '@/components/dq'
import { quotaApi } from '@/lib/quotaApi'
import { appleTimeToDate, type GoalPhase } from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'

export function GoalPhasesBar() {
  const workspace = useQuotaStore((s) => s.workspace)
  const run = useQuotaStore((s) => s.run)
  const setSheet = useQuotaStore((s) => s.setSheet)
  const language = useAppStore((s) => s.language)
  const t = useT()

  const [menuPhaseId, setMenuPhaseId] = useState<string | null>(null)
  const [notePhaseId, setNotePhaseId] = useState<string | null>(null)
  const [noteText, setNoteText] = useState('')
  const containerRef = useRef<HTMLDivElement>(null)

  useEffect(() => {
    if (!menuPhaseId && !notePhaseId) return
    const onDoc = (e: MouseEvent) => {
      if (containerRef.current && !containerRef.current.contains(e.target as Node)) {
        setMenuPhaseId(null)
        setNotePhaseId(null)
      }
    }
    document.addEventListener('mousedown', onDoc)
    return () => document.removeEventListener('mousedown', onDoc)
  }, [menuPhaseId, notePhaseId])

  const phases = workspace?.phases ?? []
  if (phases.length === 0) return null

  const activeID = workspace?.activePhaseID
  const ordered = [...phases].sort((a, b) => {
    const rank = (p: typeof a) => (p.id === activeID ? 0 : p.endedAt ? 2 : 1)
    return rank(a) - rank(b)
  })

  const fmtMD = (secs: number) => {
    const d = appleTimeToDate(secs)
    return language === 'en'
      ? d.toLocaleDateString('en-US', { month: 'short', day: 'numeric' })
      : `${d.getMonth() + 1}/${d.getDate()}`
  }

  const startDateOf = (phase: GoalPhase): number | null => {
    if (!phase.intervals?.length) return null
    return Math.min(...phase.intervals.map((i) => i.start))
  }

  const activeSubtitle = (phase: GoalPhase, studied: number) => {
    const start = startDateOf(phase)
    if (start !== null) {
      return t(`${fmtMD(start)} 起 · 已学 ${studied} 天`, `Since ${fmtMD(start)} · ${studied}d`)
    }
    return t(`已学 ${studied} 天`, `${studied} study days`)
  }

  const endedDateRange = (phase: GoalPhase) => {
    const start = startDateOf(phase)
    const end = phase.endedAt
    if (start !== null && end != null) return `${fmtMD(start)}–${fmtMD(end)}`
    if (end != null) return fmtMD(end)
    return ''
  }

  const openMenu = (e: React.MouseEvent, id: string) => {
    e.preventDefault()
    setNotePhaseId(null)
    setMenuPhaseId((cur) => (cur === id ? null : id))
  }

  const renderPhasePopover = (phase: GoalPhase, isActive: boolean) => (
    <>
      {menuPhaseId === phase.id && (
        <div className="absolute left-0 top-full z-30 mt-1 w-44 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] shadow-xl">
          {!isActive && !phase.endedAt && (
            <button
              type="button"
              onClick={() => {
                setMenuPhaseId(null)
                void run(() => quotaApi.activatePhase(phase.id), t(`已切换到「${phase.name}」`, `Switched to "${phase.name}"`))
              }}
              className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-dq-ink hover:bg-dq-hover cursor-pointer"
            >
              <RotateCcw className="h-3.5 w-3.5 text-dq-secondary" />
              {t('切换为此状态', 'Switch to this phase')}
            </button>
          )}
          <button
            type="button"
            onClick={() => {
              setMenuPhaseId(null)
              setNoteText(phase.note ?? '')
              setNotePhaseId(phase.id)
            }}
            className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-dq-ink hover:bg-dq-hover cursor-pointer"
          >
            <StickyNote className="h-3.5 w-3.5 text-dq-secondary" />
            {t('设置备注…', 'Set note…')}
          </button>
          {!phase.endedAt ? (
            <button
              type="button"
              onClick={() => {
                setMenuPhaseId(null)
                void run(() => quotaApi.endPhase(phase.id), t(`已结束「${phase.name}」`, `Ended "${phase.name}"`))
              }}
              className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-dq-ink hover:bg-dq-hover cursor-pointer"
            >
              <CheckCircle2 className="h-3.5 w-3.5 text-dq-secondary" />
              {t('标记为已结束', 'Mark as ended')}
            </button>
          ) : (
            <button
              type="button"
              onClick={() => {
                setMenuPhaseId(null)
                void run(() => quotaApi.reopenPhase(phase.id, true), t(`已重新开启「${phase.name}」`, `Reopened "${phase.name}"`))
              }}
              className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-dq-ink hover:bg-dq-hover cursor-pointer"
            >
              <RotateCcw className="h-3.5 w-3.5 text-dq-secondary" />
              {t('重新开启并切换', 'Reopen and activate')}
            </button>
          )}
          <div className="my-1 h-px bg-dq-line" />
          <button
            type="button"
            onClick={() => {
              setMenuPhaseId(null)
              setSheet({ kind: 'managePhases' })
            }}
            className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-dq-secondary hover:bg-dq-hover cursor-pointer"
          >
            <Settings2 className="h-3.5 w-3.5" />
            {t('管理目标状态…', 'Manage phases…')}
          </button>
        </div>
      )}
      {notePhaseId === phase.id && (
        <div className="absolute left-0 top-full z-30 mt-1 w-64 space-y-2 rounded-[10px] border border-dq-line bg-dq-surface p-3 shadow-xl">
          <div className="text-[12px] font-semibold text-dq-ink">{t('状态备注', 'Phase note')}</div>
          <DQInput
            value={noteText}
            onChange={(e) => setNoteText(e.target.value)}
            placeholder={t('例如：备战日常实习', 'e.g. Internship prep')}
            className="!py-1.5 text-[12px]"
          />
          <div className="flex justify-end gap-1.5">
            <DQButton onClick={() => setNotePhaseId(null)}>{t('取消', 'Cancel')}</DQButton>
            <DQButton
              prominent
              onClick={async () => {
                const ok = await run(() => quotaApi.updatePhase(phase.id, phase.name, noteText.trim() || null))
                if (ok) setNotePhaseId(null)
              }}
            >
              {t('保存', 'Save')}
            </DQButton>
          </div>
        </div>
      )}
    </>
  )

  return (
    <div ref={containerRef} className="flex flex-wrap items-center gap-2 py-[1px]">
      {ordered.map((phase) => {
        const isActive = phase.id === activeID && !phase.endedAt
        const studied = workspace?.phaseStats[phase.id]?.studiedDays ?? 0
        if (phase.endedAt) {
          const range = endedDateRange(phase)
          return (
            <div key={phase.id} className="relative">
              <button
                type="button"
                onClick={(e) => openMenu(e, phase.id)}
                onContextMenu={(e) => openMenu(e, phase.id)}
                title={t(`${phase.name}（已结束 · ${range} · 已学 ${studied} 天）`, `${phase.name} (Ended · ${range} · ${studied}d)`)}
                className="inline-flex shrink-0 items-center gap-1 rounded-full border border-dq-line/70 bg-dq-soft/55 px-2 py-1 text-[10.5px] text-dq-secondary cursor-pointer hover:bg-dq-hover"
              >
                <CheckCircle2 className="h-[10px] w-[10px] opacity-75" />
                <span className="font-medium">{phase.name}</span>
                {phase.note && <span className="max-w-[90px] truncate text-[9.5px] opacity-80">{phase.note}</span>}
                {range && <span className="dq-tabular text-[9.5px] opacity-80">{range}</span>}
                <span className="rounded-full bg-dq-line/60 px-1.5 py-[1px] text-[9px]">{t('已结束', 'Ended')}</span>
              </button>
              {renderPhasePopover(phase, false)}
            </div>
          )
        }
        if (isActive) {
          const sub = activeSubtitle(phase, studied)
          return (
            <div key={phase.id} className="relative">
              <button
                type="button"
                onClick={(e) => openMenu(e, phase.id)}
                onContextMenu={(e) => openMenu(e, phase.id)}
                title={t(`当前状态 · ${sub}`, `Current phase · ${sub}`)}
                className="flex shrink-0 flex-col items-start gap-[2px] rounded-[10px] border border-[color-mix(in_srgb,var(--dq-accent)_45%,transparent)] bg-[color-mix(in_srgb,var(--dq-accent)_11%,transparent)] px-3 py-1.5 text-left cursor-pointer"
              >
                <div className="flex items-center gap-1.5">
                  <span className="h-[6px] w-[6px] rounded-full bg-dq-accent" />
                  <span className="text-[13px] font-semibold text-dq-ink">{phase.name}</span>
                  {phase.note && <span className="max-w-[120px] truncate text-[10.5px] text-dq-secondary">{phase.note}</span>}
                </div>
                <span className="dq-tabular text-[10.5px] font-medium text-dq-accent">{sub}</span>
              </button>
              {renderPhasePopover(phase, true)}
            </div>
          )
        }
        return (
          <div key={phase.id} className="relative">
            <button
              type="button"
              onClick={() => void run(() => quotaApi.activatePhase(phase.id), t(`已切换到「${phase.name}」`, `Switched to "${phase.name}"`))}
              onContextMenu={(e) => openMenu(e, phase.id)}
              title={t(`点击切换到「${phase.name}」`, `Switch to "${phase.name}"`)}
              className="flex shrink-0 flex-col items-start gap-[2px] rounded-[9px] border border-dq-line bg-dq-surface px-2.5 py-[5px] text-left cursor-pointer transition-colors hover:bg-dq-hover"
            >
              <div className="flex items-center gap-1.5">
                <span className="text-[12px] font-medium text-dq-ink">{phase.name}</span>
                {phase.note && <span className="max-w-[100px] truncate text-[10px] text-dq-secondary">{phase.note}</span>}
              </div>
              <span className="dq-tabular text-[10px] text-dq-secondary">{activeSubtitle(phase, studied)}</span>
            </button>
            {renderPhasePopover(phase, false)}
          </div>
        )
      })}
    </div>
  )
}
