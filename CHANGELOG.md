# 更新日志 / Changelog

> **体例与追溯边界 / Convention and retroactive boundary**
> - 版本倒序；标题无 `v` 前缀（历史条目已统一）。版本缺省即正式版，预发布（beta / alpha / rc）必须标注。
>   Reverse-chronological; titles carry no `v` prefix. An unmarked release is stable; pre-releases must be marked.
> - **中英逐条对照自 12.6.0 LTS 起执行**；更早版本仅中文，作为历史档案不回译（`docs/DOCUMENT_STYLE.md` 契约成立于 12.6.10，法不溯及既往）。
>   Line-by-line bilingual entries apply from 12.6.0 LTS onward; earlier entries remain Chinese-only as historical record.
> - 未发布 / 跳过的版本按「跳过原因 + 并入目标」模板登记；跳过版本不建 `release_notes/` 文件。
>   Skipped versions use the skip template; they get no release_notes file.
> - 断言纪律见 `archive/audits/CHANGELOG_AUDIT.md` §五（先登记证据，后发布）。
>   Claim discipline: see the audit register — evidence first, publish second.

## 29.0.1（2027-01-02）

- 动画：列表错峰入场超过上限后保持单调（不再倒序）；软错误条出现时数据区不重播入场；减少动效下循环进度改为静态弧；整页转场淡入窗口收窄到前 40%
  Motion: stagger delays stay monotonic beyond the cap; soft errors no longer replay the entrance; indeterminate rings become static arcs under reduced motion; full-page fade window narrowed to the first 40%
- 界面细节：按钮/分段/图标按钮恢复 48dp 触控目标；小头像链接 48×48 命中区与读屏标签；RTL 方向图标与方向内边距；个人页按钮只缩文字不缩命中区
  UI details: 48dp touch targets restored; avatar links get 48×48 hit area and labels; RTL-aware icons and insets; profile buttons scale text only
- 工程：文档同步门禁升为强制；预发布版本号占用正式版之前号段并递增；发布校验对 macOS/iOS 用候选版本集
  Engineering: documentation-sync gate made mandatory; prerelease version codes occupy the range before the stable code; macOS/iOS release checks accept candidate version sets
- 文档：英文 README 与中文版逐节对齐；界面规范补充触控目标与 RTL；版本制度补预发布规则
  Docs: English README mirrors the Chinese one section by section; UI grading gains touch-target and RTL rules; versioning gains prerelease rules

## 29.0.0（2027-01-01）

- 仓库页：横幅改单行「图标 + 紧凑数字」统计条；发布只显示版本号；Fork 按钮移到星标旁；仓库详情与个人资料信息条目全部可点跳转（语言占比条除外）
  Repo page: single-line icon+compact-number stats bar; release shows the version only; Fork moved next to Star; every info row on repo details and user profiles is tappable except language bars
- 发现页：重写为双列瀑布流卡片（等宽不等高；窄屏/大字号降单列；分块懒加载）
  Discover: rewritten as a two-column waterfall of cards (equal width, unequal height; single column on narrow screens or large text; chunked lazy loading)
- 下载管理：任务行稳定标识、完整性校验三态、失败带文字重试、清理确认、撤销条自动收起、进度条语义
  Download manager: stable row identity, integrity check states, labelled retry, confirm before clearing, self-collapsing undo bar, progress semantics
- 时序与缓存：设置页加载占位/失败重试、未加载成功不写盘；快照先秒开再静默回源；切号清图片缓存
  Timing and caches: settings placeholder and retry, no write-back before a successful load; snapshot shows first then revalidates silently; image caches cleared on account switch
- 界面分级：卡片圆角统一 12、区块标题统一层级、空态与图标令牌归位；新增 `docs/UI_GRADING.md`
  UI grading: card radius 12, unified section-title level, empty-state and icon tokens aligned; new `docs/UI_GRADING.md`
- 长篇说明渲染加强：畸形编码/未闭合代码块/超长文本/内嵌标签/危险链接安全处理、外链图片按宽解码、相对链接与锚点可用
  README rendering hardened: malformed encoding, unclosed fences, oversized text, embedded tags and unsafe links handled; remote images decoded at display width; relative links and anchors work
- 修复：编辑器查找面板溢出、议题状态标签文案、加载失败停在骨架、分隔线与对齐等视觉细节
  Fixed: editor find-panel overflow, issue status label wording, stuck skeletons on failure, divider/alignment details

## 28.14.0（2026-12-27）

- 下载：分片合并/收尾阶段检查取消令牌；探测 403/404 不再当可达地址；回退后回写任务地址；重试清 verified；完成尺寸回填加回合守卫；入队失败回滚登记
  Downloads: cancel token now honoured during merge/part tail; a 403/404 probe is no longer treated as reachable; fallback writes the new URL back; retry clears `verified`; completed-size fill is round-guarded; failed enqueue rolls back
- 字体与通知：私有字体目录多候选（修 Android 不可写）；首次发送系统通知前请求权限
  Fonts & notifications: multi-candidate private font directory (fixes Android); notification permission requested before the first notification
- 磁盘/网络：草稿自动清理；platform_io 列目录容错；存储加载单飞与 SAF 回退；磁盘守护滑动窗口 + 写失败巡检
  Disk/net: draft pruning; tolerant directory listing; single-flight storage load and SAF fallback; sliding-window disk guard with write-failure patrol
- 工程：CI 接入 `gate_runner --fatal`（补齐 4 支致命门禁与 i18n 死键）；本地字体 id 按路径哈希；系统通知初始化单飞
  Engineering: CI runs `gate_runner --fatal` (adds 4 fatal gates + i18n dead keys); local font ids are path-hashed; single-flight system notifier init

## 28.13.0（2026-12-27）

- 内核化三件：模块热挂载/卸载（作用域 DI）、Mod 入口 Isolate 沙箱、逐模块 sha256 指纹校验
- 修复：磁盘缓存 D5/D3 语义、403 主限流误判、切号重置限流、代码页编辑转圈、新建文件 CAS

## 28.12.0（2026-12-26 · 正式版）

> 许可证升级为 Apache-2.0 + No Claude 附录（NC-2.0 STRICT）；新增本地排版许可全文页。

### 变更 / Changed

- `LICENSE` = Apache-2.0 全文 + NC-2.0 STRICT ADDENDUM（Part A / Part B）；SPDX `LicenseRef-Apache-2.0NC-2.0-STRICT`。
- 关于页 / 设置页许可入口 → 本地排版许可页（`OgLLicensePage`），不再外链。
- NOTICE / README / 38 语种文案同步；README 新增「一点立场」。

## 28.11.0（2026-12-26 · 正式版）

> 纯结构整理：base/disk 存储组归入 storage/，无功能变化。

### 变更 / Changed

- `base/disk/storage/{og_l_storage,og_l_storage_saf_io}.dart` + README；引用与白名单同步。

## 28.10.0（2026-12-26 · 正式版）

> 纯结构整理：base/disk 草稿组归入 draft/，无功能变化。

### 变更 / Changed

- `base/disk/draft/{disk_draft,draft_adapter}.dart` + README；import 与测试路径同步。

## 28.9.0（2026-12-26 · 正式版）

> 纯结构整理：view/widgets 按职责分组，无功能变化。

### 变更 / Changed

- `view/widgets/{editor,content,rows,forms,actions}/` + README；全仓 import 与测试路径同步。

## 28.8.0（2026-12-26 · 正式版）

> 纯结构整理：repo_page / ix_download 安全切分 part，无功能变化。

### 变更 / Changed

- `repo_page.dart` 1159→956（`repo/repo_page_{meta,actions}_part.dart`）。
- `ix_download.dart` 1681→1078（`domain/ix/ix/ix_download_{ranged,finish,export}_part.dart`）。
- 安全规则：不含 setState/@override/super/dispose/static/实例字段；测试同步读 part。

## 28.7.0（2026-12-26 · 正式版）

> 纯结构整理：设置页按段 part 拆分，无功能变化。

### 变更 / Changed

- `settings_page.dart` 2979→918；`pages/settings/settings_{appearance,code,fonts,network,storage,accel,about}_part.dart`（part + extension on `_SettingsPageState`）。
- `perf_audit` 登记 accel part 的 MarkdownBody 例外；`size_audit` 基线 2979→918。

## 28.6.0（2026-12-26 · 正式版）

> 纯结构整理：页面与目录按并列/主从关系重组，无功能变化。
> Structure-only release: pages and directories regrouped; no behaviour change.

### 变更 / Changed

- `issue_page.dart` 1627→1372、`search_page.dart` 1987→26（export 壳）。
- `surface/controller/{state,feedback,format,theme,guard,system}`、`domain/gh/{api,oauth}`、`domain/ix/{download,logs,presign}`、`base/net/{dns,transport}` 子目录 + README。
- 测试静态断言改读拆分后文件（ui_regression、shared_element）。

## 28.5.0（2026-12-25 · 正式版）

> audit13 剩余条目全部落地：里程碑 CRUD、冲突选项对话框、通知标题本地化、通知历史、设置分组记忆、关于页系统信息、草稿多选批删。
> Remaining audit13 items landed.

### 新增 / Added

- `OgLIssueMilestonesDialog`（`pages/issue/issue_dialogs.dart`）+ 议题溢出菜单「管理里程碑」。
- `repo_code_ops` 冲突选项对话框（`resolveConflictActions(WriteConflict.staleSha)`）。
- 通知历史区块；关于页 `_OgLSysInfoTile`（根路径 / 平台 / 内存）。
- 草稿页 `SelectionController` 多选批量删除。

### 改进 / Improved

- `IxNotification.titleKey` + `forwardNotifications`/`IxNoticeStrip` 按键翻译。
- 设置分组 `readUiPref/writeUiPref` 持久化；下载页 `ingestDiagnostics`。
- 登录页 OAuth 未配置告警日志。

## 28.4.0（2026-12-24 · 正式版）

> 功能完整性审计修复批：Mod 自动安装与启停回填、贡献按钮动作分发、启动探针、领域端口接入、里程碑/指派人、下载通知横幅与投递语义、溢出修复。
> Functional-completeness fixes from the audit batch.

### 新增 / Added

- `lib/mod/mod_bootstrap.dart`：启动扫描 `<应用根>/mods/` 自动安装（幂等、逐项错误）；`ModManifest.minContract` 校验。
  Startup Mod auto-install and manifest min-contract check.
- 议题里程碑选择器与指派人候选多选。

### 改进 / Improved

- `ModHost.rememberSlots` + enable 回填；`OgLModSlotSection` onAction（https/log）；未知节点记 `OGL-MOD-603`。
  Slot restore on enable, slot action dispatch, unknown-node code.
- `main.dart` 启动 `probeAll` + `kernel.runProbes`；`new_repo`/话题走 `RepoPorts`。
  Startup probes and domain port routing.
- `ActionRunner` 追踪上下文；事件附 `traceId`；`net.healthChanged` 键对齐。

### 修复 / Fixed

- 下载通知横幅 `IxNoticeStrip`；`inAppOnly` 投递语义；内置字体镜像回退。
  Download notice strip, in-app-only delivery, font mirror fallback.

## 28.3.0（2026-12-24 · 正式版）

> DomainResult 领域实接（RepoPorts）、ModuleLayer.mod 档落地（mod.host）、Mod 包安装驱动界面贡献 + 示例包、门禁 34 支。
> DomainResult adopted by a real port, ModuleLayer.mod tier, Mod package installer with slot contributions, 34 gates.

### 新增 / Added

- `lib/domain/gh/ports/{repo_ports,gh_repo_ports}.dart`：createRelease / createRepo / updateTopics 返回 `DomainResult`，回调可注入。
  Domain ports returning `DomainResult`.
- `lib/mod/mod_package_installer.dart`：本地包安装（清单 + `slots/*.json` 贡献自动注册、禁用/移除撤销）。
  Mod package installer with automatic slot registration and revocation.
- 示例包 `examples/mods/hello`；`ModuleLayer.mod`；`tool/domain_result_coverage.py`（第 34 支门禁）。
  Sample package, `ModuleLayer.mod`, coverage gate #34.

### 改进 / Improved

- `new_release_page` 改用 `RepoPorts.createRelease` + `DomainResult.when` 三分支。
  New release page uses the domain port with three-branch result handling.
- `ModHost` 支持注入贡献槽表并统一与 `ModSlotRegistry.instance` 同源。
  Mod host supports injected slot registry sharing the process instance.

### 变更 / Changed

- Mod 模块标识 `surface.mod` → `mod.host`（独立层级）。
  Mod module id changed to `mod.host`.

## 28.2.0（2026-12-24 · 正式版）

> 契约与 Mod 基础接入界面与错误链路：Mod 描述树设置页分组渲染、权限拒绝入统一错误模型、工作流触发走标准执行器。
> Contracts and Mod foundation wired into UI and error pipeline: Mod slot tree rendering in settings, permission-denied in the error model, workflow dispatch via the action runner.

### 新增 / Added

- Mod 贡献渲染桥（`surface/view/mod/mod_ui_bridge.dart`）与设置页 Mod 分组（`pages/settings/mod_slot_section.dart`；空列表零占位）。
  Mod contribution render bridge and settings Mod group (zero footprint when empty).

### 改进 / Improved

- `ModPermissionDenied` 实现 `OgLError`（OGL-MOD-403/500/501、errorRejected、结构化 data）。
  `ModPermissionDenied` implements `OgLError`.
- `workflow_dispatch` 触发提交走 `ActionRunner`（防重入/20s 超时/结果分流）。
  Workflow dispatch uses `ActionRunner`.

## 28.1.0（2026-12-24 · 正式版）

> 架构升级方案第一批：领域契约层、追踪号、契约版本化、Mod 本地包导入与界面贡献槽、平台能力探测、门禁扩到三十三支。
> First batch of the architecture upgrade plan: domain contracts, tracing, contract versioning, local Mod loading and UI slots, platform capability probing, gates expanded to 33.

### 新增 / Added

- 领域契约：命令/查询基类、仓库与议题引用值对象、分页结果、事件负载值对象与追踪号 `OgLTrace`。
  Domain contracts: command/query bases, repo/issue references, page result, event payloads and `OgLTrace`.
- 契约版本化（版本常量、最低宿主版本、变更记录）与破坏性变更门禁。
  Contract versioning and a destructive-change gate.
- Mod 本地包导入（清单/体积/路径逃逸/扩展名校验）与界面贡献槽描述树注册表。
  Local Mod package loading and UI slot registry.
- 平台能力探针登记/批量探测/描述；能力目录 22 项、权限常量 8 项。
  Platform capability probes; catalogue of 22 capabilities and 8 permission constants.
- 门禁 30 → 33 支（事件码审计、契约差异审计、架构快照对比），元门禁 22 支。
  Gates 30 → 33; meta gate 22.

### 改进 / Improved

- Mod 层依赖收紧到契约类型；契约层禁止平台与文件系统依赖；矩阵导出为规则文件。
  Mod layer limited to contract types; contract layer forbids platform/FS deps; matrix exported as rules file.
- `DomainResult` 增加扩展方法（取值/分支/映射）与单测。
  `DomainResult` gains extension helpers with tests.

### 修复 / Fixed

- 编辑器状态栏 320dp / 3.2× 大字号溢出，改为横向滚动。
  Editor status bar overflow at 320dp/3.2x fixed by horizontal scroll.

## 28.0.0（2026-12-23 · 正式版）

> 架构升级版：统一错误模型与领域事件总线、表单与页面标准件、仓库页按功能切片、图标语义层全量收编、无障碍语义与断点令牌、质量门禁清单化。
> Architecture upgrade: unified error model and domain event bus, form/page standard components, feature-sliced repository page, full semantic icon layer, accessibility semantics and breakpoint tokens, manifest-based quality gates.

### 新增 / Added

- 统一错误模型与领域事件总线：账号切换、只读缓存失效、设置变化、网络自检结果与下载状态变化在真实业务点发布事件，并接入账号切换失效只读缓存、下载并发即时同步两个订阅者。
  Unified error model and domain event bus: account switch, read-cache invalidation, settings change, network self-test result and download status change are emitted at real call sites, with two subscribers wired.
- 表单标准件（表单控制器、写操作执行器、选择控制器）与页面标准件（页面骨架、异步区块、表单分组）。
  Form standard components (form controller, action runner, selection controller) and page standard components (page scaffold, async section, form section).
- 令牌索引与海拔档位常量；新增一致性测试。
  Token index and elevation level tokens, with a consistency test.

### 改进 / Improved

- 仓库页拆分为十个功能切片，主文件从约五千九百行降到约三千一百行。
  Repository page split into ten feature slices; main file drops from about 5,900 lines to about 3,100.
- 通知中心铃铛入口合并为站内通知与运行日志两段；新增该分段标题的三十八语种文案。
  Notification bell opens site notifications and activity log sections; new section label localized in 38 languages.
- 界面图标全部改走语义图标层；对话框时长接入动效档位；自定义字体首帧后预热；动态配色缓存比较整份配色方案。
  Interface icons go through the semantic icon layer; dialog durations follow motion levels; custom fonts prewarmed; dynamic color cache compares the whole scheme.
- 异步失败、空态、软错误条、骨架与行内加载指示补充读屏播报语义，重试按钮命中区不小于四十八点；新增三档窗口断点。
  Accessibility live-region semantics for async states, 48dp retry targets, and three-breakpoint tokens.
- 质量门禁整理为三十支统一清单（致命与警告两级），元门禁扩到二十一支；新增 38 语种分片门禁、死键扫描、明暗双档对比度与按规则豁免的令牌审计。
  Quality gates consolidated into a 30-gate manifest (fatal/warning tiers); meta gate covers 21 gates; new shard gate, dead-key scan, light/dark contrast and per-rule token exemptions.

### 修复 / Fixed

- 仓库关注人数改为真正的关注者数量，不再与星标数量重复。
  Repository watchers now show the real watcher count.
- 保存仓库设置后话题列表以服务端返回结果回填，避免被旧快照覆盖。
  Topics reflect the server response after saving.
- 清理十一个未被引用的文案键（三十八语种同步）。
  Removed eleven unreferenced localization keys across 38 languages.

## 27.2.0（2026-12-21 · 正式版）

> 网络与 DNS、通知中心、发现页面专项增强：网络体检卡片与全链路自检，事件搜索与区域筛选，发现页搜索入口、未读筛选与更多分类。
> Focused enhancements for network/DNS, the notification center and the Discover page: a network check card with full-chain self-test, event search and area filters, a Discover search entry, unread filter and extra categories.

### 新增 / Added

- 网络设置页新增「网络体检」卡片：解析模式、最近解析通道、DNS 缓存条目、请求 / 失败 / 重试 / 平均耗时与网络门禁状态。
  The network settings page gains a Network check card: resolution mode, last DNS route, cache entries, requests / failures / retries / average latency and network gate state.
- 网络体检提供「清除 DNS 缓存」与「运行网络自检」；自检覆盖 DNS、TCP、TLS、HTTPS 各层，报告可在卡片内查看与复制。
  Network check offers Clear DNS cache and Run network self-test; the self-test covers DNS, TCP, TLS and HTTPS and its report can be viewed and copied in the card.
- 通知中心新增事件搜索、按区域筛选、顶栏复制当前列表，以及展开后的「标记未读」。
  Notification center adds event search, area filtering, copy visible list in the app bar, and Mark unread on expanded entries.
- 发现页顶栏新增搜索入口；动态标签新增「全部 / 未读」筛选与「全部已读」，打开未读动态自动标为已读。
  Discover gains a search action in the app bar; the feed tab adds an All / Unread filter and Mark all read, and opening an unread item marks it read.
- 推荐标签新增 Python、Go、JavaScript 三个语言分类。
  The Recommended tab adds Python, Go and JavaScript categories.

### 改进 / Improved

- 通知中心跨天条目显示月日，当天条目只显示时间。
  Older notifications show month and day; today's show only the time.
- 网络诊断读数在清缓存、切换解析与自检后立即刷新，状态文案全部本地化。
  Network diagnostics refresh right after cache clearing, DNS changes and self-tests, fully localized.
- 全部已读操作显示进行中状态并防止重复触发。
  Mark all read shows progress and guards against repeated triggers.

### 变更 / Changed

- 新增与修改的 21 个界面文案键同步至全部 38 种语言。
  Twenty-one new and changed UI keys are synced to all 38 languages.
- 版本升至 27.2.0。
  Version bumped to 27.2.0.

## 27.1.0（2026-12-20 · 正式版）

> 仓库洞察与用户主页正式接入，新增八种娱乐语言，语言选择列表附上当前界面语言的译名。
> Repository insights and user profiles wired in, eight fun languages added, and the language picker shows each language's name in the current interface language.

### 新增 / Added

- 仓库页「最后提交 / 最新发布」元信息条整条可点，进入全屏仓库洞察页（概览大数字、最近推送与最新发布、语言占比、主题、许可证、贡献者）；右上角菜单同样提供入口。
  The repository meta bar (last commit / latest release) opens a full-screen insights page with overview figures, last push and latest release, language shares, topics, licence and contributors; the overflow menu offers the same entry.
- 新增沉浸式用户主页：渐变封面与压边大头像、三格数据看板、通栏关注按钮、资料胶囊、议题与 PR 贡献看板、懒加载仓库卡片流。
  Added an immersive user profile: gradient cover with overlapping avatar, three-stat dashboard, full-width follow button, profile chips, issue/PR contribution stats and a lazy repository card feed.
- 搜索结果新增「用户」分类，带头像、登录名与简介，点击进入用户主页。
  Search gains a Users tab with avatars, login names and summaries that open the user page.
- 仓库页所有者头像、议题与 PR 作者头像、提交作者头像均可点击进入用户主页。
  Owner, issue/PR author and commit author avatars on the repository page now open the user page.
- 新增八种娱乐语言：文言汉字、世界语、猫娘语、海盗语、莎翁英语、萌语、中二病语、纸片语；各 31 分片 / 1299 键逐条人工译写，可在设置中选用。
  Added eight fun languages — Classical Chinese, Esperanto, Catgirl, Pirate Speak, Shakespearean English, UwU Speak, Chuunibyou and Paper-speak — each with 31 hand-written shards / 1299 keys, selectable in Settings.
- 语言选择列表每项显示「原生名称 + 括号内当前界面语言的译名」（如「English（英语）」「简体中文 (Simplified Chinese)」）；当前语言自身不加括号。
  Each language-picker entry shows the native name plus its translation in the current interface language; the active language itself has no parentheses.

### 改进 / Improved

- 补齐 24 语种中残留的 10 个中文键、法律空态与法律效力声明的德/法/俄及 24 语种译文，并修正 30 语种中语言名称的同形未译问题。
  Filled ten untranslated Chinese keys in 24 locales, legal empty-state and authority statements for German/French/Russian and 24 locales, and identical-to-English language names in 30 locales.
- 语言名称本地化表覆盖全部常驻语种；娱乐语言名称只在中文与英文界面分别显示中文名与英文名，其余界面回落英文名。
  Language-name localization covers all regular locales; fun-language names appear in Chinese or English respectively, falling back to English elsewhere.
- 用户主页关注状态读取与切换延续代次守卫与防重入；仓库洞察四路数据并行加载，可分别重试。
  Follow state on the user page keeps generation guards and re-entry protection; the four insights sources load in parallel with independent retry.
- 仓库页头像补充按钮语义与登录名读屏标签，点击区域达到标准尺寸。
  Repository avatars gain button semantics, login-name screen-reader labels and a standard tap target.

### 修复 / Fixed

- 修复德语、法语、俄语在法律文本缺失提示与法律效力声明上误用英文的问题。
  Fixed German, French and Russian using English for the legal empty-state notice and authority statement.
- 修复语言列表中当前语言重复显示括号名称的问题；修复部分语种作者标签与贡献计数与英文同形的问题。
  Fixed the active language duplicating its parenthetical name, and author labels / contribution counts identical to English in several locales.

### 变更 / Changed

- 38 语种（30 常规 + 8 娱乐）× 31 分片 × 1299 键；语言清单、运行时代码与构建资源三处一致。
  38 locales (30 standard + 8 fun) × 31 shards × 1299 keys, consistent across locale list, runtime code and build assets.
- 更新多语言维护文档（语种分工、名称本地化表、校验流程）；重写 v15.0.0–v27.0.0 的发布说明、更新日志与 GitHub Release 正文。
  Updated the i18n maintenance guide (locale ownership, language-name table, verification flow); rewrote release notes, changelog entries and GitHub Release bodies for v15.0.0–v27.0.0.
- 版本号升至 27.1.0（27.1.0+270100）。
  Version bumped to 27.1.0 (27.1.0+270100).

## 27.0.0（2026-12-20 · 正式版）

> 主题：跨全部代码层的系统性审查与修复，兼重做授权回调提示页与清理死代码、死键

### 新增 / Added

- 浏览器授权回调提示页重做：深浅色自适应，区分成功与失败状态，使用品牌色并带关闭按钮。
  The browser callback page is redesigned with light/dark theming, success and failure states, brand colours and a close button.
- 新增他人主页、仓库洞察、站内通知三个界面与三十种语言文案（尚未接入导航入口）。
  Three new screens with 30-language copy (user profile, repository insights, site notifications), not yet wired into navigation.
- 仓库洞察的语言占比保留「其它」段，前六名之外的语言合并显示。
  Language shares in repository insights keep an "others" segment for languages beyond the top six.
- 关于页依赖许可清单补入音频输出与动态取色两项，并新增与项目依赖集合的一致性测试。
  The About dependency list adds audio output and dynamic colour, with a consistency test against project dependencies.

### 改进 / Improved

- 个人页与首页监听登录状态：登录、退出或切换账号后账号列表、游客态与草稿角标立即刷新。
  Profile and home listen to auth changes; account lists, guest state and draft badges refresh at once.
- 账号列表显示真实头像：登录时保存头像地址，旧账号补拉一次，加载失败回落图标。
  Account rows show real avatars, saved at sign-in, back-filled for older accounts and falling back to an icon.
- 设置中与外观无关的改动不再重建整个应用外壳。
  Settings changes unrelated to the app shell no longer rebuild it.
- 共享元素补齐 Pull Request、发布、提交与运行记录四条列表到详情链路；设置子页应用栏补上接力目标；仓库页标签切换动画与全站同口径。
  Shared elements cover pull requests, releases, commits and runs; settings sub-pages gain a flight target; repository tab motion matches the rest.
- 界面一致性：空态主操作统一为次强调填充按钮、悬浮按钮统一为扩展样式、圆角与间距对齐设计令牌，列表项模糊只作用于前六项。
  UI consistency: tonal filled empty-state actions, extended floating buttons, token-aligned radii and spacing, blur limited to the first six rows.
- 下拉刷新在各详情页补齐；日志查找命中改为富文本高亮，跟随系统字号与主题色。
  Pull-to-refresh is completed across detail pages; log search hits use rich-text highlighting that follows font size and theme.
- 打开议题时拉取完整详情，编辑正文立即回显；评论、标签与 PR 文件列表显式翻页不再截断。
  Issues load full detail on open and edited bodies refresh; comments, labels and PR files page explicitly.
- Pull Request 页先取详情再判断合并状态，通知中的 PR 入口改走该页；新建议题标题上限 256 字并提示。
  Pull requests read the detail before judging merge state, notification PR rows open that page, and new issue titles cap at 256 characters.
- 工作流手动触发表单：切换工作流重新加载，加载中不显示「无参数」，读取失败禁止提交。
  Manual dispatch reloads on workflow change, hides "no inputs" while loading and blocks submission on load failure.
- 说明文案精简：引导页许可正文 17 节 1652 字压到 9 节，登录、加速通道与文件过大等 60 余条去除端点与实现细节。
  Explanatory copy is condensed: the onboarding licence summary drops to 9 sections and 60-plus strings lose endpoints and implementation details.
- 代码编辑器遵守字号与自动换行设置；跳转行与保存对话框不再在退场动画期间释放控制器。
  The code editor honours font size and wrap settings; go-to-line and save dialogs no longer dispose controllers during exit animations.
- 空态视图统一并在空列表刷新失败时可重试；代码片段列表返回后刷新，副标题不再出现重复分隔符。
  Empty states share one component with retry on failed refresh; gist lists refresh on return and subtitles lose duplicated separators.

### 修复 / Fixed

- 登录：等待浏览器授权可取消（上限 3 分钟），取消、超时与打不开浏览器分别给出准确提示；令牌回读校验未通过不再提前进入主界面。
  Sign-in: waiting for browser authorisation can be cancelled (three-minute cap); cancel, timeout and launch failures report distinct messages; a failed read-back check no longer enters the main shell.
- 登录：回调先唤醒等待的授权再写浏览器响应，修复浏览器已成功而应用仍停住；回调优先校验 state，伪造请求不再中止登录。
  Sign-in: the callback wakes the waiting flow before writing the browser response, and state is verified first so forged callbacks cannot abort sign-in.
- 登录：游客态点退出不再删除其它已保存账号；游客态不再被启动检查改写；令牌输入框关闭联想与自动填充；临时账号按未登录渲染且保留输入。
  Sign-in: guest sign-out no longer deletes other saved accounts; guest state survives startup checks; the token field disables suggestions; pending accounts render signed out without losing input.
- 登录：授权范围默认包含代码片段与通知读取；授权成功后先回读令牌再切换账号。
  Sign-in: the default scope includes gists and notifications; the token is read back before switching accounts.
- 安全：外壳定期检查不再覆盖已过期状态，令牌失效后登录入口正常出现；限流状态与缓存失效解耦；游客态不再被登录门覆盖。
  Security: the shell's periodic check no longer overwrites expired state; rate-limit state is decoupled from cache invalidation; guest state is no longer overwritten.
- 仓库：只读用户与归档仓库不再显示重命名、删除分支、新建议题、手动触发等无效入口。
  Repository: read-only users and archived repositories no longer see ineffective entries.
- 仓库：分支切换、改名或删除后状态与缓存同步，改名后各标签页按新名重建；晚到数据不再覆盖已改字段或清空服务端主题标签。
  Repository: branch switch, rename and delete sync state and caches; late data no longer overwrites edits or clears server topics.
- 仓库：批量失败按原因归类并本地化；搜索直达文件不存在时回到根目录；README 按当前分支读取；Pages 仅 404 视为未启用，其它错误可重试。
  Repository: batch failures are grouped and localised; a missing search target returns to root; README follows the branch; Pages treats only 404 as not enabled.
- 仓库：分支名与目录树、标签、比对路径按段编码；单文件创建与删除改用原始路径，含中文文件名不再 404。
  Repository: branch, tree, tag and compare paths encode per segment; single-file create and delete use raw paths so non-ASCII names no longer 404.
- 下载：首次按分类下载自动创建保存目录；坏文件删除失败如实告知；撤销移除保留认证头、校验值与候选地址；Web 后端恢复为可重试失败。
  Downloads: category folders are created automatically; failed corrupt-file deletion is reported; undo-remove keeps auth headers, checksums and fallbacks; the web backend restores as a retryable failure.
- 下载：暂停与取消不再被回写为进行中；同 id 新任务不再被旧轮次误删；探测窗口与回退分支顺序修复。
  Downloads: paused and cancelled tasks are no longer written back as running; same-id new tasks survive old rounds; probe-window and fallback ordering fixed.
- 文件预览：空文件不再误报「文件过大」；内容为空如实报告加载失败；目录按加载失败处理；私有仓库图片先取凭据再请求。
  File preview: empty files are no longer reported as too large; null content and directories report load failure; private-repo images fetch credentials first.
- 代码编辑器与预览：字号与换行在更多位置生效；缓存命中的文件可直接预览；工作流触发脏检查纳入下拉与布尔参数。
  Editor and preview: font size and wrap apply in more places; cached files preview directly; dispatch dirty checks include choice and boolean inputs.
- 运行日志：查找按任务内命中序号精确定位，折叠任务自动展开，关闭查找清空高亮；取消运行与产物下载失败都有提示并留痕。
  Action logs: match jumps use per-job indices, collapsed jobs expand, closing search clears highlights; run cancellation and artifact download failures are reported.
- 代码片段：编辑对话框保存中禁止返回，删除在途阻止离开，失败保留输入，成功后列表刷新。
  Gists: edit dialogs block back while saving, deletes block leaving, failures keep input and success refreshes the list.
- 通知：首页告警徽标按未读的非提示类通知计数，全部已读后清零；下载失败原因按类型本地化。
  Notices: the home badge counts unread non-informational notices and clears after mark-all-read; download failure reasons are localised.
- 设置与网络：DNS、DoH、自定义 DNS 与存储授权失败如实提示；清空自定义 DNS 后回落默认；系统 DNS 模式不再被自建服务器卡住；自定义 DNS 支持 IPv6 字面量并按地址族绑定。
  Settings and network: DNS, DoH, custom DNS and storage failures are reported; clearing custom DNS falls back; system DNS mode is unblocked; custom DNS supports IPv6 literals.
- 法律文本：繁体中文法律正文补全为 17 节；法律效力声明在三十种语言统一指向仓库许可证；法律空态文案统一。
  Legal text: the Traditional Chinese body is restored to 17 sections; the legal-authority statement points to the repository licence in 30 locales.
- 界面：引导页底栏、状态胶囊、议题更多操作面板与加速通道对话框在 320dp、横屏与 3.2 倍字号下不再溢出；新建发布、仓库与代码片段提交中禁止返回。
  UI: onboarding bar, status pills, issue overflow sheet and acceleration dialog no longer overflow at 320 dp, landscape or 3.2× text; new-release, repository and gist pages block back while submitting.
- 界面：提示条与严重提示在异常后不再停摆；搜索卡片读屏语义补回自定义操作；设置分组与列表间距、卡片圆角对齐令牌。
  UI: banners and critical prompts no longer stall after exceptions; search cards restore custom accessibility actions; spacing and card radii align to tokens.
- 安全：传输层 429 不再长睡重试，耗尽后携带重试等待时间上抛并在界面层冷却，负值归零；读缓存按凭据摘要隔离并以代次防止在途写回。
  Security: transport-level 429 no longer retries internally; exhausted responses carry retry-after to a UI cooldown with negatives clamped; read caches are per-credential with epochs that drop stale writes.
- 安全：日志与草稿路径重定向仅允许 https 并拒绝私网与回环主机；链接打开增加协议白名单，复制失败如实提示；敏感短键按词边界匹配并补 JSON 签名遮蔽。
  Security: log and draft redirection requires https and rejects private and loopback hosts; link opening uses a protocol allowlist; sensitive keys match on word boundaries with JSON signatures covered.
- 安全：内核信任告警按真实严重级映射；模块注册失败逆序回滚；日志与存储准备阶段加超时与失败页，内核启动 15 秒超时；开发旁路仅调试构建可用。
  Security: kernel trust warnings map to real severities; failed registration rolls back in reverse; preparation stages gain timeouts and failure pages; the development bypass is debug-only.

### 变更 / Changed

- 桥接门面拆出下载、网络设置与存储三个子门面，主题编译移入控制器层，并设置桥接公开方法上限。
  The bridge facade splits into download, network-settings and storage sub-facades; theme compilation moves to controllers; a public-method cap applies.
- 接口层按域拆为 17 个混入，新增约 53 个端点与用户/组织数据模型，缓存白名单同步并配端点回归测试。
  The API layer splits into 17 domain mixins and adds about 53 endpoints plus user/org models, with cache allowlists and regression tests.
- 清理 139 个无人引用的界面文案键（三十种语言同步）、未接线的日志追踪文件、三个旧设置组件与 9 个零引用公共接口，类型导出改为显式白名单。
  Cleans up 139 unreferenced string keys, the unwired trace module, three legacy settings widgets and nine unreferenced public APIs; type exports become an explicit allowlist.
- 持续集成：引导清单注入校验改为脚本加签名验证，单腿由 66–109 秒降至约 1.4 秒；工作流、任务与步骤改英文短名；缓存键改用依赖哈希。
  CI: manifest injection checks become a script with signature verification (66–109 s down to about 1.4 s); workflows use short English names; cache keys derive from dependency hashes.
- 持续集成：Linux 打包与压缩并行（省约 45 秒）；恢复 Linux 压缩包核验；调试符号上传后移；产物缺失即失败；手动触发版本与项目版本对账；第三方动作固定 40 位提交；权限收敛只读。
  CI: Linux packaging runs in parallel with compression; Linux archive verification is restored; symbol uploads move after builds; missing artifacts fail; dispatch versions reconcile; actions are pinned; permissions are read-only.
- 本地化工具：部分失败写临时分片、合并前先扫描校验、按实际差异统计语言数、默认不覆盖限速设置。
  Localisation tooling: partial failures write temporary shards, scans run before merging, locales are counted from the diff and the default rate setting is respected.
- 测试：删除空转的设置收起测试，新增许可清单与信任根一致性测试并绑定发布校验脚本；发布核验适配新压缩包命名并跳过无产物平台。
  Tests: a no-op test is removed, licence-list and trust-root consistency tests bind to the release script, and verification adapts to new archive names.
- 文档：动效档位统一为七档；依赖、测试、页面与产物数量按现状更新；更新日志标题去掉 `v` 前缀并合并重复条目；版本戳更新至 v27.0.0。
  Docs: seven motion tiers, current dependency/test/page/artifact counts, changelog headings without the `v` prefix, and stamps at v27.0.0.
- 版本 27.0.0+270000：版本常量、发布说明、更新日志、发布元数据与文档版本戳同步。
  Version 27.0.0+270000 with version constant, notes, changelog, release metadata and stamps synced.

## 26.3.2（2026-12-19 · 正式版）

> 主题：GitHub 登录改为 OAuth 应用标准网页授权，移除设备码授权

### 新增 / Added

- OAuth 授权失败时解析并展示服务端返回的错误说明。
  OAuth failures now surface the server's error description.
- 新增 OAuth 应用配置说明，写明回调地址与客户端密钥的设置步骤，并与网络说明、发布手册互相引用。
  New OAuth App setup guide covering callback URL and client secret, cross-referenced from the network guide and runbook.

### 改进 / Improved

- GitHub 登录改为标准网页授权：系统浏览器授权、回跳本机回环地址、以客户端密钥加 PKCE 换取令牌；不再抄码，也不再轮询。
  GitHub sign-in uses the standard web flow (browser authorisation, loopback callback, client secret plus PKCE); no device codes and no polling.
- 授权请求携带 PKCE 挑战（S256），换取令牌时提交回调地址与校验码。
  The authorisation request carries a PKCE S256 challenge; the token exchange submits the callback URL and verifier.
