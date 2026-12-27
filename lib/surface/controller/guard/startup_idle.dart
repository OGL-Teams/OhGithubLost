/// L3 交互层 · 启动后任务队列（**空闲错峰**，避免「进主界面卡一下」）。
///
/// ## 为什么需要它
/// `runApp(OgLApp)` 之后有一批「不阻塞启动、但很重」的活：着色器预热、
/// 运行时门禁、权限自检……若各处各自 `unawaited` 或挂在首帧 postFrame，
/// 它们会在用户刚看到主界面、准备操作的头几帧同时抢 UI/raster 线程，
/// 表现就是「卡一下」。固定延迟只是把碰撞推后，但至少把它们错开了。
///
/// ## 做法（与实现一致，勿写成「帧耗时探针」——那是设计稿，未实现）
/// 任务统一登记进队列；等首帧绘制完成后延迟 [_kIdleDelay] 再**串行**执行，
/// 任务之间让出 [_kYield] 给 UI 插帧。单项超过 [_kTaskTimeout] 即放弃该项并
/// 记告警（一项卡死不会永久锁死队列）。fail-closed 时由 [abort] 清空剩余任务。
///
/// 每项记录耗时日志（`空闲任务完成 / 失败`），可直接从通知中心核对到底哪项慢。
library;

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../notice_center.dart';

/// 一项空闲任务。
typedef OgLIdleTask = Future<void> Function();

/// 启动后的空闲任务调度器。
abstract final class OgLStartupIdle {
  static final List<_Task> _queue = <_Task>[];
  static bool _draining = false;
  static bool _finished = false;
  static bool _armed = false;
  static bool _aborted = false;

  /// 首帧后延迟多久再开始（给主界面首批绘制留时间）。
  // ui-allow: debounce —— 空闲错峰延迟，非动画时长
  // motion-allow: 空闲错峰延迟，非动画时长
  static const Duration _kIdleDelay = Duration(milliseconds: 600);

  /// 任务之间让出的时间（约一帧），给 UI 插帧机会。
  // ui-allow: debounce —— 让帧间隔，非动画时长
  // motion-allow: 让帧间隔，非动画时长
  static const Duration _kYield = Duration(milliseconds: 16);

  /// 单项任务超时：超时即放弃该项（记告警）并继续下一项。
  // ui-allow: debounce —— 任务超时上限，非动画时长
  // motion-allow: 任务超时上限，非动画时长
  static const Duration _kTaskTimeout = Duration(seconds: 120);

  /// 登记一项启动后任务。
  ///
  /// 队列已执行完才登记的任务立即执行（例如用户后来才触发的动作）。
  static void run(OgLIdleTask task, {required String label}) {
    if (_aborted) {
      return;
    }
    if (_finished) {
      unawaited(_invoke(task, label));
      return;
    }
    _queue.add(_Task(label, task));
    _startWatching();
  }

  /// 放弃尚未执行的任务（fail-closed 时由组合根调用）并屏蔽后续登记。
  static void abort() {
    _aborted = true;
    _queue.clear();
  }

  static void _startWatching() {
    if (_armed || _draining || _queue.isEmpty) {
      return;
    }
    _armed = true;
    // 首帧绘制完成后再延迟一小段：既避开首帧，又不主动 scheduleFrame 空转耗电。
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(_kIdleDelay);
      // ★ 审计 b4a #8①：`_armed` 此前只置 true、从不复位——若回调被错过
      //   或延迟窗内队列被清空，后续 run() 永远无法重新调度，队列永久停摆。
      _armed = false;
      if (_aborted || _queue.isEmpty || _draining || _finished) {
        return;
      }
      OgLAppLog.instance.add(
        '启动',
        '空闲任务开始（${_queue.length} 项）',
        severity: OgLNoticeSeverity.info,
      );
      unawaited(_drain());
    });
  }

  static Future<void> _drain() async {
    if (_draining) {
      return;
    }
    _draining = true;
    try {
      while (!_aborted && _queue.isNotEmpty) {
        final _Task item = _queue.removeAt(0);
        bool timedOut = false;
        try {
          await _invoke(item.task, item.label).timeout(
            _kTaskTimeout,
            onTimeout: () {
              timedOut = true;
              OgLAppLog.instance.add(
                '启动',
                '空闲任务超时：${item.label} · ${_kTaskTimeout.inSeconds}s'
                    '（已放弃等待，原任务仍在后台运行，队列停止串行以保证不并发）',
                severity: OgLNoticeSeverity.warning,
              );
            },
          );
        } on Object catch (error) {
          // _invoke 自己已经捕获；这里只兜 timeout/意外，避免锁死队列。
          OgLAppLog.instance.add(
            '启动',
            '空闲任务异常：${item.label} · $error',
            severity: OgLNoticeSeverity.warning,
          );
        }
        // ★ 审计 b4a #8②：`.timeout` 只放弃等待，原任务仍在后台跑。
        //   若继续下一项就打破了"串行"承诺，可能与失控任务并发写共享状态
        //   （PlatformCapabilityRegistry / ModHost）。留痕并停止后续排队任务。
        if (timedOut && !_aborted) {
          abort();
          break;
        }
        // 让出约一帧再跑下一项，避免队列自己变成新的卡顿源。
        await Future<void>.delayed(_kYield);
      }
    } finally {
      _draining = false;
      _finished = true;
    }
  }

  /// 单项执行 + 耗时留痕；一项失败不影响后续。
  static Future<void> _invoke(OgLIdleTask task, String label) async {
    final Stopwatch watch = Stopwatch()..start();
    try {
      await task();
    } catch (error, stack) {
      OgLAppLog.instance.add(
        '启动',
        '空闲任务失败：$label · $error\n$stack',
        severity: OgLNoticeSeverity.warning,
      );
      return; // 失败不再记「完成」（此前会同时出现矛盾的两条）
    }
    // i18n-allow: 诊断标签（任务名来自代码常量，非界面文案）
    OgLAppLog.instance.add(
      '启动',
      '空闲任务完成：$label · ${watch.elapsedMilliseconds}ms',
      severity: OgLNoticeSeverity.info,
    );
  }
}

/// 队列项。
class _Task {
  const _Task(this.label, this.task);

  final String label;
  final OgLIdleTask task;
}
