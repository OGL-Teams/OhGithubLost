# `repo/` — 仓库页 Feature Slice

`repo_page.dart` 按职责拆出的切片（总纲 §6.1 / `docs/plans/ARCHITECTURE_REORG_PLAN.md`）。
当前 `repo_page.dart` 约 1.16k 行，仍含 `_RepoPageState`、`_RepoTabBar`、`_TagsTab`。

| 文件 | 内容 |
| --- | --- |
| `repo_shared.dart` | 共享件：`repoT`（`repo` 分片文案）、`kRepoPageSize` / `kRepoHeavyPageSize`、`kRepoDefaultBranchMark`、`repoPreloadGroupOf`、`repoPagedBody`、`OgLRepoGitAvatar`、`repoAvatarUrlOfUserField` / `repoAvatarUrlOfCommit`、`repoPushUserPage`、`OgLRepoMenuAction` + `Md3MenuItem` |
| `repo_commits_tab.dart` | 提交标签（`RepoCommitsTab`） |
| `repo_issues_tab.dart` | 议题标签（`RepoIssuesTab`） |
| `repo_pulls_tab.dart` | PR 标签（`RepoPullsTab`） |
| `repo_releases_tab.dart` | 发布标签（`RepoReleasesTab`） |
| `repo_branches_tab.dart` | 分支标签（`RepoBranchesTab`） |
| `repo_actions_tab.dart` | Actions 标签（`RepoActionsTab`） |
| `repo_branch_sheet.dart` | 分支选择底部面板（`RepoBranchSheet`） |
| `repo_settings_tab.dart` | 仓库设置标签（`RepoSettingsTab` + `RepoSettingsTabState`） |
| `repo_page_meta_part.dart` | 仓库页 part：元信息条 / 分支条 / 洞察 / star 列表（`extension on _RepoPageState`） |
| `repo_page_actions_part.dart` | 仓库页 part：star / 下载 zip / 搜索 / fork / 浏览器 / 克隆链接 / 分支选择与改名删名 |
| `repo_page_lifecycle_part.dart` | 仓库页 part：权限预载 / star 预载 / owner 头像预载 / 打开用户页 |
| `code/repo_code_tab.dart` | 代码标签（`RepoCodeTab` + `RepoCodeTabState`：目录列表 / README / 打开与导航） |
| `code/repo_code_ops.dart` | 代码标签的文件操作（`RepoCodeOps`：新建 / 删除 / 重命名 / 下载 / 详情 / 长按菜单），宿主能力经回调显式传入 |
| `code/repo_code_viewer.dart` | 代码标签的查看件（`repoCodeFileHeader` / `repoCodeFileViewer` / `repoCodeReadmeTile`、`RepoCodeMedia`、`RepoReadmeImagePlan`） |

约定：

- 切片之间**不得**互相 import；共享件放 `repo_shared.dart` 或公共层；
- `code/` 子目录内：`repo_code_tab.dart` → `repo_code_ops.dart` / `repo_code_viewer.dart`（单向，无环）；
- 单文件 ≤ 1500 行（`tool/size_audit.py` 硬阈值），≤ 800 行为提醒线；
- 文件头写 `/// L3 展示级 · …`（`contract_audit` 校验）；
- 依赖方向：`surface` 只允许 `kernel / platform / surface` + 白名单 `types.dart` / `surface_bridge.dart`（`tool/arch_audit.py`）。
