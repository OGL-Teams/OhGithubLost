# 层级协作协议规范（层内 / 跨层 / 请求契约）

> **更新时间 / Last Updated**：2026-12-22　**对应版本 / Version**：v27.2.0（规划稿）
> **配套**：`ARCHITECTURE_UPGRADE_V2.md`（总纲）、`ARCHITECTURE_REORG_PLAN.md`（结构重整）、`PERMISSION_GATEWAY_SPEC.md`（权限）、`ARCHITECTURE_TREE.md`（现状）。
> **本文回答**：每一层「有什么、能调谁、层内怎么协作、跨层用什么请求对象、同步还是异步、错误怎么传、谁负责超时/重试/缓存/追踪」。

---

## 1. 层定义与拥有的契约

| 层 | 代号 | 职责（一句话） | 拥有（唯一可改） | 可调用（白名单） | 严禁 |
|---|---|---|---|---|---|
| 内核 | **L0** `kernel` | 启动、模块装载、DI、日志、错误模型与事件总线契约 | `kernel/contract/**`（层间契约）、boot 六阶段、`KernelDi`、`EventBus`、`KernelDiagnostics` | 仅 `dart:*`（+ 纯计算库） | 依赖 base/domain/surface/platform/flutter；网络/磁盘 I/O（日志 sink 除外） |
| 底座 | **L1** `base` | 传输、DNS、缓存落盘、日志落盘、存储（SAF） | `base/net/**`、`base/disk/**`、`base/log/**`、`base_bridge.dart` | L0（contract/log/di）、**platform 能力门面**（`ogLDetectPlatform` 等，2026-12-22 评审裁决） | 依赖 domain/surface/flutter；知道 GitHub 语义；写 UI 文案 |
| 平台 | **L1** `platform` | 窗口 / 音频 / 剪贴板 / 通知 / 系统权限的能力门面 | `platform/**` | L0 | 依赖 base/domain/surface/flutter（窗口/音频库除外） |
| 领域 | **L2** `domain` | GitHub / 下载 / 系统信息的所有业务规则与数据编排 | `domain/{gh,ix,sys}/**`、`domain/contract/**`、`domain_bridge.dart` | L0、L1（接口/port） | 依赖 surface/platform；`showDialog`；持有 UI 状态 |
| 扩展宿主 | **L2.5** `mod` | Mod 装载、契约代理、权限网关、配额、Dev 热载 | `mod/{host,perm,ui_kit,dev}/**`、`contract/**` | L0、L1（经宿主）、L2（经 domain port/contract） | import `surface/**`、`flutter/**`；直接拿 token |
| 展示 | **L4** `surface` | 页面、控制器、视图组件、设计系统、i18n、设置模型 | `surface/{pages,view,controller,facade,core}/**`、`types.dart`、`settings.dart` | L0、**经 facade** 访问 L2（`domain/contract` 类型）、`platform` 能力、`lib/contract` | 直接 import `domain/**` 实现文件；`base/**`（装配根除外）；`dart:io`（pages 禁止） |
| 装配根 | **App** `main.dart` | 唯一 wiring 点：建模块、注入闭包、启动 | `main.dart` | 全部层 | 写业务逻辑 |

**速记**：**只向下调（数字越大越"上层"），跨层不跳级**——L4 不能直接摸 L1（除 `platform` 能力与 `contract` 暴露的只读类型），必须经 facade/contract；L2 不能摸 L4。唯一例外 `main.dart`。

---

## 2. 层内协作（每一层内部怎么分工、谁调谁、传什么）

### 2.1 L0 kernel 内部

