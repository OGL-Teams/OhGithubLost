# `lib/contract/` 契约变更日志

格式：倒序（最新在最上）；每条用 `## vN — YYYY-MM-DD` 开头。
`N` **必须**等于 `OgLModApi.version`（`api_version.dart`），由
`test/contract/api_version_test.dart` 双向断言：常量 ↔ 最新条目。

---

## v1 — 2026-12-24（初版）

契约面首次版本化（ADR-V3-04 / P1-04）。本条目记录 v1 对外稳定面的现状快照：

- **能力表 8 项**（`capability.dart`，`OgLCapabilities`）：
  `storage.read`、`storage.write`、`net.fetch`、`clipboard.read`、`clipboard.write`、
  `log.write`、`ui.slot`、`audio.play`；风险等级 `read` / `write` / `dangerous` 三档
  （`OgLCapabilityRisk`）。
- **错误模型**（`contract_api.dart` 再导出 `kernel/contract/error_model.dart`）：
  `OgLError`（`code` / `errorDomain` / `userKey` / `message`）、`OgLErrorDomain`、
  `OgLErrorCodeTag`、`OgLPlainError`；错误码形如 `OGL-<DOMAIN>-<NNN>`。
- **事件总线导出**：`contract_api.dart` 只导出错误模型与能力表；
  `OgLDomainEvents` 的事件名（`account.switched`、`cache.invalidated`、
  `download.stateChanged`、`settings.changed`、`mod.stateChanged`、`net.healthChanged`）
  为宿主内部契约，Mod 侧只通过能力表声明的订阅通道消费；
  事件负载类型见 `lib/domain/contract/domain_events.dart`（L2，不属本层导出）。
- **版本常量**：新增 `OgLModApi.version = 1`、`OgLModApi.minAppVersion = '28.0.0'`。

### 兼容窗口

- 破坏性变更必须递增 `OgLModApi.version` 并在本文件顶部追加条目；
- 旧版本按 R-09 保留 6 个月兼容窗，删除前需在条目里写明移除版本。
