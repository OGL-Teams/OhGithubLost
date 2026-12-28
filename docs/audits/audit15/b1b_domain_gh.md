# 批1-B 审计：`lib/domain/gh/**`（API / OAuth / 模型 / 客户端 / 文件服务）

- 范围：`lib/domain/gh/**`（`gh_api.dart` + `api/` 18 个 part、`gh_client.dart`、`gh_models*.dart`、`gh_auth.dart`、`oauth/**`、`repo_file_service.dart`、`repo_file_types.dart`、`gh_read_cache.dart`、`ports/**`）以及 `domain_bridge.dart` / `lib/domain/contract/**` 的接线面。
- 方式：只读 + rg 驱动；逐点核对 `GhClient` 错误分类、缓存失效、认证状态机、OAuth web flow、文件服务 CAS 管线、模型解析、草稿隔离、surface 零调用端点。
- 严重度：P0 = 数据丢失 / 越权可见 / 功能全面失效；P1 = 明显功能缺陷或高概率误判；P2 = 边界 / 体验 / 防御性问题。
- 结论：未发现"写回会清空仓库 / 越权读私有内容"这类 P0；有 **4 条 P1**（草稿键在 expired 态漂移到 guest、`switchTo` 同态短路不通知、`_trackedKeys` 256 上限导致刷新漏失效、409/422 冲突丢服务端原话并误归 staleSha）。下列每条均带 `文件:行`。

---

## 1. 缺陷表（# | 文件:行 | 现象/证据 | 影响 | 严重度 | 建议修法）

