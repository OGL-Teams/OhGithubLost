/// L1 底座级 · 网络连接：门面与模块装配。
///
/// [NetBridge] 是**本层对外唯一出口**：上层只认识它，不认识 HttpClient、
/// 不认识重试策略、更不认识镜像通道实现。
library;

import '../../kernel/contract/event_bus.dart';
import '../../kernel/contract/module.dart';
import 'net_dns.dart';
import 'net_retry.dart';
import 'net_transport.dart';
import 'net_types.dart';
import 'transport/io_net_transport.dart';
import 'transport/net_guard.dart';
import 'transport/net_mirror.dart';
import 'transport/net_self_test.dart';

/// 网络连接门面。
class NetBridge implements NetTransport {
  /// 创建门面。
  NetBridge({
    required this.transport,
    required this.observer,
    this.dns,
    NetGuard? guard,
  }) : _guard = guard;

  /// 韧性传输（重试 + 镜像 + 观测）。
  final NetTransport transport;

  /// 观测器。
  final NetObserver observer;

  /// DNS 策略服务（`null` 表示只用系统解析）。
  final DnsService? dns;

  final NetGuard? _guard;

  /// 网络运行时门禁采集器（高层经层桥读取门禁状态）。
  ///
  /// `null` 表示本门面未装配门禁（例如外部单独构造的桥）。
  NetGuard? get guard => _guard;

  /// 当前门禁状态快照（高层只读消费）。
  Map<String, Object?> get guardSnapshot =>
      _guard?.snapshot() ?? <String, Object?>{'attached': false};

  /// 当前 DNS 策略摘要（UI 必须向用户展示，不得让用户猜）。
  String get dnsSummary {
    final service = dns;
    if (service == null) {
      return '系统解析';
    }
    final policy = service.policy;
    // Web：浏览器不给裸 socket，自定义 DNS / DoH **不可能生效**。
    // 这里如实告诉用户，而不是展示一个切过去也毫无作用的开关。
    if (!service.supportsCustomDns) {
      return '系统解析（Web 浏览器不允许自定义 DNS）';
    }
    if (policy.mode == NetDnsMode.system) {
      return '系统解析';
    }
    // ★ F-04：配置策略 ≠ 实际走的那条。两级回退（DoH→明文、
    //   自定义→系统）此前只写内部日志，界面仍显示"DoH 优先"，
    //   构成静默降级。这里把**最近一次实际解析通道**一并呈现。
    final String configured = '${policy.servers.length} 家 DNS · '
        '${policy.preferDoh ? 'DoH 优先' : '明文'} · '
        '${policy.raceServers ? '并发竞速' : '顺序尝试'}';
    final String? actual = service.lastResolvedVia;
    if (actual == null || actual.isEmpty) {
      return '$configured · 尚未解析';
    }
    final String via = actual.startsWith('doh')
        ? 'DoH'
        : actual.startsWith('udp')
            ? '明文 UDP'
            : actual.startsWith('system')
                ? '系统解析'
                : actual;
    // ★ 批2A #1：`lastResolvedVia` 存的是**服务商 id**（alidns / cloudflare /
    //   custom / system(fallback)），此前拿它和 'DoH'/'明文 UDP' 比 → 自定义
    //   模式只要解析成功就恒显示「⚠ 已回退」，真实用的是用户选的服务商。
    //   现在：实际服务商属于当前策略的服务器 id（且不是回退标记）⇒ 未回退；
    //   只有值不是策略内服务器（或 `system*`）时才提示回退。
    final bool fallback = actual.startsWith('system') ||
        !policy.servers.any((DnsServer server) => server.id == actual);
    return fallback ? '$configured · ⚠ 已回退到：$via' : '$configured · 实际：$via';
  }

  /// 设置页：内置 DNS 服务器（id → 展示名）。
  Map<String, String> get dnsServerChoices => <String, String>{
        for (final server in builtinDnsServers)
          server.id: '${server.label} · ${server.ip}',
      };

