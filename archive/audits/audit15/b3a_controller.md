# 批 3-A 审计报告 · `lib/surface/controller/**`

- 范围：`lib/surface/controller/**` 全部 35 个 Dart 文件、6550 行：state 5 / feedback 9（含 `haptics.dart`，任务清单把它记为 guard 的第 9 个，实际位于 `feedback/`）/ format 3 / theme 1 / guard 8（accel、app_update、back_guard、permission_selftest、star_signal、startup_idle、token_exit_warning、token_scanner）/ system 5 中仅 `system_notifier.dart` 在根级（其余 4 个系统相关逻辑分布在 notice_center/font_loader/permissions/keyboard_guard）/ 根级 9（notice_center、permissions、system_notifier、font_loader、font_pick、desktop_window、keyboard_guard、shortcuts、og_l_diagnostics）。
- 方式：只读静态审计（未改动仓库任何文件；未运行 Flutter 测试，`dart` 在本沙箱无法启动，`replaceAll` 语义按 Dart SDK 文档判定）。行号均为 `nl -ba` 实测行号（当前工作树状态）。
- 消费侧交叉验证：对每个公开符号在全 `lib/` 做 `rg -w`，区分「被页面/装配层真实消费」与「零调用」。

---

## 1. 缺陷表

| # | 文件:行 | 现象与证据 | 影响 | 严重度 | 建议修法 |
|---|---|---|---|---|---|
| 1 | `feedback/file_preview.dart:128-129`（被 `pages/repo/code/repo_code_tab.dart:583` 消费） | `ogLCanEditAsText` 写的是 `kind != image && kind != audio`，因此 `OgLPreviewKind.unknown`（`.zip/.pdf/.bin/.docx/.mp4/.woff2` 等一切未登记扩展名）返回 **true**。注释（同文件 124-127 行）明确说「位图/音频等二进制按文本解码会产出乱码，保存后即用乱码覆盖原文件，必须拦在入口」，但白名单只覆盖了 2 类。`repo_code_tab.dart:583/586/587` 直接用它启用「在编辑器中打开」。二进制内容在 `file_preview_page.dart:375` 用 `utf8.decode(bytes, allowMalformed: true)` 解码 | 用户对二进制文件选「在编辑器中打开」→ 看到乱码 → 保存 → **用乱码覆盖仓库里的原文件**（依赖 git 历史才能找回）。属于数据损坏路径，正是该函数声称要拦住的 | P1（按「数据丢失」口径可上调 P0） | 改成**白名单**：`kind == svg || kind == xml || kind == unknown` 中的 unknown 必须再按扩展名判文本类；给 `OgLPreviewKind` 增加 `text` 一类（或用扩展名白名单 `txt/md/json/yaml/dart/...`），`unknown` 一律视为二进制不可编辑。并补单测锁住 `ogLCanEditAsText(unknown) == false` |
| 2 | `notice_center.dart:702-764`（关键行 728、759-761、762-763） | `_presentAmbient` 结尾立即 `_showing = false; addPostFrameCallback(_drain)`（762-763）。下一条待展示通知在**下一帧**就被 `_drain` 取走并先执行 `messenger.clearMaterialBanners()`（728），把刚显示的那条直接抹掉。`_bannerTimer` 的 4 秒驻留（759）只对**最后一条**生效 | 队列里连续 ≥2 条横幅时，前面的每一条可见时间约 1 帧（≈16ms）→ 用户实际只看到最后一条。启动期同时上报 2 条权限自检 warn（`permission_selftest.dart:151`）+ 动画关闭提示（`main.dart:225`）+ 信任告警时，**大部分告警被静默吞掉**，与「不允许静默」的设计目标相反 | P1 | 让 `_showing` 在横幅存活期内保持 true：把下一轮 `_drain` 从 `_bannerTimer` 回调里触发（先 `clearMaterialBanners()` 再 drain），手动关闭按钮与计时器都要推进队列；或给 `_drain` 加「上一次横幅展示时间 < 4s 则先排队」的节流 |
| 3 | `state/action_runner.dart:100-109`（消费点 `pages/workflow_dispatch_page.dart:93/444`） | `action().timeout(timeout)` 超时后抛 `TimeoutException`，`finally` 把 `_busy = false`（107）。`.timeout` **不会取消**底层 Future，原写请求仍在服务端在途 | 弱网下 `dispatchWorkflow`（默认 20s）超时 → busy 复位 → 用户再点 → **同一工作流被触发两次**（重复构建/重复发布）。`run()` 也无法告诉调用方「超时但可能已成功」 | P1 | 超时分支不要立即放开重入：把 outcome 保留为 `timeout` 并让调用方先「核对结果（查 runs 列表）再决定是否重试」；或在 Timeout 后继续持有 busy 直到原 Future 落地（`whenComplete`）再发一次完成通知；至少给 `ActionRunner` 增加 `onLateResult` 回调 |
| 4 | `notice_center.dart:140-152` | 去重同时查 `_pending`（140-144）与 `_history.take(20)`（148-152），**无时间窗、无严重级区分**；命中即在 137-144 行「直接 return」，连 `OgLLogFile.line`（155）也不执行 | 同一会话内第 2 次真实发生的同名事件（例：两个文件下载失败、`title/detail` 相同；或用户已点掉 critical 弹窗后错误再次发生）**既不展示也不落盘**，日志缺失 → 事后无法回溯「发生了 N 次」 | P2 | 去重只针对「正在展示/刚展示 N 秒内」；命中时改为计数（`_pending` 元素加 `repeat` 字段）并把「重复 N 次」写进磁盘日志；critical 不建议去重或至少不要压掉落盘 |
| 5 | `notice_center.dart:581-601` | 后台分支：队首通知若不属于系统投递（`inAppOnly`，或普通 info/warning 且 delivery=auto）→ `requeueFront` 后 `return`（598-600）。它重新压到**队首**，后续可系统投递的 critical 永远到不了（每次 drain 都取到同一条再放回） | 后台时若队列前面有一条普通提示、后面跟着一条 critical，critical 会被「队首阻塞」，直到回前台才展示：切后台后「严重错误/下载完成」系统通知丢失 | P2 | 后台分支不要 `requeueFront + return`：把不可系统投递的项**转移到单独的 `_deferred` 列表**（回前台再合并），循环继续取队首直到队列空 |
| 6 | `notice_center.dart:759-761` | 横幅计时器直接对捕获的 `messenger` 调 `clearMaterialBanners()`，没有 `messenger.mounted` 判断（对比 `notifier.dart:99` 已有 mounted 守卫） | 宿主/信使在 4 秒内被卸载（主题/语言切换导致 `MaterialApp` 重建、测试里 pump 掉宿主）时，回调打在已 dispose 的 `ScaffoldMessengerState` 上 → `setState after dispose` 断言 | P2 | `if (mounted && messenger.mounted) messenger.clearMaterialBanners();`，并顺手推进队列 |
| 7 | `state/paged_controller.dart:220-227` | 在途时 `refresh()` 把 `_refreshQueued = true` 后 `return Future<void>.value()`，调用方 `await` 立刻完成 | `RefreshIndicator.onRefresh` 的下拉圈立刻消失而真正刷新还在跑（`AsyncController` 的 b1c #3 修的是同一类问题，见 `async_controller.dart:60-66` 注释）。用户以为「刷新没反应」 | P2 | 排队时返回一个 `Completer<void>.future`，在 `_load` 的 finally 重放完下一轮后 complete（或把重放的 future 链上去） |
| 8 | `state/paged_controller.dart:272-273` 与 `308-313` | reset 分支在请求**之前**就写 `_page = 1; done = false`（272-273）；失败路径（308-313）保留旧 `items`（设计如此）但**不恢复** `_page`/`done` | 刷新失败后 `items` 仍是第 1..N 页，而游标回到 1：下一次滚动到 `loadMore()` 会重复请求第 1 页（有 `keyOf` 时被去重成空），要点两次「加载更多」才拿到新数据；无 `keyOf` 的列表会插入重复行 | P2 | 请求前把 `prevPage/prevDone` 存起来，成功后丢弃、失败时在 catch 里回滚；或改成先把新页缓存在局部变量、成功后再 bump `_page` |
| 9 | `state/paged_controller.dart:261-269` | `force && onManualRefresh != null` 的 `catch` 里 `loading=false; error=...; _notify(); return;` —— 直接 return，**不走 314-322 的 finally**，因此 `_refreshQueued` 不会被重放（排队的那次刷新被丢）。且这里的失败没有置 `_everFailed = true`，而 `_shouldForce`（204）只看 `_everLoaded || _everFailed` | ① 若 `invalidateReadCache()` 抛错，期间排队的用户刷新静默消失；② 首次加载在 onManualRefresh 处失败后 `_shouldForce` 仍为 false → 下一次 `refresh()` 以 `force=false` 进入，可能命中 6 秒旧快照而不回源 | P2 | 失败路径也置 `_everFailed = true`，并在 return 前执行 `if (_refreshQueued) { _refreshQueued = false; unawaited(refresh()); }`（或统一在 finally 里收口） |
| 10 | `state/paged_controller.dart:232-234` | `_load` 开头 `if (_disposed || loading) return;`。`loadMore()` 在 loading 期间直接返回，不排队 | 首屏加载中用户已经滑到底触发 `loadMore` → 该次请求被丢弃，需要再滑一次才能续页（无限滚动列表需额外一次手势） | P2 | 与 `refresh` 同口径：在途时置 `_loadMoreQueued` 并在 finally 重放一次（或在 `loading` 期间禁用滚动触发并在结束后自动补） |
| 11 | `state/async_controller.dart:184-190`（另有 `171-173`、`246-258`） | 旧世代回写分支：`_loading = false;`（187）然后 `_replayQueuedReload(); return;` —— 没有 `_notify()`，且无条件是「清别人的 loading」。调用方典型写法是 `reset()`（246-258，已把 `_loading=false`）后立即 `load()`（已把 `_loading=true`）：此时旧请求落地会把新请求的 `_loading` 清成 false，此时 `_loading==false` 又允许第三次 `load()` 并发进入，且这两次同属新世代（`load()` 不增 generation），后到的旧数据可能覆盖新数据 | 当前 `AsyncController.reset()` 在 `lib/` **零调用者**（见 §4），缺陷处于潜伏态；一旦按注释接到「切目录」场景即出现「转圈标志丢失 / 两次并发 / 旧数据覆盖新数据」 | P2（潜伏） | 旧世代分支不要动共享的 `_loading`：用「请求票据」`_activeTick`（每次 `load()` 自增），只有 `ticket == _activeTick` 才允许改 `_loading` 与 notify；`reset()` 语义下所有在途票据自然作废 |
| 12 | `state/async_controller.dart:171-173` 与 `246-250` | debounce 期间发现 `gen != _generation` 时直接 `return`：这个 `return` 在 `try` 内、走 `finally`（179-183 仍等满 `minLoadingDuration`）之后**跳过 187-189 行的 `_replayQueuedReload()`**。而 `reset()`（248-250）特意把排队刷新从 `_reloadQueued` 搬到 `_reloadQueuedAcrossReset` 以期「换代后仍重放」 | `reset()` 发生在 100ms 防抖窗口内时，排队中的刷新**永久丢失**（`_reloadQueuedAcrossReset` 残留 true 直到下一次 `load()` 覆写）→ 页面停在空态 | P2（潜伏，需 reset 被接线） | 把 `_replayQueuedReload()` 放进 `finally`（判 `_disposed`），或者把 171-173 的早退改成与 184-189 同一出口分支（先清票据再 replay） |
| 13 | `state/async_controller.dart:210-213` | `_everLoaded = true` 写在 `finally` 里，**失败也置位**；`loadIfNeeded()`（135-140）以 `_everLoaded` 为闸门；同时 `hasLoaded => _loadedOk`（103）却是「成功过」的语义，两者口径不一致 | 首次加载失败后同一实例再调 `loadIfNeeded()`（页面复显 / tab 切回 / `didChangeDependencies`）一律被跳过，只能靠用户手点「重试」 | P2 | `finally` 里改成 `if (loadError == null) _everLoaded = true;`，或 `loadIfNeeded` 判 `_loadedOk || (_everLoaded && _error != null)` 时允许重试 |
| 14 | `state/form_controller.dart:232-235`（另有 `123-137`、`143-149`、`221-229`） | `markClean()`、`setFieldError()`、`clearSubmitError()`、`reset()` 在 `lib/` 外**零调用者**（只在 `test/surface/statekit_controller_test.dart` 出现）。四个消费页（`new_release/new_issue/new_gist/new_repo_page`）从未调用 `markClean` | ① `dirty`（104）在保存成功后永不复位 → 页面若在提交成功后不立即 pop，`PopScope(canPop: !_form.dirty && !busy)`（`new_gist_page.dart:162` 等）会一直弹「放弃修改」确认 → **误判有未保存改动**；② `setFieldError` 若本意是给页面手写字段错误用，现在死掉 | P2 | 成功提交后由页面调 `_form.markClean()`（或 `submitForResult` 在 `FormSubmitOk` 分支自动 232 行等价操作）；`reset/markClean` 要么接线并补消费点，要么删掉减少误导 |
| 15 | `state/selection_controller.dart:57-68` | `select()` / `deselect()` 在 `lib/` 外零调用（`drafts_page.dart` 只用 `toggle/toggleAll/exitMode/retainExisting/isSelected/count/hasSelection`） | 死 API；且 `select()` 不改 `_selectionMode`（注释说不改），若日后接线会出现「有选中但未进选择态」的不一致态 | P2 | 保留则补单测并显式文档差异；否则删除 |
| 16 | `system_notifier.dart:175-198`（关键 179） | `_permissionChecked = true` 写在 `requestNotificationsPermission()`（194）**之前**；而 `show()` 唯一入口来自 `notice_center.dart:633`（后台 critical / allChannels 时触发） | Android 13+ 首次系统通知若恰好发生在**后台**（宿主离开前台才会走 `_emitSystemNotice`），此时 `requestNotificationsPermission()` 无法弹窗直接返回 false，标志却已钉死 → **此后整个进程生命周期**通知权限再不会被请求，`available` 仍为 true，所有后台系统通知静默 no-op | P2 | 把标志置位放到请求成功/已授权之后（或用 `areNotificationsEnabled()` 二次判定）；请求失败/后台场景不置位，下次前台再试；同时把失败留痕 |
| 17 | `font_loader.dart:202-214`（另 98 行家族名） | `ensureLoaded` 以 `font.id` 做「已加载/在途」判定，家族名固定 `custom:<id>`；而本地导入的 id = `sha1(路径)`（`settings_fonts_part.dart:155` 传 `source: picked.path`，`221-222` 算 `sha1` 前 16 位） | 用户把同一路径下的字体文件换成新版本后「重新导入」：`_registerPickedFont` 覆写了磁盘文件，但 `_loaded` 已含该 id → `ensureLoaded` 立即返回，**引擎仍用旧字形**，界面字体看起来没变（重启才生效） | P2 | `_loaded` 同时记录内容指纹（如字节 sha1/长度+mtime），不同即用**新家族名**（`custom:<id>:<fingerprint前6位>`）重新 `FontLoader.load()` 并让主题重编译；或在删除/重导时 `_loaded.remove(id)` |
| 18 | `permissions.dart:207-224`（另 347-368） | `requestStorage` 的循环对每个候选都调用 `_requestOf`，`granted` 才 `break`；Android 的候选恒为 `[manageExternalStorage, storage]`（324-333） | 用户拒绝/未授权第一个后立刻请求第二个：Android 11+ 会先跳「所有文件访问」系统设置页，返回后再弹传统存储权限窗（Android 13+ 上该权限恒 denied 且无弹窗），体验为「点一次弹两次/跳两次设置」 | P2 | 按 `Permission.status` 先判断，已 `permanentlyDenied`/不支持的直接跳过；或改成「先查状态、只有 denied 且可请求的才 request」；对 Android 13+ 直接只走 `manageExternalStorage` |
| 19 | `guard/token_exit_warning.dart:58-63`（另 95-99） | 白名单只判 host，不判 scheme：`http://github.com/...` 或 `http://raw.githubusercontent.com/...` 会 `return true` 直接放行 `Authorization` 头 | 令牌（PAT）明文经 HTTP 发送（若用户环境被中间人/被代理降级）；与「令牌不出设备/不明文」的安全口径相悖 | P2 | 加 scheme 判断：仅 `https` 放行；非 https 一律走警告（或直接拒绝） |
| 20 | `guard/back_guard.dart:83` | `now.difference(armedAt) <= exitWindow` 对负差值也为真 | 两次按键之间系统时钟被回拨（NTP 校时、用户改时间）→ 第一次按返回就直接退出应用（`client_shell.dart:196-213` 会走 `exit`） | P2 | 条件改为 `!now.isBefore(armedAt) && now.difference(armedAt) <= exitWindow` |
| 21 | `guard/startup_idle.dart:96-119` | `.timeout(_kTaskTimeout, onTimeout: ...)` 只放弃「等待」，不取消任务；循环随即 `await _kYield` 进入下一项 | 某一项卡住 120s 后，它会与后续项**并行**执行，破坏「串行错峰」这一设计目标（启动期反而同时抢 UI/raster 线程） | P2 | 超时后不再自动继续，而是记告警并 `abort()` 或把剩余任务延后到下次空闲；或给任务加协作式取消（`CancellationToken`） |
| 22 | `keyboard_guard.dart:114-125` | 节流分支（120-123）里也执行 `_lastMetrics = line`，把「因节流而没落盘」的形态标记成「已记录」 | 最终稳定下来的窗口指标可能**永远不进日志**（高频跳变期间的中间态与最终态都被去重掉），黑匣子数据缺失 | P2 | 节流命中时不更新 `_lastMetrics`（改为 `_pendingMetrics = line`），并挂一个 1 秒后的补记 timer（或下次 metrics 事件时若与 `_lastMetrics` 不同则落盘） |
| 23 | `og_l_diagnostics.dart:28` | `text.replaceAll(RegExp(...), r'$1_***')`。Dart 的 `String.replaceAll(Pattern, String)` **不做 `$1` 捕获组展开**（无 `replaceAllMapped` 才支持） | 脱敏结果变成字面量 `$1_***`：不会泄露明文（整段被替换掉了），但丢失前缀信息（`ghp_***` / `github_pat_***` 全变成同一写法），排查时无法区分令牌类型 | P2 | 改用 `replaceAllMapped(m, (mm) => '${mm[1]}_***')` |
| 24 | `theme/theme_compiler.dart:59-73`（关键 62、71） | `dynamicScheme.harmonized()` 在缓存命中判断**之前**每次调用都会重算（62）；缓存键里的 `_cachedFontReady`（71）用 `isLoaded(uiFontId)`，对 `mixed` 恒为 false（`mixed` 不进 `_loaded`，`_uiFontFamilyOf` 136-138 无条件返回等宽族），而 `mixed` 的中文回退（147-156）取决于 `isLoaded(notoSerifSc)` —— 该状态没进缓存键 | ① `mixed` 路线下若思源宋体在主题编译之后才注册成功（其它路径触发 `ensureNotoSerifSc`），当前缓存主题不会回退到宋体，中文会继续走平台字体，直到别的设置项变化；② 每次 `themeFor` 都多算一次配色调和（无谓开销） | P2 | 把 `fontFallback` 的输入（`isLoaded(notoSerifSc)`）加入缓存键；`harmonized()` 仅在建缓存时计算并比对 `_cachedDynamic` 的 `primary` 等字段，或先比较 `dynamicScheme` 再 harmonize |
| 25 | `format/path_rules.dart:76-79`（另 123-130） | `final String input = raw.trim();` 会静默去掉首尾空白（含全角/半角空格）后通过校验；客户端的实际输入与通过校验的路径不一致。同时 `_validateSegment` 里 `segment.endsWith(' ')`（125-127）不可达（已 trim + split） | 用户输入 `" docs/a.md"` 被当作合法 → 实际创建路径被静默改写；「禁止空格」的检查对**末尾空格**是失效的 | P2 | 不要 `trim` 后再校验：先判 `raw != raw.trim()` 直接报 `pathSpace`/提示；保留 `_validateSegment` 中的防御（去掉不可达分支或改为 `!=` 判断） |
| 26 | `format/gh_format.dart:99-108` | `ghSizeText` 只有 B/KB/MB 三档，`>= 1GB` 时输出 `1024.0 MB` 以上 | 大 Release 附件（GB 级）显示为 `2048.0 MB`，可读性差 | P2 | 增加 GB 档（`>= 1024*1024*1024` 用 1 位小数 GB） |
| 27 | `notice_center.dart:62-71`（另 587、602-605） | `OgLNoticeDelivery` 的 `inAppOnly`/`allChannels` 全项目**零传入**（所有 `report` 调用都用默认 `auto`）；`_drain` 里的 `inAppOnly` 判断（587）因此恒为 false，`allChannels` 分支（589、602）恒不可达 | 注释声称「`inAppOnly` 的语义是只应用内」，实际一段不可达代码；「下载完成 / 长时间任务结束要三通道」这一需求目前**没有调用点落地**（后台只能靠 critical）→ 用户把应用切后台等下载时收不到完成系统通知 | P2 | 给下载完成等场景显式传 `delivery: OgLNoticeDelivery.allChannels`；或若确实不接线，删除枚举/分支避免误判「已经支持」 |
| 28 | `notice_center.dart:196-198` 与 `576-599` | `requeueFront` 有意不 `notifyListeners`（避免回环）。`_drain` 在后台分支 requeue 后 `return`，**不再调度 drain** | 与 #5 叠加：后台队列里可系统投递的项在第一次 requeue 之后必须等前台或有新通知才继续（#5 的修法可一并解决） | P2 | 同 #5：后台用局部循环/延迟队列把可投递项一次排空 |
| 29 | `feedback/link_opener.dart:70-82` | `openExternalLink` 对不在白名单的协议（`javascript:` / `file:` / `intent:`）返回 false（33-39）；`openLinkOrCopy` 随即把该 URL **复制到剪贴板**并提示「已复制链接」 | 恶意/异常链接被塞进用户剪贴板（可被其它应用读取/误粘贴）；也误导用户「复制了就能打开」 | P2 | 区分「协议被拒」与「系统打开失败」：前者直接提示「链接不受支持」不复制；只有后者才回退复制 |
| 30 | `feedback/error_presenter.dart:113-130` | 关键词兜底用 `lower.contains('401')`、`'403'`、`'auth'`、`'token'`、`'404'` 之类的**裸子串**匹配任意异常的 `toString()` | 未知异常文案里含 `token`/`auth`（如 `StateError('token vault locked')`、路径里带 404/401 的字符数）会被翻译成「没有权限 / 请检查令牌」→ 误导用户去改令牌（高概率误判） | P2 | 子串匹配加边界（优先用 `RegExp(r'\b(401|403)\b')`），并去掉 `auth`/`token`/`permission` 这类宽词（`OgLError.userKey` 与类型判定已覆盖真实认证异常） |

