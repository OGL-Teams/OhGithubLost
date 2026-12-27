/// 内核级测试套件：作用域 DI + 模块热挂载 / 卸载（v28.13 批 3-A）。
///
/// 覆盖：
/// 1. `DiScope` 作用域注册不受全局封存限制，但全局 `register` 仍被拒；
/// 2. 作用域键与全局键互相隔离（`resolve` 看不到作用域实例）；
/// 3. `releaseScope` 只释放自己作用域，清理回调逆序执行、异常汇总不吞；
/// 4. `OgLKernel.mount` / `unmount`：成功、重复拒绝、已装配 id 拒绝、
///    卸载释放作用域、卸载后再挂（热插拔）、未挂载 id 安全空操作、
///    启动失败回滚、依赖保护；
/// 5. `boot()` 后（DI 已封存）仍可 mount；`shutdown()` 清空 `_bootResult`
///    并复位容器 / 总线 / 桥 / 自检 / 生命周期（审计 b1a P1：可重新 boot）。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/kernel/boot/boot_fs.dart';
import 'package:ohgithublost/kernel/boot/boot_loader.dart';
import 'package:ohgithublost/kernel/boot/integrity_verifier.dart';
import 'package:ohgithublost/kernel/boot/trust_warnings.dart';
import 'package:ohgithublost/kernel/contract/module.dart';
import 'package:ohgithublost/kernel/di.dart';
import 'package:ohgithublost/kernel/diagnostics.dart';
import 'package:ohgithublost/kernel/kernel.dart';

// ─────────────────────────────────────────────────────────────────────────────
// 测试夹具
// ─────────────────────────────────────────────────────────────────────────────

class _FakeBridge {}

/// 最小内核测试台：开发旁路（空文件系统 → 清单缺失放行并告警），
/// 不需要签名夹具，专门喂 mount / unmount / shutdown 语义测试。
OgLKernel _newKernel({KernelDiagnostics? diagnostics}) {
  final KernelDiagnostics diag = diagnostics ?? KernelDiagnostics();
  final InMemoryBootFileSystem fs = InMemoryBootFileSystem();
  final BootLoader loader = BootLoader(
    fileSystem: fs,
    verifier: BootIntegrityVerifier(
      fileSystem: fs,
      releasePublicKey: List<int>.filled(32, 0),
    ),
    diagnostics: diag,
    warnings: TrustWarningCollector(),
    developmentBypass: true,
  );
  return OgLKernel(
    diagnostics: diag,
    bootLoader: loader,
    appVersion: '0.1.0',
  );
}

/// `boot()` 装配用的假模块（走全局 `register` / 桥注册）。
class _BootModule extends OgLModule {
  _BootModule({required this.id, required this.layer});

  final String id;
  final ModuleLayer layer;
  final List<String> trace = <String>[];

  @override
  ModuleDescriptor get descriptor => ModuleDescriptor(
        id: id,
        layer: layer,
        version: '1.0.0',
        description: '启动装配假模块 $id',
      );

  @override
  Future<void> onRegister(KernelContext context) async {
    trace.add('register');
    if (id == 'base.net') {
      context.di.register<String>('net-engine');
      context.bridges.register('base', _FakeBridge());
    }
  }

  @override
  Future<void> onStart() async {
    trace.add('start');
  }

  @override
  Future<void> onStop() async {
    trace.add('stop');
  }
}

/// 热挂载假模块：默认在自己的模块作用域注册服务 + 登记清理回调。
class _HotModule extends OgLModule {
  _HotModule({
    required this.id,
    this.layer = ModuleLayer.mod,
    this.requires = const <String>[],
    this.registerGlobally = false,
    this.failOnStart = false,
    this.throwOnStop = false,
  });

  final String id;
  final ModuleLayer layer;
  final List<String> requires;

  /// 是否改走全局 `di.register`（用于验证封存后全局注册仍被拒）。
  final bool registerGlobally;

  /// 启动阶段注入异常。
  final bool failOnStart;

  /// 停止阶段注入异常。
  final bool throwOnStop;

  final List<String> trace = <String>[];
  String? scopeId;
  int cleanupCount = 0;

  @override
  ModuleDescriptor get descriptor => ModuleDescriptor(
        id: id,
        layer: layer,
        version: '2.0.0',
        requires: requires,
        description: '热挂载假模块 $id',
      );

