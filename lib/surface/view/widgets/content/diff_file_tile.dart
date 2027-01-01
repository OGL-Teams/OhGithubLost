/// L3 视觉层 · 变更文件行（提交详情 / PR 详情共用）。
///
/// 之前两个页面各写了一份：提交页用 `OgLListRow` + `Card + ExpansionTile` +
/// 分色补丁，PR 页用裸 `ListTile` + 裸 `ExpansionTile` + 单色补丁——
/// 同一类数据两种样子。统一到这里。
library;

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../tokens/og_l_font.dart';
import '../../tokens/og_l_icons.dart';
import '../../tokens/og_l_radius.dart';
import '../../tokens/og_l_space.dart';
import '../rows/og_l_list.dart';

/// 变更文件行：无补丁时只是一行（`OgLListRow`），有补丁时可展开看分色 diff。
class OgLDiffFileTile extends StatelessWidget {
  /// 创建。
  const OgLDiffFileTile({
    required this.name,
    required this.subtitle,
    this.patch,
    super.key,
  });

  /// 文件名。
  final String name;

  /// 副标题（状态 · +增 / -删）。
  final String subtitle;

  /// 补丁文本（null / 空白 = 无补丁，不可展开）。
  final String? patch;

  @override
  Widget build(BuildContext context) {
    final String? p = patch;
    if (p == null || p.trim().isEmpty) {
      return OgLListRow(
        leading: const OgLTonalIcon(OgLIcons.descriptionOutlined,
            size: OgLIconSize.avatar),
        title: name,
        titleMono: true,
        subtitle: subtitle,
      );
    }
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: OgLRadius.cMd),
      child: ExpansionTile(
        leading: const OgLTonalIcon(OgLIcons.descriptionOutlined,
            size: OgLIconSize.avatar),
        title: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontFamily: kOglMonoFamily,
            fontWeight: FontWeight.w500,
          ),
        ),
        subtitle: Text(subtitle),
        childrenPadding:
            const EdgeInsets.fromLTRB(OgLSpace.lg, 0, OgLSpace.lg, OgLSpace.lg),
        children: <Widget>[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(OgLSpace.md),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: OgLRadius.cSm,
            ),
            child: _OgLPatchView(patch: p),
          ),
        ],
      ),
    );
  }
}

/// 分色补丁：`+` 绿 / `-` 红 / `@@` 强调色 / 其余跟随主题。
class _OgLPatchView extends StatelessWidget {
  const _OgLPatchView({required this.patch});

  final String patch;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final OgLSemanticColors sem =
        Theme.of(context).extension<OgLSemanticColors>()!;
    const TextStyle base =
        TextStyle(fontFamily: kOglMonoFamily, fontSize: OgLFont.monoSm);
    final List<TextSpan> spans = <TextSpan>[];
    for (final String line in patch.split('\n')) {
      Color color = scheme.onSurface;
      if (line.startsWith('+')) {
        color = sem.success;
      } else if (line.startsWith('-')) {
        color = scheme.error;
      } else if (line.startsWith('@@')) {
        color = scheme.primary;
      }
      spans.add(
        TextSpan(
          text: '$line\n',
          style: base.copyWith(color: color),
        ),
      );
    }
    return SelectableText.rich(TextSpan(children: spans));
  }
}
