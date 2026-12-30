---
name: way2offer-experience-bootstrap
description: 根据已登记实习/正职经历的工作区素材（技术方案、周报答辩稿、脱敏代码与PR摘要、压测与故障复盘、简历描述等），按脱敏等级与领域专精指南定制化生成含 Mermaid 链路图、循环动画 SVG 与互嵌题号的「实习/正职全景复盘文档」，以及配齐口述速答与详细解析的双层「实习/正职」面试题库。
---

# Way2Offer 实习/正职经历建库与复盘文档 Skill

本 Skill 适用于**实习经历**（`kind: "internship"`）与**正职工作经历**（`kind: "full_time"`），复用领域专精指南 `way2offer-project-bootstrap/profiles/*.md`（若当前 Skill 同级目录不存在，直接读取 `<LIB>/.agents/skills/way2offer-project-bootstrap/profiles/*.md`）。

## 定位资料库与前置准备

1. **定位正式资料库 `<LIB>`**：优先使用用户指定的资料库；其次检查当前目录及父目录是否含 `data/bank.json` 与 `tools/library.py`；否则默认使用 `~/Library/Application Support/Way2Offer/InterviewLibrary`。**不得把应用源码中的 `Sources/Way2Offer/Resources/InterviewAgent` 当作正式资料库。**
2. **读取库内规范**：执行前先读 `<LIB>/AGENT.md`（双层答案排版、CommonMark 防裸星号、八股实战联动与原子写库规则）、`<LIB>/资料格式.md`、`schemas/bank.schema.json`、`schemas/experience-docs.schema.json`，以及对应的 `profiles/<domain>.md`。
3. **未登记经历自动登记**：若目标经历尚未出现在 `<LIB>/data/bank.json` 的 `experiences` 中，先向用户确认（或合理拟定并告知）`id`、`name`（禁止含 `/` 或 `:`）、`kind`（必为 `internship` 或 `full_time`）、唯一 `prefix`（`^[A-Z][A-Z0-9]*$`，避开保留前缀 `BG`/`ALG`/`CT`/`PI` 及已有项目/经历前缀）、`workspace_root` 与 `confidentiality`（`strict` / `sanitized` / `open`），备份后写入 `experiences` 再继续。
4. **以下所有资料库路径均以 `<LIB>` 为根**；校验命令固定在 `<LIB>` 下运行：`python3 "<LIB>/tools/library.py" validate`（写入或更新经历文档与题库后须追加 `--check-doc-coverage` 强制核验全部活跃题号的 `📌 面试呼应` 100% 覆盖）。

## 工作区素材盘点与脱敏红线

- **多源材料取证**：递归只读扫描 `workspace_root` 中的方案 RFC/PRD、周报月报/转正答辩稿、脱敏代码/脚本/PR 摘要、压测报告与故障 Postmortem、图表及简历片段；跳过 `.env*`、凭据密钥与客户真实 PII。
- **严禁编造事实**：未在素材中出现的 QPS、延迟、机器数、架构组件或个人功劳绝不脑补；缺失关键量化基线时，在阶段 1 大纲末尾列出**「待确认事实清单」**供用户补充后再写文档和题库。
- **强制脱敏**：严格遵守该经历的 `confidentiality` 等级——`strict` 隐去公司/客户名、内部代号、内网域名/IP、真实表名与绝对营收，改用行业通用术语与百分比/数量级；`sanitized` 去内网地址、真实表名与敏感业务代码，保留技术本质与量化提升；`open` 可直接引用已公开代码与指标。
- **只读工作区**：绝不改动用户工作区内的原始文件。

## 支持的执行阶段（推荐分 3 步执行）

