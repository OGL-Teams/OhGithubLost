/// L0 内核级 · OGL 内核门面：把"引导、装配、生命周期、桥发现、诊断"串成一条启动链。
///
/// 启动链：
/// ```
/// BootLoader.run()         引导（签名 / 指纹 / 信任策略）
///   → 过滤被排除模块      安全模式支持（官方模块校验失败不拖垮整个应用）
///   → ModuleBus.register  模块注册与依赖图校验
///   → ModuleBus.seal      总线封存
///   → Lifecycle.registerAll 注册阶段（接线：DI / 桥）
///   → Di.seal + Bridges.seal 容器封存（杜绝运行期偷偷注册）
///   → Lifecycle.startAll  启动阶段（按依赖拓扑顺序）
///   → KernelReport        就绪上报（UI 安全中心 / 审计）
/// ```
library;

import 'boot/boot_loader.dart';
import 'boot/boot_manifest.dart';
import 'boot/trust_policy.dart';
import 'boot/trust_warnings.dart';
import 'bridge_registry.dart';
import 'contract/module.dart';
import 'di.dart';
import 'diagnostics.dart';
import 'environment.dart';
import 'lifecycle.dart';
import 'module_bus.dart';

/// 内核启动失败（引导被拒绝，或模块注册/启动异常）。
class KernelBootException implements Exception {
  /// 创建异常。
  KernelBootException(this.message, {this.cause});

  /// 失败说明。
  final String message;

  /// 原始异常（模块启动失败时携带）。
  final Object? cause;

  @override
  String toString() =>
      'KernelBootException: $message${cause == null ? '' : '（cause=$cause）'}';
}

/// 内核启动报告（Stage 4 就绪上报的数据源）。
class KernelReport {
  /// 创建报告。
  const KernelReport({
    required this.generatedAt,
    required this.appVersion,
    required this.safeMode,
    required this.bootSummary,
    required this.stages,
    required this.moduleStates,
    required this.moduleGraph,
    required this.bridges,
    required this.services,
    required this.trustWarnings,
    required this.logTail,
    this.integrityDeferred = false,
  });

  /// 生成时间。
  final DateTime generatedAt;

  /// 应用版本。
  final String appVersion;

  /// 是否处于安全模式（**仅即时校验模式可达**；见 [BootResult.safeMode]）。
  final bool safeMode;

  /// 官方模块完整性校验是否延后到首帧之后（见 [BootResult.integrityDeferred]）。
  /// 为 `true` 时 `safeMode` 恒为 `false`——两者是互斥的两种信任路径。
  final bool integrityDeferred;

  /// 引导摘要（单行）。
  final String bootSummary;

  /// 引导阶段结果。
  final List<BootStage> stages;

  /// 模块状态（`模块 ID → 状态名`）。
  final Map<String, String> moduleStates;

  /// 依赖图（文本）。
  final String moduleGraph;

  /// 已注册桥的层级键。
  final List<String> bridges;

  /// 已注册服务键。
  final List<String> services;

  /// 引导期信任告警（UI **必须**触达）。
  final List<BootTrustWarning> trustWarnings;

  /// 日志尾部。
  final List<KernelLogEntry> logTail;

  /// 序列化（审计导出 / 安全中心展示）。
  Map<String, Object?> toJson() => <String, Object?>{
        'generatedAt': generatedAt.toIso8601String(),
        'appVersion': appVersion,
        'safeMode': safeMode,
        'integrityDeferred': integrityDeferred,
        'boot': bootSummary,
        'stages': stages.map((stage) => stage.toJson()).toList(),
        'moduleStates': moduleStates,
        'moduleGraph': moduleGraph,
        'bridges': bridges,
        'services': services,
        'trustWarnings':
            trustWarnings.map((warning) => warning.toJson()).toList(),
        'logTail': logTail.map((entry) => entry.toJson()).toList(),
      };

  @override
  String toString() =>
      'KernelReport(appVersion=$appVersion, safeMode=$safeMode, '
      'modules=${moduleStates.length}, bridges=$bridges, '
      'warnings=${trustWarnings.length})';
}

