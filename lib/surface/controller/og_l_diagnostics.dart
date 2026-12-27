/// L3 交互层 · **日志专用诊断格式化**（用户永远看不到这些细节）。
///
/// ## 为什么存在
/// `error.toString()` 对日志是不够的：`GhAuthException(401): Bad credentials`
/// 没有请求路径、限流恢复时间；`RemoteConflictException` 的期望/实际 SHA、
/// 三方内容可用性也都没进日志。结果"出事了查日志"仍然只能猜。
///
/// 本文件按异常类型提取**可定位字段**，产出结构化诊断串，供
/// [OgLAppLog.failure] 落盘。所有输出都经过脱敏（token / 响应体片段）。
/// 这是日志的活，不参与 UI 文案——文案统一走 `error_presenter`。
library;

import '../../kernel/contract/disk_types.dart';
import '../../kernel/contract/net_types.dart';
import '../types.dart';

/// 短 SHA（日志里不需要 40 位全量）。
String _short(String? sha) {
  if (sha == null || sha.isEmpty) return '-';
  return sha.length > 10 ? '${sha.substring(0, 8)}…' : sha;
}

/// 脱敏并裁剪响应体片段（防 token / 大 body 入日志）。
String _snippet(String? text) {
  if (text == null || text.isEmpty) return '-';
  final String clean = text
      .replaceAll(RegExp(r'Bearer\s+[A-Za-z0-9._\-]+'), 'Bearer ***')
      // ★ 审计 b3a #23：`replaceAll(Pattern, String)` **不做 `$1` 捕获组展开**
      //   （会把脱敏结果写成字面量 `$1_***`，丢掉令牌类型前缀）—— 必须用
      //   `replaceAllMapped`。
      .replaceAllMapped(
        RegExp(r'\b(gh[pousr]|github_pat)_[A-Za-z0-9_]+'),
        (Match m) => '${m[1]}_***',
      );
  final String oneLine = clean.replaceAll(RegExp(r'\s+'), ' ').trim();
  return oneLine.length > 160 ? '${oneLine.substring(0, 160)}…' : oneLine;
}

/// 写操作返回"结果对象"而非抛异常（永不抛），冲突细节也必须能查。
/// 这里记录期望基线 / 远端指纹 / 三类内容可用性 / 是否可强制覆盖。
String ogLDiagnoseWrite(GhWriteResult result) => '写结果 ok=${result.ok}'
    ' · 冲突=${result.conflict.name}'
    ' · 基线sha=${_short(result.baseSha)}'
    ' · 远端sha=${_short(result.sha)}'
    ' · 差异可用=${result.canViewDiff}'
    ' · 可强覆=${result.canForceOverwrite}'
    ' · ${_snippet(result.detail)}';

/// 批量仓库文件写回结果：逐项失败摘要（防"整批 aborted 只报一条"）。
String ogLDiagnoseBatch(RepoFileResult result) {
  final List<RepoFileItemResult> failed =
      result.items.where((RepoFileItemResult item) => !item.ok).toList();
  // 调试日志：无巨细——每个失败项一条，路径 + 原始错误码全留，不截断数量。
  final String items = failed
      .map((RepoFileItemResult item) =>
          '${item.path}:${_snippet(item.error ?? '?')}')
      .join(' | ');
  return '批量写回 ok=${result.ok} · 失败${failed.length}/${result.items.length}'
      ' · $items';
}

/// 单个失败项的结构化诊断（通知中心逐条记，带文件路径，不去重）。
String ogLDiagnoseItem(RepoFileItemResult item) =>
    '文件失败 path=${item.path} · ${_snippet(item.error ?? '?')}';

/// 把异常转成**日志可读的结构化诊断**（人话文案请用 error_presenter）。
String ogLDiagnose(Object error) {
  if (error is GhAuthException) {
    // 401/403 的 message 里带服务端摘要，保留但脱敏。
    return '认证失败 status=${error.statusCode ?? '-'} · ${_snippet(error.message)}';
  }
  if (error is GhRateLimitException) {
    return '限流 ${error.secondary ? 'secondary' : 'primary'}'
        ' · 重置=${error.resetAt?.toIso8601String() ?? '-'}'
        ' · 重试等待=${error.retryAfter?.inSeconds ?? '-'}s'
        ' · ${_snippet(error.message)}';
  }
  if (error is GhNotFoundException) {
    return '目标不存在 path=${error.path} · body=${_snippet(error.body)}';
  }
  if (error is RemoteConflictException) {
    return '写冲突 status=${error.statusCode}'
        ' · 期望基线=${error.message == null ? '-' : _snippet(error.message)}'
        ' · 远端 sha=${_short(error.currentSha)}'
        ' · ${error.isStale ? '基线过期（可重定基）' : '非基线冲突'}';
  }
  if (error is NetException) {
    return '网络 ${error.kind.name} status=${error.statusCode ?? '-'}'
        ' · 重试等待=${error.retryAfter?.inSeconds ?? '-'}s'
        ' · 原始=${_short(error.cause?.toString())}'
        ' · body=${_snippet(error.body)} · ${_snippet(error.message)}';
  }
  if (error is FormatException) {
    // offset / source 是定位 JSON/解析问题的关键，toString 会带出来。
    final String? source =
        error.source is String ? error.source as String : null;
    return '格式异常 offset=${error.offset} · ${_snippet(source)}'
        ' · ${_snippet(error.message)}';
  }
  if (error is CacheKeyException) {
    return '缓存键非法 · ${_snippet(error.message)}';
  }
  if (error is CacheScopeException) {
    return '缓存作用域非法 · ${_snippet(error.message)}';
  }
  // 未知异常：类型 + 原始串（已脱敏），至少可搜索。
  return '${error.runtimeType} · ${_snippet(error.toString())}';
}
