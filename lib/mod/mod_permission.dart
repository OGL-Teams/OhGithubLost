/// L2 领域级 · Mod 能力目录与权限网关（`ModPermGateway`）。
///
/// ## 安全语义（`archive/plans/PERMISSION_GATEWAY_SPEC.md` 最小落地）
/// - **默认拒绝**：未登记 Mod、未登记能力、未声明能力、未授予能力 → 一律拒绝；
/// - **单一裁决点**：[ModPermGateway.check] 是纯函数裁决（绝不抛出），
///   [ModPermGateway.run] 在允许后才执行动作并记录审计；拒绝时抛
///   [ModPermissionDenied]（含 modId / capability / reason）；
/// - **写前审计**：所有写入类能力（[ModCapability.writeCapabilities]）必须在
///   动作执行**之前**成功落审计；审计钩子抛错 → 拒绝执行（fail-closed）；
/// - **可撤销**：`revokeAll` / `unregister` 立即生效，后续调用回到拒绝态。
///
/// 实现边界：本文件不依赖 UI / surface；审计默认写 `OgLLogFile`，也可由装配
/// 根注入 `onAudit` 回调（测试 / 宿主审计通道）。本文件不提供 Isolate 隔离、
/// 二次确认弹窗、配额限流等上层能力（见规范 §4 / §8）。
library;

import '../contract/capability.dart';
import '../kernel/contract/error_model.dart';
import '../kernel/log/og_l_log_file.dart';
import 'mod_manifest.dart';

/// Mod 能力常量表（唯一登记目录；未在此列出的能力一律视为未知并拒绝）。
abstract final class ModCapability {
  /// 读取 Mod 自有存储 / 宿主授权范围内的只读数据。
  static const String storageRead = 'storage.read';

  /// 写入 Mod 自有存储（写入类，执行前必须过审计）。
  static const String storageWrite = 'storage.write';

  /// 发起网络读取（宿主代理执行；剪裁敏感头与域名白名单不在本最小版）。
  static const String netFetch = 'net.fetch';

  /// 向宿主贡献 UI slot（宿主渲染 chrome，不暴露 BuildContext）。
  static const String uiSlot = 'ui.slot';

  /// 读取剪贴板（规范 §5.5 未来可能收窄；当前仅登记为目录项）。
  static const String clipboardRead = 'clipboard.read';

  /// 写入剪贴板（写入类，执行前必须过审计）。
  static const String clipboardWrite = 'clipboard.write';

  /// 写宿主日志（写入类，执行前必须过审计）。
  static const String logWrite = 'log.write';

  /// 播放音频（平台能力；与 `lib/contract/capability.dart` 同一 id）。
  static const String audioPlay = 'audio.play';

  /// 全部已登记能力（**与 `OgLCapabilities.all` 同源**：契约层是唯一事实来源）。
  ///
  /// 曾经这里只列 8 条，而契约描述符表已扩到 22 条 —— 另外 14 条在网关里
  /// 永远落到 `unknown_capability`（契约承诺、实现拒绝）。改为按契约生成后
  /// 两边不可能再漂移；上面 8 个常量名保持不变（既有引用不受影响）。
  static final List<String> all = <String>[
    for (final OgLCapabilityDescriptor descriptor in OgLCapabilities.all)
      descriptor.id,
  ];

  /// 写入类能力：执行前必须成功落审计（写前审计）。
  ///
  /// 口径同契约风险等级 —— 非只读（`write` / `dangerous`）都算写入类；
  /// 只读（`read`）不需要写前审计。
  static final Set<String> writeCapabilities = <String>{
    for (final OgLCapabilityDescriptor descriptor in OgLCapabilities.all)
      if (descriptor.risk != OgLCapabilityRisk.read) descriptor.id,
  };

  /// 能力是否在目录中登记（委托契约层，避免两份名单各自演化）。
  static bool isKnown(String capability) => OgLCapabilities.isKnown(capability);

