/// L2 中枢级 · API 逻辑：GitHub 请求客户端。
///
/// ## 它负责的五件事（其余一概不管）
/// 1. **认证头**：从保险库取当前账号令牌，注入 `Authorization`；
/// 2. **限流避让**：解析 `x-ratelimit-*`，**剩余为 0 时不发请求**，直接告知何时恢复；
/// 3. **并发上限**：批量操作排队，避免触发 Secondary Rate Limit；
/// 4. **分页**：解析 `Link` 头，提供安全上限的流式遍历；
/// 5. **错误映射**：把 HTTP 语义翻译成**类型化异常**（401/403/404/409/422/限流）。
///
/// ## 不做的事
/// 不做缓存、不做业务模型、不做重试（重试在底座 [ResilientTransport] 里）。
library;

import 'dart:async';
import 'dart:convert';

import '../../kernel/contract/disk_types.dart';
import '../../kernel/contract/error_model.dart';
import '../../kernel/contract/net_types.dart';
import '../../kernel/diagnostics.dart';
import '../../kernel/log/og_l_log_file.dart';
import 'gh_auth.dart';
import 'gh_models.dart';
import 'gh_read_cache.dart';

/// 限流额度快照。
class GhRateLimit {
  /// 创建额度。
  const GhRateLimit({
    required this.limit,
    required this.remaining,
    required this.resetAt,
    this.resource = 'core',
  });

  /// 上限。
  final int limit;

  /// 剩余。
  final int remaining;

  /// 恢复时间。
  final DateTime resetAt;

  /// 资源类别（`core` / `search` / `graphql`）。
  final String resource;

  /// 是否已耗尽。
  bool get isExhausted => remaining <= 0;

  /// 距恢复还有多久。
  Duration get untilReset {
    final delta = resetAt.difference(DateTime.now());
    return delta.isNegative ? Duration.zero : delta;
  }

  /// 从响应头解析（缺头时返回 `null`）。
  static GhRateLimit? fromHeaders(Map<String, String> headers) {
    final limit = int.tryParse(headers['x-ratelimit-limit'] ?? '');
    final remaining = int.tryParse(headers['x-ratelimit-remaining'] ?? '');
    final resetEpoch = int.tryParse(headers['x-ratelimit-reset'] ?? '');
    if (limit == null || remaining == null || resetEpoch == null) {
      return null;
    }
    return GhRateLimit(
      limit: limit,
      remaining: remaining,
      resetAt: DateTime.fromMillisecondsSinceEpoch(
        resetEpoch * 1000,
        isUtc: true,
      ),
      resource: headers['x-ratelimit-resource'] ?? 'core',
    );
  }

  /// 序列化。
  Map<String, Object?> toJson() => <String, Object?>{
        'limit': limit,
        'remaining': remaining,
        'resetAt': resetAt.toIso8601String(),
        'resource': resource,
      };

  @override
  String toString() =>
      'GhRateLimit($remaining/$limit, reset in ${untilReset.inMinutes}min)';
}

/// 未认证 / 令牌失效。
class GhAuthException implements Exception, OgLError {
  /// 创建异常。
  const GhAuthException(this.message, {this.statusCode});

  /// 说明。
  @override
  final String message;

  /// 状态码。
  final int? statusCode;

  @override
  String get code => 'OGL-GH-${statusCode ?? 0}';

  @override
  OgLErrorDomain get errorDomain => OgLErrorDomain.gh;

  /// 系统统一的本地化键（与 error_presenter 的旧映射保持一致）。
  @override
  String get userKey {
    final int? c = statusCode;
    if (c == 405) {
      return 'errorNotMergeable';
    }
    if (c == 499) {
      return 'errorCancelled';
    }
    if (c == 408) {
      return 'errorTimeout';
    }
    if (c == 490) {
      return 'errorBrowser';
    }
    if (c == 422 || c == 409) {
      return 'errorRejected';
    }
    if (c != null && c >= 500) {
      return 'errorServer';
    }
    return 'errorAuth';
  }

  @override
  bool get retryable => (statusCode ?? 0) >= 500;

  @override
  Map<String, Object?>? get data =>
      statusCode == null ? null : <String, Object?>{'status': statusCode};

  @override
  String toString() => 'GhAuthException(${statusCode ?? '-'}): $message';
}

/// PR 当前无法合并（405 / 422：冲突、缺必需评审 / 检查未通过、head 被改）。
///
/// 与 [GhAuthException] 分开：以前 405 落到「请求失败（HTTP 405）」→ presenter
/// 归成 errorAuth「请检查令牌权限」，把用户引向完全错误的方向。
class GhUnmergeableException implements Exception, OgLError {
  /// 创建异常。
  const GhUnmergeableException(this.message, {this.statusCode = 405});

  /// 诊断消息（只进日志）。
  @override
  final String message;

  /// HTTP 状态码。
  final int statusCode;

  @override
  String get code => 'OGL-GH-$statusCode';

  @override
  OgLErrorDomain get errorDomain => OgLErrorDomain.gh;

  @override
  String get userKey => 'errorNotMergeable';

  @override
  bool get retryable => false;

  @override
  Map<String, Object?>? get data => <String, Object?>{'status': statusCode};

  @override
  String toString() => 'GhUnmergeableException($statusCode): $message';
}