```
ModuleBus（能力注册/解析/拓扑校验）
   ↑ register(ModuleDescriptor v2)            ↓ context.cap<Capability>()
KernelLifecycle（有序启停：init→ready→suspend→resume→stop）
   ↑ onRegister/onStart/onStop                  ↓ 回滚（逆序）
KernelDi（scope: app / mod:<id> / test）
   ↑ register<T>(factory) / registerInstance   ↓ resolve<T>()（仅装配期与模块内）
KernelDiagnostics（事件环形 buffer + sink）
   ↑ log(level, domain, code, data)            ↓ 查询/导出
EventBus（领域事件）
   ↑ emit(DomainEvent)                          ↓ on<T>(handler) → StreamSubscription
Boot（六阶段 + 中间件）
```

| 层内交互 | 请求形状 | 同步/异步 | 失败语义 |
|---|---|---|---|
| `module_bus.register(desc)` | `register(ModuleDescriptor v2)` | 同步（校验）+ 异步（`onRegister`） | 抛 `KernelModuleBusError(code)`；boot 失败即中止并回滚 |
| `context.cap<T>()` | 类型参数 T（能力接口，在 `kernel/contract` 声明） | 同步 | 缺能力 → `KernelCapabilityError`（boot 前静态校验） |
| `di.resolve<T>()` | 类型参数 T | 同步 | 未注册 → `KernelDiError('unregistered')`；封存后注册 → 拒绝 |
| `lifecycle.stop()` | 无参 | 异步（逆序 `onStop`） | 单个失败只记 `OGL-KERNEL-2xx`，不阻断其余 |
| `diagnostics.log(entry)` | `KernelLogEntry{ts, level, domain, code, message, data, traceId}` | 同步（非阻塞） | sink 异常进 `sinkErrors`，不抛 |
| `eventBus.emit(event)` | `DomainEvent{type, scope, payload, ts, traceId}` | 同步 fan-out；订阅异常被捕获 | 永不向 emit 抛出 |

**层内禁令**：kernel 模块不得互相 `resolve` 具体实现（只能 `cap<T>()`）；事件 payload 必须是 `contract` 类型（不可传 `BuildContext`/`Widget`/闭包）。

### 2.2 L1 base 内部

```
[网络管道] NetBridge（门面）
   Request ─▶ RateLimitMW ─▶ CacheMW ─▶ RetryMW ─▶ MirrorMW ─▶ Transport(IoNetTransport)
                                                                    ├─ DnsService（内置/自定义/DoH/竞速 + 缓存）
                                                                    └─ TlsClient / RedirectGuard / IpBlockGuard
   Response ─▶ NetObserver（NetGuard 采集）→ NetHealth 事件
[磁盘栈] DiskBridge（门面）→ RepositoryCache（D1–D9）→ WriteJournal → DiskFileStore（原子写）
                              DraftStore / DiskKv / DiskGuard
[日志栈] OgLLogFile（脱敏 → 分天滚动 → 候选目录）← OgLAppLog / Diagnostics sink
[存储]   OgLStorage（三档：internal / public / safDir）+ SAF bridge
```

| 层内交互 | 请求形状 | 同步/异步 | 失败语义 |
|---|---|---|---|
| `net.send(NetRequest)` | `NetRequest{method,url,headers,body,timeoutMs,traceId}` | 异步 | `NetException{kind,statusCode,retryAfter,body}`（实现 `OgLError`） |
| 中间件 `handle(next, req)` | 同一 `NetTransport` 接口（装饰器） | 异步 | 原样上抛；每层只补自己字段（耗时/重试/命中） |
| `dns.resolve(host)` | `host: String` | 异步（带超时） | `DnsResult{ips, via, cached, ms}`；全失败抛 `DnsException(code)` |
| `cache.read/write` | `CacheKey{scope, repo, branch, path}` + `CacheEntry` | 异步 | 读缺 → `null`；写冲突 → `WriteOutcome`；磁盘错记 `OGL-CONS-*` |
| `fileStore.readText/writeText` | `(relPath, content)` | 异步 | `FileSystemException` 包装为 `DiskException(code)` |
| `log.append(entry)` | `KernelLogEntry` | 同步入队 + 异步落盘 | 永不抛（失败 stderr 兜底 + 计数） |
| `storage.plan()` | 无参 | 异步 | `OgLStoragePlan{mode, root, userVisible, safTreeUri}` |
| `guard.check()` | 无参 | 异步 | `GuardSnapshot` + 事件 `OGL-NET-Gxx` / `OGL-DISK-Gxx` |

