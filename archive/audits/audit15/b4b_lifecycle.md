# 批 4-B 审计 · 生命周期与资源泄漏（dispose / controller / timer / stream / 订阅）

- 仓库：`/root/OhGithubLost`（只读审计，未改动任何仓库文件）
- 提交：`81c215f7`；`lib/` 共 321 个 `.dart`（`rg --files` 计 296 个非隐藏文件）
- 方法：先用 `rg` 定位 `TextEditingController / FocusNode / ScrollController / AnimationController / ChangeNotifier / addListener / StreamSubscription / Timer / HttpClient / close()`，再用脚本做"声明 vs dispose""addListener vs removeListener""Timer vs cancel"的机械对账，最后对 30+ 个文件定点读源码核实。**下面表中每条都给了实测行号。**

---

## 1. 缺陷表

| # | 文件:行 | 现象与证据 | 影响 | 严重度 | 建议修法 |
|---|---|---|---|---|---|
| 1 | `lib/surface/controller/state/paged_controller.dart:57`（声明）、`:108-111`（唯一清理口）、`:246-248`（只在读时判 TTL）、`:318-325`（写入）；键来源 `lib/surface/pages/repo/code/repo_code_tab.dart:179-180`、`:108 / 209 / 217 / 443 / 460 / 503` | 进程级快照表 `final Map<String, _CachedPage> _recentPage = {}` 是**无上限、无过期淘汰**的：`_load()` 成功一次就 `_recentPage[key] = _CachedPage(now, List<Object?>.of(items), done, _page)`（:319-324），6s TTL 只在**读**路径 `DateTime.now().difference(cached.at) < _kPageCacheTtl`（:247-248）判断，过期条目**不会被移除**（既不删也不清）。清空只有 `clearCaches()`（:108-111），全仓调用点仅 2 处：账号切换 `lib/surface/surface_bridge.dart:700`、仓库改名 `lib/surface/pages/repo_page.dart:696`。而键是**按目录/分支动态生成**的：`'code:${fullName}:${branch}:$path'`（repo_code_tab.dart:179-180），每次切目录 `_entries.cacheKey = _keyFor(path)`（:209/217/443/460/503）都会留下一条新键。对照：同类缓存 `CacheTransport._entries` 有 `maxEntries` LRU（`lib/base/net/transport/net_read_cache.dart:56-57`、`:169-172`），`readme_view` 图片缓存有 32MB 字节 LRU（`lib/surface/view/widgets/content/readme_view.dart:514-537`）——唯独这张表没有。 | 长会话里浏览多个仓库 / 多级目录 / 多个分支（releases、branches、commits、actions 的 `cacheKey` 都含 branch）时，进程内存单调增长且**永不回落**；每条快照还持有 `items` 全量列表（每页 30 条、可多页），过期后仍被强引用。属于"持有型内存膨胀"，不是崩溃型。 | P2 | 在写入处顺手做淘汰（与 `CacheTransport` 对齐）：写入前 `_recentPage.removeWhere((_, e) => now.difference(e.at) >= _kPageCacheTtl)`，并加 `maxEntries`（如 32，按 `at` 最旧淘汰）；或在 `clearCaches` 之外提供一个 `pruneExpired()` 由 `repo_page` 的 `dispose`/页面切换调用。 |
| 2 | `lib/kernel/contract/download_engine.dart:108-109`（`void close();` 契约）、`lib/base/net/transport/range_download_io.dart:22-24`（`_owned = client == null`，自建 `HttpClient()`）、`:394-399`（`close()` 只有 `_owned` 时 `_client.close(force: true)`）；宿主 `lib/domain/ix/ix_download.dart:259`、`:1080-1093`；装配 `lib/domain/domain_bridge.dart:444-450` | `DownloadEngine.close()` 是契约里明确的"释放资源"方法，`OgLRangeDownloader` 也实现了它，但 **`rg 'engine\.close|_engine!?\.?close'` 在 `lib/` 与 `test/` 里 0 命中**。`IxDownloadManager.dispose()`（ix_download.dart:1080-1093）做了 `_disposed = true`、逐个 `token.cancel()`、`_subscription?.cancel()`、`_backend.dispose()`、`super.dispose()`，**唯独没有 `_engine?.close()`**；`OgLRangeDownloader()` 在 `domain_bridge.dart:449` 以无注入 client 方式创建（即 `_owned == true`，该 `HttpClient` 归它自己关）。 | 该 `dart:io HttpClient` 的连接池/空闲 socket 永远不会被显式释放。当前 `IxDownloadManager` 是进程级单例（`domain_bridge` 里只创建一次、全仓无 `downloads.dispose()` 调用点），所以现实影响是"进程退出前不释放 + 契约方法成死代码"；一旦出现多实例（测试注入不同 engine、未来的多账号/重装配、热重启），就是真实的连接/句柄泄漏。属于生命周期缺口。 | P2 | `IxDownloadManager.dispose()` 里在 `_backend.dispose()` 之后补 `_engine?.close()`（若担心外部注入的连接池被误关，可约定"engine 归 manager 所有"并在 `close()` 里已由 `_owned` 判定；或给 manager 增加 `bool _ownsEngine`）。同时把 `close()` 的语义写进 `IxDownloadManager.dispose` 的注释，避免回归。 |
| 3 | `lib/surface/view/widgets/actions/scroll_aware_action.dart:377`（`build` 内）、`:335-348`（`_measure`）、`:316-324`（`_setCollapsed` 也往帧末排回调） | `build()` 里**无条件**执行 `WidgetsBinding.instance.addPostFrameCallback((_) => _measure());`。每次 build 都会往 binding 追加一个捕获 `this` 的闭包；`_measure()` 在 `_extent != extent` 时 `setState`（:345-347），而 `_setCollapsed` 的 `setState`（:325）又会触发一次 build → 又追加一个回调（第二轮因 extent 未变而收敛，不会死循环）。对比同仓 `OgLReveal`（`lib/surface/view/motion/animations.dart:241`、`:260-266`）专门为"每个列表项卸载后仍挂着延时闭包/持有 State"的问题改成了 `Timer` + `dispose` 里 cancel；这里仍留着一个"build 即登记、与 dispose 无关"的帧末回调。 | 不是硬泄漏（`_measure` 开头有 `if (!mounted) return;`，:336），但：① 每次 build 一次闭包分配 + 一次帧末回调调度；② 回调闭包在帧末前持有已卸载的 State（与本仓自己在 animations.dart:230-240 记录的"持有型"问题同类）；③ 若宿主页在一帧内多次 setState，同帧会堆积多份无用 `_measure`。 | P2 | 改为 `initState` 里登记一次（或 `bool _measureScheduled` 去重：`if (_measureScheduled) return; _measureScheduled = true; addPostFrameCallback((_) { _measureScheduled = false; _measure(); })`）；并保留 `mounted` 守卫。 |
| 4 | `lib/surface/controller/font_loader.dart:156-174`（下载循环），`:107`、`:211-213`（`_inFlight` 单飞表） | `bytesOf()` 里每个镜像都 `HttpClient()..connectionTimeout = 20s`，但 **`await client.getUrl(...)`（:160）、`await request.close()`（:161）、`await for (final chunk in response)`（:168）三处都没有 `.timeout(...)`**：`connectionTimeout` 只管建连，不管"发完请求头后服务端挂起"。同仓 `lib/domain/ix/logs/ix_action_logs_http_io.dart:113-128` 明确写了注释"读体阶段同样要受超时约束"并用 `response.timeout(_receiveTimeout, onTimeout: ...)`；`lib/domain/gh/oauth/gh_oauth_webflow_io.dart:242-245` 也对 body 加了 `.timeout(15s)`。这里缺了。 | 遇到半开连接/挂起镜像时，该 Future 永不完成：`BytesBuilder`（上限 64MB，:165-173）与被 `await` 的调用栈长期驻留；`_inFlight[font.id]`（:212，只在 `whenComplete` 里移除，:213）永不摘除 → 之后所有 `ensureLoaded(font.id)` 都复用这个永不完成的 Future，设置页字体加载永久卡在加载中，且重试无效。 | P2 | 对 getUrl / close / `await for` 三处统一加 `.timeout(const Duration(seconds: 30))`（或给 `response` 套 `timeout(..., onTimeout: sink.addError(...))`），镜像循环的 `finally` 已保证 `client.close(force: true)`（:190-192），失败会自动尝试下一个镜像。 |
| 5 | `lib/surface/view/motion/shader_warmup.dart:120-127` | `final ui.Image image = await picture.toImage(w, h).timeout(left); image.dispose();` —— `.timeout(left)` 抛 `TimeoutException` 后走 `finally { picture.dispose(); }`（:124-127），但**迟到完成的 `ui.Image` 没有 `dispose()`**（`await` 的结果被丢弃）。这是 `dart:ui` 原生句柄，不 `dispose` 不会立刻回收。 | 仅在"单阶段超时"这条罕见路径发生，每次泄漏一张 256×256 的 `ui.Image`（约 256KB GPU 纹理）；一次预热最多 7 个阶段、且预热只跑一次（`_ran`，:134），量级极小但确为泄漏。 | P2（低） | 改成不依赖 `await` 结果释放：`final Future<ui.Image> f = picture.toImage(...); final ui.Image img = await f.timeout(left); img.dispose();` 并在超时分支挂 `f.then((i) => i.dispose()).catchError((_) {})`；或者超时后取消并吞掉结果时显式释放。 |

