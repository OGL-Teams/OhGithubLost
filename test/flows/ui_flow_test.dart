/// 展示层 · **用户流程模拟**（CI 用假件桥把 30 个页面真实铺开、逐个点一遍）。
///
/// 和 `test/screenshots/screenshot_matrix_test.dart` 的分工：
/// - 截图矩阵证明「**静态渲染**不溢出」（页面 × 亮暗 × 横竖 × 320dp × 3.2× 字号）；
/// - 本文件证明「**动态操作**不崩、不溢出」：每个页面上的可交互控件逐个点一遍，
///   每次点完都检查有没有 Flutter 异常、有没有布局溢出，并顺手记录 UI 细节
///   （可点目标尺寸 / 语义标签缺失）。
///
/// 环境变量：
/// - `OGL_FLOW_SHOTS=1` → 每个页面初始态落一张 PNG 到 `build/ui_flow/<页面>.png`
///   （CI 上传为 `ui-flow-shots`，供人工核对视觉细节）。
///
/// 全部数据来自脚本化假件（不联网、无真实令牌），公网 CI 日志可安全公开。
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/base/disk/disk_store.dart';
import 'package:ohgithublost/kernel/kernel.dart';
import 'package:ohgithublost/surface/core/i18n/og_l_i18n.dart';
import 'package:ohgithublost/surface/surface_bridge.dart';

import 'flow_harness.dart';

/// 是否落盘页面截图（CI 设 `OGL_FLOW_SHOTS=1`）。
final bool kFlowShots = Platform.environment['OGL_FLOW_SHOTS'] == '1';

/// 每个页面最多点多少个控件（防某个页面候选过多把用例拖成几分钟）。
const int kMaxTapsPerScreen = 14;

/// 报告输出目录。
const String kFlowOutRoot = 'build/ui_flow';

/// 可交互控件（可点 / 可拖 / 可输入）的统一判定。
///
/// 注意只收「控件本体」，不按 `GestureDetector` 全量匹配 —— 滚动视图里到处都是
/// 它，点列表空白处没有意义。
bool _isInteractive(Widget w) =>
    w is InkResponse ||
    w is ButtonStyleButton ||
    w is IconButton ||
    w is FloatingActionButton ||
    w is Switch ||
    w is Checkbox ||
    w is Chip ||
    w is TextField ||
    w is Slider ||
    w is Tab ||
    w is PopupMenuButton<Object?> ||
    w is SegmentedButton<Object?> ||
    w is DropdownButton<Object?>;

/// 交互候选 Finder。
final Finder kInteractiveFinder = find.byWidgetPredicate(_isInteractive);

