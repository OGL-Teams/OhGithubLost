/// L3 展示级 · 应用自身更新检查。
///
/// ## 用途
/// 查本项目（[OgLProjectInfo.repoFullName]）的最新**正式** Release，与当前
/// 版本比较；有新版本时给出可跳转的发布页地址。
///
/// ## 策略
/// - 只读公开端点（`/repos/{owner}/{name}/releases`），不写任何数据；
///   带 token 时列表可能含 draft（有 push 权限）——一律过滤掉 draft / prerelease。
/// - 任何失败都返回 `null`（**不打扰用户**：检查更新失败不是错误）；
/// - 当前版本为空串时不比较（按「无结果」处理，绝不谎报「发现新版本」）；
/// - 版本比较：先剥构建元数据（`+xxx`）→ 再拆预发布（`-xxx`）→ 数字段逐段比；
///   同号时正式版 > 预发布；非数字段按 0 处理（宁可漏报不谎报）；
/// - 结果缓存 10 分钟，避免启动检查与关于页检查重复打请求。
library;

import '../../surface_bridge.dart';
import '../../types.dart';
import '../format/project_info.dart';

/// 检查结果。
class OgLAppUpdateInfo {
  /// 创建。
  const OgLAppUpdateInfo({
    required this.latestVersion,
    required this.releaseUrl,
    required this.isNewer,
  });

  /// 最新版本号（已去 `v` 前缀）。
  final String latestVersion;

  /// 发布页地址。
  final String releaseUrl;

  /// 是否比当前版本新。
  final bool isNewer;
}

/// 进程级结果缓存（TTL 10 分钟；失败不缓存）。
OgLAppUpdateInfo? _cached;
DateTime? _cachedAt;

/// 检查最新**正式**发布版本。失败 / 无正式发布 / 当前版本未知 → `null`。
Future<OgLAppUpdateInfo?> ogLCheckForUpdate(
  SurfaceBridge surface,
  String currentVersion,
) async {
  final String current = _stripV(currentVersion.trim());
  if (current.isEmpty) {
    // 不知道当前版本：没法比，按「无结果」处理（绝不能与空串比出「更新」）。
    return null;
  }
  final DateTime now = DateTime.now();
  final DateTime? at = _cachedAt;
  if (_cached != null &&
      at != null &&
      now.difference(at) < const Duration(minutes: 10)) {
    return _cached;
  }
  try {
    final List<GhRelease> list = await surface.domain.api.releases(
      OgLProjectInfo.repoFullName,
      perPage: 10,
    );
    GhRelease? latest;
    for (final GhRelease r in list) {
      if (r.isDraft || r.isPrerelease) {
        continue;
      }
      latest = r;
      break;
    }
    if (latest == null) {
      return null;
    }
    final String version = _stripV(latest.tagName.trim());
    if (version.isEmpty) {
      return null;
    }
    final Object? url = latest.raw['html_url'];
    final OgLAppUpdateInfo info = OgLAppUpdateInfo(
      latestVersion: version,
      releaseUrl: url is String ? url : '',
      isNewer: _compare(version, current) > 0,
    );
    _cached = info;
    _cachedAt = now;
    return info;
  } on Object {
    return null;
  }
}

String _stripV(String v) =>
    (v.startsWith('v') || v.startsWith('V')) ? v.substring(1) : v;

/// 版本比较（a 与 b 均已去 `v` 前缀）。
///
/// 1. 剥构建元数据 `+xxx` 与预发布 `-xxx`；
/// 2. 主/次/修订逐段数值比较（非数字按 0，缺段按 0）；
/// 3. 同号时：有预发布后缀 < 无后缀；都有后缀则按后缀字符串比较。
int _compare(String a, String b) {
  final String ac = a.split('+').first;
  final String bc = b.split('+').first;
  final List<String> am = ac.split('-');
  final List<String> bm = bc.split('-');
  final List<String> pa = am.first.split('.');
  final List<String> pb = bm.first.split('.');
  final int n = pa.length > pb.length ? pa.length : pb.length;
  for (int i = 0; i < n; i++) {
    final int ia = int.tryParse(i < pa.length ? pa[i] : '0') ?? 0;
    final int ib = int.tryParse(i < pb.length ? pb[i] : '0') ?? 0;
    if (ia != ib) {
      return ia.compareTo(ib);
    }
  }
  final bool ap = am.length > 1;
  final bool bp = bm.length > 1;
  if (ap != bp) {
    return ap ? -1 : 1;
  }
  if (ap) {
    return am.sublist(1).join('-').compareTo(bm.sublist(1).join('-'));
  }
  return 0;
}
