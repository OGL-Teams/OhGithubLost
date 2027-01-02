# 门禁脚本参考 / Gate Scripts Reference

> 状态 / Status：参考（Reference） · 面向技术人员 / For engineers
> 范围 / Scope：`tool/*_audit.py`、`changed/check_content.py`、`tool/gate_of_gates.py` 及配套检查脚本

> **更新时间 / Last Updated**：2027-01-02　**对应版本 / Version**：v29.0.1（文档同步门禁：新增 `content.doc_sync` = `tool/doc_sync_gate.py`，manifest 35 → 36 支；ci.yml quality 新增「Doc sync gate」步，build.yml release 新增「Doc sync gate (release)」发布拦截步；版本命名门禁：新增 `content.version_format` = `tool/version_format_audit.py`，manifest 36 → 37 支，ci.yml shard 3 执行、`build.yml` 的 dispatch 校验复用同一实现。**第三轮**：`content.doc_sync` 由 `warn` 升为 **`fatal`**（fatal 门禁 32 → 33），`gate_of_gates.py` 增补 `doc_sync_gate` 的 `GATES` 条目与「只改 `lib/` 不改文档」合成 git 仓反例；`version_format_audit.py` 增 `--number` / `--check-sequence` 与 `versionCode` 号段公式（VERSIONING §3.1））

本目录逐项给出：名称、扫描对象、判据、退出语义。所有参数取自各脚本 `--help` 与源码；
未实现 `--help` 的脚本（如 `contrast_audit.py`）按源码记录。
Names, scan targets, criteria and exit semantics are extracted from each script's `--help` and source.

## 1. 核心门禁 / Core gates