**层内禁令**：中间件之间不得互相调用（只走 `next`）；DNS 层不做 HTTP；`DiskCache` 不知道 GitHub 概念（`CacheRemote` 由 domain 实现）。

### 2.3 L2 domain 内部

```
facade ──▶ DomainService（gh: Repo/Issue/Pull/Release/...；ix: Download；sys: Sys）
            ├─▶ Port（interface：RepoPort/IssuePort/...；测试可换 Fake）
            ├─▶ GhApi（HTTP 端点层，part 化；URL/解析/错误映射）
            ├─▶ RepositoryCache（L2/L3，D1–D9）
            ├─▶ PendingQueue（离线可重放写）
            └─▶ EventBus.emit（AccountSwitched / CacheInvalidated / RepositoryRenamed）
```

| 层内交互 | 请求形状 | 同步/异步 | 失败语义 |
|---|---|---|---|
| `service.execute(Command)` | `XxxCommand{纯数据字段}` + `cachePolicy?` | 异步 | `DomainResult<T>`（`Ok/Conflict/Failed`）；仅编程错误抛 `OgLError` |
| `service.query(Query)` | `XxxQuery{字段; refresh: bool}` | 异步 | `DomainResult<T>`；命中缓存 `Ok(value, cached: true)` |
| `port.xxx(...)` | Port 方法（与 Command 一一对应） | 异步 | 只抛 `OgLError` |
| `pending.enqueue(cmd)` | 幂等写 Command + 幂等键 | 异步 | 非幂等写拒绝（`Failed(OGL-DOMAIN-40x)`） |
| `events.emit(evt)` | `DomainEvent`（L0 契约） | 同步 fan-out | 订阅异常隔离 |

**层内禁令**：Service 不得互相直接调用（跨域走 Port 或事件）；Command 不含闭包/`BuildContext`；domain 不弹窗、不读设置。

### 2.4 L2.5 mod 内部

```
ModHost ──▶ ModLoader（发现/解析 manifest/校验 apiVersion/minAppVersion/签名）
             └─▶ ModRuntime（Isolate 管理、RPC endpoint：SendPort ↔ 方法表）
                   ├─▶ ModPermGateway（capability+scope+risk → allow/deny；令牌；配额；审计）
                   ├─▶ ContractAdapter（contract 接口 → 宿主实现）
                   ├─▶ SlotRegistry（pages/slots 贡献点注册）
                   └─▶ ModUiBridge（ModUiKit 描述树 → Flutter Widget，主题 token 注入）
ModDev ──▶ 目录热载（poll 1s）、错误覆盖层、oglmod 校验
```

| 层内交互 | 请求形状 | 同步/异步 | 失败语义 |
|---|---|---|---|
| Mod → Host RPC | `{id, method, args, traceId}`（JSON） | 异步（超时 5s） | `{ok:false, code:'OGL-MOD-2xx'}`；超时 `OGL-MOD-214` |
| Host → Mod 事件 | `{event, payload}` 单向 | 异步 | 投递失败不计；不 ack |
| PermGateway.check | `(modId, permToken, method, argsDigest)` | 同步 | 返回 `PermAllow`（库私有构造）或抛 `PermDenied` |
| UiBridge 构建 | `ModWidgetNode`（描述树） | 同步 | 未知节点 → 占位 + 诊断 |
| SlotRegistry.register | `SlotContribution{slot, id, builder}` | 同步 | 冲突 → 后注册失败 `OGL-MOD-602` |

**层内禁令**：ContractAdapter 不写业务；PermGateway 不执行；ModRuntime 不直接访问 `DomainBridge`。

### 2.5 L4 surface 内部

