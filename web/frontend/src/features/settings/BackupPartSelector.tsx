import { DQCard } from '@/components/dq'
import {
  BACKUP_PART_GROUPS,
  type BackupPartId,
  type BackupPartMeta,
} from '@/lib/backupApi'
import { useT } from '@/stores/useAppStore'

interface BackupPartSelectorProps {
  availableParts: BackupPartId[]
  counts?: Record<string, number>
  selectedParts: BackupPartId[]
  onChange: (next: BackupPartId[]) => void
  sanitizedResumes?: boolean
  loadingCounts?: boolean
}

export function BackupPartSelector({
  availableParts,
  counts,
  selectedParts,
  onChange,
  sanitizedResumes = false,
  loadingCounts = false,
}: BackupPartSelectorProps) {
  const t = useT()
  const availableSet = new Set<BackupPartId>(availableParts)
  const selectedSet = new Set<BackupPartId>(selectedParts.filter((p) => availableSet.has(p)))

  const visibleGroups = BACKUP_PART_GROUPS.map((g) => ({
    ...g,
    parts: g.parts.filter((p) => availableSet.has(p.id)),
  })).filter((g) => g.parts.length > 0)

  const nonEmptyParts = availableParts.filter((id) => (counts?.[id] ?? 0) > 0)

  const togglePart = (id: BackupPartId, checked: boolean) => {
    const next = new Set(selectedSet)
    if (checked) next.add(id)
    else next.delete(id)
    onChange(availableParts.filter((p) => next.has(p)))
  }

  const toggleGroup = (parts: BackupPartMeta[], selectAll: boolean) => {
    const next = new Set(selectedSet)
    for (const p of parts) {
      if (selectAll) next.add(p.id)
      else next.delete(p.id)
    }
    onChange(availableParts.filter((p) => next.has(p)))
  }

  const renderBadge = (part: BackupPartMeta) => {
    if (sanitizedResumes && part.id === 'resumes') {
      return { text: t('脱敏跳过', 'Omitted'), dimmed: true }
    }
    if (loadingCounts || !counts) {
      return { text: '—', dimmed: true }
    }
    const n = counts[part.id] ?? 0
    if (part.isConfig) {
      return n > 0 ? { text: t('已配置', 'Set'), dimmed: false } : { text: t('暂无', '—'), dimmed: true }
    }
    if (n === 0) {
      return { text: t('暂无', '—'), dimmed: true }
    }
    return { text: String(n), dimmed: false }
  }

  return (
    <div className="space-y-2.5 text-[12px]">
      <div className="flex flex-wrap items-center gap-3">
        <span className="dq-tabular flex-1 font-medium text-dq-ink">
          {t(`已选 ${selectedSet.size} / ${availableParts.length} 项`, `Selected ${selectedSet.size} / ${availableParts.length}`)}
        </span>
        <button
          type="button"
          className="cursor-pointer text-dq-accent hover:underline"
          onClick={() => onChange([...availableParts])}
        >
          {t('全选', 'Select all')}
        </button>
        <button
          type="button"
          className="cursor-pointer text-dq-accent hover:underline disabled:cursor-not-allowed disabled:opacity-40 disabled:no-underline"
          disabled={!counts || nonEmptyParts.length === 0}
          onClick={() => onChange(nonEmptyParts)}
        >
          {t('仅选已有内容', 'Non-empty only')}
        </button>
        <button
          type="button"
          className="cursor-pointer text-dq-secondary hover:underline disabled:cursor-not-allowed disabled:opacity-40 disabled:no-underline"
          disabled={selectedSet.size === 0}
          onClick={() => onChange([])}
        >
          {t('清空', 'Clear')}
        </button>
      </div>

      <div className="max-h-[360px] space-y-2.5 overflow-y-auto pr-0.5">
        {visibleGroups.map((group) => {
          const selectedInGroup = group.parts.filter((p) => selectedSet.has(p.id)).length
          const allSelected = selectedInGroup === group.parts.length
          const cols = group.parts.length === 2 ? 'grid-cols-2' : 'grid-cols-2 sm:grid-cols-3'
          return (
            <DQCard key={group.id} radius={10} className="space-y-2 p-3">
              <div className="flex items-center justify-between gap-2">
                <div className="flex items-center gap-1.5">
                  <span className="font-semibold text-dq-ink">{t(group.zh, group.en)}</span>
                  <span className="dq-tabular text-[11px] text-dq-secondary">
                    {selectedInGroup}/{group.parts.length}
                  </span>
                </div>
                <button
                  type="button"
                  className="cursor-pointer text-[11px] text-dq-accent hover:underline"
                  onClick={() => toggleGroup(group.parts, !allSelected)}
                >
                  {allSelected ? t('取消本组', 'Clear') : t('全选本组', 'Select all')}
                </button>
              </div>
              <div className={`grid ${cols} gap-x-2.5 gap-y-1.5`}>
                {group.parts.map((part) => {
                  const badge = renderBadge(part)
                  const omitted = sanitizedResumes && part.id === 'resumes'
                  return (
                    <label
                      key={part.id}
                      className={`flex min-w-0 cursor-pointer items-center gap-1.5 ${omitted ? 'opacity-55' : ''}`}
                    >
                      <input
                        type="checkbox"
                        className="size-[15px] shrink-0 accent-dq-accent"
                        checked={selectedSet.has(part.id)}
                        onChange={(e) => togglePart(part.id, e.target.checked)}
                      />
                      <span className="truncate text-dq-ink">{t(part.zh, part.en)}</span>
                      <span
                        className={`dq-tabular shrink-0 text-[11px] ${
                          badge.dimmed ? 'text-dq-secondary/60' : 'text-dq-secondary'
                        }`}
                      >
                        {badge.text}
                      </span>
                    </label>
                  )
                })}
              </div>
            </DQCard>
          )
        })}
      </div>
    </div>
  )
}
