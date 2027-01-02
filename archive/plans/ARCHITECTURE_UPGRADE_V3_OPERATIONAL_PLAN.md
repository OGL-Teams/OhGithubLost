# OhGithubLost 架构升级 v3 操作方案

> **更新时间 / Last Updated**：2026-12-24　**对应版本 / Version**：v28.0.0（`pubspec.yaml` `28.0.0+280000`）
> **性质**：操作方案（可执行、可验收、可分工），不是规范基线。规范仍以 `docs/ARCHITECTURE.md`、`docs/SURFACE_LAYERING.md`、`docs/QUALITY_STANDARD.md` 为准。
> **上位文档**：[ARCHITECTURE_UPGRADE_V2.md](ARCHITECTURE_UPGRADE_V2.md)（总纲 §16 清单 / §17 进度）、[ARCHITECTURE_REORG_PLAN.md](ARCHITECTURE_REORG_PLAN.md)（结构重整 / §6 Mod 生态）
> **配套文档**：[PERMISSION_GATEWAY_SPEC.md](../../docs/plans/PERMISSION_GATEWAY_SPEC.md)（权限网关不变量）、[LAYER_COLLABORATION_SPEC.md](../../docs/plans/LAYER_COLLABORATION_SPEC.md)（层级协作协议）、[ARCHITECTURE_TREE.md](ARCHITECTURE_TREE.md)（现状地图）、[V28_REFACTOR_CHECKLIST.md](V28_REFACTOR_CHECKLIST.md)（冲刺清单）、[GATES_REFERENCE.md](../../docs/guides/GATES_REFERENCE.md)（30 支门禁口径）
> **核验口径**：文中所有数字于 2026-12-24 在本仓库实测（`rg --files` + `wc -l` + `tool/gate_manifest.json` 解析）。本地 `git log -1` = `f9f467f8`（`27b47c6f` 之上再收口 `code_editor_page.dart` 与 `repo/code/repo_code_ops.dart` 两处改动，工作树干净），`origin/main` = `3d5a9680`（本地领先、尚未推送）。任务书提及的 `5e569bec` 在本地对象库中不存在（`git cat-file -t` 报 not a valid object）；本文件的首版曾在 `f9f467f8` 里以 194 行草稿形态入库，现为完整版。全部结论以本地实测为准。
> **本文回答**：v2 总纲的十一条主线里，**哪些已落地、哪些没落地、没落地的怎么在 v28.1–v29 里按任务切开、谁能并行、每条用什么命令验收、失败怎么回滚**。

---

## 0. 阅读与执行约定

- 任务编号 `P<阶段>-<序号>`，与 §9 附录 A 的任务总表一一对应；每个任务 ≤2 小时，可独立提交、独立回滚。
- 「验收命令」均为仓库现成入口：`tool/gates.sh all`、`tool/gate_runner.py --only <id>`、`flutter analyze --fatal-infos --fatal-warnings`、`flutter test`。门禁清单唯一事实来源是 `tool/gate_manifest.json`。
- 门禁口径（[GATES_REFERENCE.md](../../docs/guides/GATES_REFERENCE.md)）：fatal 级失败即阻断；warn 级只打 `WARN` 行、rc=0。本方案要求 **30 支 → 33 支，fatal 失败 0、新增 warn 命中 0**。
- 任何一条「加强 / 优化 / 提升」都必须跟一个可运行的命令或一个可数的阈值；写不出来就不写。

---

## 1. 现状量化盘点（2026-12-24 实测）

### 1.1 分形体量

| 层 | 文件（`.dart`） | 行数 | 最大子目录 | 与 ARCHITECTURE_TREE（v27.2 快照）相比 |
|---|---:|---:|---|---|
| `lib/kernel` | 28 | 5,701 | `kernel/contract` 10 文件 / 2,133 行 | +3 文件 / +497 行（新增 `error_model` / `event_bus` / `domain_result`） |
| `lib/base` | 33 | 7,971 | `base/net` 15 / 4,192；`base/disk` 14 / 3,569；`base/log` 2 / 95 | 持平 |
| `lib/domain` | 51 | 15,906 | `domain/gh` 32 / 9,440；`domain/ix` 15 / 4,672；`domain/sys` 3 / 1,123 | +1 文件 / +135 行 |
| `lib/surface` | 131 | 50,450 | `pages` 49 / 29,909；`view` 35 / 9,657；`controller` 35 / 6,346；`core` 6 / 2,034；`facade` 3 / 387 | +18 文件 / +2,650 行（`repo/` 切片 + `page_kit` + `forms/`） |
| `lib/platform` | 8 | 672 | 窗口 4 实现 + `audio_capability` + `platform_capability_registry` | +1 文件 / +84 行 |
| `lib/mod`（L2.5） | 4 | 965 | `mod_permission.dart` 499；`mod_host.dart` 208；`mod_manifest.dart` 176；`mod_module.dart` 82 | v28 新增 |
| `lib/contract`（L0.5） | 2（+README） | 140 | `capability.dart` 121；`contract_api.dart` 19 | v28 新增 |
| `lib/main.dart` | 1 | 719 | 装配根 | 持平 |
| **合计** | **262** | **82,524** | — | 230 文件 / 77,900 行 |

关键比值：`surface/pages` 占全仓行数 **36.2%**；`domain/gh` 占 domain 的 **59.3%**；L2.5 + L0.5 两个新层合计 **0.965 + 0.14 = 1.1%**，即「契约与扩展面」体量极小、尚未承重。

### 1.2 最大文件 Top 15（`rg --files lib -g '*.dart' | xargs wc -l | sort -rn`）

| # | 文件 | 行 | 层 | `size_audit` 基线（上限 / 目标） |
|---:|---|---:|---|---|
| 1 | `lib/surface/pages/settings_page.dart` | 2,968 | surface | 2963 / 500（+5 触线） |
| 2 | `lib/surface/pages/search_page.dart` | 1,987 | surface | 1987 / 600 |
| 3 | `lib/domain/gh/repo_file_service.dart` | 1,892 | domain | 1892 / 600 |
| 4 | `lib/domain/ix/ix_download.dart` | 1,678 | domain | 1677 / 600（**+1 越线**） |
| 5 | `lib/surface/pages/issue_page.dart` | 1,383 | surface | 1383 / 600 |
| 6 | `lib/base/net/net_dns.dart` | 1,285 | base | 1284 / 600（**+1 越线**） |
| 7 | `lib/surface/settings.dart` | 1,254 | surface | 1250 / 60（**+4 越线**） |
| 8 | `lib/base/disk/disk_cache.dart` | 1,161 | base | 1157 / 600（**+4 越线**） |
| 9 | `lib/surface/pages/repo_page.dart` | 1,159 | surface | 5905 / **400** |
| 10 | `lib/domain/gh/gh_client.dart` | 1,145 | domain | 未登记（>800 ⇒ warn） |
| 11 | `lib/surface/pages/repo/repo_settings_tab.dart` | 1,115 | surface | 未登记（>800 ⇒ warn） |
| 12 | `lib/domain/gh/gh_models.dart` | 1,042 | domain | 1042 / 600 |
| 13 | `lib/domain/gh/gh_api.dart` | 1,025 | domain | 1021 / 400（**+4 越线**） |
| 14 | `lib/surface/pages/about_page.dart` | 1,009 | surface | 未登记 |
| 15 | `lib/surface/pages/repo/code/repo_code_tab.dart` | 993 | surface | 未登记 |

> 读数一：**基线文件里有 5 个已经越上限**（`ix_download` +1、`net_dns` +1、`settings.dart` +4、`disk_cache` +4、`gh_api` +4）。`size_audit` 的 `BASELINE` 容差是 +5 行，现在还能过；Phase 0 必须把上限按下表压到「≤ 当前行数」，否则「基线只许降」这条不变量事实上已经破了。
> 读数二：`repo_page.dart` 的 target 是 400 行、现状 1,159 行；`V28_REFACTOR_CHECKLIST.md` 写的验收线是「≤1500」。v3 统一取 **800 行**（M-01），并把 `size_audit.py` 的 target 改 800，消灭两个口径。

### 1.3 门禁 30 支现状（解析 `tool/gate_manifest.json`）

| 维度 | 数量 | 明细 |
|---|---:|---|
| 门禁总数 | 30 | `arch` 5、`style` 5、`content` 11、`build` 6、`size` 2、`state` 1 |
| 级别 | fatal 27 / warn 3 | warn = `size.audit` 提醒项、`size.warn`（`warn_audit.py`）、`state.pages`（`state_audit.py`） |
| 元门禁 | 21 支 | `tool/gate_of_gates.py` 在临时空 CWD 下跑 21 支 + 反向注入 |
| CI 接入 | 部分 | `ci.yml` 的 quality job 按 GATES_REFERENCE §3 的 29 步顺序执行；v28 新门禁里只有 `arch_audit`、`gate_i18n_shards` 已进 CI，其余靠 `gate_runner.py` 本地跑 |
| 文档门禁 | 1 | `content.docs`（`docs_audit.py`：R1 考古层 NOTE，R2/R3 fatal） |

v3 要加的 3 支（§4 / §5）：`arch.event_codes`、`arch.contract_diff`、`arch.domain_result` → 总数 **33 支**，`gate_of_gates.py` 覆盖 **21 → 24 支**。

### 1.4 测试体量（`test/`）

| 目录 | 文件 | 用例数（`test(` + `testWidgets(`） |
|---|---:|---:|
| `test/base` | 16 | 176 |
| `test/domain` | 19 | 251 |
| `test/kernel` | 10 | 70 |
| `test/mod` | 1 | 14 |
| `test/surface` | 30 | 204 |
| `test/screenshots` | 1 | 2 |
| **合计** | **77** | **717**（`test(` 686 + `testWidgets(` 31），15,283 行 |

覆盖真空：`lib/mod` 4 个文件只有 1 个测试文件（`test/mod/mod_host_test.dart`，14 例，`mod_manifest.tryParse` 只有间接覆盖）；`lib/contract` **0 个测试**；`PlatformCapabilityRegistry` **0 个测试**。截图矩阵 1 支测试 × 30 页 × 4 档（`default` / `dark` / `narrow320` / `text320`）。

### 1.5 新契约的真实落地率（`rg` 实测，这是 v3 的主战场）

| 契约 | 定义处 | 真实引用点 | 读数 |
|---|---|---|---|
| `DomainResult<T>` | `domain_result.dart` 32 处自引用 | `controller/action_runner.dart` 3 处、`error_model.dart` 1 处 | **领域服务 0 个方法返回它** ⇒ 契约空转；v28 清单这一项未勾 |
| `FormController<T>` | `controller/form_controller.dart` 262 行 | `new_issue_page` / `new_gist_page` / `new_repo_page` / `new_release_page` / `workflow_dispatch_page` 5 页 | `workflow_dispatch_page` 只接页面骨架，YAML 动态参数表单仍是原 `setState` |
| `ActionRunner` | `controller/action_runner.dart` | 1 个文件引用 | 页面级写操作（合并 PR、删分支、改 topics）绝大多数未包 |
| `SelectionController` | `controller/selection_controller.dart` | 1 个文件引用 | 批量选择未接线 |
| `EventBus` | `kernel/contract/event_bus.dart` | 订阅 4 处（全在 `surface_bridge.dart`）；发射 6 处（`gh_auth`、`gh_api`、`settings.dart`、`ix_download`、`net_bridge`、`mod_host`） | 订阅者 4 个；`mod.stateChanged` 只有发射没有订阅 |
| `OgLError` | `kernel/contract/error_model.dart` | `error_presenter` 优先 `userKey` | 6 个旧异常已实现；`ModPermissionDenied` 仍只 `implements Exception` |
| `PlatformCapabilityRegistry` | 84 行 | `ModPermGateway.platformAvailable` 1 处 | 只有 `registerDefaults()` 的静态可用性，**无握手/探测/降级**；App 侧 6 能力未迁 |
| `lib/mod` 宿主 | 4 文件 | `main.dart` 装配 `ModLayerModule`（id `surface.mod`，借 `ModuleLayer.surface`） | **无 loader、无 slot、无 Isolate、无 UI slot**；`ModCapability` 目录 8 条 vs 规范 17 条 |
| `OgLPageScaffold` / `OgLAsyncSection` | `view/page_kit.dart` 326 行 | scaffold 5 页、async 段 **0 页** | 组件建好但未被使用 |
| 语义 / 无障碍 | — | `Semantics(` 34 处、`liveRegion` 7 处；`pages` 里 `setState(` 230 处、`Map<String, dynamic>` 225 处 | 页面级语义标签、表单错误播报基本空白 |

### 1.6 已知技术债（每条带证据与判据）

