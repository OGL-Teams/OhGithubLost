/// L3 展示级 · 平铺列表容器（设置 / 关于 / 用户页共用）。
///
/// ## 为什么存在
/// 此前三页各自用 `Card` / `ColoredBox` / 不同 `EdgeInsets` 拼分组，
/// 同一页面里出现圆角气泡与不等间距。本组件把布局规则收敛成一条：
/// **全宽行 + 1px 分隔线 + 统一内边距**，没有卡片、没有折叠头、没有
/// 组间额外的圆角容器。分类标题由页面标题栏承担，不在这里重复。
library;

import 'package:flutter/material.dart';

import '../../tokens/og_l_space.dart';
import '../settings/settings_group.dart';

/// 统一行内边距：与设置页 `kOgLSettingsRowPadding` 同源，左右相等。
/// 关于页 / 用户页 / 设置页共用，禁止各页另写 EdgeInsets。
const EdgeInsetsGeometry kOgLFlatRowPadding = kOgLSettingsRowPadding;

/// 区块标题（MD3 分节标题语义）——**全仓唯一实现**。
///
/// ## 分级（`docs/UI_GRADING.md` §区块标题）
/// - 样式唯一：`titleMedium`（T2 区块级），颜色默认 `onSurface`，
///   危险区用 [color] 传 `error`；
/// - 纵向节奏唯一：上 `OgLSpace.xl`（24，区块之间）/ 下 `OgLSpace.sm`（8）；
/// - 水平留白：默认自带左右 `lg`（16）；**外层容器已自带左右留白**时
///   （表单页 `ogLFormPadding`、已 `padding: EdgeInsets.all(lg)` 的列表、
///   已带 `horizontal: lg` 的 Column）用 [inset] 关掉组件自身的水平留白，
///   避免「容器 16 + 组件 16 = 32」的双重内缩。
///
/// 页面里**不得**再手写 `Text(..., style: theme.textTheme.titleMedium)`
/// 当区块标题（那是同一角色的第二套实现：padding / 宽度都不跟随）。
///
/// 条目本身用 `ListTile` / `OgLSettingsActionRow` / `OgLListRow`。
class OgLSectionHeader extends StatelessWidget {
  /// 创建。
  const OgLSectionHeader(
    this.text, {
    this.color,
    this.inset = false,
    super.key,
  });

  /// 标题文字。
  final String text;

  /// 可选标题色（危险区用 error）。
  final Color? color;

  /// 外层容器是否已经提供左右留白（默认 `false`）。
  final bool inset;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // ★ 不自带入场动画：调用方（profile / about）已经用 OgLRevealList 把
    //   整页子项统一驱动过一次；这里再包一层就是双重 AnimatedOpacity/Slide，
    //   且两层 RepaintBoundary 叠加（见动效一致性审查 A6）。
    return Padding(
      padding: inset
          ? const EdgeInsets.only(top: OgLSpace.xl, bottom: OgLSpace.sm)
          : const EdgeInsets.fromLTRB(
              OgLSpace.lg,
              OgLSpace.xl,
              OgLSpace.lg,
              OgLSpace.sm,
            ),
      child: Text(
        text,
        style: color == null
            ? theme.textTheme.titleMedium
            : theme.textTheme.titleMedium?.copyWith(color: color),
      ),
    );
  }
}