---

## 2. 已核实无缺陷（避免误报）

以下均**逐行读过**，确认成对/受控，不要再报：

**A. 页面 `State` 的 controller / focus / scroll / ticker 成对（抽样与全量脚本双查）**
- 全量脚本（`TextEditingController|FocusNode|ScrollController|AnimationController|PageController|TabController|TransformationController|StreamController` 字段 vs `dispose()` 体）：14 个"疑似"命中**全部是误报**——要么是局部变量（`repo_page.dart:401` 的 `nameCtl` 在 `:451` 释放；`release_detail_page.dart:121-135` 的 `tag/name/body` 存进 `_editControllers` 后由 `:80-87` 释放；`issue_dialogs.dart:99-100/227` 是传入参数，真正持有的 `_createCtrl/_editCtrl` 在 `:304-308` 释放；`repo_settings_tab.dart:287-313/662-707` 是 `.whenComplete(controller.dispose)`；`settings_network_part.dart:137-191`、`settings_fonts_part.dart:167-193`、`settings_accel_part.dart:398-472` 都是"先读文本、立即 dispose"），要么是 `DefaultTabController.of(context)`（`repo_page.dart:125`、`about_page.dart:229/1093`，不归 State 所有）。
- 重点页面逐一核实（含行号）：
  - `repo/code/repo_code_tab.dart:190-196`：`_entries/_filter/_newPath/_scroll` 全释放；`_newPath` 传给 `RepoCodeOps`（`repo_code_ops.dart:109`，只借用不持有），由 State 释放（`repo_code_tab.dart:193`）——所有权正确。
  - `repo/repo_branches_tab.dart:80-87`、`repo/repo_issues_tab.dart:77-81`、`repo/repo_releases_tab.dart:91-96`、`repo/repo_commits_tab.dart:64-67`、`repo/repo_actions_tab.dart:72-75`、`repo/repo_pulls_tab.dart:55-58`、`repo/repo_branch_sheet.dart:46-49`：`PagedController` + 各自 Text/ScrollController 均释放。
  - `repo/repo_settings_tab.dart:143-149`：`_name/_cname` 先 `removeListener` 再 `dispose`（initState 在 `:132-133` 加），`_descriptionValue` 等是纯字符串/列表无资源。
  - `issue_page.dart:245-254`：`_comments`、3 个编辑控制器、`_comment`、`_commentFocus`、`_scroll`、`_dialogBusy(ValueNotifier)` 全释放；`_takeCtrl`（:142-145）换绑前先 dispose 旧的。
  - `code_editor_page.dart:138-166`：`_controller.removeListener(_onEdit)`（:162）→ `_find.dispose()`（:163）→ `_controller.dispose()`（:164）；`_draftTimer?.cancel()`（:153）。
  - `workflow_dispatch_page.dart:184-198`：`_refDebounce?.cancel()`、`_workflows?.dispose()`、`_triggerRunner` 先 `removeListener` 再 dispose、`_ref/_inputs` 先 `removeListener` 再 dispose、动态生成的 `_formText` 全部 `removeListener + dispose`（:193-196），与 `:148-150` 和 `:309`（每个动态控制器创建时 `controller.addListener(_onFieldChanged)`）配对。
  - `action_log_page.dart:117-134`：`logs.addListener(_onLogsChanged)`（:120）↔ `:129` remove；`_logs.dispose/_jobs.dispose/_query.dispose` + `_debounce?.cancel()`（:128）。
  - `search/search_results.dart:82-87`：`_debounce?.cancel(); _input.dispose(); _results?.dispose();`；`search/search_discover.dart:149-157`：先 `_repoScroll.removeListener` 再 `_tab.dispose()` / `_repoScroll.dispose()` / `_feed?.dispose()` / `_issues?.dispose()`（`:115` 加监听）。
  - `notifications_page.dart:128-132`（`_search` removeListener+dispose，`:137` 加）；`new_repo_page.dart:88-96`、`new_issue_page.dart:117-124`、`new_release_page.dart:121-131`、`new_gist_page.dart:107-116`（三个控制器 removeListener+dispose，`_form.dispose()`，`_scroll.dispose()`）；`login_page.dart:93-97`（顺手 `_activeOAuthFlow?.cancel()`）；`gist_detail_page.dart:128-132`；`release_detail_page.dart:80-87`；`repo_tags_page.dart:365-369`；`drafts_page.dart:72-77`；`profile_page.dart:108-114`；`dashboard_page.dart:326-334`；`settings_page.dart:117-120`；`client_shell.dart:91-94`。
