/// L3 展示层 · 着色器预热（首次启动编译，带进度）。
///
/// ## 为什么需要
/// Flutter 的 Skia/Impeller 在**第一次**绘制某种效果时才编译对应着色器，
/// 于是「首次进入某页 / 首次打开对话框」会出现明显卡顿帧。
///
/// ## 与旧实现的变化
/// 旧版在首帧后**异步、静默**地一次画完所有效果，用户看不到进度，也无法
/// 知道「还要等多久」。现在拆成多个阶段逐个执行并回调进度：
/// 首次启动时前台跑（首屏显示确定性进度条），**编译成功后**写入持久化标记；
/// 后续冷启动读取标记，直接跳过，实现「首启慢一次、之后都快」。
///
/// ## 约束
/// - **幂等**：每进程只跑一次（成功才算）；
/// - **有上限**：总时长受 [deadline] 约束，超时即放弃并放行启动 ——
///   否则一旦某段光栅化在驱动缺陷下挂住，应用会永远停在首屏；
/// - 任何失败只记日志，绝不影响功能；
/// - 画在离屏画布，用户不可见，不占像素预算；
/// - 静默档位（level == 0）跳过。
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../tokens/og_l_font.dart';
import '../tokens/og_l_radius.dart';

/// 着色器预热。
abstract final class OgLShaderWarmUp {
  static bool _ran = false;
  static bool _running = false;

  /// 外层调用方超时后标记「已放弃本轮」（审计 b4a #10）：
  /// 在途 `_run` 的每个阶段前检查，避免与启动失败页争抢栅格线程。
  static bool _abandoned = false;

  /// 是否已成功执行过（本进程）。**只有成功才为 true** ——
  /// 持久化标记必须据此写入，不能据「跑过」写。
  static bool get hasRun => _ran;

  /// 放弃当前预热（超时路径由组合根调用）。
  static void abandon() {
    _abandoned = true;
  }

  /// 完成回调（毫秒）。
  static void Function(int elapsedMs)? onDone;

  /// 失败回调。
  static void Function(Object error)? onFail;

  /// 执行进度（0..1）。首次启动时由首屏进度条监听。
  static final ValueNotifier<double> progress = ValueNotifier<double>(0);

  /// 阶段总数（用于进度换算）。
  static const int stageCount = 7;

  /// 整体上限：超过即放弃剩余阶段（用户可接受首次稍久，但不能无限）。
  // motion-allow: 启动等待上限，非动画时长，不参与动效档位缩放
  static const Duration deadline = Duration(seconds: 55);

  /// 持久化标记键：首次编译**成功后**写入，后续冷启动据此跳过。
  static const String doneKey = 'ogl.shader.warmed';

  /// 后续冷启动（已编译过）的兜底预热。
  ///
  /// ★ 与首启不同：这里**没有进度条**，所以不必逐阶段等帧上屏。
  ///   此前走首帧的 postFrameCallback + 每阶段 `await endOfFrame`，
  ///   等于连续多帧各做一次离屏光栅化，正好落在用户进主界面准备操作的
  ///   头几帧上 —— 就是那一下「卡卡的感觉」。
  ///
  ///   现在由组合根统一交给 `OgLStartupIdle` 在首帧后的空闲期调度，
  ///   这里只负责「合并跑完 7 个阶段」（无进度上报、无逐帧等待）。
  ///
  /// 返回一项可直接交给空闲队列执行的任务；已编译/静默档返回 null。
  static Future<void> Function()? scheduleTask({required int level}) {
    if (_ran || _running || level <= 0) {
      return null;
    }
    return () async {
      if (_ran || _running) {
        return;
      }
      await _run(reportProgress: false);
    };
  }

  /// 前台执行并等待完成（首次启动用）：逐阶段编译，更新 [progress]。
  ///
  /// 返回是否**成功**完成。调用方应据此决定是否写入持久化标记 ——
  /// 失败仍写标记会让用户永久失去首次编译的机会。
  static Future<bool> runBlocking({required int level}) async {
    if (_ran || _running || level <= 0) {
      return false;
    }
    return _run(reportProgress: true);
  }

