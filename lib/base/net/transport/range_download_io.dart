/// L1 硬件层 · 多连接分片下载的**原生实现**。
///
/// 本文件是 `OgLRangeDownloader` 的真实实现：`dart:io HttpClient` 发 Range 请求，
/// 每片写独立的 `<目标>.part<回合>_<i>`（无回合时 `<目标>.partN`），
/// 成功后顺序合并；由 `range_download.dart` 导出。
///
/// 允许 `import 'dart:io'`：这正是实现文件。
library;

import 'dart:async';
import 'dart:io';

import '../../../kernel/contract/download_engine.dart';
import '../../../kernel/log/og_l_log_file.dart';
import '../net_sensitive.dart';
import '../net_transport.dart';
import 'range_download.dart';

/// 多连接分片下载器。
class OgLRangeDownloader implements DownloadEngine {
  /// 创建。
  ///
  /// [client] 可注入（复用既有连接池）；不传则自建并在 [close] 时关闭。
  OgLRangeDownloader({HttpClient? client, this.userAgent = 'OhGithubLost'})
      : _owned = client == null,
        _client = client ?? HttpClient() {
    _client.userAgent = userAgent;
    // ★ 重定向守卫在 _sendGuarded 里对每个 request 设 followRedirects=false
    //   （dart:io 的 followRedirects 是 HttpClientRequest 属性，不在 HttpClient 上）。
    // ★ 超时：之前分片下载**没有任何超时**，服务端半开或中间设备静默丢包时
    //   `fetch()` 永久挂起（任务停在 running 占着连接，只能手动取消）。
    //   connectTimeout 管建连，idleTimeout 管读空闲；两者缺一不可。
    _client.connectionTimeout = const Duration(seconds: 15);
    _client.idleTimeout = const Duration(seconds: 15);
  }

  /// 单个 HTTP 请求（等响应头）的超时。
  static const Duration _kResponseTimeout = Duration(seconds: 30);

  /// 分片读取（两次 chunk 之间）的空闲超时。
  static const Duration _kIdleTimeout = Duration(seconds: 20);

  final HttpClient _client;
  final bool _owned;

  /// User-Agent。
  final String userAgent;

  /// 每片最小字节（比它小的文件不值得分片）。
  static const int minChunkBytes = 1 << 20;

  /// 每条目标路径上**最新**的分片回合号（审计 b4a #1）。
  ///
  /// 只有最新回合有资格合并 / 删除目标文件：旧回合即使还在收尾
  /// （取消不是瞬时的），也不得把新回合的产物冲掉。
  final Map<String, int> _targetRound = <String, int>{};

  /// 本次请求是否仍是该目标路径上的最新回合（未标回合恒为 true）。
  bool _isLatestRound(DownloadRequest request) =>
      request.round <= 0 ||
      (_targetRound[request.targetPath] ?? 0) <= request.round;

  @override
  Future<DownloadProbe> probe(
    Uri url, {
    Map<String, String>? headers,
  }) async {
    const Duration timeout = Duration(seconds: 15);
    try {
      final HttpClientResponse response = await _sendGuarded(
        'HEAD',
        url,
        headers,
        timeout: timeout,
      );
      final int? length =
          response.contentLength >= 0 ? response.contentLength : null;
      final String acceptRanges =
          response.headers.value(HttpHeaders.acceptRangesHeader) ?? '';
      final String? fileName = _fileNameOf(response);
      final int status = response.statusCode;
      await response.drain<void>();
      if (status == 200 && acceptRanges.contains('bytes')) {
        return DownloadProbe(
          supportsRange: true,
          total: length,
          fileName: fileName,
          statusCode: status,
        );
      }
      // 有些服务端只在带 Range 的 GET 上才表态，复核一次。
      return await _probeByRange(url, headers: headers, timeout: timeout);
    } catch (error) {
      // ★ B1-C-07 / B1-A-15 三方命中：HEAD 失败原因必须留痕，不能
      //   折叠成「服务端不支持 Range」这种与事实相反的结论。
      OgLLogFile.line(
        'DL',
        '分片探测 HEAD 失败（${_redactedUrl(url)}）：$error；改用 Range 复核',
        level: 'WARN',
      );
      try {
        return await _probeByRange(url, headers: headers, timeout: timeout);
      } catch (inner) {
        OgLLogFile.line(
          'DL',
          '分片探测 Range 复核亦失败（${_redactedUrl(url)}）：$inner；按不支持分片回退单连接',
          level: 'WARN',
        );
        return const DownloadProbe(supportsRange: false);
      }
    }
  }

