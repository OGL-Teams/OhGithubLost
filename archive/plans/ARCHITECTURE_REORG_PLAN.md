# 架构重整计划（二次扩展 / 细分 / Mod 生态）

> **更新时间 / Last Updated**：2026-12-22　**对应版本 / Version**：v27.2.0（架构计划，随 72 子代理审查 `audit12` 之后提出）
> **性质**：规划文档（非规范基线）。落地前各阶段需另开 PR 并同步 `ARCHITECTURE.md` / `ARCHITECTURE_COM.md` / `SURFACE_LAYERING.md` / `GATES_REFERENCE.md`。
> **上位文档**：`archive/plans/ARCHITECTURE_UPGRADE_V2.md`（全局架构升级总纲：十一条主线、v28→v30 路线）。
> **配套文档**：`archive/plans/ARCHITECTURE_TREE.md`（完整树形架构分析：文件树 / 层间依赖 / 调用链 / 门禁映射）、`docs/plans/PERMISSION_GATEWAY_SPEC.md`（§6.2/§6.7 的执行细则：威胁模型、`(capability, scope, risk)` 权限模型、fail-closed 决策流水线、`PermToken`、审计与对抗测试、G0–G6 落地顺序）。

## 0. 结论先行

- 当前四层（kernel / base / domain / surface）+ platform 门面层**方向正确、门禁可守**，问题不在分层错，而在**层内粒度粗、页面上帝文件、能力面只读不写、跨层靠桥直连**。
- 二次扩展不需要推倒重来，而是三道手术：
  1. **横切**：把 surface 的 4.8 万行按「feature 切片 + 共享组件层」重排，`pages/` 只留入口；
  2. **纵切**：把 domain 的 3 个巨型桥（`domain_bridge` 653、`gh_api` 1000+、`repo_file_service` 1900、`ix_download` 1670）拆到「域服务 + 命令对象 + 结果类型」；
  3. **开生态**：新增 `mod/` 层与 Mod 宿主，对外暴露**只增不改**的契约面（`lib/contract/`），把「内部实现」和「给 Mod 的 API」彻底分开。
- Mod 生态单独成板块（§6），是本计划的**核心增量**；其余重构都服务于「让 Mod 有稳定、安全、可长期兼容的接入面」。

---

## 1. 现状体检（2026-12-22 实测）

| 层 | 文件 | 行数 | 说明 |
|---|---:|---:|---|
| `lib/kernel` | 25 | 5,204 | 启动链、契约（contract）、日志、DI、模块总线 |
| `lib/base` | 33 | 7,962 | net / disk / log / bootstrap |
| `lib/domain` | 51 | 15,771 | gh / ix / sys + DomainBridge / repo_file_service / ix_download |
| `lib/surface` | 113 | 47,798 | controller / core / facade / view / pages / types / settings |
| `lib/platform` | 7 | 588 | 窗口 / 音频能力门面 |
| `lib/main.dart` | 1 | 715 | 装配根 |

### 1.1 五大痛点（均为审计实测，非推测）

1. **上帝文件**
   - `repo_page.dart` 5,900+ 行（`_RepoPageState` + 12 个 Tab State + 4 个弹层 State 同文件）、`settings_page.dart` 2,960 行（`_SettingsPageState` 公开方法 200+）、`search_page.dart` 1,990 行、`issue_page.dart` 1,370 行。
   - 门禁的处理方式是「基线只许降」，实际上基线在**反复上调**（本轮 audit12 就上调了 7 次），门禁已经变成记账而不是约束。
2. **domain 内部仍然是两头巨兽**：`repo_file_service.dart` 1,900 行、`ix_download.dart` 1,670 行，混合了「编排 / 并发 / 重试 / 结果模型 / 文案」五种职责，`IxDownloadManager` 公有方法 113 个。
3. **跨层契约只覆盖「读」**：`SurfaceBridge` 52 个公开方法里有大量透传；页面要写数据时只能 `surface.domain.api.xxx` / `surface.repoFiles.xxx` 直连（getter 绕过门面审计），**审计承认 `facade_audit` 扫不到 getter**。
4. **能力「有 API 无入口」**：审计 6D 统计 gh 域 75 个端点，UI 接 46、未接 31；PR 写操作 15 个全未接、Checks/里程碑/时间线/订阅/分支保护均只存在于 domain。
5. **门禁与实现互相掩护**：`ui_audit` 整文件 ALLOW 覆盖 26.7% 行数；`motion_audit` 关键词豁免过宽；`contrast_audit` 只审暗色。这些不是 bug，而是「架构没留出可被机器验证的边界」。

