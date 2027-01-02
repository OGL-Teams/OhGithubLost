# OhGithubLost 深度审计报告（2026-12-11 · HEAD 2d43a9ae · v17.2.0）

> 审计对象：`/root/OhGithubLost`（178 个 Dart 文件 / 61,701 行 / 233 MB）
> 方法：全量读目录树 + 读 6 份规范 + **实跑 6 支门禁** + 逐类 grep 取 `file:line` 证据
> 原则：不引用旧审计结论当事实（`archive/audits/FRONTEND_ROAST.md` 写于 v16，其中 md1/玻璃/编译失败均已修复），全部结论以当前 HEAD 复现为准。

---

## 0. 执行摘要

这是一个**工程纪律远高于平均水平**的项目：五层架构真实存在且由 CI 强制，设计令牌真实落地，i18n 30 语言键集一致，密钥零泄露。旧 Roast 里 12/100 的那些问题（MD1 自绘、玻璃、AppBar 双人格、编译不过）在当前版本**已全部消失**。

但它有三类**结构性欠债**，且恰好都是"门禁照不到"的地方：

1. **UX 语义债（P0）**：`89` 处用户可见错误把原始异常 `toString()` 直接弹给用户（`GhAuthException(401): ...`、`SocketException: ...`），而真正的异常与堆栈**没有进日志**——与项目自己的 `QUALITY_STANDARD.md §38`（"错误信息面向用户…堆栈留给日志"）完全相反。这不是"文案不够温柔"，是**信息流向反了**。
2. **可维护性债（P0）**：`repo_page.dart` 4,624 行 / 23 个类，`GhApi` 单类 **104 个方法**，`gh_api` 2,312 行、`repo_file_service` 2,042 行；`PagedController` 已抽象却仍有私有 `_RepoPaged` 平行实现。改一处要读 4 千行。
3. **仓库规整债（P1）**：139 份一次性审计/计划文档（3.2 MB）永久留在主仓，`changed/`（169 文件、1 MB Jekyll 站点）与 `release_notes/`（90 文件）双轨并存，CHANGELOG 2,299 行；README 写"6 种语言"而实际 **30 种**。违反自家 `§56`（一次性规划落地即移除）。

**门禁通过 ≠ 没有问题**：`ui_audit` 只查"字面值是否用了令牌"，查不到"这个组件是不是 MD2 旧件"、"这个错误串是不是技术黑话"、"这个文件是不是 4000 行"。本报告的重点正是补这些盲区。

### 评分（按你给的优先级）

| 维度 | 分 | 一句话依据 |
|---|---:|---|
| 代码质量 | 68 | 分层/契约/日志接口扎实；但 11 个千行文件、God 类、88 处 `catch (_)` |
| 架构布局 | 82 | 五层 + L3 四子层真实落地、门禁可复现；扣分在页面仍承载业务流程 |
| 可维护性 | 55 | repo_page 4.6k 行、GhApi 104 方法，review 成本极高 |
| 配套文档 | 70 | 规范写得好（真实、可执行）；但考古层过厚、版本戳漂移 |
| UX | 48 | 状态机/空态基础一流；**错误语义反了**，技术黑话直出 |
| 质量（可靠性） | 78 | 缓存一致性 D1–D9、并发代次、冲突模型成熟 |
| UI 设计 | 62 | 令牌纪律强、MD3 形状对齐；shell 仍在用 MD2 `BottomNavigationBar` 且裸字号 |
| 宣发/仓库规整 | 40 | README 语言数错误、截图待补、docs 考古层、双轨 changelog |
| 令牌无泄露 | 92 | 全仓无真实密钥；日志脱敏入口存在（扣分见 §7） |
| 规范管理 | 85 | 门禁链完整、含反向验证；扣分在"门禁只查语法不查语义" |

---

## 1. 我实际做了什么（可复现）

