import { useEffect, useRef, useState } from 'react'
import {
  Archive,
  CheckCircle2,
  Download,
  ExternalLink,
  FolderSync,
  HardDrive,
  RefreshCw,
  Upload,
} from 'lucide-react'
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
  const version = useAppStore((s) => s.version)
  const obsidianConfigured = useAppStore((s) => s.obsidianConfigured)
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
  const [syncingObsidian, setSyncingObsidian] = useState(false)
  const [lastObsidianMsg, setLastObsidianMsg] = useState<string | null>(null)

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
      showToast(t('统一备份已恢复并自动保存回滚快照', 'Backup restored with automatic rollback snapshot'), 'success')
    } catch (e) {
      setImportError(e instanceof Error ? e.message : t('备份导入失败', 'Backup import failed'))
    } finally {
      setImporting(false)
    }
  }

  const handleSyncObsidian = async () => {
    setSyncingObsidian(true)
    try {
      const res = await backupApi.syncObsidian()
      const msg = t(
        `已同步 ${res.syncedFiles} 个变更文件（共 ${res.totalFiles} 个，清理 ${res.prunedFiles} 个旧文件）`,
        `Synced ${res.syncedFiles} changed files (${res.totalFiles} total, pruned ${res.prunedFiles})`,
      )
      setLastObsidianMsg(msg)
      showToast(msg, 'success')
    } catch (e) {
      showToast(e instanceof Error ? e.message : t('Obsidian 同步失败', 'Obsidian sync failed'), 'failure')
    } finally {
      setSyncingObsidian(false)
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
      <DQCard className="divide-y divide-dq-line text-[13px]">
        {/* Section 1: .w2obackup Unified Backup & Restore */}
        <div className="space-y-3 p-[18px]">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex items-center gap-2.5 text-dq-ink">
              <Archive className="h-4 w-4 text-dq-accent" />
              <span className="font-semibold">
                {t('统一全量备份（.w2obackup）', 'Unified Backup (.w2obackup)')}
              </span>
            </div>
            <span className="dq-tabular rounded-full bg-dq-soft px-2.5 py-0.5 text-[11px] font-medium text-dq-accent">
              v{version || '1.0.0'} · {t('双向兼容 macOS', 'macOS Compatible')}
            </span>
          </div>

          <p className="text-[11.5px] leading-relaxed text-dq-secondary">
            {t(
              '支持与 macOS 桌面端 100% 互通的 .w2obackup 归档（内置 SHA-256 校验与防篡改检查），导入前自动在 backups 目录保存当前完整回滚快照。',
              '100% file-compatible with macOS desktop .w2obackup archives (SHA-256 checksums + automatic pre-import rollback snapshot).',
            )}
          </p>

          <div className="grid grid-cols-1 gap-2 rounded-[10px] border border-dq-line bg-dq-canvas p-3 text-[12px] sm:grid-cols-2">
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

          <div className="flex flex-wrap items-center justify-between gap-2 pt-0.5">
            <div className="flex flex-wrap items-center gap-2">
              <DQButton
                prominent
                disabled={!hasExportScope}
                icon={<Download className="h-3.5 w-3.5" />}
                onClick={handleExport}
              >
                {t('导出 .w2obackup', 'Export .w2obackup')}
              </DQButton>
              <DQButton
                disabled={inspecting}
                icon={<Upload className="h-3.5 w-3.5" />}
                onClick={() => fileInputRef.current?.click()}
              >
                {inspecting ? t('校验归档中…', 'Inspecting…') : t('导入 .w2obackup…', 'Import .w2obackup…')}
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

        {/* Section 2: Obsidian Vault Sync & ZIP Export */}
        <div className="space-y-3 p-[18px]">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex items-center gap-2.5 text-dq-ink">
              <FolderSync className="h-4 w-4 text-dq-accent" />
              <span className="font-semibold">
                {t('Obsidian 知识库同步与导出', 'Obsidian Vault Sync & Export')}
              </span>
            </div>
            <span
              className={`rounded-full px-2.5 py-0.5 text-[11px] font-medium ${
                obsidianConfigured ? 'bg-dq-success/15 text-dq-success' : 'bg-dq-canvas text-dq-secondary'
              }`}
            >
              {obsidianConfigured
                ? t('挂载卷已就绪', 'Vault Mounted')
                : t('未挂载卷（支持 ZIP 下载）', 'ZIP Export Mode')}
            </span>
          </div>

          <p className="text-[11.5px] leading-relaxed text-dq-secondary">
            {t(
              '按 macOS 原版 9 大标准目录（01_总题库 至 09_实习正职文档）生成带 [[双链]] 与配图的 Obsidian 仓库；写入前校验所有权标记，绝不覆盖你的个人笔记。',
              'Generates the standard 9-folder Obsidian vault with [[wikilinks]] and companion assets without ever overwriting personal notes.',
            )}
          </p>

          <div className="flex flex-wrap items-center gap-2">
            {obsidianConfigured && (
              <DQButton
                prominent
                disabled={syncingObsidian}
                icon={<RefreshCw className={`h-3.5 w-3.5 ${syncingObsidian ? 'animate-spin' : ''}`} />}
                onClick={() => void handleSyncObsidian()}
              >
                {syncingObsidian ? t('正在同步…', 'Syncing…') : t('立即同步到挂载卷', 'Sync to Mounted Vault')}
              </DQButton>
            )}
            <DQButton
              prominent={!obsidianConfigured}
              icon={<Download className="h-3.5 w-3.5" />}
              onClick={() => {
                const a = document.createElement('a')
                a.href = backupApi.obsidianZipURL()
                a.download = ''
                document.body.appendChild(a)
                a.click()
                a.remove()
                showToast(t('已开始打包下载 Obsidian ZIP', 'Downloading Obsidian Vault ZIP'), 'success')
              }}
            >
              {t('导出 Obsidian ZIP', 'Export Obsidian ZIP')}
            </DQButton>
          </div>

          {lastObsidianMsg && (
            <div className="text-[11.5px] text-dq-success">{lastObsidianMsg}</div>
          )}
        </div>

        {/* Section 3: Data Volume & Widget View */}
        <div className="space-y-2.5 p-[18px]">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex items-center gap-2.5 text-dq-ink">
              <HardDrive className="h-4 w-4 text-dq-secondary" />
              <span className="font-medium">{t('独立数据卷与小组件视图', 'Data Volume & Compact Widget')}</span>
            </div>
            <DQButton
              icon={<ExternalLink className="h-3.5 w-3.5" />}
              onClick={() => window.open('/widget', '_blank', 'noopener')}
            >
              {t('打开 /widget 小组件', 'Open /widget View')}
            </DQButton>
          </div>
          <div className="rounded-[8px] border border-dq-line bg-dq-canvas px-3 py-2 font-mono text-[11px] text-dq-secondary break-all">
            {dataDir || '/data'}
          </div>
        </div>
      </DQCard>

      {/* Unified Backup Import Confirmation Dialog (1:1 mirror of UnifiedBackupImportSheet.swift) */}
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
                    <div>{t('以下旧本机路径在当前环境不存在（不影响在线阅读）：', 'Original local paths not found here:')}</div>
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
                      <span>{t('学习工作区（将覆盖当前目标、任务与历史）', 'Workspace (replaces goals, tasks & history)')}</span>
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
                      <span>{t('界面外观与 AI 服务商配置（不含密钥）', 'Appearance & AI Profiles (no keys)')}</span>
                      <DQSwitch
                        checked={importScopes.includePreferences}
                        onChange={(v) => setImportScopes((s) => ({ ...s, includePreferences: v }))}
                      />
                    </label>
                  )}
                </DQCard>
                <p className="text-[11px] text-dq-secondary">
                  {t(
                    'SHA-256 完整性校验已通过。确认导入前会自动在 /data/backups/ 保存当前数据的完整回滚快照。',
                    'SHA-256 checksum verified. A full rollback snapshot will be saved to /data/backups/ before replacing.',
                  )}
                </p>
                {importError && <div className="text-[12px] text-dq-danger">{importError}</div>}
              </>
            )}
          </div>
        )}
      </DQDialog>
    </>
  )
}