### 1.2 现有约束（重整必须保住）

- 分层依赖方向：`surface → domain → base → kernel`，`platform` 仅依赖 kernel；`facade/` 不 import base/domain（靠装配根闭包注入）。
- 启动确定性：kernel.boot 六阶段、信任根 Ed25519 验签、`boot_manifest` + `verify_boot_define.py`。
- 三座层桥（base/domain/surface）symbol：`BaseBridge` / `DomainBridge` / `SurfaceBridge`，`kernel.contract/module_bus` 提供能力校验。
- 30 个自动化门禁（`tool/*_audit.py` + `gate_of_gates` 13 支元验证 + `ci.yml` 严格模式）。

---

## 2. 重整目标（二次扩展的三条主线）

| 主线 | 目标 | 可验证指标 |
|---|---|---|
| **横切：feature 切片** | `lib/surface/pages/<feature>/` 自成一包（page + widgets + controllers + i18n 分片名） | `repo_page.dart ≤ 400` 行（纯壳）；每个 feature 目录 ≤ 3000 行 |
| **纵切：域服务化** | domain 每个域拆「服务接口 / 实现 / 命令 / 结果」；页面永远面对 facade | 单文件 ≤ 800（硬阈值 1200）；单类公有方法 ≤ 60 |
| **开生态：Mod 宿主** | `lib/mod/` 宿主 + `lib/contract/` 稳定 API；内部可任意重构 | Mod API 面只增不改；无 Mod 时零行为差异 |

### 2.1 目标目录骨架

```
lib/
  kernel/            L0 不变（boot / contract / log / di / lifecycle / module_bus）
  base/              L1 不变（net / disk / log）— 但 net 拆 dns/、tls/、retry/
  domain/            L2 按域切片，每个域统一四件套：
    gh/
      api/           gh_api.dart 只留门面；part 拆到 api/<域>.dart
      service/       repo_files/（原 repo_file_service 拆成 6 个 service）
      auth/          oauth/ state/ models/
      cache/         read_cache/ repo_cache/
    ix/              下载：manager/ planner/ verifier/ session/
    sys/             access/ info/
    contract/        ← 新增：DomainCommand / DomainResult / DomainEvent（无实现、零依赖）
  mod/               ← 新增 L2.5：Mod 宿主
    host/            加载器 / 权限检查 / Isolate RPC / 事件 / 配额
    ui_kit/          ModUiKit 组件库 + ModTheme 映射（宿主主题 token）
    dev/             Dev 模式热载 / 错误覆盖层 / 脚手架支撑
  contract/          ← 新增：Mod 稳定 API（models / capabilities / events / manifest）
                        按权限层级分组（M0–M4），只增不改；见 §6
  surface/
    core/            i18n / theme tokens / gamma
    controller/      通用控制器（Paged/Async/Notice/Haptics…）
    facade/          页面唯一入口（每 domain 一组，read+write 齐全）
    view/            纯组件库（无业务）
    pages/<feature>/ 每页一目录：x_page.dart + x_xxx.dart + README.md
    pages/_shared/   跨页复用的业务组件
  platform/          L1 平台能力门面（窗口 / 音频 / 剪贴板 / 系统设置）
```

### 2.2 关键设计决策

1. **特征目录 = 一个心智单元**。`pages/repo/` 下放 `repo_page.dart`、`tabs/{code,issues,pulls,...}`、`sheets/{branch,stargazers}`、`widgets/`。原 `repo_page.dart` 被切成 15+ 文件，每文件 300–600 行。
2. **domain 的「命令对象」**：写操作统一 `DomainCommand`（请求）+ `DomainResult`（成功/冲突/失败原因枚举），页面层不再解析 `Map<String,dynamic>`；`GhWriteResult` 已经是雏形，扩展到 PR/Issue/Release/Milestone/Checks。
3. **facade 双向化**：`surface/facade/` 新增 `GhWriteFacade` / `ModHostFacade`；`facade_audit` 增加 getter 规则 + 禁止页面 import `domain/**` 细则（提为 R8 变体）。
4. **事件总线**：引入 `DomainEvent`（账号切换 / 缓存失效 / 下载完成 / 权限变化），替代页面之间的手工回调；`NoticeCenter` 是它的只读投影。
5. **门禁升级**：基线「只许降」改为「冻结 + 新增文件不得命中」；`ui_audit` ALLOW 改为 (文件, 规则) 二元豁免；`contrast_audit` 明暗双档。

