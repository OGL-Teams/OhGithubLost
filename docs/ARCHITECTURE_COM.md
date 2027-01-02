# 层级通信契约 / Layer Communication Contract

> **更新时间 / Last Updated**：2026-12-20 10:00:00　**对应版本 / Version**：v27.2.0

这份文档回答两个问题：**谁可以跟谁说话**，**通过什么形状说话**。
它是「未来几年改动时的落脚点规则」——新增功能前先看这里。

## 1. 四层 + platform（单向）

```
L2 domain  →  L1 base  →  L0 kernel
   ↑
L3 surface  →  L2 domain  →  L1 base  →  L0 kernel
platform   →  L0 kernel（只许 kernel）
```

- `layer_audit.py` 守住方向：任何向上的 import（base 引 domain、domain 引 surface…）即违规。
- `surface/` 只能经 **两个文件** 触到下层：`surface/surface_bridge.dart`（装配根）、`surface/types.dart`（类型门面）。
- `domain/` 只能经 `domain/domain_bridge.dart`（装配根）触到 base。

## 2. 三个"合法性例外"（`layer_audit.ALLOW`）

| 文件 | 角色 | 允许做什么 |
| --- | --- | --- |
| `domain/domain_bridge.dart` | L2 装配根 | import base；把 `base.disk.cache ↔ GhApi`、`NetBridge ↔ IxTaskRunner` 接线 |
| `surface/surface_bridge.dart` | L3 装配根 | import domain/base；把设置、主题、下载、网络设置、存储接到 L2/L1 |
| `surface/types.dart` | L3 类型门面 | re-export domain 的 **DTO/异常**（`export … hide/show` 白名单），**不导出服务实现** |

> 除这三个文件，`lib/surface/**` 里不得出现 `import '../domain/…'` 或 `import '../base/…'`（`layer_audit` 会拦）。

## 3. 页面 → 门面 → 域：唯一调用路径

```dart
// 页面里只出现这一种取数方式：
final api = widget.surface.domain.api;           // GhApi（L2 端点封装）
await api.issues(fullName, state: 'open');        // 方法来自各域 mixin
// 或子门面：
widget.surface.downloads.pause(id);
widget.surface.netSettings.setDnsMode('custom');
```

| 门面 | 在哪 | 职责 |
| --- | --- | --- |
| `SurfaceBridge` | `surface/surface_bridge.dart` | 顶层组合：`settings` / `domain` / 子门面 |
| `DownloadsFacade` | `surface/facade/downloads_facade.dart` | 下载（任务、暂停/继续/重试/取消/移除、并发） |
| `NetSettingsFacade` | `surface/facade/net_settings_facade.dart` | DNS / 加速通道 / 代理开关 / `repoFileAccelerated` |
| `StorageFacade` | `surface/facade/storage_facade.dart` | 落盘位置 / SAF / 存储可用性 |
| `DomainBridge` | `domain/domain_bridge.dart` | `auth` / `api` / `client` / `session` / `tasks` / `notifications` / `sysInfo` / `sysAccess` / `downloads` / `actionLogs` / `presign` / `repoFiles` |
| `OGThemeCompiler` | `surface/controller/theme_compiler.dart` | 主题编译 + 缓存（`SurfaceBridge.themeFor` 转发） |

**子门面不得 import base/domain**：底层能力一律以**函数闭包**由装配根注入（例：`StorageFacade` 拿
`appRootOf` / `storageInfoOf` 而不是 `OgLStorage`）。这样「谁接线」只发生在 `SurfaceBridge` 一处。

## 4. 新增端点的固定套路（第二步起用）

1. 在 `lib/domain/gh/` 新建 `part 'gh_api_<domain>.dart';`，写
   `mixin GhApi<Domain>Mixin on GhApiBase { … }`（用 `client.getObject/getList/send`）。
2. 在 `gh_api.dart` 的 `part` 列表加一行；在 `class GhApi extends GhApiBase with …` 的 `with` 列表加该 mixin。
3. 只读端点：在 `GhClient.ttlForPath` 加白名单（否则每次进页重打网络）。
4. 写端点：`client.send(GhRequest(method: NetMethod.post|patch|put|delete, path: …))`；
   写完 `invalidateReadCache()`（若涉及只读缓存）。
5. 测试：在 `test/domain/gh_write_endpoints_test.dart` 加 method+path+body 断言。
6. 需要新 DTO：新文件 `gh_models_<domain>.dart`（不要往 `gh_models.dart` 堆）。

## 5. 新增页面 / 子目录的约定

- 页面文件：`lib/surface/pages/<name>_page.dart`；文件头 `/// L3 展示级 · …`（`contract_audit` 校验前缀）。
- 页面内有多个 tab / 分组时：建 `lib/surface/pages/<name>/` 子目录（例 `pages/repo/`、`pages/settings/`），
  一 Tab 一文件；`<name>_page.dart` 只留装配。
- 子目录里的文件同样写 `/// L3 展示级 · …` 头（`contract_audit` 按层前缀校验）。
- 新的数据取用一律走 `surface.domain.api` 或子门面；**不要**在页面里 `import domain/…`。

## 6. 状态与通知

- 读：`AsyncController` / `PagedController`（`surface/controller/`）包 `api.*` 调用。
- 跨页变化：`OgLNoticeCenter`（应用内通知）/ `OgLDraft` 的 `draftsChanged`（草稿）/ `auth` 的
  `ChangeNotifier`（登录/切号）/ `ogLStarRevision`（星标）——页面 `addListener` 后在 `dispose` 移除。
- 提醒/错误：`OgLNotifier.of(context)`（人话文案经 `ogLUserError`），不直接 `showSnackBar`。

## 7. 门禁是底线（不是目标）

`layer_audit` / `surface_audit`（R1–R9）/ `contract_audit` / `facade_audit` / `size_audit` /
`ui_audit` / `motion_audit` / `perf_audit` / `i18n_key_audit` / `i18n_scan` / `docs_audit` /
`voice_audit` / `legal_audit` / `ci_config_audit` / `gate_of_gates` 只保证「不越线」。
**代码是否好维护、分层是否清晰，靠结构本身（目录、职责、命名）**——门禁全部通过不等于结构好。

## 8. 目录地图（面向未来，空目录先留着）

```
lib/domain/gh/
  gh_api.dart                    GhApiBase（骨架）+ GhApi（组合）
  gh_api_cache_remote.dart       CacheRemote 实现（D1–D9 端点面）
  gh_api_auth.dart | repos | repos_meta | issues | pulls | checks | milestones
  gh_api_actions | gists | notifications | users | search | releases | commits | pages | drafts
  gh_models.dart + gh_models_<domain>.dart（按域拆 DTO）
  gh_auth.dart | gh_oauth*.dart | gh_client.dart | gh_read_cache.dart | gh_draft.dart
  repo_file_service.dart | repo_file_types.dart
lib/surface/
  surface_bridge.dart | types.dart | settings.dart
  facade/   downloads_facade | net_settings_facade | storage_facade | (未来) gh_facade
  controller/ async_controller | paged_controller | notifier | notice_center | theme_compiler
              | haptics | error_presenter | overlays | … | (未来) user_controller
  view/     theme | og_l_app_bar | refresh_indicator | async/ | motion/ | tokens/ | widgets/ | shell/
  pages/    33 个页面（`ls lib/surface/pages/*_page.dart | wc -l` 实测） + (未来) repo/ | settings/ | user_page.dart | notifications/
```

（详见 `archive/plans/API_EXPANSION_3STEPS.md` 的「目标目录结构」一节。）