- 13 个"`extends State` 但无 `dispose()`"的文件**全部核实为无资源持有**（无 controller/timer/subscription）：`license_page`、`search/search_shared`、`repo_stargazers_sheet`、`issue/issue_comments`、`legal_text_page`、`view/widgets/settings/settings_group`、`file_preview_page`、`download_manager_page`、`about_page`、`settings_section_page`、`og_l_app`、`repo_page`、`network_page`（其中 `og_l_app.dart:61-223` 只有 `_cachedApp/_cachedSig` 缓存与 `didUpdateWidget` 重置，`:214-222`；`about_page.dart:920-972` 只有 `_quote/_loading`）。
- `settings_section_page.dart:66-73` / `settings_page.dart:138-142` / `code_editor_page.dart:179-183` / `notice_center.dart:633-636` 的 `addPostFrameCallback` 回调内都有 `mounted` 判断。

**B. `addListener` / `removeListener` 对账（脚本全量）**
- 对所有含 `State<` 或 `WidgetsBindingObserver` 的文件做 `\.addListener\(` vs `\.removeListener\(` 计数：仅 2 处不等，均核实为误报——`workflow_dispatch_page.dart`（adds 4 / rems 5，多的那个是被销毁的动态控制器 `c` 的 remove，属正确"先移再关"）；`anim_preload.dart`（+1 是 `_startImage` 里 `stream.removeListener(listener)` 的 abort 分支，见下）。

