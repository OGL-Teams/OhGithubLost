/// 引导清单注入校验（纯 Dart 快速版，替代构建腿里 `flutter test` 那一步）。
///
/// 用法：`dart run tool/verify_boot_define.dart dart_define.json`
///
/// 校验 `dart_define.json` 中的 `OGL_BOOT_MANIFEST`：非空、可解析、schema
/// 受支持、模块条目合法、签名能被内嵌公钥验证（防空注入回归）。
/// 只依赖纯 Dart 库（不拉 flutter_test），秒级完成。
library;

import 'dart:convert';
import 'dart:io';

import 'package:ohgithublost/kernel/boot/boot_fs.dart';
import 'package:ohgithublost/kernel/boot/boot_manifest.dart';
import 'package:ohgithublost/kernel/boot/integrity_verifier.dart';
import 'package:ohgithublost/kernel/boot/release_trust_root.dart';

Future<void> main(List<String> args) async {
  final String path = args.isNotEmpty ? args.first : 'dart_define.json';
  final Object? decodedFile = jsonDecode(File(path).readAsStringSync());
  if (decodedFile is! Map<String, dynamic>) {
    stderr.writeln('FAIL: $path 不是 JSON 对象');
    exitCode = 1;
    return;
  }
  final Object? raw = decodedFile['OGL_BOOT_MANIFEST'];
  if (raw is! String || raw.isEmpty) {
    stderr.writeln('FAIL: 未注入 OGL_BOOT_MANIFEST');
    exitCode = 1;
    return;
  }
  final Object? decoded = jsonDecode(raw);
  if (decoded is! Map<Object?, Object?>) {
    stderr.writeln('FAIL: OGL_BOOT_MANIFEST 不是 JSON 对象');
    exitCode = 1;
    return;
  }
  final Map<String, Object?> json = <String, Object?>{
    for (final MapEntry<Object?, Object?> entry in decoded.entries)
      entry.key.toString(): entry.value,
  };

  final BootManifest manifest = BootManifest.fromJson(json);
  if (!manifest.isSigned) {
    stderr.writeln('FAIL: 注入的清单没有签名');
    exitCode = 1;
    return;
  }
  if (!manifest.isSchemaSupported) {
    stderr.writeln('FAIL: 清单 schema 不受支持（${manifest.schema}）');
    exitCode = 1;
    return;
  }
  if (manifest.invalidModuleEntries != 0) {
    stderr.writeln(
      'FAIL: 清单含 ${manifest.invalidModuleEntries} 个畸形模块条目',
    );
    exitCode = 1;
    return;
  }
  for (final BootModuleEntry module in manifest.modules) {
    if (!module.isWellFormed) {
      stderr.writeln('FAIL: 模块条目不合法（${module.id}）');
      exitCode = 1;
      return;
    }
  }

  final BootIntegrityVerifier verifier = BootIntegrityVerifier(
    fileSystem: InMemoryBootFileSystem(),
    releasePublicKey: kOgLReleasePublicKey,
  );
  final bool verified = await verifier.verifySignature(manifest);
  if (!verified) {
    stderr.writeln(
      'FAIL: 注入清单的签名无法被内嵌公钥验证（信任链断裂）',
    );
    exitCode = 1;
    return;
  }
  stdout.writeln('引导清单注入校验通过（${manifest.appVersion}）');
}
