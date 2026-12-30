import { useEffect, useState } from 'react'
import { FolderOpen } from 'lucide-react'
import { DQButton, DQCard, DQInput } from '@/components/dq'
import { backupApi } from '@/lib/backupApi'
import { useAppStore, useT } from '@/stores/useAppStore'

const folders = [
  ['总题库', 'All questions'],
  ['项目文档', 'Project docs'],
  ['项目题库', 'Projects'],
  ['八股题库', 'Fundamentals'],
  ['背诵题库', 'Memorization'],
  ['背诵与复盘', 'Study & reviews'],
  ['个人面经', 'Interviews'],
  ['实习/正职题库', 'Experience'],
  ['实习/正职文档', 'Work docs'],
] as const
const all = folders.map((_, i) => i + 1)
const preference = 'way2offer.obsidian.folders'

export function ObsidianPanel() {
  const t = useT()
  const showToast = useAppStore((s) => s.showToast)
  const [content, setContent] = useState<Awaited<ReturnType<typeof backupApi.obsidianContent>>>()
  const [dirDraft, setDirDraft] = useState('')
  const [savingDir, setSavingDir] = useState(false)
  const [pickingDir, setPickingDir] = useState(false)
  const [syncing, setSyncing] = useState(false)
  const [failed, setFailed] = useState(false)
  const [selected, setSelected] = useState(() => {
    const saved = localStorage.getItem(preference)
    return saved === null ? all : all.filter((id) => saved.split(',').includes(String(id)))
  })
  function select(ids: number[]) {
    setSelected(ids)
    localStorage.setItem(preference, ids.join(','))
  }
  useEffect(() => {
    backupApi
      .obsidianContent()
      .then((res) => {
        setContent(res)
        setDirDraft(res.directory || '')
      })
      .catch(() => setFailed(true))
  }, [])

  async function saveDirectory(nextDir = dirDraft) {
    setSavingDir(true)
    try {
      const res = await backupApi.setObsidianDirectory(nextDir)
      setContent((prev) => (prev ? { ...prev, directory: res.directory } : prev))
      setDirDraft(res.directory || '')
      useAppStore.setState({ obsidianConfigured: res.obsidianConfigured })
      showToast(
        res.directory
          ? t('Obsidian 同步目录已保存', 'Obsidian sync directory saved')
          : t('已清除 Obsidian 同步目录', 'Obsidian sync directory cleared'),
        'success',
      )
    } catch (e) {
      showToast(e instanceof Error ? e.message : t('保存目录失败', 'Failed to save directory'), 'failure')
    } finally {
      setSavingDir(false)
    }
  }

  async function pickDirectory() {
    setPickingDir(true)
    try {
      const res = await backupApi.pickObsidianDirectory()
      if (res.canceled) return
      setContent((prev) => (prev ? { ...prev, directory: res.directory } : prev))
      setDirDraft(res.directory || '')
      useAppStore.setState({ obsidianConfigured: Boolean(res.obsidianConfigured) })
      showToast(t('已设置 Obsidian 同步目录', 'Obsidian sync directory set'), 'success')
    } catch (e) {
      showToast(e instanceof Error ? e.message : t('选择目录失败', 'Failed to pick directory'), 'failure')
    } finally {
      setPickingDir(false)
    }
  }

  async function sync() {
    setSyncing(true)
    try {
      const res = await backupApi.syncObsidian(selected)
      showToast(
        t(
          `同步完成，更新 ${res.syncedFiles} 个文件，清理 ${res.prunedFiles} 个旧文件`,
          `Updated ${res.syncedFiles} files, removed ${res.prunedFiles}`,
        ),
        'success',
      )
    } catch (e) {
      showToast(e instanceof Error ? e.message : t('同步失败', 'Sync failed'), 'failure')
    } finally {
      setSyncing(false)
    }
  }

  const savedDir = content?.directory ?? ''
  const dirDirty = dirDraft.trim() !== savedDir
  const disabled = !content || !selected.length || syncing
  return (
    <DQCard className="space-y-3 p-[18px] text-[13px]">
      <div className="flex items-center justify-between gap-2">
        <h3 className="font-semibold">{t('Obsidian 同步', 'Obsidian sync')}</h3>
        {savedDir && (
          <span className="rounded-full bg-dq-success/15 px-2 py-0.5 text-[11px] font-medium text-dq-success">
            {t('目录已配置', 'Configured')}
          </span>
        )}
      </div>

      {failed ? (
        <div className="text-[12px] text-dq-secondary">{t('无法读取同步内容', 'Could not load folders')}</div>
      ) : (
        <div className="space-y-1.5">
          <div className="flex flex-wrap items-center gap-2">
            <DQInput
              value={dirDraft}
              onChange={(e) => setDirDraft(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === 'Enter' && dirDirty && !savingDir) {
                  e.preventDefault()
                  void saveDirectory()
                }
              }}
              aria-label={t('同步目录', 'Sync directory')}
              title={t(
                '服务端目录。Docker 部署请填写已挂载的路径。',
                'Server directory. For Docker, enter the mounted path.',
              )}
              placeholder={t('未设置同步目录', 'No sync directory selected')}
              className="min-w-[200px] flex-1 !py-1.5 font-mono text-[12px]"
            />
            {content?.canPickDirectory && (
              <DQButton
                disabled={pickingDir || savingDir}
                icon={<FolderOpen className="h-3.5 w-3.5" />}
                onClick={() => void pickDirectory()}
              >
                {pickingDir ? t('选择中…', 'Picking…') : t('选择目录…', 'Browse…')}
              </DQButton>
            )}
            <DQButton
              prominent={dirDirty}
              disabled={!dirDirty || savingDir || !content}
              onClick={() => void saveDirectory()}
            >
              {savingDir ? t('保存中…', 'Saving…') : t('保存', 'Save')}
            </DQButton>
          </div>
        </div>
      )}

      <div className="flex flex-wrap gap-2">
        <DQButton
          disabled={disabled || !savedDir}
          onClick={sync}
          title={savedDir || t('请先设置同步目录', 'Set sync directory first')}
        >
          {syncing ? t('同步中…', 'Syncing…') : t('立即同步', 'Sync now')}
        </DQButton>
        <DQButton
          disabled={disabled}
          onClick={() => window.location.assign(backupApi.obsidianZipURL(selected))}
        >
          {t('导出 Obsidian ZIP', 'Export Obsidian ZIP')}
        </DQButton>
      </div>
      <div className="border-t border-dq-line pt-2.5 text-[12px]">
        <div className="mb-1.5 flex flex-wrap items-center gap-3">
          <span className="flex-1 font-medium">{t('同步内容', 'Content')}</span>
          <button type="button" className="cursor-pointer text-dq-accent hover:underline" onClick={() => select(all)}>
            {t('全选', 'Select all')}
          </button>
          <button
            type="button"
            className="cursor-pointer text-dq-accent hover:underline disabled:cursor-not-allowed disabled:opacity-40 disabled:no-underline"
            disabled={!content}
            onClick={() => select(all.filter((id) => content?.counts[id - 1]))}
          >
            {t('仅选已有内容', 'Nonempty only')}
          </button>
        </div>
        <div className="grid grid-cols-2 gap-x-2 gap-y-1.5 sm:grid-cols-3">
          {folders.map(([zh, en], i) => (
            <label key={zh} className="flex min-w-0 cursor-pointer items-center gap-1.5">
              <input
                type="checkbox"
                className="size-[15px] shrink-0 accent-dq-accent"
                checked={selected.includes(i + 1)}
                onChange={(e) =>
                  select(e.target.checked ? [...selected, i + 1] : selected.filter((id) => id !== i + 1))
                }
              />
              <span className="truncate">{t(zh, en)}</span>
              <span className="dq-tabular shrink-0 text-[11px] text-dq-secondary">
                {content ? content.counts[i] || t('暂无', '—') : '—'}
              </span>
            </label>
          ))}
        </div>
      </div>
    </DQCard>
  )
}
