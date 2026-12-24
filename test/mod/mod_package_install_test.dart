/// L2 领域级 · Mod 包安装驱动测试（slot 贡献注册 / 停用撤销 / 卸载 / 非法输入 fail-closed）。
///
/// 覆盖 `ModPackageInstaller.installDirectory` / `uninstall` 与 `ModHost` 的撤销联动，
/// 并回归仓库内示例包 `examples/mods/hello` 能被完整安装。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/mod/mod_host.dart';
import 'package:ohgithublost/mod/mod_package_installer.dart';
import 'package:ohgithublost/mod/mod_slot.dart';

const ModPackageInstaller _installer = ModPackageInstaller();

Directory _tempRoot() {
  final Directory dir = Directory.systemTemp.createTempSync('ogl_mod_install_');
  addTearDown(() {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });
  return dir;
}

void _write(Directory root, String rel, String content) {
  final File file = File('${root.path}/$rel');
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}

String _manifest({String id = 'ogl.hello', bool withAuthor = true}) =>
    jsonEncode(<String, Object?>{
      'id': id,
      'name': 'Hello Mod',
      'version': '1.0.0',
      if (withAuthor) 'author': 'tester',
      'description': 'test package',
      'capabilities': <String>['storage.read', 'ui.slot'],
    });

String _slotTree() => jsonEncode(<String, Object?>{
      'type': 'column',
      'children': <Object?>[
        <String, Object?>{'type': 'text', 'text': 'Hello from a local Mod'},
        <String, Object?>{
          'type': 'row',
          'children': <Object?>[
            <String, Object?>{'type': 'icon', 'name': 'info'},
            <String, Object?>{'type': 'text', 'text': 'Row detail'},
          ],
        },
      ],
    });

/// 写一个合法包（`mod.json` + `slots/settings.section.json`）。
Directory _validPackage({String id = 'ogl.hello'}) {
  final Directory root = _tempRoot();
  _write(root, 'mod.json', _manifest(id: id));
  _write(root, 'slots/settings.section.json', _slotTree());
  return root;
}

/// 新建一个与进程级单例隔离的宿主（自带独立 slot 注册表）。
({ModHost host, ModSlotRegistry slots}) _isolatedHost() {
  final ModSlotRegistry slots = ModSlotRegistry();
  final ModHost host = ModHost(
    clock: () => DateTime.utc(2026, 12, 24),
    slots: slots,
  );
  addTearDown(host.dispose);
  return (host: host, slots: slots);
}

bool _hasCode(List<String> errors, String code) =>
    errors.any((String e) => e.contains(code));

