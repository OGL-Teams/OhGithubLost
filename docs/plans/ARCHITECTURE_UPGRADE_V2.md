# 架构升级总纲 v2（全局架构升级蓝图）

> **更新时间 / Last Updated**：2026-12-22　**对应版本 / Version**：v27.2.0（计划面向 v28–v30 落地）
> **性质**：总体规划（非规范基线）。**这是架构升级的总纲**：权限网关只是其中一环（§7）。
> **配套**：`ARCHITECTURE_TREE.md`（现状树形分析）、`ARCHITECTURE_REORG_PLAN.md`（结构重整与 Mod 生态）、`PERMISSION_GATEWAY_SPEC.md`（§7 的执行细则）、`LAYER_COLLABORATION_SPEC.md`（层级协作协议：层内/跨层/请求对象/协作矩阵）。
> **本文回答**：架构要从「能跑、能守」升级到「可扩展、可组合、可开放、可长期演进」，**每一层各升什么、边界怎么定、怎么迁移、怎么验收**。

---

## 0. 一句话与总览

**v1 架构**（现状）：分层正确但层内粒度粗、能力面只读、跨层直连、Mod 生态缺位；权限、数据、状态、可观测性、质量体系都没有"标准件"。
**v2 架构目标**：把「分层」升级为「**分层 + 契约 + 标准件 + 插件点**」的架构——

```
                ┌────────────────────────────────────────────────┐
                │  App Shell（装配根：只做 wiring，不含逻辑）        │
                └───────────────┬────────────────────────────────┘
   ┌────────────────────────────┼────────────────────────────────┐
   │  L4 surface               │   Feature Slice（pages/<feature>）  │
   │  标准件：StateKit / DesignSystem / i18n / Motion / A11y       │
   ├────────────────────────────┼────────────────────────────────┤
   │  L3 contract（新增）       │   对外 + 层间契约（只增不改）        │
   ├────────────────────────────┼────────────────────────────────┤
   │  L2.5 mod host（新增）     │   Mod 宿主 + 权限网关（§7）         │
   ├────────────────────────────┼────────────────────────────────┤
   │  L2 domain                │   Domain Service（Command/Query）   │
   │  标准件：DomainBus / Events / Result / CachePolicy             │
   ├────────────────────────────┼────────────────────────────────┤
   │  L1 base + platform        │   NetKit / DiskKit / LogKit / CapabilityKit │
   ├────────────────────────────┼────────────────────────────────┤
   │  L0 kernel                │   Boot / Module / DI / Diagnostics / Contract │
   └────────────────────────────────────────────────────────────┘
```

**十一条升级主线**（下面每章一条，含"现状 → 目标 → 迁移 → 验收"四段）：

| # | 主线 | 一句话 | 章节 |
|---|---|---|---|
| 1 | 分层与模块契约 v2 | 模块从"注册表条目"升级为"带能力/版本/生命周期的服务描述符" | §1 |
| 2 | 内核 v2（启动 / DI / 事件 / 错误模型 / 生命周期） | 统一「命令-查询-事件」三件套与错误码模型 | §2 |
| 3 | 数据层 v2（Domain） | 每个域 = Port + Service + Command + Query + Result + CachePolicy | §3 |
| 4 | 网络与安全底座 v2 | 策略引擎化（限流/重试/镜像/DNS/缓存/脱敏 各自可插拔） | §4 |
| 5 | 状态管理与页面架构 v2 | StateKit 三件套（Async/Paged/Form）+ Feature Slice 目录规范 | §5 |
| 6 | 设计系统与体验层 v2 | Token v2 / 组件库 / 动效档位 / i18n 管线 / 响应式 / 无障碍基线 | §6 |
| 7 | 平台能力与**权限网关** | 平台能力注册表 + 统一权限网关（Mod 与 App 共用） | §7 |
| 8 | 扩展生态 v2（Mod / 插件点） | 契约面、页面级贡献、ModUiKit、签名与分发 | §8 |
| 9 | 可观测性 v2（日志 / 跟踪 / 指标 / 诊断 / 门禁运行期） | 结构化事件码 + traceId + 诊断快照导出 | §9 |
| 10 | 质量体系 v2（门禁 / 测试金字塔 / 性能预算） | 门禁从"逐文件脚本"升级为"分层规则引擎 + 基线冻结" | §10 |
| 11 | 安全与合规 v2 | 威胁模型、密钥边界、供应链、许可、隐私 | §11 |

---

## 1. 分层与模块契约 v2

### 1.1 现状
- 模块：`KernelModule` + `ModuleDescriptor`（id/layer/requires/provides/dependsOn）+ `ModuleBus`（能力唯一/缺失/环校验）；已够用，但**无版本、无升/降级钩子、无能力接口（只有字符串 key）**。
- 桥：三座层桥（BaseBridge/DomainBridge/SurfaceBridge）是静态单例 + 全局引用，桥方法 52+ 个。

### 1.2 目标
- **模块描述符 v2**（`kernel/contract/module.dart` 扩展，向后兼容）：
  - `describe()` 增：`apiVersion`（模块契约版本）、`optionalDeps`、`lifecycle: {init, ready, suspend, resume, stop}`、`health(): ModuleHealth`。
  - `provides` 从 `List<String>` 升级为 `Map<String, CapabilitySpec>`（`{version, stable: bool}`）。
  - **能力解析**：`context.cap<Capability>()` 类型安全取值（替代 `di.resolve<T>()` 散落用法），kernel 在 boot 时校验"要求的能力版本 ≤ 提供版本"。
- **层桥瘦身**：桥只保留「装配根注入」与「跨层事件转发」；业务方法全部下沉到各域 facade/contract。
- **分层规则 v2**（门禁化）：
  - L0 kernel 不依赖 base/domain/surface/platform/flutter。
  - L1 base 只依赖 kernel（presentation-free）；platform 只依赖 kernel。
  - L2 domain 只依赖 base 的接口（net/disk 的 port）与 kernel。
  - L4 surface 只通过 facade / contract 访问 L2+，禁止 import `domain/` 实现文件（只允许 domain 的 `contract/`）。
  - L2.5 mod 只依赖 contract + kernel；不得 import surface/flutter（UI 经 ModUiKit）。
  - **单点例外表**：`main.dart`（装配根）允许全层 import；其余一律按规则。

### 1.3 迁移与验收
- 新增 `tool/arch_audit.py`（替代 layer_audit 的粗粒度检查）：按"文件名/目录 → 允许的 import 层"矩阵校验，**基线冻结**（新违规必失败，存量违规逐文件还债）。
- 验收：`arch_audit` 0 新违规；`ModuleDescriptor v2` 至少 `base.layer / domain.layer / mod.host` 三个模块使用；能力解析单测覆盖版本不符拒绝。

---

## 2. 内核 v2（启动 / DI / 事件 / 错误模型 / 生命周期）

