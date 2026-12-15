/// L3 展示层 · 着色器预热（游戏级"启动即编译"思路）。
///
/// ## 为什么需要
/// Flutter 的 Skia/Impeller 在**第一次**绘制某种效果（圆角裁剪 + 阴影 +
/// 渐变 + 混合 + 模糊 + 文本）时才编译对应着色器，于是"首次进入某页/首次
/// 打开对话框"会出现明显卡顿帧——这是用户能直接感知的启动/首交互性能问题。
///
/// ## 做法
/// 首帧之后，在一张**离屏画布**上把本项目实际用到的效果各画一遍，
/// 再 `toImage(1,1)` 强制光栅化，从而让驱动提前编译 + 上传着色器。
/// 这是 Flutter 官方 `--bundle-sksl` 思路的**运行时自包含版本**：
/// 不需要额外构建产物，也不会因为设备/驱动差异失效。
///
/// 约束：
/// - 只在动效档位 > 0 时执行（静默档不画附加图形）；
/// - **幂等**：每进程只跑一次；
/// - 全程 try/catch，任何失败只记日志，绝不影响功能；
/// - 画在 1×1 的空白区域，用户不可见，也不占用像素预算。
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

  /// 是否已执行过。
  static bool get hasRun => _ran;

  /// 首帧之后调用：在下一帧的空闲期预热常见绘制效果。
  ///
  /// [level] 为动效档位（0 = 静默，直接跳过）。
  /// 完成回调（毫秒）。
  static void Function(int elapsedMs)? onDone;

  /// 失败回调。
  static void Function(Object error)? onFail;

  static void schedule({required int level}) {
    if (_ran || _running || level <= 0) {
      return;
    }
    _running = true;
    // 让当前帧先落地（不与应用自身首帧争抢时间片）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_run());
    });
  }

  static Future<void> _run() async {
    final Stopwatch watch = Stopwatch()..start();
    try {
      final Size size = const Size(256, 256);
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final Canvas canvas = Canvas(recorder);
      // ★ 不要 translate 到视口外：`picture.toImage(w,h)` 只抓 Picture 坐标系
      //   的 [0,w]×[0,h] 区域 —— 内容被平移到负坐标后抓到的是一张**全透明**
      //   图，着色器根本没被光栅化，预热名存实亡（离屏 PictureRecorder 本来
      //   就不会显示，无需靠平移隐藏）。
      _paintCommonEffects(canvas, size);
      final ui.Picture picture = recorder.endRecording();
      // ★ 关键一步：真正光栅化，才会触发着色器编译。
      final ui.Image image =
          await picture.toImage(size.width.toInt(), size.height.toInt());
      image.dispose();
      picture.dispose();
      _ran = true;
      // view 层不依赖 controller：结果经回调交给组合根记录。
      onDone?.call(watch.elapsedMilliseconds);
    } catch (error) {
      // 预热失败不影响任何功能；由回调上报（不在此处直接写日志）。
      onFail?.call(error);
    } finally {
      _running = false;
    }
  }

  /// 把本项目实际用到的效果各画一遍（与 `theme.dart` 的视觉语言对应）。
  static void _paintCommonEffects(Canvas canvas, Size size) {
    final Rect area = Offset.zero & size;
    final Paint fill = Paint()..color = const Color(0xFF3F51B5);

    // 1) 圆角填充 + 圆角裁剪（卡片 / 列表行 / 胶囊）。
    final RRect card = RRect.fromRectAndRadius(
      Rect.fromLTWH(8, 8, 120, 72),
      OgLRadius.cLg.topLeft,
    );
    canvas.drawRRect(card, fill);
    canvas.save();
    canvas.clipRRect(card);
    canvas.drawRect(area, Paint()..color = const Color(0x22000000));
    canvas.restore();

    // 2) 阴影（Material 卡片 / 对话框 / FAB）。
    canvas.drawShadow(
      Path()..addRRect(card),
      const Color(0x44000000),
      8,
      false,
    );

    // 3) 线性渐变 + 圆角（进度条 / 骨架 / 高亮块）。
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

    // 4) 描边（outline / 聚焦边框 / 分隔线）。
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

    // 5) 透明度层（淡入 / 遮罩）。
    canvas.saveLayer(
      area,
      Paint()..color = const Color(0x80FFFFFF),
    );
    canvas.drawRect(const Rect.fromLTWH(8, 184, 64, 64), fill);
    canvas.restore();

    // 6) 混合模式（状态胶囊 / 强调色叠层）。
    canvas.drawRect(
      const Rect.fromLTWH(80, 184, 48, 48),
      Paint()
        ..color = const Color(0xAAFF4081)
        ..blendMode = BlendMode.srcOver,
    );

    // 7) 圆 + 弧形（进度环 / 音调图标底）。
    canvas.drawCircle(
      const Offset(160, 208),
      22,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0xFF3F51B5),
    );

    // 8) 文本（段落排版 + 抗锯齿字形缓存）。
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
