import { DQButton } from '@/components/dq'
import type { SyncConflictResolvePayload, SyncConflictRow } from '@/lib/syncApi'
import { useT } from '@/stores/useAppStore'

interface Props {
  conflicts: SyncConflictRow[]
  busy: boolean
  onResolve: (conflictID: string, payload: SyncConflictResolvePayload) => void
}

function parseJSONObj(raw: string): Record<string, unknown> {
  try {
    const v = JSON.parse(raw)
    return v && typeof v === 'object' ? (v as Record<string, unknown>) : {}
  } catch {
    return {}
  }
}

function conflictFieldSuffix(cid: string): string {
  if (!cid.startsWith('record:')) return ''
  const idx = cid.lastIndexOf(':')
  const field = idx > 7 ? cid.slice(idx + 1) : ''
  return field ? `（${field}）` : ''
}

function conflictLabel(cid: string, t: (zh: string, en: string) => string): string {
  if (cid.startsWith('progress:')) return t('任务进度冲突', 'Task Progress Conflict')
  if (cid.startsWith('delete:')) return t('删除与编辑并发冲突', 'Delete vs Edit Conflict')
  const suffix = conflictFieldSuffix(cid)
  if (cid.includes(':interview_session:') || cid.includes(':free_session:')) return t('面试会话分支冲突', 'Interview Branch Conflict') + suffix
  if (cid.includes(':library_file:')) return t('资料库文档/附件冲突', 'Library File Conflict') + suffix
  if (cid.includes(':quick_note:')) return t('便签正文冲突', 'Quick Note Conflict') + suffix
  if (cid.includes(':job_board:') || cid.includes(':job_application:')) return t('投递进度冲突', 'Job Board Conflict') + suffix
  if (cid.includes(':bank_')) return t('题库条目冲突', 'Question Bank Conflict') + suffix
  return t('记录字段冲突', 'Record Field Conflict') + suffix
}

function summarize(val: unknown): string {
  if (typeof val === 'string') return val.length > 160 ? `${val.slice(0, 160)}…` : val
  const s = JSON.stringify(val)
  return s && s.length > 160 ? `${s.slice(0, 160)}…` : (s ?? '')
}

export function SyncConflictList({ conflicts, busy, onResolve }: Props) {
  const t = useT()
  if (conflicts.length === 0) return null
  return (
    <div className="space-y-2 rounded-lg border border-[color-mix(in_srgb,var(--dq-warning)_45%,transparent)] bg-[color-mix(in_srgb,var(--dq-warning)_8%,transparent)] p-2.5 text-[11px]">
      <div className="font-semibold text-dq-ink">
        {t(`待解决冲突（${conflicts.length}）`, `Unresolved Conflicts (${conflicts.length})`)}
      </div>
      {conflicts.map((c) => {
        const isDelete = c.conflictID.startsWith('delete:')
        const vars = parseJSONObj(c.variants)
        const baseObj = parseJSONObj(c.base)
        const baseSummary = Object.keys(baseObj).length > 0 ? summarize(baseObj) : ''
        const digest = c.variantsDigest
        return (
          <div key={c.conflictID} className="space-y-1.5 rounded-md border border-dq-line bg-dq-canvas p-2.5">
            <div className="flex items-center justify-between gap-2">
              <span className="font-medium text-dq-ink">{conflictLabel(c.conflictID, t)}</span>
              <span className="truncate font-mono text-[10px] text-dq-secondary">{c.uid}</span>
            </div>
            {baseSummary && (
              <div className="break-words rounded bg-dq-hover px-2 py-1 text-[10px] text-dq-secondary">
                {t('共同基线：', 'Base: ')}{baseSummary}
              </div>
            )}
            {isDelete ? (
              <div className="space-y-1.5">
                {vars.edited !== undefined && (
                  <div className="break-words rounded bg-dq-hover px-2 py-1 text-[10px] text-dq-ink">
                    {t('保留的编辑副本：', 'Edited copy: ')}{summarize(vars.edited)}
                  </div>
                )}
                <div className="flex flex-wrap gap-1.5">
                  <DQButton prominent disabled={busy} onClick={() => onResolve(c.conflictID, { restore: true, expectedVariantsDigest: digest })}>
                    {t('恢复编辑副本', 'Restore Edited Copy')}
                  </DQButton>
                  <DQButton disabled={busy} onClick={() => onResolve(c.conflictID, { keepDeleted: true, expectedVariantsDigest: digest })}>
                    {t('保留删除', 'Keep Deleted')}
                  </DQButton>
                </div>
              </div>
            ) : (
              <div className="space-y-1.5">
                {Object.entries(vars).map(([key, val]) => (
                  <div key={key} className="flex items-start justify-between gap-2 rounded bg-dq-hover/60 p-1.5">
                    <div className="min-w-0 flex-1 break-words text-dq-ink">
                      <div className="font-mono text-[10px] text-dq-secondary">{key}</div>
                      <div className="mt-0.5 whitespace-pre-wrap">{summarize(val)}</div>
                    </div>
                    <DQButton disabled={busy} onClick={() => onResolve(c.conflictID, { variantKey: key, expectedVariantsDigest: digest })}>
                      {t('采用此版', 'Use This')}
                    </DQButton>
                  </div>
                ))}
              </div>
            )}
          </div>
        )
      })}
    </div>
  )
}
