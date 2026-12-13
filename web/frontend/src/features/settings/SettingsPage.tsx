import { Globe, Palette, ShieldCheck } from 'lucide-react'
import { DQCard, DQSegmented, PageHeader } from '@/components/dq'
import { useAppStore, useT } from '@/stores/useAppStore'
import type { AppearanceMode, AppLanguage } from '@/lib/api'
import { AISettingsPanel } from './AISettingsPanel'
import { BackupAndSyncPanel } from './BackupAndSyncPanel'

export function SettingsPage() {
  const language = useAppStore((s) => s.language)
  const appearance = useAppStore((s) => s.appearance)
  const setLanguage = useAppStore((s) => s.setLanguage)
  const setAppearance = useAppStore((s) => s.setAppearance)
  const authRequired = useAppStore((s) => s.authRequired)
  const obsidianConfigured = useAppStore((s) => s.obsidianConfigured)
  const showToast = useAppStore((s) => s.showToast)
  const t = useT()

  return (
    <div className="h-full overflow-y-auto bg-dq-canvas">
      <div className="max-w-[664px] space-y-[22px] px-[22px] py-[16px]">
        <PageHeader
          title={t('设置', 'Settings')}
          subtitle={t('通用、外观、AI 模型服务商与自部署状态', 'General, appearance, AI providers and server status')}
        />

        <AISettingsPanel />

        <BackupAndSyncPanel />

        <DQCard className="divide-y divide-dq-line text-[13px]">
          <div className="flex items-center justify-between gap-4 p-[18px]">
            <div className="flex items-center gap-2.5 text-dq-ink">
              <Globe className="h-4 w-4 text-dq-secondary" />
              <span>{t('语言', 'Language')}</span>
            </div>
            <DQSegmented<AppLanguage>
              value={language}
              onChange={(v) => {
                void setLanguage(v)
                showToast(v === 'en' ? 'Switched to English' : '已切换为简体中文')
              }}
              options={[
                { value: 'zh', title: '简体中文' },
                { value: 'en', title: 'English' },
              ]}
            />
          </div>

          <div className="flex items-center justify-between gap-4 p-[18px]">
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

          <div className="flex items-center justify-between gap-4 p-[18px]">
            <div className="flex items-center gap-2.5 text-dq-ink">
              <ShieldCheck className="h-4 w-4 text-dq-secondary" />
              <div>
                <div>{t('部署安全状态', 'Deployment Security')}</div>
                <div className="text-[11px] text-dq-secondary">
                  {authRequired
                    ? t('已启用 WAY2OFFER_ACCESS_TOKEN 单密码保护', 'Protected by WAY2OFFER_ACCESS_TOKEN')
                    : t('免密私人本地/内网模式（未设置访问口令）', 'Open local/private mode (no access token set)')}
                  {' · '}
                  {obsidianConfigured
                    ? t('Obsidian 卷已挂载', 'Obsidian volume mounted')
                    : t('Obsidian 卷未挂载', 'No Obsidian volume')}
                </div>
              </div>
            </div>
          </div>
        </DQCard>
      </div>
    </div>
  )
}
