/// L1 底座级 · 网络连接：传输抽象与韧性编排。
///
/// 分层：
/// ```
/// NetBridge（门面）
///   └─ ResilientTransport（重试 + 镜像回落 + 观测）  ← 本文件
///        └─ NetTransport（纯发送，无策略）
///             └─ IoNetTransport（真实 HTTP） / 测试桩
/// ```
/// 这样"策略"与"能力"分离：换 HTTP 客户端不影响重试与观测，
/// 换策略也不影响传输实现。
///
/// ## 两条安全铁律
/// 1. **只重试幂等方法**：`POST` / `PUT` / `PATCH` / `DELETE` 的失败**绝不
///    自动重试**——一次超时重试就可能重复创建 Release、重复提交，或让
///    `PUT /contents` 撞上 422（文件已存在）。需要重试时由调用方通过
///    [retryableMethods] 显式放行，并自行保证幂等键。
/// 2. **失败必须显式**：重试耗尽后不再把 5xx / 429「当作正常响应」返回，
///    而是抛 [NetException]（携带状态码与响应体片段）。
///    语义性响应（4xx 如 404 / 409 / 422）仍照常返回，由上层判断。
library;

import 'dart:math';

import 'net_retry.dart';
import 'net_sensitive.dart';
import 'net_types.dart';
import 'transport/net_mirror.dart';

/// 字面量 IP 是否为**禁止直连**的地址（私网 / 回环 / 链路本地 /
/// 云元数据 `169.254.169.254` / 运营商级 NAT / 未指定）。
///
/// ## 为什么收在这里（单一事实源）
/// 这份判定此前只存在于 `io_net_transport.dart`（重定向守卫 + DNS 结果过滤），
/// 于是"自定义 DNS 服务器地址校验"（F-13）只能另写一份或反过来依赖 IO 层。
/// 现在它是**传输层的公共契约**：
/// - `net_dns.dart`：自定义 DNS 地址校验 + DNS 应答结果过滤；
/// - `net_transport.dart` 自身：重定向目标校验；
/// - `io_net_transport.dart`：由主会话改为引用本实现（行为等价）。
///
/// 语义保持不变：域名形式的目标**不**在此拦截（由 TLS 证书校验兜底），
/// 这里只判**字面量**。
bool ogLIsBlockedLiteralIp(String host) {
  final String lower =
      host.toLowerCase().replaceAll('[', '').replaceAll(']', '');
  // ★ 6 P2-3：非规范写法（`0x7f.0.0.1` / `0177.0.0.1` / 纯数字 `2130706433`）
  //   getaddrinfo 会把它们解析成回环等私网地址——一律按危险拒绝。
  if (lower.isEmpty) {
    return false;
  }
  // 纯数字（inet_aton 可解析为 32 位整数）与十六进制整/分段写法按危险拒绝；
  // 注意只匹配「整串都像 IP 字符串」的形态——域名里出现 `0x`（如 `0x0.st`）
  // 不能误判。
  if (RegExp(r'^[0-9]+$').hasMatch(lower) ||
      RegExp(r'^0x[0-9a-f]+$').hasMatch(lower) ||
      RegExp(r'^(0x[0-9a-f]+\.){1,3}0x[0-9a-f]+$').hasMatch(lower)) {
    return true;
  }
  final RegExpMatch? ipv4 =
      RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$').firstMatch(lower);
  if (ipv4 != null) {
    for (int i = 1; i <= 4; i++) {
      final String part = ipv4.group(i)!;
      // 前导零（八进制歧义）按危险写法拒绝。
      if (part.length > 1 && part.startsWith('0')) {
        return true;
      }
    }
    final List<int> parts = <int>[
      for (int i = 1; i <= 4; i++) int.tryParse(ipv4.group(i)!) ?? 256,
    ];
    if (parts.any((int p) => p > 255)) {
      return true;
    }
    return _isBlockedIpv4(parts[0], parts[1]);
  }
  // IPv6 字面量：先规范展开为 8 组（覆盖展开式 `0000:…:0001`），
  // 再判回环 / 未指定 / 链路本地 / 唯一本地 / IPv4 映射私网。
  if (lower.contains(':')) {
    final List<int>? groups = _expandIpv6(lower);
    if (groups == null) {
      return false;
    }
    final bool allZeroBeforeLast =
        groups.sublist(0, 7).every((int g) => g == 0);
    if (allZeroBeforeLast && (groups[7] == 0 || groups[7] == 1)) {
      return true; // :: 或 ::1
    }
    final int first = groups[0];
    // fe80::/10 链路本地
    if ((first & 0xffc0) == 0xfe80) {
      return true;
    }
    // fc00::/7 唯一本地
    if ((first & 0xfe00) == 0xfc00) {
      return true;
    }
    // ::ffff:a.b.c.d IPv4 映射
    if (groups[0] == 0 &&
        groups[1] == 0 &&
        groups[2] == 0 &&
        groups[3] == 0 &&
        groups[4] == 0 &&
        groups[5] == 0xffff) {
      final int a = (groups[6] >> 8) & 0xff;
      final int b = groups[6] & 0xff;
      return _isBlockedIpv4(a, b);
    }
    // ★ 批2A #15：下面三类是 IPv4 地址的 IPv6 载体，同属"禁止直连"面。
    // 6to4 `2002:AABB:CCDD::/48`：内嵌 IPv4 在高 32 位（groups[1]+groups[2]）。
    if (groups[0] == 0x2002) {
      final int a = (groups[1] >> 8) & 0xff;
      final int b = groups[1] & 0xff;
      return _isBlockedIpv4(a, b);
    }
    // Teredo `2001:0000::/32`（隧道服务，客户端地址不可信）。
    if (groups[0] == 0x2001 && groups[1] == 0x0000) {
      return true;
    }
    // NAT64 `64:ff9b::/96`：尾部 32 位就是目标 IPv4。
    if (groups[0] == 0x0064 &&
        groups[1] == 0xff9b &&
        groups[2] == 0 &&
        groups[3] == 0 &&
        groups[4] == 0 &&
        groups[5] == 0) {
      final int a = (groups[6] >> 8) & 0xff;
      final int b = groups[6] & 0xff;
      return _isBlockedIpv4(a, b);
    }
    return false;
  }
  return false;
}

