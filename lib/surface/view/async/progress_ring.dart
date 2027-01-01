/// L3 展示级 · **档位感知**的进度环（唯一实现）。
///
/// ## 为什么要单独一个组件
/// 不定量 `CircularProgressIndicator` 是**无限循环动画**：它自己建一个
/// `AnimationController` 并 `repeat()`，与 App 的动效档位 / 系统「减少动效」
/// 完全无关。因此开了「减少动效」（或档位 `0`）的用户依然会看到一只永不
/// 停止的转圈 —— 这是"减少动效"承诺里最大的一处缺口（B6 · 动画专项 P1，
/// 报告 §2.2 M0-1 / §2.10 R-4）。
///
/// 这里把门控收敛到一处（[OgLProgressRing]）：
/// - 正常档位 → Material 的不定量环（框架自转，观感与 M3 一致）；
/// - 档位 `0` / 系统「减少动效」→ **定量**环（固定 3/4 弧）。
///   Flutter 只在 `value == null` 时才创建 `AnimationController`
///   （`_CircularProgressIndicatorState.initState`），所以定量环完全静止、
///   不占 ticker、不耗电，但"正在忙"的语义仍然在。
///
/// 新增进度环请一律用它（含尺寸 / 描边），不要再直接写 `CircularProgressIndicator`。
library;

import 'package:flutter/material.dart';

import '../motion/animations.dart';

/// 档位感知的进度环（减少动效下不再无限转圈）。
class OgLProgressRing extends StatelessWidget {
  /// 创建。
  const OgLProgressRing({
    this.size,
    this.strokeWidth = 2.4,
    super.key,
  });

  /// 直径；`null` = 用 Material 默认（36dp）。
  final double? size;

  /// 描边宽度。
  final double strokeWidth;

  /// 减少动效下使用的静态弧长（3/4 圆）。
  static const double staticValue = 0.75;

  @override
  Widget build(BuildContext context) {
    final Widget ring = OgLAnim.enabled(context)
        ? CircularProgressIndicator(strokeWidth: strokeWidth)
        : CircularProgressIndicator(
            value: staticValue,
            strokeWidth: strokeWidth,
          );
    final double? diameter = size;
    if (diameter == null) {
      return ring;
    }
    return SizedBox(width: diameter, height: diameter, child: ring);
  }
}