- 回调地址统一登记为 `http://127.0.0.1/callback`；客户端密钥由持续集成机密在构建时注入到安装包构建参数中，不写入仓库也不写入公开的引导清单压缩包；密钥随安装包分发，由 PKCE、回环回调与 state 共同保护。
  The callback URL is `http://127.0.0.1/callback`; the client secret is injected from CI secrets into installer build parameters and never stored in the repository or the public boot-manifest archive; it ships inside installers and is protected by PKCE, the loopback callback and state.
- 使用说明、发布手册与网络文档改写为网页授权说明，并如实标注 rpm 仅 x86_64。
  Usage, runbook and network docs are rewritten for the web flow and note x86_64-only rpm.
- 更新日志补记 v26.3.0 与 v26.3.1 两条遗漏条目；许可用途说明与日志同步本轮变更。
  The changelog records the missing v26.3.0 and v26.3.1 entries.

### 修复 / Fixed

- 修复换取令牌未带客户端密钥、服务端返回凭据错误导致网页授权登录始终不可用的问题。
  Fixed web-flow sign-in failing because the token exchange omitted the client secret.
- 修复 Linux AppImage 打包因图标路径指向不存在的旧文件而失败（失败此前被静默跳过），现两种架构均产出 AppImage 且失败计入错误。
  Fixed AppImage packaging failing on a stale icon path; both architectures now produce AppImage and failures count as errors.
- 修复仓库设置页默认分支下拉在改默认分支后仍显示旧值。
  Fixed the default-branch dropdown showing the old value after a change.
- 修复仓库重命名后分支列表仍读旧仓库名缓存；分支列表读取失败不再显示成「未启用」。
  Fixed branch lists caching the old repository name; read failures show an error instead of "not enabled".
- 修复日志跨天写入时从文件名推断前缀导致含连字符前缀被截断、写错文件，改为记住打开目录时的前缀。
  Fixed cross-midnight log writes truncating hyphenated prefixes; the prefix is now remembered per directory.
- 修复 Linux 打包脚本缺少 `sys` 导入掩盖真实错误；在 x86_64 宿主上构建 arm64 rpm 现显式跳过并说明。
  Fixed the packaging script missing a `sys` import; arm64 rpm on an x86_64 host is now skipped explicitly.
- 修复发布校验脚本对可空错误字段的空值处理。
  Fixed null handling for an optional error field in the release verification script.

### 变更 / Changed

- 移除设备码授权的全部实现：抄码界面、轮询逻辑、相关类型、导出项与测试，测试改为网页授权契约。
  Device flow removed entirely, including the code-entry UI, polling, types, exports and tests.
- 构建注入变量与导出白名单同步更新；客户端密钥只写入各部分构建的安装包参数文件，不写入引导清单等公开产物。
  Build-injected variables and the export whitelist are updated; the client secret is written only into installer build parameters, not into public artifacts such as the boot manifest.
- 新增缺陷填补计划：本轮已修 6 项、待填补 20 项，按功能缺口、竞态一致性与长尾分级。
  A follow-up defect plan lists six fixed and twenty pending items by severity.
- 发布元数据补入 v26.3.0、v26.3.1 及一条遗漏记录，发布总览覆盖状态同步。
  Release metadata adds v26.3.0, v26.3.1 and one omitted entry; inventory coverage is updated.
- 截图矩阵测试注入空下载后端，消除收尾时的插件通道异常；稳定格式化差异并删除未使用的导入。
  Screenshot matrix test injects a no-op download backend; formatting differences stabilised and an unused import removed.
- 版本 26.3.2+260320：版本常量、发布说明、更新日志、发布元数据与文档戳同步。
  Version 26.3.2+260320 with notes, changelog, metadata and stamps synced.

## 26.3.1（2026-12-19 · 正式版）

> 主题：关于页语录与检查更新、多轮审查修复、分片下载重定向守卫

### 新增 / Added

- 关于页改为双标签页（关于 / 语录），语录内置中英对照句子，点击或重启刷新，长句可滚。
  About page gains a Quotes tab with bilingual quotes refreshed on tap or restart.
- 关于页新增「检查更新」：进页自动检查并支持手动重查，发现新版本可跳发布页。
  About page adds update checking on open and on demand, linking to the release page.
- 首次启动空闲队列加入静默检查更新，有新版本才提示；版本比较忽略构建元数据与预发布后缀，带十分钟缓存。
  The startup idle queue checks for updates silently; comparison ignores build metadata and pre-releases, cached for ten minutes.
- 仓库设置页补齐草稿脏标记、离开确认弹窗与 Pages、自定义域名提示。
  Repository settings gain dirty tracking, a leave-confirmation dialog and hints for Pages and custom domains.
- 发现页条目显示主语言色点与最近推送相对时间，空态可重试。
  Discover rows show a language colour dot and relative last-push time; empty states retry.
- 议题页支持评论折叠、相对时间、里程碑与评论计数。
  Issues support collapsible comments, relative time, milestones and comment counts.
- 新增分片下载重定向守卫：只跟随安全且同源的跳转，拒绝跨站、明文与带凭证跳转。
  Ranged downloads gain a redirect guard that follows only safe same-origin hops.
- 新增重定向守卫与同源判定回归测试，覆盖跨站、明文、凭证与端口场景。
  Regression tests cover redirect guarding and same-origin checks across those cases.

### 改进 / Improved

- 设置页开关不再触发整棵子页卸载重挂与入场动画重放。
  Settings switches no longer remount the section and replay its entrance animation.
- 首次启动进度条先上屏 0% 再开始编译，进度可见而非一闪而过。
  The first-start progress bar paints 0% before compilation starts.
- 日志查找跳转按钮与代码开关补足 48dp 触控区与读屏语义；空态在矮窗中可滚动。
  Log search buttons and code toggles gain 48 dp targets and semantics; empty states scroll.
- 界面卸载时通知转入通知中心补发；去重同时参考最近 20 条历史。
  Notices are re-delivered through the notice centre when the messenger is gone; dedup checks the last 20 entries.
- 切换语言后关于页的许可用途说明立即刷新，不再中英混排。
  Licence descriptions refresh immediately after a language switch.
- 空闲队列单项失败不再记为完成并记录堆栈，单项 120 秒超时并支持中止。
  Idle-queue failures log stack traces and no longer count as done, with a 120 s timeout and abort support.

### 修复 / Fixed

- 修复议题对话框用页面上下文关闭、取消后保存成功误关整页；保存中禁用取消并禁止返回。
  Issue dialogs close through their own context; cancelling is blocked while saving.
- 修复编辑议题后正文不回显、删除评论后计数不递减、只改标题清空正文。
  Edited bodies refresh, comment counts decrement and title-only edits keep the body.
- 修复议题页只读精简数据导致状态错误与正文空白，评论、标签、PR 文件显式翻页不截断。
  Issues fetch full details on open; comments, labels and PR files page explicitly.
- 修复仓库设置默认分支下拉不刷新、改名后分支列表读旧缓存、读取失败显示「未启用」、晚到数据覆盖修改或清空主题标签。
  Repository settings refresh the default branch, follow renames, show read errors and stop late data overwriting edits.
- 修复仓库页写操作后退出抛异常、详情旧请求覆盖新保存、标签页多余标题栏、分页列表切分支不重建、PR 副标题未本地化。
  Repository page guards unmounted writes, revision-checks details, drops the extra app bar, rebuilds paged lists and localises PR subtitles.
- 修复只读用户与归档仓库出现「手动触发」等无效入口；修复星标查询与切换竞态。
  Read-only users and archived repos no longer see ineffective entries; star toggle races are fixed.
- 修复搜索清空残留旧结果、空结果按钮无效（改为「重新搜索」）、翻页失败反复请求、分页重复导致共享动画冲突。
  Search clears old results, the empty-state button re-searches, failed paging shows retry and results are de-duplicated.
- 修复发现页刷新撞在途分页导致永久骨架、空查询永久转圈；推荐页签错误与空态保留筛选与刷新。
  Discover no longer leaves a permanent skeleton or endless spinner; recommended-tab states keep filters and refresh.
- 修复合并请求状态判定、发布与代码片段编辑丢输入、代码片段 404 误报、编辑控制器泄漏。
  Merge status reads the detail, release/gist edits keep input on failure, gist 404 reports not-found, controllers are disposed.
- 修复游客跳过登录后登录态未同步、切换账号后草稿角标不刷新、跳过按钮可重复点击。
  Guest skip syncs account state; profile badges refresh on account switch; the skip button is guarded.
- 修复缓存命中的文件预览被误判为「文件过大」；工作流触发脏检查纳入下拉与布尔参数。
  Cached previews are no longer reported as too large; workflow dirty checks include choice and boolean inputs.
- 修复强制覆盖绕过二次确认、401 切号竞态误登出、OAuth state 可预测、回调缺授权码白等十分钟。
  Forced overwrites require confirmation; 401 checks account ownership; OAuth state uses secure random bytes; a code-less callback fails fast.
- 修复复制失败提示硬编码中文，三十种语言补齐。
  Copy-failure notices are localised in 30 languages.
- 发版链路：Linux 发布包补注入签名引导清单与版本号；Linux 单格式打包失败不再静默跳过；打包工具安装失败即失败；持续集成权限只读、仓库名读环境变量。
  Release pipeline: Linux packages get the signed boot manifest and version stamp; failures are no longer skipped; CI permissions are read-only.
- 移除被误写成元数据的旧存储声明（从未生效），并清理相应护栏与注释。
  The legacy storage declaration wrongly written as metadata was removed.

### 变更 / Changed

- 同源判定统一为单一实现并尊重显式端口，不同端口不再视为同源。
  Same-origin checks are unified and honour explicit ports.
- 网络读缓存的默认判定由只看授权头扩展为排除全部敏感请求头。
  Default cacheability now excludes all sensitive request headers.
- 文档：架构与质量标准版本戳更新，发布总览按最新元数据重生成。
  Architecture and quality-standard stamps updated and the release inventory regenerated.
- 版本 26.3.1+260310：版本常量、发布说明、更新日志、发布元数据与文档戳同步。
  Version 26.3.1+260310 with notes, changelog, metadata and stamps synced.

## 26.3.0（2026-12-17 · 正式版）

> 主题：启动体验重做、下载状态机与本地文件外链修复，叠加一轮跨层审查整改

### 新增 / Added

- 应用图标更换为深色圆底加金色狐狸线稿，各位图本地生成入库，构建期只做拷贝。
  New app icon: golden fox line drawing on a dark disc, rasterised locally and copied at build time.
- 冷启动播放一段原创合成启动音，默认开启，可在设置中关闭；失败只写日志。
  Original synthesised startup sound on cold start, on by default, toggleable in settings.
- 设置页新增启动音开关，三十种语言同步文案。
  Startup sound switch in settings, localised in 30 languages.
- 新增启动后空闲任务队列：着色器兜底预热、延后完整性校验、运行时门禁巡检、权限自检串行排队，首帧后延迟约 600 毫秒开始并逐项记耗时。
  Idle task queue after startup: shader warm-up, deferred integrity checks, runtime gate checks and permission self-checks run serially with per-task timing.
- 音频输出能力下沉到平台层（契约加选型），展示层不再绑定具体音频引擎。
  Audio output moved behind a platform-layer contract so views no longer bind to an engine.

### 改进 / Improved

- 系统启动屏与首帧同色同图标，覆盖浅色 / 深色与低版本 / 12 以上四种资源组合。
  The system launch screen matches the first frame across light/dark and legacy/12+ combinations.
- 首次启动着色器编译拆为 8 段并显示确定性进度条，仅成功写入完成标记；后续冷启动跳过；静默档位不编译但记标记。
  First-start shader compilation reports eight stages with a deterministic progress bar, marks success only, and is skipped on later cold starts.
- 启动音改用自带音频内核的引擎，不再需要 GStreamer 开发库与运行时，Linux 构建去掉相关系统包。
  The startup sound engine drops the GStreamer development library and runtime dependency.
- 「减少动效」对共享元素、页面转场、主题切换与列表入场统一生效；有效档位集中计算并夹紧越界值。
  Reduced motion now applies to shared elements, page transitions, theme changes and list entrances, with one clamped effective tier.
- 列表项模糊默认关闭；动画落位后卸载隐含控制器并跳过重建，长列表内存与重绘下降。
  Row blur defaults to off; settled list items release controllers, cutting memory and repaints.
- 切页横向位移在第 2–6 档恢复逐级增强（此前被封顶成与第 1 档相同）。
  Tab-switch travel scales again across tiers 2–6 instead of being capped at tier 1.
- 日志脱敏补齐 OpenAI / Stripe 的 `sk-`、Slack 的 `xox`、Basic 编码段、JSON 引号键值与 `Authorization: token` 形态。
  Log redaction adds OpenAI/Stripe `sk-`, Slack `xox`, Basic blobs, quoted JSON pairs and `Authorization: token`.
- 密钥扫描补齐 glpat- / npm_ / pypi- 前缀及 PEM、JWT 规则，同一位置不再被长短前缀重复计数，改按字符判断以消除大文件保存卡顿。
  Secret scanning adds glpat-, npm_, pypi-, PEM and JWT rules, stops double counting and uses character checks to avoid stalls.
- 信任链：延后完整性校验加 30 秒超时，校验对象为空时留痕；内核告警与启动器告警合并进同一份报告。
  Trust chain: 30-second timeout and a log line for empty check sets; kernel and boot-loader warnings share one report.
- 启动被拒失败页在语言包加载前以中文兜底，随后跟随界面语言。
  The boot-rejection page falls back to Chinese before locales load.

### 修复 / Fixed

- 修复「用浏览器打开本地文件」在 Android 7+ 必然失败，改走后端内置的文件提供通道。
  Opening local files in a browser works again on Android 7+ via the backend's file provider.
- 修复下载迟到事件改写新任务状态、恢复任务点「继续」永久挂起、401/403/404 误报为网络错误。
  Fixed late download events overwriting new tasks, resumed tasks hanging and 401/403/404 misreported as network errors.
- 修复旧回合误删新回合取消令牌、分片下载缺少连接与读空闲超时、重试沿用旧校验结论、后备路径覆盖新回合路径。
  Fixed old rounds deleting new cancel tokens, missing ranged-download timeouts, stale verification on retry and fallback paths overwriting a new round.
- 修复异常任务永久停在排队、通知日志每次重灌全部历史；下载通知标题按语言本地化。
  Fixed tasks stuck in the queue and notification logs replaying full history; download notification titles are localised.
- 修复完整性校验失败时显示占位符键名，现给出可读说明并注明坏文件是否已删除。
  Integrity failures now show readable text including whether the bad file was removed.
- 修复提交成功但本地缓存、草稿或日志失败被误判为写入失败；catch 分支二次抛出不再穿透界面。
  A successful write is no longer reported as failed when local follow-up steps fail, and errors in catch blocks no longer reach the UI.
- 修复切换账号后限流计数未清理；内核模块注册期错误漏网（模块标识重复、依赖缺失）。
  Rate-limit counters clear on account switch; kernel module registration errors are classified instead of escaping.
- 修复繁体中文被映射成繁体地区导致系统组件回退简体；占位符不再被后续参数二次替换；语言切换以最后一次为准。
  Traditional Chinese no longer falls back to Simplified in system widgets; placeholders are not substituted twice and rapid language switches keep the last choice.
- 修复通知中心已读标识只增不减（内嵌日志正文）的内存占用，以及提示横幅计时器未取消导致提前收起。
  The notice centre's read-ID set no longer grows without bound, and banner timers no longer hide new banners early.
- 修复日志查找高亮在数万条命中时逐块从头扫描，改为二分定位。
  Log search highlighting uses binary search over match offsets instead of rescanning every chunk.
- 修复 10 个二级页面整页入场与路由转场叠加导致首帧整页透明与双重入场。
  Ten secondary pages no longer stack a full-page entrance on the route transition.
- 修复首次启动编译无总时限可能永久停在启动屏（55 秒总截止加单段与调用侧超时）；修复启动屏图标被放大裁切、进度出现时图标上跳、状态栏对比度不足。
  Fixed unbounded first-start compilation (55 s deadline plus per-stage and caller timeouts) and splash icon scaling, jump and status-bar contrast.
- 修复启动屏注入资源被模板资源覆盖（低版本与夜间主题两处）。
  Injected splash resources are no longer shadowed by template resources in legacy and night configurations.

### 变更 / Changed

- 文档按代码事实更正：删除「四层不依赖 Flutter SDK」等不实断言，平台层职责与 Web 现状如实描述。
  Docs corrected against code, including removing untrue layer claims and describing platform duties and web status truthfully.
- 分层门禁改为语句级扫描全部字符串字面量（双引号、原始 / 三引号、包自引用、条件导入、`part of`），未登记顶层目录即违规。
  The layer gate scans all string literals at statement level and flags unregistered top-level directories.
- 契约门禁补 `Platform.isXxx` 与 `dart:io`；门面门禁补 `show GhApi`、泛型与延迟字段；四支门禁加空扫即失败保护。
  Contract and facade gates cover platform checks, `show GhApi`, generics and late fields; four gates fail on empty scans.
- 键绑定门禁覆盖直接的翻译调用（页面由 30 增至 31），并输出扫描文件数。
  The key-binding gate covers direct translation calls (31 pages) and reports scanned counts.
- 发布总览生成器改为实测产物数、支持两段版本号排序、预发布版本说明去后缀回退。
  The release inventory measures artifact counts, sorts two-segment versions and falls back for pre-release note names.
- 版本 26.3.0+260300：版本常量、发布说明、更新日志与文档戳同步。
  Version 26.3.0+260300 with version constant, notes, changelog and stamps synced.

## 26.2.1（2026-12-16 · 正式版）

> 主题：文档体例统一与仓库维护工具整理，应用行为与 26.2.0 相同

### 新增 / Added

- 新增三类文档口风规范（技术人员文档 / 使用文档 / 宣传文档），各配细则与自检清单并登记索引。
  Three document voice classes, each with a guide and checklist.
- 新增文档口风门禁并接入持续集成：扫描 100 篇文档零误报，可拦下人称、最高级、感叹号与内部类名四类串味。
  New voice gate in CI: 100 documents scanned, no false positives, four leak classes caught.
- 新增发布元数据刷新工具：令牌只从环境变量读取，缺失即停止。
  New release-metadata refresher that reads its token from the environment and fails closed.
- 新增发布与文档总览：按版本列出发布说明与用户日志的覆盖矩阵。
  New release and documentation inventory with a coverage matrix per version.
- 补写 13 篇缺失的用户更新日志（v15.2.0–v26.2.0），站点文章 77 → 90 篇。
  Thirteen missing user-facing entries added; site articles 77 → 90.
- 审计索引登记第 20–26 号共 7 份报告，并注明新增的键绑定审查工具。
  Seven audit reports registered in the audit index.

### 改进 / Improved

- 21 份发布说明（v12.6.10 起）统一为六个固定小节、逐条中英对照，补译 38 条、补文档戳 21 处。
  Twenty-one release notes converge on six fixed bilingual sections; 38 translations and 21 stamps added.
- 三份口风细则去除口号式标题、格言式判断、装饰性加粗与中英混杂词，规则与示例全部保留。
  The three voice guides drop slogans, verdicts and decorative formatting while keeping every rule and example.
- 用户更新日志统一为 350–700 字中文书面语，只写可感知变化，不出现内部符号与工具链名称。
  User entries follow one standard: 350–700 characters, perceivable changes only, no internal names.
- 发布列表由 83 条刷新至 112 条，最新至 26.2.0。
  Release list refreshed from 83 to 112 entries, latest 26.2.0.
- 长期规范文档版本戳统一至 26.2.0。
  Version stamps on long-lived specification docs aligned to 26.2.0.
- 发布手册与说明目录补充口风门禁与同步脚本停用策略的说明。
  Runbook and notes README document the voice gate and the disabled-by-default sync script.

### 修复 / Fixed

- 文档口风门禁剥离代码块时误删换行，导致违规行号前移（第 334 行报成第 330 行），改为等长空行占位。
  The voice gate no longer shifts line numbers after code blocks (line 334 reported as 330).
- 发布说明同步脚本的 `v` 前缀重复拼接问题修复。
  The sync script no longer doubles the `v` prefix in file names.

### 变更 / Changed

- 发布说明同步脚本默认停用：不带显式确认参数直接退出，不联网、不写文件。
  The sync script is disabled by default and exits without network or file writes.
- 发布总览生成器的版本号改为读取项目描述文件，不再硬编码。
  The inventory generator reads the version from the project descriptor.
- 版本 26.2.1+260201；应用内版本常量、更新日志、发布说明与文档戳同步。
  Version 26.2.1+260201 with in-app constant, changelog, notes and stamps synced.
- 本版无代码与资源行为改动，二进制与 26.2.0 相同，产物 23 件与上一版一致。
  No behaviour change in code or assets; binaries and the 23-item artifact set match 26.2.0.
- 更早的历史发布说明按契约保留原样，不追溯改写。
  Older release notes remain untouched by contract.

## 26.2.0（2026-12-16 · 正式版）

> 主题：七档动效与跨页共享元素，叠加一轮覆盖启动、缓存、日志与页面的审计修复

### 新增 / Added

- 动效档位由四档扩展为七档（关闭 / low / middle / high / xhigh / max / ultra），每档带说明，时长、位移、错峰、模糊与弹性递增。
  Motion tiers expand to seven with per-tier descriptions and increasing intensity.
- max / ultra 档位列表改为左右交错入场：相邻项奇左偶右淡入，叠加横向位移、错峰与模糊；中低档保持单向。
  At max and ultra, list items enter alternately from both sides with stagger and blur.
- 跨页共享元素：首页与发现页仓库行（图标 + 标题）接力到仓库详情应用栏，按来源分 scope 避免同屏重复标签。
  Repository icon and title fly from home and discover rows into the repository app bar, scoped per source.
- Gist 列表到详情、议题列表到详情应用栏、设置根页 7 个入口行到子页应用栏均接入共享元素。
  Shared elements added for gist lists, issue lists and seven settings entries.
- 按压缩放：发现页搜索结果仓库卡按下缩到 0.97、松手回弹；设置分组展开区段尺寸过渡 + 逐项入场。
  Press scale on search result cards; settings groups animate expansion row by row.
- 入场动画补齐：引导页三步、发现页动态流与搜索结果、工作流触发、Action 运行页（新增 sliver 整块淡入）、文件预览、法律文本。
  Entrance animations completed for onboarding, discover, workflow dispatch, action run, file preview and legal text.
- 日志写盘前统一脱敏；内核结构化诊断日志新增落盘通道。
  Unified redaction before disk writes and a new file sink for structured diagnostics.
- 图片缓存上限 1000 项 / 100MB → 2000 项 / 160MB；离开前台时刷新日志缓冲。
  Image cache limits rise to 2000 entries / 160MB; logs flush when leaving the foreground.

### 改进 / Improved

- 分支选择弹层过滤按筛选词与列表身份缓存，不再每帧遍历上千条分支。
  Branch picker filtering is cached by query and list identity.
- 日志正文预计算块起始，滚动渲染降为常数；查找跳转复用扫描行号；行高跟随等宽字体令牌。
  Log body precomputes chunk offsets, search jumps reuse scanned line numbers and row height follows the token.
- README 图片缓存未命中时同一时刻只加载一次，不再并发重复请求。
  README images no longer issue duplicate concurrent loads.
- 共享元素飞行只做淡入、几何由框架插值；侧滑返回同样接力。
  Shared element flights use a plain fade with framework-interpolated geometry.
- 模糊只作用于列表前 6 项；切页移除整屏透明度层。
  Blur applies to the first six items only; tab switching drops the opacity layer.
- 转场主题缓存与七档对齐，移除 4–6 档无效缩放参数。
  Transition theme caching covers all seven tiers; inert scale parameters removed.
- 预热策略表超出表长时沿用末档，高以上档位重新预热且切档不取消在途项。
  Preload tables reuse the last tier beyond their length.
- 浅色警告色单一来源并配白字，对比度 3.24:1 → 4.87:1（达 AA）。
  The light warning colour reaches AA contrast at 4.87:1.
- 系统通知按平台分派配置，iOS / macOS / Linux / Windows 可正常送达。
  System notifications dispatch per platform.
- 字体回落真判是否已加载，未加载才回落并记一条警告。
  Font fallback checks the loaded state before warning.
- 每页标签数先判整型再夹紧；下载连接数用夹紧后的值；令牌出设备告警头部匹配不区分大小写。
  Tags-per-page validates integers, connections use clamped values, header matching is case-insensitive.

### 修复 / Fixed

- 动效档位上限写死为 3，选 high 及以上回弹到 high；改为按档位表末档夹紧。
  The motion tier cap was hard-coded to 3; it now clamps to the last tier.
- 含 Expanded / Flexible 的列表在入场包装后触发父数据错误，改为原位保留占位、动画下沉到子节点。
  Expanded/Flexible rows stay in place with animation on the child.
- Action 日志作业控制器从不加载也不释放，失败作业置顶与默认展开失效；标签写后刷新被自身忙碌闸门挡住；查找首条命中显示「2 / N」。
  A dead jobs controller, a self-blocking tag refresh and an off-by-one search counter are fixed.
- 20 个文案键绑定错分片，30 语言显示裸键名，已按分片补齐。
  Twenty misbound keys rendered raw key names; all translations are filled in.
- 首页与星标分页器下拉刷新未回落源；仓库页 5 处异步后无挂载守卫；切分支后元信息不重载；发布成功提示语气改为成功。
  Refresh revalidation, mounted guards, branch-switch metadata and toast tone are fixed.
- 登录流程：读取上一账号异常时忙碌标记永久为真；成功回调抛错被误判失败并回滚；回读失败的回滚残留转正记录。
  Login fixes cover a stuck busy flag, a misjudged success callback and incomplete rollback.
- 关于页打开链接无应用时静默、复制失败仍提示已复制；引导页写入标志失败会卡住；sliver 异步列表刷新失败无提示。
  About and onboarding report real outcomes; sliver async lists show a soft error bar.
- 磁盘与日志：强制覆盖标志未透传、索引文件非原子写、冲突重基线缺失时以空内容合并、日志目录候选探测失败后永久固化空列表。
  Force flags forward correctly, index writes are atomic, empty merges stop and log directories recover.
- 启动信任链两处 fail-open：延后完整性校验异常仍放行、清单缺项或非法条目被视为合法空清单。
  Two fail-open holes in the startup trust chain now fail closed.
- 启动内核异常未统一包装、封存前未校验依赖与能力、依赖注入无循环检测、失败页展示堆栈。
  Kernel boot errors are wrapped, dependencies verified before sealing, cycles detected and stacks hidden.
- 跨账号缓存竞态：请求入口捕获身份并在写回前校验，切号瞬间不再写入上一账号的私有响应。
  Cross-account cache race fixed by capturing identity and rechecking before write-back.
- 切换账号会清空全部账号草稿；清除缓存三段相互牵连；内容写入的限流/权限/网络异常逃逸到界面。
  Account switching no longer wipes all drafts, cache purge stages are isolated and write failures fold into results.
- 通知横幅通道不可用时首条卡住导致后续通知（含紧急）不再展示，改为回队重试。
  A stuck banner channel blocked later notifications; the queue requeues with bounded retry.
- 日志控制字符过滤补回制表与换行；Actions 日志拉取加 200MB 响应上限、5000 条目与 256MB 解压上限、读体超时、重定向页面不再当作日志包。
  Tab and newline filtering restored; action log downloads and extraction are capped.
- 主程序漏引诊断落盘组件导致分析与 Android / Linux 构建失败；关于页两处异步后使用上下文。
  Fixed a missing import that broke analysis and Android/Linux builds.
- 翻译审查：30 语言 × 1334 键修正 1095 处，还原 55 处被误译的 GitHub 站点术语，德语 3 处残留中文修正。
  Translation review fixes 1095 strings and restores 55 GitHub site terms.
- 意大利语与土耳其语术语表移出资源目录，不再打进安装包。
  Two glossaries move out of the asset directory.

### 变更 / Changed

- 设置页动效档位短标签与说明改为七档，相关文案补齐 30 语言。
  Settings motion labels and descriptions follow the seven tiers in 30 languages.
- 新增 i18n 键绑定门禁：解析每页绑定分片并断言键存在，接入 CI。
  A new i18n key-binding gate is wired into CI.
- 本地分析器新增：项目类型上未定义成员、缺依赖文件中本项目符号未定义引用的识别。
  The local analyzer catches undefined members on project types and unresolved project symbols.
- 导入排序工具跳过含 part 指令的文件。
  The import sorter skips files with part directives.
- 删除未使用的动画列表组件；补充共享元素成对、分页去重与档位往返测试。
  Unused animated list widget removed; extra tests for shared elements, paging and tier round-trips.
- 版本 26.2.0+260200，发布说明、变更记录与文档版本戳同步。
  Version 26.2.0+260200 with release notes, changelog and doc stamps synced.

## 26.1.0（2026-12-14 · 正式版）

> 主题：着色器预热、启动并行与热路径缓存，接口层按域拆分

### 新增 / Added

- 新增着色器预热：首帧后在离屏画布重绘圆角、阴影、渐变、裁剪、透明度层、混合、圆弧与文本并强制光栅化。
  Shader warm-up replays common effects offscreen and rasterises them after the first frame.
- 预热仅在动效档位大于 0 时执行，每进程一次，完成后记录耗时，失败只记日志。
  Warm-up runs once per process above the silent tier and only logs failures.
- 启动并行：日志目录探测与平台存储解析同时发起，日志初始化仍先完成。
  Startup runs log directory probing and platform storage resolution in parallel.

### 改进 / Improved

- README 图片按视口宽 ×3 解码并夹到 360–2048 像素，4K 截图内存约 48MB → 3.5MB。
  README images decode at viewport width ×3, cutting a 4K screenshot from ~48MB to ~3.5MB.
- 作业列表排序与默认展开集合按输入身份缓存，不再每帧重排两遍。
  Job list ordering and default expansion are cached by input identity.
- 个人页草稿计数改为进页与变更时读取一次，去掉重建内的读盘。
  The profile draft count is cached instead of read on every rebuild.
- 文案插值控制字符正则与下载文件名净化正则提升为静态常量。
  Hot-path regular expressions are hoisted to static constants.
- 行内加载指示统一为 20dp / 2.4dp 规格，替换 7 个页面各自尺寸；整页加载保留大号。
  Inline spinners unify to a 20dp / 2.4dp spec across seven pages.
- 下拉刷新逐条失效已读过的内容缓存键（最多 256 个），单键失败不阻断其余。
  Pull-to-refresh invalidates tracked content cache keys, bounded at 256.

### 修复 / Fixed

- 设置子页开关不刷新：由构建快照改为监听控制器加构建回调，入场动画只在首帧播放。
  Settings sub-pages listen to the controller instead of holding a stale snapshot.
- 字体选择弹窗输入控制器在取消与空输入两条提前返回路径上泄漏，改为 finally 释放。
  Fixed a text controller leak on the font picker dialog's early-return paths.
- 日志跨天切分竞态：并发写入不再同时打开多个日志句柄。
  Fixed a midnight log rollover race that could open several handles.
- 下载收尾并发守卫：库事件与分片路径同时收尾时不再重复校验与导出。
  A finishing guard prevents duplicate verification and export of a completed download.
- DNS 竞速改错峰：首个立即发，200ms 后并发其余，胜出后不再发起。
  DNS racing is staggered: first server immediately, the rest 200ms later.
- Web 平台识别先判浏览器环境，不再把 Chrome on Android 记为 android。
  Web builds are no longer misreported as the host platform.
- 搜索页滚动控制器释放前显式移除监听。
  The search page removes scroll listeners before disposal.

### 变更 / Changed

- 接口层按端点域拆分为 9 个文件（骨架 1180 行 + 认证 / 提交 / 草稿 / 议题 / Pages / 发布 / 仓库 / 搜索），零行为变更。
  The API layer splits into nine domain files with no behaviour change.
- 拆分保持缓存接口实现与混入顺序，基类状态判断归位，调用方零改动。
  Interfaces, mixin order and base-class helpers are preserved; callers are untouched.
- 文件服务层首次补测：空批次、分批上限、已取消令牌、结果结构。
  First tests for the file service covering empty batches, limits, cancellation and result shape.
- 新增「着色器预热完成」文案并补齐 30 种语言。
  A "shader warm-up finished" string is added in 30 languages.
- 测试与截图矩阵随设置子页新构造更新，补充错峰解析用例。
  Tests and the screenshot matrix follow the new sub-page construction.
- 文档版本戳同步至 v26.1.0。
  Document version stamps synced to v26.1.0.

## 26.0.0（2026-12-13 · 正式版）

> 主题：字体扩展、动效档位说明与预览、关键交互缺陷修复

### 新增 / Added

- 字体新增思源黑体、霞鹜文楷与 JetBrains Mono，首次选择时按需下载并缓存。
  New downloadable fonts: Noto Sans SC, LXGW WenKai and JetBrains Mono.
- 新增离线可用的「混合」字体：英文数字等宽，中文回落平台字体或已注册的思源宋体。
  An offline Mixed font with monospace Latin and inherited CJK.
- 字体下载改为多镜像顺序尝试，全部失败如实提示并可改为本地导入。
  Font downloads try multiple mirrors and report failure honestly.
- 所选字体有下载地址且未加载时显示下载入口，此前仅思源宋体。
  The download row appears for any downloadable font that is not loaded yet.
- 字号滑块右侧常驻显示当前百分比（等宽数字）。
  The font size slider shows the current percentage permanently.
- 动效档位每个选项带一句说明；新增「预览动效」动作行重放当前档位入场。
  Motion tiers gain descriptions and a Preview motion action.
- 个人页、标签页（逐项错峰）、Action 日志 Job 卡与 Gist 详情补上入场动画。
  Entrance animations added to profile, tags, action log jobs and gist details.
- 复刻弹窗支持填写目标名称与「仅复刻默认分支」。
  The fork dialog accepts a name and default-branch-only.

### 改进 / Improved

- 账号元数据加内存缓存，保存或删除账号时失效，进入个人页不再逐键读安全存储。
  Account metadata is cached in memory and invalidated on writes.
- 混合字体的中文回退优先使用已注册的思源宋体，否则回落平台字体。
  Mixed font CJK falls back to a loaded Noto Serif SC first.
- 字体下载逐镜像记录日志，连接在每次请求后关闭，日志级别由错误降为警告。
  Per-mirror download logging with connections closed per request.

### 修复 / Fixed

- 设置页 13 处开关行恢复整行可点，此前只有尾部开关响应。
  Thirteen settings switch rows are tappable across the whole row again.
- 修复编辑器控制器懒初始化导致的 LateInitializationError 崩溃。
  Fixed a LateInitializationError crash in the editor.
- 复刻自己的仓库不再静默无反应，改为明确提示。
  Forking your own repository now shows a clear notice.
- 复刻请求补齐名称、组织与仅默认分支参数。
  Fork requests now carry name, organisation and default-branch-only parameters.
- 移除复刻流程中的恒真空值判断，修复静态检查失败。
  Removed an always-true null check in the fork flow.

### 变更 / Changed

- 版本号跨入 26.x：26.0.0+260000，CHANGELOG、发布说明与文档戳同步。
  Version numbering moves to 26.x, with changelog, release notes and doc stamps synced.
- 历史发布说明补齐英文对照：v12.6.0–v12.6.9、v17.2.0、v18.0.0、v18.0.3、v18.0.4。
  Historical release notes gain English counterparts.
- 字体与动效预览文案补齐 30 种语言。
  Font and motion preview copy added in 30 languages.

## 18.0.5（2026-12-12 · 正式版）

> 主题：提交前密钥检测、可定位日志、本地化补全与法律声明统一

### 新增 / Added

- 提交前密钥检测（默认开启），覆盖 19 类常见密钥前缀，前缀后需至少 16 位密钥体才算命中。
  Pre-commit secret scan (on by default) covering 19 common key prefixes.
- 命中仅输出「行号:列号 前缀***」，不记录密钥正文；公开仓库需确认，私有仓库仅提示。
  Hits report line, column and masked prefix only; public repos require confirmation, private ones only show a notice.
- 设置「代码与文件」新增提交前检测开关，可随时关闭。
  A settings switch controls the scan, on by default.
- 关于页新增统计概览卡：依赖数、许可族数、构建模式与许可分布胶囊。
  About page overview card with dependency count, license families, build mode and license breakdown.
- 用户协议新增「提交前密钥检测」条款，说明本机检测、不记密钥正文、默认开启且可关闭。
  The user agreement documents the scan.
- 首页仓库按最后推送时间排序，星标列表在客户端按推送时间降序，缺失时回落更新时间。
  Home repositories sort by last push; starred list sorts client-side by push time falling back to update time.
- 法律声明在 30 语言正文、引导页许可正文与摘要类文案中统一声明仅仓库 LICENSE 具法律效力。
  Legal statements in 30 locales now state that only the repository LICENSE is binding.

### 改进 / Improved

- 通知中心逐文件记录：批量写回失败时每个失败文件各一条带路径日志，不去重、不截断。
  Per-file notices: every failed file gets its own path-bearing log line.
- 批量失败提示按原因聚合并列出受影响文件，超过 3 个时显示「等 N 个文件」。
  Batch failure prompts group by cause and list affected files.
- 结构化诊断按类型记录关键字段：认证状态码与摘要、限流重置时间、404 路径、写冲突期望与远端 SHA、网络类别与原因、解析偏移与片段。
  Structured diagnostics record per-type fields for auth, rate limits, 404s, write conflicts, network and parse errors.
- 诊断输出统一经 Bearer / ghp_ 等凭证模式脱敏。
  Diagnostic output masks credentials.
- 写冲突与批量失败同样写入结构化日志，记录冲突分类与全部失败路径。
  Write conflicts and batch failures log conflict classification and every failed path.
- 日志未指定动作时以「页面:行号」代替，减少同名「操作失败」。
  Unnamed log actions fall back to page and line.

### 修复 / Fixed

- 修复 4 处原始异常文案直出：发现页仓库搜索、工作流触发解析错误、登录页 3 处授权错误（含 HTTP 422 与 CSRF 原文）。
  Fixed four raw exception messages leaking to users.
- 修复工作流触发页残留的一处错误消息直出。
  Fixed the remaining raw error message on workflow dispatch.
- 修复阿拉伯语提交前检测译文损坏。
  Fixed corrupted Arabic copy for the secret scan.
- 补齐「任意位置上传」等 27 语言缺失译文。
  Filled missing translations in 27 languages.
- 修复 58 处占位符不一致（如同意时间缺 {at}、退出账号说明多占位符）。
  Fixed 58 placeholder mismatches.
