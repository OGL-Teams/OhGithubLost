/// L0 内核级 · 启动层（BootLoader）：六阶段引导序列。
///
/// ```
/// Stage 0 清单自检  ▸ schema 版本与条目合法性
/// Stage 1 签名校验  ▸ Ed25519（公钥内嵌）
/// Stage 2 模块校验  ▸ base/domain/surface 官方模块目录指纹（BL 锁）
/// Stage 3 扩展策略  ▸ 主题不设限 / Mod 放行 +总线告警
/// Stage 4 就绪上报  ▸ 阶段耗时、告警清单、安全模式标记
/// ```
///
/// 语义约定：
/// - **拒绝启动**（签名无效 / 清单损坏 / schema 不支持）返回 `succeeded == false`，
///   由内核抛出 `KernelBootException`；
/// - **安全模式**（部分官方模块被排除）返回 `succeeded == true && safeMode == true`，
///   被排除模块的 ID 由 `excludedModules` 给出，内核据此过滤模块清单。
///   **仅即时校验模式可达**：延后模式（`deferModuleIntegrity`）下首帧前不校验，
///   失败时模块已装配，走"替换失败界面"这条更严格的路径，所以
///   `safeMode` 恒为 `false`、`integrityDeferred == true`（审计 b4c #29）。
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kDebugMode;

import '../diagnostics.dart';
import 'boot_fs.dart';
import 'boot_manifest.dart';
import 'integrity_verifier.dart';
import 'trust_policy.dart';
import 'trust_warnings.dart';

/// 一个引导阶段的执行结果。
class BootStage {
  /// 创建阶段结果。
  const BootStage({
    required this.name,
    required this.ok,
    required this.duration,
    this.detail,
    this.deferred = false,
  });

  /// 阶段名（`boot.self_check` / `boot.signature` / …）。
  final String name;

  /// 是否通过。
  final bool ok;

  /// 耗时。
  final Duration duration;

  /// 补充说明（失败原因等）。
  final String? detail;

  /// 是否延后到首帧后校验（`ok: true` 时仅表示登记成功，不代表已验完）。
  final bool deferred;

  /// 序列化。
  Map<String, Object?> toJson() => <String, Object?>{
        'name': name,
        'ok': ok,
        'ms': duration.inMicroseconds / 1000,
        if (detail != null) 'detail': detail,
        if (deferred) 'deferred': true,
      };

  @override
  String toString() {
    final String suffix = deferred
        ? ' DEFERRED'
        : (ok ? '' : ' FAILED${detail == null ? '' : ' ($detail)'}');
    return '$name ${duration.inMilliseconds}ms$suffix';
  }
}

/// 引导结果。
class BootResult {
  /// 创建结果。
  const BootResult({
    required this.succeeded,
    required this.safeMode,
    required this.stages,
    required this.trustWarnings,
    this.manifest,
    this.integrity,
    this.failureReason,
    this.excludedModules = const <String>[],
    this.integrityDeferred = false,
  });

  /// 是否允许继续启动。
  final bool succeeded;

  /// 是否进入安全模式（存在被排除的官方模块）。
  ///
  /// ★ 审计 b4c #29：本标记**只在即时校验模式**（`deferModuleIntegrity == false`）
  ///   可达。延后模式下官方模块完整性校验移到首帧后，失败时模块已装配、
  ///   无法事后排除，走的是"替换失败界面"这条**更严格**的路径（见
  ///   `BootLoader.verifyDeferredModules`），因此延后模式恒为 `false`。
  ///   需要区分「未校验」与「校验通过」的调用方看 [integrityDeferred]。
  final bool safeMode;

  /// 官方模块完整性校验是否被延后到首帧之后（见 `BootLoader.deferModuleIntegrity`）。
  ///
  /// 为 `true` 时 [integrity] 必为 `null`（首帧前的结论是"尚未校验"），
  /// 组合根必须消费 `verifyDeferredModules` 的结果。
  final bool integrityDeferred;

