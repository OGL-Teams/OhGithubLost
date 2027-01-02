# 架构树形分析（OhGithubLost v27.2.0）

> **更新时间 / Last Updated**：2026-12-22　**对应版本 / Version**：v27.2.0
> **性质**：只读分析文档（文件树 + 层间依赖 + 体量排行 + 调用链 + 门禁映射）。与 `archive/plans/ARCHITECTURE_REORG_PLAN.md`（重整计划）配套阅读。
> **生成口径**：`lib/**/*.dart` 全量静态扫描（行数为物理行，含注释）；§6 权限网关细节见 `docs/plans/PERMISSION_GATEWAY_SPEC.md`。

## 1. 一眼总览

| 层 | 文件 | 行数 | 最大文件（Top 3） |
|---|---:|---:|---|
| `kernel` | 25 | 5,204 | 572 boot_loader.dart, 534 disk_types.dart, 430 net_types.dart |
| `base` | 33 | 7,963 | 1285 net_dns.dart, 1161 disk_cache.dart, 612 platform_io_impl.dart |
| `domain` | 51 | 15,771 | 1892 repo_file_service.dart, 1671 ix_download.dart, 1051 gh_client.dart |
| `surface` | 113 | 47,800 | 5910 repo_page.dart, 2965 settings_page.dart, 1987 search_page.dart |
| `platform` | 7 | 588 | window_*.dart / audio_capability.dart |
| `main.dart` | 1 | 715 | 装配根（三桥 + 六阶段启动） |
| **合计** | **230** | **~77,900** | — |

### 1.1 子目录（按规模降序）

| 目录 | 文件 | 行数 | 最大文件（Top 3） |
|---|---:|---:|---|
| `surface/pages` | 37 | 29,143 | 5910 repo_page.dart, 2965 settings_page.dart, 1987 search_page.dart |
| `surface/view` | 32 | 8,520 | 916 code_editor_field.dart, 841 animations.dart, 827 anim_preload.dart |
| `surface/controller` | 32 | 5,666 | 795 notice_center.dart, 446 permissions.dart, 300 font_loader.dart |
| `surface/core` | 6 | 2,033 | 766 og_l_language_names_data_b.dart, 766 og_l_language_names_data_a.dart, 335 og_l_i18n.dart |
| `surface/facade` | 3 | 387 | 166 net_settings_facade.dart, 121 storage_facade.dart, 100 downloads_facade.dart |
| `domain/gh` | 32 | 9,330 | 1892 repo_file_service.dart, 1051 gh_client.dart, 1036 gh_models.dart |
| `domain/ix` | 15 | 4,647 | 1671 ix_download.dart, 466 ix_task.dart, 408 ix_download_backend_io.dart |
| `domain/sys` | 3 | 1,123 | 585 sys_info.dart, 495 sys_access.dart, 43 sys_platform_io.dart |
| `base/net` | 15 | 4,184 | 1285 net_dns.dart, 541 net_transport.dart, 493 io_net_transport.dart |
| `base/disk` | 14 | 3,569 | 1161 disk_cache.dart, 612 platform_io_impl.dart, 393 disk_journal.dart |
| `base/log` | 2 | 95 | 55 log_dirs.dart, 40 log_dirs_platform_io.dart |
| `kernel/boot` | 7 | 1,578 | 572 boot_loader.dart, 328 boot_manifest.dart, 206 integrity_verifier.dart |
| `kernel/contract` | 7 | 1,636 | 534 disk_types.dart, 430 net_types.dart, 191 disk_store.dart |
| `kernel/log` | 4 | 459 | 198 og_l_log_file_io.dart, 133 og_l_log_file.dart, 75 og_l_log_redact.dart |

## 2. 完整文件树（`lib/`，230 文件）

> 格式：`文件名  [行数]  // 文件头首行文档`（只列 `.dart`）

