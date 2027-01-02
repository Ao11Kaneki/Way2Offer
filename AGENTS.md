# 题库建库与面经导入任务入口

- 当用户要求从项目源码生成全景学习文档、项目题库或项目更新后增量同步时，自动使用 `way2offer-project-bootstrap` Skill，先读正式资料库内的 `.agents/skills/way2offer-project-bootstrap/SKILL.md`（若尚未初始化，参考本仓库分发模板 `macos/Sources/Way2Offer/Resources/InterviewAgent/.agents/skills/way2offer-project-bootstrap/SKILL.md`）。
- 当用户要求从实习/正职工作区素材生成全景复盘文档或经历题库时，自动使用 `way2offer-experience-bootstrap` Skill，先读正式资料库内的 `.agents/skills/way2offer-experience-bootstrap/SKILL.md`（模板位于 `macos/Sources/Way2Offer/Resources/InterviewAgent/.agents/skills/way2offer-experience-bootstrap/SKILL.md`）。
- 当用户要求把面经或面试题导入 Way2Offer 题库时，自动使用 `way2offer-import` Skill，先读正式资料库内的 `.agents/skills/way2offer-import/SKILL.md`（模板位于 `macos/Sources/Way2Offer/Resources/InterviewAgent/.agents/skills/way2offer-import/SKILL.md`）。即使用户未点名 Skill，也必须按该流程定位正式资料库并完成检索、核验与验收。

- 修改项目学习文档（如 `~/Library/Application Support/Way2Offer/InterviewLibrary/项目文档/` 中的全景文档）时，若该项目源码仓库目录（可从 `项目/<项目>/档案.md` 或 `data/bank.json` 的 `source_root` 定位，如 `wiki/*全景学习文档.md`）内也存在对应文档副本，须保持与软件内资料库文档**同步更新**（注意保留各自的图片相对路径与特有章节）。

本仓库 `macos/Sources/Way2Offer/Resources/InterviewAgent` 是分发模板，实际题库默认位于 `~/Library/Application Support/Way2Offer/InterviewLibrary`；建库与导入任务只改正式资料库。开发、修复软件或维护导入工具的任务仍在本仓库进行，不受“导入时禁止改源码”的限制。

# 仓库结构与本地构建约定

- `macos/`：原生 macOS SwiftUI 应用与 WidgetKit 扩展。
  - 每次 macOS 端源码更新完成后，运行 `./macos/scripts/rebuild-local.sh` 重新构建并覆盖 `/Applications/Way2Offer.app`。
  - 仅在用户明确需要刷新安装包时，运行 `./macos/scripts/package-macos.sh` 生成 `macos/dist/Way2Offer-<version>.dmg`。
- `web/`：独立自部署 Web 端（React 19 + Vite + Tailwind v4 前端 + Go 单二进制后端，支持 Docker 一键部署，不依赖 macOS 桌面端）。
- 修改共享题库模板或榜单数据后，运行 `./scripts/sync-shared-assets.sh` 同步至 `web/`。
- **多端同步联动约束**：凡新增或修改任何持久化数据结构/JSON 字段（工作区、题库、试卷、面试记录、背诵清单、JD、随手记、文档注册表等），必须同步联动更新同步板块：
  1. 在 `web/backend/internal/syncproto/field_manifest.json` 分类登记所有新增字段与嵌套实体，并在 `syncproto` 编解码器（`*_codec*.go` / `*_apply*.go`）校验规范化；
  2. 检查 `web/backend/internal/syncengine/` 中的冲突合并（`merge_*.go`）、题号/实体 ID 重写（`library_id_reconcile.go`）与物化逻辑；
  3. 同步补齐 `manifest_test.go`、`SyncM0*FieldAuditTests.swift` 及往返测试，并运行 `./macos/scripts/rebuild-local.sh` 重新打包内嵌到 macOS 应用中的 `way2offer-sync-helper`。
- **发布变更日志自动维护（`CHANGELOG.md`）**：仓库根目录 `CHANGELOG.md` 记录相邻 GitHub 版本之间的改动，供发版时直接用作 Release 说明。
  - 凡对 `macos/`、`web/`、共享模板/Skill 或同步协议做出面向用户的功能新增、问题修复、体验优化或重要文档变更时，**必须在完成改动前自动更新 `CHANGELOG.md` 顶部的 `## [Unreleased]` 段落**（无需用户提醒），按 `新增 / 修复 / 优化 / 文档` 归类，采用**简洁概括式面向用户表述**（每项 1–2 句讲清用户可感知的变化，不堆砌内部类名/JSON 字段名与冗长子列表）；同一未发布功能有连续修改时合并精炼到对应条目，避免堆砌过程性碎记录。
  - 正式发布新版本（打 GitHub Tag / Release）时，将 `## [Unreleased]` 归档为 `## [vX.Y.Z] - YYYY-MM-DD`，并在顶部保留新的空 `## [Unreleased]` 段落。

# 二级功能窗口与界面样式统一规范

- **统一顶部关闭键（macOS + Web，便签浮窗与多标签详情窗除外）**：
  - 凡功能型二级弹窗/Sheet（配置、看板、管理、导入、新建/编辑弹窗等），**必须统一在标题栏右上角使用 `✕` 关闭按钮**，与左侧标题齐平：
    - macOS 端：`HStack(alignment: .center, spacing: 10) { FormHeading(title: ...); Spacer(); DQSheetCloseButton(action: { dismiss() }) }`（见 `DesignSystem.swift` 中的 `FormHeading` 与 `DQSheetCloseButton`）；
    - Web 端：直接使用 `DQDialog` 自带右上角 `✕` 标题栏（推荐 `canvasBody workspace fitContent`），禁止 `hideTitleBar` 后漏掉关闭键。
  - **禁止**在二级弹窗内用单独的文字「关闭」按钮（尤其是深蓝主色按钮）替代右上角 `✕`，也不要在仅靠右上角 `✕` 即可关闭的配置/展示窗口里再堆叠多余的「取消 / 关闭」按钮。
- **同源组件与克制文案**：
  - 嵌入现有板块的新卡片/行（如每日任务列表、知识库卡片等）必须直接复用同板块的容器内边距、纯白卡片底色（`DQStyle.surface` / `bg-dq-surface`）、边框阴影、调色板（`DQOptionPalette`）与按钮阶梯（次级操作用 `DQStyle.soft` / `QuickAddButton`，整页仅保留主 CTA 使用深蓝实心按钮）。
  - 开关与配置项保持简洁直观，不在界面里堆砌解释性小字、括号兜底说明或冗余提示语。
