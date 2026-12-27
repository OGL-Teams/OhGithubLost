/// L0 内核级 · 内核级类型化依赖容器（DI）。
///
/// 设计目标：
/// - **显式**：一切跨模块实例都通过 `resolve` 获得，禁止跨层 `new`；
/// - **封闭**：启动完成后 `seal()` 封存，杜绝运行期偷偷注册；
/// - **可诊断**：支持导出已注册键清单，进入启动报告。
library;

/// 作用域标识（v28.13 批 3-A）：模块级私有服务命名空间。
///
/// 与「层命名空间」（`registerIn('base', ...)` 的 `String scope`）共用
/// [_ServiceKey.scope] 这一个字段，但语义与封存口径不同：
/// - 层命名空间：装配期（`boot` 的 `onRegister`）注册，受全局封存约束；
/// - 模块作用域（[DiScope]）：热挂载模块在 `mount` 时注册，
///   **不受全局封存限制**（见 [KernelDi.registerInScope]），
///   卸载时由 [KernelDi.releaseScope] 整体释放。
///
/// 模块作用域的 id 统一带 `module:` 前缀（[DiScope.forModule]），
/// 层命名空间不得使用该前缀，避免两套命名空间相撞。
class DiScope {
  /// 创建作用域。
  const DiScope(this.id);

  /// 由模块 ID 构造模块作用域（id 形如 `module:base.net`）。
  factory DiScope.forModule(String moduleId) =>
      DiScope('$modulePrefix$moduleId');

  /// 模块作用域 id 前缀。
  static const String modulePrefix = 'module:';

  /// 作用域 id（写入 [_ServiceKey.scope]）。
  final String id;

  @override
  bool operator ==(Object other) => other is DiScope && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => id;
}

/// 依赖容器错误。
class KernelDiError extends Error {
  /// 创建错误。
  KernelDiError(this.message);

  /// 错误说明。
  final String message;

  @override
  String toString() => 'KernelDiError: $message';
}

/// 服务键：`Type` + 可选标签（同类型多实例场景）。
class _ServiceKey {
  /// [scope] 为层命名空间（如 base / domain）；null = 全局键，
  /// 保持既有 register/resolve 调用面完全兼容。
  const _ServiceKey(this.type, this.tag, [this.scope]);

  final Type type;
  final String? tag;
  final String? scope;

  @override
  bool operator ==(Object other) {
    return other is _ServiceKey &&
        other.type == type &&
        other.tag == tag &&
        other.scope == scope;
  }

  @override
  int get hashCode => Object.hash(type, tag, scope);

  @override
  String toString() {
    final String base = tag == null ? '$type' : '$type#$tag';
    return scope == null ? base : '$scope:$base';
  }
}

/// 类型化依赖容器。
class KernelDi {
  final Map<_ServiceKey, Object> _instances = <_ServiceKey, Object>{};
  final Map<_ServiceKey, Object Function(KernelDi di)> _factories =
      <_ServiceKey, Object Function(KernelDi di)>{};

  bool _sealed = false;

  /// 已激活的模块作用域 ID（热挂载 / boot 装配期登记，release 后移除）。
  ///
  /// 模块作用域注册不受全局 `seal()` 限制（热挂载发生在 boot 之后），
  /// 但必须属于内核实际挂载的模块，避免对任意 `DiScope('module:any')`
  /// 寄存服务绕过封存语义。
  final Set<String> _activeScopes = <String>{};

  /// 登记一个已挂载的作用域（由内核在 mount / boot 装配期调用）。
  ///
  /// 返回是否新登记；重复登记是幂等的。
  bool activateScope(String scopeId) => _activeScopes.add(scopeId);

  /// 注销一个已释放的作用域（由内核在 unmount / shutdown 调用）。
  void deactivateScope(String scopeId) => _activeScopes.remove(scopeId);

  /// 作用域是否在册（内核可据此校验注册合法性）。
  bool isScopeActive(String scopeId) => _activeScopes.contains(scopeId);

  /// 容器是否已封存（封存后禁止任何注册行为）。
  bool get isSealed => _sealed;

  /// 注册一个现成实例。
  ///
  /// 默认拒绝覆盖已注册的服务；显式传 `replace: true` 才允许替换。
  void register<T extends Object>(
    T instance, {
    String? tag,
    bool replace = false,
  }) {
    _ensureMutable();
    final key = _ServiceKey(T, tag);
    _ensureAbsent(key, replace: replace);
    _instances[key] = instance;
  }

