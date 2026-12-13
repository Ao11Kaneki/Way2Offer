# 题库建库与面经导入任务入口

- 当用户要求从项目源码生成全景学习文档、项目题库或项目更新后增量同步时，自动使用 `way2offer-project-bootstrap` Skill，先读正式资料库内的 `.agents/skills/way2offer-project-bootstrap/SKILL.md`（若尚未初始化，参考本仓库分发模板 `Sources/Way2Offer/Resources/InterviewAgent/.agents/skills/way2offer-project-bootstrap/SKILL.md`）。
- 当用户要求从实习/正职工作区素材生成全景复盘文档或经历题库时，自动使用 `way2offer-experience-bootstrap` Skill，先读正式资料库内的 `.agents/skills/way2offer-experience-bootstrap/SKILL.md`（模板位于 `Sources/Way2Offer/Resources/InterviewAgent/.agents/skills/way2offer-experience-bootstrap/SKILL.md`）。
- 当用户要求把面经或面试题导入 Way2Offer 题库时，自动使用 `way2offer-import` Skill，先读正式资料库内的 `.agents/skills/way2offer-import/SKILL.md`（模板位于 `Sources/Way2Offer/Resources/InterviewAgent/.agents/skills/way2offer-import/SKILL.md`）。即使用户未点名 Skill，也必须按该流程定位正式资料库并完成检索、核验与验收。

- 修改项目学习文档（如 `~/Library/Application Support/Way2Offer/InterviewLibrary/项目文档/` 中的全景文档）时，若该项目源码仓库目录（可从 `项目/<项目>/档案.md` 或 `data/bank.json` 的 `source_root` 定位，如 `wiki/*全景学习文档.md`）内也存在对应文档副本，须保持与软件内资料库文档**同步更新**（注意保留各自的图片相对路径与特有章节）。

本仓库 `Sources/Way2Offer/Resources/InterviewAgent` 是分发模板，实际题库默认位于 `~/Library/Application Support/Way2Offer/InterviewLibrary`；建库与导入任务只改正式资料库。开发、修复软件或维护导入工具的任务仍在本仓库进行，不受“导入时禁止改源码”的限制。

# 本地构建与发布约定

- 每次软件功能更新或修复源码完成后，运行 `./scripts/rebuild-local.sh` 重新构建并自动覆盖本机 `/Applications/Way2Offer.app`（脚本会自动退出旧进程、清理多余 `.app` 副本与重复的 LaunchServices/WidgetKit 注册，避免出现两个同名应用）。
- 仅在用户明确需要刷新安装包时，单独运行 `./scripts/package-macos.sh` 生成/覆盖 `dist/Way2Offer-<version>.dmg`（不会在 `dist/` 残留多余的 `.app`）。
