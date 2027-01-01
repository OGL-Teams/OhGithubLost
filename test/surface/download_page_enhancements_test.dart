/// L3 · 下载管理页「加强修复」（v29 B1/B3/B4/B6/B7/B8/B10/B11/B13）源码断言。
///
/// 为什么是源码断言而不是 widget 测试：本页的行态（任务卡片）依赖
/// `IxDownloadManager` 真实事件流，现有夹具（`_NoopDownloadBackend`）只跑空态；
/// 这里把「已修复的结构性事实」钉在源码上，防回退。
/// 真实行态渲染由 `test/flows/ui_flow_test.dart` + 截图矩阵在 CI 的
/// Flutter 环境覆盖（本机无 Flutter SDK，无法本地执行 flutter test）。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final String page =
      File('lib/surface/pages/download_manager_page.dart').readAsStringSync();
  final String parts =
      File('lib/surface/pages/download_task_parts.dart').readAsStringSync();

  test('B1：列表行带稳定 Key（绑任务 id），防插入/重排串行状态', () {
    expect(page, contains(r"key: ValueKey<String>('dl-${task.id}')"),
        reason: 'OgLReveal 必须有绑任务 id 的 Key（无 Key 时按位置复用 Element）');
  });

  test('B3：显示速率与 AnimatedSwitcher key 共用同一量化结果 + 等宽数字', () {
    expect(parts, contains('int downloadQuantizeBps(double bytesPerSecond)'),
        reason: '量化函数必须唯一（显示与 key 同源）');
    expect(page, contains('downloadSubtitleOf('), reason: '副标题文案必须走带量化速率的实现');
    expect(page, contains('FontFeature.tabularFigures()'),
        reason: '速率等宽数字，避免数字宽度变化导致左右抖动');
    expect(page, isNot(contains('ghSizeText(task.bytesPerSecond.round())')),
        reason: '不得再直接用原始字节显示速率');
  });

  test('B4：空态置顶（topAligned），且不新增 i18n 键做 CTA', () {
    expect(page, contains('topAligned: true'), reason: '列表类空态应置顶');
  });

  test('B6：清理已结束先确认，且无已结束任务时禁用', () {
    expect(page, contains('_confirmClearFinished'), reason: '清理入口必须先经确认流程');
    expect(page, contains('confirmClearFinishedDialog(context)'),
        reason: '确认框调用点必须在页面上');
    expect(parts, contains('Future<bool?> confirmClearFinishedDialog('),
        reason: '确认框实现应存在');
    expect(parts, contains("OgLI18n.instance.t('common', 'cancel')"),
        reason: '按钮文案用 common 既有键（本轮不新增 i18n 键）');
    expect(parts, contains('ogLShowDialog<bool>('),
        reason: '对话框走项目统一的动效档位入口，不用裸 showDialog');
    expect(page, contains('? () => _confirmClearFinished(surface)'),
        reason: '没有已结束任务时必须禁用该按钮（onPressed: null）');
    expect(page, isNot(contains('onPressed: surface.clearFinishedDownloads')),
        reason: '不得再一键直接清空（必须先确认）');
  });

  test('B7：完整性校验三态呈现，未校验不谎称验过', () {
    expect(page, contains('DownloadVerifiedBadge(verified: task.verified)'),
        reason: '卡片必须呈现 verified 三态');
    expect(parts, contains('OgLIcons.verifiedOutlined'),
        reason: '校验通过用 verified 图标');
    expect(parts, contains("_t('verifyFailed')"),
        reason: '校验失败用既有 verifyFailed 键');
    expect(parts, contains('if (state == null)'), reason: 'null（未校验）必须走不显示分支');
  });

  test('B8：进度条语义标签/值 + 令牌化高度圆角', () {
    expect(page, contains('semanticsLabel:'), reason: '进度条需读屏语义');
    expect(page, contains('semanticsValue:'), reason: '进度条需读屏百分比');
    expect(page, contains('minHeight: OgLSpace.xxs'), reason: '高度走间距令牌');
    expect(page, contains('borderRadius: OgLRadius.cXs'), reason: '圆角走圆角令牌');
  });

  test('B10：失败行错误图标 + 3 行文案 + 带文字的重试按钮', () {
    expect(page, contains('OgLIcons.errorOutline'), reason: '错误行加图标（不只靠颜色）');
    expect(page, contains('maxLines: 3'), reason: '错误文案放开到 3 行');
    expect(page, contains('FilledButton.tonalIcon'), reason: '重试升级为带文字按钮');
  });

  test('B11：撤销条定时收起复用 kNotifierActionDuration，且 dispose 取消', () {
    expect(page, contains('Timer(kNotifierActionDuration'),
        reason: '撤销窗口时长复用通知令牌（不私造 Duration）');
    expect(page, contains('_undoTimer?.cancel()'), reason: '定时器必须在 dispose 取消');
  });

  test('B13：单卡重绘隔离（RepaintBoundary）', () {
    expect(page, contains('RepaintBoundary('), reason: '每 200ms 重建下的重绘隔离');
  });

  test('硬约束：不新增桥面成员、不引入裸 Duration/AnimatedSize', () {
    expect(page, isNot(contains('AnimatedSize(')),
        reason: 'motion_audit 禁止 AnimatedSize');
    expect(page, isNot(contains('Duration(milliseconds:')),
        reason: '时长只能来自 OgLAnim / 既有令牌');
  });
}
