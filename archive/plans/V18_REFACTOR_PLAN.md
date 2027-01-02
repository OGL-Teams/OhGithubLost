# OGL 破坏性重构计划（v18.0 基线）

> **执行状态（2026-12-11）**：P0 门禁 ✅ · P1 错误语义 ✅ · P2 状态收口（dashboard）✅ ·
> P2 表单错误卡片 ✅ · P4 UI 细节 ✅（NavigationBar/搜索入口/FAB/溢出）· P3 部分 ✅
> （`repo_file_service` 2042→1837、`ix_download` 1766→1478）· P5 README/版本戳 ✅。
> **v18 收口（2026-12-30）**：P3 以**分域 `part` 拆分**收口（`gh_api.dart` 由 2312 行 →
> 1032 行，端点域拆成 18 个 `part` 文件、最大 326 行；门面保留统一入口，公开方法总量
> 136 属各域之和 —— 原「≤30 方法」指标按新架构重述为「按域暴露域门面」，转入 v19-3）。
> 唯一未收口的是 **P5 文档考古层迁出**（`docs/{archive,audits,plans}` 168 项 > 60，
> 依赖 19 个代码/文档引用，机械迁移会制造大量死链）→ 转入 `V19_PLAN.md` 的 v19-8。
> 其余余量（27 个 >800 行文件、35 个未接线 API、覆盖率、arm64 腿）同样转入 v19。
> 后续阶段计划：[`V19_PLAN.md`](V19_PLAN.md)。

> 目标：在**不破坏现有五层纪律**的前提下，把三类结构债（UX 语义 / God 文件 / 仓库规整）一次性清掉。
> 原则：每批独立可回滚；每批过 CI 全绿才进下一批；**先立门禁，再动代码**（防止重构后退化）。
> 前提：`flutter analyze --fatal-infos` + 全部 17 支门禁当前为绿，可作为回归基线。

---

## 0. 目标形态（v18 完成时）

```
lib/
  kernel/       契约 / DI / 总线 / 日志（新增 ErrorContext，日志收原始异常+堆栈）
  platform/     平台门面（不变）
  base/         网络 / 磁盘 / 缓存（拆 net_dns 为 dns + doh）
  domain/
    gh/         gh_api 按端点域拆 6 个 service：
                repo_api / content_api / git_api / release_api / search_api / org_api
                （GhApi 保留为**门面**，只做委托，≤30 个方法）
    ix/         下载拆 engine / task_queue / notify / presign
  surface/
    core/       i18n
    view/       设计件（新增 navigation_shell.dart 用 MD3 NavigationBar）
    controller/ 交互（新增 error_presenter.dart：异常→人话的唯一映射；paged 唯一实现）
    pages/      纯装配，单文件 ≤800 行（repo_page 拆为 repo_shell + 6 个 section）
```

**硬指标（验收）**
- 单文件 ≤800 行；单类 ≤40 公有方法；`pages/` 无 `catch` 里拼错误串。
- 用户可见错误 **100%** 来自 `error_presenter`，原始异常 **100%** 进日志（含 stack）。
- `docs/` 主仓只留规范 + guides，≤40 个文件。
- README 语言数 / 版本号由脚本交叉校验。

---

## 1. 阶段总览

| 阶段 | 内容 | 破坏性 | 预计批次 |
|---|---|---|---|
| **P0 立门禁** | 新增 5 支审计 + 扩 ui_audit 规则（先允许存量，再逐批清零） | 低 | 1 |
| **P1 错误语义** | 建 `AppFailure` 类型 + `error_presenter` + 日志收 stack；替换 89 处 | 中（API） | 4 |
| **P2 状态收口** | `_RepoPaged`→`PagedController`；7 个页面 `_error`→统一 `FormErrorState` | 中 | 2 |
| **P3 拆 God 文件** | GhApi→6 service；repo_page→shell+sections；ix_download 拆分 | 高 | 8 |
| **P4 UI 对齐** | shell 换 `NavigationBar`；字号走 textTheme；字号上限放开；清理字面色 | 中 | 3 |
| **P5 仓库规整** | 文档考古层迁出；CHANGELOG 单一源；README 校正；版本戳同步 | 低 | 2 |

每阶段 1 个 PR 系列，累计约 20 个可回滚提交。

---

## 2. P0：先立门禁（1 个 PR）

新增 `tool/ux_copy_audit.py`（核心）：

```python
# 规则
# 1) 用户可见插值禁止非字符串： _t(..., {'error': X}) 若 X 不是 *_humanized 变量 → 违规
# 2) 禁用裸技术词：  '错误码' 'status code' 'Exception' 'SocketException' 'null' 出现在 i18n 值 → 警告
# 3) 每个 *Failed 键必须有 {error} 或 {detail} 之一，且 error 只接受 errorPresenter 产物
```

新增：
- `tool/log_fidelity_audit.py`：`catch (e)` 分支若调用 `OgLAppLog`，必须传入原始 `e`/stack（通过新签名）。
- `tool/size_audit.py`：单文件/单类行数与方法数阈值。
- `tool/docs_audit.py`：主仓 `docs/{archive,audits,plans}` 文件数上限 + 版本戳与 pubspec 一致。
- `tool/readme_fact_audit.py`：README 语言数 == `len(locales)`；版本号 == pubspec。

