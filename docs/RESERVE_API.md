# 预备役 API 登记表 / Reserve API Registry

> 状态 / Status：参考（Reference） · 面向技术人员 / For engineers
> 范围 / Scope：`lib/domain/gh/` 中**已实现、有单测、但当前没有页面/控制器调用**的
> GitHub API 方法。它们是**有意保留的预备役**，不是缺陷，也不要求接线。

> **更新时间 / Last Updated**：2027-01-01　**对应版本 / Version**：v28.14.0

## 1. 为什么保留

项目的既定口径（见 `AGENTS.md` / `V18_REFACTOR_PLAN.md`）：**前端页面可以暂不接线，
但 API 基础要打牢**。这些方法是：域协议已封装好、错误语义已统一、模型已定义、
单测已覆盖，只差一个页面把它们点出来 —— 属于「随时可接」，而非「半成品」。

audit16（层级功能拟合）把 138 个 `GhApi` 方法中 35 个标为「无外部调用方」，
**2027-01-01 主对话裁决：这批就是预备役，不接线、不改动、不从计数里扣**。
本表是它们的唯一登记处，用来把这些方法和「忘了接 / 死代码」区分开：
**凡是本表没有、又在 `lib/domain/gh/` 之外零引用的公开方法，才算遗漏。**

## 2. 清单（35 个）

| 域 | 方法 | 预备用途 |
|---|---|---|
| Pull 详情 | `createPull` · `updatePull` · `closePull` · `reopenPull` · `updatePullBranch` | 新建 / 编辑 / 关闭 / 重开 PR，改 PR 分支 |
| Pull 详情 | `pullCommits` · `pullMergeable` · `pullTimeline` · `checkRuns` · `combinedStatus` · `checkSummaryForRef` | PR 的提交、可合并性、时间线、检查与状态聚合 |
| Pull 评审 | `createPullReview` · `pullReviews` · `pullReviewComments` · `createPullReviewComment` · `requestReviewers` · `removeRequestedReviewers` | 评审提交 / 列表 / 行内评论、索要与撤回评审人 |
| 组织 | `myOrgs` · `orgMembers` · `orgProfile` · `orgRepos` | 组织主页与组织仓库列表 |
| 用户 | `userFollowers` · `userFollowing` | 用户社交关系页 |
| 通知订阅 | `notificationThreadSubscription` · `subscribeNotificationThread` · `unsubscribeNotificationThread` · `repoSettingsSubscription` · `setRepoSubscription` · `deleteRepoSubscription` | 议题 / 仓库的通知订阅开关 |
| 仓库杂项 | `repoForks` · `writeCname` | Fork 列表、Pages CNAME 写入 |
| Issue 指派 | `addIssueAssignees` · `removeIssueAssignee` | 议题指派人增删 |
| 其他 | `workflowRunLogsUrl` · `loadDraft` | Actions 运行日志下载地址、草稿读取 |

合计 **35** 个（逐条来自 `docs/audits/audit16/LAYER_FIT_REPORT.md` §2.2）。

## 3. 纪律

- **不要为了「清零」而接线**：接线要有产品需求驱动；没有需求的，留在这里即可。
- **不要删**：它们有单测与契约，删掉等于把已经打牢的基础推倒重来。
- 新增预备役 API：写清「域 + 方法 + 预备用途」三列，勿只列方法名。
- 从预备役转正（接页面）时：把该行从本表删掉，并在对应页面 PR 里说明入口。
- 本表不进门禁；`tool/` 目前没有对应审计项（audit16 的脚本化判定只报「零引用」，
  归类由人裁决）。