  /// 注册一个惰性工厂（首次 `resolve` 时创建并缓存）。
  void registerFactory<T extends Object>(
    T Function(KernelDi di) factory, {
    String? tag,
    bool replace = false,
  }) {
    _ensureMutable();
    final key = _ServiceKey(T, tag);
    _ensureAbsent(key, replace: replace);
    _factories[key] = factory;
  }

  /// 正在解析中的工厂键（用于循环依赖检测）。
  final Set<_ServiceKey> _resolving = <_ServiceKey>{};

  /// 解析服务；未注册时抛出 [KernelDiError]。
  T resolve<T extends Object>({String? tag}) {
    final key = _ServiceKey(T, tag);
    return _resolveKey<T>(key, missingMessage: '未注册的服务: $key');
  }

  /// 按服务键解析（实例优先，其次惰性工厂并缓存；[resolve] 与
  /// [resolveInScope] 共用同一套循环依赖检测与类型校验）。
  T _resolveKey<T extends Object>(
    _ServiceKey key, {
    required String missingMessage,
  }) {
    final instance = _instances[key];
    if (instance != null) {
      if (instance is T) {
        return instance;
      }
      // ★ 审计 b4c #30：键**已注册但类型不符**不得再报成"未注册"——
      //   那会让 `contains()/describe()` 说"有"、报错说"没有"，掩盖真实
      //   的类型不匹配（例如 `register<Object>` 后 `resolve<Foo>`）。
      throw KernelDiError(
        '服务类型不匹配: $key（实际 ${instance.runtimeType}，请求 $T）',
      );
    }
    final factory = _factories[key];
    if (factory != null) {
      // ★ 循环依赖检测：工厂在内部 resolve 自己 / A→B→A 会无限递归到
      //   StackOverflowError（无任何可读诊断）。这里记录"正在解析中"，
      //   重复进入同一键立刻抛出可读错误。
      if (!_resolving.add(key)) {
        final String chain = <String>[
          ..._resolving.map((_ServiceKey k) => k.toString()),
        ].join(' -> ');
        throw KernelDiError('检测到循环依赖: $chain');
      }
      try {
        final created = factory(this);
        if (created is! T) {
          throw KernelDiError('工厂返回类型不匹配: $key');
        }
        _instances[key] = created;
        // 工厂使命完成：实例已缓存，移除惰性条目——
        // 否则 describe() 会把同一个键同时列为"实例"和"(factory)"（重复且误导）。
        _factories.remove(key);
        return created;
      } finally {
        _resolving.remove(key);
      }
    }
    throw KernelDiError(missingMessage);
  }

  /// 解析服务；**未注册**时返回 `null`。
  ///
  /// ★ 审计 b4c #30：键已注册但类型不符时抛 [KernelDiError]（不再静默 null）——
  /// 静默 null 会把真实的类型不匹配掩盖成「没注册」。
  T? tryResolve<T extends Object>({String? tag}) {
    final key = _ServiceKey(T, tag);
    if (_instances.containsKey(key) || _factories.containsKey(key)) {
      return resolve<T>(tag: tag);
    }
    return null;
  }

  /// 是否已注册（含惰性工厂）。
  bool contains<T extends Object>({String? tag}) {
    final key = _ServiceKey(T, tag);
    return _instances.containsKey(key) || _factories.containsKey(key);
  }

  /// ★ 层命名空间（批 12）：把服务注册到指定层的私有命名空间，
  ///   跨层不得用 `resolve<T>()` 意外取到——必须显式声明来源层。
  ///   给新代码一条正确的路，并由 describe() 如实列出作用域。
  void registerIn<T extends Object>(
    String scope,
    T instance, {
    String? tag,
    bool replace = false,
  }) {
    _ensureMutable();
    if (scope.isEmpty) {
      throw KernelDiError('层命名空间不能为空');
    }
    // ★ 审计 b1a #8：两套命名空间不得串味——模块作用域 id 统一带 module: 前缀。
    if (scope.startsWith(DiScope.modulePrefix)) {
      throw KernelDiError(
        '层命名空间不得使用模块作用域前缀 ${DiScope.modulePrefix}: $scope',
      );
    }
    final _ServiceKey key = _ServiceKey(T, tag, scope);
    _ensureAbsent(key, replace: replace);
    _instances[key] = instance;
  }

  /// 从指定层命名空间解析；未注册时抛错（不回落到全局键）。
  T resolveFrom<T extends Object>(String scope, {String? tag}) {
    final _ServiceKey key = _ServiceKey(T, tag, scope);
    final Object? instance = _instances[key];
    if (instance != null) {
      if (instance is T) {
        return instance;
      }
      // ★ 审计 b4c #30：已注册但类型不符不再误报「层未注册」。
      throw KernelDiError(
        '服务类型不匹配: $key（实际 ${instance.runtimeType}，请求 $T）',
      );
    }
    throw KernelDiError('层 $scope 未注册服务: $key');
  }

