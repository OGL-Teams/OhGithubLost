/// L3 展示级 · 表面桥（Surface Bridge）与装配根。
///
/// ## 分层纪律
/// 本文件是**展示层的装配根**，和 `DomainLayerModule` 同级，因此它可以跨层
/// import 底座桥（就像中枢层那样）。除此之外，
/// **所有页面与控件一律只通过 [SurfaceBridge] 取用**，不得直接 import base/domain。
///
/// ## 它把两件事接到一起
/// 1. **设置落盘**：`OgLSettingsController` ↔ L1 的 KV（`base.disk.kv`）；
/// 2. **DNS 即时生效**：设置里的 DNS 选择 → `base.net.applyDnsSelection`。
///
/// 主题编译（`themeFor`）也在这里收口：
/// 设置里的明暗偏好 + 系统亮度 → 唯一一次 `ThemeData` 编译。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../base/base_bridge.dart';
import '../base/disk/app_dirs.dart';
import '../base/disk/disk_cache.dart';
import '../base/disk/disk_guard.dart';
import '../base/disk/disk_store.dart';
import '../base/disk/storage/og_l_storage.dart';
import '../base/log/log_dirs.dart';
import '../base/net/net_bridge.dart';
import '../base/net/net_dns.dart';
import '../base/net/transport/net_guard.dart';
import '../domain/domain_bridge.dart';
import '../domain/gh/repo_file_service.dart';
import '../kernel/bridge_registry.dart';
import '../kernel/contract/event_bus.dart';
import '../kernel/contract/module.dart';
import '../kernel/di.dart';
import '../mod/mod_slot.dart';
import './controller/feedback/download_proxy.dart';
import './controller/font_loader.dart';
import './controller/guard/accel.dart';
import './controller/notice_center.dart';
import './controller/state/paged_controller.dart';
import './controller/theme/theme_compiler.dart';
import './core/i18n/og_l_i18n.dart';
import './facade/downloads_facade.dart';
import './facade/net_settings_facade.dart';
import './facade/storage_facade.dart';
import 'settings.dart';
import 'types.dart';

/// 表面桥：展示层对外的唯一入口。
class SurfaceBridge {
  /// 创建桥。
  SurfaceBridge({
    required this.settings,
    required this.domain,
    this.net,
    this.cache,
    this.storageProbe,
    this.uiPrefs,
    this.storageRoot,
    this.runtimeGateSnapshotOf,
    this.onAccountSwitched,
  }) {
    modSlotsRevision = ValueNotifier<int>(0);
  }

  /// 下载子门面（下载能力唯一入口：转发到 `domain.downloads`）。
  late final DownloadsFacade downloads = DownloadsFacade(
    settings: settings,
    listenable: domain.downloads,
    tasksOf: () => domain.downloads.tasks,
    supportsPauseResume: domain.downloads.supportsPauseResume,
    isRangedOf: (String id) => domain.downloads.isRanged(id),
    connectionsOf: (String id) => domain.downloads.connectionsOf(id),
    clearFinished: () => domain.downloads.clearFinished(),
    pauseOf: (String id) => domain.downloads.pause(id),
    resumeOf: (String id) => domain.downloads.resume(id),
    retryOf: (String id) => domain.downloads.retry(id),
    restoreOf: (IxDownloadTask task) async {
      domain.downloads.restoreTask(task);
    },
    cancelOf: (String id) => domain.downloads.cancel(id),
    removeOf: (String id) => domain.downloads.remove(id),
  );

  /// 网络设置子门面（DNS / 加速通道 / 代理开关）。
  late final NetSettingsFacade netSettings = NetSettingsFacade(
    settings: settings,
    applyDnsTo: ({
      required bool custom,
      required String serverId,
      required bool preferDoh,
      required String customIp,
      required String customDohUrl,
    }) =>
        net?.applyDnsSelection(
          custom: custom,
          serverId: serverId,
          preferDoh: preferDoh,
          customIp: customIp,
          customDohUrl: customDohUrl,
        ) ??
        false,
    dnsChoicesOf: () => net?.dnsServerChoices ?? const <String, String>{},
    dnsSummaryOf: () =>
        net?.dnsSummary ?? OgLI18n.instance.t('common', 'systemResolve'),
    // 校验规则由 base 唯一实现，经装配根注入（surface 不 import base）。
    normalizeDnsIpOf: ogLNormalizeDnsAddress,
    isUsableDohOf: ogLIsUsableDohEndpoint,
    networkDiagnosticsOf: () =>
        net?.networkDiagnostics() ?? const <String, Object?>{},
    clearDnsCacheOf: () => net?.clearDnsCache(),
    networkSelfTestOf: () async =>
        await (net?.runSelfTest() ?? Future<String>.value('')),
  );

  /// Mod UI slot 贡献快照（描述树原样透出；渲染在 `surface/view/mod/`）。
  ///
  /// 依赖方向反转：展示层不 import `lib/mod`（分层规则），经装配根取快照。
  /// 任何异常都返回空列表（Mod 通道故障不得拖垮设置页）。
  List<Map<String, Object?>> modSlotNodes(String slotId) {
    try {
      return <Map<String, Object?>>[
        for (final ModSlotContribution c
            in ModSlotRegistry.instance.contributionsOf(slotId))
          <String, Object?>{'id': c.id, 'modId': c.modId, 'node': c.node},
      ];
    } catch (_) {
      return const <Map<String, Object?>>[];
    }
  }

