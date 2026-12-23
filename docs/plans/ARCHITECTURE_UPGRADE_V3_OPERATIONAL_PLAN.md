# OhGithubLost 架构升级 v3 操作方案

> **更新时间 / Last Updated**：2026-12-24　**对应版本 / Version**：v28.0.0（`pubspec.yaml` `28.0.0+280000`）
> **性质**：操作方案（可执行、可验收、可分工），不是规范基线。规范仍以 `docs/ARCHITECTURE.md`、`docs/SURFACE_LAYERING.md`、`docs/QUALITY_STANDARD.md` 为准。
> **上位文档**：[ARCHITECTURE_UPGRADE_V2.md](ARCHITECTURE_UPGRADE_V2.md)（总纲 §16 清单 / §17 进度）、[ARCHITECTURE_REORG_PLAN.md](ARCHITECTURE_REORG_PLAN.md)（结构重整 / §6 Mod 生态）
> **配套文档**：[PERMISSION_GATEWAY_SPEC.md](PERMISSION_GATEWAY_SPEC.md)（权限网关不变量）、[LAYER_COLLABORATION_SPEC.md](LAYER_COLLABORATION_SPEC.md)（层级协作协议）、[ARCHITECTURE_TREE.md](ARCHITECTURE_TREE.md)（现状地图）、[V28_REFACTOR_CHECKLIST.md](V28_REFACTOR_CHECKLIST.md)（冲刺清单）、[GATES_REFERENCE.md](../guides/GATES_REFERENCE.md)（30 支门禁口径）
> **核验口径**：文中所有数字于 2026-12-24 在本仓库实测（`rg --files` + `wc -l` + `tool/gate_manifest.json` 解析）。本地 `git log -1` = `27b47c6f`，`origin/main` = `3d5a9680`（本地领先），工作树另有 2 个未提交改动（`lib/surface/pages/code_editor_page.dart`、`lib/surface/pages/repo/code/repo_code_ops.dart`）——Phase 0 第一个动作是先把它们收进提交。任务书提及的 `5e569bec` 在本地对象库中不存在（`git cat-file -t` 报 not a valid object），全部结论以本地实测为准。
> **本文回答**：v2 总纲的十一条主线里，**哪些已落地、哪些没落地、没落地的怎么在 v28.1–v29 里按任务切开、谁能并行、每条用什么命令验收、失败怎么回滚**。

---

## 0. 阅读与执行约定

- 任务编号 `P<阶段>-<序号>`，与 §9 附录 A 的任务总表一一对应；每个任务 ≤2 小时，可独立提交、独立回滚。
- 「验收命令」均为仓库现成入口：`tool/gates.sh all`、`tool/gate_runner.py --only <id>`、`flutter analyze --fatal-infos --fatal-warnings`、`flutter test`。门禁清单唯一事实来源是 `tool/gate_manifest.json`。
- 门禁口径（`docs/guides/GATES_REFERENCE.md`）：fatal 级失败即阻断；warn 级只打 `WARN` 行、rc=0。本方案要求 **30 支 → 33 支，fatal 失败 0、warn 命中 0**（warn 0 命中见 §3）。
- 任何一条「加强 / 优化 / 提升」都必须跟一个可运行的命令或一个可数的阈值；写不出来就不写。

---

## 1. 现状量化盘点（2026-12-24 实测）

### 1.1 分形体量

| 层 | 文件（`.dart`） | 行数 | 最大子目录 | 与 [ARCHITECTURE_TREE.md](ARCHITECTURE_TREE.md)（v27.2 快照）相比 |
|---|---:|---:|---|---|
| `lib/kernel` | 28 | 5,701 | `kernel/contract` 10 文件 / 2,133 行 | +3 文件 / +497 行（新增 `error_model` / `event_bus` / `domain_result`） |
| `lib/base` | 33 | 7,971 | `base/net` 15 / 4,192；`base/disk` 14 / 3,569；`base/log` 2 / 95 | 持平 |
| `lib/domain` | 51 | 15,906 | `domain/gh` 32 / 9,440；`domain/ix` 15 / 4,672；`domain/sys` 3 / 1,123 | +1 文件 / +135 行（`subscribersCount` 等） |
| `lib/surface` | 131 | 50,450 | `pages` 49 / 29,909；`view` 35 / 9,657；`controller` 35 / 6,346；`core` 6 / 2,034；`facade` 3 / 387 | +18 文件 / +2,650 行（`repo/` 切片 + `page_kit` + `forms/`） |
| `lib/platform` | 8 | 672 | 窗口 4 实现 + `audio_capability` + `platform_capability_registry` | +1 文件 / +84 行 |
| `lib/mod`（L2.5） | 4 | 965 | `mod_permission.dart` 499；`mod_host.dart` 208；`mod_manifest.dart` 176；`mod_module.dart` 82 | v28 新增 |
| `lib/contract`（L0.5） | 2（+README） | 140 | `capability.dart` 121；`contract_api.dart` 19 | v28 新增 |
| `lib/main.dart` | 1 | 719 | 装配根 | 持平 |
| **合计** | **262** | **82,524** | — | 230 文件 / 77,900 行 |

