<p align="center">
  <img src="web/frontend/public/way2offer-icon.png" width="92" alt="Way2Offer 图标">
</p>

<h1 align="center">Way2Offer</h1>

<p align="center">
  <strong>把做过的项目讲清楚，把面试卡住的追问带回每天的练习。</strong>
</p>

<p align="center">
  <code>开源本地优先</code> ·
  <code>macOS 14+ 原生 &amp; 桌面小组件</code> ·
  <code>Web / Docker 自部署</code> ·
  <code>端到端加密多端同步</code>
</p>

<p align="center">
  <a href="https://github.com/Ao11Kaneki/Way2Offer/releases/latest"><strong>下载 macOS 安装包</strong></a> ·
  <a href="#快速开始"><strong>Docker 一键部署</strong></a> ·
  <a href="#核心场景">核心场景</a> ·
  <a href="#ai-建库与面经导入">AI 建库</a> ·
  <a href="#数据与多端同步">多端同步</a> ·
  <a href="CHANGELOG.md">更新日志</a>
</p>

<br>

**Way2Offer** 是面向开发者的本地优先个人面试工作台，将 **投递进度追踪、私人知识库、真实面经与 AI 模拟面试、每日按量打卡** 打通为一条完整闭环。数据完全保存在你自己的设备或私有服务端，零云端托管依赖，打开即内置 `OrderFlow` 示例项目，无需先配 AI Key 即可上手。

```text
项目源码 / 真实面经 ──▶ 私人知识库（全景图 + 口述速答） ──▶ 岗位模拟面试 & 逐题找漏 ──▶ 每日打卡 & 投递追踪
```

![Way2Offer 投递进度多维表格与进展时间线](docs/images/hero-job-board.png)

> **投递进度多维表格**：可视化多分表管理春招 / 秋招 / 实习投递，顶部支持 `总投递 / 推进中 / Offer` 快捷筛选与「评估 / 初筛」同质状态自动聚合；区分 `Offer`、`Offer·已拒绝` 与 `未通过`，右侧时间线节点可直接改状态、关联个人面经与岗位 JD，并联动 macOS「面试日程」桌面小组件。

---

## 核心场景

### 1. 私人知识库：源码变图解，八股双层「口述速答」

- **双层回答结构**：每道题拆为 **「口述速答」**（3 句能直接脱口而出的核心要点）与 **「详细解析」**（Mermaid 流程图、代码高亮、边界条件与高频追问），通勤背要点、深挖看细节。
- **全景文档与公司题单**：支持项目/实习全景文档（带大纲目录 TOC、`⌘F` 页内查找与 `[[题号]]` 双向跳转）、主流大厂公司题单自动归集、CodeTop / Hot 100 算法题单、多标签页浏览及星标/置顶。
- **个人面经多轮串联**：记录自己的真实面试并与岗位 JD、前后轮次串联，导入即结合项目与简历生成带加粗锚点的第一人称口述参考回答，并反哺题库追问频次排序。

![私人知识库：OF-001 口述速答、详细解析、Mermaid 流程图与 Lua 代码高亮](docs/images/showcase-library.png)

### 2. 外部面经专区：拿大佬真实面经直接「整场开考」

- **原汁原味保留考场节奏**：完整留存外部面经原文、追问链路与手撕原题，并在文末折叠挂载「本场关联题库参考」，逐题展开口述速答或新标签直达主卡。
- **一键整场模拟**：点击右上角 **「用这场面经开考」**，直接以真实面经为剧本启动模拟面试——自动忽略无关寒暄，并将对方项目深挖段替换为拷打**你自己的简历与项目文档**。

![外部面经详情与一键整场开考](docs/images/showcase-external-interview.png)

### 3. 岗位模拟面试：三种练法、多轮续面与逐题复盘

