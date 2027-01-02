import { useEffect, useRef, useState } from 'react'
import { CheckCircle2, HardDrive } from 'lucide-react'
import { DQButton, DQCard, DQDialog, DQSwitch } from '@/components/dq'
import {
  ALL_BACKUP_PARTS,
  BACKUP_PART_META_MAP,
  backupApi,
  type BackupImportResult,
  type BackupInspection,
  type BackupLinkageStats,
  type BackupPartId,
  type BackupSnapshotInfo,
} from '@/lib/backupApi'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useInterviewStore } from '@/stores/useInterviewStore'
import { useLibraryStore } from '@/stores/useLibraryStore'
import { useQuickNotesStore } from '@/stores/useQuickNotesStore'
import { useQuotaStore } from '@/stores/useQuotaStore'
import { BackupPartSelector } from './BackupPartSelector'

const SENSITIVE_PARTS: BackupPartId[] = ['resumes', 'experience_bank', 'experience_docs', 'external_interviews', 'free_sessions']
const SHARE_PRESET_PARTS: BackupPartId[] = ['knowledge_bank', 'algorithm_bank']

export function BackupAndSyncPanel() {
  const dataDir = useAppStore((s) => s.dataDir)
  const showToast = useAppStore((s) => s.showToast)
  const reinitApp = useAppStore((s) => s.init)
  const t = useT()

  const [snapshots, setSnapshots] = useState<BackupSnapshotInfo[]>([])

  // Export dialog state
  const [exportOpen, setExportOpen] = useState(false)
  const [exportCounts, setExportCounts] = useState<Record<string, number> | undefined>(undefined)
  const [linkageStats, setLinkageStats] = useState<BackupLinkageStats | undefined>(undefined)
  const [loadingCounts, setLoadingCounts] = useState(false)
  const [exportParts, setExportParts] = useState<BackupPartId[]>(ALL_BACKUP_PARTS)
  const [excludeSensitive, setExcludeSensitive] = useState(false)
  const [shareMode, setShareMode] = useState(false)
  const [includeUnexportedLinks, setIncludeUnexportedLinks] = useState(false)

  // Import dialog state
  const fileInputRef = useRef<HTMLInputElement>(null)
  const [inspecting, setInspecting] = useState(false)
  const [pendingFile, setPendingFile] = useState<File | null>(null)
  const [inspection, setInspection] = useState<BackupInspection | null>(null)
  const [importParts, setImportParts] = useState<BackupPartId[]>([])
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

  const openExportDialog = () => {
    setExportOpen(true)
    setLoadingCounts(true)
    backupApi
      .content()
      .then((res) => {
        setExportCounts(res.counts)
        setLinkageStats(res.linkageStats)
      })
      .catch(() => setExportCounts(undefined))
      .finally(() => setLoadingCounts(false))
  }

  const switchExportMode = (nextShare: boolean) => {
    setShareMode(nextShare)
    if (nextShare) {
      setExcludeSensitive(true)
      setIncludeUnexportedLinks(false)
      if (exportParts.length === ALL_BACKUP_PARTS.length) {
        setExportParts(SHARE_PRESET_PARTS)
      }
    } else {
      setExcludeSensitive(false)
    }
  }

  const selectedSet = new Set(exportParts)
  const sanitized = excludeSensitive || shareMode
  const sensitiveApplicable = exportParts.some((p) => SENSITIVE_PARTS.includes(p))
  const effectiveExportParts = exportParts.filter((p) => !(sanitized && p === 'resumes'))
  const isPartialExport = exportParts.length < ALL_BACKUP_PARTS.length
  const hasKB = selectedSet.has('knowledge_bank')
  const hasProj = selectedSet.has('project_bank') || selectedSet.has('project_docs')
  const hasExp = selectedSet.has('experience_bank') || selectedSet.has('experience_docs')
  const strippedProjCount = hasKB && !hasProj ? (linkageStats?.projectLinkedQuestions ?? 0) : 0
  const strippedExpCount = hasKB && !hasExp ? (linkageStats?.experienceLinkedQuestions ?? 0) : 0
  const hasUnexportedLinkage = strippedProjCount > 0 || strippedExpCount > 0

  const dependencyHints: string[] = []
  if (selectedSet.has('project_docs') && !selectedSet.has('project_bank')) {
    dependencyHints.push(t('已选项目文档但未选项目题库，文档内「📌 面试呼应」题号将无法跳转。', 'Project docs without project Q&A will have unlinked question IDs.'))
  }
  if (selectedSet.has('experience_docs') && !selectedSet.has('experience_bank')) {
    dependencyHints.push(t('已选经历文档但未选经历题库，文档内「📌 面试呼应」题号将无法跳转。', 'Experience docs without experience Q&A will have unlinked question IDs.'))
  }
  if (
    selectedSet.has('interview_plans') &&
    !(['knowledge_bank', 'algorithm_bank', 'project_bank', 'experience_bank'] as BackupPartId[]).some((p) =>
      selectedSet.has(p),
    )
  ) {
    dependencyHints.push(t('专项组卷仅存题号引用，建议同时勾选对应题库。', 'Exam plans reference question IDs only; include corresponding banks.'))
  }
  if (selectedSet.has('job_board') && (!selectedSet.has('job_descriptions') || !selectedSet.has('personal_interviews'))) {
    dependencyHints.push(t('投递看板关联的岗位 JD 或个人面经未同时勾选，部分卡片跳转将隐藏。', 'Job tracker links to JDs or personal interviews not selected here.'))
  }
  if (sanitized && selectedSet.has('free_sessions')) {
    dependencyHints.push(t('自由模拟复盘对话可能包含简历或项目细节，对外分享建议取消勾选。', 'Free AI mock transcripts may include resume or project details.'))
  }

  const handleExport = () => {
    if (effectiveExportParts.length === 0) return
    const url = backupApi.exportURL({
      parts: exportParts,
      excludeSensitive: sanitized && sensitiveApplicable,
      shareMode,
      includeUnexportedPracticeLinks: includeUnexportedLinks,
    })
    const a = document.createElement('a')
    a.href = url
    a.download = ''
    document.body.appendChild(a)
    a.click()
    a.remove()
    setExportOpen(false)
    showToast(
      isPartialExport
        ? t(
            `已开始下载部分备份包（${effectiveExportParts.length} 项）`,
            `Started downloading partial backup (${effectiveExportParts.length} parts)`,
          )
        : t('已开始下载 .w2obackup 统一备份包', 'Started downloading .w2obackup archive'),
      'success',
    )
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
      setImportParts(insp.availableParts ?? [])
    } catch (e) {
      showToast(e instanceof Error ? e.message : t('备份校验失败', 'Backup inspection failed'), 'failure')
    } finally {
      setInspecting(false)
      if (fileInputRef.current) fileInputRef.current.value = ''
    }
  }

  const handleConfirmImport = async () => {
    if (!pendingFile || importParts.length === 0) return
    setImporting(true)
    setImportError(null)
    try {
      const res = await backupApi.importArchive(pendingFile, importParts)
      setImportResult(res)
      refreshSnapshots()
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
    setImportParts([])
    setImportResult(null)
    setImportError(null)
  }

  const restoredLabel = (res: BackupImportResult) => {
    if (res.restoredParts && res.restoredParts.length > 0) {
      return res.restoredParts
        .map((id) => {
          const meta = BACKUP_PART_META_MAP[id]
          return meta ? t(meta.zh, meta.en) : id
        })
        .join('、')
    }
    return res.restoredScopes.join(' / ')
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
        <div className="flex flex-wrap items-center justify-between gap-2 pt-0.5">
          <div className="flex flex-wrap items-center gap-2">
            <DQButton onClick={openExportDialog}>
              {t('导出统一备份…', 'Export .w2obackup…')}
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
        open={exportOpen}
        title={t('导出统一备份（.w2obackup）', 'Export Backup (.w2obackup)')}
        onClose={() => setExportOpen(false)}
        width={600}
        canvasBody
        footer={
          <div className="flex w-full items-center justify-between gap-3">
            <span className="text-[11px] text-dq-secondary">
              {isPartialExport
                ? t('将导出部分备份（导入时仅替换所选模块）', 'Partial backup (replaces only selected modules on import)')
                : t('将导出完整备份（兼容旧版导入）', 'Full backup (compatible with older versions)')}
            </span>
            <div className="flex items-center gap-2">
              <DQButton onClick={() => setExportOpen(false)}>{t('取消', 'Cancel')}</DQButton>
              <DQButton prominent disabled={effectiveExportParts.length === 0} onClick={handleExport}>
                {t('下载备份包…', 'Download .w2obackup')}
              </DQButton>
            </div>
          </div>
        }
      >
        <div className="space-y-3">
          <div className="grid grid-cols-2 gap-1.5 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px]">
            <button
              type="button"
              onClick={() => switchExportMode(false)}
              className={`cursor-pointer rounded-[7px] px-3 py-1.5 font-medium transition-colors ${
                !shareMode ? 'bg-dq-accent text-white' : 'text-dq-secondary hover:text-dq-ink'
              }`}
            >
              {t('完整备份 / 换机迁移', 'Full Backup / Migration')}
            </button>
            <button
              type="button"
              onClick={() => switchExportMode(true)}
              className={`cursor-pointer rounded-[7px] px-3 py-1.5 font-medium transition-colors ${
                shareMode ? 'bg-dq-accent text-white' : 'text-dq-secondary hover:text-dq-ink'
              }`}
            >
              {t('分享给他人（纯净模式）', 'Share with Others (Clean)')}
            </button>
          </div>
          {shareMode && (
            <div className="rounded-[9px] border border-dq-accent/25 bg-dq-soft/60 px-3 py-2 text-[11.5px] text-dq-ink">
              {t(
                '纯净分享模式将自动剥离个人背诵收藏/置顶/星标、个人真实面经来源、本机源码路径及未导出项目的实战联动。',
                'Clean share mode automatically strips personal bookmarks, personal interview origins, local paths, and unexported practice links.',
              )}
            </div>
          )}
          <BackupPartSelector
            availableParts={ALL_BACKUP_PARTS}
            counts={exportCounts}
            selectedParts={exportParts}
            onChange={setExportParts}
            sanitizedResumes={sanitized}
            loadingCounts={loadingCounts}
          />
          <DQCard radius={10} className="space-y-2.5 p-3">
            <label className={`flex items-center justify-between gap-3 text-[12px] ${sensitiveApplicable || shareMode ? '' : 'opacity-50'}`}>
              <span className="text-dq-ink">
                {t(
                  '脱敏导出（排除简历、严脱敏经历题与文档，并过滤本机路径与个人面经原文）',
                  'Sanitized export (omit resumes, strict experiences, local paths & personal raw files)',
                )}
              </span>
              <DQSwitch
                checked={sanitized}
                disabled={shareMode || !sensitiveApplicable}
                onChange={setExcludeSensitive}
              />
            </label>
            {hasUnexportedLinkage && (
              <div className="space-y-1.5 border-t border-dq-line pt-2 text-[11.5px]">
                <div className="text-dq-secondary">
                  {t(
                    `未勾选对应项目/经历：默认自动剥离 ${strippedProjCount + strippedExpCount} 道八股中的实战联动与口述项目收口，避免接收方看到无效上下文。`,
                    `Unexported projects/experiences: automatically stripping practice links from ${strippedProjCount + strippedExpCount} fundamentals questions.`,
                  )}
                </div>
                <label className="flex cursor-pointer items-center justify-between gap-3 text-dq-ink">
                  <span>{t('仍保留未导出项目/经历的实战联动作为参考案例', 'Keep unexported practice links as reference examples')}</span>
                  <DQSwitch checked={includeUnexportedLinks} onChange={setIncludeUnexportedLinks} />
                </label>
              </div>
            )}
            {dependencyHints.length > 0 && (
              <div className="space-y-1 border-t border-dq-line pt-2 text-[11.5px] text-dq-warning">
                {dependencyHints.map((hint, idx) => (
                  <div key={idx}>• {hint}</div>
                ))}
              </div>
            )}
          </DQCard>
        </div>
      </DQDialog>

      <DQDialog
        open={Boolean(inspection)}
        title={t('导入统一备份（.w2obackup）', 'Import Unified Backup (.w2obackup)')}
        onClose={closeImportDialog}
        width={600}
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
                disabled={importing || importParts.length === 0}
                onClick={() => void handleConfirmImport()}
              >
                {importing ? t('正在恢复…', 'Restoring…') : t('确认导入并覆盖所选', 'Import Selected')}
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
                  {t('已恢复模块：', 'Restored modules: ')}
                  {restoredLabel(importResult)}
                </div>
                {importResult.rollbackBackupFile && (
                  <div className="break-all text-[11.5px] text-dq-secondary">
                    {t('回滚快照已保存：', 'Rollback snapshot: ')}
                    <code className="font-mono">{importResult.rollbackBackupFile}</code>
                  </div>
                )}
                {importResult.requiresAPIKeyReentry && (
                  <div className="text-[11.5px] text-dq-warning">
                    {t(
                      '出于安全原因备份不含 API 密钥，请到「设置 → 模拟面试 → AI 模型」重新填写 API Key。',
                      'API keys are never exported. Please re-enter your API keys under Settings → Interview → AI Models.',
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
                      <div key={i} className="break-all font-mono text-[11px]">
                        · {p}
                      </div>
                    ))}
                  </div>
                )}
              </div>
            ) : (
              <>
                <div className="text-[11.5px] text-dq-secondary">
                  {t(
                    '仅替换下方勾选的模块，未包含或未勾选的模块将保持原样；导入前会自动生成完整回滚快照。',
                    'Only checked modules will be replaced; unselected or absent modules stay intact. A full rollback snapshot is saved automatically.',
                  )}
                </div>
                <BackupPartSelector
                  availableParts={inspection.availableParts ?? []}
                  counts={inspection.partCounts}
                  selectedParts={importParts}
                  onChange={setImportParts}
                />
                {importError && <div className="text-[12px] text-dq-danger">{importError}</div>}
              </>
            )}
          </div>
        )}
      </DQDialog>
    </>
  )
}
