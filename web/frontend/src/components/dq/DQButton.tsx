import type { ButtonHTMLAttributes, ReactNode } from 'react'
import { Check } from 'lucide-react'

interface DQButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  prominent?: boolean
  destructive?: boolean
  icon?: ReactNode
}

export function DQButton({
  prominent = false,
  destructive = false,
  icon,
  children,
  className = '',
  disabled,
  type = 'button',
  ...rest
}: DQButtonProps) {
  const base =
    'inline-flex shrink-0 items-center justify-center gap-1.5 whitespace-nowrap rounded-[8px] px-[12px] py-[6px] text-[13px] font-medium leading-[1.25] select-none cursor-pointer transition-all duration-120 ease-out active:scale-[0.97] active:opacity-85 disabled:opacity-45 disabled:cursor-not-allowed disabled:active:scale-100'

  const variant = prominent
    ? destructive
      ? 'bg-dq-danger text-white border border-transparent shadow-[0_1px_4px_color-mix(in_srgb,var(--dq-danger)_28%,transparent)] hover:opacity-90'
      : 'bg-dq-accent-fill text-white border border-transparent shadow-[0_1px_4px_color-mix(in_srgb,var(--dq-accent-fill)_25%,transparent)] hover:opacity-90'
    : destructive
      ? 'bg-dq-surface text-dq-danger border border-dq-line shadow-[var(--dq-card-shadow)] hover:bg-dq-hover'
      : 'bg-dq-surface text-dq-ink border border-dq-line shadow-[var(--dq-card-shadow)] hover:bg-dq-hover'

  return (
    <button type={type} disabled={disabled} className={`${base} ${variant} ${className}`} {...rest}>
      {icon}
      {children}
    </button>
  )
}

interface DQIconButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  active?: boolean
}

export function DQIconButton({
  active = false,
  children,
  className = '',
  disabled,
  type = 'button',
  ...rest
}: DQIconButtonProps) {
  return (
    <button
      type={type}
      disabled={disabled}
      className={[
        'inline-flex shrink-0 items-center justify-center gap-1.5 whitespace-nowrap rounded-[6px] px-[7px] py-[4px] text-[12px] font-medium select-none cursor-pointer transition-colors duration-120 ease-out active:opacity-70 disabled:opacity-40 disabled:cursor-not-allowed',
        active
          ? 'bg-dq-soft text-dq-accent'
          : 'bg-transparent text-dq-secondary hover:bg-dq-hover hover:text-dq-ink',
        className,
      ].join(' ')}
      {...rest}
    >
      {children}
    </button>
  )
}

interface ChoiceButtonProps {
  title: string
  icon: ReactNode
  selected: boolean
  onClick: () => void
}

export function ChoiceButton({ title, icon, selected, onClick }: ChoiceButtonProps) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-pressed={selected}
      className={[
        'flex w-full items-center gap-2 rounded-[10px] p-[10px] text-[13px] font-medium cursor-pointer transition-all duration-120 ease-out border',
        selected
          ? 'bg-dq-soft text-dq-accent border-[color-mix(in_srgb,var(--dq-accent)_35%,transparent)]'
          : 'bg-dq-surface text-dq-secondary border-dq-line hover:bg-dq-hover hover:text-dq-ink',
      ].join(' ')}
    >
      {icon}
      <span className="truncate">{title}</span>
      <span className="flex-1" />
      {selected && <Check className="h-3 w-3 shrink-0 stroke-[2.5]" />}
    </button>
  )
}