  /// 阶段结果（按执行顺序）。
  final List<BootStage> stages;

  /// 本次引导产生的信任告警（**必须**被 UI 触达，见 docs/guides/COLD_START.md）。
  final List<BootTrustWarning> trustWarnings;

  /// 引导清单（拒绝启动时为 `null`）。
  final BootManifest? manifest;

  /// 完整性报告（拒绝启动时为 `null`）。
  final IntegrityReport? integrity;

  /// 拒绝启动的原因。
  final String? failureReason;

  /// 被拒绝装载的模块 ID。
  final List<String> excludedModules;

  /// 是否被拒绝启动。
  bool get isRefused => !succeeded;

  /// 各阶段耗时合计。
  Duration get totalDuration =>
      stages.fold(Duration.zero, (total, stage) => total + stage.duration);

  /// 单行摘要（日志与测试断言用）。
  String toSummary() {
    final buffer = StringBuffer()
      ..write('BootResult(succeeded=$succeeded, safeMode=$safeMode, ')
      ..write('stages=${stages.length}, ')
      ..write('warnings=${trustWarnings.length}, ')
      ..write('total=${totalDuration.inMilliseconds}ms');
    if (failureReason != null) {
      buffer.write(', reason=$failureReason');
    }
    if (excludedModules.isNotEmpty) {
      buffer.write(', excluded=$excludedModules');
    }
    buffer.write(')');
    return buffer.toString();
  }

  @override
  String toString() => toSummary();
}

/// 启动层。
class BootLoader {
  /// 创建启动层。
  ///
  /// [developmentBypass] 仅用于调试构建：允许清单缺失 / 未签名清单继续启动，
  /// 但**必然**产生一条 `OGL-BOOT-107` 告警，且在发布构建中必须为 `false`。
  /// ★ 审计 b1a P2-27：记录调用方是否请求过旁路，发布构建强制降级时仍告警，
  ///   不静默吞掉配置错误。
  BootLoader({
    required this.fileSystem,
    required this.verifier,
    required this.diagnostics,
    required this.warnings,
    this.policy = const BootTrustPolicy(),
    this.manifestPath = 'boot/manifest.json',
    bool developmentBypass = false,
    this.deferModuleIntegrity = false,
  })  : bypassRequested = developmentBypass,
        developmentBypass = _guardBypass(developmentBypass);

  /// 发布构建绝不信任调用方传来的 bypass：即使误配也强制关闭（§48 信任链不容旁路）。
  static bool _guardBypass(bool requested) {
    // ★ 2批B P2-3：仅 debug 构建允许旁路（profile 也是可分发产物）。
    return !kDebugMode && requested ? false : requested;
  }

  /// 文件系统（校验模块指纹用）。
  final BootFileSystem fileSystem;

  /// 完整性校验器。
  final BootIntegrityVerifier verifier;

  /// 诊断中枢。
  final KernelDiagnostics diagnostics;

  /// 信任告警收集器。
  final TrustWarningCollector warnings;

  /// 信任策略。
  final BootTrustPolicy policy;

  /// 引导清单路径（相对应用根）。
  final String manifestPath;

  /// 是否启用开发旁路（调试构建专用）。
  final bool developmentBypass;

  /// 调用方是否曾请求开发旁路（发布构建被降级时也要留痕告警）。
  final bool bypassRequested;

  /// 是否**延后** Stage 2（官方模块完整性校验）到首帧之后。
  ///
  /// 为什么：Stage 2 要逐文件算 sha256（清单声明模块条目时是真实磁盘 I/O），
  /// 放在首帧前会拖慢冷启动。延后的信任语义（见 [verifyDeferredModules]）：
  /// **延后 ≠ 跳过**——校验失败时组合根必须用失败界面替换正常功能，
  /// 比"安全模式"更严格（模块已装配、无法事后排除，因此直接拒绝）。
  final bool deferModuleIntegrity;

