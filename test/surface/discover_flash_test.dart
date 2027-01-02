/// 展示层 · 发现页「动画闪回」回归锁（v29 b8-C）。
///
/// 症状：发现页数据区在**刷新 / 分页追加 / 切 tab 回来 / 任意 rebuild** 后
/// 整片重播一次入场淡入（用户反馈「动画闪回」，与设置页默认值先闪同类）。
///
/// 这里钉两件事：
/// 1. 组件层：`DiscoverWaterfall` 在 `animateChunks: 0` 时**静态渲染**（无
///    `AnimatedOpacity`）；同 key 重建不重播；只有换 key 重挂才会重来。
/// 2. 页面层（源码级断言，与 `ui_regression_test` 同一手法）：
///    - 三个 tab 的壳实例恒定（`children: _tabPages`）+ keep-alive
///      —— `TabBarView` 不再因父级 rebuild 重挂整页；
///    - 三口瀑布流的入场都由 `_entranceActive(...)` 门控（每个数据区只播一次）；
///    - 瀑布流 key 不含列数 / 分类（换 key 就会重挂重播）；
///    - 下拉刷新 / 切分类**不再先清空** `_repos`（避免「数据 → 骨架 → 数据」）。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/pages/search/discover_card.dart';
import 'package:ohgithublost/surface/pages/search/discover_card_view.dart';
import 'package:ohgithublost/surface/pages/search/discover_layout.dart';
import 'package:ohgithublost/surface/view/motion/motion.dart';

String _discoverSource() =>
    File('lib/surface/pages/search/search_discover.dart').readAsStringSync();

DiscoverCard _card(int i) => DiscoverCard(
      key: 'feed-$i',
      kind: DiscoverCardKind.feed,
      title: 'Notification $i',
      body: 'octocat/repo · Release',
      estimatedHeight: 120,
    );

Widget _host(Widget child) => OgLMotionScope(
      level: 2,
      child: MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(420, 800)),
          child: Scaffold(body: child),
        ),
      ),
    );

DiscoverWaterfall _waterfall(
  List<DiscoverCard> cards, {
  required int animateChunks,
  String key = 'w',
}) =>
    DiscoverWaterfall(
      key: ValueKey<String>(key),
      chunks: packDiscoverChunks(cards, columns: 1),
      animateChunks: animateChunks,
      cardBuilder: (DiscoverCard card) => DiscoverCardView(
        key: ValueKey<String>(card.key),
        card: card,
        onOpen: () {},
        onActions: () {},
      ),
    );