  /// 该层命名空间已注册的服务键清单（启动诊断用）。
  List<String> describeScope(String scope) => <String>[
        for (final _ServiceKey key in _instances.keys)
          if (key.scope == scope) key.toString(),
      ]..sort();

  // ───────────────────────────────────────────────────────────────────────
  // ★ v28.13 批 3-A：模块作用域 DI（热挂载 / 卸载）
  //
  // 不变量：
  // 1. 全局键（scope == null）与层命名空间（registerIn）仍受 `seal()` 约束
  //    ——「启动完成后禁止再注册全局服务」这条既有约束**不放宽**；
  // 2. 模块作用域（DiScope，id 带 `module:` 前缀）**不受全局封存限制**：
  //    热挂载发生在 boot 之后，此时容器已封存，若作用域注册也被封存拦下，
  //    mount 就没有任何合法的服务注册路径；
  // 3. 作用域内的键与全局键互相隔离：`resolve<T>()` 永远看不到作用域实例，
  //    必须用 `resolveInScope(scope, ...)` 显式声明来源作用域；
  // 4. `releaseScope(scope)` 释放该作用域下的全部实例 / 工厂 / 清理回调，
  //    且只动该作用域的键（不误伤全局与其它作用域）。
  // ───────────────────────────────────────────────────────────────────────

  /// 在该作用域销毁时需要执行的清理回调（按登记顺序逆序执行）。
  final Map<String, List<void Function()>> _cleanups =
      <String, List<void Function()>>{};

  /// 校验作用域 id 与在册状态（模块作用域注册的统一前置守卫，b1a #8/#9）。
  void _ensureScoped(DiScope scope) {
    if (!scope.id.startsWith(DiScope.modulePrefix)) {
      throw KernelDiError(
        '模块作用域 id 必须以 ${DiScope.modulePrefix} 开头: ${scope.id}',
      );
    }
    if (!_activeScopes.contains(scope.id)) {
      throw KernelDiError('模块作用域未挂载或已释放: ${scope.id}');
    }
  }

  /// 在模块作用域注册一个现成实例（**不受全局封存限制**）。
  ///
  /// 除封存口径外与 [register] 完全一致（重复拒绝 / `replace`）。
  void registerInScope<T extends Object>(
    DiScope scope,
    T instance, {
    String? tag,
    bool replace = false,
  }) {
    _ensureScoped(scope);
    final _ServiceKey key = _ServiceKey(T, tag, scope.id);
    _ensureAbsent(key, replace: replace);
    _instances[key] = instance;
  }

  /// 在模块作用域注册惰性工厂（**不受全局封存限制**）。
  void registerFactoryInScope<T extends Object>(
    DiScope scope,
    T Function(KernelDi di) factory, {
    String? tag,
    bool replace = false,
  }) {
    _ensureScoped(scope);
    final _ServiceKey key = _ServiceKey(T, tag, scope.id);
    _ensureAbsent(key, replace: replace);
    _factories[key] = factory;
  }

  /// 从模块作用域解析；未注册时抛 [KernelDiError]（不回落到全局键）。
  T resolveInScope<T extends Object>(DiScope scope, {String? tag}) {
    final _ServiceKey key = _ServiceKey(T, tag, scope.id);
    return _resolveKey<T>(
      key,
      missingMessage: '作用域 ${scope.id} 未注册服务: $key',
    );
  }

  /// 从模块作用域解析；未注册时返回 `null`。
  T? tryResolveInScope<T extends Object>(DiScope scope, {String? tag}) {
    final _ServiceKey key = _ServiceKey(T, tag, scope.id);
    if (_instances.containsKey(key) || _factories.containsKey(key)) {
      return _resolveKey<T>(
        key,
        missingMessage: '作用域 ${scope.id} 未注册服务: $key',
      );
    }
    return null;
  }

  /// 该作用域是否已注册（含惰性工厂）。
  bool containsInScope<T extends Object>(DiScope scope, {String? tag}) {
    final _ServiceKey key = _ServiceKey(T, tag, scope.id);
    return _instances.containsKey(key) || _factories.containsKey(key);
  }

  /// 登记作用域清理回调（如关闭 `StreamController` / 释放原生句柄）。
  ///
  /// 不引入反射：容器不认识「可 dispose 的类型」，由调用方在注册期显式登记。
  /// 同样**不受全局封存限制**（与 [registerInScope] 同口径）。
  void registerCleanup(DiScope scope, void Function() cleanup) {
    _ensureScoped(scope);
    final List<void Function()> list =
        _cleanups[scope.id] ??= <void Function()>[];
    list.add(cleanup);
  }