> 说明：表中 #11/#12 依赖 `AsyncController.reset()`，该 API 当前无调用者（见 §4），故记为「潜伏」；其余均可在现有调用路径上触发。

---

## 2. 已核实无缺陷（避免误报）

| 位置 | 核实结论 |
|---|---|
| `state/paged_controller.dart:57/70/108-111/150-153` | 进程级快照缓存 + `_cacheEpoch` 世代：切号 `clearCaches()` 自增后，旧实例读写快照均被禁（`_snapshotEligible`）；空结果不写快照（300 行）避免「刷新后一直空白」；TTL 6s 与 `done/_page` 一并恢复，逻辑自洽 |
| `state/paged_controller.dart:166-186` | `_appendDeduped` 维护 `seen` 集合且保留原位置，不会把已在列表的条目再插入（Hero 同 tag 崩溃的前提被消除）；`keyOf` 返回 null 时该项照常加入，行为符合注释 |
| `state/paged_controller.dart:282-322` | 过期响应（`generation != _generation`）在成功/失败两条路径都立即丢弃；`loading=false` 与 `_refreshQueued` 重放放在 `finally`，不会漏复位；`onManualRefresh` 等待前先置 `loading=true`（256）避免两个刷新并发写 `items` |
| `state/async_controller.dart:121-132` | `dispose()` 置 `_disposed`，`_notify` / `load` / `_replayQueuedReload` / 过期分支全部先判，无「dispose 后 notifyListeners」断言 |
| `state/async_controller.dart:191-209` | 失败不吞：写入 `_error` 且只在 `loadError != null` 分支，成功分支清 `_error`；`softError`（117）与 `failureMessage`（110-113）互斥口径正确（有旧数据→软错误；无数据→硬失败），刷新失败保留旧数据 |
| `state/form_controller.dart:179-218` | 防重入（`_busy`）与提交世代自增（187）配合：`reset()`（222）作废在途结果并复位 `_busy`；`onSubmit` 抛异常被 `on Object catch` 收口成 `FormSubmitFailed` 不上抛；本地校验失败不发请求（185） |
| `state/form_controller.dart:152-168` | `validate()` 用 `_mapEquals` 判定是否变化，未变不 notify，避免无畏重建；`fieldErrors` 返回 `unmodifiable` 视图，外部不可改内部状态 |
| `state/action_runner.dart:80-84` | `_disposed \|\| _busy \|\| busyGuard()` 三重防重入，`_busy=true` 在 `await` 之前；`onError` 在超时/异常/业务失败三条路径都恰好调用一次；`finally` 复位 `_busy` 且 `_notify` 有 disposed 守卫 |
| `state/selection_controller.dart:101-111` | `retainExisting` 返回剔除数且仅在有剔除时 notify；`drafts_page.dart:90` 已真实调用，与列表刷新同步 |
| `notice_center.dart:164-169/178-181` | 队列上限 50 优先丢最旧的 info/warning、全 critical 时丢最旧；历史环 200 条 `removeLast`；内存有界 |
| `notice_center.dart:284-285/395-449` | `_readIds` 在条目被环形淘汰时同步移除（284-285），不会单调增长；`markRead/markUnread/markAllRead/clear` 都会 `_recountAlerts()` 并 notify，`alertCount` 口径 = 未读且非 info（与 `dashboard_page.dart:576` 的 ValueListenableBuilder 一致） |
| `notice_center.dart:358-360/370-383` | `failure()` 只与上一条完全相同的 message 去重（落盘去重），`_firstFrame` 跳过本文件/error_presenter/flutter 帧并截断 160 字符，不会把堆栈整段写盘 |
| `notice_center.dart:522-538/562-571/645-699` | 宿主 `initState/dispose` 成对增删 listener 与 observer、取消 `_bannerTimer`；`_scheduleDrain` 以 `_drainScheduled` 去重并在帧末 drain；critical 弹窗走 `navigatorKey.currentContext`，`navigatorKey` 未就绪时降级横幅并留盘；`whenComplete` 复位 `_showing` 再续排；同步 throw 也被 catch 兜住（689-698） |
| `notice_center.dart:707-720` | `messenger == null` 时 `requeueFront` + 复位 `_showing` + 有界重试 60 次，不会永久停摆也不会每帧空转 |
| `notice_center.dart:774-792/795-809` | 两个 sink 只放行 warn/error 并带上事件码/主题；warn→warning、danger→critical 的映射与严重级枚举一致 |
| `system_notifier.dart:124-166` | `_ensureInit` 真正单飞（`_initFuture ??= _doInit()`），`finally` 清栅栏，失败后 `_initialized` 保持 false 可重试且 `_doInit` 开头复位 `_unavailable`；异常一律被 catch 成日志不入上层 |
| `system_notifier.dart:37-39/90-122` | 插件懒创建（避免启动期初始化）；`_notificationDetails` 按 `defaultTargetPlatform` 一一对应 `_initializationSettings`，不会出现「只填 android 导致 iOS/桌面抛错」（该修复有注释与代码对得上） |
| `permissions.dart:145-172` | `_mapStatus` 把 granted/limited/provisional 归一为 granted、restricted→unsupported、其余→needsUserAction；`_statusOf/_requestOf` 全部 try/catch，绝不外抛（与文件头承诺一致） |
| `permissions.dart:402-445` | 桌面网关 `canOpenSettings=false`、全部 `notRequired`，`platformLabel` 的 switch 覆盖所有 TargetPlatform 分支（含 fuchsia 兜底） |
| `font_loader.dart:113-122/135-147` | 落盘缓存键区分内置 id 与自定义 source 哈希（修掉了 `pending` 串台），命中缓存还做 `_looksLikeFont` 魔数校验，损坏缓存会删掉重下 |
| `font_loader.dart:165-186` | 下载有 64MB 上限、逐块累计、`.part` 写入后 `rename`（原子落盘）、失败只留日志继续镜像；`HttpClient` 在 finally 里 `close(force:true)`，无连接泄漏 |
| `font_loader.dart:287-338` | 私有字体目录 Future 缓存 + 失败不缓存（identical 判断）；候选链 HOME → /data/local/tmp → cwd，每个候选都用「建目录 + 写探针 + 删探针」实测，失败换下一个，全失败抛 `FileSystemException` |
| `font_pick.dart:29-82` | `context.mounted` 先行判断；`TextEditingController` 在 finally 里释放（取消/空输入两条早退不再泄漏——与注释一致）；扩展名/存在性校验抛明确错误 |
| `guard/token_scanner.dart:82-132` | 长前缀优先排序 + `coveredAt` 防止 `sk-ant-` 与 `sk-` 双计；`kOgLTokenMinBody=16` 过滤示例文本；PEM 私钥与 JWT 单列判定；结果 `toSet()` 去重后按行/列排序；只输出前缀+行列，不含明文 |
| `guard/accel.dart:185-206/228-235/238-268` | 持久化通道地址与运行时前缀走同一套 `ogLValidateAccelBaseUrl`（`fromJson` 与 `ogLAccelPrefixesFor` 各校验一次）；拒绝明文 http、CJK、空格、无 host；`ogLAccelCandidates` 不从空 base 造前缀（杜绝「伪装成加速的直连」） |
| `guard/permission_selftest.dart:102-178` | `describe()` 全程 try/catch，失败也产出 report 并上报 `OGL-PERM-000`；逐项 `codeOf` 事件码稳定；`last` 静态快照供关于页读；`stopwatch` 在两条出口都 stop |
| `guard/startup_idle.dart:52-88/95-124` | `run()` 在 `_aborted` 时拒收、`_finished` 后立即执行；`_startWatching` 用 `_armed/_draining` 双闸避免重复排程；`_drain` 的 finally 无条件复位 `_draining`，单任务异常/超时不会锁死队列；队列空时早退无泄漏（唯一能让 postFrame 回调看到空队列的是 `abort()`，而 abort 之后 `run()` 已被拦截） |
| `guard/app_update.dart:45-93/103-126` | 当前版本为空直接返回 null（不会与空串比出「更新」）；过滤 draft/prerelease；失败返回 null 且**不缓存**；10 分钟 TTL；`_compare` 先剥 `+build` 再拆 `-prerelease`，缺段按 0 |
| `guard/token_exit_warning.dart:82-94/121-177` | 头名大小写不敏感判定 `authorization`（修掉了漏判）；空值不算携带令牌；`PopScope(canPop:false)` + `barrierDismissible:false` + 无计时器，返回键/遮罩都无法绕过；`proceed ?? false` 默认不放行 |
| `guard/back_guard.dart:69-89` | 抽屉优先 → 非首页回首页 → 首页首次 arm、窗口内第二次 exit；每次非首页/抽屉都会清 armed；`client_shell.dart:196-223` 消费方式与枚举穷尽性一致（`closeDrawer` 分支不可达但保留） |
| `feedback/overlays.dart:51-130` | `ogLShowSheet` 用 `sheetAnimationStyle` 注入档位时长（不自建 controller，不存在闭场被 dispose 掐断）；`ogLShowDialog` 用 `showGeneralDialog` + 档位时长，零时长时不包过渡层，`barrierLabel` 取 MaterialLocalizations，`FadeTransition` 用 `CurveTween.animate` 不挂 statusListener |
| `feedback/notifier.dart:92-171` | `_messenger.mounted` 守卫 + 落 `OgLAppLog` + 上抛 `OgLNoticeCenter`（不静默）；三态颜色/图标来自 `OgLSemanticColors` 且明暗兜底；`replace` 先 `clearSnackBars`；时长只取两个全局常量 |
| `feedback/haptics.dart:11-28` | `HapticFeedback`/`SystemNavigator.pop` 均 try/catch 吞平台通道异常，不外抛到交互回调 |
| `feedback/download_proxy.dart:85-118` | 空 url / 非 http(s) 直接原样返回；`prefixes.isEmpty` → 直连；私有 + raw 需 `privateAccelAccepted`；`≤ kOgLAccelMinBytes` 不加速，`bytes==null` 视为大文件；最多返回 1 项、无直连垫底（与注释一致） |
| `format/gh_format.dart:18-96` | 字段取值全部类型守卫（非 String/非 int 返回空/0，不走 `as` 强转）；`ghShortSha` 不越界；`ghFileStatusText`/`ghWriteConflictText` switch 覆盖全部枚举值 |
| `shortcuts.dart:55-66` | `_dispatch` 从 `primaryFocus.context` 向上找 `OgLShortcutHandler`（不是从 Navigator context），修掉了「永远找不到页面级处理器」；Esc 不全局绑定以免吞 DismissIntent；四键 handler 的 switch 覆盖全部 `OgLShortcutIntent` 值 |
| `desktop_window.dart:96-114/191-198/253-281` | `WindowListener` 的 `onWindowMaximize/onWindowUnmaximize` 名称正确（与注释一致）；add/removeListener 成对；`_sync` 判 `mounted`；所有 window_manager 调用经 `_guard` 吞异常并记录；非桌面平台 `OgLWindowFrame` 直接返回 child |
| `clipboard_x.dart:49-76` | 成功返回 true；异常/空串返回 false 且写 `OgLAppLog` + 上报通知中心（warning），不吞不抛；调用点 `link_opener.dart:74-81` 按 `copied` 区分文案，不谎称已复制 |
| `feedback/file_preview.dart:79-114/132-138` | `ogLExtensionOf` 正确处理无扩展名/点文件（`dot <= 0` 返回空）；`ogLPreviewKindKey` 覆盖全部枚举值；`ogLPreviewFirst/ogLCanRenderInline` 只对白名单 true |
| `theme/theme_compiler.dart:174-239` | `_prewarmedFamilies` 先登记、binding 不可用时回滚登记；`addPostFrameCallback` 内才 layout；`TextPainter.dispose()` 已调用（不占引擎侧内存）；单族失败只写日志 |
| `og_l_diagnostics.dart:61-102` | 诊断按异常类型提取可定位字段（status/resetAt/currentSha/offset/source/body），全部经 `_snippet` 脱敏与截断 160；`FormatException.source` 做了类型判断再 cast |
| 消费真实性（非零） | `AsyncController`（18 个页面/文件）、`PagedController`（15）、`FormController`（8）、`ActionRunner`（workflow_dispatch_page）、`SelectionController`（drafts_page）、`OgLBackGuard`（client_shell）、`ogLRunPermissionSelfTest`/`OgLStartupIdle.abort`（main）、`OgLShortcuts`/`OgLShortcutHandler`（og_l_app + code_editor_page）、`OgLKeyboardGuard`/`OgLNoticeHost`/`OgLWindowFrame`（og_l_app）、`ogLGuardTokenExitDownload`（5 处）、`ogLScanTokens`（code_editor_page:288）、`ogLCheckForUpdate`（main:652 + about_page:758）、`ogLStarRevision`（dashboard_page:237）、`OgLNotifier`（39 文件）均已被真实消费 |

