/// L2 中枢级 · 只读端点缓存（JSON）。
///
/// ## 与底座 `RepositoryCache` 的分工
/// 后者面向**文件内容 / 目录**，会与远端 `contents` 做一致性回源（D1–D7）；
/// 本缓存只服务**只读的列表 / 详情端点**（releases / branches / commits /
/// issues / pulls / Actions / 仓库详情 …），以「原始响应文本 + 抓取时间」落盘，
/// 按端点设定 TTL。
///
/// ## 设计要点（R4：缓存时长）
/// - **只缓存成功的 GET**（2xx）；写请求一律让整体失效；
/// - **账号隔离**：键里带 accountId，切换账号时 [clear]（用户明确要求）；
/// - **换纪元清理**：`clear()` 递增纪元并显式删除 `ogl.rc.v1.*` 旧条目（不占盘）；
/// - **任何异常都不阻断读取**：读失败 → 当作未命中（并留痕，不静默）。
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../kernel/contract/disk_store.dart';
import '../../kernel/diagnostics.dart';

/// 只读端点缓存。
class GhReadCache {
  /// 创建缓存。
  GhReadCache({
    required this.store,
    required Future<String?> Function() accountId,
    KernelDiagnostics? diagnostics,
  })  : _accountId = accountId,
        _diagnostics = diagnostics;

  /// 底层 KV。
  final DiskKv store;

  final Future<String?> Function() _accountId;
  final KernelDiagnostics? _diagnostics;

  static const String _epochKey = 'ogl.rc.epoch';
  static const String _prefix = 'ogl.rc.v1';

  int? _epochMemo;

  Future<int> _epoch({bool refresh = false}) async {
    if (!refresh && _epochMemo != null) {
      return _epochMemo!;
    }
    try {
      final String? raw = await store.read(_epochKey);
      final int value = int.tryParse(raw ?? '') ?? 0;
      _epochMemo = value;
      return value;
    } catch (error) {
      _diagnostics?.warn(
        'CACHE',
        '读取只读缓存纪元失败：$error',
        code: 'OGL-RC-001',
      );
      _epochMemo = 0;
      return 0;
    }
  }

  /// 当前缓存纪元（测试/写回守卫用）。
  Future<int> epochNow() => _epoch();

  Future<String> _key(
    String path,
    Map<String, String> query,
    String account,
  ) async {
    final int epoch = await _epoch();
    final String raw = '$account\n$path\n${_canonicalQuery(query)}';
    final String digest =
        sha256.convert(utf8.encode(raw)).toString().substring(0, 32);
    return '$_prefix.$epoch.$digest';
  }

  static String _canonicalQuery(Map<String, String> query) {
    final List<String> keys = query.keys.toList()..sort();
    return keys.map((String k) => '$k=${query[k]}').join('&');
  }

  /// 读：命中且未过期返回 `(body, link)`；否则返回 `null`（当作未命中）。
  ///
  /// ★ 必须连 `Link` 头一起返回：分页靠它（`GhPage.parse(headers['link'])`）。
  ///   此前命中缓存只回 body、headers 给空表，于是**带 TTL 缓存的端点
  ///   在缓存窗口内翻页恒停在第 1 页** —— 列表少一半，且没有任何报错。
  Future<({String body, String link})?> get(
    String path,
    Map<String, String> query,
    Duration maxAge, {
    bool bypass = false,
    String? account,
  }) async {
    if (bypass) {
      return null;
    }
    try {
      // ★ 传入 account 时用它（发请求时捕获的身份），不再现取——
      //   否则"读缓存→发请求→写缓存"期间切号会把 A 的数据写进 B 的键。
      final String acct = account ?? await _accountOrGuest();
      final String key = await _key(path, query, acct);
      final String? raw = await store.read(key);
      if (raw == null) {
        return null;
      }
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return null;
      }
      final Object? at = decoded['at'];
      final Object? body = decoded['body'];
      final Object? link = decoded['link'];
      if (at is! int || body is! String) {
        return null;
      }
      final int now = DateTime.now().millisecondsSinceEpoch;
      // ★ 审计 b1b #26：时钟回拨时 at > now 会使差值变负、永不过期；
      //   写入时间在未来一律直接视为过期。
      if (at > now || now - at > maxAge.inMilliseconds) {
        return null;
      }
      // 旧条目没有 link 字段：按空处理（等价于旧行为，不额外失败）。
      return (body: body, link: link is String ? link : '');
    } catch (error) {
      _diagnostics?.warn(
        'CACHE',
        '读取只读缓存失败：$error',
        code: 'OGL-RC-002',
      );
      return null;
    }
  }

  /// 写：保存原始响应文本与 `Link` 头（分页需要）。
  Future<void> put(
    String path,
    Map<String, String> query,
    String body, {
    String link = '',
    String? account,
    int? expectedEpoch,
  }) async {
    try {
      if ((await _epoch(refresh: true)) != expectedEpoch) {
        return;
      }
      final String acct = account ?? await _accountOrGuest();
      final String key = await _key(path, query, acct);
      await store.write(
        key,
        jsonEncode(<String, Object?>{
          'at': DateTime.now().millisecondsSinceEpoch,
          'body': body,
          'link': link,
        }),
      );
    } catch (error) {
      _diagnostics?.warn(
        'CACHE',
        '写入只读缓存失败：$error',
        code: 'OGL-RC-003',
      );
    }
  }

  /// 当前账号（无账号时 'guest'）。供发送层在请求开始时捕获一次身份。
  Future<String> accountOrGuest() => _accountOrGuest();

  Future<String> _accountOrGuest() async {
    try {
      final String? id = await _accountId();
      if (id != null && id.isNotEmpty) {
        return id;
      }
    } catch (error) {
      _diagnostics?.warn(
        'CACHE',
        '读取账号标识失败：$error',
        code: 'OGL-RC-004',
      );
    }
    return 'guest';
  }

  /// 清空（切换账号 / 用户手动清缓存 / 写后失效）：递增纪元**并删除旧条目**。
  ///
  /// ★ 只递增纪元会让旧条目永久失联不删除：私密仓库的响应正文长期留盘，
  ///   而且每次写后失效都涨纪元，条目数随历史 GET 无限累积（磁盘无界增长）。
  /// ★ 审计 b1b #25：旧纪元键带固定 `_prefix.$oldEpoch.` 前缀，可按纪元批量删除，
  ///   不必每次全量枚举 KV 所有键（O(旧纪元条目数) 而非 O(KV 全量)）。
  Future<void> clear() async {
    try {
      final int previousEpoch = _epochMemo ?? await _epoch(refresh: true);
      final int next = previousEpoch + 1;
      await store.write(_epochKey, '$next');
      _epochMemo = next;
      // ★ 审计 b1b #25：优先按旧纪元前缀批量删，避免跨实例/重启导致 epochMemo 落后
      //   时漏删；仅当没有可推断的旧纪元时才退化为全量前缀扫描。
      final List<String> keys = await store.keys();
      final String stalePrefix = '$_prefix.$previousEpoch.';
      final List<String> stale = <String>[
        for (final String key in keys)
          if (key.startsWith(stalePrefix)) key,
      ];
      final Iterable<String> targets = stale.isEmpty
          ? keys.where((String k) => k.startsWith('$_prefix.'))
          : stale;
      for (final String key in targets) {
        await store.remove(key);
      }
    } catch (error) {
      _diagnostics?.warn(
        'CACHE',
        '清空只读缓存失败：$error',
        code: 'OGL-RC-005',
      );
    }
  }
}