---

## 3. 分阶段路线（每阶段独立可交付）

| 阶段 | 内容 | 验收 |
|---|---|---|
| **P0 冻结与测量**（1 周） | 生成「文件 → 行数 → 类 → 方法数」快照；基线冻结（不许上调）；`ui_audit` ALLOW 二元化；`contrast_audit` 双档；`facade_audit` 加 getter 规则 | 门禁全绿且无新豁免 |
| **P1 共享层抽离**（2 周） | 抽出跨页复用：`ChoiceRow`、`ErrorCard`、`BranchChip`、`StatTile`、`EmptyPane`、`PaginationFooter`；各页去重 | `_shared/` 组件有单测与截图；重复行数 -8% |
| **P2 repo 特化**（2 周） | `repo_page` 拆 feature（tabs / sheets / header / meta），先做 repo 页作为**样板** | `repo_page.dart ≤ 600`；`pages/repo/` ≤ 25 文件 |
| **P3 domain 纵切**（2 周） | `repo_file_service` / `ix_download` 拆分；命令对象；facade 双向 | 单文件 ≤ 800；`DomainCommand` 覆盖率 100% 写操作 |
| **P4 其余页面**（3 周） | settings / search / issue / profile / notifications 按 repo 样板迁移 | 全部 `*_page.dart ≤ 800` |
| **P5 Mod 宿主**（3 周） | 见 §6：`lib/mod/` + `lib/contract/` + 沙箱实验（先只读 Mod） | 只读 Mod 能列仓库/读 README；卸载零残留 |

> 总计约 13 周，每阶段独立 PR；P0–P4 不改变对外行为，仅结构；P5 新增能力。

---

## 4. 细分后的契约面（对外/对内分两层）

```
lib/contract/            ← 【Mod 稳定 API】只增不改
  index.dart             导出一切
  models/                纯数据（RepoRef, IssueRef, FileRef, UserRef…）
  capabilities/          能力接口（ModRepoApi, ModIssueApi, ModNetApi, ModStorageApi, ModUiApi）
  events/                ModEvent 枚举
  manifest/              ModManifest 版本与字段
lib/domain/contract/     ← 【层间契约】内部稳定（当前在 kernel/contract/ 下，逐步迁）
lib/domain/              ← 【内部实现】可自由重构
```

- `contract/` 不 import 任何 `domain/` / `surface/` / `base/`（只 import `dart:*` 与 `kernel/contract` 的错误码/类型）。
- 所有 Mod 可见的模型都是 **不可变值对象 + JSON 编码**，无 Flutter 依赖（UI Mod 除外）。

---

## 5. 风险与对策

| 风险 | 对策 |
|---|---|
| 拆分期间行为回归 | 每阶段先补「当前行为的 characterization test」再拆；`flutter test` 全绿才合并 |
| 拆分导致 import 爆炸 | 每个 feature 目录自带 `README.md` 与 `part` 边界；禁止跨 feature 直接 import |
| 门禁跟着「漂」 | P0 冻结基线；审计脚本改动视为代码改动，需 PR 审阅 |
| i18n 分片跟着页面名走 | 保留现有 31 个分片命名不动；feature 目录用 `README.md` 映射分片，避免 38×31 重命名 |
| Mod API 过早冻结 | `lib/contract/` 标 **preview** 直到 v29；每版记录 `CONTRACT_CHANGELOG.md` |

---

## 6. 【单开板块】Mod 生态设计（可独立加功能、可新建页面）

> 原则：**Mod 是"一等功能单元"，不是"配置项"**。装一个 Mod，等于给应用新增一块功能；写一个 Mod，等于写一个带 host 注入的小 App。
> 同时：**能力受层级约束**——层级（§2 的 L0–L4 与 §4 契约层）决定 Mod 能拿到的权限层级，权限层级又决定它能碰哪一层架构。

