/// L3 展示级 · **网络设置门面**（`SurfaceBridge` 的子门面之一）。
///
/// 管「DNS 选择 + 加速通道 + 下载地址解析」这一组设置/解析能力：把它们从
/// `SurfaceBridge` 里拆出来，桥保留同名方法转发（零破坏）。
library;

import '../controller/feedback/download_proxy.dart';
import '../controller/guard/accel.dart';
import '../settings.dart';

/// 网络设置子门面。
///
/// 子门面不得 import base（分层门禁）：`NetBridge` 经**函数**注入——
/// `applyDnsTo(…模式参数…)`、`dnsChoicesOf()`、`dnsSummaryOf()` 由装配根
/// `SurfaceBridge` 提供闭包（它有权 import base/net）。
class NetSettingsFacade {
  /// 创建。
  const NetSettingsFacade({
    required this.settings,
    required this.applyDnsTo,
    required this.dnsChoicesOf,
    required this.dnsSummaryOf,
    required this.normalizeDnsIpOf,
    required this.isUsableDohOf,
    required this.networkDiagnosticsOf,
    required this.clearDnsCacheOf,
    required this.networkSelfTestOf,
  });

  /// 结构化网络诊断快照（装配根注入 base 门面读数）。
  final Map<String, Object?> Function() networkDiagnosticsOf;

  /// 清空 DNS 缓存（装配根注入 base 门面操作）。
  final void Function() clearDnsCacheOf;

  /// 运行网络自检（装配根注入 base 门面实现）。
  final Future<String> Function() networkSelfTestOf;

  /// 结构化网络诊断快照。
  Map<String, Object?> get networkDiagnostics => networkDiagnosticsOf();

  /// 清空 DNS 缓存。
  void clearDnsCache() => clearDnsCacheOf();

  /// 运行网络自检，返回可读报告。
  Future<String> runNetworkSelfTest() => networkSelfTestOf();

  /// 校验并归一化自定义 DNS IP（非法返回 null；装配根注入 base 实现）。
  final String? Function(String raw) normalizeDnsIpOf;

  /// 是否为可用的 DoH 端点（仅 https；装配根注入 base 实现）。
  final bool Function(String? url) isUsableDohOf;

  /// 归一化自定义 DNS IP；非法返回 null。
  String? normalizeDnsIp(String raw) => normalizeDnsIpOf(raw);

  /// DoH 端点是否可用（仅 https）。
  bool isUsableDohEndpoint(String? url) => isUsableDohOf(url);

  /// 设置控制器。
  final OgLSettingsController settings;

  /// 把 DNS 选择应用到网络底座（装配根注入）。
  final bool Function({
    required bool custom,
    required String serverId,
    required bool preferDoh,
    required String customIp,
    required String customDohUrl,
  }) applyDnsTo;

  /// DNS 可选服务器（id → 展示名）。
  final Map<String, String> Function() dnsChoicesOf;

  /// DNS 策略摘要。
  final String Function() dnsSummaryOf;

  /// DNS 可选服务器（id → 展示名）。
  Map<String, String> get dnsServerChoices => dnsChoicesOf();

  /// DNS 策略摘要（UI 必须向用户展示）。
  String get dnsSummary => dnsSummaryOf();

  /// 把当前设置里的 DNS 选择应用到网络底座（即时生效）。
  /// 返回是否真正生效（★ 6 P2-8：false = 底座拒绝，见 OGL-DNS-409）。
  bool applyDns() {
    final OgLSettings current = settings.settings;
    return applyDnsTo(
      custom: current.dnsMode == 'custom',
      serverId: current.dnsServerId,
      preferDoh: current.dnsPreferDoh,
      customIp: current.dnsCustomIp,
      customDohUrl: current.dnsCustomDohUrl,
    );
  }

  /// 改 DNS 模式并即刻应用。
  Future<bool> setDnsMode(String mode) async {
    await settings.setDnsMode(mode);
    return applyDns();
  }

  /// 换 DNS 服务器并即刻应用。
  Future<bool> setDnsServer(String serverId) async {
    await settings.setDnsServer(serverId);
    return applyDns();
  }

  /// 切换 DoH 优先并即刻应用。
  Future<bool> setDnsPreferDoh(bool enabled) async {
    await settings.setDnsPreferDoh(enabled);
    return applyDns();
  }

  /// 设置自定义 DNS 服务器 IP 并即刻应用（空串 = 取消自定义）。
  Future<bool> setDnsCustomIp(String ip) async {
    await settings.setDnsCustomIp(ip);
    return applyDns();
  }

  /// 设置自定义 DoH 端点并即刻应用（空串 = 只用明文 UDP）。
  Future<bool> setDnsCustomDohUrl(String url) async {
    await settings.setDnsCustomDohUrl(url);
    return applyDns();
  }

  /// Release 附件是否走加速通道（总开关）。
  Future<void> setReleaseProxyEnabled(bool enabled) =>
      settings.setReleaseProxyEnabled(enabled);

  /// 选择生效的加速通道。
  Future<void> setReleaseProxySelected(String channelId) =>
      settings.setReleaseProxySelected(channelId);

  /// 开关某个加速适用范围。
  Future<void> setAccelScope(OgLAccelScope scope, bool enabled) =>
      settings.setAccelScope(scope, enabled);

  /// 设置「私有仓库是否允许走加速」。
  Future<void> setAccelPrivateRepoAccepted(bool on) =>
      settings.setAccelPrivateRepoAccepted(on);

  /// 新增 / 更新一个自定义加速通道。
  Future<void> upsertAccelChannel(OgLAccelChannel channel) =>
      settings.upsertAccelChannel(channel);

  /// 删除一个自定义加速通道（内置通道不可删）。
  Future<void> removeAccelChannel(String channelId) =>
      settings.removeAccelChannel(channelId);

  /// 记录「已同意当前版本协议」。
  Future<void> acceptAccelConsent() => settings.acceptAccelConsent();

  /// 仓库文件是否会走加速（供界面如实说明当前取法）。
  bool repoFileAccelerated({
    required bool repoPrivate,
    int? size,
    OgLAccelScope scope = OgLAccelScope.repoFile,
  }) {
    final OgLSettings current = settings.settings;
    final bool privateOk = !repoPrivate || current.accelPrivateRepoAccepted;
    return current.accelPrefixesFor(scope).isNotEmpty &&
        privateOk &&
        (size == null || size > kOgLAccelMinBytes);
  }
}
