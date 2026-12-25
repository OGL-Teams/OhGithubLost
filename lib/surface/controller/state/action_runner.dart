/// L3 交互层 · **写操作执行器**（StateKit 三件套之一，总纲 §5）。
///
/// 统一「点按钮 → 防重入 → busy → 调 facade → 按 DomainResult/异常分流 → 通知」：
/// 页面不再各写一份 `_busy` 与 try/catch。
///
/// 与 UI 解耦：不直接 import notifier；失败/成功回调由页面注入。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../kernel/contract/trace.dart';

/// 一次写操作的结果分类（给页面做 UI 分流：刷新 / 关弹窗 / 提示）。
enum ActionOutcome {
  /// 成功。
  success,

  /// 被防重入忽略（已有一次在途）。
  ignored,

  /// 业务可预期失败（例如服务器拒绝/冲突）。页面通常已在 onError 里提示。
  rejected,

  /// 超时。
  timeout,

  /// 抛出异常。
  failed,
}

/// 写操作执行器：防重入 + busy 通知 + 超时 + 统一回调。
///
/// 用法：
/// ```dart
/// final runner = ActionRunner(label: 'merge', timeout: const Duration(seconds: 20));
/// final out = await runner.run(
///   () => facade.gh.mergePull(cmd),
///   onSuccess: (r) => setState(...),
///   onError: (e) => notifier.warning(ogLUserError(e)),
/// );
/// ```
class ActionRunner extends ChangeNotifier {
  /// 创建执行器。
  ///
  /// - [label]：用于日志/调试的中文名（不直接上屏）；
  /// - [timeout]：单次操作超时（默认 20s，超时记 [ActionOutcome.timeout]）；
  /// - [busyGuard]：可选的外部忙判据（例如页面级 `_busy`）。
  ActionRunner({
    required this.label,
    // motion-allow: 操作超时阈值（等待语义，非动画时长）
    this.timeout = const Duration(seconds: 20),
    bool Function()? busyGuard,
  }) : _busyGuard = busyGuard;

  /// 中文标签。
  final String label;

  /// 超时。
  final Duration timeout;

  final bool Function()? _busyGuard;
  bool _busy = false;
  bool _disposed = false;

  /// 是否在途。
  bool get busy => _busy;

  /// 执行一次写操作。
  ///
  /// [action] 返回 `T`（通常是 `DomainResult<T>` 或已解包的值）；
  /// [shouldFail] 可选：把"业务失败"判出来（如 `DomainResult.failed`），此时不调 [onSuccess] 而调 [onError]。
  Future<ActionOutcome> run<T>({
    required Future<T> Function() action,
    bool Function(T value)? shouldFail,
    void Function(T value)? onSuccess,
    void Function(Object error)? onError,
  }) async {
    if (_disposed || _busy || (_busyGuard?.call() ?? false)) {
      return ActionOutcome.ignored;
    }
    _busy = true;
    _notify();
    try {
      // ★ v28.4（审计 A#14）：用户动作开一条追踪上下文，日志/事件可串起来。
      final T value = await OgLTrace.runAsync(
        OgLTrace.newId(),
        () => action().timeout(timeout),
      );
      if (_disposed) {
        return ActionOutcome.failed;
      }
      if (shouldFail != null && shouldFail(value)) {
        onError?.call(value ?? 'rejected');
        return ActionOutcome.rejected;
      }
      onSuccess?.call(value);
      return ActionOutcome.success;
    } on TimeoutException {
      onError?.call(const _ActionTimeout());
      return ActionOutcome.timeout;
    } on Object catch (error) {
      onError?.call(error);
      return ActionOutcome.failed;
    } finally {
      _busy = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// 超时占位异常（不暴露 Dart 的 TimeoutException 细节）。
class _ActionTimeout implements Exception {
  const _ActionTimeout();

  @override
  String toString() => 'ActionRunner.timeout';
}
