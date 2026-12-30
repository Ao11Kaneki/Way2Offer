import { useEffect, useRef, useState } from 'react'
import { ArrowUpRight, Check, ChevronUp, ExternalLink, FileText, Filter, Pencil, Plus, Trash2, X } from 'lucide-react'
import { DQButton, DQIconButton, DQInput, DQTextarea, FieldLabel } from '@/components/dq'
import {
  jdDisplayTitle,
  type JobApplication,
  type JobApplicationTimelineEntry,
  type JobBoard,
  type JobDescription,
  type TimelineOutcome,
} from '@/lib/interviewTypes'
import { personalInterviewDate, personalInterviewTitle, type PersonalInterview } from '@/lib/libraryTypes'
import {
  FeishuDateTimePicker,
  FeishuLinkPill,
  FeishuMultiOptionCell,
  FeishuMultiOptionPills,
  FeishuOptionCell,
  FeishuOptionPill,
} from './JobBoardModals'
import {
  autoPassPrecedingTimelineNodes,
  deriveStatusIdFromTimeline,
  editableStatusOutcomeContext,
  extractJDPrefill,
  formatMultiValues,
  getColorMeta,
  inferStatusIdFromTimeline,
  normalizeExternalUrl,
  normalizeTimelineDate,
  parseMultiValues,
  resolveDefaultToken,
  resolveDisplayStatus,
  resolveEntryStatusOption,
  resolveMultiOptions,
  resolveOption,
  resolveOptionStage,
  resolveSheetId,
  resolveStatusOption,
  resolveTimelineColor,
  resolveTimelineEntryBadge,
  resolvedLocationOptions,
  sheetDefaultValue,
  shortTimelineDate,
  sortTimelineEntries,
  statusMenuOptions,
  todayDateKey,
  visibleCustomFields,
} from './jobBoardUtils'

function sortPersonalInterviewCandidates(
  interviews: PersonalInterview[],
  company: string,
  jdId?: string,
): PersonalInterview[] {
  const cleanJd = (jdId ?? '').trim()
  const cleanCo = company.trim().toLowerCase()
  const rank = (pi: PersonalInterview) => {
    if (cleanJd && pi.jd_id === cleanJd) return 0
    const pc = (pi.company ?? '').trim().toLowerCase()
    if (cleanCo && pc && (pc === cleanCo || pc.includes(cleanCo) || cleanCo.includes(pc))) return 1
    return 2
  }
  return interviews
    .map((pi, idx) => ({ pi, idx, r: rank(pi) }))
    .sort((a, b) => {
      if (a.r !== b.r) return a.r - b.r
      const ka = `${personalInterviewDate(a.pi) || '0000-00-00'}|${a.pi.created_at ?? ''}|${a.pi.id}`
      const kb = `${personalInterviewDate(b.pi) || '0000-00-00'}|${b.pi.created_at ?? ''}|${b.pi.id}`
      return kb.localeCompare(ka) || a.idx - b.idx
    })
    .map((x) => x.pi)
}

function formatPersonalInterviewPickerLabel(pi: PersonalInterview): string {
  const parts: string[] = []
  const d = personalInterviewDate(pi)
  if (d) parts.push(shortTimelineDate(d))
  if (pi.company?.trim()) parts.push(pi.company.trim())
  if (pi.round?.trim()) parts.push(pi.round.trim())
  if (parts.length === 0) parts.push(personalInterviewTitle(pi))
  return `${parts.join(' · ')}（${(pi.items ?? []).length} 题）`
}

function formatPersonalInterviewChipLabel(pi: PersonalInterview, recordCompany: string): string {
  const rc = recordCompany.trim().toLowerCase()
  const pc = (pi.company ?? '').trim().toLowerCase()
  const sameCo = Boolean(rc && pc && (pc === rc || pc.includes(rc) || rc.includes(pc)))
  const base = sameCo && pi.round?.trim() ? pi.round.trim() : personalInterviewTitle(pi)
  return `面经 · ${base}（${(pi.items ?? []).length} 题）`
}

