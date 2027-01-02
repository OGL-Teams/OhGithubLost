/// L2 领域级 · Mod 宿主（`ModHost`）：清单登记、启停状态机与领域事件。
///
/// ## 职责边界
/// - **只管生命周期，不裁决权限**：每次登记/卸载会同步到 [ModPermGateway]，
///   停用即 `revokeAll`（再启用必须重新授权，默认拒绝）；
/// - **状态变化发事件**：`OgLDomainEvents.modStateChanged`，负载
///   `{modId, state}`，[state] ∈ `registered / enabled / disabled / removed`；
/// - **可监听**：继承 `ChangeNotifier`，供上层刷新（事件与通知并行，互不替代）；
/// - **卸载/销毁安全**：`dispose()` 幂等；销毁后所有操作方法返回失败且不发事件；
/// - **slot 贡献随生命周期撤销**：宿主持有 [ModSlotRegistry]（缺省共享
///   [ModSlotRegistry.instance]，与展示层 `surface_bridge.modSlotNodes` 同源），
///   `disable` / `remove` 会撤销该 Mod 的全部 slot 贡献。**`enable` 不回填**：
///   slot 注册由安装器（`mod_package_installer.dart`）在安装时完成，停用后再次
///   启用需重新安装（保持状态机最小、避免宿主反向读包）。
/// - **入口沙箱（v28.13）**：清单声明 `entry` 的 Mod，启用前必须经
///   [enableWithSandbox] 在隔离 Isolate 中执行声明式入口（逐条经网关裁决）；
///   失败 / 超时 / 权限拒绝 → 不启用并写 `OgLLogFile` 诊断。
///
/// 本最小版不含包导入器（见 `mod_package_installer.dart`）、UI slot 渲染与配额
/// 限流（见 `archive/plans/PERMISSION_GATEWAY_SPEC.md` §8 分期）。
library;

import 'package:flutter/foundation.dart';

import '../kernel/contract/event_bus.dart';
import '../kernel/log/og_l_log_file.dart';
import 'mod_manifest.dart';
import 'mod_permission.dart';
import 'mod_sandbox.dart';
import 'mod_slot.dart';

/// Mod 状态事件名（`ModHost` 发出的 `state` 字符串）。
abstract final class ModHostState {
  /// 已登记（尚未启用）。
  static const String registered = 'registered';

  /// 已启用。
  static const String enabled = 'enabled';

  /// 已停用（授权已撤销）。
  static const String disabled = 'disabled';

  /// 已移除（卸载登记与授权）。
  static const String removed = 'removed';
}

/// 宿主内的一条 Mod 登记记录（不可变快照）。
class ModEntry {
  /// 创建记录。
  const ModEntry({
    required this.manifest,
    required this.enabled,
    required this.registeredAt,
  });

  /// 清单。
  final ModManifest manifest;

  /// 是否已启用。
  final bool enabled;

  /// 登记时间。
  final DateTime registeredAt;

  /// Mod 标识。
  String get id => manifest.id;

  /// 复制一份并替换启用状态。
  ModEntry copyWith({bool? enabled}) => ModEntry(
        manifest: manifest,
        enabled: enabled ?? this.enabled,
        registeredAt: registeredAt,
      );

  @override
  String toString() =>
      'ModEntry(${manifest.id}@${manifest.version}, enabled=$enabled)';
}

/// Mod 宿主（生命周期 + 权限网关持有者 + 领域事件发射点）。
class ModHost extends ChangeNotifier {
  /// 创建宿主；[gateway] 缺省新建，[clock] 供测试注入时间，
  /// [slots] 缺省为进程级 [ModSlotRegistry.instance]（与展示层同源）。
  ModHost({
    ModPermGateway? gateway,
    DateTime Function()? clock,
    ModSlotRegistry? slots,
    this.extensionVerdict,
    this.sandboxTimeout = const Duration(seconds: 5),
  })  : gateway = gateway ?? ModPermGateway(),
        slots = slots ?? ModSlotRegistry.instance,
        _clock = clock ?? DateTime.now;

  /// 扩展信任裁决（组合根注入 `kernel.evaluateExtension`）。
  ///
  /// ★ 审计 b1a #1：`evaluateExtension` 此前全仓零消费，扩展策略阶段
  ///   形同虚设。宿主在登记 Mod 时调用它：`mustWarnBus` 的裁决（第三方
  ///   Mod）向领域事件总线发一条告警；`allowLoad == false` 的裁决拒绝登记。
  ///   为 null（单测/未注入）时按「第三方 Mod：放行 + 告警」处理。
  final TrustVerdict Function()? extensionVerdict;

  /// 与宿主绑定的权限网关（上层仅通过它校验/授权）。
  final ModPermGateway gateway;

