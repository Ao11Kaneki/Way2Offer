import { useEffect, useState } from 'react'
import {
  Bookmark,
  BookOpen,
  Cloud,
  Languages,
  MessageSquare,
  Palette,
  RefreshCw,
  Settings,
  ShieldCheck,
} from 'lucide-react'
import { DQButton, DQCard, DQSegmented, DQSwitch, PageHeader } from '@/components/dq'
import { useAppStore, useT, type SettingsSection } from '@/stores/useAppStore'
import { useLibraryStore } from '@/stores/useLibraryStore'
import { hasActiveUpdateBadge, useUpdateStore } from '@/stores/useUpdateStore'
import { PWAInstallAction } from '@/components/layout/PWAInstallAction'
import type { AppearanceMode, AppLanguage } from '@/lib/api'
import { AISettingsPanel } from './AISettingsPanel'
import { ObsidianPanel } from './ObsidianPanel'
import { BackupAndSyncPanel } from './BackupAndSyncPanel'
import { MultiDeviceSyncPanel } from './MultiDeviceSyncPanel'
import { useHorizontalMouseScroll } from '@/lib/useHorizontalMouseScroll'

export function SettingsPage() {
  const route = useAppStore((s) => s.route)
  const language = useAppStore((s) => s.language)
  const appearance = useAppStore((s) => s.appearance)
  const defaultLibraryMemorization = useAppStore((s) => s.defaultLibraryMemorization)
  const setLanguage = useAppStore((s) => s.setLanguage)
  const setAppearance = useAppStore((s) => s.setAppearance)
  const setDefaultLibraryMemorization = useAppStore((s) => s.setDefaultLibraryMemorization)
  const authRequired = useAppStore((s) => s.authRequired)
  const version = useAppStore((s) => s.version)
  const showToast = useAppStore((s) => s.showToast)
  const updateInfo = useUpdateStore((s) => s.info)
  const checkingUpdate = useUpdateStore((s) => s.checking)
  const ignoredVersion = useUpdateStore((s) => s.ignoredVersion)
  const suppressPopup = useUpdateStore((s) => s.suppressPopup)
  const syncAttentionCount = useUpdateStore((s) => s.syncAttentionCount)
  const checkForUpdates = useUpdateStore((s) => s.checkForUpdates)
  const openUpdateModal = useUpdateStore((s) => s.openModal)
  const ignoreCurrentUpdate = useUpdateStore((s) => s.ignoreCurrentUpdate)
  const setSuppressPopup = useUpdateStore((s) => s.setSuppressPopup)
  const t = useT()

  const hasUpdate = Boolean(updateInfo?.hasUpdate && (!version || updateInfo.currentVersion === version))
  const updateBadge = hasActiveUpdateBadge({ info: updateInfo, ignoredVersion }, version) ? 1 : 0

  const initialSection: SettingsSection =
    route.kind === 'settings' && route.section ? route.section : 'general'
  const [section, setSection] = useState<SettingsSection>(initialSection)
  const navScroll = useHorizontalMouseScroll<HTMLElement>(true)

  useEffect(() => {
    if (route.kind === 'settings' && route.section) {
      setSection(route.section)
    }
  }, [route])

  const navItems: Array<{ id: SettingsSection; label: string; icon: typeof Settings; badge?: number }> = [
    { id: 'general', label: t('常规', 'General'), icon: Settings, badge: updateBadge },
    { id: 'library', label: t('知识库', 'Library'), icon: BookOpen },
    { id: 'interview', label: t('模拟面试', 'Interview'), icon: MessageSquare },
    { id: 'sync', label: t('多端同步', 'Sync'), icon: Cloud, badge: syncAttentionCount },
  ]

  const currentTitle = navItems.find((n) => n.id === section)?.label ?? t('设置', 'Settings')

  return (
    <div className="flex h-full flex-col bg-dq-canvas sm:flex-row">
      {/* Left Settings Navigation */}
      <aside
        ref={navScroll.ref}
        onMouseDown={navScroll.onMouseDown}
        onClickCapture={navScroll.onClickCapture}
        className="flex shrink-0 flex-row gap-1 overflow-x-auto border-b border-dq-line bg-dq-surface/45 px-2.5 py-2 sm:w-[176px] sm:flex-col sm:overflow-visible sm:border-b-0 sm:border-r sm:py-4"
      >
        <div className="hidden px-2.5 pb-2 text-[11.5px] font-semibold text-dq-secondary sm:block">
          {t('设置', 'Settings')}
        </div>
        {navItems.map((item) => {
          const Icon = item.icon
          const active = section === item.id
          return (
            <button
              key={item.id}
              type="button"
              onClick={() => setSection(item.id)}
              className={[
                'flex shrink-0 items-center gap-2 rounded-[8px] px-2.5 py-2 text-[13px] transition-colors cursor-pointer sm:w-full',
                active
                  ? 'bg-dq-soft font-semibold text-dq-accent'
                  : 'text-dq-ink hover:bg-dq-hover',
              ].join(' ')}
            >
              <Icon className={`h-4 w-4 shrink-0 ${active ? 'text-dq-accent' : 'text-dq-secondary'}`} />
              <span className="min-w-0 flex-1 truncate text-left">{item.label}</span>
              {typeof item.badge === 'number' && item.badge > 0 && (
                <span className="dq-tabular shrink-0 rounded-full bg-[color-mix(in_srgb,var(--dq-accent)_14%,transparent)] px-[6px] py-[2px] text-[10.5px] font-semibold leading-none text-dq-accent">
                  {item.badge}
                </span>
              )}
            </button>
          )
        })}
      </aside>

      {/* Right Settings Content */}
      <div className="min-w-0 flex-1 overflow-y-auto">
        <div className="max-w-[680px] space-y-[18px] px-[24px] py-[18px]">
          <PageHeader title={currentTitle} />

          {section === 'general' && (
            <>
              <DQCard className="divide-y divide-dq-line text-[13px]">
                <div className="flex flex-wrap items-center justify-between gap-2 p-[18px]">
                  <div className="flex items-center gap-2.5 text-dq-ink">
                    <Languages className="h-4 w-4 text-dq-secondary" />
                    <span>{t('语言', 'Language')}</span>
                  </div>
                  <select
                    aria-label={t('语言', 'Language')}
                    className="rounded-md border border-dq-line bg-dq-surface px-2.5 py-1 text-[12px] text-dq-ink outline-none focus:border-dq-accent"
                    value={language}
                    onChange={(e) => {
                      const v = e.target.value as AppLanguage
                      void setLanguage(v)
                      showToast(v === 'en' ? 'Switched to English' : '已切换为简体中文')
                    }}
                  >
                    <option value="zh">简体中文</option>
                    <option value="en">English</option>
                  </select>
                </div>

                <div className="flex flex-wrap items-center justify-between gap-2 p-[18px]">
                  <div className="flex items-center gap-2.5 text-dq-ink">
                    <Palette className="h-4 w-4 text-dq-secondary" />
                    <span>{t('外观模式', 'Appearance')}</span>
                  </div>
                  <DQSegmented<AppearanceMode>
                    value={appearance}
                    onChange={(v) => void setAppearance(v)}
                    options={[
                      { value: 'light', title: t('浅色', 'Light') },
                      { value: 'dark', title: t('深色', 'Dark') },
                      { value: 'system', title: t('跟随系统', 'System') },
                    ]}
                  />
                </div>

                <BackupAndSyncPanel />
              </DQCard>

              <DQCard className="divide-y divide-dq-line text-[13px]">
                <div className="space-y-3 p-[18px]">
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <div className="flex items-center gap-2">
                      <span className="font-semibold">Way2Offer Web v{version}</span>
                      {hasUpdate && updateInfo && (
                        <span className="dq-tabular rounded-full bg-dq-soft px-2 py-0.5 text-[11px] font-semibold text-dq-accent">
                          v{updateInfo.latestVersion}
                        </span>
                      )}
                    </div>
                    <span className="flex items-center gap-1.5 text-dq-secondary">
                      <ShieldCheck className="h-4 w-4" />
                      {authRequired ? t('已启用口令', 'Password enabled') : t('未设置口令', 'No password')}
                    </span>
                  </div>
                  <div className="flex flex-wrap gap-2">
                    <DQButton
                      disabled={checkingUpdate}
                      icon={<RefreshCw className={`h-3.5 w-3.5 ${checkingUpdate ? 'animate-spin' : ''}`} />}
                      onClick={() => void checkForUpdates(true)}
                    >
                      {checkingUpdate ? t('检查中…', 'Checking…') : t('检查更新', 'Check updates')}
                    </DQButton>
                    {hasUpdate && (
                      <DQButton onClick={openUpdateModal}>{t('查看更新', 'View update')}</DQButton>
                    )}
                    {updateBadge > 0 && (
                      <DQButton onClick={ignoreCurrentUpdate}>{t('忽略此版本', 'Ignore')}</DQButton>
                    )}
                    <PWAInstallAction variant="button" />
                  </div>
                </div>
                <div className="flex items-center justify-between gap-2 px-[18px] py-3.5">
                  <span className="text-dq-ink">{t('新版本弹窗提醒', 'Update pop-up')}</span>
                  <DQSwitch
                    ariaLabel={t('新版本弹窗提醒', 'Update pop-up')}
                    checked={!suppressPopup}
                    onChange={(v) => setSuppressPopup(!v)}
                  />
                </div>
              </DQCard>
            </>
          )}

          {section === 'library' && (
            <>
              <DQCard className="divide-y divide-dq-line text-[13px]">
                <div className="flex items-center justify-between gap-2 p-[18px]">
                  <div className="flex items-center gap-2.5 text-dq-ink">
                    <Bookmark className="h-4 w-4 text-dq-secondary" />
                    <span>{t('默认进入背诵题库', 'Open memorization bank by default')}</span>
                  </div>
                  <DQSwitch
                    ariaLabel={t('默认进入背诵题库', 'Open memorization bank by default')}
                    checked={defaultLibraryMemorization}
                    onChange={(v) => {
                      void setDefaultLibraryMemorization(v)
                      useLibraryStore.getState().setScope(v ? { kind: 'memorization' } : { kind: 'all' })
                      showToast(
                        v
                          ? t('已设为默认进入背诵题库', 'Defaulting library to memorization bank')
                          : t('已恢复默认进入全部题目', 'Defaulting library to all questions'),
                      )
                    }}
                  />
                </div>
              </DQCard>

              <ObsidianPanel />
            </>
          )}

          {section === 'interview' && <AISettingsPanel />}

          {section === 'sync' && <MultiDeviceSyncPanel />}
        </div>
      </div>
    </div>
  )
}
