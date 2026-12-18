# 进一步缺陷填补计划（v26.3.1 后）

> **更新时间 / Last Updated**：2026-12-19 20:00:00　**对应版本 / Version**：v26.3.1

> 来源：七批深度审查的残留项（P2/P3 防御性）、功能差距分析（`/var/minis/workspace/ogl-audit/40-功能差距分析.md`）、本轮继续审查发现。
> 原则：先修「用户可见 / 可复现」的缺陷，再做防御性加固；每条都可独立交付，不阻塞发版。

---

## 一、本轮已完成的缺陷填补

| # | 缺陷 | 位置 | 状态 |
|---|---|---|---|
| D1 | 仓库设置页·默认分支下拉：`FormField.initialValue` 只在首次挂载生效，改完默认分支后控件仍显示旧值 | `lib/surface/pages/repo_page.dart`（`_RepoSettingsTab`） | ✅ 已修：`ValueKey('default-branch-$current')` 让状态重建 |
| D2 | 仓库设置页·改名后分支下拉仍用旧 `fullName` 的缓存 Future | 同上 | ✅ 已修：`didUpdateWidget` 里 `fullName` 变化时清 `_branchesFuture` |
| D3 | 仓库设置页·分支列表读取失败被显示成「未启用」 | 同上 | ✅ 已修：`snapshot.hasError` 显示 `branchesFailed` 文案 |
| D4 | 日志跨天切换用 `split('-').first` 推 prefix，含连字符的 prefix 会被截断写错文件 | `lib/kernel/log/og_l_log_file_io.dart` | ✅ 已修：`openDir` 记住 `_prefix`，跨天直接复用 |
| D5 | 发布链路：Linux 发布包未注入签名引导清单（release 模式启动即被拒） | `.github/workflows/build.yml` | ✅ 已修（v26.3.1） |
| D6 | 发布链路：`linux_packages.py` 缺 `import sys`、arm64 rpm 静默失败 | `tool/linux_packages.py` | ✅ 已修：显式跳过 arm64 rpm 并如实记录（历史仅 x64 rpm） |
| D7 | 发布链路：`ICON_REL` 指向不存在的 `linux/runner/resources/ogl_icon_2048.png` → 桌面图标缺失 → AppImage 打包失败且被静默跳过（历史版本从未产出 AppImage） | `tool/linux_packages.py` | ✅ 已修：改用仓库自带 `assets/icon/app_icon_1024.png`；AppImage 下载/打包失败改为报错失败 |

---

## 二、待填补清单（按优先级）

### P0 — 用户感知最强的功能缺口（来自 40-功能差距分析）

| # | 缺陷 | 落点 | 成本 | 改法要点 |
|---|---|---|---|---|
| N1 | 下载任务不持久化，重启即丢 | `lib/domain/ix/ix_download.dart` + `lib/base/disk/` | 大 | 任务 spec + 快照落盘；启动回放未完成/完成项 |
| N2 | PR 只读：不能评论 / 关闭·重开 / 合并 | `pull_page.dart` + `gh_api_issues.dart` | 中 | 复用 Issue 评论组件（同端点），补 close/reopen/merge 按钮 |
| N3 | 下载管理无筛选 / 排序 / 分组 | `download_manager_page.dart` | 小 | 顶部状态×分类 chips + 排序菜单 + 分组头 |
| N4 | GitHub 站内通知不可见（通知页只是本地日志） | 新建 `gh_notifications_page.dart` | 中 | 接 `notifications()` + mark-read，逐条跳 Issue/PR/Release |
| N5 | 除 Release 附件外下载不传 sha256，完整性校验形同未启用 | 四个 enqueue 调用点 | 小 | 有 digest 的传 `expectedSha256`，无摘要的 UI 明示「未校验」 |

### P1 — 防御性竞态与一致性（七批审查残留，已记录未改）

| # | 缺陷 | 位置 | 改法要点 |
|---|---|---|---|
| N6 | `AsyncController.reset()` 后旧 loader 仍占用并发抑制窗口（僵尸请求） | `controller/async_controller.dart` | 可取消的 Completer 或在每个检查点做代次判断 |
| N7 | `PagedController.refresh()` 遇挂起请求永久吞掉后续刷新 | `controller/paged_controller.dart` | loader 加 timeout + 排队重放兜底 |
| N8 | 延后完整性校验的 `BootResult.succeeded=true`、`integrity=null`，契约不自洽 | `kernel/boot/boot_loader.dart` | 加 `deferredIntegrityPending` 标志，测试台可断言 |
| N9 | Action 使用 major tag 而非 40 位 commit SHA | `.github/workflows/*` + `action_pin_audit.py` | 至少对 `soft-delete` 关键 action（checkout / gh-release / artifacts）钉 SHA |
| N10 | Issues tab 无下拉刷新；`_loadIssues` 重建控制器不 dispose 旧的 | `search_page.dart` | 已补 dispose；刷新入口待补 |
| N11 | feed 行的未读点左边界不一致（无 leading 时标题左移） | `search_page.dart` | 恒宽 leading 占位（需补 i18n 键 `feedUnread`） |
| N12 | `_feedTypeOf` 直出 GitHub 原始英文枚举（subscribed…） | `search_page.dart` | 映射表 + 未识别回落通用文案 |
| N13 | 游客进发现页的动态空态文案误导（「关注仓库后有…」） | `search_page.dart` | 区分未登录与无通知；按钮引导登录 |

### P2 — 长尾、体验与可维护性

| # | 缺陷 | 位置 |
|---|---|---|
| N14 | 下载失败无自动重试 / 重试次数；无 ETA | `ix_download.dart` / `download_manager_page.dart` |
| N15 | Issue 列表筛选仅 open/closed/all（`issues()` 已支持 labels/assignee/since） | `repo_page.dart` `_IssuesTab` |
| N16 | 搜索仅仓库+代码；可加用户/Issue 搜索 | `gh_api_search.dart` / `search_page.dart` |
| N17 | 无批量文件操作 UI（`repoFiles.batch` 已实现） | `repo_page.dart` `_CodeTab` |
| N18 | Gist 无搜索/排序、无新建文件到已有 Gist | `gists_page.dart` / `gist_detail_page.dart` |
| N19 | 无 Issue/PR 草稿恢复（仅代码编辑器有草稿） | `new_issue_page.dart` / `issue_page.dart` |
| N20 | `_branchesFuture` 在分支 tab 新建分支后（keepalive）不刷新 | `repo_page.dart` `_RepoSettingsTab` |

---

## 三、节奏建议

1. **即刻**：N3 / N5（小成本高感知）→ N2（PR 写操作）→ N1（下载持久化，单项最大价值）。
2. **下一轮**：N4、N6–N9（防御性竞态 + 供应链 pin）。
3. **长尾**：N10–N20，按用户反馈排序。
4. 每项完成必须：门禁全绿 → 推送 → CI 绿（不反复轮询；一次性修完再推）。