| 名称 / Name | 命令 / Command | 扫描什么 / Scans | 判据 / Criterion | 退出语义 / Exit |
| --- | --- | --- | --- | --- |
| 分层审计 / layer | `python3 tool/layer_audit.py --fatal` | `lib/**/*.dart`（含 `platform/`），相对 import/export 目标 | `surface→domain→base→kernel` 只许向下；`platform/` 只许 kernel；装配根/类型门面 `domain/domain_bridge.dart`、`surface/surface_bridge.dart`、`surface/types.dart` 豁免；`KNOWN` 白名单为空；`--lib` 可指定根目录 | 违规>0 且 `--fatal`→**1**；扫描 0 文件→**1**（空扫即失败）；否则 0。输出「文件总数：」 |
| 结构契约 / contract | `python3 tool/contract_audit.py --fatal` | `lib/` 四层文件头、相对 export/import、`defaultTargetPlatform`、`docs/` 活文档引用、`main.dart` 装配顺序 | ① 指向不存在文件/向上导出 ② 层级头 L0–L3 与 `platform` 前缀（豁免 `HEADER_EXEMPT`） ③ 平台判定仅 `PLATFORM_ALLOW` ④ 活 docs 中 `docs/[A-Z0-9_.-]+\.md` 引用须存在（跳过 `audit_*.md` 与占位符） ⑤ 模块装配层序单调不减 | 合计>0 且 `--fatal`→1；否则 0。输出「合计：」 |
| 门面类型面 / facade | `python3 tool/facade_audit.py --fatal` | `lib/surface/types.dart`、`surface_bridge.dart`、`domain/domain_bridge.dart` | `types.dart` export 须带 show/hide，`SERVICE_WORDS` 服务类不得新增（基线 `IxPresign`）；bridge 公开字段类型不得越 `LEGACY_BRIDGE_FIELDS`；domain `late final` 实现类不得越 `LEGACY_DOMAIN_FIELDS` | 问题>0 且 `--fatal`→1；否则 0 |
| 门禁之门禁 / gof gating | `python3 tool/gate_of_gates.py --fatal` | 临时空 CWD 下调用 **33 支**门禁（含 v28 新门禁 arch/i18n-shards/i18n-dead/warn/state/size/ux-copy/log-fidelity、v3 `event_code_audit`、audit15 补齐的 contract_diff / i18n_key / legal / docs / readme_fact / voice / sort_imports / domain_result / gate_coverage、以及第三轮的 `doc_sync_gate`）+ 在**临时仓库副本**上逐支注入反例（28 支 + 合成假仓 2 支：`gate_coverage_audit` 缺登记、`doc_sync_gate` 只改 lib 不改文档）+ 空扫注入（1 项）＝ 31 项 | 每支 exit=0 且输出含证据关键字；禁「文件总数：0」空扫；每支反例必须让门禁返回非 0；空扫（`layer_audit --lib <空目录>`）必须失败；`SKIPPED` 3 支（`build.dart_syntax` 122s 太慢 / `build.format` 需 dart 工具链 / `build.meta` 自身递归）逐条写明原因 | 任一问题且 `--fatal`→1；否则 0 |
| i18n 扫描 / i18n | `python3 tool/i18n_scan.py --check` | `lib/**/*.dart` 中文字面量 + `assets/i18n/` + `pubspec.yaml` | 界面文案 0 未本地化；分片键集合与 zh 一致；值必须字符串；locales/目录/pubspec 三处一致；**每个分片必须列入 `OgLI18n.pages`**（漏列运行时会回退成键名）。`--allowlist` 文件豁免；`--json` 导出清单 | `--check` 任一失败→1；通过/报告模式→0。输出「语言清单一致」 |
| 版本一致性 / version | `python3 tool/version_sync.py`（`--fix` 用 pubspec 改写 main.dart） | `pubspec.yaml` `version:`、`lib/main.dart` `kOgLAppVersion`、`README.md`/`AGENTS.md` 前 8 行 | 正则 `^version:\s*(\d+\.\d+\.\d+(?:-(?:alpha\|beta\|rc)\.\d+)?)`（预发布后缀一并捕获，`+BUILD` 不参与比对）与 `kOgLAppVersion = '...'` **完整版本串**相等（预发布期即 `29.0.0-beta.1`）；文档头无 `v\d+\.\d+\.\d+` | 不一致或写死→1（有 `--fix` 则先改写再仍返回 1 提示确认）；读不到→**2**；一致→0 |
| 内容门禁 / check_content | `python3 changed/check_content.py --check`（`--fatal` 等价别名） | `changed/_content/*.md`（跳过 `_` 开头） | 禁止行内代码、`.dart`、`lib/`、`test/`、下划线/驼峰标识符、开发流程词（CI/CD/PR/commit 等）、内部机制词（SSE/SDK/token/cache 等）、`v\d+.`、感叹号结尾、人称「我们/你/大家」；`PROPER_NOUNS` 白名单（macOS/iOS/GitHub 等） | 有可疑表述→1；无→0 |
| CI 配置 / ci_config | `python3 tool/ci_config_audit.py --fatal` | `.github/workflows/*.yml`（需 PyYAML，缺→**2**） | YAML 可解析且有 `jobs`；缓存路径不写死绝对路径、不缓存 runner 只读 SDK `/ndk`、`/cmake`；缓存键绑定 `pubspec.yaml` 或 `FLUTTER_VERSION`；cache/save 有 matrix 独占条件；发布压缩并行（有 `&` + `wait`） | 问题>0 且 `--fatal`→1；否则 0 |
| Action 钉版 / action_pin | `python3 tool/action_pin_audit.py --fatal` | workflow 中 `uses:` | 必须有版本、禁 `@main|master|HEAD|latest`、须在 `ALLOWED` 基线（9 项官方 major tag）；本地 action / docker:// 跳过 | 问题>0 且 `--fatal`→1；否则 0 |
| 动效分级 / motion | `python3 tool/motion_audit.py --fatal` | `lib/surface/**/*.dart` | 禁硬编码 `Duration(...)`（仅等待提示词/`motion-allow:` 豁免）、隐式动效组件、缩放/模糊、`Curves.linear`；白名单 `lib/surface/view/motion/motion.dart`、`lib/surface/view/motion/animations.dart` | 违规>0 且 `--fatal`→1；否则 0。输出「扫描」 |
| 动效覆盖 / motion_coverage | `python3 tool/motion_coverage_audit.py --fatal` | `lib/surface/**/*.dart` | 裸 `AnimatedOpacity/Container/Size/...` 的 duration 须走 `OgLAnim`/`Duration.zero`；`OgLReveal(`/`OgLSurfaceSwitch(`/`OgLAnim.enabled(` 消费点 ≥ `MIN_CONSUMERS = 10` | 问题>0 且 `--fatal`→1；否则 0 |
| UI 令牌 / ui | `python3 tool/ui_audit.py --fatal` | `lib/**/*.dart` | 裸 `EdgeInsets`/`SizedBox`/`BorderRadius`/`fontSize` 须在 `SPACE_SCALE`/`RADIUS_SCALE`；字面色须 `colorScheme`/`OgLSemanticColors`；曲线仅 `CURVES_ALLOWED`；`ALLOW` **按（文件, 规则）二元豁免**（v28 起，不再整文件放行；每条须写理由与最小规则集合） | 命中>0 且 `--fatal`→1；否则 0 |
| 性能反模式 / perf | `python3 tool/perf_audit.py --fatal` | `lib/surface/**/*.dart` | 报告急加载长列表（含 `for (` 的 `ListView(`）、`shrinkWrap: true`、宽 `MediaQuery.of(context)`、`Opacity(`、四类 saveLayer（`BackdropFilter`/`ImageFilter.blur`/`ColorFiltered`/`ShaderMask`）；**fatal 仅**未登记 `SHADER_ALLOW` 的 saveLayer + 未登记 `ALLOW` 的 shrinkWrap/宽 MediaQuery | 有 fatal 命中且 `--fatal`→1；否则 0 |
| 语义色对比度 / contrast | `python3 tool/contrast_audit.py [--fatal]` | `lib/surface/view/theme.dart` 的 `OgLSemanticColors.light/.dark` | WCAG 2.1 **明暗双档**：on* 对各自色块 ≥4.5:1；success/warning/info 对 `surface` 与 `surfaceContainerHighest` 均 ≥4.5:1（文字级）；明/暗底色按 #0969DA 种子实测 #F9F9FF/#E2E2E9 与 #121212/#1C2128 | 问题>0→1；否则 0。输出「语义色对比度审计」 |

