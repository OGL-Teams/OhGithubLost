/// L3 展示级 · 议题页（issue_page）的元信息构件：相对时间、列表行、
/// 标签 / 指派人摘要行与里程碑行。
///
/// 从 `pages/issue_page.dart` 拆出，只依赖公共层；页面 State 用
/// `ogLIssueRelativeTime` / `ogLIssueMetaSummaryRow` / `ogLIssueMilestoneRows`
/// 组装头部，文案仍绑定 `issue_page` 分片。
library;

import 'package:flutter/material.dart';

import '../../controller/format/gh_format.dart';
import '../../core/i18n/og_l_i18n.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_space.dart';

/// 取 `issue_page` 分片文案（与页面内同名助手一致）。
String ogLIssueT(String key, [Map<String, Object?>? args]) =>
    OgLI18n.instance.t(
      'issue_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// ISO 8601 时间 → 相对时间（人眼扫信息流时「3 天前」比「2026-07-14」省力）。
///
/// 与 `search_page.dart` 的同名助手同策略：只到天，超过 30 天回落绝对日期，
/// 不引入新依赖；文案复用本分片内的 `time*` 键。
String ogLIssueRelativeTime(String iso) {
  final DateTime? time = DateTime.tryParse(iso)?.toLocal();
  if (time == null) {
    return iso.split('T').first;
  }
  final Duration delta = DateTime.now().difference(time);
  if (delta.inMinutes < 1) {
    return ogLIssueT('timeJustNow');
  }
  if (delta.inMinutes < 60) {
    return ogLIssueT('timeMinutesAgo', {'count': delta.inMinutes});
  }
  if (delta.inHours < 24) {
    return ogLIssueT('timeHoursAgo', {'count': delta.inHours});
  }
  if (delta.inDays < 30) {
    return ogLIssueT('timeDaysAgo', {'count': delta.inDays});
  }
  return iso.contains('T') ? iso.split('T').first : iso;
}

/// 标签 / 指派人一行摘要（详情见 AppBar 更多操作；首屏不再铺 chip 墙）。
Widget ogLIssueMetaSummaryRow(
  ThemeData theme, {
  required bool open,
  required int labelCount,
  required int assigneeCount,
  required bool locked,
}) {
  final List<String> parts = <String>[
    '${ogLIssueT('labels')} $labelCount',
    '${ogLIssueT('assignees')} $assigneeCount',
    if (locked) ogLIssueT('locked'),
  ];
  return Row(
    children: <Widget>[
      Icon(
        open ? OgLIcons.taskAlt : OgLIcons.taskOutlined,
        size: theme.textTheme.bodySmall?.fontSize,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      const SizedBox(width: OgLSpace.sm),
      Expanded(
        child: Text(
          parts.join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall,
        ),
      ),
    ],
  );
}

/// 里程碑行（仅当数据带对象时插入；标题缺失不渲染空行）。
List<Widget> ogLIssueMilestoneRows(
  ThemeData theme,
  Map<Object?, Object?> raw,
) {
  final Map<String, dynamic> milestone = Map<String, dynamic>.from(raw);
  final String title = ghStr(milestone, 'title');
  if (title.isEmpty) {
    return const <Widget>[];
  }
  return <Widget>[
    const SizedBox(height: OgLSpace.sm),
    Row(
      children: <Widget>[
        Icon(
          OgLIcons.flagOutlined,
          size: theme.textTheme.bodySmall?.fontSize,
          color: theme.hintColor,
        ),
        const SizedBox(width: OgLSpace.sm),
        Expanded(
          child: Text(
            '${ogLIssueT('milestone')}：$title',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    ),
  ];
}