| 练习模式 | 适用场景 | 核心能力 |
| --- | --- | --- |
| **知识库面试** | 抽查背诵题能否脱口讲清 | 按间隔复习从背诵题库抽题问答，支持自评或 AI 评分与口述改进建议 |
| **自由 AI 面试** | 冲刺目标公司单轮/多轮技术面 | 挂载个人简历、项目/实习、岗位 JD 与目标公司高频考点，支持「一面 → 二面 → 三面」跨轮续面与追问深度自定义 |
| **直接背诵** | 考前与通勤高效速刷 | 支持每日配比出卷与「AI 专项出卷 / 自由联动出题」，默认展示口述速答并可展开详解 |

- **内置模型或零成本外部 AI 双模式**：既可在软件内直连模型（兼容 OpenAI / DeepSeek / Claude 等），也可在配置页右侧实时预览提示词，一键复制给外部 AI 对话后导入结构化复盘回执。

![自由 AI 模拟面试配置与实时提示词预览：挂载简历、项目、JD 与技术二面跨轮续面](docs/images/showcase-mock-setup.png)

- **逐题找漏与薄弱题闭环**：面完自动生成综合评分、JD 匹配度、契合亮点与能力缺口，逐题对照追问标出已答要点与遗漏失分点，薄弱题自动回流至复习队列。

![岗位模拟面试复盘：深色模式下综合评分、JD 匹配度与逐题红绿要点对照](docs/images/showcase-interview-review.png)

### 4. 每日按量打卡、随手便签与桌面小组件

- **稳住备考节奏**：按「学习目标 → 阶段 → 每日任务」组织计划，算法按题数、八股按口述、源码按时长打卡；未完成基本量自动结转，超额完成可主动延顺抵扣次日基本量，内置补记、请假、备注预览与周/月/年学习量统计。
- **随手便签与桌面小组件**：独立「便签」入口支持随时记录面试灵感与复盘要点（支持多窗口浮窗与一键向外部 Agent 提问）；macOS 原生提供每日任务、学习月历与面试日程 3 类 WidgetKit 小组件，桌面直接 `+1` 或核对下场面试，无常驻后台进程。

![每日任务与学习月历：深色模式下任务进度、备注预览与全月状态热力条](docs/images/showcase-daily-tasks.png)

---

## 快速开始