/// OGL 内核（总线段）。
class OgLKernel {
  /// 创建内核。
  OgLKernel({
    required this.diagnostics,
    required this.bootLoader,
    this.appVersion = '0.0.0',
  });

  /// 诊断中枢。
  final KernelDiagnostics diagnostics;

  /// 启动层。
  final BootLoader bootLoader;

  /// 应用版本（进入报告）。
  final String appVersion;

  /// 依赖容器。
  final KernelDi di = KernelDi();

  /// 桥注册表。
  final KernelBridgeRegistry bridges = KernelBridgeRegistry();

  /// 信任告警收集器（**与 BootLoader 共用同一个实例**，sink 由组合根挂载）。
  ///
  /// 此前这里是 `OgLKernel` 自建的独立实例：组合根只给 BootLoader 的收集器
  /// 挂了 `OgLTrustNoticeSink`，内核侧 `warnings.report(...)` 的告警
  /// （如 OGL-BOOT-108 清单声明但装配缺失、模块经 context.warnings 上报的
  /// 扩展告警）全部掉进无人订阅的收集器，既不入报告也不弹通知。
  TrustWarningCollector get warnings => bootLoader.warnings;

  /// 环境自检注册表。
  ///
  /// 内核不认识 DNS / 代理 / 存储——各层级把自检项注册到这里，
  /// 由 [runProbes] 统一执行（见 `environment.dart`）。
  final KernelProbeRegistry probes = KernelProbeRegistry();

  /// 模块总线。
  late final KernelModuleBus bus = KernelModuleBus(
    di: di,
    diagnostics: diagnostics,
    bridges: bridges,
  );

  /// 生命周期编排。
  late final KernelLifecycle lifecycle =
      KernelLifecycle(diagnostics: diagnostics);

  BootResult? _bootResult;
  KernelReport? _report;

  /// 热挂载的模块表（`模块 ID → 模块`，保持挂载顺序；v28.13 批 3-A）。
  ///
  /// 与 `bus` 的模块表分开维护：`bus` 在 `boot()` 后封存（禁止再注册），
  /// 而热挂载发生在启动之后，不能再走 `bus.register`。
  final Map<String, OgLModule> _mounted = <String, OgLModule>{};

  /// 引导结果（未启动时为 `null`）。
  BootResult? get bootResult => _bootResult;

  /// 启动报告（未启动时为 `null`）。
  KernelReport? get report => _report;

  /// 已热挂载的模块 ID（按挂载顺序，只读）。
  List<String> get mountedModuleIds => List<String>.unmodifiable(_mounted.keys);

  /// 某模块是否处于热挂载状态。
  bool isMounted(String moduleId) => _mounted.containsKey(moduleId);

  /// 是否处于安全模式。
  bool get safeMode => _bootResult?.safeMode ?? false;

  /// 是否已启动。
  bool get isRunning => _report != null;

  /// 启动内核：引导 → 装配 → 注册 → 封存 → 启动 → 报告。
  ///
  /// [expectedBridges]：装配根声明「封存前必须到齐的层桥键」。
  /// 内核本身**不认识**具体业务层（它可被最小测试台只用一层假模块启动），
  /// 因此不硬编码键集合；由真实装配根（`main.dart`）传入
  /// `{base, domain, surface}`，把「漏注册」提前到启动期变成明确失败。
  /// 默认空集合 = 只封存不校验，供单测与最小装配使用。
  ///
  /// 抛 [KernelBootException]：
  /// - 引导被拒绝（清单缺失/签名失败/schema 不支持）；
  /// - 模块注册或启动失败（已完成模块会先回滚）。

  /// 注册期失败回滚：逆序停止已注册模块（★ 2批B P1-2）。
  Future<void> _rollbackRegistered(List<OgLModule> registered) async {
    for (final OgLModule module in registered.reversed) {
      await _tryStopQuietly(module);
    }
  }