  @override
  Future<void> onRegister(KernelContext context) async {
    trace.add('register');
    if (registerGlobally) {
      context.di.register<String>('global-$id');
      return;
    }
    final DiScope? scope = context.scope;
    if (scope != null) {
      scopeId = scope.id;
      context.di.registerInScope<String>(scope, 'scoped-$id');
      context.di.registerCleanup(scope, () {
        cleanupCount++;
      });
    }
  }

  @override
  Future<void> onStart() async {
    trace.add('start');
    if (failOnStart) {
      throw StateError('$id 启动失败（测试注入）');
    }
  }

  @override
  Future<void> onStop() async {
    trace.add('stop');
    if (throwOnStop) {
      throw StateError('$id 停止失败（测试注入）');
    }
  }
}

DiScope _scopeOf(String moduleId) => DiScope.forModule(moduleId);

void main() {
  // ───────────────────────────────────────────────────────────────────────────
  group('KernelDi 模块作用域', () {
    test('作用域注册不受全局封存限制，全局 register 仍被拒（原不变量不变）', () {
      final KernelDi di = KernelDi();
      final DiScope scope = _scopeOf('mod.hot');
      di.activateScope(scope.id);
      di.seal();
      expect(di.isSealed, isTrue);

      // 全局注册：封存后仍被拒绝。
      expect(
          () => di.register<String>('global'), throwsA(isA<KernelDiError>()));
      expect(
        () => di.registerFactory<String>((KernelDi d) => 'global'),
        throwsA(isA<KernelDiError>()),
      );
      // 层命名空间：封存口径不变，同样被拒。
      expect(() => di.registerIn<String>('base', 'layer'),
          throwsA(isA<KernelDiError>()));

      // 模块作用域：不受全局封存限制。
      di.registerInScope<String>(scope, 'scoped');
      di.registerFactoryInScope<List<int>>(scope, (KernelDi d) => <int>[7]);

      expect(di.resolveInScope<String>(scope), 'scoped');
      expect(di.resolveInScope<List<int>>(scope), <int>[7]);
      expect(di.tryResolveInScope<String>(scope), 'scoped');
      expect(di.containsInScope<String>(scope), isTrue);
      // 作用域键与全局键互相隔离：全局 resolve 看不到作用域实例。
      expect(() => di.resolve<String>(), throwsA(isA<KernelDiError>()));
      expect(di.contains<String>(), isFalse);
    });

    test('resolveInScope 未注册抛 KernelDiError；tryResolveInScope 返回 null', () {
      final KernelDi di = KernelDi();
      final DiScope scope = _scopeOf('mod.missing');
      di.activateScope(scope.id);
      expect(
        () => di.resolveInScope<String>(scope),
        throwsA(isA<KernelDiError>()),
      );
      expect(di.tryResolveInScope<String>(scope), isNull);
      // 既有 resolve 未注册抛错行为不变。
      expect(() => di.resolve<String>(), throwsA(isA<KernelDiError>()));
      // 作用域不回落全局键：全局有同类型服务也取不到。
      di.register<String>('global');
      expect(
        () => di.resolveInScope<String>(scope),
        throwsA(isA<KernelDiError>()),
      );
      expect(di.resolve<String>(), 'global');
    });

    test('registerInScope 重复拒绝 / replace 覆盖，tag 区分同类型多实例', () {
      final KernelDi di = KernelDi();
      final DiScope scope = _scopeOf('mod.tag');
      di.activateScope(scope.id);
      di.registerInScope<String>(scope, 'first');
      di.registerInScope<String>(scope, 'second', tag: 'second');
      expect(di.resolveInScope<String>(scope), 'first');
      expect(di.resolveInScope<String>(scope, tag: 'second'), 'second');
      expect(
        () => di.registerInScope<String>(scope, 'dup'),
        throwsA(isA<KernelDiError>()),
      );
      di.registerInScope<String>(scope, 'replaced', replace: true);
      expect(di.resolveInScope<String>(scope), 'replaced');
    });

    test('releaseScope 只释放自己的作用域，清理回调逆序执行且幂等', () {
      final KernelDi di = KernelDi();
      final DiScope scope = _scopeOf('mod.a');
      di.activateScope(scope.id);
      final DiScope other = _scopeOf('mod.b');
      di.activateScope(other.id);
      di.register<String>('global');
      di.registerInScope<String>(scope, 'a');
      di.registerInScope<String>(other, 'b');
      di.registerFactoryInScope<List<int>>(scope, (KernelDi d) => <int>[1]);
      expect(di.resolveInScope<List<int>>(scope), <int>[1]);
      final List<String> cleaned = <String>[];
      di.registerCleanup(scope, () {
        cleaned.add('first');
      });
      di.registerCleanup(scope, () {
        cleaned.add('second');
      });

      di.releaseScope(scope);

      expect(cleaned, <String>['second', 'first']);
      expect(di.containsInScope<String>(scope), isFalse);
      expect(di.containsInScope<List<int>>(scope), isFalse);
      expect(di.tryResolveInScope<String>(scope), isNull);
      // 其它作用域与全局键不受影响。
      expect(di.resolveInScope<String>(other), 'b');
      expect(di.resolve<String>(), 'global');
      // 幂等：再次释放不重复执行清理回调。
      di.releaseScope(scope);
      expect(cleaned, <String>['second', 'first']);
    });

    test('清理回调异常不阻断其余回调，汇总抛 KernelDiError', () {
      final KernelDi di = KernelDi();
      final DiScope scope = _scopeOf('mod.boom');
      di.activateScope(scope.id);
      final List<String> cleaned = <String>[];
      di.registerCleanup(scope, () {
        cleaned.add('first');
      });
      di.registerCleanup(scope, () {
        throw StateError('cleanup boom');
      });
      di.registerCleanup(scope, () {
        cleaned.add('third');
      });

      expect(() => di.releaseScope(scope), throwsA(isA<KernelDiError>()));
      expect(cleaned, <String>['third', 'first']);
      // 异常已汇总：作用域实例仍被清干净。
      expect(di.containsInScope<String>(scope), isFalse);
      di.releaseScope(scope);
    });

    test('reset 清空全部作用域并解除封存（shutdown 重启场景）', () {
      final KernelDi di = KernelDi();
      final DiScope scope = _scopeOf('mod.a');
      di.activateScope(scope.id);
      di.register<String>('global');
      di.registerInScope<String>(scope, 'a');
      di.seal();
      di.resetForShutdown();
      expect(di.isSealed, isFalse);
      expect(di.describe(), isEmpty);
      expect(di.containsInScope<String>(scope), isFalse);
      di.register<String>('again');
      expect(di.resolve<String>(), 'again');
    });
  });

  // ───────────────────────────────────────────────────────────────────────────
  group('OgLKernel 模块热挂载', () {
    test('mount 成功：onRegister → onStart，注入模块作用域并登记模块表', () async {
      final OgLKernel kernel = _newKernel();
      final _HotModule hot = _HotModule(id: 'mod.hot');

      await kernel.mount(hot);

      expect(hot.trace, <String>['register', 'start']);
      expect(kernel.isMounted('mod.hot'), isTrue);
      expect(kernel.mountedModuleIds, <String>['mod.hot']);
      expect(hot.scopeId, DiScope.forModule('mod.hot').id);
      expect(
        kernel.di.resolveInScope<String>(_scopeOf('mod.hot')),
        'scoped-mod.hot',
      );
      // 全局键不受污染：作用域实例不会被全局 resolve 取到。
      expect(() => kernel.di.resolve<String>(), throwsA(isA<KernelDiError>()));
      expect(
        kernel.diagnostics.logTail
            .any((KernelLogEntry entry) => entry.code == 'OGL-KERNEL-205'),
        isTrue,
      );
    });

    test('重复 mount 同 id 抛 StateError，不重复调用生命周期', () async {
      final OgLKernel kernel = _newKernel();
      final _HotModule first = _HotModule(id: 'mod.hot');
      final _HotModule second = _HotModule(id: 'mod.hot');
      await kernel.mount(first);

      await expectLater(kernel.mount(second), throwsA(isA<StateError>()));
      expect(second.trace, isEmpty);
      expect(kernel.mountedModuleIds, <String>['mod.hot'], reason: '模块表只留原模块');
      expect(kernel.isMounted('mod.hot'), isTrue);
    });

    test('mount 与 boot 装配的模块 ID 冲突时抛 StateError', () async {
      final OgLKernel kernel = _newKernel();
      final _BootModule net =
          _BootModule(id: 'base.net', layer: ModuleLayer.base);
      await kernel.boot(<OgLModule>[net]);

      await expectLater(
        kernel.mount(_HotModule(id: 'base.net', layer: ModuleLayer.base)),
        throwsA(isA<StateError>()),
      );
      expect(kernel.mountedModuleIds, isEmpty);
    });

    test('unmount：onStop → 释放作用域（含清理回调）→ 移出模块表', () async {
      final OgLKernel kernel = _newKernel();
      final _HotModule hot = _HotModule(id: 'mod.hot');
      await kernel.mount(hot);
      expect(kernel.di.containsInScope<String>(_scopeOf('mod.hot')), isTrue);

      await kernel.unmount('mod.hot');

      expect(hot.trace, <String>['register', 'start', 'stop']);
      expect(hot.cleanupCount, 1);
      expect(kernel.isMounted('mod.hot'), isFalse);
      expect(kernel.mountedModuleIds, isEmpty);
      expect(kernel.di.containsInScope<String>(_scopeOf('mod.hot')), isFalse);
      expect(kernel.di.tryResolveInScope<String>(_scopeOf('mod.hot')), isNull);
    });

    test('unmount 后再 mount 同 id 成功（热插拔）', () async {
      final OgLKernel kernel = _newKernel();
      final _HotModule first = _HotModule(id: 'mod.hot');
      await kernel.mount(first);
      await kernel.unmount('mod.hot');

      final _HotModule second = _HotModule(id: 'mod.hot');
      await kernel.mount(second);

      expect(second.trace, <String>['register', 'start']);
      expect(kernel.isMounted('mod.hot'), isTrue);
      expect(
        kernel.di.resolveInScope<String>(_scopeOf('mod.hot')),
        'scoped-mod.hot',
      );
    });

    test('unmount 未挂载 / 已卸载的 id 是安全空操作', () async {
      final OgLKernel kernel = _newKernel();
      await kernel.unmount('mod.never');
      await kernel.unmount('');
      expect(kernel.isMounted('mod.never'), isFalse);
      expect(kernel.mountedModuleIds, isEmpty);

      final _HotModule hot = _HotModule(id: 'mod.hot');
      await kernel.mount(hot);
      await kernel.unmount('mod.hot');
      await kernel.unmount('mod.hot');
      expect(
        hot.trace,
        <String>['register', 'start', 'stop'],
        reason: 'onStop 只调一次',
      );
    });

    test('mount 的 onStart 失败：回滚 onStop + 释放作用域，不登记模块表', () async {
      final OgLKernel kernel = _newKernel();
      final _HotModule boom = _HotModule(id: 'mod.boom', failOnStart: true);

      await expectLater(
        kernel.mount(boom),
        throwsA(isA<KernelBootException>()),
      );

      expect(boom.trace, <String>['register', 'start', 'stop']);
      expect(kernel.isMounted('mod.boom'), isFalse);
      expect(kernel.mountedModuleIds, isEmpty);
      expect(kernel.di.containsInScope<String>(_scopeOf('mod.boom')), isFalse);
      expect(boom.cleanupCount, 1);
    });

    test('unmount 时 onStop 抛错只记 warn，仍释放作用域并移出模块表', () async {
      final OgLKernel kernel = _newKernel();
      final _HotModule hot = _HotModule(id: 'mod.hot', throwOnStop: true);
      await kernel.mount(hot);

      await kernel.unmount('mod.hot');

      expect(kernel.isMounted('mod.hot'), isFalse);
      expect(kernel.di.containsInScope<String>(_scopeOf('mod.hot')), isFalse);
      expect(hot.cleanupCount, 1);
      expect(
        kernel.diagnostics.logTail
            .any((KernelLogEntry entry) => entry.code == 'OGL-KERNEL-207'),
        isTrue,
      );
    });

    test('仍有已挂载模块依赖时 unmount 抛 StateError（不留悬空依赖）', () async {
      final OgLKernel kernel = _newKernel();
      final _HotModule base = _HotModule(id: 'mod.base');
      final _HotModule dependent = _HotModule(
        id: 'mod.dependent',
        requires: const <String>['mod.base'],
      );
      await kernel.mount(base);
      await kernel.mount(dependent);

      await expectLater(
        kernel.unmount('mod.base'),
        throwsA(isA<StateError>()),
      );
      expect(kernel.isMounted('mod.base'), isTrue);
      expect(kernel.di.containsInScope<String>(_scopeOf('mod.base')), isTrue);

      await kernel.unmount('mod.dependent');
      await kernel.unmount('mod.base');
      expect(kernel.mountedModuleIds, isEmpty);
    });
  });

  // ───────────────────────────────────────────────────────────────────────────
  group('OgLKernel 封存与重启（审计 b1a P1）', () {
    test('boot 后（DI 已封存）仍可 mount 作用域服务；全局 register 仍被拒', () async {
      final OgLKernel kernel = _newKernel();
      final _BootModule net =
          _BootModule(id: 'base.net', layer: ModuleLayer.base);
      await kernel.boot(<OgLModule>[net]);
      expect(kernel.di.isSealed, isTrue);
      expect(kernel.di.resolve<String>(), 'net-engine');

      final _HotModule hot = _HotModule(id: 'mod.hot');
      await kernel.mount(hot);
      expect(kernel.isMounted('mod.hot'), isTrue);
      expect(
        kernel.di.resolveInScope<String>(_scopeOf('mod.hot')),
        'scoped-mod.hot',
      );

      // 原不变量：封存后全局 register 仍被拒。
      expect(() => kernel.di.register<String>('late'),
          throwsA(isA<KernelDiError>()));
      // 热挂载模块若尝试全局注册同样被拒（rollback 回滚，不登记）。
      final _HotModule globalTry =
          _HotModule(id: 'mod.global', registerGlobally: true);
      await expectLater(
        kernel.mount(globalTry),
        throwsA(isA<KernelBootException>()),
      );
      expect(kernel.isMounted('mod.global'), isFalse);
      expect(globalTry.trace, <String>['register', 'stop']);
    });

    test('shutdown 清空 bootResult，之后可重新 boot（重复 boot 在运行中仍拒绝）', () async {
      final OgLKernel kernel = _newKernel();
      final _BootModule net =
          _BootModule(id: 'base.net', layer: ModuleLayer.base);
      await kernel.boot(<OgLModule>[net]);
      expect(kernel.isRunning, isTrue);
      expect(kernel.bootResult, isNotNull);

      // 运行期重复 boot 仍拒绝。
      await expectLater(
        kernel.boot(<OgLModule>[net]),
        throwsA(isA<KernelBootException>()),
      );

      await kernel.shutdown();
      expect(kernel.isRunning, isFalse);
      expect(kernel.report, isNull);
      expect(
        kernel.bootResult,
        isNull,
        reason: 'b1a P1：shutdown 必须清空 _bootResult',
      );
      expect(kernel.di.isSealed, isFalse);
      expect(kernel.bus.isSealed, isFalse);
      expect(kernel.bridges.isSealed, isFalse);

      // 重新 boot：容器 / 总线 / 桥 / 自检 / 生命周期均已复位。
      final _BootModule netAgain =
          _BootModule(id: 'base.net', layer: ModuleLayer.base);
      final report = await kernel.boot(<OgLModule>[netAgain]);
      expect(kernel.isRunning, isTrue);
      expect(report.moduleStates['base.net'], ModuleState.ready.name);
      expect(kernel.di.isSealed, isTrue);
      expect(kernel.bridges.resolve<_FakeBridge>('base'), isA<_FakeBridge>());
      expect(kernel.di.resolve<String>(), 'net-engine');
    });

    test('shutdown 先逆序卸载热挂载模块，之后可直接 mount', () async {
      final OgLKernel kernel = _newKernel();
      final _HotModule first = _HotModule(id: 'mod.first');
      final _HotModule second = _HotModule(id: 'mod.second');
      await kernel.mount(first);
      await kernel.mount(second);
      expect(kernel.mountedModuleIds, <String>['mod.first', 'mod.second']);

      await kernel.shutdown();

      expect(first.trace, <String>['register', 'start', 'stop']);
      expect(second.trace, <String>['register', 'start', 'stop']);
      expect(kernel.mountedModuleIds, isEmpty);
      expect(first.cleanupCount, 1);
      expect(second.cleanupCount, 1);
      expect(kernel.di.containsInScope<String>(_scopeOf('mod.first')), isFalse);
      expect(kernel.bootResult, isNull);

      // shutdown（未 boot 过也可）之后直接 mount 仍可用。
      final _HotModule third = _HotModule(id: 'mod.third');
      await kernel.mount(third);
      expect(kernel.isMounted('mod.third'), isTrue);
      expect(
        kernel.di.resolveInScope<String>(_scopeOf('mod.third')),
        'scoped-mod.third',
      );
    });
  });
}