  /// 最近一次 [run] 的清单签名结论（`verifyDeferredModules` 复用；内部状态）。
  bool _signatureValid = false;

  /// 对扩展种类作出信任裁决（消费层装载 Mod / 主题时调用）。
  TrustDecision evaluateExtension(ExtensionKind kind) => policy.evaluate(kind);

  /// 执行五阶段引导序列。
  Future<BootResult> run() async {
    final stages = <BootStage>[];
    // ★ 审计 b4c #28：每次 run 都从"无延后清单 / 签名未通过"出发。此前
    //   `_deferredManifest` 只在成功解析时赋值、`_refuse` 不清 → 本次 run 被
    //   拒后 `verifyDeferredModules` 会拿**上一次**的清单去校验并正常返回
    //   `IntegrityReport`（可能 allPassed），fail-closed 契约在多次 run 场景失效。
    _deferredManifest = null;
    _signatureValid = false;

    // ★ 审计 b1a P2-27：请求了旁路却因非 debug 构建被降级 → 显式告警。
    if (bypassRequested && !developmentBypass) {
      diagnostics.warn(
        'BOOT',
        '开发旁路请求在非 debug 构建中被拒绝并强制关闭',
        code: BootWarningCodes.developmentBypass,
      );
      warnings.report(
        code: BootWarningCodes.developmentBypass,
        subject: 'config',
        severity: TrustSeverity.warn,
        message: '调用方请求了开发旁路，但发布/Profile 构建不允许旁路，已强制关闭',
      );
    }

    // ── Stage 0（读取）:引导清单 ────────────────────────────────────────
    final readWatch = Stopwatch()..start();
    Uint8List? bytes;
    try {
      final List<int>? raw = await fileSystem.readBytes(manifestPath);
      bytes = raw == null ? null : Uint8List.fromList(raw);
    } catch (error) {
      readWatch.stop();
      stages.add(BootStage(
        name: 'boot.manifest',
        ok: false,
        duration: readWatch.elapsed,
        detail: '读取失败: $error',
      ));
      return _refuse(
        stages,
        reason: '引导清单读取失败: $error',
        code: BootWarningCodes.manifestMissing,
        severity: TrustSeverity.danger,
        subject: 'manifest',
      );
    }
    readWatch.stop();

    BootManifest manifest;
    if (bytes == null) {
      if (!developmentBypass) {
        stages.add(BootStage(
          name: 'boot.manifest',
          ok: false,
          duration: readWatch.elapsed,
          detail: '清单缺失: $manifestPath',
        ));
        return _refuse(
          stages,
          reason: '引导清单缺失: $manifestPath',
          code: BootWarningCodes.manifestMissing,
          severity: TrustSeverity.danger,
          subject: 'manifest',
        );
      }
      diagnostics.warn(
        'BOOT',
        '开发旁路：引导清单缺失，跳过完整性校验',
        code: BootWarningCodes.developmentBypass,
      );
      warnings.report(
        code: BootWarningCodes.developmentBypass,
        subject: 'manifest',
        severity: TrustSeverity.info,
        message: '开发旁路已启用：跳过引导清单签名与模块指纹校验（仅调试构建可用）',
      );
      stages.add(BootStage(
        name: 'boot.manifest',
        ok: true,
        duration: readWatch.elapsed,
        detail: '开发旁路（清单缺失）',
      ));
      manifest = BootManifest.empty();
      _deferredManifest = manifest;
    } else {
      try {
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is! Map) {
          throw const FormatException('清单根节点必须是对象');
        }
        final json = <String, Object?>{};
        for (final entry in decoded.entries) {
          json[entry.key.toString()] = entry.value;
        }
        manifest = BootManifest.fromJson(json);
        _deferredManifest = manifest;
        stages.add(BootStage(
          name: 'boot.manifest',
          ok: true,
          duration: readWatch.elapsed,
        ));
      } catch (error) {
        stages.add(BootStage(
          name: 'boot.manifest',
          ok: false,
          duration: readWatch.elapsed,
          detail: '解析失败: $error',
        ));
        return _refuse(
          stages,
          reason: '引导清单解析失败: $error',
          code: BootWarningCodes.manifestMissing,
          severity: TrustSeverity.danger,
          subject: 'manifest',
        );
      }
    }

