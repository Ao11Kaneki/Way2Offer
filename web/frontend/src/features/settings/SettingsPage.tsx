import { Globe, HardDrive, Palette, ShieldCheck } from 'lucide-react'
import { DQButton, DQCard, DQSegmented, PageHeader } from '@/components/dq'
import { useAppStore, useT } from '@/stores/useAppStore'
import type { AppearanceMode, AppLanguage } from '@/lib/api'
import { AISettingsPanel } from './AISettingsPanel'

export function SettingsPage() {
  const language = useAppStore((s) => s.language)
  const appearance = useAppStore((s) => s.appearance)
  const setLanguage = useAppStore((s) => s.setLanguage)
  const setAppearance = useAppStore((s) => s.setAppearance)
  const dataDir = useAppStore((s) => s.dataDir)
  const version = useAppStore((s) => s.version)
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

          <div className="space-y-3 p-[18px]">
            <div className="flex items-center justify-between gap-4">
              <div className="flex items-center gap-2.5 text-dq-ink">
                <HardDrive className="h-4 w-4 text-dq-secondary" />
                <span>{t('独立数据卷与统一备份', 'Standalone Data Volume & Backup')}</span>
              </div>
              <span className="dq-tabular rounded-full bg-dq-soft px-2.5 py-0.5 text-[11px] font-medium text-dq-accent">
                v{version || '0.1.0'}
              </span>
            </div>
            <p className="text-[11px] text-dq-secondary">
              {t(
                'Web 端独立运行于挂载数据卷中，后续步骤将接入 .w2obackup 统一备份导入导出与 Obsidian 导出。',
                'Web runs standalone on its mounted data volume. Unified .w2obackup import/export and Obsidian export arrive in upcoming steps.',
              )}
            </p>
            <div className="rounded-[8px] border border-dq-line bg-dq-canvas px-3 py-2 font-mono text-[11px] text-dq-secondary break-all">
              {dataDir || '/data'}
            </div>
            <div className="flex flex-wrap items-center gap-2 pt-0.5">
              <DQButton
                prominent
                onClick={() =>
                  showToast(t('Go 后端偏好持久化与 Toast 提示工作正常', 'Go backend persistence & Toast verified'))
                }
              >
                {t('测试通知提示', 'Test Toast')}
              </DQButton>
              <DQButton
                onClick={() =>
                  showToast(t('示例错误提示样式验证', 'Sample error toast verification'), 'failure')
                }
              >
                {t('测试错误提示', 'Test Error')}
              </DQButton>
            </div>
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