**C. `lib/surface/controller/**`**
- `notice_center.dart:588-604`（`_OgLNoticeHostState`）：`WidgetsBinding.addObserver(this)`（:591）↔ `removeObserver`（:601）；`OgLNoticeCenter.instance.addListener(_scheduleDrain)`（:594）↔ `removeListener`（:602）；`_bannerTimer` 在 `dispose`（:600）、`advance()`（:795-796）、下次展示前（:843）三处 cancel，只保留一个活计时器；`_scheduleDrain` 用 `_drainScheduled` 去重（:628-637）且带 `!mounted` 守卫；`advance()` 里对 messenger 做了 `messenger.mounted` 守卫（:802）。`OgLNoticeCenter`/`OgLAppLog` 都是 `ChangeNotifier` 单例（:122/:278），无 timer、无 stream；队列有上限（`maxPending=50`，:130、:200-205；`_history` 200 条，:215-217；`_entries` 2000 条 + 淘汰时同步 `_readIds.remove` ，`notice_center.dart:347-352`）；`_notifyCoalesced` 用微任务而非 Timer（:369-378）。`alertCount` 是 `ValueNotifier`（:305），单例存活到进程结束，不需要 dispose。
- `keyboard_guard.dart:38-52`：`FocusManager.instance.addListener`（:41）↔ `removeListener`（:49）；`addObserver`（:42）↔ `removeObserver`（:50）。`desktop_window.dart:96-114`：`windowManager.addListener(this)`（:103）↔ `removeListener`（:111），两边都有 `ogLIsDesktopPlatform` 守卫。`font_pick.dart:34-64`：`controller.dispose()` 在 `:64`。`font_loader.dart:107/_inFlight` 在 `whenComplete` 摘除（:213），`_loaded` 只记 id。
- `guard/startup_idle.dart:70-124`：`_armed/_draining/_finished` 状态机，`abort()`（:65-68）清队列；`_startWatching` 的 postFrame 只在 `!_armed` 时排一次；`_drain` 结束置 `_finished`，此后 `run()` 直接执行（:56-58）——不会无限重排。