  Future<DownloadProbe> _probeByRange(
    Uri url, {
    Map<String, String>? headers,
    required Duration timeout,
  }) async {
    final HttpClientResponse response = await _sendGuarded(
      'GET',
      url,
      headers,
      range: 'bytes=0-0',
      timeout: timeout,
    );
    final int status = response.statusCode;
    final String? contentRange =
        response.headers.value(HttpHeaders.contentRangeHeader);
    final String? fileName = _fileNameOf(response);
    await response.drain<void>();
    if (status != HttpStatus.partialContent) {
      return DownloadProbe(supportsRange: false, statusCode: status);
    }
    return DownloadProbe(
      supportsRange: true,
      total: _totalFromContentRange(contentRange),
      fileName: fileName,
      statusCode: status,
    );
  }

  @override
  Future<int> fetch(
    DownloadRequest request, {
    void Function(int received, int total)? onProgress,
    DownloadCancelToken? cancel,
  }) async {
    if (request.total <= 0) {
      throw const DownloadUnsupported('总长度未知，无法分片');
    }
    final List<OgLByteRange> plan = OgLChunkPlan.of(
      total: request.total,
      connections: request.connections,
      minChunkBytes: minChunkBytes,
    );
    if (plan.length < 2) {
      throw const DownloadUnsupported('分片数不足（文件太小或并发不足）');
    }
    final File target = File(request.targetPath);
    // ★ 审计 b4a #1：临时分片按**回合**隔离。上一回合的取消不是瞬时的
    //   （在途 HTTP 可能还要几十毫秒才退出），此前两回合共用同一批
    //   `<目标>.partN`：旧回合的清理会删掉新回合正在写的内容，合并阶段的
    //   `addStream(part.openRead())` 于是报文件不存在 / 长度不符。
    //   `round <= 0`（未标记回合）沿用旧命名，保持既有语义。
    final bool perRound = request.round > 0;
    final String partPrefix = perRound
        ? '${request.targetPath}.part${request.round}_'
        : '${request.targetPath}.part';
    final List<File> parts = <File>[
      for (int i = 0; i < plan.length; i++) File('$partPrefix$i'),
    ];
    int received = 0;
    // 记下本回合是这条目标路径上最新的一回合：只有最新一回合有资格清理
    // 目标文件（旧回合的 finally 不得删掉新回合正在合并的成品）。
    if (perRound && request.round >= (_targetRound[request.targetPath] ?? 0)) {
      _targetRound[request.targetPath] = request.round;
    }
    // ★ 批2A #16：只清**本次 fetch 创建**的文件。目标/分片在本轮开始前就已
    //   存在（重试复用上一轮保存路径、或上一轮单连接已把内容落盘）时，
    //   失败/取消不得把并非本次产生的内容删掉。
    //
    // 逐回合隔离的分片名不可能属于别人（回合号在进程内不复用），因此
    // 直接视为"本次产物"；未标回合的旧命名仍按存在性判定。
    final bool targetExistedBefore = await target.exists();
    final List<bool> partExistedBefore = <bool>[
      for (final File p in parts) perRound ? false : await p.exists(),
    ];

    bool merged = false;
    Object? firstFailure;
    try {
      // ★ B1-A-15：Future.wait 首错即返回会让 finally **在其它分片仍在写
      //   同一批 .partN 时**删除文件，残留半截分片甚至被后续重试拼进成品。
      //   改为等所有分片都结束（各自把异常收敛成值），再统一判定成败。
      final List<Object?> outcomes = await Future.wait<Object?>(
        <Future<Object?>>[
          for (int i = 0; i < plan.length; i++)
            _fetchPart(
              url: request.url,
              part: parts[i],
              range: plan[i],
              expectedTotal: request.total,
              headers: request.headers,
              cancel: cancel,
              onBytes: (int delta) {
                received += delta;
                onProgress?.call(received, request.total);
              },
            ).then<Object?>((_) => null).catchError((Object e) => e),
        ],
      );
      for (final Object? outcome in outcomes) {
        if (outcome != null) {
          firstFailure = outcome;
          break;
        }
      }
      if (firstFailure != null) {
        throw firstFailure;
      }
      // 合并：顺序拼接，写盘一次成型。
      //
      // ★ 合并阶段失败必须把半成品删掉：契约要求「失败不留半成品」（见
      //   kernel/contract/download_engine.dart），而此前 finally 只删分片，
      //   长度不符或 addStream 抛错时会把一个残缺的 target 留在磁盘上 ——
      //   中控回退到库任务时用的还是同一个路径。
      // ★ 审计 b4b #1（v28.14）：合并阶段此前完全不看取消令牌 —— 用户在
      //   「最后一片已收完、正在合并」的窗口里点暂停/取消，fetch() 仍会
      //   正常返回并把任务标成 completed。这里在合并前后都查一次。
      if (cancel?.isCancelled ?? false) {
        throw const DownloadCanceled();
      }
      // ★ 审计 b4a #1：这条目标路径已被更新的回合接管 → 不再合并
      //   （否则旧回合会把新回合的成品覆盖成自己的内容）。
      if (!_isLatestRound(request)) {
        throw const DownloadCanceled();
      }
      final IOSink sink = target.openWrite();
      try {
        for (final File part in parts) {
          if (cancel?.isCancelled ?? false) {
            throw const DownloadCanceled();
          }
          await sink.addStream(part.openRead());
        }
      } finally {
        await sink.close();
      }
      if (cancel?.isCancelled ?? false) {
        throw const DownloadCanceled();
      }
      final int written = await target.length();
      if (written != request.total) {
        throw DownloadHttpException('合并后长度不符：$written != ${request.total}');
      }
      merged = true;
      return written;
    } finally {
      if (!merged && !targetExistedBefore && _isLatestRound(request)) {
        // 合并没成功：target 是本次产生的半成品，一并清掉（失败不留半成品）。
        // ★ 审计 b4a #1：已被更新回合接管的旧回合不得碰目标文件——
        //   那可能是新回合刚写好的成品。
        try {
          if (await target.exists()) {
            await target.delete();
          }
        } catch (_) {
          // 清理失败不改变结论：本次下载已经失败，上层会如实报错。
        }
      }
      for (int i = 0; i < parts.length; i++) {
        final File part = parts[i];
        if (partExistedBefore[i]) {
          continue; // 本轮之前就存在：不是本次产物，不动它。
        }
        try {
          if (await part.exists()) {
            await part.delete();
          }
        } catch (_) {
          // 清理失败不影响主流程（下次同名任务会重建）。
        }
      }
    }
  }

