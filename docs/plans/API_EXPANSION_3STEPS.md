# 三步规划：层级通信收口 → API 端点打桩 → 用户主页与搜索接线

> 2026-12-19 制定。来源：60/61/62 号审查 + 用户要求（层级通信先理清、60 号未实现端点全部打桩、
> 用户搜索与个人主页薄弱、架构宁可多分一层不可偷懒）。

---

## 总览

| 步 | 主题 | 目标 | 产出 |
| --- | --- | --- | --- |
| **第一步** | **层级通信规范化** | 让「页面 → 门面 → 域 → 底座」的通信契约有文档、有门禁、有稳定形状；`SurfaceBridge` 从上帝门面拆出子门面 | `docs/ARCHITECTURE_COM.md`、门禁更新、`SurfaceBridge` 拆分 |
| **第二步** | **API 端点打桩（全部缺口）** | 60 号报告 67 个 ❌ + 7 个 ⚠️ 全部有方法：真实调用 + 测试；按域开新 `part` | `gh_api_pulls/notifications/checks/milestones/users/orgs/orgs…` 等 part + `gh_write_endpoints_test` 补齐 |
| **第三步** | **接线：用户主页 + 用户搜索 + 新端点 UI 入口** | 个人主页（仓库/贡献度/关注）、搜索页用户搜索、PR 页评审/合并/checks、通知已读、仓库信息条 | 新 `user_page.dart`、`search_page` 扩档、`pull_page` 扩展、`repo_page` 头部信息等 |

原则（贯穿三步）：

1. **分层方向不改**：`surface → domain → base → kernel`，`platform → kernel`。页面只经 `SurfaceBridge` 与 `types.dart`。
2. **宁可多分一层**：新域一律开**新 part/mixin**（不往 `gh_api.dart` 或 `gh_api_issues.dart` 堆）；
   `SurfaceBridge` 的方法按职责切子门面（`downloads` / `netSettings` / `storage` / `gh`）。
3. **每个新端点必配测试**（method+path+body 断言），走 `test/domain/gh_write_endpoints_test.dart` 惯例。
4. **只读端点要进 `ttlForPath` 白名单**；写后 `invalidateReadCache()`。
5. **文案全部走 i18n**（zh 分片 + 29 语言 key 集一致 + `OgLI18n.pages` 清单）。
6. **门禁优先于代码**：先补门禁（本步已部分做：R8/R9、多引号、size 目标）再写新码，防回涨。

---

## 第一步：层级通信规范化

### 现状（审查结论）

- 依赖方向 0 违例（layer_audit 203 文件；自建 import 图复核 0 越界）。
- 三个"合法性例外"：`domain/domain_bridge.dart`、`surface/surface_bridge.dart`、`surface/types.dart`（ALLOW 白名单）。
- `SurfaceBridge` 52 公开方法、848 行：设置落盘、DNS、加速、下载代理、主题编译全塞一起（V3）。
- `DomainBridge` 12 字段：auth/api/client/session/tasks/notifications/sysInfo/sysAccess/downloads/actionLogs/presign/repoFiles。
- 页面 → `widget.surface.domain.api.*`：rg 实测 125 处直接拿 `GhApi`。

### 通信契约（本次定稿）

```
L3 页面 ──> SurfaceBridge（唯一入口）
              ├─ settings : OgLSettingsController
              ├─ domain   : DomainBridge          (L2 门面)
              │    ├─ api      : GhApi            (端点：… with 各域 mixin)
              │    ├─ auth     : GhAuthService
              │    ├─ client   : GhClient
              │    ├─ repoFiles: RepoFileService
              │    ├─ downloads: IxDownloadManager
              │    ├─ actionLogs / presign / session / tasks / notifications / sysInfo / sysAccess
              │    └─ (新) users : GhUserService  (第三步加)
              ├─ (新) downloads / netSettings / storage 子门面（本步拆）
              └─ (新) themeFor（本步评估移出）
```

