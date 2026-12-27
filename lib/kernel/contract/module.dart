/// L0 内核级 · OGL 内核契约：层级、模块、状态与内核上下文。
///
/// 本文件只定义"内核认识世界的方式"，不包含任何实现细节。
/// 所有层级模块都必须实现 [OgLModule]，并声明不可变的 [ModuleDescriptor]。
library;

import '../boot/trust_warnings.dart';
import '../bridge_registry.dart';
import '../di.dart';
import '../diagnostics.dart';
import '../environment.dart';

/// 层级标识（L0–L3 与 L2.5，见 `docs/ARCHITECTURE.md`）。
enum ModuleLayer {
  /// L0 内核级（总线段）。
  kernel('kernel'),

  /// L1 底座级（网络连接 / 硬盘逻辑）。
  base('base'),

  /// L2 中枢级（API 逻辑 / 交互逻辑）。
  domain('domain'),

  /// L2.5 扩展宿主级（Mod 内核契约层：Mod 宿主 / 权限网关）。
  mod('mod'),

  /// L3 消费级（界面 / 主题包）。
  surface('surface');

  const ModuleLayer(this.key);

  /// 稳定键：用于桥注册、日志标签与引导清单匹配。
  final String key;

  /// 由稳定键解析层级；未知键返回 `null`（容错，不抛异常）。
  static ModuleLayer? fromKey(String? key) {
    for (final layer in ModuleLayer.values) {
      if (layer.key == key) {
        return layer;
      }
    }
    return null;
  }
}

/// 模块生命周期状态。
enum ModuleState {
  /// 已注册（尚未开始注册回调）。
  registered,

  /// 正在执行注册回调。
  registering,

  /// 已就绪（启动完成）。
  ready,

  /// 正在执行启动回调。
  starting,

  /// 正在执行停止回调。
  stopping,

  /// 已停止。
  stopped,

  /// 失败（注册或启动阶段异常）。
  failed;

  /// 是否为终态（终态模块不会再被调度）。
  bool get isFinal => this == ready || this == stopped || this == failed;
}

/// 模块描述符：内核据此构建依赖图、对照引导清单并输出诊断报告。
///
/// 该对象必须稳定：模块 ID、依赖与能力声明不允许在运行时变化。
class ModuleDescriptor {
  /// 创建描述符。
  const ModuleDescriptor({
    required this.id,
    required this.layer,
    required this.version,
    this.requires = const <String>[],
    this.provides = const <String>[],
    this.description = '',
  });

  /// 全局唯一模块 ID，命名为 `<layer>.<name>`（如 `base.net`）。
  final String id;

  /// 所属层级。
  final ModuleLayer layer;

  /// 语义化版本。
  final String version;

  /// 依赖的模块 ID 列表（必须早于本模块启动）。
  final List<String> requires;

  /// 对外提供的能力标识列表（用于依赖与装配校验）。
  final List<String> provides;

  /// 人类可读的模块说明（用于诊断报告）。
  final String description;

  /// 描述符是否满足命名规范与字段完整性。
  bool get isWellFormed {
    if (id.isEmpty || version.isEmpty || description.isEmpty) {
      return false;
    }
    if (!id.startsWith('${layer.key}.')) {
      return false;
    }
    return id.length > layer.key.length + 1;
  }

  @override
  String toString() => 'ModuleDescriptor($id@$version, layer=${layer.key}, '
      'requires=$requires, provides=$provides)';
}

