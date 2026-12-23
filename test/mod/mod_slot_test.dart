/// L2 领域级 · Mod UI slot 贡献注册表测试（合法性 / 深度 / 节点数 / 动作白名单 / 排序去重）。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/mod/mod_slot.dart';

Map<String, Object?> _text(String value) =>
    <String, Object?>{'type': 'text', 'text': value};

Map<String, Object?> _button(Map<String, Object?> action) => <String, Object?>{
      'type': 'button',
      'label': '打开',
      'action': action,
    };

Map<String, Object?> _nested(int depth) {
  Map<String, Object?> node = _text('leaf');
  for (int i = 1; i < depth; i++) {
    node = <String, Object?>{
      'type': 'column',
      'children': <Object?>[node],
    };
  }
  return node;
}

Map<String, Object?> _wide(int children) => <String, Object?>{
      'type': 'row',
      'children': <Object?>[
        for (int i = 0; i < children; i++) _text('item $i'),
      ],
    };

ModSlotContribution _contribution({
  String modId = 'com.example.alpha',
  String slotId = ModSlotId.repoHeader,
  String id = 'main',
  Map<String, Object?>? node,
}) =>
    ModSlotContribution(
      modId: modId,
      slotId: slotId,
      id: id,
      node: node ?? _text('depgraph.title'),
    );

