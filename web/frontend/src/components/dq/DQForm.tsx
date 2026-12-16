import type { InputHTMLAttributes, ReactNode, TextareaHTMLAttributes } from 'react'
import { AlertCircle, Plus } from 'lucide-react'
import { DQButton } from './DQButton'

export function FieldLabel({ title, children }: { title?: string; children?: ReactNode }) {
  return <label className="mb-1 block text-[12px] font-medium text-dq-secondary">{title ?? children}</label>
}

export function FieldError({ message }: { message: string }) {
  return (
    <div className="flex items-start gap-1.5 text-[11px] text-dq-danger">
      <AlertCircle className="mt-[1px] h-3.5 w-3.5 shrink-0" />
      <span>{message}</span>
    </div>
  )
}

export function DQInput({ className = '', ...props }: InputHTMLAttributes<HTMLInputElement>) {
  return <input className={`dq-input ${className}`} {...props} />
}

export function DQTextarea({ className = '', ...props }: TextareaHTMLAttributes<HTMLTextAreaElement>) {
  return <textarea className={`dq-input resize-y ${className}`} {...props} />
}

export function FormHeading({ title }: { title: string }) {
  return (
    <h2 className="pb-1 text-[21px] font-semibold tracking-[-0.4px] text-dq-ink">
      {title}
    </h2>
  )
}

export function DQCard({
  children,
  radius = 12,
  className = '',
}: {
  children: ReactNode
  radius?: number
  className?: string
}) {
  return (
    <div
      className={`bg-dq-surface border border-dq-line shadow-[var(--dq-card-shadow)] ${className}`}
      style={{ borderRadius: radius }}
    >
      {children}
    </div>
  )
}

interface PageHeaderProps {
  title?: string
  heading?: ReactNode
  subtitle?: string
  trailing?: ReactNode
}

export function PageHeader({ title, heading, subtitle, trailing }: PageHeaderProps) {
  return (
    <div className="flex flex-wrap items-center justify-between gap-2.5">
      <div className="min-w-[120px] flex-1 space-y-[3px]">
        {heading ? (
          <div className="truncate text-[22px] font-semibold leading-[1.3] text-dq-ink">{heading}</div>
        ) : (
          <h1 className="truncate text-[22px] font-semibold leading-[1.3] text-dq-ink">
            {title}
          </h1>
        )}
        {subtitle && (
          <p className="dq-tabular text-[12px] leading-[1.4] text-dq-secondary">{subtitle}</p>
        )}
      </div>
      {trailing && <div className="shrink-0">{trailing}</div>}
    </div>
  )
}

interface EmptyStateProps {
  icon: ReactNode
  title: string
  subtitle?: string
  button?: string
  onAction?: () => void
}

export function EmptyState({ icon, title, subtitle, button, onAction }: EmptyStateProps) {
  return (
    <div className="flex w-full flex-col items-center justify-center gap-3 py-[52px] text-center">
      <div className="flex h-[56px] w-[56px] items-center justify-center rounded-[16px] bg-dq-soft text-dq-accent">
        {icon}
      </div>
      <div className="text-[16px] font-medium text-dq-ink">{title}</div>
      {subtitle && (
        <p className="max-w-[280px] text-[12px] text-dq-secondary">{subtitle}</p>
      )}
      {button && onAction && (
        <div className="pt-1.5">
          <DQButton prominent icon={<Plus className="h-3.5 w-3.5" />} onClick={onAction}>
            {button}
          </DQButton>
        </div>
      )}
    </div>
  )
}