- 修复 27 语言「官方许可说明」英文残留。
  Removed leftover English in the official-license line across 27 locales.
- 修复关于页编译错误（构建模式字段不存在，改用安全模式字段）。
  Fixed an about-page compile error.
- 修复全仓 6 处失效文档链接。
  Fixed six broken documentation links.
- 移除恒假空值判断与已废弃的脱敏函数。
  Removed a dead null check and a redundant redaction helper.

### 变更 / Changed

- 发布构建强制关闭开发旁路，误配也不生效。
  Release builds force the development bypass off.
- 镜像跨主机改写时剥离 Authorization，令牌不发往第三方域名。
  Cross-host mirror rewrites strip the Authorization header.
- 新增 dart_syntax_audit 门禁：全仓 Dart 文件逐个语法解析。
  New dart_syntax_audit gate parses every Dart file.
- 新增 legal_audit 门禁：校验全语种许可文案的权威声明并核验 LICENSE 为 Apache-2.0。
  New legal_audit gate enforces the binding-license statement and Apache-2.0 LICENSE.
- 文案门禁新增「异常存状态后直显」「错误消息直出」两条规则并接入 CI。
  Two new copy-gate rules block stored-exception and raw-message leaks.
- 关于页概览卡不使用通用卡片容器，符合既有界面回归约束。
  The about overview card avoids the generic card container.
- 日志区域名与动作名字符串风格统一为单引号。
  Log area and action strings use single quotes.
- 门禁清单增至 25 条；文档版本戳同步至 v18.0.5。
  Gate list grows to 25; document version stamps synced to v18.0.5.

## 18.0.4（2026-12-12 · 正式版）

> 主题：全组件进出场动效、导航精简与行为修复

### 新增 / Added

- Release 列表新增版本搜索，按版本标签与标题实时过滤。
  Version search on the release list, filtering by tag and title as you type.
- 分支列表新增分支名搜索，保留空状态与新建入口。
  Branch name search with the empty state and create entry kept.
- 长列表滚动到距底部 300px 自动加载下一页，下拉刷新与手动加载更多保留为兜底。
  Long lists auto-load the next page within 300px of the bottom.
- 仓库详情新增最后提交日期与最新 Release 版本、发布日期。
  Repository details show the last commit date and latest release metadata.
- 首页顶栏常驻「新建仓库」入口。
  A create-repository entry is pinned in the home top bar.
- 全局路由转场：Android / Windows / Linux 使用 Material 3 FadeForwards，iOS / macOS 保留 Cupertino 侧滑。
  Material 3 FadeForwards route transitions on Android/Windows/Linux; Cupertino swipe on iOS/macOS.
- 新增动画分隔线，从左展开并淡入；列表、通知、设置分组、Release、PR 与关于页全部换用。
  Animated dividers expand from the left with a fade across list, settings, release, PR and about pages.
- 分组标题加入淡入与位移入场，首页列表行改为左右交替侧滑入场。
  Section headers fade and slide in; home rows enter with alternating side swipes.
- 顶部警告改为应用栏下方的小横条，4 秒自动收起且可关闭。
  Top warnings become a compact banner under the app bar, auto-dismissed after four seconds.
- 底部提示条补 12 圆角与关闭按钮。
  Bottom snack bars gain 12px corners and a close button.
- 新建仓库 / 议题 / 发布 / Gist 表单输入框补语义前缀图标。
  Semantic prefix icons on new repository, issue, release and gist form fields.
- 提交页文件行改音调图标与等宽文件名，补丁块改扁平卡与 12 圆角。
  Commit file rows use tonal icons and monospace filenames; diff blocks become flat cards.
- Action 日志页 Job 卡改扁平卡，状态改为音调图标加状态胶囊，日志正文块改 12 圆角。
  Job cards are flattened with tonal status icons, status pills and 12px log blocks.
- Action 运行页步骤行改音调状态图标，耗时移到行尾等宽显示。
  Action run steps use tonal status icons with monospace durations at the row end.
- 法律文本页语言选择改为填充式圆角卡并去下划线。
  Legal page language picker becomes a filled rounded field without underline.

### 改进 / Improved

- 全站加载占位重做为轻量骨架：无描边、低对比填充、默认四行两段文字条、顶部对齐。
  Loading placeholders become lightweight skeletons with low-contrast fill and top alignment.
- 骨架行高 60 → 48、行距 12 → 16，仅真实带头像的列表显示头像占位。
  Skeleton row height 60 → 48, gap 12 → 16; avatar placeholders only where the list has avatars.
- 全局字阶收紧：标题 w600 并收紧字距，正文行高 1.45，label 轻正字距。
  Tighter type scale: headings w600 with tighter tracking, body line height 1.45.
- 分组标题降为 12sp 次级小字（w600、次级色、上 24 下 8）。
  Section titles drop to 12sp secondary text (w600, 24/8 padding).
- 输入框标签统一浮动样式，未浮动为次级色正文、浮动后为 w600 主色。
  Floating input labels unified: secondary body text at rest, primary w600 when floated.
- 议题、PR 与 Release 正文卡改为无阴影扁平卡，设置子页与根页统一为扁平卡。
  Issue, PR and release body cards become flat; settings sub-pages and root share the same cards.
- 设置组内分隔线改用装饰性弱描边色；设置入口标题字重改为 500。
  In-group dividers use a subtle decorative outline colour; settings entry titles use w500.
- 议题与 PR 状态筛选按钮撑满行宽；底栏切页加触感反馈，指示器时长跟随动效档位。
  Status filters stretch to full width; tab switches add haptics and tier-aware indicator timing.
- 首页文件夹改裸图标，列表分隔线缩进 72 → 56 以对齐文字起点。
  Home folders use bare icons; divider indent changes from 72 to 56.
- 静默动效档位下所有进出场动画直接落位。
  At the silent motion tier every entrance lands in place.

### 修复 / Fixed

- 星标操作后星标页自动刷新：页内立即刷新，否则记脏并在下次进入刷新一次。
  The starred tab refreshes after a star action, immediately or once on next visit.
- 动态流中已关闭 PR / Issue 的空标题不再显示为 Release，改为「类型 + 编号」兜底。
  Closed PRs and issues with empty titles fall back to type plus number.
- Release 列表严格从新到旧排序，草稿回落创建时间。
  Releases sort strictly newest first, drafts by creation time.
- 修复静态检查失败：未用导入与变量、局部名重名、重复提示样式、缺失的 Cupertino 转场导入、未用颜色方法。
  Fixed analyzer failures from unused imports, a shadowed name, a duplicated hint style and a missing import.
- 异步视图与多个页面的加载态由垂直居中改为顶部对齐，消除整屏留白。
  Loading states in the async view and several pages are top-aligned instead of centred.

### 变更 / Changed

- 设置不再是底部一级标签，改由「我的」页入口进入，底部导航保留三项。
  Settings is no longer a bottom tab and moves under the Me page; three tabs remain.
- 动画层级成形：路由转场、切页弹簧与触感、列表行侧滑、分组标题淡入、分隔线展开，统一受动效档位控制。
  Motion now forms one hierarchy governed by the motion tier.
- 新增星标信号，仓库页与设置页的加星、取消星均会触发星标页刷新判断。
  A star signal drives starred-tab refresh decisions.
- 移除首页、设置等页面对骨架参数的单独覆盖，统一走默认规格。
  Per-page skeleton overrides removed in favour of the default specification.
- 版本 18.0.4+180400，CHANGELOG、发布说明与文档版本戳同步。
  Version 18.0.4+180400 with changelog, release notes and document stamps synced.

## 18.0.3（2026-12-12 · 正式版）

> 主题：全站视觉强化——音调图标、统一列表行、状态胶囊三件构件落地，约 30 页共用一套视觉语言；发布流程改为增量构建。
> A site-wide visual pass: tonal icon tiles, a unified list row and status pills let about 30 pages share one visual language; the pipeline becomes incremental.

### 新增 / Added

- 新增 `view/widgets/og_l_list.dart`（215 行）：`OgLTonalIcon`（40dp 圆角方块，中性 / 主色 / 错误三档语义音调，可按文件类型色着色，背景取同色 12% 透明）、`OgLListRow`（左右 16dp、有副标题 72dp / 无副标题 56dp、标题单行省略、副标题默认单行、可切等宽、可传 `subtitleMaxLines`）、`OgLStatusPill`（小圆角底色 + 单行文字）。
  Added `og_l_list.dart`: `OgLTonalIcon`, `OgLListRow` and `OgLStatusPill`.
- 新增表单页统一内边距 `ogLFormPadding(context)` 与 `OgLWindowWidths.formMax = 560`：窄屏左右 16dp，宽屏内容限宽 560 居中，底部固定 48dp；新建 Issue / 仓库 / 发行 / Gist 四页统一使用。
  Added `ogLFormPadding(context)` and `formMax = 560`: 16dp sides on narrow screens, 560 max width centred on wide screens, 48dp bottom, used by four forms.
- 主题新增 `tabBarTheme`：选中项短下划线、去掉整条分隔线，label / unselected 走 `titleSmall` 与语义色。
  Added `tabBarTheme`: short underline on the selected tab, full divider removed, label and unselected colours take the semantic layer.
- 文件预览页新增元信息条：分支 `OgLStatusPill` + 等宽文件大小，页面标题同时改为等宽。
  The file preview page gained a meta bar with a branch pill and monospace file size; its title is now monospace too.
- 代码编辑器的文件路径标题改用等宽字体 `kOglMonoFamily`。
  The code editor's path title now uses `kOglMonoFamily`.
- 发布流程新增 `plan` 作业：按 `github.event_name` 输出构建矩阵，push / PR 只跑 Android arm64、Windows x64、Linux x64 三条冒烟腿，`workflow_dispatch`（正式发布）仍跑九条腿全矩阵；`build` 作业改用 `fromJSON(needs.plan.outputs.matrix)`。
  Added a `plan` job emitting the build matrix per event: three smoke legs on push / PR, the full nine-leg matrix on `workflow_dispatch`.

### 改进 / Improved

- 约 30 页统一视觉语言：首页、仓库、文件预览、设置、设置子页、关于、个人、下载、草稿、标签、网络、通知、Gist 列表与详情、登录、发现、引导、Issue、PR、Release 详情、Action 运行与日志、workflow 触发、提交、法律正文各页全部重写。
  About 30 pages adopt one visual language, with every one of those pages rewritten.
- 首页重写：移除滚动时只占空间的 36sp 大标题，改紧凑应用栏；信息顺序改为搜索 → 筛选 → 列表；仓库行改音调图标 + 拥有者 / 仓库名两级标题 + 两行描述 + 语义色箭头。
  Home rebuilt: compact app bar instead of the 36sp collapsing title, search → filter → list order, and repository rows with a tonal icon and two-level titles.
- 首页错误态 / 空态改用 `SliverFillRemaining(hasScrollBody: false)`，在剩余视口内垂直居中；空错态升级为 64dp 音调图标块 + 标题层级 + tonal 重试按钮。
  Home error and empty states use `SliverFillRemaining` to centre in the remaining viewport, upgraded to a 64dp tonal icon tile and a tonal retry button.
- 仓库页工具栏重写：九个标签改可滚动短下划线；分支条改 `surfaceContainer` 底 + `InkWell` + 18dp 图标 + `titleSmall` + 状态胶囊 + 语义色展开箭头；目录筛选框由 64dp 重描边输入框改为 48dp 填充式搜索框。
  Repository toolbar rebuilt: short-underline tabs, a branch bar on `surfaceContainer` with a status pill, and a 48dp filled filter box replacing a 64dp outlined field.
- 仓库文件行改文件类型色音调图标 + 等宽路径 + 尺寸副标题。
  Repository file rows use a file-type tinted icon, monospace path and size subtitle.
- 设置页重写：七张厚描边卡片合并为一组扁平卡片（六个入口）+ 独立危险区；入口行 40dp 音调图标、72dp 行高；危险区用 `error` 语义色与淡 `errorContainer` 底。
  Settings rebuilt: seven outlined cards collapse into one flat group plus a danger group; 40dp tonal icons, 72dp rows, error semantics.
- 个人页重写：账号行音调图标 / 72dp / 语义色；内容与设置入口统一；危险区改 `errorContainer` 淡底卡片 + `error` 描边按钮。
  Profile rebuilt: tonal icons, 72dp rows, a tinted danger card with an outlined button.
- 关于页重写：新增身份卡（音调图标 + 名称 + 版本胶囊），行首图标全部音调化，分隔线缩进；随后头部去卡片改为 16dp 内缩的扁平身份行。
  About page rebuilt with an identity card and tonal icons, then flattened into a 16dp-inset identity row.
- 网络页去掉与 AppBar 重复的页内标题，摘要改音调信息卡（DNS + 并发）；标签页改音调图标 + 等宽 SHA + 72dp 行高；草稿页统一 `OgLListRow`（等宽路径 + 两段副标题）；下载任务卡去边框阴影、音调状态图标 + 状态胶囊 + 统一 16dp 内边距。
  Network, tags, drafts and downloads rewritten as described: no duplicated title, tonal info cards, monospace hash and path, borderless cards with status pills.
- 通知页行首音调图标（错误色保留语义）、未读行淡主色底；Gist 列表与详情统一列表行并加公开 / 私有胶囊；登录页保险库说明改音调平卡；发现页推荐仓库卡扁平化（`surfaceContainerLow` + 16 圆角）；引导页平台信息与权限行改音调平卡 / 胶囊，协议折叠卡扁平化。
  Notifications, gists, sign-in, discovery and onboarding rewritten: tonal icons, unread tint, public/private pills, flat cards.
- Issue / PR 头部状态改 `OgLStatusPill`（open / closed / merged 语义色），元信息与状态分离；Release 详情 Draft / Pre-release 改状态胶囊、附件卡去阴影；Action 运行页 Job 卡扁平化 + 状态胶囊；workflow 触发表单限宽居中；提交页摘要卡去阴影、16 圆角、内边距 16。
  Issue, pull request, release, action run, workflow dispatch and commit pages rewritten with status pills and flat cards.
- 法律正文页两条满宽警告色块改 16dp 圆角淡底卡片（`errorContainer` / `secondaryContainer` 28% 透明）；日志页 Job 搜索框改填充式轻量搜索并与 16dp 网格对齐；设置子页宽屏内容限宽 560 居中。
  Legal warning blocks become tinted rounded cards; the action-log job search becomes a filled lightweight field; settings sub-pages centre at 560.
- 全局输入框改填充式无描边（`surfaceContainerHigh` 填充，聚焦才出现 1.5dp 主色边界）；清理 11 个页面 36 处覆盖式 `OutlineInputBorder()`（issue、login、new_gist、new_issue、new_release、new_repo、release_detail、repo、search、settings、workflow_dispatch）。
  Inputs become filled and outline-free (a 1.5dp primary border on focus only); 36 per-field overrides across 11 pages removed.
- 分隔线统一左右 16dp 内缩（`ogLFlatRows`、个人页内容分隔线、关于页 Credits 分组）；`OgLSectionHeader` 支持可选标题色，危险区分组标题改用 `error`。
  Dividers inset 16dp on both sides; `OgLSectionHeader` accepts an optional colour and the danger heading uses `error`.
- 新建 Gist 的提交从 AppBar 文字按钮改为页面底部整行宽 `FilledButton`；`OgLMd3Row` 增加 `subtitleMaxLines`，关于页仓库地址与赞助说明、Issue 头部作者行放宽到 2 行。
  The new-gist submit moves from a top-bar text button to a full-width bottom button; long lines get a second line.

### 修复 / Fixed

- 分段控件标签渲染成实心黑块：`segmentedButtonTheme.textStyle` 此前用裸 `TextStyle` 构造、丢失字体族与字阶，改从 `labelLarge` 派生。
  Fixed segmented labels rendering as solid blocks: the segmented text style now derives from `labelLarge` instead of a bare `TextStyle`.
- 首页错误 / 空态此前贴顶、下半屏空白，改用填满剩余视口的居中布局。
  Fixed home error and empty states sticking to the top with the lower half blank.
- 矮窗与横屏错误面板按视口高度压缩图标与间距，Retry 按钮同屏可见（`async_view`）。
  Error panes compress icon and spacing by viewport height so the retry button stays on screen.
- 关于页头部原以 `Card` 承载，与该页「零卡片气泡」契约冲突，改为 16dp 内缩的扁平身份行。
  The about-page header was card-based, conflicting with the page's no-card contract; it is now a flat identity row.
- 六页重写遗漏的引用补齐（download_manager、drafts、network、repo_tags），设置页结构断言随 `_entry` → `_entryRow` / `OgLSettingsInsetGroup` 更新。
  Missing imports from the six-page rewrite were added and the settings structure assertions updated.
- `OgLListRow` 的等宽字体常量引用修正：`kOglMonoFamily` 定义在 `view/theme.dart` 而非字体令牌文件（本地分析器跳过 surface 目录，由 CI 真实编译捕获）。
  Fixed the monospace font constant import in `OgLListRow`, where the constant lives in the theme file.
- `repo_page.dart` 格式写盘，格式检查恢复一致。
  Formatting for `repo_page.dart` was written to disk.

### 变更 / Changed

- 发布流程改为增量构建矩阵：push / PR 跑三条冒烟腿，正式发布跑全矩阵；`build` 作业的矩阵由 `plan` 作业输出。
  The pipeline uses an incremental matrix: three smoke legs on push / PR, the full matrix on official releases.
- `size_audit` 基线随页面重写多次同步（仓库页、设置页、搜索页、Issue 页等），棘轮维持只降不升。
  Size-audit baselines synced with the page rewrites; the ratchet only goes down.
- 多语言门禁的「分片必须被加载」规则记入 `docs/guides/GATES_REFERENCE.md`。
  The "every shard must be loaded" rule is documented in the gate reference.
- 版本号升至 18.0.3（18.0.3+180300）；规范文档版本戳、`CHANGELOG.md` 与 `release_notes/v18.0.3.md` 同步。
  Version bumped to 18.0.3 (18.0.3+180300); doc stamps, changelog and release notes synced.

## 18.0.2（2026-12-12 · 正式版）

> 主题：仓库标签页键名泄露修复，多语言门禁补「分片必须被加载」。
> Fixing the raw-key leak on the repository tags page and adding a "every shard must be loaded" localisation rule.

### 新增 / Added

- `i18n_scan` 新增回归规则：读取 `OgLI18n.pages` 加载清单与 `assets/i18n/` 分片目录比对，存在未列入清单的分片即失败并列出分片名（运行时会回退为键名，是本次缺陷的根因）。
  `i18n_scan` gained a regression rule comparing the load list against the shard folders; unlisted shards fail the gate and are named.
- 该规则已反向验证：把分片从加载清单移除后门禁必须报错，确认规则确实能拦住同类问题。
  Reverse-tested: removing a shard from the load list must make the gate fail.
- `AGENTS.md` 门禁清单与 `docs/guides/GATES_REFERENCE.md` 补入「分片必须被加载」条目，写明判据与失败语义。
  Added the rule to the gate list in `AGENTS.md` and the gate reference document.
- 更新日志与发布说明补入 18.0.2 条目（中英逐条对照）。
  Added the bilingual 18.0.2 changelog and release-note entries.

### 改进 / Improved

- 仓库标签页分片 `repo_tags` 加入 `OgLI18n.pages`，页面文案的加载路径与其他页面统一。
  Added the `repo_tags` shard to `OgLI18n.pages` so its copy loads like every other page's.
- 新建发行的提交按钮外包 `SizedBox(width: double.infinity)`，改为整行宽，与新建 Issue / Gist 一致。
  The new-release submit button is wrapped in a full-width `SizedBox`, matching the new-issue and new-gist pages.
- 新建仓库的提交按钮同样改为整行宽。
  The new-repo submit button is now full width as well.
- 新建发行的说明文本框按视口高度分档：高度 < 500dp 时 `maxLines` 6 → 4，横屏下提交按钮完整可见。
  The new-release description field adapts to viewport height: `maxLines` 6 → 4 below 500dp.
- 新建 Gist 的正文文本框同样分档：高度 < 500dp 时 `maxLines` 20 → 8。
  The new-gist body field does the same: `maxLines` 20 → 8 below 500dp.

### 修复 / Fixed

- 仓库 Tags 页在所有语言下显示键名 `title` / `loadFailed`：`assets/i18n/*/repo_tags.json` 存在但未被 `OgLI18n.pages` 收录，`t()` 回退为键名。补齐加载清单后，30 种语言全部恢复为正常译文。
  Fixed the tags page showing raw keys in every language: the shard existed but was not in the load list, so lookups fell back to key names; all 30 locales read normally again.
- 新建发行 / 新建仓库的提交按钮未占满行宽，与其他表单页的按钮形态不一致。
  Fixed the new-release and new-repo submit buttons not spanning the row.
- 长文本表单在横屏与矮窗下正文框过高、主操作按钮易被挤出首屏。
  Fixed tall text fields crowding the primary action off-screen in landscape and on short windows.
- 缺陷由发布流程的截图审查在渲染结果上直接发现，按 P0 处理；30 种语言目录下的 `repo_tags.json` 译文齐全，修复未改动任何译文，只补加载清单。
  The defect was found on a rendered screenshot and handled as P0; all 30 locale folders already had `repo_tags.json`, so only the load list changed.

### 变更 / Changed

- 版本号升至 18.0.2（18.0.2+180200）；`lib/main.dart` 版本常量与 `pubspec.yaml` 的版本号同步。
  Version bumped to 18.0.2 (18.0.2+180200); the version constant in `lib/main.dart` and `pubspec.yaml` are synced.
- 规范文档版本戳同步：`ARCHITECTURE.md`、`QUALITY_STANDARD.md`、`AUDIT_INDEX.md`、`docs/README.md`、`GATES_REFERENCE.md` 与 `AGENTS.md` 共六份文件。
  The version stamps of six specification documents are synced, including `AGENTS.md`.
- 质量状态：静态分析、测试与 22 支门禁通过（发布流程 run 48822048145 全绿）；上一版的错误语义、分页与视觉件收口、导航栏与横屏修复全部保留。
  Quality status: analysis, tests and all 22 gates pass (pipeline run 48822048145); the previous release's changes are preserved.
- 要点范围：`v18.0.1..v18.0.2` 区间为两个提交（`c4fce35a` 修复与 `cadc7f57` 发布收口），故条目数少于常规功能版本。
  Scope note: the range holds two commits (the fix and the release wrap-up), so it carries fewer items than a regular feature release.

## 18.0.1（2026-12-11 · 正式版）

> 主题：截图审查三项界面修复的版本收口——标签栏、横屏提交按钮与横屏重试按钮。
> Closing out the three interface fixes found in the screenshot review: the tab bar, the landscape submit button and the landscape retry button.

### 新增 / Added

- 发布说明新增截图二次确认记录：仓库页九个标签文字完整、横屏表单提交按钮完整可见、横屏错误面板重试按钮可见；三项修复均通过发布流程的分析、测试与全部门禁。
  Added a screenshot confirmation record: complete tab labels, fully visible landscape submit button and visible landscape retry button, all verified by the pipeline.
- 更新日志新增 18.0.1 条目（中英逐条对照）并随发布说明同批入库。
  Added the bilingual 18.0.1 changelog entry.
- 发布说明记录验证批次：CI run 48789942380 的 `analyze`、`test` 与 22 支门禁全绿，为三项修复提供二次确认记录。
  The release notes record the verification run: `analyze`, `test` and 22 gates green in CI run 48789942380.

### 改进 / Improved

- 仓库页顶部九个标签在 390dp 窄屏被挤成竖排 / 裁切：改为 MD3 可滚动 `TabBar`（`isScrollable` + `TabAlignment.start`），标签文字完整可读，左右滑动查看全部。
  The repository page's nine tabs no longer collapse on 390dp screens: the bar is a scrollable MD3 `TabBar` with start alignment.
- 横屏表单页底部提交按钮贴边被裁切：新建 Issue / 仓库 / 发行 / Gist 四页底部留白 16 → 48dp，按钮完整进入首屏。
  Landscape form submit buttons no longer clip: bottom padding on the four form pages goes from 16dp to 48dp.
- 横屏错误面板的「重试」按钮被底边裁到屏幕外：`async_view` 增加底部安全留白。
  The landscape error pane's retry button is brought back on-screen with bottom safe padding.
- 新建 Issue 正文框在横屏按视口高度收窄，为底部按钮腾出空间。
  The new-issue body field narrows with viewport height in landscape to make room for the submit button.
- `size_audit` 同步 `repo_page.dart` 基线至 4600 行，把标签栏修复的合法增长登记进棘轮表。
  `size_audit` baseline for `repo_page.dart` synced to 4600 lines to record the legitimate growth.

### 修复 / Fixed

- 静态分析收口：删除 `theme.dart` 中的未用变量，发布流程的分析步骤恢复通过。
  Analysis cleanup: unused variables removed from `theme.dart` so the analysis step passes again.
- `ui_regression_test.dart` 的过时断点断言随当前主题断点更新（5 处）。
  Stale breakpoint assertions in `ui_regression_test.dart` updated to the current theme breakpoints.
- 发布说明与更新日志补入 18.0.0 遗漏的领域数据类型拆分说明（`repo_file_types.dart` / `ix_download_types.dart`），两处文字对齐。
  Release notes and changelog gained the domain data-type split omitted from 18.0.0; both texts now align.

### 变更 / Changed

- 版本号升至 18.0.1（18.0.1+180100）；`lib/main.dart` 版本常量与 `pubspec.yaml` 的版本号同步。
  Version bumped to 18.0.1 (18.0.1+180100); the version constant in `lib/main.dart` and `pubspec.yaml` are synced.
- 五份规范文档的版本戳同步（`ARCHITECTURE.md`、`QUALITY_STANDARD.md`、`AUDIT_INDEX.md`、`docs/README.md`、`GATES_REFERENCE.md`），与发布提交同批入库，文档规整门禁的版本戳与死链判据保持通过。
  The version stamps of five specification documents are synced, landing with the release commit; the docs-hygiene gate's stamp and link checks stay green.
- 版本边界说明：`v18.0.0..v18.0.1` 区间只含发布收口提交，上述四项界面修复的代码位于 `v18.0.0` 标签之前，因此 v18.0.0 与 v18.0.1 产物行为一致；本版为首次在发布记录中归集该批修复的版本。
  Release-boundary note: the range holds only the release wrap-up commit; the four interface fixes predate the v18.0.0 tag, so v18.0.0 and v18.0.1 behave identically.
- 质量状态：截图二次确认、静态分析、测试与全部门禁通过；上一版的错误语义、分页与视觉件收口、导航栏改动全部保留。
  Quality status: screenshot confirmation, analysis, tests and all gates pass; the previous release's changes are preserved.
- 要点范围：区间仅一个提交且无代码改动，故条目数少于常规功能版本。
  Scope note: the range holds a single commit with no code changes, so it carries fewer items than a regular feature release.

## 18.0.0（2026-12-11 · 正式版）

> 主题：错误语义回归用户语言，重复实现收口为唯一实现，五道用户可见门禁进场。
> User-facing error semantics, duplicate implementations collapsed into one, and five user-visible quality gates in CI.

### 新增 / Added

- 新增 `lib/surface/controller/error_presenter.dart`：`ogLUserError(error)` 按异常类型（`GhAuthException` / `GhRateLimitException` / `GhNotFoundException` / `RemoteConflictException` / `NetException` / 下载类异常 / `FormatException` / `TimeoutException`）映射为本地化原因，跨包系统异常（如 `SocketException`）保留关键词兜底；返回给界面的只有一句话，不含类名、状态码与堆栈。
  Added `error_presenter.dart`: `ogLUserError(error)` maps exception types to one localised sentence, with keyword fallback for cross-package system errors.
- 新增 `OgLAppLog.failure()`：记录异常类名、原始 message 与首个调用帧，凭证自动脱敏；`area` / `action` / `context` 只进日志；连续相同条目去重。
  Added `OgLAppLog.failure()` recording class name, raw message and first call frame, with credential redaction and de-duplication of consecutive identical entries.
- 新增三条错误文案并补齐 30 种语言：`errorRateLimited`（请求过于频繁）/ `errorConflict`（内容已被他人修改）/ `errorFormat`（返回的数据格式异常），每语言 +3 键。
  Added three error strings across all 30 locales: rate limited, conflict, malformed data (+3 keys per locale).
- 新增 `test/surface/error_presenter_test.dart`：断言用户文案不含类名、状态码与原始异常内容。
  Added a regression test asserting user copy carries no class name, status code or raw exception text.
- 新增五道用户可见质量门禁并接入 CI（`docs/guides/GATES_REFERENCE.md` §1b）：`ux_copy_audit`（`{'error': X}` / `{'detail': X}` 必须是 `ogLUserError(...)`，`'$error'` 插值同样违规）、`log_fidelity_audit`（`catch` 后用户异常须经 `ogLUserError`，原始异常由 `OgLAppLog.failure` 落盘；空 `catch` 仅提示）、`size_audit`（单文件 >1500 行失败、>800 行提醒、存量 `BASELINE` 只许下降且留 +5 容差）、`readme_fact_audit`（语言数与 `assets/i18n` 一致、无「截图待补」、Flutter 版本与 CI 一致）、`docs_audit`（规范文档版本戳一致、相对链接无死链、考古目录数量上限）。
  Added five user-visible quality gates wired into CI: `ux_copy_audit`, `log_fidelity_audit`, `size_audit`, `readme_fact_audit`, `docs_audit`.
- `ui_audit` 新增规则：禁用 MD2 形态组件（`BottomNavigationBar` / `ElevatedButton` / `RaisedButton`）与裸 `selectedFontSize` / `unselectedFontSize`。
  `ui_audit` now bans MD2-form components and bare selected/unselected font sizes.
- 新增深度审计报告 `archive/audits/DEEP_AUDIT_2026-12-11.md`（276 行）与重构计划 `archive/plans/V18_REFACTOR_PLAN.md`（245 行），并更新 `docs/AUDIT_INDEX.md` 与 `docs/README.md`。
  Added the deep-audit report and the v18 refactoring plan, with the audit index and doc index updated.
- 新增 `AGENTS.md` 门禁清单条目与 `docs/guides/GATES_REFERENCE.md` 的 1b 小节说明。
  Added gate-list entries in `AGENTS.md` and the new section in the gate reference.

### 改进 / Improved

- 80+ 处用户可见错误插值（含 `'$error'` 字符串形态）迁移到 `ogLUserError()`，涉及仓库、标签、发行、Issue、Gist、Action 运行与日志、文件预览、代码编辑器、登录、引导、个人、设置、工作流触发等页面。
  More than 80 user-visible error interpolations migrated to `ogLUserError()`, spanning repository, tags, release, issue, gist, action, preview, editor, sign-in, onboarding, profile, settings and workflow pages.
- `AsyncController` 删除关键词启发式 `ogLDescribeError`，错误分类统一走类型映射。
  `AsyncController` dropped the keyword heuristic `ogLDescribeError`; classification now goes through type mapping.
- 手机底栏由 MD2 `BottomNavigationBar` 改为 MD3 `NavigationBar`，删除裸字号，颜色与字号由主题给出。
  The phone bottom bar moves from MD2 `BottomNavigationBar` to MD3 `NavigationBar`; typography and colour come from the theme.
- 首页搜索入口改为 `InkWell` + `Semantics(button)`，表面用 `surfaceContainerHigh` 表达可交互，点击直达仓库搜索。
  The dashboard search entry is now an `InkWell` with button semantics on a `surfaceContainerHigh` surface, opening repository search.
- 首页分页统一：删除私有 `_RepoPaged`，两路仓库列表共用 `PagedController`，刷新排队、请求代次与释放保护只剩一份（`dashboard_page.dart` 减少约 110 行）。
  Dashboard pagination unified: the private `_RepoPaged` is deleted and both feeds use `PagedController` (about 110 lines removed).
- 抽取共享 `OgLMd3Row`（`view/widgets/og_l_md3_row.dart`），删除 `repo_page` 与 `about_page` 两份私有实现，两页合计减少约 130 行。
  Extracted the shared `OgLMd3Row`, removing two private copies and about 130 lines combined.
- 抽取共享 `OgLFormErrorCard`（`view/widgets/og_l_form_error.dart`），收敛新建仓库、新建 Issue、新建发行与登录页四处复制的错误卡片。
  Extracted the shared `OgLFormErrorCard`, collapsing four duplicated error cards.
- 领域类型拆分：`RepoFileOp` / `Phase` / `Progress` / `ItemResult` / `Result` / `BatchOp` 移入 `repo_file_types.dart`（服务 2042 → 1837 行）；下载分类、状态、规格、事件、后端契约与文件名规则移入 `ix_download_types.dart`（服务 1766 → 1478 行）；两处均经静态分析验证，调用方 import 不变。
  Domain types split into `repo_file_types.dart` (2042 → 1837 lines) and `ix_download_types.dart` (1766 → 1478 lines), re-exported so imports stay unchanged.
- `size_audit` 基线随拆分下调（`repo_file_service` 1837、`ix_download` 1478、`search_page` 1455），棘轮只降不升。
  Size-audit baselines lowered to match the split; the ratchet only goes down.
- 列表分隔线缩进对齐 `ListTile` 文字起点（16 + 40 + 16）。
  List dividers now indent to the `ListTile` text start.

### 修复 / Fixed

- 仓库页悬浮按钮文字裁切：56×56 粉色圆形底板里塞带长文案的按钮改为 MD3 `FloatingActionButton.extended`，删除裸色值 `0xFFFF4081`。
  Fixed the repository FAB's clipped label by moving to `FloatingActionButton.extended` and removing the hard-coded colour.
- 发行附件键值行溢出：键改用 `labelMedium` / `onSurfaceVariant` 建立层级，键列弹性收缩并省略、值列 `Expanded`，固定 72px 长标签不再溢出。
  Fixed overflowing release-asset key/value rows: the key column shrinks and ellipsizes, the value column expands, and a type hierarchy is established.
- 动态列表标题统一单行省略：草稿文件名、仓库文件路径、标签名。
  Dynamic list titles in drafts, repository files and tags truncate to one line.
- 发现流标题与副标题单行省略，长仓库名不再撑破行。
  Discovery-feed titles and subtitles truncate to one line.
- 仓库页九个标签在窄屏被挤成竖排：改为 MD3 可滚动 `TabBar`（`isScrollable` + `TabAlignment.start`）。
  The repository page's nine tabs no longer collapse on narrow screens; the bar is a scrollable MD3 `TabBar` with start alignment.
- 横屏表单页底部按钮裁切：新建 Issue / 仓库 / 发行 / Gist 四页底部留白 16 → 48dp。
  Landscape form submit buttons no longer clip: bottom padding on the four form pages goes from 16dp to 48dp.
- 横屏错误面板「重试」被底边裁掉：`async_view` 增加底部安全留白。
  The landscape error pane's retry button is no longer cut off; bottom safe padding added in `async_view`.
- 新建 Issue 正文框在横屏按视口高度收窄，提交按钮完整可见。
  The new-issue body field narrows with viewport height in landscape so the submit button stays visible.
- 静态分析收口：删除 `theme.dart` 中重复定义的 `shapeMd` / `shapeLg` 与未用变量，更新过时的断点断言。
  Analysis cleanup: duplicate `shapeMd` / `shapeLg` constants and unused variables removed, stale breakpoint assertions updated.

### 变更 / Changed

- MD3 形状档映射修正：Card 12 / Dialog 28 / Snackbar 4 / IconButton 与 SegmentedButton 取全圆；补齐 FAB、Menu、SearchBar 主题。
  MD3 shape mapping corrected (card 12, dialog 28, snackbar 4, icon and segmented buttons fully rounded) with FAB, menu and search bar themes.
- 色板角色边界：`outline` 仅用于交互边界、装饰走 `outline-variant`、状态色走 `onSurfaceVariant`；`ui_audit` 新增非 MD3 形状档规则。
  Colour-role boundaries documented and enforced: `outline` for interactive edges only, `outline-variant` for decoration, `onSurfaceVariant` for status text.
- 窗口尺寸类补齐 MD3 五档（`og_l_window_widths.dart`）；设计宪法补入形状与色板边界条款。
  Window size classes now cover the five MD3 breakpoints; the constitution gained the shape and colour boundary clauses.
- 说明文档事实校正：语言数 6 → 30，中英文 badge 同步，移除「截图待补」；`ARCHITECTURE.md` / `QUALITY_STANDARD.md` / `GATES_REFERENCE.md` 版本戳同步至 v18.0.0。
  README facts corrected (language count 6 → 30, badges synced, placeholder removed); doc stamps synced to v18.0.0.
- 版本号升至 18.0.0（18.0.0+180000），`CHANGELOG.md` 与 `release_notes/v18.0.0.md` 补入本版说明（含领域类型拆分补充）。
  Version bumped to 18.0.0 (18.0.0+180000); changelog and release notes updated, including the domain-type split.
- 版本边界说明：仓库页标签滚动、横屏底部留白、横屏错误面板重试与新建 Issue 正文框四项修复提交于本版发布提交之后、v18.0.0 标签之前，故已包含在 v18.0.0 产物中，其发布记录归入 18.0.1 条目。
  Release-boundary note: four interface fixes landed after this release commit but before the v18.0.0 tag, so they ship in the v18.0.0 artifacts and are recorded under 18.0.1.

## 17.2.0（2026-12-06 · 正式版）

> 主题：纯 Material 3 重写与展示层四子层落地——视觉回到 MD3，行为从视觉里拆出去。
> A pure-Material-3 rewrite plus the four-way split of the presentation layer: visuals return to MD3, behaviour moves out of them.

### 新增 / Added

- 新增纯 MD3 重写规格 `docs/MD3_PURE_REWRITE_SPEC.md`（126 行）：逐件裁决存量组件（保留 / 重写 / 删除）、删除后的替代路径表、门禁规则与批次划分，作为本次重写的唯一裁决依据。
  Added the pure-MD3 rewrite specification: per-component disposition, the replacement table after each removal, gate rules and batch plan.
- 新增展示层分层契约 `docs/SURFACE_LAYERING.md`：`view` / `controller` / `core` / `pages` 四子层的职责、允许依赖、禁止事项，附存量文件的一次性判决表（`app/`、`util/` 各文件的去向）与判断口诀。
  Added the layering contract for the presentation layer, with the disposition table and heuristic for existing files.