  static Future<bool> _run({required bool reportProgress}) async {
    // ★ 互斥置位放在 _run 内部：此前只在 runBlocking 里置 _running，
    //   scheduleTask 合并跑的路径没有保护（两个并发任务会各跑一遍）。
    if (_ran || _running || _abandoned) {
      return false;
    }
    _running = true;
    final Stopwatch watch = Stopwatch()..start();
    // 失败重试时进度不能从旧值继续。
    if (reportProgress) {
      progress.value = 0;
    }
    bool ok = false;
    try {
      for (int i = 0; i < stageCount; i++) {
        // ★ 审计 b4a #10：外层超时已切到失败页 → 立刻停止后续光栅化，
        //   不再与失败页争抢栅格线程。
        if (_abandoned) {
          throw TimeoutException('着色器预热已被超时放弃', deadline);
        }
        // 用单调时钟（watch.elapsed）而非墙上时钟：系统时间被回拨时
        // DateTime 差值会变大，内层时限会失效。
        final Duration left = deadline - watch.elapsed;
        if (left <= Duration.zero) {
          throw TimeoutException('着色器预热超过总时限', deadline);
        }
        final Size size = const Size(256, 256);
        final ui.PictureRecorder recorder = ui.PictureRecorder();
        final Canvas canvas = Canvas(recorder);
        _paintStage(canvas, size, i);
        final ui.Picture picture = recorder.endRecording();
        // 真正光栅化才会触发该阶段对应的着色器编译。单段也受总体时限约束。
        try {
          // ★ 审计 b4b #5：`.timeout(left)` 超时后 `await` 的结果被丢弃，
          //   但迟到的 `ui.Image` 是原生句柄、不会自行回收。挂载迟到清理，
          //   正常路径则立即 dispose（幂等：用 `_disposed` 标志防重复释放）。
          final Future<ui.Image> imageFuture =
              picture.toImage(size.width.toInt(), size.height.toInt());
          bool disposed = false;
          void disposeLate(ui.Image img) {
            if (disposed) {
              return;
            }
            disposed = true;
            img.dispose();
          }

          imageFuture.then(disposeLate, onError: (Object _) {});
          await imageFuture.timeout(left);
          disposeLate(await imageFuture); // 已完成：立即释放；超时由 then 兜底。
        } finally {
          // 超时/异常时也要释放 Picture（此前只在正常路径 dispose）。
          picture.dispose();
        }
        if (reportProgress) {
          progress.value = (i + 1) / stageCount;
          // 仅首启带进度条时需要逐帧上屏；后续冷启动合并跑，不等帧。
          await WidgetsBinding.instance.endOfFrame;
        }
      }
      _ran = true;
      ok = true;
    } catch (error) {
      progress.value = 0;
      try {
        onFail?.call(error);
      } catch (_) {/* 失败回调自身异常不外抛 */}
    } finally {
      _running = false;
    }
    if (ok) {
      // onDone 放在 try 之外：回调抛错不应被误判成「编译失败」。
      try {
        onDone?.call(watch.elapsedMilliseconds);
      } catch (_) {/* 完成回调异常不外抛 */}
    }
    return ok;
  }

  /// 第 [index] 阶段：每个阶段只画一类效果，便于分段光栅化与进度反馈。
  ///
  /// 阶段数与本项目实际用到的绘制效果一一对应，不凑数：
  /// 圆角裁剪、阴影、渐变、描边、透明度层、圆与弧形、文本。
  static void _paintStage(Canvas canvas, Size size, int index) {
    final Rect area = Offset.zero & size;
    final Paint fill = Paint()..color = const Color(0xFF3F51B5);

    switch (index) {
      case 0: // 圆角填充 + 圆角裁剪
        final RRect card = RRect.fromRectAndRadius(
          const Rect.fromLTWH(8, 8, 120, 72),
          OgLRadius.cLg.topLeft,
        );
        canvas.drawRRect(card, fill);
        canvas.save();
        canvas.clipRRect(card);
        canvas.drawRect(area, Paint()..color = const Color(0x22000000));
        canvas.restore();
      case 1: // 阴影
        canvas.drawShadow(
          Path()
            ..addRRect(RRect.fromRectAndRadius(
              const Rect.fromLTWH(8, 8, 120, 72),
              OgLRadius.cLg.topLeft,
            )),
          const Color(0x44000000),
          8,
          false,
        );
      case 2: // 线性渐变
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(8, 96, 200, 16),
            OgLRadius.cPill.topLeft,
          ),
          Paint()
            ..shader = ui.Gradient.linear(
              const Offset(8, 96),
              const Offset(208, 96),
              const <Color>[Color(0xFF3F51B5), Color(0x003F51B5)],
            ),
        );
      case 3: // 描边
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(8, 128, 120, 48),
            OgLRadius.cSm.topLeft,
          ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = const Color(0x663F51B5),
        );
      case 4: // 透明度层（saveLayer 会走单独的合成路径）
        canvas.saveLayer(area, Paint()..color = const Color(0x80FFFFFF));
        canvas.drawRect(const Rect.fromLTWH(8, 184, 64, 64), fill);
        canvas.restore();
      case 5: // 圆 + 弧形（进度环 / CircularProgressIndicator）
        canvas.drawCircle(
          const Offset(160, 208),
          22,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = const Color(0xFF3F51B5),
        );
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(160, 208), radius: 16),
          0,
          1.2,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = const Color(0xFF3F51B5),
        );
      case 6: // 文本（字形缓存 + 抗锯齿）
        final TextPainter bold = TextPainter(
          text: const TextSpan(
            text: 'OgL',
            style: TextStyle(
              color: Color(0xFF111111),
              fontSize: OgLFont.monoMd,
              fontWeight: FontWeight.w600,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: 200);
        bold.paint(canvas, const Offset(8, 40));
        bold.dispose();
        final TextPainter painter = TextPainter(
          text: const TextSpan(
            text: 'OgL shader warm-up 0123',
            style: TextStyle(
              color: Color(0xFF111111),
              fontSize: OgLFont.monoMd,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: 200);
        painter.paint(canvas, const Offset(8, 8));
        painter.dispose();
    }
  }
}
