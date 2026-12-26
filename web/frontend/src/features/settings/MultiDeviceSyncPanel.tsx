import { useEffect, useState } from 'react'
import { Check, Cloud, Copy, RefreshCw } from 'lucide-react'
import { DQButton, DQCard, DQInput, DQSegmented, FieldLabel } from '@/components/dq'
import { SyncConflictList } from '@/features/settings/SyncConflictList'
import { SyncOpsDetails } from '@/features/settings/SyncOpsDetails'
import { syncApi, type SyncConflictRow, type SyncConnectPreview, type SyncStatus } from '@/lib/syncApi'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useInterviewStore } from '@/stores/useInterviewStore'
import { useLibraryStore } from '@/stores/useLibraryStore'
import { useQuickNotesStore } from '@/stores/useQuickNotesStore'
import { useQuotaStore } from '@/stores/useQuotaStore'
import { useUpdateStore } from '@/stores/useUpdateStore'

export function MultiDeviceSyncPanel() {
  const t = useT()
  const showToast = useAppStore((s) => s.showToast)
  const setSyncStatus = useUpdateStore((s) => s.setSyncStatus)
  const loadWorkspace = useQuotaStore((s) => s.load)
  const loadQuickNotes = useQuickNotesStore((s) => s.load)
  const loadLibrary = useLibraryStore((s) => s.load)
  const loadInterview = useInterviewStore((s) => s.load)

  const [status, setStatus] = useState<SyncStatus | null>(null)
  const [conflicts, setConflicts] = useState<SyncConflictRow[]>([])
  const [provider, setProvider] = useState<'webdav' | 'folder'>('webdav')
  const [baseURL, setBaseURL] = useState('')
  const [username, setUsername] = useState('')
  const [password, setPassword] = useState('')
  const [remoteDir, setRemoteDir] = useState('/Way2Offer/')
  const [folderPath, setFolderPath] = useState('')
  const [authMode, setAuthMode] = useState<'passphrase' | 'recovery'>('passphrase')
  const [passphrase, setPassphrase] = useState('')
  const [recoveryKeyInput, setRecoveryKeyInput] = useState('')
  const [rejoinPass, setRejoinPass] = useState('')
  const [probeMsg, setProbeMsg] = useState<{ ok: boolean; text: string } | null>(null)
  const [preview, setPreview] = useState<SyncConnectPreview | null>(null)
  const [issuedRecoveryKey, setIssuedRecoveryKey] = useState('')
  const [copiedRecoveryKey, setCopiedRecoveryKey] = useState(false)
  const [confirmDisconnect, setConfirmDisconnect] = useState(false)
  const [busy, setBusy] = useState(false)

  const refresh = async () => {
    try {
      const res = await syncApi.getStatus()
      setStatus(res.status)
      if (res.status.enabled && res.status.conflictCount > 0) {
        const c = await syncApi.getConflicts()
        setConflicts(c.conflicts || [])
      } else {
        setConflicts([])
      }
    } catch {
      // ignore initial load error
    }
  }

  useEffect(() => { void refresh() }, [])
  useEffect(() => {
    if (status) setSyncStatus(status)
  }, [status, setSyncStatus])

  const currentInput = () => ({
    provider,
    baseURL: provider === 'webdav' ? baseURL.trim() : undefined,
    username: provider === 'webdav' ? username.trim() : undefined,
    password: provider === 'webdav' ? password : undefined,
    remoteDir: provider === 'webdav' ? remoteDir.trim() : undefined,
    folderPath: provider === 'folder' ? folderPath.trim() : undefined,
    passphrase: authMode === 'passphrase' && passphrase ? passphrase : undefined,
    recoveryKey: authMode === 'recovery' && recoveryKeyInput.trim() ? recoveryKeyInput.trim() : undefined,
  })

  const runAction = async (fn: () => Promise<void>) => {
    setBusy(true)
    try { await fn() } catch (e) {
      const msg = e instanceof Error ? e.message : t('同步操作失败', 'Sync action failed')
      setProbeMsg({ ok: false, text: msg })
      showToast(msg, 'failure')
    } finally { setBusy(false) }
  }

  const stateLabel = (st?: string) => {
    const map: Record<string, string> = {
      disconnected: t('未连接', 'Disconnected'),
      synced: t('已同步', 'Synced'),
      checking: t('检查中', 'Checking'),
      offline_pending: t('离线待发送', 'Pending upload'),
      pending_verification: t('待核验', 'Pending verification'),
      conflict: t('需解决冲突', 'Conflict'),
      auth_required: t('需重新授权', 'Auth required'),
      upgrade_required: t('需升级版本', 'Upgrade required'),
      epoch_mismatch: t('需重新核对 Epoch', 'Epoch mismatch'),
      quota_exceeded: t('空间不足', 'Quota exceeded'),
      paused: t('已暂停', 'Paused'),
    }
    return map[st ?? 'disconnected'] ?? st ?? ''
  }

  const stateBadgeClass = (st?: string) => {
    if (st === 'synced') return 'bg-[color-mix(in_srgb,var(--dq-success)_14%,transparent)] text-dq-success'
    if (st === 'conflict' || st === 'auth_required' || st === 'epoch_mismatch' || st === 'quota_exceeded') {
      return 'bg-[color-mix(in_srgb,var(--dq-danger)_14%,transparent)] text-dq-danger'
    }
    if (st === 'offline_pending' || st === 'pending_verification' || st === 'upgrade_required') {
      return 'bg-[color-mix(in_srgb,var(--dq-warning)_16%,transparent)] text-dq-warning'
    }
    return 'bg-dq-hover text-dq-secondary'
  }

  const copyRecoveryKey = async () => {
    if (!issuedRecoveryKey) return
    try {
      if (navigator.clipboard?.writeText) await navigator.clipboard.writeText(issuedRecoveryKey)
      else throw new Error('unavailable')
    } catch {
      const ta = document.createElement('textarea')
      ta.value = issuedRecoveryKey
      ta.style.position = 'fixed'
      ta.style.opacity = '0'
      document.body.appendChild(ta)
      ta.select()
      document.execCommand('copy')
      document.body.removeChild(ta)
    }
    setCopiedRecoveryKey(true)
    showToast(t('恢复密钥已复制', 'Recovery key copied'), 'success')
    window.setTimeout(() => setCopiedRecoveryKey(false), 1800)
  }

  return (
    <DQCard className="space-y-3 p-[18px] text-[13px]">
      <div className="flex items-center justify-between gap-2">
        <div className="flex items-center gap-2 font-semibold text-dq-ink">
          <Cloud className="h-4 w-4 text-dq-accent" />
          <span>{t('多端增量同步', 'Multi-Device Sync')}</span>
        </div>
        <span className={`rounded-full px-2 py-0.5 text-[11px] font-medium ${stateBadgeClass(status?.state)}`}>
          {stateLabel(status?.state)}
        </span>
      </div>

      {status?.enabled ? (
        <div className="space-y-2.5 text-[12px]">
          <div className="rounded-lg bg-dq-hover p-2.5 text-[11px] text-dq-secondary">
            <div className="break-all">{t('仓库', 'Repo')}: <span className="font-mono text-dq-ink">{status.provider} · {status.remoteSummary}</span></div>
            <div>{t('Epoch', 'Epoch')}: {status.epoch ?? 1} · {t('待上传', 'Pending')}: {status.pendingCount} · {t('冲突', 'Conflicts')}: {status.conflictCount}{status.activeSnapshotID ? ` · ${t('快照', 'Snap')}: ${status.activeSnapshotID.slice(0, 14)}` : ''}</div>
            {status.degradedMode && <div className="mt-1 break-words text-dq-warning">{status.degradedMode}</div>}
            {status.pendingVerification && (
              <div className="mt-1 break-words text-dq-warning">{t('检测到外部 Agent 导入待核验，资料库发布已暂停，待办与便签继续同步。', 'Pending external import verification: library publishing paused while tasks & notes keep syncing.')}</div>
            )}
            {status.lastError && <div className="mt-1 break-words text-dq-danger">{status.lastError}</div>}
          </div>
          {status.state === 'epoch_mismatch' && (
            <div className="flex flex-wrap items-center gap-2 rounded-lg border border-[color-mix(in_srgb,var(--dq-warning)_45%,transparent)] bg-[color-mix(in_srgb,var(--dq-warning)_12%,transparent)] p-2.5 text-[11px]">
              <DQInput
                type="password"
                autoComplete="new-password"
                className="min-w-[180px] flex-1 !py-1.5 text-[11px]"
                placeholder={t('新口令或恢复密钥（留空沿用已存凭据）', 'New passphrase / recovery key (optional)')}
                value={rejoinPass}
                onChange={(e) => setRejoinPass(e.target.value)}
              />
              <DQButton prominent disabled={busy} onClick={() => void runAction(async () => {
                const trimmed = rejoinPass.trim()
                const res = await syncApi.rejoinEpoch(trimmed.startsWith('W2O-') ? { recoveryKey: trimmed } : { passphrase: trimmed })
                setStatus(res.status)
                setRejoinPass('')
                await Promise.all([refresh(), loadWorkspace(), loadQuickNotes(), loadLibrary(), loadInterview()])
              })}>
                {t('迁移并保留离线修改', 'Rejoin & Merge')}
              </DQButton>
            </div>
          )}
          <SyncConflictList
            conflicts={conflicts}
            busy={busy}
            onResolve={(cid, payload) => void runAction(async () => {
              const res = await syncApi.resolveConflict(cid, payload)
              setStatus(res.status)
              await Promise.all([refresh(), loadWorkspace(), loadQuickNotes(), loadLibrary(), loadInterview()])
              showToast(t('冲突已解决', 'Conflict resolved'), 'success')
            })}
          />
          {issuedRecoveryKey && (
            <div className="rounded-lg border border-[color-mix(in_srgb,var(--dq-warning)_45%,transparent)] bg-[color-mix(in_srgb,var(--dq-warning)_12%,transparent)] p-2.5 text-[11px]">
              <div className="flex items-center justify-between gap-2">
                <span className="font-semibold text-dq-ink">{t('请妥善保存恢复密钥（仅展示一次）', 'Save your recovery key (shown once)')}</span>
                <button
                  type="button"
                  onClick={() => void copyRecoveryKey()}
                  className="inline-flex shrink-0 items-center gap-1 rounded-[6px] border border-dq-line bg-dq-surface px-2 py-0.5 text-[11px] font-medium text-dq-accent hover:bg-dq-soft cursor-pointer"
                >
                  {copiedRecoveryKey ? <Check className="h-3 w-3" /> : <Copy className="h-3 w-3" />}
                  {copiedRecoveryKey ? t('已复制', 'Copied') : t('复制', 'Copy')}
                </button>
              </div>
              <div className="mt-1 break-all font-mono text-dq-ink select-all">{issuedRecoveryKey}</div>
            </div>
          )}
          <div className="flex flex-wrap items-center gap-2">
            <DQButton disabled={busy} onClick={() => void runAction(async () => {
              const res = await syncApi.runNow()
              setStatus(res.status)
              await Promise.all([refresh(), loadWorkspace(), loadQuickNotes(), loadLibrary(), loadInterview()])
              showToast(t('同步完成', 'Sync completed'), 'success')
            })}>
              <RefreshCw className="mr-1 h-3.5 w-3.5" />{t('立即同步', 'Sync Now')}
            </DQButton>
            <DQButton disabled={busy} onClick={() => void runAction(async () => {
              const res = status.paused ? await syncApi.resume() : await syncApi.pause()
              setStatus(res.status)
            })}>
              {status.paused ? t('继续同步', 'Resume') : t('暂停同步', 'Pause')}
            </DQButton>
            {confirmDisconnect ? (
              <div className="flex items-center gap-1.5">
                <DQButton prominent destructive disabled={busy} onClick={() => void runAction(async () => {
                  const res = await syncApi.disconnect()
                  setStatus(res.status)
                  setIssuedRecoveryKey('')
                  setConfirmDisconnect(false)
                  showToast(t('已断开同步，本地数据已保留', 'Disconnected; local data preserved'))
                })}>
                  {t('确认断开', 'Confirm Disconnect')}
                </DQButton>
                <DQButton disabled={busy} onClick={() => setConfirmDisconnect(false)}>
                  {t('取消', 'Cancel')}
                </DQButton>
              </div>
            ) : (
              <DQButton destructive disabled={busy} onClick={() => setConfirmDisconnect(true)}>
                {t('断开连接', 'Disconnect')}
              </DQButton>
            )}
          </div>
          <SyncOpsDetails
            status={status}
            busy={busy}
            onBusyAction={(fn) => void runAction(fn)}
            onStatusChange={async (st, newRK) => {
              setStatus(st)
              if (newRK) setIssuedRecoveryKey(newRK)
              await Promise.all([refresh(), loadWorkspace(), loadQuickNotes(), loadLibrary(), loadInterview()])
              showToast(t('操作完成', 'Completed'), 'success')
            }}
          />
        </div>
      ) : (
        <div className="space-y-3 text-[12px]">
          <DQSegmented<'webdav' | 'folder'>
            fill
            value={provider}
            onChange={(v) => { setProvider(v); setPreview(null); setProbeMsg(null) }}
            options={[
              { value: 'webdav', title: 'WebDAV' },
              { value: 'folder', title: t('同步文件夹', 'Sync Folder') },
            ]}
          />
          {provider === 'webdav' ? (
            <div className="space-y-2.5">
              <div>
                <FieldLabel>{t('WebDAV 地址', 'WebDAV URL')}</FieldLabel>
                <DQInput
                  name="sync-webdav-url"
                  autoComplete="off"
                  placeholder="https://dav.example.com/dav"
                  value={baseURL}
                  onChange={(e) => setBaseURL(e.target.value)}
                />
              </div>
              <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                <div>
                  <FieldLabel>{t('用户名', 'Username')}</FieldLabel>
                  <DQInput
                    name="sync-webdav-user"
                    autoComplete="off"
                    placeholder={t('用户名', 'Username')}
                    value={username}
                    onChange={(e) => setUsername(e.target.value)}
                  />
                </div>
                <div>
                  <FieldLabel>{t('应用密码', 'App Password')}</FieldLabel>
                  <DQInput
                    type="password"
                    name="sync-webdav-pass"
                    autoComplete="new-password"
                    placeholder={t('应用密码', 'App Password')}
                    value={password}
                    onChange={(e) => setPassword(e.target.value)}
                  />
                </div>
              </div>
              <div>
                <FieldLabel>{t('远程目录', 'Remote Folder')}</FieldLabel>
                <DQInput
                  name="sync-webdav-dir"
                  autoComplete="off"
                  placeholder="/Way2Offer/"
                  value={remoteDir}
                  onChange={(e) => setRemoteDir(e.target.value)}
                />
              </div>
            </div>
          ) : (
            <div>
              <FieldLabel>{t('同步目录', 'Sync Folder')}</FieldLabel>
              <DQInput
                name="sync-folder-path"
                autoComplete="off"
                className="font-mono text-[11px]"
                placeholder="/path/to/sync-folder"
                value={folderPath}
                onChange={(e) => setFolderPath(e.target.value)}
              />
            </div>
          )}

          <div className="space-y-1.5">
            <div className="flex items-center justify-between gap-2">
              <span className="text-[12px] font-medium text-dq-secondary">
                {authMode === 'passphrase'
                  ? t('加密口令', 'Passphrase')
                  : t('恢复密钥', 'Recovery Key')}
              </span>
              <DQSegmented<'passphrase' | 'recovery'>
                value={authMode}
                onChange={(v) => { setAuthMode(v); setProbeMsg(null) }}
                options={[
                  { value: 'passphrase', title: t('加密口令', 'Passphrase') },
                  { value: 'recovery', title: t('恢复密钥', 'Recovery Key') },
                ]}
              />
            </div>
            {authMode === 'passphrase' ? (
              <DQInput
                type="password"
                name="sync-e2ee-passphrase"
                autoComplete="new-password"
                placeholder={t('至少 6 位', '≥6 chars')}
                value={passphrase}
                onChange={(e) => setPassphrase(e.target.value)}
              />
            ) : (
              <DQInput
                type="password"
                name="sync-recovery-key"
                autoComplete="new-password"
                className="font-mono"
                placeholder="W2O-XXXX-XXXX-..."
                value={recoveryKeyInput}
                onChange={(e) => setRecoveryKeyInput(e.target.value)}
              />
            )}
          </div>

          {probeMsg && (
            <div className={`text-[11.5px] break-words ${probeMsg.ok ? 'text-dq-success' : 'text-dq-danger'}`}>
              {probeMsg.text}
            </div>
          )}

          <div className="flex flex-wrap gap-2">
            <DQButton disabled={busy} onClick={() => void runAction(async () => {
              setProbeMsg(null)
              const res = await syncApi.test(currentInput())
              if (res.probe.ok) {
                const msg = t(`连接正常（${res.probe.latencyMs}ms）`, `Connected (${res.probe.latencyMs}ms)`)
                setProbeMsg({ ok: true, text: msg })
                showToast(msg, 'success')
              } else {
                const msg = res.probe.error || t('连接测试失败', 'Connection test failed')
                setProbeMsg({ ok: false, text: msg })
                showToast(msg, 'failure')
              }
            })}>
              {t('测试连接', 'Test')}
            </DQButton>
            <DQButton prominent={!preview} disabled={busy} onClick={() => void runAction(async () => {
              setProbeMsg(null)
              const res = await syncApi.preview(currentInput())
              setPreview(res.preview)
            })}>
              {t('首次连接预览', 'Preview Connect')}
            </DQButton>
          </div>
          {preview && (
            <div className="space-y-2 rounded-lg border border-dq-line bg-dq-hover p-2.5 text-[11px]">
              <div>{preview.mode === 'init_empty' ? t('将初始化全新加密仓库', 'Will initialize new encrypted repo') : t(`将加入已有仓库 ${preview.repoID}`, `Will join repo ${preview.repoID}`)} · {t(`本地任务 ${preview.localTaskCount} 条`, `${preview.localTaskCount} local tasks`)}</div>
              <div className="flex gap-2">
                <DQButton prominent disabled={busy} onClick={() => void runAction(async () => {
                  const res = await syncApi.connect(preview.previewID, 'merge')
                  setStatus(res.status)
                  setPreview(null)
                  setProbeMsg(null)
                  if (res.recoveryKey) setIssuedRecoveryKey(res.recoveryKey)
                  await Promise.all([refresh(), loadWorkspace(), loadQuickNotes(), loadLibrary()])
                  showToast(t('多端同步已启用', 'Multi-device sync enabled'), 'success')
                })}>
                  {t('确认合并连接', 'Confirm & Connect')}
                </DQButton>
                <DQButton disabled={busy} onClick={() => setPreview(null)}>{t('取消', 'Cancel')}</DQButton>
              </div>
            </div>
          )}
        </div>
      )}
    </DQCard>
  )
}
