---
name: way2offer-project-bootstrap
description: 根据已登记项目的真实源代码，按所选领域专精规则（后端、AI/Agent、前端、客户端、通用）分阶段或一步生成互嵌题号的「系统全景学习文档」与专属项目面试题库，并自动登记以支持 Obsidian 双链同步。
---

# Way2Offer 项目源码建库与全景文档 Skill

本 Skill 适用于**任意编程项目**，并配套 5 份领域专精指南（位于本目录 `profiles/` 下）：
- `profiles/backend.md`（后端 / 分布式）
- `profiles/ai-agent.md`（AI / Agent / RAG）
- `profiles/frontend.md`（前端 / Web 全栈）
- `profiles/client.md`（客户端 / 移动端）
- `profiles/general.md`（通用编程项目）

## 定位资料库与前置准备（从项目仓库或资料库均可直接运行）

1. **定位正式资料库 `<LIB>`**：优先使用用户指定的资料库；其次检查当前目录及父目录是否含 `data/bank.json` 与 `tools/library.py`；否则默认使用 `~/Library/Application Support/Way2Offer/InterviewLibrary`。**不得把应用源码中的 `Sources/Way2Offer/Resources/InterviewAgent` 当作正式资料库。**
2. **读取库内规范**：执行前先读 `<LIB>/AGENT.md`（单答案排版、CommonMark 防裸星号、八股项目实战联动与原子写库规则）、`<LIB>/资料格式.md`、`schemas/bank.schema.json`、`schemas/project-docs.schema.json`，以及本 Skill 同级目录的 `profiles/<domain>.md`（未指定领域时根据项目源码自动识别并读取最匹配的一份）。
3. **未登记项目自动登记**：若用户在业务项目仓库直接调用本 Skill、且该项目尚未出现在 `<LIB>/data/bank.json` 的 `projects` 中，先向用户确认（或按目录名与大写字母/数字前缀 `^[A-Z][A-Z0-9]*$`，避开保留前缀 `BG`/`ALG`/`CT`/`PI` 及已有项目/经历前缀）稳定 `id`、`name`（禁止含 `/` 或 `:`）、`prefix` 与真实绝对路径 `source_root`（Monorepo 指向对应子项目目录），备份后写入 `projects` 再继续。
4. **以下所有资料库路径均以 `<LIB>` 为根**；校验命令固定在 `<LIB>` 下运行：`python3 "<LIB>/tools/library.py" validate`。

## 支持的执行阶段（推荐分 3 步执行，每步聚焦一件事、质量最稳）

1. **阶段 1 · 源码测绘与考点大纲**（`outline`）：
   - 只读目标项目 `source_root`（超大仓库优先聚焦核心入口、主业务模块、配置与核心测试，先列扫描范围），结合对应领域专精指南梳理端到端核心主链路（3–4 段旅程）与目标数量（默认 15 题，可由用户自定义）的核心面试考点规划。
   - 将大纲保存至 `<LIB>/项目文档/<项目名>-测绘大纲.md`（或直接输出给用户确认），**本阶段不修改 `bank.json` 与 `project-docs.json`**，便于用户先纠偏方向。