### 2.1 现状
- boot 六阶段（manifest → self_check → signature → modules → extensions → ready）已较完整；DI（KernelDi）已有 scope 概念雏形；错误模型分散（`GhAuthException(statusCode)`、`RepoFileFailure`、`IxDownloadError` 各自为政）；无全局事件总线（页面之间手工回调）。

### 2.2 目标
1. **启动 v3**：阶段间可挂「中间件」（健康检查/预热/迁移）；boot 报告结构化（每阶段耗时、模块状态），可导出；失败回滚与失败页链路保持。
2. **DI v2**：显式 scope（`app / mod:<id> / test`）；`dispose` 顺序确定（逆注册序）；`KernelDi.describe()` 输出依赖图（JSON），供诊断与 Mod 文档。
3. **统一错误模型**（新增 `kernel/contract/error_model.dart`）：
   ```dart
   abstract class OgLError implements Exception {
     String get code;          // 稳定错误码，如 OGL-GH-401 / OGL-DNS-409 / OGL-MOD-201
     String get domain;        // gh / ix / disk / net / mod ...
     String get userKey;       // i18n key（可选），presenter 用它本地化
     Object? get data;         // 结构化详情（不含敏感）
     bool get retryable;
   }
   ```
   - 现状异常类向它收敛（`GhAuthException` 等保留类名，但实现 `OgLError`，`userKey` + `code` 补齐）。
   - **错误呈现统一**：页面永远不 switch 异常类型，只 `ogLUserError(error)` → 按 `code/domain/userKey` 映射文案。
4. **领域事件总线**（`kernel/contract/event_bus.dart`）：`DomainEvent { type, scope, payload, ts }`；`EventBus.emit/on<T>()`；**静默丢弃不可作为错误处理**（订阅异常进诊断）。首批事件：`AccountSwitched`、`CacheInvalidated`、`DownloadStateChanged`、`SettingsChanged`、`ModStateChanged`、`RepositoryRenamed`。
5. **生命周期**：App 级 `AppLifecycleObserver`（resume/pause/detach）统一分发给模块；后台任务（下载/Mod/重索引）在 pause 时挂起。

### 2.3 验收
- 新增 `error_model_test`：所有 `OgLError` 子类必须有非空 `code` 且 `userKey` 能在 i18n 命中。
- `EventBus` 单测：emit/订阅/取消/异常隔离；`ModStateChanged` 驱动设置页刷新。

---

## 3. 数据层 v2（Domain）

### 3.1 现状
- `gh_api*.dart` 20 个 part 组成 GhApi；`repo_file_service` 1,892 行 138 方法；`ix_download` 1,671 行 113 方法；缓存三套（L1 CacheTransport、L2 GhReadCache、RepositoryCache + Journal/草稿）。
- 写操作结果模型不统一（`GhWriteResult` 只覆盖单文件；PR/Issue/Release 用 Map）。

### 3.2 目标
- **每个域 = 一组 Port + 一个 Service**：
  - `domain/gh/ports/{repo_port,issue_port,pr_port,release_port,search_port,user_port,check_port}.dart`（interface，供 surface 与 Mod contract 共用）
  - `domain/gh/service/{repo_service,issue_service,...}.dart` 实现 Port，内部用 `GhApi` + 缓存。
  - `domain/gh/contract/`：Command/Query/Result 类型（纯数据、可 JSON）。
- **三件套**：
  ```dart
  class MergePullCommand { final String repo; final int number; final String? method; final String? sha; }
  class UpdateRepoTopicsCommand { final String repo; final List<String> topics; }
  class PullQuery { final String repo; final int number; final bool timeline; }
  // 统一返回
  sealed class DomainResult<T> { }
  class Ok<T> extends DomainResult<T> { final T value; }
  class Conflict<T> extends DomainResult<T> { final T? current; final String baseSha; }
  class Failed<T> extends DomainResult<T> { final OgLError error; }
  ```
- **CachePolicy 对象化**：每个查询自带策略（TTL、是否可缓存、按账号隔离、失效事件）；取代 `ttlForPath` 巨函数（保留为兼容层，内部委托）。
- **写队列 / 离线**：`WriteJournal` 从「单文件缓存一致」推广为 **`domain/pending`**（PR 评论、Issue 新建等可排队，规则：仅幂等写才可离线排队；非幂等写显式拒绝离线）。
- **Port 化后对上层的收益**：surface 只 import `domain/contract`；Mod contract 可直接把 Port 作为能力接口；测试用内存 Port 实现（不再需要阻塞在真实 GhClient）。

### 3.3 验收
- `domain/gh` 每个写方法都有 Command + 返回值类型；`rg "Map<String, dynamic>" lib/surface/pages` 减到个位；
- 单测：`FakeGhPort`（内存）驱动 3 个页面逻辑，不触网。

---

## 4. 网络与安全底座 v2

### 4.1 现状
- `net_transport`（重试/换镜像/429）、`net_dns`（游戏化自建 DoH/UDP 解析器 1,285 行）、`net_read_cache`、`net_guard`、`io_net_transport`（手写重定向守卫）全部耦合在一个 `IoNetTransport` 里，`NetBridge` 是门面。

### 4.2 目标
- **管道化（Pipeline）**：`Request → [RateLimit] → [Cache] → [Retry] → [Mirror] → [DNS/TLS] → [Guard] → Response`，每层是实现同一中间件接口的类，可单测、可开关、可观测（每层耗时进 trace）。
- **DNS 引擎拆分**：`base/net/dns/{wire_codec,cache,resolver_udp,resolver_doh,race,service}`；`net_dns.dart` 1170 行 → 6 文件 ≤ 350 行/件。
- **SecurityPolicy 集中**：重定向守卫、字面量 IP 拦截、同源规则、敏感头、TLS 最低版本 — 集中为 `net/security.dart`，不再散落；Mod 的 `net:proxy` 复用同一 `SecurityPolicy`（一条代码路径）。
- **网络"健康"模型**：`NetHealth { online, dnsOk, tlsOk, lastError, via }` 作为事件发布，供设置页/通知/门禁使用。
- **Token / 密钥边界**：仅 `GhClient` 持有 token；所有日志/诊断/Mod 路径默认 redact（`ogLRedactSecrets`）；环境变量绝不进日志（门禁 `log_fidelity` 覆盖）。

### 4.3 验收
- `pipeline_test`：429 不重试换镜像；缓存层不加总耗时统计；每层可单独 enable。
- `net_dns` 拆分后 `net_dns_test` 全绿且 `net_dns.dart` ≤ 350。

---

## 5. 状态管理与页面架构 v2

### 5.1 现状
- 控制器三件套已有（`AsyncController`、`PagedController`、`NoticeCenter`），但页面里大量 `setState` + 手工 `_busy/_rev/_loaded` 变量；god file 4 个（repo 5,910 / settings 2,965 / search 1,987 / issue 1,383）。

