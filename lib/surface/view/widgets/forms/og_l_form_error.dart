/// L3-view · 表单错误卡片（统一错误呈现）。
///
/// 此前 `new_repo` / `new_issue` / `new_release` / `login` 各自复制一份
/// 「errorContainer 底色 Card + 纯文字」；样式相同、却四处独立维护。
/// 收敛后：错误一律「图标 + 文案」成对出现，颜色走 ColorScheme。
library;

import 'package:flutter/material.dart';

import '../../tokens/og_l_icons.dart';
import '../../tokens/og_l_radius.dart';
import '../../tokens/og_l_space.dart';

/// 表单错误卡片。
class OgLFormErrorCard extends StatelessWidget {
  /// 创建。
  const OgLFormErrorCard(this.message, {super.key});

  /// 已本地化的错误文案。
  final String message;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    // 读屏播报：错误卡片出现即朗读（一处改，六页受益）。
    return Semantics(
      liveRegion: true,
      container: true,
      child: Card(
        shape: const RoundedRectangleBorder(borderRadius: OgLRadius.cMd),
        color: scheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(OgLSpace.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                OgLIcons.errorOutline,
                size: OgLIconSize.md,
                color: scheme.onErrorContainer,
              ),
              const SizedBox(width: OgLSpace.sm),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