    // ── Stage 0（自检）:schema 与条目合法性 ─────────────────────────────
    final selfCheckWatch = Stopwatch()..start();
    // ★ 三类不合格都要拒：schema 不受支持 / 已解析条目字段不合法 /
    //   有被丢弃的畸形条目或 modules 字段形状不对（否则"缺项"会被当成
    //   合法空清单 → 自检通过 → 模块层信任链被旁路）。
    final selfCheckOk = manifest.isSchemaSupported &&
        manifest.malformedModuleCount == 0 &&
        manifest.invalidModuleEntries == 0 &&
        manifest.hasModulesList;
    selfCheckWatch.stop();
    stages.add(BootStage(
      name: 'boot.self_check',
      ok: selfCheckOk,
      duration: selfCheckWatch.elapsed,
      detail: selfCheckOk
          ? 'schema=${manifest.schema}, modules=${manifest.modules.length}'
          : 'schema=${manifest.schema}（支持 ≤$kSupportedManifestSchema）, '
              '非法条目=${manifest.malformedModuleCount}, '
              '被丢弃条目=${manifest.invalidModuleEntries}, '
              'modules 字段为数组=${manifest.hasModulesList}',
    ));
    if (!selfCheckOk) {
      return _refuse(
        stages,
        reason: '引导清单自检失败（schema 不受支持或条目损坏）',
        code: BootWarningCodes.manifestMissing,
        severity: TrustSeverity.danger,
        subject: 'manifest',
      );
    }

    // ── Stage 1:清单签名 ───────────────────────────────────────────────
    final signatureWatch = Stopwatch()..start();
    final bool signatureValid;
    try {
      signatureValid = await verifier.verifySignature(manifest);
    } catch (error) {
      signatureWatch.stop();
      stages.add(BootStage(
        name: 'boot.signature',
        ok: false,
        duration: signatureWatch.elapsed,
        detail: '签名校验异常: $error',
      ));
      return _refuse(
        stages,
        reason: '引导清单签名校验异常: $error',
        code: BootWarningCodes.manifestSignatureInvalid,
        severity: TrustSeverity.danger,
        subject: 'manifest',
      );
    }
    signatureWatch.stop();
    stages.add(BootStage(
      name: 'boot.signature',
      ok: signatureValid,
      duration: signatureWatch.elapsed,
      detail: signatureValid ? null : '签名无效或缺失',
    ));
    // 两条路径（即时 / 延后）共用同一份签名结论，`verifyDeferredModules` 读它。
    _signatureValid = signatureValid;
    if (!signatureValid) {
      if (!developmentBypass) {
        return _refuse(
          stages,
          reason: '引导清单签名校验失败（应用可能被篡改）',
          code: BootWarningCodes.manifestSignatureInvalid,
          severity: TrustSeverity.danger,
          subject: 'manifest',
        );
      }
      diagnostics.warn(
        'BOOT',
        '开发旁路：清单未签名或签名无效，继续启动',
        code: BootWarningCodes.developmentBypass,
      );
      warnings.report(
        code: BootWarningCodes.developmentBypass,
        subject: 'manifest',
        severity: TrustSeverity.info,
        message: '开发旁路已启用：跳过清单签名校验（仅调试构建可用）',
      );
    }

