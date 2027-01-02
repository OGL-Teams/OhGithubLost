/// L2 中枢级 · 下载管理的**纯规则**（`ix_download.dart` 的 part）。
///
/// v30 批8-A：为守住 `size_audit` 的行数门禁，把与状态无关的顶层纯函数
/// （失败分类 / 合法迁移白名单）机械切出 —— 语义与实现未改。
part of '../ix_download.dart';

IxDownloadErrorKind _kindOfFailure(Object error) {
  if (error is DownloadUnsupported) {
    return IxDownloadErrorKind.unsupported;
  }
  if (error is DownloadHttpException) {
    // 401/403 = 权限/令牌问题，不是网络抖动；404 = 资源不存在。
    // 此前一律归 network，下一步提示会误导用户「换网络/重试」。
    return switch (error.statusCode) {
      401 || 403 => IxDownloadErrorKind.needsAuth,
      404 => IxDownloadErrorKind.unknown,
      _ => IxDownloadErrorKind.network,
    };
  }
  return _kindOfText('$error');
}

/// 按描述文本粗判分类（判不出 → [IxDownloadErrorKind.unknown]，**不编造**）。
IxDownloadErrorKind _kindOfText(String text) {
  final String lower = text.toLowerCase();
  const List<String> diskHints = <String>[
    'filesystem',
    'file system',
    'no space',
    'enospc',
    'read-only',
    'permission denied',
    'write failed',
    'write error',
    'disk',
  ];
  const List<String> networkHints = <String>[
    'socket', 'connect', 'timeout', 'timed out', 'host', 'dns', //
    'network', 'unreachable', 'handshake', 'http', 'tls',
  ];
  for (final String hint in diskHints) {
    if (lower.contains(hint)) {
      return IxDownloadErrorKind.disk;
    }
  }
  for (final String hint in networkHints) {
    if (lower.contains(hint)) {
      return IxDownloadErrorKind.network;
    }
  }
  return IxDownloadErrorKind.unknown;
}

/// 由后端给的**描述文本**构造结构化错误；没有描述 = 没有错误（`null`）。
///
/// 库只给一句话、不给诊断码，所以这里不带 `code`（不编造码位）。
IxDownloadError? _errorOfDescription(String? description) {
  if (description == null || description.isEmpty) {
    return null;
  }
  return IxDownloadError(_kindOfText(description), description);
}

/// 下载状态的合法迁移白名单（审计 b4c #1）。
///
/// 此前 `_applyStatus` 不做任何校验：`pause()`/`resume()`/`cancel()` 在
/// 按钮快照与异步落地之间竞态时，能把 `completed`/`failed`/`canceled`
/// 改写成任意状态（完成记录被抹掉、失败被打回"下载中"）。这里把它收敛成
/// 一条可单测的纯规则：终态只能经 `retry` 回到 `queued`。
bool _canDownloadTransition(IxDownloadStatus from, IxDownloadStatus to) {
  if (from == to) {
    return true; // 同值重发（幂等通知）合法。
  }
  return switch (from) {
    // ★ queued → completed 合法：小文件可能来不及发 running 就直接完成。
    IxDownloadStatus.queued => to == IxDownloadStatus.running ||
        to == IxDownloadStatus.paused ||
        to == IxDownloadStatus.canceled ||
        to == IxDownloadStatus.failed ||
        to == IxDownloadStatus.completed,
    IxDownloadStatus.running => to == IxDownloadStatus.paused ||
        to == IxDownloadStatus.canceled ||
        to == IxDownloadStatus.failed ||
        to == IxDownloadStatus.completed,
    IxDownloadStatus.paused => to == IxDownloadStatus.queued ||
        to == IxDownloadStatus.running ||
        to == IxDownloadStatus.canceled ||
        to == IxDownloadStatus.failed,
    // 终态：只有「重新入队」（retry）能离开。
    IxDownloadStatus.completed ||
    IxDownloadStatus.failed ||
    IxDownloadStatus.canceled =>
      to == IxDownloadStatus.queued,
  };
}
