/// L0 内核级 · 引导完整性校验器：**Ed25519 清单签名** + **模块指纹**。
///
/// 威胁模型（见 `docs/guides/COLD_START.md` §6）：防御"打包后被注入/替换模块文件"、
/// "伪造扩展冒充官方模块"；不防御持有调试能力者的重打包。
///
/// 指纹算法（确定性，必须与构建脚本一致）：
/// 1. 递归列出模块目录内全部文件，按相对路径排序；
/// 2. 逐文件计算 `sha256(文件内容)`；
/// 3. 拼接每一行 `相对路径 + '\u0000' + 文件哈希 + '\n'`；
/// 4. 对拼接结果取 `sha256` 作为目录指纹。
///
/// 两种模块条目（schema 见 `docs/guides/BOOT_TRUST_CHAIN.md` §2.4）：
/// - **资产型**（`size`/`kind: asset`）：逐文件指纹——读 `assets/<path>` 字节，
///   算 `sha256` 比对，同时比对字节数；可注入 `assetReader`（测试/平台差异），
///   缺省按 `InMemoryBootFileSystem` 同路径读 `assets/<path>`；
/// - **目录型**（旧式）：目录指纹（`directoryFingerprint`），逻辑保持不变。
///
/// 非法条目（缺字段 / id 重复 / path 逃逸 / sha256 非 hex64 / 读取超时 / 读取失败）
/// **一律进 `IntegrityReport` 的失败项并带原因**，不静默丢弃、不静默通过。
library;

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

import '../contract/module.dart';
import 'boot_fs.dart';
import 'boot_manifest.dart';

/// 资产读取函数（入参为相对 `assets/` 的资源路径；不存在返回 `null`）。
typedef BootAssetReader = Future<List<int>?> Function(String path);

/// 单个模块的完整性结果。
class ModuleIntegrityResult {
  /// 创建结果。
  const ModuleIntegrityResult({
    required this.entry,
    required this.ok,
    this.actualSha256,
    this.reason,
  });

  /// 对应的清单条目。
  final BootModuleEntry entry;

  /// 是否通过校验。
  final bool ok;

  /// 实际计算的指纹（资产不存在/读取失败时为 `null`）。
  final String? actualSha256;

  /// 失败原因（通过时为 `null`）。
  final String? reason;

  @override
  String toString() =>
      '${entry.id}: ${ok ? 'OK' : 'FAILED${reason == null ? '' : ' ($reason)'}'}';
}

/// 完整性报告。
class IntegrityReport {
  /// 创建报告。
  const IntegrityReport({
    required this.results,
    required this.signatureValid,
    this.skippedModules = 0,
    this.skipReason,
  });

  /// 全部模块结果（含非法条目的失败项，**不静默丢**）。
  final List<ModuleIntegrityResult> results;

  /// 清单签名是否有效。
  final bool signatureValid;

  /// 因层级过滤而跳过的条目数（不参与校验）。
  final int skippedModules;

  /// 跳过/无校验对象的原因（`null` = 有校验对象且全部处理）。
  ///
  /// 清单未声明任何模块条目时这里是「空 = 设计内」的说明：核心模块是 AOT
  /// 编译产物，没有逐文件指纹对象（由 `coreDigest` 覆盖）。**不是**静默通过。
  final String? skipReason;

  /// 失败条目。
  List<ModuleIntegrityResult> get failures =>
      results.where((result) => !result.ok).toList();

  /// 条目校验是否全部通过。签名有效性单独由 [signatureValid] 给出
  /// （boot_loader 在 Stage 1 已对签名做 fail-closed 早退，因此这里只看条目结果）。
  bool get allPassed => failures.isEmpty;

  /// 通过数量。
  int get verifiedCount => results.where((result) => result.ok).length;

  /// 失败模块 ID 列表。
  List<String> get failedModuleIds =>
      failures.map((result) => result.entry.id).toList();

  /// 序列化（诊断 / 测试断言用）。
  Map<String, Object?> toJson() => <String, Object?>{
        'signatureValid': signatureValid,
        'verified': verifiedCount,
        'total': results.length,
        'skippedModules': skippedModules,
        if (skipReason != null) 'skipReason': skipReason,
        'failures': <Object?>[
          for (final failure in failures)
            <String, Object?>{
              'id': failure.entry.id,
              'path': failure.entry.path,
              'expected': failure.entry.sha256,
              'actual': failure.actualSha256,
              'reason': failure.reason,
            },
        ],
      };

  @override
  String toString() =>
      'IntegrityReport(verified=$verifiedCount/${results.length}, '
      'skipped=$skippedModules, failures=$failedModuleIds, '
      'signatureValid=$signatureValid${skipReason == null ? '' : ', skipReason=$skipReason'})';
}

