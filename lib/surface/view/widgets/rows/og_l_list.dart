/// L3-view · 列表视觉构件：音调图标容器 / 统一列表行 / 状态胶囊。
///
/// ## 为什么单独一层
/// 列表行是出现频率最高的视觉单元（首页仓库、仓库文件、标签、草稿、通知…）。
/// 各页面此前各自拼 `ListTile + Icon`，结果是：有的图标裸色、有的leading 40、
/// 有的 36；标题字阶 bodyLarge / titleMedium 混用；trailing 间距不一。
/// 本文件把这些**收敛为唯一实现**，页面只传数据。
library;

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../tokens/og_l_radius.dart';
import '../../tokens/og_l_space.dart';

/// 音调（语义色组合）。
enum OgLTone {
  /// 中性：`surfaceContainerHighest` + `onSurfaceVariant`。
  neutral,

  /// 主色：`primaryContainer` + `onPrimaryContainer`。
  primary,

  /// 错误：`errorContainer` + `onErrorContainer`。
  error,
}

/// 音调图标容器：40dp 圆角方块 + 图标。
///
/// 相比裸 `Icon`，它给列表行一个**稳定的视觉锚点**，也避免图标颜色
/// 直接落在背景上导致对比度不足。
class OgLTonalIcon extends StatelessWidget {
  /// 创建。
  const OgLTonalIcon(
    this.icon, {
    this.tone = OgLTone.neutral,
    this.color,
    this.size = OgLIconSize.avatar,
    this.iconSize = OgLIconSize.lg,
    super.key,
  });

  /// 图标。
  final IconData icon;

  /// 语义音调（[color] 非空时忽略）。
  final OgLTone tone;

  /// 自定义前景色（文件类型色等）；背景取同色 12% 透明。
  final Color? color;

  /// 容器边长。
  ///
  /// ★ v29 G1 裁决：类型**保持 `double`**（不改枚举，避免给公共件签名破口）。
  ///   取值必须来自 `OgLIconSize` 的档位：`empty`(48，空态) / `avatar`(40，
  ///   行内大图块) / `xl`(24) / `lg`(20) / `md`(18) —— **不许写裸数字**
  ///   （`docs/UI_GRADING.md` §图标）。
  final double size;

  /// 图标尺寸（同样只取 `OgLIconSize` 档位）。
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final (Color bg, Color fg) = switch (tone) {
      OgLTone.primary => (scheme.primaryContainer, scheme.onPrimaryContainer),
      OgLTone.error => (scheme.errorContainer, scheme.onErrorContainer),
      OgLTone.neutral => (
          scheme.surfaceContainerHighest,
          scheme.onSurfaceVariant,
        ),
    };
    final Color background = color == null ? bg : color!.withAlpha(28);
    final Color foreground = color ?? fg;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background,
        borderRadius: OgLRadius.cMd,
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: iconSize, color: foreground),
    );
  }
}

/// 统一列表行。
///
/// 规范：左右 16dp、有副标题时最小高 72dp（无则 56）、标题单行省略、
/// 副标题默认单行省略、主标题 `bodyLarge`、副标题 `bodyMedium` 且
/// `onSurfaceVariant`。页面不再自己写 `ListTile` 的排版参数。
class OgLListRow extends StatelessWidget {
  /// 创建。
  const OgLListRow({
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.titleMono = false,
    this.subtitleMaxLines = 1,
    this.contentPadding,
    super.key,
  });

  /// 主标题。
  final String title;

  /// 副标题（可空）。
  final String? subtitle;

  /// 前置（通常是 [OgLTonalIcon]）。
  final Widget? leading;

  /// 行尾（文字 / 图标 / 胶囊）。
  final Widget? trailing;

  /// 点击。
  final VoidCallback? onTap;

  /// 长按。
  final GestureLongPressCallback? onLongPress;

  /// 是否可用。
  final bool enabled;

  /// 标题是否用等宽（SHA / 路径 / 数值行）。
  final bool titleMono;

  /// 副标题最大行数。
  final int subtitleMaxLines;

  /// 自定义内边距（默认左右 16）。
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color titleColor = enabled
        ? theme.colorScheme.onSurface
        : theme.colorScheme.onSurface.withAlpha(97);
    final TextStyle? titleStyle = titleMono
        ? theme.textTheme.bodyLarge?.copyWith(
            fontFamily: kOglMonoFamily,
            color: titleColor,
          )
        : theme.textTheme.bodyLarge?.copyWith(color: titleColor);
    return ListTile(
      contentPadding:
          contentPadding ?? const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
      minTileHeight: subtitle == null ? 56 : 72,
      enabled: enabled,
      onTap: onTap,
      onLongPress: onLongPress,
      leading: leading,
      title: Text(
        title,
        style: titleStyle,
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

/// 状态胶囊：小圆角底色 + 单行文字（open / closed / private / draft…）。
class OgLStatusPill extends StatelessWidget {
  /// 创建。
  const OgLStatusPill(this.label, {this.tone = OgLTone.neutral, super.key});

  /// 文案（已本地化）。
  final String label;

  /// 语义音调。
  final OgLTone tone;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final (Color bg, Color fg) = switch (tone) {
      OgLTone.primary => (scheme.primaryContainer, scheme.onPrimaryContainer),
      OgLTone.error => (scheme.errorContainer, scheme.onErrorContainer),
      OgLTone.neutral => (
          scheme.surfaceContainerHighest,
          scheme.onSurfaceVariant,
        ),
    };
    return Container(
      // ★ 只用刻度内的值：此前 `OgLSpace.xxs / 2`（2dp）是刻度外派生值，
      //   静态门禁看不出（不是字面数字）。收为 `xxs`(4)。
      padding: const EdgeInsets.symmetric(
        horizontal: OgLSpace.sm,
        vertical: OgLSpace.xxs,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: OgLRadius.cXs,
      ),
      // ★ 7批C P1-4：胶囊不可无限变宽（长文案语言 × 3.2x 会溢出）。
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        softWrap: false,
        style: Theme.of(context)
            .textTheme
            .labelSmall
            ?.copyWith(color: fg, fontWeight: FontWeight.w600),
      ),
    );
  }
}