/// 限流（含 Secondary Rate Limit）。
class GhRateLimitException implements Exception, OgLError {
  /// 创建异常。
  const GhRateLimitException({
    required this.message,
    this.resetAt,
    this.retryAfter,
    this.secondary = false,
  });

  /// 说明。
  @override
  final String message;

  /// 主限流恢复时间。
  final DateTime? resetAt;

  /// 次要限流的退避建议。
  final Duration? retryAfter;

  /// 是否为次要限流（短时高频触发）。
  final bool secondary;

  @override
  String get code => 'OGL-GH-429';

  @override
  OgLErrorDomain get errorDomain => OgLErrorDomain.gh;

  @override
  String get userKey => 'errorRateLimited';

  @override
  bool get retryable => true;

  @override
  Map<String, Object?>? get data => <String, Object?>{
        'secondary': secondary,
        if (resetAt != null) 'resetAt': resetAt!.toIso8601String(),
        if (retryAfter != null) 'retryAfterMs': retryAfter!.inMilliseconds,
      };

  @override
  String toString() =>
      'GhRateLimitException(${secondary ? 'secondary' : 'primary'}): $message';
}

/// 资源不存在 / 无权限。
class GhNotFoundException implements Exception, OgLError {
  /// 创建异常。
  ///
  /// [body] 是服务端响应摘要：上层据此区分「仓库确实为空」与
  /// 「分支/路径不存在 / 令牌无权限」，**不允许把一切 404 都当空目录**。
  const GhNotFoundException(this.path, {this.body});

  /// 请求路径。
  final String path;

  /// 服务端响应摘要（可为空）。
  final String? body;

  @override
  String get code => 'OGL-GH-404';

  @override
  OgLErrorDomain get errorDomain => OgLErrorDomain.gh;

  @override
  String get userKey => 'errorNotFound';

  @override
  String get message => 'not found: $path';

  @override
  bool get retryable => false;

  @override
  Map<String, Object?>? get data => <String, Object?>{'path': path};

  @override
  String toString() =>
      'GhNotFoundException($path)${body == null ? '' : ': $body'}';
}

/// 写冲突分类（**领域层投影**）。
///
/// 底座 `WriteConflict` 属于 L1，展示层不得直接依赖；
/// 这里做一层同构投影，让 UI 只认识领域类型。
enum GhWriteConflict {
  /// 无冲突。
  none,

  /// 缺少基线，需先读。
  requiresRead,

  /// 基线过期（远端已被别人改动）——**最常见的误覆盖风险**。
  staleSha,

  /// 危险 / 强制操作需二次确认。
  needsConfirmation,

  /// 目标不存在。
  notFound,

  /// 权限不足。
  forbidden,

  /// 服务端错误。
  server,

  /// 写后回读校验失败。
  verificationFailed,
}

/// 一次加锁写入的结果（供展示层消费；**永不抛**）。
class GhWriteResult {
  /// 创建结果。
  const GhWriteResult({
    required this.ok,
    required this.conflict,
    this.sha,
    this.baseSha,
    this.detail,
    this.remoteContent,
    this.baseContent,
    this.localContent,
  });

  /// 是否成功。
  final bool ok;

  /// 冲突分类。
  final GhWriteConflict conflict;

  /// 成功后的新版本指纹（冲突时为远端最新指纹）。
  final String? sha;

  /// 本次写入所基于的基线指纹。
  final String? baseSha;

  /// 失败说明（D6：必须可感知）。
  final String? detail;

  /// 冲突时的远端内容（可能为 `null` = 未取到）。
  final String? remoteContent;

  /// 冲突时的基线内容（本地缓存仍持有才给）。
  final String? baseContent;

  /// 冲突时用户要写入的本地内容。
  final String? localContent;

  /// 是否允许"查看差异"（三方内容任一可用）。
  bool get canViewDiff =>
      conflict == GhWriteConflict.staleSha ||
      remoteContent != null ||
      baseContent != null;

  /// 是否允许"强制覆盖"（仅基线过期时提供）。
  bool get canForceOverwrite => conflict == GhWriteConflict.staleSha;

  @override
  String toString() => 'GhWriteResult(ok=$ok, conflict=${conflict.name}'
      '${detail == null ? '' : ', detail=$detail'})';
}

/// 一次请求。
class GhRequest {
  /// 创建请求。
  const GhRequest({
    required this.path,
    this.method = NetMethod.get,
    this.query = const <String, String>{},
    this.body,
    this.label,
    this.headers = const <String, String>{},
    this.conflictsAsRemoteConflict = false,
    this.cacheBypass = false,
  });

  /// 路径（`/repos/...`）或完整 URL。
  final String path;

  /// 方法。
  final NetMethod method;

  /// 查询参数。
  final Map<String, String> query;

  /// 请求体（会被 JSON 编码）。
  final Object? body;

  /// 诊断标签。
  final String? label;

  /// **额外请求头**（覆盖同名默认头）。
  ///
  /// 默认头已含 `accept` / `x-github-api-version` / `authorization`；
  /// 需要特殊媒体类型时（例如代码搜索的
  /// `application/vnd.github.text-match+json`）从这里显式覆盖。
  final Map<String, String> headers;

  /// 409/422 是否翻译成 [RemoteConflictException]（内容读写场景需要）。
  final bool conflictsAsRemoteConflict;

  /// 本次请求是否**绕过只读缓存**（下拉刷新 / 写后重读时置真）。
  final bool cacheBypass;