关键比值：`surface/pages` 占全仓行数 **36.2%**；`domain/gh` 占 domain 的 **59.3%**；L2.5+L0.5 新层合计 `0.965 + 0.14 = 1.1%`，即「契约与扩展面」目前体量极小、尚未承重。

### 1.2 最大文件 Top 15（`rg --files lib -g '*.dart' | xargs wc -l | sort -rn`）

| # | 文件 | 行 | 层 | `size_audit` 基线（上限 / 目标） |
|---:|---|---:|---|---|
| 1 | `lib/surface/pages/settings_page.dart` | 2,968 | surface | 2963 / 500（已触线，+5 容差内） |
| 2 | `lib/surface/pages/search_page.dart` | 1,987 | surface | 1987 / 600 |
| 3 | `lib/domain/gh/repo_file_service.dart` | 1,892 | domain | 1892 / 600 |
| 4 | `lib/domain/ix/ix_download.dart` | 1,678 | domain | 1677 / 600（+1，已越上限 1 行） |
| 5 | `lib/surface/pages/issue_page.dart` | 1,383 | surface | 1383 / 600 |
| 6 | `lib/base/net/net_dns.dart` | 1,285 | base | 1284 / 600（+1，已越上限 1 行） |
| 7 | `lib/surface/settings.dart` | 1,254 | surface | 1250 / 60 |
| 8 | `lib/base/disk/disk_cache.dart` | 1,161 | base | 1157 / 600 |
| 9 | `lib/surface/pages/repo_page.dart` | 1,159 | surface | 5905 / **400**（目标与现状差 759 行） |
| 10 | `lib/domain/gh/gh_client.dart` | 1,145 | domain | 未登记（>800 ⇒ warn） |
| 11 | `lib/surface/pages/repo/repo_settings_tab.dart` | 1,115 | surface | 未登记（>800 ⇒ warn） |
| 12 | `lib/domain/gh/gh_models.dart` | 1,042 | domain | 1042 / 600 |
| 13 | `lib/domain/gh/gh_api.dart` | 1,025 | domain | 1021 / 400（+4） |
| 14 | `lib/surface/pages/about_page.dart` | 1,009 | surface | 未登记 |
| 15 | `lib/surface/pages/repo/code/repo_code_tab.dart` | 993 | surface | 未登记 |

> 读数结论一：**基线文件里有 4 个已经越上限**（`ix_download` +1、`net_dns` +1、`settings.dart` +4、`gh_api` +4）。`size_audit` 的 `BASELINE` 容差是 +5 行，所以现在还能过；Phase 0 必须要么降行数、要么按规则把上限往下调，否则「基线只许降」这条不变量事实上已经破了。
> 读数结论二：`repo_page.dart` 的目标 400 行与现状 1,159 行差 759 行；v28 冲刺清单把验收线写成了「≤1500」，与 `size_audit` 的 target 400 不一致——v3 统一取 **800 行**（见 §3 M-01），并同步改 `size_audit.py` 的 `BASELINE['lib/surface/pages/repo_page.dart']` 目标值。

### 1.3 门禁 30 支现状（`tool/gate_manifest.json` 解析）