/// 内核上下文：模块在注册阶段获得的唯一接线入口（由内核注入）。
///
/// 约定：模块通过 [di] 注册服务、通过 [bridges] 注册本层桥，
/// 绝不允许直接 `new` 其他层的实现（见 `docs/ARCHITECTURE.md` 依赖规则）。
class KernelContext {
  /// 创建上下文。
  ///
  /// ★ 审计 b1a #10：当 [layerKey] 非空时，内部的 [di] / [bridges] / [probes]
  ///   为「受限视图」——模块只能注册本层桥、只能在自己的作用域注册服务，
  ///   无法 `reset()` / `seal()` / `clear()` 内核共享对象或伪造信任告警。
  ///   直接构造（如单测）时不传 [layerKey]，保持完整注入对象以兼容测试夹具。
  KernelContext({
    required KernelDi di,
    required KernelDiagnostics diagnostics,
    required KernelBridgeRegistry bridges,
    required TrustWarningCollector warnings,
    this.probes,
    this.extensionVerdict,
    this.scope,
    String? layerKey,
  })  : _di = di,
        _diagnostics = diagnostics,
        _bridges = bridges,
        _warnings = warnings,
        di = layerKey == null ? di : KernelScopedDi(di, scope),
        bridges = layerKey == null
            ? bridges
            : KernelScopedBridgeRegistry(bridges, layerKey),
        warnings =
            layerKey == null ? warnings : KernelReadOnlyWarnings(warnings),
        diagnostics = layerKey == null
            ? diagnostics
            : KernelReadOnlyDiagnostics(diagnostics),
        probes = layerKey == null ? probes : null;

  /// 内核持有的完整 DI（仅内核内部使用）。
  final KernelDi _di;

  /// 内核持有的完整诊断中枢（仅内核内部使用）。
  final KernelDiagnostics _diagnostics;

  /// 内核持有的完整桥注册表（仅内核内部使用）。
  final KernelBridgeRegistry _bridges;

  /// 内核持有的完整信任告警收集器（仅内核内部使用）。
  final TrustWarningCollector _warnings;

  /// 类型化依赖容器（模块视图；详见 [KernelScopedDi]）。
  final KernelDi di;

  /// 模块作用域（可空；v28.13 批 3-A）。
  ///
  /// - `boot()` 装配阶段为 `null`（所有模块共用一个上下文，注册走全局键）；
  /// - 热挂载（`OgLKernel.mount`）阶段由内核注入
  ///   `DiScope.forModule(moduleId)`：模块应通过
  ///   `context.di.registerInScope(scope, ...)` 注册自己的服务，卸载时由
  ///   `releaseScope(scope)` 整体释放（见 `di.dart` 的作用域不变量）。
  final DiScope? scope;

  /// 诊断中枢（模块视图：只读日志写入，不暴露 clear/sink 管理）。
  final KernelDiagnostics diagnostics;

  /// 桥注册表（模块视图：只允许注册本层桥）。
  final KernelBridgeRegistry bridges;

  /// 信任告警收集器（模块视图：只读，不暴露 report/clear/emit）。
  ///
  /// 模块需要上报扩展告警时走 `extensionVerdict` 或由内核统一上报。
  final TrustWarningCollector warnings;

  /// 环境自检注册表（受限视图：不可 remove/seal/clear，由内核在 boot 注入）。
  ///
  /// 单测直接构造 [KernelContext] 时保留原对象以便夹具传 probe。
  @override
  final KernelProbeRegistry? probes;

  /// 扩展信任裁决（可空：内核未传入时为 `null`）。
  ///
  /// 由内核注入 `bootLoader.evaluateExtension`；模块（Mod 宿主）在装载
  /// 第三方扩展前调用它，按裁决决定「放行 / 放行并告警 / 拒绝」。
  /// 形如 `(allowLoad, mustWarnBus)` 的最小投影；契约层不依赖 boot 的类型。
  final ({bool allowLoad, bool mustWarnBus}) Function()? extensionVerdict;

  /// 内核内部取回完整 DI（用于启动期装配与释放作用域）。
  KernelDi get kernelDi => _di;

  /// 内核内部取回完整诊断中枢。
  KernelDiagnostics get kernelDiagnostics => _diagnostics;

  /// 内核内部取回完整桥注册表。
  KernelBridgeRegistry get kernelBridges => _bridges;

  /// 内核内部取回完整信任告警收集器。
  TrustWarningCollector get kernelWarnings => _warnings;
}

