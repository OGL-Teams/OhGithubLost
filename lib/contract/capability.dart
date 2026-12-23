/// L0.5 契约层 · **平台能力描述符**（App 与 Mod 共用同一张表）。
///
/// 权限网关（`ModPermGateway`）按这里的 [id] 做默认拒绝裁决；
/// 平台侧的能力可用性登记表（`PlatformCapabilityRegistry`）也按同一批 id 登记，
/// 避免「Mod 声明了 storage.write、平台却没有这张表的条目」这类口径分裂。
///
/// v3 · P4-05：能力目录从 8 条扩到 22 条（计划 M-18 要求 ≥17），每条都带
/// 风险等级与一句话说明；**已有 8 条 id 一字不改**（`ModPermGateway` 与
/// `ModCapability` 的既有 8 条声明继续对得上）。权限串（`permission.*`）见
/// `lib/contract/permissions.dart`，本文件不 import 任何东西（含 `dart:io`）。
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
  // ── 既有 8 条（id 不可改：ModCapability / 网关 / 平台登记表共用）──────────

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

  // ── v3 新增（P4-05 目录对齐；按 `domain.action` 分组）──────────────────────

  /// 录音（麦克风；隐私敏感）。
  static const String audioRecord = 'audio.record';

  /// 修改宿主窗口标题。
  static const String windowSetTitle = 'window.setTitle';

  /// 让用户挑选本地文件（只读；不得静默遍历目录）。
  static const String filePick = 'file.pick';

  /// 把文本交给系统分享面板（数据出境）。
  static const String shareText = 'share.text';

  /// 发系统通知。
  static const String notifyShow = 'notify.show';

  /// 删除本地数据（不可逆）。
  static const String storageDelete = 'storage.delete';

  /// 向宿主贡献整页（页面级 UI slot）。
  static const String uiPage = 'ui.page';

  /// 登记后台任务。
  static const String taskBackground = 'task.background';

  /// 读写 Mod 私有目录（包数据根）。
  static const String fsModDir = 'fs.moddir';

  /// 经宿主代理出网（走代理/镜像路由）。
  static const String netProxy = 'net.proxy';

  /// 读取当前账号的公开资料。
  static const String accountRead = 'account.read';

  /// 读取搜索结果。
  static const String searchRead = 'search.read';

  /// 写 Issue / 评论。
  static const String issueWrite = 'issue.write';

  /// 写仓库内容（提交文件 / 分支）。
  static const String repoWrite = 'repo.write';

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
    OgLCapabilityDescriptor(
      id: audioRecord,
      risk: OgLCapabilityRisk.dangerous,
      summary: '录音（麦克风，隐私敏感）',
    ),
    OgLCapabilityDescriptor(
      id: windowSetTitle,
      risk: OgLCapabilityRisk.write,
      summary: '修改宿主窗口标题（只影响 chrome）',
    ),
    OgLCapabilityDescriptor(
      id: filePick,
      risk: OgLCapabilityRisk.read,
      summary: '经系统选择器读用户挑选的文件',
    ),
    OgLCapabilityDescriptor(
      id: shareText,
      risk: OgLCapabilityRisk.dangerous,
      summary: '把文本交给系统分享面板（数据出境）',
    ),
    OgLCapabilityDescriptor(
      id: notifyShow,
      risk: OgLCapabilityRisk.write,
      summary: '发系统通知',
    ),
    OgLCapabilityDescriptor(
      id: storageDelete,
      risk: OgLCapabilityRisk.dangerous,
      summary: '删除本地数据（不可逆，须二次确认）',
    ),
    OgLCapabilityDescriptor(
      id: uiPage,
      risk: OgLCapabilityRisk.read,
      summary: '向宿主贡献整页（页面级 slot）',
    ),
    OgLCapabilityDescriptor(
      id: taskBackground,
      risk: OgLCapabilityRisk.write,
      summary: '登记后台任务（受宿主调度约束）',
    ),
    OgLCapabilityDescriptor(
      id: fsModDir,
      risk: OgLCapabilityRisk.read,
      summary: '读写 Mod 私有目录（不得越出包根）',
    ),
    OgLCapabilityDescriptor(
      id: netProxy,
      risk: OgLCapabilityRisk.dangerous,
      summary: '经宿主代理出网（走路由与镜像门禁）',
    ),
    OgLCapabilityDescriptor(
      id: accountRead,
      risk: OgLCapabilityRisk.read,
      summary: '读取当前账号公开资料',
    ),
    OgLCapabilityDescriptor(
      id: searchRead,
      risk: OgLCapabilityRisk.read,
      summary: '读取搜索结果',
    ),
    OgLCapabilityDescriptor(
      id: issueWrite,
      risk: OgLCapabilityRisk.write,
      summary: '写 Issue / 评论（写前审计）',
    ),
    OgLCapabilityDescriptor(
      id: repoWrite,
      risk: OgLCapabilityRisk.write,
      summary: '写仓库内容（提交文件 / 分支，写前审计）',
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

  /// 按风险等级筛选（诊断 / 审计面板用）。
  static List<OgLCapabilityDescriptor> withRisk(OgLCapabilityRisk risk) =>
      <OgLCapabilityDescriptor>[
        for (final OgLCapabilityDescriptor d in all)
          if (d.risk == risk) d,
      ];
}
