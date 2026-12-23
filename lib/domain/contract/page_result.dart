/// L2 领域级 · **分页结果值对象**（`PageResult<T>`）。
///
/// 收口各页自造的 `{items, has_next, page}` 结构：领域方法一律返回
/// `PageResult<T>`（或包在 `DomainResult<PageResult<T>>` 里），上层只读四个字段。
///
/// 纯 Dart（只依赖 `dart:core`）。
library;

/// 一页数据。
class PageResult<T> {
  /// 创建分页结果。
  const PageResult({
    this.items = const <Never>[],
    this.nextPage,
    this.hasMore = false,
    this.total,
  });

  /// 空页（`items` 为空、无下一页）。
  const PageResult.empty()
      : items = const <Never>[],
        nextPage = null,
        hasMore = false,
        total = null;

  /// 从列表构造（`nextPage` 缺省即无下一页，`hasMore` 由调用方给或按 `nextPage != null` 推）。
  factory PageResult.fromList(
    List<T> items, {
    int? nextPage,
    bool? hasMore,
    int? total,
  }) =>
      PageResult<T>(
        items: List<T>.unmodifiable(items),
        nextPage: nextPage,
        hasMore: hasMore ?? nextPage != null,
        total: total,
      );

  /// 本页条目（不可变视图）。
  final List<T> items;

  /// 下一页页码（无下一页时为 null）。
  final int? nextPage;

  /// 是否还有下一页。
  final bool hasMore;

  /// 总数（服务端给了才有；否则 null）。
  final int? total;

  /// 本页是否为空。
  bool get isEmpty => items.isEmpty;

  /// 本页条目数。
  int get length => items.length;

  /// 映射条目类型（其它字段原样保留）。
  PageResult<R> map<R>(R Function(T item) convert) => PageResult<R>(
        items: items.map(convert).toList(growable: false),
        nextPage: nextPage,
        hasMore: hasMore,
        total: total,
      );

  @override
  String toString() =>
      'PageResult<$T>(items=${items.length}, nextPage=$nextPage, '
      'hasMore=$hasMore, total=$total)';
}
