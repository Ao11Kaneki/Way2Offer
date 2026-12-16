# Agent 入口

本目录是 Way2Offer 的运行时资料库。
- 收到从项目源码生成全景学习文档/项目题库/项目增量同步请求时，自动使用 `way2offer-project-bootstrap` Skill，先完整阅读 [.agents/skills/way2offer-project-bootstrap/SKILL.md](.agents/skills/way2offer-project-bootstrap/SKILL.md) 及对应领域 `profiles/<domain>.md`。
- 收到从实习/正职素材生成复盘文档/经历题库或增量更新请求时，自动使用 `way2offer-experience-bootstrap` Skill，先完整阅读 [.agents/skills/way2offer-experience-bootstrap/SKILL.md](.agents/skills/way2offer-experience-bootstrap/SKILL.md)。
- 收到面经导入请求时，自动使用 `way2offer-import` Skill，先完整阅读 [.agents/skills/way2offer-import/SKILL.md](.agents/skills/way2offer-import/SKILL.md)，无需用户点名。若工具没有原生 Skill 调用功能，直接读取对应文件并执行同一流程。

开始前完整阅读 [AGENT.md](AGENT.md)，数据格式见 [资料格式.md](资料格式.md)。所有 Agent 共用这份规则。

只更新资料库文件，不修改或构建软件。校验与面经导入使用 `python3 tools/library.py`，完成后校验并通知用户在软件刷新。