## 1b. 用户可见质量门禁（v17.2 新增）

| 名称 / Name | 命令 / Command | 扫描什么 / Scans | 判据 / Criterion |
| --- | --- | --- | --- |
| 用户文案 / copy | `python3 tool/ux_copy_audit.py --fatal` | `lib/surface/**/*.dart` | `{'error': X}` / `{'detail': X}` 的 X 必须是 `ogLUserError(...)`；`'$error'` 字符串插值同样违规 |
| 日志保真 / log fidelity | `python3 tool/log_fidelity_audit.py --fatal` | `lib/**/*.dart` | `catch` 后用户异常必须经 `ogLUserError`；原始异常与堆栈由 `OgLAppLog.failure` 落盘（凭证脱敏） |
| 体积 / size | `python3 tool/size_audit.py --fatal` | `lib/**/*.dart` | 新文件 >1500 行失败；存量按 `BASELINE`（+5 容差）只许下降；>800 行提醒 |
| README 事实 / readme | `python3 tool/readme_fact_audit.py --fatal` | `README*.md`、`assets/i18n/`、CI | 语言数一致、无「截图待补」、Flutter 版本与 CI 一致 |
| 文档规整 / docs | `python3 tool/docs_audit.py --fatal` | `docs/**`、`pubspec.yaml` | 规范文档版本戳一致、本地相对链接无死链；考古层（`docs/{archive,audits,plans}`）超 60 项仅提醒——一次性文档迁到仓库根 [`archive/`](../../archive/README.md)（不进 `docs/` 统计），现行文档保留在 `docs/` |
| 结构审计 / surface | `python3 tool/surface_audit.py --fatal` | `lib/surface/**`、`lib/domain/**` | import 多引号/条件 import/`part` 解析；R8（pages 不得 import `dart:io`/`crypto`，services 禁交互通道）、R9（controller 不得定义 Widget 类，带基线） |
| i18n 键审计 / i18n_key | `python3 tool/i18n_key_audit.py --fatal` | `lib/surface/pages/**` | 页面内 `_t('key')` 的 key 必须存在于对应分片（38 语言） |
| 法律条款 / legal | `python3 tool/legal_audit.py --fatal` | 全语种许可文案、仓库 LICENSE | 必须声明「仅仓库根 LICENSE 具法律效力」且 LICENSE 为 Apache-2.0 |
| 语法审计 / dart_syntax | `python3 tool/dart_syntax_audit.py --fatal` | `lib/**`、`test/**` | 全仓 .dart 可被 `dart format --output=none` 解析（补本地 analyze 缺口） |
| 文档同步 / doc_sync（v29 新增，第三轮升 fatal） | `python3 tool/doc_sync_gate.py --base <ref> --fatal`（本地 `--base HEAD~1`；`--list` 规则表；`--release-check` 发布拦截） | `git diff <base>...HEAD` 的文件名 + `pubspec.yaml` 差异段（PR 用 `base.sha`、push 用 `before`） | 四条规则：**code** `lib/**`·`assets/**`·`pubspec.yaml` 依赖段 → 须改 `docs/**`/`README.md`/`CHANGELOG.md`/`release_notes/**`/`changed/**` 之一；**ci** `tool/**`·`.github/workflows/**` → 须改 `docs/guides/GATES_REFERENCE.md` 或 `docs/guides/CI_NAMING.md`；**i18n** `assets/i18n/**` → 须改 `docs/guides/I18N.md` 或 `CHANGELOG.md`；**arch** `lib/surface/surface_bridge.dart`·`lib/domain/domain_bridge.dart`·`lib/kernel/**` → 须改 `docs/ARCHITECTURE.md` 或 `docs/ARCHITECTURE_COM.md`。纯文档提交（`docs/**`·`*.md`·`changed/**`·`release_notes/**`）放行；commit message 或 PR 描述里的 `[docs-skip] <理由≥10 字>` 显式豁免并打印理由（只写标记/理由过短不放行） | 违规>0 且 `--fatal`→**1**；通过 / 豁免 / 无法比较（非 git 仓库、浅克隆缺 base、全零 `before`）→0（无法比较打印 `⚠ SKIP`，不误报不崩溃）；`--base` 为空串→2 |

