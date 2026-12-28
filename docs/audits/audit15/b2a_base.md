# 批2-A 审计：base（disk / net / log）（只读）

- 扫描范围：`lib/base/**` 全部 38 个文件（8162 行）——`disk/`（disk_cache / journal / draft / guard / storage / app_dirs / platform_io_impl 等）、`net/`（net_bridge / net_dns / net_transport / retry / sensitive / transport/*）、`log/`（log_dirs / log_dirs_platform_io）、`base_bridge.dart` / `base_bootstrap.dart`
- 方法：全文通读（大文件分段）+ `rg -n` 取行号；必要处对照 `lib/kernel/contract/*`、`lib/domain/domain_bridge.dart`、`lib/domain/ix/*` 与 `lib/main.dart` 的接线（只读）
- 只读审计：**未修改仓库任何文件**；本报告是唯一产出
- 说明：本目录已含此前轮次的修复注释（`v28.13` / `v28.14` / `审计 b2a #n` / `6 P2-x`），本报告只报**当前代码仍然存在**的问题；已被先前修复覆盖的不再重复

---

## 一、问题清单

### P0

无（未发现可被远程输入直接利用、或导致用户已提交数据静默丢失的当前问题）。

---

### P1

| # | 文件:行 | 现象/证据 | 影响 | 严重度 | 建议修法 |
|---|---|---|---|---|---|
| 1 | lib/base/net/net_bridge.dart:69-82 | `dnsSummary` 把 `lastResolvedVia` 当 `'doh…' / 'udp…' / 'system…'` 前缀解析（73-79 行），但 `DnsService` 写入的值是**服务商 id**（`net_dns.dart:1143/1148/1170` 返回 `serverId: server.id`，如 `alidns`/`cloudflare`；`1059/1065/1079` 写 `_remember(host, addresses, serverId)`）。于是自定义模式下只要解析成功：`via = actual`（如 `alidns`），与 `policy.preferDoh ? 'DoH' : '明文 UDP'` 永不相等 → 82 行恒返回 `'$configured · ⚠ 已回退到：alidns'` | 设置页「网络」与系统信息里的 DNS 摘要**永远显示 ⚠ 已回退**（实际用的是用户选的服务商）；用户会以为自定义 DNS 失效，与该方法「如实呈现实际通道、不静默降级」的设计目的正相反 | P1 | `lastResolvedVia` 值域与展示解耦：`_remember` 写入 `'doh:<serverId>' / 'udp:<serverId>' / 'system' / 'system(fallback)'`（`DnsAnswer.serverId` 同步），或 `dnsSummary` 改为「`actual` 属于 `policy.servers` 的 id（且不含 fallback）⇒ 未回退」，只在 `actual == 'system'/'system(fallback)'` 或不在服务器列表时打 ⚠ |
| 2 | lib/base/net/net_dns.dart:860-940（923 `_inFlight.clear()`）、1028-1100（1065/1079 `_remember`） | `applySelection` 切换策略时清 `cache` 与 `_inFlight`，但**正在执行的旧策略 `_resolveUncached` 不会被取消、也不校验「我还是当前策略吗」**：旧任务完成后照常 `_remember(host, addresses, 旧 serverId)`（1065/1079）＋`_lastVia = 旧值`。切到 system 后旧自定义答案被写回刚清空的缓存（TTL 5 分钟） | 用户把 DNS 从自定义切到系统（或换服务器）后，在途查询的**旧答案/被污染的旧 IP 又被写回新缓存**并占据 5 分钟，界面 `lastResolvedVia` 也是旧值——正是该函数注释声称要修掉的「设置改了却没生效」 | P1 | `DnsService` 加 `int _policyGeneration`；`applySelection` 变更时 `++`；`resolve()` 捕获 `gen`，`_resolveUncached` 返回后只有 `gen == _policyGeneration` 才 `_remember`（否则只返回不落缓存，`_lastVia` 不动） |

---

### P2

| # | 文件:行 | 现象/证据 | 影响 | 严重度 | 建议修法 |
|---|---|---|---|---|---|
| 3 | lib/base/disk/disk_guard.dart:169-241（184-190） | `check()` 里 pending 统计失败时 `_emit('OGL-DISK-G04')`，但 G04 **没有加入 `issues` 列表**（194 起只 add G01/G02/G03）→ 236-240 行 `_activeIssues.clear()` 后无 G04，`isHealthy`/`snapshot.issues` 仍为健康；同时 `check()` 在 `await pendingCount()` 处让出（181），而 `_maybeAutoCheck`（153-164，由 onLog 同步触发）与外部 `guard.check()` 可**并发**：后完成的旧巡检会把 `_activeIssues` 覆盖成自己的快照（`_checkedAt` 也在开头 171 赋值），并与 `_emit` 冷却判定交错 | journal 读取失败（KV 损坏 / 磁盘错误）时门禁快照谎报 healthy；并发巡检下门禁 issue 列表会回退/丢项 | P2 | 把 G04 写入 `issues`（或单独字段 `journalStatError`）；`check()` 加重入保护（`_checking` + 共享 Future）或在结尾用 `generation` 判定不覆盖更新的结果；`_checkedAt` 在结束时写 |
| 4 | lib/base/disk/disk_guard.dart:130-150,217-229,236-260（`_writeFailureCodes` 301-304、`_isWriteFailure` 307-341） | `_writeFailureCodes` 含 `OGL-CONS-004-ERR`（**周期性淘汰失败**，来自 `disk_cache.dart:1092-1103` 的 `catchError`），它被计入「写失败」滑动窗口并触发 G02「写失败累计超阈值」；另外 `_isWriteFailure` 末尾 `return entry.tag == 'CACHE' \|\| entry.tag == 'DISK'` 会把任何未列码的 error 级 CACHE/DISK 日志都当写失败，与注释「只认真正的落盘失败」不符 | 缓存淘汰失败（如单文件删除失败）或其它 CACHE 错误被误报成「写入失败 N 次」→ 门禁/通知中心文案与事实不符，真写失败被噪声淹没 | P2 | 把 `OGL-CONS-004-ERR` 移出 `_writeFailureCodes`（另设 G02b 或归入 errorCount）；末尾兜底改为显式白名单/仅 `OGL-DISK-` 前缀，并对未知 CACHE 错误只计数不进写失败窗口 |
| 5 | lib/base/disk/platform_io_impl.dart:585-592 | `PlatformStorage.open(folder:)` 命中 `_opened` 缓存时只判 `rootOverride == null`，**不比较 `folder`**：先 `open(folder:'ohgithublost')` 后再 `open(folder:'other')` 仍返回第一个根；且 `_opened` 为静态无 in-flight 合并，两个并发 `open()`（均无 override）会各自建目录+三次 `sweepTemp` 再各自覆盖 `_opened` | `folder` 形参失效（第二次调用拿到错误目录）；并发装配重复清扫并产生两个不同的 `PlatformStorage`（KV 实例不共享） | P2 | 缓存键含 `folder`：`if (cached != null && cached._folder == folder && rootOverride == null)`；并发去重（`_opening` Future 按 folder 缓存） |
| 6 | lib/base/disk/disk_journal.dart:267-282,314-331 | `fail()` 里 `attempts = record.attempts + 1; if (attempts >= maxAttempts) await _abandonLocked(id, ...)`；`_abandonLocked` 用 `record.copyWith(status: abandoned, lastError: reason)`，**没有把递增后的 attempts 写回** | 达到上限被放弃的记录落盘为 `attempts = 4`（maxAttempts=5）而 `lastError` 写「重试 5 次仍未成功」，数据自相矛盾；若 UI/诊断读 attempts 会显示少一次 | P2 | `_abandonLocked` 增加 `int? attempts` 参数（`fail` 传 `attempts`，`abandon` 传 null），`copyWith(attempts: attempts)` 一并持久化 |
| 7 | lib/base/disk/draft/disk_draft.dart:256-290（256-277 过期分支、278-289 超量分支），配合 193 `save` 内 `await prune()` | `prune()` 先 `all()` 取快照，再**直接** `_store.remove(_keyOf(r.key))`，不经 `_ordered` 逐键锁；`save(keyY)` 与 `prune()` 并发时：prune 的快照里 Y 是旧记录（已过期/超量），随后 Y 的新内容刚写入即被 prune 按 key 删掉；`save` 在自身 `_ordered(keyX)` 锁内调用 `prune()` 只保护 X，保护不到 Y | 并发保存草稿时，刚保存的新草稿可能被一次清理整条删除（用户输入丢失），且该删除无诊断留痕 | P2 | `prune` 的删除改走 `discard(r.key)`（同键锁）并在锁内**复核**最新记录的 `updatedAt`/是否仍超量（与 `disk_cache._evictIfStale` 同思路）；或把 prune 移出 `save` 的锁（`unawaited` 节流 + 复核） |
| 8 | lib/base/disk/storage/og_l_storage.dart:126-155 | `ensureLoaded` 用 `_loadFuture` single-flight，但 `setSafTreeUri`（150-155）不参与该 Future：若 `ensureLoaded()` 的磁盘读取仍在途（yield 中），用户此时选新目录 → `setSafTreeUri` 写盘并置 `_safUri=新值`，随后旧 `_loadSafConfig` 完成把 `_safUri` 覆盖回**旧值**；`_safLoaded` 已为 true，之后不再重载 | 用户刚选的 SAF 目录在本进程内被旧配置覆盖（界面/导出都走旧目录），重启前一直错；且内存值与刚写入磁盘的值不一致 | P2 | `setSafTreeUri` 里 `_loadFuture = null` 并把 `_safUri` 记为「已显式设置」；`_loadSafConfig` 完成时若 `_safExplicit` 为 true 则丢弃加载结果（或用 generation 比较） |
| 9 | lib/base/disk/platform_io_impl.dart:178-254（196-207 `_saveIndex`）、241-247 | `_packTooLong` 先 `_index()` 读全表 → 修改 → `_saveIndex` 写全表，**读改写无互斥**；并发写两个超长路径 KV/Journal/草稿时，后写者覆盖前者的索引项（`_saveIndex` 只保证单次写原子，不保证合并） | Windows 长路径回退路径下，并发写会丢索引项 → 先前收纳的记录被 `_index()` 视为不存在（`readText`/`_readPacked` 返回 null），KV/Journal/草稿条目「静默消失」（数据事故类） | P2 | `IoDiskFileStore` 内加 `Future<void> _indexLock`（串行化 `_packTooLong`/`_deletePacked` 的读改写），或每次改完重新读取索引合并后写 |
| 10 | lib/base/disk/platform_io_impl.dart:342-370 | `list()` 先收目录项（346-364）再追加索引中的被收纳项（365-369），**不判重**：同名文件若同时存在磁盘与索引，`names` 出现两次；`IoDiskKv.keys()`（444-471）据此返回重复键，`WriteJournal.records()`/`DraftStore.all()` 会把同一条记录统计两次 | 极端场景（收纳后同名文件又被正常写出）下：待同步计数虚高、草稿计数/列表重复 | P2 | 追加前 `if (!names.contains(rest)) names.add(rest)`（或收尾去重） |
| 11 | lib/base/disk/platform_io_impl.dart:523-537 | `PlatformDiskPaths.logRoot()` 返回 `'$root/logs'`，而 base 内日志实际写到 `OgLAppDirs.logging()` = `<publicOrFallbackRoot>/logging`（`app_dirs.dart:132-133`，被 `log_dirs_platform_io.dart:17` 使用）；且 `PlatformStorage` 的 `root` 是 app support 目录下的 `ohgithublost`（617-620），与 `OgLAppDirs.root()` 的公共/外部目录不是同一个根。`rg -n logRoot lib test` 只有契约声明 + 本实现，**零消费者** | 同一底座层出现三个根（kv/cache 在 app support、下载/日志在 public root、`logRoot` 承诺 `$root/logs` 无人用）：契约字段与事实不一致，后续若有人按 `paths.logRoot()` 找日志会找不到 | P2 | 让 `PlatformDiskPaths.logRoot()` 返回 `await OgLAppDirs.logging()`（或物理目录改为 `logging` 并统一），并在文档说明「数据库根（app support）≠ 用户可见根（公共目录）」的分工 |
| 12 | lib/base/net/transport/net_read_cache.dart:93-108（`_keyOf`）配合 lib/domain/domain_bridge.dart:172-185 | 缓存键只把 `authorization` 的值摘要进键（`_keyOf` 里 `.where(key == 'authorization')`），`_defaultCacheable` 虽拒绝全部敏感头，但生产接线**传入了自定义 `cacheable`**（domain_bridge:175-184），它只排除 URL 含 `/user`/`oauth` 与 `authorization` 头——`cookie` / `x-api-key` / `proxy-authorization` 等敏感头不在拒绝集合，且不进键 | 若将来任何请求用 cookie / X-Api-Key 鉴权（或误把凭据放这些头），响应会按「无凭据」键进缓存并在 maxAge（2 分钟）内跨账号命中，与本文件第 6 批 C P2-4 的「保守底线」意图相悖 | P2 | 组合两种防御：`cacheable` 改为 `!_defaultCacheable` 之外再判 `!ogLCarriesSensitiveHeader(request.headers)`；`_keyOf` 改为对 `kOgLNetSensitiveHeaders` 全集的值拼入摘要 |
| 13 | lib/base/net/net_dns.dart:452-470（UdpDnsResolver.resolve）、292-338（parseAnswers 只做格式解析）、1006-1008（IPv6 字面量直返） | 明文 UDP 路径对应答地址**完全不做** `ogLIsBlockedLiteralIp` / `ogLIsSafeIpv4` 过滤（DoH 的 `parseDohJson` 有：609-610），返回私网/回环地址也当解析成功并进缓存；`resolve()` 对 IPv6 字面量直接返回，也不像 IPv4（1006）那样校验是否禁止直连 | DNS 污染返回 `127.0.0.1`/`192.168.x`/`169.254.169.254` 时：`DnsService` 认为「解析成功」，不会尝试下一家/回退系统解析；`IoNetTransport.connectionFactory`（io_net_transport.dart:127-140）把 safe 过滤后为空 → 直接抛 SocketException 而非走回退，用户得到的是「连接失败」而不是「备用 DNS 成功」；自检/`lastResolvedVia`/`cache` 也如实展示了这个内网 IP | P2 | `UdpDnsResolver.resolve` 对 `parseAnswers` 结果做与 DoH 相同的过滤（全被过滤 ⇒ 抛 `DnsException('DNS 返回禁止直连地址')`，让上层尝试下一家/回退）；IPv6 字面量同样查 `ogLIsBlockedLiteralIp` |
| 14 | lib/base/net/net_dns.dart:1188-1229（1222-1223） | `_raceStaggered`：所有非首服务器的启动都写成 `Future<void>.delayed(raceStaggerDelay, () => start(server))`，**同一个 200ms 延迟同时到期**（没有累加），与方法名/注释「首个先发，[raceStaggerDelay] 后才并发其余/快乐眼球式竞速」及省射频的动机不符；且胜出后未完成的败者无取消（注释承认） | 首个服务器慢于 200ms 时剩余 4 家同时发 UDP/DoH，与改动前一刀切并发几乎等价，节流省电目的落空（行为与注释不一致） | P2 | 按序累加延迟：`for (var i=1;i<servers.length;i++) Future.delayed(raceStaggerDelay * i, () => start(servers[i]))`；或在注释里明确「200ms 后全部并发（仅首台提前）」 |
| 15 | lib/base/net/net_transport.dart:101-190（`ogLIsBlockedLiteralIp`），尤其 36-84、109-113 | 私网判定覆盖 10/127/0/172.16-31/192.168/169.254/100.64-127 与 IPv6 ::、::1、fe80::/10、fc00::/7、::ffff:a.b.c.d，但**遗漏**：6to4 `2002::/16`（如 `2002:7f00:0001::` = 127.0.0.1 隧道）、Teredo `2001:0000::/32`、NAT64 `64:ff9b::/96`、`198.18.0.0/15`、`192.0.0.0/24`、`224.0.0.0/4`、`240.0.0.0/4`。同一判定被 net_dns 自定义 DNS 校验、扩展重定向守卫、IoNetTransport DNS 结果过滤共用 | 可信 DNS 被投毒返回上述 IPv6 形式时，字面量过滤放行（TLS 证书仍会拦截域名不匹配，但连接已发往内网地址，存在 SSRF 面/连接探测）；加固缺口 | P2 | `_expandIpv6` 后追加：`groups[0]==0x2002`（取内嵌 IPv4 `groups[1..2]` 再判私网）、`groups[0]==0x0064 && groups[1]==0xff9b`、`groups[0]==0x2001 && groups[1]==0`；IPv4 加上述保留段判定 |
| 16 | lib/base/net/transport/range_download_io.dart:218-227 | `fetch` 的 `finally`：`if (!merged) { if (await target.exists()) await target.delete(); }` —— **无论 target 是否为本次 fetch 创建**都删。当前域内接线 `pathFor` 给唯一新路径（ix_download.dart:485），但重试路径会复用上一轮 `_retrySavePaths` 的旧路径（ix_download.dart:523-527），若该路径已有前一轮落盘内容（例如单连接回退已写完而本轮分片失败/取消）会被本次失败删除 | 极端重试/取消时序下删除一个并非本次产生的目标文件（用户已落盘的成品）；违背「失败不留半成品 = 只清本次产物」 | P2 | 进入 `fetch` 时记录 `final existedBefore = await target.exists();`，`finally` 仅在 `!merged && !existedBefore` 时删除 target；分片 `.partN` 同样只删本次创建的 |
| 17 | lib/base/net/transport/range_download_io.dart:328-370（346-361） | `_sendGuarded` 的 `safe` 判定要求 `ogLIsSameOriginUrl(url, next)` **且** `!ogLCarriesSensitiveHeader(headers)`；对普通（无凭据）下载也要求同源，因此 GitHub Release 资产 URL（`api.github.com/.../assets/:id` → 302 `objects.githubusercontent.com`）在 `spec.headers` 非空（带 Authorization / 甚至只带 UA 之外的定制头）时**永不跟随**，直接返回 302 → `probe` 判 `supportsRange:false` / `_fetchPart` 报「分片返回 302」 | 带凭据的资产走不了 Range 分片，全部退回单连接（长文件无法吃满带宽）且日志里看不到「因跨域重定向拒绝」的明确原因；这是策略性取舍但缺可观测性 | P2 | 跨域但**不带凭据**的重定向允许跟随（只对携带敏感头时拒绝并留痕）；在返回 3xx 前写 `OgLLogFile.line('DL', '跨域/不安全重定向被拒绝：...')`，并让 `probe` 把 302 判为「需上层换 URL 再探」而不是直接 `supportsRange:false` |

---

## 二、已核实、无缺陷（避免误报）

| 项 | 核实结论 |
|---|---|
| lib/base/log/log_dirs.dart:33-53 缓存只在冷启动固化 | 有 `ogLInvalidateLogDirectoryCandidates()`，且 `surface_bridge.dart:796` 在权限自检重跑时与 `OgLAppDirs.invalidate()` 一起调用 ✓；首次返回 `out`、二次返回 unmodifiable 的轻微不一致不构成缺陷 |
| lib/base/disk/app_dirs_fs_io.dart:43-87 候选链顺序 | ① public → ② `getExternalStorageDirectory()/ogl`（tier 判 `appExternal`）→ ③ docs → ④ support，全部先真实写入探针 ✓；`categoryFolder` 与中枢枚举一致性由 `test/base/app_dirs_category_test.dart` 锁定 |
| lib/base/disk/disk_cache.dart:691-706 D8 入队时机 | 只有通过 D1/D2/D7 的写才 `enqueue`，被语义拦下的不污染待同步列表 ✓；`write()` catch（326-371）对 `recordJournal:false` 跳 `failByKey`（避免 replay 双重计数）✓ |
| disk_cache `_KeyedMutex`（64-104） | `_tails` 的清理用 `identical(_tails[key], completer.future)` 只删自己那格；前序失败被 `onPreviousFailed` 留痕后继续执行 ✓（`_wireMutexDiagnostics` 只在 `read` 惰性接线，`write/delete` 路径未接属轻微：首次操作若为写，前序失败不留痕） |
| disk_cache `_evictIfStale`（1169-1184） | 在逐键锁内**复核** `fetchedAt` 再删，避免扫描—删除窗口误删热数据 ✓ |
| disk_cache `purgeOrphans`（548-571） | 只认 `.txt` blob，判定基于现存索引集合；索引在/文件丢由 `_loadLocal`（1118-1121）自愈 ✓（与并发写的窗口仅导致缓存失效后回源，不涉用户数据） |
| disk_cache D5 回读（740-790） | 远端提交成功后，本地缓存/草稿/日志任一步失败都只降级告警、不改判失败；回读失败**不写**「服务端 sha + 本地内容」的伪条目（b2a #1 修复在位）✓。注：`readbackAttempts` 默认 1（160），`readbackDelay` 实际不会被用到，与「带少量重试」注释略不符（无功能缺陷） |
| disk_journal `copyWith`（141-167） | 透传 `force` / `hadRebase`（B2-A-06/C-17 修复在位）✓；`fromJson` 异常返回 null 并由 `records()` 记 `OGL-JOURNAL-005` 后删除 ✓ |
| disk_guard 自激防护（126-135, 264-285） | `OGL-DISK-G*` 前缀过滤 + `_emitting` 重入闸门两道防线在位；`_emit` 用 `try/finally` 复位 `_emitting` ✓ |
| draft `DraftStore._ordered`（119-137） | 队列内不再调公开入队方法；`identical` 只清自己那格 ✓；`clearAccount` 按账号清、不误删其它账号 ✓ |
| platform_io_impl 原子写（147-170） | 唯一临时名（微秒+序号）→ `flush:true` → `rename`；失败清残骸后走长路径收纳回退 ✓；`sweepTemp` 返回 `failed` 列表（调用方 `PlatformStorage.open:600-602` 未消费返回值，可留痕但无功能缺陷） |
| platform_io_impl `abs()`（100-121） | `..` 拒绝、前导 `/` 归一到根内、Windows 非法字符/保留名校验 ✓ |
| platform_io_impl `_readPacked`（267-295） | 包损坏/IO 失败抛 StateError 而非伪装 null（B2-A-10 修复在位）；`_index()` 自身读坏仍回空 Map（`_saveIndex` 原子写降低概率，见 #9） |
| io_net_transport 重定向守卫（349-435） | 手动跟随、`followRedirects=false`、同源判定统一 `ogLIsSameOriginUrl`、302/303 仅 POST 降级且剔除 body 绑定头、跨主机一律不跟随 ✓ |
| io_net_transport `_syncPolicy`（211-219） | 每次 `send` 前按 `policy.mode` 变更重装/撤销 `connectionFactory`（切回 system 会置 null）✓；`connectionFactory` 闭包每次用当前 `dns.resolve`，换自定义 IP 无需重装 ✓ |
| net_transport `ResilientTransport.send`（325-520） | 换跳不消耗重试预算、直连永远保留为最后一跳、`retryableMethods` 默认仅 GET/HEAD、429 不在传输层长睡、5xx 终态 `onFailure` 计入观测（6 P2-4 在位）✓ |
| net_mirror `MirrorChannel.apply`（42-64） | 反引用从大到小替换避免 `$1` 吃 `$10`；`_regexCache` 以 pattern 为键（无上限，但通道数有限）✓；`MirrorSelector` 的 `skip` 过滤正确（`advanceHop` 不会重复同一镜像） |
| net_sensitive（12-75） | 同源判定含 scheme/host/port、小写与末尾点归一、默认端口；敏感头集合含 authorization/proxy-authorization/cookie/x-auth-token/api-key/x-api-key ✓ |
| net_read_cache（268-311） | 只缓存 2xx 且非 206、只 GET（默认）、命中 LRU 触碰、过期移除、invalidate 代次（`_generation`）阻止在途响应写回 ✓ |
| net_self_test（34-76 / impl 88-127） | 同主机 30s 缓存 + 在途合并；TLS/HTTPClient 探针在 finally 成对释放 socket/client ✓ |
| range_download `OgLChunkPlan.of`（66-87） | 用 floor 保证前 n-1 片 = base（≥ minChunk），余数归最后一片，并集覆盖 0..total-1 ✓ |
| range_download `_fetchPart`（252-326） | 强制校验 206 + `Content-Range` 区间逐字节对齐 + 总量一致；取消时长度不符判 `DownloadCanceled`；`response.timeout(_kIdleTimeout)` 管空闲超时 ✓ |
| range_download `fetch` 失败收口（168-186） | 改成 `Future.wait` 等所有分片收敛成值再判首错，避免 finally 在其它分片仍在写 `.partN` 时删文件（B1-A-15 修复在位）✓ |
| log_dirs_platform_io（13-39） | 三候选各自 try/catch，单源失败不影响后续 ✓ |
| base_bootstrap（22-42） | 平台存储失败时回退内存实现并把 error 交由 `main.dart:341-353` 上报告警（不静默）✓；`main.dart:286-299` 另有 8s 超时兜底 |

---

## 三、备注（不单列为缺陷，供修复批次参考）

1. `lib/base/disk/disk_cache.dart:1076` `_saveLocal` 在**持键锁**内调 `_maybePrune()`（`unawaited(prune())`）：prune 会走同键 `_evictIfStale` 等锁释放，未发现死锁；但每次写触发的 prune 是 O(N) 全量扫描（索引枚举 + 逐条读 meta），20 次写入或 10 分钟一次、缓存 512 条时开销可接受。
2. `lib/base/disk/draft/disk_draft.dart:193` 每次 `save` 都 `await prune()`（全量 `all()` + 反序列化全部草稿）——编辑器按防抖频率保存时，草稿多（≤100）时每次保存都全扫一遍，属可优化点（可改按计数/时间节流）。
3. `lib/base/disk/disk_cache.dart:310-316` `invalidate(key)` 只锁该键；`purge()`（520-540）不持全局锁，与并发写存在「刚写 blob 即被 purgeOrphans 删」的窗口，后果仅是缓存未命中回源（自愈），不涉及用户数据。
4. `lib/base/disk/storage/og_l_storage.dart:195-207` `exportToSaf` 连续 2 次导出失败即 `setSafTreeUri(null)` 清除并**删除**磁盘上的授权配置：若两次失败只是瞬时磁盘满/单文件错误，也会强制用户重新选文件夹（清的是持久授权）。建议仅对可识别为「授权失效/权限拒绝」的错误计数，其余失败保留授权。
5. `lib/base/net/net_dns.dart:1222-1223` 竞速中败者未取消、`remaining` 在已完成后递减可为负（`settleError` 在 `!completer.isCompleted` 保护下不会二次 complete，无崩溃风险）。
6. `lib/base/net/transport/io_net_transport.dart:52-63` `IoDnsHttpClient` 与 `IoNetTransport._client` 都没有 dispose/close 入口（`NetModule` 无 onStop）；`HttpClient.idleTimeout` 3s 会回收连接，对象随模块 GC，泄漏风险低。
7. `lib/base/net/net_transport.dart:437-447`（响应分支）每次重试可重试状态码时都会先 `_observer.onResponse`，最终再 `onFailure`：`requests`/`failures` 统计口径是「尝试级」而非「逻辑请求级」，G01 失败率按窗口增量计算因此影响很小，但与「失败率 = 失败请求/请求数」的直觉略不同。
8. `lib/base/disk/app_dirs.dart:76-90` `tierOf` 对 `/storage/emulated/0/Android/data`（无尾斜杠）不判 `appExternal`；实际路径均带 `/Android/data/<pkg>`，无实证影响，顺手可改为 `contains('/Android/data/') || endsWith('/Android/data')`。
9. `lib/base/disk/storage/og_l_storage_saf_io.dart:110-114` `localFileExists` 用 `existsSync()`（同步 I/O 在调用线程），单次文件存在性检查可接受。
10. `lib/base/disk/app_dirs.dart:121-130` `root()` 的 `_rootCache` 无 in-flight 合并，冷启动并发调用会重复做 3–4 次真实写入探针（每次 3 次 I/O）；性能项。
