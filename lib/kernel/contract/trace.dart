/// L0 内核级 · **追踪上下文**（`OgLTrace`，架构升级 v3 · P4-02）。
///
/// 用途：给「一次用户动作 → 命令 → 日志 / 事件」串一条短 id，日志与事件带同一个
/// `traceId` 才能跨层对上。约定：
/// - [newId]：16 位小写十六进制（8 字节随机，碰撞概率可忽略），**不含时间戳**，
///   不泄露设备 / 时间信息；
/// - [current]：可选静态上下文（未设置时为 null）；用 [run] / [runAsync] 设置并在
///   `finally` 里**恢复原值**，嵌套调用互不干扰；
/// - 本文件只依赖 `dart:*`（kernel 层不得依赖其它层）。
library;

import 'dart:math';

/// 追踪 id 工具。
abstract final class OgLTrace {
  static final Random _random = Random();

  /// 当前追踪上下文（可选；未设置时为 null）。
  static String? current;

  /// 生成 16 位小写十六进制 id（每次调用都不同）。
  static String newId() {
    final int hi = _random.nextInt(0x100000000);
    final int lo = _random.nextInt(0x100000000);
    return '${hi.toRadixString(16).padLeft(8, '0')}'
        '${lo.toRadixString(16).padLeft(8, '0')}';
  }

  /// 当前上下文；没有则现生成一个（不写入 [current]）。
  static String currentOrNew() => current ?? newId();

  /// 在 [traceId] 上下文下同步执行 [body]，结束后恢复原上下文。
  ///
  /// [traceId] 为空时沿用当前上下文（没有则生成一个），便于「外层有就复用」。
  static R run<R>(String? traceId, R Function() body) {
    final String? previous = current;
    current =
        (traceId == null || traceId.isEmpty) ? (previous ?? newId()) : traceId;
    try {
      return body();
    } finally {
      current = previous;
    }
  }

  /// [run] 的异步版：`await` 期间上下文保持设置，结束后恢复原上下文。
  static Future<R> runAsync<R>(
    String? traceId,
    Future<R> Function() body,
  ) async {
    final String? previous = current;
    current =
        (traceId == null || traceId.isEmpty) ? (previous ?? newId()) : traceId;
    try {
      return await body();
    } finally {
      current = previous;
    }
  }
}