### 5.2 目标
- **StateKit 三件套规范化**：
  - `AsyncController<T>`（读一次）、`PagedController<T>`（分页/刷新/去重）、**新增 `FormController<T>`**（字段、校验、提交中、服务端错误、脏检测——覆盖 6 个新建/编辑页）。
  - **`ActionRunner`**：统一「写操作」：防重入、busy、失败弹通知 + 日志、timeout、回滚钩子。
  - **`SelectionController`**：多选/批量（本轮未接线的批量操作、PR 评审批次）。
- **Feature Slice 目录规范**（每个页面目录结构固定）：
  ```
  pages/repo/
    repo_page.dart          // 壳：AppBar/TabBar/路由参数（≤ 300 行）
    tabs/{code,issues,pulls,releases,branches,commits,actions,tags,settings}.dart
    sheets/{branch,stargazers,file_details}.dart
    widgets/{repo_header,meta_bar,tree_row}.dart
    repo_state.dart         // 本 feature 的 State/Controller
    README.md               // 映射：本 feature 用哪些 i18n 分片、哪些 facade、哪些 controller
  ```
- **页面禁止**：直接 `setState` 管理异步数据（门禁可查 `initState` 内 `_future = api.` 之类）；直接 `showDialog`（统一 `ogLShowDialog`）；直接读 `settings.settings`（经 facade/`ctx`）。
- **表单统一**：`FormController` 提供 `fieldErrors / submitError / busy / dirty / submit()`；`PopScope` 脏检查由它给出；所有新建页（repo/release/gist/issue/comment）迁移。

### 5.3 验收
- `FormController` 单测；4 个 god file 降到 ≤ 800；`state_audit.py`（新门禁）检查页面目录模板完整性。

---

## 6. 设计系统与体验层 v2

### 6.1 现状
- 已有 `OgL*` 令牌（space/radius/font/icon/color），`buildOgLTheme`、动效档位表、i18n 38 语种、`OgLUiKit` 草案在 Mod 里。
- 问题：UI 门禁豁免过宽（26.7% 整文件 ALLOW）；对比度只审暗色；`ogLShowDialog` 未接动效档位；`liveRegion` 全仓 0；无统一"页面骨架"组件。

### 6.2 目标
- **Design Tokens v2**：颜色/排版/间距/圆角/阴影/动效/图标七类令牌完整（md 内容已定义），**语义色明暗双档**、对比度门禁双档运行；**组件令牌**（按钮/卡片/输入/列表行/空态/错误态/加载态）独立成 `view/design/`。
- **PageKit（页面骨架标准件）**：
  - `OgLPageScaffold`（AppBar + 内容限宽 720 + 刷新 + 四态 + 安全区 + 底部留白）；
  - `OgLAsyncSection`（区块级加载/空/错，替代各页手写）；
  - `OgLFormSection`（表单分组 + 校验 + 提交条）——由 `FormController` 驱动。
- **动效**：`ogLShowDialog` 接档位；删除关键词白名单式豁免；`OgLPressScale` 走档位；所有隐式动画 `TweenAnimationBuilder` 需显式 `curve`。
- **i18n 管线 v2**：保持 38 语种 × 31 分片；新增 `i18n_shard_check` 进 CI；new-page 时用 `i18n_scaffold.py` 生成分片骨架；`i18n_key_audit` 覆盖全 surface（不止 pages）。
- **无障碍基线**：每个交互元素有 `Semantics` label；`liveRegion` 用于错误/加载完成通知（`SemanticsService.announce` 辅助）；触控目标 ≥ 48；`accessibility_audit.dart` 在 widget test 中批量检查（`tester.ensureSemantics`）。
- **响应式**：`OgLBreakpoints` 三档（compact <600 / medium 600–1024 / expanded ≥1024）；`OgLContentMax` 限宽落地；大字号（3.2×）回归用例进 screenshot matrix。

### 6.3 验收
- `ui_audit` ALLOW 规则二元化 + 对比度双档 + `motion_audit` 收紧后全绿；
- `PageKit` 组件单测 + golden；关键 5 页用 `OgLPageScaffold`。

---

## 7. 平台能力与权限网关

### 7.1 现状
- `platform/` 只有窗口/音频；`surface/controller/permissions.dart` 是 App 自己的 Android 权限网关（与 Mod 无关）。

### 7.2 目标
- **Platform Capability Registry（平台能力注册表）**：
  - 能力：`clipboard`、`notification`、`window`、`audio`、`storage(SAF)`、`share/uri`、`backgroundTask`、`networkInfo`。
  - 每个能力 = spec（能力名/权限等级/宿主实现/降级行为），由 `PlatformCapabilityRegistry` 统一提供，surface 与 Mod 都通过它取用。
  - **App 侧权限**（Android runtime permission）与**Mod 侧权限**（权限网关）在同一个注册表登记，避免两套。
- **权限网关（`lib/mod/perm/`）** — 见 `PERMISSION_GATEWAY_SPEC.md`，它与架构的其他部分关系：
  - 权限网关是 **§1 模块契约 v2** 的"能力层"在运行期的裁决器；
  - 它的"权限目录"来自 **§8 contract** 的 `permissions.json`；
  - 它的"配额/限流/审计"复用 **§9 observability 的事件码与日志**；
  - 它的"平台能力"由 **§7 PlatformCapabilityRegistry** 提供实现。
  - **App 自身** 也走同一 `OgLPermAudit` 逻辑（不经过 Mod 网关，但产生同构事件码）。

### 7.3 验收
- `PlatformCapabilityRegistry` 可用（App 侧 6 个能力先迁移）；`perm_audit` 门禁；权限网关 G0–G6 按 spec 推进。

---

## 8. 扩展生态 v2（Mod / 插件点）

详见 `ARCHITECTURE_REORG_PLAN.md` §6 + `PERMISSION_GATEWAY_SPEC.md`。此处只列架构级要点：

1. **`lib/contract/`** 是对外唯一契约面：models / capabilities / events / manifest / permissions.json（单一事实来源，生成 Dart + 文档 + 权限校验表）。
2. **插件点（slot）注册表**：`bottomNav.more` / `repo.tab` / `settings.section` / `discover.category` / `appbar.action` / `command.palette` / `page` 七类，由宿主 `SlotRegistry` 管理；**App 内置页面也不特殊**（可走同一注册表），从而 Mod 与内置功能同构。
3. **ModUiKit = 官方组件子集（受控）**：与 §6 的 Design Tokens 同源；`ModUiKit` 的属性表由 `contract` 的 `#docs` 注释生成。
4. **Mod host 生命周期**：`mod.host` 作为 L2.5 模块注册在 ModuleBus，依赖 `base.layer`、`domain.layer`，提供 `mod.host/mod.perm/mod.contract` 三个能力。
5. **分发**：本地 `.oglmod` + Dev 目录热载；v2 签名索引。