  /// 存储子门面（落盘位置 / SAF / 可用性）。
  late final StorageFacade storage = StorageFacade(
    storageProbe: storageProbe,
    storageRoot: storageRoot,
    appRootOf: OgLAppDirs.root,
    storageInfoOf: () async {
      final OgLStoragePlan plan = await OgLStorage.plan();
      return (path: plan.root, visible: plan.userVisible);
    },
    storageModeOf: () async => (await OgLStorage.plan()).label,
    safTreeUriOf: () async {
      await OgLStorage.ensureLoaded();
      return OgLStorage.safTreeUri;
    },
    pickSafOf: () async {
      final String? uri = await OgLSaf.pickDirectory();
      if (uri == null) {
        return false; // 用户取消（不是失败）—— 调用方不得据此报「系统受限」
      }
      // ★ 6 P2-6：写盘失败如实返回 false（当前会话仍可写，但重启会丢授权）。
      // ★ 审计 b3b #13：返回值分不出「取消」与「写盘失败」，失败在此留痕。
      final bool saved = await OgLStorage.setSafTreeUri(uri);
      if (!saved) {
        OgLAppLog.instance.add(
          '存储',
          'SAF 文件夹授权写盘失败（重启后会恢复为私有目录）',
          severity: OgLNoticeSeverity.warning,
        );
      }
      return saved;
    },
    // ★ 2批A P2-3：透传写盘结果（失败时调用方要能提示「重启后授权会复活」）。
    clearSafOf: () async => OgLStorage.setSafTreeUri(null),
  );

  /// 从内核桥表解析（展示层的标准取用方式）。
  static SurfaceBridge of(KernelBridgeRegistry bridges) =>
      bridges.resolve<SurfaceBridge>(ModuleLayer.surface.key);

  /// 设置控制器。
  final OgLSettingsController settings;

  /// 中枢桥（页面需要业务数据时通过它取）。
  final DomainBridge domain;

  /// 网络门面（**仅供设置页应用 DNS 用**；页面不得直接使用）。
  final NetBridge? net;

  /// 一致性缓存（**仅供账号切换时清空**，页面不得直接读写）。
  final RepositoryCache? cache;

  /// 存储可用性探针（由装配层注入；返回是否可写）。
  ///
  /// 展示层不直接依赖底座，因此以函数形式注入。
  final Future<bool> Function()? storageProbe;

  /// 落盘根目录（由装配层注入：`OgLStorage.plan().root`）。
  ///
  /// 为什么注入而不是页面直接取：surface 不得 import base/disk（分层门禁），
  /// 与 [storageProbe] 同一手法。
  final Future<String> Function()? storageRoot;

  /// 运行时门禁快照提供者（由装配层注入，返回 net/disk 两层 guard 的合并快照）。
  ///
  /// surface 不得 import base/net|disk；以函数注入保持分层单向。
  final Map<String, Object?> Function()? runtimeGateSnapshotOf;

  /// 运行时门禁快照（供设置/关于页与健康中心展示；未注入时为空）。
  Map<String, Object?> get runtimeGateSnapshot =>
      runtimeGateSnapshotOf?.call() ?? const <String, Object>{};

  /// 切号时展示层自己的缓存清理（由装配根注入 `PagedController.clearCaches`）
  ///
  /// ★ 审计 b3c #2：桥不能反向依赖页面，而分页快照的清理在页面层 —— 以闭包
  ///   注入，让 `accountSwitched` 事件能统一收口「切号必须清空所有缓存」。
  final VoidCallback? onAccountSwitched;

  /// Mod slot 快照的变更信号（`mod.stateChanged` → 自增）。
  ///
  /// ★ 审计 b3c #1：Mod 装 / 卸 / 启停后设置页 slot 会立即重读快照
  ///   （此前 `modStateChanged` 零订阅者，界面不刷新）。
  late final ValueNotifier<int> modSlotsRevision;

  /// 界面偏好 KV（**纯展示层状态**：分组展开状态等）。
  ///
  /// 为什么不塞进 [settings]：`OgLSettings` 是"用户设置"，
  /// 「哪个分组是展开的」不是设置、也不该被"重置设置"清掉
  /// （重置后分组开合保持原样，用户不会突然找不到刚才那一组）。
  final DiskKv? uiPrefs;

  /// 读一条界面偏好（无记录 / 未接线 / 读失败一律 `null`）。
  Future<String?> readUiPref(String key) async {
    try {
      return await uiPrefs?.read(key);
    } catch (_) {
      // 读不到就用默认值：界面偏好缺失不影响任何功能。
      return null;
    }
  }

