/// 逐模块签名/指纹校验测试（v28.13 批3-C）。
///
/// 覆盖资产型模块条目（`id`/`path`/`sha256`/`size`/可选 `signature`）的
/// 解析校验与逐文件指纹比对：空清单、非法条目（缺字段 / 重复 id / 路径逃逸 /
/// 坏 hex / 字段类型错）、sha 不匹配、sha 匹配、读取失败 / 超时、
/// 畸形条目不被静默丢弃、延后校验（`deferModuleIntegrity`）不丢错误。
///
/// schema 见 `docs/guides/BOOT_TRUST_CHAIN.md` §2.4。
library;

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/kernel/boot/boot_fs.dart';
import 'package:ohgithublost/kernel/boot/boot_loader.dart';
import 'package:ohgithublost/kernel/boot/boot_manifest.dart';
import 'package:ohgithublost/kernel/boot/integrity_verifier.dart';
import 'package:ohgithublost/kernel/boot/trust_warnings.dart';
import 'package:ohgithublost/kernel/diagnostics.dart';

const String _assetText = 'hello-asset-payload';
const String _assetPath = 'modules/mod.bin';
const String _manifestPath = 'assets/boot/manifest.json';

String _sha(List<int> bytes) => BootIntegrityVerifier.hashBytes(bytes);

/// 构造只有 `modules` 有差异的清单。
BootManifest _manifestWith(List<Object?> modules) => BootManifest.fromJson(
      <String, Object?>{
        'schema': 1,
        'appVersion': '1.0.0',
        'buildId': 'modules-test',
        'generatedAt': '2026-01-01T00:00:00Z',
        'modules': modules,
      },
    );

/// 合法的资产型条目（默认与 [_assetText] 的 sha / size 匹配）。
Map<String, Object?> _assetEntry({
  String id = 'asset.mod.bin',
  String path = _assetPath,
  String? sha256,
  Object? size = 19, // 'hello-asset-payload'.length
  Object? signature,
}) =>
    <String, Object?>{
      'id': id,
      'kind': 'asset',
      'path': path,
      'sha256': sha256 ?? _sha(utf8.encode(_assetText)),
      'size': size,
      if (signature != null) 'signature': signature,
    };

/// 校验器：内存文件系统里放 `assets/<_assetPath>`，公钥仅占位（不影响指纹）。
BootIntegrityVerifier _verifier({
  BootAssetReader? reader,
  Duration readTimeout = const Duration(seconds: 5),
  Map<String, List<int>>? files,
}) =>
    BootIntegrityVerifier(
      fileSystem: InMemoryBootFileSystem(files ??
          <String, List<int>>{
            'assets/$_assetPath': utf8.encode(_assetText),
          }),
      releasePublicKey: List<int>.filled(32, 7),
      assetReader: reader,
      readTimeout: readTimeout,
    );

/// 引导台（签名用临时密钥对，断言只看模块校验结论）。
class _SignedBoot {
  _SignedBoot({
    required this.fs,
    required this.publicKey,
    required this.loader,
    required this.warnings,
  });

  final InMemoryBootFileSystem fs;
  final List<int> publicKey;
  final BootLoader loader;
  final TrustWarningCollector warnings;
}