  /// 释放一个作用域的**全部**实例、惰性工厂与清理回调。
  ///
  /// - 清理回调按登记顺序**逆序**执行（后建先毁）；
  /// - ★ 审计 b4c #31：回调在**实例仍可解析**时先跑完（"先关消费者再关生产者"），
  ///   之后再删实例/工厂；此前先删实例 → 回调里读同作用域协作者会拿到
  ///   [KernelDiError]，被吞成一条 warn，清理事实上做不完整；
  /// - 单个回调异常不阻断其余回调：全部跑完后若有异常，汇总抛
  ///   [KernelDiError]（调用方如 `unmount` 会捕获并记 warn，不吞不炸穿）；
  /// - 该作用域之外的键（全局 / 其它作用域 / 层命名空间）不受影响；
  /// - 对空作用域调用是幂等空操作。
  void releaseScope(DiScope scope) {
    // 先摘掉"作用域活着"的标记（回调里不得再注册新的作用域服务），
    // 但实例/工厂保留到回调跑完。
    _activeScopes.remove(scope.id);
    final List<void Function()>? callbacks = _cleanups.remove(scope.id);
    final List<String> errors = <String>[];
    if (callbacks != null && callbacks.isNotEmpty) {
      for (final void Function() cleanup in callbacks.reversed) {
        try {
          cleanup();
        } catch (error) {
          errors.add('$error');
        }
      }
    }
    final List<_ServiceKey> scopedKeys = <_ServiceKey>[
      ..._instances.keys.where((_ServiceKey key) => key.scope == scope.id),
      ..._factories.keys.where((_ServiceKey key) => key.scope == scope.id),
    ];
    for (final _ServiceKey key in scopedKeys) {
      _instances.remove(key);
      _factories.remove(key);
      _resolving.remove(key);
    }
    if (errors.isNotEmpty) {
      throw KernelDiError(
        '作用域 ${scope.id} 释放时清理回调异常: ${errors.join('; ')}',
      );
    }
  }

  /// 清空容器并解除封存（**仅供内核 `shutdown()` 的重启场景**）。
  ///
  /// 不是「解除封存」的通用后门：不带 reset 的 unseal 不存在，
  /// 运行期仍然无法绕过 `seal()` 注册全局服务。
  /// ★ 审计 b1a #11：改为包内私有，内核通过 [resetForShutdown] 调用，
  ///   模块与业务代码不再能拿 `di.reset()` 在运行期解除封存。
  List<String> _reset() {
    // ★ 审计 b4c #32：直接 clear 会**丢掉未执行的清理回调**（关流、释放句柄），
    //   且不留痕。这里先按逆序把待清理回调跑完（此刻实例仍可解析），
    //   再把容器清空；异常汇总返回给调用方（内核侧降成 warn），不吞不炸。
    final List<String> errors = <String>[];
    final List<MapEntry<String, List<void Function()>>> pending =
        _cleanups.entries.toList(growable: false).reversed.toList();
    for (final MapEntry<String, List<void Function()>> entry in pending) {
      for (final void Function() cleanup in entry.value.reversed) {
        try {
          cleanup();
        } catch (error) {
          errors.add('${entry.key}: $error');
        }
      }
    }
    _instances.clear();
    _factories.clear();
    _resolving.clear();
    _cleanups.clear();
    _activeScopes.clear();
    _sealed = false;
    return errors;
  }

  /// 内核 shutdown 重启专用出口（同库 `kernel.dart` 可见，业务层不可见）。
  ///
  /// 返回未能完成的清理回调错误（空列表 = 全部清理成功 / 无待清理项）。
  List<String> resetForShutdown() => _reset();

  /// 封存容器：启动完成后调用，此后任何注册都会抛出异常。
  void seal() {
    _sealed = true;
  }

  /// 导出已注册键清单（按名称排序），用于启动诊断。
  List<String> describe() {
    final keys = <String>{
      ..._instances.keys.map((key) => key.toString()),
      ..._factories.keys.map((key) => '${key.toString()} (factory)'),
    }.toList()
      ..sort();
    return keys;
  }

  void _ensureMutable() {
    if (_sealed) {
      throw KernelDiError('容器已封存，启动完成后禁止再注册服务');
    }
  }

  void _ensureAbsent(_ServiceKey key, {required bool replace}) {
    if (replace) {
      _instances.remove(key);
      _factories.remove(key);
      return;
    }
    if (_instances.containsKey(key) || _factories.containsKey(key)) {
      throw KernelDiError('服务已注册（如需覆盖请显式 replace: true）: $key');
    }
  }
}
