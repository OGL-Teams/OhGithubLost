/// L0 内核级 · **统一错误模型**（架构升级 v2 · §2.2）。
///
/// 目标：全项目的错误只分两类——
/// - **业务可预期失败**：用 `DomainResult`（domain 层，见 `archive/plans/LAYER_COLLABORATION_SPEC.md` §4）表达；
/// - **异常 / 错误对象**：实现 [OgLError]，让上层不需要 `switch` 具体异常类型就能
///   拿到稳定错误码、本地化键、可重试性与（脱敏后的）结构化详情。
///
/// 约定：
/// - [code] 形如 `OGL-GH-401` / `OGL-DNS-409` / `OGL-MOD-201`（`docs/EVENT_CODES.md` 登记）；
/// - [userKey] 是 i18n 键（`errorNetwork` 等），由 `ogLUserError` 统一本地化；
/// - [data] 只放可脱敏的结构化细节，**不得**含 token / 完整 URL 查询串 / 文件绝对路径；
/// - [message] 只进日志，不直接展示给用户。
library;

/// 错误所属域（与 `lib/` 分层目录一致，便于按域聚合诊断与门禁）。
enum OgLErrorDomain {
  /// GitHub API / 认证 / 仓库文件。
  gh('GH'),

  /// 网络传输 / DNS / TLS。
  net('NET'),

  /// 磁盘 / 缓存 / 草稿 / 存储。
  disk('DISK'),

  /// 下载与任务（ix）。
  ix('IX'),

  /// 系统信息与访问守门（sys）。
  sys('SYS'),

  /// 展示层（页面 / 交互）。
  ui('UI'),

  /// Mod 宿主与权限网关。
  mod('MOD'),

  /// 内核（启动 / 模块 / DI）。
  kernel('KERNEL'),

  /// 未知域（兜底，不应长期存在）。
  unknown('UNKNOWN');

  const OgLErrorDomain(this.tag);

  /// 错误码里的域段（`OGL-<tag>-<NNN>`）。
  final String tag;

  /// 由错误码前缀反推域（如 `OGL-GH-401` → [gh]）；未知返回 [unknown]。
  static OgLErrorDomain fromCode(String code) {
    final List<String> parts = code.split('-');
    if (parts.length >= 3 && parts[0] == 'OGL') {
      for (final OgLErrorDomain d in OgLErrorDomain.values) {
        if (d.tag == parts[1]) {
          return d;
        }
      }
    }
    return OgLErrorDomain.unknown;
  }

  /// 由域名（小写目录名）解析；未知返回 [unknown]。
  static OgLErrorDomain fromName(String? name) {
    for (final OgLErrorDomain d in OgLErrorDomain.values) {
      if (d.name == name) {
        return d;
      }
    }
    return OgLErrorDomain.unknown;
  }
}

/// 统一错误契约：任何层抛出的「可预期异常」都应实现本接口。
///
/// 实现者通常直接 `with OgLErrorMixin`（见下）并覆盖 [code]/[message] 等字段。
abstract class OgLError implements Exception {
  /// 稳定错误码：`OGL-<域>-<编号>`（如 `OGL-GH-401`）。
  String get code;

  /// 错误所属域。
  OgLErrorDomain get errorDomain;

  /// 面向用户的 i18n 键（如 `errorNetwork`）；空串表示由调用方兜底。
  String get userKey;

  /// 是否值得重试（网络抖动 / 5xx / 限流冷却后）；业务拒绝为 false。
  bool get retryable;

  /// 原始消息（只进日志，不直接展示给用户）。
  String get message;

  /// 结构化详情（脱敏后；可为 null）。
  Map<String, Object?>? get data;
}

/// 便捷：错误码里的域段（`OGL-GH-401` → `GH`）。
///
/// 用扩展而不是接口成员——`implements OgLError` 的实现者不必重复实现它。
extension OgLErrorCodeTag on OgLError {
  /// 错误码里的域段。
  String get codeTag => errorDomain.tag;
}

/// 为 [OgLError] 实现者提供默认实现的 mixin（只需覆盖构造参数与少量 getter）。
mixin OgLErrorMixin implements OgLError {
  @override
  bool get retryable => false;

  @override
  Map<String, Object?>? get data => null;

  @override
  String get userKey => '';

  @override
  String toString() => '$code(${errorDomain.name}): $message';
}

/// 通用实现：给「暂无专属异常类」的场景一个符合契约的载体。
///
/// 新代码优先用带语义的专属异常类（如 `GhRateLimitException`），再逐步收敛。
class OgLPlainError with OgLErrorMixin implements OgLError {
  OgLPlainError({
    required this.code,
    required this.message,
    this.errorDomain = OgLErrorDomain.unknown,
    String userKey = '',
    this.retryable = false,
    this.data,
  }) : _userKey = userKey;

  @override
  final String code;

  @override
  final String message;

  @override
  final OgLErrorDomain errorDomain;

  @override
  final bool retryable;

  @override
  final Map<String, Object?>? data;

  final String _userKey;

  @override
  String get userKey => _userKey;
}

/// `Object` → [OgLError] 的安全转换（不是 [OgLError] 时返回 null）。
OgLError? ogLAsOgLError(Object? error) => error is OgLError ? error : null;

/// 是否实现了统一错误契约。
bool ogLIsOgLError(Object? error) => error is OgLError;

/// 取错误码（非 [OgLError] 返回 null）。
String? ogLErrorCode(Object? error) => error is OgLError ? error.code : null;

/// 取本地化键（非 [OgLError] 或未声明时返回 null）。
String? ogLErrorUserKey(Object? error) {
  if (error is OgLError && error.userKey.isNotEmpty) {
    return error.userKey;
  }
  return null;
}