export function JobApplicationInspector({
  board,
  jds,
  personalInterviews,
  item,
  activeSheetId,
  isFilteredOut = false,
  onClearFilters,
  isEditing,
  setIsEditing,
  onSave,
  onDelete,
  onClose,
  onInlineStatus,
  onInlineStatusOutcome,
  onInlineLocation,
  onUpdateTimeline,
  onAddOption,
  onOpenJobDescription,
  onOpenPersonalInterview,
}: {
  board: JobBoard
  jds: JobDescription[]
  personalInterviews: PersonalInterview[]
  item: JobApplication | null
  activeSheetId: string | null
  isFilteredOut?: boolean
  onClearFilters?: () => void
  isEditing: boolean
  setIsEditing: (v: boolean) => void
  onSave: (payload: {
    id?: string
    sheetId: string
    company: string
    department: string
    role: string
    location: string
    status: string
    appliedDate: string
    nextInterviewDate: string
    channel: string
    url: string
    notes: string
    jdId: string
    customFields: Record<string, string>
    timeline?: JobApplicationTimelineEntry[]
  }) => Promise<void>
  onDelete: (rec: JobApplication) => void
  onClose: () => void
  onInlineStatus: (rec: JobApplication, statusId: string) => void
  onInlineStatusOutcome?: (rec: JobApplication, outcome: TimelineOutcome) => void
  onInlineLocation: (rec: JobApplication, location: string) => void
  onUpdateTimeline: (rec: JobApplication, nextTimeline: JobApplicationTimelineEntry[]) => void
  onAddOption: (group: string, opt: { id: string; label: string; color: string; stage?: string }) => void
  onOpenJobDescription: (jdId: string) => void
  onOpenPersonalInterview: (piId: string) => void
}) {
  const [sheetId, setSheetId] = useState('')
  const [company, setCompany] = useState('')
  const [department, setDepartment] = useState('')
  const [role, setRole] = useState('')
  const [location, setLocation] = useState('')
  const [channel, setChannel] = useState('')
  const [status, setStatus] = useState('applied')
  const [appliedDate, setAppliedDate] = useState('')
  const [nextInterviewDate, setNextInterviewDate] = useState('')
  const [url, setUrl] = useState('')
  const [notes, setNotes] = useState('')
  const [jdId, setJdId] = useState('')
  const [customFields, setCustomFields] = useState<Record<string, string>>({})
  const [draftTimeline, setDraftTimeline] = useState<JobApplicationTimelineEntry[]>([])
  const [tlDate, setTlDate] = useState(todayDateKey())
  const [tlLabel, setTlLabel] = useState('')
  const [tlStatusId, setTlStatusId] = useState('')
  const [tlOutcome, setTlOutcome] = useState<TimelineOutcome>('')
  const [tlPersonalInterviewId, setTlPersonalInterviewId] = useState('')
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState('')

  useEffect(() => {
    setError('')
    if (item) {
      setSheetId(resolveSheetId(board, item))
      setCompany(item.company)
      setDepartment(item.department ?? '')
      setRole(item.role)
      setLocation(item.location ?? '')
      setChannel(item.channel ?? '')
      setStatus(resolveStatusOption(board, item.status).id)
      setAppliedDate(item.appliedDate ?? '')
      setNextInterviewDate(item.nextInterviewDate ?? '')
      setUrl(item.url ?? '')
      setNotes(item.notes ?? '')
      setJdId(item.jdId ?? '')
      setCustomFields(item.customFields ? { ...item.customFields } : {})
      setDraftTimeline(sortTimelineEntries(board, item.timeline ?? []))
      setTlDate(todayDateKey())
      setTlLabel('')
      setTlStatusId('')
      setTlOutcome('')
      setTlPersonalInterviewId('')
    } else {
      const sheet = board.sheets.find((s) => s.id === activeSheetId) ?? board.sheets[0]
      const sid = sheet?.id ?? ''
      setSheetId(sid)
      setCompany('')
      setDepartment(sheetDefaultValue(sheet, 'department'))
      setRole('')
      setLocation(sheetDefaultValue(sheet, 'location'))
      setChannel(sheetDefaultValue(sheet, 'channel'))
      setStatus(
        sheetDefaultValue(sheet, 'status') ||
          board.statusOptions.find((o) => o.id === 'applied')?.id ||
          board.statusOptions[0]?.id ||
          'applied',
      )
      setAppliedDate(sheetDefaultValue(sheet, 'appliedDate') || todayDateKey())
      setNextInterviewDate(sheetDefaultValue(sheet, 'nextInterviewDate'))
      setUrl(sheetDefaultValue(sheet, 'url'))
      setNotes(sheetDefaultValue(sheet, 'notes'))
      setJdId('')
      const cf: Record<string, string> = {}
      for (const f of visibleCustomFields(board, sid || null)) {
        const dv = resolveDefaultToken(f.defaultValue)
        if (dv) cf[f.id] = dv
      }
      setCustomFields(cf)
      setDraftTimeline([])
      setTlDate(sheetDefaultValue(sheet, 'appliedDate') || todayDateKey())
      setTlLabel('')
      setTlStatusId('')
      setTlOutcome('')
      setTlPersonalInterviewId('')
    }
  }, [item, isEditing, activeSheetId, board])

  const customCols = visibleCustomFields(board, sheetId || activeSheetId)

  const submit = async () => {
    if (!company.trim() && !role.trim()) {
      setError('请至少填写目标公司或目标岗位。')
      return
    }
    setSaving(true)
    setError('')
    try {
      const workingTL = [...draftTimeline]
      const pendingLbl = tlLabel.trim()
      if (pendingLbl) {
        workingTL.push({
          id: `tl-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 5)}`,
          date: normalizeTimelineDate(tlDate),
          label: pendingLbl,
          statusId: tlStatusId || inferStatusIdFromTimeline(board, pendingLbl, tlOutcome || undefined),
          outcome: tlOutcome || undefined,
          personalInterviewId: tlPersonalInterviewId || undefined,
        })
      }
      const sortedTL = pendingLbl
        ? autoPassPrecedingTimelineNodes(board, workingTL)
        : sortTimelineEntries(board, workingTL)
      const derivedStatus = deriveStatusIdFromTimeline(board, sortedTL, status)
      const appliedNode = sortedTL.find((e) => e.statusId === 'applied' || e.label.includes('投递')) ?? sortedTL[0]
      const derivedApplied = appliedNode?.date ? appliedNode.date.slice(0, 10) : appliedDate
      const stOpt = resolveStatusOption(board, derivedStatus)
      const stStage = resolveOptionStage(stOpt)
      let derivedNext = nextInterviewDate
      if (stStage === 'closed' || stStage === 'offer') derivedNext = ''
      else if (sortedTL.length > 0) {
        const last = sortedTL[sortedTL.length - 1]
        if (!last.outcome && last.date.includes(' ')) derivedNext = last.date
      }
      const finalTimeline: JobApplicationTimelineEntry[] | undefined = sortedTL.length > 0 || item ? sortedTL : undefined
      await onSave({
        id: item?.id,
        sheetId,
        company,
        department,
        role,
        location,
        status: derivedStatus,
        appliedDate: derivedApplied,
        nextInterviewDate: derivedNext,
        channel,
        url,
        notes,
        jdId,
        customFields,
        timeline: finalTimeline,
      })
      setIsEditing(false)
    } catch (e) {
      setError(e instanceof Error ? e.message : '保存失败')
    } finally {
      setSaving(false)
    }
  }

  if (isEditing || !item) {
    const safeUrl = normalizeExternalUrl(url)
    return (
      <div className="flex h-full w-full flex-col border-l border-dq-line bg-dq-surface">
        <div className="flex items-center justify-between border-b border-dq-line px-4 py-3">
          <span className="text-[14.5px] font-semibold text-dq-ink">
            {item ? '编辑投递记录' : '新增投递记录'}
          </span>
          <DQIconButton onClick={() => (item ? setIsEditing(false) : onClose())} title="关闭">
            <X className="h-4 w-4" />
          </DQIconButton>
        </div>
        <div className="flex-1 space-y-2.5 overflow-y-auto p-3.5">
          {jds.length > 0 && (
            <div>
              <div className="mb-1 text-[11px] font-medium text-dq-secondary">
                关联岗位 JD
              </div>
              <select
                value={jdId}
                onChange={(e) => {
                  const nextId = e.target.value
                  setJdId(nextId)
                  const found = jds.find((j) => j.id === nextId)
                  if (found) {
                    const pre = extractJDPrefill(found)
                    if (pre.company) setCompany(pre.company)
                    if (pre.role) setRole(pre.role)
                    if (pre.department) setDepartment(pre.department)
                    if (pre.location) setLocation(pre.location)
                    if (!url.trim() && pre.url) setUrl(pre.url)
                  }
                }}
                className="w-full rounded-[7px] border border-dq-line bg-dq-canvas px-2 py-1.5 text-[12px] text-dq-ink outline-none"
              >
                <option value="">不关联</option>
                {jds.map((j) => (
                  <option key={j.id} value={j.id}>{jdDisplayTitle(j)}</option>
                ))}
              </select>
            </div>
          )}
          <div className="grid grid-cols-2 gap-2">
            <div>
              <div className="mb-1 text-[11px] font-medium text-dq-secondary">公司 *</div>
              <DQInput value={company} onChange={(e) => setCompany(e.target.value)} placeholder="如：小米 / 字节" />
            </div>
            <div>
              <div className="mb-1 text-[11px] font-medium text-dq-secondary">部门</div>
              <DQInput value={department} onChange={(e) => setDepartment(e.target.value)} placeholder="如：手机部" />
            </div>
          </div>
          <div className="grid grid-cols-2 gap-2">
            <div>
              <div className="mb-1 text-[11px] font-medium text-dq-secondary">岗位 *</div>
              <DQInput value={role} onChange={(e) => setRole(e.target.value)} placeholder="如：后端开发实习生" />
            </div>
            <div>
              <div className="mb-1 text-[11px] font-medium text-dq-secondary">地点</div>
              <FeishuMultiOptionCell
                selectedValues={parseMultiValues(location)}
                resolvedSelected={resolveMultiOptions(resolvedLocationOptions(board), location)}
                placeholder="选择或新增地点…"
                options={resolvedLocationOptions(board)}
                maxWidth={null}
                bordered
                onChange={(vals) => setLocation(formatMultiValues(vals))}
                onAddOption={(opt) => onAddOption('location', opt)}
              />
            </div>
          </div>
          <div className="grid grid-cols-2 gap-2">
            <div>
              <div className="mb-1 text-[11px] font-medium text-dq-secondary">所属分表</div>
              <select
                value={sheetId}
                onChange={(e) => setSheetId(e.target.value)}
                className="w-full rounded-[7px] border border-dq-line bg-dq-canvas px-2 py-1.5 text-[12px] text-dq-ink outline-none"
              >
                {board.sheets.map((s) => (
                  <option key={s.id} value={s.id}>{s.name}</option>
                ))}
              </select>
            </div>
            <div>
              <div className="mb-1 text-[11px] font-medium text-dq-secondary">投递来源</div>
              <select
                value={channel}
                onChange={(e) => setChannel(e.target.value)}
                className="w-full rounded-[7px] border border-dq-line bg-dq-canvas px-2 py-1.5 text-[12px] text-dq-ink outline-none"
              >
                <option value="">未设置</option>
                {board.channelOptions.map((o) => (
                  <option key={o.id} value={o.id}>{o.label}</option>
                ))}
              </select>
            </div>
          </div>
          <div>
            <div className="mb-1 text-[11px] font-medium text-dq-secondary">网申 / 进度链接</div>
            <div className="flex items-center gap-1.5">
              <DQInput value={url} onChange={(e) => setUrl(e.target.value)} placeholder="https://jobs.mi.com/..." />
              {safeUrl && (
                <a
                  href={safeUrl}
                  target="_blank"
                  rel="noopener noreferrer"
                  title="打开测试"
                  className="flex h-8 w-8 shrink-0 items-center justify-center rounded-[7px] border border-dq-line bg-dq-canvas text-dq-accent hover:bg-dq-hover"
                >
                  <ExternalLink className="h-3.5 w-3.5" />
                </a>
              )}
            </div>
          </div>
          <div>
            <div className="mb-1 text-[11px] font-medium text-dq-secondary">备注</div>
            <DQInput value={notes} onChange={(e) => setNotes(e.target.value)} placeholder="内推人、岗位亮点、薪资沟通…" />
          </div>

          <div className="space-y-2 rounded-[9px] border border-dq-line bg-dq-canvas/65 p-2.5">
            <div className="flex items-center justify-between">
              <span className="text-[11px] font-medium text-dq-secondary">进度与时间线</span>
              {draftTimeline.length > 0 && (
                <span className="text-[10.5px] text-dq-secondary">{draftTimeline.length} 个节点</span>
              )}
            </div>
            {draftTimeline.length > 0 && (
              <div className="space-y-1">
                {draftTimeline.map((entry) => {
                  const badge = resolveTimelineEntryBadge(board, entry)
                  const entryOpt = resolveEntryStatusOption(board, entry)
                  const entryStage = entryOpt ? resolveOptionStage(entryOpt) : undefined
                  const allowOutcome = entryStage !== 'closed' && entryStage !== 'planned'
                  return (
                    <div
                      key={entry.id}
                      className="flex items-center justify-between gap-1.5 rounded-[7px] bg-dq-surface px-2 py-1"
                    >
                      <div className="flex items-center gap-1.5 min-w-0">
                        <span className="dq-tabular text-[11px] font-semibold text-dq-secondary">
                          {shortTimelineDate(entry.date)}
                        </span>
                        {allowOutcome ? (
                          <button
                            type="button"
                            title="点击切换结果：进行中 / 待结果 / 通过 / 挂 / 已拒绝"
                            onClick={() => {
                              const order: TimelineOutcome[] = ['', 'pending', 'pass', 'fail', 'declined']
                              const cur = (entry.outcome ?? '') as TimelineOutcome
                              const nextOut = order[(order.indexOf(cur) + 1) % order.length]
                              setDraftTimeline((prev) =>
                                prev.map((e) => (e.id === entry.id ? { ...e, outcome: nextOut || undefined } : e)),
                              )
                            }}
                            className="cursor-pointer"
                          >
                            <FeishuOptionPill
                              label={badge.label}
                              color={badge.color}
                              dotColor={badge.dotColor}
                              compact
                            />
                          </button>
                        ) : (
                          <FeishuOptionPill
                            label={badge.label}
                            color={badge.color}
                            dotColor={badge.dotColor}
                            compact
                          />
                        )}
                        {entry.personalInterviewId &&
                          personalInterviews.some((pi) => pi.id === entry.personalInterviewId) && (
                            <span className="rounded-full bg-dq-soft px-1.5 py-0.5 text-[10px] font-semibold text-dq-accent">
                              面经
                            </span>
                          )}
                      </div>
                      <button
                        type="button"
                        onClick={() => setDraftTimeline((prev) => prev.filter((e) => e.id !== entry.id))}
                        className="rounded p-0.5 text-dq-secondary hover:text-dq-danger cursor-pointer"
                      >
                        <X className="h-3 w-3" />
                      </button>
                    </div>
                  )
                })}
              </div>
            )}
            <div className="flex flex-wrap gap-1">
              {board.statusOptions.map((opt) => {
                const active = tlStatusId === opt.id || (!tlStatusId && tlLabel === opt.label)
                const meta = getColorMeta(opt.color)
                const st = resolveOptionStage(opt)
                return (
                  <button
                    key={opt.id}
                    type="button"
                    onClick={() => {
                      setTlLabel(opt.label)
                      setTlStatusId(opt.id)
                      if (st === 'closed' || st === 'planned') setTlOutcome('')
                    }}
                    className={`rounded-full px-2 py-0.5 text-[10.5px] font-medium cursor-pointer transition-colors ${
                      active
                        ? `${meta.pillClass} font-semibold ring-1 ring-current/35`
                        : 'border border-dq-line bg-dq-surface text-dq-secondary hover:text-dq-ink'
                    }`}
                  >
                    {opt.label}
                  </button>
                )
              })}
            </div>
            <div className="flex items-center gap-1.5">
              <div className="w-[128px] shrink-0">
                <FeishuDateTimePicker
                  value={tlDate}
                  placeholder="选择日期"
                  allowClear={false}
                  onChange={setTlDate}
                />
              </div>
              <DQInput
                value={tlLabel}
                onChange={(e) => {
                  const val = e.target.value
                  setTlLabel(val)
                  const hit = board.statusOptions.find((o) => o.label === val)
                  setTlStatusId(hit ? hit.id : '')
                }}
                placeholder="阶段名称"
                className="flex-1"
              />
            </div>
            {personalInterviews.length > 0 && (
              <div className="flex items-center gap-1.5 text-[11px] text-dq-secondary">
                <FileText className="h-3 w-3 shrink-0" />
                <span className="shrink-0">关联面经</span>
                <select
                  value={tlPersonalInterviewId}
                  onChange={(e) => setTlPersonalInterviewId(e.target.value)}
                  className="min-w-0 flex-1 rounded-[6px] border border-dq-line bg-dq-surface px-2 py-1 text-[11.5px] text-dq-ink outline-none"
                >
                  <option value="">不关联</option>
                  {sortPersonalInterviewCandidates(personalInterviews, company, jdId).map((pi) => (
                    <option key={pi.id} value={pi.id}>
                      {formatPersonalInterviewPickerLabel(pi)}
                    </option>
                  ))}
                </select>
              </div>
            )}
            {(() => {
              const selOpt = board.statusOptions.find((o) => o.id === tlStatusId || o.label === tlLabel)
              const selSt = selOpt ? resolveOptionStage(selOpt) : undefined
              const inferredId = inferStatusIdFromTimeline(board, tlLabel)
              const inferredOpt = inferredId ? board.statusOptions.find((o) => o.id === inferredId) : undefined
              const isOffer = selSt === 'offer' || (inferredOpt ? resolveOptionStage(inferredOpt) === 'offer' : false)
              const showOutcome = selSt !== 'closed' && selSt !== 'planned'
              return (
                <div className="flex items-center justify-between gap-2">
                  <div>
                    {showOutcome && (
                      <TimelineOutcomePicker value={tlOutcome} onChange={setTlOutcome} isOfferStage={isOffer} />
                    )}
                  </div>
                  <DQButton
                    disabled={!tlLabel.trim()}
                    onClick={() => {
                      const lbl = tlLabel.trim()
                      if (!lbl) return
                      const outVal = showOutcome ? tlOutcome || undefined : undefined
                      const entry: JobApplicationTimelineEntry = {
                        id: `tl-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 5)}`,
                        date: normalizeTimelineDate(tlDate),
                        label: lbl,
                        statusId: tlStatusId || inferStatusIdFromTimeline(board, lbl, outVal),
                        outcome: outVal,
                        personalInterviewId: tlPersonalInterviewId || undefined,
                      }
                      setDraftTimeline((prev) => autoPassPrecedingTimelineNodes(board, [...prev, entry]))
                      setTlLabel('')
                      setTlStatusId('')
                      setTlOutcome('')
                      setTlPersonalInterviewId('')
                    }}
                  >
                    添加
                  </DQButton>
                </div>
              )
            })()}
          </div>

          {customCols.length > 0 && (
            <div className="space-y-2 border-t border-dq-line pt-2.5">
              <FieldLabel>自定义字段</FieldLabel>
              {customCols.map((f) => (
                <div key={f.id}>
                  <div className="mb-1 text-[11px] font-medium text-dq-secondary">{f.name}</div>
                  {f.kind === 'select' ? (
                    <select
                      value={customFields[f.id] ?? ''}
                      onChange={(e) => setCustomFields((prev) => ({ ...prev, [f.id]: e.target.value }))}
                      className="w-full rounded-[7px] border border-dq-line bg-dq-canvas px-2 py-1.5 text-[12px] text-dq-ink outline-none"
                    >
                      <option value="">未设置</option>
                      {(f.options ?? []).map((o) => (
                        <option key={o.id} value={o.id}>{o.label}</option>
                      ))}
                    </select>
                  ) : f.kind === 'multi_select' ? (
                    <FeishuMultiOptionCell
                      selectedValues={parseMultiValues(customFields[f.id])}
                      resolvedSelected={resolveMultiOptions(f.options ?? [], customFields[f.id])}
                      placeholder={`选择或新增${f.name}…`}
                      options={f.options ?? []}
                      maxWidth={null}
                      bordered
                      onChange={(vals) =>
                        setCustomFields((prev) => ({ ...prev, [f.id]: formatMultiValues(vals) }))
                      }
                      onAddOption={(opt) => onAddOption(f.id, opt)}
                    />
                  ) : f.kind === 'date' ? (
                    <FeishuDateTimePicker
                      value={customFields[f.id] ?? ''}
                      placeholder="选择日期 / 时间"
                      onChange={(v) => setCustomFields((prev) => ({ ...prev, [f.id]: v }))}
                    />
                  ) : f.kind === 'note' ? (
                    <DQTextarea
                      rows={2}
                      value={customFields[f.id] ?? ''}
                      onChange={(e) => setCustomFields((prev) => ({ ...prev, [f.id]: e.target.value }))}
                      placeholder={`填写${f.name}…`}
                    />
                  ) : (
                    <DQInput
                      value={customFields[f.id] ?? ''}
                      onChange={(e) => setCustomFields((prev) => ({ ...prev, [f.id]: e.target.value }))}
                      placeholder={f.kind === 'url' ? 'https://...' : `填写${f.name}…`}
                    />
                  )}
                </div>
              ))}
            </div>
          )}
          {error && <div className="text-[12px] text-dq-danger">{error}</div>}
        </div>
        <div className="flex items-center justify-between border-t border-dq-line px-3.5 py-2.5">
          <DQButton onClick={() => (item ? setIsEditing(false) : onClose())}>取消</DQButton>
          <DQButton prominent disabled={saving} onClick={() => void submit()}>
            {saving ? '保存中…' : '保存记录'}
          </DQButton>
        </div>
      </div>
    )
  }

  const statusDisplay = resolveDisplayStatus(board, item)
  const channelOpt = resolveOption(board.channelOptions, item.channel)
  const sheet = board.sheets.find((s) => s.id === resolveSheetId(board, item))
  const linkedJD = item.jdId ? jds.find((j) => j.id === item.jdId) ?? null : null
  const viewCustomCols = visibleCustomFields(board, sheet?.id ?? null)

  return (
    <div className="flex h-full w-full flex-col border-l border-dq-line bg-dq-surface">
      <div className="flex items-start justify-between gap-2 border-b border-dq-line px-4 py-3">
        <div className="min-w-0">
          <div className="flex items-center gap-1.5">
            <span className="truncate text-[16px] font-semibold text-dq-ink">{item.company || '未填公司'}</span>
            {item.department && (
              <span className="shrink-0 rounded-full bg-dq-canvas px-2 py-0.5 text-[10.5px] font-medium text-dq-secondary">
                {item.department}
              </span>
            )}
          </div>
          <div className="mt-0.5 truncate text-[13px] font-medium text-dq-secondary">{item.role || '未命名岗位'}</div>
        </div>
        <div className="flex items-center gap-1 shrink-0">
          <DQIconButton onClick={() => setIsEditing(true)} title="编辑">
            <Pencil className="h-3.5 w-3.5" />
          </DQIconButton>
          <DQIconButton onClick={() => onDelete(item)} title="删除">
            <Trash2 className="h-3.5 w-3.5 text-dq-danger" />
          </DQIconButton>
          <DQIconButton onClick={onClose} title="收起">
            <X className="h-4 w-4" />
          </DQIconButton>
        </div>
      </div>

      <div className="flex-1 space-y-3 overflow-y-auto p-3.5">
        {isFilteredOut && (
          <div className="flex items-center justify-between gap-2 rounded-[8px] bg-dq-soft/70 px-2.5 py-1.5 text-[11.5px] text-dq-secondary">
            <span className="inline-flex items-center gap-1.5">
              <Filter className="h-3 w-3 shrink-0" />
              <span>当前记录已被表格筛选条件隐藏</span>
            </span>
            {onClearFilters && (
              <button
                type="button"
                onClick={onClearFilters}
                className="shrink-0 font-semibold text-dq-accent hover:underline cursor-pointer"
              >
                显示全部
              </button>
            )}
          </div>
        )}
        <div className="space-y-2 rounded-[10px] border border-dq-line bg-dq-canvas/60 p-3 text-[12px]">
          <PropRow label="进度状态">
            <FeishuOptionCell
              selectedOption={statusDisplay.option}
              dotColor={statusDisplay.dotColor}
              options={statusMenuOptions(board)}
              allowClear={false}
              showStageOnCreate
              outcomeContext={editableStatusOutcomeContext(board, item)}
              onSelectOutcome={onInlineStatusOutcome ? (outcome) => onInlineStatusOutcome(item, outcome) : undefined}
              onSelect={(v) => v && onInlineStatus(item, v)}
              onAddOption={(opt) => onAddOption('status', opt)}
            />
          </PropRow>
          {sheet && <PropRow label="所属分表"><FeishuOptionPill label={sheet.name} color={sheet.color} compact /></PropRow>}
          {channelOpt && <PropRow label="投递来源"><FeishuOptionPill label={channelOpt.label} color={channelOpt.color} compact /></PropRow>}
          <PropRow label="工作地点">
            <FeishuMultiOptionCell
              selectedValues={parseMultiValues(item.location)}
              resolvedSelected={resolveMultiOptions(resolvedLocationOptions(board), item.location)}
              placeholder="点击添加地点"
              options={resolvedLocationOptions(board)}
              maxWidth={null}
              onChange={(vals) => onInlineLocation(item, formatMultiValues(vals))}
              onAddOption={(opt) => onAddOption('location', opt)}
            />
          </PropRow>
          {!(item.timeline?.length) && item.appliedDate && (
            <PropRow label="投递时间"><span className="dq-tabular">{item.appliedDate}</span></PropRow>
          )}
          {!(item.timeline?.length) && item.nextInterviewDate && (
            <PropRow label="笔面试时间">
              <span className="dq-tabular font-semibold text-[#C2510A] dark:text-[#FF9D5C]">{item.nextInterviewDate}</span>
            </PropRow>
          )}
          {item.url && <PropRow label="投递链接"><FeishuLinkPill rawUrl={item.url} /></PropRow>}
          {viewCustomCols.map((col) => {
            const val = item.customFields?.[col.id]
            if (!val) return null
            const opt = col.kind === 'select' ? resolveOption(col.options ?? [], val) : null
            return (
              <PropRow key={col.id} label={col.name}>
                {opt ? <FeishuOptionPill label={opt.label} color={opt.color} compact />
                  : col.kind === 'multi_select' ? (
                    <FeishuMultiOptionPills
                      options={resolveMultiOptions(col.options ?? [], val)}
                      maxWidth={null}
                    />
                  )
                  : col.kind === 'url' ? <FeishuLinkPill rawUrl={val} />
                  : <span className="break-words">{val}</span>}
              </PropRow>
            )
          })}
        </div>

        <TimelineCard
          board={board}
          item={item}
          personalInterviews={personalInterviews}
          onChange={(nextTimeline) => onUpdateTimeline(item, nextTimeline)}
          onOpenPersonalInterview={onOpenPersonalInterview}
        />

        {item.notes && (
          <div className="rounded-[10px] border border-dq-line bg-dq-canvas/60 p-3">
            <FieldLabel>备注</FieldLabel>
            <div className="whitespace-pre-wrap text-[12px] leading-[1.6] text-dq-ink">{item.notes}</div>
          </div>
        )}

        {linkedJD && (
          <button
            type="button"
            title="点击查看岗位 JD"
            onClick={() => onOpenJobDescription(linkedJD.id)}
            className="group block w-full rounded-[10px] border border-dq-line bg-dq-canvas/60 px-3 py-2.5 text-left transition-colors hover:border-dq-accent/45 hover:bg-dq-hover/40 cursor-pointer"
          >
            <div className="flex items-center justify-between gap-2">
              <span className="text-[11px] font-semibold text-dq-secondary">已关联岗位 JD</span>
              <ArrowUpRight className="h-3.5 w-3.5 shrink-0 text-dq-secondary transition-colors group-hover:text-dq-accent" />
            </div>
            <div className="mt-1 text-[12.5px] font-medium text-dq-ink transition-colors group-hover:text-dq-accent">
              {jdDisplayTitle(linkedJD)}
            </div>
          </button>
        )}
      </div>
    </div>
  )
}