```
lib/
├─ base/  (33 files)
│  ├─ disk/  (14 files)
│  │  ├─ app_dirs.dart  [171]  ## 约定的目录结构
│  │  ├─ app_dirs_fs_io.dart  [87]  由 `app_dirs.dart` 导入；可以放心用 `dart:io` 与 `
│  │  ├─ disk_bridge.dart  [183]  硬盘逻辑对外只暴露一个门面 [DiskBridge]：
│  │  ├─ disk_cache.dart  [1161]  这是全项目**最危险**的一段代码：它决定了用户的代码会不会被悄悄覆盖。
│  │  ├─ disk_draft.dart  [275]  ## 它解决什么问题
│  │  ├─ disk_guard.dart  [292]  ## 为什么必须有它
│  │  ├─ disk_journal.dart  [393]  ## 它解决什么问题
│  │  ├─ disk_store.dart  [7]  已上提到**启动层契约**：`kernel/contract/disk_stor
│  │  ├─ disk_types.dart  [7]  已上提到**启动层契约**：`kernel/contract/disk_type
│  │  ├─ draft_adapter.dart  [63]  把 `DraftStore`（`ChangeNotifier` + `Draft
│  │  ├─ og_l_storage.dart  [182]  ## 为什么需要这一层
│  │  ├─ og_l_storage_saf_io.dart  [124]  由 `og_l_storage.dart` 导入；这里可以放心 import
│  │  ├─ platform_io.dart  [12]  ## 这一层是什么
│  │  └─ platform_io_impl.dart  [612]  ## 为什么单独成文件
│  ├─ log/  (2 files)
│  │  ├─ log_dirs.dart  [55]  日志统一写入应用根目录下的 `logging/`（默认 `<sdcard>/og
│  │  └─ log_dirs_platform_io.dart  [40]  由 `log_dirs.dart` 导入；可以放心用 `dart:io` 与 `
│  ├─ net/  (15 files)
│  │  ├─ io_net_transport.dart  [493]  ## 为什么不再用 Dio（2026-10-03 决策）
│  │  ├─ net_bridge.dart  [293]  [NetBridge] 是**本层对外唯一出口**：上层只认识它，不认识 Htt
│  │  ├─ net_dns.dart  [1285]  ## 为什么需要它
│  │  ├─ net_dns_platform_io.dart  [100]  ## 为什么拆出这个文件
│  │  ├─ net_guard.dart  [258]  [NetGuard] **只做采集与记账**：它从 [NetObserver] 
│  │  ├─ net_mirror.dart  [144]  原 App 依赖第三方加速域名访问 GitHub。这里把它抽象成**可插拔的通道
│  │  ├─ net_read_cache.dart  [162]  ## 为什么收在 net 层（席 C · 第三轮修复）
│  │  ├─ net_retry.dart  [100]  设计要点：
│  │  ├─ net_self_test.dart  [76]  把 errno 级真相写进日志与界面，不再让"连接失败"三个字背走全部信息。
│  │  ├─ net_self_test_impl_io.dart  [129]  完整自检：DNS 解析（A / AAAA）→ 逐地址 TCP 连接 → 两条"原
│  │  ├─ net_sensitive.dart  [77]  抽成独立文件是为了让「传输层（io_net_transport）」与「换跳层
│  │  ├─ net_transport.dart  [541]  分层：
│  │  ├─ net_types.dart  [7]  已上提到**启动层契约**：`kernel/contract/net_types
│  │  ├─ range_download.dart  [98]  ## 为什么需要它
│  │  └─ range_download_io.dart  [421]  本文件是 `OgLRangeDownloader` 的真实实现：`dart:io
│  ├─ base_bootstrap.dart  [42]  为什么需要它：`DiskModule` 缺省走内存实现（可测试）；真机上必须
│  └─ base_bridge.dart  [73]  架构要求（见 `docs/ARCHITECTURE.md`）：**每层只有一座桥
├─ domain/  (51 files)
│  ├─ gh/  (32 files)
│  │  ├─ gh_api.dart  [1021]  覆盖面：认证 / 仓库 / 分支 / 内容 / 树 / 批量提交 / Relea
│  │  ├─ gh_api_actions.dart  [148]  从 `gh_api_issues.dart` 迁出（原处混在 issues 里）
│  │  ├─ gh_api_auth.dart  [33]  与本库 `gh_api.dart` 同一 library（`part`），因此可
│  │  ├─ gh_api_cache_remote.dart  [128]  从 `gh_api.dart` 主文件拆出：主文件只留共享骨架（`GhApiBa
│  │  ├─ gh_api_checks.dart  [83]  PR 页/Commit 页的「CI 红绿」徽标——只读，不改写任何数据。
│  │  ├─ gh_api_commits.dart  [66]  与本库 `gh_api.dart` 同一 library（`part`），因此可
│  │  ├─ gh_api_drafts.dart  [117]  与本库 `gh_api.dart` 同一 library（`part`），因此可
│  │  ├─ gh_api_gists.dart  [80]  从 `gh_api_issues.dart` 迁出（原处混在 issues 里）
│  │  ├─ gh_api_git_refs.dart  [196]  从 `gh_api.dart` 主文件拆出（分支/标签这组 refs 管理）。
│  │  ├─ gh_api_issues.dart  [287]  PR/Gist/Actions 已各自拆到 `gh_api_pulls.dart
│  │  ├─ gh_api_milestones.dart  [133]  Issue 侧此前只能在 `issue_page` 只读展示 `mileston
│  │  ├─ gh_api_notifications.dart  [89]  从 `gh_api_search.dart` 迁出（原处只有只读列表），补齐已读
│  │  ├─ gh_api_pages.dart  [79]  与本库 `gh_api.dart` 同一 library（`part`），因此可
│  │  ├─ gh_api_pulls.dart  [326]  从 `gh_api_issues.dart` 迁出（原处只分了 `pulls`/
│  │  ├─ gh_api_releases.dart  [84]  与本库 `gh_api.dart` 同一 library（`part`），因此可
│  │  ├─ gh_api_repos.dart  [229]  与本库 `gh_api.dart` 同一 library（`part`），因此可
│  │  ├─ gh_api_repos_meta.dart  [144]  license / subscribers / stargazers / for
│  │  ├─ gh_api_search.dart  [186]  与本库 `gh_api.dart` 同一 library（`part`），因此可
│  │  ├─ gh_api_users.dart  [157]  `gh_api_auth.dart` 只有 `currentUser()`；这里
│  │  ├─ gh_auth.dart  [491]  ## 三条安全铁律
│  │  ├─ gh_client.dart  [1051]  ## 它负责的五件事（其余一概不管）
│  │  ├─ gh_draft.dart  [56]  只暴露可展示的字段；底层的缓存键编码不外泄。
│  │  ├─ gh_models.dart  [1036]  ## 三条解析铁律（对应 STANDARDS 的"容错解析"）
│  │  ├─ gh_models_user.dart  [281]  `gh_models.dart` 里的 [GhUser] 是列表里的「轻量用户」
│  │  ├─ gh_oauth.dart  [90]  ## 流程（GitHub 官方 "Authorizing OAuth apps"
│  │  ├─ gh_oauth_cancel.dart  [45]  浏览器授权等待期间用户需要能「取消」（否则关掉浏览器标签就会把登录页
│  │  ├─ gh_oauth_io.dart  [8]  具体实现（OAuth App Web Flow：authorize + acce
│  │  ├─ gh_oauth_stub.dart  [16]  Web Flow 起步（Web 版无本地回环监听能力，不支持）。
│  │  ├─ gh_oauth_webflow_io.dart  [356]  ## 流程（GitHub 官方「Authorizing OAuth apps」·
│  │  ├─ gh_read_cache.dart  [207]  ## 与底座 `RepositoryCache` 的分工
│  │  ├─ repo_file_service.dart  [1892]  统一 create / delete / rename(=move) / cop
│  │  └─ repo_file_types.dart  [215]  从 `repo_file_service.dart` 抽出：服务实现与数据类型分
│  ├─ ix/  (15 files)
│  │  ├─ ix_action_logs.dart  [190]  GitHub 的日志接口 `GET /repos/{o}/{r}/actions
│  │  ├─ ix_action_logs_http_io.dart  [180]  只做一件事：带令牌 GET 一段字节（自带超时与"不复用连接"策略）。
│  │  ├─ ix_action_logs_save_io.dart  [24]  `dart:io` 被隔离在本文件（条件导入），`ix_action_logs.
│  │  ├─ ix_action_logs_save_stub.dart  [16]  浏览器没有应用私有目录可写；这里如实抛 [IxActionLogsExcepti
│  │  ├─ ix_conflict.dart  [271]  一致性引擎（[WriteOutcome]）只回答"是什么冲突、允许做什么"；
│  │  ├─ ix_download.dart  [1671]  ## 公开契约保持不变
│  │  ├─ ix_download_backend_io.dart  [408]  负责：后台下载入队、暂停 / 继续 / 取消、落盘路径、成品读回（大小 / sh
│  │  ├─ ix_download_error.dart  [59]  ## 为什么不再是裸 `String`
│  │  ├─ ix_download_integrity.dart  [104]  从主文件抽出：主文件 1596 行已到体积基线，同 library 成员可访问
│  │  ├─ ix_download_types.dart  [335]  从 `ix_download.dart` 抽出：管理器实现与数据类型分离；
│  │  ├─ ix_notify.dart  [229]  把三类东西收敛成一个用户能看懂的列表：
│  │  ├─ ix_presign.dart  [241]  签名地址**。
│  │  ├─ ix_presign_io.dart  [98]  用 `dart:io HttpClient` 手工走第一跳：**显式不跟随重定向
│  │  ├─ ix_session.dart  [355]  会话持有"用户此刻在看什么、以什么方式看"：
│  │  └─ ix_task.dart  [466]  ## 一条不可绕过的规矩
│  ├─ sys/  (3 files)
│  │  ├─ sys_access.dart  [495]  ## 它解决什么问题
│  │  ├─ sys_info.dart  [585]  ## 为什么需要它
│  │  └─ sys_platform_io.dart  [43]  把 `dart:io` 的 `Platform` / `File` 收在这一个文
│  └─ domain_bridge.dart  [671]  ## 这一层最重要的三根线
├─ kernel/  (25 files)
│  ├─ boot/  (7 files)
│  │  ├─ boot_fs.dart  [99]  目的有二：
│  │  ├─ boot_loader.dart  [572]  ```
│  │  ├─ boot_manifest.dart  [328]  安全关键说明：
│  │  ├─ integrity_verifier.dart  [206]  威胁模型（见 `docs/guides/COLD_START.md` §6）：防
│  │  ├─ release_trust_root.dart  [56]  信任模型：
│  │  ├─ trust_policy.dart  [136]  产品默认策略（与 `docs/guides/COLD_START.md` 保持一
│  │  └─ trust_warnings.dart  [181]  设计要点（见 `docs/guides/COLD_START.md`）：
│  ├─ contract/  (7 files)
│  │  ├─ consistency_cache.dart  [145]  ## 为什么要有这一层
│  │  ├─ disk_store.dart  [191]  每个原语都是**接口 + 内存实现**两步走：
│  │  ├─ disk_types.dart  [534]  为什么这套类型值得单独成文件：
│  │  ├─ download_engine.dart  [149]  ## 为什么放契约层
│  │  ├─ module.dart  [166]  本文件只定义"内核认识世界的方式"，不包含任何实现细节。
│  │  ├─ net_types.dart  [430]  本文件**不含任何传输实现**（不依赖 HTTP 客户端），
│  │  └─ storage_export.dart  [21]  ## 为什么放契约层
│  ├─ log/  (4 files)
│  │  ├─ og_l_diagnostics_file_sink.dart  [53]  写进 `OgLLogFile`（磁盘）。
│  │  ├─ og_l_log_file.dart  [133]  ## 为什么必须有它
│  │  ├─ og_l_log_file_io.dart  [198]  由 `og_l_log_file.dart` 导入；可以放心用 `dart:io
│  │  └─ og_l_log_redact.dart  [75]  ## 为什么必须有它
│  ├─ bridge_registry.dart  [79]  内核**不认识**任何具体桥类型——它只维护"层级键 → 桥实例"的映射，
│  ├─ di.dart  [204]  设计目标：
│  ├─ diagnostics.dart  [259]  本模块**不依赖**任何层级实现（含契约层），以保证内核可独立单测；
│  ├─ environment.dart  [179]  ## 为什么需要它
│  ├─ kernel.dart  [411]  启动链：
│  ├─ lifecycle.dart  [187]  约定：
│  └─ module_bus.dart  [212]  它回答三个问题：
├─ platform/  (7 files)
│  ├─ audio_capability.dart  [158]  平台实现层 · **音频输出能力**（契约 + 门面）。
│  ├─ platform.dart  [99]  平台实现层 · **门面**（唯一选平台的地方）。
│  ├─ window_capability.dart  [62]  平台实现层 · **窗口能力**（契约 + 平台选型）。
│  ├─ window_linux.dart  [69]  平台实现层 · Linux 窗口能力（**纯 Dart**）。
│  ├─ window_macos.dart  [67]  平台实现层 · macOS 窗口能力（**纯 Dart**）。
│  ├─ window_mobile.dart  [62]  平台实现层 · **移动端 / 无窗口平台**的窗口能力（全空操作）。
│  └─ window_windows.dart  [71]  平台实现层 · Windows 窗口能力（**纯 Dart**）。
├─ surface/  (113 files)
│  ├─ controller/  (32 files)
│  │  ├─ accel.dart  [277]  ## 能力（v6.4.3 起：**没有内置通道**）
│  │  ├─ app_update.dart  [127]  ## 用途
│  │  ├─ async_controller.dart  [235]  状态机归交互层；对应的四态**渲染**在 `view/async/async_v
│  │  ├─ back_guard.dart  [96]  ## 为什么需要它
│  │  ├─ choice_dialog.dart  [90]  视觉件（选项行 / 分组）在 `view/widgets/settings/se
│  │  ├─ clipboard_x.dart  [77]  ## 为什么单独一个文件
│  │  ├─ desktop_window.dart  [281]  ## 这一文件现在是"兼容层"，不再是实现
│  │  ├─ download_proxy.dart  [118]  ## 总开关与协议
│  │  ├─ error_presenter.dart  [126]  ## 为什么要有它
│  │  ├─ file_preview.dart  [138]  ## 为什么需要「多种打开方式」
│  │  ├─ font_loader.dart  [300]  ## 职责
│  │  ├─ font_pick.dart  [75]  ## 为什么不引 file_picker
│  │  ├─ gh_format.dart  [133]  议题 / PR / 提交 / Gists / 搜索拿到的是原始 `Map`：
│  │  ├─ haptics.dart  [28]  页面不得直接用 `HapticFeedback`（`tool/surface_a
│  │  ├─ keyboard_guard.dart  [162]  ## 它解决两个真实问题
│  │  ├─ link_opener.dart  [83]  详情页（README、议题、评论、PR、Gists…）都会遇到外链。
│  │  ├─ notice_center.dart  [795]  ## 它在兜什么
│  │  ├─ notifier.dart  [172]  ## 为什么要有它
│  │  ├─ og_l_diagnostics.dart  [102]  ## 为什么存在
│  │  ├─ overlays.dart  [158]  ## 为什么需要它
│  │  ├─ paged_controller.dart  [286]  ## 来源
│  │  ├─ path_rules.dart  [158]  ## 用户规则（必须严格遵守）
│  │  ├─ permission_selftest.dart  [188]  ## 为什么要有它
│  │  ├─ permissions.dart  [446]  ## 为什么是 `permission_handler`
│  │  ├─ project_info.dart  [118]  ## 为什么单独成文件
│  │  ├─ shortcuts.dart  [87]  审查 IN-01：此前全应用零键盘监听——编辑器没有 Ctrl+S / Ctrl
│  │  ├─ star_signal.dart  [18]  仓库页点星 / 设置页赞助加星成功后递增；首页「星标」分段监听：
│  │  ├─ startup_idle.dart  [154]  ## 为什么需要它
│  │  ├─ system_notifier.dart  [180]  ## 用途
│  │  ├─ theme_compiler.dart  [144]  为什么从 `SurfaceBridge` 搬到这里：
│  │  ├─ token_exit_warning.dart  [178]  ## 为什么需要它
│  │  └─ token_scanner.dart  [136]  用户反馈：代码编辑器提交时可能把 `sk-…` / `ghp_…` 之类凭证一起
│  ├─ core/  (6 files)
│  │  ├─ i18n/  (5 files)
│  │  │  ├─ og_l_i18n.dart  [335]  ## 设计要点
│  │  │  ├─ og_l_language_names.dart  [49]  结构：`当前界面语言 → 目标语言代码 → 目标语言的本地化名称`。
│  │  │  ├─ og_l_language_names_data.dart  [11]  
│  │  │  ├─ og_l_language_names_data_a.dart  [766]  
│  │  │  └─ og_l_language_names_data_b.dart  [766]  
│  │  └─ quote.dart  [106]  ## 数据源
│  ├─ facade/  (3 files)
│  │  ├─ downloads_facade.dart  [100]  把「下载能力」从 `SurfaceBridge` 里拆出来：桥只保留转发，页面仍
│  │  ├─ net_settings_facade.dart  [166]  管「DNS 选择 + 加速通道 + 下载地址解析」这一组设置/解析能力：把它们从
│  │  └─ storage_facade.dart  [121]  管「落盘位置 / SAF 授权 / 存储可用性」这一组，从 `SurfaceBr
│  ├─ pages/  (37 files)
│  │  ├─ issue/  (1 files)
│  │  │  └─ issue_dialogs.dart  [275]  指派人、编辑评论。
│  │  ├─ repo/  (0 files)
│  │  ├─ settings/  (0 files)
│  │  ├─ about_page.dart  [1009]  ## 它展示什么
│  │  ├─ action_log_page.dart  [716]  数据来自中枢层 `IxActionLogs`（带令牌下载日志 zip 并解压），
│  │  ├─ action_run_page.dart  [865]  补齐"Actions 只列运行、点不动"的缺口：现在能看到每个 job 的每一步
│  │  ├─ client_shell.dart  [422]  ## 形态（Material 3 原生）
│  │  ├─ code_editor_page.dart  [759]  ## 相对旧自研版
│  │  ├─ commit_page.dart  [196]  - 与父提交比较（`parents.first → sha`），列出变更文件；
│  │  ├─ dashboard_page.dart  [792]  - 分段切换：`SegmentedButton`（我的 / 星标）；
│  │  ├─ download_manager_page.dart  [666]  - 逐条展示：文件名、分类、状态、大小 / 进度、速率；
│  │  ├─ drafts_page.dart  [277]  - 列出本机草稿：仓库 / 路径 / 修订 / 更新时间；
│  │  ├─ file_preview_page.dart  [816]  ## 为什么单独开一页，而不是塞进仓库页
│  │  ├─ gist_detail_page.dart  [671]  单文件内容可能被服务端截断（`truncated: true`）；此时回退用
│  │  ├─ gists_page.dart  [312]  - 一行一条：描述（缺省用首个文件名）/ 文件数 / 可见性 / 更新时间；
│  │  ├─ github_notifications_page.dart  [465]  与 `notifications_page.dart`（本机运行日志）是两回事：
│  │  ├─ issue_page.dart  [1383]  - 正文与评论都按 Markdown 渲染（README 同一条渲染管线）；
│  │  ├─ legal_text_page.dart  [232]  ## 为什么单独开一页
│  │  ├─ login_page.dart  [536]  ## 四步为什么必须可见
│  │  ├─ network_page.dart  [371]  从设置页抽出来：网络相关项（DNS / 下载并发 / Release 加速通道）
│  │  ├─ new_gist_page.dart  [208]  说明：GitHub 支持多文件 Gist，但移动端输入体验有限；
│  │  ├─ new_issue_page.dart  [255]  - 标题必填；正文可选（Markdown）；
│  │  ├─ new_release_page.dart  [247]  - 标签必填（如 `v1.0.0`）；名称 / 说明可选；可勾选"预发布"；
│  │  ├─ new_repo_page.dart  [205]  - 只保留必要字段：名称 / 描述 / 是否私有；
│  │  ├─ notifications_page.dart  [576]  汇总应用运行期的事件：成功结果、告警与错误。
│  │  ├─ og_l_app.dart  [354]  ## 它做四件事
│  │  ├─ onboarding_page.dart  [586]  ## 分步设计
│  │  ├─ profile_page.dart  [740]  - 账户列表：切换 / 移除（破坏性操作二次确认）；
│  │  ├─ pull_page.dart  [273]  - 描述按 Markdown 渲染；
│  │  ├─ release_detail_page.dart  [719]  补齐原"发布页只能看说明 + 删除"的缺口：
│  │  ├─ repo_insights_page.dart  [788]  入口：仓库页顶部「最后提交 / 最新 Release」元信息条（[RepoPag
│  │  ├─ repo_page.dart  [5910]  ## 4.1 仓库浏览增强
│  │  ├─ repo_stargazers_sheet.dart  [288]  从仓库页元信息栏的星标计数点开：分页列出 stargazers（GitHub 返
│  │  ├─ repo_tags_page.dart  [426]  数据来源 / Data source: `SurfaceBridge.domai
│  │  ├─ search_page.dart  [1987]  - **动态**：GitHub 官方 `/notifications` 通知流，
│  │  ├─ settings_page.dart  [2965]  ## 为什么折叠
│  │  ├─ settings_section_page.dart  [141]  根页只放分类入口；进入本页后才展开各个可折叠分组。
│  │  ├─ user_page.dart  [989]  入口：
│  │  └─ workflow_dispatch_page.dart  [723]  R10：选中工作流后，**读取它的 YAML 声明**（`on.workflow
│  ├─ view/  (32 files)
│  │  ├─ async/  (2 files)
│  │  │  ├─ async_source.dart  [44]  ## 为什么要有它
│  │  │  └─ async_view.dart  [675]  状态机在 `controller/async_controller.dart`；
│  │  ├─ motion/  (3 files)
│  │  │  ├─ animations.dart  [841]  ## 两条纪律（5.2）
│  │  │  ├─ motion.dart  [633]  ## 设计原则（5.2 调整）
│  │  │  └─ shader_warmup.dart  [258]  ## 为什么需要
│  │  ├─ shell/  (1 files)
│  │  │  └─ shell_slide.dart  [107]  物理参数取自动效档位质量表；**无业务、无状态**——只按 [index] 变化
│  │  ├─ tokens/  (7 files)
│  │  │  ├─ file_icons.dart  [280]  为什么单独成文件：
│  │  │  ├─ og_l_code_palette.dart  [34]  这些 ARGB 值是"可选的代码高亮底色/前景色"，属于用户可配置的外观数据，
│  │  │  ├─ og_l_font.dart  [15]  审查 SZ-06：等宽正文 `fontSize: 12/13` 裸值散布 26 
│  │  │  ├─ og_l_icons.dart  [38]  统一"复制 / 刷新 / 打开外部 / 删除 / 分享"等动作图标的选择，避免
│  │  │  ├─ og_l_radius.dart  [99]  ## 为什么需要它
│  │  │  ├─ og_l_space.dart  [70]  ## 8 点节奏 + 整数倍
│  │  │  └─ og_l_window_widths.dart  [35]  MD3 规范的五档窗口尺寸类：
│  │  ├─ widgets/  (15 files)
│  │  │  ├─ anim/  (1 files)
│  │  │  │  └─ anim_preload.dart  [827]  ## 它解决什么
│  │  │  ├─ settings/  (1 files)
│  │  │  │  └─ settings_group.dart  [359]  ## 为什么单独抽出来
│  │  │  ├─ code_editor_field.dart  [916]  ## 为什么换库
│  │  │  ├─ code_editor_toolbar.dart  [186]  ## 为什么单独抽出来
│  │  │  ├─ diff_file_tile.dart  [112]  之前两个页面各写了一份：提交页用 `OgLListRow` + `Card + 
│  │  │  ├─ discover_rows.dart  [81]  ## 为什么单独抽出来
│  │  │  ├─ flat_list.dart  [71]  ## 为什么存在
│  │  │  ├─ log_body.dart  [268]  ## 为什么不用 `SelectableText` 直接塞整份文本
│  │  │  ├─ log_search.dart  [114]  纯 MD3：查找输入用 MD3 [SearchBar]，上下跳转用 MD3 [I
│  │  │  ├─ og_l_form_error.dart  [53]  此前 `new_repo` / `new_issue` / `new_relea
│  │  │  ├─ og_l_form_padding.dart  [22]  表单内容内边距：
│  │  │  ├─ og_l_list.dart  [219]  ## 为什么单独一层
│  │  │  ├─ og_l_md3_row.dart  [95]  此前 `repo_page` 与 `about_page` 各私养一份 `_Md
│  │  │  ├─ readme_view.dart  [666]  ## 为什么先做一次"净化"
│  │  │  └─ scroll_aware_action.dart  [395]  ## 为什么需要它
│  │  ├─ boot_splash.dart  [170]  ## 为什么需要它
│  │  ├─ og_l_app_bar.dart  [151]  ## 为什么是「薄封装」
│  │  ├─ refresh_indicator.dart  [49]  ## 为什么要包一层
│  │  └─ theme.dart  [637]  ## 为什么这里要写这么多
│  ├─ settings.dart  [1241]  ## 只留"真选项"
│  ├─ surface_bridge.dart  [740]  ## 分层纪律
│  └─ types.dart  [70]  ## 为什么需要它
└─ main.dart  [715]  OGL 应用入口。
## 3. 层间依赖（import / export 边，实测）

图例：`A → B` 表示 A 层文件 import B 层的文件（含相对路径与 `package:ohgithublost/` 两种写法）。

```
main.dart ──13──▶ kernel      ──11──▶ surface   ──4──▶ base   ──2──▶ domain   ──1──▶ platform
                
domain ──36──▶ kernel      domain ──6──▶ base
base   ──26──▶ kernel      base   ──1──▶ platform
surface──22──▶ kernel      surface──12──▶ domain  surface──10──▶ base  surface──5──▶ platform
```

| 源层 → 目标层 | 边数 | 说明 | 合规 |
|---|---:|---|---|
| domain → kernel | 36 | 只依赖 contract / 日志 / 诊断（层间契约） | ✅ |
| base → kernel | 26 | kernel/contract（net_types / disk_types / 日志） | ✅ |
| surface → kernel | 22 | 契约类型（IxDownload* / GhAuth* 等）+ 诊断 | ✅ |
| surface → domain | 12 | **注意**：页面/门面直连 domain 服务（`repo_file_service`、`api`）——重整计划 P3 要收敛为 facade | ⚠️ |
| surface → base | 10 | **注意**：主要集中在 `surface_bridge` 装配根与 `net_settings_facade` 闭包注入 | ⚠️ 仅装配根允许 |
| domain → base | 6 | `domain/gh` 用 `base/net` 读缓存/缓存落盘（经 domain_bridge 注入） | ✅（经桥） |
| surface → platform | 5 | 窗口能力 / 音频（`surface/controller/desktop_window`） | ✅ |
| base → platform | 1 | 音频能力（`base_bootstrap` 注入） | ✅ |
| 反向依赖（base→domain、kernel→\* 等） | 0 | 无违规（`layer_audit` 0 处） | ✅ |

**结论**：分层方向没有违规；两处「双向穿透」是 `surface→domain`（12 条，页面直调 domain API 服务）和 `surface→base`（10 条，装配根与门面），前者正是重整计划 §2 提到的「facade 单向化」要收敛的对象。

## 4. 体量排行（Top 15，= 重整首要目标）

| 行数 | 文件 | 归属 | 重整动作 |
|---:|---|---|---|
| 5,910 | `surface/pages/repo_page.dart` | 仓库页（12 Tab + 4 弹层 + 头部） | P2 拆 `pages/repo/{tabs,sheets,widgets}`，目标 ≤ 600 |
| 2,965 | `surface/pages/settings_page.dart` | 设置页（全部子页 + 弹窗） | P4 拆 `pages/settings/` |
| 1,987 | `surface/pages/search_page.dart` | 发现 + 搜索结果（2 页） | P4 拆 `pages/search/` + `pages/discover/` |
| 1,892 | `domain/gh/repo_file_service.dart` | 仓库文件读写编排 | P3 拆 `service/repo_files/{probe,batch,commit,guard}` |
| 1,671 | `domain/ix/ix_download.dart` | 下载管理器（113 公有方法） | P3 拆 `manager / planner / verifier / session` |
| 1,383 | `surface/pages/issue_page.dart` | 议题详情 | P4 拆 |
| 1,285 | `base/net/net_dns.dart` | DNS 服务 + 缓存 + 编解码 | P3 之后拆 `net/dns/{wire,cache,service}` |
| 1,241 | `surface/settings.dart` | 设置模型 + 控制器（94 方法） | P2 拆 model/controller/io |
| 1,161 | `base/disk/disk_cache.dart` | 一致性引擎 D1–D9 | 保留（最危险，拆需专门 characterization test） |
| 1,051 | `domain/gh/gh_client.dart` | HTTP 客户端（限流/重试/缓存） | P3 拆 transport/ratelimit/readcache |
| 1,036 | `domain/gh/gh_models.dart` | 模型（20+ 类） | 可拆 models/{repo,issue,pr,user,draft} |
| 1,021 | `domain/gh/gh_api.dart` | API 门面（含 19 个 part） | 已 part 化；保留为门面 |
| 1,009 | `surface/pages/about_page.dart` | 关于页（含语录/许可/依赖） | P4 拆 |
| 989 | `surface/pages/user_page.dart` | 用户主页（沉浸式） | P4 拆 |
| 916 | `surface/view/widgets/code_editor_field.dart` | 代码编辑器组件 | P1 拆 find panel / toolbar |

## 5. 调用链（数据流 / 控制流）

### 5.1 启动链（kernel）
```
main.dart
  ├─ OgLLogFile.init(候选目录)                         ← base/log
  ├─ 并行 storageFuture / logDirsFuture                 ← base/disk（PlatformStorage.open）
  ├─ kernel.boot(modules, expectedBridges: base/domain/surface)
  │    ├─ Stage boot.manifest    BootLoader：读清单 → schema 校验
  │    ├─ Stage boot.self_check  模块完整性自查
  │    ├─ Stage boot.signature  Ed25519 验签（release_trust_root）
  │    ├─ Stage boot.modules    模块目录指纹
  │    ├─ Stage boot.extensions 扩展策略
  │    ├─ Stage boot.ready      三桥 seal（BaseBridge→DomainBridge→SurfaceBridge）
  │    └─ ModuleBus.register + 拓扑校验（能力唯一/缺失/环）
  ├─ (首帧后) 运行时门禁巡检 Timer.periodic 30s（NetGuard/DiskGuard）
  └─ runApp(OgLApp → SurfaceBridge.themeFor / OgLClientShell)
```

### 5.2 读请求链（GitHub API）
```
Page ──▶ surface/facade (NetSettingsFacade/DownloadsFacade/StorageFacade，读多为直调 Domain)
   └─▶ DomainBridge.api → GhApi（part: gh_api_*.dart）
         └─▶ GhClient.send
               ├─ 限流槽 _rateLimits / 冷却 _cooldownUntil（429/403 abuse）
               ├─ L2 GhReadCache（账号+路径+query；epoch 守卫）
               ├─ CacheTransport（L1，GET 无凭据）
               └─ ResilientTransport（重试/换镜像，429 不换跳）
                     └─ IoNetTransport（手动重定向守卫 + DNS 解析 + TLS）
                           ├─ DnsService（内置 5 家 / 自定义 / DoH / 竞速 + 缓存）
                           └─ NetGuard（只采集）
```

### 5.3 写文件链（仓库文件保存）
```
Page (repo_page 编辑器)
  └─▶ RepoFileService.create/delete/rename ├─ probe（_probePath）
        ├─ 单文件：GhApi.putContentLocked → RepositoryCache.write（D1–D7）
        │       ├─ D1 远端存在性 / D2 基线 / D3 重读 / D4 互斥 / D5 回读 / D6 兜底 / D7 确认
        │       └─ WriteJournal（pending → complete / fail / abandon）
        └─ 批量：commitFiles（base_tree 校验 → blob → tree → commit → PATCH ref）
```

### 5.4 下载链（ix）
```
页面 ──▶ IxDownloadManager.enqueue
   ├─ resolveUniqueSavePath（独占占位 + 重名顺延）
   ├─ 分片：range_download（HEAD probe → 多连接分片 → Content-Range 校验）
   ├─ 回退：单连接（background_downloader 后端）
   ├─ 校验：sha256 三态（verified/mismatch/unreadable）→ 删除坏文件（失败如实抛）
   └─ 通知：IxNotify → NoticeCenter（去重 bump）
```

### 5.5 通知 / 诊断链
```
各层 OgLAppLog.failure / result / OgLAppLog.add(severity)
   └─▶ NoticeCenter（_entries 环形 2000 + 未读集）
         ├─▶ 通知中心页面（搜索/区域筛选/已读/未读）
         └─▶ 横幅（单条替换，定时收起）
内核：KernelDiagnostics（内存环形 + 文件 sink，经 ogLRedactSecrets 脱敏）
```

## 6. 门禁 ↔ 层/目录映射

| 门禁 | 主要扫描范围 | 约束 |
|---|---|---|
| `layer_audit` | `lib/**` 顶层目录 import | 依赖方向（L0→L3 单向） |
| `contract_audit` | `lib/kernel/contract` + 导出面 | 层间契约类型只能从契约面导出 |
| `surface_audit` | `lib/surface/**` | R1–R9：子层（core/controller/view/pages）禁跨层、`pages` 禁 `dart:io`/`crypto`、`controller` 不得定义 Widget |
| `facade_audit` | `lib/surface/facade` + `surface_bridge` | 门面不 import base/domain；bridge 公开方法数 ≤ 52 |
| `size_audit` | `lib/**` | 单文件基线（+5 容差）、单类公有方法 >60 告警 |
| `ui_audit` | `lib/**` | 颜色/圆角/字号/边距令牌化；禁组件 |
| `perf_audit` | `lib/surface/**` | shrinkWrap、宽 MediaQuery、saveLayer 着色器 |
| `motion_audit` | `lib/surface/**` | 动效时长/曲线必须来自档位表 |
| `motion_coverage_audit` | `lib/surface/pages/**` | 页面过渡覆盖 |
| `i18n_scan` | `lib/**` + `assets/i18n/**` | 中文字面量必须本地化；38 语种 × 31 分片键一致 |
| `i18n_key_audit` | `lib/surface/pages/**` | `_t()` 键必须在分片存在 |
| `i18n_shard_check` | `assets/i18n/**` | 占位符/空值/同形 |
| `legal_audit` | `assets/i18n/**/onboarding.json` + `LICENSE` | 只有 LICENSE 具有法律效力、章节完整 |
| `dart_syntax_audit` | `lib/**` | 全仓可解析 |
| `docs_audit` / `readme_fact_audit` / `version_sync` | docs / README / 版本戳 | 文档与实现一致 |
| `ux_copy_audit` / `log_fidelity_audit` | `lib/**` | 原始异常不直出用户、日志留痕 |
| `ci_config_audit` / `action_pin_audit` | `.github/workflows/**` | 缓存/权限/并行压缩/Action 钉 SHA |
| `gate_of_gates` | 13 支门禁元验证 | 门禁自身可被反例拦下 |

## 7. 树形视角下的重整标注（与 ARCHITECTURE_REORG_PLAN 对应）

| 树位置 | 现状 | 重整目标 |
|---|---|---|
| `lib/surface/pages/*.dart`（37 文件 29k 行） | 单文件即单页，god file 4 个 | `pages/<feature>/` 目录 |
| `lib/surface/facade/`（3 文件 387 行） | 只有下载/网络/存储三个子门面 | 补 `GhWriteFacade` / `ModHostFacade`，只读直调收敛 |
| `lib/domain/gh/gh_api.dart` + part | 已按域拆 19 个 part | 保留门面；`gh_models` 再按域拆 |
| `lib/domain/gh/repo_file_service.dart` | 1,892 行 138 公有方法 | `service/repo_files/*` 6 件 |
| `lib/domain/ix/ix_download.dart` | 1,671 行 113 公有方法 | `manager/planner/verifier/session` |
| `lib/base/net/net_dns.dart` | 1,285 行（DNS+缓存+编解码） | `net/dns/{wire,cache,service}` |
| `lib/kernel/contract/` | 7 文件 1,636 行 | 加 `DomainCommand/Result` 类型 |
| `lib/mod/` + `lib/contract/` | **尚不存在** | 新增（M0–M4 能力层 + 权限网关） |
