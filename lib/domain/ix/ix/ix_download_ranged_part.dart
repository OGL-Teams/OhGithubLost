/// L2 中枢级 · 下载管理 `ranged` 段（`ix_download.dart` 的 part）。
///
/// v28.8：按方法边界机械切出；以 extension on `IxDownloadManager` 访问私有成员（不含 setState/override/protected）。
part of '../ix_download.dart';

extension on IxDownloadManager {
  Future<void> _runRanged({
    required String id,
    required int connections,
  }) async {
    final IxDownloadTask? snap = _snapshots[id];
    final IxDownloadSpec? spec = _specs[id];
    if (snap == null || spec == null) return;
    // ★ 单飞守卫 + 回合制：resume/retry 双击或对 running 任务再 resume
    //   会创建第二个引擎 fetch，两个 fetch 并发写同一 targetPath。
    //   旧 token 先取消（暂停语义），并**把回合号 +1**——旧轮回调看到
    //   自己的回合号过期就全部静默退出，绝不再写状态（否则会把新一轮
    //   刚写的 running 打回 canceled，界面与实际背道而驰）。
    if (_rangeTokens.containsKey(id)) {
      _rangeTokens[id]?.cancel();
      _rangeTokens.remove(id);
    }
    // ★ 批2B #2：回合号取自全局单调源，不复用（_roundOf 被 remove 清掉后
    //   旧回合的号也不会再发出去）。
    final int myRound = ++_roundSeq;
    _roundOf[id] = myRound;
    // ★ 审计 b4a #1：记下上一回合的 fetch Future（下面在起本轮 fetch 前 await 它）。
    final Future<void>? previousFetch = _roundFetches[id];
    final DownloadEngine engine = _engine!;
    final List<String> candidates = _urlCandidates[id] ?? <String>[spec.url];
    final DownloadCancelToken token = engine.newCancelToken();
    _rangeTokens[id] = token;

    // 按优先级逐个探测：命中第一个"可并发分片"的地址就停（**静默降级**）。
    Uri? uri;
    DownloadProbe probe = const DownloadProbe(supportsRange: false);
    String? reachable;
    for (final String candidate in candidates) {
      final Uri parsed = Uri.parse(candidate);
      DownloadProbe current;
      try {
        current = await engine.probe(
          parsed,
          headers: spec.headers.isEmpty ? null : spec.headers,
        );
      } catch (error) {
        // 该通道不可用 → 静默试下一个（不打扰用户；**留 debug 痕**，
        // 否则排查「为什么没走加速」时没有任何线索）。
        _diagnostics?.debug(
          'DL',
          '候选地址不可用，已跳过：$candidate（$error）',
          code: 'OGL-DL-202-D',
          data: <String, Object?>{'taskId': id},
        );
        continue;
      }
      // ★ 审计 b4b #3（v28.14）：`reachable` 此前只看「探测没抛异常」，
      //   于是 403/404 的失效签名地址也会被选中，回退单连接时用的正是那个
      //   403 地址（下载必败）。只有 2xx 的探测结果才算可达。
      final int? status = current.statusCode;
      final bool ok = status == null || (status >= 200 && status < 300);
      if (ok) {
        reachable ??= candidate;
      }
      if (current.supportsRange &&
          current.total != null &&
          current.total! > 0) {
        uri = parsed;
        probe = current;
        break;
      }
    }

    // ★ 探测是 async 的（最长 15s）：
    //   1) 这期间被新一轮 resume/retry 接管（_roundOf 已变）→ **直接退出**，
    //      绝不能用过期 token 再起一个 fetch 并发写同一 targetPath，也不能
    //      把新回合刚写的 running 进度清零；
    //   2) 任务已被移除 → 退出（否则 `_snapshots[id] = ...` 会把条目写回"复活"）。
    if (_roundOf[id] != myRound) {
      return;
    }
    if (!_snapshots.containsKey(id)) {
      // 只摘自己的 token：新回合可能已把 _rangeTokens[id] 换成新 token，
      // 旧回合删它会令 pause/cancel 变成空操作。
      _rangeTokens.remove(id);
      return;
    }

    // ★ 审计 b4a #1：写同一 targetPath 之前，先等**上一回合的 fetch 彻底退出**。
    //   取消现在会立刻 abort 在途连接（`OgLCancelListenerToken`），等待通常只有
    //   几十毫秒；不等待就会出现两个 fetch 并发写同一个目标文件。
    if (previousFetch != null) {
      try {
        await previousFetch;
      } catch (_) {
        // 旧回合的失败与新回合无关。
      }
      // 等待期间用户可能又点了暂停 / 取消，或第三个回合接管：重新过一遍闸门。
      if (_roundOf[id] != myRound) {
        return;
      }
      if (!_snapshots.containsKey(id)) {
        _rangeTokens.remove(id);
        return;
      }
    }

    // A-1：探测（15s 超时窗口）期间用户可能点了取消 / 暂停——
    //   快照状态已变，这里必须中止，绝不能把"已取消"覆盖回 running
    //   （回退单连接同样要受此闸门约束）。
    final IxDownloadTask beforeRun = _snapshots[id] ?? snap;
    if (beforeRun.status != IxDownloadStatus.queued &&
        beforeRun.status != IxDownloadStatus.running) {
      _diagnostics?.debug(
        'DL',
        '分片启动中止（探测期间状态已变更）：${beforeRun.status.name}',
        code: 'OGL-DL-206-D',
        data: <String, Object?>{'taskId': id},
      );
      if (_roundOf[id] == myRound) {
        _rangeTokens.remove(id);
      }
      return;
    }

    if (uri == null) {
      // 没有一个地址可并发分片：回退单连接（优先用最后一个可达地址）。
      // ★ 审计 b4b #3：没有任何 2xx 可达地址时不再硬选 `candidates.first`
      //   （那个地址探测已经 403/404 了）——直接用首选地址按失败告诉用户，
      //   避免「回退到必败地址 → 一个含糊的下载失败」。
      await _fallbackToSingle(
        id,
        spec,
        url: reachable ?? candidates.first,
        reason: '无可分片通道（探测结果 $probe）',
        code: 'OGL-DL-201',
        round: myRound,
      );
      return;
    }

    _snapshots[id] = beforeRun.copyWith(
      status: IxDownloadStatus.running,
      // ★ 分片引擎**每次都是从 0 重新拉**（暂停 / 失败后临时分片已被清掉），
      //   所以这里必须把已收字节一起归零：留着上一轮的数字，界面会在
      //   "重新下载"的头几秒里显示一个根本不属于本次下载的假进度。
      received: 0,
      total: probe.total!,
      error: null,
    );
    _touchTasksCache();
    _safeNotify();

    try {
      final Future<void> fetchFuture = engine.fetch(
        DownloadRequest(
          url: uri,
          targetPath: snap.savePath,
          total: probe.total!,
          headers: spec.headers,
          connections: connections,
          // ★ 审计 b4a #1：把回合号交给引擎，临时分片按回合隔离
          //   （`<目标>.part<round>_<i>`），旧回合的清理不会再删新回合的分片。
          round: myRound,
        ),
        cancel: token,
        onProgress: (int received, int total) =>
            _applyRangeProgress(id, received, total, round: myRound),
      );
      // 下一回合要等这次 fetch 彻底退出（见 _runRanged 开头）。
      _roundFetches[id] = fetchFuture;
      try {
        await fetchFuture;
      } finally {
        if (identical(_roundFetches[id], fetchFuture)) {
          _roundFetches.remove(id);
        }
      }
      // ★ 审计 b4a #2：收尾（完整性校验 / SHA-256）有窗口，期间用户点了
      //   取消或暂停——绝不能再宣告 completed（否则"取消"的成品仍会导出到
      //   SAF 并弹"下载完成"通知）。
      if (token.isCancelled) {
        throw const DownloadCanceled();
      }
      _applyRangeProgress(id, probe.total!, probe.total!, round: myRound);
      // 先校验完整性再宣告完成（校验不过则判失败，且不导出到 SAF）。
      await _finishTask(id);
    } on DownloadCanceled {
      // 回合校验（A-2）：这枚 token 已被新一轮接管（resume/retry），
      // 旧轮的一切回调必须静默退出——绝不能用旧轮的取消覆盖新轮的 running。
      if (_roundOf[id] != myRound) {
        return;
      }
      // ★ 审计 b4a #2：只有**确实被取消**（pause/cancel 调过 token.cancel()）
      //   才改写状态。收尾（完整性校验）窗口里 pause/cancel 已经把状态写成
      //   paused/canceled 并递增了尝试号；此时若不分青红皂白再 `_applyStatus`，
      //   就会在"已完成"等非法迁移上触发 OGL-DL-411 噪音。
      if (!token.isCancelled) {
        return;
      }
      _applyStatus(
        id,
        _pausedIds.contains(id)
            ? IxDownloadStatus.paused
            : IxDownloadStatus.canceled,
      );
    } on DownloadUnsupported catch (error) {
      // ★ 引擎说"我不行"（**文件太小**开不出第二片 / 服务端不支持 Range）
      //   —— 这**不是下载失败**。契约（`download_engine.dart`）写得很清楚：
      //   「目标不支持（或暂时无法）分片下载：调用方应回退到普通单连接下载」。
      //   旧实现把它当失败上报：于是「多线程下载」一开，**所有小于 1 MB 的
      //   文件必然"下载失败"**（文件与网络其实都没问题）。
      //   回合校验（A-2 同款）：旧轮回退不能劫持新一轮。
      if (_roundOf[id] != myRound) {
        return;
      }
      await _fallbackToSingle(
        id,
        spec,
        url: uri.toString(),
        reason: '分片不可用（${error.reason}）',
        code: 'OGL-DL-203',
        round: myRound,
      );
    } catch (error) {
      // 回合校验（A-2 同款）：旧一轮 fetch 的迟到失败绝不能把新一轮
      // 刚写入的 running 覆盖成 failed（违反"过期回调必须丢弃"）。
      if (_roundOf[id] != myRound) {
        return;
      }
      // 服务端**忽略 Range**（回 200 而不是 206）：同属"不支持分片"，
      // 一样回退单连接，而不是把用户这次下载判死。
      if (error is DownloadHttpException && error.statusCode == 200) {
        await _fallbackToSingle(
          id,
          spec,
          url: uri.toString(),
          reason: '服务端忽略 Range（HTTP 200 而非 206）',
          code: 'OGL-DL-204',
          round: myRound,
        );
      } else {
        // 分片失败**不静默**：记事件码并置失败（可重试）。
        _diagnostics?.error(
          'DL',
          '多连接下载失败：$uri（$error）',
          code: 'OGL-DL-202',
          data: <String, Object?>{'connections': connections},
        );
        final IxDownloadTask? current = _snapshots[id];
        if (current != null) {
          _snapshots[id] = current.copyWith(
            status: IxDownloadStatus.failed,
            error: IxDownloadError(
              _kindOfFailure(error),
              '$error',
              code: 'OGL-DL-202',
            ),
          );
          _touchTasksCache();
          _safeNotify();
          notifications?.push(
            level: IxNotificationLevel.warning,
            title: '下载失败',
            message: '${_fileNameOf(current)}：$error',
            titleKey: 'downloadFailed',
            code: 'OGL-DL-202',
            source: 'download',
            subject: id,
          );
        }
      }
    } finally {
      // ★ 只有当代回合有权清理：被取代的旧回合在 await 后 return 时也会走
      //   finally，若无条件 remove 会把**新回合**的取消令牌删掉 → 之后
      //   pause/cancel 变成 no-op（引擎继续写盘，界面显示已取消）。
      if (_roundOf[id] == myRound && identical(_rangeTokens[id], token)) {
        _rangeTokens.remove(id);
        _pausedIds.remove(id);
        // ★ 审计 b4c #6：成功收口的任务不再留着 `_rangeConnections` 条目——
        //   否则 `connectionsOf()` 对已完成任务仍报「N 线程」，`resume()`
        //   也会把陈旧表项当成"本来是分片任务"。
        if (_snapshots[id]?.status == IxDownloadStatus.completed) {
          _rangeConnections.remove(id);
        }
      }
    }
  }

