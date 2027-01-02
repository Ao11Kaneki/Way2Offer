import type { LibrarySnapshot } from '@/lib/libraryTypes'

export const domains = {
  backend: '后端 / 分布式',
  'ai-agent': 'AI / Agent',
  frontend: '前端 / Web',
  client: '客户端 / 移动端',
  general: '通用项目',
}
export const stages = ['1. 测绘大纲', '2. 生成文档', '3. 写入题库', '一步全流程', '增量同步更新']
export const defaults = (experience = false) => ({
  id: '',
  stage: stages[0],
  domain: 'backend',
  count: experience ? 12 : 15,
  svg: true,
  mode: '文档 + 题库',
  focus: '',
  mix: '实战均衡',
  resume: true,
})
export const importDefaults = {
  ids: [] as string[],
  link: true,
  preview: true,
  batch: 20,
  preserve: true,
  svg: false,
  missing: true,
  project: '',
}
export type KnowledgePromptMode = 'optimize' | 'oral' | 'new'
export const knowledgeDefaults = {
  mode: 'optimize' as KnowledgePromptMode,
  memo: false,
  skip: true,
  role: '',
  count: 30,
  focus: '',
}
export type Scenario = 'project' | 'experience' | 'knowledge' | 'interview' | 'bulk' | 'refactor'

function describe(s: LibrarySnapshot, experience: boolean, id = '') {
  const entities = experience ? s.bank.experiences : s.bank.projects
  return entities
    .filter((e) => !id || e.id === id)
    .map((e) => {
      const docs = experience
        ? s.experienceDocs.filter((d) => d.experience_id === e.id)
        : s.projectDocs.filter((d) => d.project_id === e.id)
      const questions = s.bank.questions.filter((q) => (experience ? q.experience_id : q.project_id) === e.id)
      const path = experience ? e.workspace_root : e.source_root
      return [
        e.name,
        'ID ' + e.id,
        '前缀 ' + e.prefix,
        path || '路径待确认',
        experience ? '保密级别 ' + (e.confidentiality || 'sanitized') : '',
        docs.map((d) => d.title).join('、'),
        questions.length + ' 题',
        e.last_synced_commit || e.last_synced_at,
      ]
        .filter(Boolean)
        .join(' · ')
    })
    .join('\n')
}