  Future<void> _fetchPart({
    required Uri url,
    required File part,
    required OgLByteRange range,
    required int expectedTotal,
    required Map<String, String> headers,
    DownloadCancelToken? cancel,
    required void Function(int delta) onBytes,
  }) async {
    if (cancel?.isCancelled ?? false) {
      throw const DownloadCanceled();
    }
    final HttpClientResponse response = await _sendGuarded(
      'GET',
      url,
      headers,
      range: 'bytes=${range.start}-${range.end}',
      timeout: _kResponseTimeout,
      cancel: cancel,
    );
    if (response.statusCode != HttpStatus.partialContent) {
      await response.drain<void>();
      throw DownloadHttpException(
        '分片 $range 返回 ${response.statusCode}',
        statusCode: response.statusCode,
      );
    }
    // ★ 206 不等于"给的就是我要的那一段"：中间设备 / CDN 会回**错位**的区间。
    //   Content-Range 必须存在、格式合法、且与请求区间逐字节对齐
    //   （RFC 7233：两端都是**含**的）。头部缺失/改写时**一律拒绝**——
    //   此前返回 null 就跳过校验，等长但错位的区间会拼成"长度恰好正确"
    //   的坏文件，而长度校验拦不住它（B1-A-16 / B1-B-02）。
    final OgLByteRange? actual = _rangeOf(
      response.headers.value(HttpHeaders.contentRangeHeader),
    );
    if (actual == null ||
        actual.start != range.start ||
        actual.end != range.end) {
      await response.drain<void>();
      throw DownloadHttpException(
        '分片 $range 缺少或不符的 Content-Range'
        '${actual == null ? '' : '：${actual.start}-${actual.end}'}',
        statusCode: response.statusCode,
      );
    }
    // 总量也要一致：CDN 可能回一个合法区间却属于另一份资源。
    final int? total = _totalFromContentRange(
      response.headers.value(HttpHeaders.contentRangeHeader),
    );
    if (total != null && total != expectedTotal) {
      await response.drain<void>();
      throw DownloadHttpException(
        '分片 $range 的 Content-Range 总量不符：$total != $expectedTotal',
        statusCode: response.statusCode,
      );
    }
    final IOSink sink = part.openWrite();
    int got = 0;
    try {
      // ★ 审计 b4a #1：读体改用可打断的订阅——取消令牌一旦置位就立刻
      //   取消订阅并抛 DownloadCanceled，不再等下一个 chunk / 空闲超时。
      await _pumpBody(
        response,
        cancel: cancel,
        onChunk: (List<int> chunk) {
          sink.add(chunk);
          got += chunk.length;
          onBytes(chunk.length);
        },
      );
    } finally {
      await sink.close();
    }
    if (got != range.length) {
      // 取消时流可能提前结束：此时长度不符是取消的副作用，判「已取消」
      // 而不是「分片长度不符」（否则界面显示 failed 而非 paused/canceled）。
      if (cancel?.isCancelled ?? false) {
        throw const DownloadCanceled();
      }
      // 长度不符：这一片不可信（由调用方删除全部分片）。
      throw DownloadHttpException('分片 $range 长度不符：$got != ${range.length}');
    }
    if (cancel?.isCancelled ?? false) {
      throw const DownloadCanceled();
    }
  }