### 8.1 验收
- 四个 `examples/mods/`（M0–M3）通过 `oglmod check`；
- `SlotRegistry` 单测：注册/卸载/热载/冲突；一个内置页面走 slot 注册（验证同构）。

---

## 9. 可观测性 v2

### 9.1 现状
- `KernelDiagnostics`（环形 buffer + 文件 sink + 脱敏）、`OgLAppLog`/NoticeCenter、`NetGuard`/`DiskGuard` 运行期门禁。

### 9.2 目标
- **结构化事件**：所有错误/状态事件带 `{code, domain, severity, traceId, accountId(哈希), elapsedMs, data}`；事件码统一表（`OGL-<DOMAIN>-<NNN>`）由 `tool/event_code_audit.py` 核对（代码里出现的 `OGL-*` 必须在 `docs/EVENT_CODES.md` 中有条目）。
- **Trace**：`OgLTrace` 从"空壳"升级为轻量 trace（span 栈 + 采样 1% + 环形 64 条），关键链路带 traceId（HTTP → GhClient → service → page）。
- **诊断快照导出**：设置→关于→"导出诊断包"（文本 zip：日志尾部、di 描述、模块健康、网络体检、设置摘要（脱敏）、trace）——用户可复制发给开发者。
- **运行期门禁 2.0**：NetGuard/DiskGuard/ModGuard 统一 `RuntimeGate` 接口；每 30s 巡检 + 事件驱动；快照面板在设置页「网络体检」中展示。
- **崩溃处理**：`FlutterError.onError` + `PlatformDispatcher.onError` → 结构化 critical 事件 + 本地崩溃文件（下次启动可导出）。

### 9.3 验收
- `event_code_audit` 进 CI；诊断导出功能可用；traceId 在 1 条网络失败上能串起 3 层日志。

---

## 10. 质量体系 v2（门禁 / 测试金字塔 / 性能预算）

### 10.1 现状
- 30 支审计脚本（`tool/*_audit.py`）+ `gate_of_gates` 13 支；size_audit 基线反复上调；ui_audit 整文件豁免 26.7%；tests 71 文件 (~14.3k 行) 但关键路径（OAuth 取消、登录门、缓存一致性编排、权限网关）缺测试。

### 10.2 目标
- **门禁 2.0 = 规则引擎**：把散落的脚本合并为 `tool/gates/`：`arch`（分层/依赖）、`style`（ui/motion/perf/contrast）、`content`（i18n/legal/docs）、`build`（ci/action pin）、`size`（基线冻结）、`state`（页面模板/控制器规范）六类，每类可独立运行；**统一 JSON 报告** + 统一 `--fix`/`--baseline`。
- **基线冻结策略**：`tool/gate_baseline.json` 记录（文件 → 指标 → 当前值），CI 只允许"低于或等于基线"，**提升基线需单独 PR 标签 `baseline-bump`**。
- **测试金字塔**：
  - L1 纯单元（domain/base/kernel，占 60%）：新增 `FakePort` 内存实现，不连网不连盘；
  - L2 widget/controller（surface controller + PageKit，占 30%）：新增 `ModUiKit` 与 `FormController` 测试；
  - L3 集成/截图（占 10%）：screenshot matrix 保留，加入 320dp / 3.2× 缩放 / 深色 三档；
  - **对抗测试**：权限网关 A–J（spec §7）；
  - **覆盖率口径**：不追求行覆盖，而是"每个 command 至少一条正常+一条冲突/拒绝"。
- **性能预算**：启动到首帧 ≤ 1.5s（低端机 ≤ 2.5s）；单页卡顿帧 < 1%；列表滑帧 ≤ 16ms（中端）；网络首字节 P50 ≤ 400ms（缓存命中 ≤ 30ms）；可用 `tool/perf_budget_audit.py` 读取 benchmark 输出。

### 10.3 验收
- `gates/` 六类目录 + 统一入口；`gate_baseline.json` 落地；CI 严格模式只读基线不允许上调；
- CI 时长不增（合并脚本、缓存）。

---

## 11. 安全与合规 v2

- **威胁模型**（以 `PERMISSION_GATEWAY_SPEC.md` §1 为底）扩展到全 App：凭据边界、日志脱敏、网络中间人（自定义 DNS/DoH 时）、备份导出（SAF）、剪贴板、截图、下载文件路径、依赖供应链。
- **密钥边界**：Token 只在 `GhAuthService`/`GhClient`；OAuth client_secret 随包分发是已知设计债（PKCE 缓解），文档标注；不得进日志/诊断/Mod。
- **供应链**：Action 全钉 SHA（已有）；依赖锁定说明；第三方许可清单（`NOTICE` 与 `ogLDependencyLicenses` 同步，有测试）；pubspec 依赖白名单与来源核查。
- **隐私**：无遥测；设备语言/时区只用于本地显示；诊断导出显式用户触发。
- **合规**：法律文本只以 LICENSE 为准（`legal_audit`），38 语种译本仅参考。

---

## 12. 候选 ADR（架构决策记录）清单

| ADR | 标题 | 结论（建议） |
|---|---|---|
| ADR-001 | 采用 v2 分层契约（L0/L1/L2/L3/L4 + L2.5） | 通过 |
| ADR-002 | 错误模型统一为 `OgLError`（code/domain/userKey/data/retryable） | 通过 |
| ADR-003 | 领域事件总线采用同步 fan-out + 异步订阅者 | 通过 |
| ADR-004 | 数据层采用 Port/Service/Command/Query/Result 五件套 | 通过 |
| ADR-005 | 网络底座改为中间件管道（RateLimit/Cache/Retry/Mirror/DNS/Guard） | 通过 |
| ADR-006 | StateKit 增加 FormController/ActionRunner/SelectionController | 通过 |
| ADR-007 | 页面采用 Feature Slice 目录规范 + PageKit 骨架 | 通过 |
| ADR-008 | 设计 Token 与 ModUiKit 同源；对比度双档门禁 | 通过 |
| ADR-009 | 引入 PlatformCapabilityRegistry，App 与 Mod 权限同表 | 通过 |
| ADR-010 | Mod 权限网关（`(capability, scope, risk)` + fail-closed） | 通过（详见 spec） |
| ADR-011 | Mod 开发语言 v1 = Dart Isolate + 声明式 JSON；WASM 留 v2 | 通过 |
| ADR-012 | 门禁合并为六类规则引擎 + 基线冻结（提升需单独 PR） | 通过 |
| ADR-013 | 可观测性统一事件码表 + traceId + 诊断快照导出 | 通过 |
| ADR-014 | i18n 保持 38 语种 × 31 分片；新增 `shard_check` 进 CI | 通过 |
| ADR-015 | 启动保持六阶段 + 三桥 seal；桥方法只减不增 | 通过 |

---

## 13. 迁移路线（v28 → v29 → v30）

