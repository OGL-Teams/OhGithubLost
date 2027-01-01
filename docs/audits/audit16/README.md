# audit16 · 层级功能拟合（结案说明）

> **更新时间 / Last Updated**：2027-01-01　**对应版本 / Version**：v28.14.0

本目录归档 audit16 的层级功能拟合审查结果；报告正文
[`LAYER_FIT_REPORT.md`](LAYER_FIT_REPORT.md) 保持原样（不改写历史报告）。

## 结论与处置

| 项 | 级别 | 处置 |
|---|---|---|
| `modEntryEmitted` 零订阅（Mod `emit` 事件静默丢弃） | P1 | **已修**：`lib/surface/surface_bridge.dart` 补订阅（`OGL-SURFACE-003` 日志）；`docs/EVENT_CODES.md` 订阅列同步 |
| `OgLIssueMd1Row` 死组件 | P3 | **已删**（含 `issue/README.md` 引用） |
| 35 个 `GhApi` 方法无外部调用方 | P2 | **裁决：预备役，不接线**；唯一登记在 [`../../RESERVE_API.md`](../../RESERVE_API.md) |
| `surface_bridge` 直接 import `repo_file_service` | — | 复核后**撤回**：实际走 `DomainBridge.repoFiles`，import 仅为返回类型 |
| 5 个 surface 文件直读 `kernel.dart` 的 `KernelReport` | 观测 | 设计内，后续统一走 `SurfaceBridge.kernelReport`（不列缺陷） |

## 方法学

6 个自动化判定（层间依赖矩阵 / 桥出口消费 / 页面可达 / 设置字段 / 事件闭环 /
GhApi 接线率）由主对话脚本完成，覆盖 296 个 `lib` 文件 / 288 个被导入模块；
不再把 288 个模块切成 20 片派 20 个子代理（排队超限、重复阅读 import）。
该经验已写进 [`../../guides/AUDIT_WORKFLOW.md`](../../guides/AUDIT_WORKFLOW.md) 第十四节。