  /// 与宿主绑定的 slot 贡献注册表（停用 / 移除即撤销该 Mod 的全部贡献）。
  final ModSlotRegistry slots;

  final DateTime Function() _clock;
  final Map<String, ModEntry> _entries = <String, ModEntry>{};

  /// 入口沙箱超时（清单 `entry` 非空时生效）。
  final Duration sandboxTimeout;

  /// 已通过入口沙箱校验的 Mod（`manifest.entry != null` 时同步 [enable] 的前置）。
  final Map<String, bool> _entryVerified = <String, bool>{};

  /// ★ 审计 b4a #3 / b4c #25：每个 modId 的**意图代次**。
  ///
  /// `enableWithSandbox` 的 `await sandbox.run(...)` 最长 `sandboxTimeout`（5s），
  /// 期间用户可能点停用 / 卸载 / 重新登记；仅靠 `_disposed` 会把旧入口的
  /// 通过结论记到新清单上，或与用户最后一次操作相反地启用 Mod。
  /// disable / remove / registerManifest 都 `++`，await 后对不上就放弃。
  final Map<String, int> _intentGen = <String, int>{};

  /// 同一 modId 的在途 `enableWithSandbox`（单飞：并发调用共享同一 Future）。
  final Map<String, Future<bool>> _enabling = <String, Future<bool>>{};

  /// 在途的入口沙箱（disable / remove / dispose 时立刻 cancel）。
  final Map<String, ModSandbox> _runningSandboxes = <String, ModSandbox>{};

  /// 安装期登记的 slot 贡献（供 disable → enable 恢复；remove 时清除）。
  final Map<String, List<ModSlotContribution>> _slotMemory =
      <String, List<ModSlotContribution>>{};

  /// 记住某 Mod 的 slot 贡献（安装器注册成功后调用；enable 时据此回填）。
  void rememberSlots(String modId, List<ModSlotContribution> contributions) {
    if (contributions.isEmpty) {
      _slotMemory.remove(modId);
      return;
    }
    _slotMemory[modId] = List<ModSlotContribution>.unmodifiable(contributions);
  }

  bool _disposed = false;

  /// 是否已销毁（销毁后所有操作安全失败，不再发事件/通知）。
  bool get isDisposed => _disposed;

  /// 全部已登记 Mod（按登记顺序的只读快照）。
  List<ModEntry> get list => List<ModEntry>.unmodifiable(_entries.values);

  /// 按 id 取记录；不存在返回 `null`。
  ModEntry? entryOf(String modId) => _entries[modId];

  /// 是否已登记。
  bool contains(String modId) => _entries.containsKey(modId);

  /// 登记一条清单。
  ///
  /// 拒绝：清单不合法 / id 重复（含网关已登记同 id） / 宿主已销毁 → 返回 `false`，
  /// 不改变任何状态也不发事件。成功返回 `true` 并发出 `registered` 事件。
  bool registerManifest(ModManifest manifest) {
    if (_disposed || !manifest.isValid) {
      return false;
    }
    if (_entries.containsKey(manifest.id) ||
        gateway.isRegistered(manifest.id)) {
      return false;
    }
    // 扩展信任裁决：拒绝装载的裁决直接拒绝登记；需要告警的裁决发总线告警。
    final TrustVerdict verdict = extensionVerdict?.call() ??
        const TrustVerdict(allowLoad: true, mustWarnBus: true);
    if (!verdict.allowLoad) {
      return false;
    }
    if (verdict.mustWarnBus) {
      OgLDomainBus.emit(OgLDomainEvents.modTrustWarning, <String, Object?>{
        'modId': manifest.id,
        'reason': 'third-party-mod',
      });
    }
    gateway.register(manifest);
    _entryVerified.remove(manifest.id);
    _intentGen[manifest.id] = (_intentGen[manifest.id] ?? 0) + 1;
    _entries[manifest.id] = ModEntry(
      manifest: manifest,
      enabled: false,
      registeredAt: _clock(),
    );
    _emit(manifest.id, ModHostState.registered);
    _notify();
    return true;
  }