  /// 写一条界面偏好（写失败只留诊断日志，不打扰用户）。
  Future<void> writeUiPref(String key, String value) async {
    try {
      await uiPrefs?.write(key, value);
    } catch (error) {
      OgLAppLog.instance.add(
        '界面偏好',
        '写入失败：$key -> $error',
        severity: OgLNoticeSeverity.warning,
      );
    }
  }

  /// 探测存储是否可用（无探针时按可用处理）。
  Future<bool> ensureStorage() => storage.ensure();

  /// 应用根目录展示串（供"关于"等处展示实际落盘位置）。
  Future<String> appRootPath() => storage.appRoot();

  /// 当前落盘位置（路径串；供权限说明里如实展示）。
  Future<String> appStoragePath() => storage.appPath();

  /// 当前落盘位置摘要：路径 + **是否用户可见**（文件管理器 / 电脑能找到）。
  ///
  /// 可见性由**三档方案**裁决：公共目录 ✅ / SAF 文件夹 ✅ / 应用内部 ⚠️。
  Future<({String path, bool visible})> appStorageInfo() => storage.appInfo();

  /// 当前落盘档位（`public` / `saf` / `internal`；供 UI 如实展示）。
  Future<String> appStorageMode() => storage.mode();

  /// 已授权的 SAF 文件夹 URI（未授权 = `null`）。
  Future<String?> safTreeUri() => storage.safTreeUri();

  /// 让用户**选一个文件夹**（SAF）并持久化授权；返回是否成功。
  Future<bool> pickSafDirectory() => storage.pickSafDirectory();

  /// 取消 SAF 授权（回到"内部存储"档）。
  Future<bool> clearSafDirectory() => storage.clearSafDirectory();

  /// 清空本机仓库缓存。
  ///
  /// **多用户安全**：缓存按仓库维度存放，不含账号信息。若切换账号后不清理，
  /// 就可能出现"用 B 账号看到 A 账号私有仓库缓存"的串台。因此切换账号时
  /// 由设置/账户页显式调用本方法。
  Future<int> clearRepositoryCache() async => await cache?.purge() ?? 0;

  /// **注销一个账号**（迁移 / 移除 本机凭据），并清空全部本机缓存。
  ///
  /// ## 为什么收口在这里
  /// 这是**同一个操作**，此前却有两份实现在并行：
  /// · 「我的」页 `_remove`：`removeAccount` + 只清**仓库缓存**
  /// · 设置页 `_logout`（已被取代、未接线）：`removeAccount` + 清**全部缓存**
  ///
  /// 两者清理范围不同 —— 前者会留下 DNS 缓存与页面分页快照。多账号场景下
  /// 这正是「用 B 账号看到 A 账号内容」的串台来源。而本类的 `clearAllCaches`
  /// 注释里早就写着「**用户要求：切换 / 移除账号时必须清除所有缓存**」。
  ///
  /// 现在统一走这里：注销 + 清全部缓存。调用方只需额外调一次
  /// `clearOgLRepoPageCaches()`（页面级快照在页面层，桥不反向依赖页面）。
  ///
  /// 返回是否成功；失败时**如实抛出**，由调用方呈现。
  Future<void> forgetAccount(String accountId) async {
    // 只清被移除账号的草稿（草稿是用户数据；clearAllCaches 不再碰草稿）。
    try {
      await domain.api.clearAccountDrafts(accountId);
    } catch (_) {
      // 草稿清理失败不阻断移除流程（留痕留给审计）。
    }
    await domain.auth.removeAccount(accountId);
    await clearAllCaches();
  }

  /// 清空**全部**本机缓存（仓库缓存 + DNS 缓存 + 页面分页快照）。
  ///
  /// 用户要求：**切换 / 移除账号时必须清除所有缓存**。
  /// 页面级快照由调用方额外调用 `clearOgLRepoPageCaches()`（避免桥依赖页面）。
  Future<int> clearAllCaches() async {
    // ★ 仓库缓存清理同样独立 try：此前它在 try 之外，purge 一抛错后面
    //   两段就不执行了（注销/换号后残留只读缓存与 DNS 缓存 = 串台）。
    int removed = 0;
    try {
      removed = await clearRepositoryCache();
    } catch (error) {
      OgLAppLog.instance.add(
        '缓存',
        '清空仓库缓存失败：$error',
        severity: OgLNoticeSeverity.warning,
      );
    }
    // ★ 三段各自独立 try：此前包在一个 try 里，DNS 清理一失败就跳过后面的
    //   清空，用户以为"清完了"。
    // ★ 这里**不清草稿**：草稿是用户数据而非缓存 —— 切号把它们全删是数据
    //   丢失。移除账号时由 forgetAccount 只清该账号的草稿。
    try {
      // 只读端点缓存（releases / branches / issues …）同样按账号隔离，
      // 切号必须一并清空，否则会出现"用 B 账号看到 A 账号缓存"的串台。
      await domain.api.invalidateReadCache();
      // ★ 1批A P2-1：限流表只在切号/清缓存时清（不再随写/刷新被误清）。
      domain.client.resetRateLimitStateForAccountSwitch();
    } catch (error) {
      OgLAppLog.instance.add(
        '缓存',
        '清空只读缓存失败：$error',
        severity: OgLNoticeSeverity.warning,
      );
    }
    try {
      net?.clearDnsCache();
    } catch (error) {
      OgLAppLog.instance.add(
        '缓存',
        '清空 DNS 缓存失败：$error',
        severity: OgLNoticeSeverity.warning,
      );
    }
    return removed;
  }

