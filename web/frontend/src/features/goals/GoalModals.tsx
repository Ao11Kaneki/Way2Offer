import { useEffect, useRef, useState } from 'react'
import { Calendar, CheckCircle2, Code2, Eye, Pencil, Play, Plus, RotateCcw, Trash2 } from 'lucide-react'
import { DQButton, DQDialog, DQIconButton, DQInput, FieldError, FieldLabel } from '@/components/dq'
import { MarkdownRenderer } from '@/features/library/MarkdownRenderer'
import { handleMarkdownTabKey, insertCodeFenceAtCursor } from '@/lib/markdownEditorUtils'
import { quotaApi } from '@/lib/quotaApi'
import { appleTimeToDate, formatAppleDate, formatLocalDayKey } from '@/lib/quotaTypes'
import { useAppStore, useT } from '@/stores/useAppStore'
import { useQuotaStore } from '@/stores/useQuotaStore'

export function GoalAndCategoryModals() {
  const sheet = useQuotaStore((s) => s.sheet)
  const setSheet = useQuotaStore((s) => s.setSheet)
  const workspace = useQuotaStore((s) => s.workspace)
  const run = useQuotaStore((s) => s.run)
  const language = useAppStore((s) => s.language)
  const setRoute = useAppStore((s) => s.setRoute)
  const t = useT()

  const [title, setTitle] = useState('')
  const [noteInput, setNoteInput] = useState('')
  const [notePreview, setNotePreview] = useState(false)
  const noteTextareaRef = useRef<HTMLTextAreaElement>(null)
  const [phaseName, setPhaseName] = useState('')
  const [phaseNote, setPhaseNote] = useState('')
  const [confirmDeleteId, setConfirmDeleteId] = useState<string | null>(null)
  const [err, setErr] = useState<string | null>(null)
  const [submitting, setSubmitting] = useState(false)
  const submittingRef = useRef(false)
  const initKeyRef = useRef<string | null>(null)

  const sheetKey =
    sheet?.kind === 'newGoal' || sheet?.kind === 'newCategory' || sheet?.kind === 'managePhases'
      ? sheet.kind
      : sheet?.kind === 'editGoal' || sheet?.kind === 'goalJournal'
        ? `${sheet.kind}:${sheet.goalId}`
        : sheet?.kind === 'renameCategory'
          ? `renameCategory:${sheet.categoryId}`
          : null

  useEffect(() => {
    if (!sheetKey || !sheet) {
      initKeyRef.current = null
      submittingRef.current = false
      setSubmitting(false)
      return
    }
    if (initKeyRef.current === sheetKey) return
    if (sheet.kind === 'editGoal' && !workspace) return
    if (sheet.kind === 'renameCategory' && !workspace) return
    initKeyRef.current = sheetKey
    setErr(null)
    setConfirmDeleteId(null)
    setNoteInput('')
    setPhaseName('')
    setPhaseNote('')
    if (sheet.kind === 'newGoal' || sheet.kind === 'newCategory') {
      setTitle('')
    } else if (sheet.kind === 'editGoal') {
      setTitle(workspace?.goals.find((g) => g.id === sheet.goalId)?.title ?? '')
    } else if (sheet.kind === 'renameCategory') {
      setTitle(workspace?.categories.find((c) => c.id === sheet.categoryId)?.name ?? '')
    }
  }, [sheetKey, sheet, workspace])

  const goalForJournal =
    sheet?.kind === 'goalJournal' ? workspace?.goals.find((g) => g.id === sheet.goalId) ?? null : null

  const submitGoal = async () => {
    if (submittingRef.current) return
    if (!title.trim()) {
      setErr(t('请输入目标名称', 'Please enter a goal title'))
      return
    }
    submittingRef.current = true
    setSubmitting(true)
    try {
      const ok =
        sheet?.kind === 'editGoal'
          ? await run(() => quotaApi.renameGoal(sheet.goalId, title))
          : await run(() => quotaApi.addGoal(title), t('已创建并切换到新目标', 'Goal created'))
      if (ok) {
        setSheet(null)
        if (sheet?.kind === 'newGoal') setRoute({ kind: 'workspace' })
      }
    } finally {
      submittingRef.current = false
      setSubmitting(false)
    }
  }

  const submitCategory = async () => {
    if (submittingRef.current) return
    if (!title.trim()) {
      setErr(t('请输入集合名称', 'Please enter a collection name'))
      return
    }
    submittingRef.current = true
    setSubmitting(true)
    try {
      const ok =
        sheet?.kind === 'renameCategory'
          ? await run(() => quotaApi.renameCategory(sheet.categoryId, title))
          : await run(() => quotaApi.addCategory(title))
      if (ok) setSheet(null)
    } finally {
      submittingRef.current = false
      setSubmitting(false)
    }
  }

  return (
    <>
      <DQDialog
        open={sheet?.kind === 'newGoal' || sheet?.kind === 'editGoal'}
        title={sheet?.kind === 'editGoal' ? t('编辑目标', 'Edit goal') : t('新建目标', 'New goal')}
        onClose={() => setSheet(null)}
        width={380}
        footer={
          <>
            <DQButton onClick={() => setSheet(null)}>{t('取消', 'Cancel')}</DQButton>
            <DQButton prominent disabled={submitting} onClick={() => void submitGoal()}>
              {sheet?.kind === 'editGoal' ? t('保存', 'Save') : t('创建', 'Create')}
            </DQButton>
          </>
        }
      >
        <div className="space-y-2.5">
          <FieldLabel title={t('目标名称', 'Goal title')} />
          <DQInput
            autoFocus
            value={title}
            onChange={(e) => {
              setTitle(e.target.value)
              if (err) setErr(null)
            }}
            onKeyDown={(e) => {
              if (e.key === 'Enter' && !e.nativeEvent.isComposing) void submitGoal()
            }}
            placeholder={t('例如：后端 / AI Agent 求职', 'e.g. Backend / AI Agent Prep')}
          />
          {err && <FieldError message={err} />}
        </div>
      </DQDialog>

      <DQDialog
        open={sheet?.kind === 'newCategory' || sheet?.kind === 'renameCategory'}
        title={sheet?.kind === 'renameCategory' ? t('重命名集合', 'Rename collection') : t('新建集合', 'New collection')}
        onClose={() => setSheet(null)}
        width={340}
        footer={
          <>
            <DQButton onClick={() => setSheet(null)}>{t('取消', 'Cancel')}</DQButton>
            <DQButton prominent disabled={submitting} onClick={() => void submitCategory()}>
              {sheet?.kind === 'renameCategory' ? t('保存', 'Save') : t('创建', 'Create')}
            </DQButton>
          </>
        }
      >
        <div className="space-y-2.5">
          <FieldLabel title={t('集合名称', 'Collection name')} />
          <DQInput
            autoFocus
            value={title}
            onChange={(e) => {
              setTitle(e.target.value)
              if (err) setErr(null)
            }}
            onKeyDown={(e) => {
              if (e.key === 'Enter' && !e.nativeEvent.isComposing) void submitCategory()
            }}
            placeholder={t('例如：算法、八股、项目', 'e.g. Algorithms, Fundamentals')}
          />
          {err && <FieldError message={err} />}
        </div>
      </DQDialog>

      <DQDialog
        open={goalForJournal !== null}
        title={t(`目标日志 · ${goalForJournal?.title ?? ''}`, `Goal Journal · ${goalForJournal?.title ?? ''}`)}
        onClose={() => setSheet(null)}
        width={480}
      >
        {goalForJournal && (
          <div className="space-y-4">
            <div className="flex items-center justify-between gap-2">
              <DQButton
                icon={<Calendar className="h-3.5 w-3.5" />}
                onClick={() =>
                  setSheet({
                    kind: 'learningRecords',
                    goalId: goalForJournal.id,
                    anchorDay: goalForJournal.completedAt
                      ? formatLocalDayKey(appleTimeToDate(goalForJournal.completedAt))
                      : workspace?.currentDayKey,
                    selectedDay: null,
                  })
                }
              >
                {t('学习记录', 'Learning records')}
              </DQButton>
              <span className="dq-tabular rounded-full bg-dq-soft px-3 py-1 text-[12px] font-medium text-dq-accent">
                {t(`已学习 ${goalForJournal.studiedDays} 天`, `${goalForJournal.studiedDays} study days`)}
              </span>
            </div>
            <div className="space-y-2">
              {notePreview ? (
                <div className="min-h-[80px] max-h-[180px] overflow-y-auto rounded-[9px] border border-dq-line bg-dq-surface px-3 py-2">
                  {noteInput.trim() ? (
                    <MarkdownRenderer markdown={noteInput} compact />
                  ) : (
                    <p className="text-[12.5px] text-dq-secondary/50">{t('暂无内容', 'Nothing to preview')}</p>
                  )}
                </div>
              ) : (
                <textarea
                  ref={noteTextareaRef}
                  rows={3}
                  value={noteInput}
                  onChange={(e) => setNoteInput(e.target.value)}
                  placeholder={t('支持 Markdown 与 ``` 代码块，记录阶段性进展或复盘… (⌘↩ 提交)', 'Supports Markdown & ``` code blocks… (⌘↩ to add)')}
                  className="dq-input resize-y text-[13px]"
                  onKeyDown={async (e) => {
                    if (handleMarkdownTabKey(e, noteInput, setNoteInput)) return
                    if ((e.metaKey || e.ctrlKey) && e.key === 'Enter' && noteInput.trim()) {
                      e.preventDefault()
                      const ok = await run(() => quotaApi.addGoalNote(goalForJournal.id, noteInput))
                      if (ok) {
                        setNoteInput('')
                        setNotePreview(false)
                      }
                    }
                  }}
                />
              )}
              <div className="flex items-center justify-between gap-2">
                <div className="flex items-center gap-1.5">
                  <DQButton
                    icon={<Code2 className="h-3.5 w-3.5" />}
                    className="!py-1 !text-[11.5px]"
                    onClick={() => {
                      if (notePreview) {
                        setNotePreview(false)
                        requestAnimationFrame(() => insertCodeFenceAtCursor(noteTextareaRef.current, noteInput, setNoteInput))
                      } else {
                        insertCodeFenceAtCursor(noteTextareaRef.current, noteInput, setNoteInput)
                      }
                    }}
                  >
                    {t('代码块', 'Code')}
                  </DQButton>
                  <DQButton
                    prominent={notePreview}
                    icon={notePreview ? <Pencil className="h-3.5 w-3.5" /> : <Eye className="h-3.5 w-3.5" />}
                    className="!py-1 !text-[11.5px]"
                    onClick={() => setNotePreview((v) => !v)}
                  >
                    {notePreview ? t('编辑', 'Edit') : t('预览', 'Preview')}
                  </DQButton>
                </div>
                <DQButton
                  prominent
                  disabled={!noteInput.trim()}
                  onClick={async () => {
                    const ok = await run(() => quotaApi.addGoalNote(goalForJournal.id, noteInput))
                    if (ok) {
                      setNoteInput('')
                      setNotePreview(false)
                    }
                  }}
                >
                  {t('添加记录', 'Add entry')}
                </DQButton>
              </div>
            </div>
            <div className="space-y-2">
              {[...goalForJournal.records].reverse().map((rec) => {
                const label =
                  rec.kind === 'created'
                    ? t('创建目标', 'Goal created')
                    : rec.kind === 'finished'
                      ? t('完成目标', 'Goal completed')
                      : rec.kind === 'phaseChanged'
                        ? t(`切换阶段：${rec.content}`, `Phase changed: ${rec.content}`)
                        : rec.kind === 'phaseEnded'
                          ? t(`结束阶段：${rec.content}`, `Phase ended: ${rec.content}`)
                          : rec.content
                return (
                  <div
                    key={rec.id}
                    className="flex items-start justify-between gap-2 rounded-[9px] border border-dq-line bg-dq-canvas/60 px-3 py-2"
                  >
                    <div className="min-w-0 flex-1 space-y-1">
                      <div className="break-words text-[12.5px] text-dq-ink">
                        <MarkdownRenderer markdown={label} compact />
                      </div>
                      <div className="dq-tabular text-[10.5px] text-dq-secondary">
                        {formatAppleDate(rec.date, language, true)}
                      </div>
                    </div>
                    {rec.kind === 'note' && (
                      confirmDeleteId === rec.id ? (
                        <div className="flex shrink-0 items-center gap-1">
                          <DQButton
                            destructive
                            className="!px-2 !py-0.5 !text-[11px]"
                            onClick={() => {
                              setConfirmDeleteId(null)
                              void run(() => quotaApi.deleteGoalNote(goalForJournal.id, rec.id))
                            }}
                          >
                            {t('确认', 'Delete')}
                          </DQButton>
                          <DQButton className="!px-2 !py-0.5 !text-[11px]" onClick={() => setConfirmDeleteId(null)}>
                            {t('取消', 'Cancel')}
                          </DQButton>
                        </div>
                      ) : (
                        <DQIconButton
                          onClick={() => setConfirmDeleteId(rec.id)}
                          title={t('删除记录', 'Delete note')}
                        >
                          <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
                        </DQIconButton>
                      )
                    )}
                  </div>
                )
              })}
            </div>
          </div>
        )}
      </DQDialog>

      <DQDialog
        open={sheet?.kind === 'managePhases'}
        title={t('目标状态（阶段管理）', 'Goal Phases')}
        onClose={() => setSheet(null)}
        width={460}
      >
        <div className="space-y-4">
          <div className="flex flex-col gap-2 rounded-[10px] border border-dq-line bg-dq-canvas/60 p-3 sm:flex-row sm:items-center">
            <DQInput
              value={phaseName}
              onChange={(e) => setPhaseName(e.target.value)}
              placeholder={t('新阶段名（如：秋招冲刺）', 'New phase name')}
              className="flex-1"
            />
            <DQInput
              value={phaseNote}
              onChange={(e) => setPhaseNote(e.target.value)}
              placeholder={t('简短备注', 'Short note')}
              className="flex-1"
            />
            <DQButton
              prominent
              className="shrink-0 whitespace-nowrap"
              disabled={!phaseName.trim()}
              icon={<Plus className="h-3.5 w-3.5" />}
              onClick={async () => {
                const ok = await run(() => quotaApi.addPhase(phaseName, phaseNote || null, true))
                if (ok) {
                  setPhaseName('')
                  setPhaseNote('')
                }
              }}
            >
              {t('添加', 'Add')}
            </DQButton>
          </div>

          <div className="space-y-2">
            {(workspace?.phases ?? []).map((p) => {
              const isActive = p.id === workspace?.activePhaseID && !p.endedAt
              const st = workspace?.phaseStats[p.id]
              return (
                <div
                  key={p.id}
                  className="flex items-center justify-between gap-2 rounded-[10px] border border-dq-line bg-dq-surface px-3 py-2.5"
                >
                  <div className="min-w-0">
                    <div className="flex items-center gap-1.5">
                      {isActive && <span className="h-2 w-2 rounded-full bg-dq-accent" />}
                      <span className="truncate text-[13px] font-semibold text-dq-ink">{p.name}</span>
                      {p.endedAt && (
                        <span className="rounded-full bg-dq-line/70 px-1.5 py-0.5 text-[10px] text-dq-secondary">
                          {t('已结束', 'Ended')}
                        </span>
                      )}
                    </div>
                    <div className="dq-tabular text-[11px] text-dq-secondary">
                      {p.note ? `${p.note} · ` : ''}
                      {t(`已学 ${st?.studiedDays ?? 0} 天 · 专属 ${st?.boundTaskCount ?? 0} 项`, `${st?.studiedDays ?? 0}d · ${st?.boundTaskCount ?? 0} tasks`)}
                    </div>
                  </div>
                  <div className="flex items-center gap-1 shrink-0">
                    {!isActive && !p.endedAt && (
                      <DQIconButton onClick={() => void run(() => quotaApi.activatePhase(p.id))} title={t('设为当前阶段', 'Activate')}>
                        <Play className="h-3.5 w-3.5 text-dq-accent" />
                      </DQIconButton>
                    )}
                    {!p.endedAt ? (
                      <DQIconButton onClick={() => void run(() => quotaApi.endPhase(p.id))} title={t('结束阶段', 'End phase')}>
                        <CheckCircle2 className="h-3.5 w-3.5 text-dq-secondary" />
                      </DQIconButton>
                    ) : (
                      <DQIconButton onClick={() => void run(() => quotaApi.reopenPhase(p.id, true))} title={t('重新开启', 'Reopen')}>
                        <RotateCcw className="h-3.5 w-3.5 text-dq-accent" />
                      </DQIconButton>
                    )}
                    {confirmDeleteId === p.id ? (
                      <div className="flex items-center gap-1">
                        <DQButton
                          destructive
                          className="!px-2 !py-0.5 !text-[11px]"
                          onClick={() => {
                            setConfirmDeleteId(null)
                            void run(() => quotaApi.deletePhase(p.id), t('已删除阶段状态', 'Phase deleted'))
                          }}
                        >
                          {t('确认删除', 'Confirm')}
                        </DQButton>
                        <DQButton className="!px-2 !py-0.5 !text-[11px]" onClick={() => setConfirmDeleteId(null)}>
                          {t('取消', 'Cancel')}
                        </DQButton>
                      </div>
                    ) : (
                      <DQIconButton onClick={() => setConfirmDeleteId(p.id)} title={t('删除阶段', 'Delete phase')}>
                        <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
                      </DQIconButton>
                    )}
                  </div>
                </div>
              )
            })}
            {(workspace?.phases ?? []).length === 0 && (
              <p className="py-4 text-center text-[12px] text-dq-secondary">
                {t('暂无阶段，添加第一个阶段来分组管理你的待办。', 'No phases yet. Add one above to organize tasks.')}
              </p>
            )}
          </div>
        </div>
      </DQDialog>
    </>
  )
}