## 1c. 架构门禁（v28 新增，统一清单 `tool/gate_manifest.json`）

统一入口：`python3 tool/gate_runner.py [--category arch|style|content|build|size|state] [--only <id>] [--json] [--fatal] [--upgrade-warn]`，
或 `tool/gates.sh`。清单 **37 支**（以 `python3 tool/gate_runner.py --list` 为准：v28 30 支 + v3 Phase 0 3 支 + `arch.domain_result` 1 支 + `build.gate_coverage` 1 支 + v29 `content.doc_sync` 1 支 + v29 `content.version_format` 1 支），级别 `fatal`（失败阻断）/ `warn`（只提示，输出 `WARN` 行，rc=0）。

| 名称 / Name | 命令 / Command | 扫描什么 / Scans | 判据 / Criterion | 分级 |
| --- | --- | --- | --- | --- |
| 分层矩阵 / arch | `python3 tool/arch_audit.py --fatal` | `lib/**/*.dart` 的 import/export 目标 | v3 矩阵：`kernel→kernel`；`base→kernel/base/platform`；`platform→kernel/platform/contract`；`domain→kernel/base/domain`（`domain/contract` 层内）；`surface→kernel/platform/surface`（不得直连 base/domain 实现，仅白名单 `surface_bridge.dart`/`types.dart` 与 `domain/contract/*` 前缀）；`mod→kernel/base/platform/mod/contract`（收紧：禁止 domain 实现，仅 `domain/contract/*` 前缀）；`contract→kernel/contract` + `dart:*`（禁止 `dart:io` 与 `package:flutter/`，R-ARCH-12）；规则矩阵导出 `tool/arch_rules.json`，`--list-rules --json` 输出 14 条规则 | fatal |
| 事件码表 / event_codes | `python3 tool/event_code_audit.py --fatal` | `lib/kernel/contract/event_bus.dart` 的 `OgLDomainEvents` 常量、`lib/**/*.dart` 的 `OgLDomainBus.emit(OgLDomainEvents.<常量>`、`docs/EVENT_CODES.md` §1 事件登记表 | 常量必须登记、发射点必须已登记（且必须走常量）、登记事件必须至少一处 emit；空扫（0 事件）即失败。输出 `事件码审计：N 事件 / M 发射点 / 问题 K 处`；`--json` 可读 | fatal |
| 契约差异 / contract_diff | `python3 tool/contract_diff_audit.py --fatal` | `lib/contract/**/*.dart` 顶层声明（`class/enum/mixin/extension/typedef/const/final/函数/getter`）与类内 `const` 成员 × `tool/contract_baseline.json` | 删除或改名（相对基线缺失的符号）即破坏性 → rc=1；新增允许；基线缺失须先 `--write`（不可空基线报绿）。输出 `契约差异审计：新增 N / 删除 M` | fatal |
| TODO/大文件/空 catch / warn_audit | `python3 tool/warn_audit.py` | `lib/**/*.dart` | TODO/FIXME 计数、>800 行文件、空 catch、print、单类 setState 过多 | warn |
| 页面状态规范 / state.pages | `python3 tool/state_audit.py` | `lib/surface/pages/**` | 页面 >800 行、`initState` 直接发 API、裸 `showDialog(`、Feature Slice 目录缺 `README.md` | warn |
| i18n 分片逐语种 / i18n shards | `python3 tool/gate_i18n_shards.py --fatal` | `assets/i18n/<code>/*.json`（38 语种 × 31 分片） | 每语种每分片：键与英文一致、值非空、占位符一致、不得与英文逐字同形 | fatal |
| i18n 死键 / i18n_dead | `python3 tool/i18n_dead_keys.py [--json]` | `assets/i18n/zh/*.json` 键 × `lib/**/*.dart` 字面量 | zh 分片里存在但 `lib/` 从未以字面量引用的键；动态拼接键走 `ALLOW_PREFIXES`（`netDiag` / `accelScope`）；空扫（<100 键）失败 | warn |
| 架构度量快照 / arch_snapshot | `python3 tool/arch_snapshot.py --check`（`--write` 写基线，`--json` 可读） | `lib/**/*.dart` 七层文件数/行数、Top10 大文件、`test/**/*.dart` 用例数、`DomainResult` 覆盖文件数、`OgLDomainBus.instance.on` 订阅数 | 与 `tool/arch_baseline_v3.json` 对比：相对偏差 >20% 且绝对变化达下限（文件 ≥3 / 行 ≥250 / 其它 ≥5）即 rc=1；基线缺失 rc=1 | warn |
| DomainResult 覆盖 / domain_result | `python3 tool/domain_result_coverage.py --fatal` | `lib/domain`、`lib/surface` 中 `Future<DomainResult` 出现处 | `Future<DomainResult` ≥ 5 且覆盖 ≥ 2 文件；输出 `DomainResult 覆盖：N 处 / M 文件` | fatal |
| 元门禁 / gof gating | `python3 tool/gate_of_gates.py --fatal` | 32 支门禁在临时空 CWD + 反例自测（临时仓库副本上逐支注入 28 支 + 合成假仓 1 支 + 空扫 1 项 = 30 项；`SKIPPED` 3 支写明原因） | 每支 exit=0 且输出含证据关键字；空扫必须失败；每支反例必须把门禁打红 | fatal |
| 版本命名契约 / version_format | `python3 tool/version_format_audit.py --fatal`（`--version X.Y.Z[-beta.N]`、`--number N`、`--check-sequence V1,V2,…`、`--tag v…`、`--git-tags`、`--selftest`、`--no-pubspec`） | `pubspec.yaml` `version:`（名字 + `+BUILD`）、`release_notes/v<版本>.md`、`--version` / `--number` / `--check-sequence` / `--tag` / `git tag` 输入 | 规则权威 [`../VERSIONING.md`](../VERSIONING.md)：R1 `MAJOR.MINOR.PATCH[-alpha.N\|-beta.N\|-rc.N]`，三段各 ∈ [0,99] 且 `MAJOR ≥ 1`，预发布序号 ∈ [1,99]（`-beta.0` / 裸 `-beta` 非法）；R2 `+BUILD = base = MAJOR*10000 + MINOR*100 + PATCH`；R3 `release_notes/v<版本>.md` 必须存在（预发布同样要求）；R4 tag = `v` + 版本号且与目标版本一致；R5 旧式 tag 仅在 `--git-tags` 中降级为 WARN（`--strict-legacy` 则失败）；**R6（第三轮）** 预发布只用于 `PATCH = 0` 的版本（`29.0.1-rc.2` 非法）；**R7（第三轮）** Android `versionCode`（VERSIONING §3.1）：正式版 `= base`、预发布 `= base − 100 + 序号`（`29.0.0-beta.1` → `289901` < `29.0.0` → `290000`），`--number N` 对单个号判定、`--check-sequence` 要求发布顺序严格递增（拦「beta 号 ≥ 正式版号」「序号倒退」「撞号」）。内置 `--selftest` 54 例 | 问题>0 且 `--fatal`→1；仅告警或通过→0；自测失败→1。输出 `[version_format] 通过` |
| 门禁覆盖元校验 / gate_coverage | `python3 tool/gate_coverage_audit.py --fatal`（`--root DIR`、`--json` 可读） | `tool/gate_manifest.json` 的 fatal 门禁 × `.github/workflows/ci.yml`（直接调用或 `gate_runner --only <id>`）× `tool/gate_of_gates.py` 的 `GATES` / `NEGATIVES` / `SKIPPED` | manifest 每支 fatal 门禁：① 在 ci.yml 带齐 manifest 参数被执行，或在 `GATES` 里；② 在 `NEGATIVES` 里有反例，或在 `SKIPPED` 里写明原因；③ 注册表里不许有 manifest 没登记的孤儿项。输出 `门禁覆盖审计：manifest N 支（fatal M / warn K）` | fatal |