/// IPv4 私网/回环/链路本地/元数据判定（`b` 为第二段）。
bool _isBlockedIpv4(int a, int b) {
  return a == 10 ||
      a == 127 ||
      a == 0 ||
      (a == 172 && b >= 16 && b <= 31) ||
      (a == 192 && b == 168) ||
      (a == 169 && b == 254) ||
      (a == 100 && b >= 64 && b <= 127) ||
      // ★ 批2A #15：保留/特殊用途段——192.0.0.0/24（IETF 协议分配）、
      // 198.18.0.0/15（基准测试）、224.0.0.0/4（组播）、240.0.0.0/4（保留）。
      (a == 192 && b == 0) ||
      (a == 198 && (b == 18 || b == 19)) ||
      a >= 224;
}

/// 把 IPv6 文本展开成 8 个 16 位分组；含 `::` 压缩与尾部 IPv4 映射写法。
/// 解析失败返回 null。
List<int>? _expandIpv6(String input) {
  String s = input;
  // 尾部内嵌 IPv4（如 ::ffff:1.2.3.4）先转成两个十六进制分组。
  final int lastColon = s.lastIndexOf(':');
  if (lastColon >= 0 && s.substring(lastColon + 1).contains('.')) {
    final String tail = s.substring(lastColon + 1);
    final List<String> octets = tail.split('.');
    if (octets.length != 4) {
      return null;
    }
    final List<int> vals = <int>[];
    for (final String o in octets) {
      final int? v = int.tryParse(o);
      if (v == null || v < 0 || v > 255) {
        return null;
      }
      vals.add(v);
    }
    final String hex = '${((vals[0] << 8) | vals[1]).toRadixString(16)}:'
        '${((vals[2] << 8) | vals[3]).toRadixString(16)}';
    s = '${s.substring(0, lastColon + 1)}$hex';
  }
  final List<String> halves = s.split('::');
  if (halves.length > 2) {
    return null;
  }
  List<String> splitGroups(String part) =>
      part.isEmpty ? <String>[] : part.split(':');
  final List<String> head = splitGroups(halves[0]);
  final List<String> tail =
      halves.length == 2 ? splitGroups(halves[1]) : <String>[];
  if (halves.length == 1 && head.length != 8) {
    return null;
  }
  final int fill = 8 - head.length - tail.length;
  if (halves.length == 2 && fill < 0) {
    return null;
  }
  final List<String> groups = <String>[
    ...head,
    for (int i = 0; i < (halves.length == 2 ? fill : 0); i++) '0',
    ...tail,
  ];
  if (groups.length != 8) {
    return null;
  }
  final List<int> out = <int>[];
  for (final String g in groups) {
    if (g.isEmpty || g.length > 4) {
      return null;
    }
    final int? v = int.tryParse(g, radix: 16);
    if (v == null || v < 0 || v > 0xffff) {
      return null;
    }
    out.add(v);
  }
  return out;
}

