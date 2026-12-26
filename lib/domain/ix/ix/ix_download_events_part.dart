/// L2 中枢级 · 下载管理 `events` 段（`ix_download.dart` 的 part）。
///
/// 按方法边界机械切出；以 extension on `IxDownloadManager` 保留对私有成员的访问。
part of '../ix_download.dart';

extension on IxDownloadManager {
  void _touchTasksCache() {
    _tasksCacheVersion++;
  }

  /// 是否有任务。

  void _notifyFailure(String id, IxDownloadTask task, Object error) {
    notifications?.push(
      level: IxNotificationLevel.warning,
      title: '下载失败',
      message: '${_fileNameOf(task)}：$error',
      titleKey: 'downloadFailed',
      code: 'OGL-DL-202',
      source: 'download',
      subject: id,
    );
  }

  /// 用分片引擎跑一个任务；不支持 / 失败则回退单连接。

  Future<void> cancel(String id) async {
    final DownloadCancelToken? token = _rangeTokens[id];
    if (token != null) {
      _pausedIds.remove(id);
      token.cancel();
      _applyStatus(id, IxDownloadStatus.canceled);
      return;
    }
    if (!_backend.supportsPauseResume) {
      _rejectUnsupported(id, '中止浏览器下载（仅标记为已取消）');
    }
    await _backend.cancel(id);
    _applyStatus(id, IxDownloadStatus.canceled);
  }

  /// 用系统默认应用打开该任务的成品文件。
  ///
  /// 返回 `false` = 打不开（文件不在 / 没有关联应用 / 平台不支持）——
  /// 调用方据此走「复制路径」兜底，不得谎报成功。

  void _rememberRemoved(String id) {
    final IxDownloadSpec? s = _specs[id];
    if (s != null) {
      _removedSpecs[id] = s;
      while (_removedSpecs.length > 32) {
        _removedSpecs.remove(_removedSpecs.keys.first);
      }
    }
    final String? sha = _expectedSha256[id];
    if (sha != null) {
      _removedSha[id] = sha;
      while (_removedSha.length > 32) {
        _removedSha.remove(_removedSha.keys.first);
      }
    }
    final List<String>? cands = _urlCandidates[id];
    if (cands != null) {
      _removedCandidates[id] = cands;
      while (_removedCandidates.length > 32) {
        _removedCandidates.remove(_removedCandidates.keys.first);
      }
    }
  }

  /// ★ C-05：撤销「移除」——把 `_lastRemoved` 快照原样放回列表。
  ///
  /// `remove()` 已清 spec/快照，`retry(id)` 找不到记录是死路；
  /// 这里重建最小 spec 与快照（**不自动重新下载**，由用户显式点重试），
  /// 并消费该 id 的重名重试豁免，避免它被后续任意同 id 入队误消费。

  void _applyStatus(String id, IxDownloadStatus status) {
    final IxDownloadTask? snap = _snapshots[id];
    if (snap != null) {
      _snapshots[id] = snap.copyWith(status: status);
      _touchTasksCache();
      _safeNotify();
      _emitState(id, status);
      if (status == IxDownloadStatus.completed) {
        unawaited(_maybeExportToSaf(id));
      }
    }
  }

  void _emitState(String id, IxDownloadStatus status) => OgLDomainBus.emit(
      OgLDomainEvents.downloadStateChanged,
      {'taskId': id, 'status': status.name});

  /// 已导出到 SAF 的任务（去重：进度/状态事件会反复到达）。

  void _onEvent(IxDownloadEvent event) {
    final String id = event.id;
    final IxDownloadTask? snap = _snapshots[id];
    if (snap == null) {
      return;
    }
    // ★ 代次守卫：只认当前这一轮入队的事件。迟到的旧代事件
    //   （被 cancel 的旧库任务补发的 canceled/failed）直接丢弃。
    if (event.round > 0) {
      final int? cur = _libRound[id];
      if (cur != null && event.round != cur) {
        return;
      }
    }
    final IxDownloadStatus? status = event.status;
    if (status != null) {
      if (status == IxDownloadStatus.completed) {
        // ★ 双入口去重：完成**不在这里直接改状态**，而是统一收口到
        //   `_finishTask`（先校验完整性，再宣告完成、导出 SAF）；
        //   它内部的幂等守卫保证只走一次。
        unawaited(_finishTask(id));
        return;
      }
      final IxDownloadError? err = _errorOfDescription(event.error);
      _snapshots[id] = snap.copyWith(status: status, error: err);
      _touchTasksCache();
      _safeNotify();
      _emitState(id, status);
      // ★ C-13：库单连接任务失败只改状态、不投通知 → 离开下载页
      //   用户完全看不到。这里补上（与分片/入队失败同一出口）。
      if (status == IxDownloadStatus.failed) {
        _notifyFailure(
            id, _snapshots[id]!, err?.message ?? event.error ?? '下载失败');
      }
      return;
    }
    // 进度事件。
    final int total = event.total > 0 ? event.total : snap.total;
    final int received = event.received;
    // 库只给进度，不给速度：用两次采样的差分估算。
    final DateTime now = DateTime.now();
    final ({DateTime at, int received})? last = _lastSample[id];
    double speed = snap.bytesPerSecond;
    if (last != null) {
      final int ms = now.difference(last.at).inMilliseconds;
      final int delta = received - last.received;
      if (ms > 0 && delta >= 0) {
        speed = delta * 1000 / ms;
      }
    }
    _lastSample[id] = (at: now, received: received);
    // A-4：进度事件只更新数字，**不无条件改状态**——
    // 单连接库任务在库的重试退避窗口里被用户"暂停"后，后续仍可能到达
    // 一两条进度/running 事件；若这里强制写回 running，按钮就会在
    // 「暂停 / 进行中」之间闪烁，且暂停实际未生效。
    final bool statusLive = snap.status == IxDownloadStatus.running ||
        snap.status == IxDownloadStatus.queued;
    _snapshots[id] = snap.copyWith(
      received: received,
      total: total,
      bytesPerSecond: speed,
      status: statusLive ? IxDownloadStatus.running : snap.status,
    );
    _touchTasksCache();
    _notifyThrottled();
  }

  /// 安全通知：`dispose()` 之后到达的回调（分片任务是 fire-and-forget、
  /// 后端的流事件也可能已在途）一律**静默丢弃** —— 绝不触碰已回收的
  /// `ChangeNotifier`（debug 下会直接断言失败）。

  void _safeNotify() {
    if (_disposed) {
      return;
    }
    notifyListeners();
  }

  void _notifyThrottled() {
    if (_disposed) {
      return;
    }
    final DateTime now = DateTime.now();
    if (now.difference(_lastNotify).inMilliseconds < 200) {
      return;
    }
    _lastNotify = now;
    _safeNotify();
  }

  /// 完成后回填真实文件大小。
  ///
  /// 库对小文件可能一次进度事件都不发 → 界面会一直显示 "0 B"（截图实证）。
  /// Web：后端返回 `null`（拿不到），保持未知——**不编造**。
}