  /// 拼出完整 URL。
  String toUrl(String base) {
    // ★ 绝对 URL 只接受 https：`http://` 明文会把令牌送上明文链路；
    //   `httpfoo` 这种以 http 开头的相对路径也不该被当作绝对。
    final bool absolute =
        path.startsWith('https://') || path.startsWith('http://');
    if (path.startsWith('http://')) {
      throw ArgumentError.value(path, 'path', '只允许 https 绝对 URL');
    }
    final buffer = StringBuffer(absolute ? path : '$base$path');
    if (query.isEmpty) {
      return buffer.toString();
    }
    final parts = query.entries
        .map((MapEntry<String, String> e) =>
            '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}')
        .toList();
    return '$buffer${buffer.toString().contains('?') ? '&' : '?'}${parts.join('&')}';
  }
}

/// 一次响应。
class GhResponse {
  /// 创建响应。
  const GhResponse({
    required this.statusCode,
    required this.body,
    required this.headers,
    this.rateLimit,
  });

  /// 状态码。
  final int statusCode;

  /// 原始文本。
  final String body;

  /// 响应头。
  final Map<String, String> headers;

  /// 限流快照。
  final GhRateLimit? rateLimit;

  /// 是否成功。
  bool get isSuccess => statusCode >= 200 && statusCode < 300;

  /// 分页信息。
  GhPage get page => GhPage.parse(headers['link']);

  /// 解析响应体（**同步**）。
  ///
  /// ⚠️ 这里必须同步：调用方是 `jsonObject` / `jsonList` 两个同步 getter。
  /// 曾把大 body（≥50 KB）丢给 `Isolate.run` —— 那返回 `Future`，getter 拿到的
  /// 是 Future 而非 Map/List，于是**超过 50 KB 的响应全部解析成空**
  /// （仓库列表、搜索结果列表都超过它，表现为"数据取到了却什么都不显示"）。
  /// 要真正异步化，得把这两个 getter 连同调用方一起改成 `Future`，属独立重构。
  Object? _decode() => jsonDecode(body);

  /// 解析为对象 Map（失败返回 `null`）。
  Map<String, dynamic>? get jsonObject {
    try {
      final Object? decoded = _decode();
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } on Object catch (error) {
      // 至少留痕：静默变 null 会让「代理截断/半包」伪装成「没有数据」。
      OgLLogFile.line('GH', '对象响应不是合法 JSON：$error', level: 'ERR');
      return null;
    }
  }

  /// 解析为对象列表（**严格**：非数组或解析失败一律抛，绝不静默变空）。
  ///
  /// ★ B3-A-06/C？三方命中：此前 `decoded is! List` 与 `catch (_)` 都返回
  /// 空列表，中间设备回 2xx 单对象或截断 JSON 时用户看到"暂无数据"且无
  /// 错误面板——正是「API 有结果却被非法抛弃」的入口。改为抛
  /// [FormatException]，由上层折成可见错误（原则 15/16/20/42）。
  List<Map<String, dynamic>> get jsonList {
    final Object? decoded;
    try {
      decoded = _decode();
    } on Object catch (error) {
      OgLLogFile.line('GH', '列表响应不是合法 JSON：$error', level: 'ERR');
      throw FormatException('列表响应不是合法 JSON：$error');
    }
    if (decoded is! List) {
      OgLLogFile.line('GH', '列表响应形状异常：期望数组', level: 'ERR');
      throw const FormatException('列表响应形状异常：期望数组');
    }
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
    for (final Object? item in decoded) {
      if (item is Map<Object?, Object?>) {
        out.add(Map<String, dynamic>.from(item));
      }
    }
    if (out.length != decoded.length) {
      OgLLogFile.line('GH', '列表响应含非对象条目，已拒绝', level: 'ERR');
      throw const FormatException('列表响应含非对象条目');
    }
    return out;
  }

  /// 解析列表或单个对象（GitHub 部分端点两种都可能返回）。
  ///
  /// 单个对象仍是合法形态（如 404 消息体），但调用方需自行过滤；
  /// 解析失败不再伪装成空列表。
  List<Map<String, dynamic>> get jsonAsList {
    try {
      final Object? decoded = _decode();
      if (decoded is List) {
        return jsonList;
      }
      if (decoded is Map) {
        return <Map<String, dynamic>>[Map<String, dynamic>.from(decoded)];
      }
    } on Object catch (error) {
      OgLLogFile.line('GH', '响应解析失败：$error', level: 'ERR');
      throw FormatException('响应解析失败：$error');
    }
    OgLLogFile.line('GH', '响应形状异常：既非数组亦非对象', level: 'ERR');
    throw const FormatException('响应形状异常：既非数组亦非对象');
  }

  @override
  String toString() => 'GhResponse($statusCode, ${body.length}B)';
}

/// 并发闸门（信号量）。
///
/// **许可转交语义**：`release` 时若有等待者，直接把"许可"转交给队首等待者，
/// 期间 `_used` **保持不变** —— 这样从"释放"到"等待者恢复执行"的时间窗里，
/// 新来的 `acquire` 不会把同一个许可二次放行（否则并发上限会被击穿）。
class _Semaphore {
  _Semaphore(this.permits);

  final int permits;
  int _used = 0;
  final List<Completer<void>> _waiters = <Completer<void>>[];