/// 引导完整性校验器。
class BootIntegrityVerifier {
  /// 创建校验器。
  ///
  /// [releasePublicKey] 为 32 字节 Ed25519 公钥（由发布流程持有私钥签名）。
  /// [assetReader] 可选：读资产型条目的字节（缺省读 `assets/<path>`）；
  /// [readTimeout] 单条资产读取超时（超时 = 校验失败，不抛异常）。
  BootIntegrityVerifier({
    required this.fileSystem,
    required List<int> releasePublicKey,
    BootAssetReader? assetReader,
    this.readTimeout = const Duration(seconds: 5),
  })  : releasePublicKey = List<int>.unmodifiable(releasePublicKey),
        _assetReader = assetReader;

  /// Ed25519 公钥长度（字节）。
  static const int ed25519PublicKeyLength = 32;

  /// 文件系统。
  final BootFileSystem fileSystem;

  /// 发布公钥。
  final List<int> releasePublicKey;

  /// 单条资产读取超时。
  final Duration readTimeout;

  /// 注入的资产读取函数（`null` = 按 `assets/<path>` 从 [fileSystem] 读）。
  final BootAssetReader? _assetReader;

  final Ed25519 _ed25519 = Ed25519();

  /// 校验清单签名（覆盖 `canonicalPayloadBytes()`）。
  Future<bool> verifySignature(BootManifest manifest) async {
    final signatureBase64 = manifest.signature;
    if (signatureBase64 == null || signatureBase64.isEmpty) {
      return false;
    }
    if (releasePublicKey.length != ed25519PublicKeyLength) {
      return false;
    }
    List<int> signatureBytes;
    try {
      signatureBytes = base64.decode(signatureBase64);
    } on FormatException {
      return false;
    }
    try {
      final publicKey = SimplePublicKey(
        releasePublicKey,
        type: KeyPairType.ed25519,
      );
      final signature = Signature(signatureBytes, publicKey: publicKey);
      return await _ed25519.verify(
        manifest.canonicalPayloadBytes(),
        signature: signature,
      );
    } catch (_) {
      return false;
    }
  }

  /// 校验全部（或指定层级的）模块条目。
  ///
  /// 处理顺序：畸形占位条目 → 清单条目（含非法条目、id 重复条目、资产型、
  /// 目录型）。**任何问题都产出失败结果**（带 `reason`），不静默丢。
  Future<IntegrityReport> verifyModules(
    BootManifest manifest, {
    Set<ModuleLayer>? layers,
    bool signatureValid = false,
  }) async {
    final results = <ModuleIntegrityResult>[];
    var skipped = 0;

    // 1) 畸形占位条目（`modules[]` 里的非对象项 / `modules` 非数组）。
    for (final invalid in manifest.invalidModuleItems) {
      results.add(ModuleIntegrityResult(
        entry: invalid,
        ok: false,
        reason: invalid.parseIssue ?? '模块条目畸形（无法解析）',
      ));
    }

    final duplicates = manifest.duplicateModuleIds.toSet();
    for (final entry in manifest.modules) {
      // 层级过滤只作用于目录型条目（其 `layer` 是必填字段）；资产型条目
      // 只有在显式声明了 `layer` 且不在过滤集合内时才跳过。
      final filteredOut = layers != null &&
          (entry.isAssetEntry
              ? (entry.layer != null && !layers.contains(entry.layer))
              : (entry.layer == null || !layers.contains(entry.layer)));
      if (filteredOut) {
        skipped++;
        continue;
      }
      if (duplicates.contains(entry.id)) {
        results.add(ModuleIntegrityResult(
          entry: entry,
          ok: false,
          reason: '模块 ID 重复: ${entry.id}（清单中同一 id 出现多次，无法确定'
              '哪一份是官方声明）',
        ));
        continue;
      }
      results.add(await verifyModule(entry));
    }

    final noEntries =
        manifest.modules.isEmpty && manifest.invalidModuleItems.isEmpty;
    return IntegrityReport(
      results: results,
      signatureValid: signatureValid,
      skippedModules: skipped,
      skipReason: noEntries
          ? '清单未声明模块条目：无逐文件/目录指纹校验对象'
              '（AOT 核心由 coreDigest 覆盖，属设计内）'
          : (results.isEmpty && skipped > 0 ? '全部条目被层级过滤跳过' : null),
    );
  }