  /// 设置页：应用 DNS 选择（策略对象为可变设计——即时生效）。
  ///
  /// ★ 真正的写入点是 [DnsService.applySelection]（它会**作废旧解析缓存**）。
  ///   早先这里直接改字段，缓存里的旧答案会照旧返回最多 TTL（5 分钟）——
  ///   用户看到的就是"设置改了却没生效"。
  bool applyDnsSelection({
    required bool custom,
    required String serverId,
    required bool preferDoh,
    String customIp = '',
    String customDohUrl = '',
  }) {
    final service = dns;
    if (service == null) {
      return false;
    }
    // ★ 自定义 DNS：用户在设置里填了 IP 就构造一个临时 DnsServer 传下去。
    //   DoH 端点必须是 `https://`（明文 HTTP 的 DoH 等于不设防），
    //   不合法就只走明文 UDP（`ogLIsUsableDohEndpoint` 做同一套判定）。
    // ★ F-13：自定义 IP 必须先规格化并拒绝私网/回环/元数据地址；
    //   不合法就不要构造 customServer（applySelection 会拒绝并留痕）。
    final String ip = customIp.trim();
    final String? normalizedIp = ip.isEmpty ? null : ogLNormalizeDnsAddress(ip);
    final DnsServer? customServer = normalizedIp == null
        ? null
        : DnsServer(
            id: 'custom',
            label: '自定义',
            ip: normalizedIp,
            dohUrl: ogLIsUsableDohEndpoint(customDohUrl)
                ? customDohUrl.trim()
                : null,
          );
    // ★ F-07：applySelection 返回 false = 策略未生效（自定义地址为空/非法、
    //   或服务商 id 无效）。它内部已写 OGL-DNS-409 诊断。
    // ★ 6 P2-8：结果透传给上层（此前丢弃，界面只能显示"已保存"）。
    return service.applySelection(
      custom: custom,
      serverId: serverId,
      preferDoh: preferDoh,
      customServer: customServer,
    );
  }

  /// 发送请求。
  @override
  Future<NetResponse> send(NetRequest request) => transport.send(request);

  /// 便捷 GET（返回响应体文本；非 2xx 由调用方自行处理）。
  Future<NetResponse> get(
    String url, {
    Map<String, String> headers = const <String, String>{},
    String? label,
  }) =>
      send(NetRequest(
        method: NetMethod.get,
        url: url,
        headers: headers,
        label: label,
      ));

  /// 当前网络统计。
  NetStats get stats => observer.snapshot();

  /// 结构化网络诊断快照（设置页「网络体检」卡片用）。
  ///
  /// 只读、无副作用：DNS 策略 + 最近解析通道 + 缓存条目数 + 传输统计。
  /// 返回的键保持稳定（英文蛇形），由展示层做本地化与排版。
  Map<String, Object?> networkDiagnostics() {
    final DnsService? service = dns;
    final DnsPolicy? policy = service?.policy;
    final NetStats s = observer.snapshot();
    return <String, Object?>{
      'dnsAttached': service != null,
      'dnsMode': policy?.mode.name ?? NetDnsMode.system.name,
      'dnsServers': policy?.servers.length ?? 0,
      'preferDoh': policy?.preferDoh ?? false,
      'race': policy?.raceServers ?? false,
      'lastVia': service?.lastResolvedVia,
      'cacheEntries': service?.cache.size ?? 0,
      'requests': s.requests,
      'failures': s.failures,
      'retries': s.retries,
      'mirrorSwitches': s.mirrorSwitches,
      'guardDegraded': (_guard?.snapshot()['degraded'] as bool?) ?? false,
      'avgLatencyMs':
          s.requests == 0 ? 0 : s.averageLatency.inMicroseconds / 1000.0,
    };
  }

  /// 清空 DNS 解析缓存（并作废在途解析）。
  void clearDnsCache() => dns?.clearCache();

  /// 运行一次网络自检（DNS → TCP → TLS → HTTPS 全链路），返回可读报告。
  Future<String> runSelfTest({String host = 'api.github.com'}) async {
    // ★ 审计 b4a #12：设置页「网络体检」此前直接调 `NetSelfTest.run`，
    //   绕过了传输层使用的单飞合并 + 30s TTL 缓存（`cachedOrRun`）——
    //   重复点击 / 多入口同时触发会各跑一份完整链路。
    final String report = await NetSelfTest.cachedOrRun(host);
    // ★ 架构升级 v2：网络自检结果作为领域事件发布（订阅者无需轮询诊断）。
    OgLDomainBus.emit(OgLDomainEvents.netHealthChanged, <String, Object?>{
      'host': host,
      'ok': report.contains(': OK '),
    });
    return report;
  }