  /// 把响应体逐块交给 [onChunk]，**可被取消令牌立刻打断**（审计 b4a #1）。
  ///
  /// 为什么不用 `await for`：`await for` 的取消只有"等到下一个事件"这一条路
  /// ——服务端挂起时 `cancel()` 要等满 `_kIdleTimeout`（20s）才生效。改用
  /// 显式订阅后，令牌置位那一刻就 `subscription.cancel()` 并抛
  /// [DownloadCanceled]，管理器得以立刻起新回合（不再与旧回合并发写盘）。
  Future<void> _pumpBody(
    HttpClientResponse response, {
    required void Function(List<int> chunk) onChunk,
    DownloadCancelToken? cancel,
  }) {
    final Completer<void> done = Completer<void>();
    StreamSubscription<List<int>>? subscription;
    void Function() unlisten = () {};
    void finish({Object? error, StackTrace? stack}) {
      unlisten();
      // 直接在这里再 cancel 一次兜底（幂等）：既保证超时/错误路径断开流，
      // 也让静态检查 cancel_subscriptions 看到订阅被显式取消。
      unawaited(subscription?.cancel());
      if (done.isCompleted) {
        return;
      }
      if (error != null) {
        done.completeError(error, stack);
      } else {
        done.complete();
      }
    }

    if (cancel?.isCancelled ?? false) {
      finish(error: const DownloadCanceled());
      return done.future;
    }
    final DownloadCancelToken? token = cancel;
    if (token is OgLCancelListenerToken) {
      // 注册与订阅之间没有 await：取消不可能插进来（单线程事件循环）。
      unlisten = token.addCancelListener(() {
        final StreamSubscription<List<int>>? current = subscription;
        if (current != null) {
          unawaited(current.cancel());
        }
        finish(error: const DownloadCanceled());
      });
    }
    subscription = response.timeout(_kIdleTimeout).listen(
      (List<int> chunk) {
        if (done.isCompleted) {
          return;
        }
        onChunk(chunk);
      },
      onError: (Object error, StackTrace stack) =>
          finish(error: error, stack: stack),
      onDone: finish,
      cancelOnError: true,
    );
    return done.future;
  }

