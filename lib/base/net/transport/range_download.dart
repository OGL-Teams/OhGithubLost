/// L1 硬件层 · **多连接分片（HTTP Range）下载**（实现启动层契约 [DownloadEngine]）。
///
/// ## 为什么需要它
/// `background_downloader` 是单连接下载：大文件（Release 附件动辄几十 MB）只能
/// 吃一条 TCP 的带宽，用户实测"再快的网也跑不满"。本文件用 `Range` 请求把文件
/// 切成若干片、**并发拉取**，最后顺序合并成目标文件。
///
/// ## 为什么每片写独立临时文件（而不是共用一个 `RandomAccessFile`）
/// 项目早期正是"多 worker 共用一个文件句柄并发定位写入"，导致偶发**错位写坏**。
/// 这里改为每片各写 `<目标>.partN`（带回合号：`<目标>.part<round>_<i>`，
/// 见 [DownloadRequest.round] —— 上一回合的临时文件与新回合互不覆盖），
/// 全部成功后再顺序合并：
/// - 没有共享可写状态 → 不存在错位竞争；
/// - 任一分片失败/取消 → 删掉所有分片，**不留半成品**（不会把坏文件当成功）。
///
/// ## 与库的分工
/// 本文件是**增补引擎**：不支持 Range（或探测失败）时抛 [DownloadUnsupported]，
/// 由中枢层回退到库任务，绝不硬撑。
///
/// ## 平台分层
/// 本文件只保留**跨平台**的纯逻辑（区间 / 分片规划 / 取消令牌），
/// [OgLRangeDownloader] 由实现文件 `range_download_io.dart` 导出
/// （`dart:io` 的 `HttpClient` + 文件分片落盘：真实并发分片实现）。
library;

import 'package:flutter/foundation.dart';

import '../../../kernel/contract/download_engine.dart';

export 'range_download_io.dart' show OgLRangeDownloader;

/// 一个字节区间（**闭区间**：`start..end` 含两端）。
@immutable
class OgLByteRange {
  /// 创建区间。
  const OgLByteRange(this.start, this.end);

  /// 起始偏移（含）。
  final int start;

  /// 结束偏移（含）。
  final int end;

  /// 区间长度。
  int get length => end - start + 1;

  @override
  String toString() => '$start-$end';
}

/// 分片规划（**纯函数**，可单测）。
abstract final class OgLChunkPlan {
  /// 把 [total] 字节切成至多 [connections] 片。
  ///
  /// 规则：
  /// - 每片不小于 [minChunkBytes]（小文件不为它开一堆连接）；
  /// - 分片数 = `min(connections, floor(total / minChunkBytes))`（至少 1）；
  /// - 余数补给**最后一片**，保证并集正好覆盖 `0..total-1`（不重不漏）。
  ///
  /// ★ B1-A-14：此前用 `ceil`，非整除时 `total ~/ count` 会小于
  ///   [minChunkBytes]（如 2MB+1 切成 3 片各 699051B），与"每片 ≥1MB"
  ///   的约定相悖。改用 `floor`，前 `count-1` 片严格为 `base` 字节
  ///   （`base >= minChunk` 恒成立），最后一片承接余数。
  static List<OgLByteRange> of({
    required int total,
    required int connections,
    int minChunkBytes = 1 << 20,
  }) {
    if (total <= 0) {
      return const <OgLByteRange>[];
    }
    final int maxConnections = connections < 1 ? 1 : connections;
    final int minChunk = minChunkBytes < 1 ? 1 : minChunkBytes;
    final int byMin = total ~/ minChunk;
    final int count =
        maxConnections < byMin ? maxConnections : (byMin < 1 ? 1 : byMin);
    final int base = total ~/ count;
    final List<OgLByteRange> out = <OgLByteRange>[];
    int start = 0;
    for (int i = 0; i < count; i++) {
      final int end = i == count - 1 ? total - 1 : start + base - 1;
      out.add(OgLByteRange(start, end));
      start = end + 1;
    }
    return out;
  }
}

/// 取消令牌（实现契约；暂停 / 取消都走它）。
///
/// 纯内存标志位，**不含平台代码**，因此两个平台的实现都可以直接复用。
///
/// ★ 审计 b4a #1：只有标志位时，`cancel()` 不会打断**在途 I/O** ——
///   引擎要等下一个 chunk（最长 `_kIdleTimeout`=20s）或等响应头（最长 30s）
///   才看得到取消。管理器却在取消后**立刻**起新一回合写同一个目标文件。
///   因此这里额外提供 [OgLCancelListenerToken]：取消时同步回调，让实现
///   立刻 `abort()` 在途请求 / 取消响应流订阅。
class OgLRangeCancelToken implements OgLCancelListenerToken {
  bool _canceled = false;
  final Set<void Function()> _listeners = <void Function()>{};

  @override
  bool get isCancelled => _canceled;

  @override
  void cancel() {
    if (_canceled) {
      return;
    }
    _canceled = true;
    // 先快照再回调：回调里可能注销自己（`unlisten`），不能在迭代中改集合。
    final List<void Function()> listeners = _listeners.toList();
    _listeners.clear();
    for (final void Function() listener in listeners) {
      try {
        listener();
      } catch (_) {
        // 取消回调自身异常不得阻断其它回调（取消必须尽力而为）。
      }
    }
  }

  @override
  void Function() addCancelListener(void Function() action) {
    if (_canceled) {
      // 已取消：立即执行（调用方据此在注册那一刻就退出，不会挂住）。
      action();
      return () {};
    }
    _listeners.add(action);
    return () => _listeners.remove(action);
  }
}

/// **可中断**的取消令牌（[DownloadCancelToken] 的可选增强）。
///
/// 实现方（引擎）在关键在途点注册回调；令牌 `cancel()` 时同步执行，
/// 用来 `abort()` HTTP 请求、取消流订阅，把"取消"从"置位"变成"打断"。
abstract interface class OgLCancelListenerToken implements DownloadCancelToken {
  /// 注册「取消时立刻执行」的回调，返回注销函数（幂等）。
  ///
  /// 若令牌**已经**取消，[action] 会被立即同步执行一次。
  void Function() addCancelListener(void Function() action);
}
