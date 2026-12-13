# Way2Offer

私人学习配额管理、知识库沉淀与 AI 模拟面试助手，提供 **macOS 原生桌面端** 与 **独立自部署 Web 端** 双平台版本，支持 `.w2obackup` 统一备份无损互导。

## 仓库目录

- [`macos/`](macos/README.md)：原生 SwiftUI macOS 14+ 桌面应用与 WidgetKit 小组件。
- `web/`：独立自部署 Web 端（React 19 + TypeScript + Tailwind v4 前端，Go 单二进制后端，免登录，支持 Docker 一键运行与 PWA 桌面安装）。
- [`docs/`](docs/模拟面试使用说明.md)：模拟面试使用说明、提示词与 Skill 验收文档。
- [`scripts/sync-shared-assets.sh`](scripts/sync-shared-assets.sh)：将共享内置榜单、模板与品牌图标同步至 Web 端。

## 快速开始

### macOS 原生端

```sh
cd macos
swift test
./scripts/rebuild-local.sh
```

完整说明见 [macos/README.md](macos/README.md)。

### Web 独立自部署端（开发中，按阶段交付）

```sh
cd web
docker compose up -d
```

默认无需登录，所有数据持久化在挂载卷 `/data` 中；如需暴露公网，可通过环境变量 `WAY2OFFER_ACCESS_TOKEN` 启用单密码访问保护。

## 版权与第三方声明

- 第三方开源组件许可声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
- 本项目源码仅供个人学习、研究与体验使用，作者保留所有权利（All Rights Reserved）。
