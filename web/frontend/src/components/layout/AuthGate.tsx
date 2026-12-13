import { useState, type FormEvent } from 'react'
import { Lock } from 'lucide-react'
import { BrandIcon, DQButton, DQCard, DQInput, FieldError } from '@/components/dq'
import { useAppStore, useT } from '@/stores/useAppStore'

export function AuthGate() {
  const unlock = useAppStore((s) => s.unlock)
  const t = useT()
  const [token, setToken] = useState('')
  const [submitting, setSubmitting] = useState(false)
  const [error, setError] = useState<string | null>(null)

  const handleSubmit = async (e: FormEvent) => {
    e.preventDefault()
    if (!token.trim()) return
    setSubmitting(true)
    setError(null)
    try {
      await unlock(token)
    } catch {
      setError(t('访问口令不正确，请重试。', 'Invalid access token, please try again.'))
    } finally {
      setSubmitting(false)
    }
  }

  return (
    <div className="flex h-full w-full items-center justify-center bg-dq-canvas p-6">
      <DQCard className="w-full max-w-[360px] p-6">
        <div className="mb-5 flex flex-col items-center gap-2">
          <BrandIcon size={64} />
          <h1 className="text-[18px] font-semibold tracking-[-0.4px] text-dq-ink">Way2Offer</h1>
          <p className="text-center text-[12px] text-dq-secondary">
            {t('当前实例已启用访问口令保护', 'This instance is protected by an access token')}
          </p>
        </div>
        <form onSubmit={handleSubmit} className="space-y-3">
          <DQInput
            type="password"
            autoFocus
            value={token}
            onChange={(e) => setToken(e.target.value)}
            placeholder={t('输入 WAY2OFFER_ACCESS_TOKEN', 'Enter WAY2OFFER_ACCESS_TOKEN')}
          />
          {error && <FieldError message={error} />}
          <DQButton
            type="submit"
            prominent
            disabled={submitting || !token.trim()}
            icon={<Lock className="h-3.5 w-3.5" />}
            className="w-full"
          >
            {submitting ? t('验证中…', 'Verifying…') : t('解锁进入', 'Unlock')}
          </DQButton>
        </form>
      </DQCard>
    </div>
  )
}