  /// ★ 审计 b1a #12：boot 装配/封存/启动期失败时，把内核复位成"未启动态"，
  ///   避免留下已封存 DI / 半注册生命周期 / 未解封总线的脏状态；
  ///   这样组合根可展示失败页，也可以重新 boot()，而不是永久卡死。
  Future<void> _rollbackBootAfterAssembly() async {
    try {
      await lifecycle.stopAll();
    } on Object catch (error) {
      diagnostics.warn(
        'KERNEL',
        '启动失败回滚停止模块异常：$error',
        code: 'OGL-KERNEL-204',
      );
    }
    _report = null;
    _bootResult = null;
    // ★ 审计 b4c #32：resetForShutdown 现在会先跑完未执行的清理回调并回传异常；
    //   不吞掉（此前整条路径静默丢清理、只留一条泛化 warn）。
    final List<String> cleanupErrors = di.resetForShutdown();
    if (cleanupErrors.isNotEmpty) {
      diagnostics.warn(
        'KERNEL',
        '启动失败回滚时 DI 清理回调异常：${cleanupErrors.join('; ')}',
        code: 'OGL-KERNEL-207',
      );
    }
    bus.reset();
    bridges.reset();
    probes.clear();
    lifecycle.reset();
    diagnostics.warn(
      'KERNEL',
      '启动失败，内核已回滚到未启动态',
      code: 'OGL-KERNEL-204',
    );
  }

