/// 平台实现层 · **平台能力可用性登记表**（App 与 Mod 共用同一张表）。
///
/// 与 `lib/contract/capability.dart` 的**描述符表**配套：
/// - 描述符表说明「有哪些能力、风险多高」（契约，Mod 可见）；
/// - 本登记表说明「当前设备/平台这些能力是否真的可用」（运行期事实，平台层维护）。
///
/// 权限网关在放行一项能力前，除了检查授权快照，还必须查这里——
/// 「授权了但平台不支持」同样必须**拒绝并给出原因**，不能静默失败。
///
/// v3 · P4-04：登记表增加**握手**原语（`CapabilityProbe` / `registerProbe` /
/// `probeAll` / `describe`）——静态默认值（`registerDefaults`）是启动时假设，
/// 探针结果才是运行期事实；探针抛错一律按不可用（fail-closed）。
library;

import '../contract/capability.dart';
import 'platform.dart';

/// 能力探针：向平台实现询问「此刻该能力是否真的可用」（握手用）。
///
/// 探针可以抛错（平台通道缺失 / 权限被系统策略禁掉）；[PlatformCapabilityRegistry.probeAll]
/// 把异常一律收敛为 `false`（fail-closed，与默认拒绝同口径）。
typedef CapabilityProbe = Future<bool> Function();

/// 平台能力登记表（进程级默认实例 + 可注入测试实例）。
class PlatformCapabilityRegistry {
  /// 创建登记表（默认全部不可用：未登记即不可用，与默认拒绝同口径）。
  PlatformCapabilityRegistry();

  /// 进程级默认实例（由平台层在启动时登记实际能力）。
  static final PlatformCapabilityRegistry instance =
      PlatformCapabilityRegistry()..registerDefaults();

  final Map<String, bool> _availability = <String, bool>{};
  final Map<String, String> _sources = <String, String>{};
  final Map<String, CapabilityProbe> _probes = <String, CapabilityProbe>{};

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

  /// 登记一项能力的探针（握手用；未登记的 id 忽略，与 [registerKnown] 同口径）。
  ///
  /// 只登记探针、不改变当前可用性；真正的探测在 [probeAll] 时执行。
  void registerProbe(String capabilityId, CapabilityProbe probe) {
    if (!OgLCapabilities.isKnown(capabilityId)) {
      return;
    }
    _probes[capabilityId] = probe;
  }

  /// 依次执行全部已登记探针，把结果写回可用性并返回 `{能力 id: 是否可用}`。
  ///
  /// - 顺序执行（确定性；同一进程内探针数量为个位数，无需并发）；
  /// - **异常视为 `false`**（fail-closed），并记来源为 `probe`；
  /// - 未登记探针的能力不进入返回表（其可用性保持原值）。
  Future<Map<String, bool>> probeAll() async {
    final List<String> ids = _probes.keys.toList()..sort();
    final Map<String, bool> result = <String, bool>{};
    for (final String id in ids) {
      final CapabilityProbe probe = _probes[id]!;
      bool available = false;
      try {
        available = await probe();
      } catch (_) {
        available = false;
      }
      result[id] = available;
      register(id, available: available, source: 'probe');
    }
    return Map<String, bool>.unmodifiable(result);
  }

  /// 人类可读的可用性描述：`true` / `false` / `unknown`（未登记任何结论）。
  String describe(String capabilityId) {
    final bool? value = _availability[capabilityId];
    if (value == null) {
      return 'unknown';
    }
    return value ? 'true' : 'false';
  }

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

  /// 清空（测试用；同时清掉已登记的探针）。
  void clear() {
    _availability.clear();
    _sources.clear();
    _probes.clear();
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
    // ★ 批2B #1：v3 新增 14 条能力里，凡是**本仓库宿主自身已在执行**的
    //   能力，登记为可用并给出宿主消费方；确认未实现的（录音 / 系统分享 /
    //   系统通知 / 删除本地数据 / Mod 私有目录 / 代理出网 / 写 Issue /
    //   写仓库）保持 `available: false`，由 [PlatformHostCapabilities]
    //   记录「未实现原因」，网关据此拒绝（不再永远停在 unverified）。
    //
    //   可用项的判据（按当前平台）：
    //   - `window.setTitle`：仅桌面端（`ogLWindow.isDesktop` 的窗口实现）；
    //   - `file.pick` / `clipboard.read` / `clipboard.write`：由 FilePicker /
    //     Clipboard 插件实现（运行时探针 registerProbe 可再收紧）；
    //   - 其余为宿主自身能力（读取账号 / 搜索 / ui.page / task.background），
    //     由本仓库的领域层与页面层执行。
    for (final MapEntry<String, String> e
        in PlatformHostCapabilities.available.entries) {
      if (!defaults.containsKey(e.key)) {
        registerKnown(e.key, available: true, source: e.value);
      }
    }
    for (final OgLCapabilityDescriptor d in OgLCapabilities.all) {
      if (!defaults.containsKey(d.id) &&
          !PlatformHostCapabilities.available.containsKey(d.id)) {
        registerKnown(d.id, available: false, source: 'unimplemented');
      }
    }
  }
}

/// 宿主已实现 / 未实现的 v3 能力清单（★ 批2B #1：把「登记为 false 但永远
/// 没人探针」改为**明确的事实登记**）。
///
/// 此前 14 条 v3 能力全部 `available: false, source: 'unverified'`，而全仓
/// 没有任何 `registerProbe` 调用 → `probeAll()` 返回空表 → 这 14 条在
/// 生产上永远是 unavailable，任何 Mod 声明其中之一都被 `platform_unavailable`
/// 拒绝，即使已授权。现在：
/// - 宿主自身已在执行的能力 → 直接登记可用（见 [available]）；
/// - 确认本版不支持的 → 登记不可用并写明原因（见 [unimplemented]）；
/// - 平台相关项（如桌面窗口标题 / 文件选择器）按当前平台判定。
abstract final class PlatformHostCapabilities {
  /// 本版宿主已实现的能力 → 提供方说明（登记为可用）。
  static Map<String, String> get available {
    final bool desktop = ogLWindow.isDesktop;
    return <String, String>{
      if (desktop) OgLCapabilities.windowSetTitle: 'window_capability',
      OgLCapabilities.filePick: 'file_picker',
      OgLCapabilities.clipboardRead: 'clipboard',
      OgLCapabilities.clipboardWrite: 'clipboard',
      OgLCapabilities.uiPage: 'surface',
      OgLCapabilities.taskBackground: 'surface_idle',
      OgLCapabilities.accountRead: 'domain_account',
      OgLCapabilities.searchRead: 'domain_search',
    };
  }

  /// 本版确认**未实现**的能力 → 原因（登记为不可用，网关拒绝时据此可查）。
  static const Map<String, String> unimplemented = <String, String>{
    OgLCapabilities.audioRecord: '录音能力未在本版宿主实现',
    OgLCapabilities.shareText: '系统分享面板未在本版宿主实现',
    OgLCapabilities.notifyShow: 'Mod 触发的系统通知未在本版宿主实现',
    OgLCapabilities.storageDelete: 'Mod 删除本地数据未在本版宿主实现',
    OgLCapabilities.fsModDir: 'Mod 私有目录未在本版宿主实现',
    OgLCapabilities.netProxy: 'Mod 代理出网未在本版宿主实现',
    OgLCapabilities.issueWrite: 'Mod 写 Issue 未在本版宿主实现',
    OgLCapabilities.repoWrite: 'Mod 写仓库未在本版宿主实现',
  };
}