    // ── Stage 2:官方模块完整性（BL 锁） ────────────────────────────────
    // 延后模式（deferModuleIntegrity）：本阶段**只登记耗时为 0 的占位结论**，
    // 逐文件 sha256 的真实校验移到首帧后的 [verifyDeferredModules]。
    // 这是性能取舍，不是信任降级——组合根必须消费 [verifyDeferredModules]
    // 的结果并用失败界面阻断正常功能（详见该方法注释）。
    // 三个结论变量对两条路径（即时 / 延后）统一收口，Stage 4 只看这里。
    IntegrityReport? integrity;
    final excluded = <String>[];
    bool safeMode = false;
    if (deferModuleIntegrity) {
      stages.add(BootStage(
        name: 'boot.modules',
        ok: true,
        deferred: true,
        duration: Duration.zero,
        detail: '延后校验：清单 ${manifest.modules.length} 个模块条目'
            '（首帧后逐文件指纹比对，失败将阻断进入正常功能）',
      ));
    } else {
      final integrityWatch = Stopwatch()..start();
      integrity = await verifier.verifyModules(
        manifest,
        signatureValid: signatureValid,
      );
      integrityWatch.stop();
      stages.add(BootStage(
        name: 'boot.modules',
        ok: integrity.allPassed,
        duration: integrityWatch.elapsed,
        detail: integrity.allPassed
            // ★ 清单没有模块条目时，本阶段是**没有校验对象**，不是「都验过了」。
            //   核心模块是 AOT 编译产物，运行时没有目录文件可指纹比对
            //   （见 tool/boot_manifest.py 的说明）。这里如实写出来，
            //   避免日志被读成「模块完整性已校验」。
            ? (integrity.skipReason != null
                ? 'skippedModules=${integrity.skippedModules} / '
                    '${integrity.skipReason}（见 tool/boot_manifest.py）'
                : '${integrity.verifiedCount} 个模块通过'
                    '${integrity.skippedModules == 0 ? '' : '，跳过 ${integrity.skippedModules} 个'}')
            : '失败: ${integrity.failedModuleIds.join(', ')}',
      ));

      for (final failure in integrity.failures) {
        final label = _moduleLabel(failure.entry);
        excluded.add(label);
        diagnostics.error(
          'BOOT',
          '官方模块完整性校验失败，拒绝装载: $label',
          code: BootWarningCodes.moduleIntegrityFailed,
          data: <String, Object?>{
            'path': failure.entry.path,
            'expected': failure.entry.sha256,
            'actual': failure.actualSha256,
            'reason': failure.reason,
          },
        );
        warnings.report(
          code: BootWarningCodes.moduleIntegrityFailed,
          subject: 'module:$label',
          severity: TrustSeverity.danger,
          message: '官方模块完整性校验失败，已拒绝装载并进入安全模式'
              '（${failure.reason ?? '未知原因'}）',
          data: <String, Object?>{
            'path': failure.entry.path,
            'expected': failure.entry.sha256,
            'actual': failure.actualSha256,
          },
        );
      }
      safeMode = excluded.isNotEmpty;
    }

    // ── Stage 3:扩展策略登记 ───────────────────────────────────────────
    final policyWatch = Stopwatch()..start();
    final themeDecision = policy.evaluate(ExtensionKind.thirdPartyTheme);
    final modDecision = policy.evaluate(ExtensionKind.thirdPartyMod);
    policyWatch.stop();
    stages.add(BootStage(
      name: 'boot.extensions',
      ok: true,
      duration: policyWatch.elapsed,
      detail: '主题=${themeDecision.tier.name}（告警=${themeDecision.mustWarnBus}）, '
          'Mod=${modDecision.tier.name}（告警=${modDecision.mustWarnBus}）',
    ));

    // ── Stage 4:就绪上报 ───────────────────────────────────────────────
    final readyWatch = Stopwatch()..start();
    readyWatch.stop();
    stages.add(BootStage(
      name: 'boot.ready',
      ok: true,
      duration: readyWatch.elapsed,
      detail: safeMode ? '安全模式（排除 ${excluded.length} 个模块）' : null,
    ));