| # | 债务 | 证据 | v3 判据 |
|---|---|---|---|
| D-01 | `DomainResult` 未接入 | 领域层 0 个方法返回它 | ≥40 个领域公开方法返回 `DomainResult<T>`（`domain_result_coverage.py`） |
| D-02 | 表单页未统一 | `workflow_dispatch_page` 728 行仍是原状态机；仅 5 页用 `FormController` | 6 页全覆盖 |
| D-03 | Mod 无包导入 / 无 UI slot | `lib/mod` 4 文件里没有 loader / slot | `mod_loader.dart` + `mod_slot.dart` 落地，单测 ≥18 例 |
| D-04 | EventBus 订阅过少 | 4 订阅 / 1 事件无订阅 | 订阅者 ≥8、事件类型 ≥8 |
| D-05 | 页面级无障碍缺失 | `Semantics(` 34 处 / 49 个页面文件 | ≥20 个页面文件带显式语义标签；`liveRegion` ≥20 处 |
| D-06 | 大文件基线越线 | 5 个基线文件超上限（§1.2） | 0 个超上限；>800 行文件数 11 → ≤8 |
| D-07 | PageKit 空转 | `OgLAsyncSection` 0 消费点 | ≥8 页使用，`state_audit --json` 能数出来 |
| D-08 | 事件码表缺文档 | `event_bus.dart` 注释引用 `docs/EVENT_CODES.md`，仓库 `docs/` 下无此文件 | 新增该文件 + `event_code_audit.py` 进 manifest |
| D-09 | `ModPermissionDenied` 未入错误模型 | `mod_permission.dart` 仅 `implements Exception` | 实现 `OgLError`，`userKey` 命中 i18n |
| D-10 | 契约层无版本 | `lib/contract` 无 `apiVersion`、无 changelog | `api_version.dart` + `CONTRACT_CHANGELOG.md` + `contract_diff_audit.py` |

---

## 2. 目标架构：AS-IS → TO-BE

### 2.1 六个决策（ADR-V3-01 … ADR-V3-06，先拍板再干活）

| 编号 | 决策 | 结论 | 理由（含成本数字） | 被否决的选项 |
|---|---|---|---|---|
| ADR-V3-01 | 是否引入 `lib/features/` | **不引入**；feature 切片继续放 `lib/surface/pages/<feature>/` | 引入 `features/` 要改 `arch_audit` 顶层登记表、`layer_audit` `ALLOWED_TOP_DIRS`、`surface_audit` R7 文件头前缀、`state_audit` 模板、`i18n_key_audit` 路径、`perf_audit` 扫描范围共 **6 支门禁**；i18n 31 分片按页面名命名，重排会触发 38 语种 × 31 分片的 `gate_i18n_shards`。收益为 0：`pages/repo/` 已经是一个 feature 目录（13 文件、5437 行） | 新建 `lib/features/` |
| ADR-V3-02 | surface 内部怎么分 | 维持 `pages / view / controller / core / facade` 五子层；`pages/<feature>/` 下允许 `tabs/`、`sheets/`、`code/`、`widgets/`、`settings/` | 现状已满足 `SURFACE_LAYERING.md` R1–R9；`pages/repo/` 13 文件仅依赖 `repo_shared.dart`，`arch_audit` 0 违规 | 按域拆 `surface/<domain>/` |
| ADR-V3-03 | 层间契约放哪 | 新增 `lib/domain/contract/`（Command / Query / PageResult / 值对象）；`kernel/contract` 只留与领域无关的 `OgLError` / `EventBus` / `DomainResult` / `module` | `arch_audit.py` 第 415 行**已经**放行 `surface → domain/contract/*`，目录一建就生效，零门禁改动；`lib/contract/` 保持「Mod 稳定 API」语义，两套契约不混 | 全部塞 `kernel/contract`（kernel 会认识 repo/issue 语义） |
| ADR-V3-04 | `lib/contract/` 怎么版本化 | 增 `lib/contract/api_version.dart`（`ModApi.version = 1`、`minAppVersion`）+ `CONTRACT_CHANGELOG.md` + `contract_diff_audit.py` | 契约层现只有 2 文件 140 行，破坏性变更靠人眼看不出来；用一条单测把常量与 changelog 最新条目绑住 | 只靠 git 历史 |
| ADR-V3-05 | L2.5 做到哪一步 | v29 内做到「**本地包导入 + UI slot 描述树**」，**不做 Dart Isolate 源码热载**（Dart AOT 无法运行期加载源码，见 `PERMISSION_GATEWAY_SPEC.md` R2） | 包格式 `.oglmod`（zip）+ 目录 Dev 模式 + `SlotRegistry` + `ModUiKit` 描述树；Isolate/RPC 另立 ADR | v29 硬上 Isolate（技术前提未验证） |
| ADR-V3-06 | 平台能力网关形态 | `PlatformCapabilityRegistry` 扩为「登记 + 握手 + 降级」：`register` / `probe()` / `resolve(id)` | 现 84 行只有 `register / registerKnown / isAvailable`；补 `probe` 与 `degradedTo`，对 `ModPermGateway.platformAvailable` 保持 `bool Function(String)` 签名，零改动接入 | 另建 `PlatformGateway`（与权限网关双份裁决，违反 G3 单一裁决点） |

### 2.2 目标目录（只列变化部分）

```
lib/
  kernel/contract/        error_model · event_bus · domain_result · module（不变）
                          + trace.dart（新增：OgLTrace）              [P4-02]
  domain/
    contract/             ← 新增（L2 契约；arch_audit 已放行 surface 读取）
      command.dart          OgLCommand / OgLQuery 基类
      repo_refs.dart        RepoRef / IssueRef 值对象
      page_result.dart      PageResult<T>
      domain_events.dart    6+2 个事件负载类型
    gh/ports/             ← 新增 7 个 Port 接口                          [P2-01]
    gh/service/           ← 新增（迁入结果化后的写方法）                  [P2-02]
    ix/download/          ← 拆分 ix_download.dart                        [P2-03]
  contract/               ← L0.5（Mod 稳定 API）
    api_version.dart      新增                                          [P1-04]
    capability.dart       能力描述符 8 → 17 条                           [P4-05]
    permissions.dart      新增：权限串常量                              [P4-05]
  mod/                    ← L2.5
    mod_loader.dart       新增：包/目录导入 + 校验                       [P5-01]
    mod_slot.dart         新增：SlotRegistry + 贡献点                    [P5-02]
    mod_module.dart       模块 id 现为 `surface.mod`（借 `ModuleLayer.surface`）；改 `mod.host` 需给
                          `ModuleLayer` 加 `mod` 档，排在 P5 末尾、可独立回滚
  platform/
    platform_capability_registry.dart   扩 probe / resolve / setProbe    [P4-04]
  surface/view/mod/
    mod_ui_bridge.dart    新增：描述树 → Widget（渲染只在 surface 侧）     [P5-03]
```

### 2.3 允许依赖矩阵（from → to，精确表）

依据是 `tool/arch_audit.py` 的 `MATRIX` 当前值 + 本方案的三处修改（见下方逐条）。

| from ↓ / to → | kernel | base | platform | domain 实现 | domain/contract | contract | mod | surface | flutter |
|---|:--:|:--:|:--:|:--:|:--:|:--:|:--:|:--:|:--:|
| kernel | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ |
| base | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌（日志/纯计算除外） |
| platform | ✅ | ❌ | ✅ | ❌ | ❌ | ✅ | ❌ | ❌ | ✅（窗口/音频库） |
| domain | ✅ | ✅ | ❌ | ✅ | ✅（层内） | ❌ | ❌ | ❌ | ❌ |
| contract（`lib/contract`） | ✅（仅类型） | ❌ | ❌ | ❌ | ❌ | ✅ | ❌ | ❌ | ❌（**v3 新增断言**：`dart:io` 也不许） |
| mod（`lib/mod`） | ✅ | ✅（经宿主） | ✅（能力句柄） | ❌ **v3 收紧** | 仅类型 | ✅ | ✅ | ❌ | ❌（渲染在 surface 的 `mod_ui_bridge`） |
| surface | ✅ | ❌（除 `surface_bridge.dart`） | ✅ | ❌ 实现 / ✅ `domain/contract/*` | ✅ | ✅ | 仅 `lib/contract` | ✅ | ✅ |
| main.dart | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **跨层白名单 `ALLOW`** | — | — | — | — | — | — | — | — | 现为 `surface/surface_bridge.dart`、`surface/types.dart`、`domain/domain_bridge.dart`、`base/base_bridge.dart`、`main.dart` 五项；**v3 不新增，新增须主代理评审并回写本节** |

与 `tool/arch_audit.py` 的对应修改（逐条，全部落在 P0-04 / P1-05）：

1. `MATRIX['domain']` 不动：`{kernel, base, domain}`；`domain → domain/contract` 属层内，天然放行。
2. `MATRIX['surface']` 不动：第 414–415 行的 `contract_ok = (src_layer == 'surface' and target.startswith('domain/contract/'))` 已允许；**要改的是第 78 行注释与 `--list-rules` 输出**，把这条写成规则号 `R-ARCH-10`，让子代理能自查。
3. `MATRIX['mod']` 从 `{kernel, base, domain, mod, contract, platform}` 收紧为 `{kernel, base, platform, mod, contract}`，并加特判：`src_layer == 'mod' and (target.startswith('domain/contract/') or target.startswith('domain/gh/ports/'))` 才放行——对齐 `LAYER_COLLABORATION_SPEC.md` §1 的「L2.5 只经 domain port/contract」。
4. `contract` 层加断言：出现 `import 'dart:io'` 或 `package:flutter/` 即违规（`MATRIX['contract']` 已禁其它层，但 `dart:*` 是放行的，需单列一条）；`lib/contract` 里的 `OGL-` 错误码必须能在 `docs/EVENT_CODES.md` 找到（复用 `event_code_audit.py`）。
5. 新增 `tool/arch_rules.json`：把上表导出成 JSON，`arch_audit.py --list-rules --json` 读它；改矩阵必须改 JSON，文档与代码只剩一份事实来源。

### 2.4 不变量（v3 期间任何 PR 不得破）

1. 启动链：六阶段顺序、验签、`verify_boot_define.py`、失败页兜底；
2. 分层方向：`arch.layering --fatal` 0 违规，`ALLOW` 白名单不新增项；
3. Token 不出宿主：`lib/contract` / `lib/mod` 不出现 token 字段；
4. i18n 38 语种 × 31 分片键集一致（`content.i18n_shards --fatal`）；
5. 默认拒绝：`ModPermGateway.check` 对未登记 / 未声明 / 未授予 / 平台不可用四类输入均返回 deny（`test/mod/mod_host_test.dart` 现有断言）；
6. 门禁基线只降不升；升基线必须单独提交并在 commit message 写 `baseline-bump` 与理由。

---

## 3. 量化验收指标（全部可在本仓库工具链里跑出来）

> 「现状」列取自 §1 实测；「验证命令」列是**唯一权威命令**——主代理 review 只跑这些命令，不看自述。

