/// L3 展示级 · 下载页顶部的「运行告警条」（`IxNotificationCenter` 的渲染者）。
///
/// 审计 A #7：下载通知的**投递端**（`ix_download.dart` 的 5 处
/// `notifications.push`）早已存在，但 `IxNotificationCenter` 没有任何渲染者，
/// 注释承诺的「离开下载页仍可见」并不成立。本组件把通知中心最新的 3 条渲染
/// 成可关闭的行，并把关闭接回 `dismiss(id)`（`dismissible == false` 的安全
/// 告警不给关闭按钮 —— 与域层的不可关语义一致）。
///
/// 放在 pages 下（不属于 view）：它要读 `SurfaceBridge.domain.notifications`，
/// 而 view 层禁止使用业务面符号（surface_audit R2）。通知中心本体不外泄（
/// `types.dart` 只导出数据形状 `IxNotification` / `IxNotificationLevel`），
/// 组件只经 `listen` / `itemsOf` / `onDismiss` 三个参数与它协作。
library;

import 'package:flutter/material.dart';

import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';

/// 运行告警条（无条目时零高度）。
class IxNoticeStrip extends StatelessWidget {
  /// 创建告警条。
  ///
  /// [listenable] 变化即重建；[itemsOf] 返回当前快照（新→旧）；关闭按钮调
  /// [onDismiss] 并把条目 id 回传。
  const IxNoticeStrip({
    required Listenable listenable,
    required List<IxNotification> Function() itemsOf,
    required void Function(String id) onDismiss,
    super.key,
  })  : _listenable = listenable,
        _itemsOf = itemsOf,
        _onDismiss = onDismiss;

  /// 生产路径：接 `SurfaceBridge`，通知中心取自 `surface.domain.notifications`。
  ///
  /// ★ 不显式标注服务类型 —— 页面只经桥取用，不得自行构造通知中心。
  factory IxNoticeStrip.of(SurfaceBridge surface, {Key? key}) {
    final center = surface.domain.notifications;
    return IxNoticeStrip(
      listenable: center,
      itemsOf: () => center.items,
      onDismiss: center.dismiss,
      key: key,
    );
  }

  final Listenable _listenable;
  final List<IxNotification> Function() _itemsOf;
  final void Function(String id) _onDismiss;

  /// 最多展示条数（治「刷屏」：更早的条目仍留在通知中心里）。
  static const int maxVisible = 3;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _listenable,
      builder: (BuildContext context, Widget? _) {
        final List<IxNotification> items = _itemsOf();
        if (items.isEmpty) {
          return const SizedBox.shrink();
        }
        final ThemeData theme = Theme.of(context);
        final List<IxNotification> shown =
            items.take(maxVisible).toList(growable: false);
        return Material(
          color: theme.colorScheme.surfaceContainerLow,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final IxNotification item in shown)
                _row(context, theme, item),
            ],
          ),
        );
      },
    );
  }

  /// 条目标题的当前语言文案。
  ///
  /// ★ 审计 A#22：域层不依赖 i18n，只推 `titleKey`（键）+ 中文兜底 [title]；
  ///   这里按当前语言解析键，解析不出来（原样返回 key）就回退到兜底文案。
  static String _titleOf(IxNotification item) {
    final String? key = item.titleKey;
    if (key == null || key.isEmpty) {
      return item.title;
    }
    final String localized = OgLI18n.instance.t('common', key);
    return localized == key ? item.title : localized;
  }

  Widget _row(BuildContext context, ThemeData theme, IxNotification item) {
    // 语义色：danger → error（红）/ warning → tertiary（需知情）/ info → primary。
    final Color tone = switch (item.level) {
      IxNotificationLevel.danger => theme.colorScheme.error,
      IxNotificationLevel.warning => theme.colorScheme.tertiary,
      IxNotificationLevel.info => theme.colorScheme.primary,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: OgLSpace.lg,
        vertical: OgLSpace.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: OgLSpace.xxs),
            child: Container(
              width: OgLSpace.sm,
              height: OgLSpace.sm,
              decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: OgLSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _titleOf(item),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(color: tone),
                ),
                Text(
                  item.message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (item.dismissible)
            IconButton(
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              icon: Icon(
                OgLIcons.close,
                size: OgLIconSize.sm,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              onPressed: () => _onDismiss(item.id),
            ),
        ],
      ),
    );
  }
}