void main() {
  group('DiscoverWaterfall 入场不重播', () {
    testWidgets('animateChunks: 0 → 静态渲染（首帧就无 AnimatedOpacity）',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final List<DiscoverCard> cards = <DiscoverCard>[
        for (int i = 0; i < 12; i++) _card(i),
      ];
      await tester.pumpWidget(
        _host(_waterfall(cards, animateChunks: 0)),
      );
      await tester.pump();
      expect(find.byType(DiscoverCardView), findsWidgets);
      expect(
        find.byType(AnimatedOpacity),
        findsNothing,
        reason: 'animateChunks: 0 必须直接静态渲染，不再播入场',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('首次播入场；同 key 重建不再重播（刷新 / 分页 / rebuild）',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final List<DiscoverCard> cards = <DiscoverCard>[
        for (int i = 0; i < 12; i++) _card(i),
      ];
      await tester.pumpWidget(
        _host(_waterfall(cards, animateChunks: 2)),
      );
      await tester.pump();
      expect(
        find.byType(AnimatedOpacity),
        findsWidgets,
        reason: '首个数据帧要播一次入场',
      );
      await tester.pumpAndSettle();
      expect(
        find.byType(AnimatedOpacity),
        findsNothing,
        reason: '入场落位后卸掉隐式动画（OgLReveal._settled）',
      );

      // 同 key 重建 + 追加卡片：已有块不得重播（只有新增块参与）。
      final List<DiscoverCard> more = <DiscoverCard>[
        ...cards,
        for (int i = 12; i < 16; i++) _card(i),
      ];
      await tester.pumpWidget(
        _host(_waterfall(more, animateChunks: 0)),
      );
      await tester.pump();
      expect(
        find.byType(AnimatedOpacity),
        findsNothing,
        reason: '入场已播过（animateChunks: 0）→ 重建必须完全静态',
      );
      expect(find.byType(DiscoverCardView), findsWidgets);
    });

    testWidgets('换 key 重挂 = 重播（所以页面不许让 key 变）', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final List<DiscoverCard> cards = <DiscoverCard>[
        for (int i = 0; i < 12; i++) _card(i),
      ];
      await tester.pumpWidget(
        _host(_waterfall(cards, animateChunks: 2, key: 'a')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AnimatedOpacity), findsNothing);

      // 换 key（旧实现里列数温度进 key 就是这个后果）→ 整棵重挂 → 再播一遍。
      await tester.pumpWidget(
        _host(_waterfall(cards, animateChunks: 2, key: 'b')),
      );
      await tester.pump();
      expect(
        find.byType(AnimatedOpacity),
        findsWidgets,
        reason: '重挂会重播入场（因此 key 必须稳定、且入场只由页面账本门控）',
      );
      await tester.pumpAndSettle();
    });
  });

  group('发现页「动画闪回」修法锁（源码级）', () {
    test('tab 壳实例恒定 + keep-alive：TabBarView 不再重挂整页', () {
      final String source = _discoverSource();
      expect(source, contains('children: _tabPages'),
          reason: 'TabBarView 必须传恒定壳实例列表（否则 rebuild 重挂 → 重播）');
      expect(source, contains('class _DiscoverTabShell extends StatefulWidget'),
          reason: '数据区壳');
      expect(
          source, contains('AutomaticKeepAliveClientMixin<_DiscoverTabShell>'),
          reason: '划走的 tab 不得被销毁（切回来会重播入场）');
      expect(source, contains('bool get wantKeepAlive => true'),
          reason: '壳必须请求保活');
      expect(
        source,
        contains('ValueListenableBuilder<int>'),
        reason: '壳的内容由页面 revision 驱动重建（壳实例恒定，不能靠父级 rebuild）',
      );
    });

    test('三个 tab 的入场都由页面账本门控（只播一次）', () {
      final String source = _discoverSource();
      expect(source, contains('final Set<String> _entranceDone'),
          reason: '入场账本必须在页面 State 上（子树里的标记会随重挂丢失）');
      expect(source, contains("_entranceActive(context, 'feed') ? 3 : 0"),
          reason: '动态 tab 入场门控');
      expect(source, contains("_entranceActive(context, 'repos') ? 2 : 0"),
          reason: '推荐 tab 入场门控');
      expect(source, contains("_entranceActive(context, 'issues') ? 3 : 0"),
          reason: 'Issues tab 入场门控');
    });

    test('瀑布流 key 稳定（不含列数 / 分类）', () {
      final String source = _discoverSource();
      expect(
        source,
        isNot(contains(r"'$keyName-$columns'")),
        reason: '列数一变就换 key → 整棵重挂 → 入场重播（窗口/横竖屏闪一次）',
      );
      expect(source, contains('key: ValueKey<String>(keyName)'),
          reason: '瀑布流 key 只取数据区名');
      expect(source, isNot(contains("keyName: 'repos-\$_repoCategory'")),
          reason: '切分类不得换 key（原地换内容即可）');
    });

    test('刷新 / 切分类不先清空列表：不出现「数据 → 骨架 → 数据」', () {
      final String source = _discoverSource();
      final int refreshStart = source.indexOf('Future<void> _refreshRepos()');
      expect(refreshStart, greaterThan(0), reason: '必须保留 _refreshRepos');
      final String refresh = source.substring(
        refreshStart,
        source.indexOf('/// 推荐 tab 主体', refreshStart),
      );
      expect(
        refresh,
        isNot(contains('_repos.clear()')),
        reason: '刷新前清空 → 主体落骨架 → 数据回来重播入场 = 闪回',
      );
      expect(
        source,
        contains('if (_repoPage == 1) {'),
        reason: '首页结果到达后整表替换（旧卡片一直在屏幕上）',
      );
    });
  });
}
