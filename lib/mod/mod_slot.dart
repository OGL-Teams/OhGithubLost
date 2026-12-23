/// L2 领域级 · Mod UI slot 贡献注册表（`ModSlotRegistry`）。
///
/// ## 为什么是「数据树」而不是 Widget
/// `mod` 层不得依赖 Flutter（`tool/arch_audit.py` 的 mod 矩阵禁 `surface`；
/// 计划 §5.5 的验收还要求 `lib/mod` 内不出现任何 Flutter 类型 / UI 上下文对象）。
/// 因此 Mod 只能贡献一棵**可序列化的描述树**（`Map<String, Object?>`），
/// 由展示层的 `mod_ui_bridge` 渲染并套上宿主 chrome——依赖方向反转由本表完成。
///
/// ## 描述树语法（仅 7 种节点，未知节点在展示层渲染占位并记 `OGL-MOD-603`）
/// ```
/// {'type': 'column' | 'row', 'children': [<node>, ...]}
/// {'type': 'text', 'text': '<i18n key 或字面量>', 'i18nKey': true?}
/// {'type': 'button', 'label': '<字面量>',
///  'action': {'action': 'openUrl', 'url': 'https://...'}
///           | {'action': 'log', 'message': '<字面量>'}}
/// {'type': 'icon', 'name': '<语义图标名>'}
/// {'type': 'spacer', 'size': <num>?}
/// {'type': 'divider'}
/// ```
///
/// 校验硬上限：深度 ≤ 8（根为第 1 层）、节点总数 ≤ 200、文本 ≤ 200 字、
/// 每类节点只允许出现上表列出的属性键（多余键一律拒绝，防夹带）。
library;

import 'mod_manifest.dart';

/// Mod 可贡献的 slot id（**已登记 slot** 的唯一来源）。
abstract final class ModSlotId {
  /// 仓库页头部。
  static const String repoHeader = 'repo.header';

  /// 设置页分区。
  static const String settingsSection = 'settings.section';

  /// 首页页脚。
  static const String homeFooter = 'home.footer';

  /// 全部已登记 slot id。
  static const List<String> all = <String>[
    repoHeader,
    settingsSection,
    homeFooter,
  ];

  /// 该 slot id 是否已登记。
  static bool isKnown(String slotId) => all.contains(slotId);
}

/// 一条 Mod 对某个 slot 的贡献（不可变；[node] 是待校验的描述树根）。
class ModSlotContribution {
  /// 创建贡献。
  const ModSlotContribution({
    required this.modId,
    required this.slotId,
    required this.id,
    required this.node,
  });

  /// 贡献来源 Mod 标识（`ModManifest.id` 语法）。
  final String modId;

  /// 目标 slot（必须是 [ModSlotId.all] 之一）。
  final String slotId;

  /// 贡献 id（在 `modId + slotId` 内唯一）。
  final String id;

  /// 描述树根节点（`Map<String, Object?>`；注册时由注册表校验）。
  final Map<String, Object?> node;

  /// 去重键（`slotId/modId/id`）。
  String get key => '$slotId/$modId/$id';

  @override
  String toString() => 'ModSlotContribution($key)';
}

/// slot 贡献注册表（纯 Dart；可注入实例，亦可经 [instance] 共享）。
class ModSlotRegistry {
  /// 创建注册表。
  ModSlotRegistry();

  /// 进程级默认实例（由展示层在装配时读取）。
  static final ModSlotRegistry instance = ModSlotRegistry();

  /// 节点类型白名单。
  static const Set<String> allowedNodeTypes = <String>{
    'text',
    'row',
    'column',
    'button',
    'icon',
    'spacer',
    'divider',
  };

  /// 节点深度上限（根为第 1 层）。
  static const int maxDepth = 8;

  /// 单条贡献的节点总数上限。
  static const int maxNodes = 200;

  /// 文本 / 标签 / 消息的最大字符数。
  static const int maxTextLength = 200;

  static final RegExp _i18nKeyPattern = RegExp(r'^[a-z0-9_]+(\.[a-z0-9_]+)+$');

  final Map<String, ModSlotContribution> _byKey =
      <String, ModSlotContribution>{};

  /// 已注册贡献数。
  int get length => _byKey.length;

  /// 注册一条贡献；合法性校验不通过、重复键或 slot 未登记时返回 `false`，
  /// 且不改动已有登记（先到先得，重复不覆盖）。
  bool register(ModSlotContribution contribution) {
    if (!ModManifest.isValidId(contribution.modId)) {
      return false;
    }
    if (!ModManifest.isValidId(contribution.id)) {
      return false;
    }
    if (!ModSlotId.isKnown(contribution.slotId)) {
      return false;
    }
    final String? error = validateNode(contribution.node);
    if (error != null) {
      return false;
    }
    if (_byKey.containsKey(contribution.key)) {
      return false;
    }
    _byKey[contribution.key] = contribution;
    return true;
  }

  /// 移除某个 Mod 的全部贡献（卸载即净）；有移除返回 `true`。
  bool unregisterMod(String modId) {
    final List<String> keys = <String>[
      for (final ModSlotContribution c in _byKey.values)
        if (c.modId == modId) c.key,
    ];
    for (final String key in keys) {
      _byKey.remove(key);
    }
    return keys.isNotEmpty;
  }