  /// 能力是否属于写入类（需要写前审计）。
  static bool isWrite(String capability) =>
      writeCapabilities.contains(capability);
}

/// 裁决原因（稳定字符串，可进日志/审计/测试断言）。
abstract final class ModPermReason {
  /// 允许。
  static const String allowed = 'allowed';

  /// Mod 未登记（未注册清单）。
  static const String notRegistered = 'not_registered';

  /// 能力不在登记目录中（未登记即拒绝）。
  static const String unknownCapability = 'unknown_capability';

  /// Mod 清单未声明该能力。
  static const String notDeclared = 'not_declared';

  /// 未授予（已声明但用户/宿主未授权，或已撤销）。
  static const String notGranted = 'not_granted';

  /// 授权已过期（TTL 租约到期；见 `ModPermGateway.grant` 的 `ttl`）。
  static const String expired = 'expired';

  /// 写前审计不可用（钩子抛错）；写入类能力因此拒绝执行。
  static const String auditUnavailable = 'audit_unavailable';

  /// 平台层登记表判定该能力在当前设备 / 运行期不可用（授权了也必须拒绝）。
  static const String platformUnavailable = 'platform_unavailable';

  /// 内部异常兜底（绝不因此放行）。
  static const String internalError = 'internal_error';
}

/// 权限裁决结果（不可变值对象）。
class ModPermDecision {
  const ModPermDecision._({
    required this.modId,
    required this.capability,
    required this.allowed,
    required this.reason,
    this.resource,
  });

  /// 允许。
  const ModPermDecision.allow(
    String modId,
    String capability, {
    String? resource,
  }) : this._(
          modId: modId,
          capability: capability,
          allowed: true,
          reason: ModPermReason.allowed,
          resource: resource,
        );

  /// 拒绝（[reason] 取 [ModPermReason] 常量）。
  const ModPermDecision.deny(
    String modId,
    String capability,
    String reason, {
    String? resource,
  }) : this._(
          modId: modId,
          capability: capability,
          allowed: false,
          reason: reason,
          resource: resource,
        );

  /// 发起方 Mod 标识。
  final String modId;

  /// 请求的能力。
  final String capability;

  /// 是否允许。
  final bool allowed;

  /// 裁决原因（允许时为 [ModPermReason.allowed]）。
  final String reason;

  /// 可选资源范围（如路径 / 主机 / slot 名）。
  final String? resource;

  @override
  String toString() => 'ModPermDecision($modId, $capability, '
      '${allowed ? 'allow' : 'deny'}:$reason'
      '${resource == null ? '' : ', resource=$resource'})';
}

/// 审计阶段常量。
abstract final class ModAuditPhase {
  /// 执行前（写入类能力的写前审计）。
  static const String pre = 'pre';

  /// 执行后（结果记录，尽力而为）。
  static const String post = 'post';

  /// 裁决拒绝（未执行任何动作）。
  static const String deny = 'deny';
}

/// 一条审计事件（不可变；可直接 `toJson()` 落 JSONL）。
class ModPermAuditEvent {
  /// 创建审计事件。
  const ModPermAuditEvent({
    required this.modId,
    required this.capability,
    required this.allowed,
    required this.reason,
    required this.phase,
    this.resource,
    this.timestamp,
  });

  /// Mod 标识。
  final String modId;

  /// 请求的能力。
  final String capability;

  /// 裁决是否允许。
  final bool allowed;

  /// 原因（[ModPermReason] 或 `action_error`）。
  final String reason;

  /// 阶段（[ModAuditPhase]）。
  final String phase;

  /// 可选资源范围。
  final String? resource;

  /// 事件时间（缺省为回调时刻）。
  final DateTime? timestamp;

  /// JSON 安全值。
  Map<String, Object?> toJson() => <String, Object?>{
        'ts': (timestamp ?? DateTime.now()).toUtc().toIso8601String(),
        'phase': phase,
        'modId': modId,
        'capability': capability,
        if (resource != null) 'resource': resource,
        'allowed': allowed,
        'reason': reason,
      };