  Future<KernelReport> boot(List<OgLModule> modules,
      {Set<String> expectedBridges = const <String>{}}) async {
    if (_report != null || _bootResult != null) {
      throw KernelBootException('内核已启动/终止，禁止重复 boot()');
    }

    final bootResult = await bootLoader.run();
    _bootResult = bootResult;
    if (bootResult.isRefused) {
      throw KernelBootException(bootResult.failureReason ?? '引导被拒绝');
    }

    // 安全模式：被排除的官方模块不参与装配（由引导层裁决）。
    // ★ 排除必须做**依赖闭包**：官方模块是链式依赖（base.layer requires
    //   base.net/base.disk…）。只排除失败模块本身时，bus.verify() 会因
    //   「依赖缺失」抛错 → 整个应用拒绝启动，安全模式永远走不到。
    //   依赖被排除模块的模块一并排除并留痕。
    final Set<String> excluded = <String>{...bootResult.excludedModules};
    bool closureGrew = true;
    while (closureGrew) {
      closureGrew = false;
      for (final OgLModule module in modules) {
        final String id = module.descriptor.id;
        if (excluded.contains(id)) {
          continue;
        }
        if (module.descriptor.requires.any(excluded.contains)) {
          excluded.add(id);
          closureGrew = true;
          diagnostics.warn(
            'KERNEL',
            '安全模式：依赖被排除模块，连锁排除',
            code: 'OGL-KERNEL-102',
            data: <String, Object?>{'module': id},
          );
        }
      }
    }
    final List<OgLModule> registered = <OgLModule>[];
    for (final module in modules) {
      final id = module.descriptor.id;
      if (excluded.contains(id)) {
        diagnostics.warn(
          'KERNEL',
          '安全模式：模块被排除',
          code: 'OGL-KERNEL-102',
          data: <String, Object?>{'module': id},
        );
        continue;
      }
      try {
        bus.register(module);
        registered.add(module);
      } on KernelModuleBusError catch (error) {
        // ★ 注册期失败（ID 重复 / 描述符非法）也是 Error 系：不经
        //   KernelBootException 就会漏网到通用兜底，模块 ID 语义丢失。
        await _rollbackRegistered(registered);
        throw KernelBootException('模块注册失败（$id）：${error.message}', cause: error);
      }
    }
    // ★ 封存前显式校验（依赖缺失 / 循环 / 能力标识格式）：此前只调 seal()
    //   然后 resolveOrder()，能力格式校验（_verifyCapabilities）从未执行。
    try {
      bus.verify();
      bus.seal();
    } on KernelModuleBusError catch (error) {
      throw KernelBootException('模块依赖/能力校验失败：${error.message}', cause: error);
    }

    // ★ 5.0（探针发现）：**清单 ↔ 运行期模块**交叉校验。
    //   清单声明了某模块、装配时却没提供它 —— 可能是构建裁剪或接线遗漏。
    //   这类不一致以前会静默通过（应用"看起来正常"，实际少了一整层能力），
    //   现在必须留痕：诊断 warn（带事件码）+ 引导信任告警。
    final Set<String> declared = <String>{
      for (final BootModuleEntry entry
          in bootResult.manifest?.modules ?? const <BootModuleEntry>[])
        // ★ 审计 b1a #1：资产型条目是逐文件指纹对象（id 形如 asset.<路径>），
        //   不是运行期装配的模块，不得触发「清单声明但未提供」误报。
        if (!entry.isAssetEntry) entry.id,
    };
    final Set<String> provided = <String>{
      for (final OgLModule module in modules) module.descriptor.id,
    };
    for (final String missing in declared.difference(provided)) {
      diagnostics.warn(
        'KERNEL',
        '清单声明的模块未被提供（装配缺失）：$missing',
        code: BootWarningCodes.manifestModuleNotProvided,
        data: <String, Object?>{'module': missing},
      );
      warnings.report(
        code: BootWarningCodes.manifestModuleNotProvided,
        subject: 'module:$missing',
        severity: TrustSeverity.warn,
        message: '引导清单声明了 $missing，但运行期未提供该模块（装配缺失）。',
        data: <String, Object?>{
          'module': missing,
          'declared': declared.length,
          'provided': provided.length,
        },
      );
    }

    final List<OgLModule> ordered;
    try {
      ordered = bus.resolveOrder();
    } on KernelModuleBusError catch (error) {
      throw KernelBootException('模块拓扑排序失败：${error.message}', cause: error);
    }
    final KernelContext context = _newContext();

    // ★ 装配/启动期的错误统一转成 KernelBootException：lifecycle 抛的是
    //   KernelStartupError extends Error（不是 Exception），DI/桥的 Error
    //   同理——组合根按 `on KernelBootException` 捕获会全部漏网，最后掉进
    //   通用兜底，模块 ID / 回滚结果等语义丢失。
    try {
      await lifecycle.registerAll(ordered, context);
      di.seal();
      // ★ 批 9 交叉 X-04：真实装配根在 main.dart 声明期望的三座层桥；
      //   内核保持通用（最小测试台不传 expectedBridges，行为与旧版一致）。
      bridges.seal(expected: expectedBridges);
      probes.seal();
      await lifecycle.startAll(ordered);
    } on KernelStartupError catch (error) {
      await _rollbackBootAfterAssembly();
      throw KernelBootException(
        '模块装配/启动失败（${error.moduleId}）：${error.message}',
        cause: error,
      );
    } on KernelBootException {
      await _rollbackBootAfterAssembly();
      rethrow;
    } on Object catch (error) {
      await _rollbackBootAfterAssembly();
      throw KernelBootException('模块装配/启动失败：$error', cause: error);
    }

    final report = KernelReport(
      generatedAt: DateTime.now(),
      appVersion: appVersion,
      safeMode: bootResult.safeMode,
      integrityDeferred: bootResult.integrityDeferred,
      bootSummary: bootResult.toSummary(),
      stages: bootResult.stages,
      moduleStates: lifecycle.states,
      moduleGraph: bus.toDependencyGraph(),
      bridges: bridges.snapshot.keys.toList()..sort(),
      services: di.describe(),
      // 取当前快照：内核补报的 OGL-BOOT-108 与模块上报的告警也要进报告。
      trustWarnings: warnings.warnings,
      logTail: diagnostics.logTail,
    );
    _report = report;
    diagnostics.info(
      'KERNEL',
      '内核就绪',
      code: 'OGL-KERNEL-001',
      data: <String, Object?>{'modules': ordered.length},
    );
    return report;
  }

  /// 构造模块上下文；[scope] 非空时注入模块作用域（热挂载专用）。
  KernelContext _newContext({DiScope? scope, String? layerKey}) =>
      KernelContext(
        di: di,
        diagnostics: diagnostics,
        bridges: bridges,
        warnings: warnings,
        probes: probes,
        extensionVerdict: () {
          final TrustDecision d =
              bootLoader.evaluateExtension(ExtensionKind.thirdPartyMod);
          return (allowLoad: d.allowLoad, mustWarnBus: d.mustWarnBus);
        },
        scope: scope,
        layerKey: layerKey,
      );