- 新增 `tool/surface_audit.py`（210 行，R1–R7）：`view/**` 不得 import `controller/`、`app/`、`pages/` 与装配根；`view/**` 不得出现 `SurfaceBridge`、`.domain.`、`widget.surface`；`view/**` 不得直调 `Navigator.of`、`showDialog`、`showModalBottomSheet`、`OgLNotifier`、`ogLShowDialog`；`controller/**` 不得 import `pages/`；`controller/**` 不得实例化 `view/` 的 Widget 类（读常量放行）；`core/**` 不得反向依赖三者；文件头 `/// L3-view|controller|core` 须与目录一致。迁移期例外登记在 `MIGRATION_ALLOW` 并带到期版本。
  Added `tool/surface_audit.py` with rules R1–R7, plus a migration allow-list whose entries carry an expiry version.
- 新增两条纯 MD3 规则到 `ui_audit`：R-MD3-1 自绘禁令（`CustomPainter` / `CustomPaint` / `Canvas` / `drawRect` / `drawPath` / `drawCircle` / `Paint(`），语法高亮渲染器经 `PAINT_EXEMPT` 登记豁免并写明理由；R-MD3-2 禁组件名单（`OgLGlassContainer` / `OgLFlatTile` / `OgLFlatSectionLabel` / `OgLFeedRow`）。
  Added two pure-MD3 rules to `ui_audit`: the hand-drawn ban (with a reasoned exemption for the syntax-highlighting renderer) and the banned-component list.
- `gate_of_gates` 增加第三条反向验证：写入含 `CustomPainter` 与 `OgLGlassContainer` 的探针文件后 `ui_audit --fatal` 必须失败，否则报「R-MD3 规则失效」。
  `gate_of_gates` gained a third reverse test: a probe containing `CustomPainter` and `OgLGlassContainer` must make `ui_audit --fatal` fail.
- 新增 `AsyncSource` 契约（`view/async/async_source.dart`）：异步视图在视觉侧声明所需数据契约，`AsyncController` 实现它，视图不再 import 控制器。
  Added the `AsyncSource` contract: the async view declares the data contract it needs; `AsyncController` implements it.
- 新增 `view/shell/shell_slide.dart`（切页滑入动画）与 `view/motion/` 子层（动效件与档位质量表）；`boot_splash.dart`、`refresh_indicator.dart`、`og_l_app_bar.dart` 归 `view/`。
  Added the tab-switch slide widget and the motion sub-layer; splash, refresh indicator and app bar moved to `view/`.
- 新增 `view/motion`、`view/async`、`view/shell`、`view/widgets/settings` 等目录划分，`core/i18n` 成为被两子层共同消费的最小内核。
  Added the `view/motion`, `view/async`, `view/shell` and settings-widget folders; `core/i18n` becomes the minimal shared core.

### 改进 / Improved

- 玻璃磨砂全面废止：删除 `OgLGlassContainer` 与主题中三枚玻璃色令牌（暗色 72% / 亮色 68% / 1px 高光描边），全库唯一的 `BackdropFilter` 实现随之消失；外壳底栏改用 `colorScheme.surfaceContainer`，顶栏改用 MD3 `scrolledUnderElevation` + `surfaceTintColor`。
  Frosted glass removed entirely, including the glass colour tokens and the only `BackdropFilter` implementation; the shell bar uses `surfaceContainer` and the top bar uses MD3 scrolled-under elevation.
- `OgLAppBar` 由 153 行级别改为 MD3 `AppBar` 薄封装：删除自绘滚动颜色插值（`_kRange = 120`、`_kStep = 0.01` 的 `ValueNotifier` 重建）、删除自定义阴影层级，滚动抬升继承 `appBarTheme`。
  `OgLAppBar` reduced to a thin MD3 `AppBar` wrapper: the scroll colour interpolation and custom elevations are gone.
- `OgLLogSearchBar` 改用 MD3 `SearchBar`；`SearchBar` 不暴露 `inputFormatters`，200 字上限改在 `onChanged` 中就地裁剪并回写光标位置。
  The log search bar now uses MD3 `SearchBar`; the 200-character cap is clipped in place in `onChanged` with the caret restored.
- `OgLFlatTile` / `OgLFeedRow` / `OgLFlatSectionLabel` 删除，列表改 `ListTile`；分组标题统一 `OgLSectionHeader`，关于页、个人页、仓库标签页的分组标题由误替换的 `ListTile` 改回。
  Flat tiles, feed rows and the flat section label are gone; list rows use `ListTile` and section headings use `OgLSectionHeader`, restored on three pages.
- iOS 连续圆角废止：删除 `OgLRadius.cIos` / `cIosBorder` / `iosSheet` / `verticalTopIos` 与 `shapeIos`，对话框与底部弹层形状改为 MD3 档位（对话框 16 / 弹层上沿 `verticalTopSheet`）。
  iOS continuous corners removed: the squircle tokens and `shapeIos` are deleted; dialogs and sheets use the MD3 scale.
- 圆角令牌改为 `BorderRadius` 常量直用（`OgLRadius.cXs` / `cSm` / `cLg` / `cXl`），引导页、设置页、README 渲染组件等处逐处 `BorderRadius.circular(...)` 清除。
  Radius tokens are used as ready-made `BorderRadius` constants; per-call `BorderRadius.circular` removed in onboarding, settings and the README renderer.
- 批 1：`i18n` 迁入 `core/i18n`，七个令牌文件（间距 / 圆角 / 图标 / 字体 / 代码色板 / 窗口宽度 / 文件图标）迁入 `view/tokens`，60 个文件引用改写。
  Batch 1: localisation moved to `core/i18n`, seven token files moved to `view/tokens`, 60 files rewired.
- 批 2：`motion` / `tokens` / `widgets` / `theme` 组成视觉子层；`readme_view` 与 `settings_group` 依赖倒置（提示、弹窗、选色回调一律由页面注入）；设置选择弹层拆到 `controller/choice_dialog.dart`。
  Batch 2: the view sub-layer takes shape; the README renderer and settings group are inverted to callback injection and the settings choice sheet moves to the controller layer.
- 批 2 收尾：`file_preview` / `gh_format` / `path_rules` / `accel` / `download_proxy` / `clipboard_x` / `link_opener` 由 `util/` 归 `controller/`，624 处引用按解析重写。
  Batch 2 tail: eight logic files moved from `util/` to `controller/`, 624 references resolved.
- 批 3：`app/` 目录清空，交互件（`back_guard` / `choice_dialog` / `keyboard_guard` / `overlays` / `paged_controller` / `permissions` / `shortcuts` / `token_exit_warning` / `desktop_window` / `font_loader` / `font_pick` / `project_info` 等）全部归 `controller/`；`async.dart` 拆为 `controller/async_controller.dart` 与 `view/async/async_view.dart`；外壳与应用根归 `pages/`。
  Batch 3: `app/` emptied, interactive parts moved to `controller/`, async split into controller and view halves, shell and app root moved to `pages/`.
- 设计宪法改写为纯 MD3 定稿：单一权威结构（视觉 MD3 / 交互 MD3 / 能力归领域）、禁止事项表（每行标注对应门禁：`ui_audit` / `perf_audit` / `motion_audit`）、验收口径含反向验证。
  The design constitution is rewritten as the pure-MD3 authority with a prohibition table naming the responsible gate.
- 架构文档同步批 3：`ARCHITECTURE.md` §4.4 记录四子层落位与依赖方向，`SURFACE_LAYERING.md` 补依赖倒置范例，`docs/README.md` 增索引。
  Architecture docs updated for the four sub-layers and a worked inversion example.
- 42 个文件按新目录重排 import 顺序并写盘，`dart format` 与 `dart analyze` 双绿。
  Import order re-sorted in 42 files for the new layout; format and analyze are both green.

### 修复 / Fixed

- `OgLSettingsGroup` 在一次正则抽取批处理中被误删，已恢复（`view/widgets/settings/settings_group.dart`）并归位视觉层；全库符号比对零丢失。
  `OgLSettingsGroup` was dropped by a regex-extraction batch, restored in the view layer; a whole-repo symbol comparison shows zero loss.
- 关于页 / 个人页 / 仓库标签页的分组标题调用由 `ListTile` 改回 `OgLSectionHeader`。
  Section header call sites in the about, profile and tags pages restored.
- 日志查找条的长度限制随组件替换失效，改在输入回调内就地裁剪并同步选区。
  The length limit broke with the widget swap and is now enforced in the change callback.
- `readme_view` 的 `onInvalidLink` 构造参数、设置瓦片改为记录类型加 `onPick` 回调，测试断言同步。
  Fixed the `onInvalidLink` constructor argument and the settings tile's record + `onPick` shape, with test assertions updated.
- `AsyncSource` 的 `@override` 注解、`OgLShellSlide` 的 `key` 参数、36 个文件的引用路径与 import 排序修正（架构迁移的直接后果）。
  Fixed the `@override` annotation, the `key` argument of `OgLShellSlide`, and references in 36 files after the migration.
- 批 3 CI 收口：`async_controller` 补回 `notice_center` 引用，`async_view` 文件头与 `_t` 辅助函数归位，11 个页面删除未用引用；测试的 package URI 与路径引用同步。
  Batch 3 cleanup: missing import restored, view header and copy helper repositioned, unused imports dropped in 11 pages, test URIs synced.
- 纯 MD3 批收口：分组标题调用、查找条裁剪、测试改用 `Material`；`glass_semantic_test` 随玻璃组件删除一并移除。
  Pure-MD3 batch cleanup; the glass semantics test is removed together with the glass widget.
- 格式收尾：`choice_dialog`、`async_controller`、`async_source` 与界面回归测试真实写盘（此前 `--output=none` 未落盘）。
  Formatting written to disk for four files that a `--output=none` run had left unwritten.

### 变更 / Changed

- 门禁路径同步：`ui_audit` / `i18n_scan` / `contract_audit` 认得 `core/i18n` 与 `view/tokens` 新址，`i18n_scan` 的 Dart 侧语言表解析同步到新址，`gate_of_gates` 恢复全绿。
  Gate paths synced to the new locations; the gate meta-verification is green again.
- 版本号升至 17.2.0（17.2.0+172000），`CHANGELOG.md` 与 `release_notes/v17.2.0.md` 补入本版说明。
  Version bumped to 17.2.0 (17.2.0+172000); changelog and release notes updated.
- 更新日志体例与版本索引收口：`changed/releases.json` 补齐 v17 系列条目；`CHANGELOG.md` 补入体例与追溯边界声明、正式版标注与跳过模板统一、17.0.0 条目双语补齐；新增 `archive/audits/CHANGELOG_AUDIT.md`（断言纪律：先登记证据，后发布）。
  Changelog conventions and release index consolidated: `releases.json` gains the v17 entries, `CHANGELOG.md` gains its convention statement, stable marking and skip template, the 17.0.0 entry becomes bilingual, and a changelog audit report with claim discipline is added.
- 保留：语法高亮渲染器、多行编辑器、分块日志、共享标题过渡（MD3 无对应物，外壳仍为 MD3）；`ScrollAwareAction` 靠边 FAB 与动效分档制保留，视觉与转场容器改用 MD3 原生。
  Kept: the syntax-highlighting renderer, multi-line editor, chunked log body and shared-title transition, plus the scroll-aware FAB and motion tiering on native MD3 visuals.
- 四层架构、30 种界面语言与全部业务逻辑不变；本版不新增面向用户的业务功能。
  The four-layer architecture, 30 interface languages and business logic are unchanged; no new user-facing features.

## 17.0.0（2026-12-05 · 正式版）

> **主题**：设计体系第三次裁决——自绘体系退役，回归 MD3 + Apple HIG 融合，设计宪法生效。

### 新增 / Added

- 新增设计宪法（`docs/DESIGN_CONSTITUTION.md`）：双权威结构（HIG 负责骨架、自有风格负责气质），冲突时可用性优先，并列出禁止事项与验收三问。
  Added the design constitution: a two-authority model (HIG for scaffolding, in-house character for temperament), usability first on conflict, plus prohibitions and a three-question acceptance check.
- 新增磨砂玻璃容器 `OgLGlassContainer`：全库唯一模糊实现（模糊 20、亮色 68% / 暗色 72% 底色、1px 高光描边），限 AppBar / TabBar / BottomSheet 三处。
  Added the frosted glass container — the single blur implementation in the codebase (blur 20, white 68% / black 72%, 1px highlight border), limited to app bars, tab bars and bottom sheets.
- 新增玻璃与终端令牌：玻璃底色、模糊强度、高光边、可访问降级底色，以及终端绿 `#3FB950`、橙 `#D29922`、蓝 `#58A6FF`。
  Added glass and terminal tokens: glass background, blur sigma, highlight border, accessible fallback tint, plus terminal green, orange and blue.
- 特色四件套写入宪法：ScrollAware 靠边 FAB、暗色磨砂玻璃、终端点缀色、等宽数据行。
  The four signatures are written into the constitution: scroll-aware edge FAB, dark frosted glass, terminal accents, monospaced data rows.

### 改进 / Improved

- 首页：顶栏改大标题（展开 34pt / 收缩 17pt w600），标题层与底栏为磨砂玻璃，内容自玻璃下滚过。
  Home: a large title app bar (34 pt expanded / 17 pt w600 collapsed) with glass on title and bottom bars, content scrolling beneath.
- 设置页：改为 HIG inset grouped 分组圆角卡，组内分隔线缩进到文字起点，可进入行尾带箭头；顶栏为磨砂玻璃。
  Settings: HIG inset grouped cards with separators indented to the text, trailing chevrons and a frosted app bar.
- 仓库页：分支条改标准 56dp 列表行，标签栏改原生可控实现，分页体分割线与进度改标准组件。
  Repository: the branch bar becomes a standard 56dp list row, the tab bar is natively controller-driven, and the paged body uses standard dividers and progress.
- 其余页面归位：议题、Gist / Release 详情、代码编辑器、搜索、关于、文件预览、工作流、通知、草稿与新建页全部回到标准组件。
  Remaining pages return to standard components: issue, gist and release details, code editor, search, about, file preview, workflows, notifications, drafts and create pages.
- 形状：恢复 4 / 8 / 12 / 16 / 28 与胶囊档，连续圆角 16 用于对话框与弹层，面板圆角 20。
  Shape: the 4 / 8 / 12 / 16 / 28 plus pill scale returns, with continuous 16 corners for dialogs and sheets and 20 for panels.
- 文字缩放：系统缩放上限由 2.0 放宽至 3.2，覆盖 HIG Dynamic Type 全档。
  Text scaling: the clamp widens from 2.0 to 3.2, covering the full HIG Dynamic Type range.
- 语义色：恢复明暗两套静态语义色，成功 / 警示 / 信息在深浅主题下分别取值。
  Semantic colours: light and dark static values return for success, warning and info.
- 跟随系统配色：设置页恢复「跟随系统配色」开关，主题恢复系统动态取色链路。
  System colour: the settings page restores the follow-system switch and dynamic colour pipeline.
- 动效档位表升级 MD3 + iOS：0 档静默、1 档临界阻尼（ζ=1.00）、2 档轻微回弹（ζ≈0.80）、3 档回弹最明显（ζ≈0.63）并带背景虚化，错峰 12 / 24 / 36 毫秒。
  Motion tiers upgraded to MD3 + iOS: tier 0 silent, tier 1 critically damped (ζ=1.00), tier 2 light rebound (ζ≈0.80), tier 3 strongest rebound (ζ≈0.63) with background blur; stagger 12 / 24 / 36 ms.
- 应用栏新增透明底参数，供玻璃容器包裹顶栏的场景使用。
  The app bar gains a transparent-background parameter for glass-wrapped bars.

### 修复 / Fixed

- 代码编辑器：初始化换绑控制器时在构建阶段触发刷新，现推迟到帧末执行。
  Code editor: rebinding controllers during initialisation no longer refreshes during build; the refresh is deferred to the end of the frame.
- 代码编辑器：补齐重复的类型定义与括号失衡，恢复文件解析。
  Code editor: duplicated type definitions and unbalanced brackets are fixed, restoring parsing.
- 仓库页：修正输入框的畸形参数列表（此前是级联解析错误的根源）。
  Repository: the malformed input parameter list, the root cause of cascading parse errors, is fixed.
- 编译与静态检查清零：本轮 63 项编译错误全部清零，分析器与格式门禁零告警。
  Build and checks: all 63 compile errors are resolved and the analyzer and format gates report nothing.
- 主题形状：恢复连续圆角与胶囊两种形状常量（shapeIos / shapePill）。
  Theme shape: the continuous-corner and pill shape constants are restored.
- 设置页：补齐分隔线、图标按钮与进度指示，半成品行恢复可用。
  Settings: separators, icon buttons and progress indicators are completed.
- 菜单：菜单项数据类落地，仓库页分支菜单字面量写法收敛。
  Menus: the menu-item data class lands and the repository branch menu converges on it.
- 入口回绑：仓库页与首页的新建入口重新绑定本地创建页，未用告警清零。
  Entries rebound: create entries on the repository and home pages point to the local create pages again, clearing unused warnings.
- 死变量：清理分支面板与设置页的无效变量、未用参数与告警。
  Dead variables: unused variables and parameters in the branch sheet and settings page are removed.
- 图标按钮：资源行图标按钮补包裹与提示文字，关闭按钮统一写法。
  Icon buttons: asset-row buttons gain wrappers and tooltips; close buttons use one form.

### 变更 / Changed

- 设计方向：界面体系由自绘体系回归 MD3 + Apple HIG 融合。
  Direction: the interface moves from self-drawing back to MD3 + Apple HIG fusion.
- 自绘层退役：41 个自绘控件整体退役，删除 `lib/surface/md1/`（约 6100 行绘制实现 + 248 行令牌），全库自绘引用清零。
  Self-drawn layer retired: the 41 controls retire and `lib/surface/md1/` is deleted (about 6100 painting lines + 248 token lines), with no self-drawn references left.
- 基座恢复：回到与 v15 一致的组件基座，并恢复 `dynamic_color` 依赖与系统取色链路。
  Foundation restored: the component foundation matches v15 again, and the dynamic colour dependency and pipeline return.
- 默认主色：默认主色仍为 GitHub 蓝 `#0969DA`，七套备选主题色保留，不引入紫色种子色。
  Default primary: GitHub blue `#0969DA` stays the default, seven alternates remain, no purple seed.
- 禁止清单：禁止 Material 波纹、默认 FAB 形态与紫色种子色；禁止无主视觉锚点的页面；禁止装饰性动画；模糊材质限三处。
  Prohibitions: no Material ripple, default FAB form or purple seed; no page without a visual anchor; no decorative animation; blur limited to three places.
- 文档归档：docs 按 archive / audits / plans / guides 四类重组，索引同步更新。
  Docs reorganised: the docs tree is regrouped into archive / audits / plans / guides with the index updated.
- 审计入档：四视角审计（HIG 差距 16 条 / P0 五项、设计方向方案、MD3 合规 75 分、敌意锐评 12 分）。
  Audits filed: four perspective reviews (16 HIG gaps with five P0, a design-direction proposal, MD3 compliance 75, hostile critique 12).
- 补齐 9 篇历史版本的用户更新日志，恢复历史分界。
  Nine historical user changelog entries are restored to keep the historical boundary.
- 计划文档：MD1 与 MD2 计划标注退役与超越关系。
  Plan docs: the MD1 and MD2 plans are marked retired and superseded.
- 格式与导入：13 页格式对齐、导入排序与多余常量清理。
  Format and imports: thirteen files reformatted, import order and redundant constants cleaned.
- 保留：30 种界面语言、四层架构、业务逻辑、账号与数据。
  Kept: 30 interface languages, the four-layer architecture, business logic, accounts and data.

## 16.0.0（2026-11-29 · 正式版）

> **主题**：界面层完全重写——41 个画布自绘控件落地，令牌回到 MD1 经典（2014）规格，主要页面全部迁移。

### 改进 / Improved

- 首屏密度（密度 P0）：首页、个人页与网络页首屏改为常驻内容锚点加局部骨架；首页骨架顶部对齐，加载时布局不跳动。
  First-screen density: home, profile and network show a persistent content anchor with local skeletons; home skeletons are top-aligned so nothing jumps.
- 议题页排版：标签行压缩、正文区内部滚动，长议题更紧凑。
  Issue layout: the label row is compacted and the body scrolls in place.
- 跨页一致性（P1）：十五个页面的原生顶栏统一为同一套应用栏，标题与动作位置一致。
  Cross-page consistency: fifteen pages share one app bar with consistent title and action placement.
- 图标收编（P1）：35 处核心动作图标收归同一语义层，同一动作只有一种图标。
  Icons: 35 core action icons come from one semantic source.
- 主题色对比：七套种子色（含日落橙等浅色）下主按钮文字对比度均达 4.5:1 以上。
  Theme-colour contrast: primary button text reaches at least 4.5:1 across seven seed colours, including light ones.
- 语义色明暗分档：成功、警示、信息按明暗分别取值，暗色下对比明显提升。
  Semantic colours now have separate light and dark values, lifting dark-mode contrast.
- 错误容器色显式定义；投影口径统一为卡片 2、面板 6、弹层 8、对话框 16。
  The error container colour is explicit; elevation is unified at card 2, panel 6, sheet 8, dialog 16.

### 修复 / Fixed

- 主题色选择不生效：所选主题色被忽略、主按钮始终为默认蓝；现按种子色端到端生效并匹配对应前景色。
  Theme colour ignored: the selected seed colour now takes effect end to end with a matching foreground.
- 自绘控件复用焦点节点导致运行期崩溃，相关焦点节点字段清理。
  Reused focus nodes in self-drawn controls no longer crash; redundant focus-node fields are removed.
- 异常处理块内提前返回导致异常被吞。
  An early return inside an exception handler no longer swallows errors.
- 仓库页标签栏取不到上层标签控制器导致构建异常。
  The repository tab bar could not reach its ancestor tab controller, breaking the build.
- 仓库页标签栏改由受控实现、分支条 56dp、列表行与分隔线对齐。
  The repository tab bar is controller-driven, the branch bar is 56 high and rows align with dividers.
- 十余个页面的应用栏标题类型不一致导致编译错误（统一以文本包装）。
  Mismatched app-bar title types on more than ten pages are fixed.
- 颜色常量表常量求值失败（颜色无原始相等）——键改为整数编号。
  The colour lookup table failed constant evaluation; keys are now integer ids.
- 语义色字段命名在定义端与消费端不一致（强轮廓字段）导致编译错误。
  The strong-outline field now matches between definition and consumers.
- 自绘控件构建问题：拖拽结束细节、整数到浮点、按下细节类型、修饰键判定。
  Self-drawn control build issues: drag-end details, int-to-double, tap-down details, modifier keys.
- 未使用导入、参数与常量清零；排除一处测试命名误报。
  Unused imports, parameters and constants removed; one false-positive naming report excluded.

### 变更 / Changed

- 界面层重写：全部可见控件改为画布自绘，不再使用可见的通用组件，形态、间距与层级按 2014 经典规范重排。
  Interface rewrite: all visible controls are canvas-painted; generic visible components are gone and form, spacing and elevation follow the 2014 classic spec.
- 色板：主色靛蓝 `#3F51B5`、深一档 `#303F9F`、强调亮粉 `#FF4081`、背景 `#FAFAFA`、卡片 `#FFFFFF`、分割线 `#E0E0E0`；暗色背景 `#303030`、卡片 `#424242`、分割线 `#555555`。
  Palette: indigo primary `#3F51B5`, darker `#303F9F`, pink accent `#FF4081`, background `#FAFAFA`, card `#FFFFFF`, divider `#E0E0E0`; dark background `#303030`, card `#424242`, divider `#555555`.
- 字阶：display 34 / headline 24 / title 20 / subhead 16 / body 14 / caption 12 / button 14 / overline 10。
  Type scale: display 34 / headline 24 / title 20 / subhead 16 / body 14 / caption 12 / button 14 / overline 10.
- 尺寸与形状：应用栏 56（桌面 64）、悬浮按钮 56、按钮高 36、输入框 48、列表行 56/72、标签 48、对话框 2dp 圆角与 24dp 投影、触控目标不小于 48dp。
  Sizing and shape: app bar 56 (64 desktop), floating button 56, button 36, input 48, list rows 56/72, tabs 48, dialogs 2dp corners and 24dp elevation, touch targets at least 48dp.
- 投影六档：1 / 2 / 4 / 6 / 8 / 24。
  Six elevation tiers: 1 / 2 / 4 / 6 / 8 / 24.
- 41 个自绘控件全部就位：按钮、卡片、列表行、波纹、应用栏、输入框、开关、复选、单选、滑杆、对话框、提示条、标签、徽标、分割线、底部导航、标签栏、抽屉、侧边导航、工具栏、进度、刷新、底部面板、菜单、下拉、头像、提示气泡、滚动条、图标按钮、展开面板、步骤条、搜索栏、加载指示等。
  All 41 self-drawn controls are in place, from buttons, cards and list rows to dialogs, navigation, menus, progress and loading indicators.
- 页面迁移：设置与关于、首页、仓库（90 处）、议题（36 处）、代码编辑器、Gist 与 Release 详情，以及其余页面的按钮与进度圈（28 处）。
  Page migration: settings and about, home, repository (90), issue (36), code editor, gist and release details, plus buttons and spinners elsewhere (28).
- 代码编辑器：仅替换顶栏、保存与返回键，编辑区不动。
  Code editor: only the top bar, save action and back button are replaced.
- 保留：对话框内确认与输入控件、应用外壳、30 种界面语言、四层架构与全部业务逻辑。
  Kept: in-dialog controls, the app shell, 30 interface languages, the four-layer architecture and all business logic.
- 保留：应用容器仅作不可见的路由与通知外壳，不呈现新规范以外的视觉。
  Kept: the app container remains an invisible routing and notification shell.
- 新增重写规范（色板、字阶、尺寸、阴影表、41 控件清单、验收标准）与分批进度记录。
  Added the rewrite specification (palette, type scale, sizing, elevation table, 41-control list, acceptance criteria) and per-batch progress records.
- 十批全面审计的批 1 计划与三席报告（密度、色彩与投影、跨页一致性）入档。
  Filed the batch-one plan and three-seat reports of a ten-batch audit (density, colour and elevation, cross-page consistency).

## 15.3.0（2026-11-28 · 正式版）

> **主题**：窄窗与横屏布局收口——加载骨架、错误面板与编辑器三处真实布局缺陷修复，语义字段命名回归。

### 改进 / Improved

- 加载骨架加可滚动承载：横屏 844×390 等矮窗下不再撑破页面，占位内容随面板滚动完整呈现。
  Loading skeletons gain a scrollable wrapper: short landscape windows (844×390) no longer overflow and the placeholder scrolls.
- 错误提示面板改为外层可滚动：可用高度不足时说明与操作按钮仍完整可见。
  The error panel becomes scrollable on its outer layer, keeping the explanation and actions visible when height runs out.
- 编辑器刷新排到帧末：内容变更通知在构建阶段到达时刷新推迟执行，输入与切换更平顺。
  Editor refresh is deferred to the end of the frame when a content-change notification arrives during build.
- 加载骨架与错误面板共用同一种滚动承载，矮窗下的表现一致。
  Skeletons and the error panel share one scroll wrapper, behaving the same on short windows.

### 修复 / Fixed

- 修正加载骨架在横屏矮窗下溢出的问题，页面不再被裁切或出现无法触达的内容。
  Fixed skeleton overflow on short landscape windows; content is no longer clipped or unreachable.
- 修正错误面板在矮窗下约 6 像素的溢出，底部按钮重新可见可点。
  Fixed the roughly 6-pixel overflow of the error panel on short windows; bottom buttons are visible again.
- 修正编辑器在内容变更通知与绘制同时发生时的异常刷新。
  Fixed the editor's abnormal refresh when a content-change notification coincides with painting.
- 截图审查补齐首页用例，页面清单与用例一一对应。
  The screenshot review now includes the home page case so every listed page has a matching case.
- 弃用提示统一为英文表述，界面文案检查不再将其误判为待翻译文字。
  Deprecation messages are stated in English so the copy checker no longer flags them as untranslated.
- 只读缓存接口与实现对齐：补齐前缀参数、整数返回类型与覆盖标注。
  The read-cache interface and implementation are aligned: prefix argument, integer return type and override annotations.
- 分支探测变量改为局部非空，消除跨调用流分析不传播提升导致的空值告警。
  The branch-probe variable is locally non-null, removing null warnings from flow analysis not propagating across calls.
- 适配新版框架移除的配色字段：容器色改用当前容器色名，背景色字段补空安全处理。
  Adapted to palette fields removed in the newer framework: container colours use the current name and background fields are null-safe.

### 变更 / Changed

- 语义色字段回归统一命名：36 处改用新版容器色命名，语义仍为经典体系。
  Semantic-colour fields return to unified naming: 36 usages adopt the current container naming, semantics unchanged.
- 字段改名同步到截图、编辑器与动效相关用例，断言与主题口径一致。
  The rename is mirrored in screenshot, editor and motion cases so assertions match the theme.
- 覆盖标注、引号风格与导入顺序在全库统一清理。
  Override annotations, quote style and import order are normalised across the codebase.
- 动效回归断言按经典档位表重写：三档不含位移与缩放，虚化全档移除，一档尾部保持静态。
  Motion assertions follow the classic tier table: tier 3 has no offset or scale, blur removed from all tiers, tier 1 static at the tail.
- 错峰断言改为按档位表的实际语义判定。
  Stagger assertions now follow the real semantics of the tier table.
- 清理未使用的数学库导入与重复导入，格式门禁对齐。
  Unused math imports and duplicates are removed; formatting gates aligned.
- 界面截图矩阵在持续集成中启用落盘模式，产出 126 张全量截图作为构建产物。
  The screenshot matrix runs in persist mode in CI, producing all 126 screenshots as build artifacts.
- 保留：业务逻辑、30 种界面语言、账号与数据均不变。
  Kept: business logic, 30 interface languages, accounts and data are unchanged.

## 15.2.0（2026-11-28 · 正式版）

> **主题**：界面体系迁回经典 Material 2——配色、投影、圆角、导航与动效重新对齐；新增网络与存储运行自检。

### 新增 / Added

- 关于页新增「运行时门禁自检」区域，展示网络与存储两层的阈值与当前统计；新增文案同步 30 种界面语言。
  The about page gains a runtime-gate self-check listing thresholds and counters for the network and storage layers, with new strings in 30 languages.
- 网络异常提醒：请求失败率升高、重试集中爆发、镜像地址突增与域名解析降级四类情形，经通知中心与日志提醒，同类提醒 60 秒内去重。
  Network alerts cover a rising failure rate, retry storms, mirror spikes and DNS degradation, delivered via notifications and logs and de-duplicated for 60 seconds.
- 存储与日志异常提醒：日志写入不可用、单次写入失败与日志积压三类情形同样触达通知与日志。
  Storage alerts cover unavailable log storage, failed writes and log backlogs through the same channels.
- 启动巡检：启动后的第一屏执行一次采集，把网络与存储状态写入诊断与日志链。
  The first screen after launch runs one collection pass, writing network and storage state into diagnostics and logs.

### 改进 / Improved

- 主题层重写为经典配色：主色 GitHub 蓝 `#0969DA`、辅助色灰蓝 `#57606A`、表面白 / 深色 `#121212`、错误色 `#B3261E` / 深色 `#F85149`；明暗两套关系显式给出。
  The theme was rewritten to the classic palette: primary `#0969DA`, secondary `#57606A`, surface white / `#121212`, error `#B3261E` / `#F85149`.
- 投影改为真实阴影并分档：卡片 2、菜单 4、弹层 8、对话框 16、顶栏 4，阴影统一黑色 26%，层级不再依赖色调分层。
  True elevation shadows are tiered — card 2, menu 4, sheet 8, dialog 16, app bar 4 — all at 26% black; hierarchy no longer relies on tonal colour.
- 圆角档位收敛为 2 / 4 / 8 与胶囊四档，取消 28 大圆角及其派生字段。
  The radius scale shrinks to 2 / 4 / 8 plus pill, dropping the 28 radius and its derived fields.
- 不再跟随系统动态取色：设置页移除「跟随系统配色」开关，深浅主题保持同一套经典配色。
  System dynamic colour is removed: the follow-system switch leaves the settings page and both themes keep one classic palette.
- 底部导航改为经典平移式标签栏；侧边导航去掉药丸形选中底，投影降为 4；删除多余的导航栏主题定义。
  The bottom bar becomes the classic shifting tab bar; the side rail drops its pill indicator and uses elevation 4; redundant navigation-bar theme entries are removed.
- 动效去掉弹性、背景虚化、错峰与缩放等表现性效果，统一采用标准缓动曲线；错误页改为主题令牌。
  Motion drops spring, blur, stagger and scaling effects for standard easing curves; the error surface uses theme tokens.
- 次要强调色由青绿收敛为灰蓝与错误色；容器色收敛为主色 12% 叠加。
  The tertiary teal folds into slate grey and error; container tints collapse into a 12% primary overlay.
- 分支条去掉多余纵向留白，高度由 80 降为 56，与列表行一致。
  The branch bar loses surplus vertical padding, dropping from 80 to 56 to match list rows.
- 无效按钮清零：提交页「网页查看」移除；草稿页「去创建」改为刷新；议题页「写评论」滚动并聚焦评论输入框；搜索页「去发现」改为重新搜索。
  Dead buttons cleared: remove "view on web" on commit, turn drafts' "go create" into refresh, make "write comment" scroll and focus the field, and turn search's "go discover" into re-running the query.
- 游客态分流：首页「新建仓库」与空态入口在未登录时跳转登录页，已登录仍进入创建页。
  Guest routing: the home "new repository" button and empty-state entry open the login page when signed out and the create page otherwise.
- 加载骨架改为列表行形态（6 行 × 60 高），8 处孤立转圈收编为骨架。
  Skeletons become list rows (six rows of 60) and eight stray spinners are folded in.
- 加载防抖由 300 毫秒缩短到 100 毫秒，切换页面的空等明显减少。
  Loading debounce drops from 300 ms to 100 ms, cutting the wait on page switches.
- 启动完整性校验延后到首帧之后执行（失败仍替换界面）；启动界面直接取色板，不再由种子派生。
  Module integrity checks run after the first frame (a failure still replaces the screen); the splash reads the palette directly.
- 语义色明暗重新校准：成功 `#1A7F37` / `#3FB950`，警示 `#9A6700` / `#D29922`，信息 `#0969DA` / `#58A6FF`。
  Semantic colours are recalibrated per brightness: success `#1A7F37` / `#3FB950`, warning `#9A6700` / `#D29922`, info `#0969DA` / `#58A6FF`.

### 修复 / Fixed

- 修正设置、仓库、编辑器与发布等页面的半成品状态与参数错误。
  Half-finished states and malformed parameters on the settings, repository, editor and release pages are fixed.
- 切换分支后进入子目录遇到 404 时自动回到仓库根目录，不再停留在错误页。
  A 404 in a subdirectory after a branch switch falls back to the repository root.
- 消除预览与编辑器之间的重复读取：同一文件先预览再编辑不再重复请求。
  Duplicate reads between preview and editor are eliminated.
- 读取缓存下沉网络层：按地址与接受类型分键的内存缓存，认证请求默认不缓存。
  Read caching moves into the network layer as an in-memory cache keyed by address and accept type, excluding authenticated requests by default.
- 去掉冗余的导航栏与顶栏滚动态主题定义后，顶栏与底栏显示保持一致。
  Removing redundant navigation-bar and app-bar scroll-elevation entries keeps both bars consistent.
- 加载骨架在缺少主题扩展的裸环境下不再因空值崩溃。
  Skeletons no longer crash on a null theme extension in bare environments.
- 登录回调的异步签名、重复方法、颜色参数透传等编译与静态检查问题清零。
  Compile and analyzer issues — async login callback, duplicated method, colour propagation — are cleared.

### 变更 / Changed

- 界面体系完成向经典 Material 2 迁移：删除动态取色、色调分层、药丸导航与弹性动效。
  The UI migrates to classic Material 2: dynamic colour, tonal layering, pill navigation and spring motion are removed.
- 界面深度复审 V2 入档：十五席闭环核对（旧 61 条严格闭环 29.5%）、回归 17 组、新发现 P0 两项、P1 二十八项，并给出七批打磨计划。
  The second-depth UI review is filed: fifteen seats re-checked 61 old findings (29.5% strictly closed), 17 regression groups, two new P0 and 28 new P1 items, plus a seven-batch plan.
- 全仓功能交叉审计入档：169 条问题、16 项最高优先级、12 组交叉确证。
  A full-repository functional cross-audit is filed: 169 findings, 16 top-priority items, 12 cross-confirmed groups.
- 界面截图矩阵扩展到全部主页面 × 明暗 × 竖横两种尺寸；持续集成注入只读令牌，缺失时回落脚本化样例。
  The screenshot matrix spans all main pages by light/dark and portrait/landscape; CI injects a read-only token and falls back to scripted fixtures.
- 动效与缓存相关测试断言按新语义重写。
  Motion and cache test assertions are rewritten to the new semantics.
- 保留：四层架构、30 种界面语言、全部业务能力与既有账号数据。
  Kept: the four-layer architecture, 30 interface languages, all business capabilities and existing account data.

## 15.0.0（2026-11-22 · 正式版）

> **主题**：界面稳定性大版本——十五席交叉审计、四批修复，主题、加载、空态、外壳、转场与反馈全面收口。

### 改进 / Improved

- 加载态改为二段式骨架屏：空白屏加孤立转圈一律替换为结构化骨架占位，等待时可预判即将出现的内容结构。
  Two-stage skeletons replace blank screens with bare spinners across loading states, previewing the shape of the incoming content.
- 加载防抖与最小显示时长：300 毫秒防抖配合最小显示时长，加载态不再一闪而过，切页不再出现空白闪断。
  A 300 ms debounce and a minimum display duration stop loading states from flashing or blanking out on page switches.
- 空态视觉收敛：空态图标升为大号并配副标题，正文列限宽 320，页面留白不再空旷失衡。
  Empty states use a large icon, a subtitle and a 320-wide text column, so blank pages no longer feel unbalanced.
- 空态新增下一步入口：十二个页面的空态补上主行动按钮，新增 8 条文案并同步 30 种界面语言。
  Twelve pages gain a primary action in their empty states, with 8 new strings translated into 30 languages.
- 错误描述顶层化：错误文案统一在顶层生成，向使用者说明原因与可执行的下一步。
  Error copy is generated in one top-level layer that states the cause and a workable next step.
- 滚动融合恢复生效：顶栏随内容滚动呈现抬升状态，滚动联动不再因无效的滚动控制器假定而失效。
  Scroll-linked app-bar elevation works again instead of depending on a stale scroll-controller assumption.
