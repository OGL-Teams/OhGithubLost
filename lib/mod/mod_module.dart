/// L2 领域级 · Mod 扩展宿主模块（`ModLayerModule`）。
///
/// ## 分层归属（v28.3 起）
/// 规划文档（`archive/plans/PERMISSION_GATEWAY_SPEC.md` §2.1 / §6.2）把 Mod 宿主定在
/// **L2.5 扩展宿主层**。v28.3 起 `lib/kernel/contract/module.dart` 的 [ModuleLayer]
/// 已新增 `mod` 一档（位于 `domain` 与 `surface` 之间），本模块随之以
/// `ModuleLayer.mod` 与 `mod.host` 正式落地，不再借用 `surface` 层。
/// 历史说明：`ModuleLayer.mod` 引入之前，本模块曾临时声明为 `surface.mod` /
/// `ModuleLayer.surface`；现在只需保持 layer 与 id 两行，其余接口不变。
///
/// 本模块只做装配：创建 [ModHost] 与 [ModPermGateway] 并注册进 `KernelDi`；
/// **不注册层桥**（规范 §6.3：网关不是层桥，只被宿主持有），不改动其它装配顺序。
library;

import '../kernel/contract/module.dart';
import '../platform/platform_capability_registry.dart';
import 'mod_host.dart';
import 'mod_permission.dart';

/// Mod 扩展宿主模块（内核装配入口）。
class ModLayerModule extends OgLModule {
  /// 创建模块；[gateway] / [clock] 供测试注入。
  ModLayerModule({ModPermGateway? gateway, DateTime Function()? clock})
      : _gateway = gateway,
        _clock = clock;

  final ModPermGateway? _gateway;
  final DateTime Function()? _clock;
  ModHost? _host;

  /// 装配出的 Mod 宿主（`onRegister` 之后可用）。
  ModHost get host {
    final ModHost? current = _host;
    if (current == null) {
      throw StateError('ModLayerModule 尚未完成 onRegister');
    }
    return current;
  }

  /// 装配出的权限网关。
  ModPermGateway get gateway => host.gateway;

  @override
  ModuleDescriptor get descriptor => const ModuleDescriptor(
        id: 'mod.host',
        layer: ModuleLayer.mod,
        version: '0.1.0',
        requires: <String>['domain.layer'],
        provides: <String>['mod.host'],
        description: 'Mod 扩展宿主（L2.5）：清单登记 / 启停 / 能力权限网关（默认拒绝 + 写前审计）',
      );

  @override
  Future<void> onRegister(KernelContext context) async {
    final ModPermGateway gateway = _gateway ??
        ModPermGateway(
          platformAvailable: PlatformCapabilityRegistry.instance.isAvailable,
        );
    // ★ 审计 b1a #1：把内核的扩展信任裁决接进宿主（此前 evaluateExtension
    //   全仓零消费）。契约层只给两个布尔的最小投影，mod 层不 import boot 类型。
    final ({bool allowLoad, bool mustWarnBus}) Function()? verdict =
        context.extensionVerdict;
    final ModHost host = ModHost(
      gateway: gateway,
      clock: _clock,
      extensionVerdict: verdict == null
          ? null
          : () {
              final ({bool allowLoad, bool mustWarnBus}) v = verdict();
              return TrustVerdict(
                allowLoad: v.allowLoad,
                mustWarnBus: v.mustWarnBus,
              );
            },
    );
    _host = host;
    context.di.register<ModPermGateway>(gateway);
    context.di.register<ModHost>(host);
    context.diagnostics.info(
      'MOD',
      'Mod 宿主就绪',
      code: 'OGL-MOD-001',
      data: <String, Object?>{
        'module': descriptor.id,
        'capabilities': ModCapability.all.length,
        'default': 'deny',
        'writeAheadAudit': true,
      },
    );
  }

  @override
  Future<void> onStop() async {
    // 停用只停止模块生命周期；宿主与网关由装配根持有，不在此销毁，
    // 以便内核重新引导时仍可复用同一实例（避免监听者被静默切断）。
  }
}