| 编号 | 指标 | 现状 | 目标 | 验证命令 / 判据 | 阶段 |
|---|---|---:|---:|---|---|
| M-01 | `repo_page.dart` 行数 | 1,159 | **≤800** | `wc -l lib/surface/pages/repo_page.dart`；`python3 tool/size_audit.py --fatal` rc=0（target 400 改 800） | P3-01 |
| M-02 | 全仓 >800 行文件数 | 11 | **≤8** | `rg --files lib -g '*.dart' \| xargs wc -l \| awk '$1>800' \| wc -l`；`size.warn` bigFiles 计数 11 → ≤8 | P2-03 / P3-07 |
| M-03 | 基线文件越线数 | 5 | **0** | `python3 tool/size_audit.py --report` 的「超上限」行为空 | P0-02 |
| M-04 | 领域方法 `DomainResult` 覆盖数 | 0 | **≥40** | `python3 tool/domain_result_coverage.py --fatal` rc=0 且输出 `covered=40+` | P2-06 |
| M-05 | 订阅者 / 事件类型 | 4 / 6 | **≥8 / ≥8** | `rg -c "\.on\(OgLDomainEvents\." lib` ≥8；`rg -c "static const String" lib/kernel/contract/event_bus.dart` ≥8；`event_code_audit --fatal` | P4-01 |
| M-06 | `FormController` 覆盖页数 | 5（1 页仅骨架） | **≥6** | `rg -l "FormController" lib/surface/pages \| wc -l` ≥6；`state_audit --json` 的 `formPages` ≥6 | P3-04 / P3-05 |
| M-07 | `OgLPageScaffold` / `OgLAsyncSection` 消费页 | 5 / 0 | **≥12 / ≥8** | `rg -l "OgLPageScaffold" lib/surface/pages \| wc -l`；`rg -l "OgLAsyncSection" lib/surface/pages \| wc -l` | P3-06 |
| M-08 | 页面 `setState(` 次数 | 230 | **≤180** | `rg -o "setState\(" lib/surface/pages \| wc -l` | P3-03 |
| M-09 | 页面 `Map<String, dynamic>` 次数 | 225 | **≤150** | `rg -o "Map<String, dynamic>" lib/surface/pages \| wc -l`（与 V2 总纲 §3.3 同口径） | P3-02 |
| M-10 | 语义标签 / `liveRegion` | 34 / 7 | **≥90 / ≥20** | `rg -o "Semantics\(" lib/surface \| wc -l`；`rg -o "liveRegion" lib/surface \| wc -l` | P3-06 |
| M-11 | `flutter analyze` 诊断数 | 0（见 V28 清单） | **0** | `flutter analyze --fatal-infos --fatal-warnings` rc=0；本地无 SDK 时用 `python3 tool/local_analyze.py` + `python3 tool/dart_syntax_audit.py --fatal` 双兜底，**推远端前必须有 CI 绿证据** | 全阶段 |
| M-12 | `flutter test` | 717 例 / 77 文件 | **全绿且 ≥780 例** | `flutter test` rc=0；`rg -o "\btest(Widgets)?\(" test \| wc -l` ≥780（+63） | 全阶段 |
| M-13 | 截图矩阵溢出 | 0 类（清单标 `[~]` 待 CI） | **0** | `flutter test test/screenshots/screenshot_matrix_test.dart` rc=0（30 页 × default/dark/narrow320/text320） | P3-06 |
| M-14 | 门禁总数 / fatal 失败 / 新 warn | 30 / 0 / — | **33 / 0 / 0** | `python3 tool/gate_runner.py --list \| wc -l` = 33；`python3 tool/gate_runner.py --fatal` rc=0；`--level warn --json` 中新门禁命中 0 | P0-03 / P1-05 / P2-06 |
| M-15 | 元门禁覆盖数 | 21 | **≥24** | `python3 tool/gate_of_gates.py --fatal` rc=0 且输出含「24 支」 | P5-05 |
| M-16 | 契约层测试 | 0 文件 | **≥3 文件 / ≥15 例** | `rg --files test/contract \| wc -l` ≥3 | P1-04 / P4-05 |
| M-17 | `lib/mod` 单测 | 1 文件 14 例 | **≥4 文件 / ≥40 例** | `rg -o "test\(" test/mod \| wc -l` ≥40 | P5-01 / P5-02 |
| M-18 | 能力 / 权限条目 | 8 / 0 | **17 / ≥12** | `rg -c "static const String" lib/contract/capability.dart`；`test/contract/permissions_test.dart` 全绿 | P4-05 |
| M-19 | `ModPermissionDenied` 入错误模型 | 未实现 `OgLError` | **实现且 `userKey` 命中 i18n** | `test/mod/mod_error_test.dart`；`python3 tool/event_code_audit.py --fatal` | P4-03 |
| M-20 | Android 发布产物 | CI 矩阵 5 腿 | **≥5 件上传且验签通过** | `build.yml` dispatch 日志 5 条 `upload-artifact`；`python3 tool/verify_apk_cert.py --apk <apk> --keystore <jks>` rc=0 | P5-06 |
| M-21 | 包体积 / CI 时长 | 无基线 | **不高于基线 +2%**；arm64 APK 硬线 ≤45 MB；`ci.yml` quality job ≤25 分钟 | `python3 tool/ci_benchmark.py` 输出；`ls -l build/app/outputs/flutter-apk/*arm64-v8a*.apk` | P0-06 |
| M-22 | 文档门禁 | rc=0（仅 R1 NOTE：`docs/{archive,audits,plans}` 152 项 > 60） | **rc=0，NOTE 允许** | `python3 tool/docs_audit.py --fatal` | 全阶段 |

**阶段总门槛**：`python3 tool/gate_runner.py --fatal` rc=0 → `python3 tool/dart_syntax_audit.py --fatal` rc=0 → `python3 tool/version_sync.py` rc=0 → `flutter analyze` 0 → `flutter test` 全绿。

---

## 4. 分阶段实施路线（Phase 0–5）

**字段**：每个任务 7 项——目标 / 文件（精确路径）/ 改动要点（函数或类签名级）/ 依赖·并行组 / 验收命令 / 回滚点 / 工时。并行组 `G1…G4` 内文件互斥、可同时交给不同子代理。工时合计 **58 小时**。

### Phase 0 — 度量、冻结、补门禁（G1 = P0-01~03，G2 = P0-04~05，G3 = P0-06）

#### P0-00 基线核对（0.5h）
- **目标**：确认起点干净、把「本地领先未推送」的差异登记在本文件 §10，避免后续 diff 混杂。
- **文件**：本文件 §10；`git log origin/main..HEAD --oneline` 的输出贴进 §10 备注。
- **改动要点**：不改代码；确认 `git status --short` 只有本文件一处；把 `f9f467f8` 的提交内容（含本文件草稿）写清。
- **依赖·并行**：无前置，**串行第一**。
- **验收**：`git status --short` 只列 `archive/plans/ARCHITECTURE_UPGRADE_V3_OPERATIONAL_PLAN.md` 一行。
- **回滚点**：`git revert <sha>`（无代码语义）。
- **工时**：0.5h

#### P0-01 架构度量快照脚本（1.5h）
- **目标**：把 §1 的体量/引用数字变成可复算脚本，每个 Phase 末复跑对比。
- **文件**：`tool/arch_snapshot.py`（新增）、`tool/arch_baseline_v3.json`（新增）。
- **改动要点**：`def snapshot(root: Path) -> dict` 返回 `{layers:{kernel:{files,lines},…}, top_files, domain_result_calls, event_bus_subs, form_pages, page_kit:{scaffold,async}, semantics, live_region, set_state, map_dynamic}`；CLI `--write-baseline` / `--check`（任一指标劣化 rc=1）/ `--json`。
- **依赖·并行**：G1。
- **验收**：`python3 tool/arch_snapshot.py --check --json` rc=0；`… --json | python3 -c "import json,sys; assert len(json.load(sys.stdin)['layers'])==7"`。
- **回滚点**：删除两个新文件。
- **工时**：1.5h

#### P0-02 `size_audit` 基线收敛（1.5h）
- **目标**：M-03；把 5 个越线文件的上限压回当前值，并统一 `repo_page` 目标。
- **文件**：`tool/size_audit.py`（`BASELINE`、`--report`）。
- **改动要点**：`BASELINE['lib/surface/pages/repo_page.dart'] = (1159, 800)`；新增 `BASELINE['lib/surface/pages/repo/repo_settings_tab.dart'] = (1115, 600)`；`ix_download` 1677→1678、`net_dns` 1284→1285、`settings.dart` 1250→1254、`disk_cache` 1157→1161、`gh_api` 1021→1025 显式写死并在 commit message 标 `baseline-bump`。
- **依赖·并行**：G1。
- **验收**：`python3 tool/size_audit.py --report` 的「超上限」行 0 条；`python3 tool/gate_runner.py --only size.audit --fatal` rc=0。
- **回滚点**：单独 commit，revert 回原值。
- **工时**：1.5h

#### P0-03 事件码表 + `event_code_audit.py`（2h）
- **目标**：D-08；补 `docs/EVENT_CODES.md`，让代码里的 `OGL-*` 可被机器对账。
- **文件**：`docs/EVENT_CODES.md`（新增）、`tool/event_code_audit.py`（新增）、`tool/gate_manifest.json`（加 `arch.event_codes`）。
- **改动要点**：扫 `lib/**`、`test/**` 字符串字面量的 `^OGL-[A-Z]+-[A-Z]?\d{2,3}$`，与 `EVENT_CODES.md` 表格首列对账；未登记 → `--fatal` rc=1；`--emit` 按号段追加待审条目。号段沿用 `PERMISSION_GATEWAY_SPEC.md` §6.6（`OGL-MOD-1xx…7xx/G0x`）。
- **依赖·并行**：G1。
- **验收**：`python3 tool/gate_runner.py --only arch.event_codes --fatal` rc=0 且输出含「扫描 N 文件」；把 `OGL-FAKE-999` 塞进任一字符串后 rc=1。
- **回滚点**：revert（2 新文件 + manifest 1 条）。
- **工时**：2h

#### P0-04 `arch_audit` 规则导出与 mod 收紧（1.5h）
- **目标**：落实 §2.3 第 2、3、4 条。
- **文件**：`tool/arch_audit.py`、`tool/arch_rules.json`（新增）、`docs/guides/GATES_REFERENCE.md`（补一行口径）。
- **改动要点**：`MATRIX['mod'] = {'kernel','base','platform','mod','contract'}` + 特判 `domain/contract/`、`domain/gh/ports/`；contract 层加 `dart:io` / `package:flutter/` 断言；新增 `ARCH_RULES` 常量与 `--list-rules --json`；注释写入 `R-ARCH-10`。
- **依赖·并行**：G2。
- **验收**：`python3 tool/arch_audit.py --fatal` rc=0 且输出「违规 0 处」；`--list-rules --json` 的 `rules` 长度 ≥10；负例：在 `lib/mod/mod_host.dart` 临时加 `import '../surface/surface_bridge.dart';` 后 rc=1。
- **回滚点**：revert；删 `arch_rules.json`。
- **工时**：1.5h

#### P0-05 `state_audit` 结构化输出（1.5h）
- **目标**：给 M-06 / M-07 提供 JSON 判据。
- **文件**：`tool/state_audit.py`。
- **改动要点**：`--json` 输出 `{bigPages, initStateDirect, bareShowDialog, missingReadme, formPages, pageScaffold, asyncSection}`；「>800 行页面」判定改读 `size_audit.BASELINE`，消掉两套阈值。
- **依赖·并行**：G2。
- **验收**：`python3 tool/state_audit.py --json | python3 -c "import json,sys; d=json.load(sys.stdin); assert 'formPages' in d and 'bigPages' in d"`；`--fatal` 现状 rc=0。
- **回滚点**：revert。
- **工时**：1.5h

#### P0-06 基线记录与三方对账（1h）
- **目标**：记录 CI 时长与产物体积基线（M-21），本地门禁与 CI 步骤逐条对账。
- **文件**：`archive/plans/ARCHITECTURE_UPGRADE_V3_OPERATIONAL_PLAN.md`（§10 记录表）、`tool/ci_benchmark.py` 输出留档。
- **改动要点**：跑 `python3 tool/ci_benchmark.py`（参数按 `--help`）；把「33 支门禁（现状 30 支）vs `ci.yml` 29 步」的差异与缺失项写进 §10。
- **依赖·并行**：G3。
- **验收**：`tool/gates.sh all` rc=0；§10 列出的门禁 id 与 `python3 tool/gate_runner.py --list` 逐字一致。
- **回滚点**：仅文档，revert。
- **工时**：1h

### Phase 1 — 契约层与值对象（G1 = P1-01~03，G2 = P1-04~06）

#### P1-01 `domain/contract/command.dart`（2h）
- **目标**：给读/写请求基类（协作协议 §4 第 1–4 条）。
- **文件**：`lib/domain/contract/command.dart`（新增）、`lib/domain/contract/README.md`（新增）。
- **改动要点**：`abstract class OgLQuery { const OgLQuery({this.refresh=false,this.page=1,this.perPage=30}); int get fingerprint; }`；`abstract class OgLCommand { const OgLCommand({this.baseSha,this.ifMatch}); String get idempotencyKey; Map<String,Object?> toJson(); }`。
- **依赖·并行**：G1。
- **验收**：`python3 tool/arch_audit.py --fatal` rc=0；`python3 tool/dart_syntax_audit.py --fatal` rc=0；`test/domain/command_test.dart` 断言同字段两实例 `idempotencyKey` 相等、异字段不等。
- **回滚点**：删 2 个新文件。
- **工时**：2h

#### P1-02 值对象与 `PageResult`（2h）
- **目标**：把 `'owner/name'` 式拼接与各页自造分页结构收口。
- **文件**：`lib/domain/contract/repo_refs.dart`、`lib/domain/contract/page_result.dart`（新增）、`test/domain/repo_refs_test.dart`（新增）。
- **改动要点**：`class RepoRef { const RepoRef(this.owner,this.name); factory RepoRef.parse(String full); String get full; }`；`class IssueRef { final RepoRef repo; final int number; String get slug; }`；`class PageResult<T> { final List<T> items; final String? nextCursor; final bool hasMore; final int? total; factory PageResult.fromList(...); }`。
- **依赖·并行**：G1。
- **验收**：`test/domain/repo_refs_test.dart` ≥8 例；`python3 tool/dart_syntax_audit.py --fatal` rc=0。
- **回滚点**：删 3 个文件。
- **工时**：2h

