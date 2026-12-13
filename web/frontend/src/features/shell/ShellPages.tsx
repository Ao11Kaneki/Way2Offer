import { useState } from 'react'
import {
  BookOpen,
  ChevronDown,
  Coffee,
  Crosshair,
  MessageSquareMore,
  Plus,
  StickyNote,
  Target,
} from 'lucide-react'
import {
  DQButton,
  DQCard,
  DQDialog,
  DQInput,
  DQPager,
  DQSegmented,
  EmptyState,
  FieldLabel,
  PageHeader,
  ProgressBar,
  StatusLegend,
} from '@/components/dq'
import { useAppStore, useT } from '@/stores/useAppStore'

export function WorkspaceShellPage() {
  const language = useAppStore((s) => s.language)
  const t = useT()
  const showToast = useAppStore((s) => s.showToast)
  const [filter, setFilter] = useState<'all' | 'todo'>('all')
  const [dialogOpen, setDialogOpen] = useState(false)

  return (
    <div className="h-full overflow-y-auto bg-dq-canvas">
      <div className="mx-auto flex max-w-[1080px] flex-col gap-[10px] px-[22px] py-[16px]">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="flex items-center gap-3">
            <button
              type="button"
              onClick={() => showToast(t('目标切换胶囊将在 Step 2 接入真实多目标数据', 'Goal picker connects in Step 2'))}
              className="inline-flex items-center gap-2 rounded-full border border-[color-mix(in_srgb,var(--dq-accent)_16%,transparent)] bg-[linear-gradient(90deg,var(--dq-soft),color-mix(in_srgb,var(--dq-accent)_5%,transparent))] py-[3px] pr-[11px] pl-[6px] cursor-pointer transition-colors hover:border-[color-mix(in_srgb,var(--dq-accent)_32%,transparent)]"
            >
              <span className="flex h-[20px] w-[20px] items-center justify-center rounded-full bg-dq-accent-fill text-white">
                <Crosshair className="h-[10px] w-[10px]" />
              </span>
              <span className="text-[16px] font-semibold tracking-[-0.5px] text-dq-goal-title">
                {t('我的学习', 'My Study')}
              </span>
              <ChevronDown className="h-3 w-3 text-dq-secondary" />
            </button>
            <span className="dq-tabular text-[12px] text-dq-secondary">
              {new Date().toLocaleDateString(language === 'en' ? 'en-US' : 'zh-CN', {
                month: 'long',
                day: 'numeric',
                weekday: 'short',
              })}
            </span>
          </div>

          <div className="flex items-center gap-2.5">
            <DQButton
              icon={<Coffee className="h-3.5 w-3.5" />}
              onClick={() => showToast(t('请假与休息日将在 Step 3 接入', 'Leave & Rest arrive in Step 3'))}
            >
              {t('请假/休息', 'Leave / Rest')}
            </DQButton>
            <DQButton
              prominent
              icon={<Plus className="h-3.5 w-3.5" />}
              onClick={() => setDialogOpen(true)}
            >
              {t('新建待办', 'New task')}
            </DQButton>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2.5">
          <div className="flex min-h-[44px] flex-1 items-center gap-3 rounded-[12px] bg-[color-mix(in_srgb,var(--dq-soft)_58%,transparent)] px-3 py-2 text-[11px]">
            <span className="dq-tabular font-medium text-dq-secondary">
              {t('设计系统视觉校验 · Step 1 底座就绪', 'Design System Verification · Step 1 Shell Ready')}
            </span>
            <span className="h-[20px] w-px bg-dq-line" />
            <div className="flex flex-wrap items-baseline gap-3">
              <span className="text-dq-secondary">
                {t('已学习', 'Studied')}{' '}
                <strong className="dq-tabular text-[19px] font-semibold text-dq-accent">0</strong>
              </span>
              <span className="text-dq-secondary">
                {t('达标', 'Met')}{' '}
                <strong className="dq-tabular text-[14px] font-semibold text-dq-accent">0</strong>
              </span>
              <span className="text-dq-secondary">
                {t('优秀', 'Excellent')}{' '}
                <strong className="dq-tabular text-[14px] font-semibold text-dq-success">0</strong>
              </span>
              <span className="text-dq-secondary">
                {t('请假', 'Leave')}{' '}
                <strong className="dq-tabular text-[14px] font-semibold text-dq-warning">0</strong>
              </span>
              <span className="text-dq-secondary">
                {t('休息', 'Rest')}{' '}
                <strong className="dq-tabular text-[14px] font-semibold text-dq-rest">0</strong>
              </span>
            </div>
          </div>

          <DQCard className="flex items-center gap-2.5 px-3 py-2">
            <div className="w-[100px] space-y-1">
              <div className="flex justify-between text-[11px]">
                <span className="text-dq-secondary">{t('今日基本量', "Today's baseline")}</span>
                <span className="dq-tabular font-semibold text-dq-ink">0%</span>
              </div>
              <ProgressBar value={0.35} />
            </div>
          </DQCard>
        </div>

        <div className="flex items-center justify-between pt-1">
          <DQSegmented
            value={filter}
            onChange={setFilter}
            options={[
              { value: 'all', title: t('全部', 'All') },
              { value: 'todo', title: t('未完成', 'Incomplete') },
            ]}
          />
          <DQPager
            title={t('2026年12月', 'Dec 2026')}
            currentTitle={t('本月', 'This month')}
            isCurrent
            onPrevious={() => showToast(t('月历切换将在 Step 3 接入', 'Calendar navigation in Step 3'))}
            onNext={() => {}}
            onCurrent={() => {}}
          />
        </div>

        <DQCard className="px-4 py-2">
          <EmptyState
            icon={<Target className="h-[22px] w-[22px] stroke-[1.6]" />}
            title={t('工作台外壳已按 1:1 设计令牌就绪', 'Workspace shell ready with 1:1 design tokens')}
            subtitle={t(
              'Step 2 将接入 Go 领域引擎与真实每日任务列表、目标管理及 340+ 黄金单测对拍。',
              'Step 2 wires the Go domain engine, real daily tasks, goals, and golden test parity.',
            )}
            button={t('预览弹窗组件', 'Preview Dialog')}
            onAction={() => setDialogOpen(true)}
          />
        </DQCard>

        <DQCard className="px-3 py-2.5">
          <StatusLegend
            items={[
              { status: 'complete', label: t('达标', 'Met') },
              { status: 'excellent', label: t('优秀', 'Excellent') },
              { status: 'missed', label: t('未达标', 'Missed') },
              { status: 'leave', label: t('请假', 'Leave') },
              { status: 'rest', label: t('休息', 'Rest') },
            ]}
          />
        </DQCard>
      </div>

      <DQDialog
        open={dialogOpen}
        title={t('新建待办（Step 1 弹窗样式预览）', 'New task (Step 1 Dialog Preview)')}
        onClose={() => setDialogOpen(false)}
        width={600}
        footer={
          <>
            <DQButton onClick={() => setDialogOpen(false)}>{t('取消', 'Cancel')}</DQButton>
            <DQButton
              prominent
              onClick={() => {
                setDialogOpen(false)
                showToast(t('弹窗交互与按键 Esc 关闭验证通过', 'Dialog & Esc key verified'))
              }}
            >
              {t('确认', 'Save')}
            </DQButton>
          </>
        }
      >
        <div className="space-y-3">
          <div className="space-y-1.5">
            <FieldLabel title={t('任务名称', 'Task name')} />
            <DQInput placeholder={t('例如：LeetCode 每日刷题', 'e.g. Daily LeetCode practice')} />
          </div>
          <p className="text-[12px] text-dq-secondary">
            {t(
              '此窗口用于 Step 1 视觉与焦点动效验收，完整表单与后端持久化将在 Step 2 实现。',
              'Preview window for Step 1 visual verification. Full task form & Go persistence ship in Step 2.',
            )}
          </p>
        </div>
      </DQDialog>
    </div>
  )
}

