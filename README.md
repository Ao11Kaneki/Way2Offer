<p align="center">
  <img src="web/frontend/public/way2offer-icon.png" width="96" alt="Way2Offer 图标">
</p>

<h1 align="center">Way2Offer</h1>

<p align="center"><strong>把做过的项目讲清楚，把面试中卡住的问题带回每天的练习。</strong></p>

<p align="center">
  <a href="#功能亮点">功能亮点</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="#练一次项目面试">练一次项目面试</a> ·
  <a href="#建立个人题库">建立个人题库</a> ·
  <a href="#数据与同步">数据与同步</a> ·
  <a href="CHANGELOG.md">更新日志</a> ·
  <a href="docs/模拟面试使用说明.md">使用手册</a>
</p>

Way2Offer 是面向开发者的个人面试准备工具，集 **每日按量打卡、私人知识库、岗位模拟面试和投递进度管理** 于一体。你可以从自己的项目和面经里沉淀高频题单，结合目标岗位进行多轮模拟面试，把复盘时漏掉的知识点排进每天的学习计划，并在同一工作区跟踪各批次投递进展。

[下载 macOS 原生应用](https://github.com/Ao11Kaneki/Way2Offer/releases/latest) · [自部署 Web 端](#docker-compose) · [了解多端加密同步](#数据与同步)

![Web 端模拟面试首页，展示独立投递进度侧栏、知识库面试、自由 AI 面试、直接背诵与练习进度](docs/images/interview.png)

## 功能亮点

<table>
  <tr>
    <td width="50%" valign="top">
      <strong>每日按量打卡</strong>
      <p>按题数、次数或时长打卡，未完成的基本量自动结转。</p>
      <a href="docs/images/tasks.png"><img src="docs/images/tasks.png" width="100%" alt="算法完成 2 题，数据库复习完成 3 题"></a>
    </td>
    <td width="50%" valign="top">
      <strong>私人知识库</strong>
      <p>用 AI 从源码生成图解文档和项目题，与八股口述速答、面经一起多标签复习。</p>
      <a href="docs/images/library.png"><img src="docs/images/library.png" width="100%" alt="知识库中的项目题、多标签页、星标标记、口述速答与详细解析"></a>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>岗位模拟面试</strong>
      <p>结合简历和岗位 JD，选择面试轮次、题量和追问深度。</p>
      <a href="docs/images/setup.png"><img src="docs/images/setup.png" width="100%" alt="技术一面的题量和追问设置"></a>
    </td>
    <td width="50%" valign="top">
      <strong>逐题复盘</strong>
      <p>对照追问找出遗漏，回到薄弱题反复练习。</p>
      <a href="docs/images/review.png"><img src="docs/images/review.png" width="100%" alt="演示数据中的岗位匹配度、逐题评分和遗漏要点"></a>
    </td>
  </tr>
</table>

### 更多实用能力

<table>
  <tr>
    <td width="50%" valign="top">
      <strong>投递进度多维表格与时间线</strong>
      <p>独立一级导航的仿飞书多分表，支持全格双击直编、多列组合筛选、一键放大、统一状态胶囊与右侧进度时间线；节点可关联个人面经与岗位 JD，并联动 macOS「面试日程」桌面小组件。</p>
      <a href="docs/images/job-board.png"><img src="docs/images/job-board.png" width="100%" alt="独立投递进度多维表格、多列筛选胶囊、统一状态胶囊与关联个人面经的时间线"></a>
    </td>
    <td width="50%" valign="top">
      <strong>公司题单与双层图文题库</strong>
      <p>支持 38 个公司家族自动归集、八股「口述速答 + 详细解析」双层模式与追问独立频次排序；提供单题置顶、星标标记、全模块多标签页浏览、⌘V 粘贴插图及代码块高亮。</p>
      <a href="docs/images/company-bank.png"><img src="docs/images/company-bank.png" width="100%" alt="腾讯公司题单归集、单题置顶与星标、Mermaid 流程图、Lua 代码高亮与追问频次"></a>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <strong>多轮模拟面试与 AI 专项出卷</strong>
      <p>支持一面 → 二面 → 三面跨轮续面与目标公司高频考点联动；配套「AI 专项出卷 / 自由联动出题」与第一人称口述直答复盘，支持直接导入外部 AI 试卷或面评文件。</p>
      <a href="docs/images/multi-round.png"><img src="docs/images/multi-round.png" width="100%" alt="深色模式下的技术二面配置，衔接上一轮面评并联动目标公司高频考点"></a>
    </td>
    <td width="50%" valign="top">
      <strong>个人面经多轮串联与口述复盘</strong>
      <p>真实面经支持关联岗位 JD、多轮流程串联与一键续录，导入即结合项目、简历与八股生成带加粗锚点的第一人称口述参考回答；关联题卡可新标签直达并反哺追问频次排序。</p>
      <a href="docs/images/personal-chain.png"><img src="docs/images/personal-chain.png" width="100%" alt="个人面经 3 轮面试流程串联、关联 JD、带加粗锚点的口述参考回答与题卡跳转"></a>
    </td>
  </tr>
</table>

> 命令行导入工具同步支持完整脱敏原文留存、场次与题目/追问双层防重、双层口述速答与追问独立频次累计、`export-interviews [--shareable]` 按公司无损导出（含对外分享版）及 `compact-storage` 存储瘦身。

## 快速开始

| 使用场景 | 推荐方式 | 你会用到 |
| --- | --- | --- |
| 在自己的电脑上试用 | [Web 本地启动](#本地启动) | macOS、Windows 或 Linux，浏览器支持时可安装为桌面应用 |
| 在 NAS 或服务器上长期运行 | [Docker Compose](#docker-compose) | 一个 Web 服务和持久化数据目录 |
| 在 Mac 桌面查看任务、月历和面试日程 | [macOS 原生应用](#macos-原生应用) | macOS 14+、SwiftUI 和 WidgetKit 小组件 |

先下载并解压仓库，或运行以下命令。下文的启动命令均从仓库根目录执行。

```sh
git clone https://github.com/Ao11Kaneki/Way2Offer.git
cd Way2Offer
```

> [!IMPORTANT]
> Web 端默认免登录，Compose 默认将 8080 端口发布到宿主机的所有网络接口。仅供本机使用时，可将 [端口映射](web/docker-compose.yml) 改为 `127.0.0.1:8080:8080`。对外开放前请设置 `WAY2OFFER_ACCESS_TOKEN`，并通过 HTTPS 访问。

### 本地启动

从源码首次运行，推荐先启动 Docker Desktop 或 Docker Engine 并安装 Compose。macOS 和 Linux 也可以用 Go 1.24+、Node.js 24、npm 和 Make 在本机编译。

- **macOS** 双击 [Way2Offer-Web.command](web/Way2Offer-Web.command)。
- **Windows** 双击 [start-web.bat](web/start-web.bat)，停止时运行 `web\start-web.bat stop`。
- **macOS / Linux** 在终端运行 `./web/start-web.sh`，停止时运行 `./web/start-web.sh stop`。

浏览器会自动打开 [localhost:8080](http://localhost:8080)。第一次使用可以直接打开「知识库」，查看示例项目 OrderFlow，无需配置 AI。

### Docker Compose

```sh
docker compose -f web/docker-compose.yml up -d --build
```

打开 [localhost:8080](http://localhost:8080)。数据保存在宿主机的 `web/data/`，对应容器的 `/data`。请确保容器用户（UID 10001）对挂载目录有写权限。停止服务可运行 `docker compose -f web/docker-compose.yml down`。

### macOS 原生应用

支持 Apple Silicon 和 Intel。安装支持 Swift 6 的 Xcode 和 Go 1.24+ 后，运行以下脚本构建主应用、小组件和同步助手。脚本会替换已有的 `/Applications/Way2Offer.app` 并启动应用。

```sh
./macos/scripts/rebuild-local.sh
```

安装、签名、小组件和开发调试详见 [macOS 使用说明](macos/README.md)。

## 练一次项目面试

下面用 Web 端自带的 OrderFlow 示例走一遍。截图使用独立的演示数据。

### 1. 先试着回答，再看追问

打开「知识库 → 示例项目 OrderFlow」，找到 **OF-001**。先给自己一分钟，试着回答「高并发下单如何防止库存超卖与重复扣减？」

如果你提到了 Redis 预扣库存，再往下讲一步——**预扣成功，但创建订单失败了怎么办？** 对照题目里的参考答案和追问，看看自己漏掉了哪种异常情况。点击「加入背诵」，把这道题留给下一轮练习。

![知识库按项目、八股和算法分类，右侧展示 OF-001 的答案与追问](docs/images/library.png)

### 2. 根据目标岗位调整面试

| 今天想练什么 | 对应入口 | 练习方式 |
| --- | --- | --- |
| 检查刚才那道题能否独立讲清 | 模拟面试 → 知识库面试 | 从背诵题库抽题，答完查看评分与第一人称口述改进建议 |
| 准备一场或多轮技术面试 | 模拟面试 → 自由 AI 面试 | 选择简历、岗位描述（JD）与目标公司高频题单，支持一面 → 二面 → 三面连续模拟 |
| 通勤前快速过一遍薄弱题 | 模拟面试 → 直接背诵 | 支持每日出卷与 AI 专项出卷（题库精选 / AI 自由联动出题），默认展示口述速答并可展开详解 |
| 统一跟踪各公司投递与面试日程 | 投递进度（独立一级入口） | 用仿飞书多维表格与时间线记录进展、多列组合筛选、全格双击直编，并按节点关联个人面经与岗位 JD |

自由面试可以在软件内配置模型，也可以复制提示词到外部 AI，完成后导入回执。右侧预览会随设置变化，发送前可以检查将要交给模型的内容。

![深色模式下的自由 AI 面试配置，左侧选择技术一面和题量，右侧实时预览提示词](docs/images/setup.png)

### 3. 把复盘结果排进明天

如果刚才卡在库存回补，可以在「每日任务」里加一项「复述 OrderFlow 项目难点」，基本量设为每天 1 次。第二天先不看答案，依次回答这三个问题。哪一步失败了？库存怎么补回来？怎样保证只补一次？讲完再打开原场复盘，核对上次遗漏的要点。

![每日任务深色界面，滑动窗口已完成两题，数据库复习完成三题，还剩一次项目复述](docs/images/tasks.png)

## 建立个人题库

在「模拟面试 → 建库内置 Skill」或「知识库 → Agent 优化」中获取指引。让能访问相应材料的外部 AI Agent 在实际资料库中工作，使用前请先脱敏并确认材料可以交给所选服务。

| 手头的材料 | 对应 Skill | 得到的内容 |
| --- | --- | --- |
| 项目源码 | `way2offer-project-bootstrap` | 全景学习文档、带源码依据的项目题和追问，支持后续增量更新 |
| 实习或工作材料 | `way2offer-experience-bootstrap` | 经历复盘文档和围绕个人职责、决策与结果的题目 |
| 面经文字、截图或文件 | `way2offer-import` | 检索去重、双层口述速答与追问频次累计，个人面经导入即写口述参考回答 |

<details>
<summary>资料库在哪里？已有面经导入包怎么用？</summary>

- macOS 默认资料库位于 `~/Library/Application Support/Way2Offer/InterviewLibrary/`。
- Web 端使用服务端数据目录下的 `library/`。默认 Compose 部署可从宿主机打开 `web/data/library/`。选择包含 `data/bank.json` 的目录，仓库内的分发模板仅供初始化使用。
- Web 端「导入面经」支持桌面端的 `workflow_version: 2` 导入包。个人面经先选「我的真实面经」并关联项目或经历，再预览、确认入库并完成核验。题库、文件或归属变更后需重新预览。
- 两端共用 `tools/library.py`。直接运行导入工具需要 macOS 或 Linux 和 Python 3.9+。Docker 镜像已包含 Python，Windows 用户可使用 Docker。
- 命令行工具还支持 `python3 tools/library.py export-interviews [--shareable] [--with-answers]`（按公司家族口径无损导出结构化面经或对外分享版）与 `compact-storage`（历史记录归并与备份压缩）。

</details>

## 数据与同步

- **换设备**　使用 `.w2obackup` 整库备份，可在 macOS 与 Web 之间双向迁移。
- **多端日常使用**　在设置中启用端到端加密增量同步，选择 WebDAV 或本地同步文件夹。同步默认关闭，AI 密钥和本机路径等配置留在各自设备。请单独保存恢复密钥。
- **在 Obsidian 阅读**　可导出 ZIP。Docker 部署如需直接同步到 Obsidian，请在 [Compose 配置](web/docker-compose.yml) 中挂载笔记目录并设置 `WAY2OFFER_OBSIDIAN_DIR`。

了解[同步范围、限制与实测报告](docs/多端同步支持与实测报告.md)和[冲突处理设计](docs/多端同步开发设计.md)。

## 开发与文档

| 目录 | 内容 | 本地检查 |
| --- | --- | --- |
| [macos/](macos/) | SwiftUI 主应用与 WidgetKit 扩展 | `cd macos && swift test` |
| [web/](web/) | React 19、TypeScript、Tailwind CSS 4，Go 后端内嵌前端资源 | `cd web/frontend && npm ci && cd .. && make test` |
| [scripts/](scripts/) | 共享题库模板、榜单与品牌资源 | 修改共享资源后运行 `./scripts/sync-shared-assets.sh` |

进一步阅读 [模拟面试使用说明](docs/模拟面试使用说明.md) · [项目题优先级排序](docs/项目题面试优先级排序.md) · [提示词与 Skill 验收](docs/提示词与Skill验收.md)

## 版权与第三方声明

本项目源码仅供个人学习、研究与体验使用，作者保留所有权利（All Rights Reserved）。第三方组件的许可信息见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