#### P1-03 `DomainResult` 便携扩展（1.5h）
- **目标**：让 40 个方法不必各写一遍 switch。
- **文件**：`lib/kernel/contract/domain_result.dart`。
- **改动要点**：`extension DomainResultX<T> on DomainResult<T> { T? get okOrNull; DomainResult<R> map<R>(R Function(T) f); Future<DomainResult<R>> then<R>(Future<R> Function(T) f); }`——`DomainConflict` / `DomainFailed` 分支不调用 `f`。
- **依赖·并行**：G1。
- **验收**：`flutter test test/kernel/domain_result_test.dart` 全绿（新增 ≥4 例）。
- **回滚点**：revert（纯新增 extension）。
- **工时**：1.5h

#### P1-04 `lib/contract` 版本化与契约测试（2h）
- **目标**：ADR-V3-04。
- **文件**：`lib/contract/api_version.dart`（新增）、`CONTRACT_CHANGELOG.md`（新增，仓库根）、`test/contract/api_version_test.dart`（新增）、`lib/contract/contract_api.dart`（加 1 行 export）。
- **改动要点**：`abstract final class ModApi { static const int version = 1; static const String minAppVersion = '28.1.0'; }`；测试断言 `ModApi.version` 等于 `CONTRACT_CHANGELOG.md` 最新 `## v` 条目、`minAppVersion` 不高于 `pubspec` 版本。
- **依赖·并行**：G2。
- **验收**：`flutter test test/contract/api_version_test.dart` 全绿；`python3 tool/arch_audit.py --fatal` rc=0。
- **回滚点**：revert（新增 + 1 行 export）。
- **工时**：2h

#### P1-05 `contract_diff_audit.py`（1.5h）
- **目标**：破坏性契约变更在提交时被拦。
- **文件**：`tool/contract_diff_audit.py`（新增）、`tool/contract_api_baseline.json`（新增）、`tool/gate_manifest.json`（加 `arch.contract_diff`）。
- **改动要点**：正则抽 `lib/contract/**/*.dart` 的类/枚举/顶层常量签名集合，与 baseline 求差；新增允许（`--update` 写回），删除或改签名 → `--fatal` rc=1。
- **依赖·并行**：G2。
- **验收**：`python3 tool/gate_runner.py --only arch.contract_diff --fatal` rc=0；负例：临时改 `ModApi.version` 类里的方法名后 rc=1。
- **回滚点**：revert（tool + baseline + manifest 1 条）。
- **工时**：1.5h

#### P1-06 事件负载类型与 2 个新事件（2h）
- **目标**：payload 从匿名 Map 变有类型（协作协议 §3.3）。
- **文件**：`lib/domain/contract/domain_events.dart`（新增）、`lib/kernel/contract/event_bus.dart`。
- **改动要点**：6 个 `XxxPayload` 类（`AccountSwitchedPayload{accountId,isGuest}` 等，均 `toJson`）；`OgLDomainEvents` 增 `repoRenamed = 'repo.renamed'`、`permissionDenied = 'mod.permissionDenied'`。
- **依赖·并行**：G2。
- **验收**：`python3 tool/event_code_audit.py --fatal` rc=0（新事件已进表）；`python3 tool/dart_syntax_audit.py --fatal` rc=0。
- **回滚点**：revert。
- **工时**：2h

### Phase 2 — Domain 接入 `DomainResult`（G1 = P2-01~02，G2 = P2-03~04，G3 = P2-05~06）

#### P2-01 7 个 Port 接口（2h）
- **目标**：给 `domain/gh` 建 Port 层，surface 与 Mod 只依赖接口。
- **文件**：`lib/domain/gh/ports/{repo,issue,pull,release,search,user,check}_port.dart`（7 个新增）、`lib/domain/gh/ports/README.md`。
- **改动要点**：`abstract interface class XxxPort { Future<DomainResult<T>> …; }`，方法从 `gh_api_*.dart` 公开方法抄；每个 Port ≤12 方法，宁少不滥。
- **依赖·并行**：G1（7 文件可再拆 2 个子代理）。
- **验收**：`python3 tool/arch_audit.py --fatal` rc=0；`rg -c "Future<DomainResult" lib/domain/gh/ports \| awk -F: '{s+=$2} END {print s}'` ≥30。
- **回滚点**：删除 `ports/` 目录（此时无实现方）。
- **工时**：2h

#### P2-02 `repo_file_service` 结果化（2h）
- **目标**：D-01 第一批真实落地。
- **文件**：`lib/domain/gh/repo_file_service.dart`、`lib/domain/gh/service/repo_file_results.dart`（新增）。
- **改动要点**：`createFile` / `updateFile` / `deleteFile` / `uploadFiles` 等写方法改 `Future<DomainResult<RepoFileWriteResult>>`，内部 `guardDomain(...)`；业务拒绝（SHA 冲突、大小超限）显式 `DomainConflict(...)`；**本任务不拆文件**。
- **依赖·并行**：G1。
- **验收**：`flutter test test/domain/repo_file_service_test.dart` 全绿（断言改 `isOk`）；`python3 tool/dart_syntax_audit.py --fatal`。
- **回滚点**：revert 单 commit。
- **工时**：2h

#### P2-03 `ix_download` 拆分（2.5h）
- **目标**：消 Top4 大文件 + 返回 `DomainResult`。
- **文件**：`lib/domain/ix/download/{download_manager,download_planner,download_verifier}.dart`（新增）、`lib/domain/ix/ix_download.dart`（留门面 + export）。
- **改动要点**：`IxDownloadManager` 类名与 public 签名不变；分片/校验/断点判定抽顶层函数；`_emitState` 移到 manager 并带 `traceId`；`start/pause/cancel` 返回 `Future<DomainResult<void>>`。
- **依赖·并行**：G2。
- **验收**：`wc -l lib/domain/ix/ix_download.dart` ≤600；`flutter test test/domain/ix_download_test.dart test/domain/ix_download_manager_test.dart` 全绿；`python3 tool/size_audit.py --fatal` rc=0。
- **回滚点**：revert（4 文件同一 commit）。
- **工时**：2.5h

#### P2-04 surface 侧 `DomainResult` 适配（2.5h）
- **目标**：让 facade / bridge 能消费新返回值，否则 P2-02/03 编译不过。
- **文件**：`lib/surface/surface_bridge.dart`、`lib/surface/facade/{downloads,net_settings,storage}_facade.dart`。
- **改动要点**：`surface_bridge` 加私有 `T? _okOr<T>(DomainResult<T> r, {String? where})`（失败走 `OgLAppLog.failure`）；`action_runner.dart` 的 `run` 增接受 `Future<DomainResult<T>> Function()` 的重载，旧签名保留。
- **依赖·并行**：G2（依赖 P2-02/03 的类型，组末提交）。
- **验收**：`python3 tool/dart_syntax_audit.py --fatal` rc=0；`flutter test test/surface` 全绿。
- **回滚点**：revert（与 P2-02/03 解耦）。
- **工时**：2.5h

#### P2-05 内存 Port 与页面逻辑测试（2h）
- **目标**：建 `FakeRepoPort` 等不触网替身（Q3 的一半）。
- **文件**：`test/domain/ports/fake_ports.dart`、`test/domain/ports/port_contract_test.dart`（新增）。
- **改动要点**：每个 Port 至少 1 个空实现 + 1 个内存实现；测试断言可在不联网环境构造与调用（不依赖 `GhClient`）。
- **依赖·并行**：G3。
- **验收**：`flutter test test/domain/ports` 全绿且新增 ≥12 例。
- **回滚点**：删 2 个新文件。
- **工时**：2h

#### P2-06 `domain_result_coverage.py` 门禁（1.5h）
- **目标**：M-04 自动化。
- **文件**：`tool/domain_result_coverage.py`（新增）、`tool/gate_manifest.json`（加 `arch.domain_result`）。
- **改动要点**：扫 `lib/domain/**` 的公开方法，命中 `DomainResult<` 计 covered；`--fatal` 要求 `covered >= MIN`（Phase 2 起 40，每阶段 +10，上限 80）；`--json` 输出 `{total,covered,ratio,byFile}`。
- **依赖·并行**：G3。
- **验收**：`python3 tool/domain_result_coverage.py --fatal --json | python3 -c "import json,sys; print(json.load(sys.stdin)['covered'])"` ≥40。
- **回滚点**：revert。
- **工时**：1.5h

### Phase 3 — Surface 切片与表单（G1 = P3-01~02，G2 = P3-03~04，G3 = P3-05~06，G4 = P3-07~08）

#### P3-01 `repo_page.dart` ≤800（2h）
- **目标**：M-01。
- **文件**：`lib/surface/pages/repo_page.dart`（1,159 → ≤800）、`lib/surface/pages/repo/repo_page_controller.dart`（新增）、`lib/surface/pages/repo/settings/{basic,topics,permissions}_section.dart`（新增 3 个）。
- **改动要点**：`_RepoPageState` 的装载/刷新/错误文案迁到 `RepoPageController extends ChangeNotifier`（内包 `AsyncController`），页面只留 `ListenableBuilder`；`repo_settings_tab._saveBasic/_saveTopics/_savePermissions` 迁成 3 个 section（每文件 ≤450 行）。
- **依赖·并行**：G1。
- **验收**：`wc -l lib/surface/pages/repo_page.dart` ≤800；`python3 tool/state_audit.py --fatal`；截图矩阵无新增溢出。
- **回滚点**：拆成 2 个 commit（controller / settings 拆分），逐个 revert。
- **工时**：2h

#### P3-02 `repo_code_ops.dart` 拆分（2h）
- **目标**：消 879 行文件 + 换掉 `Map<String, dynamic>`（M-09）。
- **文件**：`lib/surface/pages/repo/code/repo_code_ops.dart` → `repo/code/ops/{ops_create,ops_upload,ops_delete}.dart`。
- **改动要点**：按操作拆；每个文件只暴露 `Future<bool> xxx(BuildContext, …)` 级函数；对话统一走 `controller/overlays.dart` 的 `ogLShowDialog`；参数改 `RepoRef` + `String path`。
- **依赖·并行**：G1。
- **验收**：三文件均 ≤450 行；`python3 tool/surface_audit.py --fatal` rc=0；`flutter test` 全绿。
- **回滚点**：revert。
- **工时**：2h

#### P3-03 `search_page` 切片 + 控制器（2h）
- **目标**：M-08（`setState` 降量）与 `PagedController` 接线。
- **文件**：`lib/surface/pages/search_page.dart` → `pages/search/{search_page,search_controller,search_filters,search_result_tile}.dart`。
- **改动要点**：`SearchController extends ChangeNotifier` 持 `PagedController<SearchItem>`；筛选抽 `search_filters.dart`；页面壳 ≤300 行；**`search_page` i18n 分片名不改**（`i18n_key_audit` 按目录找分片）。
- **依赖·并行**：G2。
- **验收**：新 `search_page.dart` ≤300 行；`python3 tool/i18n_key_audit.py --fatal` rc=0；`flutter test` 全绿。
- **回滚点**：revert。
- **工时**：2h

#### P3-04 `workflow_dispatch` 表单迁 `FormController`（2h）
- **目标**：D-02 的最后一页（v28 清单唯一 `[-]` 表单项）。
- **文件**：`lib/surface/pages/workflow_dispatch_page.dart`（728 行）。
- **改动要点**：`class WfInputs { final Map<String,String> values; }`；`FormController<WfInputs>(validators: …, onSubmit: …)`；提交条交 `OgLFormSection`（该文件已 import 但未用）；「高级：直接输入」保留为一种字段类型。
- **依赖·并行**：G2。
- **验收**：`rg -c "FormController" lib/surface/pages/workflow_dispatch_page.dart` ≥1；页面 ≤600 行；`state_audit --json` 的 `formPages` ≥6。
- **回滚点**：revert（单文件）。
- **工时**：2h

#### P3-05 `settings_section_page` 表单化（1.5h）
- **目标**：M-06 补到 6 页，统一脏检查。
- **文件**：`lib/surface/pages/settings_section_page.dart`。
- **改动要点**：脏检查由 `FormController.dirty` 给 `PopScope`；`OgLFormSection` 提交条。
- **依赖·并行**：G3。
- **验收**：`rg -l "FormController" lib/surface/pages \| wc -l` ≥6；`flutter test test/surface` 全绿。
- **回滚点**：revert。
- **工时**：1.5h

