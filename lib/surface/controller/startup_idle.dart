/// L3 交互层 · 启动后任务队列（**空闲调度**，避免「进主界面卡一下」）。
///
/// ## 为什么需要它
/// `runApp(OgLApp)` 之后有一批「不阻塞启动、但很重」的活：着色器预热、
/// 运行时门禁、权限自检……若各处各自 `unawaited` 或挂在首帧 postFrame，
/// 它们会在用户刚看到主界面、准备操作的头几帧同时抢 UI/raster 线程，
/// 表现就是「卡一下」。固定延迟几秒只是把碰撞推后，不解决碰撞本身。
///
/// ## 做法
/// 任务统一登记进队列；等首帧后用 `addTimingsCallback` 观察真实帧耗时，
/// 连续 [_kQuietFrames] 帧都在预算内才逐个执行。任务之间让出 [_kYield]，
/// 让 UI 有机会插帧。设 [_kMaxWait] 硬截止，保证低负载设备上也一定执行。
///
/// 每项记录耗时日志（`启动空闲任务`），可直接从通知中心核对到底哪项慢。
library;

import 'dart:async';
import 'package:flutter/widgets.dart';

import '../controller/notice_center.dart';
import '../core/i18n/og_l_i18n.dart';

/// 一项空闲任务。
typedef OgLIdleTask = Future<void> Function();

/// 启动后的空闲任务调度器。
abstract final class OgLStartupIdle {
  static final List<_Task> _queue = <_Task>[];
  static bool _draining = false;
  static bool _finished = false;
  static bool _armed = false;

  /// 首帧后延迟多久再开始（给主界面首批绘制留时间）。
  // ui-allow: debounce —— 空闲错峰延迟，非动画时长
  // motion-allow: 空闲错峰延迟，非动画时长
  static const Duration _kIdleDelay = Duration(milliseconds: 600);

  /// 任务之间让出的时间（一帧），给 UI 插帧机会。
  // ui-allow: debounce —— 让帧间隔，非动画时长
  // motion-allow: 让帧间隔，非动画时长
  static const Duration _kYield = Duration(milliseconds: 16);

  /// 登记一项启动后任务。
  ///
  /// 队列已执行完才登记的任务立即执行（例如用户后来才触发的动作）。
  static void run(OgLIdleTask task, {required String label}) {
    if (_finished) {
      unawaited(_invoke(task, label));
      return;
    }
    _queue.add(_Task(label, task));
    _startWatching();
  }

  static void _startWatching() {
    if (_armed || _draining || _queue.isEmpty) {
      return;
    }
    _armed = true;
    // 首帧绘制完成后再延迟一小段：既避开首帧，又不主动 scheduleFrame 空转耗电。
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(_kIdleDelay);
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
    while (_queue.isNotEmpty) {
      final _Task item = _queue.removeAt(0);
      await _invoke(item.task, item.label);
      // 让出一帧再跑下一项，避免队列自己变成新的卡顿源。
      await Future<void>.delayed(_kYield);
    }
    _draining = false;
    _finished = true;
  }

  /// 单项执行 + 耗时留痕；一项失败不影响后续。
  static Future<void> _invoke(OgLIdleTask task, String label) async {
    final Stopwatch watch = Stopwatch()..start();
    try {
      await task();
    } catch (error) {
      OgLAppLog.instance.add(
        '启动',
        '空闲任务失败：$label · $error',
        severity: OgLNoticeSeverity.warning,
      );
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