function TimelineCard({
  board,
  item,
  personalInterviews,
  onChange,
  onOpenPersonalInterview,
}: {
  board: JobBoard
  item: JobApplication
  personalInterviews: PersonalInterview[]
  onChange: (next: JobApplicationTimelineEntry[]) => void
  onOpenPersonalInterview: (piId: string) => void
}) {
  const entries = sortTimelineEntries(board, item.timeline ?? [])
  const candidates = sortPersonalInterviewCandidates(personalInterviews, item.company, item.jdId)
  const piById = new Map(personalInterviews.map((pi) => [pi.id, pi]))

  const [showAdd, setShowAdd] = useState(false)
  const [newDate, setNewDate] = useState(todayDateKey())
  const [newLabel, setNewLabel] = useState('')
  const [newStatusId, setNewStatusId] = useState('')
  const [newOutcome, setNewOutcome] = useState<TimelineOutcome>('')
  const [newNote, setNewNote] = useState('')
  const [newPersonalInterviewId, setNewPersonalInterviewId] = useState('')
  const [editingId, setEditingId] = useState<string | null>(null)
  const [editDate, setEditDate] = useState('')
  const [editLabel, setEditLabel] = useState('')
  const [editOutcome, setEditOutcome] = useState<TimelineOutcome>('')
  const [editNote, setEditNote] = useState('')
  const [editPersonalInterviewId, setEditPersonalInterviewId] = useState('')
  const [linkingEntryId, setLinkingEntryId] = useState<string | null>(null)
  const [outcomeMenuEntryId, setOutcomeMenuEntryId] = useState<string | null>(null)
  const linkMenuRef = useRef<HTMLDivElement>(null)
  const outcomeMenuRef = useRef<HTMLDivElement>(null)

  useEffect(() => {
    if (!linkingEntryId && !outcomeMenuEntryId) return
    const onDown = (e: MouseEvent) => {
      if (linkingEntryId && linkMenuRef.current && !linkMenuRef.current.contains(e.target as Node)) {
        setLinkingEntryId(null)
      }
      if (outcomeMenuEntryId && outcomeMenuRef.current && !outcomeMenuRef.current.contains(e.target as Node)) {
        setOutcomeMenuEntryId(null)
      }
    }
    document.addEventListener('mousedown', onDown)
    return () => document.removeEventListener('mousedown', onDown)
  }, [linkingEntryId, outcomeMenuEntryId])

  const selectedAddOpt = board.statusOptions.find((o) => o.id === newStatusId || o.label === newLabel)
  const selectedAddStage = selectedAddOpt ? resolveOptionStage(selectedAddOpt) : undefined
  const inferredAddId = inferStatusIdFromTimeline(board, newLabel)
  const inferredAddOpt = inferredAddId ? board.statusOptions.find((o) => o.id === inferredAddId) : undefined
  const addIsOffer =
    selectedAddStage === 'offer' || (inferredAddOpt ? resolveOptionStage(inferredAddOpt) === 'offer' : false)
  const showAddOutcome = selectedAddStage !== 'closed' && selectedAddStage !== 'planned'

  const addEntry = () => {
    const cleanLabel = newLabel.trim()
    if (!cleanLabel) return
    const outVal = showAddOutcome ? newOutcome || undefined : undefined
    const entry: JobApplicationTimelineEntry = {
      id: `tl-${Date.now().toString(36)}`,
      date: normalizeTimelineDate(newDate),
      label: cleanLabel,
      statusId: newStatusId || inferStatusIdFromTimeline(board, cleanLabel, outVal),
      outcome: outVal,
      note: newNote.trim() || undefined,
      personalInterviewId: newPersonalInterviewId || undefined,
    }
    onChange(autoPassPrecedingTimelineNodes(board, [...entries, entry]))
    setNewLabel('')
    setNewStatusId('')
    setNewOutcome('')
    setNewNote('')
    setNewPersonalInterviewId('')
  }

  return (
    <div className="space-y-2 rounded-[10px] border border-dq-line bg-dq-canvas/60 p-3">
      <div className="flex items-center justify-between">
        <FieldLabel>{entries.length > 0 ? `进展时间线（${entries.length}）` : '进展时间线'}</FieldLabel>
        <button
          type="button"
          onClick={() => {
            setShowAdd((v) => !v)
            if (!showAdd) setNewDate(todayDateKey())
          }}
          className="inline-flex items-center gap-1 rounded-[6px] border border-dq-line bg-dq-surface px-2 py-0.5 text-[11px] font-medium text-dq-ink hover:bg-dq-hover cursor-pointer"
        >
          {showAdd ? <ChevronUp className="h-3 w-3" /> : <Plus className="h-3 w-3" />}
          <span>{showAdd ? '收起' : '加节点'}</span>
        </button>
      </div>

      {entries.length === 0 && !showAdd ? (
        <div className="text-[11.5px] text-dq-secondary">
          暂无节点
        </div>
      ) : entries.length > 0 ? (
        <div className="space-y-0">
          {entries.map((entry, idx) => {
            const color = resolveTimelineColor(board, entry)
            const meta = getColorMeta(color)
            const isLast = idx === entries.length - 1
            if (editingId === entry.id) {
              return (
                <div key={entry.id} className="mb-2 space-y-1.5 rounded-[8px] border border-dq-line bg-dq-surface p-2">
                  <div className="flex items-center gap-1.5">
                    <div className="w-[126px] shrink-0">
                      <FeishuDateTimePicker
                        value={editDate}
                        placeholder="选择日期"
                        allowClear={false}
                        compact
                        onChange={setEditDate}
                      />
                    </div>
                    <DQInput value={editLabel} onChange={(e) => setEditLabel(e.target.value)} placeholder="阶段，如：初筛" className="flex-1 !py-1 !text-[11.5px]" />
                  </div>
                  <DQInput value={editNote} onChange={(e) => setEditNote(e.target.value)} placeholder="备注" className="!py-1 !text-[11.5px]" />
                  {candidates.length > 0 && (
                    <div className="flex items-center gap-1.5 text-[11px] text-dq-secondary">
                      <FileText className="h-3 w-3 shrink-0" />
                      <span className="shrink-0">关联面经</span>
                      <select
                        value={editPersonalInterviewId}
                        onChange={(e) => setEditPersonalInterviewId(e.target.value)}
                        className="min-w-0 flex-1 rounded-[6px] border border-dq-line bg-dq-canvas px-2 py-1 text-[11.5px] text-dq-ink outline-none"
                      >
                        <option value="">不关联</option>
                        {candidates.map((pi) => (
                          <option key={pi.id} value={pi.id}>
                            {formatPersonalInterviewPickerLabel(pi)}
                          </option>
                        ))}
                      </select>
                    </div>
                  )}
                  <div className="flex items-center justify-between gap-2">
                    {(() => {
                      const editInferId = inferStatusIdFromTimeline(board, editLabel)
                      const editInferOpt = editInferId
                        ? board.statusOptions.find((o) => o.id === editInferId)
                        : undefined
                      const editIsOffer = editInferOpt ? resolveOptionStage(editInferOpt) === 'offer' : false
                      return (
                        <TimelineOutcomePicker
                          value={editOutcome}
                          onChange={setEditOutcome}
                          isOfferStage={editIsOffer}
                        />
                      )
                    })()}
                    <div className="flex items-center gap-1.5">
                      <DQButton onClick={() => setEditingId(null)}>取消</DQButton>
                      <DQButton
                        prominent
                        disabled={!editLabel.trim()}
                        onClick={() => {
                          const cleanEditLabel = editLabel.trim()
                          const labelChanged = cleanEditLabel !== entry.label.trim()
                          const outVal = editOutcome || undefined
                          const updated: JobApplicationTimelineEntry = {
                            ...entry,
                            date: normalizeTimelineDate(editDate),
                            label: cleanEditLabel,
                            statusId: labelChanged
                              ? inferStatusIdFromTimeline(board, cleanEditLabel, outVal)
                              : entry.statusId || inferStatusIdFromTimeline(board, cleanEditLabel, outVal),
                            outcome: outVal,
                            note: editNote.trim() || undefined,
                            personalInterviewId: editPersonalInterviewId || undefined,
                          }
                          onChange(
                            autoPassPrecedingTimelineNodes(
                              board,
                              entries.map((e) => (e.id === entry.id ? updated : e)),
                            ),
                          )
                          setEditingId(null)
                        }}
                      >
                        保存
                      </DQButton>
                    </div>
                  </div>
                </div>
              )
            }
            return (
              <div key={entry.id} className="group flex items-stretch gap-2.5">
                <div className="flex w-2.5 flex-col items-center">
                  <span className="mt-1.5 h-2 w-2 shrink-0 rounded-full" style={{ backgroundColor: meta.dot }} />
                  {!isLast && <span className="w-[1.5px] flex-1 bg-dq-line" />}
                </div>
                <div className={`min-w-0 flex-1 ${isLast ? 'pb-0.5' : 'pb-2.5'}`}>
                  <div className="flex items-center justify-between gap-1.5">
                    <div className="flex items-center gap-1.5 min-w-0">
                      <span className="dq-tabular text-[11.5px] font-semibold text-dq-secondary">
                        {shortTimelineDate(entry.date)}
                      </span>
                      {(() => {
                        const badge = resolveTimelineEntryBadge(board, entry)
                        const entryOpt = resolveEntryStatusOption(board, entry)
                        const entryStage = entryOpt ? resolveOptionStage(entryOpt) : undefined
                        const allowQuickOutcome = entryStage !== 'closed' && entryStage !== 'planned'
                        if (!allowQuickOutcome) {
                          return (
                            <FeishuOptionPill
                              label={badge.label}
                              color={badge.color}
                              dotColor={badge.dotColor}
                              compact
                            />
                          )
                        }
                        const choices: Array<{ val: TimelineOutcome | undefined; label: string }> =
                          entryStage === 'offer'
                            ? [
                                { val: undefined, label: '已获Offer' },
                                { val: 'pending', label: '待发/审批' },
                                { val: 'pass', label: '已接受' },
                                { val: 'fail', label: '审批未过' },
                                { val: 'declined', label: '已拒Offer' },
                              ]
                            : [
                                { val: undefined, label: '进行中' },
                                { val: 'pending', label: '待结果' },
                                { val: 'pass', label: '通过' },
                                { val: 'fail', label: '挂' },
                                { val: 'declined', label: '已拒绝' },
                              ]
                        return (
                          <div
                            ref={outcomeMenuEntryId === entry.id ? outcomeMenuRef : undefined}
                            className="relative"
                          >
                            <button
                              type="button"
                              title="点击快捷切换节点结果"
                              onClick={() => {
                                setLinkingEntryId(null)
                                setOutcomeMenuEntryId((cur) => (cur === entry.id ? null : entry.id))
                              }}
                              className="inline-flex cursor-pointer rounded-full hover:opacity-85 transition-opacity"
                            >
                              <FeishuOptionPill
                                label={badge.label}
                                color={badge.color}
                                dotColor={badge.dotColor}
                                compact
                              />
                            </button>
                            {outcomeMenuEntryId === entry.id && (
                              <div className="absolute left-0 top-full z-40 mt-1 w-[132px] rounded-[9px] border border-dq-line bg-dq-surface p-1 shadow-xl">
                                {choices.map((ch) => {
                                  const active = (entry.outcome || undefined) === ch.val
                                  return (
                                    <button
                                      key={ch.label}
                                      type="button"
                                      onClick={() => {
                                        const updated: JobApplicationTimelineEntry = {
                                          ...entry,
                                          outcome: ch.val,
                                        }
                                        onChange(
                                          autoPassPrecedingTimelineNodes(
                                            board,
                                            entries.map((e) => (e.id === entry.id ? updated : e)),
                                          ),
                                        )
                                        setOutcomeMenuEntryId(null)
                                      }}
                                      className={`flex w-full items-center justify-between gap-2 rounded-[6px] px-2 py-1 text-left text-[11.5px] text-dq-ink hover:bg-dq-hover cursor-pointer ${
                                        active ? 'bg-dq-hover font-semibold' : ''
                                      }`}
                                    >
                                      <span>{ch.label}</span>
                                      {active && <Check className="h-3 w-3 shrink-0 text-dq-accent" />}
                                    </button>
                                  )
                                })}
                              </div>
                            )}
                          </div>
                        )
                      })()}
                    </div>
                    <div className="flex items-center gap-0.5 opacity-60 group-hover:opacity-100">
                      <div
                        ref={linkingEntryId === entry.id ? linkMenuRef : undefined}
                        className="relative"
                      >
                        <button
                          type="button"
                          title="关联个人面经"
                          onClick={() =>
                            setLinkingEntryId((cur) => (cur === entry.id ? null : entry.id))
                          }
                          className={`rounded p-1 hover:bg-dq-hover cursor-pointer ${
                            entry.personalInterviewId && piById.has(entry.personalInterviewId)
                              ? 'text-dq-accent'
                              : 'text-dq-secondary hover:text-dq-ink'
                          }`}
                        >
                          <FileText className="h-3 w-3" />
                        </button>
                        {linkingEntryId === entry.id && (
                          <div className="absolute right-0 top-full z-40 mt-1 w-[240px] rounded-[9px] border border-dq-line bg-dq-surface p-1.5 shadow-xl">
                            {candidates.length === 0 ? (
                              <div className="px-2 py-1.5 text-[11.5px] text-dq-secondary">暂无可关联的个人面经</div>
                            ) : (
                              <div className="max-h-[210px] space-y-0.5 overflow-y-auto">
                                <button
                                  type="button"
                                  onClick={() => {
                                    const updated: JobApplicationTimelineEntry = {
                                      ...entry,
                                      personalInterviewId: undefined,
                                    }
                                    onChange(entries.map((e) => (e.id === entry.id ? updated : e)))
                                    setLinkingEntryId(null)
                                  }}
                                  className="flex w-full items-center justify-between gap-2 rounded-[6px] px-2 py-1 text-left text-[11.5px] text-dq-secondary hover:bg-dq-hover cursor-pointer"
                                >
                                  <span>不关联面经</span>
                                  {!entry.personalInterviewId && <Check className="h-3 w-3 shrink-0 text-dq-accent" />}
                                </button>
                                <div className="my-1 h-px bg-dq-line" />
                                {candidates.map((pi) => {
                                  const active = entry.personalInterviewId === pi.id
                                  return (
                                    <button
                                      key={pi.id}
                                      type="button"
                                      onClick={() => {
                                        const updated: JobApplicationTimelineEntry = {
                                          ...entry,
                                          personalInterviewId: pi.id,
                                        }
                                        onChange(entries.map((e) => (e.id === entry.id ? updated : e)))
                                        setLinkingEntryId(null)
                                      }}
                                      className={`flex w-full items-center justify-between gap-2 rounded-[6px] px-2 py-1 text-left text-[11.5px] text-dq-ink hover:bg-dq-hover cursor-pointer ${
                                        active ? 'bg-dq-hover' : ''
                                      }`}
                                    >
                                      <span className="truncate">{formatPersonalInterviewPickerLabel(pi)}</span>
                                      {active && <Check className="h-3 w-3 shrink-0 text-dq-accent" />}
                                    </button>
                                  )
                                })}
                              </div>
                            )}
                          </div>
                        )}
                      </div>
                      <button
                        type="button"
                        title="编辑节点"
                        onClick={() => {
                          setLinkingEntryId(null)
                          setEditingId(entry.id)
                          setEditDate(entry.date)
                          setEditLabel(entry.label)
                          setEditOutcome(
                            entry.outcome === 'pending' ||
                              entry.outcome === 'pass' ||
                              entry.outcome === 'fail' ||
                              entry.outcome === 'declined'
                              ? entry.outcome
                              : '',
                          )
                          setEditNote(entry.note ?? '')
                          setEditPersonalInterviewId(entry.personalInterviewId ?? '')
                        }}
                        className="rounded p-1 text-dq-secondary hover:bg-dq-hover hover:text-dq-ink cursor-pointer"
                      >
                        <Pencil className="h-3 w-3" />
                      </button>
                      <button
                        type="button"
                        title="删除节点"
                        onClick={() => onChange(entries.filter((e) => e.id !== entry.id))}
                        className="rounded p-1 text-dq-secondary hover:bg-dq-hover hover:text-dq-danger cursor-pointer"
                      >
                        <Trash2 className="h-3 w-3" />
                      </button>
                    </div>
                  </div>
                  {entry.personalInterviewId && piById.has(entry.personalInterviewId) && (() => {
                    const linkedPI = piById.get(entry.personalInterviewId)!
                    return (
                      <button
                        type="button"
                        title={`点击查看个人面经：${personalInterviewTitle(linkedPI)}`}
                        onClick={() => onOpenPersonalInterview(linkedPI.id)}
                        className="mt-1 inline-flex max-w-full items-center gap-1 rounded-[6px] bg-dq-soft px-2 py-0.5 text-[11px] font-medium text-dq-accent hover:bg-dq-accent/15 transition-colors cursor-pointer"
                      >
                        <FileText className="h-2.5 w-2.5 shrink-0" />
                        <span className="truncate">{formatPersonalInterviewChipLabel(linkedPI, item.company)}</span>
                        <ArrowUpRight className="h-2.5 w-2.5 shrink-0 opacity-75" />
                      </button>
                    )
                  })()}
                  {entry.note && (
                    <div className="mt-0.5 text-[11.5px] leading-[1.45] text-dq-secondary">{entry.note}</div>
                  )}
                </div>
              </div>
            )
          })}
        </div>
      ) : null}

      {showAdd && (
        <div className="space-y-1.5 rounded-[8px] border border-dq-line bg-dq-surface p-2">
          <div className="flex flex-wrap gap-1">
            {board.statusOptions.map((opt) => {
              const active = newStatusId === opt.id || (!newStatusId && newLabel === opt.label)
              const meta = getColorMeta(opt.color)
              const st = resolveOptionStage(opt)
              return (
                <button
                  key={opt.id}
                  type="button"
                  onClick={() => {
                    setNewLabel(opt.label)
                    setNewStatusId(opt.id)
                    if (st === 'closed' || st === 'planned') setNewOutcome('')
                  }}
                  className={`rounded-full px-2 py-0.5 text-[10.5px] font-medium cursor-pointer transition-colors ${
                    active
                      ? `${meta.pillClass} font-semibold ring-1 ring-current/35`
                      : 'border border-dq-line bg-dq-canvas text-dq-secondary hover:text-dq-ink'
                  }`}
                >
                  {opt.label}
                </button>
              )
            })}
          </div>
          <div className="flex items-center gap-1.5">
            <div className="w-[128px] shrink-0">
              <FeishuDateTimePicker
                value={newDate}
                placeholder="选择日期"
                allowClear={false}
                onChange={setNewDate}
              />
            </div>
            <DQInput
              value={newLabel}
              onChange={(e) => {
                const val = e.target.value
                setNewLabel(val)
                const hit = board.statusOptions.find((o) => o.label === val)
                setNewStatusId(hit ? hit.id : '')
              }}
              onKeyDown={(e) => {
                if (e.key === 'Enter' && !e.nativeEvent.isComposing) {
                  e.preventDefault()
                  addEntry()
                }
              }}
              placeholder="阶段名称"
              className="flex-1"
            />
          </div>
          <DQInput
            value={newNote}
            onChange={(e) => setNewNote(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === 'Enter' && !e.nativeEvent.isComposing) {
                e.preventDefault()
                addEntry()
              }
            }}
            placeholder="备注"
            className="!py-1 !text-[11.5px]"
          />
          {candidates.length > 0 && (
            <div className="flex items-center gap-1.5 text-[11px] text-dq-secondary">
              <FileText className="h-3 w-3 shrink-0" />
              <span className="shrink-0">关联面经</span>
              <select
                value={newPersonalInterviewId}
                onChange={(e) => setNewPersonalInterviewId(e.target.value)}
                className="min-w-0 flex-1 rounded-[6px] border border-dq-line bg-dq-canvas px-2 py-1 text-[11.5px] text-dq-ink outline-none"
              >
                <option value="">不关联</option>
                {candidates.map((pi) => (
                  <option key={pi.id} value={pi.id}>
                    {formatPersonalInterviewPickerLabel(pi)}
                  </option>
                ))}
              </select>
            </div>
          )}
          <div className="flex items-center justify-between gap-2">
            <div>
              {showAddOutcome && (
                <TimelineOutcomePicker value={newOutcome} onChange={setNewOutcome} isOfferStage={addIsOffer} />
              )}
            </div>
            <DQButton prominent disabled={!newLabel.trim()} onClick={addEntry}>
              添加
            </DQButton>
          </div>
        </div>
      )}
    </div>
  )
}