  /// 启用 Mod（幂等：已启用时直接返回 `true`，不重复发事件）。
  ///
  /// 清单声明了 `entry` 时，必须先用 [enableWithSandbox] 在隔离沙箱中跑通入口
  /// （本同步方法在未通过校验时 fail-closed 拒绝并写日志）。
  bool enable(String modId) {
    if (_disposed) {
      return false;
    }
    final ModEntry? entry = _entries[modId];
    if (entry == null) {
      return false;
    }
    if (entry.enabled) {
      return true;
    }
    final String? entryPath = entry.manifest.entry;
    if (entryPath != null && _entryVerified[modId] != true) {
      OgLLogFile.line(
        'MOD',
        '入口未通过沙箱校验，拒绝启用：$modId（entry=$entryPath）',
        level: 'WARN',
      );
      return false;
    }
    _intentGen[modId] = (_intentGen[modId] ?? 0) + 1;
    _entries[modId] = entry.copyWith(enabled: true);
    // ★ 审计 A#9：disable 已撤销贡献，enable 按安装期记忆回填（消除单向状态机）。
    final List<ModSlotContribution>? remembered = _slotMemory[modId];
    if (remembered != null) {
      for (final ModSlotContribution c in remembered) {
        try {
          slots.register(c);
        } catch (_) {
          // 单条恢复失败不阻断启用（下次 disable/enable 会再试）。
        }
      }
    }
    _emit(modId, ModHostState.enabled);
    _notify();
    return true;
  }

  /// 启用 Mod；若清单声明了 `entry`，先在隔离 Isolate 沙箱中执行入口
  /// （调用方负责读好入口源码传入 [entrySource]），失败/超时/权限拒绝 →
  /// 不启用并写 `OgLLogFile` 诊断。无 `entry` 的 Mod 等价于同步 [enable]。
  ///
  /// 能力仍是**默认拒绝**：入口里 `log` / `emit` / `probe` 需要宿主事先通过
  /// `gateway.grant` 授予对应能力（已登记即可授予，不要求先启用）。
  Future<bool> enableWithSandbox(
    String modId, {
    String? entrySource,
  }) {
    if (_disposed) {
      return Future<bool>.value(false);
    }
    final ModEntry? entry = _entries[modId];
    if (entry == null) {
      return Future<bool>.value(false);
    }
    if (entry.enabled) {
      return Future<bool>.value(true);
    }
    final String? entryPath = entry.manifest.entry;
    if (entryPath == null) {
      return Future<bool>.value(enable(modId));
    }
    // ★ 审计 b4a #3：并发调用共享同一次沙箱执行（避免各起一个 Isolate、
    //   各跑一遍入口并各发一次领域事件）。
    final Future<bool>? pending = _enabling[modId];
    if (pending != null) {
      return pending;
    }
    if (entrySource == null) {
      OgLLogFile.line(
        'MOD',
        '入口文件不可读，拒绝启用：$modId（entry=$entryPath）',
        level: 'WARN',
      );
      return Future<bool>.value(false);
    }
    final Future<bool> task = _enableWithSandboxBody(
      modId,
      entryPath: entryPath,
      entrySource: entrySource,
    );
    _enabling[modId] = task;
    return task.whenComplete(() {
      if (identical(_enabling[modId], task)) {
        _enabling.remove(modId);
      }
    });
  }

  Future<bool> _enableWithSandboxBody(
    String modId, {
    required String entryPath,
    required String entrySource,
  }) async {
    final int gen = _intentGen[modId] ?? 0;
    final ModSandbox sandbox = ModSandbox(
      timeout: sandboxTimeout,
      enabled: !kIsWeb,
    );
    _runningSandboxes[modId] = sandbox;
    final ModSandboxReport report;
    try {
      report = await sandbox.run(
        gateway: gateway,
        modId: modId,
        entrySource: entrySource,
      );
    } finally {
      if (identical(_runningSandboxes[modId], sandbox)) {
        _runningSandboxes.remove(modId);
      }
    }
    // ★ 审计 b4a #3 / b4c #25：await 期间 disable / remove / dispose /
    //   registerManifest 都可能改变意图或换掉入口记录——对不上就放弃。
    if (_disposed || gen != (_intentGen[modId] ?? 0)) {
      return false;
    }
    if (!report.ok) {
      OgLLogFile.line(
        'MOD',
        '入口沙箱执行失败，拒绝启用：$modId entry=$entryPath ${report.summary}',
        level: 'WARN',
      );
      return false;
    }
    _entryVerified[modId] = true;
    final bool ok = enable(modId);
    if (!ok) {
      _entryVerified.remove(modId);
    }
    return ok;
  }

