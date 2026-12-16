import { useEffect, useRef, useState } from 'react'
import { CheckCircle2, HardDrive } from 'lucide-react'
import { DQButton, DQCard, DQDialog, DQSwitch } from '@/components/dq'
import {
  backupApi,
  type BackupImportResult,
  type BackupInspection,
  type BackupOptions,
  type BackupSnapshotInfo,
} from '@/lib/backupApi'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useInterviewStore } from '@/stores/useInterviewStore'
import { useLibraryStore } from '@/stores/useLibraryStore'
import { useQuickNotesStore } from '@/stores/useQuickNotesStore'
import { useQuotaStore } from '@/stores/useQuotaStore'

export function BackupAndSyncPanel() {
  const dataDir = useAppStore((s) => s.dataDir)
  const showToast = useAppStore((s) => s.showToast)
  const reinitApp = useAppStore((s) => s.init)
  const t = useT()

  const [exportOpts, setExportOpts] = useState<BackupOptions>({
    includeWorkspace: true,
    includeQuickNotes: true,
    includeInterviewLibrary: true,
    includePreferences: true,
    excludeSensitive: false,
  })
  const [snapshots, setSnapshots] = useState<BackupSnapshotInfo[]>([])

  // Import dialog state
  const fileInputRef = useRef<HTMLInputElement>(null)
  const [inspecting, setInspecting] = useState(false)
  const [pendingFile, setPendingFile] = useState<File | null>(null)
  const [inspection, setInspection] = useState<BackupInspection | null>(null)
  const [importScopes, setImportScopes] = useState({
    includeWorkspace: true,
    includeQuickNotes: true,
    includeInterviewLibrary: true,
    includePreferences: true,
  })
  const [importing, setImporting] = useState(false)
  const [importError, setImportError] = useState<string | null>(null)
  const [importResult, setImportResult] = useState<BackupImportResult | null>(null)

  const refreshSnapshots = () => {
    backupApi
      .listSnapshots()
      .then((res) => setSnapshots(res.snapshots ?? []))
      .catch(() => {})
  }

  useEffect(() => {
    refreshSnapshots()
  }, [])

  const hasExportScope =
    exportOpts.includeWorkspace ||
    exportOpts.includeQuickNotes ||
    exportOpts.includeInterviewLibrary ||
    exportOpts.includePreferences

  const handleExport = () => {
    if (!hasExportScope) return
    const url = backupApi.exportURL(exportOpts)
    const a = document.createElement('a')
    a.href = url
    a.download = ''
    document.body.appendChild(a)
    a.click()
    a.remove()
    showToast(t('已开始下载 .w2obackup 统一备份包', 'Started downloading .w2obackup archive'), 'success')
  }

  const handleChooseImportFile = async (file: File | undefined) => {
    if (!file) return
    setInspecting(true)
    setImportError(null)
    setImportResult(null)
    try {
      const insp = await backupApi.inspect(file)
      setPendingFile(file)
      setInspection(insp)
      setImportScopes({
        includeWorkspace: insp.containsWorkspace,
        includeQuickNotes: insp.containsQuickNotes,
        includeInterviewLibrary: insp.containsInterviewLibrary,
        includePreferences: insp.containsPreferences,
      })
    } catch (e) {
      showToast(e instanceof Error ? e.message : t('备份校验失败', 'Backup inspection failed'), 'failure')
    } finally {
      setInspecting(false)
      if (fileInputRef.current) fileInputRef.current.value = ''
    }
  }

  const handleConfirmImport = async () => {
    if (!pendingFile) return
    setImporting(true)
    setImportError(null)
    try {
      const res = await backupApi.importArchive(pendingFile, importScopes)
      setImportResult(res)
      refreshSnapshots()
      // Reload all client stores so restored data is live immediately
      await Promise.allSettled([
        reinitApp(),
        useQuotaStore.getState().load(),
        useLibraryStore.getState().load(),
        useInterviewStore.getState().load(),
        useQuickNotesStore.getState().load(),
      ])
      showToast(
        t('统一备份已恢复并自动保存回滚快照', 'Backup restored with automatic rollback snapshot'),
        'success',
      )
    } catch (e) {
      setImportError(e instanceof Error ? e.message : t('备份导入失败', 'Backup import failed'))
    } finally {
      setImporting(false)
    }
  }

  const closeImportDialog = () => {
    setPendingFile(null)
    setInspection(null)
    setImportResult(null)
    setImportError(null)
  }

  return (
    <>
      <div className="space-y-2.5 p-[18px]">
        <div className="flex items-center gap-2.5 font-medium">
          <HardDrive className="h-4 w-4 text-dq-secondary" />
          {t('学习工作区与统一备份', 'Workspace & backup')}
        </div>
        <div className="truncate font-mono text-[12px] text-dq-secondary" title={dataDir}>
          {dataDir || '/data'}
        </div>
        <details>
          <summary className="cursor-pointer text-[12px] text-dq-secondary">
            {t('备份选项', 'Backup options')}
          </summary>
          <div className="grid grid-cols-1 mt-2 gap-2 rounded-[10px] border border-dq-line bg-dq-canvas p-3 text-[12px] sm:grid-cols-2">
            <label className="flex items-center justify-between gap-2">
              <span className="text-dq-ink">{t('学习工作区与打卡历史', 'Workspace & History')}</span>
              <DQSwitch
                checked={exportOpts.includeWorkspace}
                onChange={(v) => setExportOpts((o) => ({ ...o, includeWorkspace: v }))}
              />
            </label>
            <label className="flex items-center justify-between gap-2">
              <span className="text-dq-ink">{t('随手便签', 'Quick Notes')}</span>
              <DQSwitch
                checked={exportOpts.includeQuickNotes}
                onChange={(v) => setExportOpts((o) => ({ ...o, includeQuickNotes: v }))}
              />
            </label>
            <label className="flex items-center justify-between gap-2">
              <span className="text-dq-ink">{t('面试知识库与练习复盘', 'Library & Interviews')}</span>
              <DQSwitch
                checked={exportOpts.includeInterviewLibrary}
                onChange={(v) => setExportOpts((o) => ({ ...o, includeInterviewLibrary: v }))}
              />
            </label>
            <label className="flex items-center justify-between gap-2">
              <span className="text-dq-ink">{t('外观与 AI 配置（不含密钥）', 'Prefs & AI (no keys)')}</span>
              <DQSwitch
                checked={exportOpts.includePreferences}
                onChange={(v) => setExportOpts((o) => ({ ...o, includePreferences: v }))}
              />
            </label>
            <label className="flex items-center justify-between gap-2 border-t border-dq-line pt-2 sm:col-span-2">
              <span className="text-dq-secondary">
                {t(
                  '脱敏导出（排除个人简历，隐藏严格保密经历的公司名与文档）',
                  'Sanitized export (omit resumes & redact strict-confidentiality experiences)',
                )}
              </span>
              <DQSwitch
                checked={exportOpts.excludeSensitive}
                disabled={!exportOpts.includeInterviewLibrary}
                onChange={(v) => setExportOpts((o) => ({ ...o, excludeSensitive: v }))}
              />
            </label>
          </div>
        </details>
        <div className="flex flex-wrap items-center justify-between gap-2 pt-0.5">
          <div className="flex flex-wrap items-center gap-2">
            <DQButton prominent disabled={!hasExportScope} onClick={handleExport}>
              {t('导出统一备份…', 'Export .w2obackup')}
            </DQButton>
            <DQButton disabled={inspecting} onClick={() => fileInputRef.current?.click()}>
              {inspecting ? t('校验归档中…', 'Inspecting…') : t('导入 / 恢复备份…', 'Import .w2obackup…')}
            </DQButton>
            <input
              ref={fileInputRef}
              type="file"
              accept=".w2obackup,.zip"
              className="hidden"
              onChange={(e) => void handleChooseImportFile(e.target.files?.[0])}
            />
          </div>

          {snapshots.length > 0 && (
            <span className="dq-tabular text-[11px] text-dq-secondary">
              {t(`已保留 ${snapshots.length} 份自动回滚快照`, `${snapshots.length} rollback snapshot(s)`)}
            </span>
          )}
        </div>
      </div>

      <DQDialog
        open={Boolean(inspection)}
        title={t('导入统一备份（.w2obackup）', 'Import Unified Backup (.w2obackup)')}
        onClose={closeImportDialog}
        width={500}
        canvasBody
        footer={
          importResult ? (
            <DQButton prominent onClick={closeImportDialog}>
              {t('完成', 'Done')}
            </DQButton>
          ) : (
            <>
              <DQButton onClick={closeImportDialog}>{t('取消', 'Cancel')}</DQButton>
              <DQButton
                prominent
                disabled={
                  importing ||
                  !(
                    importScopes.includeWorkspace ||
                    importScopes.includeQuickNotes ||
                    importScopes.includeInterviewLibrary ||
                    importScopes.includePreferences
                  )
                }
                onClick={() => void handleConfirmImport()}
              >
                {importing ? t('正在恢复…', 'Restoring…') : t('确认导入并覆盖', 'Confirm Import')}
              </DQButton>
            </>
          )
        }
      >
        {inspection && (
          <div className="space-y-3 text-[12.5px]">
            <div className="text-[11.5px] text-dq-secondary">
              {pendingFile?.name} · {inspection.fileCount} {t('个文件', 'files')} ·{' '}
              {inspection.manifest.exportedAt.slice(0, 19).replace('T', ' ')}
              {inspection.manifest.sanitizedExport ? ` · ${t('已脱敏', 'Sanitized')}` : ''}
            </div>

            {importResult ? (
              <div className="space-y-2.5 rounded-[10px] border border-dq-line bg-dq-surface p-3.5">
                <div className="flex items-center gap-2 text-[14px] font-semibold text-dq-success">
                  <CheckCircle2 className="h-4 w-4" />
                  <span>{t('导入完成', 'Import Complete')}</span>
                </div>
                <div className="text-[12px] text-dq-ink">
                  {t('已恢复范围：', 'Restored scopes: ')}
                  {importResult.restoredScopes.join(' / ')}
                </div>
                {importResult.rollbackBackupFile && (
                  <div className="text-[11.5px] text-dq-secondary">
                    {t('回滚快照已保存：', 'Rollback snapshot: ')}
                    <code className="font-mono">{importResult.rollbackBackupFile}</code>
                  </div>
                )}
                {importResult.requiresAPIKeyReentry && (
                  <div className="text-[11.5px] text-dq-warning">
                    {t(
                      '出于安全原因备份不含 API 密钥，请到上方「AI 模型服务商配置」重新填写 API Key。',
                      'API keys are never exported. Please re-enter your API keys in AI Provider Settings.',
                    )}
                  </div>
                )}
                {importResult.missingLocalPaths.length > 0 && (
                  <div className="space-y-1 text-[11.5px] text-dq-warning">
                    <div>
                      {t(
                        '以下旧本机路径在当前环境不存在（不影响在线阅读）：',
                        'Original local paths not found here:',
                      )}
                    </div>
                    {importResult.missingLocalPaths.map((p, i) => (
                      <div key={i} className="font-mono text-[11px]">
                        · {p}
                      </div>
                    ))}
                  </div>
                )}
              </div>
            ) : (
              <>
                <DQCard radius={10} className="space-y-2.5 p-3.5">
                  {inspection.containsWorkspace && (
                    <label className="flex items-center justify-between gap-2">
                      <span>
                        {t(
                          '学习工作区（将覆盖当前目标、任务与历史）',
                          'Workspace (replaces goals, tasks & history)',
                        )}
                      </span>
                      <DQSwitch
                        checked={importScopes.includeWorkspace}
                        onChange={(v) => setImportScopes((s) => ({ ...s, includeWorkspace: v }))}
                      />
                    </label>
                  )}
                  {inspection.containsQuickNotes && (
                    <label className="flex items-center justify-between gap-2">
                      <span>{t('随手便签（将覆盖当前便签）', 'Quick Notes (replaces current notes)')}</span>
                      <DQSwitch
                        checked={importScopes.includeQuickNotes}
                        onChange={(v) => setImportScopes((s) => ({ ...s, includeQuickNotes: v }))}
                      />
                    </label>
                  )}
                  {inspection.containsInterviewLibrary && (
                    <label className="flex items-center justify-between gap-2">
                      <span>{t('面试知识库与练习记录', 'Interview Library & History')}</span>
                      <DQSwitch
                        checked={importScopes.includeInterviewLibrary}
                        onChange={(v) => setImportScopes((s) => ({ ...s, includeInterviewLibrary: v }))}
                      />
                    </label>
                  )}
                  {inspection.containsPreferences && (
                    <label className="flex items-center justify-between gap-2">
                      <span>
                        {t('界面外观与 AI 服务商配置（不含密钥）', 'Appearance & AI Profiles (no keys)')}
                      </span>
                      <DQSwitch
                        checked={importScopes.includePreferences}
                        onChange={(v) => setImportScopes((s) => ({ ...s, includePreferences: v }))}
                      />
                    </label>
                  )}
                </DQCard>
                {importError && <div className="text-[12px] text-dq-danger">{importError}</div>}
              </>
            )}
          </div>
        )}
      </DQDialog>
    </>
  )
}