#### P3-06 PageKit 迁移 + 页面语义（2h）
- **目标**：M-07 / M-10。
- **文件**：`lib/surface/pages/{about,repo_insights,repo_tags,gists,notifications,download_manager,action_log,network}_page.dart`（8 个风险最低的）。
- **改动要点**：`OgLPageScaffold(title:…, onRefresh:…, body: OgLAsyncSection<T>(controller:…, builder:…))`；AppBar action 加 `Semantics(label: _t('…'))`；错误行 `liveRegion: true`。
- **依赖·并行**：G3。
- **验收**：scaffold 页 ≥12；async 段页 ≥8；`Semantics(` ≥90；截图矩阵 0 溢出。
- **回滚点**：每页 1 个 commit，逐页 revert。
- **工时**：2h

#### P3-07 `issue_page` 切片（1.5h）
- **目标**：M-02。
- **文件**：`lib/surface/pages/issue_page.dart`（1,383）→ `pages/issue/{issue_page,issue_body,issue_sidebar}.dart`（`issue/issue_dialogs.dart` 已在）。
- **改动要点**：只搬视图，不接控制器；`_t('key')` 的 key 全部留在 `issue_page` 分片。
- **依赖·并行**：G4。
- **验收**：`issue_page.dart` ≤800；`python3 tool/i18n_key_audit.py --fatal` rc=0；`flutter test` 全绿。
- **回滚点**：revert。
- **工时**：1.5h

#### P3-08 `settings_page` 顶层拆分（1.5h）
- **目标**：M-02 的最大头（2,968 → ≤2,000）。
- **文件**：`lib/surface/pages/settings_page.dart` → `pages/settings/sections/{appearance,network,storage,about,mod}.dart`。
- **改动要点**：把分组渲染的私有方法搬成独立 Widget，每段 ≤350 行；跳转逻辑不动。
- **依赖·并行**：G4。
- **验收**：`settings_page.dart` ≤2,000 且 `size_audit.BASELINE` 同步下调（message 标 `baseline-bump`）；`flutter test` 全绿。
- **回滚点**：revert。
- **工时**：1.5h

### Phase 4 — 事件、可观测、平台能力（G1 = P4-01~02，G2 = P4-03~04，G3 = P4-05~06）

#### P4-01 `EventBus` 订阅补齐（1.5h）
- **目标**：M-05，给 `mod.stateChanged` 补真实消费方。
- **文件**：`lib/surface/surface_bridge.dart`、`lib/surface/pages/settings/mod_list.dart`（新增）、`lib/kernel/contract/event_bus.dart`。
- **改动要点**：新增订阅：`mod.stateChanged` → 刷新 Mod 列表；`cache.invalidated` → scope 过滤回调；`repo.renamed` → 失效 repo 缓存；`mod.permissionDenied` → 通知中心计数；订阅句柄统一存 `List<OgLEventSubscription>`，`SurfaceLayerModule.onStop` 里 `cancel()`。
- **依赖·并行**：G1。
- **验收**：`rg -c "\.on\(OgLDomainEvents\." lib` ≥8；`python3 tool/event_code_audit.py --fatal` rc=0。
- **回滚点**：revert。
- **工时**：1.5h

#### P4-02 `traceId` 贯通（1.5h）
- **目标**：一次失败能串起 base → domain → surface 三层日志（V2 总纲 §9.3）。
- **文件**：`lib/kernel/contract/trace.dart`（新增）、`lib/kernel/log/og_l_log_file.dart`、`lib/domain/gh/gh_client.dart`、`lib/mod/mod_host.dart`。
- **改动要点**：`OgLTrace.newId()` 产 16 位 hex，`OgLTrace.current` 由 `Zone` 承载，`OgLTrace.run(id, body)` 内嵌恢复；`KernelLogEntry.traceId` 为空时取 `current`；`GhRequest` 与 `DomainEvent` 透传。
- **依赖·并行**：G1。
- **验收**：`test/kernel/trace_test.dart` 新增 ≥4 例（嵌套、异常恢复）；`python3 tool/log_fidelity_audit.py --fatal` rc=0。
- **回滚点**：revert。
- **工时**：1.5h

#### P4-03 权限网关入错误模型 + 审计归一（1.5h）
- **目标**：D-09。
- **文件**：`lib/mod/mod_permission.dart`、`test/mod/mod_error_test.dart`（新增）。
- **改动要点**：`ModPermissionDenied implements OgLError`，`code` 按 reason 取 `OGL-MOD-201/202/203`，`domain => 'mod'`，`userKey` 映射到现有 `shell` 分片（**不新增 38 语种键**）；`ModPermAuditEvent.toLogLine()` 加 `trace=`，补 `toJson()`。
- **依赖·并行**：G2。
- **验收**：`flutter test test/mod` 全绿且 ≥18 例；`python3 tool/event_code_audit.py --fatal` rc=0。
- **回滚点**：revert。
- **工时**：1.5h

#### P4-04 `PlatformCapabilityRegistry` 握手与降级（2h）
- **目标**：ADR-V3-06。
- **文件**：`lib/platform/platform_capability_registry.dart`、`test/kernel/platform_capability_test.dart`（新增）。
- **改动要点**：新增 `CapabilityHandshake{id,available,degradedTo,reason}`、`Future<CapabilityHandshake> probe(String id)`、`CapabilityHandshake resolve(String id)`、`void setProbe(String id, Future<bool> Function(), {String? degradedTo})`；`isAvailable(String)` 语义与签名不变；未登记 id → `available:false, reason:'unregistered'`。
- **依赖·并行**：G2。
- **验收**：`flutter test test/kernel/platform_capability_test.dart` ≥6 例；`rg -n "platformAvailable" lib/mod/mod_module.dart` 仍只有 1 处构造。
- **回滚点**：revert（旧 3 方法签名未变）。
- **工时**：2h

#### P4-05 能力/权限目录对齐（1.5h）
- **目标**：M-18（8 条 → 17 条），对齐 `PERMISSION_GATEWAY_SPEC.md` §3.5。
- **文件**：`lib/contract/capability.dart`、`lib/contract/permissions.dart`（新增）、`test/contract/permissions_test.dart`（新增）。
- **改动要点**：能力 id 增 `ui.page`、`notify`、`task.background`、`fs.moddir`、`net.proxy`、`account.read`、`search.read`、`issue.write`、`repo.write`；`permissions.dart` 定义 `PermissionSpec{id,risk,layer,scopePattern}` 与常量表；测试断言「每能力 ≥1 权限」「risk 与描述符一致」。
- **依赖·并行**：G3。
- **验收**：`flutter test test/contract` 全绿（≥3 文件）；`rg -c "static const String" lib/contract/capability.dart` ≥17。
- **回滚点**：revert。
- **工时**：1.5h

#### P4-06 诊断快照导出（1h，可裁剪）
- **目标**：诊断导出最小闭环（文本）。
- **文件**：`lib/surface/controller/diagnostics_export.dart`（新增）、`lib/surface/pages/about_page.dart`（1 个入口）。
- **改动要点**：`Future<String> ogLBuildDiagnosticsText({int tailLines = 200})`，输出前 `ogLRedactSecrets`；入口用 `ogLShowDialog`。
- **依赖·并行**：G3。
- **验收**：`python3 tool/perf_audit.py --fatal` rc=0；`rg -n "showDialog\(" lib/surface/pages/about_page.dart` 无命中。
- **回滚点**：revert。
- **工时**：1h

### Phase 5 — Mod 包导入、UI slot、门禁 2.0 与收口（G1 = P5-01~02，G2 = P5-03~04，G3 = P5-05~06）

#### P5-01 `mod_loader.dart`（2.5h）
- **目标**：D-03 前半（zip/目录导入 + 校验）。
- **文件**：`lib/mod/mod_loader.dart`（新增）、`test/mod/mod_loader_test.dart`（新增）。
- **改动要点**：见 §5.4 签名；校验顺序 条目数 → 字节 → 路径白名单（拒 `..`/绝对路径/符号链接）→ `ModManifest.tryParse` → sha256；失败返 `DomainFailed(OgLPlainError(code:'OGL-MOD-5xx'))`。
- **依赖·并行**：G1。
- **验收**：`test/mod/mod_loader_test.dart` ≥10 例；`python3 tool/arch_audit.py --fatal` rc=0（mod 不得 import surface）。
- **回滚点**：删 2 文件。
- **工时**：2.5h

#### P5-02 `mod_slot.dart`（2h）
- **目标**：D-03 后半（7 类 slot 注册表）。
- **文件**：`lib/mod/mod_slot.dart`（新增）、`test/mod/mod_slot_test.dart`（新增）。
- **改动要点**：见 §5.5；重复 id 返回 null（`OGL-MOD-602`）；`unregisterMod` 清零；`of(slot)` 排序稳定。
- **依赖·并行**：G1。
- **验收**：`test/mod/mod_slot_test.dart` ≥8 例；`rg -n "BuildContext" lib/mod` 无命中。
- **回滚点**：删 2 文件。
- **工时**：2h

#### P5-03 `mod_ui_bridge` 与宿主 slot 渲染（2.5h）
- **目标**：让 `ModWidgetNode` 真能渲染，且必带宿主 chrome。
- **文件**：`lib/surface/view/mod/mod_ui_bridge.dart`（新增）、`lib/surface/pages/client_shell.dart`（1 个读取点）、`test/surface/mod_ui_bridge_test.dart`（新增）。
- **改动要点**：`Widget buildModNode(ModWidgetNode n, {required Map<String,Object?> args})` 支持 8 种节点（`column/row/text/button/list/card/textField/tabs/async`），全部走 `OgL*` 令牌；未知节点渲染占位并 `diagnostics.warn(code:'OGL-MOD-603')`。
- **依赖·并行**：G2。
- **验收**：`test/surface/mod_ui_bridge_test.dart` 全绿；`python3 tool/ui_audit.py --fatal` rc=0；`python3 tool/perf_audit.py --fatal` rc=0。
- **回滚点**：revert（新文件 + 1 个读取点）。
- **工时**：2.5h

#### P5-04 示例 Mod 与 `oglmod check`（1.5h）
- **目标**：端到端样例兼回归夹具。
- **文件**：`examples/mods/depgraph/{mod.json,main.dart,README.md}`（新增）、`tool/oglmod.dart`（新增：`check <dir>` / `new <id>`）。
- **改动要点**：`mod.json` 走 `ModManifest` 字段；`oglmod check` 做 schema + 大小 + 权限目录比对；不在 `lib/`，不影响 `arch_audit`。
- **依赖·并行**：G2。
- **验收**：`dart run tool/oglmod.dart check examples/mods/depgraph` rc=0（无 SDK 时以 `mod_loader_test` 的 fixture 断言替代并在 PR 写明）。
- **回滚点**：删 `examples/` 与 `tool/oglmod.dart`。
- **工时**：1.5h

#### P5-05 门禁 2.0 收口与元门禁扩容（2h）
- **目标**：M-15（21 → 24）。
- **文件**：`tool/gate_of_gates.py`、`tool/gate_manifest.json`、`tool/gates.sh`、`docs/guides/GATES_REFERENCE.md`。
- **改动要点**：`GATES` 列表追加 `arch.event_codes`、`arch.contract_diff`、`arch.domain_result` 三支 + 反向注入（未登记码必须失败、0 覆盖目录必须失败）；文档登记 3 支新门禁。
- **依赖·并行**：G3。
- **验收**：`python3 tool/gate_of_gates.py --fatal` rc=0 且输出含「24 支」；`python3 tool/gate_runner.py --list | wc -l` = 33。
- **回滚点**：revert。
- **工时**：2h

#### P5-06 v28.1 发布收口（1.5h）
- **目标**：按发布纪律把本轮推出去（只在里程碑推送）。
- **文件**：`pubspec.yaml`、`lib/main.dart`（`kOgLAppVersion`）、`CHANGELOG.md`、`release_notes/v28.1.0.md`、`changed/_content/v28.1.0.md`、`archive/plans/ARCHITECTURE_UPGRADE_V2.md`（§17 更新）。
- **改动要点**：版本 `28.1.0+280100`；`version_sync.py` 校验；`changed/check_content.py --check` 过。
- **依赖·并行**：G3，**必须最后**。
- **验收**：`python3 tool/gate_runner.py --fatal` rc=0；`python3 changed/check_content.py --check` rc=0；`python3 tool/docs_audit.py --fatal` rc=0；`python3 tool/readme_fact_audit.py --fatal` rc=0。
- **回滚点**：版本号 commit 单独 revert（不动代码）。
- **工时**：1.5h

---

## 5. 新增什么：契约与基础设施清单（9 项）

