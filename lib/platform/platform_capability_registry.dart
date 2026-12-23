/// 平台实现层 · **平台能力可用性登记表**（App 与 Mod 共用同一张表）。
///
/// 与 `lib/contract/capability.dart` 的**描述符表**配套：
/// - 描述符表说明「有哪些能力、风险多高」（契约，Mod 可见）；
/// - 本登记表说明「当前设备/平台这些能力是否真的可用」（运行期事实，平台层维护）。
///
/// 权限网关在放行一项能力前，除了检查授权快照，还必须查这里——
/// 「授权了但平台不支持」同样必须**拒绝并给出原因**，不能静默失败。
library;

import '../contract/capability.dart';

/// 平台能力登记表（进程级默认实例 + 可注入测试实例）。
class PlatformCapabilityRegistry {
  /// 创建登记表（默认全部不可用：未登记即不可用，与默认拒绝同口径）。
  PlatformCapabilityRegistry();

  /// 进程级默认实例（由平台层在启动时登记实际能力）。
  static final PlatformCapabilityRegistry instance =
      PlatformCapabilityRegistry()..registerDefaults();

  final Map<String, bool> _availability = <String, bool>{};
  final Map<String, String> _sources = <String, String>{};

  /// 登记一项能力是否可用（[source] 为平台实现标识，便于诊断）。
  void register(String capabilityId,
      {required bool available, String source = 'platform'}) {
    _availability[capabilityId] = available;
    _sources[capabilityId] = source;
  }

  /// 批量登记：只有描述符表里登记过的 id 才接受（未登记即忽略，绝不凭空放行）。
  void registerKnown(String capabilityId,
      {required bool available, String source = 'platform'}) {
    if (!OgLCapabilities.isKnown(capabilityId)) {
      return;
    }
    register(capabilityId, available: available, source: source);
  }

  /// 该能力当前是否可用（未登记 = false，与默认拒绝一致）。
  bool isAvailable(String capabilityId) => _availability[capabilityId] == true;

  /// 可用能力的 id 列表（稳定排序）。
  List<String> get availableIds {
    final List<String> ids = <String>[
      for (final MapEntry<String, bool> e in _availability.entries)
        if (e.value) e.key,
    ]..sort();
    return ids;
  }

  /// 登记来源（诊断用；未登记返回 null）。
  String? sourceOf(String capabilityId) => _sources[capabilityId];

  /// 清空（测试用）。
  void clear() {
    _availability.clear();
    _sources.clear();
  }

  /// 默认登记：本仓库移动端/桌面端实际可用的能力。
  ///
  /// - 存储读写：本地 KV / 文件可用（真正的 SAF 等平台能力由 `app_dirs` 判定）；
  /// - 网络：受宿主网络门禁约束，能力本身可用；
  /// - 剪贴板：可用；
  /// - 日志：可用；
  /// - UI slot / 音频：宿主提供。
  void registerDefaults() {
    const Map<String, String> defaults = <String, String>{
      OgLCapabilities.storageRead: 'app_dirs+kv',
      OgLCapabilities.storageWrite: 'app_dirs+kv',
      OgLCapabilities.netFetch: 'net_bridge',
      OgLCapabilities.clipboardRead: 'clipboard',
      OgLCapabilities.clipboardWrite: 'clipboard',
      OgLCapabilities.logWrite: 'log_file',
      OgLCapabilities.uiSlot: 'surface',
      OgLCapabilities.audioPlay: 'platform_audio',
    };
    for (final MapEntry<String, String> e in defaults.entries) {
      registerKnown(e.key, available: true, source: e.value);
    }
  }
}