> 新增门禁只需登记到 `tool/gate_manifest.json`（`id / category / level / cmd / desc`），并在 CI 加对应步。
> 当前 CI 里没有「WARN 汇总步」：warn 级门禁（`size.arch_snapshot` / `size.warn` / `state.pages` /
> `content.i18n_dead`）分别落在 `audits` shard 2（`arch_snapshot --check`）与 `gate_of_gates` 间接执行
> （`warn_audit` / `state_audit` / `i18n_dead_keys`）。`gate_runner --category size --category state --level warn`
> 是**本地**可用的等价汇总命令（`tool/gates.sh size` 等）。

> `content.doc_sync`（v29 新增，**第三轮已升为 `fatal`**）：manifest 里 `level = fatal`（fatal 门禁
> 32 → 33），本地 `gate_runner.py --fatal` / `gates.sh` 即按 fatal 计数；`gate_of_gates.py` 增补了
> `GATES` 条目（`doc_sync_gate --base HEAD --fatal`，任意 CWD 可跑、自报「变更范围：」）与反例
> （合成真 git 仓，只改 `lib/` 不改文档 → 必须打红）。CI 落点不变：ci.yml quality job 的
> 「Doc sync gate」步以 `python3 tool/doc_sync_gate.py --base "$DOC_SYNC_BASE" --fatal` 执行，失败写
> `FAIL: doc_sync_gate` 进严格模式汇总、由 Final gate 统一抛错；build.yml release job 的
> 「Doc sync gate (release)」步以 `--release-check --fatal` 拦截发布三件套。

