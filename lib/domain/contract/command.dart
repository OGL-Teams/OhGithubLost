/// L2 领域级 · **命令与查询基类**（协作协议 §4 第 1–4 条）。
///
/// 读写分离：
/// - [OgLCommand]：**写请求**（会改状态）。带可选 [traceId]（由发起方传入，
///   日志 / 诊断可串起来）与 [auditData]（审计字段，只放非敏感结构值）；
///   `toString` **不输出字段值**，避免把 token / 正文打进日志。
/// - [OgLQuery]：**只读查询**。带分页参数与 [fingerprint]（相同语义的查询指纹相同，
///   供缓存 / 去重使用）。
///
/// 纯 Dart（本文件不依赖 Flutter，也不依赖 `lib/contract`）。
library;

/// 写请求基类。
///
/// 约定：
/// - 子类覆写 [auditData] 时**只放非敏感字段**（id / 路径 / 状态枚举等），
///   不得放 token、正文、完整 URL 查询串；
/// - [toString] 固定脱敏（只输出类型名与 traceId），任何子类都不需要也不应该覆写它去打印字段。
abstract class OgLCommand<T> {
  /// 创建写请求。
  const OgLCommand({this.traceId});

  /// 追踪号（可选；缺省由调用方/内核在派发前补）。
  final String? traceId;

  /// 命令名（审计 / 日志用，默认取运行时类型名）。
  String get commandName => runtimeType.toString();

  /// 审计字段（默认空；子类覆写为**非敏感**结构字段）。
  Map<String, Object?> auditData() => const <String, Object?>{};

  /// 幂等键（默认由命令名与 [auditData] 的可 JSON 化值派生；子类可按需覆写）。
  String get idempotencyKey {
    final Map<String, Object?> data = auditData();
    if (data.isEmpty) {
      return commandName;
    }
    final List<String> keys = data.keys.toList()..sort();
    final List<String> parts = <String>[
      for (final String k in keys) '$k=${_stable(data[k])}',
    ];
    return '$commandName|${parts.join('&')}';
  }

  /// 脱敏描述：**只含类型名与 traceId**，不含任何字段值。
  @override
  String toString() => '$commandName(traceId=${traceId ?? '-'})';
}

/// 只读查询基类。
///
/// 查询不得改状态；分页参数统一在这里，避免各页自造 `page` / `perPage`。
abstract class OgLQuery<T> {
  /// 创建查询。
  const OgLQuery({this.refresh = false, this.page = 1, this.perPage = 30});

  /// 是否强制刷新（忽略缓存）。
  final bool refresh;

  /// 页码（从 1 起）。
  final int page;

  /// 每页条数。
  final int perPage;

  /// 查询指纹：语义相同的查询得到相同值（供缓存键 / 去重 / 防抖比较）。
  ///
  /// 默认按运行时类型与 [page] / [perPage] / [refresh] 计算；带筛选条件的子类应覆写。
  int get fingerprint => Object.hash(runtimeType, refresh, page, perPage);

  /// 脱敏描述（只含类型名与分页参数）。
  @override
  String toString() =>
      '${runtimeType.toString()}(page=$page, perPage=$perPage, refresh=$refresh)';
}

/// 把审计值压成稳定字符串（只处理 JSON 安全值；其它类型退化为类型名，不输出内容）。
String _stable(Object? value) {
  if (value == null || value is num || value is bool) {
    return '$value';
  }
  if (value is String) {
    return value.length <= 64 ? value : '${value.substring(0, 64)}...';
  }
  if (value is Iterable<Object?>) {
    return '[${value.map(_stable).join(',')}]';
  }
  if (value is Map<Object?, Object?>) {
    final List<Object?> keys = value.keys.toList()
      ..sort((Object? a, Object? b) => '$a'.compareTo('$b'));
    final List<String> parts = <String>[
      for (final Object? k in keys) '$k=${_stable(value[k])}',
    ];
    return '{${parts.join(',')}}';
  }
  if (value is Enum) {
    return '${value.name}';
  }
  return '<${value.runtimeType}>';
}