/// 重定向/跟随目标是否安全：仅 https，拒绝 localhost 与私网/回环/云元数据
/// 字面量（域名形式由 TLS 证书校验兜底）。传输层与分片下载器共用此判定，
/// 防止被改写的 Location 触发 SSRF 或明文降级。
bool ogLIsSafeRedirectTarget(Uri target) {
  if (target.scheme != 'https') {
    return false; // 只允许 https（含 https→http 降级一律拒绝）。
  }
  final String host = target.host.toLowerCase();
  if (host.isEmpty || host == 'localhost' || host.endsWith('.localhost')) {
    return false;
  }
  return !ogLIsBlockedLiteralIp(host);
}

/// 默认可重试的方法：具备幂等语义，重复执行不会产生额外副作用。
///
/// ★ `PUT` / `DELETE` 曾经在这里，但它们在**本应用的用法下不是幂等的**：
/// `PUT /contents` 新建文件时一次超时重试就会撞 422（文件已经建出来了），
/// `DELETE` 重试撞"目标已不存在"。所以默认集合只留 `GET` / `HEAD`；
/// 确需重试时必须由调用方显式传入 `retryableMethods` 并自行保证幂等键。
const Set<NetMethod> defaultRetryableMethods = <NetMethod>{
  NetMethod.get,
  NetMethod.head,
};

/// 纯发送能力：一次请求一次响应，不做重试、不做镜像。
///
/// ★ 层级倒置（主会话）：契约层 `kernel/contract/net_types.dart` 定义了
///   同名抽象；`net_types.dart` 会把它连同其它类型转发导出，
///   因此本文件**不再重复声明**，既有引用继续编译。
/// 韧性传输：在纯发送之外叠加**重试、镜像回落与观测**。
class ResilientTransport implements NetTransport {
  /// 创建韧性传输。
  ///
  /// [sleep] 可注入（测试传零延迟版本），避免单测真的等待退避时间。
  /// [retryableMethods] 缺省为幂等方法；**不要**为了"多试几次"把 POST 放进来。
  ResilientTransport({
    required NetTransport inner,
    RetryPolicy? policy,
    MirrorSelector? mirrors,
    NetObserver? observer,
    Future<void> Function(Duration duration)? sleep,
    Set<NetMethod> retryableMethods = defaultRetryableMethods,
  })  : _inner = inner,
        _policy = policy ?? const RetryPolicy(),
        _mirrors = mirrors ?? MirrorSelector(),
        _observer = observer ?? NetObserver(),
        _sleep = sleep ?? Future<void>.delayed,
        _retryableMethods = Set<NetMethod>.of(retryableMethods);

