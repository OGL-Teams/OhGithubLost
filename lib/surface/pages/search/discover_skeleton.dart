/// L3 展示级 · 发现页瀑布流的骨架（`lib/surface/pages/search/`）。
///
/// ★ v30 批6-C（V-42）：接入共享骨架体系 [OgLSkeletonWaterfall] /
/// [OgLSkeletonBox]（`view/async/skeleton.dart`，`UI_GRADING §7.1.4` 登记
/// 过的「待接入」）——
/// - 此前本页**自建** `_SkeletonChunk` + 自绘容器（裸 `surfaceContainerHighest`），
///   与列表骨架不共享填充/呼吸/圆角；
/// - 页面级横向留白从 `md`(12) 对齐到 `lg`(16)：发现页加载完成后的内容边距
///   是 16，骨架 12 会在切换瞬间「跳一下」。
///
/// 骨架**只含块、不含文字**，因此 3.2× 字号下不会溢出。
library;

import 'package:flutter/material.dart';

import '../../view/async/skeleton.dart';
import '../../view/tokens/og_l_radius.dart';
import '../../view/tokens/og_l_space.dart';
import 'discover_layout.dart';

/// 瀑布流骨架（整页加载态）。
class OgLDiscoverSkeleton extends StatelessWidget {
  /// 创建骨架。
  const OgLDiscoverSkeleton({super.key});

  /// 首屏骨架块数（两列错落 = 4 张/块 × 2 块）。
  static const int _cards = 8;

  @override
  Widget build(BuildContext context) {
    final double textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final int columns =
            discoverColumnsForWidth(constraints.maxWidth, textScale);
        // 整页加载态：不可滚动（滚动由页面外层的滚动视图负责，避免双滚动）。
        return ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          children: <Widget>[
            OgLSkeletonWaterfall(
              columns: columns,
              cards: _cards,
              // 页面级横向留白 = `OgLSpace.pageHorizontal`（lg）。
              padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg,
                OgLSpace.md,
                OgLSpace.lg,
                OgLSpace.lg,
              ),
            ),
          ],
        );
      },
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
        // 页面级横向留白唯一 = `OgLSpace.lg`（见 V-42 / V-48）。
        padding: const EdgeInsets.fromLTRB(
          OgLSpace.lg,
          0,
          OgLSpace.lg,
          OgLSpace.lg,
        ),
        child: Row(
          children: <Widget>[
            const Expanded(
              child: OgLSkeletonBox(
                height: OgLSpace.huge,
                radius: OgLRadius.cMd,
              ),
            ),
            if (columns > 1) ...<Widget>[
              const SizedBox(width: OgLSpace.sm),
              const Expanded(
                child: OgLSkeletonBox(
                  height: OgLSpace.huge,
                  radius: OgLRadius.cMd,
                ),
              ),
            ],
          ],
        ),
      );
}