  Future<void> acquire() async {
    if (_used < permits) {
      _used++;
      return;
    }
    final completer = Completer<void>();
    _waiters.add(completer);
    await completer.future;
    // 许可由 release() 直接转交（它未被归还到计数池），这里不再自增。
  }

  void release() {
    if (_waiters.isNotEmpty) {
      // 转交：许可从释放者交给等待者，`_used` 不变。
      _waiters.removeAt(0).complete();
      return;
    }
    if (_used > 0) {
      _used--;
    }
  }

  /// 当前在用数量（诊断）。
  int get inUse => _used;
}

/// GitHub 客户端。
class GhClient {
  /// 创建客户端。
  GhClient({
    required NetTransport net,
    required GhAuthService auth,
    this.baseUrl = 'https://api.github.com',
    int maxConcurrent = 4,
    KernelDiagnostics? diagnostics,
  })  : _net = net,
        _auth = auth,
        _semaphore = _Semaphore(maxConcurrent),
        _diagnostics = diagnostics;

  /// 默认 API 根。
  final String baseUrl;

  final NetTransport _net;
  final GhAuthService _auth;
  final _Semaphore _semaphore;
  KernelDiagnostics? _diagnostics;

  /// 只读端点缓存（装配期由 `domain_bridge` 注入；未注入则不缓存）。
  GhReadCache? _readCache;

  /// HTTP 读缓存（L1 网络层 `CacheTransport`，席 C 下沉）。
  ///
  /// `null` 表示装配侧未包缓存传输（测试桩常见）——所有读取直通网络。
  HttpReadCache? _httpCache;

  /// 绑定 HTTP 读缓存（装配期调用一次）。
  void attachHttpReadCache(HttpReadCache cache) {
    _httpCache = cache;
  }

  /// 表达「这次要回源」：清掉 HTTP 读缓存。
  ///
  /// 下拉刷新 / 写后重读 / 切换账号时调用；只表达意图，
  /// 不再由逻辑层实现"先查缓存再解析"的重复逻辑。
  Future<void> invalidateHttpReadCache() async {
    _httpCache?.invalidate();
    await _readCache?.clear();
  }

  /// 仅在**切换/移除账号、登录态变化**时调用：限流快照按身份独立计数。
  ///
  /// ★ 1批A P2-1：此前混在 invalidateHttpReadCache 里，导致每次写成功/
  ///   下拉刷新都会清掉限流闸门与次限流冷却。
  void resetRateLimitStateForAccountSwitch() {
    // ★ 审计 b4a #6：切号后，切号前发出的在途响应不得把旧账号的额度 / 冷却
    //   写回新账号（否则刚登录就提示"额度耗尽"）。
    _rateEpoch++;
    _rateLimits.clear();
    _cooldownUntil.clear();
    _lastRateLimit = null;
  }

  /// 绑定只读端点缓存。
  void attachReadCache(GhReadCache cache) {
    _readCache = cache;
  }

  /// 让只读缓存整体失效（切换账号 / 用户手动清缓存）。
  Future<void> invalidateReadCache() async {
    await invalidateHttpReadCache();
  }

