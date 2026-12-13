interface DQSwitchProps {
  checked: boolean
  onChange: (checked: boolean) => void
  disabled?: boolean
  ariaLabel?: string
}

export function DQSwitch({ checked, onChange, disabled = false, ariaLabel }: DQSwitchProps) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={ariaLabel}
      disabled={disabled}
      onClick={() => onChange(!checked)}
      className={[
        'relative inline-flex h-[18px] w-[32px] shrink-0 items-center rounded-full transition-colors duration-150 ease-out cursor-pointer disabled:opacity-45 disabled:cursor-not-allowed',
        checked ? 'bg-dq-accent-fill' : 'bg-dq-line',
      ].join(' ')}
    >
      <span
        className={[
          'inline-block h-[14px] w-[14px] rounded-full bg-white shadow-sm transition-transform duration-150 ease-out',
          checked ? 'translate-x-[16px]' : 'translate-x-[2px]',
        ].join(' ')}
      />
    </button>
  )
}