| 发布 | 目标 | 内容（可独立 PR 的条目） |
|---|---|---|
| **v28（结构冻结 + 标准件）** | 不动行为，只打地基 | ① `arch_audit` + 基线冻结；② 错误模型 `OgLError` 落地（旧异常实现它）；③ `FormController` + `ActionRunner`；④ PageKit 三组件 + 迁移 3 页；⑤ `i18n_shard_check` 进 CI；⑥ 对比度双档、`ui_audit` ALLOW 二元化；⑦ `PermAudit` 事件码表 |
| **v29（数据层 + 网络底座）** | 内部重构 | ① domain Port/Service/Command/Query/Result（gh 先行）；② `repo_file_service` / `ix_download` 拆分；③ net 管道化 + `net_dns` 拆 6 件；④ 事件总线落地（AccountSwitched/CacheInvalidated/DownloadStateChanged）；⑤ Feature Slice 迁移 repo/settings/search/issue；⑥ `lib/contract/` preview 目录 + `mod.host` 骨架（只读 MVP） |
| **v30（生态 + 可观测性）** | 开放能力 | ① 权限网关 G0–G6；② Mod 宿主 + ModUiKit + SlotRegistry + Dev 热载；③ 可观测性 v2（trace/诊断导出/事件码审计）；④ 门禁 2.0（六类 + 基线冻结）；⑤ 测试金字塔补强 |

每个发布都遵守：**本地累积 → 门禁全绿 → 发布前一次推送 → 一次构建**。

---

## 14. 风险与不变量

**不变量（任何阶段不得破坏）**
1. 启动确定性：验签、清单校验、六阶段顺序、失败页兜底；
2. 分层方向：无反向依赖；`main.dart` 是唯一装配根；
3. Token 不出宿主、不进日志/诊断/Mod；
4. i18n 38 语种 × 31 分片键集合一致（`i18n_scan --check` 必绿）；
5. 法律声明只以 LICENSE 为准；
6. 门禁基线只许降（提升需 `baseline-bump` 标签）。

**风险**
| 风险 | 缓解 |
|---|---|
| 大拆分导致行为回归 | 先写 characterization tests 再拆；每阶段独立 PR；发布前一次全量门禁 |
| 门禁被"改松" | 规则引擎改动视为代码改动，需评审；`gate_of_gates` 保留反向验证 |
| Mod API 过早冻结 | `lib/contract/` v29 前标 preview；`contract_diff_audit` 拦破坏性变更 |
| 性能退化（管道/事件/权限） | perf_budget_audit；每层中间件只做 O(1) 记账 |
| 测试跟不上重构 | 每拆一个文件同步迁一条测试；CI 失败先修复合入 |
| 文档漂移 | `docs_audit` 扩到 guides 版本戳与链接；本文与 plan 文档随阶段更新 |

---

## 15. 与现有文档的关系

- 本总纲是「全局架构升级」的**入口**；`ARCHITECTURE_REORG_PLAN.md` 是它的**结构细化**（§1–§5 的执行版 + §6 Mod 生态），`PERMISSION_GATEWAY_SPEC.md` 是 **§7 的执行细则**，`ARCHITECTURE_TREE.md` 是**现状地图**。
- 落地某阶段后同步：`docs/ARCHITECTURE.md`、`docs/ARCHITECTURE_COM.md`、`docs/SURFACE_LAYERING.md`、`docs/guides/GATES_REFERENCE.md`、`CHANGELOG.md`。

---

## 16. 全量能力升级清单（必做 + 可选，全量收录）

> 口径：**必做** = 影响正确性/架构地基/发布质量，进入本轮或紧随其后的发布；**可选** = 增强/体验/远期能力，**不删除、全部保留在册**，按优先级排期。本轮 audit12 发现的「有 API 无 UI」「已知未接线」也收在这里，避免遗漏。
> 标记：`【必】` 必做、`【选·高】` / `【选·中】` / `【选·低】` 可选；`v28/v29/v30/∞` 为建议落点（∞ 表示暂不排期但保留）。

### 16.1 架构地基（必做）
| # | 条目 | 级别 | 落点 |
|---|---|---|---|
| A1 | 统一错误模型 `OgLError{code,domain,userKey,data,retryable}` + 旧异常适配 | 【必】 | v28 |
| A2 | `EventBus` + 6 个首批领域事件（AccountSwitched/CacheInvalidated/DownloadStateChanged/SettingsChanged/ModStateChanged/NetHealthChanged） | 【必】 | v28 |
| A3 | `DomainResult<T>`（Ok/Conflict/Failed）+ Command/Query 值对象规范 | 【必】 | v28 |
| A4 | StateKit：`FormController` / `ActionRunner` / `SelectionController` | 【必】 | v28 |
| A5 | PageKit：`OgLPageScaffold` / `OgLAsyncSection` / `OgLFormSection` | 【必】 | v28 |
| A6 | `arch_audit.py` + `gate_baseline.json`（基线冻结）+ `state_audit.py` | 【必】 | v28 |
| A7 | `ModuleDescriptor v2`（apiVersion / optionalDeps / lifecycle / health / CapabilitySpec）+ `context.cap<T>()` | 【必】 | v29 |
| A8 | `lib/contract/` preview + `tools/contract_diff_audit.py` | 【必】 | v29 |
| A9 | net 中间件管道化 + `net_dns` 拆 6 件 + SecurityPolicy 集中 | 【必】 | v29 |
| A10 | `platform/` → `PlatformCapabilityRegistry`（App 与 Mod 同表） | 【必】 | v29 |
| A11 | Mod 宿主 `lib/mod/` + 权限网关 `lib/mod/perm/`（G0–G6） | 【必】 | v30 |
| A12 | `lib/contract/` → 正式（去 preview）+ `CONTRACT_CHANGELOG.md` | 【必】 | v30 |
| A13 | 可观测性 v2：`traceId` 贯穿、`OgLTrace` span、诊断快照导出、`event_code_audit` | 【必】 | v30 |
| A14 | 门禁 2.0：六类规则引擎（arch/style/content/build/size/state）+ 统一 JSON 报告 | 【必】 | v30 |

### 16.2 数据层（domain）升级
| # | 条目 | 级别 | 落点 |
|---|---|---|---|
| D1 | `domain/gh/ports/*`（7 个 Port）+ `service/*` + `domain/contract/` | 【必】 | v29 |
| D2 | `repo_file_service` 拆 6 件（probe / batch / commit / guard / result / service） | 【必】 | v29 |
| D3 | `ix_download` 拆 4 件（manager / planner / verifier / session） | 【必】 | v29 |
| D4 | `gh_models` 按域拆（repo/issue/pr/user/release/draft/search） | 【必】 | v29 |
| D5 | CachePolicy 对象化（保留 `ttlForPath` 为兼容层） | 【必】 | v29 |
| D6 | `DomainPendingQueue`：幂等写离线排队（评论、issue 创建、标签） | 【选·高】 | v30 |
| D7 | GraphQL 聚合查询（仓库概览、Issue 列表带 labels/assignees 一次取） | 【选·中】 | ∞ |
| D8 | 远端仓库全文索引缓存（本地索引 code search） | 【选·低】 | ∞ |
| D9 | 多账号并发会话（同时保持 2 个登录并各自缓存） | 【选·中】 | ∞ |
| D10 | `GhApi` 响应模型强类型化（去 `Map<String,dynamic>`，仅保留原始层） | 【必】 | v29 |