  /// 按路径给出只读缓存 TTL；`null` 表示**不缓存**。
  ///
  /// 原则：只缓存"变化慢、可容忍短暂陈旧"的只读列表 / 详情；
  /// 内容端点（含 `/contents`）交给底座 [RepositoryCache]，搜索与
  /// 用户 / 限流端点**不缓存**（必须新鲜）。
  static Duration? ttlForPath(String path) {
    if (path.contains('/git/ref/')) {
      return null; // 分支 head 必须实时（缓存会让 PATCH 基线过期→假冲突）
    }
    if (path.startsWith('http')) {
      return null;
    }
    if (path.startsWith('/search/')) {
      return null;
    }
    if (path.contains('/rate_limit')) {
      return null;
    }
    // 内容读写由底座一致性缓存负责，这里不重复缓存。
    if (path.contains('/contents')) {
      return null;
    }
    // 仅放行明确的只读端点前缀。
    // `/user/starred` 只缓存**列表**；`/user/starred/{owner}/{repo}` 是
    // 「我已 star 该仓库吗」的状态查询，必须新鲜（此前 startsWith 连状态
    // 查询一起缓 30s，取消 star 后仍显示旧状态）。
    if (path == '/user/starred' || path.startsWith('/user/repos')) {
      return const Duration(seconds: 30);
    }
    // ★ `/users/{u}...` 是公开用户资料（只读，可缓存），与当前账号的
    //   `/user`（必须新鲜）不是一回事——此前 startsWith('/user') 把 `/users/`
    //   也一锅端成 null，用户主页的 TTL 规则永远到不了（CI 测试抓到）。
    if (path == '/user' || path.startsWith('/user/')) {
      return null;
    }
    if (RegExp(r'^/(users|orgs)/[^/]+/repos$').hasMatch(path)) {
      return const Duration(seconds: 60);
    }
    // ★ 2026-12-19（端点扩展）：用户主页/组织成员/仓库元信息的只读端点。
    //   用户详情 `GET /users/{u}` 与 `users/{u}/followers|following` 给 60s；
    //   关注状态 `user/following/{u}` 走上面 `/user` 不缓存（要新鲜）。
    if (RegExp(r'^/users/[^/]+(/followers|/following)?$').hasMatch(path)) {
      return const Duration(seconds: 60);
    }
    if (RegExp(r'^/orgs/[^/]+(/members)?$').hasMatch(path)) {
      return const Duration(seconds: 60);
    }
    // ★ 按 path **段**匹配而非 contains：`/repos/readme-fan/app` 这类
    //   owner/repo 名含关键字的路径会被误配进 60s TTL（缓存 TTL 语义
    //   被放大到无关端点）。
    final List<String> segments = path.split('/');
    bool hasSegment(String s) => segments.contains(s);
    bool hasTail(String s) =>
        segments.length >= 2 && segments[segments.length - 2] == s;
    if (hasTail('actions') && segments.last == 'runs') {
      return const Duration(seconds: 30);
    }
    // ★ 2026-12-19（端点扩展）：新增只读端点纳入白名单。
    //   仓库级子资源按**位置**判定（`/repos/{owner}/{repo}/{sub}` 的 sub）：
    //   若用"任意段包含"，名叫 topics / license / forks 的仓库或组织会被
    //   误判成子资源端点（TTL 从 60s 变 30s）。
    final String? repoSub =
        segments.length >= 5 && segments[1] == 'repos' ? segments[4] : null;
    if (repoSub != null &&
        const <String>{
          'languages',
          'contributors',
          'topics',
          'license',
          'milestones',
          'assignees',
          'stargazers',
          'forks',
          'subscription',
        }.contains(repoSub)) {
      return const Duration(seconds: 30);
    }
    // 嵌套子资源按**位置**判定（同样避免「仓库名恰好叫 reviews/timeline」
    // 的其余端点被误降到 30s）：/repos/{o}/{r}/{pulls|issues|commits}/{n|ref}/…
    final String? nested = segments.length >= 7 &&
            segments[1] == 'repos' &&
            (segments[4] == 'pulls' ||
                segments[4] == 'issues' ||
                segments[4] == 'commits')
        ? segments[6]
        : null;
    if (nested != null &&
        const <String>{
          'reviews',
          'comments',
          'timeline',
          'check-runs',
          'status'
        }.contains(nested)) {
      return const Duration(seconds: 30);
    }
    if (repoSub != null &&
        const <String>{
          'releases',
          'branches',
          'commits',
          'issues',
          'pulls',
          'readme',
          'labels',
          'workflows',
        }.contains(repoSub)) {
      return const Duration(seconds: 60);
    }
    if (hasSegment('releases') ||
        hasSegment('branches') ||
        hasSegment('commits') ||
        hasSegment('issues') ||
        hasSegment('pulls') ||
        (hasSegment('readme')) ||
        (hasTail('labels')) ||
        (hasTail('workflows'))) {
      return const Duration(seconds: 60);
    }
    // 仓库详情：`/repos/{owner}/{repo}`（恰好两段）。
    if (RegExp(r'^/repos/[^/]+/[^/]+$').hasMatch(path)) {
      return const Duration(seconds: 60);
    }
    return null;
  }

  /// 账号 / 限流状态纪元（审计 b4a #6）：每次切号递增，
  /// 在途响应回写限流表前比对，过期一律丢弃。
  int _rateEpoch = 0;

  GhRateLimit? _lastRateLimit;

  /// 按资源类别维护的最近额度（`core` / `search` / `graphql`…）。
  ///
  /// **为什么不是单槽**：GitHub 对不同资源独立计数。若只存"最近一条"，
  /// search 额度耗尽会把 core 请求一并拦下（误伤）；core 耗尽后，
  /// 一次 search 响应又会把判断覆盖成"有额度"——两个方向都会出错。
  final Map<String, GhRateLimit> _rateLimits = <String, GhRateLimit>{};

  /// **次要限流冷却**：429 / 403 abuse 返回的 `Retry-After`（或缺省 60s）。
  /// 与主限流不同——主限流有 resetAt，次要限流没有剩余额度头，若只抛异常
  /// 不记表，下一次请求会立刻再撞（用户连点/页面自动重试时持续 403）。
  final Map<String, DateTime> _cooldownUntil = <String, DateTime>{};

  /// 最近一次已知额度（供仪表盘展示）。
  GhRateLimit? get lastRateLimit => _lastRateLimit;

  /// 某资源类别是否已知耗尽（诊断用）。
  bool isResourceExhausted(String resource) {
    final known = _rateLimits[resource];
    return known != null &&
        known.isExhausted &&
        known.untilReset > Duration.zero;
  }

  /// 由请求路径推导限流资源类别（与 GitHub 的分类一致）。
  static String resourceOfPath(String path) {
    if (path.startsWith('/search/')) {
      return 'search';
    }
    if (path.startsWith('/graphql')) {
      return 'graphql';
    }
    return 'core';
  }

  /// 绑定诊断中枢（装配阶段调用）。
  void attachDiagnostics(KernelDiagnostics diagnostics) {
    _diagnostics = diagnostics;
  }