/// 模块作用域内的 DI 受限视图（b1a #9/#10）。
///
/// 放行装配期必需的 `register` / `registerFactory` / `resolve` / `resolveFrom`
/// 等读写，封死 `seal()` / `reset()` / `resetForShutdown()`；当 [scope] 非空时，
/// `registerInScope` / `registerFactoryInScope` / `registerCleanup` 强制绑定
/// 本模块的作用域（传别的 scope 直接抛错）。
class KernelScopedDi extends KernelDi {
  KernelScopedDi(this._inner, this.scope);

  final KernelDi _inner;
  final DiScope? scope;

  void _checkScope(DiScope target) {
    if (scope == null || target != scope) {
      throw KernelDiError(
        '模块只能操作自己的作用域 ${scope?.id ?? '(未分配)'}，收到 ${target.id}',
      );
    }
  }

  @override
  bool get isSealed => _inner.isSealed;

  @override
  void register<T extends Object>(
    T instance, {
    String? tag,
    bool replace = false,
  }) =>
      _inner.register<T>(instance, tag: tag, replace: replace);

  @override
  void registerFactory<T extends Object>(
    T Function(KernelDi di) factory, {
    String? tag,
    bool replace = false,
  }) =>
      _inner.registerFactory<T>(factory, tag: tag, replace: replace);

  @override
  T resolve<T extends Object>({String? tag}) => _inner.resolve<T>(tag: tag);

  @override
  T? tryResolve<T extends Object>({String? tag}) =>
      _inner.tryResolve<T>(tag: tag);

  @override
  bool contains<T extends Object>({String? tag}) =>
      _inner.contains<T>(tag: tag);

  @override
  void registerIn<T extends Object>(
    String scopeName,
    T instance, {
    String? tag,
    bool replace = false,
  }) =>
      _inner.registerIn<T>(scopeName, instance, tag: tag, replace: replace);

  @override
  T resolveFrom<T extends Object>(String scopeName, {String? tag}) =>
      _inner.resolveFrom<T>(scopeName, tag: tag);

  @override
  List<String> describeScope(String scopeName) =>
      _inner.describeScope(scopeName);

  @override
  void registerInScope<T extends Object>(
    DiScope target,
    T instance, {
    String? tag,
    bool replace = false,
  }) {
    _checkScope(target);
    _inner.registerInScope<T>(target, instance, tag: tag, replace: replace);
  }

  @override
  void registerFactoryInScope<T extends Object>(
    DiScope target,
    T Function(KernelDi di) factory, {
    String? tag,
    bool replace = false,
  }) {
    _checkScope(target);
    _inner.registerFactoryInScope<T>(
      target,
      factory,
      tag: tag,
      replace: replace,
    );
  }

  @override
  T resolveInScope<T extends Object>(DiScope target, {String? tag}) {
    _checkScope(target);
    return _inner.resolveInScope<T>(target, tag: tag);
  }

  @override
  T? tryResolveInScope<T extends Object>(DiScope target, {String? tag}) {
    _checkScope(target);
    return _inner.tryResolveInScope<T>(target, tag: tag);
  }

  @override
  bool containsInScope<T extends Object>(DiScope target, {String? tag}) {
    _checkScope(target);
    return _inner.containsInScope<T>(target, tag: tag);
  }

  @override
  void registerCleanup(DiScope target, void Function() cleanup) {
    _checkScope(target);
    _inner.registerCleanup(target, cleanup);
  }

  @override
  void releaseScope(DiScope target) =>
      throw KernelDiError('模块不得自行释放作用域: ${target.id}');

  @override
  List<String> describe() => _inner.describe();

  @override
  void seal() => throw KernelDiError('模块不得封存 DI 容器');

  @override
  void resetForShutdown() => throw KernelDiError('模块不得重置 DI 容器');
}

/// 桥注册表的模块受限视图（只放行本层桥注册与跨层桥读取，封死 seal/reset）。
class KernelScopedBridgeRegistry extends KernelBridgeRegistry {
  KernelScopedBridgeRegistry(this._inner, this.layerKey);

  final KernelBridgeRegistry _inner;
  final String layerKey;

  @override
  bool get isSealed => _inner.isSealed;