扩展 `tool/ui_audit.py`：
- 禁组件加 `BottomNavigationBar(`、`ElevatedButton(`、`RaisedButton(`、`showDialog(`（页面直用）。
- 裸字号正则加 `selectedFontSize|unselectedFontSize|labelTextStyle`。

**迁移期**：新规则带 `BASELINE_ALLOW`（按当前违规清单登记，**带到期版本 v18.0**），CI 报告"存量 N 处、新增 0 处"，逼着逐批清零，而不是一次性开闸。

验收：`gate_of_gates` 增加 4 支元验证（注入违规必须被拦）。

---

## 3. P1：错误语义重构（最高价值）

### 3.1 新类型（`kernel/contract/app_failure.dart`）

```dart
/// 面向用户的失败。message 是**已本地化的动作+原因**，cause/stack 只进日志。
class AppFailure implements Exception {
  final String userMessage;      // 已本地化，可直接展示
  final Object? cause;           // 原始异常，仅日志
  final StackTrace? stack;       // 仅日志
  final Map<String, Object?> context; // 请求路径/状态码等，仅日志
}
```

### 3.2 唯一映射器（`surface/controller/error_presenter.dart`）

- 输入 `Object error` + `String actionLabel`；
- 输出 `String userMessage`（调 i18n，**不含** status code、类名、堆栈）；
- 同时 `OgLAppLog.instance.failure(area, actionLabel, error, stack, context)` 落原始异常。
- 分类用**类型**而非关键词（旧 `ogLDescribeError` 的 `lower.contains('socket')` 是脆弱启发式）：
  - `GhAuthException` → "登录已失效，请重新登录"
  - `GhRateLimitException` → "请求太频繁，{n} 分钟后重试"
  - `GhNotFoundException` → "目标不存在或无权访问"
  - `NetException/SocketException/TimeoutException` → "网络连接失败，请检查网络"
  - `RemoteConflictException` → "文件已被他人修改，请刷新后重试"
  - `FormatException` → "数据格式异常，请稍后重试"
  - 兜底 → "操作未完成，请重试"

### 3.3 日志接口升级（`OgLAppLog`）

```dart
void failure(String area, String action, Object error, [StackTrace? stack, Map<String,Object?>? ctx])
```
落盘：`[ERR] [area] action | AppFailure：<类型>：<原始 message> | at file:line | ctx{...}`。
**保留原始异常字符串与首帧堆栈**，脱敏 token/authorization。

### 3.4 替换策略（4 批）

- 批 A：新增类型 + presenter + 日志签名 + 单测（不动调用方）。
- 批 B：替换 `repo_page`（31 处）+ `settings`（3 处）。
- 批 C：替换 action_run/release_detail/gist_detail/profile/issue（各 4–9 处）。
- 批 D：替换表单页（login/onboarding/new_* /file_preview/legal）7 个 `_error` 字段 → `FormErrorState`（统一"错误条 + 重试"）。
- 删除 `ogLDescribeError` 关键词启发式，加载路径也改走 presenter。

验收：`rg "'error':"` 结果只剩 presenter 内部；`ux_copy_audit` 0 新增；日志单测断言"原始异常类型出现在日志、不出现在 userMessage"。

---

## 4. P2：状态收口（2 批）

- 批 A：`dashboard_page` 删除 `_RepoPaged`，改用 `PagedController<GhRepo>`；补一个"刷新在途重放 + 代次丢弃"单测（把私有实现的测试迁移过来）。
- 批 B：抽 `FormState<T>`（loading/error/dirty/submitting）到 controller，7 个表单页复用；统一提交按钮禁用态、错误位置。

验收：`rg "_RepoPaged"` 为 0；`PagedController` 被 ≥2 页面使用；表单页无 `String? _error`。

---

## 5. P3：拆 God 文件（8 批，最耗时）

### 5.1 `GhApi`（2,312 行 / 104 方法）→ 门面 + 6 service

按端点域拆：
- `repository_api.dart`（repo 元数据/星标/fork/transfer/delete）
- `content_api.dart`（目录/文件/树/批量提交/`CacheRemote` 实现）
- `git_api.dart`（分支/ref/commit）
- `release_api.dart`（releases/assets）
- `search_api.dart`（仓库/代码/议题搜索）
- `org_api.dart`（组织/成员/Pages）
- `GhApi` 变成 ~150 行门面，字段持有 6 个 service，方法体委托。

**顺序**：先抽 `content_api`（`CacheRemote` 依赖最重，先稳），再抽无状态域。每抽一个，`gh_api` 缩小、测试不变（门面签名不变）。

### 5.2 `repo_page`（4,624 行 / 23 类）→ 外壳 + section