  /// DNS 可选服务器（id → 展示名）。
  Map<String, String> get dnsServerChoices => netSettings.dnsServerChoices;

  /// 当前 DNS 策略摘要（UI 必须向用户展示，不得让用户猜）。
  String get dnsSummary => netSettings.dnsSummary;

  /// 把 DNS 选择应用到网络底座；返回是否**已应用**（false = 被底座拒绝，
  /// 见 OGL-DNS-409）。「未变化」同样返回 true。
  bool applyDns() => netSettings.applyDns();

  /// 便捷：改 DNS 模式并即刻应用。
  Future<bool> setDnsMode(String mode) => netSettings.setDnsMode(mode);

  /// 便捷：换 DNS 服务器并即刻应用（false = 被底座拒绝）。
  Future<bool> setDnsServer(String serverId) =>
      netSettings.setDnsServer(serverId);

  /// 便捷：切换 DoH 优先并即刻应用（false = 被底座拒绝）。
  Future<bool> setDnsPreferDoh(bool enabled) =>
      netSettings.setDnsPreferDoh(enabled);

  /// 便捷：设置自定义 DNS 服务器 IP 并即刻应用（空串 = 取消自定义）。
  Future<bool> setDnsCustomIp(String ip) => netSettings.setDnsCustomIp(ip);

  /// 便捷：设置自定义 DoH 端点并即刻应用（空串 = 只用明文 UDP）。
  Future<bool> setDnsCustomDohUrl(String url) =>
      netSettings.setDnsCustomDohUrl(url);

  // ── Release 下载加速通道（总开关 / 通道增删选 / 协议同意）───────────────

  /// 便捷：Release 附件是否走加速通道（总开关）。
  Future<void> setReleaseProxyEnabled(bool enabled) =>
      netSettings.setReleaseProxyEnabled(enabled);

  /// 便捷：选择生效的加速通道。
  Future<void> setReleaseProxySelected(String channelId) =>
      netSettings.setReleaseProxySelected(channelId);

  /// 便捷：开关某个加速适用范围。
  Future<void> setAccelScope(OgLAccelScope scope, bool enabled) =>
      netSettings.setAccelScope(scope, enabled);

  /// 便捷：设置「私有仓库是否允许走加速」。
  ///
  /// 语义见 `OgLSettings.accelPrivateRepoAccepted`：
  /// `true` = 用户知情接受（令牌会交给第三方代理）；`false` = 不加速。
  Future<void> setAccelPrivateRepoAccepted(bool on) =>
      netSettings.setAccelPrivateRepoAccepted(on);

  /// 便捷：新增 / 更新一个自定义加速通道。
  Future<void> upsertAccelChannel(OgLAccelChannel channel) =>
      netSettings.upsertAccelChannel(channel);

  /// 便捷：删除一个自定义加速通道（内置通道不可删）。
  Future<void> removeAccelChannel(String channelId) =>
      netSettings.removeAccelChannel(channelId);

  /// 便捷：记录"已同意当前版本协议"（含时间凭据）。
  Future<void> acceptAccelConsent() => netSettings.acceptAccelConsent();

  // ── 下载地址解析（加速的前置步骤）────────────────────────────────────

  /// 把「需要认证的第一跳地址」解析为**可直接下载**的地址。
  ///
  /// 解析失败时**如实回退**到原始地址（宁可慢，也不静默失败），
  /// 并写一条带原因的日志——此前 `catch (_) { return url; }` 把
  /// presign 失败原因完全吞掉，用户看到的是"点了没反应"。
  Future<String> resolveDownloadUrl(String url) async {
    try {
      final result = await domain.presign.resolve(url);
      return result.url ?? url;
    } catch (error) {
      OgLAppLog.instance.add(
        '下载',
        '签名地址解析失败，已回退直连：$error',
        severity: OgLNoticeSeverity.warning,
      );
      return url;
    }
  }

  /// 下载用的认证头（**仅在无法预解析时**才需要，例如直连私有仓库的 raw 地址）。
  ///
  /// 返回空表表示未登录。令牌不会离开设备，但调用方**不得**把这些头交给
  /// 加速通道 —— 那等于把令牌送给第三方。
  Future<Map<String, String>> downloadAuthHeaders() async {
    try {
      final token = await domain.auth.activeToken();
      final String? value = token?.value;
      if (value == null || value.isEmpty) {
        return const <String, String>{};
      }
      return <String, String>{'authorization': 'Bearer $value'};
    } catch (_) {
      return const <String, String>{};
    }
  }