  /// 服务端 `Retry-After` 抖动用的随机源（±jitterRatio/2）。
  static final Random _random = Random();

  final NetTransport _inner;
  final RetryPolicy _policy;
  final MirrorSelector _mirrors;
  final NetObserver _observer;
  final Future<void> Function(Duration duration) _sleep;
  final Set<NetMethod> _retryableMethods;

  /// 观测器（读取统计用）。
  NetObserver get observer => _observer;

  /// 重试策略（只读）。
  RetryPolicy get policy => _policy;

  /// 镜像选择器（只读）。
  MirrorSelector get mirrors => _mirrors;

  /// 允许自动重试的方法（只读）。
  Set<NetMethod> get retryableMethods =>
      Set<NetMethod>.unmodifiable(_retryableMethods);

  @override
  Future<NetResponse> send(NetRequest request) async {
    // `original` 永远指向**未经改写的原始 URL**（直连）。
    // 镜像是"附加的一跳"，绝不能把它当成新的基准——
    // 否则第一次换过镜像之后，后续所有匹配都会落在镜像 URL 上而失败，
    // 结果是"配了 3 条通道却只试了 1 条"，且**永远回不到直连**。
    final original = request;
    var current = request;
    final triedMirrors = <String>{};

    /// 推进到下一跳：优先换未试过的镜像；镜像用尽则回落直连。
    /// 返回 `true` 表示 `current` 已改变（这一跳不消耗退避）。
    bool advanceHop() {
      final mirror = _mirrors.mirrorFor(original.url, skip: triedMirrors);
      if (mirror != null) {
        triedMirrors.add(mirror.id);
        // 跨主机改写时必须剥掉**整批**凭证头：否则 GitHub token（以及
        // cookie / x-auth-token 等）会被发给用户自定义镜像域名。
        // 这是"改写到第三方"的最后一道防线（§40 令牌只在必要跳使用一次）。
        //
        // ★ 同源判定用 ogLIsSameOriginUrl（scheme+host+port，且忽略大小写与
        //   末尾点）：此前只比 host，于是「同主机换端口」被当同源（凭证外泄），
        //   而「GitHub.com. 与 github.com」被当异源（凭证被误剥）。
        final Map<String, String> hopHeaders =
            Map<String, String>.from(original.headers);
        if (!ogLIsSameOriginUrl(original.url, mirror.url)) {
          hopHeaders.removeWhere((String key, String value) =>
              kOgLNetSensitiveHeaders.contains(key.toLowerCase()));
        }
        current = original.copyWith(url: mirror.url, headers: hopHeaders);
        _observer.onMirror(current, mirror.id);
        return true;
      }
      if (current.url != original.url) {
        current = original; // 通道全部不可用 → 回到直连（最后底线）。
        return true;
      }
      return false;
    }

    // 重试预算只统计"**在原地**再试一次"的次数。
    // 换通道（换镜像 / 回落直连）不消耗预算——那是"换一条路"，
    // 不是"同一条路多试一次"。否则配 2 条通道就会把预算吃完，
    // 直连永远轮不到（这正是审计中发现的缺陷）。
    var attempt = 1;
    while (attempt <= _policy.maxAttempts) {
      // 幂等守卫：非幂等方法既不重试、也不换镜像。
      final mayRetry = _retryableMethods.contains(current.method);
      _observer.onRequest(current);

      NetResponse response;
      try {
        response = await _inner.send(current);
      } on NetException catch (error) {
        _observer.onFailure(current, error);

        if (!mayRetry) {
          rethrow;
        }
        // ★ B1-A-05：先判错误类别再决定换跳。TLS / 客户端错误 / 取消类
        //   不可重试错误换镜像重发没有意义（TLS 原因会被最后一次镜像的
        //   错误掩盖；取消后不该继续发请求；凭证会随换跳发往镜像）。
        if (!error.kind.isRetryable) {
          rethrow;
        }
        if (advanceHop()) {
          // ★ B1-A-06：换跳也要尊重服务端节奏（Retry-After 等），
          //   但**不消耗重试预算**（attempt 不递增）——换通道是"换一条路"，
          //   不是"同一条路多试一次"（本文件的核心设计，测试 307 行锚定）。
          final Duration? wait = _policy.delayFor(
            attempt,
            statusCode: error.statusCode,
            kind: error.kind,
            retryAfter: error.retryAfter,
          );
          if (wait != null) {
            _observer.onRetry(current, attempt, error.kind.name);
            // ★ F-10：换跳分支此前用 `Future.delayed` 直等，绕过了注入的
            //   `_sleep`（离线测试会真等）；且服务端给出的等待值没有抖动。
            await _sleep(_withServerJitter(wait, error.retryAfter));
          }
          continue;
        }

        final delay = _policy.delayFor(
          attempt,
          kind: error.kind,
          retryAfter: error.retryAfter,
        );
        if (delay == null) {
          rethrow;
        }
        _observer.onRetry(current, attempt, error.kind.name);
        await _sleep(_withServerJitter(delay, error.retryAfter));
        attempt++;
        continue;
      }

      _observer.onResponse(response);

      // 非"可重试状态码"：属于语义性响应（含 4xx），交还调用方判断。
      if (!_policy.retryableStatuses.contains(response.statusCode)) {
        return response;
      }

      // 5xx 先换跳（镜像也可能只是"半死"），再退避重试；
      // 429 例外：不在传输层长睡/换跳，直接交回上层走限流冷却。
      if (mayRetry && response.statusCode != 429 && advanceHop()) {
        // ★ B1-A-06：换跳尊重退避但**不消耗预算**（attempt 不递增）。
        final Duration? serverWait =
            _parseRetryAfter(response.headers['retry-after']);
        final Duration? wait = _policy.delayFor(
          attempt,
          statusCode: response.statusCode,
          retryAfter: serverWait,
        );
        if (wait != null) {
          _observer.onRetry(current, attempt, 'HTTP ${response.statusCode}');
          await _sleep(_withServerJitter(wait, serverWait));
        }
        continue;
      }

      // **尊重服务端**：429 / 503 常带 `Retry-After`，优先于本地指数退避
      // （与异常路径共用同一份解析——两处不一致就是缺陷温床）。
      final Duration? serverWait =
          _parseRetryAfter(response.headers['retry-after']);
      // ★ 6 P1-2：429 不在传输层做多轮长睡（曾白等 2×Retry-After 且丢掉
      //   Retry-After）；交还上层 GhClient 走限流分类/冷却闸门。
      final bool isRateLimited = response.statusCode == 429;
      final delay = (mayRetry && !isRateLimited)
          ? _policy.delayFor(
              attempt,
              statusCode: response.statusCode,
              retryAfter: serverWait,
            )
          : null;
      if (delay == null) {
        // 铁律 2：重试已耗尽（或方法不幂等）——必须显式失败，
        // 绝不把 5xx / 429 当成"正常响应"交给上层。
        final NetException failure = NetException(
          _kindForStatus(response.statusCode),
          'HTTP ${response.statusCode}：重试已耗尽',
          statusCode: response.statusCode,
          retryAfter: serverWait,
          body: _snippet(response.body),
        );
        // ★ 6 P2-4：HTTP 终态失败也要进观测器（否则 G01 失败率系统性低估）。
        _observer.onFailure(current, failure);
        throw failure;
      }
      _observer.onRetry(current, attempt, 'HTTP ${response.statusCode}');
      await _sleep(_withServerJitter(delay, serverWait));
      attempt++;
    }

    // 预算耗尽（或策略配置错误）——绝不允许"静默返回成功"。
    throw const NetException(
      NetErrorKind.unknown,
      '重试预算已耗尽，未取得有效响应（请检查 maxAttempts 配置）',
    );
  }

