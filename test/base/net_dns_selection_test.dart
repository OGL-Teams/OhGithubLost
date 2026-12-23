/// L1 底座级 · DNS 策略切换回归（第 9 批 · 9B）。
///
/// 锁定线上反馈「DNS 解析 bug」：
/// - 关闭「自定义 DNS」后 settings.dnsServerId 仍可能是 `'custom'`，
///   此前 `applySelection` 因选不出服务器而提前 return false，
///   策略永远停在 custom（系统模式被 custom serverId 卡住）。
/// - 系统模式下残留的 `customServer` 不得被套用。
/// - 非法内置 id / 空自定义地址必须拒绝（返回 false）且不改动原策略。
/// - 真正的策略变更必须作废旧解析缓存。
///
/// **全部离线**：解析器为注入的假实现，不发任何网络字节。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/base/net/net_dns.dart';
import 'package:ohgithublost/kernel/diagnostics.dart';

class _CountingResolver implements DnsResolver {
  _CountingResolver(this.id);

  @override
  final String id;
  final List<String> addresses = const <String>['9.9.9.9'];
  int calls = 0;

  @override
  Future<List<String>> resolve(String host) async {
    calls++;
    return addresses;
  }
}

void main() {
  group('DnsService.applySelection · 系统模式', () {
    test('系统模式下 serverId 仍为 custom：返回 true、进入系统模式、不被卡住', () {
      final DnsService service = DnsService(
        policy: DnsPolicy(
          mode: NetDnsMode.custom,
          servers: <DnsServer>[
            const DnsServer(id: 'custom', label: '自定义', ip: '223.5.5.5'),
          ],
        ),
      );

      final bool ok = service.applySelection(
        custom: false,
        serverId: 'custom',
        preferDoh: true,
      );

      expect(ok, isTrue, reason: '系统模式不依赖 serverId 合法性');
      expect(service.policy.mode, NetDnsMode.system,
          reason: '关闭自定义 DNS 后策略必须真正落到 system，不能停在 custom');
      expect(
          service.policy.servers.map((DnsServer s) => s.id), <String>['custom'],
          reason: '系统模式保留原服务器列表，切回自定义时仍是已配置状态');
    });

    test('系统模式 + 残留 customServer：不套用自定义 IP，列表保持不变', () {
      final DnsService service = DnsService(
        policy: DnsPolicy(
          mode: NetDnsMode.custom,
          preferDoh: false,
          servers: <DnsServer>[
            const DnsServer(id: 'custom', label: '自定义', ip: '223.5.5.5'),
          ],
        ),
      );

      final bool ok = service.applySelection(
        custom: false,
        serverId: 'custom',
        preferDoh: true,
        customServer: const DnsServer(
          id: 'custom',
          label: '自定义',
          ip: '1.1.1.1',
        ),
      );

      expect(ok, isTrue);
      expect(service.policy.mode, NetDnsMode.system);
      expect(service.policy.preferDoh, isTrue);
      expect(service.policy.servers.single.ip, '223.5.5.5',
          reason: '系统模式不得把残留的 customServer 写进服务器列表');
    });

    test('系统模式 → 切回自定义：能正常应用 customServer', () {
      final DnsService service = DnsService(policy: DnsPolicy());

      expect(
        service.applySelection(
          custom: false,
          serverId: 'custom',
          preferDoh: false,
        ),
        isTrue,
      );
      expect(service.policy.mode, NetDnsMode.system);

      const DnsServer mine =
          DnsServer(id: 'custom', label: '自定义', ip: '10.0.0.53');
      final bool ok = service.applySelection(
        custom: true,
        serverId: 'custom',
        preferDoh: false,
        customServer: mine,
      );

      expect(ok, isTrue);
      expect(service.policy.mode, NetDnsMode.custom);
      expect(service.policy.servers.map((DnsServer s) => s.id),
          <String>['custom']);
      expect(service.policy.servers.single.ip, '10.0.0.53');
    });
  });

  group('DnsService.applySelection · 拒绝与缓存', () {
    test('自定义模式但 customServer 为空：返回 false，原策略不被清空', () {
      final KernelDiagnostics diagnostics = KernelDiagnostics();
      final DnsService service = DnsService(
        policy: DnsPolicy(
          mode: NetDnsMode.system,
          servers: <DnsServer>[
            const DnsServer(id: 'alidns', label: '阿里', ip: '223.5.5.5'),
          ],
        ),
        diagnostics: diagnostics,
      );

      final bool ok = service.applySelection(
        custom: true,
        serverId: 'custom',
        preferDoh: true,
      );

      expect(ok, isFalse);
      expect(service.policy.mode, NetDnsMode.system, reason: '被拒绝不得改策略');
      expect(service.policy.servers.single.id, 'alidns');
    });

    test('自定义模式 + 无效内置 id：返回 false，不套用旧服务器', () {
      final DnsService service = DnsService(
        policy: DnsPolicy(
          mode: NetDnsMode.custom,
          servers: <DnsServer>[
            const DnsServer(id: 'alidns', label: '阿里', ip: '223.5.5.5'),
          ],
        ),
      );

      expect(
        service.applySelection(
          custom: true,
          serverId: 'not-a-real-provider',
          preferDoh: true,
        ),
        isFalse,
      );
      expect(service.policy.servers.single.id, 'alidns');
    });

    test('切换模式会作废旧解析缓存，并以新策略重新解析', () async {
      final _CountingResolver resolver = _CountingResolver('system');
      final List<_CountingResolver> made = <_CountingResolver>[];
      final DnsService service = DnsService(
        policy: DnsPolicy(mode: NetDnsMode.custom, raceServers: false),
        resolverFactory: (DnsServer server) {
          final _CountingResolver r = _CountingResolver(server.id);
          made.add(r);
          return r;
        },
        systemResolver: resolver,
      );

      await service.resolve('a.com');
      await service.resolve('a.com');
      // 自定义模式：命中缓存 → 工厂解析器只被调用一次（默认竞速关闭，单服务器）。
      expect(made.fold<int>(0, (int a, _CountingResolver r) => a + r.calls), 1,
          reason: '同策略下第二次应命中缓存');

      expect(
        service.applySelection(
          custom: false,
          serverId: 'custom',
          preferDoh: true,
        ),
        isTrue,
      );
      expect(service.policy.mode, NetDnsMode.system);

      await service.resolve('a.com');
      expect(resolver.calls, 1, reason: '切换到系统解析：作废旧缓存后走系统解析器');
    });
  });
}