  /// 文本日志行（不含任何凭据 / 令牌）。
  String toLogLine() => 'mod=$modId capability=$capability '
      'resource=${resource ?? '-'} allowed=$allowed reason=$reason phase=$phase';

  @override
  String toString() => 'ModPermAuditEvent(${toLogLine()})';
}

/// 审计钩子：宿主注入（测试可用来断言写前审计顺序 / 注入故障）。
typedef ModPermAuditHook = void Function(ModPermAuditEvent event);

/// 权限被拒绝（[ModPermGateway.run] 抛出）。
class ModPermissionDenied with OgLErrorMixin implements Exception, OgLError {
  /// 创建异常。
  const ModPermissionDenied({
    required this.modId,
    required this.capability,
    required this.reason,
    this.resource,
  });

  /// Mod 标识。
  final String modId;

  /// 请求的能力。
  final String capability;

  /// 拒绝原因（[ModPermReason]）。
  final String reason;

  /// 可选资源范围。
  final String? resource;

  /// 稳定错误码：审计不可用与平台不可用各有专码，其余业务拒绝统一 403。
  @override
  String get code => switch (reason) {
        ModPermReason.auditUnavailable => 'OGL-MOD-500',
        ModPermReason.platformUnavailable => 'OGL-MOD-501',
        _ => 'OGL-MOD-403',
      };

  @override
  OgLErrorDomain get errorDomain => OgLErrorDomain.mod;

  /// 面向用户用现有「被拒绝」文案（不新增 i18n 键）。
  @override
  String get userKey => 'errorRejected';

  @override
  String get message => '$modId:$capability denied ($reason)';

  @override
  Map<String, Object?>? get data => <String, Object?>{
        'modId': modId,
        'capability': capability,
        'reason': reason,
        if (resource != null) 'resource': resource,
      };

  @override
  String toString() => 'ModPermissionDenied($modId, $capability, reason=$reason'
      '${resource == null ? '' : ', resource=$resource'})';
}

/// Mod 能力权限网关（宿主独占；默认拒绝、可撤销、可审计）。
class ModPermGateway {
  /// 创建网关；[onAudit] 缺省写 `OgLLogFile`。
  ModPermGateway({this.onAudit, this.platformAvailable});

  /// 审计钩子（可选；抛错视为审计失败）。
  final ModPermAuditHook? onAudit;

  /// 平台能力可用性探针（由装配根注入 `PlatformCapabilityRegistry.isAvailable`）；
  /// 「授权了但平台不支持」同样必须拒绝并给出原因。
  final bool Function(String capability)? platformAvailable;

  final Map<String, ModManifest> _manifests = <String, ModManifest>{};

  /// 授权表：`modId → capability → 过期时间（null = 永久）`。
  ///
  /// ★ 审计 b4c #23：此前是 `Map<String, Set<String>>`，一次 `grant` 终身有效，
  ///   没有"权限过期"概念。现在每条授权可带 TTL（[grant] 的 `ttl` 参数），
  ///   `check` 对过期条目按 `expired` 拒绝（默认拒绝语义不变）。
  final Map<String, Map<String, DateTime?>> _grants =
      <String, Map<String, DateTime?>>{};

  /// 登记 Mod 清单（同 id 重登记会清空其全部授权：manifest 变化 → 旧授权失效）。
  void register(ModManifest manifest) {
    _manifests[manifest.id] = manifest;
    _grants.remove(manifest.id);
  }

  /// 注销 Mod（幂等；同时撤销全部授权）；返回是否确有登记被移除。
  bool unregister(String modId) {
    _grants.remove(modId);
    return _manifests.remove(modId) != null;
  }

  /// Mod 是否已登记。
  bool isRegistered(String modId) => _manifests.containsKey(modId);

  /// 已登记的 Mod 标识（按登记顺序）。
  List<String> get registeredIds => List<String>.unmodifiable(_manifests.keys);