  /// 发一个带手工重定向守卫的请求（第7批A P2-2）。
  ///
  /// dart:io 自动重定向会原样重发全部头——跨主机时等于把凭证送给第三方，
  /// 还可能被引导到 http:// 或内网。这里只跟随「安全目标 + 同源」的 3xx，
  /// 跨主机/带凭证一律把 3xx 原样交还上层（由上层报错，不静默跟随）。
  Future<HttpClientResponse> _sendGuarded(
    String method,
    Uri url,
    Map<String, String>? headers, {
    String? range,
    required Duration timeout,
    DownloadCancelToken? cancel,
    int redirectsLeft = 3,
  }) async {
    if (cancel?.isCancelled ?? false) {
      throw const DownloadCanceled();
    }
    final HttpClientRequest req = method == 'HEAD'
        ? await _client.headUrl(url)
        : await _client.getUrl(url);
    _applyHeaders(req, headers);
    req.persistentConnection = false;
    // 关闭自动跟随：改由本方法按「安全目标 + 同源」手工守卫。
    req.followRedirects = false;
    if (range != null) {
      req.headers.set(HttpHeaders.rangeHeader, range);
    }
    // ★ 审计 b4a #1：取消令牌 → 立刻 abort 在途请求。
    //   此前取消要等响应头超时（最长 30s）才被看见。
    void Function() unlisten = () {};
    final DownloadCancelToken? token = cancel;
    if (token is OgLCancelListenerToken) {
      unlisten = token.addCancelListener(() {
        try {
          req.abort(const DownloadCanceled());
        } catch (_) {
          // 请求已经结束（来不及 abort）：无影响，由调用方的取消检查兜住。
        }
      });
    }
    final HttpClientResponse response;
    try {
      response = await req.close().timeout(timeout);
    } on Object {
      if (cancel?.isCancelled ?? false) {
        throw const DownloadCanceled();
      }
      rethrow;
    } finally {
      unlisten();
    }
    final int status = response.statusCode;
    if (status < 300 || status >= 400) {
      return response;
    }
    final String? location = response.headers.value(HttpHeaders.locationHeader);
    if (location == null || redirectsLeft <= 0) {
      return response;
    }
    final Uri next = url.resolve(location);
    final bool safe = ogLIsSafeRedirectTarget(next) &&
        ogLIsSameOriginUrl(url.toString(), next.toString()) &&
        !ogLCarriesSensitiveHeader(headers ?? <String, String>{});
    if (!safe) {
      // 跨主机 / 明文 / 私网 / 带凭证：拒绝跟随，防止凭证外泄与 SSRF。
      return response;
    }
    await response.drain<void>();
    return _sendGuarded(
      method,
      next,
      headers,
      range: range,
      timeout: timeout,
      cancel: cancel,
      redirectsLeft: redirectsLeft - 1,
    );
  }

  void _applyHeaders(HttpClientRequest request, Map<String, String>? headers) {
    if (headers == null) {
      return;
    }
    for (final MapEntry<String, String> entry in headers.entries) {
      request.headers.set(entry.key, entry.value);
    }
  }

  @override
  void close() {
    if (_owned) {
      _client.close(force: true);
    }
  }

  @override
  DownloadCancelToken newCancelToken() => OgLRangeCancelToken();

  static int? _totalFromContentRange(String? value) {
    if (value == null) {
      return null;
    }
    final int slash = value.lastIndexOf('/');
    if (slash < 0) {
      return null;
    }
    return int.tryParse(value.substring(slash + 1).trim());
  }

  /// 解析 `Content-Range: bytes <start>-<end>/<total>` 的**区间**部分。
  ///
  /// 返回 `null` = 头部缺失或格式不符（**不猜**：调用方只在解析成功时才校验，
  /// 免得把"服务端省略头部"误判成失败）。
  static OgLByteRange? _rangeOf(String? value) {
    if (value == null) {
      return null;
    }
    final RegExpMatch? match = RegExp(
      r'bytes\s+(\d+)\s*-\s*(\d+)',
      caseSensitive: false,
    ).firstMatch(value);
    if (match == null) {
      return null;
    }
    final int? start = int.tryParse(match.group(1)!);
    final int? end = int.tryParse(match.group(2)!);
    if (start == null || end == null) {
      return null;
    }
    return OgLByteRange(start, end);
  }

  static String? _fileNameOf(HttpClientResponse response) {
    final String? disposition = response.headers.value('content-disposition');
    if (disposition == null) {
      return null;
    }
    final RegExpMatch? match =
        RegExp('filename="?([^";]+)"?').firstMatch(disposition);
    return match?.group(1);
  }
}

/// 日志用 URL：去掉 query（预签名地址含 `X-Amz-Signature` 等凭据，不得落盘）。
///
/// ★ 6 P3-11。
String _redactedUrl(Uri url) => url.replace(query: '', fragment: '').toString();