export function promptFor(
  s: LibrarySnapshot,
  scenario: Scenario,
  b: ReturnType<typeof defaults>,
  i: typeof importDefaults,
  k: typeof knowledgeDefaults,
  personal: boolean,
) {
  const bank = s.bank
  const header =
    '请在 Way2Offer 资料库「' +
    s.libraryDir +
    '」中工作。如路径为容器路径，使用对应挂载目录，先确认 data/bank.json 所在位置。完整阅读 AGENT.md、资料格式.md、schemas/bank.schema.json 和现有题库。保留原题号、练习历史、背诵选择及其他未涉及数据。'
  const verify =
    '写入前备份到 data/backups/，不手写 .export-pending.json。完成后运行 python3 tools/library.py validate，汇报变更和校验结果，提醒我刷新题库。'
  const linkage =
    '保持通用 answer 与 memorization_answer 纯净；仅在源码或脱敏材料证实技术落点时，按 AGENT.md 将实战片段写入结构化 practice_links（含 kind、entity_id、entity_name、content、oral_hook、question_ids）并同步 linked_project_ids / linked_experience_ids，不改八股分类。'
  const lines = [header]
  if (scenario === 'interview') {
    if (personal) {
      const entityLines = [
        ...bank.projects.map((p) => `- 项目：「${p.name}」（id: ${p.id}）`),
        ...bank.experiences.map((e) => `- 实习/正职：「${e.name}」（id: ${e.id}）`),
      ]
      lines.push(
        '完整读取并执行 .agents/skills/way2offer-import/SKILL.md 中的「个人真实面经」独立流程，业务规则以库内 AGENT.md 与资料格式.md 为准。仅更新资料库。',
        '我的真实面经（个人面经），必须严格遵守以下逻辑：\n1. 问题全部独立保留在 personal_interviews[].items[] 中，只做关联知识库内已有题的逻辑（严禁新建题库题、严禁改写已有题库答案）；知识库中暂无对应题的问题也照常保留（linked_question_ids: []）。\n2. 先把原面经里的全部问题逐条提取出来，连同下方已登记项目/经历列表一起展示给我，请我先明确标记「哪些题关联了哪些项目/经历」。\n3. 待我标记完成后，再按我的标记检索并关联知识库内已有题号（写入每题的 project_ids / experience_ids 与 linked_question_ids），被关联题自动累计个人面经次数并在排序中优先级最高（置顶）。',
        entityLines.length ? '当前已登记项目与经历：\n' + entityLines.join('\n') : '',
        '使用个人面经 v2 导入包格式（source.is_personal: true，补齐 company、role、round、interview_date、project_review_status: "confirmed" 与 items[]），依次运行：\n1) python3 tools/library.py import <导入包路径> --personal --dry-run\n2) python3 tools/library.py import <导入包路径> --personal --preview-token <预览返回的令牌>\n3) python3 tools/library.py validate 与 python3 tools/library.py finalize，通过后提醒我刷新。',
        '以下是本次面经：',
      )
    } else {
      lines.push(
        '完整读取并执行 .agents/skills/way2offer-import/SKILL.md，业务规则以库内 AGENT.md 为准。仅更新资料库。按 templates/导入包.json 生成 workflow_version: 2 的导入包，保留脱敏 source.name、raw_text，coverage 逐条对应原文，记录每题 review。每题用 python3 tools/library.py search 检索至少三组关键词，再按语义核对旧题和别名，复用已有题号。',
        '他人面经。仅提炼通用八股和算法，不归档个人面经，不新增、匹配或累计项目与实习/正职题。不要声明个人或项目、经历归属。',
        '先运行 python3 tools/library.py import <导入包路径> --dry-run',
        i.preview ? '展示新增、复用、跳过与待核验明细，等我批准后再正式入库。' : '预览无误后继续，遇到歧义先确认。',
        '使用完全相同的包执行 python3 tools/library.py import <导入包路径> --preview-token <预览返回的令牌>。如输入变化须重新预览。先 validate，逐题读回核对单一背诵版答案、来源和证据，无法核验时保留待处理并说明原因。全部通过后运行 python3 tools/library.py finalize 和 python3 tools/library.py validate，通过后提醒我刷新。',
      )
      if (i.link && (bank.projects.length || bank.experiences.length)) lines.push(linkage)
      lines.push('以下是本次面经：')
    }
  } else if (scenario === 'bulk') {
    lines.push(
      '批量整理存量题库。按标题和别名跨库语义去重，保留原题号，新增题 seen_in 为空数组，不伪造面试记录。归属未选时自动识别，未知项目先确认。',
      ...[...bank.projects, ...bank.experiences]
        .filter((e) => !i.ids.length || i.ids.includes(e.id))
        .map((e) => e.name + ' · ' + e.id),
      i.preserve ? '保留原笔记正确内容并补全缺失答案。' : '按单一背诵版规范重写答案。',
      '按主题每批最多 ' +
        i.batch +
        ' 题，每批 validate 通过再继续。保留现有 topic_catalog 依赖，项目和经历逐题核验。',
      i.link ? linkage : '',
      verify,
      '以下是存量笔记或文件路径：',
    )
  } else if (scenario === 'refactor') {
    lines.push(
      '按 .agents/skills/way2offer-project-bootstrap/SKILL.md 和 templates/项目学习文档模板.md 改造已有学习文档。核对真实源码与原文，保留有效内容、相对图片路径、文档 ID，登记 data/project-docs.json，源码仓库内对应副本同步更新。',
      describe(s, false, i.project),
      i.missing ? '将缺失考点核验后补入题库。' : '只改文档，不改题库。',
      i.svg ? '补充手写动画 SVG。' : '仅用 Mermaid 和文字。',
      verify,
      '运行 python3 tools/library.py validate --check-doc-coverage。以下是文档路径：',
    )
  } else if (scenario === 'knowledge') {
    lines.push(
      k.mode === 'new'
        ? '从 0 生成 ' +
            k.count +
            ' 道高频岗位八股，岗位为 ' +
            (k.role || '按技术栈推断或先向我确认') +
            '。按 AGENT.md「双层答案规范」同步写齐 answer（详细解析）与 memorization_answer（约 220-320 字口语当量的第一人称口述速答，约 1 分钟说完、带关键机制细节、忌大纲体），按 topic_catalog 分类，跨库去重，不虚构出现次数。'
        : k.mode === 'oral'
          ? '为已有八股增量补齐 memorization_answer（约 220-320 字口语当量、约 1 分钟说完的第一人称自然口语速答：1 句总括 + 自然串联核心机制与关键参数/命令细节 + 1 句收口/引追问钩子，忌大纲体与电报体），严格保留原题 answer、answer_optimized、题号与全部历史字段不变。' +
              (k.memo ? '仅处理 memorization_bank_ids 内八股。' : '范围为全部八股。') +
              (k.skip ? '跳过已有非空 memorization_answer 的题，单独点名除外。' : '包含已有口述速答的题。')
          : '按 AGENT.md「双层答案规范」优化已有八股，同步写齐 answer（详细解析）与 memorization_answer（约 220-320 字口语当量的第一人称口述速答，带关键机制细节），移除旧 boundaries，保留题号与历史，写入 answer_optimized 和 answer_optimized_at。' +
              (k.memo ? '仅处理 memorization_bank_ids 内八股。' : '范围为全部八股。') +
              (k.skip
                ? '跳过 answer_optimized 为 true 或有 answer_optimized_at 的题，单独点名除外。'
                : '包含已优化题目。'),
      k.mode === 'oral' ? '' : describe(s, false, b.id),
      k.mode === 'oral' ? '' : describe(s, true),
      k.mode === 'oral' ? '' : linkage,
      k.focus,
      verify,
    )
  } else {
    const exp = scenario === 'experience'
    const kind = exp ? 'experience' : 'project'
    const folder = exp ? '实习正职文档' : '项目文档'
    const docs =
      '依据真实材料生成全景文档。' +
      (exp
        ? '参考 templates/实习正职复盘文档模板.md 的细节深度与排版规范，但严格按输入素材的真实业务与技术脉络自由定制章节架构（严禁复刻项目文档“置身事内/置身事外”结构，不强凑不存在的章节）。对齐项目文档的可视化与细节标准：配脱敏 Mermaid 架构/链路/时序图、核心机制反问与 Trade-off、素材含脱敏代码或配置时摘录 3-8 行配单行注释、每块末尾附指标/状态速查小表、严守五级标题与空行规范，并以标准 > 📌 **面试呼应** 卡片 100% 覆盖全部活跃题号。'
        : '按 templates/项目学习文档模板.md，用同一个业务案例贯穿主链路，标注真实代码位置，附关键代码与状态速查表。第二部分含模块边界、核心机制对比、排障速查、宏观视角与业务 Leader 面复盘（立项需求分析、调研选型、踩坑防线、量化口径、复盘方法论）和项目通用与高阶问题。') +
      '按 schemas/' +
      kind +
      '-docs.schema.json 登记至 data/' +
      kind +
      '-docs.json。copied 模式 stored_file 相对 ' +
      folder +
      '/，包含 added_at。保留已有 ID 和图片路径。'
    const write = exp
      ? '严格按 AGENT.md「双层答案规范」生成 ' +
        b.count +
        ' 道「实习/正职」题，同步写齐 memorization_answer（口述速答：约 220-320 字口语当量第一人称自然口语短段，约 1 分钟说完、忌大纲体）、answer（详细解析：300-900 字，末尾附 **注意** 或 **复盘**）与至少 2 条深挖追问 followups，逐题核验写入 data/bank.json，已有文档按 > 📌 **面试呼应** 格式覆盖全部活跃题号。'
      : '按双层答案规范生成 ' +
        b.count +
        ' 道题（兼顾微观主链路与业务 Leader 面宏观题型：立项需求、调研选型、踩坑防线、量化结果、项目复盘），逐题核验，写入 data/bank.json，已有文档按 > 📌 **面试呼应** 格式覆盖全部活跃题号。'
    lines.push(
      '使用 .agents/skills/way2offer-' +
        kind +
        '-bootstrap/SKILL.md 和 .agents/skills/way2offer-project-bootstrap/profiles/' +
        b.domain +
        '.md。',
      describe(s, exp, b.id) || '先确认名称、前缀与路径并登记。',
      exp
        ? '遵守保密级别并区分团队成果与个人职责。侧重' + b.mix + '。' + (b.resume ? '核对简历防止夸大。' : '')
        : '依据 source_root 真实源码取证，标明文件、方法和行号。',
      b.stage,
    )
    const tasks = [
      exp
        ? '仅测绘输入素材，按素材脉络自由定制最契合的文档章节架构（不复刻“置身事内/置身事外”结构），同步规划 Mermaid 链路/时序图、动画 SVG 落点与 ' +
          b.count +
          ' 个考点及待确认事实清单，保存至 ' +
          folder +
          '/<名称>-测绘大纲.md，不改题库，等待确认。'
        : '仅测绘主链路与宏观资料，一次性规划 ' + b.count + ' 个考点（兼顾微观主链路与业务 Leader 面宏观题型），保存至 ' + folder + '/<名称>-测绘大纲.md，不改题库，等待确认。',
      docs + '只生成文档，不改题库。',
      write,
      '先测绘，再执行「' +
        b.mode +
        '」。' +
        (b.mode !== '仅题库' ? docs : '') +
        (b.mode !== '仅文档' ? write : ''),
      '对照 ' +
        (exp ? 'last_synced_at 和工作区变更' : 'last_synced_commit 和 git diff') +
        ' 增量更新。保留未变题，复用原 ID，user_edited 先确认，' +
        (exp ? '既有实习/正职题若缺少 memorization_answer 口述速答须同步按双层答案规范补齐，' : '') +
        '新题 id 和 display_number 分别从当前最大值递增' +
        (exp ? '（写齐口述速答、详细解析与追问）' : '') +
        '，失效题标 status 为 deprecated 并移除相应卡片。复用文档 ID，仅更新受影响章节和配图（清理废弃 SVG），复核已优化的联动八股，更新同步基线、updated_at。',
    ]
    lines.push(
      tasks[stages.indexOf(b.stage)],
      b.stage === stages[0] || b.stage === stages[1] || (b.stage === stages[3] && b.mode !== '仅题库')
        ? b.svg
          ? '开启手写动画 SVG：参考 templates/assets/ 示范图手写纯标准脱敏循环动画 SVG，放在同级 assets/，Markdown 用 ./assets/xxx.svg 引用。'
          : '仅使用纵向 Mermaid 链路/时序图与文本表格。'
        : '',
      b.focus,
      verify,
      b.stage !== stages[0] ? '运行 python3 tools/library.py validate --check-doc-coverage，核对活跃题覆盖。' : '',
    )
  }
  return lines.filter(Boolean).join('\n\n')
}
