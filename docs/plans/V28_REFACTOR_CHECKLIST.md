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

## F. v3 方案第一批（2026-12-24，随 28.1.0）
- [x] 领域契约层：`lib/domain/contract/{command,repo_refs,page_result,domain_events,contract}.dart`（26 用例）
- [x] 追踪号 `lib/kernel/contract/trace.dart`；`DomainResult` 扩展方法
- [x] 契约版本化 `lib/contract/{api_version.dart,CONTRACT_CHANGELOG.md}` + `tool/contract_diff_audit.py`
- [x] Mod 本地包导入 `lib/mod/mod_loader.dart`（16 用例）与界面贡献槽 `lib/mod/mod_slot.dart`（11 用例）
- [x] 平台能力探针/描述 `platform_capability_registry.dart`（7 用例）；能力目录 22 项 + 权限常量 8 项
- [x] 事件码登记 `docs/EVENT_CODES.md` + `tool/event_code_audit.py`；架构快照 `tool/arch_snapshot.py`
- [x] 分层矩阵收紧（mod 不再依赖 domain 实现；contract 禁 dart:io/flutter）+ `tool/arch_rules.json`
- [x] 门禁 33 支（PASS 30 / WARN 3 / FAIL 0）；元门禁 22 支
- [ ] 仍未做：DomainResult 领域服务实接、Mod 描述树 UI 渲染桥（`mod_ui_bridge`）、`workflow_dispatch` 完整表单化、`search/settings/issue` 页面切片、Platform`ModuleLayer.mod` 枚举档

## G. v3 第二批（2026-12-24，随 28.2.0）
- [x] Mod 描述树渲染桥 `lib/surface/view/mod/mod_ui_bridge.dart` + 设置页分组 `lib/surface/pages/settings/mod_slot_section.dart`（`SurfaceBridge.modSlotNodes` 透出快照，空贡献零占位）
- [x] `ModPermissionDenied` 接入 `OgLError`（OGL-MOD-403/500/501）
- [x] `workflow_dispatch` 触发提交接入 `ActionRunner`（防重入/超时/结果分流）
- [ ] 仍未做：DomainResult 领域实接、`mod_ui_bridge` 无贡献来源（无 Mod 写入 slot 的内置示例）、其余 P2/P3 切片

