/// L3 展示级 · 应用自身更新检查。
///
/// ## 用途
/// 查本项目（[OgLProjectInfo.repoFullName]）的最新正式 Release，与当前
/// 版本比较；有新版本时给出可跳转的发布页地址。
///
/// ## 策略
/// - 只读公开端点（`/repos/{owner}/{name}/releases?per_page=1`），不写任何数据；
/// - 任何失败都返回 `null`（**不打扰用户**：检查更新失败不是错误）；
/// - 版本比较按 `主.次.修订` 三段数字，预发布/`v` 前缀容错。
library;

import '../surface_bridge.dart';
import '../types.dart';
import 'project_info.dart';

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

/// 检查最新发布版本。失败返回 `null`（调用方按「无结果」处理）。
Future<OgLAppUpdateInfo?> ogLCheckForUpdate(
  SurfaceBridge surface,
  String currentVersion,
) async {
  try {
    final List<GhRelease> list = await surface.domain.api.releases(
      OgLProjectInfo.repoFullName,
      perPage: 1,
    );
    if (list.isEmpty) {
      return null;
    }
    final GhRelease latest = list.first;
    final String tag = latest.tagName.trim();
    final String version = _stripV(tag);
    final Object? url = latest.raw['html_url'];
    return OgLAppUpdateInfo(
      latestVersion: version,
      releaseUrl: url is String ? url : '',
      isNewer: _compare(version, _stripV(currentVersion.trim())) > 0,
    );
  } on Object {
    return null;
  }
}

String _stripV(String v) =>
    (v.startsWith('v') || v.startsWith('V')) ? v.substring(1) : v;

/// 版本比较：逐段数字比较，缺段按 0；非数字段按字典序。
int _compare(String a, String b) {
  List<String> pa = a.split('.');
  List<String> pb = b.split('.');
  final int n = pa.length > pb.length ? pa.length : pb.length;
  for (int i = 0; i < n; i++) {
    final String sa = i < pa.length ? pa[i] : '0';
    final String sb = i < pb.length ? pb[i] : '0';
    final int? ia = int.tryParse(sa);
    final int? ib = int.tryParse(sb);
    if (ia != null && ib != null) {
      if (ia != ib) {
        return ia.compareTo(ib);
      }
    } else {
      final int c = sa.compareTo(sb);
      if (c != 0) {
        return c;
      }
    }
  }
  return 0;
}