### 16.3 功能补齐（API 已有 · UI 未接线；来自 audit 6D）
| # | 条目 | 级别 | 落点 |
|---|---|---|---|
| F1 | PR 写操作：合并（含 mergeable 检查）/ 关闭 / 重开 / 新建 PR / 请求评审 | 【必】 | v29 |
| F2 | PR 评审：评审列表、发表评审（COMMENT/APPROVE/REQUEST_CHANGES）、行内评论、时间线 | 【必】 | v29 |
| F3 | Checks / Statuses：PR 与 Commit 页 CI 状态徽标 + 详情（`checkRuns`/`combinedStatus`） | 【必】 | v29 |
| F4 | Issue 时间线（`issueTimeline`）与评论/事件合并展示 | 【必】 | v29 |
| F5 | 里程碑：列表 / 增删改 / 指派到 issue | 【必】 | v29 |
| F6 | 指派人：候选人选择（`assignees` 接口）替代手输登录名 | 【必】 | v29 |
| F7 | Watch/Subscriptions：watch/unwatch（`setRepoSubscription`）、订阅者列表（`subscribers` 接口） | 【必】 | v29 |
| F8 | 分支保护详情（`GET branches/{b}/protection`）在分支列表展示 | 【必】 | v29 |
| F9 | Release 编辑/删除权限门控（`canWrite`）、附件上传、targetCommitish 选择 | 【必】 | v29 |
| F10 | Repo 元信息：`watchers` 语义纠正为星标（另加 `subscribersCount`） | 【必】 | v28 |
| F11 | Topics 保存（已修 `PUT /topics`）→ 前端反馈与回填 | 【必】 | v28 |
| F12 | 搜索结果分页 / 加载更多 / 结果计数 / 排序 / 语言筛选 | 【必】 | v29 |
| F13 | 发现页：动态分页、Issues 分页、更多分类、最近搜索 | 【必】 | v29 |
| F14 | 仓库内代码搜索：结果分组（文件/行）、筛选、在仓库内限定（已做前缀） | 【必】 | v29 |
| F15 | 站内通知页 `github_notifications_page` 接线（铃铛 → 站内通知/运行日志两段） | 【必】 | v28 |
| F16 | 用户主页增强：仓库分页、关注数更新、贡献图（contributions 图表） | 【选·高】 | v30 |
| F17 | 仓库洞察页增强：提交活跃度折线、发布节奏、语言历史 | 【选·中】 | ∞ |
| F18 | 下载：暂停/恢复/取消（全平台）、队列排序、限速 | 【选·高】 | v30 |
| F19 | 编辑器：搜索/替换全部、多光标、语法高亮扩展、行号跳转 | 【选·中】 | ∞ |
| F20 | Gist：创建/编辑多文件、评论、星标 | 【选·中】 | ∞ |
| F21 | Actions：手动触发（已做）、重跑全部/失败、取消运行、日志下载（已做）、产物预览 | 【选·高】 | v30 |
| F22 | 仓库设置：可见性/默认分支/归档/迁移/删除（已做）+ 协作者管理、标签 CRUD、分支保护编辑 | 【选·高】 | v30 |
| F23 | Release：草稿、预发布切换、生成发布说明（generate-notes）、标签选择 | 【选·中】 | ∞ |
| F24 | Issue：转移仓库、锁定原因选择、reaction、sub-issues、依赖关系 | 【选·中】 | ∞ |
| F25 | 组织/团队页（成员、团队、组织仓库） | 【选·低】 | ∞ |
| F26 | 仓库页：文件历史（commits for path）、blame、diff 视图增强（并排/折叠上下文） | 【选·高】 | v30 |
| F27 | 快捷键体系（命令面板接入、自定义绑定） | 【选·中】 | v30 |
| F28 | 导出/分享：仓库信息卡分享图、诊断包导出、设置导出/导入 | 【选·中】 | v30 |
| F29 | 桌面（Windows/Linux）与 Web 再发布（CI 已 Android-only，属可选恢复） | 【选·低】 | ∞ |
| F30 | iOS/macOS 重新支持 | 【选·低】 | ∞ |

### 16.4 体验 / UI / 设计系统
| # | 条目 | 级别 | 落点 |
|---|---|---|---|
| U1 | Design Tokens v2 完整化（七类令牌 + 组件令牌） | 【必】 | v28 |
| U2 | 对比度双档（明/暗）门禁 + 浅色语义色修正（3.78–4.03 → ≥4.5） | 【必】 | v28 |
| U3 | `ui_audit` ALLOW 二元化（按 文件+规则），清除 26.7% 整文件豁免 | 【必】 | v28 |
| U4 | 动效：`ogLShowDialog` 接档位、`OgLPressScale`/`OgLDivider` 接档位、收紧 `motion_audit` 白名单 | 【必】 | v28 |
| U5 | 无障碍：全交互元素语义标签、`liveRegion` 播报错误/加载、48dp 命中、读屏回归测试 | 【必】 | v28 |
| U6 | 响应式：`OgLBreakpoints` 三档 + `contentMax` 720 限宽落地 + 大字号（3.2×）回归 | 【必】 | v28 |
| U7 | PageKit 迁移（repo/settings/search/issue/登录/首页等） | 【必】 | v29 |
| U8 | 骨架屏与四态统一（全部页面走 `OgLAsyncSection`） | 【必】 | v29 |
| U9 | 页面进入/退出过渡统一走 `OgLAnim` 档位；减少动效（reduce-motion）联动 | 【必】 | v28 |
| U10 | 主题：动态配色（Material You）开启/关闭正确联动；自定义字体启动预热 | 【必】 | v28 |
| U11 | 空态/错误态文案统一（`ogLUserError` + 空态 CTA 规范） | 【必】 | v28 |
| U12 | 图标体系（`OgLIcons` 全量收编，禁裸 IconData） | 【必】 | v28 |
| U13 | 宽屏双栏布局（平板：列表+详情两栏） | 【选·高】 | v30 |
| U14 | 桌面窗口：多窗口、系统托盘、菜单栏 | 【选·低】 | ∞ |
| U15 | 主题编辑器（用户自定义种子色/圆角/密度） | 【选·中】 | ∞ |
| U16 | 动态壁纸/插画头图（首页、个人页可变头图） | 【选·低】 | ∞ |
| U17 | 音效/触感反馈体系（成功/警告/错误） | 【选·中】 | v30 |
| U18 | 新手引导 v2（按功能分步、可跳过、进度记忆） | 【选·中】 | v30 |
| U19 | 无障碍大字号专用布局（≥2.0× 时切换单列/更大触控） | 【选·高】 | v30 |
| U20 | 应用内截图分享/长图导出 | 【选·低】 | ∞ |

