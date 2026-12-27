/// L2 中枢级 · 下载管理 `finish` 段（`ix_download.dart` 的 part）。
///
/// v28.8：按方法边界机械切出；以 extension on `IxDownloadManager` 访问私有成员（不含 setState/override/protected）。
part of '../ix_download.dart';

extension on IxDownloadManager {
  Future<_IntegrityOutcome> _verifyIntegrity(String id) =>
      _verifyIntegrityImpl(this, id);

  /// 下载真正结束的收尾：**先校验，再宣告完成**。
  ///
  /// 顺序很重要：校验不通过时必须**跳过 SAF 导出**，否则被替换的文件会落到
  /// 用户可见的目录里。

  Future<void> _finishTask(String id) async {
    // ★ 顶层兜底：本方法是 fire-and-forget（`unawaited(_finishTask(id))`），
    //   完整性校验分支里的 `_backend.deleteFile` 抛错时**无人处理**——
    //   表现为「下载完成了但状态卡在下载中」。这里兜住并如实置失败。
    final int myAttempt = _bumpAttempt(id);
    try {
      await _finishTaskInner(id, myAttempt);
    } catch (error) {
      // ★ 审计 b4c #4：顶层 catch 此前既不比对 attempt 也不比对 savePath，
      //   旧轮收尾抛异常会把新一轮（retry 后）的任务误标成 failed。
      if (_staleAttempt(id, myAttempt)) {
        return;
      }
      _diagnostics?.error(
        'DL',
        '下载收尾异常：${_snapshots[id]?.fileName ?? id}（$error）',
        code: 'OGL-DL-407',
        data: <String, Object?>{'taskId': id},
      );
      final IxDownloadTask? snap = _snapshots[id];
      if (snap != null) {
        _snapshots[id] = snap.copyWith(
          status: IxDownloadStatus.failed,
          error: IxDownloadError(IxDownloadErrorKind.unknown, '$error'),
        );
        _touchTasksCache();
        _safeNotify();
      }
    }
  }

  int _bumpAttempt(String id) => _attempt[id] = (_attempt[id] ?? 0) + 1;

  Future<void> _finishTaskInner(String id, int myAttempt) async {
    final String key = '$id#$myAttempt';
    // ★ 幂等守卫（双保险）：
    //   ① 已完成 → 直接返回；
    //   ② 正在收尾 → 直接返回（**这个才是并发安全的**：校验要 await，
    //      两个入口会同时通过 status 检查，导致同一成品被重复校验/导出）。
    if (_snapshots[id]?.status == IxDownloadStatus.completed ||
        !_finishing.add(key)) {
      return;
    }
    try {
      await _finishTaskBody(id, myAttempt);
    } finally {
      _finishing.remove(key);
    }
  }

  bool _staleAttempt(String id, int attempt) =>
      (_attempt[id] ?? 0) != attempt || !_snapshots.containsKey(id);