```
pages/repo/
  repo_shell.dart        # 仅装配 + 底部 tab/滚动协调（≤300 行）
  repo_controller.dart   # 页面级状态（选中的 tab、刷新、错误）
  sections/overview_section.dart
  sections/files_section.dart
  sections/branches_section.dart
  sections/releases_section.dart
  sections/actions_section.dart
  sections/settings_section.dart  # Pages/CNAME/协作者/转移/删除/改名
  widgets/…              # 从 23 个私有类迁出为可复用件
```

**风险控制**：先只做"文件搬家 + 改 import"（行为零变更，`git mv` 保历史），再逐步把 section 内的直接 `setState` 下沉到 controller。每批跑一次 `flutter test` 快照。

### 5.3 `repo_file_service` / `ix_download` / `settings.dart`

- `repo_file_service` 拆 `file_writer`（写）/`conflict_resolver`（冲突）/`large_file`（>1MB 分块）。
- `ix_download` 拆 `download_engine` / `task_queue` / `presign` / `notify`。
- `settings.dart` 拆 `settings_store`（持久化）/`settings_controller`（通知）/`settings_migration`（版本迁移）。

验收：`size_audit` 全部 ≤1500；`repo_page.*` 单文件 ≤800。

---

## 6. P4：UI 对齐（3 批）

- 批 A：`client_shell.dart` 用 `NavigationBar`（MD3）替换 `BottomNavigationBar`，字号走 `NavigationBarTheme`；桌面 `NavigationRail` 保留。新增 `view/shell/navigation_shell.dart`（视觉）。
- 批 B：`og_l_app.dart` 字号：上限改为不夹（或仅下限 0.85），布局用 `textScaler` 自适应；修注释 `[0.85,2.0]`→实际值。
- 批 C：清理 `repo_page.dart:2559` 等 29 处字面色（`Colors.transparent` 保留）；Dashboard 强化"锚点"（摘要带为主视觉，列表降为次）。

验收：`ui_audit` 新规则清零；`NavigationBar` 在 shell 唯一；无 >3.2 的硬夹（或改为不夹）。

---

## 7. P5：仓库规整（2 批）

- 批 A（文档）：
  - `docs/{archive,audits,plans}` → 迁至独立归档仓或 GitHub Release 附件；主仓只留 `docs/*.md` + `docs/guides/*`。
  - `docs/README.md` / `ARCHITECTURE.md` / `QUALITY_STANDARD.md` 版本戳同步到当前版本（由 `docs_audit` 强制）。
- 批 B（发布物 + README）：
  - **CHANGELOG 为唯一事实源**；`release_notes/` 由脚本生成（读 CHANGELOG 对应段），`changed/_content` 由脚本从 `releases.json` 生成，不再手写。
  - README：语言数改 **30**（badge 同步）；补三张截图；Flutter 版本与 CI 实际一致；删除"截图待补"占位。
  - `readme_fact_audit` 接入 CI。

验收：主仓 docs 文件数 ≤40；`rg "6 种界面语言"` 为 0；release_notes 与 CHANGELOG 段落一一对应。

---

## 8. 风险与回滚

| 风险 | 缓解 |
|---|---|
| 拆 GhApi 破坏 `CacheRemote` 一致性 | 先抽 content_api 并保留门面签名；D1–D9 单测 + 破坏性冲突测试必须绿 |
| repo_page 拆分引入回归 | 先纯搬家（行为零变更）→ 快照测试 → 再下沉逻辑；每批独立 commit |
| 错误重构漏改调用点 | `ux_copy_audit` 门禁兜底；逐文件替换 + `rg` 复核 |
| 文档迁出导致链接失效 | README/文档内链改用归档仓 URL；`contract_audit` 校验文档引用存在 |
| 门禁新增误报 | 每支新门禁先 `--baseline` 模式报告不拦截，清零后再 `--fatal` |

回滚单位 = 每个 commit；每阶段结束打 tag `v18-prep-Pn`。

---

## 9. 度量目标（v18 验收）

| 指标 | 现状 | 目标 |
|---|---:|---:|
| 用户可见原始异常 | 89 | 0 |
| 日志缺 stack 的 catch | 大量 | 0（关键路径） |
| >1500 行文件 | 5 | 0 |
| `repo_page` 行数 | 4,624 | ≤800 |
| `GhApi` 方法数 | 104 | ≤30（门面） |
| 主仓 docs 文件 | 162 | ≤40 |
| README 事实错误 | ≥2 | 0 |
| `catch (_)` 未留痕 | 88 | ≤10（逐条登记理由） |
| 门禁支数 | 17 | 22（+5） |

---

## 10. 执行顺序建议（性价比排序）

1. **P1 错误语义**（用户可感知最强、改动可控）——先做。
2. **P5 仓库规整**（成本最低、宣发收益最高）——与 P1 并行。
3. **P2 状态收口**（小、降风险）。
4. **P4 UI 对齐**（中）。
5. **P3 拆 God 文件**（最大、最后做，P0 门禁保护下进行）。
6. **P0 门禁**贯穿始终，先于每次动代码落地。

> 若只允许做一件事：做 **P1 错误语义**。它同时提升 UX、可维护性、可观测性，且直接兑现 `QUALITY_STANDARD §38` 的承诺。
