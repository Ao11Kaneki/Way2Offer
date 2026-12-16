# Claude · Way2Offer 资料库

- 收到从项目源码生成全景文档、项目题库或项目增量同步请求时，自动使用 `way2offer-project-bootstrap` Skill：先读 `.agents/skills/way2offer-project-bootstrap/SKILL.md` 及对应领域 `profiles/<domain>.md`。
- 收到从实习/正职素材建库或复盘文档更新请求时，自动使用 `way2offer-experience-bootstrap` Skill：先读 `.agents/skills/way2offer-experience-bootstrap/SKILL.md`。
- 收到面经导入请求时，自动使用 `way2offer-import` Skill：先读 `.agents/skills/way2offer-import/SKILL.md` 并执行，不要求用户手动点名；不支持原生 Skill 时直接读取文件。

先完整阅读 `AGENT.md` 与 `资料格式.md`，再进行项目/经历建库、增量同步、面经导入、题卡维护和事实核验。使用 `tools/library.py search/import/validate/finalize`。保持题号和历史数据不变，更新后软件刷新即可，不修改 Swift/Xcode/应用包，不构建应用。不从任何位置读取模型密钥。