| 维度 | 数量 | 明细 |
|---|---:|---|
| 门禁总数 | 30 | `arch` 5、`style` 5、`content` 11、`build` 6、`size` 2、`state` 1 |
| 级别 | fatal 27 / warn 3 | warn = `size.audit`（提醒项）、`size.warn`（`warn_audit.py`）、`state.pages`（`state_audit.py`） |
| 元门禁 | 21 支 | `tool/gate_of_gates.py` 在临时空 CWD 下跑 21 支 + 反向注入 |
| CI 接入 | 部分 | `ci.yml` 走 30 步严格模式；v28 新增门禁里 `arch_audit`、`gate_i18n_shards` 已进 CI，其余靠 `gate_runner.py` 本地跑 |
| 文档门禁 | 1 | `content.docs`（`docs_audit.py`，R1 考古层是 NOTE，R2/R3 是 fatal） |

v3 要加的 3 支（见 §5 / §4 Phase 0/1）：`arch.event_codes`（`event_code_audit.py`）、`arch.domain_result`（`domain_result_coverage.py`）、`arch.contract_diff`（`contract_diff_audit.py`）→ 总数 **33 支**，`gate_of_gates.py` 覆盖数 **21 → 24**。

### 1.4 测试体量（`test/`）

| 目录 | 文件 | 用例数（`test(` + `testWidgets(`） | 行数 |
|---|---:|---:|---:|
| `test/base` | 16 | 176 | — |
| `test/domain` | 19 | 251 | — |
| `test/kernel` | 10 | 70 | — |
| `test/mod` | 1 | 14 | — |
| `test/surface` | 30 | 204 | — |
| `test/screenshots` | 1 | 2 | — |
| **合计** | **77** | **717**（`test(` 686 + `testWidgets(` 31） | **15,283** |

覆盖真空（可直接指认）：`lib/mod` 4 个文件只有 1 个测试文件（`test/mod/mod_host_test.dart`，14 例，覆盖 `mod_host` / `mod_permission`，`mod_manifest` 的 `tryParse` 只在 `mod_host_test` 里被间接调用）；`lib/contract` 0 个测试；`PlatformCapabilityRegistry` 0 个测试（`test/kernel/contract_error_event_test.dart` 覆盖的是 error/event/result，不含平台登记表）。截图矩阵 1 支测试 × 30 页 × 4 档（`default` / `dark` / `narrow320` / `text320`）。

### 1.5 新契约的落地率（`rg` 实测，这是 v3 的主战场）

| 契约 | 定义处 | 真实引用点 | 落地率读数 |
|---|---|---|---|
| `DomainResult<T>`（`domain_result.dart`） | 32 处自引用 | `controller/action_runner.dart` 3 处、`error_model.dart` 1 处 | **领域服务 0 个方法返回 `DomainResult`** ⇒ 契约空转；v28 清单里这一项未勾 |
| `FormController<T>` | `controller/form_controller.dart` 262 行 | `new_issue_page` / `new_gist_page` / `new_repo_page` / `new_release_page` / `workflow_dispatch_page` 5 个页面 | `workflow_dispatch_page` 只接页面骨架，YAML 动态参数表单仍是原 `setState` 逻辑 |
| `ActionRunner` | `controller/action_runner.dart` | 1 个文件引用 | 页面级写操作（合并 PR、删分支、改 topics）绝大多数未包 |
| `SelectionController` | `controller/selection_controller.dart` | 1 个文件引用 | 批量选择未接线 |
| `EventBus` | `kernel/contract/event_bus.dart` | 订阅 4 处（全部在 `surface_bridge.dart`：`account.switched` / `settings.changed` / `download.stateChanged` / `net.health.changed`）；发射 6 处（`gh_auth`、`gh_api`、`settings.dart`、`ix_download`、`net_bridge`、`mod_host`） | 订阅者 4 个，`mod.stateChanged` 只有发射没有订阅 |
| `OgLError` | `kernel/contract/error_model.dart` | `error_presenter` 优先 `userKey` | 6 个旧异常已实现；`lib/mod` 的 `ModPermissionDenied` 仍只 `implements Exception`，未进 `OgLError` 体系 |
| `PlatformCapabilityRegistry` | `platform/platform_capability_registry.dart` 84 行 | `ModPermGateway.platformAvailable` 1 处 | 只有 `registerDefaults()` 的静态可用性，**没有握手/探测/降级**；App 侧 6 个能力（剪贴板/通知/窗口/音频/存储/分享）未迁 |
| `lib/mod` 宿主 | `mod_host` / `mod_permission` / `mod_manifest` / `mod_module` | `main.dart` 装配 `ModLayerModule`（id `surface.mod`，借 `ModuleLayer.surface`） | **无 `mod_loader`、无 `mod_slot`、无 Isolate、无 UI slot**；`ModCapability` 目录 8 条 vs 规范 17 条 |
| `OgLPageScaffold` / `OgLAsyncSection` | `view/page_kit.dart` 326 行 | `OgLPageScaffold` 5 个页面；`OgLAsyncSection` **0 个页面** | PageKit 组件建好但未被使用 |
| 语义 / 无障碍 | — | `Semantics(` 34 处、`liveRegion` 7 处；`pages` 目录 `setState(` 230 处、`Map<String, dynamic>` 225 处 | 页面级语义标签、表单错误播报基本空白 |