- 启动界面统一：启动底色跟随主题；启动失败页改为可滚动，长说明不再被截断。
  The splash follows the theme and the startup-failure page scrolls so long messages are not cut off.
- 返回改为条件式的预测性返回，系统返回键与手势返回的连续性一致。
  Back handling becomes conditional predictive back, keeping the system button and gesture consistent.

### 修复 / Fixed

- 主题层新增强轮廓语义色（对比度不低于 3:1）：分割线、卡片描边、标签、分段控件、弹层把手与输入框空闲态边界统一取用，消除「边界消失」。
  A strong-outline token (contrast at least 3:1) is shared by dividers, card strokes, chips, segmented controls, sheet handles and idle input borders, ending vanishing edges.
- 卡片底色提升对比并补投影，弹层按层级逐档加深；暗色模式下提示条动作文字改用正文前景色，确认与撤销可读。
  Card surfaces gain contrast and shadows, overlays step up by level, and dark-mode notice actions switch to the body foreground.
- 顶栏滚动抬升、侧边导航主题与禁用态不透明度（60%）三处口径统一，滚动与禁用表现一致。
  App-bar scroll elevation, navigation-rail theming and the 60% disabled opacity follow a single rule.
- 法律文本页与引导页的加载失败不再显示为「没有内容」，改为错误说明加原地重试；首页移除半屏占位。
  Failed loads on the legal and onboarding pages show an error with in-place retry instead of "no content"; the home page drops a half-screen placeholder.
- 宽屏下 720 的内容限宽只作用于内容层，顶栏改为全宽，漂浮感的直接来源消除。
  On wide screens the 720 content cap applies to content only and the app bar goes full width, removing the main source of the floating feel.
- 页面转场取消整页缩放，透明度与位移幅度收紧；返回时按相反方向播放退场。
  Page transitions drop full-page scaling and use smaller opacity and offset changes, playing the exit in reverse on back.
- 复制、刷新、删除等核心动作图标收归同一语义层，替换 8 处冲突用法。
  Copy, refresh and delete icons come from one semantic layer, replacing eight conflicting usages.
- 危险操作确认统一错误色语义，六处确认框收编，「放弃修改」确认同色。
  Destructive confirmations share one error-colour treatment across six dialogs, including discard-changes.
- 提示条按成功、说明、失败三种语气区分底色、图标与前景色；下载页原有四色提示收编到统一出口。
  Notices now differ by background, icon and foreground across success, informational and failure tones; the download page's four-colour notices fold into the same channel.
- 议题页四类对话框改为保存后原地显示进度、成功才关闭；仓库页六处写操作防重入，空回调改为禁用态。
  Four issue dialogs show progress in place and close only on success; six repository write actions block re-entry and empty callbacks become disabled controls.
- 搜索页三处可点击行补读屏语义；编辑器工具栏七个图标按钮的命中区达到 48dp。
  Three tappable search rows gain screen-reader semantics; seven editor toolbar icon buttons reach a 48dp hit target.
- 仓库页分支条拉伸满宽；字体调节滑杆行去掉右侧百分比小字，读数并入滑杆标签与读屏语义。
  The repository branch bar stretches full width; the font slider row drops its trailing percentage, moving the value into the label and semantics.

### 变更 / Changed

- 新增十五席界面交叉审计报告（约 320 条问题）与稳定性修复计划（61 条确证、四批执行）。
  Added the fifteen-seat cross-audit report (about 320 findings) and the stability plan (61 confirmed issues, four batches).
- 全部 81 篇技术文档统一补上「更新时间（精确到秒）+ 版本」戳。
  All 81 technical documents carry a last-updated timestamp (to the second) and a version.
- 新增引导信任链、门禁参考、发布手册与内容审核报告；国际化与字体两篇按现状改写。
  Added pages for the boot trust chain, gate reference, release runbook and a content audit; rewrote the i18n and fonts pages.
- 对外文案统一整理，去除非面向使用者的内部命名。
  Cleaned user-facing copy of internal naming.
- 骨架屏、防抖、取消缩放与外壳限宽相关的回归断言随行为同步重写。
  Regression assertions for skeletons, debounce, removed scaling and the shell width rule were rewritten to match behaviour.
- 本轮收尾的编译错误、静态检查告警与导入顺序问题清零。
  Compile errors, analyzer warnings and import-order issues raised during the cycle are cleared.
- 界面修复规则补充：明确区分等待时长与动画时长。
  UI-fix rules now distinguish wait durations from animation durations.
- 四层架构、30 种界面语言与全部业务能力保持不变。
  The four-layer architecture, 30 interface languages and all business capabilities are unchanged.

## 14.0.0（2026-11-20 · 正式版）

### 新增 / Added

- 授权登录改用浏览器授权（OAuth App 网页流程 + 本地回环回调），点一次 Continue 完成；设备码方式回落；经典令牌登录不变。
  Browser-based authorization sign-in (OAuth App web flow + local loopback callback); device-code fallback; classic token sign-in unchanged.
- 语义色对比度门禁（WCAG 2.1 正文 4.5:1 / 图形 3.0:1）。
  Semantic-color contrast gate (WCAG 2.1 4.5:1 text / 3.0:1 graphics).

### 变更 / Changed

- 30 种界面语言全量接入；文案按 UX 写作规范重写并同步全部语言；README 与技术文档按专业规范重写；Material 3 全面执行（审计 97/100）。
  30 interface languages complete; copy rewritten to UX standards across languages; README and docs professionally rewritten; full Material 3 execution (audit 97/100).

## 13.3.0（2026-11-19 · rc）

### 翻译 / Translation

- 22 个重写文案键补齐到其余 24 种语言（源值快照精翻，占位符逐字节保留）。
  The 22 rewritten copy keys land in the remaining 24 languages (snapshot-guided, byte-exact placeholders).

### 新增 / Added

- 语义色对比度门禁（第 12 支门禁，WCAG 2.1 正文 4.5:1 / 图形 3.0:1）。
  Semantic-color contrast gate (twelfth gate; WCAG 2.1 4.5:1 text / 3.0:1 graphics).

## 13.2.0（2026-11-19 · beta）

### 变更 / Changed

- README 按品牌文案规范重写（中英对齐、事实保全、链接集合一致）。
  README rewritten to brand voice (bilingual alignment, facts preserved, identical link sets).

### 新增 / Added

- 授权登录改用浏览器授权（OAuth App 网页流程 + 本地回环回调），点一次 Continue 完成；设备码方式自动回落；经典令牌登录不变。
  Authorization sign-in moves to browser-based authorization (OAuth App web flow with local loopback callback): one Continue press completes sign-in; the device-code flow remains as fallback; classic token sign-in is unchanged.

## 13.1.0（2026-11-19 · beta）

### 变更 / Changed

- UX 文案重写：22 键修正（错误消息写明后果与可逆性、空态给下一步、按钮动词式），zh+en 同步。
  UX copy rewrite: 22 keys corrected (errors state consequences and reversibility, empty states guide next steps, verb-first buttons); zh and en updated in sync.
- 技术文档重组：docs/README.md 按 Diátaxis 重组，AGENTS.md 四处过时项核实更新，ARCHITECTURE.md 收敛项改写。
  Documentation reorganized: docs index restructured by Diátaxis, AGENTS.md verified and updated, architecture document reconciled.

## 13.0.2（2026-11-17）

### 新增 / Added

- 界面语言从 6 种扩展至 30 种，新增 24 种语言全部逐分片精译，覆盖 28 分片 / 1272 键。
  Interface languages expanded from 6 to 30; 24 new languages fully translated across 28 shards / 1272 keys.
- 新增逐分片译文校验工具，强制键集合、顺序与占位符一致。
  Added a shard-level checker enforcing key set, order and placeholder parity.

### 润色 / Polished

- 繁中／德／法／俄全量润色，清除英文占位，统一术语与占位符。
  Traditional Chinese / German / French / Russian polished; English placeholders cleared, terminology and placeholders unified.

## 13.0.1（2026-11-16）

### 新增 / Added

- 增量翻译基础设施：任务书、差值提取与校验工具，记录源文快照以保持译文一致。
  Incremental translation infrastructure: task brief, delta extraction and verification tools, with source snapshots for consistency.
- 校验增加跨语言一致性检查，可发现同一键的词性或句式漂移。
  Verification adds a cross-language consistency check for part-of-speech and sentence-pattern drift.

### 修复 / Fixed

- 清理翻译工作流配置的文本污染，登记官方 setup-python 动作版本；质量门与全平台构建通过。
  Removed stray text from the translation workflow and registered the setup-python action; quality gates and builds pass.

## 13.0.0（2026-11-15）

### 新增 / Added

- 仓库标签管理：列表、读取、创建、删除；仓库页新增标签子页，六语言文案。
  Repository tag management: list, read, create and delete; a new Tags tab and six-language copy.
- 设置页新增标签排序、每页数量、删除前确认三项偏好，旧配置使用保守默认值。
  Settings gains tag order, page size and deletion-confirmation preferences; older configurations use conservative defaults.
- 新增目标层级与分阶段计划文档；页面经既有领域桥访问，未新增跨层依赖。
  Added a target-layer and staged-plan document; pages use the existing domain bridge with no new upward dependency.

### 检查 / Verification

- 离线回归覆盖标签接口方法、路径、请求体与设置持久化；十一支门禁与元验证通过。
  Offline regression covers tag API methods, paths, bodies and settings persistence; eleven gates and meta-verification pass.
- 类型检查与单元测试由持续集成裁决通过；前一版本修复保持不变。
  Type analysis and unit tests pass in CI; prior fixes remain intact.

## 12.6.10（2026-11-15）

### 审计与文档 / Audit and Documentation

- 新增 Material 3 合规只读审计（90/100，无阻断项/警告项）；零气泡三页记为合法项目约束。
  Added a read-only Material 3 compliance audit (90/100, no blockers or warnings); flat-layout pages are recorded as a legitimate project constraint.
- 文档索引补齐批次 9–12 与发布后专项；整理报告加现状勘误；文档全部登记、相对链接零死链。
  Completed the index for audit batches 9–12 and post-release reviews; added a current-state erratum; all documents are registered with zero broken relative links.
- 确立文档体系统一规范：发布说明中英逐条对照，网站文章中文书面语，历史报告不追溯改写。
  Established a unified documentation convention: bilingual release notes, formal Chinese site articles, and no retrospective rewriting of historical reports.

### 质量检查 / Quality Gates

- 版本一致性检查以脚本位置定根，新增文档头禁写死版本号；纳入元验证（11 支）。
  Version consistency resolves from the script location and rejects hard-coded versions in document headers; both are covered by meta-verification (11 gates).
- 本地十八道离线门禁通过；四层依赖零越级；类型检查与测试由持续集成裁决。
  All 18 local offline gates pass; the four-layer graph has zero upward violations; type analysis and tests are adjudicated by CI.

### 其它 / Other

- 等宽文本兜底字号改用统一档位；README 与工程规范头部去除版本快照。
  The monospaced fallback size now uses a shared token; README and contributor-guide headers no longer carry version snapshots.

## 12.6.9（2026-11-14）

### 界面

- 设置、关于、用户三页零卡片气泡；平铺行水平/垂直间距统一；关于页致谢按协议分组平铺。
- 等宽字号档位、宽屏内容限宽、登录键盘提交防重、色板间距令牌化。

### 字体与逻辑

- 思源宋体/私有字体加载单路径化：持久缓存、下载上限与文件校验、原子落盘、并发合并、失败留痕。
- 桌面快捷键、可见更多操作入口、提示卸载留痕；法律与声明文本补条款。

### 审查

- 界面全面审查报告；本地十八道门禁通过；四层依赖零越级。真机专项仍按报告排期。

## 12.6.8（2026-11-14）

### 设置与声明

- 设置页单层平铺、零卡片气泡；六语言法律/声明文本重写并补齐条款；关于页文案与 NOTICE 对齐。

### 桌面输入

- 全局快捷键（Ctrl+S/F/R/Esc）经平台门面启用；发现页卡片与 Release 附件补可见更多操作按钮；OgLNotifier 卸载时留痕。

### 审查

- 四层依赖零越级；新增 UI 全面审查报告（控件语义/动效/操作逻辑/屏幕尺寸/输入方式）。

## 12.6.7（2026-11-14）

### 关于页

- 致谢名单：18 个运行期依赖按协议分组，复用依赖单一事实源；协议重要性说明；贡献者名单据 git 提交记录如实列出。
- NOTICE 与代码依赖许可清单对齐，字体许可全文未随仓库提供如实写明；六语言补齐文案，回归锁禁止占位回来。

## 12.6.6（2026-11-14）

### 设置页

- 根页改为单层进入式七分类入口；子页内分组默认展开且可折叠；六语言文案精简。
- 关于页删除未来扩展/贡献者/致谢占位卡片与六语言占位键；回归锁禁止回退。

## 12.6.5（2026-11-14）

### 架构

- 能力体系启动期校验 + 依赖图输出 provides；KernelDi 层命名空间；facade_audit 锁定 DomainBridge 可变实现类字段基线；platform 文件头规范落地。

### 域名解析

- DoH 支持 AAAA/CNAME 链/TTL；owner 缺失即拒绝；端点二次校验；A/AAAA 双查询。

### 发布与门禁

- coreDigest 纳入平台门面与组合根；新增 action_pin_audit.py、motion_coverage_audit.py；门禁总数 10 支。

## 12.6.4（2026-11-13）

### 架构

- 层级倒置全清：GhClient / GhApi 改依赖 L0 契约，CacheRemote 上提到契约层；新增 facade_audit.py 门面类型面门禁并接入 CI 与 gate_of_gates；platform 死规则修复。

### 下载

- C-05 撤销移除、C-08 fallback 回合守卫、C-13 失败通知统一出口、C-14 删除失败文案如实、C-17 Gist 统一通知、C-18 降级不依赖旧页 context。

### 域名解析与网络

- F-07 策略拒绝/留痕、F-09 通道地址双校验、F-11 同域 in-flight 合并；F-04 回退可见、F-13 自定义 IP 白名单承接前版。

## 12.6.3（2026-11-12）

### 改进

- 发现页：推荐分类改横滑标签并补齐六语言文案；推荐卡星标数紧凑记法、语言与版本双折叠；议题行首状态色点与「我提出的」标注。
- 设置页：「存储与网络」折叠摘要补下载并发连接数。

## 12.6.2（2026-11-12）

### 修复

- 重名重试路径复用：移除任务后再下载不再退回原文件名覆盖已有文件（v12.6.1 已知问题，请以本版为准）。
- 继续下载的分片守卫：普通单连接任务不再误启分片从头重下。

### 改进

- 重名裁决三处一致性扩到移除重试与分片回退分支；补充源码约束。

## 12.6.1（2026-11-12）

### 修复

- 下载重名裁决后页面、任务描述与落盘路径统一，不再覆盖用户既有文件。
- 域名解析结果在建立连接前过滤私网、回环、链路本地与云元数据地址，全部被拦时如实报错。

### 改进

- 重定向守卫与解析结果过滤共用同一份地址判定；补充离线回归检查。

## 12.6.0（2026-11-12）· LTS

### 新增

- 下载重名裁决：目标目录已有同名文件时自动落盘「名称 (1).扩展名」并顺延，绝不覆盖用户既有文件；同一条任务重试仍写原文件名。
- 下载进度可读：任务行显示已接收/总量、百分比、速率与线程数。
- 通知跳转加固：入队通知条点「查看下载」一律走应用根导航；导航不可用时给出明确出路。

### 修复

- 发现页加载骨架与真实内容节奏对齐；推荐卡摘要可展开后收起；推荐失败重试文案修正。

### 改进

- 质量门禁收紧：门禁自身异常时必须报错而非静默通过（gate-of-gates）；分层审计覆盖 export 与内核文件头；层桥未注册齐全时拒绝启动。
- 仓库文档整理：九批审计总索引、文档地图、多语言下载文案补齐。


## 12.5.2（2026-11-10）

### 修复

- 编辑器工具栏与代码区严格同宽，消除两端留白。
- 发现页「动态」列表条目正常绘制，不再整页空白。
- 议题筛选标签文字不再溢出胶囊边界。

### 改进

- 三处布局契约写入自动检查；相关组件可独立复用与验证。

## 12.5.1（2026-11-10）

### 修复

- 发现页切换语言分类后不再停留在空列表。
- 动态列表改为直接判定登录事实，不再依赖状态填充时序。
- 编辑器工具栏与代码区背景统一，消除交界色带。

## 12.5.0（2026-11-10）

### 修复

- 下载后端入队失败改为可见的失败状态，不再永远停在「排队中」。
- 加速候选为空时不再中断整条文件下载链路。
- 编辑器「跳转到行」编译问题修复。

### 改进

- 文件编辑器补齐顶栏、状态栏与查找替换；Web 版外围裁剪与首屏加载优化。

## 12.4.0（2026-11-10）

### 修复

- 发现页「动态」无法加载（登录态未就绪即判断）。
- 外观字体不再影响按钮与控件，仅作用于正文；分段控件样式收敛。
- 首页列表改为滚动自动加载；搜索入口精简为标题栏图标。

## 12.3.0（2026-11-09）

### 改进

- 全局气泡（SnackBar）宽度统一为同一规格，左右留隙恒等。
- 设置页文案重写（简短直述）+ 分组内外间距统一。
- 发现页紧凑行式 + 宽屏双列网格 + 相对时间。
- 文件编辑器：顶栏可横向滑动、底部状态栏、查找条统一。
- 首页新增搜索仓库入口（搜索框 + 标题栏图标）。

## 10.2.1（2026-11-01）

### 修复

- 下载完成与失败无任何提示（结果只写内部记录）→ 进入通知中心并呈现在通知列表与首页角标。
- 无写权限仓库（游客／星标／详情未取回）不再显示写入入口；仓库设置对非管理员只给说明。
- 登录时令牌未正确落库不再放行；移除当前账号后不再出现「已登录但无有效令牌」。
- 项目位置与 Actions 运行列表只加载第一页（≤10 条）→ 可继续加载。
- 「文件夹优先」开关保存后不生效 → 已接入目录排序。
- 消息说明与法律提示中的格式符号原样显示 → 按排版渲染。

### 新增

- 仓库设置支持切换默认分支、归档／取消归档（含二次确认）。
- 草稿箱可直接在编辑器中打开草稿（沿用起草基线，仍走冲突检查）。
- 通知中心新增「未读」筛选；日志页支持一键复制整份日志。
- 星标为空时提供「去搜索仓库」；首页下拉刷新。
- 搜索改为输入即搜（0.3 秒防抖），清空即复位。

### 改进

- 个人资料页下拉刷新；账号行整行可点切换并标识当前账号。
- 首页「我的／星标」切换保留原内容，不再重新请求与清空。
- 关于页仓库地址与开源许可整行可点击打开；通知空状态改为图标化统一空态。


## 10.2.0（2026-11-01）

### 修复

- 仓库列表与搜索结果全部为空：较大返回内容的解析被误当成异步值；网页版写入大文件的校验失败。
- 仓库页路径在切换标签、打开文件后不再重置；标签数量随权限变化导致的跳回已修复。
- 删除仓库与关闭议题按钮按权限显示；加速通道说明与法律声明中的格式符号正常渲染。

### 新增

- 支持 GitHub 账号授权登录（浏览器输入一次性代码），令牌登录保留。

### 改进

- 首次启动引导由六步精简为三步；引导与权限文案整体精简。
- 导航与列表选中项使用主题色，卡片与页面层级更清晰。


## 10.1.0（2026-10-31）

### 修复

- 文件提交改为后台完成：保存后立即返回，结果经通知中心报告；提交回执以服务端响应为准，消除"已成功却报失败"的误报。
- 待同步队列增加重试上限并在运行期间自动重试；移除账号时清理其草稿。

### 改进

- 通知、图片、大响应、下载页与目录过滤的性能收口；对话框、空状态与提示统一遵循全局界面规范。


## 10.0.0（2026-10-31）

### 移除

- 完整移除 AI 助手、设置、网络调用、审计任务与入口；升级时清理本机遗留的 AI 数据。
- 界面语言收敛为简体中文与 English。

### 修复

- 编辑器进入前重新读取完整文件，严格校验 UTF-8，恢复草稿时保留原始版本基线。
- 草稿保存与删除顺序执行；路径特殊字符、删除版本校验与冲突反馈得到修正。

### 改进

- 校正中英文案，统一错误提示、确认操作、对话框动效与界面间距。

## 9.5.0（2026-10-18 · 正式版）

> **主题**：正确性总攻——两轮全域缺陷检索 × 全量修复 × 契约测试固化。

### 修复 · Critical（数据丢失类）
- **空文件被判"远端不存在"** → 空串哨兵区分"空内容"与"无内容"，空文件可正常保存。
- **编辑器"已保存"闩锁** → 保存后的增量编辑不再静默丢失（退出拦截 + 草稿回写以已提交版本为基准）。

### 修复 · Fixed
- AI：结束帧正文截断（Gemini 尾字丢失）/ SSE 尾帧丢失 / 流式读超时挂死 / 非 JSON 体裸逃逸 / 错误只报状态码 → 五项全修。
- 设置：`Infinity`/`NaN` 一处坏值丢全部设置 → 有限性守卫；保存失败横幅双向滞留 → 状态变化必通知；启动初期设置被旧快照覆盖 → 世代号守卫。
- GitHub：改默认分支后全进程用旧值 / 裸写路径丢 force 语义 / 直接写后 30s 读旧值 / 批量提交可清空仓库（base_tree 空即中止）/ 星标状态说谎。
- 生命周期：登录收尾顺序颠倒破坏好会话 → 调序；僵尸账号+令牌残留 → 按 id 精确清理；AI 切号串会话 → 按账号 key 化；切号残留仓库上下文 → 即清。
- 编辑器：强制覆盖"确认 A 顶掉 B" → 覆盖前复核远端；提交成功误报失败 → 保存态先落定；放弃修改与草稿竞态；"远端已删除"误导预览。

### 界面 · UI
- 新建文件"先关框后校验"丢全部输入 → 对话框内实时校验 + 按钮禁用。
- AI 历史会话删除补二次确认（对齐全仓惯例，6 语言）。
- 发送失败回填输入框原文；星标/分支三处挂载防护。

### 质量 · Quality
- 契约回归测试 +4 组（Infinity 回落 / 世代交错 / Gemini 结束帧 / OpenAI 结束帧）。
- 五项静态门禁 0 违规（分层 / UI 令牌 / 性能 / i18n / 版本一致性）。

完整说明见 `release_notes/v9.5.0.md`。

## 9.1.0（2026-10-15 · 正式版）

> **主题**：9.0 后的用户体验/架构收口（间距 Token/通知总线/AI 流式/下载隔离/删死代码）。

### 修复 · Fixed
- 下载管理器单任务崩溃染红整页 → ErrorWidget.builder 隔离
- AI 聊天接上 SSE 真流式（打字机 + 停止按钮）
- 设置页未持久化时全展开（首次进入不再挨个点）
- 27 个 surface 文件裸 SizedBox(8/12/16/24) → OgLSpace token 统一
- AI 页面 9 处裸 EdgeInsets → token 统一
- 下载通知 5 文件 5 套实现 → 1 个 OgLDownloadNotice 统一

### 变更 · Changed
- 删死代码 `lib/domain/sys/`（sys_access + sys_info + sys_platform_io = 1080 行零调用）
- 补 i18n 漏键 `copyFailed`（6 语言）
- 自研网络层 2898 行**保持**（重试/超时/DNS/Mirror/Range 完整）——换 dio/http/chopper 破坏 web 隔离与契约

完整说明见 `release_notes/v9.1.0.md`。

## 9.0.0（2026-10-15 · 正式版）

> **主题**：十轮迭代打磨，达商业级成品。

### 新增 · Added
- 下载管理：重试全部失败 + 撤销移除。
- 统计图表：5K 极客风 + 性能 3.7× + 算法加固。
- 核心域测试约 1974 条断言。

### 修复 · Fixed
- AI 配置 HTTP 端点崩溃 → 即时校验 + 明文提示（**修复前**：直接崩）。
- AI 底层 TLS/密钥错误静默穿透 → 可见（**修复前**：毫无反应）。
- 下载完成卡「下载中」→ 兜底（**修复前**：状态永停）。
- **Web 版自 v7.x 起首次稳定构建**（http 依赖 / isolate_manager / window_manager 平台隔离）。
- 用户故障无日志 → 统一接入日志系统。
- 剪贴板 Web 端静默失效 → 统一封装。

完整说明见 `release_notes/v9.0.0.md`。

## 8.6.0（2026-10-15 · 正式版）

> **主题**：生产日志完整化 · 测试覆盖补齐 · Web 分支稳定。

### 新增 · Added
- 核心域测试 +55 条：AI 协议适配（parseStreamChunk/parseReply/buildChat）、
  下载幂等入队、认证状态机。总量约 1974 条断言。

### 修复 · Fixed
- 用户故障无日志可查（**修复前**：debugPrint 吞错 release 下剥离 → **修复后**：接入统一日志）。
- 3 个 flaky 测试（网络时序/跨午夜墙钟/视口不还原）→ 稳定。
- Web 构建反复失败（平台差异文件被 main 覆盖）→ 明确差异清单、稳定通过。

完整说明见 `release_notes/v8.6.0.md`。

## 8.5.0（2026-10-15 · 正式版）

> **主题**：AI 配置可用性 · 下载管理增强 · Web 分支编译修通 · 统计图表 5K 极客风。

### 新增 · Added

- **下载管理**：一键「重试全部失败」；移除后可「撤销移除」。
- **统计图表**：5K 分辨率极客风，横轴 10 / 纵轴 10 刻度，曲线单调三次平滑，
  渲染性能 3.7×。

### 修复 · Fixed

- AI 配置填 `http://` 端点不再崩溃，改为即时校验收据 + 明文知情提示（**修复前**：直接崩）。
- AI 底层 TLS 握手 / 密钥存储异常不再静默穿透（**修复前**：点了没反应）。
- 下载完成却卡在「下载中」（完整性校验抛错）已兜底（**修复前**：状态永停）。
- **Web 版首次构建成功**：补 `http` 依赖 + `isolate_manager` 覆盖 + `window_manager` 平台隔离
  （**修复前**：Web 分支自 v7.x 起持续失败）。
- 剪贴板残留的静默失效点统一封装（**修复前**：Web 端复制无声失败）。

完整说明见 `release_notes/v8.5.0.md`。

## 8.2.0（2026-10-13 · 正式版）

> **主题**：AI 助手接入 · 主页导航重构 · 设置页两级层级 · 下载中心直达与 32 线程。

### 新增 · Added

- **AI 助手**：多轮对话 + 三协议（OpenAI/Claude/Gemini）+ 工具调用；密钥走安全存储；
  AI 操作永久落盘（审计）；回复纯文本渲染（不用 markdown）。

- **主页导航重构**：底栏 / 导航轨改为「仓库 · 搜索 · AI · 个人 · 设置」五格；
  **设置从「个人」页底的二次点击提升为一级入口**（高频页少点一次）。

- **设置页两级层级**：第一层进入式分类 → 第二层折叠式分组。

- **下载中心直达**：下载入队后 SnackBar 带「查看下载」动作，可一键跳到下载中心。

- **AI 能力位**：新增 `surface.hasAi`，界面按「是否已启用 AI」决定入口是否出现，
  不再进页面才发现是空壳。

### 变更 · Changed

- **下载并发档位**：1 / 2 / 4 / 8 → 增加 **16 / 32**（分片数仍受文件大小约束，
  小文件自动回退单连接）。

- 通知中心标题显示**未读计数**（`通知 (N)`）。

- **协议 / 法律 / 隐私文本 UTF-8 字符化**：正文以 `§` 编号、`·` 引条目、`※` 起声明、
  `───` 作分隔呈现，**去除 markdown 观感**；六语言（zh / zh-TW / en / de / fr / ru）
  结构与编号一致；渲染统一走纯文本组件。

### 修复 · Fixed

#### AI 配置 HTTP 端点崩溃
- 修复前：在 AI 设置里填以 `http://` 开头的端点，应用弹未捕获异常并崩溃。
- 修复后：HTTP 与 HTTPS 端点都能填、能保存；协议差异只以提示告知，不再闪退。

#### 下载文件不进 ogl 目录
- 修复前：授权「使用 ogl 目录」之后，完成的下载仍然只在应用私有目录里，
  在 ogl 目录看不到任何文件，像"授权没生效"。
- 修复后：落盘位置跟随存储裁决——公共目录档**直接写进用户可见的 ogl 目录**，
  下完即可见；授权前的下载保持原位置不变。

#### 同一附件第二次下载失败
- 修复前：同一条附件「下载 → 移除 → 再下载」，第二次没有反应，也不进下载中心。
- 修复后：重新入队前先清理库内旧任务记录，第二次、第三次下载都能正常开始。

#### 悬浮按钮遮住列表内容
- 修复前：主页 / 仓库页的悬浮按钮压住列表最后一行，要手动多滚一下才看全。
- 修复后：下滑时按钮**自动收边**（只露约 1/4），轻点即弹回，上滑自动展开；
  距底部半屏内也会主动让位。

#### 剪贴板在部分场景静默失效
- 修复前：外链打开失败时的"复制链接"兜底、下载管理里的"复制路径"、关于页的
  "复制"等十余处各自直接调平台剪贴板；Web 端无用户手势时会静默失败且**不提示**。
- 修复后：全部走统一封装 `ogLCopyText`（Web 端走浏览器剪贴板 API 并降级提示），
  失败不再无声无息。

#### 提示条样式与语气不统一
- 修复前：各页面自己拼 SnackBar——定位（悬浮/贴底）、配色、成功与失败看起来一样。
- 修复后：全部收敛到 `OgLNotifier`（success / info / warning 三种语气），
  样式只有一处定义，失败用 error 配色。

#### 通知横幅停留过短 / 下载横幅不收回
- 修复前：下载入队横幅一闪而过，来不及点到「查看下载」。
- 修复后：带动作的横幅停留 **8 秒**，留出操作时间。

#### 保存失败提示被埋在页面中部
- 修复前：设置保存失败的红条出现在分组列表中段，滚动时容易错过。
- 修复后：红条**紧贴标题栏下方**（`AnimatedSize` 平滑展开），与内容视觉断开。

#### 设置页两级留白 / 行密度不一致
- 修复前：进入分区页后卡片比主页宽一圈；两层行的箭头大小与内边距都不同，
  像两个应用。
- 修复后：两层统一边距与行高，箭头尺寸一致；图标风格统一为 outlined。

#### 设置页折叠组进入即收起
- 修复前：进入分区页先看到一张收起的卡，还要再点一次才能见内容。
- 修复后：分区页**进入即展开**，直接看到全部条目。

#### 部分文字不随系统字号缩放
- 修复前：启动拒绝页标题等硬编码字号，用户把系统字号调大后纹丝不动。
- 修复后：改用主题文字样式（TextTheme），跟随系统缩放。

### 其它

- **CI 新增格式护栏**：`dart format --set-exit-if-changed lib test` 与静态分析同跑，
  防止大面积空白漂移混进评审。
- 新增 `test/surface/notifier_test.dart`、`test/surface/settings_collapse_test.dart`。
- `docs/fonts.md`：说明当前**无自定义字体、无需 CDN 加速**，并保留将来接入
  Noto Sans CJK / JetBrains Mono 的镜像方案。
- `docs/5layer-audit-todo.md`：五层架构 + 兼容性 + 错误捕获的审计待办清单。

完整说明见 `release_notes/v8.2.0.md`。

## 8.0.0（2026-10-12 · 正式版）

> **主题**：下载 / DNS 治本 · 设置页重做 · 悬浮元素让路 · 动画泄漏治理与分级预加载。

### 修复 · Fixed
- **下载**：分片不可用时回退单连接（此前小文件必然"下载失败"）；分片响应校验 `Content-Range`；
  分片成品按显式 `path` 读回；暂停 / 重试后进度与失败原因归零；dispose 后回调不再改状态。
- **DNS**：「DoH 优先」此前是死代码（从未接到解析链）——现真正生效；换服务商后缓存作废；
  非法地址入口规格化；AAAA 补零；缓存淘汰语义与注释对齐；自检可见"已回退系统解析"。
- **设置**：`kOgLSettingsRowPadding` 类型写成 `EdgeInsets` 却赋值 `EdgeInsetsDirectional`（9 条编译错误、整包构建失败）——已修正。
- **动画**：`OgLReveal` 整个类没有 `dispose()`（错峰闭包拖着已卸载 State）；
  每个路由每帧泄漏 2 个 `CurvedAnimation`（死监听者永不摘除）——均已修复，观感零变化。

### 新增 · Added
- **分级动画预加载**：按动效档位（0 不预加载 / 1 仅当前页 / 2 全屏为主且额度最大 /
  3 当前 + 下一子层级），有数量与内存上限、空闲调度、可取消。
- **悬浮元素滚动感知**（`ScrollAwareAction`）：下滑收边只露 1/4、点击弹出、上滑自动弹回、
  近底部半屏收起；覆盖首页 / 仓库页 4 个标签页 / 发布页共 7 处。

### 变更 · Changed
- **设置页重新设计**：5 个可折叠分组 + 5 种统一行型 + 收起时当前值摘要 + 危险区视觉隔离；
  色板与分段按钮收进选择弹窗。功能一项未少（逐键对照）。

完整说明见 `release_notes/v8.0.0.md`。

## 7.4.0（2026-10-11 · 正式版）

> **主题**：仓库文件操作接入文件操作服务 + 遗留缺陷修复批。

### 修复 · Fixed
- **仓库页文件操作接入 `RepoFileService`**：新建 / 删除 / 重命名与目录递归删除改调服务 —— 路径经服务规则校验、单文件写入带**文件级基线**（create 不覆盖、delete 不删错版本）；目录删除由服务自动分批（≤200/批、基线链式推进），页面级 200 文件硬上限移除；整体成败以 `result.ok` 判定，失败按 `result.items` 逐项提示（同一文案只报一次）。
- **目录删除 / 重命名增加进行中进度**：服务的 `onProgress` 回调更新代码标签顶部状态行（阶段 + 已处理 / 总数），进行中不再整页转圈、把内容藏起来。
- **写后失效只读缓存**：`RepoFileService` 每个写操作在条目真正落定后调用 `GhApi.invalidateReadCache()`，随后的读取回源（失效失败不改变「写入已成功」的事实，只记诊断）。
- 设置层语言白名单与展示层对齐：`languageCodes` 由 15 种收敛为 6 种（简中 / 繁中 / 英 / 德 / 法 / 俄），注释同步说明与 `OgLI18n.locales`、`assets/i18n/` 目录、pubspec 声明三处一致。
- 删除文件预览枚举中的死值 `OgLPreviewKind.text`：文本文件仍判定为 `unknown`（既有行为由测试锁定），`file_preview_page` 的对应分支一并删除。
- 删除文件图标里不可达的 `readme.md` / `changelog.md` 分支（`md` 扩展名在扩展名分支已先返回）。
- 加速地址校验补主机名检查：`https://`（无主机）不再放行 —— 它会把「加速已开」伪装成直连（新增键 `accelUrlHost`，6 语言）。
- 下载文件名净化：Windows 保留名改按**第一个点之前**的部分判定，`aux.tar.gz` 等多扩展名不再绕过（补测试用例）。
- 登录令牌格式提示补 `ghs_` / `ghr_` 前缀（6 语言）：提示与实际接受的 6 种前缀一致。
- Gist 详情：`raw` 回退拉全文失败时把「可能被截断」如实带进 `_GistFile.truncated`，卡片标注（新增键 `truncatedWarning`，6 语言），不再把残缺内容当完整展示。
- 通知中心：相同的 `title + detail` **先查去重再落盘**，重复条目不再写入磁盘日志。
- `OgLNoticeDelivery` 注明接线状态：当前调用点均走默认 `auto`，参数尚未接线（逻辑未变）。
- 关于页依赖许可清单补 `flutter_svg` / `window_manager` / `saf_util` / `saf_stream` / `flutter_local_notifications` / `yaml` 六项，顺序声明改为与 `pubspec.yaml` 的 `dependencies` 逐项一致。
- 登录页清理：删除数字进度的死注释、`finally` 中冗余的未挂载分支；`_openOnboarding` 改用已取得的 `navigator`。
- 动效注释与实现对齐：起始缩放「仅拉满档 < 1」改为「标准档起 < 1：0.99 → 0.975」。

### 变更 · Changed
- 版本号：`pubspec.yaml` 7.3.1+70310 → **7.4.0+70400**；`kOgLAppVersion` 同步升至 7.4.0。

## 7.3.1（2026-10-11 · 正式版）

> **主题**：界面细节修复批 —— 弹层闭场动效 / 表单返回保护 / 动效与无障碍覆盖 / 多语言文案。

### 修复 · Fixed
- 底部弹层（`ogLShowSheet`）的闭场动画不再被掐断：不再自建动画控制器（关闭同帧释放会取消出场动画），改用 `sheetAnimationStyle` 按档位给时长。
- 新建发布 / 仓库 / 议题 / Gist / 工作流参数与仓库设置六个表单：输入后返回键即时走「放弃确认」，不再把已输入的内容当作「未修改」直接放行。
- 代码编辑器恢复草稿不再覆盖用户已输入的内容（异步读取期间已开始编辑时丢弃旧草稿）。
- 关于页赞助入口打不开浏览器时：先复制仓库链接，再提示「已复制」（此前只提示、不复制）。
- 设置页 9 处 + 关于页 2 处散装 `showSnackBar` 收敛到 `OgLNotifier`；「取消文件夹授权」改告警语气、「下载并发数」改成功语气。

### 变更 · Changed
- 设置页日志区改为可折叠（`ExpansionTile`，默认收起）；账户行、日志空态 / 正文补 `AnimatedSize` 过渡，加速通道增删沿用外层 `AnimatedSize`。
- 无障碍：设置页分组标题补 `Semantics(header: true)`；滑块行加 `MergeSemantics`；色板与加速通道声明 `inMutuallyExclusiveGroup`。
- 动效档位注释与实现对齐（标准档含 0.99 轻微缩放）；「减少动效」说明更正为「手动强制 / 档位静默」。
- 多语言：冲突提示 8 键补 zh_TW / de / fr / ru；`onboardingLicenseHighlights` 补 de / fr / ru；6 语言清除指向已删内置通道的表述；德文（`Protokolldatei` / `Projektinformationen`）与俄文（登录 / 公开 / 文件访问）拼写修正。
- `kOgLAppVersion` 与 pubspec 同步升至 7.3.1。

## 7.3.0（2026-10-10 · 正式版）

