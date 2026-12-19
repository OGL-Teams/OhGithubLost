/// L3 视觉层 · **MD3 应用栏**（Material 3 `AppBar` 的薄封装）。
///
/// ## 为什么是「薄封装」
/// 纯 MD3 重写原则（见 [`docs/MD3_PURE_REWRITE_SPEC.md`](../../docs/MD3_PURE_REWRITE_SPEC.md)）：
/// 能由 MD3 原生组件表达的，一律直接用原生组件 —— 本类**只做两件 MD3 做不到的事**：
/// 1. 允许 `title` 传动态 `Widget`（通知页未读计数用 `ListenableBuilder`），
///    而 MD3 `AppBar.title` 虽也接受 Widget，但本类额外提供 `bottom` / `scrollController`
///    的直通与默认值的统一；
/// 2. 统一「大标题形态」的降级策略（见下）。
///
/// **不做**的事：不自绘背景染色（MD3 用 `scrolledUnderElevation` + `surfaceTintColor`
/// 表达滚动后的抬升）、不自定义阴影层级（继承 `theme.appBarTheme`）。
///
/// ## 滚动抬升：MD3 原生机制
/// MD3 的 `AppBar` 在内容滚过时会自动加 `scrolledUnderElevation` 投影并加 `surfaceTintColor`
/// 染色——这正是「滚动后顶栏浮现」的规范表达。本类**不**再自己做颜色插值。
library;

import 'package:flutter/material.dart';

/// MD3 应用栏。
class OgLAppBar extends StatelessWidget implements PreferredSizeWidget {
  /// 创建应用栏。
  ///
  /// [title] 通常是 `Text(...)`；少数页面传 `ListenableBuilder` 等动态标题
  /// 组件（通知页未读计数），故接受任意 [Widget] 而非仅 [String]。
  const OgLAppBar({
    required this.title,
    this.actions,
    this.bottom,
    this.leading,
    this.automaticallyImplyLeading = true,
    this.titleStyle,
    this.backgroundColor,
    this.scrolledUnderElevation,
    super.key,
  });

  /// 标题（通常是 `Text`，也可传动态标题 Widget）。
  final Widget title;

  /// 右侧动作。
  final List<Widget>? actions;

  /// 底部（如 TabBar）。
  final PreferredSizeWidget? bottom;

  /// 左侧前导（登录页用它主动触发引导，通过 tooltip 说明用途）。
  final Widget? leading;

  /// 是否自动推导前导（登录页显式关闭）。
  final bool automaticallyImplyLeading;

  /// 可选标题样式（代码编辑器用 titleMedium 容纳长路径）；
  /// 不传时继承 `appBarTheme.titleTextStyle`（titleLarge）。
  final TextStyle? titleStyle;

  /// 顶栏底色覆盖（可选）。
  ///
  /// 传 [Colors.transparent] 时顶栏不画底色 —— 用于「顶栏被容器包裹」
  /// 的场景。不传时由 MD3 主题决定（`surface` + 滚动抬升染色）。
  final Color? backgroundColor;

  /// 滚动抬升投影高度（MD3 `scrolledUnderElevation`）。
  ///
  /// 不传时继承 `theme.appBarTheme.scrolledUnderElevation`。
  final double? scrolledUnderElevation;

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppBar(
      title: title,
      actions: actions,
      bottom: bottom,
      leading: leading,
      automaticallyImplyLeading: automaticallyImplyLeading,
      backgroundColor: backgroundColor,
      titleTextStyle: titleStyle ?? theme.appBarTheme.titleTextStyle,
      // MD3 原生抬升：内容滚过顶栏时自动投影 + 染色，不再自绘插值。
      scrolledUnderElevation:
          scrolledUnderElevation ?? theme.appBarTheme.scrolledUnderElevation,
    );
  }
}

/// MD3 吸顶应用栏（`SliverAppBar` 的薄封装）。
///
/// 首页用 `CustomScrollView` 承载分段列表，需要把标题栏作为 sliver 放进列表里；
/// 此前它直接写 `SliverAppBar` 并自写 `titleLarge + w600` 样式——与 `OgLAppBar`
/// 是两份定义，主题改了标题字重它不会跟。统一走本类，标题样式与 [OgLAppBar]
/// 同源（`appBarTheme.titleTextStyle`），并固定 `pinned: true`。
class OgLSliverAppBar extends StatelessWidget {
  /// 创建。
  const OgLSliverAppBar({
    required this.title,
    this.actions,
    this.bottom,
    this.leading,
    this.automaticallyImplyLeading = true,
    this.titleStyle,
    this.backgroundColor,
    this.scrolledUnderElevation,
    super.key,
  });

  /// 标题。
  final Widget title;

  /// 右侧动作。
  final List<Widget>? actions;

  /// 底部。
  final PreferredSizeWidget? bottom;

  /// 左侧前导。
  final Widget? leading;

  /// 是否自动推导前导。
  final bool automaticallyImplyLeading;

  /// 可选标题样式（不传时继承 `appBarTheme.titleTextStyle`）。
  final TextStyle? titleStyle;

  /// 顶栏底色覆盖。
  final Color? backgroundColor;

  /// 滚动抬升投影高度。
  final double? scrolledUnderElevation;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SliverAppBar(
      pinned: true,
      title: title,
      actions: actions,
      bottom: bottom,
      leading: leading,
      automaticallyImplyLeading: automaticallyImplyLeading,
      backgroundColor: backgroundColor,
      titleTextStyle: titleStyle ?? theme.appBarTheme.titleTextStyle,
      scrolledUnderElevation:
          scrolledUnderElevation ?? theme.appBarTheme.scrolledUnderElevation,
    );
  }
}