**D. `lib/surface/view/**`**
- `motion/animations.dart`：`_OgLRevealState` 的 `_delayTimer`（:241）在 `dispose`（:261-266）和 `didUpdateWidget`（:254）cancel；`_OgLSliverRevealState` 的 `_c`（:744）在 `:766-770` dispose，且刻意用 `CurveTween().animate` 而非 `CurvedAnimation`（:779-781 注释）避免 build 期挂永久 listener；`AnimatedBlur` 是 `ImplicitlyAnimatedWidget`（框架管 ticker）。
- `shell/shell_slide.dart:41-48/78-81`：`_controller` 在 `initState` 预建、`dispose` 释放。`widgets/actions/scroll_aware_action.dart:160-163/187-203`：`controller` 换绑时先 remove 旧再加新（:190-194），`_curve?.dispose()` + `_anim.dispose()`（:200-201）。`anim_preload.dart`：`_queue/_running/_pending/_done` 全部有界（`_done` 上限 64，:328-331、:695-702；`register` 按 `maxJobs/maxBytes` 拒收，:416-423），`_startImage` 的 `ImageStreamListener` 在 `detachLater`（:638-653）或 `job._abort`（:667-674）里 `removeListener` 并对 `ImageInfo` 做 `dispose()`（:644），`_drain` 有 `_draining` 重入保护（:580-604）。`shader_warmup.dart:32-46` 是静态状态机 + 静态 `ValueNotifier`（进程级）。

**E. `lib/domain/gh/**`**
- `oauth/gh_oauth_webflow_io.dart`：`HttpServer.bind`（:53）在 `finally` 里 `await sub?.cancel(); await server.close(force: true);`（:193-194）；取消令牌 listener 在 `finally` 里 `removeListener`（:182-184）；`_exchangeToken` 的 `HttpClient` 在 `finally { client.close(force: true); }`（:288-290）；回调 `_respond` 用 `response.close().catchError`（:210）。无 timer 残留、无 stream 残留。
- `gh_client.dart`：不再自持 `HttpClient`（走 `NetTransport`，:566/:874），无 timer、无 stream 订阅；`paginate` 是 `async*`（:1008-1042），取消由语言运行时处理；`_Semaphore`（:516-547）无 timer，`release()` 直接转交许可（:534-543），不会丢许可。`gh_read_cache.dart` 只做 KV 读写的纯函数式逻辑，无 timer/stream。`repo_file_service.dart`：`_active` 在 `_run` 里 set（:1183）并在 `identical` 判定后清（:1188-1189）。
- `base/net/transport/io_net_transport.dart:68/73` 的 `HttpClient` 属进程级传输（无 `close()` 暴露，寿命 = 进程寿命，符合设计）；`IoDnsHttpClient`（:427-437）同理。