  @override
  String toString() => 'NetBridge(${observer.snapshot()})';
}

/// 网络连接模块（`base.net`）。
///
/// 依赖：无（底座最底层）。
/// 提供：`net.transport`。
class NetModule extends OgLModule {
  /// 创建模块。
  ///
  /// [dns] 为 `null` 时会自动建一个**默认策略**的 [DnsService]
  /// （模式 = `system`，内置五家 DNS 已就绪，等用户在设置里选择）。
  /// 这样"内置 DNS"始终可用，而**默认行为与不加 DNS 完全一致**。
  ///
  /// ## 为什么默认就把 DoH 的 HTTP 能力装上
  /// 底座本体不 `import 'dart:io'`（它要能在任何平台编译），DoH 所需的
  /// HTTP 能力必须由装配层注入。此前没人注入 —— 于是设置里的
  /// 「DoH 优先」开着也**永远不会真的走 DoH**（默认工厂写死明文 UDP，
  /// `IoDnsHttpClient` 全项目没有任何使用点）。这里把它接上：
  /// 用户选的自定义 DNS + DoH 优先，才是它字面上的意思。
  NetModule({
    NetTransport? transport,
    NetObserver? observer,
    RetryPolicy policy = const RetryPolicy(),
    MirrorSelector? mirrors,
    NetTransport Function()? transportFactory,
    DnsService? dns,
  })  : _observer = observer ?? NetObserver(),
        _dns = dns ?? DnsService(dohClient: IoDnsHttpClient()),
        _explicit = transport {
    _policy = policy;
    _mirrors = mirrors ?? MirrorSelector();
    _factory = transportFactory;
  }

  final NetObserver _observer;
  final DnsService _dns;
  final NetTransport? _explicit;
  late final RetryPolicy _policy;
  late final MirrorSelector _mirrors;
  late final NetTransport Function()? _factory;

  /// 门面实例（[onRegister] 后可用）。
  late final NetBridge bridge;

  @override
  ModuleDescriptor get descriptor => const ModuleDescriptor(
        id: 'base.net',
        layer: ModuleLayer.base,
        version: '0.1.0',
        provides: <String>['net.transport', 'net.dns'],
        description: '底座·网络连接（传输 / 重试 / 观测 / DNS 策略）',
      );

  @override
  Future<void> onRegister(KernelContext context) async {
    _dns.attachDiagnostics(context.diagnostics);

    // 网络运行时门禁采集器：只采集，不决策。
    // 数据源是本层已有的 NetObserver 记账 + DnsService 降级状态，
    // 命中门禁时写 diagnostics（由通知中心 / 日志呈现）。
    final NetGuard guard = NetGuard();
    guard.attach(context.diagnostics, _observer, dns: _dns);

    final inner = _explicit ??
        _factory?.call() ??
        // 传输实现：dart:io 的 HttpClient（`io_net_transport.dart`）。
        createPlatformNetTransport(
          _dns,
          connectTimeout: const Duration(seconds: 15),
        );
    final transport = inner is ResilientTransport
        ? inner
        : ResilientTransport(
            inner: inner,
            policy: _policy,
            mirrors: _mirrors,
            observer: _observer,
          );

    bridge = NetBridge(
      transport: transport,
      observer: _observer,
      dns: _dns,
      guard: guard,
    );

    context.di.register<NetBridge>(bridge);
    context.di.register<DnsService>(_dns);
    context.di.register<NetGuard>(guard);
    // 把 DNS 自检挂到内核自检表：启动报告里就能看到"当前用的是哪家 DNS"。
    context.probes?.register(_dns.probe());
    context.diagnostics.info(
      'NET',
      '网络连接就绪',
      code: 'OGL-NET-001',
      data: <String, Object?>{
        'policy': _policy.toString(),
        'mirrors': _mirrors.channels.length,
        'dns': bridge.dnsSummary,
        'guard': guard.snapshot(),
        'syslog': 'DNS 策略可随时切换，不重建传输层',
      },
    );
  }
}