  Future<void> _finishTaskBody(String id, int attempt) async {
    // ★ 1批C P1-2：记录本轮目标文件；校验期间若任务被移除并重新入队
    //   （同 id 新 savePath），旧轮不得改写新任务状态/删新文件。
    final String? pathAtStart = _snapshots[id]?.savePath;
    final _IntegrityOutcome outcome = await _verifyIntegrity(id);
    final IxDownloadTask? nowSnap = _snapshots[id];
    if (_staleAttempt(id, attempt) ||
        nowSnap == null ||
        nowSnap.savePath != pathAtStart) {
      return;
    }
    // ★ 审计 b4a #2：校验窗口（读文件 + SHA-256）里用户点了取消 / 暂停——
    //   pause / cancel 已把状态写成 paused / canceled（并递增尝试号）。
    //   这里必须放行退出：绝不能在收尾阶段把 canceled 覆盖成 completed，
    //   更不能把成品导出到用户可见的 SAF 目录并弹「下载完成」通知。
    //   只放行 running / queued（与分片引擎的状态闸门同口径）。
    if (nowSnap.status != IxDownloadStatus.running &&
        nowSnap.status != IxDownloadStatus.queued) {
      _diagnostics?.debug(
        'DL',
        '收尾校验期间状态已变更（${nowSnap.status.name}），放弃宣告完成',
        code: 'OGL-DL-414',
        data: <String, Object?>{'taskId': id},
      );
      return;
    }
    if (outcome == _IntegrityOutcome.unreadable) {
      // ★ 读不到成品（瞬时 IO / 权限延迟）：不删文件、不谎称「坏文件已删除」，
      //   如实告知「无法读取成品，未能校验」，保留 savePath 供手动重试。
      final IxDownloadTask? snap = _snapshots[id];
      if (snap != null) {
        _snapshots[id] = snap.copyWith(
          status: IxDownloadStatus.failed,
          error: const IxDownloadError(
            IxDownloadErrorKind.unknown,
            '无法读取已下载文件，未能完成校验（文件已保留，可稍后重试）',
            code: 'OGL-DL-408',
          ),
        );
        _touchTasksCache();
        _safeNotify();
        notifications?.push(
          level: IxNotificationLevel.warning,
          title: '下载校验未完成',
          message: '${_fileNameOf(snap)}：无法读取已下载文件，文件已保留',
          titleKey: 'downloadFailed',
          code: 'OGL-DL-408',
          source: 'download',
          subject: id,
        );
      }
      return;
    }
    if (outcome == _IntegrityOutcome.mismatch) {
      final IxDownloadTask? snap = _snapshots[id];
      if (snap != null) {
        // ★ C-14：校验不匹配的成品必须删，但删除**可能失败**（读不到文件 /
        //   权限 / Web 无本地成品）。旧文案无条件宣称「已删除」是误导——
        //   按实际结果分别表述，绝不谎称。
        bool deleted = false;
        try {
          await _backend.deleteFile(id, path: snap.savePath);
          deleted = true;
        } catch (_) {
          deleted = false;
        }
        // ★ 审计 b4c #3：await 之后必须复检回合——期间用户可能已 retry，
        //   此时旧轮的快照不能再写回覆盖新回合（连 received/total/error 都是旧的）。
        if (_staleAttempt(id, attempt)) {
          return;
        }
        final IxDownloadTask? current = _snapshots[id];
        if (current == null || current.savePath != snap.savePath) {
          return;
        }
        final String detail =
            deleted ? '完整性校验未通过，坏文件已删除，可重试' : '完整性校验未通过，坏文件未能删除，请先检查存储后重试';
        _snapshots[id] = current.copyWith(
          status: IxDownloadStatus.failed,
          error: IxDownloadError(
            IxDownloadErrorKind.integrity,
            // ★ 用已算好的人话（含"坏文件是否已删除"），不再用英文占位符
            //   'integrityMismatch'（下载页直接显示 errorText，用户会看到标识符）。
            detail,
            code: 'OGL-DL-403',
          ),
        );
        _touchTasksCache();
        _safeNotify();
        notifications?.push(
          level: IxNotificationLevel.danger,
          title: '下载失败',
          message: '${_fileNameOf(current)}：$detail',
          titleKey: 'downloadFailed',
          code: 'OGL-DL-403',
          source: 'download',
          subject: id,
        );
      }
      return;
    }
    // ★ 审计 b4a #2：真正改写状态前最后一道闸门（校验通过才到这，
    //   若期间已被取消/暂停则绝不导出 SAF、绝不弹完成通知）。
    if (_staleAttempt(id, attempt) ||
        nowSnap.status != IxDownloadStatus.running &&
            nowSnap.status != IxDownloadStatus.queued) {
      return;
    }
    _applyStatus(id, IxDownloadStatus.completed); // 内部会触发 SAF 导出。
    unawaited(_fillCompletedSize(id));
    final IxDownloadTask? done = _snapshots[id];
    if (done != null) {
      notifications?.push(
        level: IxNotificationLevel.info,
        title: '下载完成',
        message: _fileNameOf(done),
        titleKey: 'downloadDone',
        source: 'download',
        subject: id,
      );
    }
  }

  /// 成品文件名（通知用；从路径取末段，无法解析时退回任务名）。

  String _fileNameOf(IxDownloadTask task) {
    final List<String> parts = task.savePath.split('/');
    return parts.isEmpty ? task.fileName : parts.last;
  }

  /// 下载完成后，把成品**导出**到用户授权的 SAF 文件夹（存储②档）。
  ///
  /// - 只在 ② 档（`safDir`）生效；① 档直接写公共目录、③ 档无处可导；
  /// - **绝不抛出**：导出失败不影响"下载已完成"这个事实，只在日志留痕；
  /// - Web：`_exporter` 的实现（SAF）在该平台不适用，导出自然返回 `false`，
  ///   这里不做额外判断（能力判定属于导出实现自己的职责）。

  Future<void> _fillCompletedSize(String id) async {
    try {
      final IxDownloadTask? snap = _snapshots[id];
      if (snap == null) {
        return;
      }
      final String savePathAtStart = snap.savePath;
      final int attemptAtStart = _attempt[id] ?? 0;
      final int? size = await _backend.completedSize(id, path: savePathAtStart);
      final IxDownloadTask? fresh = _snapshots[id];
      if (size == null || fresh == null) {
        return;
      }
      // ★ 审计 b4b #7（v28.14）：await 期间任务可能被「重试」换了新回合
      //   （attempt 递增）或状态已不是 completed —— 旧文件的大小不能写进
      //   新回合的任务（否则新任务明明是 0 字节也显示「已完成 N 字节」）。
      if ((_attempt[id] ?? 0) != attemptAtStart ||
          fresh.status != IxDownloadStatus.completed ||
          fresh.savePath != savePathAtStart) {
        return;
      }
      _snapshots[id] = fresh.copyWith(received: size, total: size);
      _touchTasksCache();
      _safeNotify();
    } catch (error) {
      // 不允许静默：按事件码上报到通知中心。
      _diagnostics?.warn(
        'DOWNLOAD',
        '下载完成后无法读取文件大小',
        code: 'OGL-DL-101',
        data: <String, Object?>{'taskId': id, 'error': '$error'},
      );
    }
  }
}
