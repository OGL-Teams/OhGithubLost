/// L0.5 契约层 · **Mod API 版本**（ADR-V3-04 · P1-04）。
///
/// 约定：
/// - [OgLModApi.version]：**破坏性契约版本**（整数，只增不减）。删/改已有导出签名、
///   改枚举值、改错误码语义都要 +1，并在 `lib/contract/CONTRACT_CHANGELOG.md` 顶部
///   追加一条 `## vN`；
/// - [OgLModApi.minAppVersion]：能跑该契约版本的最低 App 版本（不高于 `pubspec.yaml`
///   的 `version`，由 `test/contract/api_version_test.dart` 断言）；
/// - 整个 `lib/contract/` 的兼容窗口见 V3 方案 R-09（6 个月）。
///
/// 与 [`kOgLContractVersion`]（`contract_api.dart`，`28.x` 形式的契约面版本串）的分工：
/// 后者是「人读的 App 版本号」，本文件是「Mod 侧的整数契约版本」——两者都不可回退。
///
/// 只依赖 `dart:core`（L0.5 禁止 `dart:io` 与 `package:flutter`）。
library;

/// Mod 可依赖的稳定 API 版本常量。
abstract final class OgLModApi {
  /// 契约版本（破坏性变更 +1；对应 `CONTRACT_CHANGELOG.md` 最新 `## v` 条目）。
  static const int version = 1;

  /// 支持该契约版本的最低 App 版本（语义化 `major.minor.patch`）。
  static const String minAppVersion = '28.0.0';
}
