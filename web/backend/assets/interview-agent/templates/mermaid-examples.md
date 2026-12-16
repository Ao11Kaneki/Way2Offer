# Way2Offer 全景学习文档 · Mermaid 链路图示范

> 本文件摘自真实高质量全景学习文档，专门用于展示 **「全景链路图」** 与 **「旅程链路图」** 的版式、信息密度与 Mermaid 语法规范。
> Agent 生成新项目文档时，请模仿这里的层级划分、节点颗粒度与连线语义，但**所有节点、表名、脚本名和业务流程必须替换为目标项目的真实源码内容，严禁照抄示范业务名词**。

## 语法与排版底线
1. **统一纵向 `flowchart TD`**：兼顾 Obsidian 电脑端与手机端竖屏阅读，禁止超宽 `flowchart LR`。
2. **节点内换行用 `<br/>`**：禁止写 `\n`；节点内一般 2 行（第 1 行步骤编号与名称，第 2 行核心机制或交接对象）。
3. **带特殊字符的边标签必须加引号**：凡含 `()`、`/`、`<br/>`、空格的边标签一律写成 `|"..."|`。
4. **`subgraph` 使用 ASCII ID**（如 `J1`、`J2`），节点 ID 避开 `END` 等保留字（改用 `START_NODE`、`END_NODE`）。
5. **只用 Mermaid 画链路衔接，不用 Mermaid 画微观原理图**（微观机制全部手写动画 SVG）。

---

## 示范一：全景链路图（串联 3–4 段旅程 + 主干/旁路/多分支）

```mermaid
flowchart TD
  subgraph J1 ["旅程一：身份与商品目录（拿到凭证）"]
    L["1. 验证码登录<br/>Redis Lua 消费验证码"]
    C["多级商品目录缓存<br/>本地 Caffeine → Redis"]
    K["2. 创建商户凭证<br/>存 SHA-256 摘要 + 初始化账户"]
    L --> K
    C -.->|"展示商品与价目"| K
  end

  subgraph J2 ["旅程二：预下单与库存锁定（抢占额度）"]
    O1["3A. 普通商品<br/>短事务行锁建单"]
    O2["3B. 秒杀商品<br/>Lua 预扣库存 + Stream 异步建单"]
    P["4. 订单达成 PAID<br/>写 Outbox 履约事件"]
    G["5. 幂等履约<br/>Inbox 去重 + 唯一流水入账"]
    O1 --> P
    O2 --> P
    P --> G
  end

  subgraph J3 ["旅程三：支付扣款与结算（完成履约）"]
    Q["6. 发起 /v1/orders/pay"]
    A["7. 滑动窗口限流 + 分布式租约<br/>取得执行许可"]
    R["8. 锁账户 reserve 短事务<br/>available → frozen + 价格快照"]
    D["9. 选健康通道 + 事务外单次派发<br/>解析同步 / 异步回调"]
    S["10A. confirm + settle<br/>frozen → consumed<br/>退回差额"]
    X["10B. release<br/>frozen 退回 available"]
    F["10C. PARTIAL_FALLBACK<br/>按已确认部分结算"]
    V["10D. REVIEW 保留冻结<br/>定时对账扫描 / 人工结案"]
    Q --> A --> R --> D
    D -->|"拿到可信回执"| S
    D -->|"未发出 / 明确拒绝"| X
    D -->|"部分成功且状态明确"| F
    D -->|"超时 / 504 /<br/>结果未知"| V
  end

  subgraph J4 ["旅程四：统计、通知与排障（留下投影）"]
    U["11. 同事务写 Metrics Outbox<br/>Kafka 累加日表 + HLL UV 统计"]
    H["12. 状态变更通知<br/>异步推送与日志追踪"]
  end

  K --> Q
  G -->|"增加可用额度"| R
  S --> U
  S -.-> H
```

---

## 示范二：旅程链路图 A（简洁准备与交接型）

```mermaid
flowchart TD
  Start["手机号 + 6位验证码<br/>POST /auth/login"] -->|"verify-code.lua"| Session["签发登录会话 Token<br/>Redis Hash + 上下文传递"]
  Session -->|"携带 Session Token"| Catalog["浏览商品与配置目录<br/>本地 Caffeine → Redis"]
  Catalog -->|"选定目标商品"| Key["创建调用凭证 (sk-demo-...)<br/>存 SHA-256 摘要 + 权限范围"]
  Key -->|"同事务 INSERT IGNORE"| Acc["预建 tb_order_account<br/>交接至旅程二下单 / 旅程三结算"]
```

---

## 示范三：旅程链路图 B（高密度核心步骤型）

```mermaid
flowchart TD
  S1["第 1 步：凭证实时验密<br/>与 Idempotency-Key 意图重放"] -->|"新意图"| S2["第 2 步：参数预检与限流<br/>+ Lua 原子准入取得许可"]
  S2 -->|"持有许可"| S3["第 3 步：MySQL reserve 短事务<br/>锁账户、冻结预留额、存价格快照"]
  S3 -->|"释放行锁后"| S4["第 4 步：选健康通道 + SSRF 校验<br/>DISPATCHING 事务外单次派发"]
  S4 -->|"回执 / 回调响应"| S5["第 5 步：状态分流与四大结算路径<br/>finally 释放许可，交接旅程四"]
```