  /// 授予能力：只接受「目录已登记 ∩ 清单已声明」的能力；返回本次实际授予集合。
  ///
  /// 未登记 Mod / 未声明能力不会被授予（默认拒绝），不会抛异常。
  ///
  /// [ttl] 为 `null`（默认）= 永久授权（直到 revoke / 停用 / 卸载）；
  /// 给出则为**租约式临时授权**，过期后 [check] 直接按 `expired` 拒绝。
  /// 对已带 TTL 的能力再 `grant` 一次会重置到期时间。
  Set<String> grant(
    String modId,
    Set<String> capabilities, {
    Duration? ttl,
  }) {
    final ModManifest? manifest = _manifests[modId];
    if (manifest == null) {
      return const <String>{};
    }
    final Set<String> accepted = <String>{
      for (final String capability in capabilities)
        if (ModCapability.isKnown(capability) &&
            manifest.capabilities.contains(capability))
          capability,
    };
    if (accepted.isEmpty) {
      return const <String>{};
    }
    final DateTime? expiresAt = ttl == null ? null : DateTime.now().add(ttl);
    final Map<String, DateTime?> grants =
        _grants.putIfAbsent(modId, () => <String, DateTime?>{});
    for (final String capability in accepted) {
      grants[capability] = expiresAt;
    }
    return Set<String>.unmodifiable(accepted);
  }

  /// 撤销某 Mod 的全部授权（幂等；撤销后立即回到未授权拒绝态）。
  void revokeAll(String modId) {
    _grants.remove(modId);
  }

  /// 撤销指定的若干能力（幂等）。
  void revoke(String modId, Set<String> capabilities) {
    final Map<String, DateTime?>? grants = _grants[modId];
    if (grants == null) {
      return;
    }
    grants.removeWhere(
        (String capability, DateTime? _) => capabilities.contains(capability));
    if (grants.isEmpty) {
      _grants.remove(modId);
    }
  }

  /// 某 Mod 当前**有效**已授予的能力（只读快照；过期条目不算）。
  Set<String> grantsOf(String modId) {
    final Map<String, DateTime?>? grants = _grants[modId];
    if (grants == null) {
      return const <String>{};
    }
    final DateTime now = DateTime.now();
    return Set<String>.unmodifiable(<String>{
      for (final MapEntry<String, DateTime?> entry in grants.entries)
        if (entry.value == null || now.isBefore(entry.value!)) entry.key,
    });
  }

  /// 某能力是否**当前有效**地授予了该 Mod（过期即 false）。
  bool isGranted(String modId, String capability) {
    final Map<String, DateTime?>? grants = _grants[modId];
    if (grants == null || !grants.containsKey(capability)) {
      return false;
    }
    final DateTime? expiresAt = grants[capability];
    return expiresAt == null || DateTime.now().isBefore(expiresAt);
  }

