/// L0.5 契约层 · **平台能力描述符**（App 与 Mod 共用同一张表）。
///
/// 权限网关（`ModPermGateway`）按这里的 [id] 做默认拒绝裁决；
/// 平台侧的能力可用性登记表（`PlatformCapabilityRegistry`）也按同一批 id 登记，
/// 避免「Mod 声明了 storage.write、平台却没有这张表的条目」这类口径分裂。
library;

/// 能力风险等级。
enum OgLCapabilityRisk {
  /// 只读（不改变用户数据）。
  read,

  /// 受控写（改变本地数据，需要审计）。
  write,

  /// 危险（对外发送 / 不可逆，需要显式确认）。
  dangerous,
}

/// 一项能力的描述符。
class OgLCapabilityDescriptor {
  /// 创建描述符。
  const OgLCapabilityDescriptor({
    required this.id,
    required this.risk,
    this.summary = '',
  });

  /// 能力 id（`domain.action` 形式，如 `storage.write`）。
  final String id;

  /// 风险等级。
  final OgLCapabilityRisk risk;

  /// 一句话说明（开发者文档用，不上屏）。
  final String summary;
}

/// 能力 id 常量与总表（**唯一事实来源**）。
abstract final class OgLCapabilities {
  /// 读存储（草稿 / 缓存 / 设置只读）。
  static const String storageRead = 'storage.read';

  /// 写存储（草稿 / 缓存）。
  static const String storageWrite = 'storage.write';

  /// 网络请求。
  static const String netFetch = 'net.fetch';

  /// 读剪贴板。
  static const String clipboardRead = 'clipboard.read';

  /// 写剪贴板。
  static const String clipboardWrite = 'clipboard.write';

  /// 写日志。
  static const String logWrite = 'log.write';

  /// 在宿主提供的 UI slot 里放内容。
  static const String uiSlot = 'ui.slot';

  /// 播放音频。
  static const String audioPlay = 'audio.play';

  /// 全部已登记能力。
  static const List<OgLCapabilityDescriptor> all = <OgLCapabilityDescriptor>[
    OgLCapabilityDescriptor(
      id: storageRead,
      risk: OgLCapabilityRisk.read,
      summary: '读取草稿 / 缓存',
    ),
    OgLCapabilityDescriptor(
      id: storageWrite,
      risk: OgLCapabilityRisk.write,
      summary: '写入草稿 / 缓存（写前审计）',
    ),
    OgLCapabilityDescriptor(
      id: netFetch,
      risk: OgLCapabilityRisk.dangerous,
      summary: '发起网络请求（受宿主网络门禁约束）',
    ),
    OgLCapabilityDescriptor(
      id: clipboardRead,
      risk: OgLCapabilityRisk.read,
      summary: '读取剪贴板',
    ),
    OgLCapabilityDescriptor(
      id: clipboardWrite,
      risk: OgLCapabilityRisk.write,
      summary: '写入剪贴板（写前审计）',
    ),
    OgLCapabilityDescriptor(
      id: logWrite,
      risk: OgLCapabilityRisk.write,
      summary: '写运行日志',
    ),
    OgLCapabilityDescriptor(
      id: uiSlot,
      risk: OgLCapabilityRisk.read,
      summary: '在宿主 UI slot 渲染内容',
    ),
    OgLCapabilityDescriptor(
      id: audioPlay,
      risk: OgLCapabilityRisk.read,
      summary: '播放音频',
    ),
  ];

  /// 按 id 取描述符（未登记返回 null）。
  static OgLCapabilityDescriptor? byId(String id) {
    for (final OgLCapabilityDescriptor d in all) {
      if (d.id == id) {
        return d;
      }
    }
    return null;
  }

  /// 该能力是否已登记。
  static bool isKnown(String id) => byId(id) != null;
}
