/// L3 交互层 · **异常 → 面向用户文案的唯一映射**（并负责把原始异常写进日志）。
///
/// ## 为什么要有它
/// 此前各页面 `catch` 后直接把异常对象塞进文案占位符：
/// ```dart
/// _notifier.warning(_t('errorUnknown', {'error': error}));
/// ```
/// `OgLI18n.t` 对值做 `'$v'`，于是用户看到的是
/// `GhAuthException(401): Bad credentials`、`SocketException: …`——
/// **技术黑话直接糊到用户脸上**，而日志里反而没有人话。
///
/// 本文件把方向掰正（`QUALITY_STANDARD §38`）：
/// - 返回给界面的只有**本地化的一句话**（不含类名 / 状态码 / 堆栈）；
/// - 原始异常类型、message、调用点由 [OgLAppLog.failure] 落盘（凭证自动脱敏）。
///
/// ## 分类依据是**类型**，不是关键词
/// 旧实现用 `lower.contains('socket')` 猜测，脆弱且会误判。这里优先按异常类型
/// 判定；仅对跨包/系统异常保留关键词兜底。
library;

import 'dart:async';

import '../../../kernel/contract/download_engine.dart';
import '../../../kernel/contract/error_model.dart';
import '../../../kernel/contract/net_types.dart';
import '../../core/i18n/og_l_i18n.dart';
import '../../types.dart';
import '../notice_center.dart';

String _reason(String key) => OgLI18n.instance.t('shell', key);

/// 把任意异常翻译成**面向用户**的一句话，并把原始异常写入日志。
///
/// [area] / [action] / [context] 只进日志，便于定位；[log] 置 false 可只翻译不落盘
/// （极少数已经自行记录过的调用点）。
String ogLUserError(
  Object error, {
  String? area,
  String? action,
  StackTrace? stack,
  String? context,
  bool log = true,
}) {
  if (log) {
    OgLAppLog.instance.failure(
      area ?? '界面',
      action ?? '操作',
      error,
      stack,
      context,
    );
  }

  // ── 按类型判定（优先）──────────────────────────────────────────────
  // ★ 架构升级 v2：实现了 OgLError 契约的异常自带 userKey（本地化键），
  //   统一在最先判定——新增异常类只要实现 OgLError 就不必再改本函数。
  if (error is OgLError && error.userKey.isNotEmpty) {
    return _reason(error.userKey);
  }
  if (error is GhUnmergeableException) {
    // 405/422（PR 不可合并）：先于 GhAuthException 判定，不能把「无法合并」
    // 说成「没有访问权限，请检查令牌」。
    return _reason('errorNotMergeable');
  }
  if (error is GhAuthException) {
    final int? code = error.statusCode;
    if (code == 405) {
      return _reason('errorNotMergeable');
    }
    // ★ 4批B P1-2：OAuth 取消/超时/打不开浏览器不再误报「权限/令牌」。
    if (code == 499) {
      return _reason('errorCancelled');
    }
    if (code == 408) {
      return _reason('errorTimeout');
    }
    if (code == 490) {
      return _reason('errorBrowser');
    }
    // ★ 1批A P2-3：409/422（校验失败/冲突）与 5xx 不再误报为「权限/令牌」。
    if (code == 422 || code == 409) {
      return _reason('errorRejected');
    }
    if (code != null && code >= 500) {
      return _reason('errorServer');
    }
    return _reason('errorAuth');
  }
  if (error is GhRateLimitException) {
    return _reason('errorRateLimited');
  }
  if (error is GhNotFoundException) {
    return _reason('errorNotFound');
  }
  if (error is RemoteConflictException) {
    return _reason('errorConflict');
  }
  if (error is NetException) {
    return _reason('errorNetwork');
  }
  if (error is DownloadUnsupported || error is DownloadHttpException) {
    return _reason('errorNetwork');
  }
  if (error is FormatException) {
    return _reason('errorFormat');
  }
  if (error is TimeoutException) {
    return _reason('errorNetwork');
  }

  // ── 关键词兜底（跨包 / 系统异常，例如 SocketException）───────────────
  // i18n-allow: 这些是**匹配用关键词**，不是界面文案。
  final String lower = error.toString().toLowerCase();
  if (lower.contains('socket') ||
      lower.contains('network') ||
      lower.contains('timeout') ||
      lower.contains('connection') ||
      lower.contains('dns')) {
    return _reason('errorNetwork');
  }
  if (lower.contains('401') ||
      lower.contains('403') ||
      lower.contains('auth') ||
      lower.contains('permission') ||
      lower.contains('token')) {
    return _reason('errorAuth');
  }
  if (lower.contains('404') || lower.contains('not found')) {
    return _reason('errorNotFound');
  }
  return _reason('errorUnknown');
}
