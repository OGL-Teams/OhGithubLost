/// L3 视觉层 · 窗口宽度断点（严格对齐 Material 3 Window Size Class）。
///
/// MD3 规范的五档窗口尺寸类：
/// | 档 | 宽度 (dp) | 典型设备 | 导航形态 |
/// |---|---|---|---|
/// | compact | < 600 | 手机竖屏 | NavigationBar（底部） |
/// | medium | 600–839 | 平板竖屏 / 折叠屏 | NavigationRail（底部图标） |
/// | expanded | 840–1199 | 平板横屏 / 小桌面 | NavigationRail（带标签） |
/// | large | 1200–1599 | 桌面 | NavigationRail（展开） |
/// | extra-large | ≥1600 | 超宽屏 | NavigationRail（展开 + 多栏） |
///
/// 本项目按需用 compact / medium / expanded / large 四档；1600 保留为
/// 「超宽屏多栏布局」的触发点。
library;

import 'package:flutter/widgets.dart';

import 'og_l_space.dart';

/// 窗口宽度**阈值**（本文件后半的 [OgLBreakpoints] 是同一阈值上的三档判定）。
abstract final class OgLWindowWidths {
  /// compact 上界：<600 为手机档（NavigationBar 底栏）。
  static const double compact = 600;

  /// medium 下界：≥600 进入平板档（导航轨）。
  static const double medium = 600;

  /// expanded 下界：≥840 进入展开档（导航轨带标签）。
  static const double expanded = 840;

  /// large 下界：≥1200 进入大屏档（导航轨展开标签）。
  static const double large = 1200;

  /// extra-large 下界：≥1600 进入超宽屏档（多栏布局）。
  static const double extraLarge = 1600;

  /// 内容限宽：宽屏一级页内容最大宽度（medium 档阅读宽度）。
  static const double contentMax = 720;

  /// 表单限宽：新建类表单在宽屏下的最大内容宽度（避免整行拉到 844dp）。
  static const double formMax = 560;
}

/// 三档布局断点（v28 · U6）。
///
/// 阈值与 [OgLWindowWidths] 保持同一事实源（compact <600 / medium 600–839 /
/// expanded ≥840）。本枚举只表达「当前窗口落在哪一档」，供页面与共享组件
/// 用同一个判断做自适应，不再各自比较宽度字面量。
enum OgLBreakpoint {
  /// 手机竖屏（<600）。
  compact,

  /// 平板竖屏 / 折叠屏（600–839）。
  medium,

  /// 平板横屏 / 小桌面（≥840）。
  expanded,
}

/// 三档断点判定 + 该档的自适应留白。
///
/// ```dart
/// final OgLBreakpoint bp = OgLBreakpoints.of(context);
/// if (bp == OgLBreakpoint.expanded) { … }
/// ```
abstract final class OgLBreakpoints {
  /// compact 上界（不含）：<600 为 [OgLBreakpoint.compact]。
  static const double compactMax = OgLWindowWidths.compact;

  /// medium 下界：≥600 进入 [OgLBreakpoint.medium]。
  static const double mediumMin = OgLWindowWidths.medium;

  /// expanded 下界：≥840 进入 [OgLBreakpoint.expanded]。
  static const double expandedMin = OgLWindowWidths.expanded;

  /// 按逻辑宽度判定档位（纯函数，测试可直接喂假宽度）。
  static OgLBreakpoint fromWidth(double width) {
    if (width >= expandedMin) {
      return OgLBreakpoint.expanded;
    }
    if (width >= mediumMin) {
      return OgLBreakpoint.medium;
    }
    return OgLBreakpoint.compact;
  }

  /// 当前窗口的档位（`MediaQuery.sizeOf` 只在宽度变化时重建）。
  static OgLBreakpoint of(BuildContext context) =>
      fromWidth(MediaQuery.sizeOf(context).width);

  /// 是否手机档（<600）。
  static bool isCompact(BuildContext context) =>
      of(context) == OgLBreakpoint.compact;

  /// 是否平板及以上（≥600）。
  static bool isAtLeastMedium(BuildContext context) =>
      of(context) != OgLBreakpoint.compact;

  /// 是否展开档及以上（≥840）。
  static bool isExpanded(BuildContext context) =>
      of(context) == OgLBreakpoint.expanded;

  /// 该档的页面横向留白：compact 16 / medium 24 / expanded 32。
  ///
  /// 取值全部落在 [OgLSpace] 的 8 点刻度上（禁止裸数字）。
  static double horizontalInset(OgLBreakpoint breakpoint) =>
      switch (breakpoint) {
        OgLBreakpoint.compact => OgLSpace.lg,
        OgLBreakpoint.medium => OgLSpace.xl,
        OgLBreakpoint.expanded => OgLSpace.xxl,
      };

  /// 按当前窗口档位给出横向 [EdgeInsets]（左右各一档留白）。
  static EdgeInsets horizontalPadding(BuildContext context) =>
      EdgeInsets.symmetric(horizontal: horizontalInset(of(context)));
}