## 2. 辅助检查与工具 / Supporting checks

| 名称 / Name | 命令 / Command | 扫描什么 / Scans | 判据 / Criterion | 退出语义 / Exit |
| --- | --- | --- | --- | --- |
| import 排序 / sort_imports | `python3 tool/sort_imports.py --dry-run --fatal` | Dart import 分组（`dart:` / `package:` / 相对） | 检测可排序块；`--dry-run` 不写盘，`--fatal` 有待排序块→1 | 0 = 已规范；1 = 需排序 |
| 格式护栏 / dart format | `dart format --language-version=3.6 --set-exit-if-changed --output=none lib test` | `lib/` + `test/` Dart 源文件 | 有格式差异即非零；CI 不读 `analysis_options.yaml` | 0 = 一致；非 0 = 需格式化 |
| 统计图表自检 / stats_chart | `python3 tool/stats_chart.py --selftest` | 坐标系 / 刻度 / 降采样逻辑 | `--selftest` 内置自检；常规参数 `--repo`、`--history`、`--out-dir`、`--max-points` | 自检失败→1；通过→0 |
| 注入器自检 / inject selftest | `python3 tool/inject_platform_spec_selftest.py` | Android/Windows/Linux 平台文件注入 | 幂等性、缺 `why` 拒绝、Kotlin DSL 语法、权限位；无 `argparse` 参数 | 失败→1；通过→0 |
| APK 证书 / verify_apk_cert | `python3 tool/verify_apk_cert.py --apk <apk> --keystore <jks> [--storepass android] [--alias androiddebugkey]` | APK 签名块证书 vs keystore 证书 | 从 `keytool -exportcert -rfc` 取期望 DER，与实际签名块 DER 比对并打印 SHA-256 | 0 = 证书一致；1 = 不一致或解析失败 |
| 文档口风 / voice_audit | `python3 tool/voice_audit.py --fatal` | README 卷首、`changed/_content/v*.md`、`USAGE.md` 及三份 VOICE 细则 | 宣传卷首禁无证最高级/硬广；用户日志禁类名·路径·内部术语与绝对化承诺；全类禁感叹号·表情（状态标记与反例段落豁免） | 0 = 口风一致；1 = 有串味 |
| 静态分析 / analyze | `flutter analyze --fatal-infos --fatal-warnings` | 全仓 Dart | info / warning 即失败 | 0 = 无问题；非 0 = 有诊断 |
| 单元测试 / test | `flutter test --reporter expanded` | `test/` 全量 | 任一测试失败即失败 | 0 = 全通过；非 0 = 有失败 |
| 发版门禁 / generate_posts | `python3 changed/generate_posts.py [--content-dir DIR] [--releases FILE]` | `changed/_content/<tag>.md` + `changed/releases.json` | 只为 `releases.json` 中 `v` 开头版本生成 `_posts`；先清空旧文章；正文缺失打 `[缺失]` | 已发布版本缺正文→1；全部生成→0 |