| # | 文件:行 | 现象 / 证据 | 影响 | 严重度 | 建议修法 |
|---|---|---|---|---|---|
| 1 | `gh_api.dart:166-180`（`invalidateReadCache`）+ `:137-160`（`_trackedKeys`）+ `gh_client.dart:786-818` | **两条读缓存路径失效口径不一致**。① `GhApi._trackedKeys` 只为"逐条 invalidate"跟踪最近 256 个 key（`_kTrackedKeysLimit = 256`，超限丢最早一半，`gh_api.dart:141-160`）→ **长会话读过超过 256 个 key 后，被丢出跟踪集的 key 在手动刷新/切号时不再 invalidate**，`content()`/`listDirectory()` 的 30s/1min `ConsistencyCache` 条目继续返回旧值（直到 TTL 或重启）。② `invalidateReadCache()` 确实会调 `client.invalidateHttpReadCache()` → `_readCache.clear()`（`gh_client.dart:588-591`）全清 `GhReadCache` ✓（这条没问题）。③ `GhReadCache` 键无 branch，但 `/contents` 在 `ttlForPath`（`:653` 附近）返回 null 不缓存，暂不冲突。 | 下拉刷新/切号后，最早读过的文件内容/目录仍显示旧数据（最长 30s），下拉刷新不生效 | P1 | 给 `ConsistencyCache` 契约加 `clearScope(scope)`/`clearAll()`，`invalidateReadCache()` 调它；或去掉 256 上限（LRU 但只在成功 invalidate 后才移除 key）。 |
| 2 | `gh_client.dart:618-700`（`ttlForPath`）+ `gh_api_repos.dart:98-129`（`updateRepo`） | `updateRepo()` 改 `default_branch` 后只更新 `_defaultBranchMemo`（`gh_api_repos.dart:125-127`），**不调 `invalidateReadCache()`**；而 `/repos/{owner}/{repo}` 详情在 `ttlForPath` 里 60s 缓存（`:700-703` 的 `^/repos/[^/]+/[^/]+$`）→ 改默认分支/改名后 60s 内 `repo()` 仍返回旧 `default_branch`/`name`，且与 `_defaultBranchMemo`（已是新值）矛盾。 | 改名/改默认分支后 60s 内仓库详情陈旧 | P2 | `updateRepo`/`updateTopics`/`createRepo` 成功后调用 `invalidateReadCache()`（或仅清 `/repos/{fullName}` 那一 key）。 |
| 3 | `gh_client.dart:688-735`（`ttlForPath` 兜底 `hasSegment` 泛匹配） | 按位置判定（`repoSub = segments.length >= 5 && segments[1] == 'repos' ? segments[4] : null`，`:688-695`）已正确处理 `/repos/{o}/{r}/{sub}`；但兜底仍是**任意段包含**：`hasSegment('releases')\|\|hasSegment('branches')\|\|hasSegment('commits')\|\|hasSegment('issues')\|\|hasSegment('pulls')\|\|hasSegment('readme')\|\|hasTail('labels')\|\|hasTail('workflows')` → 60s。若仓库名恰为这些词（`/repos/issues-app/x/...` 的 `segments[3]` 命中），**该仓库全部子资源 `GET` 被 60s 缓存**；另 `/repos/{o}/{r}/pulls/{n}/files` 无专门分支 → 靠 `pulls` 段 → 60s。 | 仓库名恰为关键字时所有 GET 子端点 60s 缓存（写后读时效变差） | P2 | `hasSegment` 改按位置：`segments[1]=='repos' && segments.length >= 4 && const {...}.contains(segments[3])`（仓库名在 `segments[2]`，不参与判定）。 |
| 4 | `gh_client.dart:1070-1150`（`_throwIfFailed` 403/429 分支） | 主限流 403（body 含 `rate limit exceeded`，`:1118-1124`）分支**只带 `resetAt`，不写 `_cooldownUntil`**——若该 403 是第一次带 `x-ratelimit-limit` 头缺失（被代理剥离）的情况，`_rateLimits` 为空 → 下一个请求仍直发，直到再吃一次 403。另：429 分支 `throw GhRateLimitException(message:'触发次要限流...', retryAfter: retryAfter, secondary: true)`（`:1136-1146`）在 `retryAfter == null` 时异常里没有等待建议，而冷却表已写 60s → UI 拿不到 `retryAfter`。 | 限流恢复期间仍会打请求（浪费额度）；UI 无"多久后重试" | P2 | 403 rate-limit 分支也写 `_cooldownUntil[resource] = resetAt ?? now+60s`；`GhRateLimitException` 统一传 `retryAfter: retryAfter ?? Duration(seconds:60)`。 |
| 5 | `gh_client.dart:1150-1175`（403 兜底） | 403 且无 `Retry-After`、body 不含 `rate limit`/`abuse`/`secondary` 时统一抛 `GhAuthException(status:403)` → `userKey` 落 `errorAuth`。GitHub 403 也可能是"该仓库被禁用/迁移""组织 SSO 未授权""branch protection"（提示应不同）。 | 用户按"检查 token scope"提示排查无效 | P2 | 解析 body 关键词（`sso`/`protected`/`not accessible`/`disabled`）分流提示；保留 body 摘要给 presenter。 |
| 6 | `gh_client.dart:1180-1200`（409/422）+ `gh_api_pulls.dart:90-98`（`mergePull`） | `conflictsAsRemoteConflict: true` 时**任何 409/422 都变 `RemoteConflictException(message:'远端版本已变化')`**（`:1186-1192`），**丢失服务端原话**。`PUT /contents` 的 422 可能是"sha 不匹配"（= 真 staleSha）也可能是"Validation Failed"（字段/大小写/路径）；`mergePull` 的 422 是"缺必需评审/检查未通过"，被统一成 `GhUnmergeableException(error.message, statusCode)`——`error.message` 已是 `'请求被拒绝（HTTP 422）：<body 前 160 字>'`（`GhAuthException` 的 message），信息尚在但 `userKey` 统一 `errorNotMergeable`，无法区分"缺评审"vs"冲突"。`putContentLocked` 把 422 归 `staleSha` → UI 给"强制覆盖"按钮（`canForceOverwrite` 仅 `staleSha`）。 | 422 的非冲突语义（如校验失败）被呈现为"版本过期+强制覆盖"；用户点强制覆盖仍失败 | P1 | `RemoteConflictException` 加 `serverMessage`（body 摘录）；`putContentLocked` 按 body 把 422 细分（含 `sha` 不匹配→staleSha，含 `already exists`→requiresRead，其余→server/notFound）。 |
| 7 | `gh_client.dart:1040-1065`（`paginate`） | `paginate` 达 `maxPages` 后只 `_diagnostics.warn`（`:1050-1056`），stream 正常结束——调用方无法区分"真的没更多"与"达上限被截断"；且 `paginate` 不设 `cacheBypass`，每页的 key 含 `page=N`（每页不同 key 单独 60s 缓存）。 | 达上限时静默少数据 | P2 | 最后一页后若仍有 `next != null` 且达上限，抛可识别异常或提供 `onTruncated` 回调。 |
| 8 | `gh_client.dart:1000-1010`（`_lastRateLimit` 覆盖）+ `gh_api_auth.dart:16-32` | `send` 里 `if (rateLimit != null) { _lastRateLimit = rateLimit; _rateLimits[rateLimit.resource] = rateLimit; }`——**`_lastRateLimit` 是单槽**，一次 `/search/*` 响应就把它覆盖成 search 资源（剩余 10 而非 core 的 5000）。`api.rateLimit()` 在 `/rate_limit` 响应正常时返回 core（`gh_api_auth.dart:20-29`）✓，但失败/fallback 回 `client.lastRateLimit`（`:31`）→ 可能是 search 的。 | 仪表盘"剩余额度"可能显示成 search 的值 | P2 | UI 取 `_rateLimits['core']`（暴露 `rateLimitFor(resource)`）；`rateLimit()` 兜底也取 core。 |
| 9 | `gh_auth.dart:461-497`（`removeAccount`） | `wasActive = rawActive == id \|\| await activeAccountId() == id`（`activeAccountId()` 在 guest/expired 返回 null，但 `rawActive==id` 已覆盖 guest ✓）。**缺口**：`wasActive && wasGuest` 分支 `_setState(guest)` 后直接 `return`（`:479-483`），`wasActive` 的 `_setState(signedOut)` 分支（`:495`）也**都不 emit `accountSwitched`** → 依赖该事件失效缓存/限流表的订阅者（`surface_bridge.dart:682-687`）不触发。当前靠 `surface_bridge.forgetAccount` 手动 `clearAllCaches()` 兜（`surface_bridge.dart:276`），但 `login_page.dart:269/299/301` 的回滚路径直接调 `auth.removeAccount(pendingId)`（pending 账号无真实缓存，影响有限）。 | 直接调 `removeAccount` 的路径缓存/限流态不失效 | P2 | 在 `removeAccount` 各终态统一 `OgLDomainBus.emit(accountSwitched)`（或把 removeAccount 收成单一出口）。 |
| 10 | `gh_auth.dart:502-509`（`removeAll`） | `removeAll()` 逐个 `removeAccount`；第一个删除会 `switchTo(remaining.first)`（auto switch，`:487-493`），随后循环继续删 → **每删一个都 `switchTo` 一次** → N 次 `accountSwitched` → N 次 `invalidateReadCache()` + `resetRateLimitStateForAccountSwitch()`。 | 冗余 N 次清缓存 + 事件风暴；过程中反复改 `_state` 并 notify | P2 | `removeAll` 先收集全部 id 批量删，结束时统一 `_setState(signedOut)` + 清缓存一次；`removeAccount` 加内部 `autoSwitch:false`。 |
| 11 | `gh_auth.dart:406-431`（`switchTo`）+ `:213-221`（`_setState`） | `switchTo` 成功后调 `_setState(GhAuthState.signedIn)`（**无 reason**）。当 `_state==signedIn` 且 `_stateReason==null`（正常已登录态）时 `_setState` 的同值短路（`if (_state == next && _stateReason == reason) return;`）**直接 return 不 notify**！→ 账号 A `switchTo` 账号 B 时 `GhAuthService` 的 ChangeNotifier 订阅者（`client_shell.dart:115` 读 `auth.state`）**收不到通知**；只靠 `OgLDomainBus.emit(accountSwitched)`（另一条订阅路径）。从 `expired`/`guest` 切到 `signedIn` 时会 notify（state 变了）。 | 登录态内切号时 `auth.state` 监听者不刷新；两类订阅者行为不一致 | P1 | `switchTo` 成功后在 `_setState` 之后**无条件** `notifyListeners()`；或 `_setState` 加 `force` 参数，`switchTo` 传 `force:true`。 |
| 12 | `gh_auth.dart:343-367`（`refreshState`） | `hasMeta`/`hasToken` 各一次 `await _store.read(...)` / `_vault.readSecret(...)`，**均未包 try**。安全存储/磁盘读抛异常时异常直接冒泡给调用方（`client_shell.dart:120` 的 `_check` 里 `await ... refreshState()`），`_state` 可能停在 `unknown`。 | 安全存储异常 → 启动检查抛异常 / 状态停留 unknown | P2 | `refreshState` 内 `readSecret`/`read` 各包 try，异常 → `_setState(expired, reason:'安全存储不可用')`。 |
| 13 | `oauth/gh_oauth_webflow_io.dart:147-155`（`err != null`） | `error=access_denied`（用户点"拒绝"）→ `fail('用户取消了授权（$err）', 401)` → `GhAuthException(401)` → `userKey = errorAuth`（"认证失败"），而 `cancelToken` 取消路径是 `statusCode: 499` → `errorCancelled`；同一"取消"两种文案。 | 用户点拒绝后提示"认证失败"而非"已取消" | P2 | `err == 'access_denied'` 映射 499（errorCancelled）；其余 error 保持 401 并带 err 文本。 |
| 14 | `oauth/gh_oauth_webflow_io.dart:224-246`（`_exchangeToken`） | 三段各自 15s 超时：`postUrl` 15s + `request.close()` 15s + `body.join()` 15s → 总预算最长 45s；期间 UI 转圈更久。`HttpClient` 默认严格 TLS（无 `badCertificateCallback`）✓；未设 `connectionTimeout`（connect 由 postUrl 超时覆盖）。 | 换 token 最长 45s 等待 | P2 | 用一个 `Future.timeout(Duration(seconds:20))` 包整个 `_exchangeToken`。 |
| 15 | `oauth/gh_oauth_webflow_io.dart:267-280` | `final String? token = decoded['access_token'] as String?;` —— 若 `access_token` 是**非 String**（int/bool/list，畸形/被改写响应）→ 抛 `TypeError`（不是 `GhAuthException`），击穿"换取令牌失败用 GhAuthException"契约（同文件注释自述"1批B P2-3：as Map 裸强转会击穿 GhAuthException 契约"，此处同类残留）。`decoded['error'] as String?`（`:275`）同理。 | 畸形响应 → TypeError 冒泡，UI 显示未知错误而非"换取令牌失败" | P2 | `final Object? t = decoded['access_token']; final String? token = t is String ? t : null;`；`error`/`error_description` 同理。 |
| 16 | `oauth/gh_oauth_webflow_io.dart:199-211`（`_respond`） | `response.write(html)` 未包 try（`response.close().catchError` 已兜）；handler 里 `respond(...)` 后若客户端已断开，`write` 同步抛会冒到 Zone（`server.listen` 的 async handler 未 catch）。 | 连接断开时 handler 抛未捕获错误 | P2 | `_respond` 里 `write` 也包 try/catch。 |
| 17 | `oauth/gh_oauth.dart:55-70`（构造函数） | `kOgLGitHubClientId/Secret` 为空时构造抛 `ArgumentError`；`login_page` 若直接 `new GhOAuthWebFlow(...)` 未包 try → 未注入 secret 的构建点"Web 授权"按钮会崩。 | 未注入 secret 的构建 → 登录页崩溃 | P2 | 登录页创建前判 `isNotEmpty`，为空走"仅令牌登录"分支并提示。 |
| 18 | `repo_file_service.dart:1490-1601`（`_commitRaw`） | **已核实正确**：先校验 `headSha`/`expectedHeadSha` / `baseTree` 非空（`:1493-1512`，防空树清仓）；每 blob 前 `token._check()`（`:1515`）；`blobSha` 空抛（`:1545-1549`）；tree/commit sha 空抛；最后 `PATCH refs/heads/{ref}` `force:false`（`:1593-1600`）。`_deletionFor` 对 symlink/gitlink 保留 mode/type ✓；`_commitBatch` 对非 plain deletion / 二进制 / 非默认 mode → 走 `_commitRaw` ✓。 | — | — | — |
| 19 | `repo_file_service.dart:1450-1475`（`_commitBatch`） | `needsRaw = upserts.any(t => t.payload.needsRaw \|\| t.mode != _defaultMode) \|\| deletions.any(d => !d.isPlain)`。纯文本 + 全部 100644 → 走 `GhApi.commitFiles`（其 deletion 硬编码 100644，但只有 plain deletion 才会进来 ✓）。 | — | — | — |
| 20 | `repo_file_service.dart:1288-1320`（`_probePath`） | 走 `client.send(GhRequest(path:'/repos/$fullName/contents/${encodeForUrl(path)}', query:{'ref':ref}))`（`/contents` 不命中 GhReadCache ✓）。404 → `GhNotFoundException` → `missing` ✓；409 空仓库 → `GhAuthException(409)` → `missing` ✓；**422（分支不存在/No commit found）rethrow** → `_describe` → `'auth: 请求被拒绝（HTTP 422）…'`（文案误导，不是权限）；206 截断抛 `'响应被中介截断（206）'` ✓。 | 分支不存在时提示成"权限/被拒绝" | P2 | 对 422 且 body 含 `branch`/`No commit found` 也映射为 notFound / 明确"分支不存在"。 |
| 21 | `repo_file_service.dart:1053-1117`（`_expandMove` 目录派生） | `derived = '$target/${item.path.substring(prefix.length)}'`（`prefix = '$source/'`，`_scanDirectory` 已保证 startsWith）✓；`!copy && target.startsWith('$source/')` 拒绝"移到自身内部"（`:1057`）；`_ensureTargetFree(target)` 拒绝已存在 ✓；`source==target` 拒绝 ✓。**无缺陷**。 | — | — | — |
| 22 | `repo_file_service.dart:427-505`（`create`） | `create` 走 `commitFiles(expectedHeadSha: headSha)`（CAS）✓；`_probePath` 已存在 → `exists`/`isDirectory` 拒绝 ✓；`_headShaOf` 空 → `server` 失败并中止 ✓。 | — | — | — |
| 23 | `repo_file_service.dart:1305-1345`（`_scanDirectory`） | `tree.truncated` → 抛 `treeTruncated` 拒绝 ✓；未知类型 → `unsupported` ✓；超 `maxFilesPerOp` → `tooManyFiles` ✓。**但** `api.tree()` 的 `GhTree.fromJson(response.jsonObject ?? {})`（`gh_api.dart:223`）在 JSON 非法/206 截断时给出 `sha:'' entries:[] truncated:false` → `sources.isEmpty` → 上层当"目录不存在"，**截断/解析失败被报成"没有文件"**。 | 树响应损坏时误报"目录不存在" | P2 | `api.tree()` 判 `response.statusCode==206` 或 `sha.isEmpty && entries.isEmpty` 抛 `FormatException`；`_scanDirectory` 对空 entries 再 `_probePath` 区分。 |
| 24 | `repo_file_service.dart:744-762`（`_executeOps` 的 `chainSha`）+ `:1248-1264`（`_resolveRef`） | 未传 `expectedHeadSha` 时 `_headShaOf` 取 head（空 → `notFound '无法确定分支当前提交'`）✓；`_resolveRef` 空分支 → `GET /repos/{full}` 取 `default_branch`，空 → `GhAuthException` 提示显式指定 ✓。**同 #23 的"解析失败→空"混淆**。 | 同 #23 | P2 | `_headShaOf` 区分 404 与解析失败（见 #23）。 |
| 25 | `gh_read_cache.dart:176-207`（`clear`） | `clear()` 每次写成功都会执行（`gh_client.dart:951-955`）：`store.keys()` 全量枚举 + 逐 key `remove`。KV 里键多时每次写入 O(N) 枚举，且每次写后 `_readCache.clear()` 的 epoch 会变 → 正在回填的响应被 `expectedEpoch` 守卫丢弃（正确但更少缓存命中）。 | 高频写时 O(N) 清理开销；写后缓存命中率下降 | P2 | `clear()` 按 epoch 前缀删；短时间多次写 debounce 合并一次 clear。 |
| 26 | `gh_read_cache.dart:74-105`（`get` 的 TTL 判定） | `DateTime.now().millisecondsSinceEpoch - at > maxAge.inMilliseconds`——`at` 是写入端本地墙钟。**时钟回拨 → 差值负 → 永不过期**（缓存长期命中）。 | 时钟回拨后只读列表永久陈旧 | P2 | `at > now || now-at > maxAge` 都视为过期。 |
| 27 | `gh_read_cache.dart:127-136`（`put` 的 epoch 守卫） | `expectedEpoch != null && await _epoch() != expectedEpoch` → return；`_epoch()` 带 `_epochMemo`（进程内缓存）。若外部实例/测试改了 KV 的 epoch，memo 不刷新 → 守卫用旧 epoch。 | 多实例场景 epoch 守卫失效 | P2 | 守卫调用 `await _epoch(refresh: true)`（写操作本就不频繁）。 |
| 28 | `gh_auth.dart:311-325`（`activeAccountId`）+ `domain_bridge.dart:202-204`（`_accountIdProvider`）+ `gh_api_drafts.dart:14-41`（`drafts`） | `activeAccountId()` 在 `_state == expired` 时返回 **null**（`:317-320`）。`GhApi.attachReadCache` 的 provider 是 `() async => (await auth.activeAccountId()) ?? 'guest'`（`domain_bridge.dart:202-204`）→ **expired 态下 `_cacheKeyFor` 的 accountId 变 `'guest'`**。`drafts()` 用它过滤 `record.key.scope.accountId == want` → expired 态 `want='guest'` → **草稿箱返回空（用户明明有草稿）**；同时 `saveDraft` 在 expired 态把草稿写进 `guest` 键空间 → **重新登录后新 accountId 过滤不到这些草稿（数据"丢失"感）**。`GhReadCache` 的 `accountId` 同样返回 `'guest'`（`domain_bridge.dart:233`）。 | **草稿在"令牌过期→重新登录"后不可见（数据丢失感）**；草稿箱空态误报；过期态读到 guest 缓存 | **P1** | provider 改为读"原始 activeKey 的账号 id"（不因 expired 返回 null）：在 `GhAuthService` 加 `persistedAccountId()`（读 `activeKey`），缓存/草稿键改用它；`activeAccountId()` 继续做"是否可发请求"的语义。 |
| 29 | `gh_api.dart:129-160`（`_cacheKeyFor`） | 同 #28 的 provider 问题：expired 态 `content()`/`listDirectory()` 的 `CacheKey.accountId = 'guest'` → 与游客共享缓存（只能看公开内容，无越权），但过期账号的私有文件缓存（`user-<id>` 键）不会被读到。 | 过期态与游客缓存混用 | P2 | 同 #28。 |
| 30 | `gh_api_drafts.dart:83-88`（`saveDraft`） | `_cacheKeyFor` 返回 null 或 `_cache?.drafts` null 时**静默 return**（不报错、不记日志）——编辑器防抖调用，未绑定缓存时草稿悄悄丢。 | 装配失败/测试环境草稿静默不保存 | P2 | 至少 `OgLLogFile.line('DRAFT', ...)` WARN；或返回 bool 让调用方感知。 |
| 31 | `gh_api_cache_remote.dart:86-118`（`read`） | 大文件（>1MB）走 `blobText`；`blobText` 返回 null（encoding 非 base64 / content 空 / 解析失败）→ `text==null` → 空文件判定 `!parsed.isDirectory && parsed.size==0 && parsed.sha.isNotEmpty` 才 `''`，否则抛 `GhAuthException(statusCode:200)` "内容不可读…已阻止写入" ✓（不折 null 防 D1 放行）✓。 | — | — | — |
| 32 | `gh_api.dart:257-285`（`content` 缓存命中分支） | 命中时 `rawBytes = utf8.encode(entry.content)` → `base64Encode(rawBytes)`；**对二进制文件**：能否进 `ConsistencyCache` 取决于 `disk_cache` 的写入逻辑（非本批范围）——若它用 `utf8.decode(allowMalformed:true)`，则二进制被"替换字符"损坏后进缓存 → 命中给乱码文本 + 假 base64（与真实字节不符）。**待跨批确认**（`lib/base/disk/disk_cache.dart`）。 | 若允许 malformed 解码 → 缓存命中显示损坏内容 | P2（跨批） | 跨批确认 `ConsistencyCache` 拒绝非 UTF-8 内容入缓存；如否则 `content()` 缓存命中分支校验 `utf8.decode(entry.content, allowMalformed:false)` 抛则落网络。 |
| 33 | `gh_client.dart:1055-1068`（401 分支） | **已核实无缺陷**：`if (carriedToken)` 才 `markExpired`；`currentAccount` 与 `tokenAccount` 比对防切号竞态；已 `expired` 后 `activeAccountId()` 返回 null → 不再重复标 ✓；`rawText` 跨主机不附 token → 不 401 `markExpired` ✓。 | — | — | — |
| 34 | `gh_client.dart:1040-1060`（`paginate` 的 `response.page.next`） | 缓存命中返回 `headers: {'link': cached.link}`（`gh_client.dart:812-818`）→ `GhPage.parse(headers['link'])` 与网络响应同口径 ✓（此前的"缓存命中分页停第 1 页"已修复）。 | — | — | — |
| 35 | `gh_client.dart:786-818`（`send` 缓存读写） | `cacheAccount = cacheTtl != null ? await _readCache?.accountOrGuest() : null`（请求开始捕获）；写回前 `sameAccount`/`sameEpoch` 复核（`:930-945`）→ 防切号竞态写错键 ✓。`_httpCache`（L1）与 `_readCache`（L2）互不干扰 ✓。 | — | — | — |
| 36 | `gh_auth.dart:282-309`（`saveAccount`） | `saveAccount` 只写 vault+KV，随后 `if (await activeAccountId() == account.id) _setState(signedIn); else notifyListeners();`。`activeAccountId()` 在 `expired` 返回 null → 对已 expired 的当前账号重存 token 不恢复 `signedIn`；对已登录当前账号，`_setState(signedIn)` 同值短路**不 notify**（`profile_page.dart:157` 保存头像不触发监听刷新）。 | expired 态重存 token 状态不恢复；已登录态字段更新不通知 | P2 | `saveAccount` 末尾无条件 `notifyListeners()`；若 id == 持久化 activeKey 则 `_setState(signedIn, force)`。 |
| 37 | `domain_bridge.dart:171-182`（`CacheTransport.cacheable`） | `!request.url.contains('/user') && !request.url.contains('oauth')` + 无 `authorization` 头才可缓存。`/user/starred`、`/user/repos`、`/user/following/...` 都被 `contains('/user')` 排除 ✓；`contains('oauth')` 会误伤仓库名含 oauth 的路径（只是少缓存，无害）。**但 L1 键是否含 accept 头**（`gh_oauth_webflow_io` 注释与 `gh_api_search` 的 raw/text-match 依赖）需跨批确认 `CacheTransport` key 组成。 | 若 L1 键不含 accept → raw/JSON 互串 | P2（跨批） | 跨批确认 `CacheTransport` 键组成（含 accept + authorization 摘要 + account）。 |
| 38 | `domain_bridge.dart:192-235` | `client.attachHttpReadCache(net)`、`api.attachReadCache(base.disk.cache, accountId: …)`、`client.attachReadCache(GhReadCache(accountId: …))` 三处绑定都有；**但两处 `accountId` provider 都是 `(await auth.activeAccountId()) ?? 'guest'`**（同 #28 的 expired→null 语义）→ expired 态 `GhReadCache` 键=guest。 | 同 #29 | P2 | 同 #28。 |
| 39 | `gh_client.dart:1080-1110`（403 rate-limit 兜底） | `body403lc.contains('rate limit exceeded')` → `GhRateLimitException(message:'额度耗尽', resetAt: _resetAtOf(response))`；`_resetAtOf` 从 `x-ratelimit-reset`（epoch 秒）→ `DateTime(...).toLocal()`。**若头缺失 → resetAt null** → UI 拿不到恢复时间（可接受兜底）。 | — | — | — |
| 40 | `gh_client.dart:814-818`（缓存命中 `GhResponse`） | 缓存命中构造的 `GhResponse` 的 `rateLimit` 为 null（不更新 `_lastRateLimit`）✓；`statusCode: 200`；`body: cached.body`。**注意**：`GhReadCache.get` 对 `link` 只在非空时放 header（`headers: cached.link.isEmpty ? {} : {'link': cached.link}`）→ 空 link 的缓存条目 `page.next` null → 不分页 ✓（原响应本就没 link）。 | — | — | — |
| 41 | `gh_api_commits.dart:11-13`（`_isEmptyRepoError`） | `(statusCode==409 \|\| 422) && error.message.toLowerCase().contains('empty')`；`GhAuthException.message` 为 `'请求被拒绝（HTTP 409）：<body 前 160 字>'` → 空仓库 body `{"message":"Git Repository is empty."}` 命中 ✓。与 `gh_api.dart:377-382` 的 `_isEmptyRepositoryMessage`（只认 409 + 'repository is empty'）口径**略不对齐**（422+empty 也当空仓库空列表）——实际 GitHub 422 的 "empty" 罕见，风险低。 | 低 | P2 | 统一用 `_isEmptyRepositoryMessage`（并将 `422 empty` 收窄为只 409/404）。 |
| 42 | `gh_api_issues.dart:224-230`（`_isRawAllowedHost`）+ `:210-222`（`rawText`） | 白名单 `api.github.com`/`raw.github.com`/`githubusercontent.com`/`*.githubusercontent.com`；要求 https 且拒绝非 443 端口 ✓。**但 `rawText` 走 `client.send(GhRequest(path:url))` → `sameOriginAsApi` false → 不附 token**：`gist` 的 `raw_url` 对**私有/secret gist** 需认证才可取（匿名 404）。`gists` 页若用 `rawText` 取文件内容 → 私有 gist 静默失败。 | 私有 gist 文件内容可能取不到（静默 404） | P2 | `rawText` 加 `attachToken:true`（只对白名单 + 显式来源），或私有 gist 改走 `GET /gists/{id}` 的 `files[].content`。 |
| 43 | `gh_api_git_refs.dart:297-334`（`createBranch`） | `'ref':'refs/heads/$name'` 不编码 `name`（Git refs 允许 `/`，但含空格/`#`/`?` 时 GitHub 422）；本地不校验。`createTag` 同理（`:256-280`）。`deleteBranch` 用 `Uri.encodeComponent(name)`（`:377`）——若 name 含 `/` 会编码成 `%2F`，GitHub 是否接受 `%2F` 作为 ref path 分隔？`git/refs/heads/feature%2Fx` 多数 HTTP 栈会解码为 `/`，但 GitHub 路由可能 404。**与 `renameBranch`（`:366-367`）用整段编码 `branches/feature%2Fx/rename` 一致**——两处都整段编码。 | 含 `/` 的分支名删除/重命名可能 404 | P2 | 删除分支路径按段编码（`name.split('/').map(Uri.encodeComponent).join('/')`），与 `_encRef` 一致。 |
| 44 | `gh_api_users.dart:152-174`（`userContribution`） | `count('author:$username is:issue')` 两个 `/search/issues` 请求**串行**；username 未加引号 → 特殊字符（`-`、空格）会破坏搜索语法。 | 特殊用户名统计错误；2 次串行耗时 | P2 | `author:"$username"`；两次 `Future.wait` 并行。 |
| 45 | `gh_api_search.dart:96-100`（`readmeExcerpt` 截断） | `cut = text.lastIndexOf(' ', maxChars)` 若 `cut <= 0` 用 `maxChars` → `substring(0, maxChars)`；`text.length > maxChars` 已保证安全（`maxChars>0` 默认 260）。`maxChars <= 0` 时 `substring(0,0)` ok。 | 低 | P2 | `assert(maxChars > 0)`。 |
| 46 | `gh_api_repos_meta.dart:111-125`（`repoStargazers`） | `star+json` 信封 `{starred_at, user}` 拍平成 `{...user, starred_at}` ✓；无 `user` 键时原样返回 → 调用方按 `login` 取可能取不到。`jsonAsList` 对单对象（如错误体）会包成 1 元素——但 4xx 已抛。 | 低 | P2 | 拍平后过滤掉无 `login` 的条目。 |
| 47 | `gh_api_repos_meta.dart:64-70`（`repoSettingsSubscription`） | `GET /repos/{r}/subscription` 未 watch 时 GitHub 返回 404（不是 null）→ 抛 `GhNotFoundException`。**该端点零 surface 调用**（见零调用表）→ 现状无影响；一旦接线，调用方须 catch 404。 | 未接线 | P2 | catch 404 返回 null，或在文档注明"404 = 未订阅"。 |
| 48 | `gh_models.dart:224-270`（`GhRepo.fromJson`） | stars=stargazers_count、forks=forks_count、watchers=watchers_count（=stars 旧别名）、subscribers=subscribers_count ✓；permissions 缺失 → canPush/canAdmin=null ✓。`open_issues_count` 含 PR（GitHub 语义）→ `openIssues` 展示可能偏大。 | openIssues 数字含 PR | P2 | 注释说明或 UI 注明；必要时用 search 精确计数。 |
| 49 | `gh_models.dart:651-690`（`GhContent.fromJson`）+ `gh_api_cache_remote.dart:96-118` | `hasContentKey` 区分 `content:""`+size0（真空文件 → text=''）与缺 `content` 键（→ null / isTooLarge）✓。**残余**：`read()` 的空文件判定 `size==0 && sha.isNotEmpty` 没有要求 `hasContentKey`（`GhContent.fromJson` 要求了）→ 若响应**省略 content 且不带 size**（畸形/代理改写），`GhContent.fromJson` 给 text=null、isTooLarge=false，`read()` 走 `size==0 && sha.isNotEmpty` → text='' → 把非空文件当空文件，**写回会以空内容覆盖**。正常 GitHub Objects API 必带 size，仅在异常响应下触发。 | 极端响应下空内容误覆盖 | P2 | `read()` 的空文件判定加 `hasContentKey` 条件（`parsed.raw.containsKey('content')`），否则抛"内容不可读"。 |
| 50 | `gh_models.dart:749-760`（`decodeContent`） | `encoding != '' && encoding != 'base64'` → null ✓（Blobs 大文件 `encoding:'none'` → null → `read()` 抛"不可读"防写 ✓）；UTF-8 解码 ✓；异常 → null ✓。 | — | — | — |
| 51 | `gh_api_gists.dart:48-72`（`updateGist`） | `files` 值为 null → JSON `null`（GitHub 文档：`{"files":{"a":null}}` 删除文件，也接受 `{"content": null}`）✓。 | — | — | — |
| 52 | `gh_client.dart:945-955`（写后失效） | `if (request.method != NetMethod.get && response.isSuccess) { _httpCache?.invalidate(); await _readCache?.clear(); }` ✓（在 `_throwIfFailed` 之前，故 2xx 成功即失效；非 2xx 不失效——正确，失败写没改远端）。`request.method` 的 `post/put/patch/delete` 都会进。 | — | — | — |
| 53 | `gh_api_pages.dart:67-78`（`writeCname`）+ `:41-50`（`readCname`） | `writeCname` → `putContent(fullName,'CNAME', content:'$domain\n', baseSha)` **不传 branch** → 写默认分支；`readCname` 也不传 → 读默认分支 ✓ 一致。`writeCname` 走 `putContent` 裸写（不经 `putContentLocked` 的 D1–D7），`baseSha` 必填由调用方先读。**零 surface 调用**。 | 未接线 | P2 | 改走 `putContentLocked` 并补二次确认。 |
| 54 | `gh_api_search.dart:73-106`（`readmeExcerpt`） | `cacheBypass:true` → `GhReadCache` 的 `cacheTtl = null`（`gh_client.dart:787-789` 的 `!request.cacheBypass`）不读不写 ✓；显式 `accept: application/vnd.github.raw` ✓。**但 `cacheBypass` 只作用于 L2 的 GhReadCache，不影响 L1 `CacheTransport`**（`domain_bridge.dart:171-182` 的 `cacheable` 不看该标记）；若 L1 键不含 accept → raw 与 JSON 可能互串（跨批确认）。 | 若 L1 键不含 accept → README raw 与 JSON 互污染 | P2（跨批） | 跨批核对 `CacheTransport` 键是否含 accept；如不含，`cacheable` 对 `/readme` 加 bypass 或把 accept 纳入键。 |
| 55 | `gh_client.dart:618-640`（`/users/{u}` 与 `/user` 的 TTL） | `/user`、`/user/*` → null（不缓存）✓（含 `/user/starred/{o}/{r}` 状态查询、`/user/following/{u}`）；`/users/{u}`、`/users/{u}/followers|following` → 60s ✓；`/users/{u}/repos`、`/orgs/{o}/repos` → 60s ✓；`/user/starred`（列表）与 `/user/repos` → 30s（注：`path == '/user/starred'` 精确等，`startsWith('/user/repos')` 防 `/user/repos/x`？无此路径）。**无缺陷**。 | — | — | — |
| 56 | `gh_api_repos.dart:10-26`（`myRepos`） | `affiliation: 'owner,collaborator,organization_member'` → 返回用户有权限的全部仓库（含组织成员仓库），"我的仓库"语义比预期宽。 | 列表项多、分页更长 | P2 | 按产品语义改成 `owner` 或注明。 |
| 57 | `gh_client.dart:540-560`（`jsonObject` 对 204/空 body） | 204 空 body → `jsonDecode('')` 抛 → `jsonObject` 返回 null 并**记一条 ERR 日志"对象响应不是合法 JSON"**。多数 204 调用方用 `.then((_){})` 不解析 ✓；若某调用方对 204 调 `jsonObject` 会刷 ERR 噪声。 | 日志噪声 | P2 | `jsonObject` 对 `body.isEmpty` 返回 null 不记 ERR。 |
| 58 | `gh_client.dart:1120-1135`（`retryAfter` 解析） | **已核实正确**：`_retryAfterOf` → `parseRetryAfterHeader`（`kernel/contract/net_types.dart:284-308`）支持 delta-seconds 与 HTTP-date（IMF-fixdate/RFC850/asctime），负值归 0 ✓。 | — | — | — |
| 59 | `gh_api.dart:543-560`（`putContentLocked` 裸写 `force` 路径） | `force && !confirmed` → `needsConfirmation` ✓；`force && confirmed` → `expected = latest.sha`（以刚读到的远端为基线）→ 期间又变 → 409 → `staleSha` ✓；`latest == null` → `notFound` ✓；空基线 + 非 force → 先探测，存在 → `requiresRead` ✓（D1 兜底）。**无缺陷**。 | — | — | — |
| 60 | `gh_api.dart:719-797`（`deleteContentLocked` 裸写分支） | `confirmed` 检查 ✓；失败折成 `GhWriteResult` 不抛 ✓。**但** `deleteContent` 成功后**不 invalidate `ConsistencyCache` 的 tracked keys**（只靠 `send` 里 `_httpCache.invalidate()` + `_readCache.clear()` 清 L1+L2；`ConsistencyCache` 的 30s 文件/目录缓存不在其中）→ 删除后 30s 内 `content()` 仍可能命中旧文件内容缓存。 | 删除后 30s 内缓存仍返回已删文件 | P2 | 裸写删除成功后补 `_cache!.invalidate(key)`（像 `putContentLocked` 的 `writtenKey` 失效那样）。 |
| 61 | `gh_api.dart:477-540`（`putContent`） | `putContent` 自身不 invalidate（注释：处于 `ConsistencyCache._writeLocked` 锁内，再 invalidate 会自锁）。`CacheRemote.write` 路径由引擎 D5 自带失效 ✓；`writeCname` 直接调 `putContent`（裸写）→ 只靠 `send` 的 L1/L2 失效，`ConsistencyCache` 的 tracked key 未失效（同 #60）。 | 同 #60 | P2 | 同 #60（或让 `send` 写成功时能清 ConsistencyCache 的 tracked keys）。 |
| 62 | `lib/domain/contract/domain_events.dart:1-130` | 文件头写"6 个已有事件 + 2 个待登记事件名"，与实际定义的 6 个 payload 类（AccountSwitched/CacheInvalidated/DownloadStateChanged/SettingsChanged/NetHealthChanged/ModStateChanged）基本一致（ModStateChanged 在 120 行后）。无缺陷，仅记已核查。 | — | — | — |

