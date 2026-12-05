// 真 widget 测试（锐评第 10 件）：玻璃容器渲染 + 语义色明暗分档。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/view/theme.dart';
import 'package:ohgithublost/surface/view/widgets/og_l_glass.dart';

Widget _wrap(Widget child, Brightness brightness) => MaterialApp(
      theme: ThemeData(brightness: brightness, useMaterial3: true),
      home: Scaffold(body: child),
    );

void main() {
  testWidgets('OgLGlassContainer 明色渲染', (WidgetTester tester) async {
    await tester.pumpWidget(
        _wrap(const OgLGlassContainer(child: Text('X')), Brightness.light));
    expect(find.text('X'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsOneWidget);
  });

  testWidgets('OgLGlassContainer 暗色渲染', (WidgetTester tester) async {
    await tester.pumpWidget(
        _wrap(const OgLGlassContainer(child: Text('Y')), Brightness.dark));
    expect(find.text('Y'), findsOneWidget);
  });

  test('语义色明暗分档对比度关键值非空且成对', () {
    for (final c in <OgLSemanticColors>[
      OgLSemanticColors.light,
      OgLSemanticColors.dark
    ]) {
      expect(c.success, isNot(c.onSuccess));
      expect(c.warning, isNot(c.onWarning));
      expect(c.info, isNot(c.onInfo));
    }
  });
}