规则：
- **页面不得 import domain/**（layer_audit 拦）；需要 DTO 走 `types.dart`（`export … hide/show` 白名单）。
- **门面只出 DTO/服务接口**；不暴露实现字段（现 4 个 L1 字段已登记 legacy，不新增）。
- **新域端点**：加 `part 'gh_api_<domain>.dart'` + `mixin GhApi<Domain>Mixin on GhApiBase`，
  并在 `class GhApi extends GhApiBase with …` 的 `with` 列表加一行。`GhApiBase.client` 可见。
- **读写约定**：读走 `_isAbsentStatus` 折 404/409/422；写走 `client.send(GhRequest(method: …))`；
  `ttlForPath` 白名单决定是否缓存；写后 `invalidateReadCache()`。
- **状态通知**：`GhApi` 不持有 UI；页面用 `AsyncController`/`PagedController` 包读取；
  跨页数据变更用 `draftChanged` 类 Listenable 或 `SurfaceBridge` 暴露的 Listenable。

### 本步动作清单

- [x] `docs/ARCHITECTURE_COM.md`（层级通信契约文档）
- [x] `SurfaceBridge` 拆子门面（页面调用点不变，桥保留同名方法转发）
  - `surface/facade/downloads_facade.dart`（下载能力，闭包注入）
  - `surface/facade/net_settings_facade.dart`（DNS/加速/代理）
  - `surface/facade/storage_facade.dart`（落盘/SAF/可用性）
- [x] `themeFor` 移到 `controller/theme_compiler.dart`（`ogLThemeCompiler`；桥转发）
- [x] `gh_api.dart` 主文件瘦身：`CacheRemote` 实现拆 `part 'gh_api_cache_remote.dart'`（1244→1127）
- [x] 门禁：`surface_audit` R8/R9 + 多引号/条件 import（已加）、`facade_audit` bridge 方法数上限 52（已加）、
      `size_audit` 基线带目标（已加）
- [x] 未来目录骨架：`pages/repo/`、`pages/settings/`（带 README）
- [ ] 后续（仍在第一步内、可独立做）：把 `SurfaceBridge` 的兼容转发标 `@deprecated`，
      页面改走子门面后逐项删除（方法数从 52 往下走）

---

## 第二步：API 端点打桩（60 号报告全部 ❌/⚠️）

按域开新 part。每个方法：`client.send(GhRequest(method: NetMethod.post|patch|put|delete, path: …))` 或 `getObject/getList`。

### 新 part 规划

| 新文件 | mixin | 端点（方法 + 路径） | 备注 |
| --- | --- | --- | --- |
| `gh_api_pulls.dart` | `GhApiPullsMixin` | `GET /repos/{o}/{r}/pulls/{n}`、`GET …/pulls/{n}/files`（迁来）、`GET …/pulls`（迁来）、`PATCH …/pulls/{n}`、`PUT …/pulls/{n}/merge`、`GET …/pulls/{n}/merge`、`POST …/pulls`、`GET/POST/DELETE …/pulls/{n}/requested_reviewers`、`GET/POST …/pulls/{n}/reviews`、`GET/POST …/pulls/{n}/comments`、`GET …/pulls/{n}/commits`、`POST …/pulls/{n}/update-branch` | PR 全链路 |
| `gh_api_notifications.dart` | `GhApiNotificationsMixin` | `GET /notifications`（迁来）、`PUT /notifications`、`PUT /notifications/threads/{id}`、`GET/PUT/DELETE /notifications/threads/{id}/subscription` | 通知已读/订阅 |
| `gh_api_checks.dart` | `GhApiChecksMixin` | `GET /repos/{o}/{r}/commits/{ref}/check-runs`、`GET …/commits/{ref}/status`、`GET …/actions/runs/{id}/jobs/{job_id}/check-runs` | CI 状态 |
| `gh_api_milestones.dart` | `GhApiMilestonesMixin` | `GET/POST /repos/{o}/{r}/milestones`、`PATCH/DELETE …/milestones/{n}` | 里程碑 |
| `gh_api_users.dart` | `GhApiUsersMixin` | `GET /users/{u}`、`GET /users/{u}/followers`、`GET /users/{u}/following`、`PUT/DELETE /user/following/{u}`、`GET /users/{u}/repos`（迁来）、`GET /user/orgs`、`GET /orgs/{o}`、`GET /orgs/{o}/members` | **用户/组织（第三步主页的基础）** |
| `gh_api_repos_meta.dart` | `GhApiRepoMetaMixin` | `GET …/languages`、`GET …/contributors`、`GET …/topics`、`GET …/license`、`GET …/forks`、`GET …/stargazers`、`GET …/subscribers`、`GET/PUT/DELETE …/subscription`、`GET …/collaborators`、`PUT/DELETE …/collaborators/{u}`、`GET …/hooks`、`GET …/branches/{b}/protection` | 仓库信息/社交 |
| `gh_api_search.dart`（扩） | `GhApiSearchMixin` | `GET /search/users`、`GET /search/commits`、`GET /search/topics` | 搜索扩档 |
| `gh_api_issues.dart`（扩） | `GhApiIssuesMixin` | `GET …/issues/{n}`、`POST/DELETE …/issues/{n}/assignees`、`GET …/assignees`、`GET …/issues/{n}/timeline` | 补 issue |
| `gh_api_gists.dart`（从 issues 迁） | `GhApiGistsMixin` | gists CRUD + `GET/POST /gists/{id}/comments`、`POST /gists/{id}/forks` | 拆域 |
| `gh_api_actions.dart`（从 issues 迁） | `GhApiActionsMixin` | actions 全套 + `GET …/runs/{id}/timing`、`GET …/runs/{id}/attempts/{n}`、`DELETE …/artifacts/{id}` | 拆域 |
| `gh_api_releases.dart`（扩） | — | `GET …/releases/tags/{tag}`、`GET …/releases/{id}/assets`、`POST …/releases/{id}/assets`（bytesBody） | 资产上传需 `GhRequest.bytesBody` |

> 迁移 `gh_api_issues.dart` 里的 pulls/gists/actions 到独立 part：**只移动，不改符号名**；`with` 列表加新 mixin。

### 测试

- 每条新端点进 `test/domain/gh_write_endpoints_test.dart`（方法+路径+body 断言）或只读测试。
- `gh_absent_test.dart` 的 404/409/422 折空语义自动生效。

### 模型

- 新 DTO 放新文件 `gh_models_<domain>.dart`（`part` 进 `gh_models.dart` 或直接独立 export），不再往 `gh_models.dart` 堆。

---

## 第三步：接线 —— 用户主页 + 用户搜索 + 新端点入口

### 用户主页（新 `user_page.dart`）

- 入口：issue/PR/commit 作者、repo owner、issue 指派人、关注列表、搜索用户结果点击。
- 内容：`GET /users/{u}`（名称/头像/bio/公司/位置/博客/followers/following）、
  `GET /users/{u}/repos`（仓库列表 + 贡献度：`GET /users/{u}/repos?sort=updated` 或 `/users/{u}/events` 聚合）、
  `GET /users/{u}/followers` + `following`、关注/取关按钮（`PUT/DELETE /user/following/{u}`）。
- 贡献度：可先列「最近公开事件 / 仓库 star 总和 / 语言分布」用 `search/repos?q=user:{u}` 或 `/users/{u}/repos` 聚合。

### 用户搜索（`search_page` 扩档）

- `_mode` 2 档 → 4 档（仓库/代码/**用户**/提交）或加"用户" chip。
- `GET /search/users` → 用户结果列表（头像/名称/简介）→ 点进 `user_page`。
- 发现页加"用户"入口（可选）。