---

## 2. 零调用端点清单（`lib/surface/**` 无任何调用）

口径：在 `lib/surface/**` 中对 `GhApi` 公开标识符做"作为成员/函数出现"（`\bname(?![\w])`）的匹配，**0 命中**的即列出。共 **40 个**，其中 8 个为内部/基础成员（`attachReadCache`、`blobText`、`branchHeadSha`、`commitFiles`、`deleteContent`、`deleteContentLocked`、`loadDraft`、`workflowRunLogsUrl`），**端点级 32 个**。

### 2.1 断链归类

| 类别 | 端点（零调用） | 说明 |
|---|---|---|
| **有读无写** | `createPull` `gh_api_pulls.dart:239`；`closePull` `:121`；`reopenPull` `:131`；`updatePull` `:263`；`createPullReview` `:144`；`createPullReviewComment` `:193`；`requestReviewers` `:284`；`removeRequestedReviewers` `:297`；`updatePullBranch` `:310`；`writeCname` `gh_api_pages.dart:67`；`setRepoSubscription` / `deleteRepoSubscription` `gh_api_repos_meta.dart:73/89`；`addIssueAssignees` / `removeIssueAssignee` `gh_api_milestones.dart:98/111`；`subscribeNotificationThread` / `unsubscribeNotificationThread` `gh_api_notifications.dart:71/83` | 读端（`pulls`/`pull`/`pullFiles`、`pagesInfo`/`readCname`、`repo`、`assignees`、`notifications`）已接线，写端全无入口 |
| **有写无读** | `pullReviews` `gh_api_pulls.dart:167`；`pullReviewComments` `:180`；`pullCommits` `:49`；`pullTimeline` `:224`；`pullMergeable` `:105`；`repoSettingsSubscription` `gh_api_repos_meta.dart:65`；`notificationThreadSubscription` `gh_api_notifications.dart:63` | 读端无消费（PR 评审/时间线/合并探测；订阅状态查询） |
| **整组死（读写都无）** | **Checks**：`checkRuns` `gh_api_checks.dart:12`、`combinedStatus` `:21`、`checkSummaryForRef` `:32`；**PR 详情扩展**：`pullReviews`/`pullReviewComments`/`pullTimeline`/`pullCommits`/`pullMergeable`；**报告/PR 评审写**：`createPullReview`/`createPullReviewComment`/`requestReviewers`/`removeRequestedReviewers`/`updatePullBranch`/`updatePull`/`closePull`/`reopenPull`/`createPull`；**Watch**：`repoSettingsSubscription`/`setRepoSubscription`/`deleteRepoSubscription`；**通知线程订阅**：`notificationThreadSubscription`/`subscribeNotificationThread`/`unsubscribeNotificationThread`；**组织**：`org` `gh_api_users.dart:97`、`orgProfile` `:101`、`orgMembers` `:111`、`orgRepos` `gh_api_repos.dart:56`、`myOrgs` `gh_api_users.dart:123`；**用户粉丝**：`userFollowers` `:28`、`userFollowing` `:40`；**其他**：`repoForks` `gh_api_repos_meta.dart:129`、`tag` `gh_api_git_refs.dart:29`、`milestone` `gh_api_milestones.dart:27`、`writeCname` `gh_api_pages.dart:67`、`addIssueAssignees`/`removeIssueAssignee` `gh_api_milestones.dart:98/111` | 整块功能未接线（多为 2026-12-19 "端点扩展" 新增） |

