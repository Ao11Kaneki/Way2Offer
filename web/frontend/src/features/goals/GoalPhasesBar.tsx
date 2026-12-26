import { useRef, useState } from 'react'
import { CheckCircle2, MoreHorizontal, RotateCcw, Settings2, StickyNote } from 'lucide-react'
import { DQButton, DQInput } from '@/components/dq'
import { AnchoredPopover } from '@/components/dq/AnchoredPopover'
import { quotaApi } from '@/lib/quotaApi'
import { appleTimeToDate, type GoalPhase } from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'

export function GoalPhasesBar() {
  const workspace = useQuotaStore((s) => s.workspace)
  const phases = workspace?.phases ?? []
  if (phases.length === 0) return null

  const activeID = workspace?.activePhaseID
  const ordered = [...phases].sort((a, b) => {
    const rank = (p: typeof a) => (p.id === activeID ? 0 : p.endedAt ? 2 : 1)
    return rank(a) - rank(b)
  })

  return (
    <div className="flex flex-wrap items-center gap-2 py-[1px]">
      {ordered.map((phase) => (
        <PhaseBarItem
          key={phase.id}
          phase={phase}
          isActive={phase.id === activeID && !phase.endedAt}
          studied={workspace?.phaseStats[phase.id]?.studiedDays ?? 0}
        />
      ))}
    </div>
  )
}