Future<_SignedBoot> _signedBoot(
  List<Object?> modules, {
  required bool deferModuleIntegrity,
}) async {
  final algorithm = Ed25519();
  final keyPair = await algorithm.newKeyPair();
  final publicKey = await keyPair.extractPublicKey();

  final payload = <String, Object?>{
    'schema': 1,
    'appVersion': '1.0.0',
    'buildId': 'modules-test',
    'generatedAt': '2026-01-01T00:00:00Z',
    'modules': modules,
  };
  final signature = await algorithm.sign(
    utf8.encode(canonicalJsonEncode(payload)),
    keyPair: keyPair,
  );

  final fs = InMemoryBootFileSystem(<String, List<int>>{
    'assets/$_assetPath': utf8.encode(_assetText),
  });
  fs.writeText(
    _manifestPath,
    jsonEncode(<String, Object?>{
      ...payload,
      'signature': base64.encode(signature.bytes),
    }),
  );

  final diagnostics = KernelDiagnostics(appVersion: 'test');
  final warnings = TrustWarningCollector();
  final verifier = BootIntegrityVerifier(
    fileSystem: fs,
    releasePublicKey: publicKey.bytes,
  );
  return _SignedBoot(
    fs: fs,
    publicKey: publicKey.bytes,
    warnings: warnings,
    loader: BootLoader(
      fileSystem: fs,
      verifier: verifier,
      diagnostics: diagnostics,
      warnings: warnings,
      manifestPath: _manifestPath,
      developmentBypass: false,
      deferModuleIntegrity: deferModuleIntegrity,
    ),
  );
}