### 2.2 完整 40 项清单（方法 @ 文件:行）

1. `addIssueAssignees` — `gh_api_milestones.dart:98`
2. `attachReadCache` — `gh_api.dart:114`（基础成员，`domain_bridge.dart` 调用，非 surface 端点）
3. `blobText` — `gh_api.dart:458`（内部用）
4. `branchHeadSha` — `gh_api.dart:825`
5. `checkRuns` — `gh_api_checks.dart:12`
6. `checkSummaryForRef` — `gh_api_checks.dart:32`
7. `closePull` — `gh_api_pulls.dart:121`
8. `combinedStatus` — `gh_api_checks.dart:21`
9. `createPull` — `gh_api_pulls.dart:239`
10. `createPullReview` — `gh_api_pulls.dart:144`
11. `createPullReviewComment` — `gh_api_pulls.dart:193`
12. `deleteContent` — `gh_api.dart:799`
13. `deleteContentLocked` — `gh_api.dart:719`
14. `deleteRepoSubscription` — `gh_api_repos_meta.dart:89`
15. `loadDraft` — `gh_api_drafts.dart:68`
16. `myOrgs` — `gh_api_users.dart:123`
17. `notificationThreadSubscription` — `gh_api_notifications.dart:63`
18. `orgMembers` — `gh_api_users.dart:111`
19. `orgProfile` — `gh_api_users.dart:101`
20. `orgRepos` — `gh_api_repos.dart:56`
21. `pullCommits` — `gh_api_pulls.dart:49`
22. `pullMergeable` — `gh_api_pulls.dart:105`
23. `pullReviewComments` — `gh_api_pulls.dart:180`
24. `pullReviews` — `gh_api_pulls.dart:167`
25. `pullTimeline` — `gh_api_pulls.dart:224`
26. `removeIssueAssignee` — `gh_api_milestones.dart:111`
27. `removeRequestedReviewers` — `gh_api_pulls.dart:297`
28. `reopenPull` — `gh_api_pulls.dart:131`
29. `repoForks` — `gh_api_repos_meta.dart:129`
30. `repoSettingsSubscription` — `gh_api_repos_meta.dart:65`
31. `requestReviewers` — `gh_api_pulls.dart:284`
32. `setRepoSubscription` — `gh_api_repos_meta.dart:73`
33. `subscribeNotificationThread` — `gh_api_notifications.dart:71`
34. `unsubscribeNotificationThread` — `gh_api_notifications.dart:83`
35. `updatePull` — `gh_api_pulls.dart:263`
36. `updatePullBranch` — `gh_api_pulls.dart:310`
37. `userFollowers` — `gh_api_users.dart:28`
38. `userFollowing` — `gh_api_users.dart:40`
39. `workflowRunLogsUrl` — `gh_api_actions.dart:103`（`IxActionLogs` 域内用）
40. `writeCname` — `gh_api_pages.dart:67`