> 每条都写清「为什么新增 / 接口草案 / 落地文件 / 验收」。接口草案是给子代理的**签名契约**，实现可换、签名不许换；换签名即视为契约变更，要走 `contract_diff_audit`。

### 5.1 `lib/domain/contract/command.dart` — 读/写请求基类

- **为什么**：现在页面 → facade → service 的请求参数是位置参数或 `Map`，`idempotencyKey` 无处安放，`LAYER_COLLABORATION_SPEC.md` §4 的「Command 必须不可变、可 `toJson`、带 `baseSha/ifMatch`」没有落点。
- **接口草案**：
  ```dart
  abstract class OgLQuery {
    const OgLQuery({this.refresh = false, this.page = 1, this.perPage = 30});
    final bool refresh; final int page; final int perPage;
    /// 同参数 ⇒ 同指纹（用于去重/缓存键/日志聚合）。
    int get fingerprint;
  }
  abstract class OgLCommand {
    const OgLCommand({this.baseSha, this.ifMatch});
    final String? baseSha; final String? ifMatch;
    /// 幂等键：类名 + toJson() 的稳定哈希；离线排队与重试去重都用它。
    String get idempotencyKey;
    Map<String, Object?> toJson();
  }
  ```
- **落地文件**：`lib/domain/contract/command.dart`、`lib/domain/contract/README.md`（写入「一页目录：谁产谁、谁消费」）。
- **验收**：`test/domain/command_test.dart` ≥6 例；`python3 tool/arch_audit.py --fatal` rc=0（`domain/contract` 只 import `kernel/contract`）。

### 5.2 `lib/domain/contract/{repo_refs,page_result}.dart` — 值对象与分页结果

- **为什么**：页面层 225 处 `Map<String, dynamic>`，分页各页各写一套 `hasMore` 布尔。
- **接口草案**：
  ```dart
  class RepoRef { const RepoRef(this.owner, this.name);
    factory RepoRef.parse(String full) => …; String get full => '$owner/$name'; }
  class PageResult<T> { const PageResult({required this.items, this.nextCursor, this.hasMore = false, this.total});
    final List<T> items; final String? nextCursor; final bool hasMore; final int? total;
    factory PageResult.fromList(List<T> items, {bool hasMore = false}) => …; }
  ```
- **落地文件**：`lib/domain/contract/repo_refs.dart`、`lib/domain/contract/page_result.dart`、`test/domain/repo_refs_test.dart`。
- **验收**：`test/domain/repo_refs_test.dart` ≥8 例；`PageResult` 被 `repo_code_tab` / `search_controller` 至少各用 1 处（`rg -c "PageResult<" lib/surface` ≥2）。

### 5.3 `lib/kernel/contract/trace.dart` — `OgLTrace`

- **为什么**：`KernelLogEntry` 已有 `traceId` 字段却没人填；`ModPermAuditEvent`、`DomainEvent` 也各自留了 `traceId`。缺一个「当前请求的 traceId」载体。
- **接口草案**：
  ```dart
  abstract final class OgLTrace {
    static String newId();
    static String? get current;              // 无上下文返回 null
    static Future<T> run<T>(String id, Future<T> Function() body); // Zone 实现，rub 后恢复
    static final RegExp format = RegExp(r'^[0-9a-f]{16}$');
  }
  ```
- **落地文件**：`lib/kernel/contract/trace.dart`、`lib/kernel/log/og_l_log_file.dart`（缺省取 `OgLTrace.current`）、`test/kernel/trace_test.dart`。
- **验收**：`test/kernel/trace_test.dart` ≥4 例；一条网络失败日志能 grep 到同一 `trace=` 出现在 base / domain / surface 三个日志域（P4-02 验收时手工跑一次并把结果贴 PR）。

### 5.4 `lib/mod/mod_loader.dart` — 本地包导入与校验

- **为什么**：D-03。现在没有任何「把 Mod 装进来」的代码路径，`.oglmod` 只是文档里的格式。
- **接口草案**（限大小、限条目、拒穿越、可哈希）：
  ```dart
  class ModPackageLimits {
    static const int maxEntries = 64;
    static const int maxBytes = 4 << 20;        // 包总大小 4 MiB
    static const int maxSingleFile = 1 << 20;   // 单文件 1 MiB
  }
  class LoadedMod { final ModManifest manifest; final String root; final String sha256; }
  Future<DomainResult<LoadedMod>> loadFromDir(String dir);
  Future<DomainResult<LoadedMod>> loadFromZip(List<int> bytes);
  ```
- **校验顺序（不可换）**：条目数 → 单文件/总字节 → 路径白名单（拒绝 `..`、绝对路径、符号链接）→ `ModManifest.tryParse` → `sha256` 计算；失败返回 `DomainFailed(OgLPlainError(code: 'OGL-MOD-5xx'))`，**永不抛出**。
- **落地文件**：`lib/mod/mod_loader.dart`、`test/mod/mod_loader_test.dart`、`test/mod/fixtures/`（3 个畸形包样本）。
- **验收**：`test/mod/mod_loader_test.dart` ≥10 例（含超限 1 例、穿越 2 例、畸形清单 2 例、哈希 1 例）；`rg -n "BuildContext|flutter/" lib/mod/mod_loader.dart` 无命中。

### 5.5 `lib/mod/mod_slot.dart` — UI slot 注册与渲染约束

- **为什么**：Mod 的「新建页面」与「往仓库页加 Tab」在代码里不存在；`lib/contract` 有 `ui.slot` 能力却无注册表。
- **接口草案**（贡献点只吐数据节点，**不暴露 `BuildContext`**）：
  ```dart
  enum ModSlot { bottomNavMore, repoTab, settingsSection, discoverCategory, appbarAction, commandPalette, page }
  class ModWidgetNode { const ModWidgetNode(this.type, {this.props = const {}, this.children = const []});
    final String type; final Map<String, Object?> props; final List<ModWidgetNode> children; }
  class ModSlotContribution {
    const ModSlotContribution({required this.slot, required this.modId, required this.id,
      required this.titleKey, required this.build});
    final ModSlot slot; final String modId; final String id; final String titleKey;
    final List<ModWidgetNode> Function(Map<String, Object?> args) build;
  }
  class SlotRegistry {
    ModSlotContribution? register(ModSlotContribution c);  // 重复 id 返回 null（OGL-MOD-602）
    List<ModSlotContribution> of(ModSlot slot);
    bool unregisterMod(String modId);                       // 卸载即净
  }
  ```
- **渲染约束**：`ModWidgetNode.type` 白名单 8 种（`column/row/text/button/list/card/textField/tabs/async`），未知类型渲染占位并记 `OGL-MOD-603`；渲染实现在 `lib/surface/view/mod/mod_ui_bridge.dart`（surface 侧），**`lib/mod` 内不得出现 `Widget`/`BuildContext`**。
- **落地文件**：`lib/mod/mod_slot.dart`、`lib/surface/view/mod/mod_ui_bridge.dart`、`test/mod/mod_slot_test.dart`、`test/surface/mod_ui_bridge_test.dart`。
- **验收**：`rg -n "BuildContext|import 'package:flutter" lib/mod` 无命中；`test/mod/mod_slot_test.dart` ≥8 例；`python3 tool/arch_audit.py --fatal` rc=0（mod → surface 不被允许，靠 `SlotRegistry` 反转依赖）。

### 5.6 `PlatformCapabilityRegistry` 扩展 — 能力握手与降级

- **为什么**：现在只有 `register/registerKnown/isAvailable` 三个方法，能力可用性是编译期写死的 `registerDefaults()`；真机上「剪贴板被系统策略禁掉」这类情况无处表达。
- **接口草案**：
  ```dart
  class CapabilityHandshake {
    const CapabilityHandshake({required this.id, required this.available, this.degradedTo, this.reason = ''});
    final String id; final bool available; final String? degradedTo; final String reason;
  }
  // 新增 2 方法；isAvailable(String) 签名与语义保持不变（ModPermGateway 零改动接入）
  Future<CapabilityHandshake> probe(String id);
  CapabilityHandshake resolve(String id);
  void setProbe(String id, Future<bool> Function() probe, {String? degradedTo});
  ```
- **落地文件**：`lib/platform/platform_capability_registry.dart`、`test/kernel/platform_capability_test.dart`。
- **验收**：`test/kernel/platform_capability_test.dart` ≥6 例；`rg -n "platformAvailable" lib/mod/mod_module.dart` 仍只有 1 处构造（接口未变）。

### 5.7 事件登记表 + `docs/EVENT_CODES.md` + `tool/event_code_audit.py`

- **为什么**：D-08——`event_bus.dart` 注释引用了 `docs/EVENT_CODES.md`，文件不存在；`OGL-MOD-*` 号段只在 spec 里。没有表就没有对账。
- **表结构（`docs/EVENT_CODES.md`，三列）**：`码 | 号段/触发条件 | 发射点（文件:符号）`。首批登记：`OGL-MOD-001`（`mod_module.onRegister`）、`OGL-MOD-2xx`（`mod_permission` 拒绝原因）、`OGL-MOD-602/603`（slot 冲突/未知节点）、`OGL-EVT-001`（订阅者异常）。
- **事件名登记**（`lib/kernel/contract/event_bus.dart` 的 `OgLDomainEvents`，8 个）：`account.switched`、`cache.invalidated`、`download.stateChanged`、`settings.changed`、`mod.stateChanged`、`net.health.changed`、`repo.renamed`、`mod.permissionDenied`；每个在 `EVENT_CODES.md` 有一行「负载字段」。
- **落地文件**：`docs/EVENT_CODES.md`、`tool/event_code_audit.py`、`tool/gate_manifest.json`（`arch.event_codes`）。
- **验收**：`python3 tool/event_code_audit.py --fatal` rc=0；反向注入一个 `OGL-FAKE-999` 后 rc=1。

### 5.8 可观测性统一：traceId 贯穿日志 / 审计 / 事件

- **为什么**：三处都留了 `traceId` 字段但互不连通（`KernelLogEntry`、`ModPermAuditEvent`、`DomainEvent`）。
- **改动要点**：`ModPermAuditEvent.toLogLine()` 尾部追加 ` trace=<id>`；`OgLDomainBus.emit` 增重载 `emit(type, payload, {String? traceId})`（缺省取 `OgLTrace.current`）；`KernelDiagnostics.log` 的 `code` 必须出现在 `docs/EVENT_CODES.md`。
- **落地文件**：`lib/mod/mod_permission.dart`、`lib/kernel/contract/event_bus.dart`、`lib/kernel/log/og_l_log_file.dart`。
- **验收**：`flutter test test/kernel/contract_error_event_test.dart test/mod/mod_error_test.dart` 全绿；`python3 tool/log_fidelity_audit.py --fatal` rc=0。

### 5.9 测试矩阵 fixture（`test/support/`）

- **为什么**：P2-05 / P5-01 需要「不联网、不读真机」的替身，且要被多个测试目录共用（现在 `test/kernel/fixtures` 只服务 kernel）。
- **内容**：`test/support/fake_ports.dart`（`FakeRepoPort/FakeIssuePort/FakePullPort`+记录调用次数）、`test/support/fake_mod_package.dart`（生成一份合法 `.oglmod` 字节数组与 3 份畸形样本）、`test/support/fake_platform.dart`（`PlatformCapabilityRegistry` 的可控探针）、`test/support/fixtures_test.dart`（自检：fixture 本身可用）。
- **落地文件**：`test/support/*`（新增 4 个）。
- **验收**：`flutter test test/support` 全绿；`rg -l "test/support" test | wc -l` ≥3（至少被 domain / mod / kernel 三处复用）。

---

## 6. 协作机制（1 主代理 + 3–5 子代理并行，用户不介入细节）

### 6.1 任务拆分粒度

- 单个任务 **≤2 小时**（§4 里最长 2.5h 的 P2-03 / P2-04 / P5-01 / P5-03 建议再拆成两个 commit，但不换任务号）。
- 单个任务 **≤3 个文件改动** 或 **≤1 个文件 + 1 个新文件**；跨 6 个文件以上的任务（P3-06）必须拆成「每页一个 commit」。
- 一个子代理一轮只领 **同组内 2–3 个任务**（组内文件互斥，见 §4 的 `G1…G4` 标注）；领任务前必须先 `rg` 一次自己将改的文件，确认没被别的组占用。

### 6.2 文件所有权表（互斥规则，冲突靠这张表判）

