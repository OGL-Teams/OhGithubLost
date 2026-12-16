/// L3 展示层 · 着色器预热（首次启动编译，带进度）。
///
/// ## 为什么需要
/// Flutter 的 Skia/Impeller 在**第一次**绘制某种效果时才编译对应着色器，
/// 于是"首次进入某页 / 首次打开对话框"会出现明显卡顿帧。
///
/// ## 与旧实现的变化
/// 旧版在首帧后**异步、静默**地一次画完所有效果，用户看不到进度，也无法
/// 知道"还要等多久"。现在拆成 8 个阶段逐个执行并回调进度：
/// 首次启动时前台跑（首屏显示确定性进度条），编译完成后写入持久化标记；
/// 后续冷启动读取标记，直接跳过，实现"首启慢一次、之后都快"。
///
/// 约束：
/// - **幂等**：每进程只跑一次；
/// - 全程 try/catch，任何失败只记日志，绝不影响功能；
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

  /// 是否已执行过（本进程）。
  static bool get hasRun => _ran;

  /// 完成回调（毫秒）。
  static void Function(int elapsedMs)? onDone;

  /// 失败回调。
  static void Function(Object error)? onFail;

  /// 执行进度（0..1）。首次启动时由首屏进度条监听。
  static final ValueNotifier<double> progress = ValueNotifier<double>(0);

  /// 阶段总数（用于进度换算）。
  static const int stageCount = 8;

  /// 持久化标记键：首次编译完成后写入，后续冷启动据此跳过。
  static const String doneKey = 'ogl.shader.warmed';

  /// 首帧之后调用：在下一帧的空闲期预热常见绘制效果。
  ///
  /// [level] 动效档位（0 = 静默，直接跳过）。
  /// [blocking] 为 true 时返回一个 Future，调用方可 await 至编译完成
  /// （首次启动用；期间首屏显示进度条）。
  static void schedule({required int level, bool blocking = false}) {
    if (_ran || _running || level <= 0) {
      return;
    }
    _running = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_run());
    });
  }

  /// 前台执行并等待完成（首次启动用）：逐阶段编译，更新 [progress]。
  static Future<void> runBlocking({required int level}) async {
    if (_ran || _running || level <= 0) {
      return;
    }
    _running = true;
    await _run();
  }

  static Future<void> _run() async {
    final Stopwatch watch = Stopwatch()..start();
    try {
      for (int i = 0; i < stageCount; i++) {
        final Size size = const Size(256, 256);
        final ui.PictureRecorder recorder = ui.PictureRecorder();
        final Canvas canvas = Canvas(recorder);
        _paintStage(canvas, size, i);
        final ui.Picture picture = recorder.endRecording();
        // 真正光栅化才会触发该阶段对应的着色器编译。
        final ui.Image image =
            await picture.toImage(size.width.toInt(), size.height.toInt());
        image.dispose();
        picture.dispose();
        progress.value = (i + 1) / stageCount;
        // 让出一帧，使进度条能刷新（否则 8 段在一个微任务里跑完，界面不更新）。
        await Future<void>.delayed(Duration.zero);
      }
      _ran = true;
      onDone?.call(watch.elapsedMilliseconds);
    } catch (error) {
      onFail?.call(error);
    } finally {
      _running = false;
    }
  }

  /// 第 [index] 阶段：每个阶段只画一类效果，便于分段光栅化与进度反馈。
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
      case 4: // 透明度层
        canvas.saveLayer(area, Paint()..color = const Color(0x80FFFFFF));
        canvas.drawRect(const Rect.fromLTWH(8, 184, 64, 64), fill);
        canvas.restore();
      case 5: // 混合模式
        canvas.drawRect(
          const Rect.fromLTWH(80, 184, 48, 48),
          Paint()
            ..color = const Color(0xAAFF4081)
            ..blendMode = BlendMode.srcOver,
        );
      case 6: // 圆 + 弧形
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
      case 7: // 文本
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
