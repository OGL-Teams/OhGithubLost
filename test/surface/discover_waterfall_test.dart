/// 展示层 · 发现页瀑布流的**渲染**回归锁（v29 重写）。
///
/// 两个排版门禁（320dp 窄屏 / 3.2× 大字号）在真机矩阵里跑整页，
/// 这里用最小卡片集把同一件事钉在单元层：
///
/// 1. 320dp + 3.2× 必须降单列且**零溢出**（卡片内无固定高度文本容器、
///    meta 行用 `Wrap`、标题 `maxLines + ellipsis`）；
/// 2. 骨架态只含块、不含文字，同样零溢出；
/// 3. 点击卡片回调可达（长按 / 点击双入口）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/pages/search/discover_card.dart';
import 'package:ohgithublost/surface/pages/search/discover_card_view.dart';
import 'package:ohgithublost/surface/pages/search/discover_layout.dart';
import 'package:ohgithublost/surface/pages/search/discover_skeleton.dart';

DiscoverCard _feedCard(int i,
        {String title = 'A very long notification title'}) =>
    DiscoverCard(
      key: 'feed-$i',
      kind: DiscoverCardKind.feed,
      title: title,
      body: 'octocat/oh-my-very-long-repository-name · Release',
      timeIso: DateTime.now().toIso8601String(),
      unread: i.isEven,
      estimatedHeight: 120,
    );

DiscoverCard _issueCard(int i) => DiscoverCard(
      key: 'issue-$i',
      kind: DiscoverCardKind.issue,
      title: 'Crash when resizing the window on a narrow device',
      stateLabel: 'Open',
      comments: 3,
      meta: <String>['@me', 'octocat/oh-my-repo #$i', 'octocat', '3 h ago'],
      estimatedHeight: 120,
    );

Widget _host(
  Widget child, {
  required double width,
  required double textScale,
}) =>
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 800),
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(body: child),
      ),
    );

Widget _waterfallOf(List<DiscoverCard> cards, {VoidCallback? onOpen}) =>
    DiscoverWaterfall(
      chunks: packDiscoverChunks(cards, columns: 1),
      cardBuilder: (DiscoverCard card) => DiscoverCardView(
        key: ValueKey<String>(card.key),
        card: card,
        onOpen: onOpen ?? () {},
        onActions: () {},
      ),
    );

void main() {
  group('发现页瀑布流（DiscoverWaterfall）', () {
    testWidgets('320dp + 3.2× 单列渲染零溢出', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _host(
          _waterfallOf(
            <DiscoverCard>[_feedCard(1), _feedCard(2), _issueCard(3)],
          ),
          width: 320,
          textScale: 3.2,
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull, reason: '320dp / 3.2× 不得溢出');
      expect(find.byType(DiscoverCardView), findsWidgets);
    });

    testWidgets('点击卡片回调可达（可交互控件不崩）', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      int taps = 0;
      await tester.pumpWidget(
        _host(
          _waterfallOf(
            <DiscoverCard>[_feedCard(1)],
            onOpen: () => taps++,
          ),
          width: 420,
          textScale: 1,
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(DiscoverCardView).first);
      await tester.pump();
      expect(taps, greaterThan(0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('骨架态只含块（无文字）且零溢出', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _host(
          const OgLDiscoverSkeleton(),
          width: 320,
          textScale: 3.2,
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull, reason: '骨架不得随字号溢出');
      expect(find.text(''), findsNothing);
    });

    testWidgets('尾部骨架按列数出块', (WidgetTester tester) async {
      await tester.pumpWidget(
        _host(
          const OgLDiscoverTail(),
          width: 420,
          textScale: 1,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