| 区域 | 所有者 | 其他代理可否改 | 互斥粒度 |
|---|---|---|---|
| `lib/kernel/**` | 主代理 | ❌ 需主代理批准 | 文件 |
| `lib/domain/contract/**`、`lib/contract/**` | 子代理 A（契约组） | ❌ | 文件 |
| `lib/domain/gh/**`、`lib/domain/ix/**` | 子代理 B（领域组） | ❌ | 文件 |
| `lib/surface/pages/repo/**` + `repo_page.dart` | 子代理 C（repo 组） | ❌ | 文件 |
| `lib/surface/pages/**`（repo 之外） | 子代理 D（页面组） | ❌ | 文件 |
| `lib/mod/**`、`lib/platform/**` | 子代理 E（扩展组） | ❌ | 文件 |
| `lib/surface/surface_bridge.dart`、`types.dart` | **主代理独占** | ❌ | 文件（改它必须主代理做，因为跨层） |
| `tool/*.py`、`tool/gate_manifest.json` | 任务点名的那个子代理 | 其他代理 ❌ | 文件（两个代理同时改 manifest 是最大冲突源，遇此由主代理合并） |
| `docs/**`、`CHANGELOG.md`、`release_notes/**`、`changed/**` | 主代理 | ❌ | 文件 |
| `test/support/**` | 先到先得（谁建谁拥有） | 只读复用 | 文件 |

**判定规则**：两个子代理的任务涉及同一文件 → 主代理把其中一个改派到下一并行组，不许「小心一点同时改」。

### 6.3 提交与推送纪律

1. **每个任务一个 commit**；message 格式 `type(scope): 中文摘要`（`feat|fix|refactor|test|docs|chore`），正文写：任务号（`P2-03`）、验收命令与实际输出的一行、回滚点。
2. **只在本地提交、不 push**；推送只在里程碑（Phase 结束 / 版本发布前）由主代理一次性推，与本仓既有「本地累积 → 门禁全绿 → 发布前一次推送」纪律一致（`ARCHITECTURE_UPGRADE_V2.md` §13）。
3. **CI 前本地门禁清单**（子代理交付前必跑，缺一项则主代理不 review）：
   ```bash
   python3 tool/gate_runner.py --fatal        # 33 支，0 fail
   python3 tool/dart_syntax_audit.py --fatal  # 无 SDK 时的语法兜底
   python3 tool/docs_audit.py --fatal         # 文档门禁（docs 改动必跑）
   python3 tool/version_sync.py               # 版本戳一致
   ```
   有 Flutter SDK 的机器再加 `flutter analyze --fatal-infos --fatal-warnings` 与 `flutter test`（本地无 SDK 时改用 `python3 tool/local_analyze.py`，并在 PR 正文写明「analyze 待 CI 验证」）。
4. **禁止**：`git push --force`、`git commit --amend` 已交付的提交、`git add -A`（只 add 自己拥有的文件）、改他人拥有的文件。

### 6.4 主代理 review 清单（逐文件看 diff，不跑命令不算 review 完）

- [ ] `git show --stat <sha>`：文件数与 §4 任务「文件」列一致；出现计划外文件 → 问清来由。
- [ ] 逐文件 `git diff <sha>^ <sha> -- <file>`：看是否引入新 `Map<String, dynamic>`、新裸 `Icons.`、新 `Duration(`、新字面色（`ui_audit` / `motion_audit` 会报，但先看）。
- [ ] 签名是否与 §5 草案一致：`rg -n "class OgLCommand|class OgLQuery|class ModSlotContribution|loadFromZip" lib/domain/contract lib/mod`。
- [ ] 错误路径：新增分支里 `DomainConflict` vs `DomainFailed` 是否区分；`userKey` 是否可命中 i18n（`rg -n "userKey" <file>`）。
- [ ] 测试：新增用例数 ≥ 任务验收列写的数；测试里没有 `skip:`、没有真实网络调用。
- [ ] 基线：`size_audit.py --report` 与 `arch_snapshot.py --check` 无指标劣化；若 commit message 出现 `baseline-bump`，必须有理由。
- [ ] 门禁：子代理贴的四条命令输出里「fail = 0」；`gate_runner --list | wc -l` = 33（Phase 0 之后）。

**review 不通过的处理**：主代理不直接改子代理的文件，而是回退该 commit（`git revert --no-commit <sha>` 后重提交一个 fix），保证「作者—审查」两方记录清晰。

### 6.5 失败与回退策略

| 情形 | 动作 | 责任人 |
|---|---|---|
| 某任务门禁红 | 不回滚，先在**同一 commit 系列**里修到绿；超过 1.5h 仍未绿 → 回滚该 commit，任务退回子代理重做并要求换实现思路 | 子代理 |
| 门禁红期间其余任务 | **不叠加新改动**：该代理停止合入，其他代理可以继续（文件互斥），但主代理不开新 Phase | 主代理 |
| 两个任务互相踩文件 | 保留先到者的 commit，后到者 `git revert` 后重新在下一并行组提交 | 主代理 |
| 契约签名要改（违反 §5 草案） | 拒绝；改为新增重载/新版本常量；走 `contract_diff_audit` 且写 `CONTRACT_CHANGELOG.md` | 主代理 |
| CI 红了但本地绿 | 先回滚导致红的 commit，再单独一轮复现（本地无 SDK 的类型错误只能靠 CI 抓，见 §8 R-01） | 主代理 |
| 用户要中断 | 每个 Phase 末都是可交付点：`gate_runner --fatal` 绿 + `git log` 可逐 commit 说明；不留在半成品状态 | 主代理 |

**回滚单位**：一个 commit = 一个任务 = 一个回滚点。任何「必须两个 commit 一起回滚」的情况（如 P2-02 + P2-04 的类型依赖）在 §4 的「回滚点」字段里已标明「成对回滚」。

---

## 7. 质量与发布门禁

### 7.1 发布前检查单（v28.1 / v29 通用，逐项打钩才算可发）

| # | 检查项 | 命令 / 位置 | 通过标准 |
|---|---|---|---|
| R-1 | 版本号三处一致 | `python3 tool/version_sync.py`；`pubspec.yaml`、`lib/main.dart` 的 `kOgLAppVersion`、`README.md`/`AGENTS.md` 前 8 行 | rc=0；版本 `X.Y.Z+XYZ000` 与 `version_name`/`version_number` 同值 |
| R-2 | CHANGELOG 有本轮条目 | `CHANGELOG.md` 顶部新增 `## vX.Y.Z` | 段落含「架构」类改动的用户可读描述（不写类名、不写路径，`voice_audit` 会拦） |
| R-3 | `changed/_content/vX.Y.Z.md` | `python3 changed/check_content.py --check` | rc=0；无 `.dart`/`lib/`/`PR`/`CI` 等词（门禁词表） |
| R-4 | release notes | `release_notes/vX.Y.Z.md`，首行含版本号 | `python3 tool/docs_audit.py --fatal`（校验文件名、标题、死链、`changed/releases.json` 覆盖） |
| R-5 | i18n 38 语种 × 31 分片 | `python3 tool/gate_i18n_shards.py --fatal`；`python3 tool/i18n_scan.py --check` | 两命令 rc=0；无新增键缺失；`i18n_dead_keys`（warn）不新增 |
| R-6 | 截图矩阵三档 | `flutter test test/screenshots/screenshot_matrix_test.dart` | rc=0；`narrow320` / `text320` 两档溢出 0 |
| R-7 | analyze / test | `flutter analyze --fatal-infos --fatal-warnings`、`flutter test` | 0 诊断；用例数 ≥ 上一版本基线（v28.0.0 = 717，v28.1 目标 ≥780） |
| R-8 | 全量门禁 | `python3 tool/gate_runner.py --fatal` | 33 支 0 fail（v28.2 之前为 30 支时按 30 支） |
| R-9 | build.yml dispatch 参数 | 手填 `version_name` / `version_number`，须与 `pubspec` `version:` 的 `+` 前后完全一致 | `build.yml` 的「Validate version against pubspec」步通过（不一致直接 exit 1） |
| R-10 | 发布产物 | `build.yml` 矩阵：arm64-v8a / armeabi-v7a / x86_64 / universal APK / AAB，5 腿 | 5 件均上传；`verify_apk_cert.py` 逐包通过；体积不超过 M-21 的阈值 |
| R-11 | 资产与守卫 | `build.yml` 内 ABI 版本号护栏（`aapt dump badging`）、网络权限护栏（UTF-16LE 扫 `INTERNET`）、`verify_boot_define.py` | 全部通过 |
| R-12 | 文档同步 | `docs/ARCHITECTURE.md`、`docs/SURFACE_LAYERING.md`、`docs/guides/GATES_REFERENCE.md`、`archive/plans/ARCHITECTURE_UPGRADE_V2.md` §17 | 与代码一致；`docs_audit --fatal` rc=0 |
| R-13 | 推送纪律 | 里程碑才 push；push 前本地 30/33 支门禁全绿并留存输出 | `git log origin/main..HEAD --oneline` 与 PR 描述里的 commit 清单一致 |

### 7.2 v28.0.0 待完成项 → v28.1 / v29 承接表

| v28 清单未勾 / 部分项 | 现状（2026-12-24） | 承接版本 | 承接任务 | 验收 |
|---|---|---|---|---|
| `workflow_dispatch_page` 表单未迁 `FormController` | 728 行，骨架已接 | v28.1 | P3-04 | 页面 ≤600 行 + `formPages` ≥6 |
| `DomainResult<T>` 仅契约与单测 | 0 个领域方法返回 | v29 | P2-02 / P2-03 / P2-06 | `domain_result_coverage.py --fatal` covered ≥40 |
| 页面级语义标签未逐一补 | `Semantics(` 34、`liveRegion` 7 | v28.1 | P3-06 | ≥90 / ≥20 |
| 截图矩阵 3.2× 溢出「已修待 CI」 | 5 类已修，测试标 `[~]` | v28.1 | R-6 | 四档 0 溢出 |
| `flutter analyze` 「最终以 HEAD CI 为准」 | 本地历史 0 诊断 | v28.1 | R-7 / R-8 | CI 绿 |
| 待推送后 CI 绿 → dispatch 发布 | 本地领先 `origin/main`；`f9f467f8` 已收口未提交改动 | v28.1 | P0-00 / P5-06 | 推送后 CI 绿 + 5 腿产物 |
| `repo_page` 与 `repo/` 切片（清单标 ≤1500） | 1,159 + 4 切片 | v28.1 | P3-01 / P3-02 | ≤800 且 `repo_settings_tab` ≤600 |
| Mod 生态（G0–G6 只做了「宿主 + 网关 + 清单」） | 无 loader / slot / Isolate | v29 | P5-01~P5-04 | ≥4 文件 ≥40 例；`mod.json` 示例可 check |
| 平台能力注册表只有静态可用性 | 84 行 | v28.1 | P4-04 | 握手 ≥6 例 |
| 事件码表缺失（`docs/EVENT_CODES.md`） | 无此文件 | v28.1（P0） | P0-03 | `event_code_audit --fatal` rc=0 |
| 门禁 30 支 vs 六类规则引擎（Q1 属 v30） | 30 支，`gate_manifest.json` 已分类 | v29 末 | P5-05 | 33 支 + 元门禁 24 |

---

## 8. 风险登记

