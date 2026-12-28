# 事件码与错误码登记表 / Event Codes & Error Registry

> 状态 / Status：参考（Reference） · 面向技术人员 / For engineers
> 范围 / Scope：领域事件类型（`lib/kernel/contract/event_bus.dart` 的 `OgLDomainEvents`）、`OGL-<域>-<编号>` 错误码域段（`lib/kernel/contract/error_model.dart` 的 `OgLErrorDomain`）

> **更新时间 / Last Updated**：2026-12-24　**对应版本 / Version**：v28.0.0

本文件是 `lib/kernel/contract/event_bus.dart` 注释所引用的唯一事件登记表，也是
`tool/event_code_audit.py`（门禁 `arch.event_codes`）的对账依据。机器断言三条：

1. `OgLDomainEvents` 的每个事件常量都必须出现在本文件 §1 的登记表（常量名或事件名 `type` 任一写法均可匹配）；
2. `lib/**/*.dart` 中每处 `OgLDomainBus.emit(OgLDomainEvents.<常量>, …)` 引用的事件都必须已登记（未使用常量的 `emit` 直接报出，无法对账）；
3. 本表登记的每个事件都必须至少有一处 `emit` 引用（只登记不发射 = 死事件）。

维护命令：`python3 tool/event_code_audit.py --fatal`（输出 `事件码审计：N 事件 / M 发射点 / 问题 K 处`）。
新增事件时先改 `event_bus.dart` 常量、再改本表、再在发射点用常量发射，三条即自动对齐。

---

## 1. 事件登记表（`OgLDomainEvents`）