function PhaseBarItem({
  phase,
  isActive,
  studied,
}: {
  phase: GoalPhase
  isActive: boolean
  studied: number
}) {
  const run = useQuotaStore((s) => s.run)
  const setSheet = useQuotaStore((s) => s.setSheet)
  const language = useAppStore((s) => s.language)
  const t = useT()

  const anchorRef = useRef<HTMLDivElement>(null)
  const [menuOpen, setMenuOpen] = useState(false)
  const [noteOpen, setNoteOpen] = useState(false)
  const [noteText, setNoteText] = useState('')

  const fmtMD = (secs: number) => {
    const d = appleTimeToDate(secs)
    return language === 'en'
      ? d.toLocaleDateString('en-US', { month: 'short', day: 'numeric' })
      : `${d.getMonth() + 1}/${d.getDate()}`
  }

  const startDateOf = (): number | null => {
    if (!phase.intervals?.length) return null
    return Math.min(...phase.intervals.map((i) => i.start))
  }

  const activeSubtitle = () => {
    const start = startDateOf()
    if (start !== null) {
      return t(`${fmtMD(start)} 起 · 已学 ${studied} 天`, `Since ${fmtMD(start)} · ${studied}d`)
    }
    return t(`已学 ${studied} 天`, `${studied} study days`)
  }

  const endedDateRange = () => {
    const start = startDateOf()
    const end = phase.endedAt
    if (start !== null && end != null) return `${fmtMD(start)}–${fmtMD(end)}`
    if (end != null) return fmtMD(end)
    return ''
  }

  const toggleMenu = (e: React.MouseEvent) => {
    e.preventDefault()
    e.stopPropagation()
    setNoteOpen(false)
    setMenuOpen((v) => !v)
  }

  const saveNote = async () => {
    const ok = await run(() => quotaApi.updatePhase(phase.id, phase.name, noteText.trim() || null))
    if (ok) setNoteOpen(false)
  }

  const popovers = (
    <>
      <AnchoredPopover
        open={menuOpen}
        anchorRef={anchorRef}
        onClose={() => setMenuOpen(false)}
        align="left"
        className="w-44 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] shadow-xl"
      >
        {!isActive && !phase.endedAt && (
          <button
            type="button"
            onClick={() => {
              setMenuOpen(false)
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
            setMenuOpen(false)
            setNoteText(phase.note ?? '')
            setNoteOpen(true)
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
              setMenuOpen(false)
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
              setMenuOpen(false)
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
            setMenuOpen(false)
            setSheet({ kind: 'managePhases' })
          }}
          className="flex w-full items-center gap-2 rounded-[7px] px-2.5 py-1.5 text-dq-secondary hover:bg-dq-hover cursor-pointer"
        >
          <Settings2 className="h-3.5 w-3.5" />
          {t('管理目标状态…', 'Manage phases…')}
        </button>
      </AnchoredPopover>

      <AnchoredPopover
        open={noteOpen}
        anchorRef={anchorRef}
        onClose={() => setNoteOpen(false)}
        align="left"
        className="w-64 max-w-[calc(100vw-24px)] space-y-2 rounded-[10px] border border-dq-line bg-dq-surface p-3 shadow-xl"
      >
        <div className="text-[12px] font-semibold text-dq-ink">{t('状态备注', 'Phase note')}</div>
        <DQInput
          autoFocus
          value={noteText}
          onChange={(e) => setNoteText(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === 'Enter' && !e.nativeEvent.isComposing) void saveNote()
          }}
          placeholder={t('例如：备战日常实习', 'e.g. Internship prep')}
          className="!py-1.5 text-[12px]"
        />
        <div className="flex justify-end gap-1.5">
          <DQButton onClick={() => setNoteOpen(false)}>{t('取消', 'Cancel')}</DQButton>
          <DQButton prominent onClick={() => void saveNote()}>
            {t('保存', 'Save')}
          </DQButton>
        </div>
      </AnchoredPopover>
    </>
  )

  if (phase.endedAt) {
    const range = endedDateRange()
    return (
      <div ref={anchorRef} className="relative">
        <button
          type="button"
          onClick={toggleMenu}
          onContextMenu={toggleMenu}
          title={t(`${phase.name}（已结束 · ${range} · 已学 ${studied} 天）`, `${phase.name} (Ended · ${range} · ${studied}d)`)}
          className="inline-flex shrink-0 items-center gap-1 rounded-full border border-dq-line/70 bg-dq-soft/55 px-2 py-1 text-[10.5px] text-dq-secondary cursor-pointer hover:bg-dq-hover"
        >
          <CheckCircle2 className="h-[10px] w-[10px] opacity-75" />
          <span className="font-medium">{phase.name}</span>
          {phase.note && <span className="max-w-[90px] truncate text-[9.5px] opacity-80">{phase.note}</span>}
          {range && <span className="dq-tabular text-[9.5px] opacity-80">{range}</span>}
          <span className="rounded-full bg-dq-line/60 px-1.5 py-[1px] text-[9px]">{t('已结束', 'Ended')}</span>
        </button>
        {popovers}
      </div>
    )
  }

  if (isActive) {
    const sub = activeSubtitle()
    return (
      <div ref={anchorRef} className="relative">
        <button
          type="button"
          onClick={toggleMenu}
          onContextMenu={toggleMenu}
          title={t(`当前状态 · ${sub}`, `Current phase · ${sub}`)}
          className="flex shrink-0 flex-col items-start gap-[2px] rounded-[10px] border border-[color-mix(in_srgb,var(--dq-accent)_45%,transparent)] bg-[color-mix(in_srgb,var(--dq-accent)_11%,transparent)] px-3 py-1.5 text-left cursor-pointer transition-colors hover:bg-[color-mix(in_srgb,var(--dq-accent)_15%,transparent)]"
        >
          <div className="flex items-center gap-1.5">
            <span className="h-[6px] w-[6px] rounded-full bg-dq-accent" />
            <span className="text-[13px] font-semibold text-dq-ink">{phase.name}</span>
            {phase.note && <span className="max-w-[120px] truncate text-[10.5px] text-dq-secondary">{phase.note}</span>}
          </div>
          <span className="dq-tabular text-[10.5px] font-medium text-dq-accent">{sub}</span>
        </button>
        {popovers}
      </div>
    )
  }

  return (
    <div ref={anchorRef} className="group relative flex shrink-0 items-center rounded-[9px] border border-dq-line bg-dq-surface transition-colors hover:bg-dq-hover">
      <button
        type="button"
        onClick={() => void run(() => quotaApi.activatePhase(phase.id), t(`已切换到「${phase.name}」`, `Switched to "${phase.name}"`))}
        onContextMenu={toggleMenu}
        title={t(`点击切换到「${phase.name}」`, `Switch to "${phase.name}"`)}
        className="flex flex-col items-start gap-[2px] py-[5px] pl-2.5 pr-1.5 text-left cursor-pointer"
      >
        <div className="flex items-center gap-1.5">
          <span className="text-[12px] font-medium text-dq-ink">{phase.name}</span>
          {phase.note && <span className="max-w-[100px] truncate text-[10px] text-dq-secondary">{phase.note}</span>}
        </div>
        <span className="dq-tabular text-[10px] text-dq-secondary">{activeSubtitle()}</span>
      </button>
      <button
        type="button"
        onClick={toggleMenu}
        title={t('状态菜单', 'Phase menu')}
        className="mr-1 flex h-6 w-5 items-center justify-center rounded-[6px] text-dq-secondary opacity-70 transition-opacity hover:bg-dq-soft hover:text-dq-ink sm:opacity-0 sm:group-hover:opacity-100 sm:focus-visible:opacity-100 cursor-pointer"
      >
        <MoreHorizontal className="h-3.5 w-3.5" />
      </button>
      {popovers}
    </div>
  )
}