function TimelineOutcomePicker({
  value,
  onChange,
  isOfferStage = false,
}: {
  value: TimelineOutcome
  onChange: (v: TimelineOutcome) => void
  isOfferStage?: boolean
}) {
  const items: Array<{ id: TimelineOutcome; label: string; color: string }> = isOfferStage
    ? [
        { id: '', label: '已获Offer', color: 'green' },
        { id: 'pending', label: '待发/审批', color: 'amber' },
        { id: 'pass', label: '已接受', color: 'green' },
        { id: 'fail', label: '审批未过', color: 'red' },
        { id: 'declined', label: '已拒Offer', color: 'gray' },
      ]
    : [
        { id: '', label: '进行中', color: 'gray' },
        { id: 'pending', label: '待结果', color: 'amber' },
        { id: 'pass', label: '通过', color: 'green' },
        { id: 'fail', label: '挂', color: 'red' },
        { id: 'declined', label: '已拒绝', color: 'gray' },
      ]
  return (
    <div className="flex flex-wrap items-center gap-1">
      {items.map((it) => {
        const active = value === it.id
        const meta = getColorMeta(it.color)
        return (
          <button
            key={it.id || 'neutral'}
            type="button"
            onClick={() => onChange(it.id)}
            className={`rounded-full px-2 py-0.5 text-[10.5px] cursor-pointer transition-colors ${
              active
                ? `${meta.pillClass} font-semibold ring-1 ring-current/35`
                : 'border border-dq-line bg-dq-surface text-dq-secondary hover:text-dq-ink'
            }`}
          >
            {it.label}
          </button>
        )
      })}
    </div>
  )
}

function PropRow({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div className="flex items-center gap-2.5">
      <span className="w-[66px] shrink-0 text-[11.5px] text-dq-secondary">{label}</span>
      <div className="min-w-0 flex-1 text-dq-ink">{children}</div>
    </div>
  )
}
