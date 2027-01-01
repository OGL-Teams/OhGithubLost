/// L3 展示级 · 发现页瀑布流的骨架（`lib/surface/pages/search/`）。
///
/// 骨架沿用「主题色圆角块代替转圈」的统一做法，块高按瀑布流的两列错落节奏
/// 摆放（左右列高低不同），加载完成时的跳变小；骨架**只含块、不含文字**，
/// 因此 3.2× 字号下不会溢出。
library;

import 'package:flutter/material.dart';

import '../../view/tokens/og_l_radius.dart';
import '../../view/tokens/og_l_space.dart';
import 'discover_layout.dart';
import 'search_shared.dart';

/// 瀑布流骨架（整页加载态）。
class OgLDiscoverSkeleton extends StatelessWidget {
  /// 创建骨架。
  const OgLDiscoverSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final double textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final int columns =
            discoverColumnsForWidth(constraints.maxWidth, textScale);
        return ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            OgLSpace.md,
            OgLSpace.sm,
            OgLSpace.md,
            OgLSpace.lg,
          ),
          children: <Widget>[
            for (int i = 0; i < 3; i++)
              _SkeletonChunk(
                  key: ValueKey<String>('discover-skeleton-$i'),
                  columns: columns,
                  seed: i),
          ],
        );
      },
    );
  }
}

/// 骨架块：一「块」= 两列各 2 张错落卡片（单列时 3 张）。
class _SkeletonChunk extends StatelessWidget {
  const _SkeletonChunk({required this.columns, required this.seed, super.key});

  final int columns;
  final int seed;

  Widget _box(double height) => Padding(
        padding: const EdgeInsets.only(bottom: OgLSpace.sm),
        child: OgLSearchSkeletonBox(height: height, radius: OgLRadius.cMd),
      );

  @override
  Widget build(BuildContext context) {
    // 按块序号错开左右列高度，视觉上就是「不等高」的瀑布流。
    final double tall = seed.isEven ? 148 : 124;
    final double short = seed.isEven ? 116 : 140;
    if (columns <= 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[_box(tall), _box(short), _box(tall)],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[_box(tall), _box(short)],
          ),
        ),
        const SizedBox(width: OgLSpace.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[_box(short), _box(tall)],
          ),
        ),
      ],
    );
  }
}

/// 瀑布流尾部的「加载更多」骨架（翻页在途时占位）。
class OgLDiscoverTail extends StatelessWidget {
  /// 创建尾部骨架。
  const OgLDiscoverTail({this.columns = 2, super.key});

  /// 当前列数（决定骨架块数）。
  final int columns;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
          OgLSpace.md,
          0,
          OgLSpace.md,
          OgLSpace.lg,
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: OgLSearchSkeletonBox(
                height: OgLSpace.huge,
                radius: OgLRadius.cMd,
              ),
            ),
            if (columns > 1) ...<Widget>[
              const SizedBox(width: OgLSpace.sm),
              Expanded(
                child: OgLSearchSkeletonBox(
                  height: OgLSpace.huge,
                  radius: OgLRadius.cMd,
                ),
              ),
            ],
          ],
        ),
      );
}