  /// 仓库文件的**下载方案**：地址候选 + 请求头（两条路，收口在这里）。
  ///
  /// - **不加速** → `/repos/…/contents/…` 加 `Accept: application/vnd.github.raw`
  ///   并带 Bearer。该端点实测支持 Range，所以多连接分片下载照常可用。
  /// - **加速**（**自定义通道** + 公开仓库，或私有仓库且用户已知情接受）→
  ///   把 **raw 链接**交给代理。公开仓库不需要令牌、不限流；私有仓库的 raw
  ///   必须带令牌（代理会原样转发 `Authorization`），因此只有用户
  ///   知情接受"令牌会交给第三方通道"之后才允许 —— 见
  ///   `ogLAccelCandidates` 的 `privateAccelAccepted`。
  /// 判定规则见 `util/download_proxy.dart`。
  Future<({List<String> urls, Map<String, String> headers})>
      planRepoFileDownload({
    required String fullName,
    required String path,
    required String branch,
    required bool repoPrivate,
    int? size,
  }) async {
    final OgLSettings current = settings.settings;
    final String encodedPath =
        path.split('/').map(Uri.encodeComponent).join('/');
    final String rawUrl = 'https://raw.githubusercontent.com/$fullName/'
        '${Uri.encodeComponent(branch)}/$encodedPath';
    final List<String> candidates = ogLAccelCandidates(
      url: rawUrl,
      // 本处是「仓库文件」这一类的唯一入口（仓库页下载 / 预览页加入下载共用）。
      prefixes: current.accelPrefixesFor(OgLAccelScope.repoFile),
      family: OgLAccelFamily.raw,
      bytes: size,
      repoPrivate: repoPrivate,
      // 私有 + 加速：只有在用户已知情接受时才允许（令牌会交给代理）。
      privateAccelAccepted: current.accelPrivateRepoAccepted,
    );
    if (candidates.isNotEmpty && candidates.first != rawUrl) {
      // 走加速。
      //
      // ★ 私有仓库加速时**必须带令牌**：raw 匿名 404，代理没有令牌同样取不到
      //   （实测：代理会原样转发 Authorization 头）。这正是用户在那道 3 秒
      //   警告里被告知、并显式接受的那件事。
      //   公开仓库则相反 —— 一个头都不带，代理没必要也不需要令牌。
      return (
        urls: candidates,
        headers: repoPrivate
            ? await downloadAuthHeaders()
            : const <String, String>{},
      );
    }
    final String apiUrl = 'https://api.github.com/repos/$fullName/contents/'
        '$encodedPath?ref=${Uri.encodeComponent(branch)}';
    return (
      urls: <String>[apiUrl],
      headers: <String, String>{
        ...await downloadAuthHeaders(),
        'accept': 'application/vnd.github.raw',
      },
    );
  }

  /// 仓库文件是否会走加速（供界面如实说明当前取法）。
  ///
  /// 与 [ogLAccelCandidates] 的 raw 族规则保持一致：有**自定义通道**，且
  /// （公开仓库）或（私有仓库且用户已知情接受），大小未知或超过阈值。
  bool repoFileAccelerated({
    required bool repoPrivate,
    int? size,
    OgLAccelScope scope = OgLAccelScope.repoFile,
  }) {
    return netSettings.repoFileAccelerated(
      repoPrivate: repoPrivate,
      size: size,
      scope: scope,
    );
  }

  // ── 下载能力（交互层**通过桥取用**，不接触逻辑层的管理器实现）──────────

  /// 下载状态监听（任务增删 / 进度变化）。
  Listenable get downloadsListenable => downloads.listenable;

  /// 全部下载任务快照。
  List<IxDownloadTask> get downloadTasks => downloads.tasks;

  /// 下载后端是否支持**暂停 / 继续**（Web = `false`，页面据此隐藏这两个按钮）。
  bool get supportsPauseResume => downloads.supportsPauseResume;

  /// 是否由分片引擎接管（页面据此显示"多线程"标记；Web 上恒为 `false`）。
  bool isRangedDownload(String id) => downloads.isRanged(id);

  /// 该任务的并发连接数（非分片任务 = 1；页面据此显示「N 线程」）。
  int downloadConnectionsOf(String id) => downloads.connectionsOf_(id);

  /// 清除已完成任务。
  void clearFinishedDownloads() => downloads.clearFinishedAll();

  /// 暂停某个下载。
  Future<void> pauseDownload(String id) => downloads.pause(id);

  /// 继续某个下载。
  Future<void> resumeDownload(String id) => downloads.resume(id);

  /// 重试某个失败下载。
  Future<bool> retryDownload(String id) => downloads.retry(id);

  /// ★ C-05：撤销「移除」——把快照原样放回列表。
  /// `remove()` 已清 spec/快照，`retry(id)` 找不到记录是死路；
  /// 这里走中枢的 restoreTask（同时消费重名重试豁免）。
  Future<void> restoreDownload(IxDownloadTask task) async {
    await downloads.restore(task);
  }

  /// 取消某个下载。
  Future<void> cancelDownload(String id) => downloads.cancel(id);

  /// 从列表移除某个下载记录。
  Future<void> removeDownload(String id) => downloads.remove(id);