2. **阶段 2 · 系统全景学习文档**（`docs`）：
   - 参考 `<LIB>/项目文档/<项目名>-测绘大纲.md`（如存在）、`<LIB>/templates/项目学习文档模板.md`、`<LIB>/templates/mermaid-examples.md`（若开启 SVG 动画，再读 `<LIB>/templates/assets/` 示范图），结合真实源码撰写 `<LIB>/项目文档/<项目名>系统全景学习文档.md`。
   - 文档采用「开头 Obsidian 页内跳转目录 `## 目录`（标题禁反引号，使用 `[[#完整标题|显示名]]`）+ 第一部分置身之内（第一人称主链路旅程，每节写透真实源码落点、反问思考、异常/性能/边界兜底，末尾嵌 `📌 面试呼应 <PREFIX>-00X`）+ 第二部分置身事外（模块边界表、核心机制/状态机对比、排障速查表、验证与性能口径）」。
   - 图表规范：全景与旅程链路图用纵向 Mermaid `flowchart TD`（换行用 `<br/>`，特殊符号边标签加双引号 `|"..."|`）；若用户开启「生成动画 SVG」，旅程内机制单元手写纯标准循环动画 SVG（禁 `<foreignObject>`/`<script>`，存 `<LIB>/项目文档/assets/<prefix小写>-<两位序号>-<slug>.svg`，Markdown 用 `![图注](./assets/xxx.svg)` 引用）；若关闭动画 SVG，则用精简 Mermaid/文字图示替代，加快速度。
   - 完成后原子更新 `<LIB>/data/project-docs.json`（保留既有 `documents`，严格按 `schemas/project-docs.schema.json` 与 `资料格式.md` 写入：`mode: "copied"`、`stored_file: "<项目名>系统全景学习文档.md"`（**仅文件名，严禁带 `项目文档/` 前缀**）、`added_at`/`updated_at` 填 ISO-8601 时间戳、`source_commit` 记当前 Git HEAD SHA；不改用户业务源码仓库）。
3. **阶段 3 · 源码取证写入题库与验收**（`bank`）：
   - 严格依据真实源码（并对齐已生成的学习文档/大纲顺序与题号），生成目标数量的项目面试题写入 `<LIB>/data/bank.json`：
     - `id`：首次建库从 `<prefix>-001` 起递增；`display_number`：从 1 起与主链路 1:1 对应；`section`：`"项目"`；`project_id`：已登记项目 `id`；`seen_in`：`[]`。
     - `title`：**面试官真实提问口径，严禁在题干剧透内部实现方案、表名/文件名或状态值**；带技术名词的问法放 `aliases`。若 `<LIB>/data/resumes.json` 存在个人简历，优先读取排序第一份简历对齐项目要点、技术关键词与评测数字（纯文本环境无法读 PDF/图片时提示用户提供要点），确保面试官看简历能直接问到的点均有对应题干直击，且文档与题库一律以「独立完整开发的当前项目」视角撰写。
     - **高阶问题配比**：当目标题数 `>= 12` 时，在主链路专精题之后完整覆盖 6 类项目通用高阶问题；当目标题数 `< 12` 时，按主链路 60% / 高阶 40% 精选最核心的高阶问题（绝不因硬凑 6 题挤掉主链路题）：
       1. **动机与开源竞品对比**（为什么要做 `<项目名>`？和主流开源同类项目有何差异？）
       2. **踩坑与难点复盘**（踩过最深的坑或最大难点是什么？如何定位、对比方案并根治的？）
       3. **架构权衡与反过度设计**（有哪些关键架构 Trade-off？被质疑过度设计怎么回应？）
       4. **10–100 倍高并发瓶颈与分步扩容**（流量/并发涨 10–100 倍时瓶颈在哪？如何分步演进？）
       5. **局限、技术债与迭代规划**（当前最大的局限和技术债是什么？再给一个月优先改什么？）
       6. **AI 辅助开发与工程兜底**（开发时怎么用 AI 提效，又靠哪些自动化门禁防 Bug 和架构腐化？）
     - `answer`：遵循 `<LIB>/AGENT.md` 单答案规范（180–450 字、防裸星号），结论先行，并列用 `- **关键词**：说明`，流程用 `1. **阶段名**：说明`，真实代码符号用 `` `行内代码` ``，末尾 1 句 `**注意/边界**：...`。
     - `followups`：2 条深挖追问（针对漏洞、竞态、性能或极端故障，附 1–3 句精简背诵版源码事实回答）。
   - 写入前先在 `<LIB>/data/backups/` 备份 `data/bank.json`（保留既有题库、背诵题库与配置，使用临时文件原子替换；同时在 `projects[]` 写入当前 `last_synced_commit` 与 `last_synced_at`；**本流程不写 `data/.export-pending.json`**），完成后运行 `python3 "<LIB>/tools/library.py" validate` 确认题库与 `data/project-docs.json` 零报错，并核验文档内 `📌 面试呼应` 题号与 `bank.json` 1:1 一致。
   - **衔接下一步（八股联动）**：项目文档与项目题沉淀完成后，可直接以本项目真实技术栈与实现细节为锚点，按 `<LIB>/AGENT.md` 规范从 0 生成岗位高频八股，或为已有八股批量追加 `**项目实战联动（<项目名>）**`，并在被联动八股题写入 `"linked_project_ids": ["<project_id>"]` 以便后续项目变更时定点复核。
