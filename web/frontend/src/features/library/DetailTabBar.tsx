import { useEffect, useState } from 'react'
import { BookOpen, Briefcase, Code2, FileSearch, FileText, UserSquare2, X } from 'lucide-react'
import {
  externalInterviewDisplayTitle,
  personalInterviewTitle,
  questionDisplayID,
  type BankQuestion,
  type ExperienceDoc,
  type ExternalInterviewSummary,
  type PersonalInterview,
  type ProjectDoc,
  type ResumeItem,
} from '@/lib/libraryTypes'
import { detailTabKey, type DetailTab } from '@/stores/useLibraryStore'
import { useHorizontalMouseScroll } from '@/lib/useHorizontalMouseScroll'

interface DetailTabBarProps {
  tabs: DetailTab[]
  activeTabKey: string | null
  questionsById: Map<string, BankQuestion>
  projectDocsById: Map<string, ProjectDoc>
  experienceDocsById: Map<string, ExperienceDoc>
  personalInterviewsById?: Map<string, PersonalInterview>
  externalInterviewsById?: Map<string, ExternalInterviewSummary>
  resumesById?: Map<string, ResumeItem>
  onSelect: (key: string) => void
  onClose: (key: string) => void
  onCloseOthers: (key: string) => void
  onCloseRight: (key: string) => void
  onCloseAll: () => void
  onMove: (from: number, to: number) => void
}