### 其余接线（按 60 号 P0/P1）

- PR 页：详情/评论/评审/合并/关闭/ reviewers / checks 徽标（`pull_page` 扩展 + `get /pulls/{n}` 详情 + `status` 徽标）。
- 通知：已读/全部已读（`search_page` 动态 Tab 每行 ✓ + 右上全部已读）。
- 仓库页：语言条/贡献者头像/星标/关注按钮（`/languages` `/contributors` `/subscription`）。
- 议题：指派人 sheet 用 `GET /assignees` 搜索；`POST/DELETE assignees` 单加单删。
- 里程碑：issue 筛选 chip。

---

## 执行顺序（马上开始）

1. 第一步的 SurfaceBridge 拆子门面 + themeFor 移出（独立提交，CI 绿）。
2. 第二步：按域开新 part（用户/组织 → 仓库元数据 → PR → checks → 通知 → milestones → search 扩 → issues 补 → 迁移 gists/actions），每 part 一个提交。
3. 第三步：`user_page.dart` + 用户搜索 + PR/通知/仓库信息接线。

> 门禁随时跑：`layer_audit` / `surface_audit` / `contract_audit` / `facade_audit` / `size_audit` /
> `i18n_key_audit` / `i18n_scan --check` / `dart format` / `dart_syntax_audit`。

---

## 附：面向未来的目标目录结构（现在就分好，空目录先留着）

> 原则：**目录结构就是下次修改时的落脚点**。现在建好（即使里面只有 README 或空），
> 未来直接往里加文件，不再「临到要做才重构现有代码」。

