# `issue/` — 议题 Feature Slice

仓库页 / 议题页拆出的议题相关对话框与子组件所在目录（总纲 §6.1 / `docs/plans/ARCHITECTURE_REORG_PLAN.md`）。

| 文件 | 职责 |
| --- | --- |
| `issue_dialogs.dart` | 议题页共用对话框（标签 / 指派 / 里程碑等）；只依赖公共层，不 import 其它切片 |

约定：

- 本目录内的切片**不得** import `lib/surface/pages/*_page.dart` 私有实现；
  需要跨切片共享的件放 `lib/surface/pages/issue/issue_dialogs.dart` 或公共层；
- 单文件 ≤ 1500 行（`tool/size_audit.py` 硬阈值），≤ 800 行为提醒线；
- 新增文件须在 `tool/arch_audit.py` 的分层矩阵内（`surface` 只依赖 `kernel / platform / surface` + 白名单 `types.dart` / `surface_bridge.dart`）。