1. **阶段 1 · 材料测绘与定制化大纲**（`outline`）：
   - 盘点 `workspace_root` 全部素材；若开启简历对齐，优先读取 `<LIB>/data/resumes.json` 定位最新简历文件（再回退扫描 `<LIB>/个人简历/` 或工作区简历片段；纯文本 CLI 无法读 PDF/图片时请用户粘贴要点），输出该段经历的「简历 Bullet ↔ 题号」映射表。关闭时跳过简历读取、映射表及对应目录项；这一设置适用于所有阶段。
   - **定制化架构规划（禁止生搬硬套）**：基于输入文档的真实业务与技术脉络，**自由设计最契合素材的文档章节架构**（如按链路演进、多专项深潜、性能/故障攻坚、平台/Agent 编排等），**不复刻项目文档的“置身之内 / 置身之外”结构，也不强凑素材里不存在的空洞章节**；同步规划端到端 Mermaid 链路图/时序图、手写循环动画 SVG 的落点（若开启 SVG）以及目标数量（默认 12 题）题号清单（`<PREFIX>-001` 起）与「待确认事实清单」，保存至 `<LIB>/实习正职文档/<名称>-测绘大纲.md`。**本阶段不修改 `bank.json` 与 `experience-docs.json`**。
2. **阶段 2 · 定制化全景复盘文档**（`docs`）：
   - 参考 `<LIB>/templates/实习正职复盘文档模板.md`（作为细节深度与积木标杆，而非固定框）、`<LIB>/templates/mermaid-examples.md`（若开启 SVG 动画，再读 `<LIB>/templates/assets/` 示范图），结合确认后的大纲与素材撰写 `<LIB>/实习正职文档/<名称>-全景复盘文档.md`。
   - **架构定制 + 项目文档级细节深度**：
     - 开篇用 1–2 句点明业务背景、本人主导边界与可核验核心产出，紧跟 Obsidian 页内目录 `## 目录`（标题禁反引号，使用 `[[#完整标题|显示名]]`）；正文结构完全按输入素材定制化展开，不复刻“置身事内/置身事外”。
     - **多维度可视化（严格脱敏）**：全景与核心交互用纵向 Mermaid `flowchart TD` / `sequenceDiagram` / `stateDiagram-v2`（换行用 `<br/>`，含特殊符号的边标签加双引号 `|"..."|`）讲清端到端调用链路、数据流与职责边界；若开启「生成动画 SVG」，对关键并发/状态流转/缓存防击穿/异步削峰/瓶颈对比等机制单元手写纯标准脱敏循环动画 SVG（禁 `<foreignObject>`/`<script>`，存 `<LIB>/实习正职文档/assets/<prefix小写>-<两位序号>-<slug>.svg`，Markdown 用 `![图注](./assets/xxx.svg)` 引用）。
     - **写透机制与工程细节**：用具体脱敏业务场景/数据流演活方案，写清「为什么不选更简单或更重方案」的反问与 Trade-off；若素材含脱敏代码、SQL、脚本或配置，在核心处摘录 **3–8 行关键逻辑并配单行中文注释**（无代码素材时不编造，用协议/状态/指标表承载）；写清并发、异常、灰度与回滚兜底；每个核心板块末尾附紧凑的**核心指标 / 数据结构 / 状态速查小表**收口。
     - **层级编号与 CommonMark 防吞行铁律**：`#### 1.` / `#### 2.` 小节下严禁再用平级 `1. 2. 3.` 拆分子机制，需拆分子块时统一用五级小数标题 `##### 2.1` / `##### 2.2` 配无序列表 `*`（简短顺序条件用 `① ② ③`）；每个 `> 📌 **面试呼应 \`<PREFIX>-0XX\`**` 卡片、引用块 `>`、图片/SVG `![...](...)` 与 Mermaid 代码块**前后必须各留至少 1 个空行**。
     - **全量题号呼应**：采用标准高信息密度卡片（`> 📌 **面试呼应 \`<PREFIX>-0XX\`**（在 Way2Offer 搜题号，看口述速答、详细解析与追问）` + `> 面试官常问：...` + `> 必答关键词：...`）；未挂在主干章节的高阶/口径/抗压/复盘题统一在文末收口节排列卡片，确保**全部活跃题号 100% 覆盖（使用展示编号）**。
   - 原子更新 `<LIB>/data/experience-docs.json`（保留既有 `documents`，严格遵守 `schemas/experience-docs.schema.json`：`mode: "copied"`、`stored_file: "<名称>-全景复盘文档.md"`（**仅文件名，严禁带 `实习正职文档/` 前缀**）、`added_at`/`updated_at` 为 ISO-8601 时间戳）。
