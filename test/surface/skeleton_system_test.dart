/// L3 · 加载占位（骨架）统一体系回归（v29 B8 · `async/skeleton.dart`）。
///
/// 守三件事：
/// 1. `OgLAsyncSkeleton` 的既有参数仍然有效，且默认值对齐真实行型
///    （`OgLListRow` 行高 72、`OgLTonalIcon` leading 40 / `OgLRadius.cMd`）；
/// 2. 呼吸动效**只在允许动效时存在**：系统「减少动效」/ 档位 0 下不建控制器
///    （无 `FadeTransition`），恢复后能重新起播（控制器释放/重建路径）；
/// 3. 窄屏（320dp）下段落 / 卡片 / 瀑布骨架不溢出。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/core/i18n/og_l_i18n.dart';
import 'package:ohgithublost/surface/view/async/async_view.dart';
import 'package:ohgithublost/surface/view/async/skeleton.dart';
import 'package:ohgithublost/surface/view/tokens/og_l_radius.dart';

/// 把 zh 分片注入 i18n 内核（测试环境读不到 assets）。
void _loadZh() {
  final Map<String, Map<String, String>> pages =
      <String, Map<String, String>>{};
  for (final String page in <String>['shell', 'common']) {
    final Object? decoded =
        jsonDecode(File('assets/i18n/zh/$page.json').readAsStringSync());
    pages[page] = <String, String>{
      for (final MapEntry<Object?, Object?> e
          in (decoded as Map<Object?, Object?>).entries)
        '${e.key}': '${e.value}',
    };
  }
  OgLI18n.instance.debugInject('zh', pages);
}

/// 宿主：可切换「减少动效」的 Material 壳。
Widget _host(Widget child, {bool reduceMotion = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(400, 800),
          disableAnimations: reduceMotion,
        ),
        child: Scaffold(body: child),
      ),
    );

/// 骨架内的呼吸过渡（只在允许动效时存在）。
Finder get _pulseFade => find.descendant(
      of: find.byType(OgLSkeletonPulse),
      matching: find.byType(FadeTransition),
    );

void main() {
  setUpAll(_loadZh);

  testWidgets('OgLAsyncSkeleton：行高 / leading 对齐真实行型（72 / 40）',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      _host(const OgLAsyncSkeleton(rows: 3, showLeading: true)),
    );
    expect(find.byType(OgLSkeletonListRow), findsNWidgets(3));
    final Iterable<OgLSkeletonListRow> rows =
        tester.widgetList<OgLSkeletonListRow>(find.byType(OgLSkeletonListRow));
    for (final OgLSkeletonListRow row in rows) {
      expect(row.height, 72);
      expect(row.showLeading, isTrue);
      expect(row.leadingSize, 40);
      expect(row.leadingRadius, OgLRadius.cMd);
      expect(row.showSubtitle, isTrue);
    }
    // 旧参数仍可覆盖（兼容既有调用方）。
    await tester.pumpWidget(
      _host(
          const OgLAsyncSkeleton(rows: 2, rowHeight: 56, showSubtitle: false)),
    );
    final Iterable<OgLSkeletonListRow> flat =
        tester.widgetList<OgLSkeletonListRow>(find.byType(OgLSkeletonListRow));
    expect(flat.length, 2);
    for (final OgLSkeletonListRow row in flat) {
      expect(row.height, 56);
      expect(row.showSubtitle, isFalse);
    }
  });

  testWidgets('骨架呼吸：减少动效时完全静态，恢复后重新起播', (WidgetTester tester) async {
    await tester
        .pumpWidget(_host(const OgLSkeletonList(rows: 2), reduceMotion: true));
    expect(find.byType(OgLSkeletonBox), findsWidgets);
    expect(_pulseFade, findsNothing);

    await tester.pumpWidget(_host(const OgLSkeletonList(rows: 2)));
    expect(_pulseFade, findsOneWidget);

    // 运行中再切回减少动效：退回静态（控制器被释放）。
    await tester
        .pumpWidget(_host(const OgLSkeletonList(rows: 2), reduceMotion: true));
    expect(_pulseFade, findsNothing);
  });

  testWidgets('段落 / 卡片 / 瀑布骨架：320dp 窄屏不溢出', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _host(
        const SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              OgLSkeletonParagraph(lines: 8),
              OgLSkeletonCards(cards: 2, leading: true, lines: 2),
              OgLSkeletonWaterfall(cards: 4),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
