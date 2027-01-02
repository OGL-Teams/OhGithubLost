# 八批代码审计计划（2026-11-08）

> 用户规格：**8 个功能范围 × 每批 3 个子代理检查同一功能 × 主会话交叉结果**。
> 基线：main 分支 `dfd867f`（v11.2.0，CI/Build 全绿）；质量依据
> `docs/QUALITY_STANDARD.md`（59 条原则）+ `AGENTS.md`（分层与门禁数字）。

> **更新时间 / Last Updated**：2026-12-28 22:42:00　**对应版本 / Version**：v28.14.0

## 机制

| 项 | 约定 |
|---|---|
| 并行度 | 每批 3 个代理同时跑（正好用满并发上限），8 批串行推进 |
| 三视角分工 | **A 实现正确性**（逻辑 bug / 竞态 / 状态机 / 错误分支）· **B 安全与数据**（凭证出口 / SSRF / 原子性 / 失败可见性 / 数据丢失）· **C 契约与规范**（59 条原则 / 分层 / 命名 / 测试覆盖 / 文档一致性） |
| 阅读纪律 | `file_read` 完整读文件，**禁止 rg 正则扫描代替阅读**；大文件分段读完 |
| 只审不改 | 三个代理**都不许改 lib/**（同一批文件并发写必冲突）；发现即落盘到各自的 `docs/audit_bN_<视角>.md` |
| 输出格式 | 编号 `Bn-<视角>-xx` · 文件:行号 · 问题描述 · **用户可见后果** · 严重级别 P0/P1/P2 · 违反原则编号 · 是否确证（附证据） |
| 交叉规则 | 主会话生成 `docs/audit_bN_cross.md`：**三方命中 = 确证项（优先修）**；两方命中 = 复核项；单方命中 = 待议项（需主会话亲自复读确认） |
| 修复 | 交叉完成后由主会话统一最小侵入修复；每条修复写明"修复前 vs 修复后"行为差异；修复后跑全套门禁 + CI |
| 修复派单（audit15 新增） | **按文件所有权派单**：同一 `.dart` 文件只允许一个修复子代理改动；任务书写明「可改文件清单 + 禁止清单」，跨报告命中同一文件的条目合并给同一代理；修前先 `rg -n` 复核行号并引用原文 |
| 三视角裁决前置（audit15 新增） | 三视角报告**必须先出 cross 裁决再修复**：三方命中 = 确证（优先修）；两方命中 = 复核；单方命中 = 待议（主对话复读出处文件后才算确证）；矛盾修法在 cross 阶段当场裁决，修复子代理只接收确证清单 |
| 定时检查 | 按用户要求：**不用 sleep**，release/CI 检查一律用 `minis-scheduled` 定时器 |

## 八批功能范围

| 批 | 功能范围 | 核心文件 | 已知风险锚点 |
|---|---|---|---|
| **1** | 网络传输层 | `base/net/` 12 文件（`io_net_transport` / `net_transport` / `net_dns` / `net_retry` / `net_mirror` / `range_download*` / `net_bridge` / `web_net_transport`(web)） | 重定向守卫跨主机剥凭证、206 分段响应、只重试幂等方法、DoH 只认 https、Range 错位区间 |
| **2** | 磁盘一致性层 | `base/disk/` 12 文件（`disk_cache` D1–D7 / `disk_journal` D8 / `disk_draft` D9 / `og_l_storage` 三档 / `platform_io_impl`） | 刚改过的 D1「远端不存在+无基线=合法新建」、回读校验、原子写、孤儿 blob |
| **3** | GitHub API 层 | `domain/gh/gh_api` / `gh_client` / `repo_file_service` / `gh_models` / `gh_read_cache` | 206 回读确认、404 严格数组解析、官方 `/notifications` / `/readme` / `latestVersionOf` 新 API、tree truncated、路径逐段编码 |
| **4** | 下载管理层 | `domain/ix/ix_download` / `ix_download_backend_io` / `ix_presign*` / `ix_conflict` / `ix_task` / `ix_action_logs*` | 回合制守卫、幂等收尾、签名 URL 令牌不出设备、SSRF、完整性校验先于完成宣告 |
| **5** | 认证 · 会话 · 权限 | `gh_auth` / `gh_oauth*` / `ix_session` / `domain/sys/sys_access` / `surface/app/permissions` / `browser_notify*` | 令牌保险库、toString 脱敏、多账号切换清缓存、401 全局出口、Web 通知用户手势 |
| **6** | UI 状态与竞态 | `surface/app/`（`async` / `paged_controller` / `error_surface` / `motion` / `animations` / `anim_preload` / `og_l_app_bar` / `token_exit_warning` / `back_guard` / `keyboard_guard`） | 世代计数、空结果不进快照、通知 requeueFront、动效四档、AppBar 渐变节流、不可关闭弹窗 |
| **7** | 发现页 · 搜索 · 仓库页 | `surface/pages/search_page` / `repo_page` / `dashboard_page` / `client_shell` / `widgets/readme_view` | 官方动态流、推荐分页 README 切片/版本号、`_sortedItems` 内容指纹、TabBarView 物理、搜索预填 `repo:` |
| **8** | i18n · 门禁 · 发布链 | `assets/i18n/` 六语言 / `tool/*.py` / `.github/workflows/*` / `main.dart` 引导链 / `test/` | 键集合与 zh 一致、占位符、三处语言清单、严格模式收集、boot_manifest 签名、版本同步 |

## 交付物

- 每批：`docs/audit_bN_a.md` / `b.md` / `c.md`（三视角原始发现）+ `docs/audit_bN_cross.md`（交叉结论）
- 全 8 批完成：`（八批完成后汇总，暂无此文件）`（确证项总数 / 已修 / 待议 / 各层质量评价）
- 修复后：CI 严格模式全绿 + Release 检查（定时器）

## 推进方式

每批 3 个代理结果返回后，主会话立刻做交叉、统一修复、跑门禁，然后**自动启动下一批**；用户可随时插话调整范围或中止。

## audit15 执行记录（2026-12-27 – 2026-12-28）

强化工作流首轮：7 批 × 3 视角设计，实际执行批 1–5（13 份报告），批 6、7 未执行。
执行规范见 [`guides/AUDIT_WORKFLOW.md`](guides/AUDIT_WORKFLOW.md)；报告、统计与 backlog 见
[`archive/audits/audit15/README.md`](../archive/audits/audit15/README.md)。

| 批 | 范围 | 报告 | 结论（口径见各报告正文） |
|---|---|---|---|
| 1 | kernel / contract / platform；`domain/gh`；仓库页 / 搜索 / 仪表盘 / 个人页 | 3 | P0 0；P1 约 28 条。重点：资产型清单条目触发误报警告、`EventBus` 未接 `onError` 静默吞异常、trace 未注入订阅者、重复订阅 cancel 残留；`switchTo` 同态短路不通知、读缓存 256 键跟踪漏失效、409/422 冲突丢失服务端原话；`PagedController` 快照键不含账号与分支、加载中下拉刷新被吞、stargazers 错误态显示为空态 |
| 2 | base（disk / net / log）；`domain/ix` + `mod` + `platform` + `contract`；其余 pages | 3 | P0 0；P1 约 8 条。重点：`dnsSummary` 把服务商 id 当通道前缀、DNS 策略切换后在途查询把旧答案写回新缓存；14 条 v3 能力未登记/未接通、分片回合号从 `_roundOf` 读出后 `remove/clearFinished` 未清理；议题页下拉刷新只重拉评论、截断文件仍可编辑并写回、发布详情刷新只查前 30 条且失败无提示 |
| 3 | `surface/controller`；`surface/view` + settings / profile / about / drafts / license；导航 · 跨层数据流 · 错误传播 | 3 | P0 0；P1 约 6 条。重点：通知队列连续横幅前条只显示约一帧、`ActionRunner` 超时后放开重入可重复触发写操作；settings reset 落盘失败仍报成功、about 账户行无 `hasError` 分支把读取异常判成未登录；`modTrustWarning` / `modStateChanged` / `cacheInvalidated` 事件零订阅者、版本信息与错误文案误报 |
| 4 | 并发与竞态；生命周期与资源泄漏；状态机与边界 | 3 | P0 0；P1 约 3 条。重点：取消令牌只置标志位不打断在途 I/O、收尾校验窗口内取消/暂停被完成态覆盖；`PagedController` 快照表无上限无淘汰、`DownloadEngine.close()` 无调用点、字体下载读体无超时；`_applyStatus` 无转移白名单导致完成态被改写、`expired` 态 `activeAccountId()` 语义自相矛盾 |
| 5 | 发布 · 构建 · CI（`tool/*.py`、`.github/workflows/*`、文档事实一致性） | 1 | P0 0；P1 4 条；另列 25 条 P2 与 15 组「已核实无缺陷」。重点：3 支 fatal 门禁登记在 manifest 但 CI 未跑、`gate_runner --only` 拼错 id 静默 PASS、`pin_min_sdk.py` 两条分支都返回 0、文档/台账版本戳落后 pubspec |
| 6 | 测试质量 | 未执行 | 记入 [`archive/audits/audit15/backlog.md`](../archive/audits/audit15/backlog.md) |
| 7 | 工具链 · 发布 · 文档事实 · i18n 工程化 | 未执行 | 其「发布 · 构建 · CI」部分已由批 5 覆盖，i18n 工程化部分记入 backlog |

汇总：原始发现 ≈ 350 条（逐表机械计数 326 条），P0 确证 0 条，P1 ≈ 40–50 条（逐表计数 49 条）；P1 与关键 P2 已落地修复并 CI 绿
（`git log --grep audit15`）；剩余 P2 与未执行批次进入 backlog。