export function DetailTabBar({
  tabs,
  activeTabKey,
  questionsById,
  projectDocsById,
  experienceDocsById,
  personalInterviewsById,
  externalInterviewsById,
  resumesById,
  onSelect,
  onClose,
  onCloseOthers,
  onCloseRight,
  onCloseAll,
  onMove,
}: DetailTabBarProps) {
  const [dragIdx, setDragIdx] = useState<number | null>(null)
  const [ctxMenu, setCtxMenu] = useState<{ key: string; idx: number; x: number; y: number } | null>(null)
  const hScroll = useHorizontalMouseScroll<HTMLDivElement>(false)

  useEffect(() => {
    if (!ctxMenu) return
    const close = () => setCtxMenu(null)
    window.addEventListener('click', close)
    return () => window.removeEventListener('click', close)
  }, [ctxMenu])

  if (tabs.length === 0) return null

  return (
    <div
      ref={hScroll.ref}
      className="relative flex h-[36px] shrink-0 items-center overflow-x-auto border-b border-dq-line bg-[color-mix(in_srgb,var(--dq-surface)_55%,transparent)] px-2.5 gap-1"
    >
      {tabs.map((tab, idx) => {
        const key = detailTabKey(tab)
        const isActive = key === activeTabKey
        let title = '标签'
        let tooltip = ''
        let icon = <BookOpen className="h-[11px] w-[11px] shrink-0" />

        if (tab.kind === 'projectDoc') {
          const doc = projectDocsById.get(tab.id)
          title = doc?.title ?? '项目文档'
          tooltip = title
          icon = <FileText className="h-[11px] w-[11px] shrink-0" />
        } else if (tab.kind === 'experienceDoc') {
          const doc = experienceDocsById.get(tab.id)
          title = doc?.title ?? '实习/正职文档'
          tooltip = title
          icon = <Briefcase className="h-[11px] w-[11px] shrink-0" />
        } else if (tab.kind === 'personalInterview') {
          const pi = personalInterviewsById?.get(tab.id)
          title = pi ? personalInterviewTitle(pi) : '个人面经'
          tooltip = pi?.role ? `${title} · ${pi.role}` : title
          icon = <UserSquare2 className="h-[11px] w-[11px] shrink-0" />
        } else if (tab.kind === 'externalInterview') {
          const ext = externalInterviewsById?.get(tab.id)
          title = ext ? externalInterviewDisplayTitle(ext) : '外部面经'
          tooltip = ext?.name ?? title
          icon = <FileSearch className="h-[11px] w-[11px] shrink-0" />
        } else if (tab.kind === 'resume') {
          const r = resumesById?.get(tab.id)
          title = r?.title ?? '个人简历'
          tooltip = r ? `${r.title} · ${r.file_extension.toUpperCase()}` : title
          icon = <FileText className="h-[11px] w-[11px] shrink-0" />
        } else {
          const q = questionsById.get(tab.id)
          if (q) {
            const did = questionDisplayID(q)
            title = did ? `${did} ${q.title}` : q.title
            tooltip = `${did} · ${q.title}`
            icon =
              q.section === '算法' ? (
                <Code2 className="h-[11px] w-[11px] shrink-0" />
              ) : (
                <BookOpen className="h-[11px] w-[11px] shrink-0" />
              )
          }
        }

        return (
          <div
            key={key}
            draggable
            onDragStart={() => setDragIdx(idx)}
            onDragOver={(e) => {
              e.preventDefault()
              if (dragIdx !== null && dragIdx !== idx) {
                onMove(dragIdx, idx)
                setDragIdx(idx)
              }
            }}
            onDragEnd={() => setDragIdx(null)}
            onContextMenu={(e) => {
              e.preventDefault()
              setCtxMenu({ key, idx, x: e.clientX, y: e.clientY })
            }}
            title={tooltip}
            className={[
              'group flex h-[26px] shrink-0 items-center gap-1 rounded-[7px] border pl-2 pr-1 text-[11.5px] transition-colors select-none',
              isActive
                ? 'border-[color-mix(in_srgb,var(--dq-accent)_35%,transparent)] bg-dq-surface text-dq-ink font-semibold shadow-[0_1px_2px_rgba(0,0,0,0.04)]'
                : 'border-transparent bg-transparent text-dq-secondary hover:border-dq-line hover:bg-dq-track/60',
            ].join(' ')}
          >
            <button
              type="button"
              onClick={() => onSelect(key)}
              className="flex items-center gap-1.5 min-w-0 cursor-pointer"
            >
              <span className={isActive ? 'text-dq-accent' : 'text-dq-secondary'}>{icon}</span>
              <span className="max-w-[165px] truncate">{title}</span>
            </button>
            <button
              type="button"
              onClick={(e) => {
                e.stopPropagation()
                onClose(key)
              }}
              title="关闭标签页"
              className={[
                'flex h-[15px] w-[15px] items-center justify-center rounded-full text-dq-secondary hover:bg-dq-track hover:text-dq-ink cursor-pointer transition-opacity',
                isActive ? 'opacity-90' : 'opacity-35 group-hover:opacity-100',
              ].join(' ')}
            >
              <X className="h-2.5 w-2.5 stroke-[2.5]" />
            </button>
          </div>
        )
      })}

      {ctxMenu && (
        <div
          style={{
            left: Math.max(8, Math.min(ctxMenu.x, window.innerWidth - 172)),
            top: Math.max(8, Math.min(ctxMenu.y, window.innerHeight - 175)),
          }}
          className="fixed z-50 w-40 rounded-[10px] border border-dq-line bg-dq-surface p-1 text-[12px] text-dq-ink shadow-xl"
        >
          <button
            type="button"
            onClick={() => onClose(ctxMenu.key)}
            className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
          >
            关闭当前标签页
          </button>
          {tabs.length > 1 && (
            <>
              <button
                type="button"
                onClick={() => onCloseOthers(ctxMenu.key)}
                className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
              >
                关闭其他标签页
              </button>
              {ctxMenu.idx < tabs.length - 1 && (
                <button
                  type="button"
                  onClick={() => onCloseRight(ctxMenu.key)}
                  className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left hover:bg-dq-hover cursor-pointer"
                >
                  关闭右侧标签页
                </button>
              )}
              <div className="my-1 h-px bg-dq-line" />
              <button
                type="button"
                onClick={() => onCloseAll()}
                className="flex w-full rounded-[6px] px-2.5 py-1.5 text-left text-dq-danger hover:bg-dq-hover cursor-pointer"
              >
                关闭全部标签页
              </button>
            </>
          )}
        </div>
      )}
    </div>
  )
}