  /// 发送请求。
  ///
  /// 抛：[GhAuthException] / [GhRateLimitException] / [GhNotFoundException] /
  /// [RemoteConflictException]（按需）。
  Future<GhResponse> send(GhRequest request) async {
    // ── 只读缓存（R4）：命中即返回，不打网络、不占额度 ──────────────────
    // 仅对白名单内的 GET 生效；被显式 bypass（下拉刷新 / 写后重读）时跳过。
    final Duration? cacheTtl =
        (request.method == NetMethod.get && !request.cacheBypass)
            ? ttlForPath(request.path)
            : null;
    // ★ 账号身份在请求开始时捕获一次并贯穿到写回：此前 get / put 各自现取
    //   activeAccountId，切号竞态下 A 的私有响应会以 B 的键落盘（越权可见）。
    final String? cacheAccount =
        cacheTtl != null ? await _readCache?.accountOrGuest() : null;
    // 写回时校验纪元：clear()（登出/切号/写后失效）之后滞留的响应不得回填。
    final int? cacheEpoch =
        cacheTtl != null ? await _readCache?.epochNow() : null;
    if (cacheTtl != null) {
      final ({String body, String link})? cached = await _readCache?.get(
        request.path,
        request.query,
        cacheTtl,
        account: cacheAccount,
      );
      if (cached != null) {
        _diagnostics?.debug(
          'CACHE',
          '${request.method.verb} ${request.path} → 只读缓存命中',
          data: <String, Object?>{'ttlSeconds': cacheTtl.inSeconds},
        );
        // 回填 Link 头（有的话），否则分页会停在第一页。
        return GhResponse(
          statusCode: 200,
          body: cached.body,
          headers: cached.link.isEmpty
              ? const <String, String>{}
              : <String, String>{'link': cached.link},
        );
      }
    }

    // 限流避让：**按资源类别**判断已知耗尽，省下一次注定 403 的往返；
    // search 的额度耗尽**不会**阻塞 core 请求（各自独立计数）。
    final resource = resourceOfPath(request.path);
    final known = _rateLimits[resource];
    if (known != null &&
        known.isExhausted &&
        known.untilReset > Duration.zero) {
      throw GhRateLimitException(
        message: '$resource 额度已耗尽，将在 ${known.untilReset.inMinutes} 分钟后恢复',
        resetAt: known.resetAt,
      );
    }
    final DateTime? cool = _cooldownUntil[resource];
    if (cool != null && cool.isAfter(DateTime.now())) {
      throw GhRateLimitException(
        message: '触发次要限流，请等待 ${cool.difference(DateTime.now()).inSeconds} 秒后重试',
        retryAfter: cool.difference(DateTime.now()),
        secondary: true,
      );
    }

    await _semaphore.acquire();
    // ★ 审计 b4a #6：在真正发请求前捕获限流纪元；所有 await 之后的
    //   限流表写入都受它守卫（与 cacheAccount / cacheEpoch 同口径）。
    final int rateEpoch = _rateEpoch;
    try {
      final token = await _auth.activeToken();
      // ★ B5-A-09：游客（无令牌）请求的 401 是「未登录」，不是「令牌失效」
      //   ——markExpired 只应发生在确实带过令牌的请求上。
      // ★ 第6批A P1-2：捕获令牌所属账号，401 时比对当前激活账号——
      //   切号竞态下旧账号的迟到 401 不得把新账号踢回登录门。
      final String? tokenAccount =
          token != null ? await _auth.activeAccountId() : null;
      // ★ 令牌只给「与 API 基点同源」的请求。`rawText(url)` 等接受任意
      //   绝对 URL（如 gist 的 raw_url 指向 gist.githubusercontent.com）——
      //   跨主机绝不附 authorization，避免响应被篡改时把令牌送出去。
      final String requestUrl = request.toUrl(baseUrl);
      final bool sameOriginAsApi =
          Uri.parse(requestUrl).origin == Uri.parse(baseUrl).origin;
      final bool carriedToken = token != null && sameOriginAsApi;
      final headers = <String, String>{
        'accept': 'application/vnd.github+json',
        'x-github-api-version': '2022-11-28',
        if (carriedToken) 'authorization': 'Bearer ${token.value}',
        // 显式请求头最后合并（同名覆盖默认值——例如代码搜索的
        // `application/vnd.github.text-match+json`）。
        ...request.headers,
      };
      OgLLogFile.line(
        '网络',
        '→ ${request.method.verb} ${request.path}'
            '${request.query.isEmpty ? '' : '?${request.query.entries.map((e) => '${e.key}=${e.value}').join('&')}'}',
      );
      final NetResponse netResponse;
      try {
        netResponse = await _net.send(NetRequest(
          method: request.method,
          url: requestUrl,
          headers: headers,
          body: request.body == null ? null : jsonEncode(request.body),
          timeout: const Duration(seconds: 30),
          label: request.label ?? '${request.method.verb} ${request.path}',
        ));
      } on NetException catch (error) {
        // ★ 2批C P1-1：传输层对 429 直接抛 NetException（rateLimited），
        //   这里转为限流异常并写入冷却闸门，避免下方 case 429 成死代码。
        if (error.kind == NetErrorKind.rateLimited || error.statusCode == 429) {
          final Duration wait = error.retryAfter ?? const Duration(seconds: 60);
          final Duration capped = wait > const Duration(minutes: 15)
              ? const Duration(minutes: 15)
              : wait;
          if (rateEpoch == _rateEpoch) {
            _cooldownUntil[resource] = DateTime.now().add(capped);
          }
          throw GhRateLimitException(
            message: '触发次要限流，建议退避后重试',
            retryAfter: capped,
            secondary: true,
          );
        }
        rethrow;
      }

      final rateLimit = GhRateLimit.fromHeaders(netResponse.headers);
      // ★ 审计 b4a #6：切号期间迟到的响应只照常返回，不污染新账号限流表。
      if (rateLimit != null && rateEpoch == _rateEpoch) {
        _lastRateLimit = rateLimit;
        _rateLimits[rateLimit.resource] = rateLimit;
      }
      final response = GhResponse(
        statusCode: netResponse.statusCode,
        body: netResponse.body,
        headers: netResponse.headers,
        rateLimit: rateLimit,
      );
      _diagnostics?.debug(
        'GH',
        '${request.method.verb} ${request.path} → ${response.statusCode}',
        data: <String, Object?>{
          if (rateLimit != null) 'remaining': rateLimit.remaining,
        },
      );

      OgLLogFile.line(
        '网络',
        '← ${response.statusCode} ${request.method.verb} ${request.path}'
            '（${netResponse.bodyLength} 字符 / ${netResponse.duration.inMilliseconds}ms'
            '${rateLimit == null ? '' : ' / 余量 ${rateLimit.remaining}'}'
            '${netResponse.fromMirrorId == null ? '' : ' / 镜像 ${netResponse.fromMirrorId}'}）',
      );
      // ── 只读缓存回填 / 失效（R4）──────────────────────────────────────
      // ★ 交叉审计 B1-B-01/C-08：206 Partial Content 的 body 是**片段**，
      //   中间代理截断时 jsonObject 解析成 null 被上层当空结果；把残缺实体
      //   写进只读缓存会污染 30–60s 内的所有读取（空列表 / 假失败）。
      //   写侧已由 putContent 回读远端兜底，这里只拒收 GET 的 206。
      if (response.isSuccess && response.statusCode != 206) {
        if (request.method == NetMethod.get && cacheTtl != null) {
          // 写回前再确认身份没变：期间切号则丢弃这次响应，不污染新账号缓存。
          final bool sameAccount = cacheAccount == null ||
              await _readCache?.accountOrGuest() == cacheAccount;
          final bool sameEpoch =
              cacheEpoch == null || await _readCache?.epochNow() == cacheEpoch;
          if (sameAccount && sameEpoch) {
            await _readCache?.put(
              request.path,
              request.query,
              response.body,
              link: response.headers['link'] ?? '',
              account: cacheAccount,
              expectedEpoch: cacheEpoch,
            );
          }
        }
      }
      if (request.method != NetMethod.get && response.isSuccess) {
        // 写操作让只读缓存整体失效：陈旧列表 = 错误信息。
        // ★ 席 C：HTTP 读缓存（L1）一并失效——写之后绝不能读回旧文件。
        _httpCache?.invalidate();
        await _readCache?.clear();
      }
      try {
        await _throwIfFailed(
          response,
          request,
          carriedToken: carriedToken,
          tokenAccount: tokenAccount,
          rateEpoch: rateEpoch,
        );
        return response;
      } catch (error) {
        // 失败要**看得见**：状态码 + 映射后的异常类型 + 服务端原话。
        // 404 属"语义性不存在"——很多读取就是把 404 当"没有"（仓库没有
        // README / CNAME / Pages），故降级为 WARN：否则日志会被正常缺省刷屏，
        // 也容易把"没有"误读成故障。
        final String level = error is GhNotFoundException ? 'WARN' : 'ERR';
        OgLLogFile.line(
          '网络',
          '${request.method.verb} ${request.path} -> ${response.statusCode}：$error',
          level: level,
        );
        rethrow;
      }
    } finally {
      _semaphore.release();
    }
  }

