import type { ReactNode } from 'react'

function navigationIcon(paths: ReactNode) {
  return function Icon({ className }: { className?: string }) {
    return (
      <svg viewBox="0 0 24 24" className={className} fill="none" stroke="currentColor"
        strokeWidth="1.65" strokeLinejoin="round" strokeLinecap="round" aria-hidden="true">
        {paths}
      </svg>
    )
  }
}

export const BooksIcon = navigationIcon(
  <>
    <rect x="1.5" y="4.5" width="4.5" height="17" rx="1.2" />
    <rect x="7.5" y="2" width="4.5" height="19.5" rx="1.2" />
    <rect x="13.5" y="4.5" width="4.5" height="17.5" rx="1.2" transform="rotate(-15 13.5 4.5)" />
  </>,
)

export const PersonalInterviewIcon = navigationIcon(
  <>
    <rect x="1.5" y="4" width="21" height="16" rx="2.6" />
    <circle cx="8" cy="10" r="2.4" fill="currentColor" stroke="none" />
    <path d="M4 17a4 4 0 0 1 8 0Z" fill="currentColor" stroke="none" />
    <path d="M14 9h5m-5 3h5m-5 3h3" />
  </>,
)

export const NoteIcon = navigationIcon(
  <>
    <rect x="2.5" y="3" width="19" height="18" rx="3" />
    <path d="M3 8h18M7 12h10M7 16h6" />
  </>,
)

export const CollapseIcon = navigationIcon(
  <path d="M3 3l7 7M4 10h6V4m11 17-7-7m6 0h-6v6" />,
)