4. **一步全流程**（`allInOne`）：首次建库时按顺序一次性执行阶段 1 → 2 → 3。
5. **项目更新后的增量同步**（`update` —— 已建库项目严禁直接覆盖重跑）：
   - **禁止覆盖重跑**：只要 `bank.json` 已存在该项目的题目或 `project-docs.json` 已登记该项目文档，项目代码演进后**必须走增量同步**，严禁重新从 `<prefix>-001` 覆写，避免历史复习记录（按 `question_id` 关联）错绑到新题。
   - **差异定位**：读取 `projects[]` 的 `last_synced_commit`；若 `source_root` 是 Git 仓库且旧 SHA 存在，先执行 `git diff --stat <old_sha>..HEAD` 与关键文件 diff（无 Git 或无旧 SHA 则全量比对现有文档/题库），向用户输出简要「变更影响清单」。
   - **文档增量修订**：复用 `project-docs.json` 既有文档 `id` 与文件路径，默认只修订受影响的旅程章节、表格与 Mermaid/SVG 图（清理被移除的旧 SVG 资产）；仅在架构推倒重写且经用户确认时，先归档旧文档再全量重绘。更新 `updated_at` 与 `source_commit`。
   - **题库四分类同步**：
     - **未受影响旧题**：原样保留 `id`、`display_number`、`answer`、`seen_in`、`personal_seen_in`、`archived_seen_in` 与 `memorization_bank_ids`；
     - **实现变化旧题**：**保留原 `id` 与全部历史字段**，仅按最新源码更新 `answer` 与 `followups`；若该题标有 `user_edited: true`，先展示修改对比经确认后再落盘；
     - **新增核心考点**：新题 `id` 编号与 `display_number` 一律从本项目当前**最大值 + 1** 递增分配（绝不复用已删/废弃编号）；
     - **源码已删除/废弃考点**：严禁硬删除被历史/收藏引用的题卡，统一写入 `"status": "deprecated"` 与 `"deprecated_reason": "<变更说明>"`（软件自动将其移出新出卷与到期提醒，同时完整保留历史复习与收藏引用）。
   - **联动八股定点复核**：扫描 `linked_project_ids` 包含本项目 `id`（或正文含 `**项目实战联动（<项目名>）**`）的八股题，即使已标 `answer_optimized: true`，也按最新源码核对联动段落是否过期并同步更新。完成后写回 `last_synced_commit`/`last_synced_at` 并运行 `validate`。

## 核心铁律
1. **绝不编造项目事实**：所有架构链路、代码符号、数据结构与评测数字必须能在 `source_root` 真实源码中定位到。
2. **严守密钥与隐私红线**：扫描源码时跳过 `.env*`、`*secret*`、`*.pem`/`*.key`、生产密码/Token、内网真实 IP/域名与客户真实 PII，绝不将其写入文档、SVG 或题库。
3. **绝不编造面经次数**：源码生成新题 `seen_in` 固定为 `[]`。
4. **默认只读用户业务源码**：文档默认保存在 `<LIB>/项目文档/` 下，不改动用户原仓库。
5. **严守 Schema 与校验**：所有写入必须符合 `schemas/bank.schema.json`、`schemas/project-docs.schema.json` 与 `资料格式.md`，并通过 `python3 "<LIB>/tools/library.py" validate`。
