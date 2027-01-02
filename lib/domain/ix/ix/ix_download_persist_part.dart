/// L2 中枢级 · 下载管理 **持久化 / 账号隔离** 段（`ix_download.dart` 的 part）。
///
/// v30 批8-A（D-1 / D-2）：任务快照落盘 + 启动恢复 + 按账号过滤。
/// 按既有 part 惯例以 `extension on IxDownloadManager` 访问私有成员
/// （字段声明留在主文件 —— extension 不能加字段）。
part of '../ix_download.dart';

/// 落盘节流窗口：进度事件每 200ms 一跳，不能每跳写一次文件。
/// ui-allow: debounce；motion-allow: 落盘节流（非动画）。
const Duration _kPersistWindow = Duration(milliseconds: 1200);

/// 落盘恢复上限：历史记录再多也没必要全留（列表/恢复都扛不住）。
const int _kMaxRestoredTasks = 200;

/// 任务快照 → JSON（D-1）。
///
/// 只放**恢复列表与重试所需**的字段：状态 / 进度 / 路径 / 分类 / 归属账号 /
/// 错误分类 / 校验结论。不需要 `bytesPerSecond`（重启后没有意义）。
Map<String, Object?> _taskToJson(IxDownloadTask task) => <String, Object?>{
      'v': 1,
      'id': task.id,
      'url': task.url,
      'fileName': task.fileName,
      'category': task.category.name,
      'savePath': task.savePath,
      'status': task.status.name,
      'received': task.received,
      'total': task.total,
      'createdAt': task.createdAt.toUtc().toIso8601String(),
      if (task.accountId != null) 'accountId': task.accountId,
      if (task.verified != null) 'verified': task.verified,
      if (task.fraction != null) 'fraction': task.fraction,
      if (task.error != null)
        'error': <String, Object?>{
          'kind': task.error!.kind.name,
          'message': task.error!.message,
          if (task.error!.code != null) 'code': task.error!.code,
        },
    };

/// 落盘 JSON → 任务快照（字段缺失 / 非法 → 安全的默认值，**绝不抛**）。
///
/// 没有可用的 `id` 时返回 `null`（这条记录只能丢弃）。
IxDownloadTask? _taskFromJson(Object? raw) {
  if (raw is! Map<Object?, Object?>) {
    return null;
  }
  final Object? id = raw['id'];
  if (id is! String || id.isEmpty) {
    return null;
  }
  final Object? createdAtRaw = raw['createdAt'];
  final DateTime? parsed =
      createdAtRaw is String ? DateTime.tryParse(createdAtRaw) : null;
  final Object? errRaw = raw['error'];
  IxDownloadError? error;
  if (errRaw is Map<Object?, Object?>) {
    final Object? kindRaw = errRaw['kind'];
    final String kindName = kindRaw is String ? kindRaw : '';
    final Object? msg = errRaw['message'];
    final Object? code = errRaw['code'];
    error = IxDownloadError(
      IxDownloadErrorKind.values.firstWhere(
        (IxDownloadErrorKind k) => k.name == kindName,
        orElse: () => IxDownloadErrorKind.unknown,
      ),
      msg is String ? msg : '',
      code: code is String && code.isNotEmpty ? code : null,
    );
  }
  final Object? url = raw['url'];
  final Object? fileName = raw['fileName'];
  final Object? savePath = raw['savePath'];
  final Object? receivedRaw = raw['received'];
  final Object? totalRaw = raw['total'];
  final Object? verifiedRaw = raw['verified'];
  final Object? fractionRaw = raw['fraction'];
  final Object? accountRaw = raw['accountId'];
  return IxDownloadTask(
    id: id,
    url: url is String ? url : '',
    fileName: fileName is String ? fileName : id,
    category: IxDownloadCategory.values.firstWhere(
      (IxDownloadCategory c) => c.name == raw['category'],
      orElse: () => IxDownloadCategory.other,
    ),
    savePath: savePath is String ? savePath : '',
    status: IxDownloadStatus.values.firstWhere(
      (IxDownloadStatus s) => s.name == raw['status'],
      orElse: () => IxDownloadStatus.paused,
    ),
    received: receivedRaw is num ? receivedRaw.toInt() : 0,
    total: totalRaw is num ? totalRaw.toInt() : 0,
    bytesPerSecond: 0,
    createdAt: parsed ?? DateTime.now(),
    accountId:
        accountRaw is String && accountRaw.isNotEmpty ? accountRaw : null,
    error: error,
    verified: verifiedRaw is bool ? verifiedRaw : null,
    fraction: fractionRaw is num ? fractionRaw.toDouble() : null,
  );
}

