/// L3 · 下载页「运行告警条」测试（审计 A #7：通知中心必须有渲染者）。
///
/// 三条不变量：
/// 1. 无通知 → 零高度（不占位、不画空框）；
/// 2. 有通知 → 渲染 title / message，最多 3 条（更早的仍在通知中心里）；
/// 3. 可关闭条目点关闭即 `dismiss(id)`；不可关闭的安全告警**不给**关闭按钮。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/domain/ix/ix_notify.dart';
import 'package:ohgithublost/surface/core/i18n/og_l_i18n.dart';
import 'package:ohgithublost/surface/pages/ix_notice_strip.dart';

Widget _host(IxNotificationCenter center) => MaterialApp(
      home: Scaffold(
        body: IxNoticeStrip(
          listenable: center,
          itemsOf: () => center.items,
          onDismiss: center.dismiss,
        ),
      ),
    );

void main() {
  group('IxNoticeStrip', () {
    testWidgets('空通知中心零高度：不渲染任何文本 / 关闭按钮', (WidgetTester tester) async {
      final IxNotificationCenter center = IxNotificationCenter();
      await tester.pumpWidget(_host(center));

      expect(find.byType(Text), findsNothing);
      expect(find.byType(IconButton), findsNothing);
      // 空列表必须返回 SizedBox.shrink：告警条自身零高度，不画空底板。
      expect(
        find.descendant(
          of: find.byType(IxNoticeStrip),
          matching: find.byType(SizedBox),
        ),
        findsOneWidget,
      );
    });

    testWidgets('有通知时渲染标题与正文，且最多只显示 3 条', (WidgetTester tester) async {
      final IxNotificationCenter center = IxNotificationCenter();
      await tester.pumpWidget(_host(center));
      for (int i = 1; i <= 4; i++) {
        center.push(
          level: IxNotificationLevel.warning,
          title: '任务 $i 失败',
          message: '原因 $i',
          source: 'download',
          subject: 'task-$i',
        );
      }
      await tester.pump();

      expect(IxNoticeStrip.maxVisible, 3);
      // 新→旧：最新的 3 条上屏，最旧的那条不上屏（但仍在通知中心里）。
      expect(find.text('任务 4 失败'), findsOneWidget);
      expect(find.text('任务 3 失败'), findsOneWidget);
      expect(find.text('任务 2 失败'), findsOneWidget);
      expect(find.text('任务 1 失败'), findsNothing);
      expect(center.items.length, 4);
      expect(find.text('原因 4'), findsOneWidget);
    });

    testWidgets('关闭可关闭条目会 dismiss；不可关闭的安全告警没有关闭按钮',
        (WidgetTester tester) async {
      final IxNotificationCenter center = IxNotificationCenter();
      await tester.pumpWidget(_host(center));
      center.push(
        level: IxNotificationLevel.danger,
        title: '校验未完成',
        message: '文件已保留',
        source: 'download',
        subject: 'task-danger',
        dismissible: false,
      );
      center.push(
        level: IxNotificationLevel.info,
        title: '下载完成',
        message: 'a.apk',
        source: 'download',
        subject: 'task-info',
      );
      await tester.pump();

      // 只有可关闭那条带关闭按钮（不可关闭的安全告警不给出口）。
      expect(find.byType(IconButton), findsOneWidget);
      expect(find.text('下载完成'), findsOneWidget);

      await tester.tap(find.byType(IconButton));
      await tester.pump();

      expect(find.text('下载完成'), findsNothing);
      expect(find.text('校验未完成'), findsOneWidget, reason: '不可关闭的告警必须保留');
      expect(center.items.length, 1);
      expect(center.items.single.id, contains('task-danger'));
    });

    test('push(titleKey:) 保留键；同 ID 合并计数不丢键（审计 A#22 / C1#3）', () {
      final IxNotificationCenter center = IxNotificationCenter();
      center.push(
        level: IxNotificationLevel.warning,
        title: '下载失败',
        message: 'a.zip：连接超时',
        titleKey: 'downloadFailed',
        code: 'OGL-DL-202',
        source: 'download',
        subject: 'task-1',
      );
      center.push(
        level: IxNotificationLevel.warning,
        title: '下载失败',
        message: 'a.zip：连接超时',
        titleKey: 'downloadFailed',
        code: 'OGL-DL-202',
        source: 'download',
        subject: 'task-1',
      );

      expect(center.items.length, 1, reason: '同 ID 合并，不堆叠');
      final IxNotification item = center.items.single;
      expect(item.titleKey, 'downloadFailed');
      expect(item.count, 2);
      expect(item.suppressedCount, 1);
    });

    test('合并时旧条目无键、新投递带键 → 补上键（bump 不覆盖已有键）', () {
      final IxNotificationCenter center = IxNotificationCenter();
      center.push(
        level: IxNotificationLevel.info,
        title: '下载完成',
        message: 'b.apk',
        source: 'download',
        subject: 'task-2',
      );
      expect(center.items.single.titleKey, isNull);

      center.push(
        level: IxNotificationLevel.info,
        title: '下载完成',
        message: 'b.apk',
        titleKey: 'downloadDone',
        source: 'download',
        subject: 'task-2',
      );
      expect(center.items.single.titleKey, 'downloadDone');
      expect(center.items.single.count, 2);
    });

    testWidgets('标题优先用 titleKey 的译文；无译文时回退中文兜底', (WidgetTester tester) async {
      OgLI18n.instance.debugInject('zh', <String, Map<String, String>>{
        'common': <String, String>{'downloadFailed': 'Download failed'},
      });
      final IxNotificationCenter center = IxNotificationCenter();
      await tester.pumpWidget(_host(center));
      center.push(
        level: IxNotificationLevel.warning,
        title: '下载失败',
        message: 'a.zip：连接超时',
        titleKey: 'downloadFailed',
        source: 'download',
        subject: 'task-key',
      );
      // 键存在但没有译文（`downloadDone` 未注入）→ 回退到条目自带的中文兜底。
      center.push(
        level: IxNotificationLevel.info,
        title: '下载完成',
        message: 'b.apk',
        titleKey: 'downloadDone',
        source: 'download',
        subject: 'task-fallback',
      );
      await tester.pump();

      expect(find.text('Download failed'), findsOneWidget);
      expect(find.text('下载失败'), findsNothing, reason: '有译文时用译文，不再显示中文常量');
      expect(find.text('下载完成'), findsOneWidget, reason: '译文缺失回退兜底标题');
    });
  });
}