```
pages/<feature>/
  x_page.dart         壳（路由参数、PageScaffold、TabBar）         ← 仅组合
  x_state.dart        控制器（Async/Paged/FormController + ActionRunner）
  tabs/ | sheets/ | widgets/   子视图（无状态优先）
  README.md           映射：i18n 分片 / facade 入口 / 控制器 / 事件订阅
facade/              页面唯一对 L2 的入口（读 + 写；闭包注入）
controller/          通用控制器（Async/Paged/Form/Action/Selection/Notice/Haptics）
view/                Design System（tokens + components + motion + async 四态）
core/i18n/           文案加载与语言名称
settings.dart        设置模型与持久化控制器
```

| 层内交互 | 请求形状 | 同步/异步 | 失败语义 |
|---|---|---|---|
| Page → Controller | 构造时注入 `loader` / `onManualRefresh` / `onError` | — | 控制器不抛到 build；状态 `{loading,error,data,done}` |
| Page → Facade | `facade.gh.mergePull(MergePullCommand)` → `Future<DomainResult<T>>` | 异步 | 失败 → `ActionRunner` 转 `OgLNotifier`（按 `error.userKey`） |
| Controller → View | `Listenable` 通知 rebuild | 同步 | `ListenableBuilder` / `AsyncView` |
| Page → EventBus | `eventBus.on<DownloadStateChanged>()` | 异步 | 订阅在 `dispose` 取消 |
| Page → SlotRegistry | 读 `slots['repo.tab']` 渲染 | 同步 | 无贡献空 |

**层内禁令**：页面不直接 `http`/`File`；不用 `setState` 管异步数据；不直接读 `settings.settings`；弹窗统一 `ogLShowDialog`。

---

## 3. 跨层协作：标准请求链（每一跳的契约）

### 3.1 查询链（读）——`surface → facade → service → port → GhApi → net pipeline`

```
Page(_load)                         // 1. 页面：把「用户意图」变成 Query
  └─▶ facade.gh.getRepo(RepoQuery(repo:'a/b', refresh:false))
        └─▶ RepoService.query(RepoQuery)               // 2. Service：缓存策略 → 命中原样返回
              └─▶ RepoPort.fetch(repo)                 // 3. Port：接口（测试可换 Fake）
                    └─▶ GhApi.repo('a/b')              // 4. API：URL/解析/错误映射 → 模型
                          └─▶ GhClient.send(GhRequest) // 5. Client：限流/缓存/重试/追踪
                                └─▶ NetBridge.send(NetRequest)  // 6. Pipeline
                                      ├─▶ DnsService.resolve('api.github.com')
                                      └─▶ Transport/TLS → NetResponse
```

| 跳 | 请求类型（输入） | 返回类型（输出） | 同步性 | 超时 | 重试 | 缓存 | traceId |
|---|---|---|---|---|---|---|---|
| Page→Controller | `Future<T> Function()` loader | `T` 或抛 → 控制器转 `error` | 异步 | 由 facade | — | 控制器短时快照 | 继承 |
| Page→Facade | `Query` 值对象（不可变） | `Future<DomainResult<T>>` | 异步 | — | — | — | 新建/继承 |
| Service | `Query` + `CachePolicy` | `DomainResult<T>` | 异步 | 透传 | — | L2/L3（`RepositoryCache`） | 贯穿 |
| Port | 领域参数 | `Future<T>` 或 `OgLError` | 异步 | 透传 | — | — | 贯穿 |
| GhApi | `(fullName, 参数)` | 强类型模型 | 异步 | 透传 | — | — | 贯穿 |
| GhClient | `GhRequest` | `GhResponse` | 异步 | `timeoutMs` | 仅 GET/HEAD | L1 无凭据 GET + L2 账号级 | 贯穿 |
| NetBridge | `NetRequest` | `NetResponse` | 异步 | 15s 连接 / 30s 总 | 状态码重试策略 | `CacheTransport` | 贯穿 |
| Dns/TLS | `host` | IP 列表 / TLS 会话 | 异步 | 2s 竞速 / 5s 总 | 竞速 + 回退系统 | `DnsCache` | 贯穿 |