  /// 校验单个模块条目（按条目形状分派）。
  Future<ModuleIntegrityResult> verifyModule(BootModuleEntry entry) async {
    if (entry.parseIssue != null) {
      return ModuleIntegrityResult(
        entry: entry,
        ok: false,
        reason: entry.parseIssue,
      );
    }
    if (entry.isAssetEntry) {
      return verifyAssetModule(entry);
    }
    if (!entry.isWellFormed) {
      return ModuleIntegrityResult(
        entry: entry,
        ok: false,
        reason: '清单条目不完整（缺少 id/layer/path/sha256/version）',
      );
    }
    if (!isSafeRelativePath(entry.path)) {
      return ModuleIntegrityResult(
        entry: entry,
        ok: false,
        reason: 'path 非法（逃逸或绝对路径）: ${entry.path}',
      );
    }
    final actual = await directoryFingerprint(fileSystem, entry.path);
    if (actual == null) {
      return ModuleIntegrityResult(
        entry: entry,
        ok: false,
        reason: '模块目录不存在或为空: ${entry.path}',
      );
    }
    final ok = actual == entry.sha256;
    return ModuleIntegrityResult(
      entry: entry,
      ok: ok,
      actualSha256: actual,
      reason: ok ? null : '指纹不匹配（期望 ${entry.sha256}，实际 $actual）',
    );
  }

  /// 校验资产型条目：读 `assets/<path>` 字节 → sha256 比对 + 字节数比对。
  ///
  /// 失败原因覆盖：字段非法 / 资源不存在 / 读取异常 / 读取超时 / 大小不匹配 /
  /// sha256 不匹配。**读取异常与超时都收敛为失败结果**（不向上抛），
  /// 由调用方按既有"失败 = 安全模式/阻断"路径处理。
  Future<ModuleIntegrityResult> verifyAssetModule(BootModuleEntry entry) async {
    final issue = entry.assetValidationIssue;
    if (issue != null) {
      return ModuleIntegrityResult(entry: entry, ok: false, reason: issue);
    }
    final declaredSize = entry.size!;
    List<int>? bytes;
    try {
      final read = _readAsset(entry.path);
      bytes = readTimeout <= Duration.zero
          ? await read
          : await read.timeout(readTimeout);
    } on TimeoutException {
      return ModuleIntegrityResult(
        entry: entry,
        ok: false,
        reason:
            '读取资源超时（>${readTimeout.inMilliseconds}ms）: assets/${entry.path}',
      );
    } catch (error) {
      return ModuleIntegrityResult(
        entry: entry,
        ok: false,
        reason: '读取资源失败: assets/${entry.path}（$error）',
      );
    }
    if (bytes == null) {
      return ModuleIntegrityResult(
        entry: entry,
        ok: false,
        reason: '资源不存在或为空: assets/${entry.path}',
      );
    }
    final actual = hashBytes(bytes);
    if (bytes.length != declaredSize) {
      return ModuleIntegrityResult(
        entry: entry,
        ok: false,
        actualSha256: actual,
        reason: '大小不匹配（期望 $declaredSize 字节，实际 ${bytes.length} 字节）',
      );
    }
    final ok = actual == entry.sha256;
    return ModuleIntegrityResult(
      entry: entry,
      ok: ok,
      actualSha256: actual,
      reason: ok ? null : 'sha256 不匹配（期望 ${entry.sha256}，实际 $actual）',
    );
  }

  Future<List<int>?> _readAsset(String path) {
    final injected = _assetReader;
    if (injected != null) {
      return injected(path);
    }
    return fileSystem.readBytes('assets/$path');
  }

  /// 计算目录指纹；目录不存在或为空返回 `null`。
  static Future<String?> directoryFingerprint(
    BootFileSystem fileSystem,
    String directory,
  ) async {
    final base = directory.endsWith('/')
        ? directory.substring(0, directory.length - 1)
        : directory;
    // ★ 算法要求「按相对路径排序」后再拼接：自定义 BootFileSystem 忘了排序时
    //   指纹会对不上（所有模块被误判篡改）。这里防御性排序，成本可忽略。
    final files = (await fileSystem.listFilesRecursive(base)).toList()..sort();
    if (files.isEmpty) {
      return null;
    }
    final buffer = StringBuffer();
    for (final relativePath in files) {
      final bytes = await fileSystem.readBytes('$base/$relativePath');
      if (bytes == null) {
        // 列出后消失（并发删除/篡改）：一律视为校验失败。
        return null;
      }
      buffer.write(relativePath);
      buffer.write('\u0000');
      buffer.write(hashBytes(bytes));
      buffer.write('\n');
    }
    return hashBytes(utf8.encode(buffer.toString()));
  }

  /// 计算字节的 SHA-256（小写十六进制）。
  static String hashBytes(List<int> bytes) =>
      crypto.sha256.convert(bytes).toString();
}