  /// 停用 Mod（幂等：已停用时直接返回 `true`）。
  ///
  /// 停用会立即 `revokeAll` 撤销运行期授权，并撤销该 Mod 在 [slots] 中的
  /// 全部贡献（`unregisterMod`）：再次启用后必须重新授权才能调用能力；
  /// slot 贡献由 [rememberSlots] 记忆在 enable 时自动回填（v28.4 起）。
  bool disable(String modId) {
    if (_disposed) {
      return false;
    }
    final ModEntry? entry = _entries[modId];
    if (entry == null) {
      return false;
    }
    // ★ 审计 b4a #3 / #11：不管当前是否已启用，都作废在途的启用意图并
    //   中止正在跑的入口沙箱（否则「启用 → 停用」最终仍被启用）。
    _intentGen[modId] = (_intentGen[modId] ?? 0) + 1;
    _runningSandboxes.remove(modId)?.cancel();
    if (!entry.enabled) {
      // ★ 审计 b4c #26：已停用的 Mod 再点停用不是纯空操作——`gateway` 是公开
      //   字段，授权可以绕过 `host.grant` 直接发出去，这里必须一并撤销；
      //   确实撤掉过 grant / slot 时才做一次状态同步（真幂等，不产生噪声）。
      final bool hadGrants = gateway.grantsOf(modId).isNotEmpty;
      gateway.revokeAll(modId);
      final bool slotsRemoved = slots.unregisterMod(modId);
      if (hadGrants || slotsRemoved) {
        _emit(modId, ModHostState.disabled);
        _notify();
      }
      return true;
    }
    _entries[modId] = entry.copyWith(enabled: false);
    _entryVerified.remove(modId);
    gateway.revokeAll(modId);
    slots.unregisterMod(modId);
    _emit(modId, ModHostState.disabled);
    _notify();
    return true;
  }

  /// 移除 Mod（注销清单 + 撤销全部授权 + 撤销 slot 贡献）；不存在返回 `false`。
  bool remove(String modId) {
    if (_disposed) {
      return false;
    }
    // ★ 审计 b4a #3 / #11：卸载即作废在途启用意图并中止沙箱。
    _intentGen[modId] = (_intentGen[modId] ?? 0) + 1;
    _runningSandboxes.remove(modId)?.cancel();
    final ModEntry? removed = _entries.remove(modId);
    _entryVerified.remove(modId);
    // ★ 批2B #6：记住的 slot 贡献必须随 remove 一起清掉。此前漏清 → 安装失败
    //   回滚（host.remove + registry.unregisterMod）后贡献仍被"记住"，同一个
    //   modId 再次登记并 enable 时会把已卸载/已拒装的 slot 树回填上屏。
    _slotMemory.remove(modId);
    // 即便登记记录已不存在也清一次贡献（防御孤儿贡献残留）。
    slots.unregisterMod(modId);
    // ★ 审计 b4c #24：网关注销必须在「宿主里查不到记录」的早退**之前**——
    //   否则任何「网关有、宿主无」的偏差都会让 remove 变成空操作，已卸载的
    //   Mod 仍能通过 check()（注销 + 撤权的承诺在异常路径上不成立）。
    gateway.unregister(modId);
    if (removed == null) {
      return false;
    }
    _emit(modId, ModHostState.removed);
    _notify();
    return true;
  }

  /// 便捷授权：仅对「已登记且已启用」的 Mod 生效，实际授予集合由网关裁决。
  Set<String> grant(String modId, Set<String> capabilities) {
    final ModEntry? entry = _entries[modId];
    if (entry == null || !entry.enabled) {
      return const <String>{};
    }
    return gateway.grant(modId, capabilities);
  }

  /// 释放宿主（幂等；销毁后不再通知监听者、不再发领域事件）。
  @override
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    // ★ 审计 b4a #11：宿主销毁后不留下仍在跑的入口沙箱。
    for (final ModSandbox sandbox in _runningSandboxes.values) {
      sandbox.cancel();
    }
    _runningSandboxes.clear();
    _enabling.clear();
    // ★ 审计 b4c #27：销毁宿主 = 生命周期终止，必须把运行期授权与 slot 贡献
    //   一并撤销（`gateway` 是公开字段，销毁后仍可被持有者调用 check/run；
    //   不撤权等于"停用即撤权"的承诺在 dispose 路径上失效）。
    for (final String modId in _entries.keys) {
      gateway.revokeAll(modId);
      slots.unregisterMod(modId);
    }
    _slotMemory.clear();
    _entryVerified.clear();
    super.dispose();
  }

  void _emit(String modId, String state) {
    if (_disposed) {
      return;
    }
    OgLDomainBus.emit(
      OgLDomainEvents.modStateChanged,
      <String, Object?>{'modId': modId, 'state': state},
    );
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }
}

/// 扩展信任裁决的最小形状（`kernel.evaluateExtension` 的投影）。
///
/// 放在 mod 层而不是直接 import kernel 的 `TrustDecision`：mod 只依赖
/// kernel/contract（`arch_audit` 矩阵）；组合根负责把 `TrustDecision`
/// 投影成这里的两个布尔值。
class TrustVerdict {
  /// 创建裁决投影。
  const TrustVerdict({required this.allowLoad, required this.mustWarnBus});

  /// 是否允许装载。
  final bool allowLoad;

  /// 是否必须向总线发出告警。
  final bool mustWarnBus;
}