  /// 某个 slot 的全部贡献（按 `modId` → `id` 稳定升序；无则空列表）。
  List<ModSlotContribution> contributionsOf(String slotId) {
    final List<ModSlotContribution> out = <ModSlotContribution>[
      for (final ModSlotContribution c in _byKey.values)
        if (c.slotId == slotId) c,
    ];
    out.sort((ModSlotContribution a, ModSlotContribution b) {
      final int byMod = a.modId.compareTo(b.modId);
      if (byMod != 0) {
        return byMod;
      }
      return a.id.compareTo(b.id);
    });
    return List<ModSlotContribution>.unmodifiable(out);
  }

  /// 清空全部贡献（测试 / 重载用）。
  void clear() {
    _byKey.clear();
  }

  /// 校验一棵描述树；合法返回 `null`，否则返回可读原因（永不抛出）。
  static String? validateNode(Object? node) {
    try {
      final int count = _checkNode(node, 1);
      if (count > maxNodes) {
        return '节点数 $count 超过上限 $maxNodes';
      }
      return null;
    } on _SlotError catch (error) {
      return error.message;
    } catch (_) {
      return '描述树结构非法';
    }
  }

  /// 递归校验：返回累计节点数；遇到非法节点用 [_SlotError] 中断。
  static int _checkNode(Object? raw, int depth) {
    if (raw is! Map<Object?, Object?>) {
      throw const _SlotError('节点必须是 Map');
    }
    if (depth > maxDepth) {
      throw const _SlotError('节点深度超过上限 $maxDepth');
    }
    final Object? rawType = raw['type'];
    if (rawType is! String || !allowedNodeTypes.contains(rawType)) {
      throw const _SlotError('未知节点类型');
    }
    int count = 1;
    switch (rawType) {
      case 'row':
      case 'column':
        _requireKeys(raw, const <String>{'type', 'children'});
        final Object? rawChildren = raw['children'];
        if (rawChildren is! List<Object?>) {
          throw _SlotError('$rawType 节点缺少 children 列表');
        }
        if (rawChildren.isEmpty) {
          throw _SlotError('$rawType 节点 children 不能为空');
        }
        for (final Object? child in rawChildren) {
          count += _checkNode(child, depth + 1);
          if (count > maxNodes) {
            throw const _SlotError('节点数超过上限 $maxNodes');
          }
        }
        return count;
      case 'text':
        _requireKeys(raw, const <String>{'type', 'text', 'i18nKey'});
        _requireText(raw['text'], 'text 字段');
        if (raw['i18nKey'] == true) {
          final String text = raw['text']! as String;
          if (!_i18nKeyPattern.hasMatch(text)) {
            throw const _SlotError('text 不是合法 i18n key');
          }
        } else if (raw['i18nKey'] != null && raw['i18nKey'] != false) {
          throw const _SlotError('i18nKey 必须是 bool');
        }
        return count;
      case 'button':
        _requireKeys(raw, const <String>{'type', 'label', 'action'});
        _requireText(raw['label'], 'label 字段');
        _checkAction(raw['action']);
        return count;
      case 'icon':
        _requireKeys(raw, const <String>{'type', 'name'});
        _requireText(raw['name'], 'name 字段');
        return count;
      case 'spacer':
        _requireKeys(raw, const <String>{'type', 'size'});
        final Object? size = raw['size'];
        if (size != null && (size is! num || size <= 0)) {
          throw const _SlotError('spacer.size 必须是正数');
        }
        return count;
      case 'divider':
        _requireKeys(raw, const <String>{'type'});
        return count;
      default:
        throw const _SlotError('未知节点类型');
    }
  }

  static void _requireKeys(Map<Object?, Object?> node, Set<String> allowed) {
    for (final Object? key in node.keys) {
      if (key is! String || !allowed.contains(key)) {
        throw const _SlotError('节点含未允许的属性键');
      }
    }
  }

  static void _requireText(Object? value, String field) {
    if (value is! String) {
      throw _SlotError('$field 必须是字符串');
    }
    if (value.isEmpty || value.length > maxTextLength) {
      throw _SlotError('$field 长度必须在 1..$maxTextLength 之间');
    }
  }

  static void _checkAction(Object? raw) {
    if (raw is! Map<Object?, Object?>) {
      throw const _SlotError('action 必须是 Map');
    }
    final Object? action = raw['action'];
    if (action == 'openUrl') {
      _requireKeys(raw, const <String>{'action', 'url'});
      final Object? url = raw['url'];
      if (url is! String || !url.startsWith('https://') || url.length > 500) {
        throw const _SlotError('openUrl.url 只允许 https:// 且 ≤500 字符');
      }
      return;
    }
    if (action == 'log') {
      _requireKeys(raw, const <String>{'action', 'message'});
      _requireText(raw['message'], 'log.message');
      return;
    }
    throw const _SlotError('action 只允许 openUrl / log');
  }
}

/// 内部校验中断（不导出）。
class _SlotError implements Exception {
  const _SlotError(this.message);

  final String message;

  @override
  String toString() => 'ModSlotError($message)';
}
