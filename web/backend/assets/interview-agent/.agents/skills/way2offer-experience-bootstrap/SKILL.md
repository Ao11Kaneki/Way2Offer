---
name: way2offer-experience-bootstrap
description: 根据已登记实习/正职经历的工作区素材（技术方案、周报答辩稿、脱敏代码与PR摘要、压测与故障复盘、简历描述等），按脱敏等级与领域专精指南分阶段或一步生成互嵌题号的「实习/正职全景复盘文档」与同级「实习/正职」面试题库。
---

# Way2Offer 实习/正职经历建库与复盘文档 Skill

本 Skill 适用于**实习经历**（`kind: "internship"`）与**正职工作经历**（`kind: "full_time"`），复用领域专精指南 `way2offer-project-bootstrap/profiles/*.md`（若当前 Skill 同级目录不存在，直接读取 `<LIB>/.agents/skills/way2offer-project-bootstrap/profiles/*.md`）。

## 定位资料库与前置准备

1. **定位正式资料库 `<LIB>`**：优先使用用户指定的资料库；其次检查当前目录及父目录是否含 `data/bank.json` 与 `tools/library.py`；否则默认使用 `~/Library/Application Support/Way2Offer/InterviewLibrary`。**不得把应用源码中的 `Sources/Way2Offer/Resources/InterviewAgent` 当作正式资料库。**
2. **读取库内规范**：执行前先读 `<LIB>/AGENT.md`（单答案排版、CommonMark 防裸星号、八股实战联动与原子写库规则）、`<LIB>/资料格式.md`、`schemas/bank.schema.json`、`schemas/experience-docs.schema.json`，以及对应的 `profiles/<domain>.md`。
3. **未登记经历自动登记**：若目标经历尚未出现在 `<LIB>/data/bank.json` 的 `experiences` 中，先向用户确认（或合理拟定并告知）`id`、`name`（禁止含 `/` 或 `:`）、`kind`（必为 `internship` 或 `full_time`）、唯一 `prefix`（`^[A-Z][A-Z0-9]*$`，避开保留前缀 `BG`/`ALG`/`CT`/`PI` 及已有项目/经历前缀）、`workspace_root` 与 `confidentiality`（`strict` / `sanitized` / `open`），备份后写入 `experiences` 再继续。
4. **以下所有资料库路径均以 `<LIB>` 为根**；校验命令固定在 `<LIB>` 下运行：`python3 "<LIB>/tools/library.py" validate`（写入或更新经历文档与题库后须追加 `--check-doc-coverage` 强制核验全部活跃题号的 `📌 面试呼应` 100% 覆盖）。

## 工作区素材盘点与脱敏红线

- **多源材料取证**：递归只读扫描 `workspace_root` 中的方案 RFC/PRD、周报月报/转正答辩稿、脱敏代码/脚本/PR 摘要、压测报告与故障 Postmortem、图表及简历片段；跳过 `.env*`、凭据密钥与客户真实 PII。
- **严禁编造事实**：未在素材中出现的 QPS、延迟、机器数、架构组件或个人功劳绝不脑补；缺失关键量化基线时，在阶段 1 大纲末尾列出**「待确认事实清单」**供用户补充后再写文档和题库。
- **强制脱敏**：严格遵守该经历的 `confidentiality` 等级——`strict` 隐去公司/客户名、内部代号、内网域名/IP、真实表名与绝对营收，改用行业通用术语与百分比/数量级；`sanitized` 去内网地址、真实表名与敏感业务代码，保留技术本质与量化提升；`open` 可直接引用已公开代码与指标。
- **只读工作区**：绝不改动用户工作区内的原始文件。

## 支持的执行阶段（推荐分 3 步执行）

1. **阶段 1 · 材料测绘与产出大纲**（`outline`）：
   - 盘点 `workspace_root` 全部素材；若开启简历对齐，优先读取 `<LIB>/data/resumes.json` 定位最新简历文件（再回退扫描 `<LIB>/个人简历/` 或工作区简历片段；纯文本 CLI 无法读 PDF/图片时请用户粘贴要点），输出该段经历的「简历 Bullet ↔ 题号」映射表。关闭时跳过简历读取、映射表及对应目录项；这一设置适用于所有阶段。
   - 输出核心产出拆解、目标数量（默认 12 题）题号规划（`<PREFIX>-001` 起）及「待确认事实清单」，保存至 `<LIB>/实习正职文档/<名称>-测绘大纲.md`。**本阶段不修改 `bank.json` 与 `experience-docs.json`**。