```bash
# 架构门禁（全部实跑，非引用报告）
python3 tool/layer_audit.py --fatal        # 违规 0
python3 tool/surface_audit.py --fatal      # 违规 0（86 文件 / 35 view 组件）
python3 tool/contract_audit.py --fatal     # 5 类检查 0
python3 tool/perf_audit.py --fatal         # 通过（登记例外 13 处）
python3 tool/motion_audit.py --fatal       # 0
python3 tool/facade_audit.py --fatal       # 0
python3 tool/i18n_scan.py --check          # 30 语言 × 28 分片，键集一致，0 遗漏
```

结论：**架构纪律是真的，不是纸面工程**。以下批评不否定这一点，而是指向纪律覆盖不到的三类债。

---

## 2. 架构与分层

### 2.1 做对了什么（必须承认）

- 依赖方向 `surface → domain → base → kernel` 由 `layer_audit.py` 静态扫描，`KNOWN` 白名单归零——历史两处 `GhApi→RepositoryCache`、`GhClient→NetBridge` 已倒置为 `kernel/contract` 抽象。
- L3 内部 `view / controller / core / pages` 四子层由 `surface_audit.py` 强制，`MIGRATION_ALLOW` 为空。
- `gate_of_gates.py` 会切到临时空目录验证"门禁确实扫到对象"并能"拦下注入缺陷"——这是很多项目根本做不到的元验证。

### 2.2 问题：页面层仍是"装配 + 业务 + 状态"三合一

`SURFACE_LAYERING.md` 规定"≥3 步的业务流程必须下沉 controller"，但门禁**没有实现这条规则的检查**。实测：

| 文件 | 行数 | 私有类 | `setState` 次数 |
|---|---:|---:|---:|
| `repo_page.dart` | **4,624** | 23 | **66** |
| `settings_page.dart` | 2,680 | 9 | — |
| `search_page.dart` | 1,447 | 10 | 8 |
| `issue_page.dart` | 1,284 | 8 | 14 |

`repo_page.dart` 一个文件同时承担：仓库详情加载、目录树浏览、文件读写、分支管理、Release、Actions、Pages/CNAME、协作者/转移/删除、设置弹层……23 个私有类挤在一处。**这不是"页面"，这是一个没有边界的子系统。**

### 2.3 状态机重复：抽象做了一半

`PagedController` 的文档自称"从 repo_page 私有 `_Paged` 提取为公共控件，页面层不再各自持有一份分页"，实测只有 `repo_page` 用它；`dashboard_page.dart:703` 仍保留私有 `_RepoPaged`，**同样实现了一遍 `_generation` 竞态防护 + 刷新排队 + dispose 保护**。

后果：同一个竞态 bug 修两遍，未来改一处漏两处——正是 `QUALITY_STANDARD` 想避免的"多份 truth"。

---

## 3. 代码质量

### 3.1 God 类清单（需要拆）

| 文件 | 行数 | 说明 |
|---|---:|---|
| `domain/gh/gh_api.dart` | 2,312 | **单类 104 个方法**，覆盖 15+ 端点域 |
| `domain/gh/repo_file_service.dart` | 2,042 | 文件写回/冲突/大文件 |
| `domain/ix/ix_download.dart` | 1,766 | 下载引擎 |
| `surface/settings.dart` | 1,143 | 设置控制器（ChangeNotifier） |
| `base/net/net_dns.dart` | 1,224 | DNS + DoH |

`GhApi` 的 104 个方法意味着：认证/仓库/分支/内容/树/提交/Release/搜索/Pages/组织/星标/Issue/PR/Gist/Actions 全在一个类里。任何端点契约变更都要在 2,300 行里定位。

### 3.2 `catch (_)` 静默吞异常：88 处

分布：base 26 / domain 22 / kernel 7 / surface 33。

其中一部分是合理的"best-effort"（如 `permissions.dart` 探测能力、`desktop_window` 平台调用），但 `QUALITY_STANDARD §16` 明写"不吞异常；捕获后若不重抛，必须转化为明确结果或告警"。至少 `repo_page.dart` 的 7 处、`dashboard_page` 1 处需要逐条复核：它们吞掉后是否留了日志/用户可见状态。当前没有任何门禁区分"合理 best-effort"与"掩盖 bug 的空 catch"。

### 3.3 正面

