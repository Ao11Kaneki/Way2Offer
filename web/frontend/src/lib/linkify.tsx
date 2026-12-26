import { Fragment } from 'react'

const URL_RE = /(https?:\/\/[^\s<>"'`)\]}]+)/g

export function LinkifiedText({ text, className }: { text: string; className?: string }) {
  const parts = text.split(URL_RE)
  return (
    <span className={className}>
      {parts.map((part, i) =>
        i % 2 === 1 ? (
          <a
            key={i}
            href={part}
            target="_blank"
            rel="noopener noreferrer"
            onClick={(e) => e.stopPropagation()}
            className="text-dq-accent underline decoration-dq-accent/45 underline-offset-2 hover:decoration-dq-accent break-all"
          >
            {part}
          </a>
        ) : (
          <Fragment key={i}>{part}</Fragment>
        ),
      )}
    </span>
  )
}