3. **阶段 3 · 取证写入双层题库与验收**（`bank`）：
   - 严格依据材料事实与文档顺序，生成目标数量的经历面试题写入 `<LIB>/data/bank.json`：
     - `id`：首次建库从 `<prefix>-001` 起递增；`display_number`：从 1 起与文档呼应 1:1 对应；`section`：`"实习/正职"`；`experience_id`：已登记经历 `id`；`project_id`：`null`；`seen_in`：`[]`。
     - `title`：面试官真实提问口径，严禁在题干剧透内部方案名/表名/文件名（带技术名词的问法放 `aliases`）。
     - **双层答案（与知识库其他题完全对齐，遵守 `<LIB>/AGENT.md` 规范，不写旧版 `boundaries`）**：
       - `memorization_answer`（**口述速答，必填**）：专为面试现场开口直答设计，**220–320 字口语当量（约 55–75 秒说完）第一人称自然口语短段（2–3 段）**——1 句定调「业务背景 + 个人主导角色 + 可核验结果」→ 自然串联核心动作、关键技术取舍与脱敏场景/口径（忌“一、二、三”大纲体和干瘪电报体）→ 1 句自然收口（带复盘或追问钩子）；代码/术语用 `` `行内代码` ``，核心词适度 `**加粗**` 且严守 CommonMark 防裸星号铁律。
       - `answer`（**详细解析，必填**）：**300–900 字**（按题量弹性展开），写透痛点基线、方案对比与取舍、脱敏实现细节（含关键配置/链路/指标口径）、灰度与边界兜底，末尾附 1 句 `**注意**` 或 `**复盘**`。
     - `followups`：至少 2 条深挖追问，重点覆盖「数据口径质疑 / 极端异常边界 / 方案替代反问」，每条附 1–4 句精简背诵版回答。
   - 若已登记该经历复盘文档且本阶段新增了文档尚未覆盖的题号，须同步补入文档对应章节与标准 `> 📌 **面试呼应**` 卡片。写入前在 `<LIB>/data/backups/` 备份 `data/bank.json`（同时在 `experiences[]` 写入 `last_synced_at`；不写 `data/.export-pending.json`），运行 `python3 "<LIB>/tools/library.py" validate --check-doc-coverage` 确认零报错且文档 `📌 面试呼应` 100% 覆盖。
4. **一步全流程**（`allInOne`）：首次建库时按顺序一次性执行阶段 1 → 2 → 3。
5. **经历产出更新与增量同步**（`update`）：
   - 当已有实习/正职新增项目产出、转正答辩或简历改版时，**严禁覆写重跑**：复用既有文档 `id` 按受影响章节增量修订（清理废弃 SVG 资产）并更新 `updated_at`；既有题卡保原 `id` 与复习历史（`user_edited: true` 先展示 diff 确认；若既有题缺少 `memorization_answer` 口述速答则同步按双层答案规范补齐）；新增考点从本经历当前 `max + 1` 分配 `id` 与 `display_number`（同步写齐 `memorization_answer` + `answer` + `followups`），**并同步在复盘文档补齐对应章节与 `📌 面试呼应 <展示编号>`**；不再讲述的旧题标 `"status": "deprecated"` 而非硬删，**并从文档 `📌 面试呼应` 中移除**；同步更新 `experiences[].last_synced_at` 后运行 `python3 "<LIB>/tools/library.py" validate --check-doc-coverage`。