> 注：`mergePull` 在 surface 也无真实调用（只在 `action_runner.dart:39` 的注释里出现）→ 实际也属"PR 整组死"；本次按"标识符出现"口径仍计入已出现，**建议一并视为零调用**。`user`/`org` 在 surface 有 `userProfile`/`orgProfile` 包装调用，但 `user` 本身在 40 之外的零调用表里见上（`user` 未被 surface 直接调）。`pull_page.dart` 只调 `pull`/`pullFiles`（`pull_page.dart:79,128`），未调 `pullReviews`/`pullCommits`/`pullMergeable`/`pullTimeline`。

---

## 3. 已核实无缺陷（避免误报）

| 点 | 核实结论 | 位置 |
|---|---|---|
| 缓存账号捕获与竞态 | 请求开始捕获 `cacheAccount`，写回前 `sameAccount`/`sameEpoch` 复核 | `gh_client.dart:793-796, 930-945` |
| 只读缓存命中回填 Link | `get` 返回 `(body, link)`，命中 `headers:{'link':…}` | `gh_client.dart:812-818` |
| 206 截断不入缓存 | `response.statusCode != 206` 才回填 | `gh_client.dart:932-945` |
| 写操作失效 | 非 GET 成功 → `_httpCache.invalidate()` + `_readCache.clear()` | `gh_client.dart:951-955` |
| `GhReadCache.clear` | 递增 epoch + 按 `ogl.rc.v1.` 前缀删旧条目 | `gh_read_cache.dart:176-207` |
| `GhReadCache` 账号隔离 | 键 = sha256(account\npath\ncanonicalQuery) | `gh_read_cache.dart:64-100` |
| `_Semaphore` 许可转交 | release 直接交队首等待者、`_used` 不变，不击穿上限 | `gh_client.dart:522-545` |
| `GhRequest.toUrl` https | `http://` 抛 ArgumentError；仅同源附 token | `gh_client.dart:396-420, 869-880` |
| `jsonList` 严格性 | 非数组/解析失败抛 FormatException（不静默空） | `gh_client.dart:461-486` |
| `jsonAsList` 单对象兼容 | Map → 1 元素列表 | `gh_client.dart:490-505` |
| `GhContent.fromJson` 空文件/截断 | `hasContentKey` 区分；`isTooLarge` 判 `!hasBody && size>0` | `gh_models.dart:651-690` |
| `decodeContent` | 非 base64 encoding → null；解码失败 → null；UTF-8 | `gh_models.dart:749-760` |
| `GhRepo.fromJson` | stars/forks/watchers/subscribers 映射正确；permissions 缺失 → null | `gh_models.dart:224-270` |
| 401 只对带 token 请求标 expired | `carriedToken` + 账号比对防切号竞态 | `gh_client.dart:1055-1069` |
| `switchTo` 拒绝无 token 账号 | `hasToken` 校验后返回 false | `gh_auth.dart:406-414` |
| `removeAccount` 删除顺序 | 先删令牌→删元数据→清 activeKey→（游客留 guest） | `gh_auth.dart:461-497` |
| 损坏元数据隔离 | 写 `ogl.gh.corrupt.*` 不再枚举（不套娃） | `gh_auth.dart:250-275` |
| OAuth state/PKCE | state=ogl-+32B secure random；S256；state 不符回 400 不 end 等待；先 complete 再 respond；结束后回调回 410 | `gh_oauth_webflow_io.dart:60-64, 118-161` |
| OAuth 取消/超时 | cancel → fail(499) 立即结束；timeout → 408；finally 解绑 listener+等 pending 400ms+close server | `gh_oauth_webflow_io.dart:96-100, 167-195` |
| OAuth 回调页安全 | HtmlEscape + CSP + nosniff + no-store | `gh_oauth_webflow_io.dart:199-211, 303` |
| `GhApi.content` 缓存命中 raw | 回填 `raw:{encoding:'base64',content}`（file_preview 可解码）；>1MB 给 isTooLarge | `gh_api.dart:257-285` |
| `_isEmptyRepositoryMessage` | 只认 409/404 "repository is empty" 文案 | `gh_api.dart:377-382` |
| `listDirectory` 严格解析 | 非数组抛 FormatException | `gh_api.dart:414-452` |
| `CacheRemote.read` 空文件判定 | `!isDirectory && size==0 && sha.isNotEmpty` → ''；否则抛（防 D1 放行） | `gh_api_cache_remote.dart:96-118` |
| `putContentLocked` 裸写 D1 兜底 | 空 baseSha+非 force 先探测→存在→requiresRead；force 需 confirmed；409/422→staleSha；永不抛 | `gh_api.dart:543-640` |
| `deleteContentLocked` 裸写 D7 | 未 confirmed → needsConfirmation | `gh_api.dart:719-740` |
| `commitFiles` 基线 tree 防线 | `baseTree.isEmpty` → 抛（防清空仓库） | `gh_api.dart:846-853` |
| `_commitRaw` 同防线 | `baseTree.isEmpty` / `headSha.isEmpty` / blob/tree/commit sha 空 → 抛 | `repo_file_service.dart:1493-1585` |
| 多批链式基线 | 上一批 commit SHA 作下一批 expectedHeadSha；未传时读 head | `repo_file_service.dart:744-850` |
| 目录 rename 派生路径 | `'$target/${item.path.substring(prefix.length)}'` + `validateDerivedPath`；防移入自身；目标已存在拒绝 | `repo_file_service.dart:1053-1117` |
| 目标已存在拒绝 | create/rename/copy 都 `_probePath`→`exists`；批内重复目标拒绝 | `repo_file_service.dart:970-1000, 1130-1150` |
| `_readPayload` 分支顺序 | symlink/gitlink→reference；>100MB→reference；否则 base64→文本/字节（UTF-8 严校） | `repo_file_service.dart:1369-1410` |
| 取消语义 | `_RepoFileCancelled`→`cancelled:`；已执行块如实汇报；`aborted:` 标未执行 | `repo_file_service.dart:790-880` |
| batch 空/嵌套批量拒绝 | `ops.isEmpty`→invalidOp；`op.op.isBatchKind`→invalidOp | `repo_file_service.dart:714-740` |
| `updateRepo` memo | 默认分支变化更新 `_defaultBranchMemo` | `gh_api_repos.dart:125-127` |
| `readmeExcerpt` raw 冲突 | `cacheBypass:true` + 显式 accept | `gh_api_search.dart:73-82` |
| `listDirectory` 空仓库 409/404 文案 | 只折"repository is empty" | `gh_api.dart:377-405` |

