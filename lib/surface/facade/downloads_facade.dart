/// L3 展示级 · **下载门面**（`SurfaceBridge` 的子门面之一）。
///
/// 把「下载能力」从 `SurfaceBridge` 里拆出来：桥只保留转发，页面仍照旧
/// `surface.downloadsListenable` / `surface.pauseDownload(id)` 调用（零破坏）；
/// 新代码可直接 `surface.downloads.<方法>`。
///
/// 子门面不得 import domain 实现（只有装配根 `SurfaceBridge` 与 `types.dart`
/// 被 `layer_audit` 放行）：所以这里**不出现 `IxDownloadManager`** ——
/// 状态源是 `Listenable`，各操作是装配根注入的闭包。这样「通信边界」也一目了然：
/// 子门面只定义契约，装配根负责接线。
library;

import 'package:flutter/foundation.dart';

import '../settings.dart';
import '../types.dart';

/// 下载子门面。
class DownloadsFacade {
  /// 创建。
  const DownloadsFacade({
    required this.settings,
    required this.listenable,
    required this.tasksOf,
    required this.supportsPauseResume,
    required this.isRangedOf,
    required this.connectionsOf,
    required this.clearFinished,
    required this.pauseOf,
    required this.resumeOf,
    required this.retryOf,
    required this.restoreOf,
    required this.cancelOf,
    required this.removeOf,
  });

  /// 设置控制器（并发数设置）。
  final OgLSettingsController settings;

  /// 下载状态监听（任务增删 / 进度变化）。
  final Listenable listenable;

  /// 全部下载任务快照。
  final List<IxDownloadTask> Function() tasksOf;

  /// 后端是否支持暂停 / 继续。
  final bool supportsPauseResume;

  /// 是否分片引擎接管。
  final bool Function(String id) isRangedOf;

  /// 该任务并发连接数。
  final int Function(String id) connectionsOf;

  /// 清除已完成任务。
  final void Function() clearFinished;

  /// 暂停 / 继续 / 重试 / 取消 / 移除。
  final Future<void> Function(String id) pauseOf;
  final Future<void> Function(String id) resumeOf;
  final Future<void> Function(String id) retryOf;
  final Future<void> Function(IxDownloadTask task) restoreOf;
  final Future<void> Function(String id) cancelOf;
  final Future<void> Function(String id) removeOf;

  /// 全部下载任务快照。
  List<IxDownloadTask> get tasks => tasksOf();

  /// 是否由分片引擎接管。
  bool isRanged(String id) => isRangedOf(id);

  /// 该任务的并发连接数。
  int connectionsOf_(String id) => connectionsOf(id);

  /// 暂停某个下载。
  Future<void> pause(String id) => pauseOf(id);

  /// 继续某个下载。
  Future<void> resume(String id) => resumeOf(id);

  /// 重试某个失败下载。
  Future<void> retry(String id) => retryOf(id);

  /// 撤销「移除」——把快照原样放回列表。
  Future<void> restore(IxDownloadTask task) => restoreOf(task);

  /// 取消某个下载。
  Future<void> cancel(String id) => cancelOf(id);

  /// 从列表移除某个下载记录。
  Future<void> remove(String id) => removeOf(id);

  /// 清除已完成任务。
  void clearFinishedAll() => clearFinished();

  /// 设置下载并发连接数（非法档位由 `settings` 回落默认）。
  Future<void> setConnections(int value) async {
    await settings.setDownloadConnections(value);
  }
}