### 1.6 已知技术债（每条都带证据与判据）

| # | 债务 | 证据 | v3 判据 |
|---|---|---|---|
| D-01 | `DomainResult` 未接入 | 领域层 0 个方法返回它 | ≥40 个领域公开方法返回 `DomainResult<T>`（`domain_result_coverage.py`） |
| D-02 | 表单页未统一 | `workflow_dispatch_page` 728 行仍是原状态机；仅 5 页用 `FormController` | 6 页全覆盖 + 新增 1 页（`settings_section` 编辑） |
| D-03 | Mod 无包导入 / 无 UI slot | `lib/mod` 4 文件里没有 loader / slot | `mod_loader.dart` + `mod_slot.dart` 落地，单测 ≥12 例 |
| D-04 | EventBus 订阅过少 | 4 个订阅点、1 个事件（`mod.stateChanged`）无订阅 | 订阅者 ≥8、事件类型 ≥8 |
| D-05 | 页面级无障碍缺失 | `Semantics(` 34 处 / 49 个页面文件 | ≥20 个页面文件带显式语义标签；`liveRegion` ≥20 处 |
| D-06 | 大文件基线越线 | 4 个基线文件超上限（§1.2） | 0 个超上限；>800 行文件 ≤11（现 >800 共 11 个） |
| D-07 | PageKit 空转 | `OgLAsyncSection` 0 消费点 | ≥8 页使用，`state_audit` 能数出来 |
| D-08 | 事件码表缺文档 | `event_bus.dart` 注释引用 `docs/EVENT_CODES.md`，仓库 `docs/` 下无此文件 | 新增该文件 + `event_code_audit.py` 进 manifest |
| D-09 | `ModPermissionDenied` 未入错误模型 | `mod_permission.dart` 仅 `implements Exception` | 实现 `OgLError`，`userKey` 命中 i18n |
| D-10 | 契约层无版本 | `lib/contract` 无 `apiVersion` 常量、无 changelog | `api_version.dart` + `CONTRACT_CHANGELOG.md` + `contract_diff_audit.py` |

---

## 2. 目标架构：AS-IS → TO-BE

### 2.1 六个决策（ADR-V3-01 … ADR-V3-06，先拍板再干活）

