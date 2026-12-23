/// L3 展示级 · **Mod UI slot 渲染桥**（描述树 → Widget）。
///
/// Mod 层只贡献可序列化的描述树（`lib/mod/mod_slot.dart` 校验深度/节点/文本上限），
/// 渲染与宿主 chrome 全部在展示层完成 —— 依赖方向反转，Mod 永远拿不到 `BuildContext`。
///
/// 安全约定：
/// - 图标只认白名单（未知名字回落 [OgLIcons.infoOutline]），不接受任意 codePoint；
/// - 按钮动作只通过 [onAction] 回调交给宿主（`openUrl` 的 https 校验在注册表已做）；
/// - 文本若声明 `i18nKey: true` 则按 `分片.键` 解析（失败回落字面量）；
/// - 递归深度上限 [kOgLModNodeMaxDepth]（与注册表上限一致，防御性兜底）。
library;

import 'package:flutter/material.dart';

import '../../core/i18n/og_l_i18n.dart';
import '../tokens/og_l_icons.dart';
import '../tokens/og_l_radius.dart';
import '../tokens/og_l_space.dart';

/// 描述树最大渲染深度（与 `ModSlotRegistry` 校验上限一致）。
const int kOgLModNodeMaxDepth = 8;

/// Mod 描述树图标白名单。
abstract final class OgLModIconMap {
  /// 名称 → 语义图标；未知名称一律回落 [OgLIcons.infoOutline]。
  static IconData resolve(String? name) {
    switch (name) {
      case 'star':
        return OgLIcons.star;
      case 'code':
        return OgLIcons.code;
      case 'link':
        return OgLIcons.link;
      case 'folder':
        return OgLIcons.folderOutlined;
      case 'description':
        return OgLIcons.descriptionOutlined;
      case 'label':
        return OgLIcons.labelOutline;
      case 'info':
        return OgLIcons.infoOutline;
      default:
        return OgLIcons.infoOutline;
    }
  }
}

/// 渲染一条 Mod 贡献（描述树根节点）。
class OgLModSlotNodeView extends StatelessWidget {
  /// 创建渲染器。
  const OgLModSlotNodeView({
    required this.node,
    this.onAction,
    this.depth = 1,
    super.key,
  });

  /// 描述树节点。
  final Map<String, Object?> node;

  /// 动作回调（`{'action': 'openUrl', 'url': ...}` / `{'action': 'log', ...}`）。
  final void Function(Map<String, Object?> action)? onAction;

  /// 当前深度（根为 1）。
  final int depth;

  @override
  Widget build(BuildContext context) {
    if (depth > kOgLModNodeMaxDepth) {
      return const SizedBox.shrink();
    }
    final ThemeData theme = Theme.of(context);
    final Object? type = node['type'];
    switch (type) {
      case 'column':
      case 'row':
        final List<Widget> children = <Widget>[
          for (final Object? child
              in (node['children'] as List<Object?>? ?? const <Object?>[]))
            if (child is Map<Object?, Object?>)
              OgLModSlotNodeView(
                node: Map<String, Object?>.from(child),
                onAction: onAction,
                depth: depth + 1,
              ),
        ];
        if (type == 'row') {
          return Wrap(
            spacing: OgLSpace.sm,
            runSpacing: OgLSpace.xxs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: children,
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: children,
        );
      case 'text':
        final Object? keyFlag = node['i18nKey'];
        final String raw = '${node['text'] ?? ''}';
        final String text = keyFlag == true ? _resolveI18n(raw) : raw;
        return Text(
          text,
          style: theme.textTheme.bodyMedium,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
        );
      case 'button':
        final String label = '${node['label'] ?? ''}';
        final Map<String, Object?>? action =
            node['action'] is Map<Object?, Object?>
                ? Map<String, Object?>.from(
                    node['action']! as Map<Object?, Object?>)
                : null;
        return FilledButton.tonal(
          onPressed: (action == null || onAction == null)
              ? null
              : () => onAction!(action),
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        );
      case 'icon':
        return Icon(OgLModIconMap.resolve(node['name'] as String?));
      case 'spacer':
        final Object? size = node['size'];
        final double height = size is num
            ? size.toDouble().clamp(OgLSpace.xxs, OgLSpace.xl)
            : OgLSpace.sm;
        return SizedBox(height: height);
      case 'divider':
        return const Divider(height: 1);
      default:
        // 未知节点：渲染轻量占位（注册表校验已拒绝未知类型，防御性兜底）。
        return const SizedBox.shrink();
    }
  }

  static String _resolveI18n(String raw) {
    final int dot = raw.indexOf('.');
    if (dot <= 0 || dot >= raw.length - 1) {
      return raw;
    }
    try {
      return OgLI18n.instance.t(raw.substring(0, dot), raw.substring(dot + 1));
    } catch (_) {
      return raw;
    }
  }
}

/// 渲染某个 slot 的全部贡献（节点快照来自 `SurfaceBridge.modSlotNodes`）。
class OgLModSlotView extends StatelessWidget {
  /// 创建视图。
  const OgLModSlotView({
    required this.nodes,
    this.onAction,
    super.key,
  });

  /// 节点快照（每项 `{'id','modId','node'}`）。
  final List<Map<String, Object?>> nodes;

  /// 动作回调。
  final void Function(Map<String, Object?> action)? onAction;

  @override
  Widget build(BuildContext context) {
    if (nodes.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final Map<String, Object?> entry in nodes)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: OgLSpace.lg,
              vertical: OgLSpace.md,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: OgLRadius.cMd,
                color: Theme.of(context).colorScheme.surfaceContainerLow,
              ),
              child: Padding(
                padding: const EdgeInsets.all(OgLSpace.md),
                child: OgLModSlotNodeView(
                  node: entry['node'] is Map<Object?, Object?>
                      ? Map<String, Object?>.from(
                          entry['node']! as Map<Object?, Object?>)
                      : const <String, Object?>{},
                  onAction: onAction,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