> **主题**：新增文件操作服务（移动 / 复制 / 批量）+ 传输层健全 + 界面与交互修复。

### 新增 · Added
- **文件操作服务**（`RepoFileService`）：统一 create / delete / rename(=move) / copy / batchDelete / batchMove / batchCopy；支持文本与二进制（Blobs API / sha 引用，不限 1 MB）；目录操作递归展开；>200 文件自动分批 + 基线链式推进 + 进度回调 + 取消；目标已存在拒绝覆盖。
- **下载错误分类**（`IxDownloadError`）：网络 / 磁盘 / 校验 / 取消 / 不支持 / 需认证——取代裸字符串。
- 下载任务幂等入队；clearFinished 补清泄漏辅助表；completed 双入口去重。
- 文件写操作（删除/批量/重命名）增加进行中状态反馈。

### 变更 · Changed
- `net_transport.dart` 默认可重试方法移除 PUT / DELETE（非幂等操作）。
- `types.dart` 的 9 条 export 路径修正（此前解析到仓库外）。
- `IxPresign` 补传令牌（此前漏传导致签名族加速静默失效）。
- 法律文案清除指向已删内置通道的表述（6 语言）。
- `kOgLAppVersion` 对齐 pubspec 版本号。
- 冲突错误文案改为用户可读（不再显示枚举名）。
- 严重告警弹窗不可被误关。

### 修复 · Fixed
- 文件预览页重试成功后不再卡在错误页。
- 工作流表单快速切换不再错配参数。
- 下载管理页控制器释放后不再触发通知。
- 返回键快速连按不再穿透多层。
- `atHome` 判定收窄：引导/登录阶段不再触发「再按一次退出」。
- 重命名不再使用缓存旧内容覆盖新路径。
- 新建文件增加防重复写入保护。

## 7.2.2（2026-10-09 · 正式版）

> **主题**：修复一轮界面与交互审查发现的问题。

### 修复 · Fixed
- 打开含代码文件的 Gist 详情页会触发布局断言（编辑器组件在无界高度的列表里）；
  现为每个文件给定确定高度。
- 代码编辑器内打字时，键盘会遮住编辑区底部（自绘输入未纳入键盘避让判定）。
- 首页与仓库页的「下拉刷新 / 加载更多 / 切换筛选」存在竞态：快速操作会丢失第一页、
  重复条目或显示与筛选不符的数据。相关列表改为排队刷新或丢弃过期响应。
- 代码编辑器退出时无条件回写草稿：「保存成功」或「放弃修改」后草稿仍会残留，
  与操作语义相反。现在这两种情况不再回写，「放弃」会真正删除草稿。
- 文件预览页加载失败后，「重试」成功仍显示错误页（错误状态未复位）。
- 手动触发工作流时快速切换目标，表单参数可能与所选工作流不符（请求无序）。
- 搜索与仓库页在控制器释放后仍可能收到通知（debug 下触发断言）。
- 新建 Gist / 议题 / 仓库 / 发布 / 工作流参数 / 仓库设置等表单，
  返回时不再静默丢弃已输入内容（与代码编辑器一致的「放弃确认」）。
- 删除仓库后，首页与搜索结果不再保留已删除的仓库。
- 授予「所有文件访问」权限后，提示文案误显示为 DNS 相关（文案串用）。
- 二进制 / 图片文件可经「打开方式 → 编辑器」进入并保存乱码内容覆盖原文件；
  现按文件类型禁用该入口。
- 设置页账户行在页面重建时反复闪「读取中」（Future 在 build 中创建）。
- 法律文本页快速切换语言时，正文可能与所选语言不一致。
- 布局与动效：加速范围开关组与标题错位、条件内容无过渡、弹窗与折叠动画未接动效档位、
  协议弹窗勾选框位置、错误卡片边距、若干对齐与触控目标过小、
  两处缺失的无障碍语义、关于页硬编码颜色、字号滑块整页重建等。

## 7.2.1（2026-10-09 · 正式版）

> **主题**：调整平台架构兼容性。

### 变更 · Changed
- **Web 与原生拆分为两个独立系统**：本分支为原生版，只构建 Android / Windows / Linux；
  Web 在独立分支维护，产物发布到该分支的 `app/<版本数字>/`，不产生 GitHub Release。

本项目各版本的变更记录，新版本在前。

## 7.0.0（2026-10-08 · 正式版）

> **主题**：新增 **Web 版**（浏览器），并把它作为正式平台之一。
> 桌面与移动端的代码通过条件导入收敛平台差异，Web 侧另有一套实现。
> 同时新增「按版本发布到 `app/`」的部署结构。

### 新增 · Added
- **Web 版（PWA）**：可在浏览器中使用，并可「添加到桌面 / 主屏幕」作为独立窗口打开。
  - 入口：`app/index.html` 用 iframe 包裹**当前版本**，地址长期不变；
    各版本产物放在 `app/v<版本号去点>/`（如 `v700`），`app/versions.json` 为清单。
  - `web/index.html` 手写入口页，含 PWA 清单与 `apple-*` 标签。
  - 图标与三端同源：由 `assets/icon/ogl_icon.svg` 光栅化生成。
- **「添加到桌面」提示**：Chromium（含 macOS）走标准安装流程，每次打开提示一次；
  **iOS Safari 不支持 `beforeinstallprompt`**（平台限制），因此 iOS 上给出
  「共享 → 添加到主屏幕」的引导。已安装（standalone）时不再提示。
  可在 设置 → Web 版 关闭该提示。
- **Web 首次打开对话框**：提示可配置加速服务，并写明「不配置也能正常使用，
  只是下载走直连」，入口指向 设置 → 网络 → 加速。
- **`tool/web_publish.py`**：把构建产物按版本发布到 `app/`，并重写入口页与清单。

### 变更 · Changed
- **平台差异改用条件导入收敛**：此前 18 个文件直接 `import 'dart:io'`，
  浏览器里没有该库。现改为
  `import 'x_io.dart' if (dart.library.js_interop) 'x_web.dart';`，
  能用 `kIsWeb` + `defaultTargetPlatform` 解决的一律不再引入 `dart:io`。
- 新增依赖 `http: ^1.2.2`（自带浏览器实现，供 Web 传输层使用）。
- `web.yml` 在 `main` 与 `web` 两条分支上构建 Web；其成败**不阻塞**五平台发布。

### Web 侧的平台实现（与桌面行为不同的部分，均如实标注）
- **磁盘**：浏览器没有文件系统。键值存储走 `localStorage`，文件类存储为**会话内有效**
  的内存表；`SecureDiskVault`（令牌保险库）在 Web 上**仅内存持有**，刷新需重新登录 ——
  这是为了避免把长期令牌明文留在 `localStorage`。
- **网络**：传输层改用 `BrowserClient`。**自定义 DNS 与 DoH 在 Web 上不可用**
  （浏览器不提供裸 socket，也无法把解析结果回灌给连接），设置页会如实显示这一点。
- **网络自检**：Web 上为「有限自检」，只测 HTTP 可达性，不含 DNS / TCP / TLS 探测。
- **下载**：`background_downloader` 没有 Web 实现，因此 Web 上的下载**交给浏览器**。
  由此暂停、续传、多连接分片、进度、文件大小、保存路径、成品 sha256 校验均**不可用**，
  界面与日志如实标注，不做假动作（例如「暂停」不会被伪装成已暂停）。
- **带 `Authorization` 头的下载在 Web 上会明确失败**（浏览器不允许页面设置跨域鉴权头），
  原因是能否成功取决于目标站点是否允许跨域，这里不猜。
- **预签名（第一跳 302 解析）在 Web 上不可用**：`fetch` 读不到跨域重定向的 `Location`。
  实现如实返回「解不出签名」，**不会**改成跟随重定向（那会绕过「令牌只用于第一跳」的设计）。
- **日志不落盘**：Web 上 `OgLLogFile.isEnabled == false`，保留浏览器控制台输出。

### 修复 · Fixed（沿用 v6.5.0 的一轮审查结论）
- 见 v6.5.0 小节：分页缓存丢 `Link` 头、SAF 二次下载不导出、探测期任务复活、
  完整性校验失败不删坏文件、SSRF 归一化、19 处文案取错语言分片等。

### 已知限制 · Known limitations
- Web 上不提供：自定义 DNS / DoH、多连接分片、后台下载与续传、下载进度与校验、
  导出到 SAF、TLS / DNS 级网络自检。
- iOS 只能按引导手动「添加到主屏幕」（Safari 不提供安装接口）。
- **`docs/ARCHITECTURE.md` 等 5 份被注释引用的文档仍不存在**（已逐处标注「以源码为准」）。
- **Linux 裸放安装包 3 / 6**：rpm（arm64）缺平台定义；AppImage 的 `ARCH`
  环境变量未被接受。三种包在 zip / 7z 里都齐全。
- macOS / iOS 原生应用自 v5.6.0 起弃用（Web 版在 iOS 浏览器上可用，但不是原生应用）。

## 6.5.0（2026-10-08 · 正式版）

> **主题**：修复一轮全量代码审查发现的问题。
> 审查用 4 个子代理并行覆盖加速链路、平台与底座、展示层、领域层与工具，
> 结论逐条经人工复核（`docs/NETWORK.md` 与 `release_notes/` 的措辞同期校准）。

### 修复 · Fixed（用户可感知）

- **README 仓库内图片在私有仓库必然 404**：`Image.network` 没有 headers 参数，
  无法携带令牌，而私有 raw 匿名访问返回 404。此前「私有 + 已知情接受」会
  走到该分支；现在私有仓库一律回退到 API 取字节（那条带令牌）。
- **仓库内图片跨仓库/分支串图**：`ReadmeView` 的字节缓存只以仓库内相对路径为键，
  `assets/logo.png` 这类同名文件在两个仓库间会命中同一份缓存。键改为
  `仓库@分支:路径`。
- **分页列表在缓存窗口内只显示第一页**：缓存命中时只回填响应体、`headers` 为空，
  而翻页依赖 `Link` 头。现在缓存条目连同 `link` 一起存储并在命中时回填。
- **同一文件第二次下载不再导出到 SAF**：导出去重表只在失败路径移除 id，
  成功导出后 id 常驻；而 taskId 由 url + 文件名派生，重复下载会命中同一条目。
- **自定义 DNS / DoH 开关对真实请求不生效**：`connectionFactory` 只在传输层
  构造时安装一次，而 DNS 模式的写入发生在模块注册之后。现在每次发送前按当前
  策略校正（模式变化才重装；切回系统 DNS 时把 factory 摘掉）。
- **登录页切换账号不清缓存**：只清仓库缓存的路径会留下 DNS 缓存与页面分页快照，
  多账号下是「用 B 账号看到 A 账号内容」的来源。现与「我的」页一致，清全部缓存
  （含页面级快照）。
- **版本常量 `kOgLAppVersion` 停在 `6.0.0`**，与 `pubspec.yaml` 相差三个小版本。
  该常量会写入日志与内核报告。已对齐。

### 修复 · Fixed（下载器与网络）

- **分片任务在探测期间被移除后会「复活」**：`_runRanged` 在 `await probe` 之后
  无条件写回快照。现在探测返回后先确认任务仍在，否则直接退出（也不会再落盘）。
- **任务表清理不完整**：`remove()` 与 `clearFinished()` 漏清 `_urlCandidates`、
  `_rangeConnections`、`_lastSample`、`_expectedSha256`、`_exportedToSaf`，
  造成会话级累积。现统一收口。
- **`dispose()` 不取消进行中的分片下载**：分片任务是 fire-and-forget，管理器
  回收后引擎仍在下载并调用已释放的通知器。现取消全部令牌并加 `_disposed` 守卫。
- **`ix_presign` 在 200 直链分支先 `drain()` 再注释说明「不能 drain」**：
  每个直链下载都会多跑一遍全量流量。已移除该 `drain`。
- **`isForbiddenHost` 存在绕过形式**：只识别点分十进制与 `fe80:` 前缀。
  现在先做归一化（整数形式的 IPv4、IPv4-mapped IPv6、去掉方括号与尾点），
  IPv6 段判断改为按位（`fc00::/7`、`fe80::/10`），并支持 `127.1` 这类缩写。
- **分片合并失败会留下半成品文件**：`finally` 只删分片，不删 `target`。
  现按契约在未成功合并时删除目标文件。
- **`abs()` 未拒绝绝对路径与空串**（注释称会拒绝）：`/etc/passwd` 会被静默
  剥掉前导斜杠塞进根目录。现显式拒绝。

### 修复 · Fixed（界面文案）

- **19 个界面文案取自错误的语言分片，显示为裸键名**：
  设置页 13 处、仓库页 2 处、关于页 4 处。取法已改到键实际所在的分片。
- **`previewSvg` / `previewUnknown` 两个键在 6 种语言里都不存在**（「打开方式」
  弹窗的 SVG 与未知类型条目显示裸键）。已补齐。
- 三处**硬编码中文**改为 i18n：Gist 详情页的「公开 / N 个文件」、议题列表的
  「N 条评论」、评论作者缺失时的「未知用户」（后者复用已有的 `common.unknown`）。

### 变更 · Changed（门禁与文档）

- **`i18n_scan.py` 的分类规则收紧**：`LOG_CONTEXT` 原含 `log\w*(`，
  该模式会命中 `AlertDialog(`、`showDialog(`、`catalog(` 与 `login(`，
  使对话框附近的用户可见文案被计为开发者日志。现改为只列精确的日志入口。
- `docs/NETWORK.md` 更正与代码不符的表述（原写传输层有「主机冷却 / DoH 回落」，
  实际不存在），并补上「加速适用范围」与 web 端 CORS 实测表。
- `docs/README.md` 补入 `NETWORK.md` 索引；文中路径改为可点击链接。
- 多处注释更正为与实现一致：`platform.dart` 的平台分派范围、
  `download_proxy.dart` / `readme_view.dart` / `file_preview_page.dart` 的
  私有仓库口径、`net_bridge.dart` 的模块描述、`ix_task.dart` 的 `auto` 语义、
  日志文件名格式、诊断中的并发数文案。
- 删除无引用的 `IoBootFileSystem`；对仅测试使用的 `ScriptedTransport` 与
  无调用方的 `DiskPaths` 加注说明。

### 已知限制 · Known limitations

- `docs/ARCHITECTURE.md`、`BOOT.md`、`CONSISTENCY.md`、`DURABILITY.md`、
  `NAMING.md` 被代码注释引用，但仓库中并不存在；引用未清理。
- **Action 运行日志不走加速**（直接请求 `api.github.com`），加速适用范围没有它。
- **web 端**：私有仓库的 raw 与「私有 + 加速」均不可用（浏览器预检会拦截
  `Authorization`，而 Release 附件的签名地址不带 CORS 头）。
- **Linux 裸放安装包 3 / 6**：rpm（arm64）缺平台定义；AppImage 的 `ARCH`
  环境变量未被接受。三种包在 zip / 7z 里都齐全。
- macOS / iOS 自 v5.6.0 起弃用。

## 6.4.3（未单独发布 · 内容并入 v6.5.0 / never shipped separately）

> **主题**：**删掉内置代理，只留自定义通道**；同时去掉一切静默降级。
>
> 这个项目的定位是本地工具：不收集数据、令牌不出设备。而「内置加速通道」
> 是一台由项目维护的代理服务器 —— 无论协议怎么写，它都在信任链上：
> 它知道你请求了什么文件，也能在签名地址的有效期内自行取走文件。
> 这与上面的定位冲突，因此移除。

### 新增 · Added
- **加速适用范围可逐项开关**（设置 → 网络 → 加速）：前缀式代理开放的端点有限，
  有的能转发 Release 附件却转发不了仓库内图片，"哪些资源加速"写死必然有人用不了。
  现在由用户指定，**只有 4 类**（清单来自代码，不凭印象添端点）：

  | 适用范围 | 资源 | 代码位置 |
  | --- | --- | --- |
  | Release 附件 | `release_detail_page.dart` | 签名族 |
  | Action 构建产物 | `action_run_page.dart` | 签名族 |
  | 仓库文件（下载与预览） | `surface_bridge.planRepoFileDownload`、`file_preview_page.dart` | raw 族 |
  | README 仓库内图片 | `repo_page.dart` | raw 族 |

  默认全开（与历史行为一致），可逐项关闭；全关也合法（等于不加速）。
  **Action 运行日志不走加速**，因此没有对应开关。
  各调用点只声明"我是哪一类"，是否加速统一由 `OgLSettings.accelPrefixesFor` 判定，
  避免同一资源出现两处不同结论。

### 移除 · Removed
- **内置加速通道**（`proxy.344977.xyz`）：通道列表不再包含任何内置项，
  `kOgLAccelBuiltinChannel` / `kOgLAccelBuiltinId` / `kOgLAccelBuiltinBaseUrls`
  一并删除。**要加速需自行添加通道地址**；不添加就一直走直连。
- **内置网络镜像**（`defaultMirrorChannels` 里的 ghproxy.net 换主机规则）：
  它们是"我们替你选的第三方代理"，同样予以清空。镜像机制本身保留但**当前不生效**。
- **降级回退**：`ogLAccelCandidates` 现在**至多返回一项** —— 加速就是
  `前缀 + 原址`，不加速就是原址，**不再垫一个直连候选**。
  此后不会出现「界面显示在加速、实际走的直连」这种谁也说不清的状态；
  失败就如实报错。
- 多前缀「优先级链」（前一个失败换下一个）随之删除：一个通道就是一个前缀。

### 变更 · Changed
- **协议升版 v3 → v4（需重新同意）**：`accelThirdPartyBody` 重写 ——
  删去「本应用提供/维护通道」的表述，明确「本应用不预置任何通道，也不提供
  代理服务」，并把「失败不静默回落直连」写进正文。
  内置通道专属的协议文本（`accelBuiltinBody` 等）与相关界面文案一并删除。
- 设置页：无通道时显示明确空态（本应用不提供通道，要加速需自备），
  删掉通道不再"回落"到别的通道，而是清空选中（那等于替你换了个代理）。
- `README` / `docs/USAGE.md` / `docs/NETWORK.md` 同步订正；
  `NETWORK.md` 补入 **web 端 CORS 实测表**（哪些路在浏览器上走得通）。

### 修复 · Fixed
- 设置页「添加自定义通道」的副标题此前是**硬编码中文**，未走 i18n；
  6 语言补齐 `accelAddHint`。
- `i18n_scan.py` 的失效豁免（`accel.dart` 的内置通道展示名）已清除，
  并记录其 UI/日志分类跨度过宽的已知盲区。

## 6.4.2（2026-10-07 · 正式版）

> **主题**：图标改由 `assets/icon` 统一生成，并修复两个自 v5.6.0 起存在的缺陷。
>
> 起因是「更新图标为 assets/icon 的，全平台自动适配」。查管线时发现：
> 声明与实际不一致。一个是**从来没跟过源图**，一个是**整张图是空的**。

### 修复 · Fixed
- **Windows 的 ICO 与 Linux 的 PNG 自 v5.6.0 起一直是空白图标**：
  `desktop_icon.render_rgba` 解析出的图层里存的是 `url(#bodyGrad)` 这样的引用串，
  而渐变表的键是 `bodyGrad`，查表写成 `grads.get(layer["fill"].strip())` ——
  **永远查不到**，于是每个图层都被 `continue` 跳过，输出是一张**全透明**的图。
  症状不是报错，而是一个看不见的图标；构建全程"成功"。
  - 修法：新增 `_resolve_paint()` 正确解析 `url(#id)` 引用，并顺带支持
    `#RRGGBB` 纯色（用同色双停靠点表示），避免源 SVG 换写法又静默变空。
  - **加守卫**：渲染结果若全透明则**直接抛错**，不允许再交出空白图。
- **Android 图标从来没有跟过源图**：`inject_platform_spec.py` 里是一段
  **硬编码的矢量前景**（盾牌 + 蓝色三角），与 `assets/icon/ogl_icon.svg`
  （深色多边形 + 金色双眼）不一致 —— 此前所称的「唯一事实来源」与实际不符。
  注释还指向一个早已删除的脚本。
  - 修法：删掉硬编码常量，新增 `tool/svg_vector.py` 把源 SVG **转成
    VectorDrawable**，Android 改为真实转换。
- **自适应图标纵向偏移 3%**：矢量居中只按 X 算了横向平移，Y 直接套用了同一个
  值。源图重心是 (256, 272)，于是图形在安全区里整体下移约 3%。已改为 X/Y 分别计算。

### 变更 · Changed
- **图标全平台统一从同一份 SVG 派生**（`assets/icon/ogl_icon.svg` 是唯一来源）：
  - **Android**：矢量 `VectorDrawable`（自适应前景收在安全区内 + 传统图标矢量
    放 `mipmap-anydpi/`），不再有手写 XML；
  - **Windows**：256 ICO；**Linux**：2048 PNG 母版（两者共用同一套光栅器）。
- 传统启动图标放在 `mipmap-anydpi/`：`anydpi` 的优先级高于具体密度，因此会
  盖过 `flutter create` 生成的五套模板 PNG —— 无需删除那些文件，也不会在
  API < 26 的设备上残留 Flutter 默认图标。
- `desktop_icon._parse_svg` 更名公开为 `parse_svg`：Android 的矢量转换也用它，
  两个平台必须从同一份解析结果出发，否则"同一个图标"会各处一个样。

### 新增 · Added
- `tool/svg_vector.py`：SVG → Android VectorDrawable（`polygon` + `linearGradient`，
  纯标准库；渐变按 SVG 的 `objectBoundingBox` 语义换算成 Android 的绝对坐标）。
- 注入器自检新增第 ⑬ 节「图标管线」，13 项断言：桌面渲染非空白且占比合理、
  全透明必须报错、矢量含真实几何与渐变、安全区生效、五个 Android 图标文件
  均写出、前景确实是源图转换（而非旧硬编码盾牌）。

## 6.4.1（2026-10-07 · 正式版）

> **主题**：私有仓库也可以加速了 —— 但必须先过一道**知情警告**。
>
> 上一版把私有仓库的 raw 一律排除在加速之外，理由是「raw 没有签名机制，
> 交给代理等于送令牌」。这个理由成立，但用户可能愿意承担这个风险换速度。
> 所以改为**把选择权还给用户**，并且让这个选择真的被看见。

### 新增 · Added
- **私有仓库加速的知情开关**（`accelPrivateRepoAccepted`，默认 `false`）：
  - 位于**设置 → 网络 → 加速通道**，与总开关同页；
  - **开启方向**必须先过警告弹窗，弹窗**强制展示 3 秒**后才可操作，按钮上
    显示剩余秒数（防手滑连点 —— 这是「令牌离开设备」的唯一一道闸门，
    滑过去就等于没有）；
  - **关闭方向不弹窗**，且语义是「不再询问**且**不再加速」，退回 API 直取。
    不留「别再问我、但照旧送令牌」这种选项 —— 那等于把一次性知情同意
    悄悄变成永久授权。
  - 弹窗文案讲清三件实测事实：私有 raw 匿名 404、必须带令牌；
    内置通道会**原样转发** Authorization 头给 GitHub（带令牌 200 / 不带 404）；
    令牌进入第三方服务器后其留存与用途不在本项目控制范围内。
- **`docs/NETWORK.md`**：全仓库网络连接清单。出口主机 × 资源类型 × 取法 ×
  公私差异 × 复现命令。文档里点到的每个符号都已逐条核验存在。

### 变更 · Changed
- `ogLAccelCandidates` 新增 `privateAccelAccepted`：私有 + raw 族只在用户
  知情接受后才加速；公开仓库不受影响。
- 私有 + 加速时**必须带令牌**：raw 匿名 404，代理没有令牌同样取不到。
  旧判据 `proxied || !repoPrivate` 在「私有 + 已接受」时给出空头，必然 404。
- 同步三处仍按「私有永不加速」写的旧判定：`SurfaceBridge.repoFileAccelerated`、
  预览页大文件面板的弹窗条件与提示文案条件。

### 修复 · Fixed
- 补回 `ogLAccelCandidates` 在上一笔提交中被误删的 `repoPrivate` 参数
  （改签名时替换掉了，函数体却仍在引用它）—— 曾导致 9 条构建腿与质量门全红。

## 6.4.0（2026-10-07 · 正式版）

> **主题**：把界面语言从 15 种收到 6 种 —— 保留全部键均有实际译文的那 6 种。
>
> 这不是一次功能更新。上一版埋着的隐患是：15 种语言里有 12 种的法律类正文
> 实际是**英文占位**（键在、目录在、值与英文一模一样）。用户切到自己的语言，
> 看到的仍是看不懂的法律说明。

### 新增 · Added
- **语言清单三处一致性成为 CI 门禁**：`OgLI18n.locales`（Dart 运行时清单）、
  `assets/i18n/` 下的目录、`pubspec.yaml` 的 `assets` 声明，三者必须逐项一致。
  `tool/i18n_scan.py --check` 新增该项检查（实测：故意加一个不存在的语言目录
   → 退出码 1）。
  这是本版在根因层面的防护：两边不同步会分别造成两种**方向相反**的故障 ——
  pubspec 多声明 → 构建期资源缺失直接失败；pubspec 少声明 → 构建通过、
  运行时该语言全是裸键名。后者尤其难查。

### 变更 · Changed
- **界面语言由 15 种收敛为 6 种**：`zh`（源）/ `zh_TW` / `en` / `de` / `fr` / `ru`。
  移除 `ja` `ko` `es` `pt` `ar` `hi` `th` `vi` `id` 九个语言目录，并同步
  `OgLI18n.locales`、`pubspec.yaml`、`README.md`、`docs/USAGE.md`、`docs/I18N.md`。
  **加回某个语种的前提是全部键都是真译文**，而不是把英文复制一遍。
- **仓库页选项卡按语种分别处理**（此前各语言混杂、口径不一）：
  - `zh` / `zh_TW`：`Code` / `Issues` / `Pull requests` / `Actions` 保留英文，
    其余（分支 / 提交 / 设置）照常用中文。
  - `de` / `fr` / `ru`：全部译为各自语言的对应词（如 `ru` 的 Issues → `Задачи`、
    `Releases` → `Релизы`）。此前这些语言里混着英文残留 —— 例如 `fr` 的
    `pulls` 仍是 `Pull Requests`、`releases` 仍是 `Releases`。
  - 测试 `test/surface/i18n_test.dart` 相应更新：语种数 15 → 6，并保留
    「中文语境下 GitHub 术语必须保持英文」这条断言。
- **繁体中文修正少量沿用大陆用法的词**：`Gist 片段` → `Gist 程式碼片段`、
  `我的加速` → `我的加速節點`（用词差异，非字形转换）。

### 修复 · Fixed
- **`OgLProjectInfo.licenseUrl` 仍指向 AGPL-3.0**：v6.3.0 换了许可，标识
  （`licenseId`）与名称（`licenseName`）都改了，**地址漏改**，还指向
  `www.gnu.org/licenses/agpl-3.0.html`。该常量目前无引用（死常量），但一旦将来
  有人用它生成「查看许可」链接，就会把用户送到一份**与实际许可无关**的全文。
  已改为 `https://www.apache.org/licenses/LICENSE-2.0`。
- **私有仓库大文件预览「用了 raw 却不带令牌」**（必然失败且被误报）：
  预览超过 1 MB 的图片时若改用 raw 链接，代码里写成
  `headers: proxied || !repoPrivate ? null : const <String, String>{}` ——
  注释说「未走代理且私有仓库才带认证头」，实际给的是**空 map**，一个头都没带。
  私有仓库必然 404，而界面把结果显示成「文件过大，无法在内置预览中加载」，
  把**认证失败**误报成**文件过大**。现在真的去取一步令牌
  （`downloadAuthHeaders`）；走代理时依旧一律不带（把令牌交给代理等于送令牌）。
- **私有仓库被「加速已开启 → 不弹窗」规则误伤**：raw 族的加速门槛本就是
  「内置通道 + 公开仓库」，**私有仓库的 raw 永远不加速**。但旧代码只要检测到
  加速开关开着就不弹窗、直接走 raw，于是私有仓库用户什么都看不到就掉进上面
  那个必然失败的分支。现已显式排除私有仓库，让它照常弹窗。
- **私有仓库的音频「播放」按钮点了必然失败**：该按钮把 raw 地址交给**系统
  播放器**，而系统播放器没有本应用的令牌，私有仓库一律 404。私有仓库现在只给
  「下载」（走本应用传输层，带认证）。
- **法律全文弹窗写死 `height: 460`**：小屏、大字体或横屏下会超出 AlertDialog
  可用高度而溢出。改为按视口比例给上限（`MediaQuery.sizeOf(context).height * 0.6`）。
- 新增键 `common.previewLoadFailed`，用于把「加载失败」与「文件过大」区分开 ——
  超过 1 MB 已有专门的面板处理，走到 `errorBuilder` 说明是认证 / 限流 / 网络问题，
  说成「文件过大」会让人往错误方向排查。该键已补齐 6 语言。

### 已知限制 · Known limitations
- **音频不做内置播放**：Contents API 对超过 1 MB 的文件不返回内容，音频必然超限。
  预览页对公开仓库给「播放」（交系统播放器），私有仓库给「下载」。
- **Linux 裸放安装包仍缺失**：rpm（arm64）因 Ubuntu 的 rpm 缺少 aarch64 平台
  定义、无法在 x86_64 宿主上交叉构建；两个 AppImage 因 appimagetool 未接受到
  `ARCH` 环境变量而退出码 1。三种包在 zip / 7z 里都齐全，功能上不缺，
  只是未裸放直传。
- **私有仓库的 raw 内容无法走加速**（README 仓库内图片、仓库文件）：`raw` 端点
  没有签名机制，交给代理等于送令牌。这是硬约束，不是取舍。
- macOS / iOS 自 v5.6.0 起弃用。

## 6.3.0（2026-10-06 · 正式版）

### 变更 · Changed
- **许可证从 GNU AGPL-3.0 更换为 Apache License 2.0**：
  - 全文替换 `LICENSE`；新增 `NOTICE`（Apache-2.0 第 4(d) 条要求）。
  - 两者均已加入 `pubspec.yaml` 的 `resources`，**随构建产物分发**。
    此前 AGPL 全文只存在于源码仓库，构建产物中**没有**，严格说不满足
    「随分发提供许可副本」的要求 —— 本次一并修正。
  - 应用内「开源许可」条目可点开查看**许可全文**（可选中复制）。
  - 同步更新：`README` / `docs/USAGE.md` / `tool/linux_packages.py` 的包元数据 /
    `OgLProjectInfo` / 15 语言界面文案（`AGPL-3.0` → `Apache-2.0`，免责条款
    引用由第 15、16 条改为第 7、8 条）。
  - **尽调结论**：仓库仅一名贡献者（可单方更换许可）；18 个依赖全部为
    BSD-3 / MIT / Apache-2.0，**无 GPL/AGPL 等传染性许可**，更换后无冲突。
  - ⚠️ 影响：Apache-2.0 **不要求**衍生作品开源（AGPL 强著佐权、且网络使用
    即触发源码披露义务）。这是一次许可政策的**放宽**。
- **隐私与加速说明定性为「说明性声明」**：新增定性段落置于引导页法律页、
  设置页法律文本页、加速说明弹窗的**最前面** ——
  「本文是说明性声明，不是法律协议，不产生法律效力，开发者不因本文承担任何
  责任。本应用唯一具有法律效力的文件是随程序提供的 Apache License 2.0。」
  条款内容未动，仅调整字样（协议→说明、承诺→实际做法）。
- 同步修正三处**措辞硬冲突**：`licenseIntro` 原写「第二部分是**保证**」、
  `accelLangNote` 原写「仅中文译本**具有法律效力**」，均与「本文不产生法律
  效力」直接矛盾；现统一为「中文为**原始表述**，其他语言仅供理解参考」。

### 移除 · Removed
- 设置页 `_logout`：被「我的」页的账号移除功能取代的**重复实现**，
  删除后账号注销统一走 `SurfaceBridge.forgetAccount`。
  （该重复实现还掩盖了一次**功能退化**：v4.4.0 曾要求「切换/移除账号时清空
  全部缓存」，后来在「我的」页退化成了只清仓库缓存，会留下 DNS 缓存与
  页面分页快照，多账号下造成串台。已恢复。）

### 修复 · Fixed
- **「捐赠一颗心」功能从未接线**：实现完整、README 也一直承诺，但界面上没有
  入口，靠 `// ignore: unused_element` 压着 `analyze`。已在设置页补上入口，
  并移除 3 处 ignore 注释。

### 同版补充（无障碍 + 截屏矩阵） / Same-release addendum

> **主题**：无障碍补全 + 恢复 UI 截屏矩阵 + 消除两套「可见性」定义。
> 本版**没有新增功能**，是把前两版欠的工程质量补齐 —— 尤其是两处
> 结论相反且未经验证一致的定义分叉。

### 新增 · Added
- **无障碍语义标注（4 处）**：此前全项目 `Semantics` 为 **0**。50 个图标按钮虽都有
  `tooltip`（Flutter 会自动取作语义标签），但**自定义可点击区域**没有任何语义标注，
  屏幕阅读器只能念出"按钮"，用户不知道点了会怎样。
  - 标题栏窗口控件（最小化 / 最大化 / 关闭）→ `Semantics(button: true, label: …)`
  - 代码配色色板 → `Semantics(button: true, selected: …, label: 颜色 #rrggbb)`
  - 通知开关行 → `Semantics(toggled: …, button: true, label: 消息内容)`
  - 仓库页分支选择条 → `Semantics(button: true, label: 选择分支)`
  - 文案 4 键 × 15 语言。
- **恢复 UI 截屏矩阵**：从 **2 张样本**扩回 **26 张**（5 页面 × 亮/暗 × 横/竖 = 20，
  再加 3 平台 × 亮/暗的首页 = 6）。此前退化成冒烟测试后，UI 改动**无法自动发现
  视觉回归**。

### 变更 · Changed
- **「落盘可见性」统一成一套判定**。此前有两处定义：
  - `OgLStoragePlan.userVisible`：`mode != internal`（按**档位**）
  - `OgLAppDirs.isUserVisible`：`tier ∈ {public, desktop}`（按**路径分级**）

  两者在「桌面文档目录不可写、最终落到应用支持目录」时给出**相反结论**。
  界面接的是前者、测试锁的是后者，**两者的一致性未被验证过**。
  现统一成路径分级（唯一来源），SAF 档作为例外单列（用户授权过就可见）。
  新增测试把「无论什么档位，可见性都等于按路径分级的结论」钉成回归。

- **`OgLAppDirs.categoryFolder` 补上 `artifact` 映射**。此前漏了 Action 构建产物，
  一旦被用到会**静默落到 `other/`** —— 用户看不到任何异常，只是分类目录不对。
  补上映射，并新增测试把底座与中枢两份映射**逐枚举比对**（新增分类漏改一侧立刻红灯）。
  死代码转为防漂移护栏。

### 修复 · Fixed
- **`window_windows.dart` 缩进损坏**：第 27/29/30 行等顶格，Linux 同位置正常。
  应是 v6.0.1 删除注入脚本那次重构的残留。
- **`app_dirs.dart` 注释与代码矛盾**：`_resolveRoot()` ② 档注释原说应用外部目录
  「文件管理器可见」，而 `isUserVisible()` 明确判为**不可见**（Android 11+ 隐藏
  `Android/data/`）。注释会误导后续维护，已改为准确描述并说明为何仍选它作退路。
- **`appTitle` 三份字面量重复**（windows / linux / macos）：值上收到
  `window_capability.dart` 的 `kOgLAppTitle`，各平台保留同名常量指向它
  （不删符号），消除标题悄悄分叉的可能。

### 已知限制 · Known limitations
- **音频不做内置播放**：Contents API 对超过 1 MB 的文件不返回内容，音频必然超限。
  预览页给出「下载」动作，之后可在下载管理页交给系统播放器。
- **Linux 裸放安装包仅 3 / 6**：deb（amd64 / arm64）与 rpm（x86_64）已产出；
  rpm（arm64）因 Ubuntu 的 rpm 缺少 aarch64 平台定义、无法在 x86_64 宿主上交叉构建；
  两个 AppImage 因 appimagetool 未接受到 `ARCH` 环境变量而退出码 1。
  三种包在 zip / 7z 里都齐全，功能不缺，只是未裸放直传。详见「产物」一节。
- **14 种语言的加速协议文本仍为旧版**（zh 已改，键集合未变故门禁通过）。
  法律 / 隐私文本在 15 种语言下不一致是合规风险，需按既定流程补齐。
- **私有仓库的 raw 内容无法走加速**（README 仓库内图片、仓库文件）：`raw` 端点
  没有签名机制，交给代理等于送令牌。这是硬约束。
- macOS / iOS 自 v5.6.0 起弃用。

## 6.2.0（2026-10-06 · 正式版）

> **主题**：下载链路重做（端点 / 路由 / 完整性）+ 文件预览 + 隐私承诺。
> 三个此前"看起来能用、实际私有仓库用不了"的缺陷一并修掉。

### 新增 · Added
- **文件预览**：图片（可缩放）、SVG（矢量渲染）、XML 与文本（语法高亮）。
  仓库页**长按文件 →「打开方式」**可选「内置预览 / 编辑器 / 浏览器」，
  默认项按类型给出（图片默认渲染、SVG 默认渲染、源码类默认进查看器）。
- **Action 构建产物下载控件**：运行详情页列出产物（名称 / 大小 / 有效期），
  已过期的条目直接禁用 —— 点了也只会失败。
- **编辑器长按菜单**：复制 / 剪切 / 粘贴 / 全选。核实 `re_editor` 的 `CodeEditor`
  **没有 `contextMenuBuilder`**，只接受 `SelectionToolbarController`（抽象类），
  不传就没有菜单 —— 这正是「长按没有复制菜单」的根因。已用官方 factory
  `MobileSelectionToolbarController` 接上；文案取自 `MaterialLocalizations`，
  15 种语言由 Flutter 官方提供，无需自建词条。
- **引导页最后一页《开源协议与隐私承诺》**（15 语言全文，1104 字符）：
  **保证不收集数据**（无遥测 / 分析 / 广告 / 追踪 SDK；令牌只在本机安全存储且
  日志脱敏；网络请求仅指向 GitHub 与用户自选的加速通道），并**明确排除**可选的
  Web（浏览器）版本 —— 它跑在浏览器、站点托管方与网络中间环节之上，本应用无法
  替它们承诺；该功能默认关闭，只有主动开启才受此例外约束。

### 变更 · Changed
- **内置加速通道改为 `https://proxy.344977.xyz/`**（单前缀，转发完整原始链接）。
  同意协议版本 1 → 2 —— 地址变更属实质修改，必须重新征求同意。