---

## 3. 最值得先修的 3 件

1. **`feedback/file_preview.dart:128-129`（#1）** —— `ogLCanEditAsText(unknown) == true` 让 `.zip/.pdf/.bin` 等二进制可以进编辑器，`file_preview_page.dart:375` 用 `allowMalformed` 解码后保存即**用乱码覆盖仓库文件**。改一个函数（unknown 改判文本扩展名白名单）即可堵住唯一的「数据损坏」路径，并补一条 `ogLCanEditAsText(OgLPreviewKind.unknown) == false` 的单测。
2. **`notice_center.dart:702-764`（#2）** —— 横幅队列在下一帧就被 `clearMaterialBanners()` 抹掉，启动期多条告警（权限自检 2 条 + 动画关闭 + 信任告警）实际只有最后一条被看到。这是全局反馈通道的「静默丢失」，会影响本批所有 guard 的可观测性。把「推进队列」从 postFrame 改挂到 4s 计时器/关闭回调即可。
3. **`state/action_runner.dart:100-109`（#3）** —— 超时后 `.timeout` 不取消原请求而 `_busy` 已复位，弱网下可让用户重复触发 `dispatchWorkflow`（重复构建/发布）。需要让超时分支不再无条件放开重入，并把「超时但可能已成功」显式交给页面核对。