### 3.2 写入链——`surface → facade → service(Command) → port → GhApi → GitHub → 回写缓存/事件`

```
Page(点击“合并”)
  └─▶ ActionRunner.run(() => facade.gh.mergePull(MergePullCommand(...)))   // 防重入/busy/超时/统一错误
        └─▶ PullService.execute(Command)
              ├─▶ 前置校验（canWrite / state / mergeable）
              ├─▶ PullPort.merge(number, {method, sha}) → MergePullResult
              ├─▶ 失败：409/405 → DomainResult.conflict；422 → Failed(OgLError(OGL-GH-422))
              ├─▶ 成功：CacheInvalidated(repo+pr) 事件 + PendingQueue.complete(key)
              └─▶ 返回 Ok(PullState(merged:true))
  └─▶ 页面 onResult：刷新 detail（query）+ 通知中心 success（按 userKey 本地化）
```

| 写操作阶段 | 请求形状 | 语义 |
|---|---|---|
| `ActionRunner.run` | `Future<DomainResult<T>> Function()`, `{onSuccess, onError, danger, confirm}` | 防重入；确认弹窗（`danger` 走 `ogLConfirm(danger:true)`）；失败统一 `OgLNotifier` + `OgLAppLog.failure` |
| `XxxCommand` | 纯数据 + 可选 `ifMatch`/`baseSha`/`idempotencyKey` | 不可变；可 JSON 化（日志/审计可记录） |
| `Service.execute` | `Command` | 编排：校验→Port→后置（缓存失效/事件/待同步） |
| `Port.write` | 同上 | 单次外部调用（或有界批量） |
| 冲突/拒绝 | `Conflict{current, baseSha}` / `Failed(OgLError)` | 页面必须显式处理，不得当成功 |
| 幂等 | `idempotencyKey = hash(command)` | 重试/离线重放去重；非幂等写禁止离线 |
| 失效 | `CacheInvalidated{keys, scope}` 事件 | 订阅方按 scope 清；不做全局清空 |

### 3.3 事件链（跨层通知，不用于请求-响应）

| 事件 | 发出层 | 负载（contract 类型） | 订阅层（示例） | 投递语义 |
|---|---|---|---|---|
| `AccountSwitched` | L2 domain(auth) | `{accountId, isGuest}` | L4 shell、L4 profile、L2 缓存 | 同步 fan-out；订阅方不阻塞 >1 帧 |
| `CacheInvalidated` | L2 domain | `{scope, keys}` | L4 控制器快照、L1 cache | 同步 fan-out |
| `DownloadStateChanged` | L2 ix | `{taskId, status, progress}` | L4 下载页、通知中心 | 节流（≥100ms 合并） |
| `SettingsChanged` | L4 settings | `{changedKeys}` | L4 页面、theme、i18n | 同步 |
| `ModStateChanged` | L2.5 mod | `{modId, state}` | L4 设置页（Mod 列表） | 同步 |
| `NetHealthChanged` | L1 net | `{online, dnsOk, lastError, via}` | L4 网络页、运行期门禁 | 节流 1s |

**事件契约**：payload 必须 `contract` 类型（无 Flutter 依赖）；发布方不 `await` 订阅方；订阅方异常被 `EventBus` 捕获记 `OGL-EVT-001`；**事件不是命令**——需要结果/失败信息的请求必须走查询/写入链。

### 3.4 权限网关参与时的协作链（Mod 调用）

```
Mod Isolate → (SendPort) → ModRuntime.endpoint(method, args)
   └─▶ PermGateway.check(modId, permToken, method, argsDigest)   // capability+scope+risk
         ├─ 拒绝 → {ok:false, code:'OGL-MOD-2xx'}
         └─ 允许 → PermAllow（库私有构造）→ ContractAdapter → DomainService/Port → base/net…
   └─▶ 审计（写入前）→ {ok:true, data}
```