- **加速路由重写为纯函数**（`ogLAccelCandidates`）：
  - 签名族（Release 附件 / Action 日志 / 产物）：大小未知或超过 500KB 即加速；
  - **raw 族（仓库文件 / README 仓库内图片）：仅「内置通道 + 公开仓库」才加速**。
    私有仓库的 raw **永远不加速** —— raw 端点没有签名机制，交给代理等于送令牌。
- **仓库文件取法按是否加速分流**：不加速走 API
  （`/repos/{o}/{r}/contents/{path}` + `Accept: application/vnd.github.raw`），
  加速才把 raw 链接交给代理。端点经实测选定：raw 媒体类型是 **1MB–100MB 文件的
  唯一取法**（JSON 形式对 >1MB 返回空 `content`），且**支持 Range**
  （实测 `206` + `content-range`），多连接分片下载不退化。
- **README 仓库内图片**：内置 + 公开时改走 raw + 代理。理由不只是速度 ——
  raw 不限流，而 Contents API 认证后也只有 5000 次/小时，一次 README 几十张图
  很容易吃配额。
- **登录页极简化**：删掉「怎么拿令牌」整块引导、「向导进度」四步清单与重复的
  「粘贴令牌」标题（输入框已有 label）。保留安全说明、令牌输入、显示 / 隐藏、
  登录与游客入口，以及一行紧凑的当前阶段提示。文件缩小 27%。
- 下载管理页的状态与分类标签改为走 i18n —— 此前直接把域层**硬编码中文**的
  `label` getter 渲染到界面，非中文用户会看到「已完成」「仓库文件」。
  `i18n_scan` 只扫 `lib/surface/`，域层不参与，**这类问题门禁永远抓不到**，
  只能靠「界面文案一律经 `_t()`」这条纪律守住。

### 修复 · Fixed
- **私有仓库下载未带认证头**（Release 附件 / Action 产物 / 仓库文件三处）。
  提交前实际表现是：私有仓库点下载必然 401/404。
- **仓库文件的 raw 直链在私有仓库取不到内容** —— raw 无签名机制，必须走 API
  带令牌。这也是"不加速时也该走 API"的由来。
- **下载后不校验完整性**：这是引入第三方加速代理后**唯一能让代理静默替换下载
  内容**的缺口。现在比对 GitHub 提供的 SHA-256；不匹配判为失败且**跳过 SAF
  导出**（顺序：先校验再宣告完成）；没有摘要可比对时如实标注「未校验」。
- **文件名零净化**：`fileName` 的来源之一是 Release 附件名（仓库所有者可自行指定），
  直接交给第三方下载库等于把路径构造外包给无法审计的实现。新增净化：只取末段、
  剔控制字符、拒 `..`、绕开 Windows 保留设备名、限长 120 并保住扩展名。
- **非 http(s) 地址被放行**：新增协议白名单，入队与全部降级地址一律校验。
- **跨域重定向的令牌外泄风险**：此前依赖 Dart SDK 未文档化的「跨域自动剥离
  Authorization」行为，代码里既没显式关闭也没断言。现在显式**不跟随重定向**，
  并校验跳转目标（只允许 http/https，拒绝回环 / 私网 / 链路本地，含云元数据
  `169.254.169.254`）。
- **构建 · Windows 两条腿的 spec 从未被应用**：Windows runner 无 PyYAML，注入器
  走手写的零依赖兜底解析器，而它几乎解析不出内容（实测无 PyYAML 只解析出 1 条，
  装上 PyYAML 则 7 条全出），于是编译宏全部未注入。已重写为**缩进驱动的递归
  解析器**（词法阶段折叠 `>` / `|` 块），与 PyYAML 结果**逐字段一致**。
- **构建 · Android 五条腿未跟进 Kotlin DSL 迁移**：Flutter 3.47.5 的模板已生成
  `android/app/build.gradle.kts`，而 spec 仍指向 `build.gradle`，注入被静默跳过，
  导致 `compileSdk` 停在 36（插件要求 37）且 desugaring 未开。注入器现在**缺目标
  文件即报错退出**，失败点从编译期前移到注入期，日志直接指出缺哪个文件。
- **发布 · Linux 的 deb / rpm / AppImage 从未真正发布过**：发布作业**没有
  `actions/checkout`**，工作目录是空的，`tool/linux_packages.py` 不存在；
  而该步骤带 `|| true`，错误被吞掉。实测 v5.6.0 / v6.0.0 / v6.2.0 的 Release
  里裸放安装包数量**均为 0**，而 README 一直承诺提供它们。已补上签出步骤，并把
  「脚本不存在」改为**非零退出码失败**（单个格式打包失败仍只告警，不拖垮发布）。

### 移除 · Removed
- main 上的 Web 残留：`.github/workflows/web.yml`（挂在 `push:[main]`，每次推 main
  都白跑一遍，且带 `contents: write` 权限）、`tool/web_build.py`、`docs/WEB.md`。
  v6.0.1 的 changelog 声称已删除，但**从未真正推上去**。
- 5 个已被 `platform_spec.yaml` + 统一注入器取代的旧脚本。
- 2 个零引用僵尸文档（按 `docs/README.md` 自身"一次性规划落地后即移除"的约定）。

### 已知限制 · Known limitations
- **私有仓库的 raw 内容无法走加速**（README 仓库内图片、仓库文件）。这是硬约束，
  不是取舍：`raw` 端点没有签名机制。
- **音频不做内置播放**：Contents API 对超过 1 MB 的文件不返回内容，音频必然超限。
  预览页给出「下载」动作，之后可在下载管理页交给系统播放器。
- **Web 功能不在隐私承诺范围内**（见引导页最后一页）；默认关闭。
- macOS / iOS 自 v5.6.0 起弃用。
- **Linux 裸放安装包仅产出 3 / 6**：deb（amd64 / arm64）与 rpm（x86_64）已产出；
  rpm（arm64）因 Ubuntu 的 rpm 缺少 aarch64 平台定义、无法在 x86_64 宿主上交叉构建，
  两个 AppImage 因 appimagetool 未接受到 `ARCH` 环境变量而退出码 1。
  三种包在 zip / 7z 里都齐全，功能上不缺，只是未裸放直传。

## 6.0.1（2026-10-05 · 正式版）

> **主题**：内置加速通道换新代理 + **架构决策**：Web 端独立成支。
> 加速通道面向所有正式平台；Web 从此**不在 main 上**，走独立分支。

### 架构决策 · Architecture
- **Web 端独立**（独立分支 `web` + 独立 `lib/` + 独立 workflows）：
  - **不共用代码**：web 端不复用 main 的 `lib/`，另起一套原生实现；
  - **不共用 actions**：web 端不跑 `build.yml` / `ci.yml`，有自己的工作流；
  - **允许反复失败**：web 端编译失败**不影响** main 的五平台构建与发布。
  > Web lives on its own branch with its own `lib/` and its own workflows — no shared
  > code, no shared actions, and it may fail as often as it needs without ever
  > affecting the five-platform release.
- **平台能力下沉：能写 Dart 的写 Dart，写不了的写详细配置**（本次落地）：
  - **新增 `lib/platform/` 平台实现层** —— 每个平台一份**真实 Dart 实现**
    （`window_windows.dart` / `window_linux.dart` / `window_macos.dart` /
    `window_mobile.dart`），契约在 `window_capability.dart`，
    **选平台只发生在 `platform.dart` 一处**（全项目唯一的 `Platform.isXxx`）。
  - **`surface/app/desktop_window.dart` 退化为桥接**：函数名 / 枚举 / 常量
    原样转发，上层调用点**零改动**。
  - **原生窗口标题不再需要 C++ 注入**：`windowManager.setTitle()` 写的
    就是窗口管理器读的那个标题，`inject_desktop_shell.py` 是重复劳动，
    **已删除**。
  - **物理上写不了 Dart 的部分**（Android 安装期权限、compileSdk /
    desugaring、Windows 编译宏、ICO/PNG 图标、macOS entitlements）集中声明在
    **`tool/platform_spec.yaml`**，由 `tool/inject_platform_spec.py` 在构建期注入。
  - **注入不是逃生舱**：spec 每一条都必须写 `why`（为什么不能用 Dart），
    脚本强制校验，**缺 `why` 直接拒绝执行**；自检
    （`inject_platform_spec_selftest.py`，22 项，含幂等性与仓库不被污染）已挂 CI。
  - 删除 `inject_android_gradle.py` / `inject_android_manifest.py` /
    `inject_windows_cmake.py` / `inject_desktop_shell.py` / `inject_android_icon.py`
    五个脚本，由 spec 驱动的注入器统一接管。

### 变更 · Changed
- **内置加速通道改走 `gh.felicity.ac.cn` 转发完整 GitHub 链接**
  （`lib/surface/util/accel.dart`）：
  - 优先前缀由 `https://gh.344977.xyz/` 改为
    **`https://gh.felicity.ac.cn/https://github.com/`**，即拼出
    `https://gh.felicity.ac.cn/https://github.com/…` 这种**转发完整链接**的形式；
  - `https://gh.felicity.ac.cn/` 保留为降级备选，仍按序探测、**静默降级**，
    最后永远保留直连兜底；
  - 对用户仍是**一个**不可删改的「内置通道」；自定义通道与协议同意机制不变。
  - 断言同步更新（`test/surface/path_rules_test.dart`）。
- 更新日志站（`changed/`）**全部** Release 下载链接由旧式镜像前缀改为
  `https://gh.felicity.ac.cn/https://github.com/…` 形式；生成器
  `changed/generate_posts.py` 的 `ACCEL_HOST` 同步更新，保证后续重新生成一致。

### 移除 · Removed
- **实验性 Web（wasm）构建管线从 main 移除**（`.github/workflows/web.yml`、
  `tool/web_build.py`、`docs/WEB.md`）：该管线在 main 上是**死代码**（wasm 因
  `dart:ffi` 依赖必然失败），留着只会混淆职责。Web 改由独立分支承接。

## 6.0.0（2026-10-05 · 正式版）

> **合并说明**：本版包含 **v5.9.0**（未发布成功 · 构建失败）的全部功能，以及 v5.7.0 / v5.8.0 跳号期间准备的跨平台硬化内容。

- **README 链接可用了**：相对链接（`LICENSE`、`docs/x.md`、`#锚点`、裸域名）先按仓库基址解析成绝对地址再交给系统浏览器；解析不了会明确提示，不再"点了没反应"。
- **README 图片可以显示了**：图片经 **GitHub Contents API** 取字节后用 `Image.memory` 渲染，不经过 `raw.githubusercontent.com`，避开 DNS 污染；`<img src=…>` 也会渲染成图；单次上限 40 张，超出或失败退化为 alt 文本（不静默丢图）。
- **glibc ≥ 2.35**（对应 Ubuntu 22.04 一代及以上；Linux 产物在 `ubuntu-22.04` / `ubuntu-24.04-arm` 宿主上直接构建以锁定该下限）

### 构建与审计 · Build & audit
- **CI 新增 AI 审计**（`ci.yml` → `ai_audit` job）：用 Agnes（`agnes-2.5-flash` 高智能）对架构 / 安全 / i18n / 性能 / 变更记录做**补正则盲区**的复核；密钥走 Secret `AGNES_API_KEY`，缺失则跳过并显式标注（不锁死 CI）。
- **每小时质量审计**（`.github/workflows/quality-audit-hourly.yml`）：cron 每小时触发，`tool/ai_quality_audit.py` **逐个文件**审查 `lib/**/*.dart`（5 rpm 限速，防撞 API 上限），结果 TXT 发布到**独立 tag** `CI-cat-<北京时间>-cst8`。
- **提示词防假阳性**：判定纪律「宁可漏报、不可误报」——只报**可指行号、可证实**的问题，禁止臆测「可能竞态/可能泄漏」，无确凿问题一律 PASS。
- **rpm 压缩级别**：保持 `w9.xzdio`（xz 级别上限 9，`w10` 非法）。
- 发布说明从 `release_notes/v6.0.0.md` 生成（中英对照）。
- **Linux 构建不再套容器**：x64 腿改到 `ubuntu-22.04`、arm64 腿 `ubuntu-24.04-arm`，**宿主直编**。20.04 容器已 EOL、archive 源超时，且容器失败后的回退等于把全量编译跑两遍——曾把 Linux 腿挂死 5h50m；同时给 `build` job 加 `timeout-minutes: 45` 兜底。glibc 下限随之由 2.31 抬到 **2.35**。

## 5.9.0（未发布成功 · 构建失败，内容并入 v6.0.0 / never shipped）

**主题**：**跨平台差异面硬化** —— 直面 Windows / Linux / Android 三系差异，
把"能跑"变成"在真实发行版上也能跑"。