| 事件名（`type`） | 常量 | 负载字段 | 发射点（文件:符号） | 订阅者（文件:符号） | 语义 |
| --- | --- | --- | --- | --- | --- |
| `account.switched` (`accountSwitched`) | `OgLDomainEvents.accountSwitched` | `accountId`(String) · `isGuest`(bool) | `lib/domain/gh/gh_auth.dart:GhAuthService.switchTo`（414 行） | `lib/surface/surface_bridge.dart` 订阅：`invalidateReadCache()` | 账号已切换并落盘；订阅者据此让只读缓存失效，避免新账号读到旧账号数据。现状仅 `switchTo` 发射，`markGuest` 尚未发射（见 §5 缺口） |
| `cache.invalidated` (`cacheInvalidated`) | `OgLDomainEvents.cacheInvalidated` | `scope`(String) · `keys`(List，可选) | `lib/domain/gh/gh_api.dart:GhApi.invalidateReadCache`（182 行） | 无订阅者（现状） | 只读端点缓存整体失效（下拉刷新 / 写后重读 / 切换账号）；失败不阻断——缓存是加速层。订阅侧待补（见 §5） |
| `download.stateChanged` (`downloadStateChanged`) | `OgLDomainEvents.downloadStateChanged` | `taskId`(String) · `status`(String，`IxDownloadStatus.name`) · `progress`(num，可选) | `lib/domain/ix/ix_download.dart:IxDownloadManager._emitState`（1319 行） | `lib/surface/surface_bridge.dart` 订阅：`status == 'completed'` 时记结果日志 | 下载任务状态迁移（排队 / 运行 / 暂停 / 完成 / 失败）；同一任务会反复到达，订阅者须按 `status` 过滤 |
| `settings.changed` (`settingsChanged`) | `OgLDomainEvents.settingsChanged` | `changedKeys`(List\<String\>) | `lib/surface/settings.dart:OgLSettingsController.apply`（914 行） | `lib/surface/surface_bridge.dart` 订阅：`changedKeys` 含 `downloadConnections` 时同步下载并发 | 设置已归一化并落盘；只带实际变化的键，订阅者按 `changedKeys` 精准响应，避免整页重建 |
| `mod.stateChanged` (`modStateChanged`) | `OgLDomainEvents.modStateChanged` | `modId`(String) · `state`(String，`ModHostState` 常量） | `lib/mod/mod_host.dart:ModHost._emit`（198 行） | `lib/surface/surface_bridge.dart` 订阅：`modSlotsRevision.value++`（设置页 Mod slot 重读） | Mod 启停/移除状态变化 |
| `mod.trustWarning` (`modTrustWarning`) | `OgLDomainEvents.modTrustWarning` | `modId`(String) · `reason`(String) | `lib/mod/mod_host.dart:ModHost.registerManifest`（150 行） | `lib/surface/surface_bridge.dart` 订阅：记 warning/critical 到通知中心 + AppLog | 扩展信任裁决要求「放行并告警」时发射（第三方 Mod 登记）；由 `TrustPolicy.evaluate(thirdPartyMod)` 的 `mustWarnBus` 驱动 |
| `mod.entryEmitted` (`modEntryEmitted`) | `OgLDomainEvents.modEntryEmitted` | `modId`(String) · `event`(String，Mod 自有事件名 `mod.<name>`) · `payload`(Map，可选) | `lib/mod/mod_sandbox.dart:ModSandbox._arbitrate`（emit 分支） | `lib/surface/surface_bridge.dart` 订阅：落 info 诊断日志 `OGL-SURFACE-003`（audit16 #1） | Mod 声明式入口的 `emit` 指令经权限网关放行后转发到领域总线；事件名限于 Mod 自有命名空间（宿主保留事件一律拒绝，防伪造） |
| `net.health.changed` (`netHealthChanged`) | `OgLDomainEvents.netHealthChanged` | `host`(String) · `ok`(bool) | `lib/base/net/net_bridge.dart:NetBridge.runSelfTest`（188 行） | `lib/surface/surface_bridge.dart` 订阅：`ok == false` 时记 warning 日志 | 网络自检（DNS → TCP → TLS → HTTPS）结果；仅主动自检发射，不是后台周期探测 |

> 说明：`surface_bridge.dart` 的订阅写全为 `OgLDomainBus.instance.on(OgLDomainEvents.<常量>, …)`；
> 发射写全为 `OgLDomainBus.emit(OgLDomainEvents.<常量>, <String, Object?>{…})`。
> 事件负载约定为 JSON 安全值（String / num / bool / List / Map / null），字段只增不改义。

---

## 2. 事件负载字段表

| 事件 | 字段 | 类型 | 必填 | 含义 / 取值范围 |
| --- | --- | --- | --- | --- |
| `account.switched` | `accountId` | String | 是 | 切换后的账号标识 |
| `account.switched` | `isGuest` | bool | 是 | 是否处于游客态（当前发射点固定 `false`） |
| `cache.invalidated` | `scope` | String | 是 | 失效范围（当前固定 `gh.read`） |
| `cache.invalidated` | `keys` | List | 否 | 具体失效键；缺省表示范围内整体失效 |
| `download.stateChanged` | `taskId` | String | 是 | 下载任务标识 |
| `download.stateChanged` | `status` | String | 是 | `IxDownloadStatus.name`（如 `completed`） |
| `download.stateChanged` | `progress` | num | 否 | 0–1 进度（仍在演进，订阅者不得假定必填） |
| `settings.changed` | `changedKeys` | List\<String\> | 是 | 变化的设置键名列表，非空才发射 |
| `mod.stateChanged` | `modId` | String | 是 | Mod 标识 |
| `mod.stateChanged` | `state` | String | 是 | `ModHostState` 的状态字符串 |
| `net.health.changed` | `host` | String | 是 | 自检目标主机（默认 `api.github.com`） |
| `net.health.changed` | `ok` | bool | 是 | 全链路是否通过（报告含 `: OK `） |

---

## 3. 错误码域段（`OGL-<域>-<编号>`）

错误码格式固定为 `OGL-<域>-<编号>`（如 `OGL-GH-401`、`OGL-MOD-201`）。域段唯一事实来源是
`lib/kernel/contract/error_model.dart` 的 `OgLErrorDomain`；`OgLErrorDomain.fromCode` 按第二段反推域，未知回落 `UNKNOWN`。

| 域段 | `OgLErrorDomain` | 含义 | 典型来源 |
| --- | --- | --- | --- |
| `GH` | `gh` | GitHub API / 认证 / 仓库文件 | `lib/domain/gh/**` |
| `NET` | `net` | 网络传输 / DNS / TLS | `lib/base/net/**` |
| `DISK` | `disk` | 磁盘 / 缓存 / 草稿 / 存储 | `lib/base/disk/**` |
| `IX` | `ix` | 下载与任务 | `lib/domain/ix/**` |
| `SYS` | `sys` | 系统信息与访问守门 | `lib/domain/sys/**` |
| `UI` | `ui` | 展示层（页面 / 交互） | `lib/surface/**` |
| `MOD` | `mod` | Mod 宿主与权限网关 | `lib/mod/**` |
| `KERNEL` | `kernel` | 内核（启动 / 模块 / DI） | `lib/kernel/**` |
| `UNKNOWN` | `unknown` | 未知域（兜底，不应长期存在） | 兜底构造 |

编号约定：`NNN` 三位数字；业务拒绝一类用 `2xx` 段、输入/冲突用 `4xx` 段、传输/上游用 `5xx` 段（按域自行细化，登记后再引用）。

---

## 4. 号段预登记（规范已定、实现待落）

| 号段 | 触发条件 | 发射点（计划） | 状态 |
| --- | --- | --- | --- |
| `OGL-MOD-001` | Mod 模块注册（`mod_module.onRegister`） | `lib/mod/mod_module.dart` | 待 P4/P5 落地 |
| `OGL-MOD-403` | 权限网关业务拒绝（未登记 / 能力未知 / 未声明 / 未授予 / 内部兜底） | `lib/mod/mod_permission.dart`（`ModPermissionDenied.code`） | 已落地 |
| `OGL-MOD-500` / `OGL-MOD-501` | 权限网关环境拒绝（写前审计不可用 / 平台能力不可用） | `lib/mod/mod_permission.dart`（`ModPermissionDenied.code`） | 已落地 |
| `OGL-MOD-602` / `OGL-MOD-603` | UI slot 冲突 / 未知节点 | `lib/mod/mod_slot.dart` | 待 P5-02 落地 |
| `OGL-EVT-001` | 事件订阅者异常（`EventBus.onError`） | `lib/kernel/contract/event_bus.dart` | 待 P4-02 接线 |

---

## 5. 已知缺口与维护约定

- 缺口一（已收口）：`cache.invalidated` / `mod.stateChanged` / `mod.trustWarning` / `mod.entryEmitted` 均已在 `surface_bridge.dart` 有订阅者；`event_code_audit` 只校验「登记 ↔ 发射」，订阅数为 0 由 `arch_snapshot.py` 统计，不阻断本条门禁。
- 缺口二：`GhAuthService.markGuest` 进入游客态时尚未发射 `account.switched`（负载 `isGuest: true`）。
- 缺口三：历史错误码仍在使用未归一的域段前缀（如 `OGL-AUTH-*` / `OGL-DNS-*` / `OGL-DL-*` / `OGL-CONS-*` / `OGL-BOOT-*` / `OGL-SURFACE-*` / `OGL-PERM-*`），逐批并入 §3 的九个域段；迁移前新旧并存。
- 维护约定：事件名（`type`）与常量名一经登记只增不改；改负载字段必须同步 §1 与 §2 两表，并跑 `python3 tool/event_code_audit.py --fatal`。
