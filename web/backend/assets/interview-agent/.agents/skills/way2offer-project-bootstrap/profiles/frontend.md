# 前端 / Web 全栈项目专精指南

适用于 React / Vue / Next.js / Nuxt / Svelte / TypeScript Web 应用、可视化平台与前端工程化项目。

## 源码测绘重点
1. **架构与状态流**：路由与权限守卫、全局状态管理（Store/Context/Pinia/Redux）、服务端状态与缓存失效（React Query/SWR/SSR）。
2. **渲染与交互性能**：长列表虚拟化、重渲染避免（memo/细粒度响应式）、防抖节流、大文件上传/流式渲染、Canvas/SVG/WebGL 优化。
3. **网络与安全**：请求拦截、Token 刷新并发队列、断网/超时重试、XSS/CSRF 防护、SSE/WebSocket 断线重连。
4. **工程化与构建**：Vite/Webpack 分包与 Tree-shaking、微前端/Monorepo、类型安全、首屏加载（LCP/CLS/INP）与线上错误监控。

## 文档与出题口径
- **真实落点**：精确到核心组件、自定义 Hook/Composable、Store 模块、请求拦截器、构建配置与样式方案。
- **反问思考**：聚焦竞态请求覆盖旧数据、频繁重渲染卡顿、内存泄漏、Token 过期并发重登、白屏与跨浏览器兼容。
- **排障速查表**：按页面/路由列出排查顺序（Network 请求与响应 → 状态树快照 → 渲染火焰图/重绘 → 构建产物与 SourceMap）。
- **追问方向**：SSR vs CSR 权衡、状态拆分粒度、首屏性能优化量化、复杂交互边界场景。
- **宏观 Leader 面视角**：技术栈与状态/构建方案选型调研、业务体验痛点拆解、首屏指标（LCP/INP/包体积）与交互流畅度前后量化口径、线上兼容性踩坑复盘与工程化防线沉淀。