### 6.1 定位与设计目标

| 目标 | 说明 |
|---|---|
| **独立加功能** | Mod 自带配置、状态、页面、后台任务、i18n；停用/卸载即完全消失，零残留 |
| **可新建页面** | 页面是一等贡献点：`page` 贡献可出现在底部导航/侧栏/设置页/仓库页 Tab/发现页分类/工具栏菜单等 slot |
| **AI 辅助可迭代** | Dev 模式：本地目录热加载 + 错误覆盖层 + 脚手架 + 单一入口文件，AI/开发者改一行保存即见效，无需重装 App |
| **权限与层级对齐** | 权限不是布尔开关，而是"层 + 资源"：UI 层（surface）／域层（domain）／底座层（base）／内核层（kernel，永不可达） |
| **失败隔离** | Mod 崩溃不影响宿主；连续失败自动停用 |
| **可持续兼容** | `lib/contract/` 只增不改；`apiVersion` 主版本 6 个月兼容窗 |

### 6.2 能力层级 × 架构层级 × 权限层级（三者对齐表）

架构分层（§2）：`surface（L3）→ domain（L2）→ base（L1）→ kernel（L0）`；`platform` 为 L1 门面。
Mod 能力层级按"它能站到哪一层"命名，**与权限层级一一对应**：

| Mod 能力等级 | 对应架构层 | 权限层级 | 可做什么 | 典型权限串 |
|---|---|---|---|---|
| **M0 声明式** | surface（只读装配） | 权限级 0：无运行时权限 | `contributions.json` 声明菜单项/过滤器/工作流模板/快捷键/设置项 | `—`（无需授权） |
| **M1 逻辑** | domain（经 contract 代理） | 权限级 1：只读域能力 | 独立运行逻辑、定时/后台任务、读仓库/issue/文件/搜索、写自己的 KV、发通知 | `repo:read` `issue:read` `search:read` `storage:kv` `notify` |
| **M2 写入** | domain（受控写） | 权限级 2：受控写 | 发评论、改标签、创建 issue（逐条显式授权） | `issue:write` `repo:write`（各需二次确认） |
| **M3 页面** | surface（受控 UI） | 权限级 3：UI 扩展 | 用 `ModUiKit` 构建**独立页面** / Tab / 设置子页；占用路由、主题 token、i18n 分片 | `ui:page` `ui:slot:repo.tab` |
| **M4 底座** | base（仅代理） | 权限级 4：底座代理 | 白名单域名 `httpGet`（无 token/cookie 透传）、本地文件**仅限 Mod 自己的目录**、剪贴板只写 | `net:proxy:api.github.com` `fs:moddir` |
| **禁止：内核** | kernel / boot / 信任链 / 凭据库 | — | 永不开放：启动链、签名、Token、SAF、系统权限、其他 Mod 数据 | — |

> **执行细则**：权限串文法、scope 覆盖真值表、R0–R3 风险矩阵、17 行权限目录、10 步 fail-closed 流水线与 `PermToken` 格式，全部以 `docs/plans/PERMISSION_GATEWAY_SPEC.md` 为准（本表是它的层级摘要）。

**规则**
1. **层级只升不越**：Mod 运行在 `lib/mod/`（L2.5 宿主层），永远拿不到 `SurfaceBridge` / `DomainBridge` 实例——只拿到 `contract` 的接口，由宿主实现并做权限检查。**越层调用在 contract 层就编译/运行期拒绝**。
2. **权限 = 层 + 资源范围**：`repo:read(owner/*)`、`repo:read(public)`、`issue:write(owner/repo)`；默认最小（读公开仓）；写与 UI 一律需要用户逐条确认。
3. **能力升级需重新授权**：manifest 里 `permissions` 增加任意一条 → 下次启用时弹「新增权限」确认表（显示新旧差异）。
4. **权限层级映射到门禁**：`mod_api_audit.py` 校验 `lib/contract/` 的方法签名里 **不得出现** `base/`、`domain/`、`surface/` 类型，且每个 `Mod*Api` 方法必须在 `permissions` 表中登记所属层级；未登记的 API 在宿主里直接 deny（fail-closed）。

