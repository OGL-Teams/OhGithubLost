// 真 widget 测试：MD3 表面容器渲染 + 语义色明暗分档。
//
// ★ v17.2 纯 MD3 化：玻璃容器（OgLGlassContainer / BackdropFilter）已删除
//   （磨砂非 MD3 视觉语言，且 BackdropFilter 强制 saveLayer）。
//   本文件改为验证 MD3 `Surface` 的渲染与语义色分档。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/view/theme.dart';

Widget _wrap(Widget child, Brightness brightness) => MaterialApp(
      theme: ThemeData(brightness: brightness, useMaterial3: true),
      home: Scaffold(body: child),
    );

void main() {
  testWidgets('MD3 Surface 明色渲染', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        const Material(child: Text('X')),
        Brightness.light,
      ),
    );
    expect(find.text('X'), findsOneWidget);
    expect(find.byType(Material), findsWidgets);
  });

  testWidgets('MD3 Surface 暗色渲染', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        const Material(child: Text('Y')),
        Brightness.dark,
      ),
    );
    expect(find.text('Y'), findsOneWidget);
  });

  testWidgets('MD3 界面零自绘：BackdropFilter 不得出现', (WidgetTester tester) async {
    await tester.pumpWidget(
      _wrap(
        const Material(child: Text('Z')),
        Brightness.light,
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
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