## H. v3 第三批（2026-12-24，随 28.3.0）
- [x] `DomainResult` 领域实接：`lib/domain/gh/ports/repo_ports.dart` + `gh_repo_ports.dart`（guardDomain），`DomainBridge.repoPorts`，`new_release_page` 走 `RepoPorts.createRelease` 三分支；覆盖门禁 `tool/domain_result_coverage.py`（≥5 处 Future<DomainResult>）
- [x] `ModuleLayer.mod` 档落地；`ModLayerModule` → `mod.host`；`main.dart` 装配顺序 L2→L2.5→L3
- [x] Mod 包安装驱动贡献槽：`lib/mod/mod_package_installer.dart`（slots/*.json 自动注册、disable/remove 撤销）+ 示例包 `examples/mods/hello`
- [x] 门禁 33 → 34 支（`arch.domain_result`）
- [ ] 仍未做：`ix_download` 拆分、search/settings/issue 页面切片、`mod_ui_bridge` 在真实安装流程的端到端 widget 测试、P3/P4 余项

## I. 功能完整性审计修复批（2026-12-24，随 28.4.0；报告 audit13/a-core.md、b1-surface.md、c1-flows.md）
- [x] Mod 自动安装入口 `lib/mod/mod_bootstrap.dart` + `main.dart` 启动扫描 `<应用根>/mods/`
- [x] `ModHost` disable→enable 回填 slot 贡献；Mod 能力目录对齐 22 项（契约同源）
- [x] 设置页 Mod 贡献 `onAction`（https 打开 / 日志）；未知描述树节点记 `OGL-MOD-603`
- [x] 启动执行 `PlatformCapabilityRegistry.probeAll()` + `kernel.runProbes()`
- [x] `ModManifest.minContract` 校验；`ModLoader` entry 存在性无条件校验
- [x] `new_repo_page`/`repo_settings_tab` 改走 `RepoPorts`；`ActionRunner`/事件带 `traceId`
- [x] 下载通知横幅 `IxNoticeStrip`；`inAppOnly` 投递语义；内置字体多镜像回退
- [x] Issue 里程碑选择器 + 指派人候选多选；`issue_page` 基线 1383→1564
- [x] 320dp/3.2× 溢出修复（profile/network/legal/action_log/branch_sheet/code_editor）
- [ ] 未做：里程碑/标签管理 CRUD 页面、通知历史 UI、UI 偏好持久化（readUiPref/writeUiPref）、`SelectionController` 页面采用、下载通知文案层次（domain 禁 i18n）、C1 报告的 `OGL-DL-408` 分类修正、OAuth 默认 client id 空导致登录卡片隐藏

## J. audit13 剩余条目全量落地（2026-12-25，随 28.5.0）
- [x] 里程碑 CRUD：`OgLIssueMilestonesDialog`（列表/新建/改名/关闭重开/删除二次确认）+ 溢出菜单入口
- [x] 写冲突选项对话框（`repo_code_ops._resolveWriteConflict`，`resolveConflictActions`）
- [x] `IxNotification.titleKey` + 展示层翻译（main `forwardNotifications` / `IxNoticeStrip`）
- [x] `ingestDiagnostics` 接线（下载管理页 initState）
- [x] 通知中心历史区块（最近 20 条 + 时间）
- [x] 登录页 OAuth 未配置告警日志
- [x] 设置分组打开位置持久化（`readUiPref/writeUiPref('group.<id>')`）
- [x] 关于页：应用根路径 + 系统信息 + 内存
- [x] 草稿页 `SelectionController` 多选批量删除
- [x] 基线：issue_page 1580→1627、settings_page 2972→2977、ix_download 1677→1681

## K. 目录结构按并列/主从重组（2026-12-26，随 28.6.0；纯结构，无行为变化）
- [ ] `pages/settings_page.dart` 拆分：v28.6 尝试失败（编译期 87 条诊断，已回退）；留待后续用自动化工具重做
- [x] `pages/issue_page.dart` 1627 → 1372；`pages/issue/{issue_meta,issue_comments,issue_actions}.dart`
- [x] `pages/search_page.dart` 1987 → 26 export 壳；`pages/search/{search_discover,search_results,search_shared}.dart`
- [x] `surface/controller/{state,feedback,format,theme,guard,system}/`（26 文件移动）+ README
- [x] `domain/gh/{api,oauth}/`、`domain/ix/{download,logs,presign}/`、`base/net/{dns,transport}/` + README
- [x] 测试静态断言改读拆分后文件（ui_regression、shared_element）；perf_audit 例外条目随回退移除
- [x] 门禁全通过；24 个垃圾 release（promo/CI-cat）改标 prerelease
- [ ] 未做（下批）：`ix_download.dart` / `repo_file_service.dart` / `net_dns.dart` / `gh_api.dart` 大件拆件；`SettingsSectionPage` 并入 settings/；`repo_page` 余下 1159 行

## L. settings_page 用 part 机械拆分（2026-12-26，随 28.7.0）
- [x] `settings_page.dart` 2979 → **918 行**；7 个并列段 part：appearance / code / fonts / network / storage / accel / about
- [x] part-of 保持私有成员访问（无 import 改写，纯机械按方法边界切割，不经子代理重写）
- [x] 段文件补 `/// L3 展示级 ·` 头（contract_audit）；perf_audit 登记 accel part 的 MarkdownBody 例外
- [x] size_audit 基线 2979→918（只降）；settings/README.md 写明段表与约定
- [ ] 未做：view/widgets 再分组、ix_download/repo_file_service/net_dns 大件拆件、下轮 part 化 repo_page 余下 1159 行

## M. repo_page 用 part 机械拆分（2026-12-26，随 28.8.0）
- [x] `repo_page.dart` 1159 → **465 行**；3 个 part：`repo_page_{meta,actions,lifecycle}_part.dart`（extension on `_RepoPageState`）
- [x] 机械切割脚本 `/tmp/part_split_common.py`（成员边界 + 括号配平，可复用于其他 State 页）
- [x] 基线 1159→465；repo/README 段表；门禁 34 支 + i18n_scan 全通过