### 16.5 网络 / 安全 / 数据（含可选）
| # | 条目 | 级别 | 落点 |
|---|---|---|---|
| N1 | net 中间件管道化 + 可观测（每层耗时） | 【必】 | v29 |
| N2 | `net_dns` 拆分 + IPv6 + DoH 完整性校验 | 【必】 | v29 |
| N3 | SecurityPolicy 集中（重定向/IP 拦截/同源/敏感头/TLS 下限） | 【必】 | v29 |
| N4 | DNS 缓存持久化（重启保留，TTL 遵守） | 【选·中】 | v30 |
| N5 | 网络诊断一键导出（DNS 结果/TLS 链/延迟） | 【选·高】 | v30 |
| N6 | 代理支持（HTTP/SOCKS5，系统代理检测） | 【选·中】 | ∞ |
| N7 | 下载断点续传跨重启（已部分）+ 队列持久化 | 【选·高】 | v30 |
| N8 | 离线缓存浏览（已缓存仓库/issue 只读） | 【选·中】 | ∞ |
| N9 | 证书固定（可选，高风险自签名场景） | 【选·低】 | ∞ |
| N10 | 应用锁（生物识别/PIN） | 【选·中】 | ∞ |
| N11 | 端到端加密备份（设置/书签/草稿导出加密） | 【选·低】 | ∞ |
| N12 | 遥测（默认关闭，显式 opt-in，仅匿名崩溃统计） | 【选·低】 | ∞ |
| N13 | 自动更新检查（GitHub Releases 提示，已做检查更新） | 【必】 | v28 |

### 16.6 质量 / 测试 / 文档
| # | 条目 | 级别 | 落点 |
|---|---|---|---|
| Q1 | 门禁 2.0（六类 + 基线冻结 + JSON 报告） | 【必】 | v30 |
| Q2 | `gate_of_gates` 反向验证扩展到全部新门禁（≥10 支） | 【必】 | v28 |
| Q3 | 测试金字塔：内存 Port（FakeGhPort/FakeNet/InMemoryDisk）+ 页面 controller 测试 | 【必】 | v29 |
| Q4 | 对抗测试 A–J（权限网关/SSRF/DNS 重绑/路径穿越/配额/跨账号/UI 冒充/确认泛滥/崩溃隔离/审计失败） | 【必】 | v30 |
| Q5 | 截图矩阵加 320dp / 3.2× 缩放 / 深色 三档 | 【必】 | v28 |
| Q6 | 性能预算门禁（首帧/滑帧/缓存命中耗时） | 【选·高】 | v30 |
| Q7 | 文档：树形架构、协作协议、事件码表、Mod API 文档自动生成 | 【必】 | v29 |
| Q8 | 契约变更日志 `CONTRACT_CHANGELOG.md` | 【必】 | v30 |
| Q9 | 本地化 CI：`i18n_shard_check` 进主干 + 死键扫描 + 娱乐语种豁免表 | 【必】 | v28 |
| Q10 | 文档死链/版本戳/数字自动核对扩到 guides 与 release_notes | 【必】 | v28 |
| Q11 | Mutation/属性测试（一致性引擎 D1–D9） | 【选·低】 | ∞ |
| Q12 | 可复现构建（可重现 APK 字节级对比） | 【选·低】 | ∞ |

### 16.7 平台 / 封装 / 生态
| # | 条目 | 级别 | 落点 |
|---|---|---|---|
| P1 | `PlatformCapabilityRegistry`（App 与 Mod 同表） | 【必】 | v29 |
| P2 | Mod 宿主 + 权限网关 + ModUiKit + SlotRegistry | 【必】 | v30 |
| P3 | Dev 模式热载 + `oglmod` 脚手架/校验 + 示例 Mods（4 个） | 【必】 | v30 |
| P4 | Mod 分发：本地 `.oglmod` 导入 | 【必】 | v30 |
| P5 | Mod 商店/签名索引（静态 JSON + ed25519） | 【选·中】 | ∞ |
| P6 | WASM 计算型 Mod（v2） | 【选·低】 | ∞ |
| P7 | 后台定时任务（宿主调度，5min 起） | 【选·中】 | v30 |
| P8 | 小组件（Android AppWidget：仓库动态/下载进度） | 【选·低】 | ∞ |
| P9 | 分享接收（Share target：分享链接快速打开仓库） | 【选·中】 | v30 |
| P10 | 深链/App Links（github.com 链接唤起） | 【选·高】 | v30 |
| P11 | 通知渠道细分（下载/系统/Mod 独立渠道） | 【选·中】 | v30 |
| P12 | Android 14+ 预测性返回 / 大屏适配 | 【选·中】 | v30 |

### 16.8 排期摘要
- **v28**：A1–A6、A8、D10、F10/F11/F15、U1–U6/U9–U12、N13、Q2/Q5/Q9/Q10、P1；
- **v29**：A7、D1–D5、F1–F9/F12–F14、N1–N3、Q3/Q7、U7/U8；
- **v30**：A11–A14、D6、F16/F18/F21/F22/F26/F27/F28、U13/U17/U18/U19、N4/N5/N7、Q1/Q4/Q6/Q8、P2–P4/P7/P9/P10/P11/P12；
- **∞（保留不删除）**：其余 `【选·中/低】` 条目。

### 16.9 否决/不做（也在此登记，避免反复讨论）
| 条目 | 决定 | 理由 |
|---|---|---|
| OAuth client_secret 随包分发 | 维持现状（用户已决定） | 标准 Web Flow 需要；PKCE 缓解；再改需服务端 |
| 私有服务端代码进开源仓库 | 否 | 用户明确拒绝 |
| 遥测默认开启 | 否 | 隐私原则（仅 opt-in 可选） |
| 内置 Mod 商店需联网 | 否（v1 本地导入，v2 静态索引） | 无私有服务端原则 |
| 回 Go/Flutter 之外的 UI 框架 | 否 | 已定 Flutter |
| 强制登录 | 否 | 游客模式保留 |

## 17. v28 落地进度（2026-12-23，本地累积未推送）

> 标 ✅ 为已落地并通过全量门禁（29 支 → PASS 27 / WARN 2 / FAIL 0）；标 ⏳ 为进行中。

