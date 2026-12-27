/// L0 内核级 · **追踪上下文**（`OgLTrace`，架构升级 v3 · P4-02）。
///
/// 用途：给「一次用户动作 → 命令 → 日志 / 事件」串一条短 id，日志与事件带同一个
/// `traceId` 才能跨层对上。约定：
/// - [newId]：16 位小写十六进制（8 字节随机，碰撞概率可忽略），**不含时间戳**，
///   不泄露设备 / 时间信息；
/// - [current]：当前 Zone 内可继承的追踪上下文（未设置时为 null）；用 [run] /
///   [runAsync] 设置并在作用域结束（或异步链完成）后自动恢复，嵌套与并发调用互不干扰；
/// - 本文件只依赖 `dart:*`（kernel 层不得依赖其它层）。
library;

import 'dart:async';
import 'dart:math';

/// Zone 内上下文槽的键（只在本库内部使用）。
final Object _traceZoneKey = Object();

/// 追踪 id 工具。
abstract final class OgLTrace {
  static final Random _random = Random();

  /// 当前追踪上下文（可选；未设置时为 null）。
  ///
  /// 由 [run] / [runAsync] 在当前 Zone 中写入：`runAsync` 的 `await` 让出事件循环时，
  /// 并发的其它请求各自拥有独立 Zone，不会改写本请求的 traceId。
  /// 兼容旧调用方的直接赋值（仅影响当前同步栈内，不跨 `await` 传播）。
  static String? get current => _readCurrent();

  static set current(String? value) {
    _currentOverride = value;
  }

  /// 兼容旧式静态赋值的临时槽（仅直接赋值的同步代码可见）。
  static String? _currentOverride;

  static String? _readCurrent() {
    final Object? zoned = Zone.current[_traceZoneKey];
    if (zoned != null) {
      return zoned as String?;
    }
    return _currentOverride;
  }

  /// 生成 16 位小写十六进制 id（每次调用都不同）。
  static String newId() {
    final int hi = _random.nextInt(0x100000000);
    final int lo = _random.nextInt(0x100000000);
    return '${hi.toRadixString(16).padLeft(8, '0')}'
        '${lo.toRadixString(16).padLeft(8, '0')}';
  }

  /// 当前上下文；没有则现生成一个（不写入 [current]）。
  static String currentOrNew() => _readCurrent() ?? newId();

  /// 在 [traceId] 上下文下同步执行 [body]，结束后恢复原上下文。
  ///
  /// [traceId] 为空时沿用当前上下文（没有则生成一个），便于「外层有就复用」。
  static R run<R>(String? traceId, R Function() body) {
    final String? previous = _readCurrent();
    final String effective =
        (traceId == null || traceId.isEmpty) ? (previous ?? newId()) : traceId;
    return runZoned(
      () {
        _currentOverride = effective;
        try {
          return body();
        } finally {
          _currentOverride = previous;
        }
      },
      zoneValues: <Object, Object?>{_traceZoneKey: effective},
    );
  }

  /// [run] 的异步版：`await` 期间上下文保持设置，结束后恢复原上下文。
  ///
  /// 用 Zone 值传播而非静态字段：并发的 `runAsync` 各自持有独立上下文，
  /// 不会在 `await` 让出事件循环时互相覆盖。
  static Future<R> runAsync<R>(
    String? traceId,
    Future<R> Function() body,
  ) {
    final String? previous = _readCurrent();
    final String effective =
        (traceId == null || traceId.isEmpty) ? (previous ?? newId()) : traceId;
    return runZoned(
      () async {
        _currentOverride = effective;
        try {
          return await body();
        } finally {
          _currentOverride = previous;
        }
      },
      zoneValues: <Object, Object?>{_traceZoneKey: effective},
    );
  }
}