void main() {
  group('ModSlotRegistry 合法注册', () {
    test('合法贡献注册成功并可按键取出', () {
      final ModSlotRegistry registry = ModSlotRegistry();
      final ModSlotContribution c = _contribution();

      expect(registry.register(c), isTrue);
      expect(registry.length, 1);
      final List<ModSlotContribution> out =
          registry.contributionsOf(ModSlotId.repoHeader);
      expect(out.length, 1);
      expect(out.first.modId, 'com.example.alpha');
      expect(out.first.id, 'main');
      expect(out.first.key, 'repo.header/com.example.alpha/main');
      expect(registry.contributionsOf(ModSlotId.homeFooter), isEmpty);
    });

    test('全部 7 类节点与两类动作都能通过校验', () {
      final ModSlotRegistry registry = ModSlotRegistry();
      final Map<String, Object?> tree = <String, Object?>{
        'type': 'column',
        'children': <Object?>[
          _text('depgraph.header'),
          <String, Object?>{
            'type': 'text',
            'text': 'depgraph.key',
            'i18nKey': true
          },
          <String, Object?>{'type': 'icon', 'name': 'depgraph'},
          <String, Object?>{'type': 'spacer', 'size': 8},
          <String, Object?>{'type': 'divider'},
          _button(<String, Object?>{
            'action': 'openUrl',
            'url': 'https://example.com/depgraph',
          }),
          _button(<String, Object?>{'action': 'log', 'message': 'clicked'}),
        ],
      };

      expect(registry.register(_contribution(node: tree)), isTrue);
      expect(registry.contributionsOf(ModSlotId.repoHeader).length, 1);
    });
  });

  group('ModSlotRegistry 拒绝非法贡献', () {
    test('未知 slotId 被拒绝（slot 必须先登记）', () {
      final ModSlotRegistry registry = ModSlotRegistry();

      expect(
        registry.register(_contribution(slotId: 'evil.slot')),
        isFalse,
      );
      expect(registry.length, 0);
      expect(registry.contributionsOf('evil.slot'), isEmpty);
      expect(ModSlotId.isKnown('evil.slot'), isFalse);
      expect(ModSlotId.all.length, 3);
    });

    test('节点深度：8 层接受、9 层拒绝', () {
      final ModSlotRegistry registry = ModSlotRegistry();

      expect(
          registry.register(_contribution(id: 'd8', node: _nested(8))), isTrue);
      expect(registry.register(_contribution(id: 'd9', node: _nested(9))),
          isFalse);
      expect(registry.length, 1);
      expect(ModSlotRegistry.maxDepth, 8);
    });

    test('节点数：200 接受、202 拒绝', () {
      final ModSlotRegistry registry = ModSlotRegistry();

      expect(registry.register(_contribution(id: 'w199', node: _wide(199))),
          isTrue);
      expect(registry.register(_contribution(id: 'w201', node: _wide(201))),
          isFalse);
      expect(registry.length, 1);
      expect(ModSlotRegistry.maxNodes, 200);
    });

    test('按钮动作白名单：只允许 https openUrl 与 log message', () {
      final ModSlotRegistry registry = ModSlotRegistry();
      final Map<String, Map<String, Object?>> badActions =
          <String, Map<String, Object?>>{
        'http': <String, Object?>{
          'action': 'openUrl',
          'url': 'http://example.com',
        },
        'js': <String, Object?>{
          'action': 'openUrl',
          'url': 'javascript:alert(1)',
        },
        'unknown': <String, Object?>{'action': 'eval', 'message': 'x'},
        'extra': <String, Object?>{
          'action': 'openUrl',
          'url': 'https://example.com',
          'extra': 1,
        },
        'logWithUrl': <String, Object?>{
          'action': 'log',
          'message': 'x',
          'url': 'https://example.com',
        },
        'emptyLog': <String, Object?>{'action': 'log', 'message': ''},
      };
      int i = 0;
      for (final MapEntry<String, Map<String, Object?>> e
          in badActions.entries) {
        expect(
          registry.register(
            _contribution(id: 'bad${i++}', node: _button(e.value)),
          ),
          isFalse,
          reason: e.key,
        );
      }
      expect(
          registry.register(
              _contribution(id: 'bad_no_action', node: <String, Object?>{
            'type': 'button',
            'label': 'x',
          })),
          isFalse);
      expect(registry.length, 0);
    });

    test('文本超长 / 未知节点类型 / 未知属性键 / 空 children 均被拒绝', () {
      final ModSlotRegistry registry = ModSlotRegistry();
      final String tooLong = List<String>.filled(201, 'a').join();

      expect(
        registry.register(
          _contribution(id: 'long', node: _text(tooLong)),
        ),
        isFalse,
      );
      expect(
        registry.register(_contribution(id: 'empty', node: _text(''))),
        isFalse,
      );
      expect(
        registry.register(
          _contribution(
            id: 'unknown_type',
            node: <String, Object?>{'type': 'webview', 'url': 'https://x'},
          ),
        ),
        isFalse,
      );
      expect(
        registry.register(
          _contribution(
            id: 'extra_key',
            node: <String, Object?>{'type': 'text', 'text': 'ok', 'onTap': 1},
          ),
        ),
        isFalse,
      );
      expect(
        registry.register(
          _contribution(
            id: 'empty_children',
            node: <String, Object?>{'type': 'column', 'children': <Object?>[]},
          ),
        ),
        isFalse,
      );
      expect(
        registry.register(
          _contribution(
            id: 'bad_key',
            node: <String, Object?>{
              'type': 'text',
              'text': 'NOT A KEY!',
              'i18nKey': true,
            },
          ),
        ),
        isFalse,
      );
      expect(registry.length, 0);
    });

    test('非法 modId / 非法贡献 id 被拒绝；validateNode 永不抛出', () {
      final ModSlotRegistry registry = ModSlotRegistry();

      expect(registry.register(_contribution(modId: 'Bad Mod')), isFalse);
      expect(registry.register(_contribution(id: 'a b')), isFalse);
      expect(ModSlotRegistry.validateNode(null), isNotNull);
      expect(ModSlotRegistry.validateNode('text'), isNotNull);
      expect(ModSlotRegistry.validateNode(<String, Object?>{'type': 'text'}),
          isNotNull);
      expect(ModSlotRegistry.validateNode(_text('ok')), isNull);
    });
  });

  group('ModSlotRegistry 排序、去重与清理', () {
    test('contributionsOf 按 modId → id 稳定排序', () {
      final ModSlotRegistry registry = ModSlotRegistry();
      expect(registry.register(_contribution(modId: 'mod.delta', id: 'z')),
          isTrue);
      expect(
          registry.register(_contribution(modId: 'mod.beta', id: 'b')), isTrue);
      expect(
          registry.register(_contribution(modId: 'mod.beta', id: 'a')), isTrue);
      expect(registry.register(_contribution(modId: 'mod.alpha', id: 'm')),
          isTrue);
      expect(
        registry.register(
          _contribution(modId: 'mod.delta', slotId: ModSlotId.homeFooter),
        ),
        isTrue,
      );

      final List<ModSlotContribution> out =
          registry.contributionsOf(ModSlotId.repoHeader);
      expect(
        out.map((ModSlotContribution c) => '${c.modId}/${c.id}').toList(),
        <String>[
          'mod.alpha/m',
          'mod.beta/a',
          'mod.beta/b',
          'mod.delta/z',
        ],
      );
      expect(registry.contributionsOf(ModSlotId.homeFooter).length, 1);
      expect(registry.length, 5);
    });

    test('同键重复注册被拒且不产生重复条目', () {
      final ModSlotRegistry registry = ModSlotRegistry();
      expect(registry.register(_contribution(id: 'dup', node: _text('one'))),
          isTrue);
      expect(registry.register(_contribution(id: 'dup', node: _text('two'))),
          isFalse);

      final List<ModSlotContribution> out =
          registry.contributionsOf(ModSlotId.repoHeader);
      expect(out.length, 1);
      expect((out.first.node['text']! as String), 'one');
    });

    test('unregisterMod 清零该 Mod 全部贡献，clear 清空全表', () {
      final ModSlotRegistry registry = ModSlotRegistry();
      registry.register(_contribution(modId: 'mod.a', id: '1'));
      registry.register(_contribution(modId: 'mod.a', id: '2'));
      registry.register(_contribution(modId: 'mod.b', id: '1'));

      expect(registry.unregisterMod('mod.a'), isTrue);
      expect(registry.length, 1);
      expect(registry.unregisterMod('mod.a'), isFalse);
      expect(
          registry.contributionsOf(ModSlotId.repoHeader).single.modId, 'mod.b');

      registry.clear();
      expect(registry.length, 0);
      expect(registry.contributionsOf(ModSlotId.repoHeader), isEmpty);
    });
  });
}
