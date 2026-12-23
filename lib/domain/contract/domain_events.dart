/// L2 领域级 · **领域事件负载类型**（6 个已有事件 + 2 个待登记事件名）。
///
/// 事件总线（`lib/kernel/contract/event_bus.dart`）只认「类型字符串 + JSON 安全 Map」；
/// 本文件把 6 个首批事件的 payload 从匿名 Map 收成不可变值类，均提供 [toMap]
/// （键名与 `OgLDomainEvents` 的文档注释一致）：
///
/// | 事件 | 负载类型 | 键 |
/// | --- | --- | --- |
/// | `account.switched` | [AccountSwitchedPayload] | `accountId` `isGuest` |
/// | `cache.invalidated` | [CacheInvalidatedPayload] | `scope` `keys` |
/// | `download.stateChanged` | [DownloadStateChangedPayload] | `taskId` `status` `progress` |
/// | `settings.changed` | [SettingsChangedPayload] | `changedKeys` |
/// | `mod.stateChanged` | [ModStateChangedPayload] | `modId` `state` |
/// | `net.healthChanged` | [NetHealthChangedPayload] | `online` `dnsOk` `lastError` `via` |
///
/// 另有 2 个**新增事件名常量**（[OgLNewDomainEvents]，待 `event_bus.dart` 的
/// `OgLDomainEvents` 收编；本文件不 import 事件总线，避免循环依赖）。
///
/// 纯 Dart（本文件无 import）。
library;

/// 账号切换（含进入 / 退出游客态）。
class AccountSwitchedPayload {
  /// 创建负载。
  const AccountSwitchedPayload({required this.accountId, this.isGuest = false});

  /// 账号 id（游客态可能为空）。
  final String accountId;

  /// 是否游客态。
  final bool isGuest;

  /// JSON 安全映射。
  Map<String, Object?> toMap() =>
      <String, Object?>{'accountId': accountId, 'isGuest': isGuest};

  @override
  String toString() => 'AccountSwitchedPayload(guest=$isGuest)';
}

/// 缓存失效。
class CacheInvalidatedPayload {
  /// 创建负载。
  const CacheInvalidatedPayload({
    required this.scope,
    this.keys = const <String>[],
  });

  /// 失效范围（如 `repo` / `settings`）。
  final String scope;

  /// 具体键（空表示整个范围失效）。
  final List<String> keys;

  /// JSON 安全映射。
  Map<String, Object?> toMap() =>
      <String, Object?>{'scope': scope, 'keys': List<String>.of(keys)};

  @override
  String toString() => 'CacheInvalidatedPayload($scope, keys=${keys.length})';
}

/// 下载状态变化。
class DownloadStateChangedPayload {
  /// 创建负载。
  const DownloadStateChangedPayload({
    required this.taskId,
    required this.status,
    this.progress,
  });

  /// 任务 id。
  final String taskId;

  /// 状态（如 `queued` / `running` / `done` / `failed`）。
  final String status;

  /// 进度 0.0–1.0（未知为 null）。
  final double? progress;

  /// JSON 安全映射。
  Map<String, Object?> toMap() => <String, Object?>{
        'taskId': taskId,
        'status': status,
        'progress': progress,
      };

  @override
  String toString() => 'DownloadStateChangedPayload($taskId, $status)';
}

/// 设置变化。
class SettingsChangedPayload {
  /// 创建负载。
  const SettingsChangedPayload({this.changedKeys = const <String>[]});

  /// 变化的设置键（不携带值，避免敏感项入日志）。
  final List<String> changedKeys;

  /// JSON 安全映射。
  Map<String, Object?> toMap() =>
      <String, Object?>{'changedKeys': List<String>.of(changedKeys)};

  @override
  String toString() => 'SettingsChangedPayload(keys=${changedKeys.length})';
}

/// 网络健康变化。
class NetHealthChangedPayload {
  /// 创建负载。
  const NetHealthChangedPayload({
    required this.online,
    this.dnsOk = true,
    this.lastError,
    this.via = '',
  });

  /// 是否连通。
  final bool online;

  /// DNS 是否可用。
  final bool dnsOk;

  /// 最近一次错误（已脱敏的短文本；可为空）。
  final String? lastError;

  /// 最近一次成功所经路径（如 `direct` / `proxy`）。
  final String via;

  /// JSON 安全映射。
  Map<String, Object?> toMap() => <String, Object?>{
        'online': online,
        'dnsOk': dnsOk,
        'lastError': lastError,
        'via': via,
      };

  @override
  String toString() => 'NetHealthChangedPayload(online=$online, dnsOk=$dnsOk)';
}

/// Mod 状态变化。
class ModStateChangedPayload {
  /// 创建负载。
  const ModStateChangedPayload({required this.modId, required this.state});

  /// 模块 id。
  final String modId;

  /// 状态（如 `loaded` / `disabled` / `failed`）。
  final String state;

  /// JSON 安全映射。
  Map<String, Object?> toMap() =>
      <String, Object?>{'modId': modId, 'state': state};

  @override
  String toString() => 'ModStateChangedPayload($modId, $state)';
}

/// v3 新增的 2 个事件名（待 `event_bus.dart` 的 `OgLDomainEvents` 收编，见 P1-06）。
abstract final class OgLNewDomainEvents {
  /// 仓库改名：`{oldFullName, newFullName}`。
  static const String repoRenamed = 'repo.renamed';

  /// Mod 权限被拒绝：`{modId, capability}`。
  static const String permissionDenied = 'mod.permissionDenied';
}