- 每跳带 `traceId` 与 `accountId`（哈希）；`PermToken` 不出宿主；
- 高风险（`risk >= R2`）→ `PermGateway` 调 `ModConfirmPort`（宿主弹确认）→ 超时/拒绝即拒绝。

### 3.5 层间错误传播表（一层一映射，不丢信息）

| 源（层） | 原始 | 转换（下一层） | 最终用户呈现 |
|---|---|---|---|
| L1 net | `NetException{kind,statusCode,retryAfter}` | L2 GhClient → `GhAuthException` / `GhRateLimitException` / `GhUnmergeableException`（均实现 `OgLError`） | `ogLUserError` → `errorNetwork/errorAuth/errorRateLimited/errorNotMergeable` |
| L1 disk | `DiskException` / `WriteOutcome` | L2 RepositoryCache → `DomainResult.conflict` / `Failed(OGL-CONS-*)` | `errorConflict` / `errorDisk` |
| L2 domain | `DomainResult.Failed(OgLError)` | L4 `ActionRunner` → `OgLNotifier.warning(ogLUserError(e))` + `OgLAppLog.failure(domain, code)` | 文案 + 日志（`userKey` 走 i18n） |
| L2.5 mod | `PermDenied(code)` / RPC 超时 | host → 返回错误码给 Mod；宿主日志 | 设置页 Mod 日志 + 通知（限频） |
| L0 kernel | `KernelStartupError` | `main.dart` → `OgLBootFailureApp`（`error.message` 人话） | 失败页 + 重试/导出诊断 |
| 未捕获 | `FlutterError` | `OgLNoticeHost` → critical 通知 + 崩溃文件 | 错误卡（不显示堆栈） |

---

## 4. 请求/响应对象规范（跨层通用）

1. **命名**：`XxxQuery`（读，带 `refresh`）/ `XxxCommand`（写，带可选 `baseSha`/`ifMatch`/`idempotencyKey`）/ `XxxResult`（返回）/ `XxxEvent`（事件）。全部 `final` 字段、无 Flutter 依赖、可 `toJson`。
2. **不可变性**：Command/Query 必须 `final` 字段或 `const` 构造；禁止携带 `BuildContext`/`Widget`/回调。
3. **取消**：长请求接受 `CancelToken`（`isCancelled`/`onCancel`），port 与 net 层各检查一次；页面 `dispose` 取消自己的查询。
4. **批量**：批量写走 `BatchCommand{items, batchSize}`，返回 `BatchResult{ok, items:[ItemResult]}`，逐项错误互不污染。
5. **分页**：Query 默认 `{page, perPage, cursor}`；返回 `PageResult<T>{items, nextCursor, hasMore, total?}`。
6. **追踪**：跨层请求传播 `traceId`（`KernelDiagnostics.newTraceId()`），日志条目必须带；`OgLTrace` 采样 1%。
7. **错误**：层内只抛 `OgLError` 子类；跨层用 `DomainResult` 表达业务可预期失败；异常只用于编程错误。
8. **超时纪律**：网络 30s 总 / 15s 连接；DNS 5s 总；Mod RPC 5s；用户写操作 20s；最外层 `ActionRunner` 兜底 `errorTimeout`。
9. **重试纪律**：只重试幂等请求（GET/HEAD + 显式 `idempotent:true` 的写）；429 不换镜像、不重试；退避 0.5/1/2s + 抖动，上限 3 次。
10. **缓存纪律**：读缓存必须带 `CachePolicy{ttl, scope: account|public, maxBytes?, invalidateOn}`；禁止「写了不失效、读了不复核」。

---

## 5. 层内 / 跨层协作矩阵（谁可以调谁）