void main() {
  test('合法包安装：登记 + 启用 + 注册 settings.section 贡献', () async {
    final ({ModHost host, ModSlotRegistry slots}) h = _isolatedHost();
    final Directory pkg = _validPackage();

    final ModInstallResult result =
        await _installer.installDirectory(pkg.path, h.host);

    expect(result.ok, isTrue, reason: result.errors.join(' / '));
    expect(result.installed, isTrue);
    expect(result.modId, 'ogl.hello');
    expect(result.slotCount, 1);
    expect(result.errors, isEmpty);
    expect(h.host.contains('ogl.hello'), isTrue);
    expect(h.host.entryOf('ogl.hello')?.enabled, isTrue);

    final List<ModSlotContribution> out =
        h.slots.contributionsOf(ModSlotId.settingsSection);
    expect(out, hasLength(1));
    expect(out.first.modId, 'ogl.hello');
    expect(out.first.id, 'settings.section');
    expect(out.first.slotId, 'settings.section');
    expect(ModSlotRegistry.validateNode(out.first.node), isNull);
  });

  test('示例包 examples/mods/hello 可直接安装并产出 settings.section 贡献', () async {
    final Directory example = Directory('examples/mods/hello');
    expect(example.existsSync(), isTrue, reason: '示例包随仓库分发');
    final ({ModHost host, ModSlotRegistry slots}) h = _isolatedHost();

    final ModInstallResult result =
        await _installer.installDirectory(example.path, h.host);

    expect(result.ok, isTrue, reason: result.errors.join(' / '));
    expect(result.modId, 'ogl.hello');
    expect(result.slotCount, 1);
    expect(result.errors, isEmpty);
    final List<ModSlotContribution> out =
        h.slots.contributionsOf(ModSlotId.settingsSection);
    expect(out, hasLength(1));
    expect(out.first.node['type'], 'column');
  });

  test('禁用撤销贡献；再次启用按安装期记忆回填', () async {
    final ({ModHost host, ModSlotRegistry slots}) h = _isolatedHost();
    final Directory pkg = _validPackage();
    await _installer.installDirectory(pkg.path, h.host);
    expect(h.slots.contributionsOf(ModSlotId.settingsSection), hasLength(1));

    expect(h.host.disable('ogl.hello'), isTrue);
    expect(h.host.entryOf('ogl.hello')?.enabled, isFalse);
    expect(h.slots.contributionsOf(ModSlotId.settingsSection), isEmpty);
    expect(h.slots.length, 0);

    expect(h.host.enable('ogl.hello'), isTrue);
    expect(h.slots.contributionsOf(ModSlotId.settingsSection), hasLength(1),
        reason: 'v28.4：启用时按安装期记忆回填 slot 贡献（审计 A#9）');
  });

  test('卸载移除登记与贡献，且幂等', () async {
    final ({ModHost host, ModSlotRegistry slots}) h = _isolatedHost();
    final Directory pkg = _validPackage();
    await _installer.installDirectory(pkg.path, h.host);

    expect(await _installer.uninstall('ogl.hello', h.host), isTrue);
    expect(h.host.contains('ogl.hello'), isFalse);
    expect(h.host.list, isEmpty);
    expect(h.slots.contributionsOf(ModSlotId.settingsSection), isEmpty);
    expect(await _installer.uninstall('ogl.hello', h.host), isFalse,
        reason: '重复卸载返回 false（幂等）');
    expect(await _installer.uninstall('ogl.unknown', h.host), isFalse);
  });

  test('坏 slot JSON / 非对象 / 含 modId：记错误不抛，Mod 仍启用但 ok=false', () async {
    final ({ModHost host, ModSlotRegistry slots}) h = _isolatedHost();
    final Directory pkg = _tempRoot();
    _write(pkg, 'mod.json', _manifest(id: 'ogl.broken'));
    _write(pkg, 'slots/settings.section.json', '{not json');
    _write(pkg, 'slots/home.footer.json', '[1, 2, 3]');
    _write(
      pkg,
      'slots/repo.header.json',
      jsonEncode(<String, Object?>{
        'type': 'text',
        'text': 'sneaky',
        'modId': 'other.mod',
      }),
    );

    final ModInstallResult result =
        await _installer.installDirectory(pkg.path, h.host);

    expect(result.installed, isTrue);
    expect(result.ok, isFalse);
    expect(result.slotCount, 0);
    expect(result.errors, hasLength(3));
    expect(_hasCode(result.errors, 'OGL-MOD-521'), isTrue);
    expect(h.slots.length, 0);
    expect(h.host.entryOf('ogl.broken')?.enabled, isTrue);
  });

  test('未知 slotId / 非法文件名：记错误并跳过，合法 slot 仍注册', () async {
    final ({ModHost host, ModSlotRegistry slots}) h = _isolatedHost();
    final Directory pkg = _tempRoot();
    _write(pkg, 'mod.json', _manifest(id: 'ogl.mixed'));
    _write(pkg, 'slots/settings.section.json', _slotTree());
    _write(
      pkg,
      'slots/unknown.slot.json',
      jsonEncode(<String, Object?>{'type': 'text', 'text': 'nope'}),
    );
    _write(pkg, 'slots/BAD NAME.json', '{}');
    _write(pkg, 'slots/notes.txt', 'ignored');

    final ModInstallResult result =
        await _installer.installDirectory(pkg.path, h.host);

    expect(result.installed, isTrue);
    expect(result.ok, isFalse);
    expect(result.slotCount, 1);
    expect(_hasCode(result.errors, 'OGL-MOD-523'), isTrue);
    expect(_hasCode(result.errors, 'OGL-MOD-522'), isTrue);
    expect(result.errors, hasLength(2));
    expect(h.slots.contributionsOf(ModSlotId.settingsSection), hasLength(1));
  });

  test('描述树非法（未知节点类型）：注册表拒绝，记 OGL-MOD-524', () async {
    final ({ModHost host, ModSlotRegistry slots}) h = _isolatedHost();
    final Directory pkg = _tempRoot();
    _write(pkg, 'mod.json', _manifest(id: 'ogl.weird'));
    _write(
      pkg,
      'slots/settings.section.json',
      jsonEncode(<String, Object?>{'type': 'webview', 'url': 'https://x'}),
    );

    final ModInstallResult result =
        await _installer.installDirectory(pkg.path, h.host);

    expect(result.installed, isTrue);
    expect(result.ok, isFalse);
    expect(result.slotCount, 0);
    expect(_hasCode(result.errors, 'OGL-MOD-524'), isTrue);
    expect(h.slots.length, 0);
  });

  test('非法清单：透传导入错误，宿主零登记，贡献为零', () async {
    final ({ModHost host, ModSlotRegistry slots}) h = _isolatedHost();
    final Directory pkg = _tempRoot();
    _write(pkg, 'mod.json', _manifest(id: 'ogl.noauthor', withAuthor: false));
    _write(pkg, 'slots/settings.section.json', _slotTree());

    final ModInstallResult result =
        await _installer.installDirectory(pkg.path, h.host);

    expect(result.ok, isFalse);
    expect(result.installed, isFalse);
    expect(result.modId, isNull);
    expect(result.slotCount, 0);
    expect(_hasCode(result.errors, 'OGL-MOD-511'), isTrue);
    expect(h.host.list, isEmpty);
    expect(h.slots.length, 0);
  });

  test('重复安装同一 id：拒绝登记且不重复注册贡献', () async {
    final ({ModHost host, ModSlotRegistry slots}) h = _isolatedHost();
    final Directory pkg = _validPackage();
    final ModInstallResult first =
        await _installer.installDirectory(pkg.path, h.host);
    expect(first.ok, isTrue);

    final ModInstallResult second =
        await _installer.installDirectory(pkg.path, h.host);

    expect(second.ok, isFalse);
    expect(second.installed, isFalse);
    expect(second.modId, 'ogl.hello');
    expect(second.slotCount, 0);
    expect(_hasCode(second.errors, 'OGL-MOD-520'), isTrue);
    expect(h.host.list, hasLength(1));
    expect(h.slots.contributionsOf(ModSlotId.settingsSection), hasLength(1));
  });

  test('无 slots 目录的包可安装（零贡献）；目录不存在时返回错误不抛', () async {
    final ({ModHost host, ModSlotRegistry slots}) h = _isolatedHost();
    final Directory pkg = _tempRoot();
    _write(pkg, 'mod.json', _manifest(id: 'ogl.plain'));

    final ModInstallResult plain =
        await _installer.installDirectory(pkg.path, h.host);
    expect(plain.ok, isTrue);
    expect(plain.installed, isTrue);
    expect(plain.slotCount, 0);
    expect(plain.errors, isEmpty);
    expect(h.slots.length, 0);

    final ModInstallResult missing = await _installer.installDirectory(
      '${pkg.path}/definitely-missing-dir',
      h.host,
    );
    expect(missing.ok, isFalse);
    expect(missing.installed, isFalse);
    expect(missing.modId, isNull);
    expect(_hasCode(missing.errors, 'OGL-MOD-501'), isTrue);
  });
}