  /// 热挂载一个模块（v28.13 批 3-A）：`onRegister` → `onStart` → 登记模块表。
  ///
  /// 口径与取舍：
  /// - **同 id 重复挂载抛 [StateError]**：这是调用方的编程错误（不是可恢复的
  ///   业务失败），抛异常比返回 `bool` 更难被静默忽略；与 `boot()` 对重复
  ///   启动的处理（抛 [KernelBootException]）保持同一风格。
  /// - **已由 `boot()` 装配的模块同样拒绝**：那些模块归 `bus` / `lifecycle`
  ///   管，走 `shutdown()` 统一停止，不混进热挂载表。
  /// - **封存只约束全局/层命名空间注册，不约束模块作用域**：`boot()` 之后
  ///   `di` / `bus` / `bridges` / `probes` 均已封存，热挂载模块只能通过
  ///   `context.di.registerInScope(context.scope!, ...)`（或
  ///   `registerFactoryInScope` / `registerCleanup`）在**自己的作用域**里
  ///   注册服务；`di.seal()` 对全局 `register` 的拒绝不变。
  /// - 注册或启动失败：尽力 `onStop` + 释放作用域，不计入模块表，抛
  ///   [KernelBootException]。
  /// - 不要求内核已 `boot()`：shutdown 之后或未启动的内核也能直接 mount。
  Future<void> mount(OgLModule module) async {
    final ModuleDescriptor descriptor = module.descriptor;
    final String id = descriptor.id;
    if (_mounted.containsKey(id)) {
      throw StateError('模块已热挂载，禁止重复 mount(): $id');
    }
    if (bus.byId(id) != null) {
      throw StateError('模块已由 boot() 装配，禁止重复 mount(): $id');
    }
    if (!descriptor.isWellFormed) {
      throw KernelBootException('模块描述符不符合规范: $id');
    }
    final DiScope scope = DiScope.forModule(id);
    di.activateScope(scope.id);
    final KernelContext context =
        _newContext(scope: scope, layerKey: descriptor.layer.key);
    try {
      await module.onRegister(context);
      await module.onStart();
    } catch (error) {
      // 回滚：启动半途失败也可能已占用资源，先尽力 onStop 再释放作用域。
      await _tryStopQuietly(module);
      _releaseScopeQuietly(scope);
      diagnostics.error(
        'KERNEL',
        '模块热挂载失败: $id',
        code: 'OGL-KERNEL-207',
        data: <String, Object?>{'error': '$error', 'scope': scope.id},
      );
      throw KernelBootException('模块热挂载失败（$id）：$error', cause: error);
    }
    _mounted[id] = module;
    diagnostics.info(
      'KERNEL',
      '模块热挂载: $id',
      code: 'OGL-KERNEL-205',
      data: <String, Object?>{
        'version': descriptor.version,
        'layer': descriptor.layer.key,
        'scope': scope.id,
      },
    );
  }

  /// 卸载一个热挂载模块：`onStop` → 释放作用域 → 移出模块表。
  ///
  /// - 未挂载的 id：**安全空操作**（卸载常在 teardown 里无条件调用）；
  /// - 仍有其它已挂载模块 `requires` 它：抛 [StateError]（不留悬空依赖）；
  /// - `onStop` / 清理回调异常只记 warn：卸载必须把作用域与模块表清干净，
  ///   不能因单个回调抛错留下半卸载的脏状态；
  /// - 卸载后同 id 可再次 [mount]（热插拔）。
  Future<void> unmount(String moduleId) => _unmountModule(moduleId);

  Future<void> _unmountModule(String moduleId, {bool force = false}) async {
    final OgLModule? module = _mounted[moduleId];
    if (module == null) {
      diagnostics.info(
        'KERNEL',
        '卸载未挂载模块（忽略）: $moduleId',
        code: 'OGL-KERNEL-206',
        data: <String, Object?>{'module': moduleId, 'ignored': true},
      );
      return;
    }
    if (!force) {
      final List<String> dependents = <String>[
        for (final OgLModule other in _mounted.values)
          if (other.descriptor.id != moduleId &&
              other.descriptor.requires.contains(moduleId))
            other.descriptor.id,
      ];
      if (dependents.isNotEmpty) {
        throw StateError(
          '仍有已挂载模块依赖 $moduleId：${dependents.join('、')}（请先卸载它们）',
        );
      }
    }
    // 逆序停止：把该模块排在模块表里已挂载模块之后（后挂先停）。
    await _tryStopQuietly(module);
    _releaseScopeQuietly(DiScope.forModule(moduleId));
    _mounted.remove(moduleId);
    diagnostics.info(
      'KERNEL',
      '模块热卸载: $moduleId',
      code: 'OGL-KERNEL-206',
      data: <String, Object?>{'scope': DiScope.forModule(moduleId).id},
    );
  }