### domain（L2）

```
lib/domain/
├── domain_bridge.dart              # 装配根（唯一跨层入口）
├── gh/                             # GitHub 域：端点封装 / 模型 / 认证
│   ├── gh_api.dart                 # GhApiBase + GhApi 组合（主文件只留骨架，目标 ≤400）
│   ├── gh_api_cache_remote.dart    # CacheRemote 实现（D1–D9 端点面）
│   ├── gh_api_auth.dart            # auth: /user, /rate_limit
│   ├── gh_api_repos.dart           # repos 元数据 + CRUD + star/fork/transfer
│   ├── gh_api_repos_meta.dart      # (空→下一步) languages/contributors/license/topics/forks/stargazers/subscribers/subscription/collaborators/hooks/protection
│   ├── gh_api_issues.dart          # issues + comments + labels + lock + assignees
│   ├── gh_api_pulls.dart           # (下一步) pulls + reviews + merge + requested_reviewers + timeline
│   ├── gh_api_checks.dart          # (下一步) check-runs / status / check suites
│   ├── gh_api_milestones.dart      # (下一步) milestones CRUD
│   ├── gh_api_actions.dart         # (下一步) actions 从 issues 迁出
│   ├── gh_api_gists.dart           # (下一步) gists 从 issues 迁出 + comments/forks
│   ├── gh_api_notifications.dart   # (下一步) notifications + 已读 + subscription
│   ├── gh_api_users.dart           # (下一步) users + followers/following + orgs + members
│   ├── gh_api_search.dart          # search repos/issues/code/users/commits/topics
│   ├── gh_api_releases.dart        # releases CRUD + assets
│   ├── gh_api_commits.dart         # commits + compare
│   ├── gh_api_pages.dart           # pages
│   ├── gh_api_drafts.dart          # 本地草稿（非 HTTP）
│   ├── gh_models.dart              # DTO 根
│   ├── gh_models_<domain>.dart     # (未来) 按域拆 DTO：gh_models_pulls.dart / gh_models_users.dart …
│   ├── gh_auth.dart / gh_oauth*.dart
│   ├── gh_client.dart              # 限流/并发/分页/缓存门
│   ├── gh_read_cache.dart / gh_draft.dart
│   └── repo_file_service.dart (+ repo_file_types.dart)
├── ix/                             # 交叉：下载 / 预签名 / 会话 / 任务 / 通知
├── sys/                            # 设备信息 / 权限
└── (未来) users/                   # (可选) 用户域服务：GhUserService（主页聚合/贡献度）
```

### surface（L3）

```
lib/surface/
├── surface_bridge.dart             # 装配根（只留组合；方法转发子门面）
├── types.dart                      # 类型门面（export hide/show）
├── settings.dart                   # 设置模型 + 控制器
├── facade/                         # ★ 子门面（已建）
│   ├── downloads_facade.dart
│   ├── net_settings_facade.dart
│   ├── storage_facade.dart
│   ├── (未来) gh_facade.dart       # 给页面的「只读数据门面」：users/profile/repo-meta…
│   └── (未来) notify_facade.dart   # 通知（GitHub 通知 vs 本机日志）门面
├── controller/                     # 交互控制器（无 UI 实现）
│   ├── async_controller.dart / paged_controller.dart / notifier.dart / notice_center.dart
│   ├── theme_compiler.dart         # ★ 主题编译
│   ├── haptics.dart                # ★ 触觉/退出通道
│   ├── (未来) user_controller.dart # 用户主页聚合（repo 列表 / 贡献度 / 关注）
│   └── …
├── view/
│   ├── theme.dart / og_l_app_bar.dart / refresh_indicator.dart
│   ├── async/ motion/ tokens/ widgets/ shell/
│   └── (未来) widgets/users/       # 用户头像行 / 用户卡 / 贡献度条
└── pages/
    ├── (现有 32 页)
    ├── (下一步) user_page.dart     # ★ 个人主页（仓库 / 贡献度 / 关注）
    ├── (下一步) repo/              # ★ 仓库页拆分：code_tab / issues_tab / pulls_tab / …
    ├── (下一步) settings/          # ★ 设置页拆分：interface_group / code_group / …
    └── (未来) notifications/       # ★ GitHub 通知页（区别于本机日志 notifications_page）
```

### 落地顺序（三步内）

