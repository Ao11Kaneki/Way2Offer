import { useMemo, useState } from 'react'
import { DQButton, DQDialog, DQInput } from '@/components/dq'
import { questionDisplayID, questionPersonalSeenCount, type BankQuestion } from '@/lib/libraryTypes'

export function PersonalQuestionLinkDialog({
  questions,
  rawQuestion,
  projectIds,
  experienceIds,
  initialSelectedIds,
  onSave,
  onClose,
}: {
  questions: BankQuestion[]
  rawQuestion: string
  projectIds: string[]
  experienceIds: string[]
  initialSelectedIds: string[]
  onSave: (ids: string[]) => void
  onClose: () => void
}) {
  const [search, setSearch] = useState('')
  const [selected, setSelected] = useState<string[]>(initialSelectedIds)
  const [showAllPool, setShowAllPool] = useState(false)

  const candidates = useMemo(() => {
    const pSet = new Set(projectIds)
    const eSet = new Set(experienceIds)
    const hasEntity = pSet.size > 0 || eSet.size > 0
    const base = questions.filter((q) => {
      if (q.status?.toLowerCase() === 'deprecated') return false
      if (showAllPool) return true
      if (!hasEntity) return q.section !== '项目' && q.section !== '实习/正职'
      if (q.section === '项目') return pSet.has(q.project_id ?? '')
      if (q.section === '实习/正职') return eSet.has(q.experience_id ?? '')
      return true
    })
    const needle = search.trim().toLowerCase()
    const filtered = needle
      ? base.filter((q) =>
          [q.id, questionDisplayID(q), q.title, q.topic ?? '', q.section]
            .join(' ')
            .toLowerCase()
            .includes(needle),
        )
      : base
    const rawLower = rawQuestion.trim().toLowerCase()
    const selectedSet = new Set(selected)
    return [...filtered].sort((a, b) => {
      const sa = selectedSet.has(a.id) ? 1 : 0
      const sb = selectedSet.has(b.id) ? 1 : 0
      if (sa !== sb) return sb - sa
      const ma = rawLower && a.title.toLowerCase().includes(rawLower.slice(0, 6)) ? 1 : 0
      const mb = rawLower && b.title.toLowerCase().includes(rawLower.slice(0, 6)) ? 1 : 0
      if (ma !== mb) return mb - ma
      const pa = questionPersonalSeenCount(a)
      const pb = questionPersonalSeenCount(b)
      if (pa !== pb) return pb - pa
      return a.id.localeCompare(b.id, undefined, { numeric: true })
    })
  }, [questions, projectIds, experienceIds, showAllPool, search, rawQuestion, selected])

  const toggle = (id: string) => {
    setSelected((prev) => (prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id]))
  }

  return (
    <DQDialog
      open
      title="关联知识库已有题目"
      onClose={onClose}
      width={580}
      canvasBody
      footer={
        <div className="flex w-full items-center gap-2">
          <DQButton onClick={() => setSelected([])}>清空关联（仅个人面经保留）</DQButton>
          <span className="flex-1" />
          <DQButton onClick={onClose}>取消</DQButton>
          <DQButton
            prominent
            onClick={() => {
              onSave(selected)
              onClose()
            }}
          >
            确认关联（{selected.length} 题）
          </DQButton>
        </div>
      }
    >
      <div className="space-y-3">
        <div className="text-[12.5px] font-medium text-dq-secondary line-clamp-2">{rawQuestion}</div>
        <div className="flex items-center gap-2">
          <DQInput
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="搜索题号、题干、主题…"
            autoFocus
          />
          <label className="flex shrink-0 cursor-pointer items-center gap-1.5 text-[12px] text-dq-secondary">
            <input
              type="checkbox"
              checked={showAllPool}
              onChange={(e) => setShowAllPool(e.target.checked)}
              className="accent-dq-accent"
            />
            显示全库
          </label>
        </div>
        <div className="max-h-[340px] space-y-1 overflow-y-auto rounded-[9px] border border-dq-line bg-dq-surface p-2">
          {candidates.length === 0 ? (
            <div className="py-8 text-center text-[12px] text-dq-secondary">
              当前范围暂无匹配题目，可勾选「显示全库」查找
            </div>
          ) : (
            candidates.slice(0, 120).map((q) => {
              const checked = selected.includes(q.id)
              return (
                <label
                  key={q.id}
                  className="flex cursor-pointer items-start gap-2 rounded-[7px] px-2 py-1.5 hover:bg-dq-hover"
                >
                  <input
                    type="checkbox"
                    checked={checked}
                    onChange={() => toggle(q.id)}
                    className="mt-0.5 accent-dq-accent"
                  />
                  <div className="min-w-0">
                    <div className="text-[11px] text-dq-secondary">
                      <span className="font-mono text-dq-accent">{questionDisplayID(q)}</span> · {q.section} ·{' '}
                      {q.topic || '未分类'}
                    </div>
                    <div className={`text-[12.5px] text-dq-ink ${checked ? 'font-semibold' : ''}`}>{q.title}</div>
                  </div>
                </label>
              )
            })
          )}
        </div>
      </div>
    </DQDialog>
  )
}