---

## 4. 最值得先修 3 件

1. **#28 草稿/缓存键在 `expired` 态漂移到 `guest`**（`gh_auth.dart:311-325` + `domain_bridge.dart:202-204, 233` + `gh_api_drafts.dart:14-41`）
   - 现象：`activeAccountId()` 在 `expired` 态返回 null → `_accountIdProvider` 返回 `'guest'`。草稿箱 `drafts()` 过滤 `accountId == 'guest'` → **expired 态草稿箱空**；编辑器 `saveDraft` 把草稿写进 `guest` 键 → 重新登录后新 `user-<id>` 过滤不到 → **用户觉得草稿丢了**。
   - 修法：`GhAuthService` 增 `persistedAccountId()`（读 `activeKey`，不因 expired 返回 null），缓存/草稿 key 用它；`activeAccountId()` 保留"是否可发请求"的语义。

2. **#11 `switchTo` 的同态短路吞掉 `notifyListeners`**（`gh_auth.dart:406-431` + `:213-221`）
   - 现象：signedIn → signedIn 切号时 `_setState(signedIn)`（reason 均 null）同值短路 return，不 notify；只靠 `OgLDomainBus.emit(accountSwitched)`。`client_shell.dart:115` 等 `auth.state` 监听者不刷新；两类订阅路径不一致。
   - 修法：`switchTo` 成功后无条件 `notifyListeners()`；或 `_setState` 加 `force` 参数。