| # | 风险 | 触发条件 | 影响 | 缓解 | 责任人 |
|---|---|---|---|---|---|
| R-01 | **无本地 Flutter SDK，类型错误盲写** | 子代理改了签名但 `flutter analyze` 跑不了（本环境只有 `tool/local_analyze.py`、`tool/dart_syntax_audit.py` 兜底） | 一轮 CI 红，回退成本 1–2 轮 | ① 任何改签名的任务**必须在 commit message 写「analyze 待 CI」**；② 签名改动集中在契约文件，实现处先留旧签名重载；③ 一轮只推 1–2 个 Phase 的量，CI 红立即停手；④ 主代理 review 时逐个 grep 调用点 | 子代理（写）/ 主代理（把关） |
| R-02 | PRoot 沙箱进程数 / 内存限制 | `gate_runner.py` 默认 30 支串行，`flutter test` 并行拉满 | 本地门禁被 OOM kill 或超时 | ① 用 `python3 tool/gate_runner.py --only <id>` 单支跑；② 大改动的 `flutter test` 用 `-j 2`；③ 门禁超时参数默认 300s，本地降到 120s 先探 | 主代理 |
| R-03 | CI 时长增长 | 新增 3 支门禁 + 用例 717→780 | 单轮 CI >25 分钟，排队阻塞发布 | ① 新门禁全部是纯 Python 文本扫描（<5s）；② `ci.yml` 已有缓存步，新门禁放既有 quality job 尾部；③ 用 `tool/ci_benchmark.py` 记录基线（P0-06） | 主代理 |
| R-04 | 截图矩阵 3.2× / 320dp 溢出回归 | 改 `OgLPageScaffold` 或拆分页面后 padding 变化 | 用例红，发不出去 | ① P3-06 只迁 8 个低风险页；② 每迁 1 页跑一次截图矩阵；③ 溢出后先看 `narrow320` 档 | 子代理（页面组） |
| R-05 | Mod 安全边界被弱化 | 为让 slot 能渲染，顺手让 `lib/mod` import `flutter`/`surface` | 破坏 G3「完整调解」与分层 | ① `arch_audit` 的 mod 矩阵在 P0-04 收紧（mod→surface 禁）；② 渲染只在 `surface/view/mod/mod_ui_bridge.dart`；③ review 必查 `rg -n "BuildContext|package:flutter" lib/mod` | 主代理 |
| R-06 | 基线被悄悄上调 | 拆文件后行数反而涨，有人顺手改 `BASELINE` | 「只许降」不变量失效 | ① 基线改动必须单独 commit 且 message 含 `baseline-bump`；② `arch_snapshot.py --check` 在每个 Phase 末跑；③ P0-02 把 5 个越线值显式写死 | 主代理 |
| R-07 | 子代理互踩文件 | 两代理同时改 `surface_bridge.dart` 或 `gate_manifest.json` | 冲突、返工 | §6.2 所有权表；`surface_bridge.dart` 与 manifest 由主代理独占合并 | 主代理 |
| R-08 | i18n 38 语种被新键拖住 | 新增 `shell.modPerm.*` 之外的键（如 `mod` 分片） | `gate_i18n_shards` 红，卡一个 Phase | 复用现有 `shell` 分片（P4-03 已约束）；新分片另开专项 | 子代理 |
| R-09 | 契约变更破坏性 | 改 `ModApi` 或 `lib/contract` 已有方法签名 | Mod 生态兼容断裂 | `contract_diff_audit.py`（P1-05）+ `CONTRACT_CHANGELOG.md`（P1-04）+ 6 个月兼容窗 | 主代理 |

**升级/中止信号**：任一 Phase 出现「连续 2 轮 CI 红」或「单任务超时 >2 倍工时」，主代理停止该 Phase 并回退到上一个绿点，把问题拆成更小任务重排。

---

## 9. 附录

### 9.1 附录 A：任务总表（39 项）

| ID | 名称 | 主要文件 | 并行组 | 验收（主命令） | 工时 | 优先级 |
|---|---|---|---|---|---|---|
| P0-00 | 收口工作树 | 2 个已改文件 | 串行 | `git status --short` 空 | 0.5h | P0 |
| P0-01 | 度量快照脚本 | `tool/arch_snapshot.py`、`tool/arch_baseline_v3.json` | G1 | `arch_snapshot.py --check --json` rc=0 | 1.5h | P0 |
| P0-02 | `size_audit` 基线收敛 | `tool/size_audit.py` | G1 | `size_audit.py --report` 0 越线 | 1.5h | P0 |
| P0-03 | 事件码表 + 门禁 | `docs/EVENT_CODES.md`、`tool/event_code_audit.py` | G1 | `gate_runner --only arch.event_codes --fatal` | 2h | P0 |
| P0-04 | arch 矩阵导出 + mod 收紧 | `tool/arch_audit.py`、`tool/arch_rules.json` | G2 | `arch_audit.py --fatal` + 负例 | 1.5h | P0 |
| P0-05 | `state_audit --json` | `tool/state_audit.py` | G2 | `state_audit.py --json` 含 `formPages` | 1.5h | P0 |
| P0-06 | 基线记录与对账 | 本文件 §10、`tool/ci_benchmark.py` | G3 | `tool/gates.sh all` rc=0 | 1h | P0 |
| P1-01 | `command.dart` | `lib/domain/contract/command.dart` | G1 | `arch_audit --fatal` + 新单测 | 2h | P1 |
| P1-02 | 值对象 + `PageResult` | `lib/domain/contract/{repo_refs,page_result}.dart` | G1 | 新单测 ≥8 例 | 2h | P1 |
| P1-03 | `DomainResultX` 扩展 | `lib/kernel/contract/domain_result.dart` | G1 | `domain_result_test.dart` | 1.5h | P1 |
| P1-04 | 契约版本化 | `lib/contract/api_version.dart`、`CONTRACT_CHANGELOG.md` | G2 | `test/contract/api_version_test.dart` | 2h | P1 |
| P1-05 | `contract_diff_audit` | `tool/contract_diff_audit.py` | G2 | `--only arch.contract_diff --fatal` | 1.5h | P1 |
| P1-06 | 事件负载类型 + 2 事件 | `lib/domain/contract/domain_events.dart` | G2 | `event_code_audit --fatal` | 2h | P1 |
| P2-01 | 7 个 Port 接口 | `lib/domain/gh/ports/*.dart` | G1 | `Future<DomainResult` 计数 ≥30 | 2h | P1 |
| P2-02 | `repo_file_service` 结果化 | `lib/domain/gh/repo_file_service.dart` | G1 | `repo_file_service_test.dart` | 2h | P1 |
| P2-03 | `ix_download` 拆分 | `lib/domain/ix/ix_download.dart` + 3 新文件 | G2 | ≤600 行 + 两个 ix 测试 | 2.5h | P1 |
| P2-04 | facade/bridge 适配 | `lib/surface/surface_bridge.dart`、`facade/*` | G2 | `dart_syntax_audit --fatal` | 2.5h | P1 |
| P2-05 | 内存 Port + 页面逻辑测试 | `test/domain/ports/*` | G3 | ≥12 例 | 2h | P1 |
| P2-06 | `domain_result_coverage` 门禁 | `tool/domain_result_coverage.py` | G3 | covered ≥40 | 1.5h | P1 |
| P3-01 | `repo_page` ≤800 | `repo_page.dart`、`repo/repo_page_controller.dart` | G1 | `wc -l` ≤800 + `state_audit --fatal` | 2h | P1 |
| P3-02 | `repo_code_ops` 拆分 | `repo/code/ops/*.dart` | G1 | 3 文件 ≤450 行 | 2h | P1 |
| P3-03 | `search_page` 切片 | `pages/search/*.dart` | G2 | 壳 ≤300 行 | 2h | P2 |
| P3-04 | `workflow_dispatch` 表单化 | `workflow_dispatch_page.dart` | G2 | `formPages` ≥6 | 2h | P1 |
| P3-05 | `settings_section_page` 表单化 | `settings_section_page.dart` | G3 | `FormController` 页数 ≥6 | 1.5h | P2 |
| P3-06 | PageKit 迁移 + 语义 | 8 个 `*_page.dart` | G3 | scaffold ≥12 / async ≥8 / Semantics ≥90 | 2h | P2 |
| P3-07 | `issue_page` 切片 | `pages/issue/*.dart` | G4 | ≤800 行 + `i18n_key_audit` | 1.5h | P2 |
| P3-08 | `settings_page` 顶层拆分 | `pages/settings/sections/*.dart` | G4 | ≤2000 行 + 基线下调 | 1.5h | P2 |
| P4-01 | EventBus 订阅补齐 | `surface_bridge.dart`、`pages/settings/mod_list.dart` | G1 | 订阅 ≥8 | 1.5h | P2 |
| P4-02 | traceId 贯通 | `lib/kernel/contract/trace.dart` + 3 文件 | G1 | `test/kernel/trace_test.dart` | 1.5h | P2 |
| P4-03 | `ModPermissionDenied` 入错误模型 | `lib/mod/mod_permission.dart` | G2 | `test/mod` ≥18 例 | 1.5h | P2 |
| P4-04 | 平台能力握手/降级 | `platform_capability_registry.dart` | G2 | ≥6 例 | 2h | P2 |
| P4-05 | 能力/权限目录对齐 | `lib/contract/{capability,permissions}.dart` | G3 | 能力 ≥17、`test/contract` ≥3 文件 | 1.5h | P2 |
| P4-06 | 诊断快照导出 | `controller/diagnostics_export.dart` | G3 | `perf_audit --fatal` | 1h | P3 |
| P5-01 | `mod_loader` | `lib/mod/mod_loader.dart` | G1 | ≥10 例 | 2.5h | P2 |
| P5-02 | `mod_slot` | `lib/mod/mod_slot.dart` | G1 | ≥8 例 + 无 `BuildContext` | 2h | P2 |
| P5-03 | `mod_ui_bridge` | `lib/surface/view/mod/mod_ui_bridge.dart` | G2 | `ui_audit` + `perf_audit` | 2.5h | P3 |
| P5-04 | 示例 Mod + `oglmod check` | `examples/mods/depgraph/*`、`tool/oglmod.dart` | G2 | `oglmod check` rc=0 | 1.5h | P3 |
| P5-05 | 门禁 2.0 收口 | `tool/gate_of_gates.py`、`gate_manifest.json` | G3 | 33 支 / 元门禁 24 | 2h | P2 |
| P5-06 | v28.1 发布收口 | `pubspec.yaml`、`CHANGELOG.md`、`release_notes/v28.1.0.md` | G3 | `gate_runner --fatal` + `check_content` | 1.5h | P0 |

**优先级读法**：P0 = 不做就发不出去；P1 = v3 的骨架，缺一即整条断裂；P2 = 指标达成项；P3 = 生态与体验增强，可整体推迟到 v29。

### 9.2 附录 B：不确定 / 需用户拍板（5 条）

1. **`lib/features/` 是否仍然否决**：本方案取「不引入」，省 6 支门禁改动；若用户坚持「按域组织」，需额外 3–4 天改门禁与 i18n 映射表。
2. **`ModuleLayer` 是否新增 `mod` 档**（现在 `ModLayerModule` 借 `surface.mod`）：改了更干净，但要动 `kernel/contract/module.dart` 的枚举与 `kernel_test` 断言；不改则 ModuleBus 的层序校验一直是「名义 surface」。建议 v29 前拍板。
3. **Mod 加载方式**：本方案只做「包导入 + 描述树 slot」，不做 Dart Isolate 热载（AOT 无源码加载）。若要「真 Mod 逻辑」，需要在 v29 前做个 spike（预编译快照 / 受限解释器 / WASM），成本未知。
4. **M-21 体积/时长阈值**：arm64 APK ≤45 MB、quality job ≤25 分钟是**提议值**，本仓库目前没有记录过基线；需要用户确认能否接受「先记基线再定硬线」的做法。
5. **截图矩阵是否扩到 3.2× 以外的档（如 1.3×/1.6× 或 480dp 窄屏）**：现在是 4 档（default/dark/narrow320/text320），每加 30 页 × 1 档 = +30 张截图。默认不加。

---

## 10. 记录表（每 Phase 结束由主代理填写）

| 日期 | 阶段 | 完成任务 | `gate_runner --fatal` | 用例数 | 关键指标（M-04 / M-05 / M-06 / M-14） | CI 时长 / arm64 APK 体积 | 备注 |
|---|---|---|---:|---:|---|---|---|
| 2026-12-24 | 基线（v28.0.0） | — | 0 fail（30 支） | 717 | 0 / 4 / 5 / 30 | 待 P0-06 填 | HEAD `f9f467f8`，工作树仅本文件 |
| 2026-12-24 | Phase 0 完成（v28.1） | P0-01 arch_snapshot / P0-03 事件码表+audit / P0-04 arch_rules+mod 收紧 / P1-04 契约版本 | 0 fail（33 支） | 717 | 0 / 4 / 5 / 30→33 | CI ~8m / arm64 约 12m | 门禁 30→33；元门禁 22 支；`docs/EVENT_CODES.md` 建立 |
| 2026-12-24 | Phase 1 完成（v28.1） | P1-01 command / P1-02 值对象+PageResult / P1-03 DomainResultX / P1-06 事件负载 | 0 fail（33 支） | +26 例 | 0 / 4 / 5 / 33 | 同上 | `lib/domain/contract/*` + `trace.dart` |
| 2026-12-24 | Phase 2 部分（v28.3） | P2-01 RepoPorts / P2-06 domain_result_coverage；Mod 包安装 + slot + ModuleLayer.mod | 0 fail（34 支） | +6 例（ports） | 6 处 Future<DomainResult> / 4 活订阅 / 5 表单页 / 34 | CI ~8m | `DomainResult` 领域覆盖 0→6；mod.host 独立层级；`examples/mods/hello` |
| 待填 | Phase 3 结束 | | | | | | |
| 待填 | Phase 4 结束 | | | | | | |
| 待填 | Phase 5 结束（v28.1） | | | | | | |

**变更记录**：2026-12-24 首版（对应 v28.0.0）；Phase 结束时只允许在 §10 追加行与在 §3 更新实测值，§2（目标架构）与 §4（任务切分）的改动必须走 `baseline-bump` 式的单独提交并在此注明理由。