> 次优先（若有余力）：#4 通知去重无时间窗且不落盘（会把真实重复事件从日志里抹掉）、#7/#8/#9 的 PagedController 刷新队列与失败回滚、#16 Android 13 后台首次发通知即被 `_permissionChecked` 钉死。

---

## 4. 计数

| 项 | 数量 |
|---|---|
| 审计文件 | **35** 个（state 5、feedback 9、format 3、theme 1、guard 8、根级 9）；实际行数 6550 |
| 缺陷条目 | **30** |
| P0 | **0** |
| P1 | **3**（#1 `file_preview.dart:128-129`、#2 `notice_center.dart:702-764`、#3 `action_runner.dart:100-109`） |
| P2 | **27**（#4–#30） |
| 其中「潜伏（依赖零调用 API）」 | 2（#11、#12，均依赖 `AsyncController.reset()`） |
| 已核实无缺陷条目 | 41 组（见 §2，按表格行计） |
| 零调用公开符号（在 `lib/` 外、`lib/surface/controller/**` 外无引用） | **16 项**：`AsyncController.reset`（async_controller.dart:246）、`FormController.reset`（form_controller.dart:221）、`FormController.markClean`（232）、`FormController.setFieldError`（123）、`FormController.clearSubmitError`（143）、`SelectionController.select`（57）、`SelectionController.deselect`（64）、`OgLBackGuard.armed`（back_guard.dart:60）、`OgLBuiltinFonts.isBuiltin`（font_loader.dart:87）、`OgLFontPickers.pickFontBytes`（font_pick.dart:85）、`OgLAppLog.notifyNow`（notice_center.dart:315）、`OgLAppLog.idOf`（402）、`OgLNoticeCenter.pending`（122）、`OgLSystemNotifier.available`（47）、`OgLSystemNotifier.unavailableReason`（50）、`kOgLAccelAllScopeIds`（accel.dart:146）。（另 `OgLNoticeDelivery.inAppOnly/allChannels` 与 `OgLAccelScope.actionLog/avatarImage` 为**刻意未接线**，已在源文件注释声明；`OGThemeCompiler` 类只经 `ogLThemeCompiler` 单例使用，非零调用） |
| 零调用参数/分支 | `OgLNoticeCenter.report(delivery:)` 无任何调用点传非默认值（notice_center.dart:135, 587-605） |
| 未纳入（非本范围） | `lib/surface/view/**` 的渲染态、`lib/kernel/**` 的 `OgLLogFile` 实现、`lib/domain/**` 的 API 行为；仅在与本范围交互处做了引用核对 |