### 6.3 开发语言与开发体验（AI 辅助友好）

**v1：Dart（单文件优先）+ 声明式 JSON 混合**；**v2 可选 WASM**（纯计算，不参与 UI）。

| 维度 | 设计 | 为什么对 AI 辅助友好 |
|---|---|---|
| 语言 | Dart `main.dart`（L1–L3 全部用 Dart） | 与宿主同 SDK 同类型；`dart analyze` 直接当 lint；AI 生成的代码可编译即验证 |
| 入口 | **单文件即可成 Mod**：`mod.json` + `main.dart`（≤ 500 行） | 一个文件改完即生效，小上下文、易迭代 |
| UI 写法 | **`ModUiKit` 声明式组件**（`ModColumn/ModRow/ModText/ModButton/ModList/ModCard/ModTextField/ModTabs/ModAsync`，每件只暴露 `contract/ModUiProps` 的数据属性） | 不直接 import Flutter；AI 只需记住 20 个组件与属性表（由 `tool/gen_mod_docs.py` 从源码生成一份 `MOD_UIKIT.md`） |
| 脚手架 | `dart run tool/oglmod.dart new <id> --level M3 --page` 生成 `mod.json`、`main.dart`、`i18n/`、README | 给 AI 一个可填的模板，少猜 API |
| 本地热载 | **Dev 模式**：设置→Mod→「开发者模式」→ 指向目录（`/sdcard/OGL/mods/dev/<id>/`），宿主 `FileSystemWatcher`（轮询 1s）检测变更→ **重建 Mod Isolate**（保留其 KV），UI 立即刷新 | AI 用 shell 写文件 → 保存即看到结果；出错时页面显示**错误覆盖层**（异常 + 堆栈 + 第几行） |
| 调试 | Mod 日志进 `mod` 通道（设置→Mod→日志可看、可复制）；宿主把 contract 调用错误也写这里 | AI 可通过 `android-clipboard` 或日志文件读回错误自修复 |
| 测试 | `dart test` 跑纯 contract 逻辑；宿主提供 `ModTestHost`（内存实现） | 无需真机即可跑 |
| 文档 | `tool/gen_mod_docs.py` 从 `lib/contract/` 源码生成 `docs/guides/MOD_API.md`（签名、权限、层级、示例） | 文档与代码同源不会漂 |
| 单命令验证 | `dart run tool/oglmod.dart check <dir>`：schema + analyze + 权限表比对 + API 存在性 | AI 交付前自检一步过 |

**为什么不用 JS/Lua**：多一个运行时、桥接成本高、类型弱（AI 更易写错）；WASM 无法做 UI 且增大包体，放 v2。

### 6.4 页面级贡献点：Mod 如何"新建页面"

manifest 声明页面即可，宿主负责路由、生命周期、返回键、主题与 i18n：

```json
"contributes": {
  "pages": [
    {
      "id": "depgraph",
      "title": "mod.i18n:depgraph.title",
      "icon": "assets/graph.png",
      "entry": "buildDepGraphPage",
      "slots": ["bottomNav.more", "repo.tab"],
      "scope": "repo",          // 需要上下文：repo（可拿当前仓库）| global
      "params": ["repoId"]
    }
  ]
}
```

`main.dart` 侧：

```dart
ModPage buildDepGraphPage(ModPageContext ctx) {
  final repo = ctx.args['repoId'] as String?;
  return ModPage(
    builder: (c) => ModColumn(children: [
      ModText(c.i18n('depgraph.title')),
      ModAsync<DepGraph>(
        load: () => c.api.repo.tree(repo!),
        builder: (d) => ModList(items: d.nodes, itemBuilder: ...),
      ),
    ]),
  );
}
```