  /// 设置下载并发连接数（非法档位由 `settings` 回落默认）。
  ///
  /// 同步推给下载管理器：对**失败重试 / 继续**的任务立即生效
  /// （此前沿用入队时的旧值，改设置后重试大文件仍然用老并发）。
  Future<void> setDownloadConnections(int value) async {
    await downloads.setConnections(value);
    // ★ 用**夹紧后的**设置值：setDownloadConnections 会把非法值回落默认。
    domain.downloads.preferredConnections =
        settings.settings.downloadConnections;
  }

  /// 仓库文件操作服务（统一文件操作入口）。
  RepoFileService get repoFiles => domain.repoFiles;

  /// 切换界面语言：先落盘设置，再加载对应语言分片。
  ///
  /// 非法代码由 `settings.setLanguage` 回落 `zh`；加载失败由 i18n 内部兜底英文。
  Future<void> setLanguage(String code) async {
    await settings.setLanguage(code);
    await OgLI18n.instance.load(settings.settings.languageCode);
  }

  /// 解析明暗：用户偏好优先，`system` 时跟随系统。
  Brightness brightnessFor(Brightness systemBrightness) =>
      switch (settings.settings.mode) {
        OgLThemeMode.light => Brightness.light,
        OgLThemeMode.dark => Brightness.dark,
        OgLThemeMode.system => systemBrightness,
      };

  /// 按当前设置编译主题（全应用唯一的一次编译）。
  ///
  /// 实现在 `controller/theme_compiler.dart`（`ogLThemeCompiler`）——
  /// 它依赖 controller 层的字体加载器（view 不能 import controller），
  /// 桥这里只做「亮暗解析 + 转发」。
  ThemeData themeFor(
    Brightness systemBrightness, {
    int motionLevel = 1,
    ColorScheme? dynamicScheme,
  }) =>
      ogLThemeCompiler.themeFor(
        settings.settings,
        brightness: brightnessFor(systemBrightness),
        motionLevel: motionLevel,
        dynamicScheme: dynamicScheme,
      );

  @override
  String toString() => 'SurfaceBridge(mode=${settings.settings.mode.name}, '
      'dns=${settings.settings.dnsMode})';
}

/// 用 L1 的 KV 实现设置持久化（**唯一**允许把 L3 的存储需求接到 L1 的地方）。
class KvSettingsPersistence implements OgLSettingsPersistence {
  /// 创建。
  const KvSettingsPersistence(
    this._kv, {
    this.key = OgLSettingsController.storageKey,
  });

  final DiskKv _kv;

  /// 存储键。
  final String key;

  @override
  Future<String?> read() => _kv.read(key);

  @override
  Future<void> write(String raw) => _kv.write(key, raw);

  @override
  Future<void> clear() => _kv.remove(key);
}

/// 展示层模块（`surface.layer`）。
///
/// 依赖 `domain.layer`：展示层**永远**通过中枢层拿业务数据，
/// 不允许自己去碰 API。
class SurfaceLayerModule extends OgLModule {
  /// 装配出的桥（[onRegister] 后可用）。
  late final SurfaceBridge bridge;

  /// 设置控制器（UI 根节点监听它来重建主题）。
  late final OgLSettingsController settings;

  @override
  ModuleDescriptor get descriptor => const ModuleDescriptor(
        id: 'surface.layer',
        layer: ModuleLayer.surface,
        version: '0.2.0',
        // ★ 显式声明 base.layer：onRegister 第一行就 BaseBridge.of(...) 取
        //   底座桥（此前只靠 domain.layer 的传递依赖，属未声明的隐式顺序契约）。
        requires: <String>['base.layer', 'domain.layer'],
        provides: <String>['surface.bridge'],
        description: '展示·Material3 页面/主题/设置 的装配入口',
      );