    diagnostics.info(
      'BOOT',
      '引导完成',
      code: 'OGL-BOOT-001',
      data: <String, Object?>{
        'safeMode': safeMode,
        'integrityDeferred': deferModuleIntegrity,
        'excluded': excluded,
        'warnings': warnings.count,
        'signatureValid': signatureValid,
      },
    );

    return BootResult(
      succeeded: true,
      safeMode: safeMode,
      integrityDeferred: deferModuleIntegrity,
      manifest: manifest,
      // 延后模式下首帧前的结论是"尚未校验"（null）——组合根必须随后调用
      // [verifyDeferredModules] 补上，绝不允许把 null 当"通过"展示。
      // ★ 2批B P1-1：即时模式必须带回真实结论（此前恒 null 丢弃报告）。
      integrity: deferModuleIntegrity ? null : integrity,
      stages: List<BootStage>.unmodifiable(stages),
      trustWarnings: warnings.warnings,
      excludedModules: List<String>.unmodifiable(excluded),
    );
  }

  /// 最近一次 [run] 的引导清单（延后校验用）。
  BootManifest? _deferredManifest;

  /// 首帧后补做官方模块完整性校验（[deferModuleIntegrity] 的下半场）。
  ///
  /// **信任语义（延后 ≠ 跳过，fail-closed）**：
  /// - 校验**通过** → 组合根放行正常功能；
  /// - 校验**失败** → 与首帧前失败不同：模块此刻**已经装配进总线**，无法事后
  ///   "排除重装"，因此组合根必须用 `OgLBootFailureApp` **替换**正常界面
  ///   （比安全模式更严格的 fail-closed）；
  /// - 校验**异常**（IO/解码崩溃）→ 等同失败：指纹算不出来 = 无法证明完整，
  ///   宁可误拒也不能放过篡改。
  ///
  /// 结果经 `diagnostics.error` + `warnings.report`（OGL-BOOT-102）触达
  /// 既有通知链，并回传 `IntegrityReport?`（null = 该次引导不是延后模式，
  /// 调用方没有职责）供组合根裁决。
  Future<IntegrityReport?> verifyDeferredModules() async {
    if (!deferModuleIntegrity) {
      return null;
    }
    // 清单与签名结论来自最近一次 run()；_signatureValid 为 false 时
    // verifyModules 的逐条结论不变，但"指纹通过 + 签名无效"这种组合
    // 在 run() 里本就拒绝启动（非旁路），到不了这里。
    // ★ 审计 b1a P2-24：延后模式但缺少清单（run 被拒绝 / 未跑）时不返回 null，
    //   否则调用方会把「无职责」误读成放行；这里 fail-closed 抛错。
    final manifest = _deferredManifest;
    if (manifest == null) {
      const String reason = '延后完整性校验缺少引导清单（引导未完成或被拒绝，fail-closed）';
      diagnostics.error(
        'BOOT',
        reason,
        code: BootWarningCodes.moduleIntegrityFailed,
      );
      warnings.report(
        code: BootWarningCodes.moduleIntegrityFailed,
        subject: 'manifest',
        severity: TrustSeverity.danger,
        message: '$reason；功能已被阻断',
      );
      throw StateError(reason);
    }
    // ★ 审计 b1a #2 复核（v28.13）：`modules` 为空是**契约内的设计**——
    //   核心模块是 AOT 产物，没有目录文件可做逐文件指纹，构建期源码指纹
    //   聚合进 `coreDigest`（由清单签名覆盖）。所以这里**不能 fail-closed**
    //   （否则每个正式版都会启动失败）。改为：显式留痕，说明本次没有
    //   目录级校验对象，让排障者一眼看出"不是漏了校验，而是没有对象"。
    if (manifest.modules.isEmpty && manifest.invalidModuleItems.isEmpty) {
      diagnostics.info(
        'BOOT',
        '延后模块完整性校验：清单未声明模块条目（skippedModules=0；'
            'AOT 核心由 coreDigest 覆盖，无逐文件指纹对象，属设计内）',
        code: 'OGL-BOOT-001',
        data: <String, Object?>{'skippedModules': 0},
      );
    }
    final IntegrityReport integrity;
    try {
      integrity = await verifier.verifyModules(
        manifest,
        signatureValid: _signatureValid,
      );
    } catch (error) {
      // 异常 = 校验没有完成 = 不能证明完整：fail-closed。
      diagnostics.error(
        'BOOT',
        '延后完整性校验未完成（视为失败，fail-closed）：$error',
        code: BootWarningCodes.moduleIntegrityFailed,
      );
      warnings.report(
        code: BootWarningCodes.moduleIntegrityFailed,
        subject: 'module:*',
        severity: TrustSeverity.danger,
        message: '延后完整性校验未完成（$error）；按失败处理，功能已被阻断',
      );
      // ★ 这里必须 **rethrow**，不能 return null。
      //   `null` 的契约含义是「本次不是延后模式，调用方没有职责」——
      //   组合根看到 null 会直接 return（放行）。此前异常路径也返回 null，
      //   于是 IO/解码一崩，校验就被跳过、应用以"签名已通过"的假象继续跑
      //   （注释说 fail-closed，实际 fail-open）。
      //   抛出后由组合根的 catch 收口 → 替换失败界面。
      rethrow;
    }
    // 正常路径：逐条上报（与首帧前路径同一事件码 / 通知链），再回传统计。
    for (final failure in integrity.failures) {
      final label = _moduleLabel(failure.entry);
      diagnostics.error(
        'BOOT',
        '官方模块完整性校验失败（延后，已阻断进入正常功能）: $label',
        code: BootWarningCodes.moduleIntegrityFailed,
        data: <String, Object?>{
          'path': failure.entry.path,
          'expected': failure.entry.sha256,
          'actual': failure.actualSha256,
          'reason': failure.reason,
        },
      );
      warnings.report(
        code: BootWarningCodes.moduleIntegrityFailed,
        subject: 'module:$label',
        severity: TrustSeverity.danger,
        message: '官方模块完整性校验失败（延后校验）：应用已阻断进入正常功能'
            '（${failure.reason ?? '未知原因'}）',
        data: <String, Object?>{
          'path': failure.entry.path,
          'expected': failure.entry.sha256,
          'actual': failure.actualSha256,
        },
      );
    }
    diagnostics.info(
      'BOOT',
      '延后完整性校验完成',
      code: 'OGL-BOOT-001',
      data: <String, Object?>{
        'verified': integrity.verifiedCount,
        'total': integrity.results.length,
        'allPassed': integrity.allPassed,
        'skippedModules': integrity.skippedModules,
        if (integrity.skipReason != null) 'skipReason': integrity.skipReason,
      },
    );
    return integrity;
  }

  /// 失败条目的可读标签：畸形占位条目没有 id，用下标标识（`#3`）。
  static String _moduleLabel(BootModuleEntry entry) =>
      entry.id.isEmpty ? '#${entry.index}' : entry.id;

  BootResult _refuse(
    List<BootStage> stages, {
    required String reason,
    required String code,
    required TrustSeverity severity,
    required String subject,
  }) {
    // ★ 审计 b4c #28：拒绝路径显式清零延后校验的输入（陈旧的清单/签名结论
    //   绝不能让 `verifyDeferredModules` 当作本次 run 的结果去校验）。
    _deferredManifest = null;
    _signatureValid = false;
    diagnostics.error(
      'BOOT',
      '引导拒绝启动: $reason',
      code: code,
      data: <String, Object?>{'manifestPath': manifestPath},
    );
    warnings.report(
      code: code,
      subject: subject,
      severity: severity,
      message: reason,
    );
    return BootResult(
      succeeded: false,
      safeMode: false,
      stages: List<BootStage>.unmodifiable(stages),
      trustWarnings: warnings.warnings,
      failureReason: reason,
    );
  }
}
