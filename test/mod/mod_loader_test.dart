/// L2 领域级 · Mod 本地目录导入测试（大小限制 / 路径逃逸 / 扩展名白名单 / 清单校验）。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/mod/mod_loader.dart';

Directory _tempRoot() {
  final Directory dir = Directory.systemTemp.createTempSync('ogl_mod_loader_');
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

String _manifest({
  String id = 'com.example.depgraph',
  String? entry,
}) {
  final Map<String, Object?> json = <String, Object?>{
    'id': id,
    'name': 'DepGraph',
    'version': '1.0.0',
    'author': 'tester',
    'capabilities': <String>['storage.read', 'ui.slot'],
    if (entry != null) 'entry': entry,
  };
  return jsonEncode(json);
}

bool _hasCode(ModLoadResult result, String code) =>
    result.errors.any((String e) => e.contains(code));

void main() {
  const ModLoader loader = ModLoader();

  group('ModLoader.loadDirectory 合法包', () {
    test('合法目录导入成功：清单 + 允许的扩展名，条目按路径排序', () async {
      final Directory root = _tempRoot();
      _write(root, 'mod.json', _manifest());
      _write(root, 'notes.md', '# DepGraph');
      _write(root, 'assets/page.ui.json', '{}');
      _write(root, 'assets/logo.png', 'png');

      final ModLoadResult result = await loader.loadDirectory(root.path);

      expect(result.ok, isTrue);
      expect(result.errors, isEmpty);
      expect(result.package, isNotNull);
      expect(result.package!.manifest.id, 'com.example.depgraph');
      expect(result.package!.manifest.capabilities,
          <String>{'storage.read', 'ui.slot'});
      expect(result.package!.rootDir, root.path);
      expect(result.package!.files, 4);
      expect(
        result.entries.map((ModPackageEntry e) => e.path).toList(),
        <String>[
          'assets/logo.png',
          'assets/page.ui.json',
          'mod.json',
          'notes.md',
        ],
      );
      expect(result.package!.toJson()['files'], 4);
    });

    test('entry 指向包内不存在的文件一律拒绝（无论扩展名）', () async {
      final Directory root = _tempRoot();
      _write(root, 'mod.json', _manifest(entry: 'lib/main.dart'));

      final ModLoadResult result = await loader.loadDirectory(root.path);

      // ★ v28.4（审计 A#16）：此前仅对白名单扩展名校验存在性，.dart 可绕过。
      expect(result.ok, isFalse);
      expect(result.errors.join(), contains('entry'));
    });

    test('目录尾部斜杠与前置空白被规范化', () async {
      final Directory root = _tempRoot();
      _write(root, 'mod.json', _manifest());

      final ModLoadResult result =
          await loader.loadDirectory('  ${root.path}/  ');

      expect(result.ok, isTrue);
      expect(result.package!.rootDir, root.path);
    });
  });

  group('ModLoader.loadDirectory 清单校验', () {
    test('缺少 mod.json → OGL-MOD-510', () async {
      final Directory root = _tempRoot();
      _write(root, 'notes.md', 'no manifest here');

      final ModLoadResult result = await loader.loadDirectory(root.path);

      expect(result.ok, isFalse);
      expect(result.package, isNull);
      expect(_hasCode(result, 'OGL-MOD-510'), isTrue);
    });

    test('非法 id（大写）→ OGL-MOD-511', () async {
      final Directory root = _tempRoot();
      _write(root, 'mod.json', _manifest(id: 'Com.Example.Bad'));

      final ModLoadResult result = await loader.loadDirectory(root.path);

      expect(result.ok, isFalse);
      expect(_hasCode(result, 'OGL-MOD-511'), isTrue);
    });

    test('清单不是合法 JSON → OGL-MOD-511', () async {
      final Directory root = _tempRoot();
      _write(root, 'mod.json', '{ not json');

      final ModLoadResult result = await loader.loadDirectory(root.path);

      expect(result.ok, isFalse);
      expect(_hasCode(result, 'OGL-MOD-511'), isTrue);
    });

    test('清单超过 64KiB → OGL-MOD-507', () async {
      final Directory root = _tempRoot();
      final String padding = List<String>.filled(70000, 'x').join();
      _write(
        root,
        'mod.json',
        '{"id":"com.example.pad","name":"Pad","version":"1.0.0",'
            '"author":"t","description":"$padding"}',
      );

      final ModLoadResult result = await loader.loadDirectory(root.path);

      expect(result.ok, isFalse);
      expect(_hasCode(result, 'OGL-MOD-507'), isTrue);
      expect(ModLoader.maxManifestBytes, 64 * 1024);
    });

    test('清单 entry 指向不存在的包内文件 → OGL-MOD-512', () async {
      final Directory root = _tempRoot();
      _write(root, 'mod.json', _manifest(entry: 'assets/missing.ui.json'));

      final ModLoadResult result = await loader.loadDirectory(root.path);

      expect(result.ok, isFalse);
      expect(_hasCode(result, 'OGL-MOD-512'), isTrue);
    });
  });

  group('ModLoader.loadDirectory 体积与条目上限', () {
    test('总大小超过 5MiB → OGL-MOD-503', () async {
      final Directory root = _tempRoot();
      _write(root, 'mod.json', _manifest());
      final File big = File('${root.path}/assets/big.txt');
      big.parent.createSync(recursive: true);
      big.writeAsBytesSync(
        List<int>.filled(ModLoader.maxTotalBytes + 1, 0x61),
      );

      final ModLoadResult result = await loader.loadDirectory(root.path);

      expect(result.ok, isFalse);
      expect(_hasCode(result, 'OGL-MOD-503'), isTrue);
      expect(ModLoader.maxTotalBytes, 5 * 1024 * 1024);
    });

    test('条目数超过上限 → OGL-MOD-502', () async {
      final Directory root = _tempRoot();
      _write(root, 'mod.json', _manifest());
      for (int i = 0; i <= ModLoader.maxEntries + 1; i++) {
        _write(root, 'assets/f$i.txt', 'x');
      }

      final ModLoadResult result = await loader.loadDirectory(root.path);

      expect(result.ok, isFalse);
      expect(_hasCode(result, 'OGL-MOD-502'), isTrue);
    });
  });

  group('ModLoader.loadDirectory 路径与扩展名白名单', () {
    test('符号链接（逃逸出包根）→ OGL-MOD-506', () async {
      final Directory root = _tempRoot();
      final Directory outside = _tempRoot();
      final File secret = File('${outside.path}/secret.txt');
      secret.writeAsStringSync('outside');
      _write(root, 'mod.json', _manifest());
      Link('${root.path}/assets/leak.txt')
        ..parent.createSync(recursive: true)
        ..createSync(secret.path);

      final ModLoadResult result = await loader.loadDirectory(root.path);

      expect(result.ok, isFalse);
      expect(_hasCode(result, 'OGL-MOD-506'), isTrue);
    });

    test('扩展名不在白名单 → OGL-MOD-505', () async {
      final Directory root = _tempRoot();
      _write(root, 'mod.json', _manifest());
      _write(root, 'assets/tool.exe', 'MZ');
      _write(root, 'scripts/run.sh', 'echo hi');

      final ModLoadResult result = await loader.loadDirectory(root.path);

      expect(result.ok, isFalse);
      expect(_hasCode(result, 'OGL-MOD-505'), isTrue);
      expect(_hasCode(result, 'assets/tool.exe'), isTrue);
      expect(_hasCode(result, 'scripts/run.sh'), isTrue);
    });

    test('isSafeRelativePath 拒绝 .. / 绝对路径 / 反斜杠 / 盘符 / 空段', () {
      expect(ModLoader.isSafeRelativePath('assets/logo.png'), isTrue);
      expect(ModLoader.isSafeRelativePath('mod.json'), isTrue);
      expect(ModLoader.isSafeRelativePath('../evil.txt'), isFalse);
      expect(ModLoader.isSafeRelativePath('assets/../../evil.txt'), isFalse);
      expect(ModLoader.isSafeRelativePath('/etc/passwd'), isFalse);
      expect(ModLoader.isSafeRelativePath('assets\\..\\evil.txt'), isFalse);
      expect(ModLoader.isSafeRelativePath('C:/evil.txt'), isFalse);
      expect(ModLoader.isSafeRelativePath('assets//logo.png'), isFalse);
      expect(ModLoader.isSafeRelativePath('./mod.json'), isFalse);
      expect(ModLoader.isSafeRelativePath(''), isFalse);
    });

    test('hasAllowedExtension 大小写不敏感且包含 .ui.json', () {
      expect(ModLoader.hasAllowedExtension('a/b.ui.json'), isTrue);
      expect(ModLoader.hasAllowedExtension('LOGO.PNG'), isTrue);
      expect(ModLoader.hasAllowedExtension('notes.md'), isTrue);
      expect(ModLoader.hasAllowedExtension('assets/tool.exe'), isFalse);
      expect(ModLoader.hasAllowedExtension('lib/main.dart'), isFalse);
    });
  });

  group('ModLoader.loadDirectory 永不抛出', () {
    test('目录不存在 → OGL-MOD-501', () async {
      final Directory root = _tempRoot();
      final String missing = '${root.path}/does_not_exist';

      final ModLoadResult result = await loader.loadDirectory(missing);

      expect(result.ok, isFalse);
      expect(_hasCode(result, 'OGL-MOD-501'), isTrue);
    });

    test('传入文件路径（非目录）与空路径 → OGL-MOD-501', () async {
      final Directory root = _tempRoot();
      _write(root, 'mod.json', _manifest());
      final String filePath = '${root.path}/mod.json';

      final ModLoadResult notDir = await loader.loadDirectory(filePath);
      final ModLoadResult empty = await loader.loadDirectory('   ');

      expect(notDir.ok, isFalse);
      expect(_hasCode(notDir, 'OGL-MOD-501'), isTrue);
      expect(empty.ok, isFalse);
      expect(_hasCode(empty, 'OGL-MOD-501'), isTrue);
    });
  });
}