## 3. CI 实际执行顺序 / CI execution order

`.github/workflows/ci.yml` 分三组（analyze 为 fail-fast 单步阻断；quality 与 audits 每步失败写入
`/tmp/strict_failures.txt`，各自终审统一 fail）：

**analyze job**（有 dart 环境，fail-fast）：`flutter pub get` → `flutter analyze --fatal-infos --fatal-warnings`
（不写 `/tmp/strict_failures.txt`，诊断一出本 job 即红；`quality` 通过 `needs: [analyze]` 等它）。

**quality job**（有 dart 环境）：`flutter pub get` → `gate_runner --only build.dart_syntax,build.format`
（= `dart_syntax_audit --fatal` + `dart format --language-version=3.6 --set-exit-if-changed --output=none lib test`）
→ `sort_imports --dry-run --fatal` → `check_content --check`
→ `doc_sync_gate --base "$DOC_SYNC_BASE" --fatal`（「Doc sync gate」步：PR 取 `pull_request.base.sha`、
push 取 `event.before`、`workflow_dispatch` 无基线 → `⚠ SKIP`；失败写 `FAIL: doc_sync_gate`）
→ `flutter test --reporter expanded` → 严格模式终审 → 上传 `ui-shots` 截图（`if-no-files-found: warn`）。
quality 的 Checkout 用 `fetch-depth: 0`（文档同步门禁要做 `<base>...HEAD` 三点比较）。
`flutter analyze` 已不在 quality 里重复执行（它由 analyze job 独占）。

**audits 分片**（只读门禁，4 片并行，无 dart）：

