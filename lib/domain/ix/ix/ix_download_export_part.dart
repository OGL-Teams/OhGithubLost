/// L2 中枢级 · 下载管理 `export` 段（`ix_download.dart` 的 part）。
///
/// v28.8：按方法边界机械切出；以 extension on `IxDownloadManager` 访问私有成员（不含 setState/override/protected）。
part of '../ix_download.dart';

extension on IxDownloadManager {
  Future<void> _maybeExportToSaf(String id) async {
    if (_disposed) {
      // 管理器已回收：不再触碰导出实现（它是装配根注入的对象，
      // 此刻可能正在被释放）。成品已在磁盘上，晚一步导出没有意义。
      return;
    }
    final StorageExporter? exporter = _exporter;
    if (exporter == null) {
      return;
    }
    if (!_backend.canReadLocalFile) {
      // Web：没有本地成品可导出（成品在浏览器下载目录）。
      return;
    }
    if (!_exportedToSaf.add(id)) {
      return;
    }
    final IxDownloadTask? snap = _snapshots[id];
    if (snap == null) {
      return;
    }
    try {
      final bool ok = await exporter.export(
        localPath: snap.savePath,
        fileName: snap.fileName,
      );
      if (!ok) {
        _exportedToSaf.remove(id);
        return;
      }
      _diagnostics?.info(
        'DL',
        '已导出到所选文件夹：${snap.fileName}',
        code: 'OGL-DL-301',
      );
      // ★ 导出成功后必须把 id 移出去重表：taskId 由 url+文件名派生，同一附件
      //   「下载 → 导出 → 从列表移除 → 再下载」会复用同一个 id；旧实现只在
      //   失败路径移除，于是第二次 `add(id)` 返回 false，成品**永不导出**。
      _exportedToSaf.remove(id);
    } catch (error) {
      // 兑现文档承诺的「只在日志留痕」：旧实现完全静默，导出失败时
      // 用户看不到、排查也没有入口。
      _diagnostics?.warn(
        'DL',
        '导出到所选文件夹失败：${snap.fileName}（$error）',
        code: 'OGL-DL-301',
        data: <String, Object?>{'taskId': id},
      );
      _exportedToSaf.remove(id);
    }
  }

  /// 把后端事件映射成对外快照（进度节流）。
}
