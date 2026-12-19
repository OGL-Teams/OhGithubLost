/// L3 展示级 · 平铺列表容器（设置 / 关于 / 用户页共用）。
///
/// ## 为什么存在
/// 此前三页各自用 `Card` / `ColoredBox` / 不同 `EdgeInsets` 拼分组，
/// 同一页面里出现圆角气泡与不等间距。本组件把布局规则收敛成一条：
/// **全宽行 + 1px 分隔线 + 统一内边距**，没有卡片、没有折叠头、没有
/// 组间额外的圆角容器。分类标题由页面标题栏承担，不在这里重复。
library;

import 'package:flutter/material.dart';

import '../tokens/og_l_space.dart';
import './settings/settings_group.dart';

/// 统一行内边距：与设置页 `kOgLSettingsRowPadding` 同源，左右相等。
/// 关于页 / 用户页 / 设置页共用，禁止各页另写 EdgeInsets。
const EdgeInsetsGeometry kOgLFlatRowPadding = kOgLSettingsRowPadding;

/// 分组小标题：单行文字，无容器。
/// 分组标题（MD3 分节标题语义）。
///
/// MD3 列表分节的规范表达是**标题行 + 分割线**：标题用 `labelLarge`、
/// 与分组内条目共享同一水平内缩。本类只做这件事，条目本身用 `ListTile`。
class OgLSectionHeader extends StatelessWidget {
  /// 创建。
  const OgLSectionHeader(this.text, {this.color, super.key});

  /// 标题文字。
  final String text;

  /// 可选标题色（危险区用 error）。
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // 国际分组列表惯例：小节标题比正文更小、更安静，靠字重与字距区分，
    // 而不是靠大字号（iOS Settings / Material 分组列表同理）。
    // ★ 不自带入场动画：调用方（profile / about）已经用 OgLRevealList 把
    //   整页子项统一驱动过一次；这里再包一层就是双重 AnimatedOpacity/Slide，
    //   且两层 RepaintBoundary 叠加（见动效一致性审查 A6）。
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          OgLSpace.lg, OgLSpace.xl, OgLSpace.lg, OgLSpace.sm),
      child: Text(
        text,
        style: theme.textTheme.labelMedium?.copyWith(
          color: color ?? theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

/// 把若干行拼成「行 → 分隔线 → 行」的平铺列表片段。
///
/// 所有调用方共用它，间距只有一处定义；不会再出现同一页面里 8/12/16
/// 混用或某一组多一圈圆角的情况。
List<Widget> ogLFlatRows(List<Widget> rows) {
  final List<Widget> out = <Widget>[];
  for (int i = 0; i < rows.length; i++) {
    out.add(rows[i]);
    if (i != rows.length - 1) {
      out.add(const Divider(
          height: 1, indent: OgLSpace.lg, endIndent: OgLSpace.lg));
    }
  }
  return out;
}

/// 带说明的平铺行（统一内边距与标题/副标题排版）。
