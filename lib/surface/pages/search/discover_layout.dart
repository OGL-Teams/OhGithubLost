/// L3 展示级 · 发现页瀑布流的**装箱与渲染**（`lib/surface/pages/search/`）。
///
/// 方案 ③′（分栏装箱 + 分块 `SliverList`）：
///
/// - 分块粒度 = `每列 4 卡`（两列即 8 卡 / 块）；块内按估算高贪心进较矮的列，
///   于是卡片**不等高**、两列视觉错落（小红书式信息流），但整页只有一个
///   `CustomScrollView` —— 单滚动、单下拉刷新、块级懒加载、语义与大字号的
///   布局继承全部由框架负责（不自绘 RenderObject，风险最低）。
/// - 装箱是纯函数（[packDiscoverChunks]）与列数判定纯函数
///   （[discoverColumnsForWidth]），可脱离 Flutter 渲染单测。
library;

import 'package:flutter/material.dart';

import '../../view/motion/animations.dart';
import '../../view/tokens/og_l_space.dart';
import 'discover_card.dart';

/// 一块（两列并排）。
class DiscoverChunk {
  /// 创建一块。
  const DiscoverChunk({
    required this.index,
    required this.left,
    required this.right,
  });

  /// 块序号（决定入场错峰；分页追加的块不播入场）。
  final int index;

  /// 起始列（单列时这里是**全部**卡片）。
  final List<DiscoverCard> left;

  /// 次列（单列时为空）。
  final List<DiscoverCard> right;
}

/// 列数判定：`< 360dp`（窄屏）或 `≥ 1.8×`（大字号）降单列。
///
/// 320dp 双列时单卡有效宽仅 ~148dp，`titleSmall` 在 3.2× 必然溢出；
/// [textScale] 传 `MediaQuery.textScalerOf(context).scale(14) / 14`。
int discoverColumnsForWidth(double width, double textScale) {
  if (width < 360 || textScale >= 1.8) {
    return 1;
  }
  return 2;
}

/// 卡片装箱：按估算高贪心分配进较矮的列，每块最多 `perColumn × columns` 张。
List<DiscoverChunk> packDiscoverChunks(
  List<DiscoverCard> items, {
  int columns = 2,
  int perColumn = 4,
}) {
  if (items.isEmpty) {
    return const <DiscoverChunk>[];
  }
  final int window = columns <= 1 ? perColumn : perColumn * columns;
  final List<DiscoverChunk> chunks = <DiscoverChunk>[];
  int chunkIndex = 0;
  for (int start = 0; start < items.length; start += window) {
    final int end =
        start + window < items.length ? start + window : items.length;
    final List<DiscoverCard> left = <DiscoverCard>[];
    final List<DiscoverCard> right = <DiscoverCard>[];
    int leftHeight = 0;
    int rightHeight = 0;
    for (int i = start; i < end; i++) {
      final DiscoverCard card = items[i];
      if (columns <= 1) {
        left.add(card);
        continue;
      }
      // 等高时进左列（`<=`），保证等高序列稳定地左 4 右 4。
      if (leftHeight <= rightHeight) {
        left.add(card);
        leftHeight += card.estimatedHeight;
      } else {
        right.add(card);
        rightHeight += card.estimatedHeight;
      }
    }
    chunks.add(DiscoverChunk(index: chunkIndex, left: left, right: right));
    chunkIndex++;
  }
  return chunks;
}

/// 发现页瀑布流：单个 `CustomScrollView` + 分块 `SliverList`。
///
/// [header] / [tail] 走 `SliverToBoxAdapter`（筛选行 / 加载更多尾行）；
/// [cardBuilder] 决定每张卡怎么渲染（仓库卡委托 `OgLSearchRepoCard`）。
class DiscoverWaterfall extends StatelessWidget {
  /// 创建瀑布流。
  const DiscoverWaterfall({
    required this.chunks,
    required this.cardBuilder,
    this.controller,
    this.header,
    this.tail,
    this.animateChunks = 2,
    super.key,
  });

  /// 装箱结果。
  final List<DiscoverChunk> chunks;

  /// 单卡构建器（调用方给卡带 `ValueKey(card.key)`）。
  final Widget Function(DiscoverCard card) cardBuilder;

  /// 滚动控制器（分页监听用）。
  final ScrollController? controller;

  /// 列表之上的头部（筛选 chips 等）。
  final Widget? header;

  /// 列表之下的尾部（加载更多骨架 / 重试按钮）。
  final Widget? tail;

  /// 播放入场动效的块数（首屏块）；分页追加的块不播入场，避免滚动中掉帧。
  final int animateChunks;

  @override
  Widget build(BuildContext context) => CustomScrollView(
        controller: controller,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: <Widget>[
          if (header != null) SliverToBoxAdapter(child: header),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              OgLSpace.md,
              OgLSpace.sm,
              OgLSpace.md,
              OgLSpace.lg,
            ),
            sliver: SliverList.builder(
              itemCount: chunks.length,
              itemBuilder: (BuildContext context, int i) {
                final DiscoverChunk chunk = chunks[i];
                return OgLReveal(
                  // 首屏块错峰淡入；之后的块 `delay: null` = 直接静态渲染。
                  delay: chunk.index < animateChunks
                      ? OgLAnim.staggerOf(context, chunk.index)
                      : null,
                  // 模糊是一次 saveLayer：只给前两块。
                  allowBlur: chunk.index < 2,
                  child: DiscoverChunkView(
                    key: ValueKey<String>('discover-chunk-${chunk.index}'),
                    chunk: chunk,
                    cardBuilder: cardBuilder,
                  ),
                );
              },
            ),
          ),
          if (tail != null) SliverToBoxAdapter(child: tail),
        ],
      );
}

/// 一块的并排视图：`Row[Column, Column]`（列宽等分、卡片按内容长高）。
class DiscoverChunkView extends StatelessWidget {
  /// 创建块视图。
  const DiscoverChunkView({
    required this.chunk,
    required this.cardBuilder,
    super.key,
  });

  /// 块数据。
  final DiscoverChunk chunk;

  /// 单卡构建器。
  final Widget Function(DiscoverCard card) cardBuilder;

  Widget _column(List<DiscoverCard> cards) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final DiscoverCard card in cards)
            Padding(
              padding: const EdgeInsets.only(bottom: OgLSpace.sm),
              child: cardBuilder(card),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(child: _column(chunk.left)),
          if (chunk.right.isNotEmpty) ...<Widget>[
            const SizedBox(width: OgLSpace.sm),
            Expanded(child: _column(chunk.right)),
          ],
        ],
      );
}
