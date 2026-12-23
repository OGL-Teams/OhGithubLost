# v28 重构验收清单（最终冲刺）

> 目标：把 v28 架构切换做「彻底」，不避重就轻；每项以**代码 + CI 证据**打钩。
> 状态以最终提交为准；未打钩项如实保留为未完成。

## A. 结构重构
- [x] `repo_page.dart` ≤ 1500 行（3169 → 1161；`repo/code/` 三切片 993+875+407，均 ≤1500）
- [x] 所有 repo 切片互不 import，只依赖 `repo_shared.dart` 与公共层（`arch_audit`/`surface_audit` 0 违规）
- [-] 表单页：`new_release_page` 完整迁入；`workflow_dispatch_page` 仅页面骨架（动态 YAML 参数表单保留原状态逻辑，未迁 FormController）
- [x] `OgLBreakpoints` 三档 + `OgLPageScaffold.adaptivePadding`

## B. 内核与平台
- [x] `OgLError`：旧异常实现 + `error_presenter` 优先 `userKey`（CI analyze 通过 53→0）
- [x] `EventBus`：6 类事件全部有真实发射点（`mod.stateChanged` 由 `ModHost` 启停/移除发布）
- [x] 订阅者 4 个：account.switched→失效读缓存、settings.changed→下载并发、download.stateChanged→结果日志、net.health.changed→失败告警日志
- [ ] `DomainResult<T>` 仅契约与单测，领域服务尚未接入（未勾）
- [x] `PlatformCapabilityRegistry`（`lib/platform/platform_capability_registry.dart`）+ 契约描述符表（`lib/contract/capability.dart`）；`ModPermGateway.platformAvailable` 已接

## C. Mod 生态 + 权限网关
- [x] `ModManifest` 校验（`lib/mod/mod_manifest.dart`，`tryParse` 永不抛）
- [x] `ModPermGateway`：未登记/未知能力/未声明/未授予/平台不可用一律拒绝；写前审计；`ModPermissionDenied`
- [x] `ModHost`：登记/启用/停用/移除 + `mod.stateChanged`
- [x] `ModLayerModule` 在 `lib/main.dart` 装配（`surface.mod`，DI 注册 `ModHost`/`ModPermGateway`）
- [x] `test/mod/mod_host_test.dart`（11 个用例；执行结果以 CI 为准）

## D. UI 质量
- [x] U4：`ogLShowDialog` 走 `showGeneralDialog`，时长取 `OgLAnim.fast`（档位 0 零时长）
- [x] U5（组件层）：异步四态 liveRegion + 48dp 重试命中（页面级语义标签未逐一补）
- [x] U6：`OgLBreakpoints` 三档
- [x] U12：`surface` 裸 `Icons.` 仅剩 `tokens/og_l_icons.dart`/`tokens/file_icons.dart`（数据色板）
- [~] Q5：三档已上线；溢出已修 5 类（profile/network/legal/action_log/branch_sheet），最终以 CI 截图矩阵为准
- [x] Q10：`docs_audit` 扩 guides 版本戳 + release_notes 文件名/标题/死链/缺失核对

## E. 门禁与发布
- [~] `flutter analyze`：上一轮 53 → 0（`373adfe3` 起 0 诊断），最终以当前 HEAD CI 为准
- [~] `flutter test`：707 项过，差截图矩阵溢出 1 项（已修，待 CI 验证）
- [x] 全量本地门禁 30 支 → PASS 27 / WARN 3 / FAIL 0
- [ ] 待推送后 CI 绿 → dispatch 发布（0e68e2fc Android 构建已成功，待最终提交）