  /// 回退到**库的单连接任务**（同一 taskId，页面无感：状态回到"排队中"，
  /// 随后由库的更新事件继续推进）。
  ///
  /// ## 为什么必须回退，而不是判失败
  /// 见 [DownloadUnsupported] 的契约语义：分片引擎在"文件太小 / 服务端不支持
  /// Range"时会明确说"我不行"，这**不是**下载失败。回退用的是同一条
  /// taskId，因此进度、暂停、重试、完整性校验都照旧。
  ///
  /// ## 自己的失败也要兜住
  /// 本方法是 `_runRanged` 的收尾，而 `_runRanged` 是 fire-and-forget
  /// （`unawaited(_runRanged(...))`）——这里若抛出，会变成无人处理的异步错误。

  Future<void> _fallbackToSingle(
    String id,
    IxDownloadSpec spec, {
    required String url,
    required String reason,
    required String code,
    required int round,
  }) async {
    // ★ C-08：旧回合的 fallback 不得覆盖新回合的 savePath，
    //   也不得为一个已经重启的任务重复入队。
    if (_disposed || _roundOf[id] != round || _snapshots[id] == null) {
      return;
    }
    // 从分片路径上摘下来：此后 pause / resume / retry 都走库的那条路。
    _rangeTokens.remove(id);
    _rangeConnections.remove(id);
    try {
      final IxDownloadSpec fallback = spec.copyWith(url: url);
      // ★ 审计 b4b #4（v28.14）：回退时此前只改局部 fallback，没有回写
      //   `_specs[id]` —— 之后 retry()/resume() 仍用旧的（不可分片/403 的）
      //   首选地址，重试永远走同一条死路。这里回写，并清掉旧候选表。
      _specs[id] = fallback;
      _urlCandidates.remove(id);
      final String path = await _backend.pathFor(fallback);
      // ★ await 之后回合可能已被取代（用户重试 / 再次入队）：
      //   旧回合的回退不得覆盖新回合的 savePath，也不得重复入队。
      if (_disposed || _roundOf[id] != round || _snapshots[id] == null) {
        return;
      }
      final IxDownloadTask? current = _snapshots[id];
      if (current == null) {
        // 任务已被移除：绝不写回（否则会把移除过的任务"复活"）。
        return;
      }
      if (current.status != IxDownloadStatus.queued &&
          current.status != IxDownloadStatus.running) {
        // 等待 pathFor 期间被暂停/取消：不再重新入队。
        return;
      }
      _diagnostics?.info(
        'DL',
        '${spec.fileName}：$reason，已回退单连接下载',
        code: code,
        data: <String, Object?>{'taskId': id, 'url': url},
      );
      _snapshots[id] = current.copyWith(
        savePath: path,
        status: IxDownloadStatus.queued,
        // 单连接重来时进度从 0 起算：留着上一次分片的数字会显示成
        // "已经下了一半"的假进度（实际库那边才刚开始）。
        received: 0,
        total: 0,
        bytesPerSecond: 0,
      );
      _touchTasksCache();
      _safeNotify();
      await _backend.enqueue(fallback);
      _libRound[id] = _backend.roundOf(id);
    } catch (error) {
      // ★ 审计 b4c #5：`await _backend.enqueue(fallback)` 失败后同样要过回合闸门——
      //   同函数上面两处都复检了，只有这里漏：用户"暂停/重试"接管后，
      //   旧轮的迟到异常会把新回合打成 failed（假失败）。
      if (_disposed || _roundOf[id] != round) {
        return;
      }
      _diagnostics?.error(
        'DL',
        '回退单连接失败：${spec.fileName}（$error）',
        code: 'OGL-DL-205',
        data: <String, Object?>{'taskId': id, 'url': url},
      );
      final IxDownloadTask? current = _snapshots[id];
      if (current != null) {
        _snapshots[id] = current.copyWith(
          status: IxDownloadStatus.failed,
          error: IxDownloadError(
            _kindOfFailure(error),
            '$error',
            code: 'OGL-DL-205',
          ),
        );
        _touchTasksCache();
        _safeNotify();
      }
    }
  }

