/// 契约测试：`ogLDependencyLicenses()` 与 `pubspec.yaml` 的依赖集合一致。
///
/// 关于页的「依赖清单」是开源许可披露页的事实源——漏列一个包就是合规
/// 事实错误（例如曾漏 `flutter_soloud` / `dynamic_color`）。这里直接解析
/// `pubspec.yaml` 与清单做集合比对，不依赖 `package:yaml`。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/controller/format/project_info.dart';

/// 从 pubspec 的 `dependencies:` 段抽出外部包名（排除 `flutter` 与 `sdk`）。
Set<String> _pubspecDependencies() {
  final List<String> lines = File('pubspec.yaml').readAsLinesSync();
  final Set<String> names = <String>{};
  bool inDeps = false;
  for (final String raw in lines) {
    final String line = raw.replaceAll('\r', '');
    if (!inDeps) {
      if (line.trimRight() == 'dependencies:') {
        inDeps = true;
      }
      continue;
    }
    if (line.isNotEmpty && !line.startsWith(' ')) {
      break; // 下一顶层段（dev_dependencies 等）
    }
    if (!line.startsWith('  ') || line.startsWith('   ')) {
      continue;
    }
    final String body = line.trim();
    if (body.isEmpty || body.startsWith('#') || body.startsWith('-')) {
      continue;
    }
    final int colon = body.indexOf(':');
    if (colon <= 0) {
      continue;
    }
    final String name = body.substring(0, colon).trim();
    if (name == 'flutter') {
      continue;
    }
    names.add(name);
  }
  return names;
}

void main() {
  test('依赖清单与 pubspec.yaml 的 dependencies 集合一致', () {
    final Set<String> pubspec = _pubspecDependencies();
    final Set<String> listed =
        ogLDependencyLicenses().map((OgLDependencyLicense d) => d.name).toSet();
    expect(pubspec, isNotEmpty);
    expect(listed, pubspec, reason: '关于页许可清单必须与 pubspec 依赖一致（漏列或多列都是事实错误）');
  });

  test('每项都有非空 license 与 purpose', () {
    for (final OgLDependencyLicense d in ogLDependencyLicenses()) {
      expect(d.name, isNotEmpty);
      expect(d.license, isNotEmpty, reason: '${d.name} 缺 license');
      expect(d.purpose, isNotEmpty, reason: '${d.name} 缺 purpose');
    }
  });
}
