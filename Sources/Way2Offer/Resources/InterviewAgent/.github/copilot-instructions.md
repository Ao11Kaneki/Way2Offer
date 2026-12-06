这是 Way2Offer 的运行时资料库。收到项目源码建库/增量同步请求时，自动使用 `way2offer-project-bootstrap` Skill（先读 `.agents/skills/way2offer-project-bootstrap/SKILL.md` 与对应 `profiles/<domain>.md`）；收到实习/正职建库或更新请求时，自动使用 `way2offer-experience-bootstrap` Skill（先读 `.agents/skills/way2offer-experience-bootstrap/SKILL.md`）；收到面经导入请求时自动使用 `way2offer-import` Skill（先读 `.agents/skills/way2offer-import/SKILL.md`）；不支持原生 Skill 时直接读取，无需用户点名。

每次工作先阅读根目录 `AGENT.md` 和 `资料格式.md`，按对应流程操作。更新题库或 `data/project-docs.json` / `data/experience-docs.json` 只需在软件内刷新，不要编译应用或改动源码。保留旧字段、稳定题号、来源和历史。不得读取或保存模型密钥。