- `AsyncController` 的世代计数、dispose 保护、软错误保留旧数据、100ms 防抖设计成熟，注释解释了"为什么"而非"是什么"。
- `OgLNotifier` 把 7 份私有 `_toast` 收编为唯一出口，三态（success/info/warning）在底色/前景/图标三重区分——这是正确的做法。

---

## 4. UX 语义（P0：最该先动的地方）

### 4.1 核心缺陷：89 处把原始异常弹给用户

典型调用（`repo_page.dart:331`、`settings_page.dart:395`、`issue_page.dart:255` …）：

```dart
} catch (error) {
  _notifier.warning(_t('actionFailed', {'error': error}));   // error 是 Object
}
```

`OgLI18n.t` 对 `args` 做 `'$v'` 插值，于是用户看到的是异常对象的 `toString()`：

- `GhAuthException(401): Bad credentials`
- `GhRateLimitException(secondary): ...`
- `GhNotFoundException(/repos/x/y): {"message":"Not Found"}`
- `SocketException: Failed host lookup: 'api.github.com'`
- `FormatException: Unexpected character (at line 1, column 1)`

而中文文案是「操作失败：{error}」「读取失败：{error}」——**前缀是给人看的，后缀是给日志看的**。共 `70` 个 `*Failed` 键、`89` 个 `'error':` 调用点，`repo_page` 独占 31 处。

**这直接违反项目自己的 `QUALITY_STANDARD §38`**："错误信息面向用户：说发生了什么、能做什么；堆栈留给日志。"

### 4.2 更隐蔽的第二层：日志反而丢了真相

唯一的"人话映射器" `ogLDescribeError`（`async_controller.dart:232`）只被**加载路径**使用，且它把异常 `toString()` 关键词匹配成四选一（网络/权限/不存在/未知）后：

```dart
_error = ogLDescribeError(label, loadError);
OgLAppLog.instance.add(_t('loading'), _error!, severity: critical); // ← 记的是人话
```

即：**UI 显示了人话（但动作路径没有），日志只存了人话，原始异常类型/状态码/堆栈全部丢失**。`catch (error)` 也没有接 `StackTrace.current`，`OgLAppLog.add(area, message)` 签名根本不接收异常对象。

结果：用户报"某操作失败"，开发者翻日志只看到"操作失败：网络连接失败，请检查网络"，**没有 status code、没有 stack、没有请求路径**——无法定位。这是"该进日志的没进，不该进 UI 的进了 UI"的完整颠倒。

### 4.3 其它 UX 问题

| 问题 | 证据 | 影响 |
|---|---|---|
| 人为 300ms 最小加载时长 | `async_controller.dart:50,149` | 50ms 就返回的数据也要空等 300ms 骨架，牺牲响应性换"不闪" |
| 字号上限硬夹 3.2 | `og_l_app.dart:111-119`（注释还写 `[0.85,2.0]`，与代码 3.2 不一致） | 系统无障碍字号 >320% 被强行压回；注释/代码漂移 |
| `catch (_)` 静默 | 88 处 | 失败无痕（若未补日志） |
| 表单错误态各写各的 | 7 个页面各自持 `String? _error`（login/onboarding/new_*/file_preview/legal） | 错误展示样式/位置/清除时机不一致 |

### 4.4 做对了什么

- 空态/错误态基础设施（`view/async/async_view.dart` 的 ErrorPane/EmptyPane/SoftErrorBar）设计正确，有图标+原因+重试。
- Tooltip 覆盖已从旧版的"26 个里 21 个没有"收敛到**52 个 IconButton / 51 个有 tooltip**——a11y 这一项已合格。
- `OgLNotifier` 在 messenger 已卸载时会**留日志而非静默**，这个细节很对。

---

## 5. UI 设计

### 5.1 令牌纪律强（正面）

实测 `lib/surface/pages`：硬编码 `EdgeInsets` 仅 1 处、裸 `SizedBox` 1 处、裸 `fontSize` 1 处、字面色 29 处（多为 `Colors.transparent` 与种子色表）。`theme.dart` 577 行把 Card/Dialog/Snackbar/Button/FAB/Menu 的形状全部对齐 MD3 档位，语义色 `OgLSemanticColors` 带对比度注释。这比绝大多数 Flutter 项目干净。