  /// 便捷：GET 对象。
  Future<Map<String, dynamic>?> getObject(
    String path, {
    Map<String, String> query = const <String, String>{},
    String? label,
  }) async {
    final response =
        await send(GhRequest(path: path, query: query, label: label));
    return response.jsonObject;
  }

  /// 便捷：GET 列表（含单对象兼容）。
  Future<List<Map<String, dynamic>>> getList(
    String path, {
    Map<String, String> query = const <String, String>{},
    String? label,
  }) async {
    final response =
        await send(GhRequest(path: path, query: query, label: label));
    return response.jsonAsList;
  }

  /// 分页遍历。
  ///
  /// [maxPages] 是**安全上限**：GitHub 某些端点会返回极大的 `last`，
  /// 无上限遍历会烧光额度。默认 10 页足够仓库管理场景。
  Stream<List<Map<String, dynamic>>> paginate(
    String path, {
    Map<String, String> query = const <String, String>{},
    int perPage = 100,
    int maxPages = 10,
  }) async* {
    var page = 1;
    while (page <= maxPages) {
      final response = await send(GhRequest(
        path: path,
        query: <String, String>{
          ...query,
          'per_page': '$perPage',
          'page': '$page',
        },
        label: 'GET $path (page $page)',
      ));
      final items = response.jsonAsList;
      if (items.isEmpty) {
        return;
      }
      yield items;
      final next = response.page.next;
      if (next == null) {
        return;
      }
      page++;
    }
    _diagnostics?.warn(
      'GH',
      '分页达到安全上限 $maxPages，已停止（避免烧光额度）',
      code: 'OGL-GH-101',
      data: <String, Object?>{'path': path},
    );
  }

