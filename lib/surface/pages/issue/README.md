# `issue/` — 议题 Feature Slice

仓库页 / 议题页拆出的议题相关对话框与子组件所在目录（总纲 §6.1 / `docs/plans/ARCHITECTURE_REORG_PLAN.md`）。

| 文件 | 职责 |
| --- | --- |
| `issue_meta.dart` | 元信息构件：相对时间（`ogLIssueRelativeTime`）、MD3 列表行（`OgLIssueMd1Row`）、标签 / 指派人摘要行（`ogLIssueMetaSummaryRow`）、里程碑行（`ogLIssueMilestoneRows`）与 `issue_page` 分片文案 `ogLIssueT` |
| `issue_comments.dart` | 评论区构件：单条评论卡片（`OgLIssueCommentCard`，作者 / 时间 / 自己的标记 / 编辑标记 / 操作入口 + 超长正文折叠展开）与 `kOgLCommentFoldChars` |
| `issue_actions.dart` | AppBar「更多」操作菜单（`ogLIssueOverflowAction`）：菜单项展示 + 动作标识弹出；写操作仍在页面 State 内执行 |
| `issue_dialogs.dart` | 议题页共用对话框（标签 / 指派 / 里程碑等）；只依赖公共层，不 import 其它切片 |

约定：

- 本目录内的切片**不得** import `lib/surface/pages/*_page.dart` 私有实现；
  需要跨切片共享的件放 `lib/surface/pages/issue/issue_dialogs.dart` 或公共层；
- 单文件 ≤ 1500 行（`tool/size_audit.py` 硬阈值），≤ 800 行为提醒线；
- 新增文件须在 `tool/arch_audit.py` 的分层矩阵内（`surface` 只依赖 `kernel / platform / surface` + 白名单 `types.dart` / `surface_bridge.dart`）。
