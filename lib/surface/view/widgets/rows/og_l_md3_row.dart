/// L3-view · 通用 MD3 列表行（标题 / 副标题 / 前后置 / 长按 / 禁用）。
///
/// 此前 `repo_page` 与 `about_page` 各私养一份 `_Md3Row`，行为几乎相同、
/// 却在两处独立演化（一处有长按/禁用，一处没有）。抽成视觉子层公共件后，
/// 页面只负责传值，样式只有一处定义。
library;

import 'package:flutter/material.dart';

import '../../tokens/og_l_space.dart';

/// MD3 列表行。
///
/// ★ v29 E1 裁决：**legacy**。新代码一律用 `OgLListRow`（`og_l_list.dart`，
/// 带标题/副标题/行高规格）；`OgLMd3Row` 只维护不扩展，存量调用点
/// （`about_page` 等 21 处）留待后续批次分批迁移。
class OgLMd3Row extends StatelessWidget {
  /// 创建。
  const OgLMd3Row({
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.contentPadding,
    this.subtitleMaxLines = 1,
    this.titleWidget,
    super.key,
  });

  /// 主文。
  final String title;

  /// 副文（可空）。
  final String? subtitle;

  /// 前置图标（可空）。
  final Widget? leading;

  /// 行尾控件（可空）。
  final Widget? trailing;

  /// 整行点击（可空）。
  final VoidCallback? onTap;

  /// 长按（可空）。
  final GestureLongPressCallback? onLongPress;

  /// 是否可用（禁用时标题降透明度）。
  final bool enabled;

  /// 自定义内边距；默认左右 [OgLSpace.lg]。
  final EdgeInsetsGeometry? contentPadding;

  /// 副标题最大行数（默认 1；URL / 长说明可放宽到 2）。
  final int subtitleMaxLines;

  /// 自定义标题控件（优先于 [title]）。
  ///
  /// 用于需要给标题加**跨页共享元素**包裹的场景（`title` 是 `String`，
  /// 无法内嵌 widget）。为 null 时仍按 [title] 渲染普通 `Text`。
  final Widget? titleWidget;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color titleColor = enabled
        ? theme.colorScheme.onSurface
        : theme.colorScheme.onSurface.withAlpha(97);
    return ListTile(
      contentPadding:
          contentPadding ?? const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
      minTileHeight: subtitle == null ? 56 : 72,
      enabled: enabled,
      onTap: onTap,
      onLongPress: onLongPress,
      leading: leading,
      title: titleWidget ??
          Text(
            title,
            style: theme.textTheme.bodyLarge?.copyWith(color: titleColor),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              maxLines: subtitleMaxLines,
              overflow: TextOverflow.ellipsis,
            ),
      trailing: trailing,
    );
  }
}