  @override
  Future<void> onRegister(KernelContext context) async {
    final BaseBridge base = BaseBridge.of(context.bridges);

    settings = OgLSettingsController(
      persistence: KvSettingsPersistence(base.disk.kv),
    );
    // 设置读取失败也必须让应用起来（load 内部已兜底，这里再包一层是双保险）。
    await settings.load();
    // 把持久化的 DNS 选择应用到网络底座（策略为可变设计，即刻生效）。
    final OgLSettings persisted = settings.settings;
    base.net.applyDnsSelection(
      custom: persisted.dnsMode == 'custom',
      serverId: persisted.dnsServerId,
      preferDoh: persisted.dnsPreferDoh,
      customIp: persisted.dnsCustomIp,
      customDohUrl: persisted.dnsCustomDohUrl,
    );
    // i18n：按持久化语言加载 JSON 分片（英文基线 + 当前语言）。
    // **失败不阻断启动**：i18n 内部兜底英文/键名。
    await OgLI18n.instance.load(persisted.languageCode);

    // ★ 审计 v30 FT-05（P0）：私有字体目录（本地导入 / 链接字体 / 下载缓存）
    //   改由装配根注入 app 可写的存储根，不再由 `font_loader` 自己猜路径
    //   （Android 上 HOME 为空、`/data/local/tmp` 不可写、当前目录是 `/`）。
    OgLFontLoader.instance.configureStorageRoot(_storageRoot);

    bridge = SurfaceBridge(
      settings: settings,
      domain: DomainBridge.of(context.bridges),
      net: base.net,
      cache: base.disk.cache,
      storageProbe: _probeStorage,
      storageRoot: _storageRoot,
      // 界面偏好（分组展开状态）走同一套 KV：与设置数据分开存，
      // 但共用"底座可替换"的唯一入口。
      uiPrefs: base.disk.kv,
      // 运行时门禁快照：经 DI 取 net/disk 两层 guard（组合根装配，展示层只调闭包）。
      runtimeGateSnapshotOf: () => <String, Object?>{
        'net': _gateSnapshot<NetGuard>(context),
        'disk': _gateSnapshot<DiskGuard>(context),
      },
      // 分页快照（进程级）同样按账号隔离：切号时经事件统一清理（审计 b3c #2）。
      onAccountSwitched: () => PagedController.clearCaches(),
    );
    context.bridges.register(ModuleLayer.surface.key, bridge);
    // ★ 2批A P1-2：启动时把持久化的下载并发推给管理器（否则重启后
    //   重试/继续会按 1 连接跑）。
    bridge.domain.downloads.preferredConnections =
        settings.settings.downloadConnections;
    // ★ 架构升级 v2：EventBus 首批订阅者（领域事件 → 展示层副作用）。
    //   账号切换后必须让只读缓存失效，否则新账号读到旧账号的缓存数据。
    OgLDomainBus.instance.on(OgLDomainEvents.accountSwitched, (DomainEvent _) {
      unawaited(bridge.domain.api.invalidateReadCache());
      // ★ 审计 b2b #14（v28.13）：切号只清读缓存、不清限流表 —— 账号 A
      //   额度耗尽后切到 B 仍会被「额度已耗尽」拦住。与清缓存按钮同口径。
      bridge.domain.client.resetRateLimitStateForAccountSwitch();
      // ★ 审计 b3c #2：切号清缓存收口到事件（仓库缓存 + 页面分页快照）。
      //   此前靠调用方自觉（登录页 / 个人页手工成对调用），游客模式切换、
      //   移除账号后自动换号等路径漏清 → 6 秒 TTL 内仍能命中上一账号的
      //   私有快照（「用 B 账号看到 A 账号的数据」）。
      unawaited(() async {
        try {
          await bridge.cache?.purge();
        } catch (error) {
          OgLAppLog.instance.add(
            '缓存',
            '切换账号后清空仓库缓存失败：$error',
            severity: OgLNoticeSeverity.warning,
          );
        }
        bridge.onAccountSwitched?.call();
      }());
    });
    // ★ 审计 b3c #1：`modTrustWarning` 此前**零订阅者** —— 第三方 Mod
    //   「放行但必须告警」的裁决在总线上发出后无声消失。现在必须可见（通知
    //   中心 + 应用日志）。
    OgLDomainBus.instance.on(OgLDomainEvents.modTrustWarning,
        (DomainEvent event) {
      final String modId = '${event.payload['modId'] ?? '-'}';
      final String reason = '${event.payload['reason'] ?? '-'}';
      // 文案复用既有分片键（不新增 i18n 键）：about_page.trustWarnings = 信任告警。
      final String title = OgLI18n.instance.t('about_page', 'trustWarnings');
      final String detail = '$modId · $reason';
      OgLNoticeCenter.instance.report(
        title: title,
        detail: detail,
        severity: OgLNoticeSeverity.warning,
      );
      OgLAppLog.instance.add(
        title,
        detail,
        severity: OgLNoticeSeverity.warning,
      );
    });
    // ★ 审计 b3c #1：`modStateChanged` 此前零订阅者 —— Mod 装/卸/启停后设置页
    //   slot 不刷新。这里只递增一个信号，`OgLModSlotSection` 监听它重读快照。
    OgLDomainBus.instance.on(OgLDomainEvents.modStateChanged, (DomainEvent _) {
      bridge.modSlotsRevision.value++;
    });
    // ★ audit16 #1：`modEntryEmitted` 此前只有发射方（`ModSandbox` 的 emit 指令）
    //   没有订阅者 —— 第三方 Mod 主动上报的事件会被静默丢弃。这里落一条 info
    //   诊断日志（含 modId 与事件名），保证「发了有人看得见」。
    OgLDomainBus.instance.on(OgLDomainEvents.modEntryEmitted,
        (DomainEvent event) {
      context.diagnostics.info(
        'MOD',
        'Mod 主动上报事件', // i18n-allow: 诊断日志正文
        code: 'OGL-SURFACE-003',
        data: <String, Object?>{
          'modId': event.payload['modId'],
          'event': event.payload['event'],
        },
      );
    });
    // ★ 审计 b3c #1：`cacheInvalidated` 此前零订阅者（只读缓存失效无人记录）。
    OgLDomainBus.instance.on(OgLDomainEvents.cacheInvalidated,
        (DomainEvent event) {
      context.diagnostics.info(
        'CACHE',
        '只读缓存已失效（读者下次访问将回源）', // i18n-allow: 诊断日志正文
        code: 'OGL-SURFACE-002',
        data: <String, Object?>{'scope': event.payload['scope']},
      );
    });
    // 设置里的下载并发变了 → 立即推给下载管理器（与 setDownloadConnections 同口径）。
    OgLDomainBus.instance.on(OgLDomainEvents.settingsChanged,
        (DomainEvent event) {
      final Object? keys = event.payload['changedKeys'];
      if (keys is List && keys.contains('downloadConnections')) {
        bridge.domain.downloads.preferredConnections =
            settings.settings.downloadConnections;
      }
    });
    // 下载完成 → 通知中心留一条「结果」记录（不只在下载管理页可见时才有反馈；
    // 用户明确要求「不要只记错误」）。文案取既有分片键，不新增 i18n 键。
    OgLDomainBus.instance.on(OgLDomainEvents.downloadStateChanged,
        (DomainEvent event) {
      if (event.payload['status'] != 'completed') {
        return;
      }
      final Object? taskId = event.payload['taskId'];
      if (taskId == null) {
        return;
      }
      OgLAppLog.instance.result(
        OgLI18n.instance.t('download_manager_page', 'title'),
        OgLI18n.instance.t('download_manager_page', 'statusCompleted'),
        '$taskId',
      );
    });
    // 网络自检未通过（ok == false）→ 留一条警告日志（含失败主机），
    // 免得用户只有主动跑自检时才知道链路不通。文案复用 settings 分片既有键。
    OgLDomainBus.instance.on(OgLDomainEvents.netHealthChanged,
        (DomainEvent event) {
      if (event.payload['ok'] != false) {
        return;
      }
      final Object? host = event.payload['host'];
      OgLAppLog.instance.add(
        OgLI18n.instance.t('settings', 'netDiagTitle'),
        OgLI18n.instance.t(
          'settings',
          'netDiagFailed',
          // 这里只填主机名（普通字符串，不是异常原文）；缺省用 `-` 占位。
          args: <String, String>{'error': '${host ?? '-'}'},
        ),
        severity: OgLNoticeSeverity.warning,
      );
    });

    context.diagnostics.info(
      'SURFACE',
      '展示层地基就绪',
      code: 'OGL-SURFACE-001',
      data: <String, Object?>{
        'framework': 'material3',
        'settingsLoaded': settings.isLoaded,
        'settingsError': settings.lastError != null,
      },
    );
  }