| 条目 | 状态 | 落地物 / 备注 |
|---|---|---|
| A1 `OgLError` 统一错误模型 | ✅ | `lib/kernel/contract/error_model.dart`；`GhAuthException` / `GhUnmergeableException` / `GhRateLimitException` / `GhNotFoundException` / `NetException` / `IxActionLogsException` 已实现；`error_presenter` 最先按 `userKey` 出文案 |
| A2 `EventBus` + 首批事件 | ✅（部分事件） | `lib/kernel/contract/event_bus.dart`（`EventBus` + `OgLDomainBus`）；已发射 `account.switched`（`GhAuth.switchTo`）、`cache.invalidated`（`GhApi.invalidateReadCache`）、`settings.changed`（`OgLSettingsController.apply`）、`net.health.changed`（`NetBridge.runSelfTest`）；订阅者已在 `SurfaceModule.onRegister` 接 `account.switched`（失效读缓存）与 `settings.changed`（downloadConnections 同步）；`download.stateChanged`（`_applyStatus` / 库事件分支）、`net.health.changed` 已接；`mod.stateChanged` 待 `lib/mod/` 宿主落地 |
| A3 `DomainResult<T>` | ✅（契约） | `lib/kernel/contract/domain_result.dart`（`DomainOk/DomainConflict/DomainFailed` + `when` + `guardDomain/Sync`）；尚未逐接口迁移 |
| A4 StateKit 三件套 | ✅ | `FormController`（+ `FormSource` 契约）、`ActionRunner`、`SelectionController`；单测 `test/surface/statekit_controller_test.dart`、`selection_controller_test.dart` |
| A5 PageKit + 迁移 3 页 | ✅ | `lib/surface/view/page_kit.dart`（`OgLPageScaffold` / `OgLAsyncSection` / `OgLFormSection`）；迁移 `new_gist_page` / `new_issue_page` / `new_repo_page` |
| A6 `arch_audit` / `state_audit` / 统一门禁 | ✅ | `tool/arch_audit.py`（v2 矩阵，0 违规）、`tool/warn_audit.py`、`tool/state_audit.py`、`tool/gate_manifest.json` + `tool/gate_runner.py` + `tool/gates.sh`；CI 已接 `arch_audit` / `gate_i18n_shards` / WARN 汇总 |
| U2 对比度双档 | ✅ | `tool/contrast_audit.py` 明暗双档、4.5:1；浅色语义色修为 `#116329 / #7D4E00 / #0550AE` |
| U3 `ui_audit` ALLOW 二元化 | ✅ | `ALLOW` 改为 `(理由, 允许规则集合)`，删除 10 个无命中的整文件豁免 |
| 架构重整（repo 页切片） | ⏳ | `repo_page.dart` 5910 → 3162 行；已拆 `repo_shared` / `commits` / `issues` / `pulls` / `releases` / `branches` / `actions` / `branch_sheet` / `settings_tab`；余 `_CodeTab`（~1970 行，含文件操作对话框待拆 ops）与 `_RepoPageState` |
| F10 关注者语义 | ✅ | `GhRepo.subscribersCount`（读 `subscribers_count`）；`watchers` 保留为 `watchers_count` 旧别名（= stars）；元信息条与 `RepoInsightsPage` 改传 `subscribersCount`；单测 `test/domain/gh_test.dart` |
| F11 Topics 回填 | ✅ | `repo_settings_tab._saveBasic`：`savedTopics` 以 `PUT /topics` 返回值为准（此前用 PATCH 旧快照回填会把新值盖回去） |
| F15 站内通知接线 | ✅ | `NotificationsPage` 顶部分段「站内通知 / 运行日志」（新增 `notifications_page.activityLog` 38 语种）；`dashboard_page` 铃铛传 `surface`；`GithubNotificationsPage` 说明改「已接入」 |
| WARN 清理 | ✅（部分） | `warn_audit` emptyCatch 11 → 0（各处补原因注释）；`state_audit` 10 → 8（initStateDirect/README 已清）；其余为 bigFiles / setStateHeavy 存量提示 |
| Q2 元门禁扩展 | ✅ | `gate_of_gates.py` 由 13 支扩到 21 支（新增 arch / i18n-shards / i18n-dead / warn / state / size / ux-copy / log-fidelity），错 CWD 仍全部通过 |
| Q9 本地化门禁 | ✅（部分） | `gate_i18n_shards` 已进 CI；新增 `tool/i18n_dead_keys.py`（WARN，动态前缀白名单 `netDiag`/`accelScope`）并删除 11 个死键（38 语种 ×11 条，死键归零）；娱乐语种豁免表待补 |
| A8 / D10 / U1 / U4–U6 / U9–U12 / N13 / Q5 / Q9 / Q10 / P1 | 待办 | 见 §16 表 |

### 17.1 阶段结论（v28 第一轮，2026-12-23）

**本轮已落地（本地提交，未推送）**

| 领域 | 内容 |
|---|---|
| 门禁体系 | `gate_manifest.json`（30 支）+ `gate_runner.py` + `gates.sh`；`arch_audit` v2（0 违规）、`warn_audit`、`state_audit`、`gate_i18n_shards`（38×31）、`i18n_dead_keys`（死键 0）、`contrast_audit` 明暗双档、`ui_audit` 按（文件, 规则）二元豁免；CI 接入 arch / i18n-shards / WARN 汇总；元门禁 13 → 21 支 |
| 内核契约 | `OgLError`（6 个旧异常已实现，`error_presenter` 优先 `userKey`）、`EventBus` + `OgLDomainBus`（5 类事件已发射、2 个订阅者）、`DomainResult<T>`（`when` + `guardDomain`） |
| StateKit / PageKit | `FormController`（+ `FormSource`）、`ActionRunner`、`SelectionController`；`OgLPageScaffold` / `OgLAsyncSection` / `OgLFormSection`；迁移 `new_gist_page` / `new_issue_page` / `new_repo_page` |
| repo 页切片 | `repo_page.dart` 5910 → 3164 行；`repo/` 下 9 个切片（shared / commits / issues / pulls / releases / branches / actions / branch_sheet / settings_tab） |
| 功能修正 | F10 `subscribersCount`、F11 Topics PUT 回填、F15 铃铛「站内通知/运行日志」两段（38 语种新增 `activityLog`）、Q9 死键清理（11 键 × 38 语种） |
| 规范清理 | `settings_page` initState 收口、`repo/` 与 `issue/` README 补齐、11 处空 catch 补原因注释 |

**本地状态**：相对 `origin/main` 领先 107 个提交（含此前 audit12 全部本地提交）；全量门禁 30 支 → PASS 27 / WARN 3 / FAIL 0（WARN 均 0 命中或存量提示）。按约定**只在发布新版本前一次性推送**。

**v28 余项（下一轮起）**：`_CodeTab` 文件操作对话框拆离（需先抽 ops 再迁 `RepoCodeTab`，保证新文件 ≤1500 行）、`_RepoPageState` 收拢、`U1` Design Tokens v2、`U4` 弹窗动效档位、`U5` 无障碍、`U6` 响应式、`U9`–`U12`、`N13`、`Q5`、`Q10`、`D10`、`A8`、`P1`；`mod.stateChanged` 待 `lib/mod/` 宿主；`i18n` 娱乐语种豁免表待补。