| 编号 | 决策 | 结论 | 理由（含成本数字） | 被否决的选项 |
|---|---|---|---|---|
| ADR-V3-01 | 是否引入 `lib/features/` | **不引入**。feature 切片继续放 `lib/surface/pages/<feature>/` | `features/` 需改 `arch_audit` 顶层登记表、`layer_audit` ALLOWED_TOP_DIRS、`surface_audit` R7 文件头前缀、`state_audit` 模板、`i18n_key_audit` 路径、`perf_audit` 扫描范围共 6 支门禁；i18n 31 分片按页面名命名，重排会触发 38 语种 × 31 分片键集门禁（`gate_i18n_shards`）。收益为 0：`pages/repo/` 已经是一个 feature 目录 | 新建 `lib/features/`（代价 6 支门禁改动 + 分片映射表） |
| ADR-V3-02 | surface 如何分层 | 维持 `pages / view / controller / core / facade` 五子层，`pages/<feature>/` 内允许 `tabs/`、`sheets/`、`code/`、`widgets/` | 现状已满足 `SURFACE_LAYERING.md` R1–R9；`pages/repo/` 13 文件已验证互不 import（只依赖 `repo_shared.dart`） | 按域拆 `surface/<domain>/`（会把 `view/` 归到哪个域变成争议） |
| ADR-V3-03 | 层间契约放哪 | 新增 `lib/domain/contract/`（Command / Query / PageResult / 值对象），`lib/kernel/contract/` 只留 `OgLError` / `EventBus` / `DomainResult` / `module` 等与领域无关的契约 | `arch_audit.py` 第 415 行**已经**把 `surface → domain/contract/*` 放行，目录存在即生效，无需改矩阵；`lib/contract/` 保持「Mod 稳定 API」语义，两者不混 | 全部塞 `kernel/contract`（会让 kernel 知道 repo/issue 语义） |
| ADR-V3-04 | `lib/contract/` 如何版本化 | 增 `lib/contract/api_version.dart`（`const int kModApiVersion = 1;`、`kModApiMinAppVersion`）+ `CONTRACT_CHANGELOG.md` + `contract_diff_audit.py` | `contract` 层现有 2 文件 140 行，破坏性变更靠人眼看不出来；单测 `test/contract/api_version_test.dart` 断言常量与 changelog 最新条目一致 | 只靠 git 历史（无法被门禁检查） |
| ADR-V3-05 | L2.5 Mod 完整化到哪一步 | v29 内做到「**本地包导入 + UI slot 描述树**」，**不做 Dart Isolate 源码热载**（Dart AOT 无法运行期加载源码，见 `PERMISSION_GATEWAY_SPEC.md` R2） | 包格式 `.oglmod`（zip）+ 目录 Dev 模式 + `SlotRegistry` + `ModUiKit` 描述树；Isolate/RPC 等 WASM/预编译方案另立 ADR | 在 v29 硬上 Isolate（技术前提未验证，风险高） |
| ADR-V3-06 | 平台能力网关形态 | `PlatformCapabilityRegistry` 扩为「登记 + 握手 + 降级」三段：`register` / `probe()` / `resolve(id) → CapabilityHandle` | 现有 84 行只有 `register / registerKnown / isAvailable`；补 `probe` 与 `degradeOf`，对 `ModPermGateway.platformAvailable` 保持同一函数签名（`bool Function(String)`），零改动接入 | 另建 `PlatformGateway` 类（与权限网关双份裁决口径，违反 G3 单一裁决点） |

### 2.2 目标目录（只列变化部分）

```
lib/
  kernel/contract/        error_model · event_bus · domain_result · module（不变）
                          + trace.dart（新增：OgLTrace span）        [P4-02]
  domain/
    contract/             ← 新增（L2 契约，arch_audit 已放行 surface 读取）
      command.dart           OgLCommand / OgLQuery 基类 + 公共字段
      repo_refs.dart         RepoRef / IssueRef / FileRef 值对象
      page_result.dart       PageResult<T>{items, nextCursor, hasMore, total}
      domain_events.dart     领域事件负载类型（AccountSwitchedPayload…）
    gh/ports/             ← 新增 7 个 Port 接口                     [P2-01]
    gh/service/           ← 新增（迁入 repo_file_service 的方法）     [P2-02]
    ix/download/          ← 拆分 ix_download.dart                   [P2-03]
  contract/               ← L0.5（Mod 稳定 API）
    api_version.dart      新增                                    [P1-05]
    capability.dart       能力描述符表（8 → 17 条）                 [P4-05]
    permissions.dart      新增：权限串常量（与 capability 一一对应）
  mod/                    ← L2.5
    mod_loader.dart       新增：包/目录导入 + 校验                   [P5-01]
    mod_slot.dart         新增：SlotRegistry + 贡献点                [P5-02]
    mod_ui_bridge.dart    新增：描述树 → Widget（在 surface 侧）      [P5-03]
    mod_module.dart       id 从 `surface.mod` 改 `mod.host` 需 ModuleLayer 加 mod 档（见 P5-05，可选）
  platform/
    platform_capability_registry.dart   扩 probe/degrade           [P4-04]
```

`lib/mod` 模块 id 现状是 `surface.mod`（`mod_module.dart` 头部注释已说明这是借位），`ModLayerModule` 的 `descriptor.layer = ModuleLayer.surface`。若 Phase 5 有时间，给 `ModuleLayer` 加 `mod` 档并把 id 改 `mod.host`；这属于「漂亮但不阻塞」，默认排在 P5 最后，可独立回滚。

### 2.3 允许依赖矩阵（from → to，精确表）

下表左列是**源层**，右边 ✅ 列是可 import 的目标层；实现依据是 `tool/arch_audit.py` 的 `MATRIX` 字典（当前值）+ 本方案的三处修改（粗体）。