  @override
  void register<T extends Object>(String key, T bridge) {
    if (key != layerKey) {
      throw KernelBridgeError('模块只能注册本层桥 $layerKey，收到 $key');
    }
    checkLayerKey(key);
    _inner.register<T>(key, bridge);
  }

  @override
  T resolve<T extends Object>(String key) => _inner.resolve<T>(key);

  @override
  bool isRegistered(String key) => _inner.isRegistered(key);

  @override
  Map<String, Object> get snapshot => _inner.snapshot;

  @override
  void seal({Set<String> expected = const <String>{}}) =>
      throw KernelBridgeError('模块不得封存桥注册表');

  @override
  void reset() => throw KernelBridgeError('模块不得重置桥注册表');
}

/// 信任告警收集器的模块只读视图（封死 report/emit/clear/addSink）。
class KernelReadOnlyWarnings extends TrustWarningCollector {
  KernelReadOnlyWarnings(this._inner);

  final TrustWarningCollector _inner;

  @override
  List<BootTrustWarning> get warnings => _inner.warnings;

  @override
  List<String> get sinkErrors => _inner.sinkErrors;

  @override
  bool get hasWarnings => _inner.hasWarnings;

  @override
  bool get hasDanger => _inner.hasDanger;

  @override
  int get count => _inner.count;

  @override
  BootTrustWarning? get mostSevere => _inner.mostSevere;

  @override
  void addSink(TrustWarningSink sink) => throw StateError('模块不得注册信任告警接收方');

  @override
  void removeSink(TrustWarningSink sink) => throw StateError('模块不得移除信任告警接收方');

  @override
  void emit(BootTrustWarning warning) => throw StateError('模块不得伪造信任告警');

  @override
  void clear() => throw StateError('模块不得清空信任告警');
}

/// 诊断中枢的模块受限视图（放行读写日志/阶段/状态，封死 clear 与 sink 管理）。
class KernelReadOnlyDiagnostics extends KernelDiagnostics {
  KernelReadOnlyDiagnostics(this._inner)
      : super(
            appVersion: _inner.appVersion,
            bufferCapacity: _inner.bufferCapacity);

  final KernelDiagnostics _inner;

  @override
  bool get verbose => _inner.verbose;

  @override
  set verbose(bool value) => _inner.verbose = value;

  @override
  List<KernelLogSink> get sinks => _inner.sinks;

  @override
  List<String> get sinkErrors => _inner.sinkErrors;

  @override
  List<KernelStageTiming> get stages => _inner.stages;

  @override
  Map<String, String> get moduleStates => _inner.moduleStates;

  @override
  List<KernelLogEntry> get logTail => _inner.logTail;

  @override
  int get errorCount => _inner.errorCount;

  @override
  void addSink(KernelLogSink sink) => throw StateError('模块不得注册诊断接收方');

  @override
  void removeSink(KernelLogSink sink) => throw StateError('模块不得移除诊断接收方');

  @override
  void log(
    KernelLogLevel level,
    String tag,
    String message, {
    String? code,
    Map<String, Object?>? data,
  }) =>
      _inner.log(level, tag, message, code: code, data: data);

  @override
  void recordStage(
    String name,
    Duration duration, {
    bool ok = true,
    String? detail,
  }) =>
      _inner.recordStage(name, duration, ok: ok, detail: detail);

  @override
  void recordModuleState(String moduleId, String stateName) =>
      _inner.recordModuleState(moduleId, stateName);

  @override
  void clear() => throw StateError('模块不得清空内核诊断');
}

/// OGL 模块契约：所有层级模块的统一生命周期入口。
abstract class OgLModule {
  /// 模块描述符（必须稳定）。
  ModuleDescriptor get descriptor;

  /// 注册阶段：注册服务与桥。
  ///
  /// 约定：禁止耗时操作、禁止网络与磁盘 IO；异常将终止启动流程。
  Future<void> onRegister(KernelContext context) async {}

  /// 启动阶段：异步初始化（按依赖拓扑顺序调用）。
  Future<void> onStart() async {}

  /// 停止阶段：按启动逆序调用，且必须幂等。
  Future<void> onStop() async {}
}