**F. `lib/domain/ix/**`**
- `ix_download.dart:1080-1093`：`dispose()` 里 `for token in _rangeTokens.values token.cancel()` → `_rangeTokens.clear()` → `_subscription?.cancel()`（订阅在构造函数 `:248` 建立）→ `_backend.dispose()` → `super.dispose()`；且 `_disposed = true` 置在最前（:1085），`_safeNotify`/`_notifyThrottled` 都判 `_disposed`（:1057/:1064）。`download/ix_download_backend_io.dart:333-337`：`_subscription?.cancel(); _events.close();`（广播 `StreamController` 在 `:31-32`），`_onUpdate` 有 `_events.isClosed` 守卫（:341）。`logs/ix_action_logs_http_io.dart:134-137/173-175`、`presign/ix_presign_io.dart:83-85`：HttpClient 均 `finally { client.close(force: true); }`；日志读体还有 `response.timeout(...)`（:116-121）。唯一缺口是缺陷 #2（engine 的 close）。

**G. `lib/base/**`**
- `net/transport/net_read_cache.dart:168-173`：LRU 有界（`maxEntries=64`）+ `maxAge` + `_generation` 防回写；`base/net/transport/net_dns` 的 `DnsCache` 有 `maxEntries=512` 与过期清理（`net_dns.dart:665/690-720`）；`net_dns_platform_io.dart:54-84`：`Timer? timer` + `StreamSubscription? subscription` 在 `finally` 里 `timer.cancel()` / `await subscription?.cancel()` / `socket.close()`；`base/disk/disk_cache.dart` 的 `_KeyedMutex._tails`（:81-106）在 `finally` 里按 identity 移除（:102-104），`prune()`（:433+）有界；`disk_journal.dart` 无 timer（纯 `Future` 串行链，:183-400）；`kernel/log/og_l_log_file_io.dart`：`_sink` 切换前 `close()`（:53-60、:200-208），`_flushTail` 队列化 `flush`（:87-96），`close()` 先等 `_flushTail`（:122-136）——sink 有唯一归属。

**H. `lib/mod/**`**
- `mod_sandbox.dart:431-604`：`finish()`（:461-473）里 `timer?.cancel()`（:465）、`_isolate?.kill(Isolate.immediate)`（:467）、`inbox.close()`/`errorPort.close()`（:470-471）、`completer.complete`，且 `completer.isCompleted` 守卫贯穿各处；`_forceFinish` 走同一 `finish()`（:475-481）；`Isolate.spawn` 返回后若 completer 已完成则立即 `spawned.kill(...)`（:593-597）。`modSandboxEntryMain`（:766-805）里 `inbox.listen` 的 `inbox.close()` 在 `whenComplete`（:797-799），随 isolate 退出回收。`mod_host.dart:340-345`：`dispose()` 幂等（`_disposed` 守卫 + `super.dispose()`），各方法入口检查 `_disposed`（:149/231/262/287/309）。`view/mod/mod_ui_bridge.dart` 全是 `StatelessWidget`，无资源。

**I. 两条"看着像、其实没问题"的（附注，勿再报）**
- `main.dart:552-556 / 629`：`Timer? runtimeGateTimer` 声明（:552）→ `stopBackground: () => runtimeGateTimer?.cancel()`（:556）→ `Timer.periodic(30s)` 赋值（:629）。因为完整性校验是通过 `OgLStartupIdle.run` 延后 ≥600ms 执行的（:553-559），到它调用 `stopBackground()`（:745 / :758）时 `:629` 早已执行，顺序**当前是安全的**；`rg` 确认 `Timer.periodic` 在 `lib/` 仅此一处 + `domain_bridge.dart:246`（同样"不得自停"的设计，:242-244 有明确注释）。若要加固，可把 `runtimeGateTimer` 提为字段式句柄并让 `stopBackground` 之后置 null——不是缺陷。
- `surface/pages/og_l_app.dart:73-208` 的 `_cachedApp/_cachedSig`：缓存的是**同一个 MaterialApp 实例**（:133-135），签名变了就整体替换（:206-208），旧实例随元素树重建被正常 unmount/dispose（新 `OgLNoticeHost` 会重新 `addListener`，旧的已在 `dispose` 摘除）。

---

## 3. 最值得先修的 3 件