- **slot 清单（v1）**：`bottomNav.more`（底栏"更多"页列表）、`repo.tab`（仓库页新 Tab）、`settings.section`（设置子页）、`discover.category`（发现页分类）、`appbar.action`（顶栏动作）、`command.palette`（命令面板）。
- **页面能力**：`ctx.args`（宿主传入的参数，如 repoId/issueNumber）、`ctx.api`（按权限裁剪的 `ModApi`）、`ctx.i18n(key)`（Mod 自带分片 + 宿主 38 语种回落）、`ctx.state`（页面状态，跨重建保留）、`ctx.theme`（`ModTheme` 令牌：seed/明暗/字体/圆角/间距，保证 Mod 页面与宿主视觉一致）。
- **限制**：Mod 页面只能从 `ModUiKit` 取组件（宿主用 `buildOgLTheme` 包一层 `Theme`），不能直接用 `Scaffold`/`Navigator`；导航通过 `ctx.push(route)` / `ctx.pop()`；返回键由宿主接管。
- **性能**：页面构建在 Mod 的 UI Isolate（v1 可同逻辑 Isolate），异步数据走 `ModAsync`（加载/空/错三态由宿主统一渲染，避免 Mod 自己再写状态机）。

### 6.5 暴露的 API 面（`lib/contract/`，按权限层级分组）

| 层 | 接口 | 权限串 | 说明 |
|---|---|---|---|
| 账号（只读） | `ModAccountApi` | — | `activeLogin()`、`isGuest()`、`avatar()`；**永不返回 token** |
| 仓库（读） | `ModRepoApi` | `repo:read` | `repo(full)`、`listStarred()`、`readme()`、`tree(ref)`、`file(ref, path)`、`searchCode()` |
| 议题/PR（读 / 写） | `ModIssueApi` | `issue:read` / `issue:write` | `issue(n)`、`comments()`、`timeline()`；`createComment()`（写权限） |
| 搜索 | `ModSearchApi` | `search:read` | `searchRepos(q, {sort})`（宿主的配额与缓存） |
| 网络 | `ModNetApi` | `net:proxy:<host>` | 仅 `httpGet(url)`，白名单域名，剥 Cookie/Authorization |
| 存储 | `ModStorageApi` | `storage:kv` | 每 Mod 独立 KV（默认 1 MB，可清零/导出） |
| 文件 | `ModFileApi` | `fs:moddir` | 只读/写 Mod 自己的目录（导入导出用） |
| 通知/提示 | `ModNotifyApi` | `notify` | `notify(title, body)`（限频 1/分钟；走通知中心） |
| 页面/UI | `ModUiApi` + `ModUiKit` | `ui:page` / `ui:slot:<id>` | 组件、主题令牌、`push/pop`、对话框（`ModDialog`） |
| 事件 | `ModEventBus` | 订阅免费 | `onRepoOpen` / `onIssueOpen` / `onDownloadDone` / `onAccountSwitch` / `onActivate` |
| 后台任务 | `ModTaskApi` | `task:background` | `scheduleEvery(interval, fn)`（最短 5 分钟，宿主调度；前台/后台策略见宿主） |
| 设置 | `ModSettingsApi` | 免费 | 读 manifest 声明的 `settings` 项；写仅自己的 |
| 日志 | `ModLogApi` | 免费 | 自动脱敏、限频 |

**稳定性**：API 只增不改；删除/改签名走 `apiVersion` 主版本 +1，旧版至少保留 6 个月；`tool/contract_diff_audit.py` 每周对比并阻断破坏性变更。

### 6.6 包格式与清单

```
my-mod.oglmod（zip）
  mod.json            ← manifest
  main.dart           ← 逻辑 + 页面入口（单文件可）
  contributions.json  ← 可选：声明式贡献点（M0）
  assets/             ← 图标等（≤ 1 MB）
  i18n/<lang>.json    ← 文案（可选；宿主 38 语种回落 en）
```

```json
{
  "id": "com.example.depgraph",
  "name": "依赖图",
  "version": "1.0.0",
  "apiVersion": 1,
  "minAppVersion": "28.0.0",
  "level": "M3",
  "permissions": ["repo:read", "storage:kv", "ui:page", "ui:slot:repo.tab"],
  "contributes": {
    "pages": [{"id": "depgraph", "title": "mod.i18n:depgraph.title", "entry": "buildDepGraphPage", "scope": "repo", "slots": ["repo.tab", "bottomNav.more"]}],
    "settings": [{"key": "depth", "type": "int", "default": 2, "min": 1, "max": 5}]
  },
  "entry": "main.dart"
}
```

### 6.7 安全与隔离模型