  /// 解析 `Retry-After` 头（**补 asctime 形态**）。
  ///
  /// 契约层（`kernel/contract/net_types.dart`）已支持 IMF-fixdate 与
  /// RFC 850，但 **asctime**（`Sun Nov  6 08:49:37 1994`）此前直接返回
  /// `null`——那会让服务端明确给出的等待被**静默忽略**，退避改用本地指数值，
  /// 限流场景下等于不听话。asctime 是 HTTP/1.1 允许的三种形态之一，
  /// 这里在传输层补齐（不改动契约层的既有签名）。
  static Duration? _parseRetryAfter(String? raw) {
    final Duration? parsed = parseRetryAfterHeader(raw);
    if (parsed != null) {
      return parsed;
    }
    if (raw == null) {
      return null;
    }
    final RegExpMatch? match = RegExp(
      r'^[A-Za-z]{3}\s+([A-Za-z]{3})\s+(\d{1,2})\s+'
      r'(\d{2}):(\d{2}):(\d{2})\s+(\d{4})$',
    ).firstMatch(raw.trim());
    if (match == null) {
      return null;
    }
    const List<String> months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final int month = months.indexOf(match.group(1)!);
    if (month < 0) {
      return null;
    }
    final DateTime when = DateTime.utc(
      int.parse(match.group(6)!),
      month + 1,
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
      int.parse(match.group(4)!),
      int.parse(match.group(5)!),
    );
    final Duration delta = when.difference(DateTime.now().toUtc());
    if (delta.isNegative) {
      return Duration.zero;
    }
    return delta;
  }

