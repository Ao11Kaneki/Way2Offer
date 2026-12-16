import { Languages, Palette, ShieldCheck } from 'lucide-react'
import { DQCard, DQSegmented, PageHeader } from '@/components/dq'
import { useAppStore, useT } from '@/stores/useAppStore'
import { PWAInstallAction } from '@/components/layout/PWAInstallAction'
import type { AppearanceMode, AppLanguage } from '@/lib/api'
import { AISettingsPanel } from './AISettingsPanel'
import { ObsidianPanel } from './ObsidianPanel'
import { BackupAndSyncPanel } from './BackupAndSyncPanel'
import { MultiDeviceSyncPanel } from './MultiDeviceSyncPanel'

export function SettingsPage() {
  const language = useAppStore((s) => s.language)
  const appearance = useAppStore((s) => s.appearance)
  const setLanguage = useAppStore((s) => s.setLanguage)
  const setAppearance = useAppStore((s) => s.setAppearance)
  const authRequired = useAppStore((s) => s.authRequired)
  const version = useAppStore((s) => s.version)
  const showToast = useAppStore((s) => s.showToast)
  const t = useT()

  return (
    <div className="h-full overflow-y-auto bg-dq-canvas">
      <div className="max-w-[620px] space-y-[22px] px-[22px] py-[16px]">
        <PageHeader title={t('设置', 'Settings')} />

        <DQCard className="divide-y divide-dq-line text-[13px]">
          <div className="flex flex-wrap items-center justify-between gap-2 p-[18px]">
            <div className="flex items-center gap-2.5 text-dq-ink">
              <Languages className="h-4 w-4 text-dq-secondary" />
              <span>{t('语言', 'Language')}</span>
            </div>
            <select
              aria-label={t('语言', 'Language')}
              className="rounded-md border border-dq-line bg-dq-hover px-2 py-1 text-[12px]"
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

        <MultiDeviceSyncPanel />

        <ObsidianPanel />
        <AISettingsPanel />

        <DQCard className="space-y-3 p-[18px] text-[13px]">
          <div className="flex items-center justify-between gap-2">
            <span className="font-semibold">Way2Offer Web {version}</span>
            <span className="flex items-center gap-1.5 text-dq-secondary">
              <ShieldCheck className="h-4 w-4" />
              {authRequired ? t('已启用口令', 'Password enabled') : t('未设置口令', 'No password')}
            </span>
          </div>
          <div className="flex flex-wrap gap-2">
            <PWAInstallAction variant="button" />
          </div>
        </DQCard>
      </div>
    </div>
  )
}