### 5.2 但 shell 仍是 MD2，且门禁看不见

`client_shell.dart:340` 注释写"MD3 导航栏（Material 3 `NavigationBar` 形态）"，实际用的是 **`BottomNavigationBar`**（MD2 组件），并裸写：

```dart
selectedFontSize: 14,
unselectedFontSize: 12,
```

两个问题：
1. **组件语义错**：MD3 对应物是 `NavigationBar`（带 indicator pill），`BottomNavigationBar` 是 MD2。这与"纯 MD3 重写"的宣发直接矛盾；
2. **裸字号绕过 textTheme**：`ui_audit` 的裸 `fontSize:` 规则只匹配 `fontSize:`，匹配不到 `selectedFontSize:`/`unselectedFontSize:`——**门禁正则盲区**。

同理 `OgLAppBar` 是否包 `AppBar` 需确认主题 `appBarTheme` 是否被覆写（旧 Roast 指出过），当前 29 页统一 `OgLAppBar` 是进步。

### 5.3 设计"身份"仍偏模板

Dashboard 已用 `SliverAppBar.large` 大标题 + `SegmentedButton` + 摘要带，结构符合 MD3。但：

- 特色四件套里"终端绿/橙/蓝"已落地（`OgLSemanticColors`），"数据行等宽"已落地（`OgLMono`），"ScrollAware FAB"存在——**身份是有的**；
- 但 `repo_page` 内仍有 `Color(0xFFFF4081)` 这类绕过 ColorScheme 的 accent（`repo_page.dart:2559`），说明页面私下开了口子；
- 缺"一屏一个视觉重心"的层次：仓库页信息密度极高，却仍是长滚动 + 大量并列卡片，没有主次。

> 我未能构建产物截图（本机 `/root/flutter` 下无可用 `bin/flutter`），UI 判断基于代码结构而非像素。若要像素级评审，需在 CI 的 `ui-shots` 产物上做。

---

## 6. 文档 / 宣发 / 仓库规整

### 6.1 README 事实错误（宣发，P1）

| 位置 | 写的 | 实际 |
|---|---|---|
| `README.md:53` / `README-en.md:53` | "6 种界面语言（中/繁/英/德/法/俄）" | **30 种**（`og_l_i18n.dart:97` + `assets/i18n` 30 目录 + i18n_scan 确认） |
| `README.md:16` badge | `i18n-6 languages` | 同上，应为 30 |
| `README.md:28` | "截图待补" | 未完成占位，直接对外 |
| `README.md:82` | Flutter **3.47.5**（Dart 3.13） | 与 `pubspec` 的 `sdk >=3.6 / flutter >=3.24` 不一致，且版本号可信度存疑 |

对开源项目，"语言数写错 5 倍"是硬伤——它同时说明 README 没有跟随 v6.4.0→30 语言的变更同步（`pubspec` 注释里恰好记录了 v6.4.0 曾从 15 收敛到 6，后又扩到 30，README 停在 6）。

### 6.2 文档考古层过厚（违反 §56）

- `archive/legacy/`(60+) + `archive/audits/`(50+) + `archive/plans/`(20+) ≈ **139 份一次性文档 / 3.2 MB**；
- `docs/README.md` 版本戳 v17.0.0、`ARCHITECTURE.md` v17.1.0、`QUALITY_STANDARD` v14.0.0，而项目 v17.2.0——版本戳漂移；
- `§56`："文档只收持续有效的手册；一次性规划落地后移除，不留考古层。" 现状与规范冲突。

建议：把 `archive/`、`audits/`、`plans/` 移到独立 `ogl-docs-archive` 仓库或以 GitHub Releases 附件形式归档，主仓只留 `ARCHITECTURE / SURFACE_LAYERING / DESIGN_CONSTITUTION / QUALITY_STANDARD / CONSISTENCY / guides/*`。

### 6.3 双轨发布物

- `release_notes/`（90 个 md，中英对照）
- `changed/`（169 文件、1 MB，Jekyll/Chirpy 站点，`_content` 里又是一套版本 md）
- `CHANGELOG.md`（2,299 行）

