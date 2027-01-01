# audit16 · 层级功能拟合审查报告（主对话自做，脚本 + 定点读）

时间：2026-12-28 23:4x　仓库：`/root/OhGithubLost`（HEAD `0e09f3f0`，工作区干净）
方法：不派 20 个子代理，改用 **6 个自动化判定 + 定点复读** 覆盖 288 个被导入模块 / 296 个 `lib` 文件。

## 0. 覆盖率与判定口径

| 检查 | 口径 | 覆盖 |
|---|---|---|
| 层间依赖矩阵 | 解析全部 `import`（1797 行 / 542 唯一目标 / 288 内部模块） | 296 文件 |
| 桥出口消费 | `SurfaceBridge` 61 个公开成员在 `lib/surface/**` 的引用 | 61 成员 |
| 页面可达性 | `lib/surface/pages/**` 全部 Widget 类的外部引用 | 全部页面类 |
| 领域事件闭环 | `OgLDomainEvents` 8 个常量：发射点 vs `.on(` 订阅 | 8/8 |
| 设置项闭环 | `OgLSettings` 42 个字段在 `settings.dart` 之外的读取点 | 42/42 |
| API 接线率 | `GhApi` 138 个公开方法在 `lib/domain/gh/` 之外的调用方 | 138/138 |

## 1. 结论速览

- **层级依赖合规**：`surface` 不直接 import `domain`（`surface_bridge.dart` 除外，且仅 1 处）；`domain` 只碰 `base`/`kernel`；`base` 只碰 `kernel` 与 1 处 `platform`（`app_dirs.dart`，arch_audit 白名单内）。**未发现逆向依赖**。
- **桥出口**：61 个成员里外部 0 引用的只有 6 个，其中 4 个是 `OgLModule` 生命周期（`onRegister`/`onStart`/`descriptor`）与内部实现（`KvSettingsPersistence`），真正可疑的 1 个（`clearRepositoryCache`）在桥内被 `clearAllCaches` 调用 → **桥接线完整**。
- **页面可达性**：全部页面/弹层被至少 1 处引用；唯一 0 引用是 `OgLIssueMd1Row`（issue_meta.dart，死组件，P3）。
- **设置项**：42 个字段都被读取（`releaseProxyChannels` 只在 settings.dart 内序列化/反序列化，页面通过总开关 + `releaseProxySelectedId` 驱动；非死字段）。
- **领域事件**：7/8 有订阅者；**1 个零订阅**（见 2.1）。
- **API 接线率**：138 个 `GhApi` 方法中 **35 个在 `domain/gh` 之外 0 引用**（25.4%），见 2.2。

## 2. 缺陷表

| # | 位置 | 现象与证据 | 影响 | 级别 | 建议 |
|---|---|---|---|---|---|
| 1 | `lib/mod/mod_sandbox.dart:733`（发射）；全仓 `.on(OgLDomainEvents.modEntryEmitted)` = **0 处** | 第三方 Mod 的 `emit` 指令会 `OgLDomainBus.emit(modEntryEmitted, …)`，但装配根（`surface_bridge.dart` 事件订阅段）没有订阅者；`docs/EVENT_CODES.md:30` 已登记该事件 | Mod 主动上报的事件**静默丢弃**（无日志、无通知、无消费路径）＝半接入 | **P1（功能未闭环）** | ① 在 `SurfaceLayerModule.onRegister` 订阅 → 写 `OgLAppLog`（info）；② 若暂不消费，在 `emit` 处降级为只落日志并在事件码表注明"仅诊断"。再给 event_bus 补口径：新事件必须先有订阅者或标注"仅诊断" |
| 2 | `lib/domain/gh/api/*.dart`（35 个方法） | 见 §2.2 清单 | 138 个 API 入口里 35 个只有定义与单测，没有任何页面/控制器调用 | P2 | 落一份「已实现未接线 API 清单」标注预期入口（PR 详情页 / 组织页 / 通知订阅开关）；接线时对照 |
| 3 | ~~`lib/surface/surface_bridge.dart:31,576`~~ **（复核后撤回）** | 复核：`RepoFileService get repoFiles => domain.repoFiles;` 实际走的是 `DomainBridge.repoFiles`（`lib/domain/domain_bridge.dart:108`），import 仅是取返回类型 → 不构成绕过 | 无 | — | 无需改 |
| 4 | `lib/surface/pages/issue/issue_meta.dart:54` | `OgLIssueMd1Row` 全仓 0 引用 | 死组件 | P3 | **已修**：删除该类并同步 issue/README.md |
| 5 | 观测 | 5 个 surface 文件直接 import `lib/kernel/kernel.dart` 读 `KernelReport` | 设计内；建议统一走 `SurfaceBridge.kernelReport` | P3 | 后续统一 |

## 2.2 已实现但无外部调用方的 GhApi 方法（35）

```
addIssueAssignees, checkRuns, checkSummaryForRef, closePull, combinedStatus,
createPull, createPullReview, createPullReviewComment, deleteRepoSubscription,
loadDraft, myOrgs, notificationThreadSubscription, orgMembers, orgProfile,
orgRepos, pullCommits, pullMergeable, pullReviewComments, pullReviews,
pullTimeline, removeIssueAssignee, removeRequestedReviewers, reopenPull,
repoForks, repoSettingsSubscription, requestReviewers, setRepoSubscription,
subscribeNotificationThread, unsubscribeNotificationThread, updatePull,
updatePullBranch, userFollowers, userFollowing, workflowRunLogsUrl, writeCname
```

## 3. 已核实无缺陷（避免误报）

- `OgLDomainEvents` 其余 7 个（accountSwitched / cacheInvalidated / downloadStateChanged / settingsChanged / modStateChanged / netHealthChanged / modTrustWarning）各有 1 处 `.on(` 订阅 ✅。
- `BaseLayerModule` / `GhModule` / `SysModule` / `IxModule` / `DiskModule` / `NetModule` / `SurfaceLayerModule` / `ModLayerModule` 均在同一文件的 `*LayerModules()` 列表内被引用（"外部 0 引用"是口径假阳性）。
- `OgLAsyncSection`、`AnimatedBlur`、`OGThemeCompiler`、`OgLTitleBar` 等"本文件内引用"的公开符号：同文件内被构造/属桌面预留，未判缺陷。
- 页面 0 可达只有 1 个（#4）；`OgLLicensePage` 有 2 处引用正常。

## 4. 计数

| 项 | 值 |
|---|---|
| 覆盖文件 / 被导入模块 | 296 / 288 |
| 缺陷 | **4**（P1×1，P2×1，P3×2）+ 1 条观测 |
| 已核实无缺陷的检查面 | 6 项 |

## 5. 已修 / 下一步

1. **已修 #1**：`surface_bridge.dart` 新增 `modEntryEmitted` 订阅（落 `OGL-SURFACE-003` info 日志）；`docs/EVENT_CODES.md` 三条 mod.* 事件的订阅列与 §5 缺口一同步更新。
2. **已修 #4**：删除死组件 `OgLIssueMd1Row`。
3. 待办 #2：落「已实现未接线 API 清单」到文档（35 个方法）。
4. 流程反思：20 个子代理切分对**逐文件长文审查**有效；对"层间拟合"这类**跨文件结构判定**性价比低——脚本 2 分钟覆盖 296 文件，子代理只适合在脚本标出的可疑点上深挖。