3. **#1 `_trackedKeys` 256 上限导致 `invalidateReadCache()` 漏失效**（`gh_api.dart:137-180`）
   - 现象：长会话读过 >256 个 key 后，被 FIFO 丢掉的 key 在下拉刷新/切号时不再 invalidate；`content()`/`listDirectory()` 的 30s/1min 缓存继续返回旧值（手动刷新无效直到 TTL）。
   - 修法：`ConsistencyCache` 契约加 `clearScope(scope)`/`clearAll()`，`invalidateReadCache()` 调它；或去掉 256 上限（成功 invalidate 后才移除 key）。

（次优先：#6 409/422 冲突丢服务端原话并错归 staleSha；#15 OAuth `access_token as String?` 裸强转；#4 403 主限流不写冷却表。）

---

## 5. 计数

| 项 | 数 |
|---|---|
| 缺陷条目（表内） | **62 条**（其中"已核实无缺陷"的核查记录 9 条：#18/#19/#21/#31/#33/#50/#58/#59/#62 → 实际缺陷记录 **53 条**） |
| 其中 P0 | **0** |
| 其中 P1 | **4**（#1、#6、#11、#28） |
| 其中 P2 | 其余（含 3 条跨批确认项：#32、#37、#54） |
| 零调用端点 | **40 个**（端点级 **32** + 内部/基础 8） |
| 已核实无缺陷 | **~30 项**（第 3 节表） |
| 覆盖文件 | `lib/domain/gh/**` 36 个 dart + `domain_bridge.dart` + `lib/domain/contract/**` 抽查；surface 仅做零调用比对与 auth/缓存接线核对 |

> 计数说明：表内含若干"已核实无缺陷"的核查记录（#18、#19、#21、#31、#33、#50、#58、#59、#62），它们不是缺陷。P1 实为 **4 条**（#1、#6、#11、#28）；若把 #6 视为"文案/语义不精确"降级则 P1 为 3 条。P2 约 49 条。