1. **缺陷 #1 · `PagedController._recentPage` 无界增长**（`paged_controller.dart:57 / 246-248 / 318-325`）
   唯一的"会随时间单调增长、且没有上限也没有淘汰"的进程级结构，而且是**用户最容易触发**的路径（每个目录/分支一条键）。修法很小：写入前按 `_kPageCacheTtl` 清过期 + 加 `maxEntries` 上限即可，与同仓 `CacheTransport` 完全同款。

2. **缺陷 #2 · `DownloadEngine.close()` 零调用 / 分片下载 `HttpClient` 从不关闭**（`download_engine.dart:108-109`、`range_download_io.dart:394-399`、`ix_download.dart:1080-1093`）
   契约里有、实现了、**没人调**——是明确的"资源释放链路断了一环"。一行修复（`_engine?.close()` 放进 `dispose()`），同时把"engine 归 manager 所有"的所有权写进注释，防止以后有人注入共享 client 又被 force close（注意 `_owned` 已经做了这个区分）。

3. **缺陷 #4 · 字体下载无读超时导致 `_inFlight` 永久占位**（`font_loader.dart:156-174` + `:107 / 211-213`）
   与 #1/#2 的"缓慢性内存增长"不同，这条在弱网/挂起镜像下会**直接让"设置 → 字体"永久卡在加载中且重试无效**（`ensureLoaded` 复用同一个永不完成的 Future）。补三处 `.timeout(...)` 即可；同仓 `ix_action_logs_http_io.dart:113-128` 已有现成写法可照抄。

---

## 4. 计数

- 缺陷表条目：**5**（P0: 0 / P1: 0 / P2: 5，其中 #5 为 P2-低）
- 已核实无缺陷的核查面（带行号）：**9 组**（A–I），覆盖 60+ 个文件
- 全量机械对账脚本（未改动仓库，临时脚本在 `/tmp`）：
  - controller/focus/scroll/ticker 字段 vs `dispose()`：命中 14 个文件 → 逐一核实**全部误报**（0 真实遗漏）
  - `extends State<` 但无 `dispose()`：13 个文件 → 全部核实为无资源
  - `addListener` vs `removeListener`（State/Observer 文件）：仅 2 个文件数量不等 → 均为误报
  - `Timer`（含 `Timer.periodic`）出现点：`action_log_page:259`（cancel@:128）、`code_editor_page:171`（cancel@:153）、`search_results:91`（cancel@:83）、`workflow_dispatch_page:171`（cancel@:185）、`notice_center:844`（cancel@:600/:795/:843）、`animations:283`（cancel@:263/:254）、`domain_bridge:246`（进程级、设计上不自停）、`main:629`（见 I）、`net_dns_platform_io:73`（cancel@:81）、`mod_sandbox:577`（cancel@:465）—— 9/10 成对，1 个（main）顺序安全
  - `StreamSubscription` / `.listen(`（lib 全域）：4 处 → `mod_sandbox:513/563/779`（端口 close/isolate kill 收尾）、`ix_download:248`（cancel@:1090）、`ix_download_backend_io:26`（cancel@:334）、`gh_oauth_webflow_io:102`（cancel@:193）—— 全部成对
  - `HttpClient(` 自建点：`gh_oauth_webflow_io:224`（close@:289）、`font_loader:156`（close@:191）、`ix_presign_io:92`（close@:84）、`ix_action_logs_http_io:179`（close@:136/:174）、`io_net_transport:68/429`（进程级）、`range_download_io:24`（**close 方法存在但 0 调用 → 缺陷 #2**）
- 仓库改动：本次审计**未写入仓库任何文件**（所有分析脚本只落在 `/tmp`，报告只落在 `/var/minis/workspace/audit15/`）。说明：`git status` 里 `lib/surface/pages/settings/settings_about_part.dart` 与 `lib/surface/surface_bridge.dart` 各有 1 处未提交改动（`login` 提前取值、`await setSafTreeUri`、`PagedController.clearCaches()` 泛型写法），**均为审计开始前就存在的改动，不是本次产生的**；本报告引用的 `surface_bridge.dart:700` 行号与当前工作区一致。
