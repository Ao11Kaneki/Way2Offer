import { BookOpen, MessageSquareMore, StickyNote } from 'lucide-react'
import { DQCard, EmptyState, PageHeader } from '@/components/dq'
import { useAppStore, useT } from '@/stores/useAppStore'

export function PlaceholderRoutePage({
  kind,
}: {
  kind: 'interview' | 'library' | 'notes'
}) {
  const t = useT()
  const showToast = useAppStore((s) => s.showToast)

  const meta = {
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
