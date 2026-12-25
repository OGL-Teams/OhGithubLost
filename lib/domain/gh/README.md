# `domain/gh/` — GitHub 领域（主件在根，并列细节进子目录）

| 位置 | 角色 |
| --- | --- |
| `gh_api.dart` | **组装主件**（混入 13 个 `api/` 端点组） |
| `api/` | 端点混入（`gh_api_actions` / `auth` / `cache_remote` / `checks` / `commits` / `drafts` / `gists` / `git_refs` / `issues` / `milestones` / `notifications` / `pages` / `pulls` / `releases` / `repos` / `repos_meta` / `search` / `users`）——**从属于 `gh_api.dart`** |
| `oauth/` | OAuth 网页流（`gh_oauth*`） |
| `ports/` | 领域端口（`RepoPorts` / `GhRepoPorts`，返回 `DomainResult`） |
| 根 | `gh_client`（HTTP 客户端） `gh_models` `gh_models_user`（模型） `gh_auth`（认证） `gh_draft` `gh_read_cache` `repo_file_service` `repo_file_types` |

约定：`domain` 只依赖 `kernel`、`base`、`domain`；不得 import `surface`。