extension on IxDownloadManager {
  /// 排一次落盘（节流：窗口内多次改动合并成一次写）。
  void _schedulePersist() {
    _persistDirty = true;
    if (!_restored || _disposed || _store == null || _persistTimer != null) {
      return;
    }
    _persistTimer = Timer(_kPersistWindow, () {
      _persistTimer = null;
      if (!_persistDirty) {
        return;
      }
      _persistDirty = false;
      unawaited(_persistNow());
    });
  }

  /// 把整张任务表写成 JSON（**全部账号**的任务都留，过滤只影响显示）。
  Future<void> _persistNow() async {
    final IxDownloadTaskStore? store = _store;
    if (store == null) {
      return;
    }
    try {
      await store.write(jsonEncode(<String, Object?>{
        'v': 1,
        // 上次的账号归属：重启后无切号事件时用它播种，避免把「同一账号的
        // 旧任务」判成别人的而全部藏起来（D-2 的过滤必须等事件才生效）。
        if (_activeAccountId != null) 'accountId': _activeAccountId,
        'tasks': <Object?>[
          for (final IxDownloadTask t in _snapshots.values) _taskToJson(t),
        ],
      }));
    } on Object catch (error) {
      _diagnostics?.debug(
        'DL',
        '下载任务快照落盘失败（不阻塞下载）：$error',
      );
    }
  }

  /// 启动恢复：读回上次落盘的任务表（D-1）。
  ///
  /// - 恢复的任务同样登记 `_specs` —— 否则「继续 / 重试」找不到 spec 是死路；
  /// - 上次正在跑 / 排队的任务**不能假装还在跑**：置 paused（后端不支持续传则
  ///   failed），保留已收字节与比例，让「继续」是一次真实的重启；
  /// - 恢复完成前**不落盘**，否则空表会把历史覆盖掉。
  Future<void> _restorePersisted() async {
    final IxDownloadTaskStore? store = _store;
    if (store != null) {
      try {
        final String? raw = await store.read();
        if (raw != null && raw.isNotEmpty && !_disposed) {
          final Object? decoded = jsonDecode(raw);
          final Object? list = decoded is Map ? decoded['tasks'] : null;
          // 播种上次的账号 id（仅在还没收到切号事件时）。
          final Object? seeded = decoded is Map ? decoded['accountId'] : null;
          if (!_accountKnown && seeded is String && seeded.isNotEmpty) {
            _activeAccountId = seeded;
          }
          if (list is List) {
            int restored = 0;
            for (final Object? item in list) {
              if (restored >= _kMaxRestoredTasks) {
                break;
              }
              final IxDownloadTask? task = _taskFromJson(item);
              if (task == null || _snapshots.containsKey(task.id)) {
                continue;
              }
              final IxDownloadTask revived = _reviveInterrupted(task);
              _snapshots[revived.id] = revived;
              _specs[revived.id] = IxDownloadSpec(
                id: revived.id,
                url: revived.url,
                fileName: revived.fileName,
                folder: revived.category.folder,
              );
              restored++;
            }
            if (restored > 0 && !_disposed) {
              _touchTasksCache();
              _safeNotify();
            }
          }
        }
      } on Object catch (error) {
        _diagnostics?.debug(
          'DL',
          '下载任务快照恢复失败（按空表启动）：$error',
        );
      }
    }
    _restored = true;
    if (_persistDirty) {
      _persistDirty = false;
      _schedulePersist();
    }
  }

  /// 把「上次没跑完」的任务收敛成可继续的状态（不谎称仍在下载）。
  IxDownloadTask _reviveInterrupted(IxDownloadTask task) {
    final bool interrupted = task.status == IxDownloadStatus.running ||
        task.status == IxDownloadStatus.queued;
    if (!interrupted) {
      return task.copyWith(bytesPerSecond: 0);
    }
    return task.copyWith(
      status: supportsPauseResume
          ? IxDownloadStatus.paused
          : IxDownloadStatus.failed,
      bytesPerSecond: 0,
      error: supportsPauseResume
          ? null
          : IxDownloadError(
              IxDownloadErrorKind.unknown,
              '应用重启时下载被中断',
            ),
    );
  }

  /// 切号：只换「谁的任务可见」，不动磁盘、不删记录（D-2）。
  void _onAccountSwitched(DomainEvent event) {
    final Object? raw = event.payload['accountId'];
    final String? next = raw is String && raw.isNotEmpty ? raw : null;
    if (next == _activeAccountId) {
      return;
    }
    _accountKnown = true;
    _activeAccountId = next;
    // 过滤条件变了：[tasks] 的排序/缓存必须失效。
    _tasksCacheVersion++;
    _safeNotify();
  }
}
