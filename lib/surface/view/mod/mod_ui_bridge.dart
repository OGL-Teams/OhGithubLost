/// L3 展示级 · **Mod UI slot 渲染桥**（描述树 → Widget）。
///
/// Mod 层只贡献可序列化的描述树（`lib/mod/mod_slot.dart` 校验深度/节点/文本上限），
/// 渲染与宿主 chrome 全部在展示层完成 —— 依赖方向反转，Mod 永远拿不到 `BuildContext`。
///
/// 安全约定：
/// - 图标只认白名单（未知名字回落 [OgLIcons.infoOutline]），不接受任意 codePoint；
/// - 按钮动作只通过 [onAction] 回调交给宿主（`openUrl` 的 https 校验在注册表已做）；
/// - 文本**只有**声明 `i18nKey: true` 才查表（`分片.键` 或 `i18n:分片:键`；
///   失败回落字面量）—— 注册表只认可 `i18nKey: true` 的文本，桥不擅自翻译
///   纯字面量（★ 审计 b3b #26）；
/// - 递归深度上限 [kOgLModNodeMaxDepth]（与注册表上限一致，防御性兜底）。
library;

import 'package:flutter/material.dart';

import '../../../kernel/log/og_l_log_file.dart';
import '../../core/i18n/og_l_i18n.dart';
import '../tokens/og_l_icons.dart';
import '../tokens/og_l_radius.dart';
import '../tokens/og_l_space.dart';

/// 描述树最大渲染深度（与 `ModSlotRegistry` 校验上限一致）。
const int kOgLModNodeMaxDepth = 8;

/// Mod 描述树图标白名单。
abstract final class OgLModIconMap {
  /// 白名单名称集合（与 [resolve] 的 switch 一一对应）。
  static const Set<String> names = <String>{
    'star',
    'code',
    'link',
    'folder',
    'description',
    'label',
    'info',
  };

  /// 是否为白名单图标名。
  static bool isKnown(String? name) => name != null && names.contains(name);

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
        final String raw = '${node['text'] ?? ''}';
        // ★ 审计 b3b #26：只有声明 `i18nKey: true` 的文本才查表。此前
        //   `raw.startsWith('i18n:')` 也会自动翻译 —— 与注册表的校验口径
        //   不一致：Mod 提交以 `i18n:` 开头的**纯字面量**会被擅自改写。
        final bool asKey = node['i18nKey'] == true;
        final String text = asKey ? _resolveI18n(raw) : raw;
        return Text(
          text,
          style: theme.textTheme.bodyMedium,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
        );
      case 'button':
        final String label = '${node['label'] ?? ''}';
        final Map<String, Object?>? action = _allowedAction(node['action']);
        return FilledButton.tonal(
          onPressed: (action == null || onAction == null)
              ? null
              : () => onAction!(action),
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        );
      case 'icon':
        final String? iconName = node['name'] as String?;
        if (!OgLModIconMap.isKnown(iconName)) {
          // ★ 审计 b3b #27：未登记的图标名此前静默回落 info 图标、不留痕 ——
          //   Mod 作者无从发现写错了名字（与未知节点同口径记事件码）。
          OgLLogFile.line(
            'MOD',
            '[OGL-MOD-603] 未登记的图标名已回落默认图标：name=$iconName',
            level: 'WARN',
          );
        }
        return Icon(OgLModIconMap.resolve(iconName));
      case 'spacer':
        final Object? size = node['size'];
        final double height = size is num
            ? size.toDouble().clamp(OgLSpace.xxs, OgLSpace.xl)
            : OgLSpace.sm;
        return SizedBox(height: height);
      case 'divider':
        return const Divider(height: 1);
      default:
        // 未知节点：记事件码 OGL-MOD-603 并渲染零占位（注册表校验已拒绝未知类型，防御性兜底）。
        OgLLogFile.line(
          'MOD',
          '[OGL-MOD-603] 未知描述树节点已忽略：type=$type',
          level: 'WARN',
        );
        return const SizedBox.shrink();
    }
  }

  /// 动作白名单（与 `ModSlotRegistry._checkAction` 同规则；注册表已校验，
  /// 这里再挡一层，防手工构造的节点绕过注册表直接触发动作）。
  static Map<String, Object?>? _allowedAction(Object? raw) {
    if (raw is! Map<Object?, Object?>) {
      return null;
    }
    try {
      final Map<String, Object?> action = Map<String, Object?>.from(raw);
      final Object? kind = action['action'];
      if (kind == 'openUrl') {
        final Object? url = action['url'];
        if (url is String && url.startsWith('https://') && url.length <= 500) {
          return action;
        }
        return null;
      }
      if (kind == 'log') {
        final Object? message = action['message'];
        if (message is String && message.isNotEmpty && message.length <= 200) {
          return action;
        }
        return null;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 解析文本：`i18n:shard:key` 前缀或 `shard.key`（`i18nKey: true`）。
  /// 查不到（返回键名）或解析失败一律回落原字面量。
  static String _resolveI18n(String raw) {
    if (raw.startsWith('i18n:')) {
      final List<String> parts = raw.split(':');
      if (parts.length == 3 && parts[1].isNotEmpty && parts[2].isNotEmpty) {
        return _lookup(parts[1], parts[2], raw);
      }
      return raw;
    }
    final int dot = raw.indexOf('.');
    if (dot <= 0 || dot >= raw.length - 1) {
      return raw;
    }
    return _lookup(raw.substring(0, dot), raw.substring(dot + 1), raw);
  }

  static String _lookup(String shard, String key, String fallback) {
    try {
      final String value = OgLI18n.instance.t(shard, key);
      return value.isEmpty || value == key ? fallback : value;
    } catch (_) {
      return fallback;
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
