/// L0 内核契约 · **领域结果**（`DomainResult<T>`，总纲 §2.1 / §16 A3）。
///
/// L2 领域层对上层只暴露一种结果形状，避免现在 `null` / 抛异常 / bool 混用：
///
/// - [DomainOk]：成功，带值；
/// - [DomainConflict]：**可预期的业务拒绝**（如冲突、校验拒绝、权限不足），不算异常，
///   不会进 crash 统计，调用方按 `error` 走正常 UI 分支；
/// - [DomainFailed]：执行失败（网络/磁盘/未知），同样带 [OgLError]——上层用
///   `ogLUserError` 或 `error.userKey` 出文案。
///
/// 配套 [guardDomain] 把「旧式抛异常实现」包进结果形状，迁移期可以逐方法切换。
library;

import 'error_model.dart';

/// 领域操作的结果。
sealed class DomainResult<T> {
  const DomainResult();

  /// 是否成功。
  bool get isOk => this is DomainOk<T>;

  /// 成功值（失败为 null）。
  T? get valueOrNull => switch (this) {
        DomainOk<T>(:final T value) => value,
        DomainConflict<T>() || DomainFailed<T>() => null,
      };

  /// 失败对应的错误（成功为 null）。
  OgLError? get errorOrNull => switch (this) {
        DomainOk<T>() => null,
        DomainConflict<T>(:final OgLError error) => error,
        DomainFailed<T>(:final OgLError error) => error,
      };

  /// 分支穷举（编译期保证不漏分支）。
  R when<R>({
    required R Function(T value) ok,
    required R Function(OgLError error) conflict,
    required R Function(OgLError error) failed,
  }) =>
      switch (this) {
        DomainOk<T>(:final T value) => ok(value),
        DomainConflict<T>(:final OgLError error) => conflict(error),
        DomainFailed<T>(:final OgLError error) => failed(error),
      };
}

/// 成功。
final class DomainOk<T> extends DomainResult<T> {
  /// 创建成功结果。
  const DomainOk(this.value);

  /// 成功值。
  final T value;
}

/// 可预期的业务拒绝（不是异常）。
final class DomainConflict<T> extends DomainResult<T> {
  /// 创建业务拒绝结果。
  const DomainConflict(this.error);

  /// 拒绝原因（实现了 [OgLError] 的契约对象）。
  final OgLError error;
}

/// 执行失败（异常被收口为结果）。
final class DomainFailed<T> extends DomainResult<T> {
  /// 创建失败结果。
  const DomainFailed(this.error);

  /// 失败原因。
  final OgLError error;
}

/// 执行阶段**可预期**的失败：由领域层自己用 [DomainConflict] 返回；供 [guardDomain] 的调用方
/// 声明"哪些异常算业务拒绝"。
///
/// 目前默认全部异常归 [DomainFailed]（与旧行为一致：异常不再往上冒），
/// 需要区分时在领域方法里显式 return `DomainConflict`。
Future<DomainResult<T>> guardDomain<T>(
  Future<T> Function() body, {
  String fallbackDomain = 'kernel',
}) async {
  try {
    return DomainOk<T>(await body());
  } on OgLError catch (error) {
    return DomainFailed<T>(error);
  } on Object catch (error) {
    return DomainFailed<T>(_mapError(error, fallbackDomain));
  }
}

/// 同步版 [guardDomain]。
DomainResult<T> guardDomainSync<T>(
  T Function() body, {
  String fallbackDomain = 'kernel',
}) {
  try {
    return DomainOk<T>(body());
  } on OgLError catch (error) {
    return DomainFailed<T>(error);
  } on Object catch (error) {
    return DomainFailed<T>(_mapError(error, fallbackDomain));
  }
}

/// 非 [OgLError] 异常包成契约对象（`userKey` 留空，由 error_presenter 按旧规则兜底分类）。
OgLError _mapError(Object error, String fallbackDomain) {
  if (error is OgLError) {
    return error;
  }
  final OgLErrorDomain d = OgLErrorDomain.fromName(fallbackDomain);
  return OgLPlainError(
    code: 'OGL-${d.tag}-999',
    message: '$error',
    errorDomain: d,
  );
}