2. **阶段 2 · 全景复盘文档**（`docs`）：
   - 参考 `<LIB>/templates/实习正职复盘文档模板.md` 与 `<LIB>/templates/mermaid-examples.md`，结合确认后的大纲与素材撰写 `<LIB>/实习正职文档/<名称>-全景复盘文档.md`。
   - 结构：开头 Obsidian 页内目录 `## 目录`（标题禁反引号，使用 `[[#完整标题|显示名]]`）→ 第一部分（全局叙事、脱敏全景图，按简历对齐设置附映射）→ 第二部分（2–4 个核心产出深潜，末尾嵌 `📌 面试呼应 <PREFIX>-00X`）→ 第三部分（指标口径表、技术选型 Trade-off 矩阵、排障与复盘速查表，承接对应高阶/抗压题并嵌 `📌 面试呼应 <PREFIX>-0XX`）。**该段经历全部活跃题号必须 100% 在文档对应章节中有讲解与 `📌 面试呼应`（使用展示编号）。**
   - 原子更新 `<LIB>/data/experience-docs.json`（保留既有 `documents`，严格遵守 `schemas/experience-docs.schema.json`：`mode: "copied"`、`stored_file: "<名称>-全景复盘文档.md"`（**仅文件名，严禁带 `实习正职文档/` 前缀**）、`added_at`/`updated_at` 为 ISO-8601 时间戳）。
3. **阶段 3 · 取证写入同级题库与验收**（`bank`）：
   - 严格依据材料事实与文档顺序，生成目标数量的经历面试题写入 `<LIB>/data/bank.json`：
     - `id`：首次建库从 `<prefix>-001` 起递增；`display_number`：从 1 起与文档呼应 1:1 对应；`section`：`"实习/正职"`；`experience_id`：已登记经历 `id`；`project_id`：`null`；`seen_in`：`[]`。
     - `title`：面试官真实提问口径，严禁在题干剧透内部方案名/表名/文件名（带技术名词的问法放 `aliases`）。
     - `answer`：遵守 `<LIB>/AGENT.md` 单答案规范（**300–900 字**，按题量弹性展开、禁止压成电报体，严格防裸星号），首句定调「背景 + 个人角色 + 可核验产出」，仅在材料提供指标与口径时量化，优先带一个具体脱敏场景把动作与取舍讲透，末尾附 1 句 `**注意**` 或 `**复盘**`。
     - `followups`：至少 2 条深挖追问，重点覆盖「数据口径质疑 / 极端异常边界 / 方案替代反问」，每条附 1–3 句精简背诵版回答。
   - 若已登记该经历复盘文档且本阶段新增了文档尚未覆盖的题号，须同步补入文档对应章节与 `📌 面试呼应`。写入前在 `<LIB>/data/backups/` 备份 `data/bank.json`（同时在 `experiences[]` 写入 `last_synced_at`；不写 `data/.export-pending.json`），运行 `python3 "<LIB>/tools/library.py" validate --check-doc-coverage` 确认零报错且文档 `📌 面试呼应` 100% 覆盖。
4. **一步全流程**（`allInOne`）：首次建库时按顺序一次性执行阶段 1 → 2 → 3。
5. **经历产出更新与增量同步**（`update`）：
   - 当已有实习/正职新增项目产出、转正答辩或简历改版时，**严禁覆写重跑**：复用既有文档 `id` 按受影响章节增量修订并更新 `updated_at`；既有题卡保原 `id` 与复习历史（`user_edited: true` 先展示 diff 确认）；新增考点从本项目/经历当前 `max + 1` 分配 `id` 与 `display_number`，**并同步在复盘文档补齐对应章节与 `📌 面试呼应 <展示编号>`**；不再讲述的旧题标 `"status": "deprecated"` 而非硬删，**并从文档 `📌 面试呼应` 中移除**；同步更新 `experiences[].last_synced_at` 后运行 `python3 "<LIB>/tools/library.py" validate --check-doc-coverage`。
