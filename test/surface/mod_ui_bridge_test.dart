/// L3 展示级 · Mod UI 渲染桥测试（描述树 → Widget：空态 / 文本 / 行列按钮结构 /
/// 图标回落 / 动作白名单 / 深度截断）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/view/mod/mod_ui_bridge.dart';
import 'package:ohgithublost/surface/view/tokens/og_l_icons.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: child),
    );

Map<String, Object?> _entry(Map<String, Object?> node, {String id = 'main'}) =>
    <String, Object?>{
      'id': id,
      'modId': 'com.example.alpha',
      'node': node,
    };

Map<String, Object?> _nested(int wrappers, Map<String, Object?> leaf) {
  Map<String, Object?> node = leaf;
  for (int i = 0; i < wrappers; i++) {
    node = <String, Object?>{
      'type': 'column',
      'children': <Object?>[node],
    };
  }
  return node;
}

void main() {
  testWidgets('空贡献渲染 SizedBox.shrink', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(const OgLModSlotView(nodes: <Map<String, Object?>>[])),
    );
    expect(
      find.descendant(
        of: find.byType(OgLModSlotView),
        matching: find.byType(SizedBox),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(OgLModSlotView),
        matching: find.byType(Column),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(OgLModSlotView),
        matching: find.byType(Text),
      ),
      findsNothing,
    );
  });

  testWidgets('text 节点渲染字面量', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        OgLModSlotView(
          nodes: <Map<String, Object?>>[
            _entry(<String, Object?>{'type': 'text', 'text': '星标 42'}),
          ],
        ),
      ),
    );
    expect(find.text('星标 42'), findsOneWidget);
  });

  testWidgets('i18n 文本查不到时回落字面量', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        OgLModSlotView(
          nodes: <Map<String, Object?>>[
            _entry(
              <String, Object?>{
                'type': 'text',
                'text': 'i18n:settings:no_such_key_xyz',
              },
              id: 'a',
            ),
            _entry(
              <String, Object?>{
                'type': 'text',
                'text': 'no_such_shard.no_such_key',
                'i18nKey': true,
              },
              id: 'b',
            ),
          ],
        ),
      ),
    );
    expect(find.text('i18n:settings:no_such_key_xyz'), findsOneWidget);
    expect(find.text('no_such_shard.no_such_key'), findsOneWidget);
  });

  testWidgets('column / row / button 结构渲染与动作回调', (WidgetTester tester) async {
    Map<String, Object?>? fired;
    await tester.pumpWidget(
      _wrap(
        OgLModSlotView(
          onAction: (Map<String, Object?> action) => fired = action,
          nodes: <Map<String, Object?>>[
            _entry(<String, Object?>{
              'type': 'column',
              'children': <Object?>[
                <String, Object?>{
                  'type': 'row',
                  'children': <Object?>[
                    <String, Object?>{'type': 'text', 'text': '甲'},
                    <String, Object?>{'type': 'text', 'text': '乙'},
                  ],
                },
                <String, Object?>{
                  'type': 'button',
                  'label': '打开文档',
                  'action': <String, Object?>{
                    'action': 'openUrl',
                    'url': 'https://example.com/mod',
                  },
                },
                <String, Object?>{'type': 'divider'},
                <String, Object?>{'type': 'spacer', 'size': 9999},
              ],
            }),
          ],
        ),
      ),
    );
    expect(find.text('甲'), findsOneWidget);
    expect(find.text('乙'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byType(Divider), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('打开文档'));
    await tester.pump();
    expect(fired?['action'], 'openUrl');
    expect(fired?['url'], 'https://example.com/mod');
  });

  testWidgets('非白名单动作的按钮被禁用且不触发回调', (WidgetTester tester) async {
    Map<String, Object?>? fired;
    await tester.pumpWidget(
      _wrap(
        OgLModSlotView(
          onAction: (Map<String, Object?> action) => fired = action,
          nodes: <Map<String, Object?>>[
            _entry(<String, Object?>{
              'type': 'button',
              'label': '危险动作',
              'action': <String, Object?>{
                'action': 'openUrl',
                'url': 'http://insecure.example',
              },
            }),
            _entry(
              <String, Object?>{
                'type': 'button',
                'label': '未知动作',
                'action': <String, Object?>{'action': 'exec', 'cmd': 'rm'},
              },
              id: 'second',
            ),
          ],
        ),
      ),
    );
    final Iterable<FilledButton> buttons =
        tester.widgetList<FilledButton>(find.byType(FilledButton));
    expect(buttons.length, 2);
    for (final FilledButton button in buttons) {
      expect(button.onPressed, isNull);
    }
    await tester.tap(find.text('危险动作'));
    await tester.pump();
    expect(fired, isNull);
  });

  testWidgets('未知 icon 名回落默认图标且不崩', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        const OgLModSlotNodeView(
          node: <String, Object?>{'type': 'icon', 'name': 'no-such-icon'},
        ),
      ),
    );
    final Icon icon = tester.widget<Icon>(find.byType(Icon));
    expect(icon.icon, OgLIcons.infoOutline);
    expect(tester.takeException(), isNull);
  });

  testWidgets('超过深度上限截断不崩，恰好到上限仍渲染', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        OgLModSlotNodeView(
          node: _nested(
            12,
            <String, Object?>{'type': 'text', 'text': '深层叶子'},
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('深层叶子'), findsNothing);

    // 根为第 1 层：7 层包裹 → 叶子正好在第 8 层（上限内）应渲染。
    await tester.pumpWidget(
      _wrap(
        OgLModSlotNodeView(
          node: _nested(
            kOgLModNodeMaxDepth - 1,
            <String, Object?>{'type': 'text', 'text': '边界叶子'},
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('边界叶子'), findsOneWidget);
  });

  testWidgets('未知节点类型与非法子节点安全跳过', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        OgLModSlotView(
          nodes: <Map<String, Object?>>[
            _entry(<String, Object?>{'type': 'mystery'}),
            _entry(
              <String, Object?>{
                'type': 'column',
                'children': <Object?>['not-a-map', 42, null],
              },
              id: 'bad-children',
            ),
            <String, Object?>{'id': 'bad-node', 'modId': 'm', 'node': 'nope'},
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('甲'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });
}