  /// 尽力调用模块 `onStop()`（回滚 / 卸载路径专用）：异常只记 warn，
  /// 不覆盖原始错误、不阻断后续释放。
  Future<void> _tryStopQuietly(OgLModule module) async {
    try {
      await module.onStop();
    } catch (error) {
      diagnostics.warn(
        'KERNEL',
        '模块 onStop 异常（${module.descriptor.id}）：$error',
        code: 'OGL-KERNEL-207',
        data: <String, Object?>{'module': module.descriptor.id},
      );
    }
  }

  /// 释放作用域并把清理回调异常转为 warn（卸载 / 回滚路径专用）。
  void _releaseScopeQuietly(DiScope scope) {
    try {
      di.releaseScope(scope);
    } on KernelDiError catch (error) {
      diagnostics.warn(
        'KERNEL',
        '释放模块作用域异常（${scope.id}）：${error.message}',
        code: 'OGL-KERNEL-207',
        data: <String, Object?>{'scope': scope.id},
      );
    }
  }

  /// 停止内核（逆序、幂等）。
  ///
  /// ★ 审计 b1a P1 修复：此前 `_bootResult` 在 shutdown 后不清空，`boot()`
  ///   首行的 `if (_report != null || _bootResult != null)` 会永远拒绝重启，
  ///   内核成了一次性对象。现在 shutdown 同时清空 `_bootResult` 并复位
  ///   容器 / 总线 / 桥 / 自检表 / 生命周期状态，之后可重新 `boot()` 或 `mount()`。
  Future<void> shutdown() async {
    // 热挂载模块先按挂载逆序卸载（force：shutdown 不能被依赖检查挡住）。
    for (final String id in _mounted.keys.toList().reversed) {
      await _unmountModule(id, force: true);
    }
    await lifecycle.stopAll();
    _report = null;
    _bootResult = null;
    final List<String> cleanupErrors = di.resetForShutdown();
    if (cleanupErrors.isNotEmpty) {
      diagnostics.warn(
        'KERNEL',
        '关闭时 DI 清理回调异常：${cleanupErrors.join('; ')}',
        code: 'OGL-KERNEL-207',
      );
    }
    bus.reset();
    bridges.reset();
    probes.clear();
    lifecycle.reset();
    diagnostics.info('KERNEL', '内核已停止', code: 'OGL-KERNEL-002');
  }

  /// 执行全部环境自检并写入诊断（引导完成后调用）。
  ///
  /// 之所以**不在 `boot()` 里自动执行**：自检会发起真实网络/磁盘动作，
  /// 把它塞进启动关键路径会拖慢冷启动，也会让启动结果依赖外部环境。
  /// 由装配层在合适的时机（首帧之后 / 用户点"诊断"）显式调用。
  ///
  /// **单项失败不影响内核状态**：自检只产出报告，不改生命周期。
  Future<List<KernelProbeReport>> runProbes({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final reports = await probes.runAll(timeout: timeout);
    for (final report in reports) {
      if (report.result.ok) {
        diagnostics.info(
          'PROBE',
          '${report.title}：${report.result.summary}',
          code: 'OGL-PROBE-001',
          data: report.toJson(),
        );
      } else {
        diagnostics.warn(
          'PROBE',
          '${report.title}：${report.result.summary}',
          code: 'OGL-PROBE-101',
          data: report.toJson(),
        );
      }
    }
    return reports;
  }

  /// 对扩展种类作出信任裁决（消费层装载 Mod / 主题时调用）。
  TrustDecision evaluateExtension(ExtensionKind kind) =>
      bootLoader.evaluateExtension(kind);
}