| 使用场景 | 推荐形态 | 说明 |
| --- | --- | --- |
| **Mac 桌面日常主力** | [macOS 原生应用](#macos-原生应用) | macOS 14+，SwiftUI + 3 类桌面小组件，Release 直下 DMG |
| **Windows / Linux 本机试用** | [Web 本地一键启动](#web-本地启动) | 浏览器打开即可使用，支持安装为 PWA 桌面应用 |
| **NAS / 服务器长期运行** | [Docker Compose](#docker-compose) | 单容器部署 + 持久化目录，手机电脑随时访问 |

### macOS 原生应用

前往 [GitHub Releases](https://github.com/Ao11Kaneki/Way2Offer/releases/latest) 下载最新 macOS 安装包（`.dmg`）拖入「应用程序」即可使用（支持 Apple Silicon 与 Intel，首次打开未公证包若遇系统拦截可执行 `xattr -dr com.apple.quarantine /Applications/Way2Offer.app`）。

如需本地从源码构建（需 Xcode 16+ / Swift 6 与 Go 1.24+）：

```sh
git clone https://github.com/Ao11Kaneki/Way2Offer.git && cd Way2Offer
./macos/scripts/rebuild-local.sh
```

更多签名、小组件修复与开发说明见 [macOS 使用说明](macos/README.md)。

### Docker Compose

```sh
git clone https://github.com/Ao11Kaneki/Way2Offer.git && cd Way2Offer
docker compose -f web/docker-compose.yml up -d --build
```

打开 [http://localhost:8080](http://localhost:8080)，数据保存在宿主机的 `web/data/`（容器内 `/data`，需确保 UID `10001` 可写）。

> [!IMPORTANT]
> Web 端默认免登录，Compose 默认将 `8080` 端口映射到宿主机所有网卡。仅本机使用时请将 [web/docker-compose.yml](web/docker-compose.yml) 改为 `127.0.0.1:8080:8080`；公网或局域网共享前请配置 `WAY2OFFER_ACCESS_TOKEN` 并启用 HTTPS。

### Web 本地启动

- **macOS**：双击 [Way2Offer-Web.command](web/Way2Offer-Web.command) 或运行 `./web/start-web.sh`
- **Windows**：双击 [start-web.bat](web/start-web.bat)（停止：`web\start-web.bat stop`）
- **Linux**：运行 `./web/start-web.sh`（停止：`./web/start-web.sh stop`）

---

## AI 建库与面经导入

软件内置三套 Agent Skill 模板（在「知识库 → 建库与 Skill / 导入面经」或左侧「实习/正职」「项目」旁快捷入口获取指令），让外部 AI Agent 直接读写本地资料库，使用前请先脱敏：

| 手头的材料 | 内置 Skill | 产出内容 |
| --- | --- | --- |
| **项目源码** | `way2offer-project-bootstrap` | 全景学习文档（架构图 / 业务链路图 / 动画 SVG）+ 带源码依据的项目题与追问，支持增量更新 |
| **实习 / 工作材料** | `way2offer-experience-bootstrap` | 按输入素材定制化架构的脱敏复盘文档（Mermaid 链路图 + 循环动画 SVG）+ 配齐口述速答与详细解析的经历深挖题 |
| **面经文字 / 截图 / 文件** | `way2offer-import` | 检索防重、双层口述速答与追问频次累计，个人面经导入即生成带锚点口述参考回答 |

<details>
<summary>查看资料库默认路径与命令行工具说明</summary>

- **macOS 默认资料库**：`~/Library/Application Support/Way2Offer/InterviewLibrary/`
- **Web 默认资料库**：服务端数据目录下的 `library/`（Compose 默认为 `web/data/library/`）
- **共享 CLI（`tools/library.py`）**：支持 `export-interviews [--shareable] [--with-answers]` 按公司口径无损导出结构化面经，以及 `compact-storage` 历史归并与备份压缩。

</details>

---

## 数据与多端同步

- **整库迁移**：导出 `.w2obackup` 单文件，可在 macOS 与 Web 之间无损双向迁移。
- **端到端加密增量同步**：在「设置 → 多端同步」启用，支持 WebDAV 或本地同步文件夹；数据本地加密后上传，AI 密钥与本机路径留在各自设备，请妥善保存恢复密钥。详见 [多端同步支持与实测报告](docs/多端同步支持与实测报告.md) 与 [冲突处理设计](docs/多端同步开发设计.md)。
- **Obsidian 联动**：支持导出 ZIP 或直连本地 Vault（Docker 通过 `WAY2OFFER_OBSIDIAN_DIR` 挂载），按 `01_总题库`～`06_背诵清单` 固定序号归档。
- **应用内更新提醒**：自动检查 GitHub 最新 Release（支持免限流降级与 6 小时缓存），侧栏「设置」聚合展示更新与同步待处理角标。

## 开发与文档

| 目录 | 技术栈 | 本地测试 |
| --- | --- | --- |
| [macos/](macos/) | Swift 6 · SwiftUI · WidgetKit | `cd macos && swift test` |
| [web/](web/) | React 19 · TypeScript · Tailwind 4 · Go 1.24 | `cd web && make test` |
| [scripts/](scripts/) | 共享题库模板与资源同步 | `./scripts/sync-shared-assets.sh` |

延伸阅读：[更新日志](CHANGELOG.md) · [模拟面试使用说明](docs/模拟面试使用说明.md) · [项目题优先级排序](docs/项目题面试优先级排序.md) · [提示词与 Skill 验收](docs/提示词与Skill验收.md)

## 版权与第三方声明

本项目源码仅供个人学习、研究与体验使用，作者保留所有权利（All Rights Reserved）。第三方开源组件许可详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
