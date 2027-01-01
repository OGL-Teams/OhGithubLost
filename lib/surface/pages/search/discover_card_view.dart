/// L3 展示级 · 发现页卡片的渲染层（`lib/surface/pages/search/`）。
///
/// 三类卡片统一「圆角承载面（`Card` + `OgLRadius.cLg`）→ 标题（≤2 行）→
/// 摘要 → meta」的版式：
///
/// - 推荐仓库：直接委托 `search_shared.dart` 的 `OgLSearchRepoCard`
///   （README 折叠 / ★ 紧凑记法 / 语言色点 / 版本号逻辑零迁移）；
/// - 动态：未读点 + 标题 + 「仓库 · 类型」 + 相对时间；
/// - Issues：状态徽标（`final Color stateColor`）+ 标题 + meta `Wrap` + 评论数。
///
/// 全部走 `theme.textTheme` / `theme.colorScheme`，不硬编码颜色与字号；
/// 卡片内**没有固定高度的文本容器**，meta 行用 `Wrap`（320dp / 3.2× 不溢出）。
library;

import 'package:flutter/material.dart';

import '../../types.dart';
import '../../view/motion/animations.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_radius.dart';
import '../../view/tokens/og_l_space.dart';
import 'discover_card.dart';
import 'search_shared.dart';

/// 一张发现卡片：按 [DiscoverCard.kind] 分发渲染。
class DiscoverCardView extends StatelessWidget {
  /// 创建卡片视图。
  const DiscoverCardView({
    required this.card,
    required this.onOpen,
    required this.onActions,
    super.key,
  });

  /// 卡片数据。
  final DiscoverCard card;

  /// 点击（打开）。
  final VoidCallback onOpen;

  /// 长按 / 更多操作。
  final VoidCallback onActions;

  @override
  Widget build(BuildContext context) {
    switch (card.kind) {
      case DiscoverCardKind.repo:
        final GhRepo repo = card.source! as GhRepo;
        return OgLSearchRepoCard(
          key: ValueKey<String>(card.key),
          repo: repo,
          excerpt: card.excerpt,
          version: card.version,
          onOpen: (GhRepo repo) async {
            onOpen();
          },
          onActions: (BuildContext sheetContext, GhRepo repo) async {
            onActions();
          },
        );
      case DiscoverCardKind.feed:
        return _FeedCard(card: card, onOpen: onOpen, onLongPress: onActions);
      case DiscoverCardKind.issue:
        return _IssueCard(card: card, onOpen: onOpen, onLongPress: onActions);
    }
  }
}

/// 卡片承载面：圆角 `Card` + 按压缩放 + 水波，全部走主题（无裸色值）。
class _CardShell extends StatelessWidget {
  const _CardShell({
    required this.child,
    required this.onTap,
    required this.onLongPress,
  });

  final Widget child;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: OgLRadius.cLg),
      // 水波纹必须同圆角裁剪，否则按下时方角溢出卡片轮廓。
      clipBehavior: Clip.antiAlias,
      child: OgLPressScale(
        onTap: onTap,
        onLongPress: onLongPress,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(OgLSpace.md),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// 动态卡：未读点 + 标题 + 「仓库 · 类型」 + 相对时间。
class _FeedCard extends StatelessWidget {
  const _FeedCard({
    required this.card,
    required this.onOpen,
    required this.onLongPress,
  });

  final DiscoverCard card;
  final VoidCallback onOpen;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String time = ogLSearchRelativeTime(card.timeIso);
    final List<String> labelParts = <String>[
      card.title,
      if (card.body.isNotEmpty) card.body,
      if (time.isNotEmpty) time,
    ];
    return Semantics(
      button: true,
      label: labelParts.join(', '),
      onTap: onOpen,
      excludeSemantics: true,
      child: _CardShell(
        onTap: onOpen,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // 未读点：与仓库卡一致用 primary 色圆点（不写死颜色）。
                if (card.unread)
                  Padding(
                    padding: const EdgeInsets.only(
                      top: OgLSpace.xxs,
                      right: OgLSpace.xxs,
                    ),
                    child: Icon(
                      OgLIcons.circle,
                      size: OgLIconSize.sm,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                Expanded(
                  child: Text(
                    card.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            if (card.body.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: OgLSpace.xxs),
                child: Text(
                  card.body,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (time.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: OgLSpace.sm),
                child: Text(
                  time,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Issues 卡：状态徽标 + 标题 + meta `Wrap` + 评论数。
class _IssueCard extends StatelessWidget {
  const _IssueCard({
    required this.card,
    required this.onOpen,
    required this.onLongPress,
  });

  final DiscoverCard card;
  final VoidCallback onOpen;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // 状态色（closed = 次要色，open = 主色），供徽标取用；无裸色值。
    final Color stateColor = card.stateClosed
        ? theme.colorScheme.secondaryContainer
        : theme.colorScheme.primaryContainer;
    final String label = <String>[
      card.stateLabel,
      card.title,
      ...card.meta,
    ].where((String part) => part.isNotEmpty).join(', ');
    return Semantics(
      button: true,
      label: label,
      onTap: onOpen,
      excludeSemantics: true,
      child: _CardShell(
        onTap: onOpen,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // 状态徽标：文字 + 容器色底，全部取自 colorScheme。
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: OgLSpace.sm,
                      vertical: OgLSpace.xxs,
                    ),
                    decoration: BoxDecoration(
                      color: stateColor,
                      borderRadius: OgLRadius.cXs,
                    ),
                    child: Text(
                      card.stateLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: card.stateClosed
                            ? theme.colorScheme.onSecondaryContainer
                            : theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: OgLSpace.sm),
                Expanded(
                  child: Text(
                    card.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            if (card.meta.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: OgLSpace.xxs),
                child: Wrap(
                  spacing: OgLSpace.sm,
                  runSpacing: OgLSpace.xxs,
                  children: <Widget>[
                    for (final String part in card.meta)
                      if (part.isNotEmpty)
                        Text(
                          part,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: OgLSpace.sm),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    OgLIcons.chatBubbleOutline,
                    size: OgLIconSize.sm,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: OgLSpace.xxs),
                  Text(
                    '${card.comments}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
