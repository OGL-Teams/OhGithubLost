/// L0.5 契约层 · 契约总出口（Mod / 外部适配器只从这取类型）。
///
/// 约定：
/// - 本层只依赖 `lib/kernel/`（L0）与自身；`tool/arch_audit.py` 强制；
/// - 版本号变化代表**破坏性变更**，Mod 声明自己需要的版本下限。
library;

import '../kernel/contract/error_model.dart';

export '../kernel/contract/error_model.dart'
    show OgLError, OgLErrorCodeTag, OgLErrorDomain, OgLPlainError;
export 'capability.dart';

/// 契约面版本（语义化；Mod 在清单里声明 `minContract`）。
const String kOgLContractVersion = '28.0.0';

/// 对外暴露的错误域快捷取法（供 Mod 写日志 / 错误上报时使用）。
String ogLContractErrorTag(Object error) =>
    error is OgLError ? error.errorDomain.tag : 'UNKNOWN';