  /// 纯函数裁决（**绝不抛出**；任何异常 → 拒绝）。
  ///
  /// 判定顺序：未登记 → 能力未知 → 未声明 → 未授予 → 平台不可用 → 允许。
  ModPermDecision check(
    String modId,
    String capability, {
    String? resource,
  }) {
    try {
      final ModManifest? manifest = _manifests[modId];
      if (manifest == null) {
        return ModPermDecision.deny(
          modId,
          capability,
          ModPermReason.notRegistered,
          resource: resource,
        );
      }
      if (!ModCapability.isKnown(capability)) {
        return ModPermDecision.deny(
          modId,
          capability,
          ModPermReason.unknownCapability,
          resource: resource,
        );
      }
      if (!manifest.capabilities.contains(capability)) {
        return ModPermDecision.deny(
          modId,
          capability,
          ModPermReason.notDeclared,
          resource: resource,
        );
      }
      // ★ 批2B #5：先判授权快照、再判平台事实。此前平台可用性排在「未授予」
      //   之前，于是没被授权的 Mod 拿到的拒绝原因是 platform_unavailable，
      //   既误报「平台不支持」，又让未授权方能借原因探测宿主能力。
      final Map<String, DateTime?>? grants = _grants[modId];
      if (grants == null || !grants.containsKey(capability)) {
        return ModPermDecision.deny(
          modId,
          capability,
          ModPermReason.notGranted,
          resource: resource,
        );
      }
      // ★ 审计 b4c #23：TTL 租约到期即拒绝（默认拒绝语义，`check` 保持纯函数：
      //   只读判定、不在这里改写授权表）。
      final DateTime? expiresAt = grants[capability];
      if (expiresAt != null && !DateTime.now().isBefore(expiresAt)) {
        return ModPermDecision.deny(
          modId,
          capability,
          ModPermReason.expired,
          resource: resource,
        );
      }
      final bool Function(String)? availableFn = platformAvailable;
      if (availableFn != null && !availableFn(capability)) {
        return ModPermDecision.deny(
          modId,
          capability,
          ModPermReason.platformUnavailable,
          resource: resource,
        );
      }
      return ModPermDecision.allow(modId, capability, resource: resource);
    } catch (_) {
      return ModPermDecision.deny(
        modId,
        capability,
        ModPermReason.internalError,
        resource: resource,
      );
    }
  }

  /// 执行一次受控能力调用。
  ///
  /// - 裁决拒绝 → 记录 `deny` 审计（尽力而为）并抛 [ModPermissionDenied]；
  /// - 允许 → 执行前记录 `pre` 审计；**写入类能力**若审计失败 → 抛
  ///   [ModPermissionDenied]（reason = [ModPermReason.auditUnavailable]），
  ///   动作不会执行（写前审计，fail-closed）；
  /// - 动作完成后记录 `post` 审计（尽力而为）；动作异常原样重抛。
  Future<T> run<T extends Object>(
    String modId,
    String capability,
    Future<T> Function() action, {
    String? resource,
  }) async {
    final ModPermDecision decision =
        check(modId, capability, resource: resource);
    if (!decision.allowed) {
      _record(
        modId: modId,
        capability: capability,
        allowed: false,
        reason: decision.reason,
        phase: ModAuditPhase.deny,
        resource: resource,
      );
      throw ModPermissionDenied(
        modId: modId,
        capability: capability,
        reason: decision.reason,
        resource: resource,
      );
    }
    final bool write = ModCapability.isWrite(capability);
    final bool preAudited = _record(
      modId: modId,
      capability: capability,
      allowed: true,
      reason: ModPermReason.allowed,
      phase: ModAuditPhase.pre,
      resource: resource,
    );
    if (write && !preAudited) {
      throw ModPermissionDenied(
        modId: modId,
        capability: capability,
        reason: ModPermReason.auditUnavailable,
        resource: resource,
      );
    }
    try {
      final T result = await action();
      _record(
        modId: modId,
        capability: capability,
        allowed: true,
        reason: ModPermReason.allowed,
        phase: ModAuditPhase.post,
        resource: resource,
      );
      return result;
    } catch (_) {
      _record(
        modId: modId,
        capability: capability,
        allowed: true,
        reason: 'action_error',
        phase: ModAuditPhase.post,
        resource: resource,
      );
      rethrow;
    }
  }

  /// 记录一条审计；成功返回 `true`，钩子抛错返回 `false`（不向外抛）。
  bool _record({
    required String modId,
    required String capability,
    required bool allowed,
    required String reason,
    required String phase,
    String? resource,
  }) {
    final ModPermAuditEvent event = ModPermAuditEvent(
      modId: modId,
      capability: capability,
      allowed: allowed,
      reason: reason,
      phase: phase,
      resource: resource,
    );
    try {
      final ModPermAuditHook? hook = onAudit;
      if (hook != null) {
        hook(event);
      } else {
        OgLLogFile.line(
          'MOD',
          event.toLogLine(),
          level: allowed ? 'INFO' : 'WARN',
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}
