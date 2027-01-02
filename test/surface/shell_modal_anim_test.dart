/// 展示层 · **壳状态切换 / 页内换段 / 弹层入口** 的动效接线回归锁（v29 B10 批2-A）。
///
/// 守三件静态事实（都对应审计报告 `b10_anim_shared_audit.md` §4）：
/// 1. 壳层阶段切换（引导 → 检查 → 登录门 → 壳）走 `OgLSurfaceSwitch`（P0-3）；
/// 2. 通知中心的两段（站内通知 / 运行日志）与四档筛选走 `OgLSurfaceSwitch`（P0-4）；
/// 3. `lib/surface/pages/**` 不再出现裸 `showModalBottomSheet` / 裸 `showDialog`
///    （P0-2 / P0-5：必须经 `ogLShowSheet` / `ogLShowDialog` 才吃到档位时长）。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String relative) =>
    File('lib/surface/pages/$relative').readAsStringSync();

void main() {
  group('壳层状态切换（批2-A · P0-3）', () {
    test('引导 / 检查 / 登录门 / 壳 四阶段都经 OgLSurfaceSwitch', () {
      final String shell = _read('client_shell.dart');
      expect(shell.contains('OgLSurfaceSwitch('), isTrue,
          reason: '壳层阶段切换不得硬切（此前 setState 直接换掉整棵子树）');
      for (final String stage in <String>[
        "'onboarding'",
        "'checking'",
        "'login'",
        "'shell'",
      ]) {
        expect(shell.contains(stage), isTrue,
            reason: '$stage 阶段缺 OgLSurfaceSwitch 的过渡 wrapper');
      }
    });
  });

  group('通知中心内容切换（批2-A · P0-4）', () {
    test('两段切换与四档筛选都走 OgLSurfaceSwitch（带 ValueKey）', () {
      final String page = _read('notifications_page.dart');
      expect(page.contains('OgLSurfaceSwitch('), isTrue,
          reason: '站内通知 ↔ 运行日志 / 筛选切换不得硬切');
      expect(page.contains("ValueKey<String>('tab-\$_tab')"), isTrue,
          reason: 'AnimatedSwitcher 需要 Key 才能识别换段');
      expect(page.contains("ValueKey<String>('filter-\$filterKey')"), isTrue,
          reason: '筛选切换同样需要 Key');
      // P1-10：切段 / 切筛选后不得整表重播错峰入场（账本在页面 State 上）。
      expect(page.contains('_entranceDone'), isTrue,
          reason: '列表入场必须"只播一次"（账本在 State，不靠子树里的标记）');
    });
  });

  group('弹层统一入口（批2-A · P0-2 / P0-5）', () {
    test('页面层不再出现裸 showModalBottomSheet / 裸 showDialog', () {
      final List<String> offenders = <String>[];
      final RegExp bare =
          RegExp(r'(?<![A-Za-z])show(?:ModalBottomSheet|Dialog)(?:<[^>]*>)?\(');
      for (final FileSystemEntity entity
          in Directory('lib/surface/pages').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) {
          continue;
        }
        final List<String> lines = entity.readAsLinesSync();
        for (int i = 0; i < lines.length; i++) {
          final String line = lines[i].trim();
          // 注释里的历史叙述不算调用。
          if (line.startsWith('//')) {
            continue;
          }
          if (bare.hasMatch(line)) {
            offenders.add('${entity.path}:${i + 1}');
          }
        }
      }
      expect(offenders, isEmpty,
          reason: '弹层一律走 ogLShowSheet / ogLShowDialog（档位时长）；'
              '裸调用会绕过档位表：$offenders');
    });

    test('星标弹层与编辑器对话框改走统一封装', () {
      expect(
          _read('repo_stargazers_sheet.dart').contains('ogLShowSheet<void>('),
          isTrue,
          reason: '星标弹层必须经 ogLShowSheet（P0-5）');
      expect(_read('code_editor_page.dart').contains('ogLShowDialog<String>('),
          isTrue,
          reason: '跳转到行对话框必须经 ogLShowDialog（P0-2）');
    });
  });
}