  Future<void> _throwIfFailed(
    GhResponse response,
    GhRequest request, {
    required bool carriedToken,
    required String? tokenAccount,
    required int rateEpoch,
  }) async {
    final status = response.statusCode;
    if (status >= 200 && status < 300) {
      return;
    }
    switch (status) {
      case 401:
        // ★ 认证失效的**全局唯一出口**：标记状态，外壳据此自动回登录门。
        //   无令牌请求的 401 是「未登录」，不能谎报「令牌失效」（B5-A-09）。
        if (carriedToken) {
          // 只有「发请求时的账号仍是当前激活账号」才算本人令牌失效；
          // 期间若已切号，旧账号的 401 不能影响新会话。
          final String? currentAccount = await _auth.activeAccountId();
          if (tokenAccount != null && tokenAccount == currentAccount) {
            _auth.markExpired('令牌无效或已过期，请重新授权');
          }
        }
        throw const GhAuthException(
          '令牌无效或已过期，请重新授权',
          statusCode: 401,
        );
      case 403:
      case 429:
        final retryAfter = _retryAfterOf(response);
        final remaining = response.rateLimit?.remaining;
        if (remaining != null && remaining <= 0) {
          throw GhRateLimitException(
            message: '额度耗尽',
            resetAt: response.rateLimit?.resetAt,
          );
        }
        // 429 或带 Retry-After 的 403 = 限流（次要限流）。
        // 注意：429 即使没有 Retry-After 头也**必须**归为限流——
        // 此前会掉到下面的"权限不足"，把限流误报成权限问题（误导排查方向）。
        if (status == 429 || retryAfter != null) {
          // 记入冷却（缺省 60s），避免立刻重撞同一个限流窗口。
          if (rateEpoch == _rateEpoch) {
            _cooldownUntil[resourceOfPath(request.path)] =
                DateTime.now().add(retryAfter ?? const Duration(seconds: 60));
          }
          throw GhRateLimitException(
            message: '触发次要限流，建议退避后重试',
            retryAfter: retryAfter ?? const Duration(seconds: 60),
            secondary: true,
          );
        }
        // 403 无 Retry-After：GitHub 的滥用拦截（abuse detection）也长这样，
        // 错误体 message 常写明 "abuse detection"。按服务端原话提示，
        // 不再一律宣称"缺少作用域"误导用户去检查 token。
        final String body403 = _snippet(response.body);
        final String body403lc = body403.toLowerCase();
        // ★ 审计 b2b #6（v28.13）：主限流 403（"API rate limit exceeded"）在
        //   `x-ratelimit-limit` 被代理剥离时 `response.rateLimit` 为 null，
        //   会掉到"权限不足（缺少 repo 作用域）"——用户反复重授权无效。
        //   按 body（不区分大小写）兜底识别主限流；resetAt 只依赖 x-ratelimit-reset。
        if (body403lc.contains('rate limit exceeded')) {
          final DateTime resetAt = _resetAtOf(response) ??
              DateTime.now().add(const Duration(seconds: 60));
          // ★ 审计 b1b #4：主限流 403 也必须写冷却表，
          //   否则代理剥离 x-ratelimit-limit 时 _rateLimits 为空，下一个请求仍直发撞限流。
          if (rateEpoch == _rateEpoch) {
            _cooldownUntil[resourceOfPath(request.path)] = resetAt;
          }
          throw GhRateLimitException(
            message: '额度耗尽',
            resetAt: resetAt,
          );
        }
        if (body403lc.contains('abuse') ||
            body403lc.contains('secondary rate limit')) {
          if (rateEpoch == _rateEpoch) {
            _cooldownUntil[resourceOfPath(request.path)] =
                DateTime.now().add(retryAfter ?? const Duration(seconds: 60));
          }
          throw GhRateLimitException(
            message: '触发 GitHub 滥用拦截（稍等片刻即可恢复）',
            retryAfter: retryAfter ?? const Duration(seconds: 60),
            secondary: true,
          );
        }
        throw GhAuthException(
          '权限不足（缺少 repo 等作用域）',
          statusCode: 403,
        );
      case 404:
        throw GhNotFoundException(request.path, body: _snippet(response.body));
      case 409:
      case 422:
        if (request.conflictsAsRemoteConflict) {
          throw RemoteConflictException(
            statusCode: status,
            currentSha: _currentShaOf(response),
            message: '远端版本已变化',
          );
        }
        throw GhAuthException(
          '请求被拒绝（HTTP $status）：${_snippet(response.body)}',
          statusCode: status,
        );
      default:
        throw GhAuthException(
          '请求失败（HTTP $status）：${_snippet(response.body)}',
          statusCode: status,
        );
    }
  }

  static Duration? _retryAfterOf(GhResponse response) =>
      parseRetryAfterHeader(response.headers['retry-after']);

  /// 从 `x-ratelimit-reset`（epoch 秒）推出重置时刻；缺/非法 → null。
  static DateTime? _resetAtOf(GhResponse response) {
    final String? raw = response.headers['x-ratelimit-reset'];
    final int? sec = raw == null ? null : int.tryParse(raw.trim());
    if (sec == null) {
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(sec * 1000, isUtc: true)
        .toLocal();
  }

  static String? _currentShaOf(GhResponse response) {
    final object = response.jsonObject;
    final sha = object?['sha'];
    return sha is String ? sha : null;
  }

  static String _snippet(String body) =>
      body.length <= 160 ? body : '${body.substring(0, 160)}…';
}
