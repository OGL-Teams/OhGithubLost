/// L2 领域级 · Mod 扩展宿主模块（`ModLayerModule`）。
///
/// ## 与分层枚举的偏差说明
/// 规划文档（`docs/plans/PERMISSION_GATEWAY_SPEC.md` §2.1 / §6.2）把 Mod 宿主定在
/// **L2.5 扩展宿主层**、模块 id 拟为 `mod.host` / `ModuleLayer.mod`。当前
/// `lib/kernel/contract/module.dart` 的 [ModuleLayer] 只有
/// `kernel / base / domain / surface`，而 `ModuleDescriptor.isWellFormed` 强制
/// `id` 必须以 `<layer.key>.` 开头——因此改用已有的 **surface 层**（该枚举注释即
/// 写明「L3 消费级（界面 / Mod / 主题包）」），模块 id 随之取 `surface.mod`。
/// 等内核引入独立的 `mod` 层后，这里只需改 layer 与 id 两行，其余接口不变。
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
        id: 'surface.mod',
        layer: ModuleLayer.surface,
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
    final ModHost host = ModHost(gateway: gateway, clock: _clock);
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
