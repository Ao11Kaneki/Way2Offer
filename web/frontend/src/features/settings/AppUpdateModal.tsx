import { useEffect, useState } from 'react'
import { ArrowUpRight, Check, Copy } from 'lucide-react'
import { DQButton, DQDialog } from '@/components/dq'
import { LinkifiedText } from '@/lib/linkify'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useInterviewStore } from '@/stores/useInterviewStore'
import { useQuotaStore } from '@/stores/useQuotaStore'
import { useUpdateStore } from '@/stores/useUpdateStore'

const WEB_UPDATE_CMD = 'git pull && cd web && docker compose up -d --build'

export function AppUpdateModal() {
  const t = useT()
  const showToast = useAppStore((s) => s.showToast)
  const appVersion = useAppStore((s) => s.version)
  const info = useUpdateStore((s) => s.info)
  const modalOpen = useUpdateStore((s) => s.modalOpen)
  const dismissedPopupVersion = useUpdateStore((s) => s.dismissedPopupVersion)
  const ignoredVersion = useUpdateStore((s) => s.ignoredVersion)
  const suppressPopup = useUpdateStore((s) => s.suppressPopup)
  const openModal = useUpdateStore((s) => s.openModal)
  const dismissPopup = useUpdateStore((s) => s.dismissPopup)
  const setSuppressPopup = useUpdateStore((s) => s.setSuppressPopup)
  const quotaSheet = useQuotaStore((s) => s.sheet)
  const activeInterview = useInterviewStore((s) => Boolean(s.activeBankSessionId || s.activeFreeSessionId))

  const [copied, setCopied] = useState(false)

  useEffect(() => {
    if (!info?.hasUpdate || modalOpen) return
    if (appVersion && info.currentVersion !== appVersion) return
    if (suppressPopup) return
    if (dismissedPopupVersion === info.latestVersion || ignoredVersion === info.latestVersion) return
    if (quotaSheet !== null || activeInterview) return
    openModal()
  }, [info, modalOpen, appVersion, suppressPopup, dismissedPopupVersion, ignoredVersion, quotaSheet, activeInterview, openModal])

  if (!info) return null

  const copyCommand = async () => {
    try {
      if (navigator.clipboard?.writeText) await navigator.clipboard.writeText(WEB_UPDATE_CMD)
      else throw new Error('unavailable')
    } catch {
      const ta = document.createElement('textarea')
      ta.value = WEB_UPDATE_CMD
      ta.style.position = 'fixed'
      ta.style.opacity = '0'
      document.body.appendChild(ta)
      ta.select()
      document.execCommand('copy')
      document.body.removeChild(ta)
    }
    setCopied(true)
    showToast(t('已复制升级命令', 'Update command copied'), 'success')
    window.setTimeout(() => setCopied(false), 1800)
  }

  return (
    <DQDialog
      open={modalOpen}
      title={t(`发现新版本 v${info.latestVersion}`, `New Version v${info.latestVersion}`)}
      onClose={dismissPopup}
      width={460}
      footer={
        <>
          <DQButton onClick={dismissPopup}>{t('稍后', 'Later')}</DQButton>
          <DQButton
            icon={copied ? <Check className="h-3.5 w-3.5" /> : <Copy className="h-3.5 w-3.5" />}
            onClick={() => void copyCommand()}
          >
            {copied ? t('已复制命令', 'Copied') : t('复制升级命令', 'Copy command')}
          </DQButton>
          <DQButton
            prominent
            icon={<ArrowUpRight className="h-3.5 w-3.5" />}
            onClick={() => {
              window.open(info.releaseUrl, '_blank', 'noopener,noreferrer')
              dismissPopup()
            }}
          >
            {t('前往下载', 'Download')}
          </DQButton>
        </>
      }
    >
      <div className="space-y-3">
        <div className="dq-tabular inline-flex items-center gap-1.5 rounded-full bg-dq-soft px-2.5 py-1 text-[12px] font-medium text-dq-accent">
          <span>v{info.currentVersion}</span>
          <span>→</span>
          <span>v{info.latestVersion}</span>
        </div>

        {info.releaseNotes && (
          <div className="max-h-[240px] overflow-y-auto rounded-[10px] border border-dq-line bg-dq-canvas p-3 text-[12.5px] leading-[1.6] text-dq-ink whitespace-pre-wrap break-words">
            <LinkifiedText text={info.releaseNotes} />
          </div>
        )}

        <label className="inline-flex cursor-pointer items-center gap-2 text-[12.5px] text-dq-secondary select-none">
          <input
            type="checkbox"
            checked={suppressPopup}
            onChange={(e) => setSuppressPopup(e.target.checked)}
            className="accent-dq-accent"
          />
          <span>{t('不再自动弹窗', "Don't pop up automatically")}</span>
        </label>
      </div>
    </DQDialog>
  )
}