| 调用方 ↓ / 被调方 → | kernel | base | platform | domain | contract | mod | surface | flutter |
|---|---|---|---|---|---|---|---|---|
| **kernel** | ✅（层内） | ❌ | ❌ | ❌ | — | ❌ | ❌ | ❌ |
| **base** | ✅ contract/log | ✅（层内） | 仅注入的能力 | ❌ | ❌ | ❌ | ❌ | ❌（日志/纯计算除外） |
| **platform** | ✅ | ❌ | ✅ | ❌ | ❌ | ❌ | ❌ | ✅（窗口/音频库） |
| **domain** | ✅ | ✅ port/接口 | ❌ | ✅ | 产出 `domain/contract` | ❌ | ❌ | ❌ |
| **contract**（`lib/contract`） | ✅ 类型 | ❌ | ❌ | ❌ | ✅ | ❌ | ❌ | 仅 `ModUiProps` 纯数据 |
| **mod** | ✅ | ✅ 经宿主 | ❌ | 仅经 `DomainPort` 接口 | ✅ | ✅ | ❌ | ❌（ui_kit 描述树） |
| **surface** | ✅ contract | ❌ 除装配根 | ✅ 能力门面 | ❌ 实现；✅ `domain/contract` 类型 | ✅ | 仅 `lib/contract` | ✅ | ✅ |
| **main.dart** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

> 门禁：`arch_audit.py` 读此矩阵逐 import 校验；`contract_import_audit` 禁止 `lib/contract/` import 实现层；`surface_audit` R8 保留。

---

## 6. 并发与隔离约定

| 区域 | 线程/Isolate | 规则 |
|---|---|---|
| UI（surface） | 主 Isolate | 不做同步 I/O；不 `sleep`；重计算交 `Isolate.run`（如大文件哈希） |
| 领域（domain） | 主 Isolate + 异步任务 | 并发写用 keyed mutex（D4）；长任务（批量文件、下载）分片让步 |
| 网络（base） | 主 Isolate + HTTP 连接池 | 每 host 并发上限（Semaphore 4）；DNS 竞速并发 2 |
| 磁盘（base） | 主 Isolate + 写链 | 按路径/键串行（keyed queue）；索引写入串行 |
| Mod（L2.5） | 独立 Isolate | 与宿主只经 RPC；watchdog 5s 超时；崩溃不阻塞 UI |
| 后台任务 | 宿主调度器 | 最小间隔 5 分钟；`AppLifecycleObserver` 暂停时挂起 |

---

## 7. 装配与注入（谁把谁接起来）

- **只有 `main.dart` 做 wiring**：`base.layer → domain.layer → mod.host（可选）→ surface.layer`。
- **facade 的依赖通过闭包注入**（`surface_bridge.dart` 构造参数）：facade 不 import 实现、不 `resolve` DI（测试直接传假实现）。
- **模块间取用**：先 `context.cap<XxxPort>()`（内核能力），不要 `di.resolve<具体类>()`（除 kernel 内部）。
- **测试装配**：`KernelTestHarness` 提供内存 base（`InMemoryDisk`/`FakeNet`）、Fake Port、无 Mod 模式；widget 测试 `OgLTestApp(surface: fakeSurface)`。

---

## 8. 落地清单（与总纲 §16 对齐）

- [ ] `lib/kernel/contract/error_model.dart`（`OgLError`）+ 旧异常适配
- [ ] `lib/kernel/contract/event_bus.dart`（`DomainEvent` + 6 个首批事件）
- [ ] `lib/domain/contract/`（`Command`/`Query`/`DomainResult`/`PageResult`）
- [ ] `lib/domain/gh/ports/*.dart`（7 个 Port）+ `service/*.dart`（对应 Service）
- [ ] `lib/surface/controller/{form_controller,action_runner,selection_controller}.dart`
- [ ] `lib/base/net/middleware/{ratelimit,cache,retry,mirror,dns,guard}_mw.dart` + 管道装配
- [ ] `tool/arch_audit.py`（读 §5 矩阵）+ `tool/state_audit.py`（Feature Slice 模板）
- [ ] `lib/mod/perm/*`（见 `PERMISSION_GATEWAY_SPEC.md` G0–G6）