1. 本步：`facade/`（已建）+ `controller/theme_compiler.dart`（已建）+ `gh_api_cache_remote.dart`（已建）；
   **现在建空目录**（`domain/gh` 的新 part 文件下一步填；`surface/pages/repo/`、`surface/pages/settings/` 等拆分时填）。
2. 下一步：按域开 part（pulls/checks/milestones/users/notifications/repos_meta…）+ 测试。
3. 再下一步：`user_page.dart` + 用户搜索 + PR/通知/仓库信息接线。

---

## 第二步 · 端点打桩（✅ 已完成，2026-12-19）

### part 拆分（一域一 part，`gh_api.dart` 主文件 1244 → 969 行）

| part 文件 | 域 | 说明 |
|---|---|---|
| `gh_api_issues.dart` | Issues | 评论 / 标签 / 锁 / 指派人 / labels / readme |
| `gh_api_pulls.dart` | Pull Requests | 从 issues 迁出 + 补详情 / 合并 / 评审 / 评论 / 时间线 / 新建 / 评审人 / 更新分支 |
| `gh_api_gists.dart` | Gists | 从 issues 迁出 |
| `gh_api_actions.dart` | Actions | 从 issues 迁出 |
| `gh_api_git_refs.dart` | Branches / Tags | 从主文件迁出（refs 管理） |
| `gh_api_notifications.dart` | Notifications | 从 search 迁出 + 已读 / 订阅写操作 |
| `gh_api_milestones.dart` | Milestones / assignees | 里程碑 CRUD、issue 指派人增删、assignees 候选 |
| `gh_api_checks.dart` | Checks / Statuses | check-runs / combined status / 汇总 |
| `gh_api_users.dart` | Users / Orgs | 用户主页、关注/粉丝、关注操作、组织/成员、用户搜索 |
| `gh_api_repos_meta.dart` | Repos 元信息 | languages / contributors / topics / license / subscription / stargazers / forks |
| `gh_api_cache_remote.dart` | CacheRemote | 一致性引擎的 read/write/delete（第一步迁出） |

`GhApi` = `GhApiBase` + 17 个 mixin（`gh_api.dart:946`）。

### 新增端点（~53 个）

- **Pulls**（16）：`pull`、`pullCommits`、`mergePull`、`pullMergeable`、`closePull`、`reopenPull`、
  `createPullReview`、`pullReviews`、`pullReviewComments`、`createPullReviewComment`、`pullTimeline`、
  `createPull`、`updatePull`、`requestReviewers`、`removeRequestedReviewers`、`updatePullBranch`
- **Notifications**（5）：`markNotificationThreadRead`、`markAllNotificationsRead`、
  `notificationThreadSubscription`、`subscribeNotificationThread`、`unsubscribeNotificationThread`
  （`notifications()` 增 `since` 参数）
- **Milestones / assignees**（9）：`milestones`、`milestone`、`createMilestone`、`updateMilestone`、
  `deleteMilestone`、`setIssueMilestone`、`addIssueAssignees`、`removeIssueAssignee`、`assignees`
- **Checks**（3）：`checkRuns`、`combinedStatus`、`checkSummaryForRef`
- **Users / Orgs**（10）：`user`、`userFollowers`、`userFollowing`、`isFollowingUser`、`setFollowingUser`、
  `userContribution`、`org`、`orgMembers`、`myOrgs`、`searchUsers`
- **Repos 元信息**（9）：`repoLanguages`、`repoContributors`、`repoTopicNames`、`repoLicense`、
  `repoSettingsSubscription`、`setRepoSubscription`、`deleteRepoSubscription`、`repoStargazers`、`repoForks`

### 同步完成

- `GhClient.ttlForPath`：新增只读端点的缓存白名单（用户/组织 60s；仓库元信息/评审/checks 等 30s；`/notifications`、`/user/following/...` 不缓存）
- `test/domain/gh_new_endpoints_test.dart`：新增「方法 / 路径 / 请求体」回归（含 `ttlForPath` 白名单断言与 check 汇总断言）
- 无新 DTO（全部返回原始 Map），`surface/types.dart` 门面无需变更

### 尚未做（有意留白）

- **UI 接线**：按用户要求本轮不写页面；`user_page.dart` / 用户搜索 / PR 写操作 / 通知已读 / 仓库信息卡等
  都留给后续版本，端点已就绪。
- **多语言 i18n**：页面文案未写，分片未加（等 UI 接线时再加 30 语言 key）。
