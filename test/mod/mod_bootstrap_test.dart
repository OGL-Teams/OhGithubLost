/// L2 · Mod 启动目录自动安装（`ModBootstrap`）测试（审计 A#1）。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/mod/mod_bootstrap.dart';
import 'package:ohgithublost/mod/mod_host.dart';
import 'package:ohgithublost/mod/mod_permission.dart';
import 'package:ohgithublost/mod/mod_slot.dart';

String _manifest(String id, {int minContract = 0}) =>
    jsonEncode(<String, Object?>{
      'id': id,
      'name': 'Demo $id',
      'version': '1.0.0',
      'author': 'tester',
      'capabilities': <String>['storage.read', 'ui.slot'],
      if (minContract > 0) 'minContract': minContract,
    });

const String _slotNode = '{"type":"text","text":"Hello from Mod"}';

void _pkg(Directory root, String dirName, String id,
    {bool bad = false, int minContract = 0}) {
  final Directory d = Directory('${root.path}/$dirName')
    ..createSync(recursive: true);
  File('${d.path}/mod.json').writeAsStringSync(
      bad ? '{not-json' : _manifest(id, minContract: minContract));
  if (!bad && minContract == 0) {
    Directory('${d.path}/slots').createSync(recursive: true);
    File('${d.path}/slots/settings.section.json').writeAsStringSync(_slotNode);
  }
}

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('ogl_mod_boot_');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {
      // 清理失败不影响断言。
    }
  });

  test('扫描目录：合法包装成功并注册 slot 贡献，坏包计失败且不抛出', () async {
    _pkg(tmp, 'a-good', 'demo.one');
    _pkg(tmp, 'b-bad', 'demo.bad', bad: true);
    Directory('${tmp.path}/.hidden').createSync();
    File('${tmp.path}/readme.txt').writeAsStringSync('x');
    final ModHost host = ModHost(slots: ModSlotRegistry());
    final ModBootstrapReport r =
        await ModBootstrap.installFromDirectory(tmp.path, host);
    expect(r.scanned, 2, reason: '隐藏目录与文件不计入扫描');
    expect(r.installed, 1);
    expect(r.failed, 1);
    expect(r.errors, isNotEmpty);
    expect(host.contains('demo.one'), isTrue);
    expect(host.entryOf('demo.one')!.enabled, isTrue);
    expect(host.slots.contributionsOf(ModSlotId.settingsSection), hasLength(1));
  });

  test('重复扫描幂等：已安装的包被登记拒绝，不重复注册贡献', () async {
    _pkg(tmp, 'a-good', 'demo.one');
    final ModHost host = ModHost(slots: ModSlotRegistry());
    expect(
        (await ModBootstrap.installFromDirectory(tmp.path, host)).installed, 1);
    final ModBootstrapReport second =
        await ModBootstrap.installFromDirectory(tmp.path, host);
    expect(second.installed, 0);
    expect(second.failed, 1);
    expect(host.slots.contributionsOf(ModSlotId.settingsSection), hasLength(1));
  });

  test('minContract 高于宿主契约版本 → 计失败（OGL-MOD-525）且不登记', () async {
    _pkg(tmp, 'a-future', 'demo.future', minContract: 99);
    final ModHost host = ModHost(slots: ModSlotRegistry());
    final ModBootstrapReport r =
        await ModBootstrap.installFromDirectory(tmp.path, host);
    expect(r.installed, 0);
    expect(r.failed, 1);
    expect(r.errors.join(), contains('OGL-MOD-525'));
    expect(host.contains('demo.future'), isFalse);
  });

  test('目录不存在返回零报告；停用再启用可回填贡献（审计 A#9）', () async {
    final ModHost host = ModHost(slots: ModSlotRegistry());
    final ModBootstrapReport none = await ModBootstrap.installFromDirectory(
        '${tmp.path}/does-not-exist', host);
    expect(none.scanned, 0);
    _pkg(tmp, 'a-good', 'demo.one');
    await ModBootstrap.installFromDirectory(tmp.path, host);
    expect(host.slots.contributionsOf(ModSlotId.settingsSection), hasLength(1));
    host.disable('demo.one');
    expect(host.slots.contributionsOf(ModSlotId.settingsSection), isEmpty);
    host.enable('demo.one');
    expect(host.slots.contributionsOf(ModSlotId.settingsSection), hasLength(1),
        reason: 'enable 按安装期记忆回填贡献（不再单向丢失）');
    host.dispose();
  });

  test('拒绝未登记能力（OgLModApi 契约能力目录对齐后仍然默认拒绝）', () {
    final ModHost host = ModHost(slots: ModSlotRegistry());
    final ModPermGateway gw = host.gateway;
    final ModSlotRegistry rs = host.slots;
    // 无副作用检查：未登记 mod 的任何能力裁决为拒绝。
    expect(gw.check('nobody', 'storage.read').allowed, isFalse);
    expect(rs.contributionsOf(ModSlotId.settingsSection), isEmpty);
    host.dispose();
  });
}
