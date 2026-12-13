# Gemini · Way2Offer 资料库

- 收到从项目源码生成全景文档、项目题库或项目增量同步请求时，自动使用 `way2offer-project-bootstrap` Skill：先读 `.agents/skills/way2offer-project-bootstrap/SKILL.md` 及对应领域 `profiles/<domain>.md`。
- 收到从实习/正职素材建库或复盘文档更新请求时，自动使用 `way2offer-experience-bootstrap` Skill：先读 `.agents/skills/way2offer-experience-bootstrap/SKILL.md`。
- 收到面经导入请求时，自动使用 `way2offer-import` Skill：先读 `.agents/skills/way2offer-import/SKILL.md` 并执行，不要求用户手动点名；不支持原生 Skill 时直接读取文件。

首先阅读 `AGENT.md` 和 `资料格式.md`。这些规则是唯一工作约定。题库入口为 `data/bank.json`，文档清单为 `data/project-docs.json` 与 `data/experience-docs.json`，校验与导入工具为 `tools/library.py`。保留原文与稳定题号，项目实现必须核实；完成更新与校验后通知用户在软件中刷新。禁止修改或构建应用。