  /// 服务端给出的等待值加**抖动**（避免大量客户端同一秒集中重连）。
  ///
  /// 抖动幅度取 `jitterRatio / 2`（服务端值本身已经是"权威节奏"，
  /// 不宜像本地指数退避那样大幅摆动）。仅在服务端确实给了
  /// `Retry-After` 时生效；本地退避的抖动由 `RetryPolicy` 负责。
  Duration _withServerJitter(Duration wait, Duration? serverValue) {
    if (serverValue == null || serverValue <= Duration.zero) {
      return wait;
    }
    final double ratio = _policy.jitterRatio / 2;
    if (ratio <= 0) {
      return wait;
    }
    final double factor = 1 + (_random.nextDouble() * 2 - 1) * ratio;
    final int millis = (wait.inMilliseconds * factor).round();
    return Duration(milliseconds: millis < 0 ? 0 : millis);
  }

  static NetErrorKind _kindForStatus(int statusCode) {
    if (statusCode == 408) {
      return NetErrorKind.timeout;
    }
    if (statusCode == 429) {
      return NetErrorKind.rateLimited;
    }
    return NetErrorKind.server;
  }

  static String _snippet(String body) =>
      body.length <= 200 ? body : '${body.substring(0, 200)}…';
}

/// 脚本化传输（测试 / 演练用）。
///
/// 按入队顺序返回预设结果：给了 [NetException] 就抛出，给了 [NetResponse] 就返回。
///
/// 注：**生产代码里没有任何实例化**（只有测试构造）。保留是因为它是
/// 传输层契约的可执行样例；若将来要精简，它与 `test/` 里的引用需一起处理。
class ScriptedTransport implements NetTransport {
  /// 创建脚本化传输。
  ScriptedTransport(this._script);

  final List<Object> _script;
  final List<NetRequest> _received = <NetRequest>[];

  /// 实际收到的请求（按顺序，断言镜像改写 / 重试用）。
  List<NetRequest> get received => List<NetRequest>.unmodifiable(_received);

  @override
  Future<NetResponse> send(NetRequest request) async {
    _received.add(request);
    if (_script.isEmpty) {
      throw StateError('ScriptedTransport 脚本已耗尽');
    }
    final next = _script.removeAt(0);
    if (next is NetException) {
      throw next;
    }
    if (next is NetResponse) {
      return next;
    }
    throw StateError('无法识别的脚本项: ${next.runtimeType}');
  }
}