void main() {
  setUpAll(() async {
    await loadRealFonts();
    await OgLI18n.instance.load('en');
  });

  testWidgets('全页面交互烟雾：可交互控件逐个点一遍，不崩不溢出',
      timeout: const Timeout(Duration(minutes: 12)),
      (WidgetTester tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final ({SurfaceBridge bridge, InMemoryVault vault, InMemoryKv kv}) built =
        await buildFakeBridge();
    addTearDown(() async {
      await built.vault.deleteSecret('gh.token.user-1');
      await built.kv.remove('ogl.gh.account.user-1');
    });
    final KernelReport report = fakeReport();
    final ScreenshotData data = demoData();

    final List<String> overflows = <String>[];
    final List<String> crashes = <String>[];
    final List<String> zeroSized = <String>[];
    final List<String> smallTargets = <String>[];
    final List<String> untitledIcons = <String>[];

    final FlutterExceptionHandler? previousOnError = FlutterError.onError;
    String where = '';
    FlutterError.onError = (FlutterErrorDetails details) {
      final String msg = details.exceptionAsString();
      if (msg.contains('overflowed by')) {
        overflows.add('$where → $msg');
        return;
      }
      // 平台通道在测试环境没有实现（url_launcher / 通知 / 下载 / 剪贴板等）：
      // 这不是 UI 缺陷，忽略并继续，其余异常一律算崩溃。
      if (msg.contains('MissingPluginException') ||
          msg.contains('PlatformException')) {
        return;
      }
      crashes.add('$where → $msg');
    };

    try {
      for (final String screen in kAllScreens) {
        where = '$screen#初始';
        final GlobalKey key = await pumpScreen(
          tester,
          screen: screen,
          bridge: built.bridge,
          report: report,
          data: data,
          platform: TargetPlatform.android,
          brightness: Brightness.light,
          size: const Size(390, 844),
        );
        if (kFlowShots) {
          await capturePng(
            tester,
            key,
            logical: const Size(390, 844),
            writePath: '$kFlowOutRoot/$screen.png',
          );
        }

        // ── UI 细节巡检（初始态）─────────────────────────────────────────
        for (final Element e in kInteractiveFinder.evaluate()) {
          final Widget w = e.widget;
          final RenderObject? box = e.renderObject;
          final Size size = box is RenderBox ? box.size : Size.zero;
          final String kind = w.runtimeType.toString();
          if (size.width < 1 || size.height < 1) {
            zeroSized.add('$screen → $kind 尺寸 $size');
          } else if (size.width < 44 || size.height < 44) {
            smallTargets.add(
              '$screen → $kind ${size.width.toStringAsFixed(0)}×'
              '${size.height.toStringAsFixed(0)}',
            );
          }
          if (w is IconButton && (w.tooltip ?? '').trim().isEmpty) {
            untitledIcons.add('$screen → IconButton 无 tooltip');
          }
        }

        // ── 逐个点一遍 ──────────────────────────────────────────────────
        final int candidates = kInteractiveFinder.evaluate().length;
        if (candidates == 0) continue;
        // 超过上限时等距抽样，保证首尾控件都被点到。
        final int tapCount =
            candidates <= kMaxTapsPerScreen ? candidates : kMaxTapsPerScreen;
        for (int i = 0; i < tapCount; i++) {
          final int index = candidates <= kMaxTapsPerScreen
              ? i
              : (i * (candidates - 1) / (tapCount - 1)).round();
          where = '$screen#tap$index';
          // 每次点击前重新铺一屏，避免上一次点击带来的路由/对话框叠加。
          await pumpScreen(
            tester,
            screen: screen,
            bridge: built.bridge,
            report: report,
            data: data,
            platform: TargetPlatform.android,
            brightness: Brightness.light,
            size: const Size(390, 844),
          );
          final Finder target = kInteractiveFinder.at(index);
          try {
            await tester.tap(target, warnIfMissed: false);
          } catch (_) {
            // 点不到（被遮挡/已滚出视口）不算缺陷，跳过。
            continue;
          }
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          final Object? ex = tester.takeException();
          if (ex != null) {
            final String text = ex.toString();
            if (!text.contains('MissingPluginException') &&
                !text.contains('PlatformException') &&
                !text.contains('overflowed by')) {
              crashes.add('$where → ${text.split('\n').first}');
            }
          }
        }
      }
    } finally {
      FlutterError.onError = previousOnError;
    }

    // ── UI 细节报告（落盘 + 打印，不阻断；细节问题由人工/下轮修）─────────
    final String detail = <String>[
      '页面数：${kAllScreens.length}',
      '溢出：${overflows.length}',
      '崩溃：${crashes.length}',
      '零尺寸控件：${zeroSized.length}',
      ...zeroSized,
      '小于 44dp 的可点目标：${smallTargets.length}',
      '无 tooltip 的 IconButton：${untitledIcons.length}',
      '',
      '【溢出】',
      ...overflows,
      '',
      '【崩溃】',
      ...crashes,
      '',
      '【小于 44dp】',
      ...smallTargets,
      '',
      '【无 tooltip】',
      ...untitledIcons,
    ].join('\n');
    final File out = File('$kFlowOutRoot/ui_detail_report.txt');
    await out.parent.create(recursive: true);
    await out.writeAsString(detail);
    debugPrint('[流程] $detail');

    expect(
      overflows,
      isEmpty,
      reason: '以下交互后出现布局溢出：${overflows.join(' | ')}',
    );
    expect(
      crashes,
      isEmpty,
      reason: '以下交互抛出异常：${crashes.join(' | ')}',
    );
  });

  testWidgets('全页面大字号（1.3× / 2.0×）渲染不溢出',
      timeout: const Timeout(Duration(minutes: 10)),
      (WidgetTester tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final ({SurfaceBridge bridge, InMemoryVault vault, InMemoryKv kv}) built =
        await buildFakeBridge();
    addTearDown(() async {
      await built.vault.deleteSecret('gh.token.user-1');
      await built.kv.remove('ogl.gh.account.user-1');
    });
    final KernelReport report = fakeReport();
    final ScreenshotData data = demoData();

    final List<String> overflows = <String>[];
    final FlutterExceptionHandler? previousOnError = FlutterError.onError;
    String where = '';
    FlutterError.onError = (FlutterErrorDetails details) {
      final String msg = details.exceptionAsString();
      if (msg.contains('overflowed by')) {
        overflows.add('$where → $msg');
        return;
      }
      previousOnError?.call(details);
    };
    try {
      for (final double scale in <double>[1.3, 2.0]) {
        for (final String screen in kAllScreens) {
          where = '$screen@x$scale';
          final GlobalKey key = await pumpScreen(
            tester,
            screen: screen,
            bridge: built.bridge,
            report: report,
            data: data,
            platform: TargetPlatform.android,
            brightness: Brightness.light,
            size: const Size(390, 844),
            textScale: scale,
          );
          if (kFlowShots) {
            await capturePng(
              tester,
              key,
              logical: const Size(390, 844),
              writePath: '$kFlowOutRoot/$screen@x$scale.png',
            );
          }
        }
      }
    } finally {
      FlutterError.onError = previousOnError;
    }
    expect(
      overflows,
      isEmpty,
      reason: '大字号渲染溢出：${overflows.join(' | ')}',
    );
  });
}
