/// L0 内核级 · **领域事件总线**（架构升级 v2 · §2.2 / 协作协议 §3.3）。
///
/// 用途：跨层「发生了一件事」的通知（不是请求-响应；需要返回值/失败语义的走查询/写入链）。
/// 语义（与 `docs/plans/LAYER_COLLABORATION_SPEC.md` §3.3 一致）：
/// - **同步 fan-out**：`emit` 按注册顺序调用订阅者；订阅者不得阻塞超过 1 帧（重活自行排队）；
/// - **异常隔离**：某个订阅者抛错不会影响其他订阅者，也不会向 `emit` 调用方抛出；
/// - **无重入保护滥用**：订阅者内再次 `emit` 是允许的（递归由调用方保证终止）；
/// - **事件不可变**：`DomainEvent` 字段全 `final`，payload 约定为不可变/JSON 安全的值。
library;

import 'trace.dart';

/// 领域事件（不可变）。[type] 建议用 `domain.subject` 形式，如 `account.switched`。
class DomainEvent {
  DomainEvent({
    required this.type,
    this.payload = const <String, Object?>{},
    this.ts,
    this.traceId,
  });

  /// 事件类型（稳定字符串，见 `docs/EVENT_CODES.md` 的事件表）。
  final String type;

  /// 负载（只放 JSON 安全值：String / num / bool / List / Map / null）。
  final Map<String, Object?> payload;

  /// 发生时间（缺省为构造时刻）。
  final DateTime? ts;

  /// 关联追踪号（可选；由发起方传，日志/诊断可串起来）。
  final String? traceId;

  /// 事件发生时间（兜底 `DateTime.now()`）。
  DateTime get time => ts ?? DateTime.now();

  @override
  String toString() => 'DomainEvent($type, ts=${ts?.toIso8601String()})';
}

/// 事件回调。
typedef DomainEventHandler = void Function(DomainEvent event);

/// 订阅句柄：取消后不再收到事件；重复 [cancel] 安全。
class OgLEventSubscription {
  OgLEventSubscription._(this._bus, this._type, this._handler);

  final EventBus _bus;
  final String _type;
  final DomainEventHandler _handler;
  bool _cancelled = false;

  /// 是否已取消。
  bool get isCancelled => _cancelled;

  /// 取消订阅（幂等）。
  void cancel() {
    if (_cancelled) {
      return;
    }
    _cancelled = true;
    _bus._remove(_type, _handler);
  }
}

/// 轻量同步事件总线（单线程、无异步队列；线程/Isolate 边界由调用方保证）。
class EventBus {
  EventBus({this.onError});

  /// 订阅者异常回调（供诊断/日志接线；默认静默吞掉以免事件风暴）。
  void Function(Object error, StackTrace stack, String type)? onError;

  final Map<String, List<DomainEventHandler>> _handlers =
      <String, List<DomainEventHandler>>{};

  /// 订阅 [type] 事件（[type] 为 `*` 时接收全部事件）。
  OgLEventSubscription on(String type, DomainEventHandler handler) {
    final List<DomainEventHandler> list =
        _handlers.putIfAbsent(type, () => <DomainEventHandler>[]);
    list.add(handler);
    return OgLEventSubscription._(this, type, handler);
  }

  /// 一次性订阅：收到第一条后自动取消。
  OgLEventSubscription once(String type, DomainEventHandler handler) {
    late final OgLEventSubscription sub;
    sub = on(type, (DomainEvent event) {
      sub.cancel();
      handler(event);
    });
    return sub;
  }

  /// 发布事件：同步 fan-out；单个订阅者异常不影响其他订阅者，也不向本方法抛出。
  void emit(DomainEvent event) {
    // 拷贝快照：允许订阅者在回调里取消订阅 / 新增订阅，不影响本轮分发。
    final List<DomainEventHandler> direct = List<DomainEventHandler>.of(
        _handlers[event.type] ?? const <DomainEventHandler>[]);
    final List<DomainEventHandler> all = List<DomainEventHandler>.of(
        _handlers['*'] ?? const <DomainEventHandler>[]);
    for (final DomainEventHandler h in direct) {
      _safeCall(h, event);
    }
    for (final DomainEventHandler h in all) {
      _safeCall(h, event);
    }
  }

  void _safeCall(DomainEventHandler handler, DomainEvent event) {
    try {
      handler(event);
    } on Object catch (error, stack) {
      onError?.call(error, stack, event.type);
    }
  }

  void _remove(String type, DomainEventHandler handler) {
    final List<DomainEventHandler>? list = _handlers[type];
    if (list == null) {
      return;
    }
    list.remove(handler);
    if (list.isEmpty) {
      _handlers.remove(type);
    }
  }

  /// 当前某类型的订阅数（`*` 单独计）。
  int listenerCount(String type) => _handlers[type]?.length ?? 0;

  /// 清空全部订阅（测试 / 切换账号重建时）。
  void clear() => _handlers.clear();
}

/// 进程级默认事件总线（装配根/模块可同时自定义实例；默认用这一条）。
abstract final class OgLDomainBus {
  /// 全局总线实例。
  static final EventBus instance = EventBus();

  /// 便捷：发布一个事件（[payload] 只放 JSON 安全值）。
  static void emit(
    String type, [
    Map<String, Object?> payload = const <String, Object?>{},
  ]) {
    instance.emit(DomainEvent(
      type: type,
      payload: payload,
      traceId: OgLTrace.current,
    ));
  }
}

/// 首批领域事件类型常量（与协作协议 §3.3 一致）。
abstract final class OgLDomainEvents {
  /// 账号切换（含进入/退出游客态）：`{accountId, isGuest}`。
  static const String accountSwitched = 'account.switched';

  /// 缓存失效：`{scope, keys}`。
  static const String cacheInvalidated = 'cache.invalidated';

  /// 下载状态变化：`{taskId, status, progress}`。
  static const String downloadStateChanged = 'download.stateChanged';

  /// 设置变化：`{changedKeys}`。
  static const String settingsChanged = 'settings.changed';

  /// Mod 状态变化：`{modId, state}`。
  static const String modStateChanged = 'mod.stateChanged';

  /// 网络健康变化：`{online, dnsOk, lastError, via}`。
  static const String netHealthChanged = 'net.healthChanged';

  /// 扩展信任裁决告警：`{modId, reason}`（第三方 Mod：放行但必须告警）。
  static const String modTrustWarning = 'mod.trustWarning';
}
