<p align="center">
  <img src="web/frontend/public/way2offer-icon.png" width="96" alt="Way2Offer 图标">
</p>

<h1 align="center">Way2Offer v1.0</h1>

<p align="center"><strong>把做过的项目讲清楚，把面试中卡住的问题带回每天的练习。</strong></p>

<p align="center">
  <a href="#快速开始">快速开始</a> ·
  <a href="#练一次项目面试">练一次项目面试</a> ·
  <a href="#建立个人题库">建立个人题库</a> ·
  <a href="#数据与同步">数据与同步</a> ·
  <a href="docs/模拟面试使用说明.md">使用手册</a>
</p>

Way2Offer 是面向开发者的个人面试准备工具。你可以从项目源码、实习经历和真实面经整理题库，结合目标岗位做模拟面试，再把薄弱题排进复习计划。支持 **macOS 原生应用** 和 **独立自部署 Web 应用**，两端可单独使用，也可以加密同步。

![Web 端模拟面试首页，展示知识库面试、自由 AI 面试、直接背诵和练习进度](docs/images/interview.png)

## 快速开始

| 使用场景 | 推荐方式 | 你会用到 |
| --- | --- | --- |
| 在自己的电脑上试用 | [Web 本地启动](#本地启动) | macOS、Windows 或 Linux，浏览器支持时可安装为桌面应用 |
| 在 NAS 或服务器上长期运行 | [Docker Compose](#docker-compose) | 一个 Web 服务和持久化数据目录 |
| 在 Mac 桌面查看任务和月历 | [macOS 原生应用](#macos-原生应用) | macOS 14+、SwiftUI 和 WidgetKit 小组件 |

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

| 今天想练什么 | 从「模拟面试」进入 | 练习方式 |
| --- | --- | --- |
| 检查刚才那道题能否独立讲清 | 知识库面试 | 从背诵题库抽题，答完查看评分与复盘 |
| 准备一场后端技术一面 | 自由 AI 面试 | 选择简历和岗位描述（JD），设置轮次、题量、追问深度和面试风格 |
| 通勤前快速过一遍薄弱题 | 直接背诵 | 按每日配比或岗位 JD 生成背诵清单 |

自由面试可以在软件内配置模型，也可以复制提示词到外部 AI，完成后导入回执。右侧预览会随设置变化，发送前可以检查将要交给模型的内容。

![深色模式下的自由 AI 面试配置，左侧选择技术一面和题量，右侧实时预览提示词](docs/images/setup.png)

### 3. 把复盘结果排进明天

如果刚才卡在库存回补，可以在「每日任务」里加一项「复述 OrderFlow 项目难点」，每天讲一次。算法按题数记录，阅读按时长记录。**基本量**用于判断是否达标，未完成的部分会结转。**目标量**留给学有余力的日子，没完成也不会累积欠账。

![每日任务深色界面，滑动窗口已完成两题，数据库复习完成三题，还剩一次项目复述](docs/images/tasks.png)

## 建立个人题库

在「模拟面试 → 建库内置 Skill」或「知识库 → Agent 优化」中获取指引。让能访问相应材料的外部 AI Agent 在实际资料库中工作，使用前请先脱敏并确认材料可以交给所选服务。

| 手头的材料 | 对应 Skill | 得到的内容 |
| --- | --- | --- |
| 项目源码 | `way2offer-project-bootstrap` | 全景学习文档、带源码依据的项目题和追问，支持后续增量更新 |
| 实习或工作材料 | `way2offer-experience-bootstrap` | 经历复盘文档和围绕个人职责、决策与结果的题目 |
| 面经文字、截图或文件 | `way2offer-import` | 检索已有题目、去重、核对原文与追问后入库 |

<details>
<summary>资料库在哪里？已有面经导入包怎么用？</summary>

- macOS 默认资料库位于 `~/Library/Application Support/Way2Offer/InterviewLibrary/`。
- Web 端使用服务端数据目录下的 `library/`。默认 Compose 部署可从宿主机打开 `web/data/library/`。选择包含 `data/bank.json` 的目录，仓库内的分发模板仅供初始化使用。
- Web 端「导入面经」支持桌面端的 `workflow_version: 2` 导入包。个人面经先选「我的真实面经」并关联项目或经历，再预览、确认入库并完成核验。题库、文件或归属变更后需重新预览。
- 两端共用 `tools/library.py`。直接运行导入工具需要 macOS 或 Linux 和 Python 3.9+。Docker 镜像已包含 Python，Windows 用户可使用 Docker。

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