1. **Isolate 隔离**：M1–M3 逻辑在自己的 Isolate；宿主经 `SendPort` 暴露 `contract` 白名单方法（请求-响应 + 5s 超时 + 限频 + 参数校验）。
2. **权限确认**：首次启用弹逐条权限表（`ogLConfirm(danger: true)` 风格）；权限增加重新确认；设置页可随时撤销。
3. **越层不可达**：Mod 没有 `BuildContext`、没有 `SurfaceBridge`、没有 `dart:io`（文件仅 `ModFileApi` 自己的目录）、没有 `dart:io` 网络（`ModNetApi` 代理）；**在 contract 层就没有能拿到 token 的入口**。
4. **UI 受限**：`ModUiKit` 组件全部走宿主主题 token（`ui_audit` 规则天然覆盖不到 Mod 代码，但宿主包了一层主题，颜色/圆角/字号都来自 `ModTheme`）。
5. **配额**：KV 1 MB、assets 1 MB、通知 1/min、后台任务 ≥5 min、`ModNetApi` 20 req/min（统一在权限网关的配额表中执行，超限记 `OGL-MOD-30x`）。
6. **失败隔离**：异常 → 页面错误覆盖层（调试）/错误占位（正式）；连续 3 次崩溃自动停用并在通知中心警告。
7. **卸载即净**：删除 KV、assets、日志前缀、清理 slots 注册；无残留。

### 6.8 分发与版本

- **v1**：本地 `.oglmod` 导入（文件选择器）；**Dev 模式**目录热载（开发者模式开关，仅调试/开发版可见或显式启用）；无内置商店（无私有服务端）。
- **v2（可选）**：ed25519 签名 + 静态索引（GitHub Pages JSON）；宿主只校签名不连服务器。
- `minAppVersion` 与 `apiVersion` 双校验；不满足拒载并说明原因。
- **示例 Mod**（仓库内 `examples/mods/`，随 CI 用 `oglmod check` 校验）：
  - `filter-workflows`（M0，纯 JSON）
  - `star-tagger`（M1，后台任务 + KV）
  - `depgraph`（M3，新建仓库 Tab 页面）
  - `issue-digest`（M3，新建独立页面 + 定时摘要通知）

### 6.9 Mod 相关门禁（新增）

- `mod_api_audit.py`：`lib/contract/` 不得 import `domain/` `surface/` `base/`；每个 `Mod*Api` 方法必须在权限表登记层级与权限串。
- `contract_diff_audit.py`：`lib/contract/` 公共符号对比基线，破坏性变更须有 `CONTRACT_CHANGELOG.md` 记录。
- `mod_manifest_audit.py`：`examples/mods/**/mod.json` 必须通过 schema 与权限表校验。
- `mod_sandbox_test.dart`：断言 Mod 无法取 token、无法访问白名单外 URL、越层类型不可引用、超时/限频生效。
- `gen_mod_docs.py --check`：`docs/guides/MOD_API.md` 与 `lib/contract/` 同源（CI 比对）。

### 6.10 与架构重整的耦合关系

- Mod 的 API 面（`lib/contract/`）**就是** §2 目录骨架里"对外层"的契约面；P1–P4 的拆分越彻底，Mod 能拿到的接口越稳定（Mod 只看 contract，内部怎么重构都不影响）。
- 权限层级（§6.2 表）直接对应 §2 的层与 §4 的契约面；`mod_api_audit` 用同一张表校验两侧，保证"层级-权限-API"三者不会漂。
- **建议顺序**：P0–P2（冻结 + 共享层 + repo 样板）先做，再 P5 Mod 宿主；这样 `repo.tab` 等 slot 已有稳定挂载点，Mod 页面不用等内部重构。

## 7. 与现行文档的关系

- 本计划**不改**既有规范；落地某阶段后再同步：
  - `docs/ARCHITECTURE.md`（层职责）、`docs/SURFACE_LAYERING.md`（surface 子层）
  - `docs/guides/GATES_REFERENCE.md`（新门禁）、`docs/guides/I18N.md`（若 feature 目录影响分片名）
  - `CHANGELOG.md`（每阶段记「重构」条目，非用户可见功能）
- `archive/plans/API_EXPANSION_3STEPS.md` 仍有效（端点覆盖），本计划是其**结构侧**的续篇。