void main() {
  group('资产型模块条目（逐文件指纹）', () {
    test('空 modules：通过，但报告显式标注 skippedModules=0 / skipReason', () async {
      final report = await _verifier().verifyModules(
        _manifestWith(const <Object?>[]),
        signatureValid: true,
      );
      expect(report.allPassed, isTrue);
      expect(report.results, isEmpty);
      expect(report.verifiedCount, 0);
      expect(report.skippedModules, 0);
      expect(report.skipReason, isNotNull);
      expect(report.skipReason, contains('设计内'));
      expect(report.toJson()['skippedModules'], 0);
      expect(report.toJson()['skipReason'], isNotNull);
      expect(report.signatureValid, isTrue);
    });

    test('sha256 与 size 均匹配 → 通过', () async {
      final report = await _verifier().verifyModules(
        _manifestWith(<Object?>[_assetEntry()]),
      );
      expect(report.allPassed, isTrue);
      expect(report.verifiedCount, 1);
      expect(report.skippedModules, 0);
      expect(report.skipReason, isNull);
    });

    test('sha256 不匹配 → 失败并带期望/实际', () async {
      final report = await _verifier().verifyModules(
        _manifestWith(<Object?>[
          _assetEntry(sha256: '0' * 64),
        ]),
      );
      expect(report.allPassed, isFalse);
      expect(report.failedModuleIds, <String>['asset.mod.bin']);
      final failure = report.failures.single;
      expect(failure.reason, contains('sha256 不匹配'));
      expect(failure.actualSha256, _sha(utf8.encode(_assetText)));
    });

    test('size 不匹配 → 失败（即使 sha 正确也拒）', () async {
      final report = await _verifier().verifyModules(
        _manifestWith(<Object?>[
          _assetEntry(size: 999),
        ]),
      );
      expect(report.allPassed, isFalse);
      expect(report.failures.single.reason, contains('大小不匹配'));
    });

    test('可选 signature 字段：非空字符串可接受，空字符串被拒', () async {
      final okReport = await _verifier().verifyModules(
        _manifestWith(<Object?>[
          _assetEntry(signature: 'c2lnbmF0dXJl'),
        ]),
      );
      expect(okReport.allPassed, isTrue);

      final badReport = await _verifier().verifyModules(
        _manifestWith(<Object?>[
          _assetEntry(signature: ''),
        ]),
      );
      expect(badReport.allPassed, isFalse);
      expect(badReport.failures.single.reason, contains('signature'));
    });
  });

  group('非法条目必须被拒且报告里有原因（不静默丢）', () {
    test('缺少 id / sha256 / size 的条目', () async {
      final missingId = Map<String, Object?>.from(_assetEntry())..remove('id');
      // 三个条目必须用不同 id：同 id 会先命中「重复 id」分支，测不到各字段校验。
      final missingSha = Map<String, Object?>.from(_assetEntry())
        ..['id'] = 'asset.mod.sha'
        ..remove('sha256');
      final missingSize = Map<String, Object?>.from(_assetEntry())
        ..['id'] = 'asset.mod.size'
        ..remove('size');

      final report = await _verifier().verifyModules(
        _manifestWith(<Object?>[missingId, missingSha, missingSize]),
      );
      expect(report.allPassed, isFalse);
      expect(report.failures, hasLength(3));
      final reasons = report.failures.map((f) => f.reason ?? '').toList();
      expect(reasons[0], contains('id'));
      // 缺 sha256 的条目仍是资产型（有 size）→ sha256 格式非法。
      expect(reasons[1], contains('sha256'));
      // 缺 size 的资产型条目 → assetValidationIssue 报 size 非法。
      expect(reasons[2], contains('size'));
    });

    test('字段类型错误（size 为字符串）', () async {
      final report = await _verifier().verifyModules(
        _manifestWith(<Object?>[
          <String, Object?>{
            'id': 'asset.bad.type',
            'kind': 'asset',
            'path': _assetPath,
            'sha256': _sha(utf8.encode(_assetText)),
            'size': '20',
          },
        ]),
      );
      expect(report.allPassed, isFalse);
      expect(report.failures.single.reason, contains('size 字段类型非法'));
    });

    test('重复 id：两条同名条目都被拒', () async {
      final report = await _verifier().verifyModules(
        _manifestWith(<Object?>[
          _assetEntry(),
          _assetEntry(path: 'modules/other.bin'),
        ]),
      );
      expect(report.allPassed, isFalse);
      expect(report.failures, hasLength(2));
      for (final failure in report.failures) {
        expect(failure.reason, contains('模块 ID 重复'));
      }
    });

    test('路径逃逸（../ 与绝对路径）被拒', () async {
      final report = await _verifier().verifyModules(
        _manifestWith(<Object?>[
          _assetEntry(id: 'asset.escape', path: '../secret.bin'),
          _assetEntry(id: 'asset.abs', path: '/etc/passwd'),
          _assetEntry(id: 'asset.back', path: 'modules\\mod.bin'),
        ]),
      );
      expect(report.allPassed, isFalse);
      expect(report.failures, hasLength(3));
      for (final failure in report.failures) {
        expect(failure.reason, contains('path 非法'));
      }
    });

    test('坏 sha256（非 hex / 长度不对）被拒', () async {
      final report = await _verifier().verifyModules(
        _manifestWith(<Object?>[
          _assetEntry(id: 'asset.nonhex', sha256: 'z' * 64),
          _assetEntry(id: 'asset.short', sha256: 'deadbeef'),
        ]),
      );
      expect(report.allPassed, isFalse);
      expect(report.failures, hasLength(2));
      for (final failure in report.failures) {
        expect(failure.reason, contains('sha256 格式非法'));
      }
    });

    test('畸形条目（非对象）不静默丢弃：报告里有带原因的失败项', () async {
      final manifest = _manifestWith(<Object?>[
        'not-an-object',
        _assetEntry(),
      ]);
      expect(manifest.invalidModuleEntries, 1);
      expect(manifest.invalidModuleItems, hasLength(1));
      expect(manifest.modules, hasLength(1));

      final report = await _verifier().verifyModules(manifest);
      expect(report.allPassed, isFalse);
      final malformed = report.failures.single;
      expect(malformed.entry.index, 0);
      expect(malformed.reason, contains('不是对象'));
    });
  });

  group('读取失败 / 超时（收敛为失败结果，不向上抛）', () {
    test('资源不存在（reader 返回 null）', () async {
      final report = await _verifier(
        reader: (String path) async => null,
      ).verifyModules(_manifestWith(<Object?>[_assetEntry()]));
      expect(report.allPassed, isFalse);
      expect(report.failures.single.reason, contains('资源不存在'));
    });

    test('读取抛异常 → 失败结果带原因', () async {
      final report = await _verifier(
        reader: (String path) async => throw StateError('disk gone'),
      ).verifyModules(_manifestWith(<Object?>[_assetEntry()]));
      expect(report.allPassed, isFalse);
      expect(report.failures.single.reason, contains('读取资源失败'));
    });

    test('读取超时（readTimeout）→ 失败结果带原因', () async {
      final report = await _verifier(
        readTimeout: const Duration(milliseconds: 1),
        reader: (String path) => Future<List<int>?>.delayed(
          const Duration(milliseconds: 60),
          () => utf8.encode(_assetText),
        ),
      ).verifyModules(_manifestWith(<Object?>[_assetEntry()]));
      expect(report.allPassed, isFalse);
      expect(report.failures.single.reason, contains('读取资源超时'));
    });

    test('注入 reader 可替代文件系统（无需真实 asset 通道）', () async {
      final report = await _verifier(
        files: <String, List<int>>{},
        reader: (String path) async =>
            path == _assetPath ? utf8.encode(_assetText) : null,
      ).verifyModules(_manifestWith(<Object?>[_assetEntry()]));
      expect(report.allPassed, isTrue);
      expect(report.verifiedCount, 1);
    });
  });

  group('延后校验路径（deferModuleIntegrity）不丢错误', () {
    test('run() 放行且 integrity 为 null；verifyDeferredModules 报出 sha 失败',
        () async {
      final boot = await _signedBoot(
        <Object?>[_assetEntry(sha256: '1' * 64)],
        deferModuleIntegrity: true,
      );
      final result = await boot.loader.run();
      expect(result.succeeded, isTrue);
      expect(result.integrity, isNull);

      final report = await boot.loader.verifyDeferredModules();
      expect(report, isNotNull);
      expect(report!.allPassed, isFalse);
      expect(report.failedModuleIds, <String>['asset.mod.bin']);
      expect(report.failures.single.reason, contains('sha256 不匹配'));
      expect(boot.warnings.count, greaterThan(0));
      expect(boot.warnings.hasDanger, isTrue);
      expect(boot.warnings.mostSevere?.code,
          BootWarningCodes.moduleIntegrityFailed);
    });

    test('延后路径下非法条目同样进失败项（不静默通过）', () async {
      final boot = await _signedBoot(
        <Object?>[_assetEntry(path: '../escape.bin')],
        deferModuleIntegrity: true,
      );
      final result = await boot.loader.run();
      expect(result.succeeded, isTrue);

      final report = await boot.loader.verifyDeferredModules();
      expect(report, isNotNull);
      expect(report!.allPassed, isFalse);
      expect(report.failures.single.reason, contains('path 非法'));
    });

    test('即时模式：资产型条目通过时 Stage 2 通过且不安全模式', () async {
      final boot = await _signedBoot(
        <Object?>[_assetEntry()],
        deferModuleIntegrity: false,
      );
      final result = await boot.loader.run();
      expect(result.succeeded, isTrue);
      expect(result.safeMode, isFalse);
      expect(result.integrity, isNotNull);
      expect(result.integrity!.verifiedCount, 1);
      expect(boot.warnings.count, 0);
    });
  });

  group('旧式目录型条目回归（形状判定不串台）', () {
    test('目录指纹条目仍按 directoryFingerprint 校验', () async {
      final fs = InMemoryBootFileSystem(<String, List<int>>{
        'lib/base/net/net_engine.dart': utf8.encode('class NetEngine {}'),
      });
      final fingerprint =
          await BootIntegrityVerifier.directoryFingerprint(fs, 'lib/base/net');
      final manifest = _manifestWith(<Object?>[
        <String, Object?>{
          'id': 'base.net',
          'layer': 'base',
          'path': 'lib/base/net',
          'sha256': fingerprint,
          'version': '0.1.0',
        },
      ]);
      final entry = manifest.modules.single;
      expect(entry.isAssetEntry, isFalse);

      final verifier = BootIntegrityVerifier(
        fileSystem: fs,
        releasePublicKey: List<int>.filled(32, 7),
      );
      final report = await verifier.verifyModules(manifest);
      expect(report.allPassed, isTrue);
      expect(report.verifiedCount, 1);
    });
  });
}