| from ↓ / to → | kernel | base | platform | domain | domain/contract | contract | mod | surface | flutter | 当前 `MATRIX[from]` |
|---|:--:|:--:|:--:|:--:|:--:|:--:|:--:|:--:|:--:|---|
| kernel | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | `{kernel}` |
| base | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌（日志/纯计算除外） | `{kernel, base, platform}` |
| platform | ✅ | ❌ | ✅ | ❌ | ❌ | ✅ | ❌ | ❌ | ✅（窗口/音频库） | `{kernel, platform, contract}` |
| domain | ✅ | ✅ | ❌ | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ | `{kernel, base, domain}` |
| contract（`lib/contract`） | ✅（仅类型） | ❌ | ❌ | ❌ | ❌ | ✅ | ❌ | ❌ | ❌（**v3 新增断言**：`dart:io` 也不许） | `{kernel, contract}` |
| mod（`lib/mod`） | ✅ | ✅（经宿主） | ✅（能力句柄） | 仅 via `domain/ports` | 仅类型 | ✅ | ✅ | ❌ | ❌（ui_bridge 除外，且必须落在 surface） | `{kernel, base, domain, mod, contract, platform}` |
| surface | ✅ | ❌（除 `surface_bridge.dart`） | ✅ | ❌ 实现 / ✅ `domain/contract/*` | ✅ | ✅ | 仅 `lib/contract` + `mod/mod_slot.dart` 只读 | ✅ | ✅ | `{kernel, platform, surface}` + 白名单 `surface_bridge.dart`、`types.dart` |
| main.dart | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | `MAIN_ALLOWED` 全层 |
| **跨层白名单（`ALLOW` 集合）** | — | — | — | — | — | — | — | — | — | `surface/surface_bridge.dart`、`surface/types.dart`、`domain/domain_bridge.dart`、`base/base_bridge.dart`、`main.dart`（**v3 不新增白名单项，任何新增须走主代理评审并写进本表**） |

与 `tool/arch_audit.py` 的对应修改（逐条）：

1. `MATRIX['domain']` 不需要加 `contract`（domain 不该依赖对外契约面，它是产出的方向）；保持 `{kernel, base, domain}`。但 `domain→domain/contract` 属层内，天然放行（`src_layer == target_layer`）。
2. `MATRIX['surface']` 不需要改：第 414–415 行的特判已允许 `surface → domain/contract/`（`contract_ok` 分支）。**要改的是文档字符串**（第 78 行注释）与 `--list-rules` 输出，把「只可依赖 `domain/contract/*`」写成规则号 `R-ARCH-10`，便于子代理自己查。
3. `MATRIX['mod']` 去掉 `domain`，只保留 `domain/contract` 与 `domain/gh/ports`（写第 416 行附近的特判：`src_layer == 'mod' and (target.startswith('domain/contract/') or target.startswith('domain/gh/ports/'))`）。这符合 `LAYER_COLLABORATION_SPEC.md` §1 的「L2.5 只经 domain port/contract」，把 Mod 越层写死。
4. `contract` 层加断言：出现 `import 'dart:io'` 或 `package:flutter/` 即违规（当前 `MATRIX['contract']` 已禁其它层，但 `dart:*` 是放行的，需要单独一条）；同时 `lib/contract` 里出现 `OGL-` 错误码字面量必须能在 `docs/EVENT_CODES.md` 找到条目（复用 Phase 0 的 `event_code_audit.py`）。
5. 新增文件 `tool/arch_rules.json`（可选，P0-04）：把上表的矩阵导出成 JSON，`arch_audit.py --list-rules --json` 读它；这样文档与代码只有一份事实来源，改矩阵必须改 JSON。

### 2.4 不变量（v3 期间任何 PR 不得破）

1. 启动链：六阶段顺序、验签、`verify_boot_define.py`、失败页兜底；
2. 分层方向：`arch.layering --fatal` 0 违规，`ALLOW` 白名单不新增项；
3. Token 不出宿主：`lib/contract` / `lib/mod` 不出现 `token` 字段；
4. i18n 38 语种 × 31 分片键集一致（`content.i18n_shards --fatal`）；
5. 默认拒绝：`ModPermGateway.check` 对未登记/未声明/未授予/平台不可用四类输入均返回 deny（`test/mod/mod_host_test.dart` 现有断言）；
6. 门禁基线只降不升；升基线必须单独提交并在 commit message 写 `baseline-bump` 与理由。