  /// 运行时门禁快照的通用取法：由装配上下文的 DI 解析 guard，未注册返回空。
  ///
  /// 只用于注入给展示层的闭包；展示层本身不 import base/net|disk 的 guard 实现。
  Map<String, Object?> _gateSnapshot<T extends Object>(KernelContext context) {
    try {
      final T guard = context.di.resolve<T>();
      if (guard is NetGuard) {
        return guard.snapshot();
      }
      if (guard is DiskGuard) {
        return guard.snapshot();
      }
    } on KernelDiError {
      // 模块未注册（安全模式隔离）——无快照，不是错误。
    }
    return const <String, Object>{};
  }

  @override
  Future<void> onStart() async {
    // 展示层没有后台任务：它的"启动"就是设置加载完成（上一步已完成）。
  }
}

/// 存储探针：**按三档方案裁决**「用户拿不拿得到文件」。
///
/// 三个关键点（此前踩过的坑）：
/// 1. **先让根目录缓存失效**：权限可能在本次会话里刚变（用户去系统设置授权后
///    返回），缓存不清就会一直卡在旧位置——"就算给了所有文件权限，也还是
///    优先用内部存储"。
/// 2. **判的是"用户可见"，不是"能不能写"**：应用私有目录（内部存储 /
///    `Android/data`）一定写得动，但它们**用户看不到**。
/// 3. **①②算过、③不过**：公共目录 ✅ / SAF 文件夹 ✅ / 应用内部 ⚠️
///    （如实报告"不过"，但**不阻断**——功能照常）。
///
/// ## 平台差异在哪
/// 实现细节按平台收敛在底座（`base/disk/app_dirs_fs_io.dart`），
/// 展示层里**一个 `dart:io` 都不需要**。
/// 落盘根（`OgLStorage.plan().root`）；探不到时抛异常，由调用方如实报错。
Future<String> _storageRoot() async {
  try {
    return (await OgLStorage.plan()).root;
  } catch (error) {
    throw StateError('存储根目录不可用：$error');
  }
}

Future<bool> _probeStorage() async {
  OgLAppDirs.invalidate();
  // 日志目录候选链同样要重探（否则探测失败一次后被永久缓存成空列表）。
  ogLInvalidateLogDirectoryCandidates();
  try {
    final OgLStoragePlan plan = await OgLStorage.plan();
    if (!plan.userVisible) {
      return false;
    }
    // SAF 档：真正可见的是用户**自己授权**的那个文件夹（`plan.root` 只是
    // 应用内的回退路径），其可写性由系统授权保证 → 用该档位本身作答。
    if (plan.mode == OgLStorageMode.safDir) {
      return true;
    }
    // 其余档位：对**用户可见的公共目录**做一次真实写入探针
    // （底座实现：建目录 → 写入 → 删除）。
    return await OgLAppDirs.publicWritable();
  } catch (_) {
    return false;
  }
}
