/// L3 展示级 · iOS 磨砂玻璃容器（Liquid Glass，限 AppBar/TabBar/Sheet 三处）。
import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme.dart';
import '../util/og_l_radius.dart';

/// iOS 磨砂玻璃容器（Liquid Glass 材质，限 AppBar/底部导航/BottomSheet 三处）。
///
/// 结构：BackdropFilter(blur 20) -> 半透明底色（暗 72% / 亮 68%）-> 1px 高光描边。
///
/// 性能：blur 是离屏合成，全库仅允许本文件使用（perf_audit SHADER_ALLOW /
/// motion_audit STATIC_GLASS_ALLOW 已登记）。勿扩散到内容层卡片。
class OgLGlassContainer extends StatelessWidget {
  const OgLGlassContainer({required this.child, this.borderRadius, super.key});

  final Widget child;

  /// 圆角；null = 无圆角（AppBar 全宽场景）。
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool dark = scheme.brightness == Brightness.dark;
    final Color background = dark ? kOgLGlassDark : kOgLGlassLight;
    return ClipRRect(
      borderRadius: borderRadius ?? BorderRadius.zero,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          decoration: BoxDecoration(
            color: background,
            border: Border.all(color: kOgLGlassBorder, width: 1),
          ),
          child: child,
        ),
      ),
    );
  }
}
