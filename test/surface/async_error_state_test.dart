/// L3 · 四态闭环：失败必须**立刻**落到错误态（不允许停在骨架）。
///
/// 反例（v29 b3-C 之前）：`AsyncController.load()` 在**失败**时也补足
/// `minLoadingDuration`（300ms），叠加 100ms 前置防抖，一次 5ms 就返回的
/// 404 也要 ~0.4s 才落错误态；这期间页面与「还在加载」完全同形（骨架），
/// 于是 `workflow_dispatch`（工作流列表 404）与议题页评论区（评论 404）
/// 在流程模拟 / 截图上永远停在骨架，错误原因与重试入口都看不到。
///
/// 现在：失败即落态（错误面板 + 重试），最小骨架时长只补足成功路径。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/controller/state/async_controller.dart';
import 'package:ohgithublost/surface/core/i18n/og_l_i18n.dart';
import 'package:ohgithublost/surface/view/async/async_view.dart';

/// 把 zh 分片注入 i18n 内核（测试环境读不到 assets）。
void _loadZh() {
  final Map<String, Map<String, String>> pages =
      <String, Map<String, String>>{};
  for (final String page in <String>['shell', 'common']) {
    final Object? decoded =
        jsonDecode(File('assets/i18n/zh/$page.json').readAsStringSync());
    pages[page] = <String, String>{
      for (final MapEntry<Object?, Object?> e
          in (decoded as Map<Object?, Object?>).entries)
        '${e.key}': '${e.value}',
    };
  }
  OgLI18n.instance.debugInject('zh', pages);
}

void main() {
  setUpAll(_loadZh);

  testWidgets('AsyncView：404 立刻落错误态 + 重试（不等最小骨架时长）',
      (WidgetTester tester) async {
    final AsyncController<int> c = AsyncController<int>(
      label: '测试',
      loader: () async => throw Exception('404'),
      isEmpty: (int value) => false,
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AsyncView<int>(
            controller: c,
            builder: (BuildContext context, int value) => Text('数据=$value'),
          ),
        ),
      ),
    );
    unawaited(c.load());
    // 只推进 100ms 前置防抖：失败必须此刻已落定（此前还要再等 300ms）。
    await tester.pump(const Duration(milliseconds: 150));
    expect(c.isLoading, isFalse);
    expect(c.error, isNotNull);
    expect(find.byType(OgLAsyncErrorPane), findsOneWidget);
    // 状态切换动画走完后骨架不得残留（页面不停在骨架）。
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byType(OgLAsyncSkeleton), findsNothing);
    // 重试入口在（文案走既有 shell 分片，不新增 i18n 键）。
    expect(
      find.text(OgLI18n.instance.t('shell', 'retry')),
      findsOneWidget,
    );
  });

  testWidgets('OgLAsyncSliver：评论 404 → 错误面板 + 重试（不停在骨架）',
      (WidgetTester tester) async {
    final AsyncController<List<int>> c = AsyncController<List<int>>(
      label: '评论',
      isEmpty: (List<int> rows) => rows.isEmpty,
      loader: () async => throw Exception('404'),
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: <Widget>[
              OgLAsyncSliver<List<int>>(
                controller: c,
                emptyIcon: Icons.chat_bubble_outline,
                emptyText: '还没有评论',
                itemCountOf: (List<int> rows) => rows.length,
                itemBuilder: (
                  BuildContext context,
                  List<int> rows,
                  int index,
                ) =>
                    const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
    unawaited(c.load());
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.byType(OgLAsyncErrorPane), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byType(OgLAsyncSkeleton), findsNothing);
    expect(
      find.text(OgLI18n.instance.t('shell', 'retry')),
      findsOneWidget,
    );
  });
}