export function PlaceholderRoutePage({
  kind,
}: {
  kind: 'goals' | 'interview' | 'library' | 'notes'
}) {
  const t = useT()
  const showToast = useAppStore((s) => s.showToast)

  const meta = {
    goals: {
      title: t('学习目标', 'Goals'),
      subtitle: t('多目标学习工作区、阶段管理与目标日志', 'Multi-goal workspaces, phases & journal'),
      cardTitle: t('Step 2 即将上线', 'Coming in Step 2'),
      cardSubtitle: t('将完整迁移多目标切换、阶段仪表盘与独立目标日志。', 'Full goal switching, phase dashboard, and goal journals.'),
      icon: <Crosshair className="h-[22px] w-[22px] stroke-[1.6]" />,
    },
    interview: {
      title: t('模拟面试', 'Interview'),
      subtitle: t('题库模拟、自由 AI 面试与复盘中心', 'Bank practice, free AI interviews & review hub'),
      cardTitle: t('Step 5 即将上线', 'Coming in Step 5'),
      cardSubtitle: t('将接入 15 服务商 AI 代理、流式自由面试与统一评分。', '15-provider AI proxy, streaming interviews & rubric grading.'),
      icon: <MessageSquareMore className="h-[22px] w-[22px] stroke-[1.6]" />,
    },
    library: {
      title: t('知识库', 'Library'),
      subtitle: t('三栏题库、全景文档、简历 PDF 与算法榜单', '3-pane bank, panoramic docs, PDF & algorithms'),
      cardTitle: t('Step 4 即将上线', 'Coming in Step 4'),
      cardSubtitle: t('将复刻三栏分割、多标签全景文档、PDF 简历与 CodeTop/Hot100。', '3-pane split, panoramic Markdown, PDF resumes & CodeTop/Hot100.'),
      icon: <BookOpen className="h-[22px] w-[22px] stroke-[1.6]" />,
    },
    notes: {
      title: t('便签', 'Notes'),
      subtitle: t('按日沉淀学习疑问与 Agent 提问', 'Daily quick notes & Agent prompts'),
      cardTitle: t('Step 4 即将上线', 'Coming in Step 4'),
      cardSubtitle: t('将复刻按日分组便签、Agent 提示词生成与独立悬浮窗。', 'Daily grouped notes, Agent prompt builder & floating windows.'),
      icon: <StickyNote className="h-[22px] w-[22px] stroke-[1.6]" />,
    },
  }[kind]

  return (
    <div className="h-full overflow-y-auto bg-dq-canvas">
      <div className="mx-auto max-w-[1080px] space-y-4 px-[22px] py-[16px]">
        <PageHeader title={meta.title} subtitle={meta.subtitle} />
        <DQCard>
          <EmptyState
            icon={meta.icon}
            title={meta.cardTitle}
            subtitle={meta.cardSubtitle}
            button={t('验证保活切换', 'Verify KeepAlive')}
            onAction={() =>
              showToast(t(`当前位于「${meta.title}」，KeepAlive 路由壳运行正常`, `Active route: ${meta.title}`))
            }
          />
        </DQCard>
      </div>
    </div>
  )
}