### 新增 · Added
- **Windows 长路径三层处理**：`\\?\` 前缀绕过 MAX_PATH → 仍失败则把超长部分
  收纳为 `TooLongRoad_<8位随机编号>.zip`（落在最近可用父目录，包内保留完整相对路径）
  → 根目录 `.ogl_toolong.json` 索引，`read` / `exists` / `delete` / `list` 全部贯通。
- **桌面原生壳注入**（`tool/inject_desktop_shell.py`）：Windows 出 **256 单帧 ICO**
  并写入 `Runner.rc` 版本信息，Linux 出 **2048 PNG** 母版；两者都把**原生窗口标题**
  写为 `OhGithubLost`（任务栏 / Alt-Tab / 任务管理器读的是它）。
- **零依赖图标光栅化**（`tool/desktop_icon.py`）：直接解析图标几何源 SVG，
  扫描线填充 + 抗锯齿 + 自编码 PNG/ICO，CI 无需 cairo / Pillow。

### 修复 · Fixed
- **Windows 本地缓存无法写入**：缓存 blob 文件名原样拼接 `scope|path`，
  而 `|` 在 Windows 是**非法文件名字符** → 一律 `FileSystemException`。
  现改为 `sha256(编码键)`，`purgeOrphans` 同步（否则会误删有效缓存）。

### 已知限制 · Known limits
- **glibc ≥ 2.31**（对应 Ubuntu 20.04 一代及以上；Linux 产物在 `ubuntu:20.04` 容器内构建以锁定该下限）
- Windows 需 **10 1809+**；7 / 8.1 无法运行。
- 桌面**无 32 位**产物（上游 Flutter 不提供 ia32 引擎）。


## 5.8.0（未发布 · 跳过 / skipped）

> **跳过原因**：无独立变更面。**并入目标**：v5.9.0。
> *Skipped: no independent scope; folded into v5.9.0.*
> *Not released. No independent scope between 5.7 and 5.8; the line moved straight to v5.9.0.*

---

## 5.7.0（未发布 · 跳过 / skipped）

> **跳过原因**：版本号保留未投入使用（期间在做跨平台差异面硬化）。**并入目标**：v5.9.0。
> *Skipped: number reserved but unused (cross-platform hardening folded into v5.9.0).*
> *Not released. The number was reserved but never used — the cross-platform hardening was being prepared as one bigger release.*

---

## 5.6.0（2026-10-04 · 正式版）
**主题**：**存储三档（公共目录 → SAF → 内部）** + 网络独立成页 + 引导页重做（语言/外观前置）+ 加速通道内置优先链。
*Three-tier storage (public dir → SAF → internal), network settings as its own page, reworked onboarding (language & appearance first), and a built-in acceleration priority chain.*

### 新增 · Added（存储 · Storage）
- **三档落盘，前两档算「过」· Three storage tiers**
  | 档 | 条件 | 落点 | 用户可见 | 自检 |
  |---|---|---|---|---|
  | ① 公共目录 | 有「所有文件访问」 | `/storage/emulated/0/ogl` | ✅ | **过** |
  | ② SAF 文件夹 | 用户授权了文件夹 | 私有目录 → **导出粘贴**到该文件夹 | ✅ | **过** |
  | ③ 应用内部 | 两者都没有 | 应用私有目录 | ❌ | **不过**（不阻断） |
- **SAF 落地方式**：下载**照旧**写私有目录（分片 / 断点 / 后台通知零改动），
  完成后用 `SafStream.pasteLocalFile` **粘贴**到用户选的文件夹。新增依赖
  `saf_util` / `saf_stream`（仅 Android 生效）。
- **设置 → 存储位置**：如实显示当前档位与实际路径，并提供
  「选择文件夹（SAF）」「取消文件夹授权」「打开『所有文件访问』设置」。
- 新增事件码 `OGL-DL-301`（已导出到所选文件夹）。

### 变更 · Changed（图标 / 命名 / 平台 / 产物 · Icon, naming, platforms, artifacts）
- **应用图标 = 矢量、背景透明**：几何事实来源 `assets/icon/ogl_icon.svg`；
  Android 用**矢量 XML**（VectorDrawable 前景 + 自适应图标，透明背景）。
- **应用名**：Android = **OGL**；其余平台 = **OhGithubLost**。
- **平台调整**：**弃用 macOS 与 iOS**（最后支持版本 **v5.3.0**）；
  Windows / Linux 补齐 **arm64**（由 best-effort 转为正式腿），
  桌面端无 32 位目标（上游 Flutter 不提供），32 位仅 Android（`armeabi-v7a`）。
- **Release 只提供压缩包**：`.zip` 与 `.7z` 双份、**极限压缩**（`zip -9` / `7z -mx=9`）。

### 变更 · Changed（引导 / 设置 · Onboarding & settings）
- **引导页新增第 1 步「语言与外观」**：语言与明暗模式**在引导里首次设定**、
  即时生效；引导**不含登录**（符合商业规范：登录不属于引导流程）。
- **登录页左上角**新增入口，可随时**重新触发引导**（回顾模式，不改动引导标志）。
- 网络设置**独立成页**（DNS / 下载并发 / 加速通道），不再是一个可折叠分组。
- 开源许可**合并为一条**，打开时弹窗（本项目 + 第三方依赖）。
- 加速通道：内置通道 = `gh.344977.xyz`（**优先**）+ `gh.felicity.ac.cn`（**降级**），
  用户不可调整；下载时逐个探测，**静默降级**，最后永远保留直连兜底。

### 变更 · Changed
- **内置加速通道改为「优先 + 降级」固定链（用户不可调整）**
  内置通道 = `gh.344977.xyz`（**优先**）+ `gh.felicity.ac.cn`（**降级备选**）；
  界面上仍是**一个**「内置通道」（不出地址、不可删、不可改）。
- **静默降级 · Silent fallback**
  下载 Release 附件时按优先级**逐个探测**：命中第一个可用地址即使用；
  前者不可用就自动用下一个；**最后永远保留直连兜底**。全程不弹窗、不打扰用户。
- **网络设置独立成页**
  DNS / 下载并发 / 加速通道不再是一个"可折叠分组"，改为设置页里的
  **单独页面**（`pages/network_page.dart`）。
- **许可入口合并**
  本项目许可与第三方依赖合并为**一条**，打开时**弹窗**展示（不再平铺在设置列表里）。
- 修正内置通道名称的文案分片（应取 `common` 分片），此前可能显示成键名。
- 加速通道**总开关默认保持关闭**（第三方信任边界，需用户显式开启）。

### 修复 · Fixed（权限网关 · 存储位置）
- **"假装已授权"**：存储探针以前探的是**已回退后的目录**，于是退回应用私有
  目录也会被判成"已取得存储权限"——用户在文件管理器里其实**什么都看不到**。
  现在探针改为**探测"用户可见性"**：`Android/data/...`（Android 11+ 起被系统
  隐藏）与内部存储**一律不算可见**，如实报告 `needsUserAction`。
- **"给了所有文件权限还是用内部存储"**：应用根目录结果被**进程级缓存**，
  授权后不会重新解析。现在探针前会 `invalidate()` 并**重新解析**，授权后
  立刻切到系统可见的 `ogl` 目录。
- **按 Android 版本如实说明**：未就绪时，权限说明会追加"为什么"（Android 11+
  需要「所有文件访问」；部分 ROM 只支持逐个授权文件夹）与"现在落在哪"
  （实际路径），不再让用户猜。
- 新增落盘位置分级 `OgLStorageTier`（公共 / 应用外部 / 内部 / 桌面）与
  `isUserVisible()`、`location()`、`invalidate()`。

### 测试 · Tests
- 新增断言：内置优先链（344977 优先 / felicity 降级）、加速前缀链（内置多前缀、
  自定义单前缀）、候选地址（按优先级 + 直连垫底 + 不二次加前缀）；
  以及**落盘位置分级**（`Android/data` / 内部存储一律**不算**"用户可见"）。

## 5.5.0（内部开发版 · 未单独发布 / internal）

**主题 · Theme** — 权限网关与 SAF 三档存储的开发迭代：**未单独发版**，内容全部并入 **v5.6.0**。
*Development iteration for the permission gateway and the three-tier SAF storage. Never released on its own; all of it shipped in v5.6.0.*

### 新增 · Added
- **存储三档 · Three storage tiers**
  公共目录 / SAF 目录 / 应用内部，三级方案由**探针**实测后裁决；设置页新增「存储位置」区块。
  *Public directory / SAF directory / app-internal, decided by a real write probe; a Storage section was added to Settings.*
- **SAF 目录直存 · Paste straight into a SAF tree**
  用户授权目录后可把本地文件**粘贴进 SAF 目录**（`pasteLocalFile`），下载完成自动导出——不必重写下载引擎。
  *After the user grants a directory, local files can be pasted into the SAF tree and downloads are exported automatically.*

### 修复 · Fixed
- **权限探针探错对象 · Probe checked the wrong target**
  原先探的是"已回退后的目录"（内部存储永远可写 → 永远显示"已授权"）；改为探测**用户可见性**。
  *The probe used to test the fallback directory (app-internal is always writable, so it always said "granted"); it now tests user visibility.*
- **根目录结果被进程级缓存 · Root resolution cached process-wide**
  授权成功后不重新解析，导致权限状态"永久过期"；现在授权后会作废并重新解析。
  *After a grant the root was not re-resolved, leaving a permanently stale permission state; it is now invalidated and re-resolved.*

---

## 5.4.0（内部开发版 · 未单独发布 / internal）

**主题 · Theme** — 网络与下载通道改造：**未单独发版**，内容并入 **v5.6.0**。
*Network and download-channel rework. Never released on its own; shipped in v5.6.0.*

### 新增 · Added
- **内置加速通道（优先 + 降级）· Built-in accelerator with fallback**
  `gh.344977.xyz` 优先、`gh.felicity.ac.cn` 降级；**内置通道用户不可调整**，失败时静默降级，不打断浏览。
  *`gh.344977.xyz` first, `gh.felicity.ac.cn` as fallback. Built-in channels are not user-editable and degrade silently on failure.*
- **网络模式独立成页 · Network as its own page**
  网络设置从设置根级拆出，成为独立页面。
  *Network settings were split out of the settings root into a dedicated page.*

### 变更 · Changed
- **加速通道默认关闭 · Accelerator off by default**
  默认走直连，用户显式开启加速才启用通道。
  *Direct connection by default; the accelerator is opt-in.*
- **许可条目合并 · Licences merged**
  两条许可合并为一条，并改为弹窗展示。
  *Two licence entries were merged into one shown in a dialog.*

---

## 5.3.0（2026-10-04 · 正式版）
**主题**：**动效全面升级**（自然减速 + 物理弹簧 + 全覆盖）与**仓库统计曲线重构**。
*Motion overhaul (natural deceleration + physics springs + full coverage) and rebuilt repository stat charts.*
### 变更 · Changed（大体积动画：更快 / 更灵动 · Large-surface motion）
- **全页过渡改为「视觉窗口」压缩 · Page transitions compressed via a visual window**
  页面级过渡**不改路由时长**（保留系统返回手势语义），而是把「实际运动」压进
  路线时间线的前一段（档位 1/2/3 = 42% / 55% / 70%），落位后即保持——观感明显更快。
- **全局提速 · Faster across the board**
  快/中/慢三档整体下调（如标准档 150/220/300 → 120/170/230 ms）；新增的
  「大体积动画」时长同样逐档增加但都 ≤ 200ms：外壳切换 110/150/190ms、
  整页状态切换 110/140/180ms、引导翻页 160/200/260ms、底部弹层 130/160/200ms
  （均快于 Flutter 底部弹层默认 250ms）。
- **新增组件与入口 · New component and entry point**
  `OgLSurfaceSwitch`：大体积内容切换（快速淡入 + 极轻缩放，低档只淡入）；
  `ogLShowSheet<T>()`：底部弹层统一定速入口（`overlays.dart`），
  5 处 `showModalBottomSheet` 已改用它。
- **缩放分级 · Scale tiering**
  最保守档位 1 **不做任何缩放**；档位 2/3 才给 ≤1% 的极轻缩放；模糊仍只在拉满档。
- **曲线全部改为「自然减速」· Natural deceleration everywhere**
  去掉所有匀速（`Curves.linear`）：三档统一走 **ease-out 阶梯**
  （`easeOut` → `easeOutCubic` → `easeOutQuart`，大体积再各进一档到
  `easeOutQuint`）——起手快、落位柔，符合直觉而不再"机械 / 死板"；
  切 tab 的整页位移也从"控制器直驱匀速"改为走档位曲线（曲线只改落位节奏，
  时长不变，因此**对操作的影响不变**）。新增门禁：`tool/motion_audit.py`
  禁止白名单外出现 `Curves.linear`。
- **物理动效（基础版）· Physics-based motion (basic)**
  加入厂商动效的"基础件"，全部按档位分级：
  - **物理弹簧 + 可中断**：新增 `OgLSpring`（`SpringSimulation` 驱动），切 tab
    改用弹簧——由**刚度 / 阻尼**而非固定时长决定运动，天然**可打断 / 可续跑**
    （"跟手"）；阻尼比逐档递减（档位 1 临界阻尼不振荡，档位 2/3 轻微回弹）。
  - **轻微回弹（"Q弹"）**：新增 `settleCurve`，**只作用在位移 / 缩放**上
    （拉满档用 `easeOutBack`）；透明度插值保持单调，绝不回弹。
  - **共享元素（容器变换）**：新增 `OgLSharedTitle`，把仓库列表的**名称**与
    仓库详情的**标题**连成一次 `Hero` 飞行（"空间连续感"）；标准档及以上启用。
- **全覆盖动效 + 覆盖面分档 · Full coverage & coverage tiers**
  - 分档从"效果强弱"扩展为**「覆盖 × 丰富度」**：新增 `revealAll`（覆盖面）。
    - 档位 1：淡入，**只覆盖主要区域 + 前 3 项**（最保守）；
    - **档位 2（倒数第二档）：每个控件都动，但用最简动画——纯淡入**
      （`revealOffset = 0`、不缩放），只保证"每个控件都有动画"；
    - 档位 3：全覆盖，并叠加位移 / 缩放 / 回弹 / 模糊（拉满）。
  - `OgLAnim.staggerOf`：超出错峰范围的项在**全覆盖档位**仍参与动画
    （只是不再错峰），不再是"直接静态渲染"。
  - **`AsyncView` 数据态加入场**：加载 → 数据不再"硬切"，整片内容淡入
    （用单子层的 `OgLReveal`，放进 `Expanded` 也不会无界）。
  - **静态页 / 表单页补齐入场**：`settings` / `about` / `login` / 四个 `new_*`
    / `code_editor` / `issue` / `pull` / `commit` / `release_detail` 的页面内容
    统一包一层入场动画；Gist 列表逐项入场。
  - 新增 `OgLRevealList.of(context, children)`：把一串子控件**逐个**包上入场
    动画（自动错峰），用于整栏 / 整页覆盖。
### 修复 · Fixed（读图会被误导的三处）

- **纵轴不再按极值拉伸 · No more per-series stretching**
  旧实现取各自 `min..max` 满高绘制：3→4 也能画成"垂直暴涨"，且星标图与提交图
  各自满高、**量纲不同却看起来同量级**。现在**从 0 起**、上限取整齐刻度
  （1 / 2 / 2.5 / 5 × 10ⁿ）、5 条刻度线并标注数值。
- **补上坐标系与单位 · Axes and units**
  图内有标题行（`STARS (COUNT)` / `COMMITS (COUNT)`）、纵轴单位、5 条纵轴刻度、
  横轴时间刻度、最新值标记与"来源"说明——不再依赖 README 图注去猜。
- **横轴改为真实时间 · Real time axis**
  旧实现按**索引等距**绘制，采样间隔不均时时间被拉伸/压缩；现在按 **UTC 时间戳**
  线性映射，并标注 `MM-DD HH:MM`（首 / 中 / 尾）。

### 新增 · Added

- **图表自检 `--selftest`**：不联网核对刻度上限（含 1/2/2.5/5 阶梯）、刻度单调、
  时间轴按真实间隔映射、单点落中、降采样保留首尾、历史点容错、字体字符齐全、
  PNG 头部与尺寸正确——已接入 `stats.yml` 与 `ci.yml`。
- **历史点容错**：缺字段 / 坏时间戳的条目**跳过并留痕**，不再因一条坏数据丢掉整段历史；
  读取后按时间排序。
- **降采样**：点数超过像素密度时等距抽样（保留首尾），历史最多保留 2000 点。
- **README 图注重写**：中英对照，明确写出「纵轴从 0 起 / 单位是个 / 横轴是 UTC 时间 /
  两图不可直接比高度 / 更新频率与产物路径」。
- 仍然**零第三方依赖**：zlib 手写 PNG + 内置 5×7 点阵字体（大写字母 / 数字 / 少量符号），
  Actions 里零安装运行。## v5.2.0（2026-10-04 · 正式版）

**主题**：动效**严格按档位分级** —— 降档 = **降质量**，而不是在各处写死或直接砍掉效果。
*Animations are strictly tiered: lowering the tier now **reduces quality** instead of hard-coding or cutting effects.*

### 变更 · Changed

- **档位语义改为「质量」· Tiers now mean quality**
  每一档都有完整的动画，只是**开销逐级更低**（`1 最保守 → 2 标准 → 3 拉满`），
  档位 `0` 为静默（时长归零、无位移/缩放，**内容依旧完整呈现**——不是"功能更少"）：

  | 档位 | 时长（快/中/慢） | 入场效果 | 错峰项数 | 过渡位移 | 缩放 | 模糊 |
  |---|---|---|---|---|---|---|
  | 0 静默 | 0 / 0 / 0 | 无 | 0 | 0 | 无 | 无 |
  | 1 保守 | 110 / 150 / 190 ms | 只淡入 | 前 4 项 | 0.012 | 无 | 无 |
  | 2 标准 | 170 / 220 / 280 ms | 淡入 + 轻位移 | 前 9 项 | 0.035 | 无 | 无 |
  | 3 拉满 | 220 / 300 / 380 ms | 淡入 + 位移 + 轻微缩放 | 前 17 项 | 0.06 | 0.99 / 0.985 | 允许（≤6） |

  *Every tier keeps the full animation vocabulary; only the cost drops with the tier. Tier 0 is silent but still shows all content.*

- **设置项文案随语义更新 · Settings copy updated**
  动效档位标签由「最小 / 当前 / 标准 / 增强」改为 **静默 / 保守 / 标准 / 拉满**，
  说明写清每档**具体做了什么**（15 语言同步）。

### 新增 · Added

- **档位质量表 `OgLOAnimQuality`**：把某档位下的**全部**动画参数
  （时长、错峰步长、错峰项数上限、入场位移/缩放、过渡位移/缩放、模糊上限、缓动）
  收进一张表，成为唯一事实来源；`isNotHeavierThan` 把"降档 = 降质量"钉成可测约束。
- **入场动画按档位限项**：`OgLAnim.staggerOf()` 对超出档位上限的序号返回 `null`，
  `OgLReveal` 见到 `null` **直接静态渲染**。此前长列表的每一项都会挂动画
  （越靠后的项越晚、且同时起跳），是"列表滑动发涩"的常见来源。
- **`OgLReveal` 自带 `RepaintBoundary`**：入场期间每帧只重合成，不重绘列表项内容。
- **动效分级门禁 `tool/motion_audit.py`（已接入 CI）**：`lib/surface/**` 里禁止
  硬编码 `Duration(milliseconds: …)`、`ScaleTransition/AnimatedScale`、
  `BackdropFilter/ImageFilter.blur`（档位表与工具箱白名单除外；
  节流 / 缓存 TTL / 草稿防抖 / 双击退出窗口等**等待类**时长可豁免）。

### 性能深挖（简单、稳定，不做特判）· Performance pass

扫描出 5 类反模式（`tool/perf_audit.py`），按"确定性收益"排序处理：

- **长列表懒加载 · Lazy long lists**
  新增 `OgLAsyncSliver`（`AsyncView` 的 sliver 版）：静态头部留在
  `SliverToBoxAdapter`，**数据行交给 `SliverList.builder` 按需构建**。
  此前 `ListView(children:[…])` 里套
  `AsyncView(builder: (c, files) => Column(children: [for …]))` ——
  一次 PR 改 300 个文件就是**一次性构建 300 个 ExpansionTile**；
  PR 页与提交页已改用它（其余数据驱动列表按同一模式推进）。
  *`ListView(children:)` + `for` 的写法只报告不拦截（循环长度是语义问题，
  硬拦会逼出无意义白名单），门禁只保留客观项。*
- **窄 MediaQuery 选择器 · Narrow selectors**
  `OgLAnim.enabled` 由 `MediaQuery.of(context)` 改为
  `MediaQuery.disableAnimationsOf(context)`：列表项不再因为**键盘弹出 / 旋转 /
  insets 变化**而整列重建（长列表里这条最明显）。
- **隐藏页停表 · Stop offscreen tickers**
  切 tab 时给被隐藏的页面套 `TickerMode(enabled: false)`：不可见页面不再推进动画
  （下载进度、入场动画等），避免"看不见的页面在偷偷烧帧"。
- **主题缓存 · Theme cache**
  `SurfaceBridge.themeFor(brightness, motionLevel:)` 按
  （亮度 + 种子色 + 密度 + 动效档位）缓存 `ThemeData`；键不变就复用同一实例，
  顺带让 `AnimatedTheme` 不再把"等价主题"当成变化（每次 setState 都重建主题是隐性开销）。
- **日志通知合并 · Coalesced notifications**
  `OgLAppLog.add` 批量写日志时把 `notifyListeners` 合并为**最多 200ms 一次**
  （数据仍逐条立即入表，只是通知延后——不改变任何可见内容），
  避免通知中心整表反复重建。

- **更多长列表改懒加载 · More lists made lazy**
  - **仓库文件列表**（`repo_page`）：`ListView(children:[…])` → `CustomScrollView` +
    `SliverList.builder`——目录动辄上百个文件，此前一次性构建全部行；
  - **议题评论**（`issue_page`）→ `OgLAsyncSliver`；
  - **Actions 作业列表**（`action_run_page`）→ `SliverList.builder`（作业 + 步骤）。
  手法统一：**行内容原样保留**，只是移进 `itemBuilder` 闭包并用 `index` 取当前行
  （不抽方法、不改视觉），减少回归面。
- **已评估、数量有界、刻意保持急加载 · Reviewed, bounded, kept eager**：
  「关于」清单、本地账号、Gist 文件、Release 附件、工作流 inputs、分支选择弹层
  （常量级或几十条以内）。这些已在 `perf_audit.py` 的 `REVIEWED_BOUNDED` 里逐条登记
  理由，避免"看起来像待办"。

**门禁**：`tool/perf_audit.py --fatal` 已接入 CI，拦截 `shrinkWrap: true`
与过宽的 `MediaQuery.of(context)`（必要例外逐个登记并写明理由）；
新增 `test/surface/async_sliver_test.dart`（500 行只构建视口附近的行）。

### 修复 · Fixed

- 修掉主题切换动画（固定 260ms）、切 tab 滑动（固定 220ms）、下载进度补间（固定 220ms）、
  引导页翻页（固定 250ms）**绕开档位**的问题——现在全部读档位质量表。

## 5.2.0（2026-10-04 · 正式版）

**主题 · Theme** — 动画**严格按档位分级**（降档 = 降质量、不删效果）、一轮性能优化，以及一次被对抗性探针发现的内核一致性硬化。
*Strictly tiered animations (lowering a tier reduces cost, never removes effects), a performance pass, and a kernel-consistency hardening found by an adversarial probe.*

### 变更 · Changed
- **动效改成「按档位给质量」· Animation tiers now mean quality**
  每档都保留完整动效，只是开销逐级降低；档位 `0` 静默但**内容依旧完整呈现**：

  | 档位 | 快/中/慢 | 入场效果 | 错峰项数 | 过渡位移 | 缩放 | 模糊 |
  |---|---|---|---|---|---|---|
  | 0 静默 | 0 / 0 / 0 | 无 | 0 | 0 | 无 | 无 |
  | 1 保守（默认） | 110 / 150 / 190 ms | 只淡入 | 前 4 项 | 0.012 | 无 | 无 |
  | 2 标准 | 170 / 220 / 280 ms | 淡入 + 轻位移 | 前 9 项 | 0.035 | 无 | 无 |
  | 3 拉满 | 220 / 300 / 380 ms | 淡入 + 位移 + 轻微缩放 | 前 17 项 | 0.06 | 0.99 / 0.985 | ≤ 6 |

  设置项文案随之改为 **静默 / 保守 / 标准 / 拉满**（15 种语言同步）。
  *Every tier keeps the full vocabulary; only cost drops. Tier 0 is silent but shows all content.*
- **入场动画按档位限项 · Bounded entrance animation**
  `OgLAnim.staggerOf()` 对超出档位上限的序号返回 `null`，`OgLReveal` 见到 `null` 直接静态渲染——长列表不再"越靠后越晚"。
- **长列表懒加载 · Lazy long lists**
  5 处数据驱动长列表改用懒加载（其余保持急加载的已在审计里登记理由）：仓库文件列表 / PR 文件 / 提交文件 / 议题评论 / Actions 作业。
- **窄 `MediaQuery` 选择器 · Narrow selectors**
  `OgLAnim.enabled` 改用 `MediaQuery.disableAnimationsOf`：列表项不再因为键盘 / 旋转 / insets 变化整列重建。
- **隐藏页停表 · Offscreen pages stop ticking**
  切 tab 时给隐藏页套 `TickerMode(enabled: false)`。
- **主题缓存 · Theme cache**
  主题按（亮度 + 种子色 + 密度 + 动效档位）缓存，避免每次重建 `ThemeData`。
- **日志通知合并 · Coalesced log notifications**
  批量写日志时把通知合并为同一事件循环一次（微任务，不引入计时器；数据仍逐条入表）。

### 新增 · Added
- **内核一致性硬化：清单 ↔ 运行期模块交叉校验 · Manifest coverage cross-check**
  引导清单声明了某模块、装配时却没提供它，此前既不拒绝也不留痕；现在记为 `OGL-BOOT-108`（warn 级诊断 + 引导信任告警）——**仍可启动，但一定留痕**。附回归用例。
- **CI 门禁扩到四个维度 · Four CI gates**
  `layer_audit`（依赖只能向下）、`i18n_scan`（界面文案 0 遗漏）、`motion_audit`（动画必须走档位）、`perf_audit`（反模式）。
- **对抗性探针分支 · Adversarial probe branch**
  独立 CI 分支上跑一次性探针脚本，专门找"看起来正常但少了整层能力"的静默缺陷。

---

## 5.1.0（2026-10-04 · 正式版）

**主题**：5.x 的第一个正式版 —— 5.0 的交互打磨**全部内容** + 一次被探针发现的内核一致性硬化。
*First stable of the 5.x line: everything from 5.0 plus a kernel-consistency hardening found by an adversarial probe.*

### 与 5.0.0-beta 的关系 · Relationship

- 本版 = `v5.0.0-beta` 的全部内容（多连接分片下载 / 页面过渡修复 / 长日志虚拟化 /
  通知中心去符号 / 返回键统一 / 权限每次启动自检）+ **内核「清单 ↔ 运行期模块」交叉校验**。
- 也就是说：**升级到 5.1.0 即可，无需先装 5.0.0-beta**。
  *Upgrading straight to 5.1.0 is enough; 5.0.0-beta is superseded.*

### 新增 · Added

- **内核一致性硬化：清单 ↔ 运行期模块交叉校验 · Manifest coverage cross-check**
  由一次性对抗性探针（独立分支 CI）发现：**清单里声明了某模块、装配时却没有提供它**，
  此前既不拒绝也不留痕（应用"看起来正常"，实际少了一整层能力）。
  现在 boot 封存总线后会逐一比对，缺失项记为 `OGL-BOOT-108`
  （诊断 warn + 引导信任告警）——**能启动，但一定留痕**，不误伤可用性。
  *Found by a throwaway adversarial probe running on its own CI branch: a module declared
  in the boot manifest but never assembled was previously accepted silently. The kernel now
  cross-checks manifest against runtime modules and records `OGL-BOOT-108` (warn-level
  diagnostic + boot trust warning) — boot still succeeds, but never silently.*
- 该行为带**回归用例**（`test/kernel/kernel_test.dart`：清单声明但未提供 → 必须出现
  `OGL-BOOT-108`）。*Covered by a regression test.*

### 5.0 内容（本版包含）· 5.0 contents included

- **多连接分片下载**：`Range` 并发拉取 + 顺序合并；每片独立临时文件（规避共用句柄错位），
  任一分片失败即清理全部分片（不交付半成品）；不支持 `Range` 自动回退单连接。
  新增「下载并发连接数」设置（1/2/4/8，默认 4）与进度/速度动画。
- **页面过渡卡顿修复**：去掉整页缩放（`ZoomPageTransitionsBuilder` 的整页重光栅化正是根因），
  改为单层淡入 + 轻位移并强制 `RepaintBoundary`。
- **Actions 长日志虚拟化**：按行分块 + `ListView.builder` 按需渲染，显示「共 N 行」。
- **通知中心**：去掉 `✔ / ▶ / ✗ / ★` 等 emoji 风格符号（改由图标与 `level` 承载），
  详情展开带动画。
- **安卓返回键统一**：二级页 / 弹窗 → 抽屉 → 回首页 tab → 双击退出（一次误按不退出）。
- **权限自检（每次启动）**：实测存储（真实写入探针）与通知权限，缺失时带事件码
  （`OGL-PERM-001/002/000`）上报通知中心。

### 已知限制 · Known limitations

- 分片下载的**暂停 = 重新开始**（不假装续传）；单连接库任务的断点续传不受影响。
- 桌面端仍使用库下载（分片引擎按 `Range` 能力判定，不支持则回退）。
- `v5.0.0-beta` 的产物构建于内核硬化之前；如需完整修复请使用本版。

## 5.0.0（2026-10-04 · beta 预发布）

**主题**：交互与体验打磨（不加新功能面）。用户明确的 5.0 范围**已全部实现**，见下。

- [x] 下载管理器**多连接分片**下载（进度 / 速度显示动画优化）
- [x] **页面过渡卡顿**（定位到根因并修掉，附回归测试）
- [x] Actions **长日志**（懒加载 / 虚拟化 / 分块渲染）
- [x] **通知中心**（去掉 emoji 风格符号 + 详情展开动画）
- [x] **安卓返回键**全局统一处理（二级页 / 弹窗 / 抽屉 / tab / 退出）
- [x] 权限网关**每次启动实测**（用户本轮追加要求）

### 下载：多连接分片（5.0 第 1 项）

- **启动层契约** `kernel/contract/download_engine.dart`：把「分片下载能力」写成接口
  （`probe` / `fetch` / 取消令牌 / 失败语义），逻辑层只认契约 —— 依赖方向不破。
- **硬件层实现** `base/net/range_download.dart`：
  - `Range` 请求把文件切成至多 N 片**并发拉取**，最后顺序合并；
  - 每片写**独立临时文件**（`<目标>.partN`）而非共用文件句柄 —— 直接规避项目早期
    "多 worker 共用 `RandomAccessFile` 导致错位写坏"的老问题；
  - 任一分片失败/取消 → **删掉全部分片**，绝不把半成品当成功；
  - 分片长度不符即判失败（宁可从零再来，也不交付坏文件）；
  - `OgLChunkPlan` 是**纯函数**（不重不漏、余数进最后一片、小文件不开一堆连接），
    有 7 条边界用例（含逐字节覆盖校验）。
- **中枢层**：`IxDownloadManager.enqueue(connections:)`；服务端不支持 `Range`
  （或探测失败）**自动回退**到库任务（同一 taskId，页面无感），
  回退与失败分别记 `OGL-DL-201` / `OGL-DL-202`。
  暂停 / 取消 / 重试对分片任务走取消令牌（不留半个文件）。
- **设置项**：设置 → 网络 →「下载并发连接数」（1 / 2 / 4 / 8，默认 4）；
  非法值回落默认（手改配置文件也不会崩）。
- **进度 / 速度动画**：进度条用 `TweenAnimationBuilder` 补间 220ms（不再"跳格子"）；
  速率量化到 0.1 MB/s 后经 `AnimatedSwitcher` 淡入淡出；分片任务在列表里带
  「多连接」图标标记。

### 页面过渡（5.0 第 2 项）

- **根因**：Android 默认过渡是**整页缩放 + 位移 + 淡入**（`ZoomPageTransitionsBuilder`），
  缩放要求整页在过渡期间反复重新光栅化 —— 页面越重越卡，而小控件动画不受影响，
  所以表现为"只有页面过渡卡"。
- 改为**单层**过渡：淡入 + 轻微上移（**不用缩放**），档位只调位移距离；
  过渡强制包 `RepaintBoundary`（过渡期间只重合成、不重绘页面内容）。
- 切 tab 的 `_OgLShellSlide` 同样补上 `RepaintBoundary`（此前整棵页面树每帧重绘）。
- 新增 `test/surface/page_transitions_test.dart`：锁死"必须包 RepaintBoundary、
  不得出现任何缩放、不得回退默认缩放过渡、全平台都要配到"。

### Actions 长日志（5.0 第 3 项）

- 新增 `surface/widgets/log_body.dart`：按行**分块**（默认 120 行/块）交给
  `ListView.builder` 虚拟化渲染；上万行日志不再一次性排版。
- 日志页显示「共 N 行」，并保留行内选择复制（每块独立 `SelectionArea`）。
- 新增 `test/surface/log_body_test.dart`：断言 1200 行时**只渲染视口附近的分块**
  （虚拟化失效会被测出来）。

### 通知中心（5.0 第 4 项）

- **去掉符号字形**：`✔` / `▶` / `✗` / `★` / `→` / `←` 不再出现在用户可见文案里
  （它们在 Android 上会被当 emoji 呈现，正是用户说的"emoji 撕裂"）。
  结构化信息改由 `level` 承载（新增 `STEP` 级别），可见性交给图标。
- 仓库列表的用户可见 "★ N" 改为本地化文案 `{count} 星标`。
- 详情展开带动画（`AnimatedSize`），并新增会旋转的展开指示图标；
  「未读」也走 i18n（不再硬编码中文）。

### 安卓返回键（5.0 第 5 项）

- 新增 `surface/app/back_guard.dart`：把"按一次返回键应该做什么"抽成**纯状态机**
  （可单测）；`ClientShell` 用 `PopScope` 统一接管。
- 优先级：可弹出的二级页 / 弹窗 → 抽屉 → 回到首页 tab → 首页第一次提示
  「再按一次退出」、窗口内第二次才退出（**一次误按绝不退出应用**）。
- 新增 `test/surface/back_guard_test.dart`（7 条时序用例，含窗口过期与状态清理）。

### 权限网关（用户本轮追加）

- 新增 `surface/app/permission_selftest.dart`：**每次启动**都实测权限
  （存储走真实写入探针，通知向系统查询），**只复核不弹窗**，5 秒超时兜底。
- 缺什么 → 诊断 warn + 事件码（`OGL-PERM-001` 存储 / `OGL-PERM-002` 通知 /
  `OGL-PERM-000` 自检失败）→ 通知中心；就绪项只留日志。
- 「关于 → 启动诊断」新增「权限自检」折叠组（平台 / 每项状态 / 事件码）。
- 新增 `test/surface/permission_selftest_test.dart`（含"自检自身失败也不抛"用例）。

## 4.9.0（2026-10-04）

本版本 = **结构与多语言工程**（不含新功能）。

### 四层结构收口（启动 / 硬件 / 逻辑 / 交互）
- 依赖方向固定为 `surface → domain → base → kernel`，只允许向下。
- 新增交互层**类型门面** `lib/surface/types.dart`：UI 只能看到 DTO / 枚举 / 异常，
  服务类（`GhClient` / `GhAuthService` / `IxDownloadManager` / `IxSession` /
  `IxNotificationCenter`）被 `hide`，只能经 `SurfaceBridge` 取用。
- 15 个页面 / 组件改为只 import 门面；导入段按 `directives_ordering` 重排。
- **下载能力上桥**：`SurfaceBridge` 提供 `downloadTasks / downloadsListenable /
  pauseDownload / resumeDownload / retryDownload / cancelDownload /
  removeDownload / clearFinishedDownloads`，下载页不再接触管理器实现。
- 新增 `tool/layer_audit.py`（四层审计）：**当前违规 0**。
- **共享抽象上提到启动层契约**：`disk_store.dart` / `disk_types.dart` /
  `net_types.dart` 移入 `kernel/contract/`（原路径保留**转发导出**，硬件层内部零改动），
  逻辑层改依赖契约 → 待收敛项由 11 处降至 **2 处**（仅剩 `RepositoryCache` /
  `NetBridge` 两个**实现类**，下一批以契约接口收敛）。

### 多语言（R6 · 落地）
- 支持 **15 种语言**：zh / zh_TW / en / ja / ko / fr / de / es / pt / ru / ar / hi /
  th / vi / id；**首次启动跟随系统语言**（繁体系统 → zh_TW），
  设置页可**即时切换**（无需重启），选择落盘、下次启动直接生效。
- 分片结构 `assets/i18n/<locale>/<page>.json`（2 空格缩进 + 键排序）：
  **27 个页面 / 848 条中文文案**由人工按语境撰写；术语（GitHub / Release /
  Actions / Pull request / Token / Pages / Commit…）**不译**，描述不加额外语句。
- 其余 14 种语言用 AI **按语种合并请求**批量生成（一个语种 = 一次 API 调用，
  27 页一起给），带格式校验与「不合格自动打回重翻」；最终校验
  **15 语言 × 27 页面 / 13065 键，问题 0**（键集合一致、占位符完整、
  非 CJK 语言无残留中文、无空值）。
- 页面代码**批量接线**：`t(page, key, {args})` 支持 `{name}` 占位符，
  兜底顺序 = 当前语言 → 英文基线 → 键名（**绝不返回空串**）；
  新增 `tool/i18n_wire.py`（按 zh 分片反查、占位符按位绑定、自动补 import/助手、
  剥掉会失效的 `const`）与 `tool/sort_imports.py`。
- **门禁化**：`tool/layer_audit.py --fatal`（依赖只能向下）与
  `tool/i18n_scan.py --check`（界面文案 0 遗漏 / 分片键集合与 zh 一致）
  已接入 CI —— 结构回退与漏翻会在合并前被挡下。
- 现状：交互层**界面文案 0 处未本地化**；剩余约 405 处中文均为开发者日志 / 诊断
  （按设计保留；个别「先拼字符串再落盘」的日志载荷用 `// i18n-allow` 显式豁免）。
## 4.8.0（2026-10-03）

### 下载加速通道（重做）
- **恢复为独立条目**：设置 → 网络 → 「Release 下载加速」。
- **只有一个总开关**；下面是**通道列表**：内置通道（开发者自建，HTTPS）+ 任意多个
  **自定义通道**，**单选生效**，自定义通道可随时移除（内置不可删）。
- **内置通道地址更新为 `https://server.344977.xyz:9999/`**（HTTPS；此前明文
  `http://…:5000/` 会被 Android 9+ 拦截，正是 4.4.0 那次下载故障的根因）。
- 自定义通道地址**必须是 HTTPS**，且需以 `/` 结尾；明文 http 会被直接拒绝并说明原因。
- 生效条件 = 总开关打开 **且** 已同意当前版本协议；否则一律直连。

### 协议（具法律效力的显式同意）
- 新增两份协议文本与**版本号**（`util/accel.dart`）：
  - **外来服务自负责任协议**（自定义/第三方通道）；
  - **内置通道安全声明**（开发者自建通道）。
- 开启总开关时若未同意当前版本，**必须先勾选"我已阅读并同意上述条款"** 才能继续；
  同意后记录**版本号 + 时间戳**落盘，作为凭据；协议升版需重新同意。

### 其他
- 新增单元测试 `test/surface/path_rules_test.dart`（路径规则 / 空文件 / `.gitkeep` /
  通道地址 / 地址拼接 / 协议区分）。

### 文件操作细节（续）
- **重命名文件**：长按文件 → 重命名（内容不变，**一次原子提交**：新增新路径 + 删除旧路径）；
  新路径同样受"禁中文/特殊字符"校验；`.gitkeep` 不允许重命名。
- **删除目录**：长按目录 → 删除目录，会先枚举其下全部文件并在**一次提交**中删除；
  结果被截断或超过 200 个文件时**拒绝**并提示分批（不静默半删）。

### 系统级通知（接入插件）
- 新增 `flutter_local_notifications`，后台/`allChannels` 通知改为**真正发系统通知**
  （Android / Windows / Linux / macOS / iOS）；失败只留痕并回退到"落盘 + 回前台补发"。
- Android 需 core library desugaring：`tool/inject_android_gradle.py` 现在**幂等注入**
  `compileOptions.isCoreLibraryDesugaringEnabled` 与 `desugar_jdk_libs:2.1.4`，并在自检中校验。

### 动效（R7 续）
- 主题切换带动画（`themeAnimationDuration`）：换明暗 / 主题色不再"硬切"；
  系统关闭动画时自动为 0（与 R11 一致）。
### 本版本未纳入（4.9 排期）
- **多语言（R6）**：继续后延。
- 目录重命名、跨目录批量操作（当前仅支持单文件重命名与目录删除）。

## 4.7.0（2026-10-03）

R3 / 文件细节 / 通知 / 外观修正（**多语言仍留待下一版本**）：

### 文件创建（仓库 · 代码页）
- **单一 "+" 入口**：原来的"新建文件"按钮改为只有加号的 FAB；
  **添加路径 = 建目录**——路径以 `/` 结尾时自动创建 `<目录>/.gitkeep` 占位
  （Git 不跟踪空目录）。
- **禁止空文件**：新建文件必须填写内容（`.gitkeep` 占位例外）。
- **路径规则**（`util/path_rules.dart`，新建/重命名共用）：只允许
  `A-Z a-z 0-9 . _ -` 与 `/`；**禁止中文与全角字符**、空格与特殊字符；
  禁止 `..`、`//`、以 `/` 开头、以点/空格结尾、Windows 保留名、单级 > 100 字符。
- 同名条目存在时**先拦下**并给出原因（不再等 422）。

### R3 越权入口（用 `permissions.push`，不做降级）
- `GhRepo` 新增 `canPush` / `canAdmin`（解析 `permissions`）与 `isWritable`。
- 仓库页在 `initState` **补拉单仓库详情**（只有该接口返回 `permissions`，
  列表/收藏/搜索都没有）；拿不到详情时留痕并按不可写处理。
- 无写权限时隐藏：**仓库设置标签页**、新建文件 FAB 与空态按钮、
  文件编辑/删除、条目删除、新建发布、新建分支。

### 通知（渠道参数 + 前后台分流）
- 新增 `OgLNoticeDelivery{auto, inAppOnly, allChannels}`，`report()` 可指定投递方式。
- `OgLNoticeHost` 接入 `WidgetsBindingObserver`：**后台不弹应用内提示**，
  `allChannels` / critical 走系统通道，其余排队并在**回到前台时补发**（不丢消息）。

### 外观
- 外观页 `ChoiceChip` 选中态改为 `primary/onPrimary`，**明环境下对比度提升**；
  主题色芯片不再用勾号顶掉色点。

## 4.6.0（2026-10-03）

第三阶段（工程与交互）：

- **R10 工作流参数表单**：手动触发工作流时，读取该工作流 YAML 的
  `on.workflow_dispatch.inputs`，把**必选参数 / 默认值 / 选项**渲染成表单
  （字符串 / 数字 / 布尔 / 下拉选择），必选缺失会在提交前拦下并提示；
  保留「高级：直接输入」入口（JSON 或每行 `key=value`）。新增纯 Dart 依赖 `yaml`。
- **R7 页面切换动画**：底部 / 侧边导航切换时加入**左右滑动**入场过渡
  （保留 `IndexedStack` 的状态与懒挂载）；关闭动画时瞬时切换。

> 待办：**R6 多语言**（其余页面仍有硬编码中文）体量较大，需要单独排期
> 逐页抽取文案 + 补齐各语言分片，本次未纳入，以免产出半成品的一致性问题。

## 4.5.0（2026-10-03）

第二阶段（体验）修复：

- **R1 通知中心**：条目可点击展开**完整详情**（时间 / 区域 / 正文，可选中复制）；
  新增「已读 / 未读」状态与「标记已读 / 全部已读」；保留「重置通知中心」
  （只清内存条目，磁盘日志不动）。
- **R4 只读缓存**：新增中枢级只读端点缓存（`GhReadCache`），为 Releases /
  分支 / 提交 / Issues / PR / Actions / 仓库详情等只读端点设定缓存时长
  （30–60 秒），账号维度隔离；**下拉刷新 / 写后重读会让缓存失效**并回源；
  切换账号时清空。搜索、用户、限流端点不缓存（必须新鲜）。写操作令整体失效。
- **R5 Release 附件**：点击改为**查看文件详情**（大小 / 类型 / 下载次数 / 直链），
  下载与复制链接移到详情弹窗与**长按**菜单——不再点一下就下载。
- **R11 动画警告**：检测到系统关闭动画（开发者选项 / 无障碍）时，启动即通过
  通知中心给出**明确警告**（此前应用不给任何提示，属缺陷）。

## 4.4.0（2026-10-03）

修复（设备实测反馈）

- **下载：不再走明文加速通道**。该通道仅支持 HTTP（无 TLS），在 Android 9+ 会被
  系统直接拦截（`Cleartext HTTP traffic to ... not permitted`）。设置项已从界面
  移除；通道地址仍只存在于实现内部常量，不对外暴露。
- **下载完成显示真实大小**：库对小文件可能一次进度事件都不发，此前界面一直显示
  `0 B`；现于完成时以磁盘文件大小回填（读不到则按事件码 `OGL-DL-101` 上报）。
- **Actions 筛选失效**：成功 / 失败 / 进行中筛选此前只用于判断空态，列表仍渲染
  全量；现按筛选后的子集渲染。
- **搜索页切换标签不清空结果**：切「仓库 / 代码」时清空旧结果与输入框。
- **切换 / 移除账号时清空全部缓存**：仓库缓存 + DNS 缓存 + 页面分页快照
  （避免"用 B 账号看到 A 账号的私有数据"）。
- **通知中心打通**：内核诊断的 **warn 与 error** 现在都会进入通知中心
  （error → 严重级弹窗；warn → 横幅），且要求携带事件码——不允许静默降级。

## 4.3.0（2026-10-03）

下载

- Release 附件加速**改为设置项**（设置 → 网络 →「Release 附件加速通道」），
  默认**关闭** —— 加速通道属于第三方信任边界，需用户显式开启；关闭后附件直连。
  该开关只作用于 Release 附件，不影响仓库文件 / Gist 的下载。
- **通道地址不再出现在任何界面文案或设置项中**（收敛为实现内部常量）。

## 4.2.0（2026-10-03）

本版：网络传输弃用 dio、代码编辑与高亮换用成熟库、并批量修复设备日志排查出的
问题（P2–P7）。

代码查看与编辑（**换用成熟库**）

- 新增 `re_editor`（编辑器内核）+ `re_highlight`（语法高亮，highlight.js 的 Dart
  移植）；删除自研词法器与自绘渲染 `lib/surface/widgets/code_view.dart`。
- 编辑器不再使用"高亮图层 + 透明输入层"叠加：语法高亮、行号、查找替换、
  撤销重做、折叠、快捷键全部由库提供，光标 / 换行 / 滚动不再错位。
- 查看器（仓库文件、Gist）与编辑器共用同一套库渲染（`OgLCodeViewer` /
  `OgLCodeField`）；超大文本改由库的 `CodeHighlightThemeMode.maxSize` 兜底。
- 保留项目语义：语言识别（按扩展名 / 文件名）、设置里的高亮预设与自定义配色
  （翻译为 highlight.js 主题表）、草稿防抖落盘、加锁保存与冲突提示。

下载（`background_downloader`，本就是库实现）

- 移除旧自研分块下载器遗留的 `threadsActive` 字段（从未赋值）；
- 进度速率改为按库的进度事件**差分估算**（此前该字段恒为 0，界面上的速率是假的）。

网络（**弃用 dio**）

- 传输层由 `dio` 改为**直接使用 `dart:io HttpClient`**（新增 `lib/base/net/io_net_transport.dart`，
  删除 `dio_net_transport.dart`），`pubspec.yaml` 移除 `dio` 依赖；Actions 日志下载（`IxActionLogs`）
  同步改为 `HttpClient`。理由：Dio 把"连接策略"藏进适配器层，排查与修都无法直接动手。
- **禁用 keep-alive 连接复用**（每个请求 `request.persistentConnection = false`，
  即请求头带 `connection: close`）：
  设备日志实证 `Connection closed before full header was received` 反复出现，
  而同一时刻原生自检全绿——差别只在"是否复用连接"。禁用复用后每个请求走新连接，
  从根上消除该类故障。
- 连接类失败（`SocketException` / `HttpException`）统一归为**可重试**的连接错误，
  并在重试前**清空 DNS 缓存**（避免钉在坏 IP 上）。
- 新增 PoC / 回归测试 `test/base/net_transport_reconnect_test.dart`：
  对端"响应后即关闭连接"时，连续请求必须全部成功；并断言连接策略已禁用复用。

日志排查后续修复（P2–P7）

- **P2 未分类网络错误现在可重试**：`dart:io` 把"连接在接收中被关闭"等场景归入
  `unknown`，此前不可重试，大响应中途失败即终止；现纳入可重试类别
  （是否真正重试仍受"仅幂等方法"约束，`POST` 依旧不会自动重试）。
- **P3 仓库浏览不再绕过缓存**：目录列表与文件读取原先一律 `refresh: true`，
  使底座缓存永不命中、每次切目录/切标签都重新下载；现默认走缓存，
  仅下拉刷新 / 写操作后强制回源。
- **P4 切标签不再重复拉取**：分页数据源新增"同目标 6 秒内的成功快照"，
  标签页被 `TabBarView` 销毁重建时秒开、不再重复请求；
  用户下拉刷新与写后重载不受影响（始终回源）。
- **P5 正常缺省不再报错**：404（无 README / CNAME / Pages）降级为 WARN；
  `readme()` 改为直接请求 `/readme`，去掉"先探测 `README.md`"的额外一次 404。
- **P6 窗口日志节流**：幽灵键盘 inset 高频抖动不再逐条落盘（同形态最多 1 秒 1 条）。
- **P7 重负载端点分页调小**：发布 / Actions 每页 30 → 10，降低单次响应体积
  （此前单次可达数百 KB ~ 2 MB）与弱网中断概率。

## 4.1.0（2026-10-03）

本版聚焦「仓库浏览」的补齐与控件/布局的 Material 3 规范化。

仓库浏览

- 新增**分支切换**：AppBar 下方常驻分支栏（Material 底部弹层 + 搜索），
  切换后「代码 / 提交 / 发布 / Actions」同步；
- 新增**新建文件**：代码标签提供 `FloatingActionButton` 入口（路径 + 内容）；
- 新增**目录内筛选**：按名称过滤当前目录条目；
- 新增**图片预览**：png / jpg / jpeg / gif / webp / bmp / ico 在应用内预览（可缩放），
  不再显示为二进制乱码；
- 新增**分页「加载更多」**：首页仓库列表（我的 / 星标）与仓库页的
  发布 / 分支 / 提交 / Actions 统一分页；
- `GhApi.workflowRuns` 新增 `branch` / `page` 参数。

控件与布局（Material 3）

- 「新建」类主操作统一为 `FloatingActionButton.extended`
  （新建仓库 / 新建议题 / 新建发布 / 新建分支 / 新建文件）；
- 次要操作收进 `PopupMenuButton`：仓库（复刻 / 复制克隆地址 / 浏览器打开）、
  文件（复制路径 / 浏览器打开 / 删除）、分支（重命名 / 删除）；
- 空 / 错 / 载三态与「加载更多」底部按钮统一；列表项统一 `ListTile` + `OgLReveal`；
- 危险操作（删除文件 / 删除分支 / 删除仓库）统一二次确认。

已知限制（客观）

- 分支切换作用于上述标签；议题 / PR 列表仍为仓库级（相关接口不按分支过滤）；
- 代码标签的目录内容由 Contents API 一次性返回，「加载更多」在代码标签仅表现为一次拉取；
- 文件内查找、blame、图片以外的二进制预览仍未实现。

验证

- 由 CI 验证：质量门（`analyze --fatal-infos --fatal-warnings` + 全量测试）
  与全平台构建矩阵（Android ×5 / Windows ×2 / Linux ×2 / macOS ×2 / iOS ×2）。

## 4.0.0（2026-10-03）

可靠性重构版：自底向上逐层修复，并将多个自研模块替换为成熟库。

验证状态

- CI 质量门通过：`flutter analyze --fatal-infos --fatal-warnings` + 全量单元/渲染测试；
- 全平台构建矩阵通过：13 个目标全部成功（Android ×5：arm64-v8a / armeabi-v7a / x86_64 / universal APK / AAB；
  Windows ×2；Linux ×2；macOS ×2；iOS ×2）。

依赖变更

- 新增 `permission_handler ^13.0.2`（运行时权限）、`background_downloader ^9.6.3`（下载）、`archive ^3.6.1`（日志解压）；
- 新增 `dependency_overrides: connectivity_plus: 6.1.4`：`background_downloader` 依赖 `connectivity_plus '>=6.1.3 <8.0.0'`，
  其 7.x 的 macOS / iOS Swift 使用了构建环境 SDK 尚未提供的 `NWPath.isUltraConstrained`，导致 iOS / macOS 构建失败；
  固定到 6.1.4（仍满足上游约束）后恢复；
- 未引入 `highlight` / `flutter_highlight` / `flutter_code_editor`：其 SDK 约束为 Dart < 3，与当前 Dart 3.13 不兼容。

权限

- 权限申请由纯 Dart 网关改为 `permission_handler`：Android / iOS / macOS 会真正调起系统权限弹窗；
  此前实现只执行"写入探针 + 打开设置"，且使用 iOS 专用的 `app-settings:` URI（在 Android 上无效）；
- Android 11+ 的「所有文件访问」使用 `manageExternalStorage`；Android 13+ 运行时请求 `POST_NOTIFICATIONS`；
- 构建期新增 `tool/inject_android_gradle.py`：幂等提升宿主 `compileSdk`（平台目录由 CI 现场生成）；
- 构建期新增 `tool/inject_windows_cmake.py`：为 `permission_handler_windows` 注入 MSVC 兼容宏
  `_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS`。

通知

- 统一通知入口：`KernelDiagnostics` 的 error 与引导层信任告警经 sink 转发到 `OgLNoticeCenter`，
  各层（含无 `BuildContext` 的底座 / 中枢）的告警均可触达界面；
- 通知中心新增历史记录列表。

认证

- `GhAuthService` 改为 `ChangeNotifier` 并引入 `GhAuthState`（unknown / signedOut / signingIn / signedIn / expired / guest）；
- HTTP 401 作为唯一出口触发失效标记；外壳订阅认证状态，令牌失效后自动回到登录门；切号 / 登出会通知订阅方。

草稿

- `DraftStore` 改为 `ChangeNotifier`，并通过 `GhApi.draftsChanged` 暴露；
  草稿箱与「我的」页订阅后实时刷新（此前为一次性查询）。

编辑器

- 编辑区改为「高亮图层 + 透明输入层」叠加，编辑过程中可见语法高亮（复用项目既有词法器；未引入 `highlight` 系库的原因见上）；
- 撤销 / 重做改用 Flutter 内建 `UndoHistoryController`（替换自研防抖快照栈）。

下载

- 下载实现由自研分块下载器改为 `background_downloader`（断点续传 / 队列 / 暂停 / 继续 / 取消）；
- 保持 `IxDownloadManager` / `IxDownloadTask` / `IxDownloadCategory` / `IxDownloadStatus` 对外契约不变，相关页面未改动；
- 落盘位置随库能力调整为「应用文档目录 / ogl / download / <分类>」（该库仅支持其 `BaseDirectory` 枚举，不支持任意绝对路径）。

Actions

- 新增运行日志：带令牌下载日志 zip 并经 `archive` 解压，按 job 展示与搜索
  （`ix_action_logs.dart` + `action_log_page.dart`）；
- 新增产物（artifacts）列表与下载地址端点。

动效

- 列表入场动效统一走 `OgLReveal` 与动效档位；本次覆盖搜索等页面。

其他

- 关于页依赖许可清单补充 `permission_handler` / `background_downloader` / `archive`；
- Android 发布护栏新增 `POST_NOTIFICATIONS` 断言；
- Windows 上的构建期 Python 脚本改为 ASCII 输出，并设置 `PYTHONIOENCODING=utf-8`
  （此前在 Windows 默认码页下打印非 ASCII 会抛 `UnicodeEncodeError` 并使该构建目标失败）。

已知限制

- `background_downloader 9.6.3` 的 `flutter.plugin.platforms` 仅声明 android / ios；桌面端（Windows / Linux / macOS）
  不注册该插件，桌面端下载功能不可用；
- 编辑器高亮为图层叠加实现，长文件下的滚动同步与自动换行场景尚未逐一验证；
- 动效为逐页补齐，尚未覆盖全部页面。

## 3.2.0（2026-10-03）

动效（与设置里的「动效档位」联动）

- 新增档位作用域与动效工具箱：动画时长与叠加效果按档位 0–3 变化；
- 入场动画覆盖：首页仓库、下载管理、通知中心、草稿箱、仓库页（Issues / Pull Requests / Releases / 分支 / 提交 / Actions）；
- 加载 / 空 / 错误三态之间加入淡入淡出；
- 档位 0 关闭全部动画；档位 1 仅淡入、档位 2 淡入 + 位移、档位 3 再叠缩放（开销随档位增加）；
- 新增分档与回退测试（时长递增、降到 0 回退为零、按档位叠加效果）。

其他

- 规划文档：新增 `docs/ANIMATION_PLAN.md`（3.2 任务与性能对应）；
- 交互细项（分段选择位移、对话框曲线、共享元素等）移交 3.3。

## 3.1.0（2026-10-03）

下载

- 内建下载器：多线程（32 线程）分块下载，支持暂停 / 继续 / 取消 / 重试 / 移除；
- 小于 16 MB 的文件一次铺满并发；服务器不支持 Range 时自动退回单流；
- 下载管理页展示进度与速率；首页右上角加入口；
- Release 附件经内置代理加速，落盘到 `ogl/download/<分类>/`。

文件与日志

- 统一应用根目录 `ogl`：日志落到 `ogl/logging`，下载按分类存放；
- 平台路径适配：Android 优先外部可见目录，不可写时退到应用外部目录；桌面用文档目录。

草稿

- 编辑器自动保存草稿；再次进入同一文件自动恢复并提醒；提交成功后清除；
- 「我的」页新增草稿箱入口。

可靠性与权限

- 启动接入失败写入重放；
- CNAME 更新改为加锁写入；
- 权限网关：Android 存储用真实写入探针主动获取，失败弹窗并跳转系统设置；
- 引导改为分步（欢迎 / 权限 / 隐私 / 完成）。

其他

- 首页右上角新增通知中心（可按告警 / 错误筛选、单条复制）。

## 3.0.0（2026-10-03）

界面

- 设置页改为可折叠分组，默认收起，并补充更多设置项与子项。
- 新增动效档位设置：最小 / 当前 / 标准 / 增强。
- 「关于」整理为设置页内的独立页面，展示项目名称、主要开发者、版本、仓库地址、未来扩展与启动诊断。
- 首页移除无响应的刷新按钮，保留下拉刷新。

功能

- 新增「捐赠一颗心」：二次确认后，用当前登录账号为本仓库加星；已 star 时不会重复操作。
- 新增「开源许可」栏目：本项目许可与第三方依赖清单。
- 新增「日志」栏目：日志文件位置与复制入口。
- 新增 15 种界面语言，翻译按页面分片保存。

可靠性

- 写入与删除带基线校验；冲突时先提示，再决定是否覆盖。

其他

- 开源许可切换为 AGPL-3.0。
- 新增星标与提交历史图表（见仓库首页）。
- 清理部分过时文案。

## 2.2.0（2026-10-02）

- 合并原定 v2.1.0 的内容（v2.1.0 未发布）。
- 修复静态分析错误后重新构建，发布产物 19 个。

## 2.0.0（2026-10-02）

- 修复手动发布时安装包版本号回落为 0.1.0 的问题：发布参数改为必填，并在构建阶段校验产物版本号。
- 构建版本号注入覆盖各平台产物。

## 1.4（2026-10-02）

- 新增缓存读取加速：目录与文件在短时间内命中缓存，下拉刷新可取最新。
- 写入与删除带基线校验，冲突时给出提示。
- 新增独立代码编辑器：撤销 / 重做、查找 / 替换、换行与字号、未保存提醒。
- 新增发布详情：附件下载、编辑与删除。
- 新增 Actions 运行详情（作业与步骤）与重新运行 / 取消。
- 新增手动触发工作流。
- 新增 Gist 列表、详情、新建、编辑与删除。
- Issues 支持评论。
- 文件图标按类型配色；代码高亮提供多种预设。

## 1.1.0（2026-10-01）

- 展示层重写，统一为 Material 3 组件。

## 1.0.0（2026-10-01）

- 首个版本，提供 Android / Windows / Linux / macOS / iOS 构建。

## 0.2.0-beta（预发布）

**主题 · Theme** — 第二阶段（W0–W8）：界面与功能重写。
*Stage two (W0–W8): a rewrite of both the interface and the feature set.*

### 新增 · Added（界面 · Interface）
- 统一页面骨架（页头 + 小节 + 箱体行），**12 个页面全部重写**：设置 / 首页 / 搜索 / 我的 / 议题 / PR / 提交 / Gists / 登录向导 / 新建仓库·议题·发布 / 仓库页 / 关于页，全部对齐设计文档。
- 主壳导航（手机底栏 / 平板导航轨 / 窄窗抽屉 + 页头）**全部自绘**，图标为 **47 个手写矢量**（零外部资源、纯直线、24 网格）。
- 行控件统一为 `OgLActionRow`（含自绘开关），清掉所有 Material `ListTile` / `SwitchListTile` / `ChoiceChip`。

### 新增 · Added（功能 · Features）
- **README 渲染**：仓库页代码标签下显示，**离线安全**（徽章剔除 / 图片占位 / 超长截断告知）。
- **代码搜索直达文件**：命中文件直接打开并显示上下文。
- **议题 Markdown**：正文与评论按 Markdown 渲染。
- 提交详情**分色补丁**预览（+ 绿 / − 红），超长截断。
- Gists 整行可点用浏览器打开；登录向导四步进度（暂存 → 验证 → 转正 → 保险库回读）。

### 可靠性 · Reliability
- 空结果不再被当"加载中"（零议题 / 零发布显示空态而非转圈）。
- 404 / 409 / 422 一律当"没有"；不再猜默认分支。
- 危险操作全部二次确认；失败一定可见。
- 新增**页面纪律护栏测试**（12 页必须走统一骨架）。

### 已知限制 · Known limitations
- 预发布：UI 自绘体系，1.0.0 起改为 Material 3 直出。
- 产物 19 个（Android 5 + Windows 2 + Linux 2 + macOS 2 + iOS 2 + 其它）。

## 0.1.0（预发布）

**主题 · Theme** — 首个公开发布：Linux 内核式分层架构的 GitHub 第三方客户端（Flutter 全平台）。
*The first public release: a GitHub client with a Linux-kernel-style layered architecture, built with Flutter for every platform.*

### 新增 · Added（核心能力 · Core capabilities）
- **登录**：个人访问令牌向导 + 游客模式。
- **首页**：我的仓库 / 星标仓库 / 新建仓库。
- **搜索**：仓库与代码双通道。
- **仓库全功能**：文件浏览与编辑提交；议题（新建 / 评论 / 关闭）；PR（列表 / 文件）；发布（新建 / 删除）；分支（增 / 删 / 改）；提交历史与对比；仓库设置（Pages / CNAME / 危险区）。
- **附加**：Gist 列表、账户管理、网络与 DNS 设置、应用日志。

### 安装注意 · Installation note
> **签名**：自本版起使用**固定证书**；由旧随机证书构建的安装包请**先卸载再安装**。

### 产物 · Artifacts
- Android（arm64-v8a / armeabi-v7a / x86_64 / universal APK / AAB）、Windows、Linux、macOS、iOS —— 共 **18** 个文件。