  /// 分片进度 → 快照（含速率估算；节流通知与库路径一致）。

  void _applyRangeProgress(
    String id,
    int received,
    int total, {
    required int round,
  }) {
    // ★ B4-A-03：进度回调同样受回合制守卫——此前只有四条终态分支校验，
    //   旧轮回调可把新一轮 paused/canceled 打回 running（原则 22）。
    if (_roundOf[id] != round) {
      return;
    }
    final IxDownloadTask? snap = _snapshots[id];
    if (snap == null) {
      return;
    }
    final DateTime now = DateTime.now();
    final ({DateTime at, int received})? last = _lastSample[id];
    double speed = snap.bytesPerSecond;
    if (last != null) {
      final int ms = now.difference(last.at).inMilliseconds;
      // ★ C-09：新回合 received 从 0 重来，旧采样值是上一轮的较大值，
      //   直接相减会得到**负速率**并让进度回跳。先按回合对齐采样基准。
      final int previous = last.received <= received ? last.received : 0;
      if (ms >= 400) {
        speed = (received - previous) * 1000 / ms;
        if (speed < 0) {
          speed = 0; // 数据无价：速率不许为负
        }
        _lastSample[id] = (at: now, received: received);
      }
    } else {
      _lastSample[id] = (at: now, received: received);
    }
    // ★ 1批C P1-3：进度事件不得把 paused/canceled 写回 running。
    _snapshots[id] = snap.copyWith(
      status: snap.status == IxDownloadStatus.queued ||
              snap.status == IxDownloadStatus.running
          ? IxDownloadStatus.running
          : snap.status,
      received: received,
      total: total,
      bytesPerSecond: speed,
    );
    _touchTasksCache();
    _notifyThrottled();
  }

  /// 平台不支持的操作用户点了怎么办：**如实留痕，不改状态**。
  ///
  /// 典型场景：Web 上点了"暂停"——浏览器正在下载的字节不受页面控制。
  /// 这里绝不做"看起来暂停了"的假动作（那才是真正的欺骗）。

  void _rejectUnsupported(String id, String operation) {
    _diagnostics?.warn(
      'DL',
      '${_snapshots[id]?.fileName ?? id}：Web 平台不支持$operation',
      code: 'OGL-DL-501',
      data: <String, Object?>{'taskId': id},
    );
  }

  /// 暂停。
}
