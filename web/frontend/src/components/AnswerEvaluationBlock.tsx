export function AnswerEvaluationBlock({
  coveredPoints,
  missed,
  emptyPlaceholder,
}: {
  coveredPoints?: string[]
  missed?: string[]
  emptyPlaceholder?: string
}) {
  const covered = (coveredPoints ?? []).map((s) => s.trim()).filter(Boolean)
  const missedList = (missed ?? []).map((s) => s.trim()).filter(Boolean)

  if (covered.length === 0 && missedList.length === 0) {
    if (!emptyPlaceholder) return null
    return (
      <div className="flex items-baseline gap-1.5 text-[12px] text-dq-secondary">
        <span className="text-[11px] font-semibold">原回答解析</span>
        <span className="opacity-80">{emptyPlaceholder}</span>
      </div>
    )
  }

  return (
    <div className="space-y-2">
      {covered.length > 0 && (
        <div className="space-y-1">
          <div className="text-[11px] font-semibold text-dq-success">答到的点</div>
          <ul className="space-y-1">
            {covered.map((point, i) => (
              <li key={i} className="flex items-baseline gap-1.5 text-[12.5px] leading-[1.6] text-dq-ink">
                <span className="shrink-0 text-[11px] font-semibold text-dq-success">✓</span>
                <span>{point}</span>
              </li>
            ))}
          </ul>
        </div>
      )}
      {missedList.length > 0 && (
        <div className="space-y-1">
          <div className="text-[11px] font-semibold text-amber-600 dark:text-amber-400">答错与遗漏</div>
          <ul className="space-y-1">
            {missedList.map((point, i) => (
              <li key={i} className="flex items-baseline gap-1.5 text-[12.5px] leading-[1.6] text-dq-secondary">
                <span className="shrink-0 text-[12px] font-semibold text-amber-600 dark:text-amber-400">×</span>
                <span>{point}</span>
              </li>
            ))}
          </ul>
        </div>
      )}
    </div>
  )
}