| 分片 | 门禁 |
| --- | --- |
| shard 0 | `layer_audit` / `gate_i18n_shards` / `action_pin_audit` / `i18n_scan --check` / `ux_copy_audit` / `readme_fact_audit` / `docs_audit` |
| shard 1 | `surface_audit` / `motion_coverage_audit` / `motion_audit` / `log_fidelity_audit` / `gate_coverage_audit` / `stats_chart --selftest` |
| shard 2 | `contract_audit` / `gate_of_gates` / `ci_config_audit` / `ui_audit` / `size_audit` / `arch_snapshot --check` / `voice_audit` / `inject_platform_spec_selftest` |
| shard 3 | `arch_audit` / `facade_audit` / `version_sync` / `version_format_audit` / `perf_audit` / `i18n_key_audit` / `legal_audit` / `contract_diff_audit` / `domain_result_coverage` |

`contrast_audit` / `event_code_audit` / `warn_audit` / `state_audit` / `i18n_dead_keys` 由 `gate_of_gates` 间接执行。
`gate_coverage_audit`（shard 1）反查上面这张落点表是否真的覆盖了 manifest 的每支 fatal 门禁。
`audit15 批5 #1`：`contract_diff_audit` / `domain_result_coverage`（fatal）与 `arch_snapshot --check`（warn）
此前只在 manifest 登记、CI 从不执行，现已分别进 shard 3 / shard 2。

`build.yml`（发布构建）额外执行：Android 版本护栏（APK 用 `aapt dump badging` 读 `versionName` +
`versionCode`；AAB 腿读 `build/app/outputs/bundle/release/output-metadata.json`）、
网络权限护栏（UTF-16LE 扫描 `INTERNET` 等）、`verify_apk_cert.py`、
`verify_boot_define.py dart_define.json`（apk 腿）、发布 job 的产物按名单对账（11 个目录 × zip/7z）。

`build.yml` 的 **release 拦截**（v29 新增，「Doc sync gate (release)」步，紧跟 Checkout）：
`python3 tool/doc_sync_gate.py --release-check --fatal` —— 自**上一个正式 tag**（`vX.Y.Z`，
beta/alpha/rc 不算；由 `git tag --list 'v*' --sort=-v:refname` 且须为 HEAD 祖先）以来**代码区**
（`lib/**`、`assets/**`、`pubspec.yaml` 依赖段）有改动时，目标版本（`$VN` → pubspec version）
必须三件套齐备：`release_notes/v<ver>.md`（预发布通道另接受 `v<ver>-<channel>.md`）+
`CHANGELOG.md` 里有 `<ver>` 条目（`## <ver>（日期）`）+ `changed/_content/v<ver>.md`；
缺任意一件 → 本步 fail（`--fatal` 退出 1），打包与创建 Release 均不执行。
该 job 的 Checkout 用 `fetch-depth: 0`（浅克隆没有 tag 与历史）。

本地最小自检 / Minimal local self-check：

```bash
python3 tool/gate_of_gates.py --fatal
python3 tool/version_sync.py
python3 tool/i18n_scan.py --check
python3 changed/check_content.py --check
```

## 4. 已知门禁缺口 / Known gate gaps

- `contrast_audit.py` 接受 `--fatal`（与 manifest 对齐）；即使不带 `--fatal` 也按问题数返回 0/1。
- `i18n_shard_check.py` 内 `ROOT='/root/OhGithubLost'` 为绝对路径常量，换路径需改源码（待核实）。
- 审计脚本共 27 支 `*_audit.py`（含 `layer` / `surface` / `contract` / `facade` / `size` / `ui` /
  `perf` / `motion` / `motion_coverage` / `i18n_key` / `ux_copy` / `log_fidelity` / `docs` /
  `voice` / `legal` / `readme_fact` / `ci_config` / `action_pin` / `dart_syntax` / `contrast` /
  `event_code` / `contract_diff` / `domain_result_coverage` / `version_format` 之外的
  `arch` / `gate_coverage`）；审计所述「门禁脚本」含全部 `tool/*.py`，非仅 `*_audit.py`。
- 推送前自证：`python3 tool/prepush_check.py`（`sort_imports --dry-run --fatal` → `gate_runner --fatal`
  → 失败项 id + 修法提示；退出码 0/1）。
