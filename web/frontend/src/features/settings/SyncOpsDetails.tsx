import { useState } from 'react'
import { DQButton, DQInput } from '@/components/dq'
import {
  syncApi,
  type SyncDeviceInfo,
  type SyncHistoryRow,
  type SyncRecoveryDrillResult,
  type SyncStatus,
} from '@/lib/syncApi'
import { useT } from '@/stores/useAppStore'

interface Props {
  status: SyncStatus
  busy: boolean
  onBusyAction: (fn: () => Promise<void>) => void
  onStatusChange: (st: SyncStatus, newRecoveryKey?: string) => Promise<void>
}

export function SyncOpsDetails({ status: _status, busy, onBusyAction, onStatusChange }: Props) {
  const t = useT()
  const [tab, setTab] = useState<'none' | 'devices' | 'history' | 'tools'>('none')
  const [devices, setDevices] = useState<SyncDeviceInfo[]>([])
  const [history, setHistory] = useState<SyncHistoryRow[]>([])
  const [drillKey, setDrillKey] = useState('')
  const [drillResult, setDrillResult] = useState<SyncRecoveryDrillResult | null>(null)
  const [confirmRebuild, setConfirmRebuild] = useState(false)

  const toggleTab = (next: 'devices' | 'history' | 'tools') => {
    if (tab === next) { setTab('none'); return }
    setTab(next)
    if (next === 'devices') {
      void syncApi.getDevices().then((r) => setDevices(r.devices || [])).catch(() => {})
    } else if (next === 'history') {
      void syncApi.getHistory(20).then((r) => setHistory(r.history || [])).catch(() => {})
    }
  }

  return (
    <div className="space-y-2 text-[11px]">
      <div className="flex flex-wrap gap-1.5">
        <DQButton disabled={busy} onClick={() => toggleTab('devices')}>
          {t('设备管理', 'Devices')}
        </DQButton>
        <DQButton disabled={busy} onClick={() => toggleTab('history')}>
          {t('同步历史', 'History')}
        </DQButton>
        <DQButton disabled={busy} onClick={() => toggleTab('tools')}>
          {t('恢复演练与快照', 'Drill & Snapshot')}
        </DQButton>
      </div>

      {tab === 'devices' && (
        <div className="space-y-1 rounded-lg border border-dq-line bg-dq-canvas p-2">
          {devices.length === 0 ? <div className="text-dq-secondary">{t('暂无设备记录', 'No devices')}</div> : devices.map((d) => (
            <div key={d.deviceID} className="flex items-center justify-between font-mono text-[10px]">
              <span>{d.deviceID}{d.isSelf ? t('（本机）', ' (this)') : ''}</span>
              <span className="text-dq-secondary">seq {d.appliedSeq}/{d.seenHead}</span>
            </div>
          ))}
        </div>
      )}

      {tab === 'history' && (
        <div className="max-h-40 space-y-1 overflow-y-auto rounded-lg border border-dq-line bg-dq-canvas p-2">
          {history.length === 0 ? <div className="text-dq-secondary">{t('暂无同步历史', 'No sync history')}</div> : history.map((h) => (
            <div key={h.id} className="flex items-center justify-between gap-2 text-[10px]">
              <span className={h.ok ? 'text-dq-ink' : 'text-dq-danger'}>
                {new Date(h.timestampMs).toLocaleTimeString()} · {h.ok ? `↑${h.pushedTxs} ↓${h.pulledTxs} (${h.durationMs}ms)` : (h.errorCode || 'ERR')}
              </span>
              <span className="font-mono text-dq-secondary">
                {h.requests}req · {Math.round((h.bytesUp + h.bytesDown) / 1024)}KiB
              </span>
            </div>
          ))}
        </div>
      )}

      {tab === 'tools' && (
        <div className="space-y-2 rounded-lg border border-dq-line bg-dq-canvas p-2.5">
          <div className="flex flex-wrap gap-2">
            <DQInput
              type="password"
              autoComplete="new-password"
              className="min-w-[180px] flex-1 !py-1 text-[11px]"
              placeholder={t('恢复密钥（W2O-...）或留空', 'Recovery key (W2O-...) or empty')}
              value={drillKey}
              onChange={(e) => setDrillKey(e.target.value)}
            />
            <DQButton disabled={busy} onClick={() => onBusyAction(async () => {
              const v = drillKey.trim()
              const res = await syncApi.runRecoveryDrill(v.startsWith('W2O-') ? { recoveryKey: v } : v ? { passphrase: v } : {})
              setDrillResult(res.drill)
            })}>
              {t('隔离恢复演练', 'Recovery Drill')}
            </DQButton>
            <DQButton disabled={busy} onClick={() => onBusyAction(async () => {
              const res = await syncApi.createSnapshot()
              await onStatusChange(res.status)
            })}>
              {t('生成快照', 'Snapshot')}
            </DQButton>
            {confirmRebuild ? (
              <>
                <DQButton prominent disabled={busy} onClick={() => {
                  setConfirmRebuild(false)
                  onBusyAction(async () => {
                    const res = await syncApi.rebuildEpoch()
                    await onStatusChange(res.status, res.recoveryKey)
                  })
                }}>
                  {t('确认重建 Epoch', 'Confirm Rebuild')}
                </DQButton>
                <DQButton disabled={busy} onClick={() => setConfirmRebuild(false)}>
                  {t('取消', 'Cancel')}
                </DQButton>
              </>
            ) : (
              <DQButton disabled={busy} onClick={() => setConfirmRebuild(true)}>
                {t('重建 Epoch', 'Rebuild Epoch')}
              </DQButton>
            )}
          </div>
          {drillResult && (
            <div className="rounded bg-emerald-500/10 p-2 text-[10px] text-dq-ink">
              {t(
                `演练通过（${drillResult.usedKeyType} · epoch ${drillResult.epoch} · ${drillResult.durationMs}ms）：任务 ${drillResult.taskCount} · 便签 ${drillResult.noteCount} · 题库 ${drillResult.questionCount} · 面试 ${drillResult.sessionCount} · 对象校验 ${drillResult.verifiedObjects}`,
                `Drill OK (${drillResult.usedKeyType}, epoch ${drillResult.epoch}, ${drillResult.durationMs}ms): ${drillResult.taskCount} tasks, ${drillResult.noteCount} notes, ${drillResult.questionCount} Qs, ${drillResult.sessionCount} sessions`
              )}
            </div>
          )}
        </div>
      )}
    </div>
  )
}
