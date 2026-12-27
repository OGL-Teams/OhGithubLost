/// L3 交互层 · **写操作执行器**（StateKit 三件套之一，总纲 §5）。
///
/// 统一「点按钮 → 防重入 → busy → 调 facade → 按 DomainResult/异常分流 → 通知」：
/// 页面不再各写一份 `_busy` 与 try/catch。
///
/// 与 UI 解耦：不直接 import notifier；失败/成功回调由页面注入。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../kernel/contract/error_model.dart';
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
  /// - [busyGuard]：可选的外部忙判据（例如页面级 `_busy`）；
  /// - [holdBusyOnTimeout]：超时后是否继续持有 busy（见字段说明）；
  /// - [onLateResult]：超时后原请求最终落地时的回调。
  ActionRunner({
    required this.label,
    // motion-allow: 操作超时阈值（等待语义，非动画时长）
    this.timeout = const Duration(seconds: 20),
    bool Function()? busyGuard,
    this.holdBusyOnTimeout = false,
    this.onLateResult,
  }) : _busyGuard = busyGuard;

  /// 中文标签。
  final String label;

  /// 超时。
  final Duration timeout;

  /// 超时后是否继续持有 busy，直到原请求真正落地。
  ///
  /// ★ 审计 b3a #3：`Future.timeout` 只放弃**等待**，不取消原请求 —— 弱网下
  /// `dispatchWorkflow` 超时后原写请求仍在服务端在途，busy 立刻放开就能被
  /// 再点一次（同一工作流被触发两次）。**非幂等写操作**应置 true：期间
  /// 再点只得到 [ActionOutcome.ignored]；原请求落地后经 [onLateResult] 告知
  /// 页面核对结果（可能已成功）。
  final bool holdBusyOnTimeout;

  /// 超时后原请求最终落地时的回调：`(value, error)` 二者恰有一个非空。
  final void Function(Object? value, Object? error)? onLateResult;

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
    Future<T>? pending;
    bool keepBusy = false;
    try {
      // ★ v28.4（审计 A#14）：用户动作开一条追踪上下文，日志/事件可串起来。
      // ★ 审计 b3a #3：先拿到**未超时**的原始 Future：`.timeout` 只放弃等待，
      //   超时后还要靠它等原请求真正落地（[holdBusyOnTimeout]）。
      pending = OgLTrace.runAsync(
        OgLTrace.newId(),
        action,
      );
      final T value = await pending.timeout(timeout);
      // ★ 审计 b4c #21：页面已卸载 = 谁都不再听结果，**任何页面回调都不调**；
      //   但操作本身确实成功了，结果如实记 `success`（此前错报成 failed）。
      if (_disposed) {
        return ActionOutcome.success;
      }
      if (shouldFail != null && shouldFail(value)) {
        onError?.call(value ?? 'rejected');
        return ActionOutcome.rejected;
      }
      onSuccess?.call(value);
      return ActionOutcome.success;
    } on TimeoutException {
      if (!_disposed) {
        onError?.call(const _ActionTimeout());
      }
      final Future<T>? late = pending;
      if (holdBusyOnTimeout && late != null) {
        // 原请求仍在途：busy 保持到它落地（防重复触发），落地后再报结果。
        keepBusy = true;
        unawaited(_settleLate(late));
      }
      return ActionOutcome.timeout;
    } on Object catch (error) {
      // ★ 审计 b4c #21：dispose 后与成功分支同一口径——不回调页面（避免
      //   "setState after dispose"/使用失效 context）。
      if (!_disposed) {
        onError?.call(error);
      }
      return ActionOutcome.failed;
    } finally {
      if (!keepBusy) {
        _busy = false;
        _notify();
      }
    }
  }

  /// 超时后等原请求真正落地：放开 busy 并经 [onLateResult] 告知页面。
  Future<void> _settleLate(Future<Object?> late) async {
    Object? value;
    Object? error;
    try {
      value = await late;
    } on Object catch (e) {
      error = e;
    }
    _busy = false;
    _notify();
    // ★ 审计 b4c #21：页面已卸载时不回调迟到结果（同成功/失败分支口径）。
    if (!_disposed) {
      onLateResult?.call(value, error);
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
///
/// ★ 审计 b3c #3：实现 [OgLError] 契约（`userKey: errorTimeout`），
/// `ogLUserError` 会最先命中 `OgLError` 分支 —— 此前它只是个普通
/// `Exception`，被关键词兜底 `contains('timeout')` 翻译成「网络连接失败，
/// 请检查网络后重试」，把本地 20s 写操作超时误报成网络故障。
class _ActionTimeout with OgLErrorMixin implements OgLError {
  const _ActionTimeout();

  @override
  String get code => 'OGL-UI-408';

  @override
  OgLErrorDomain get errorDomain => OgLErrorDomain.ui;

  @override
  String get userKey => 'errorTimeout';

  @override
  bool get retryable => true;

  @override
  String get message => 'ActionRunner.timeout';
}
