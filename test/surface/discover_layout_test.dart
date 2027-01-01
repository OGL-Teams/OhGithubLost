/// 展示层 · 发现页瀑布流的**纯逻辑**回归锁（v29 重写）。
///
/// 只测两个纯函数（装箱 / 列数判定）与卡片映射兜底——不渲染、不依赖
/// `SurfaceBridge`，因此可稳定跑在单元测试层：
///
/// 1. `discoverColumnsForWidth`：320dp 窄屏与 3.2× 大字号必须降单列
///    （否则单卡有效宽 ~148dp，`titleSmall` 在 3.2× 必然溢出）；
/// 2. `packDiscoverChunks`：不丢卡、不重复卡、两列高度差 ≤ 最大单卡高。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/pages/search/discover_card.dart';
import 'package:ohgithublost/surface/pages/search/discover_layout.dart';

DiscoverCard _card(String key, int height) => DiscoverCard(
      key: key,
      kind: DiscoverCardKind.feed,
      title: key,
      estimatedHeight: height,
    );

void main() {
  group('发现页列数判定（discoverColumnsForWidth）', () {
    test('320dp 窄屏一律单列（含 1.0× 常规字号）', () {
      expect(discoverColumnsForWidth(320, 1), 1);
      expect(discoverColumnsForWidth(359, 1), 1);
    });

    test('390dp 常规字号双列，3.2× 大字号降单列', () {
      expect(discoverColumnsForWidth(390, 1), 2);
      expect(discoverColumnsForWidth(390, 1.7), 2);
      expect(discoverColumnsForWidth(390, 1.8), 1);
      expect(discoverColumnsForWidth(390, 3.2), 1);
    });

    test('宽屏（≥ 360dp）双列', () {
      expect(discoverColumnsForWidth(360, 1), 2);
      expect(discoverColumnsForWidth(600, 1), 2);
    });
  });

  group('发现页卡片装箱（packDiscoverChunks）', () {
    test('空列表不产生块', () {
      expect(packDiscoverChunks(const <DiscoverCard>[]), isEmpty);
    });

    test('8 张等高卡片 → 1 块、左 4 右 4', () {
      final List<DiscoverCard> items = <DiscoverCard>[
        for (int i = 0; i < 8; i++) _card('c$i', 120),
      ];
      final List<DiscoverChunk> chunks = packDiscoverChunks(items);
      expect(chunks.length, 1);
      expect(chunks.first.left.length, 4);
      expect(chunks.first.right.length, 4);
      // 等高时稳定交替：左列是偶数序，右列是奇数序。
      expect(
        chunks.first.left.map((DiscoverCard c) => c.key).toList(),
        <String>['c0', 'c2', 'c4', 'c6'],
      );
      expect(
        chunks.first.right.map((DiscoverCard c) => c.key).toList(),
        <String>['c1', 'c3', 'c5', 'c7'],
      );
    });

    test('高度不均：不丢卡、不重复卡、两列高度差 ≤ 最大单卡高', () {
      final List<int> heights = <int>[200, 80, 60, 150, 90, 70, 110, 130];
      final List<DiscoverCard> items = <DiscoverCard>[
        for (int i = 0; i < heights.length; i++) _card('c$i', heights[i]),
      ];
      final List<DiscoverChunk> chunks = packDiscoverChunks(items);
      expect(chunks.length, 1);
      final DiscoverChunk chunk = chunks.first;
      final List<String> keys = <String>[
        ...chunk.left.map((DiscoverCard c) => c.key),
        ...chunk.right.map((DiscoverCard c) => c.key),
      ];
      // 不丢不重。
      expect(keys.toSet().length, items.length);
      expect(keys.length, items.length);
      int sumOf(List<DiscoverCard> column) =>
          column.fold(0, (int sum, DiscoverCard c) => sum + c.estimatedHeight);
      final int maxSingle = heights.reduce((int a, int b) => a > b ? a : b);
      expect((sumOf(chunk.left) - sumOf(chunk.right)).abs() <= maxSingle, true,
          reason: '两列高度差必须不超过最大单卡高（贪心装箱的基本性质）');
    });

    test('超过一块时按块切分，奇数张卡不丢', () {
      final List<DiscoverCard> items = <DiscoverCard>[
        for (int i = 0; i < 11; i++) _card('c$i', 100),
      ];
      final List<DiscoverChunk> chunks = packDiscoverChunks(items);
      expect(chunks.length, 2);
      final int total = chunks.fold(
        0,
        (int sum, DiscoverChunk c) => sum + c.left.length + c.right.length,
      );
      expect(total, 11);
      expect(chunks[1].index, 1);
    });

    test('单列：全部进 left、right 恒空，每块 4 张', () {
      final List<DiscoverCard> items = <DiscoverCard>[
        for (int i = 0; i < 9; i++) _card('c$i', 100),
      ];
      final List<DiscoverChunk> chunks = packDiscoverChunks(items, columns: 1);
      expect(chunks.length, 3);
      expect(chunks[0].right, isEmpty);
      expect(chunks[0].left.length, 4);
      expect(chunks[2].left.length, 1);
    });
  });

  group('发现页卡片映射兜底（discover_card）', () {
    test('估算高随字号单调增长', () {
      const int base = 0;
      final int small = discoverEstimateHeight(
        titleLines: 1,
        bodyLines: 2,
        textScale: 1,
      );
      final int large = discoverEstimateHeight(
        titleLines: 1,
        bodyLines: 2,
        textScale: 3.2,
      );
      expect(small, greaterThan(base));
      expect(large, greaterThan(small));
    });

    test('README 切片存在时估算高更大（装箱更贴近实际）', () {
      final int without = discoverEstimateHeight(titleLines: 1, bodyLines: 1);
      final int with0 = discoverEstimateHeight(
        titleLines: 1,
        bodyLines: 1,
        hasExcerpt: true,
      );
      expect(with0, greaterThan(without));
    });

    test('动态条目：字符串型 unread 也算未读', () {
      expect(
        discoverFeedUnread(<String, dynamic>{'unread': 'true'}),
        true,
      );
      expect(discoverFeedUnread(<String, dynamic>{'unread': true}), true);
      expect(discoverFeedUnread(<String, dynamic>{'unread': false}), false);
      expect(discoverFeedUnread(<String, dynamic>{}), false);
    });

    test('动态卡片映射：缺 id / 缺 updated_at 不抛、key 稳定', () {
      final DiscoverCard card = discoverCardFromFeed(
        <String, dynamic>{},
        title: 'T',
        repoName: '',
        type: 'Issue',
      );
      expect(card.key, 'feed-');
      expect(card.body, 'Issue');
      expect(card.unread, false);
      expect(card.estimatedHeight, greaterThan(0));
    });

    test('议题卡片映射：空标题 / 无 meta 不抛', () {
      final DiscoverCard card = discoverCardFromIssue(
        <String, dynamic>{'html_url': 'https://github.com/a/b/issues/1'},
        stateLabel: 'Open',
        closed: false,
        mine: false,
        meta: const <String>[],
      );
      expect(card.key, 'issue-https://github.com/a/b/issues/1');
      expect(card.title, '');
      expect(card.comments, 0);
      expect(card.meta, isEmpty);
    });
  });
}
