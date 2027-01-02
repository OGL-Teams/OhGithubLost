// 真 widget 测试：表单控件族 A 的唯一实现（v30 批6-A · V-01/V-02/V-03/V-13）。
//
// 锁住两件事：
// 1. `OgLFormSubmitButton` = 通栏 `FilledButton.icon`，busy 态换 `OgLInlineSpinner`
//    + 提交中文案 + 禁用点击（四个 `new_*` 页与 `OgLFormSection` 共用）；
// 2. `OgLFieldLabel` = 多行框的框外标签（`labelLarge` + 下间距 `sm`）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/view/async/async_view.dart';
import 'package:ohgithublost/surface/view/widgets/forms/og_l_field_label.dart';
import 'package:ohgithublost/surface/view/widgets/forms/og_l_form_submit_button.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  testWidgets('OgLFormSubmitButton：通栏 + 文案 + 点击回调', (
    WidgetTester tester,
  ) async {
    int taps = 0;
    await tester.pumpWidget(
      _wrap(
        OgLFormSubmitButton(
          label: 'Submit',
          onPressed: () => taps++,
        ),
      ),
    );
    expect(find.text('Submit'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);

    // 通栏：按钮宽度 = 外层可用宽度（`SizedBox(width: double.infinity)`）。
    final double outer = tester.getSize(find.byType(OgLFormSubmitButton)).width;
    expect(outer, greaterThan(0));
    expect(tester.getSize(find.byType(FilledButton)).width, outer);

    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('OgLFormSubmitButton：busy 态换行内转圈 + 提交中文案 + 禁用点击', (
    WidgetTester tester,
  ) async {
    int taps = 0;
    await tester.pumpWidget(
      _wrap(
        OgLFormSubmitButton(
          label: 'Submit',
          submittingLabel: 'Submitting…',
          busy: true,
          onPressed: () => taps++,
        ),
      ),
    );
    expect(find.text('Submitting…'), findsOneWidget);
    expect(find.byType(OgLInlineSpinner), findsOneWidget);
    // 不定量转圈不会停 → 只 pump 一帧，不能 pumpAndSettle。
    await tester.pump();
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(taps, 0);
  });

  testWidgets('OgLFieldLabel：框外标签用 labelLarge 并自带下间距', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_wrap(const OgLFieldLabel('Content')));
    final Finder text = find.text('Content');
    expect(text, findsOneWidget);
    final ThemeData theme = Theme.of(tester.element(text));
    expect(tester.widget<Text>(text).style, theme.textTheme.labelLarge);
    // 标签块高度 > 纯文字高度（下间距 sm 在块内）。
    expect(
      tester.getSize(find.byType(OgLFieldLabel)).height,
      greaterThan(tester.getSize(text).height),
    );
  });
}
