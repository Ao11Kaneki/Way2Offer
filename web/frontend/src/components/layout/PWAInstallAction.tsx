import { useState } from 'react'
import { MonitorDown } from 'lucide-react'
import { DQButton, DQDialog } from '@/components/dq'
import { usePWAInstall } from '@/lib/usePWAInstall'
import { useAppStore, useT } from '@/stores/useAppStore'

export function PWAInstallAction({ variant = 'button' }: { variant?: 'sidebar' | 'button' }) {
  const { isStandalone, triggerInstall } = usePWAInstall()
  const showToast = useAppStore((s) => s.showToast)
  const t = useT()
  const [guideOpen, setGuideOpen] = useState(false)

  if (isStandalone) return null

  const handleClick = async () => {
    const outcome = await triggerInstall()
    if (outcome === 'accepted') {
      showToast(t('已安装为独立桌面应用，以后可从桌面/程序坞一键打开', 'Installed as desktop app'), 'success')
    } else if (outcome === 'manual') {
      setGuideOpen(true)
    }
  }

  return (
    <>
      {variant === 'sidebar' ? (
        <div className="px-[10px]">
          <button
            type="button"
            onClick={() => void handleClick()}
            title={t('将 Way2Offer 安装到桌面或程序坞，像原生 App 一样一键打开', 'Install Way2Offer as a standalone desktop app')}
            className="flex w-full items-center gap-[10px] rounded-[8px] px-[11px] py-[7px] text-[13px] leading-[1.3] text-dq-ink transition-colors duration-120 ease-out hover:bg-dq-hover cursor-pointer"
          >
            <span className="flex w-[19px] shrink-0 items-center justify-center text-dq-accent">
              <MonitorDown className="h-[17px] w-[17px] stroke-[1.7]" />
            </span>
            <span className="min-w-0 flex-1 truncate text-left">
              {t('安装到桌面', 'Install App')}
            </span>
          </button>
        </div>
      ) : (
        <DQButton
          icon={<MonitorDown className="h-3.5 w-3.5 text-dq-accent" />}
          onClick={() => void handleClick()}
        >
          {t('安装为桌面应用', 'Install Desktop App')}
        </DQButton>
      )}

      <DQDialog
        open={guideOpen}
        title={t('将 Way2Offer 安装为独立桌面应用（PWA）', 'Install Way2Offer as Desktop App (PWA)')}
        onClose={() => setGuideOpen(false)}
        width={460}
        footer={
          <DQButton prominent onClick={() => setGuideOpen(false)}>
            {t('知道了', 'Got it')}
          </DQButton>
        }
      >
        <div className="space-y-3 text-[12.5px] leading-relaxed text-dq-ink">
          <div className="space-y-2 rounded-[10px] border border-dq-line bg-dq-canvas p-3">
            <div>
              <span className="font-semibold text-dq-accent">Chrome / Edge（macOS · Windows · Linux）</span>
              <div className="text-[12px] text-dq-secondary">
                {t(
                  '点击浏览器地址栏最右侧的「安装 Way2Offer」图标，或右上角菜单 →「保存并分享 / 应用」→「安装 Way2Offer」。',
                  'Click the Install icon on the right side of the address bar, or browser menu → Install Way2Offer.',
                )}
              </div>
            </div>
            <div className="border-t border-dq-line pt-2">
              <span className="font-semibold text-dq-accent">Safari（macOS）</span>
              <div className="text-[12px] text-dq-secondary">
                {t('顶部菜单栏点击「文件」→「添加到程序坞…」。', 'Menu bar → File → Add to Dock…')}
              </div>
            </div>
            <div className="border-t border-dq-line pt-2">
              <span className="font-semibold text-dq-accent">{t('手机 / 平板（iOS / Android）', 'Mobile (iOS / Android)')}</span>
              <div className="text-[12px] text-dq-secondary">
                {t('浏览器底部点击「分享 / 菜单」→「添加到主屏幕」。', 'Tap Share / Menu → Add to Home Screen.')}
              </div>
            </div>
          </div>
        </div>
      </DQDialog>
    </>
  )
}
