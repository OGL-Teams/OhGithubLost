/// L2 中枢级 · 下载完整性校验（`ix_download.dart` 的 part）。
///
/// 从主文件抽出：主文件 1596 行已到体积基线，同 library 成员可访问
/// `IxDownloadManager` 的私有成员（Dart 私有性是 library 级）。
part of '../ix_download.dart';

// 完整性校验抽出的 part：主文件已到体积基线；同一 library 的成员可直接访问
// IxDownloadManager 的私有成员（Dart 私有性是 library 级）。

/// 完整性校验结果（三态：读不到成品 ≠ 不匹配）。
enum _IntegrityOutcome {
  /// 校验通过 / 没有可校验摘要（如实标记未校验） / 平台读不回。
  verified,

  /// 摘要确实不一致：坏文件应删除。
  mismatch,

  /// 读不到成品（瞬时 IO/权限）：**不是坏文件**，不能删，文案要如实。
  unreadable,
}

/// 完成后**校验完整性**，返回是否可信。
///
/// ## 为什么必须有这一步
/// 加速通道把流量交给第三方服务器后，**代理有能力返回被替换的文件**。
/// GitHub Release 资产自带 `digest`（`sha256:…`），不比对等于开了一个
/// 无验证的内容入口 —— 加速省下的时间不值得换一个来路不明的包。
///
/// 没有摘要时（私有仓库与旧资产常见）**如实标记为「未校验」**，绝不谎称验过。
/// **Web 上拿不到成品字节**（浏览器写在自己目录里），同样如实标记未校验。
Future<_IntegrityOutcome> _verifyIntegrityImpl(
  IxDownloadManager m,
  String id,
) async {
  final IxDownloadTask? snap = m._snapshots[id];
  if (snap == null) {
    return _IntegrityOutcome.unreadable;
  }
  final String? expected = m._expectedSha256[id];
  if (expected == null || expected.isEmpty) {
    m._diagnostics?.info(
      'DL',
      '该资源没有可校验的摘要，已如实标记为未校验：${snap.fileName}',
      code: 'OGL-DL-401',
    );
    return _IntegrityOutcome.verified;
  }
  if (!m._backend.canReadLocalFile) {
    m._diagnostics?.warn(
      'DL',
      '本平台无法读回下载成品，完整性未能校验（如实标记为未校验）：'
          '${snap.fileName}',
      code: 'OGL-DL-406',
      data: <String, Object?>{'expected': expected},
    );
    return _IntegrityOutcome.verified;
  }
  try {
    // ★ 必须把**落盘路径**一并传下去：分片下载的成品不经过库队列，
    //   只按 id 查库表会读到 `null` → 好好的文件被判"校验不匹配"。
    final String? actual = await m._backend.fileSha256(id, path: snap.savePath);
    if (actual == null) {
      // ★ B4-C-03：读不到成品 ≠ 校验不匹配。区分留痕，避免上层用
      //   「坏文件已删除」的错误文案误导用户（文件根本不在）。
      m._diagnostics?.error(
        'DL',
        '成品文件读不到，无法校验完整性：${snap.fileName}',
        code: 'OGL-DL-408',
      );
      // ★ 读不到成品 ≠ 校验不匹配：返回 unreadable，让上层不删文件、
      //   不报「坏文件已删除」（此前返回 false 会被当 match 失败 → 删好文件）。
      return _IntegrityOutcome.unreadable;
    }
    final bool ok = actual == expected;
    // ★ fileSha256 是 async 的：等待期间任务可能已被 remove()，也可能刚被
    //   进度事件改写过。必须**重新取**快照再写回，否则旧快照（旧状态 /
    //   旧进度）会覆盖回去，甚至把已移除的任务"复活"。
    final IxDownloadTask? fresh = m._snapshots[id];
    if (fresh == null || m._disposed) {
      return ok ? _IntegrityOutcome.verified : _IntegrityOutcome.mismatch;
    }
    m._snapshots[id] = fresh.copyWith(verified: ok);
    m._touchTasksCache();
    if (ok) {
      m._diagnostics?.info(
        'DL',
        '完整性校验通过：${fresh.fileName}',
        code: 'OGL-DL-402',
      );
    } else {
      m._diagnostics?.error(
        'DL',
        '完整性校验不匹配，判定为失败：${fresh.fileName}',
        code: 'OGL-DL-403',
        data: <String, Object?>{'expected': expected, 'actual': actual},
      );
    }
    m._safeNotify();
    return ok ? _IntegrityOutcome.verified : _IntegrityOutcome.mismatch;
  } catch (error) {
    m._diagnostics?.warn('DL', '完整性校验无法完成：$error', code: 'OGL-DL-404');
    return _IntegrityOutcome.unreadable;
  }
}