三套"版本历史"并存，信息源不唯一，容易漂移（`changed/_content` 里最新条目是否与 CHANGELOG 一致无门禁保证）。建议：**单一事实源 = CHANGELOG**，`release_notes/` 由脚本从 CHANGELOG 生成，`changed/` 站点构建时读取 `releases.json`，不再手工维护 `_content/*.md`。

### 6.4 版本一致性

`version_sync.py` 只校验 `pubspec` 与 `kOgLAppVersion`，不校验 README 语言数、docs 版本戳、release_notes 是否齐全。

---

## 7. 安全 / 令牌

### 7.1 结论：**无泄露**

- `git grep` 全仓：无 `ghp_`/`github_pat_`/私钥/`api_key=` 实值；命中的全是 i18n 里"令牌应以 ghp_ 开头"的提示文案。
- 无 `.env`/`.pem`/`.key`/keystore 入库；`.gitignore` 明确排除签名私钥与 `.translate-work/`。
- `gh_client.dart:627` 只在请求头注入 `Bearer ${token.value}`，不打印；`NOTICE`/README 声称"界面与日志脱敏"。

### 7.2 待加固

- `QUALITY_STANDARD §39`："脱敏从 toString 开始"。但异常 `toString()`（§4.1）本身不含 token，风险低；真正风险是**若把请求头/响应体塞进错误串**，会连 token 一起进 UI。当前 `GhNotFoundException.body` 可能包含服务端返回体，属潜在面。
- 建议新增门禁：`log_token_audit.py` —— 扫描所有 `OgLAppLog`/异常构造，禁止出现 `token|authorization|Bearer` 变量直接入字符串。

---

## 8. 门禁盲区汇总（这是"0 违规"的真相）

| 盲区 | 现有门禁 | 建议新增规则 |
|---|---|---|
| MD2 旧组件 | `ui_audit` 只禁 4 个已删组件名 | 禁 `BottomNavigationBar(`、`ElevatedButton(`、`RaisedButton(`，要求 `NavigationBar/FilledButton` |
| 裸字号变体 | 只匹配 `fontSize:` | 扩到 `selectedFontSize|unselectedFontSize|labelTextStyle` |
| 用户错误黑话 | 无 | `ux_copy_audit.py`：`'error':` 插值必须是 humanized 类型，`_t(..., {'error': <非字符串>})` 即违规 |
| 日志丢原始异常 | 无 | `log_fidelity_audit.py`：`catch` 到 `Object` 必须 `log(..., error, stack)` |
| God 文件 | 无 | 单文件 >800 行 / 单类 >40 方法即警告，>1500 行 fail |
| 文档考古 | 无 | 主仓 `docs/{archive,audits,plans}` 文件数 >N 即警告 |
| README 事实 | 无 | 语言数/版本号与 `pubspec`/`locales` 交叉校验 |
| 静默吞异常 | 无 | `catch (_) {}` 空体 + 前后 5 行无 log 即警告 |

---

## 9. 优先级矩阵

| 级别 | 事项 | 理由 |
|---|---|---|
| **P0** | 错误语义重构（§4.1–4.2） | 用户每次失败都看到技术黑话，且日志无真相——最伤体验与可维护性 |
| **P0** | 拆 `repo_page` / `GhApi` / `repo_file_service` | 4.6k 行 / 104 方法，任何改动都是盲改 |
| **P1** | 消除 `_RepoPaged` 并行实现 | 单一事实源 |
| **P1** | README 语言数/版本/截图 + docs 版本戳 | 宣发硬伤，成本极低 |
| **P1** | shell 改 `NavigationBar` + 字号走 textTheme | 与 MD3 宣发一致 |
| **P1** | 主仓文档考古层迁出 | 仓库规整 |
| **P2** | 300ms 最小加载时长可配/移除 | 响应性 |
| **P2** | 字号上限放开到系统值 + 布局适配 | 无障碍 |
| **P2** | 88 处 `catch (_)` 逐条复核 | 可靠性 |
| **P2** | 新增 5 支门禁（§8） | 防回归 |
