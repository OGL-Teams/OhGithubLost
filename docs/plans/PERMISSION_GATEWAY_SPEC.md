# OhGithubLost 权限网关规范（Mod Permission Gateway Spec）

> **文档性质**：设计规范（规划稿）。配套 `archive/plans/ARCHITECTURE_REORG_PLAN.md` §2 目录骨架 / §4 契约面 / §6 Mod 生态，是其 §6.2「能力层级 × 权限层级」与 §6.7「安全与隔离模型」的执行细则。
> **版本戳**：v0.1 · 2026-12-22 · 对应应用版本 v27.2.0（与 ARCHITECTURE_REORG_PLAN 同级）
> **归属**：新增 `lib/mod/perm/`（L2.5 扩展宿主层，权限网关本体）+ `lib/contract/`（权限声明与能力接口）+ 装配根注入点
> **状态**：preview（与 `lib/contract/` 一同在 v29 前保持 preview，只增不改）
> **落地方式**：本文只定义边界与契约；实现分期见 §8，每期独立 PR 并同步门禁（§7）。

---

## 目录

- [0. 摘要与范围](#0-摘要与范围) — 五个设计决定 / 命名 / 非目标
- [1. 威胁模型与安全目标](#1-威胁模型与安全目标) — 资产 / 信任边界 / T-01…T-20 / 安全目标 / 不变量
- [2. 架构：网关在分层中的位置与调用链](#2-架构网关在分层中的位置与调用链) — 目录骨架 / 依赖矩阵 / 调用链 / 时序 / 与桥·DI·总线关系
- [3. 权限模型：`能力 + 资源范围 + 风险等级` 三元组](#3-权限模型能力--资源范围--风险等级-三元组) — 文法 / scope 覆盖 / 风险 / 权限目录（M0–M4）
- [4. 决策与执行](#4-决策与执行) — 流水线 / 令牌 / 授权生命周期 / 二次确认 / 限流配额 / 审计格式
- [5. 平台侧权限配合](#5-平台侧权限配合宿主代持mod-永不直触) — Android 权限 / SAF / 剪贴板 / 通知 / 后台 / 账号切换 / UI
- [6. 与现有机制的衔接](#6-与现有机制的衔接) — kernel / module_bus / DI / facade / NoticeCenter / 事件码表
- [7. 测试与门禁](#7-测试与门禁) — 测试树 / 对抗断言 / `perm_audit.py` 等 4 支门禁 / 对照矩阵
- [8. 落地顺序与风险](#8-落地顺序与风险) — G0–G6 / 改动清单 / 风险表 / 开放问题
- [附录 A：`permissions.json` 片段](#附录-alibcontractpermissionsjson-片段) · [附录 B：`ModPermGateway` 接口](#附录-bmodpermgateway-公共接口仅供-modhost-与测试使用) · [附录 C：错误码回传映射](#附录-c错误码回传映射给-mod-开发者看的稳定表)

---

## 0. 摘要与范围

### 0.1 一句话

**Mod 的每一次能力调用，都必须先经过一个宿主独占、默认拒绝、逐请求鉴权、可撤销、可审计的权限网关（`ModPermGateway`）；Mod 代码里不存在绕过它的对象引用。**

### 0.2 五个设计决定

1. **单一裁决点**：`lib/mod/perm/` 是 Mod 访问宿主能力的唯一闸门；contract 代理不做业务、只做序列化，宿主实现不做鉴权、只做执行（**鉴权与执行分离**）。
2. **默认拒绝 + 未登记即拒绝**：权限目录（catalog）是白名单；contract 里任何方法若没在目录登记，运行时直接 deny（fail-closed），门禁也直接失败（§7）。
3. **权限 = 能力 + 资源范围 + 风险等级**：字符串形如 `repo:read(owner/*)`；风险等级由目录推导，**不允许 Mod 自报**；风险决定「要不要二次确认」。
4. **授权快照绑定版本**：授权记录与 `modId + manifestHash + apiVersion + 授权代次(epoch)` 绑定；manifest 或权限集任何变化 → 旧授权立即失效、必须重新确认。
5. **诚实的安全边界**：v1 的 Mod 是同进程内的独立 Dart Isolate。Isolate **不是密码学安全边界**，权限网关保证的是「**API 能力裁剪 + 归因 + 可审计 + 可撤销**」，不承诺抵御 VM 级漏洞利用或原生注入；真正的内容隔离落在 v2（签名 + WASM / 独立进程）。这一条写进威胁模型（§1.2）与风险（§8.3），不含糊。

### 0.3 命名（避免与现有同名物混淆）

| 名称 | 所在 | 管什么 | 本文关系 |
|---|---|---|---|
| `OgLPermissionGateway` / `ogLPermissionGateway()` | `lib/surface/controller/permissions.dart` | **Android/iOS 系统运行时权限**（存储、通知），经 `permission_handler` 调起系统弹窗 | **不动、不复用**；它是「系统权限」层。Mod 永远不能调它 |
| `ModPermGateway` | `lib/mod/perm/mod_perm_gateway.dart`（新增） | **Mod 能力权限**（capability / scope / risk） | 本文主体 |
| `ModPermCatalog` | `lib/mod/perm/mod_perm_catalog.g.dart`（生成） | 权限目录（唯一真源：`lib/contract/permissions.json`） | 本文 §3.5 |
| `OgLNoticeCenter` | `lib/surface/controller/notice_center.dart` | 宿主通知中心 | 网关告警的出口（§6.5） |
| `KernelDiagnostics` | `lib/kernel/diagnostics.dart` | 诊断中枢（`OGL-*` 事件码） | 网关审计/告警的出口（§6.6） |

> 约束：`lib/mod/perm/` **不得** import `surface/controller/permissions.dart`、`dart:io`、`gh_auth.dart`、`permission_handler`。文件名统一 `mod_perm_*.dart`，避免与 `permissions.dart` 被人类/脚本混淆。

### 0.4 非目标（Out of Scope）

- 不防**设备已 root / 系统被篡改 / 调试器附加 VM**；不防宿主自身被替换的 APK（那是签名与分发问题）。
- 不替代 **GitHub OAuth scope**：服务端权限仍是最外层边界；网关解决的是「宿主手里的 token 被 Mod 借用多少」，不是「token 本身有哪些权限」。
- 不提供 Mod 之间的 DRM / 计费 / 付费授权。
- 不负责 Mod 内容审核（代码行为是否符合商店政策），只负责**能力可达性**。
- 不做「用户意图正确性」判定：用户批准 `issue:write` 后，Mod 写的评论内容好坏不在网关范围（但会留审计）。

---

## 1. 威胁模型与安全目标

### 1.1 资产清单（要保护什么）

| # | 资产 | 现存放位置（仓库内） | 泄漏/破坏后果 |
|---|---|---|---|
| A1 | GitHub 访问令牌 / 刷新令牌 / OAuth 中间态 | `lib/domain/gh/gh_auth.dart`、`gh_oauth*.dart` | 账号接管、私有仓库外泄、写操作冒名 |
| A2 | 当前登录身份与账号切换状态 | `gh_auth` / `ix_session` | 跨账号数据错配（把 A 账号数据给 B 账号的 Mod） |
| A3 | 私有仓库内容 / issue / PR / 通知 | `gh_api_*`、`gh_read_cache.dart` | 商业与个人隐私泄漏 |
| A4 | 本地文件（下载、草稿、日志、SAF 目录授权） | `OgLAppDirs`、`OgLStorage`/`OgLSaf`、`disk_journal` | 越权读/写用户文件、删除用户数据 |
| A5 | 其他 Mod 的数据（KV / 文件 / 日志） | 未来 `mods/<modId>/` | 跨 Mod 窃取、篡改 |
| A6 | 宿主 UI 的信任（用户把 Mod 页面当宿主页面） | `surface/pages/**`、`surface/view/**` | 钓鱼、伪造登录框、诱导授权、假系统弹窗 |
| A7 | 通知渠道与剪贴板 | `OgLSystemNotifier`、`clipboard_x.dart`、`OgLNoticeCenter` | 钓鱼通知、剪贴板劫持/投毒 |
| A8 | 设备资源（CPU / 内存 / 存储 / 电量 / 网络） | 全进程 | 资源耗尽导致宿主不可用或耗电 |
| A9 | 启动信任链与签名材料 | `kernel/boot/trust_policy.dart`、`release_trust_root.dart` | 供应链替换、降级攻击 |
| A10 | 审计记录本身 | 新增 `mods/audit/*.jsonl` | 抹除痕迹、栽赃 |

### 1.2 信任边界与假设

```
┌──────────────────────────────────────────────────────────────────────┐
│ 设备（可能被 root / 可能装有恶意 App；共享存储可能被其他 App 写入）      │
│                                                                      │
│  ┌────────────────────────────────────────────────────────────────┐  │
│  │ OhGithubLost 进程（宿主 = 可信计算基 TCB）                        │  │
│  │  kernel / base / domain / surface / mod.host  ← 可信            │  │
│  │  ┌──────────────────────────────────────────────┐              │  │
│  │  │ Mod Isolate（不可信；可能恶意、可能只是有缺陷）  │              │  │
│  │  │  - 只见 SentPort 消息；无宿主对象引用           │              │  │
│  │  │  - 无 BuildContext / Bridge / dart:io / token  │              │  │
│  │  └──────────────────────────────────────────────┘              │  │
│  │  ── 边界 = ModRpcEndpoint（消息边界）+ ModPermGateway（策略边界） │  │
│  └────────────────────────────────────────────────────────────────┘  │
└──────────────────────────────────────────────────────────────────────┘
          ▲ 不可信输入：.oglmod 包、dev 目录文件、网络响应、manifest、事件参数
```

**假设**：
- H1 宿主二进制、`lib/contract/`、`lib/mod/`（除 Mod 代码本身）可信；APK 签名校验由系统负责。
- H2 Mod 的 Dart 代码、manifest、assets、网络响应**全部不可信**；Mod 作者不一定是攻击者，但**必须按攻击者设计**。
- H3 Mod 包在 v1 **未签名**（`TrustPolicy.evaluate(ExtensionKind.thirdPartyMod)` 返回 `warn`，`OGL-BOOT-101`），来源可能是任意本地文件；Dev 模式目录（`/sdcard/OGL/mods/dev/<id>/`）在 Android 上属于共享存储，**其他 App 可改写** → Dev 模式仅开发用途并强制显式开启（§6.1）。
- H4 系统权限（存储/通知）只由宿主申请并由宿主代持；Mod 无法触碰 `OgLPermissionGateway`。
- H5 **Isolate 边界 ≠ 安全边界**：Dart Isolate 共享同一进程地址空间，Dart 代码间不能直接互访对象，但 VM/native 层漏洞可跨越。因此本文档的保证是「**在无 VM 漏洞的前提下的能力裁剪**」。v2 采用签名 + 独立进程/WASM 才构成内容隔离；此假设显式进入 §8.3 风险表。
- H6 服务端（GitHub）是不可绕过的第二边界；token 的 OAuth scope 由宿主在登录时固定，Mod 无法扩权。

### 1.3 威胁清单（T-01 … T-20）

> 「控制」列对应本文档的机制编号；「残留」列是接受的风险（写进 §8.3）。

| ID | 威胁 | 典型场景 | 影响（资产） | 控制（本文位置） | 残留 |
|---|---|---|---|---|---|
| **T-01** | 恶意 Mod 直接读 token / 凭据 | 试图 import `gh_auth`、反射找 `GhAuth` 实例、读登录页状态、读刷新回调 | A1 全丢 | contract 层无任何 token 入口（§2.4）；Mod 无宿主对象引用、无 `dart:mirrors`；`mod_boundary_audit` 静态禁止 `perm/`、`contract/` 引用 auth（§7.3）；token 从不进入 Mod 通道（§4.2） | 同进程 VM 漏洞（H5）；由 v2 进程隔离兜底 |
| **T-02** | 借宿主「已认证」通道外带数据 | Mod 调 `net:proxy` 想让宿主带着 Cookie/Authorization 去请求攻击者服务器；或用宿主 `link_opener` 拼带参 URL | A1、A3 | 代理请求**重新构造**：只带 `User-Agent`/`Accept`，剥掉 `kOgLNetSensitiveHeaders` 全部头（复用 `net_sensitive.dart` 的 `ogLCarriesSensitiveHeader` 语义）；域名白名单精确匹配；跨主机重定向拒绝（§5.3 N5/N6） | 白名单主机本身被攻破/被 Mod 利用做「合法域上的开放重定向」→ 靠 302 拒绝缓解 |
| **T-03** | SSRF / 白名单绕主机 | `https://api.github.com@evil.com/`、`api.github.com.evil.com`、`API.GITHUB.COM.`（尾点）、`api%2egithub.com`、`0x7f.1`、`2130706433`、`[::ffff:127.0.0.1]`、`127.1`、带端口、换行注入 | A3、A4（打内网/本机） | 解析前做 **URI 规范化 + 主机规范化**（小写、去尾点、IDN→ASCII 后精确比较）；禁止 userinfo；禁止 IP 字面量（v1）；私网/回环/链路本地/保留段无条件拒绝（§5.3 N3）；`Uri.parse` 后**不使用** `url.host` 之外的任何可信判断 | 极长域名/解析器差异 → 以「解析后的 socket 目标 IP ∈ 公网」为最终判定（§5.3 N4 pin 点） |
| **T-04** | DNS 重绑（DNS rebinding） | 第一次解析到白名单 IP 通过校验，第二次解析到 127.0.0.1 / 内网；或 CNAME 指向内网 | A4、A3（打本机服务） | **解析一次、钉住 IP**：宿主 resolver 解析出 `List<InternetAddress>` → 全量校验（公网、非保留）→ 取第一个公网地址**直连 IP**，`Host`/SNI/证书校验仍按原主机名；连接不复用、不跟随跨主机重定向；校验与使用是同一个 IP（§5.3 N4） | 本机 hosts/代理层被篡改 → 声明为设备级风险 |
| **T-05** | 路径穿越 / 符号链接逃逸 | `fs:moddir` 传 `../../databases/`、`/data/data/...`、`a/../../b`、`%2e%2e%2f`、`..\\`、Unicode 全角点、NUL 截断、指向宿主目录的 symlink、大小写不敏感文件系统上的 `MOD.JSON` 覆盖 | A4、A5、A1 | 只接受**相对路径段**；拒绝 `.`/`..`/绝对路径/盘符/反斜杠/控制字符/非 ASCII 控制；每段白名单字符（复用 `path_rules.dart` 的同一套字符集）；拼接到 `mods/<modId>/` 后做 **canonicalize（resolveSymbolicLinks）后前缀再校验**；拒绝符号链接本身；创建时用 `O_NOFOLLOW` 语义（若平台不支持则创建后 `lstat` 复核）；配额（§4.5） | 平台级 TOCTOU（宿主机被 root）不做防护 |
| **T-06** | KV 配额滥用 | 循环 `put` 撑爆磁盘；超大 value；超多 key；把 KV 当大文件存储 | A8 | 每 Mod 硬配额：**1 MB 总量 / 2000 key / 单 value 64 KB**（与 §6.7 对齐）；写前预检、超限拒绝并 `OGL-MOD-303`；写频 60/min；不自动扩容（扩容需走 manifest 升版＋用户确认，§4.3） | 无 |
| **T-07** | 资源耗尽（CPU / 内存 / 通道） | 死循环、递归构造超大列表、`while(true)` 发 RPC 把宿主消息队列打满、每次请求 1 MB 参数、无限 pending | A8 | 每 Mod：in-flight ≤ 4、单请求 5 s 超时、响应 ≤ 512 KB、入参 ≤ 64 KB；拒绝/超时后熔断；Isolate 内死循环**无法抢占**（Dart 无抢占）→ 宿主侧看门狗：心跳缺失 15 s 标记 `unresponsive`、30 s 强制 `Isolate.kill` 并进 `quarantined`（§8.3 残留）；RPC 入口限速率（§4.5） | CPU 抢占做不到：只能杀 Isolate，无法防止 15 s 内的 CPU 占用 |
| **T-08** | 跨账号数据泄漏 | A 账号启用 Mod 缓存了私有 repo 摘要到 KV；切到 B 账号后 Mod 继续读同一 KV / 宿主缓存把 A 的数据返回 | A2、A3、A5 | 授权与 `accountId` 绑定；切换账号 → `permEpoch++` → 旧 token 失效、账号相关能力需重新确认；KV 按 `(modId, accountId)` 命名空间隔离，切换后看不到旧键；事件 `onAccountSwitch` 只带「已切换」不带身份（§4.3 / §5.6） | 无 |
| **T-09** | 后台任务滥用 | 每 1 秒轮询 GitHub；用 `task:background` 做挖矿/批量抓取；自唤醒风暴 | A8、API 配额 | 最短 5 分钟、抖动 ±20%、每日 144 次预算、单次 ≤ 10 s、不可自嵌套注册、应用不在前台时**只登记不补跑**（§5.4）；命中预算自动暂停任务并 `OGL-MOD-702` | 系统 Doze / 厂商省电策略导致不触发（属预期行为） |
| **T-10** | UI 冒充宿主 | Mod 页面画一个「GitHub 登录」框骗 token；画假系统权限弹窗；画「OhGithubLost 官方」标题；全屏盖住宿主 chrome；仿冒宿主图标/品牌色 | A1、A6 | Mod 只能通过 `ModUiKit` 出组件（无 `Scaffold`/`Navigator`/`Overlay`）；宿主在 slot 外**始终保留 chrome**（标题栏 + 「Mod」徽标）；禁用宿主 logo/应用名字符串检测（`mod_ui_audit` 词表）；对话框由宿主渲染（`ModDialog` 走宿主 confirm）；输入框**永不回显已填充的敏感值**，且 Mod 无法预填密码（§5.7） | 视觉像素级模仿（宿主品牌）只能靠审核/词表，不能形式化 |
| **T-11** | 钓鱼确认 / 确认疲劳 | 不停弹确认窗逼用户点「允许」；把确认窗文案写成看起来无害（「继续」） | 用户误授权 → A1 间接影响 | 确认窗**宿主渲染**，文案来自宿主 i18n 目录（Mod 不能定制）；显示 Mod 名称+图标、「将执行：修改 owner/repo 的 issue #N」逐项清单；单 Mod 确认频次 ≤ 5/min；超限 deny 并 `OGL-MOD-207`；批量操作合并为**一次**确认（Mod 不能拆成 N 次）；确认单次、绑定 `argsDigest`、45 s 过期（§4.4） | 用户自己不看就点同意（社会工程学），无技术解 |
| **T-12** | 静默扩权 / 声明与行为不符 | 更新 Mod：manifest 里 `permissions` 悄悄多一条；用 M1 的 manifest 跑 M3 的代码 | A1–A7 放大 | 装载时：manifest 校验、`permissions` 必须 ⊆ 目录且 `minLevel ≤ level`；`manifestHash` 变化 → 全部授权失效 + 差异表重新确认；运行时 `PermToken` 绑定 `manifestHash + permSnapshotHash`；M 级越权调用在目录层直接 `unknown_capability`（§4.1） | 无 |
| **T-13** | 令牌伪造 / 重放 / 冒名 | Mod 伪造 `modId` 冒充别的 Mod；重放旧 `confirmId`；跨通道用别人的 grant | A5、A3 | `channelId` 由宿主 `Isolate.spawn` 时分配并只在宿主侧映射（Mod 从不在消息里声明 `modId`）；`PermToken` 为宿主内存对象，**从不发给 Mod**；`confirmId` 一次性 + 绑定 `(channelId, method, argsDigest)` + 45 s TTL；撤销后 `epoch` 不匹配立即失效（含 in-flight 完成后复核）（§4.2） | 无 |
| **T-14** | 供应链 / 更新替换 | 恶意 `.oglmod` 伪装成热门 Mod；Dev 目录被其他 App 改写；降级到旧版再提权 | A9、A1 | v1：导入页显式未签名警告（`OGL-MOD-103`）、显示 id/版本/权限全表；不内置商店；`minAppVersion`/`apiVersion` 校验；v2：ed25519 签名 + 索引（§8.4）；Dev 模式仅显式开启、目录属共享存储必须在 UI 声明 | v1 无签名，**用户确认是唯一防线**；残留显著 |
| **T-15** | 通知 / 剪贴板钓鱼 | `notify` 发带链接的假「账号异常，请点此登录」；`clipboard:write` 写入「请运行此命令」/ 把 token 样式字符串放进剪贴板 | A6、A7 | 通知：限频 1/min、标题前缀 `〔Mod〕`、正文禁 URL 自动链接、host 审核词表 + 用户可在通知中心看到来源 Mod；剪贴板：**只写不读**（无 `clipboard:read` 能力），每次写入宿主弹一次底部确认条，写入前过 `token_scanner` 检测（疑似凭据拒绝，`OGL-MOD-604`）（§5.5） | 用户主观信任 |
| **T-16** | 崩溃 / 异常拖垮宿主 | Mod 抛未捕获异常、死循环占满 CPU、在 UI 构建里抛错 | A8、体验 | 异常捕获在宿主 RPC 边界；UI 异常 → 错误占位 / 调试覆盖层（`OGL-MOD-602`）；10 分钟内 3 次崩溃 → `quarantined` 自动停用 + 通知中心警告（`OGL-MOD-106`） | 同进程 OOM 仍可能拖垮进程（独立 Isolate 有独立堆，但有进程级内存上限） |
| **T-17** | 审计被伪造 / 淹没 / 抹除 | Mod 打印海量日志淹没关键事件；伪造 OGL 码；删除审计文件 | A10 | 审计文件**只有宿主**能写（Mod 无 `dart:io`、无 `fs:moddir` 之外路径）；Mod 日志走独立通道、限速、加 `source=mod`；审计按天轮转 + 4 MB/天上限 + 14 天保留；**写操作前落审计（write-ahead）**，落盘失败 → 写操作拒绝（`OGL-MOD-306`）；`modId` 取自宿主注册表，不取自消息 | 设备 root 可改文件（声明为设备级风险） |
| **T-18** | 事件 / 回调泄漏 | `onRepoOpen` 等事件把完整 repo 对象、token 附带字段、别的账号信息带出去；订阅不在白名单的事件 | A1、A3 | 事件 payload 最小白名单（只含 `owner/repo`、`number` 等标识，不含 body/user token）；订阅必须 `event:subscribe` 且事件在目录内；投递限速 60/min 合并（§3.5） | 无 |
| **T-19** | 竞态：撤销后仍执行旧请求 | 用户撤销 `issue:write` 时正有一条写请求在 in-flight；确认窗开着时权限被撤销 | A3 | 撤销 → `epoch++` 并 `cancelInflight(channelId)`；dispatch 前与完成后各校验一次 `token.epoch`；`confirmId` 在批准时再次核对 `epoch` 与 `permSnapshotHash`；写操作以最终 dispatch 时校验为准 | 已发出的网络请求不可回滚（服务端已收到），审计记录 | 
| **T-20** | 借 UI 上下文越权 / 读别的页面 | 试图拿 `BuildContext` 读上层页面状态；用 `ctx.args` 传假 repoId 绕过 scope；命令面板伪造「宿主命令」 | A3、A6 | 不向 Mod 暴露 `BuildContext`；`ctx.args` 是宿主从路由参数**重新取值**并校验过的只读表；slot 只能声明白名单枚举；命令面板里的 Mod 命令带 `〔Mod〕` 来源；页面 scope 能力（`repo.tab` 的 `repoId`）由宿主以路由事实为准，不信任 `ctx.args` 自报（§5.7 / §6.4） | 无 |

### 1.4 安全目标

| 目标 | 含义 | 可验证方式（§7） |
|---|---|---|
| **G1 无环境权限** | Mod 默认什么都不能做；一切能力来自显式授权 + 运行时鉴权 | 空权限 Mod 的 100% 调用被 deny，宿主零副作用（单测断言 dispatch 计数 = 0） |
| **G2 最小权限 + 范围约束** | 授权到 `owner/repo`、主机、slot 级别；范围外的请求拒绝 | scope 匹配真值表 + 越界用例全 deny |
| **G3 完整调解** | 每个 Mod → 宿主的调用都经网关；不存在旁路 | `mod_boundary_audit` 静态检查（contract/perm 无 import 实现层）；运行时只有 `ModRpcEndpoint` 一个入口 |
| **G4 机密不出宿主** | token / cookie / SAF URI / 系统权限句柄永不进入 Mod 通道 | contract 公共 API 无 token 类型；序列化白名单；沙箱测试尝试抓取（§7.2） |
| **G5 可撤销 + 可归因** | 任何时刻撤销立即生效；每条决策都能归因到 `modId + grantId + 请求` | epoch 撤销测试、审计 JSONL 格式测试 |
| **G6 可审计** | 写操作先审计再执行；不可审计则不可写 | 审计 sink 故障注入测试：写被拒、读放行并告警 |
| **G7 失败封闭** | 网关任何内部异常（目录缺失、token 损坏、审计抛错）→ 拒绝，而非放行 | 故障注入：`gateway` 抛错时调用方得到 deny；不变量 I1 |
| **G8 宿主外观不可冒充** | slot 只能在宿主 chrome 内渲染；确认/权限表由宿主绘制 | golden 测试：Mod 页必含宿主 chrome 与 Mod 徽标；确认表文案来自宿主 i18n |

### 1.5 不变量（Invariants，任何 PR 破坏即视为缺陷）

- **I1 失败封闭**：`authorize` 的默认返回值是 deny；未捕获异常 → deny；**没有**「异常时放行」。
- **I2 单一闸门**：只有 `ModPermGateway.authorize` 能产出 `PermAllow`；`PermAllow` 构造器私有（同库 `part`）且带一次性 `decisionId`。
- **I3 无 ambient authority**：Mod 不持有任何宿主对象引用（`Bridge`、`Api`、`Auth`、`BuildContext`）；只有 `SendPort`。
- **I4 能力来自方法表**：`capability` 由「contract 方法 → 权限」表决定；Mod 不能自报 capability 字符串。
- **I5 请求必带三个东西**：`channelId`（宿主分配）、`capability`（方法表决定）、`scopeTarget`（宿主从参数解析并规范化后的值，**不接受 Mod 给的匹配结果/布尔值**）。
- **I6 授权绑定不可变标识**：`manifestHash`、`apiVersion`、`permSnapshotHash`、`epoch` 任一变化 → 旧 token 失效。
- **I7 副作用前有决策**：`host impl` 只能被 `PermAllow` 触发（`PermAllow` 未消费即失效）；副作用后写结果审计。
- **I8 令牌不出宿主**：`PermToken` 不出现在任何 `SendPort` 消息、`toString`、日志、审计 JSON 中（审计只写 grantId 前 8 位）。
- **I9 用户可见来源**：任何用户可见的 Mod 输出（通知、页面、命令、对话框）都带 Mod 名称/徽标。
- **I10 写前审计**：`risk ≥ R3`（及全部远端写）在 dispatch 之前必须成功落审计；失败 → deny。

---

## 2. 架构：网关在分层中的位置与调用链

### 2.1 目录骨架（新增部分）

```
lib/
  kernel/                     L0  不变（boot / contract / di / diagnostics / module_bus）
  base/                       L1  不变（net / disk / log）
  domain/                     L2  不变（gh / ix / sys）
  contract/                   L2.5 ★ Mod 稳定 API（只增不改；无实现；不 import flutter）
    index.dart
    permissions.json          ★ 权限目录唯一真源（§3.5；工具与生成器读它）
    models/                   纯值对象（RepoRef / IssueRef / FileRef / AccountRef …）
    capabilities/             ModAccountApi / ModRepoApi / ModIssueApi / ModSearchApi /
                              ModNetApi / ModStorageApi / ModFileApi / ModNotifyApi /
                              ModUiApi / ModEventBus / ModTaskApi / ModSettingsApi / ModLogApi
    events/                   ModEvent 名称与 payload（最小白名单）
    manifest/                 ModManifest / ModLevel / 贡献点 schema
  mod/                        L2.5 ★ 扩展宿主（可 import contract / kernel / base / domain；不 import surface）
    host/                     ModHost / ModLoader / ModRpcEndpoint / ModLifecycle / ModEventRouter
    perm/                     ★★ 本规范主体（权限网关）
      mod_perm_gateway.dart      ModPermGateway —— 唯一 authorize() 入口（§4.1）
      mod_perm_types.dart        Permission / PermScope / RiskLevel / PermRequest / PermDecision
      mod_perm_grammar.dart      权限串 ↔ 值对象（解析 / 规范化 / 比较；纯函数）
      mod_perm_scope.dart        scope 覆盖判定（grant 是否覆盖 request 的 target）
      mod_perm_catalog.g.dart    ★ 由 tool/gen_perm_catalog.py 从 contract/permissions.json 生成
      mod_perm_token.dart        PermToken / TokenRegistry（宿主内存对象，永不出宿主）
      mod_perm_policy.dart       决策流水线（纯函数；可单测，无 IO）
      mod_perm_grants.dart       GrantRecord 持久化（`mods/grants/<modId>.json`）
      mod_perm_confirm.dart      二次确认协调（经注入的 ModConfirmPort）
      mod_perm_limits.dart       token bucket / 配额 / 并发 / 超时（ModLimits）
      mod_perm_audit.dart        审计 JSONL（写前审计、脱敏、轮转、只追加）
      mod_perm_revoke.dart       撤销 / 账号切换 / 卸载清理 / epoch 递增
      mod_perm_guard.dart        运行期门禁采集（OGL-MOD-G01…，快照供诊断与设置页）
      ports/                     ModConfirmPort / ModAuditSink / ModClock / ModFsPort / ModGrantStore
    capabilities/             ★ 宿主侧能力实现（ModRepoApiImpl…），只做「取数/写」，不做鉴权
    ui_kit/                   ModUiKit 组件库（import flutter/material；不 import surface）
    dev/                      热载 / 错误覆盖层 / 脚手架支撑
  surface/                    L3  不变；新增 `facade/mod_host_facade.dart`（闭包注入，不 import mod）
  platform/                   L1  门面；不变
```

> **选型说明：为什么是 `lib/mod/perm/` 而不是 `lib/kernel/gate/`**
> `kernel` 的硬约束是「不认识任何上层概念、零实现依赖」（`kernel/module_bus.dart` 只认识 `ModuleDescriptor`）。把 Mod 权限网关放进 kernel 会把「Mod / 权限串 / 风险等级 / 确认 UI」这些上层概念泄漏到 L0，破坏 `kernel` 可独立单测的性质，也会让 boot 信任链多出一个不该有的决策点。权限网关属于 **Mod 宿主的一部分**，与宿主同生共死；放在 `lib/mod/perm/` 并对外只暴露一个 `ModPermGateway` 接口即可，内核只需要知道「有一个 `mod.host` 模块、它提供 `mod.perm` 能力」。

### 2.2 依赖方向（谁能 import 谁）

| from ↓ / to → | kernel | base | domain | contract | mod | surface | platform |
|---|---|---|---|---|---|---|---|
| **kernel** (L0) | ✓ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ |
| **base** (L1) | ✓ | ✓ | ✗ | ✗ | ✗ | ✗ | ✗ |
| **domain** (L2) | ✓ | ✓ | ✓ | ✗ | ✗ | ✗ | ✗ |
| **contract** (L2.5) | ✓（仅 `kernel/contract` 错误码/类型） | ✗ | ✗ | ✓ | ✗ | ✗ | ✗ |
| **mod** (L2.5) | ✓ | ✓ | ✓ | ✓ | ✓（仅 `mod/perm` 的公开端口） | ✗ | ✗（平台能力一律经宿主端口注入） |
| **surface** (L3) | ✓ | ✗（经闭包） | ✗（经闭包） | ✓（仅值类型，如 `ModSlotId`） | ✗ | ✓ | 仅经 `platform` 门面 |
| **platform** (L1) | ✓ | ✗ | ✗ | ✗ | ✗ | ✗ | ✓ |

**三条硬规则**（`layer_audit.py` / `mod_boundary_audit.py` 机器强制，§7.3）：

1. **`lib/mod/perm/` 不 import**：`flutter/**`、`dart:io`、`dart:isolate`、`dart:mirrors`、`domain/gh/gh_auth.dart`、`gh_oauth*.dart`、`surface/**`、`permission_handler`、`clipboard`。它要的一切（时间、文件、确认 UI、审计落盘）都经 `ports/` 注入。
2. **`lib/contract/` 不 import**：`base/**`、`domain/**`、`surface/**`、`mod/**`、`flutter/**`、`dart:io`。它只描述「Mod 能看见什么」。
3. **`lib/mod/` 不 import `surface/**`**；`domain/**`、`base/**`、`kernel/**` **永不** import `mod/**`（不存在「底座反向调 Mod」——Mod 的能力一律由宿主在事件分发点主动驱动）。

### 2.3 组件职责表

| 组件 | 位置 | 只做 | 不做 |
|---|---|---|---|
| `ModLoader` | `mod/host/` | 解包校验、manifest schema、构建 `ModArtifact`（id/version/`manifestHash`） | 不执行 Mod 代码 |
| `ModHost` | `mod/host/` | 生命周期（installed → enabled → disabled → quarantined → uninstalled）、Isolate 启停、事件分发 | 不裁决权限 |
| `ModRpcEndpoint` | `mod/host/` | 1) 给每个 Mod 分配 `channelId`；2) 收消息；3) **方法名 → capability 表**；4) 调 `authorize`；5) 调宿主实现；6) 序列化回包 | 不含业务、不含鉴权规则 |
| `ModPermCatalog` | `mod/perm/`（生成） | 权限目录（能力、层级、风险、允许的 scope 形态、默认限流、宿主绑定） | 不在运行时被 Mod 修改 |
| `ModPermGateway` | `mod/perm/` | **唯一裁决点**：token 绑定、scope、风险、确认、限流、审计 | 不执行副作用（不调网络/磁盘业务） |
| `HostCapabilityImpl` | `mod/capabilities/` | 把「已裁决」的请求翻译成 `domain`/`base` 的窄调用；结果裁剪为 contract 值对象 | **不重新鉴权**、不接受未裁决调用（构造器隐藏、由 endpoint 持有） |
| `ModUiKit` + `ModHostFacade` | `mod/ui_kit/` + `surface/facade/` | 在宿主 chrome 内渲染 Mod 页面/槽位 | 不暴露 `Navigator`/`BuildContext` 给 Mod |
| `ModPermGuard` | `mod/perm/` | 采集运行期门禁（拒绝率突增/配额压力/崩溃循环/确认风暴）→ `KernelDiagnostics` + 快照 | 不做决策（同 `NetGuard` / `DiskGuard` 的只采集哲学） |

### 2.4 调用链（ASCII）

```
                        宿主进程（TCB）                                     不可信区
┌──────────────────────────────────────────────────────────────────────┐   ┌─────────────┐
│ ModRpcEndpoint                       ModPermGateway                    │   │ Mod Isolate │
│                                     （唯一裁决点）                      │   │             │
│   ┌──────────────────────┐  ①      ┌───────────────────────────────┐  │   │ ModRepoApi  │
│   │ channelId=7 → modId  │────────▶│ PermRequest                    │  │   │ (RPC stub)  │
│   │ modId 来自宿主注册表   │         │  method:'repo.readFile'        │  │   └──────┬──────┘
│   └──────────┬───────────┘         │  capability:'repo:read' (表决定)│  │          │ SendPort msg
│              │                      │  target: RepoRef(host 解析)     │  │◀─────────┘
│              │                      │  argsDigest: sha256(args||method)│ │   (纯 Map/List/String)
│              │                      └───────────────┬───────────────┘  │
│              │                                      │ ② 决策流水线 §4.1 │
│              │                 ┌────────────────────┴──────────────┐    │
│              │                 │ allow │ confirm │ deny            │    │
│              │                 ▼       ▼         ▼                 │    │
│              │          PermAllow  ModConfirmPort  PermDeny ────────┼────┼─▶ 错误码回 Mod
│              │             │      （surface 注入的               （宿主零副作用）
│              │             │        ogLConfirm(danger:true)）      │    │
│              │             ▼                                        │    │
│              │  ③ HostCapabilityImpl（构造器私有，仅 endpoint 持有）   │    │
│              │     ├─ repo:read   → DomainBridge/gh_read_cache       │    │
│              │     ├─ issue:write → domain.gh 写操作（命令对象）       │    │
│              │     ├─ storage:kv  → base 磁盘 KV 命名空间 mods/<id>/  │    │
│              │     ├─ net:proxy   → base 网络：白名单 + 钉 IP + 剥凭证  │    │
│              │     └─ fs:moddir   → base 磁盘：canonicalize 前缀校验   │    │
│              │             │                                        │    │
│              │             ▼ ④ 结果裁剪 → contract 值对象 → 回 Mod   │    │
│              │   ┌───────────────────────────────────────────────┐  │    │
│              └──▶│ 审计（写前） / KernelDiagnostics / NoticeCenter  │  │    │
│                  └───────────────────────────────────────────────┘  │    │
└──────────────────────────────────────────────────────────────────────┘   └─────────────┘
```

**要点**
- **鉴权与执行分离**：`HostCapabilityImpl` 的方法签名带一个私有凭证参数 `PermAllow`（同库可见、构造器私有），端点只有拿到 `PermAllow` 才能调用它 —— 编译期就让「未鉴权直调」写不出来（I7）。
- **capability 不出自 Mod 消息**：Mod 只发 `{method:'repo.readFile', args:{...}}`；`method → (capability, scopeTarget 解析器, 限流键)` 的映射在宿主侧静态表（由 `contract/permissions.json` 生成）。Mod 若发一个表里没有的 method → `OGL-MOD-201` + deny。
- **scopeTarget 由宿主解析**：例如 `repo.readFile(repo:'a/b', path:...)` → `RepoRef.parse('a/b')` 失败直接 `invalid_args`（`OGL-MOD-201` 子类），不会拿原始字符串去比。
- **`argsDigest`**：`sha256(method + '\n' + canonicalJson(args))`，用于把二次确认钉在**这一次请求**上（§4.4）。

### 2.5 时序

**A. 首次启用：权限表 → 授权记录 → 签发 token**

```
用户        设置页(Mod 详情)      ModHost         GrantStore        ModPermGateway       Mod Isolate
 │  点「启用」  │                    │                │                  │                    │
 │────────────▶│  enable(modId)     │                │                  │                    │
 │             │───────────────────▶│ 校验 manifest   │                  │                    │
 │             │                    │ 权限规范化+对照目录（未知→拒绝装载）  │                  │
 │             │                    │───────────────▶│ 读旧 grant（可能无）│                  │
 │             │                    │                │◀─────────────────│                  │
 │             │                    │ 计算 diff（新增/保留/移除）           │                  │
 │             │◀── 展示权限确认表（宿主渲染；逐条：权限名+白话说明+范围+风险）│                  │
 │  勾选并确认  │                    │                │                  │                    │
 │────────────▶│  grant(modId, perms, scope, mode=session|persistent)       │                  │
 │             │───────────────────▶│───────────────▶│ 写 grants/<id>.json（含 manifestHash）│
 │             │                    │                │─────────────────▶│ issueToken()       │
 │             │                    │                │                  │ epoch++ ; 建 PermToken
 │             │                    │  spawn Isolate（仅传 modId 的临时句柄，不传 token）          │
 │             │                    │──────────────────────────────────────────────────────▶│
 │             │                    │◀──── hello（通道建立；host 把 channelId↔modId 记入 registry）│
```

**B. 已授权读请求（热路径）**

```
Mod ──{method,args}──▶ Endpoint ──▶ Gateway.authorize()
                                     ├ token = tokens[channelId]
                                     ├ token.epoch == permEpoch?        否 → deny(stale)
                                     ├ perm = catalog[capability]
                                     ├ token.perms 含 perm?             否 → deny(notGranted)
                                     ├ scopeCovers(grant.scope, target)? 否 → deny(outOfScope)
                                     ├ risk<=R1：过限流（token bucket）
                                     ├ audit.allow(write-ahead 仅 R3；R1 采样)
                                     └ PermAllow(decisionId, deadline)
                                          ▼
                                   HostCapabilityImpl.readFile(allow, repo, path)
                                          ▼
                                   Ok(FileRef) → 裁剪 → 回 Mod（≤512KB）
```

**C. 写操作：逐次二次确认（R3）**

```
Mod ──issue.createComment(repo:'o/r', n:12, body:'...')──▶ Endpoint ──▶ Gateway
                                                                         │ scope ok, risk=R3
                                                                         │ 无 confirmId 绑定
                                                                         ▼
                                      PermConfirmNeeded(confirmId, prompt{mod, perm, target, 摘要})
                                                                         │ 经 ModConfirmPort（surface 注入）
                                                                         ▼
                                                          宿主对话框 ogLConfirm(danger:true)
                                                           「〔Mod〕依赖图 请求：
                                                             在 o/r #12 发表评论
                                                             内容摘要：'LGTM…'（前 80 字）
                                                             [拒绝] [允许一次] [本次运行内允许此仓库]」
                                                                         │ 用户点「允许一次」
                                                                         ▼
                                       Gateway.confirm(confirmId, decision)  ── 校验 epoch/manifestHash/未过期/单次
                                                                         │ 写前审计（audit.allow, 字段含 confirm=user）
                                                                         ▼
                                                           HostCapabilityImpl → domain 写 → Ok / Conflict
                                                                         │ 写后审计（结果、耗时、变更摘要 hash）
```

**D. 撤销 / 账号切换 / manifest 变更**

```
设置页「撤销权限」 ──▶ ModPermGateway.revoke(modId, capability?)
      ├─ GrantStore 更新（授予集）
      ├─ permEpoch++（全局或 per-mod 代次；见 §4.3.3）
      ├─ TokenRegistry.invalidate(modId) → 播放 in-flight 取消（cancelInflight）
      ├─ ModEventRouter.emit(onPermissionChanged{remaining})  ← 只带剩余权限名，无数据
      ├─ audit.revoke(...) + diagnostics(OGL-MOD-209)
      └─ 若 Mod 在页面 → 宿主立刻销毁该页面并显示「权限已变更」占位
```

### 2.6 与 Bridge / DI / 事件总线 / 现有机制的关系

| 现有机制 | 与网关的关系 | 落点 |
|---|---|---|
| **KernelBridgeRegistry（层桥）** | 网关**不是**层桥，不注册到桥注册表；它只被 `ModHost` 持有。Host 通过 `KernelBridgeRegistry.resolve<DomainBridge>('domain')` 拿到域桥来**实现**能力（Mod 永远看不到该桥对象）。`mod.perm` 以 **能力标识**登记到 `ModuleDescriptor.provides`，保证全局只有一个实现 | §6.2 |
| **KernelDi（类型化 DI）** | `ModPermGateway` 按 `scope:'mod'` 注册（`KernelDi` 已支持 scope），装配封存后不可替换；`ModHost` 与测试用 `resolve(tag:)` 取用 | §6.3 |
| **module_bus（能力校验）** | 依赖 `provides:['mod.host','mod.perm','mod.contract']` 的唯一性校验；启动期断言 `capabilityIndex['mod.perm']=='mod.host'`。**未登记 API 由网关 deny**（与 §6.2「未登记的 API 在宿主里直接 deny」逐字对齐） | §6.2 |
| **域桥 / 服务器层** | `HostCapabilityImpl` 是域桥与 contract 之间的**窄适配器**（只暴露 contract 列出的方法）；域层完全不认识「Mod」这个概念 | §2.3 |
| **SurfaceBridge / facade 闭包注入** | 新增 `surface/facade/mod_host_facade.dart`，仿 `DownloadsFacade`：构造器接收闭包（`List<ModSlotEntry> Function(String slot)`、`Widget Function(BuildContext, ModSlotEntry)`、`Future<bool> Function(ModConfirmPrompt)`），**由 `main.dart` 装配时注入**；`surface` 不 import `lib/mod/**`，`lib/mod/**` 不 import `surface`。确认对话框（`ogLConfirm`）走这条注入 | §6.4 |
| **NoticeCenter** | 网关不直接 `import` surface；通过注入的 `ModNoticePort`（`main.dart` 里用 `OgLNoticeCenter.instance.report` 实现）。Mod 的 `notify` 能力最终走 `OgLSystemNotifier`，降级到通知中心 | §6.5 |
| **diagnostics 事件码** | 全部复用 `KernelDiagnostics.log/warn/error(code: 'OGL-MOD-xxx', data: {...})`；`ModPermGuard` 仿 `NetGuard`/`DiskGuard`（冷却去重、自激防护、`snapshot()` 给设置页） | §6.6 |
| **`OgLPermissionGateway`（系统权限）** | 完全并列、互不调用；Mod 没有任何路径触达它；宿主在 `notify`/`fs` 需要系统权限时**宿主自己**去要（已在宿主能力实现中处理），Mod 只看到「能力不可用/已降级」 | §5 |
| **事件总线（DomainEvent / ModEvent）** | Mod 只能订阅目录里的事件白名单；宿主在事件源头做 **payload 最小化**；`onPermissionChanged` / `onAccountSwitch` 为宿主→Mod 的强制事件（不可退订） | §3.5 / §6.6 |
| **启动信任链** | Mod 属于 `ExtensionKind.thirdPartyMod` → `TrustPolicy` 判 `warn`；加载即走 `TrustWarningCollector`（`OGL-BOOT-101`）。本文不改 boot 语义，只要求 `mod.host` 作为核心模块进入 `boot_manifest` | §6.1 |

### 2.7 隔离模型（v1 Isolate，v2 进程/WASM）

| 维度 | v1（Plan §6 的 v1） | v2（可选，预留 `mod/sandbox/`） |
|---|---|---|
| 执行单元 | 独立 `Isolate`（每 Mod 一个）；`SendPort` RPC | 独立进程 / WASM 实例 |
| Mod 能看见的宿主对象 | 无（只有端口） | 无 |
| 能力入口 | `ModRpcEndpoint` 一个入口 | 同一网关，传输换成 IPC |
| 频率限制 / 超时 / 取消 | 网关 + 端点 | 网关 + 端点（不变） |
| 崩溃隔离 | ✔（Isolate 异常不跨） | ✔✔（进程崩溃不影响宿主） |
| 内存 / CPU 隔离 | ✘（同进程堆/CPU，Dart 无抢占） | ✔（OS 级） |
| 抵御 VM/native 漏洞 | ✘（H5） | ✔ |
| 本文改动 | 无 | 网关接口不变，只换 `ModRpcEndpoint` 传输实现 |

**为什么仍值得做 Isolate 版网关**：它把「Mod 能做什么」从「语言层能不能 import 到」变成「网关允不允许」，并把能力集中到一个可审计、可撤销、可测试的点上。它是 v2 的**前置条件**，而不是一次性投入。

---

## 3. 权限模型：`能力 + 资源范围 + 风险等级` 三元组

### 3.1 三元组定义

```
Permission  =  (capability,  scope,  risk)
                 │             │       └─ 由目录推导，不可由 Mod 声明（决定是否二次确认）
                 │             └───────── 资源范围：这次授权能覆盖到哪些具体对象
                 └─────────────────────── 能力：动词+对象（如 repo:read）
```

| 元素 | 语义 | 例 | 谁能决定 |
|---|---|---|---|
| **capability** | 「能做什么」——对 contract 方法的语义归类；与风险、限流、宿主实现一一绑定 | `repo:read`、`issue:write`、`ui:slot`、`net:proxy` | 宿主目录 |
| **scope** | 「对哪些资源做」——授予以范围内的对象集合；运行时用 `scopeCovers` 判定 | `public`、`owner/*`、`owner/repo`、`api.github.com`、`repo.tab` | manifest 声明（受目录允许形态约束）+ 用户在确认表里可收窄 |
| **risk** | 「有多危险」——决定确认策略、审计粒度、写前审计 | R0 / R1 / R2 / R3 | 宿主目录推导 |

**三条不变量**
- **风险不可自报**：manifest 里写 `"risk":"低"` 一律忽略；`risk = max(baseRisk[capability], scopeRisk(capability, scope))`。scope 越宽，风险只升不降。
- **范围不可越过层级**：`minLevel(capability) > manifest.level` 的权限在装载期直接拒绝（不是运行时 deny，而是「不许装」）。
- **授权只能收窄**：用户在确认表里把 `repo:read(owner/*)` 改成 `repo:read(owner/repo)` 是允许的（记入 grant），不能把 manifest 里没有的权限加进授权。

### 3.2 权限串文法（manifest / 审计 / 日志中使用）

```ebnf
permission   = capability [ "(" scope ")" ] ;
capability   = domain ":" verb { ":" segment } ;      (* 恰好 2~3 段；无空格 *)
domain       = "account" | "repo" | "issue" | "search" | "storage"
             | "notify" | "task" | "event" | "log" | "settings"
             | "ui" | "net" | "fs" | "clipboard" ;
verb         = "read" | "write" | "kv" | "background" | "subscribe"
             | "page" | "slot" | "proxy" | "moddir" ;
segment      = lower-char { lower-char | digit | "-" } ;   (* ui:slot:<slot-id> *)
scope        = "*"
             | "public"
             | repo-scope
             | host-scope
             | slot-scope ;
repo-scope   = owner "/" ( repo | "*" ) ;              (* owner 不含通配；repo 段为 "*" 表示该 owner 全部仓库 *)
host-scope   = hostname ;                              (* 仅 ASCII、小写、无端口、无通配、无尾点 *)
slot-scope   = slot-id ;                               (* 枚举白名单：repo.tab / bottomNav.more / ... *)
owner        = github-login ;                          (* [a-z0-9]([a-z0-9-]{0,37})，规范化小写 *)
repo         = github-repo-name ;                      (* [a-z0-9._-]{1,100} *)
```

**规范化（`mod_perm_grammar.dart`，纯函数，单测覆盖）**

| 规则 | 说明 |
|---|---|
| 去首尾空白；不允许内部空白/控制字符 | 含 `\t\n\r\0` 一律 `invalidSyntax` |
| `domain` / `verb` / `owner` / `repo` 转小写；`host` 转小写并去尾点 | GitHub owner/repo 大小写不敏感；`API.GitHub.com.` ≡ `api.github.com` |
| 括号只允许出现在末尾且成对；不允许嵌套 | `repo:read((a/b))` → 拒 |
| `scope` 内不允许 `,`、空格、`%`、`@`、`/` 多于 1 个 | 防 `api.github.com@evil.com`、`a/b/c` 这类混写 |
| 未知 domain/verb/scope 形态 → 解析失败 | 不做「最长前缀匹配」之类宽容解析 |
| 序列化按规范形式（`domain:verb(scope)`，scope 缺省不写括号） | 用于 `permSnapshotHash` 可复现 |
| 解析结果带 `source` 原文用于错误提示 | 错误提示不回显敏感内容（本就不可能含 token） |

**示例**

```
repo:read                          → 解析失败（缺 scope；目录里无无 scope 形态的 read 能力）
repo:read(public)                  → (repo:read, PublicScope)
repo:read(octo-org/*)              → (repo:read, OwnerScope('octo-org'))
repo:read(octo-org/dep-graph)      → (repo:read, RepoScope('octo-org','dep-graph'))
issue:write(octo-org/*)            → (issue:write, OwnerScope('octo-org'))  R3
ui:slot:repo.tab                   → (ui:slot, SlotScope('repo.tab'))       R2
net:proxy:api.github.com           → (net:proxy, HostScope('api.github.com')) R2
net:proxy:*.github.com             → 解析失败（v1 不允许通配主机）
net:proxy:169.254.169.254          → 解析失败（IP 字面量 / 保留地址一律拒）
net:proxy:api.github.com@evil.com  → 解析失败（含 '@'）
storage:kv                         → (storage:kv, NoScope)
fs:moddir                          → (fs:moddir, NoScope)  隐含 mods/<modId>/
clipboard:write                    → (clipboard:write, NoScope)
```

### 3.3 Scope 语义与覆盖判定

**请求侧 target（由宿主从参数解析，Mod 无法伪造判定）**

| capability 族 | request target | 解析来源（宿主） |
|---|---|---|
| `repo:*` / `issue:*` | `RepoRef(owner, repo)` 或 `OwnerRef(owner)` | 参数 `repo:"owner/repo"` 经 `RepoRef.parse`；或 `listRepos(owner)` → `OwnerRef` |
| `search:read` | `SearchTarget`（无资源） | 固定 |
| `net:proxy` | `HostRef(host)` | `Uri.parse(url)` 后取 `host` 并 hostname 规范化 |
| `ui:slot` | `SlotRef(slotId)` | 宿主 slot 注册表（不是 Mod 字符串） |
| `fs:moddir` | `ModDirRef(modId)` | 宿主 `channelId → modId` |
| 其他 | `NoTarget` | 固定 |

**覆盖判定 `scopeCovers(grantScope, target) : bool`**

| grant scope ↓ \ target → | `OwnerRef(o)` | `RepoRef(o, r)`（public） | `RepoRef(o, r)`（private） | `HostRef(h)` | `SlotRef(s)` |
|---|---|---|---|---|---|
| `public` | ✘ | ✔ | **✘** | — | — |
| `owner/*` | ✔ | ✔ | ✔ | — | — |
| `owner/repo` | ✘（收窄：只覆盖具体仓，不覆盖「列 owner 下全部」） | ✔（同 owner 同 repo，大小写规范化后） | ✔ | — | — |
| `*` | ✔ | ✔ | ✔ | — | — |
| `host` | — | — | — | ✔（完全相等，字节级） | — |
| `slot-id` | — | — | — | — | ✔（完全相等） |
| `noScope` | ✔（仅当 capability 为 NoScope 族） | | | | |

**关键实现约束**
- **可见性由宿主判定**：`public` 是否成立只看宿主缓存的仓库元数据（`gh_api_repos_meta` / API 响应里的 `private:false`），**不看 Mod 传的任何字段**（T-03 的「把私有仓说成公开仓」在判定前就出局）。
- **`owner/*` 不覆盖别的 owner**；`owner/repo` 的 `owner` 与 `repo` 都做 `toLowerCase()`（GitHub 侧不区分大小写，避免「大小写变体绕范围」）。
- **scope 不做子串/前缀匹配**：`octo*` 不匹配 `octocat`；`api.github.com.evil.com` 不匹配 `api.github.com`。
- **`*` 不是「无穷」**：`*` 仍受该 capability 的目录约束（如 `search:read(*)` 只能搜索、`repo:read(*)` 仍拿不到 token、仍被限流），且 `scopeRisk(*)=R2` 必须在确认表里以「全部仓库（含私有）」的措辞展示。

### 3.4 风险等级与确认策略

| 等级 | 定义 | 例子 | 首次启用确认表 | 运行时二次确认 | 审计 |
|---|---|---|---|---|---|
| **R0** | 无用户数据、无外部影响 | `account:read`（仅 login/avatar）、`event:subscribe`、`log:write`、`settings:own`、M0 贡献点 | 不列出（免费） | 不需要 | 拒绝才记（采样） |
| **R1** | 读用户数据 / 写自己命名空间 | `repo:read(public/owner/*)`、`issue:read`、`storage:kv`、`notify`、`fs:moddir`、`search:read` | 逐条列出（可收窄、可整条取消 → 装载但能力不可用） | 不需要 | 拒绝记、成功采样 1/32 |
| **R2** | 对外通信 / 注入 UI / 影响用户可见渠道 / 后台 | `net:proxy:<host>`、`ui:page`、`ui:slot:*`、`task:background`、`repo:read(*)`、`clipboard:write` | 逐条列出 + 风险说明（`danger:false` 样式） | 首次调用**每会话一次**确认（`net:proxy` 首次、`ui:page` 安装即确认）；`clipboard:write` 每次确认条 | 每次成功记（截断 args） |
| **R3** | 改变远端状态、对他人可见、不可逆 | `issue:write`、`repo:write` | 逐条列出（`danger:true` 样式；显示「可代为修改你在 GitHub 上的内容」） | **每次请求**确认（可按用户选择在该会话/该仓库免问，见 §4.4） | **写前 + 写后**（I10） |

**风险推导**：`risk(cap, scope) = max(baseRisk[cap], scopeRisk(cap, scope))`；目录里 `baseRisk` 默认取「该 capability 最小 scope 的风险」，`scopeRisk` 仅对 `*`（→ R2，写类 → R3）、`owner/*`（写类 → R3）生效。

### 3.5 权限目录（与 §6.2 的 M0–M4 对齐）

> 唯一真源：`lib/contract/permissions.json`；Dart 侧由 `tool/gen_perm_catalog.py` 生成 `lib/mod/perm/mod_perm_catalog.g.dart`（生成物禁手改，门禁比对）。下表与 JSON 一一对应。
> 「默认授予」= 首次启用确认表里是否给勾选框；「免费」= 自动授予、不展示在确认表，但仍登记、仍逐请求鉴权（不存在「免鉴权」）。

| # | 权限串（manifest 写法） | 层级 | capability | 允许的 scope 形态 | 风险 | 默认授予 | 宿主实现（现状） | 限流 · 配额 | contract 方法（示例） |
|---|---|---|---|---|---|---|---|---|---|
| 0 | —（无运行时权限） | **M0** | `contributes`（声明式） | `contributes.json` schema | R0 | — | 宿主读 JSON：菜单/过滤/工作流模板/快捷键/设置项；无代码执行 | 单 Mod ≤ 64 项贡献、总额 ≤ 32 KB | —（不经过网关；装载时 schema 校验） |
| 1 | `account:read` | M1 | `account:read` | `self`（可省略） | R0 | 免费 | `gh_auth` 只读视图（**仅 login / avatar / isGuest**） | 60/min | `ModAccountApi.activeLogin()`, `isGuest()`, `avatar()` |
| 2 | `repo:read(public)`（默认） / `repo:read(owner/*)` / `repo:read(owner/repo)` / `repo:read(*)` | M1 | `repo:read` | `public` · `owner/*` · `owner/repo` · `*` | R1（`*` → R2） | 首次表勾选；最小默认 `public` | `gh_api_repos`、`gh_read_cache`、`repo_file_service`（只读路径） | 60/min，burst 10，硬顶 120/min；单响应 ≤ 512 KB | `repo()`, `readme()`, `tree()`, `file()`, `listStarred()` |
| 3 | `issue:read(public)` / `issue:read(owner/*)` / `issue:read(owner/repo)` / `issue:read(*)` | M1 | `issue:read` | 同 #2 | R1（`*` → R2） | 首次表勾选；默认 `public` | `gh_api_issues`、`gh_api_pulls`（只读）、时间线/评论只读 | 60/min，burst 10 | `issue()`, `comments()`, `timeline()` |
| 4 | `search:read(*)` | M1 | `search:read` | `*`（唯一形态） | R1 | 首次表勾选 | `gh_api_search` + 宿主读缓存（优先缓存） | 10/min，burst 3（保护 API 配额） | `searchRepos()`, `searchCode()` |
| 5 | `storage:kv` | M1 | `storage:kv` | 无（隐含 `mods/<modId>/kv/` 命名空间） | R1 | 首次表勾选 | base 磁盘 KV（新增命名空间；与宿主设置 KV 物理隔离） | **1 MB 总量 / 2000 key / 单 value 64 KB**；写 60/min | `get/put/remove/keys/clear` |
| 6 | `notify` | M1 | `notify` | 无 | R1 | 首次表勾选 | `OgLSystemNotifier` → 失败降级 `OgLNoticeCenter` | **1/min，20/天**；标题死前缀 `〔Mod名〕`；正文禁 URL 自动链接 | `notify(title, body)` |
| 7 | `task:background` | M1 | `task:background` | 无（任务名自定；每个 Mod ≤ 4 个任务） | R2 | 首次表勾选 | **新增**宿主进程内调度器（§5.4） | ≥ 5 min 间隔、±20% 抖动、≤ 144 次/天、单次 ≤ 10 s、不可自嵌套 | `scheduleEvery(interval, fn)`, `cancel(name)` |
| 8 | `event:subscribe` | M1 | `event:subscribe` | 事件枚举（`onRepoOpen`/`onIssueOpen`/`onDownloadDone`/`onAccountSwitch`/`onActivate`） | R0 | 免费 | `ModEventRouter`（宿主事件总线旁路投影） | 投递合并 60/min；payload 白名单最小化 | `ModEventBus.on(name, fn)` |
| 9 | `log:write` | 免费 | `log:write` | 无 | R0 | 免费 | `ModLogApi` → `OgLAppLog`（`source=mod:<id>`）+ 脱敏 | 120 行/min，单行 ≤ 8 KB | `log.info/warn/error` |
| 10 | `settings:own` | 免费 | `settings:own` | 无（仅 manifest 声明的 key） | R0 | 免费 | 宿主设置存储（mod 命名空间） | 写 30/min；值类型按 schema | `ModSettingsApi.read/write` |
| 11 | `issue:write(owner/repo)`（或 `owner/*`） | **M2** | `issue:write` | `owner/repo` · `owner/*` | **R3** | 首次表（danger）+ 逐次确认 | `gh_api_issues` 写（评论/关闭/改标签/新建 issue） | 10/min；每次确认；`owner/*` 需 danger 二次确认 | `createComment()`, `setLabels()`, `close()`, `createIssue()` |
| 12 | `repo:write(owner/repo)`（或 `owner/*`） | **M2** | `repo:write` | `owner/repo` · `owner/*` | **R3** | 首次表（danger）+ 逐次确认 | `gh_api_repos` 写（star/unstar、分支、提交文件） | 10/min；每次确认 | `star()`, `unstar()`, `createBranch()`, `commitFile()` |
| 13 | `ui:page` | **M3** | `ui:page` | 无 | R2 | 首次表（启用页面时确认） | 宿主路由注册、页面生命周期、错误占位 | ≤ 3 个页面/Mod；构建 ≤ 16 ms 超时看门狗告警 | `ctx.push/pop`, `ModPage` |
| 14 | `ui:slot:repo.tab` 等（每条 slot 单独授权） | **M3** | `ui:slot` | `repo.tab` · `bottomNav.more` · `settings.section` · `discover.category` · `appbar.action` · `command.palette` | R2 | 首次表逐 slot 勾选 | `ModHostFacade` → 宿主 slot 容器 | 每 slot 每 Mod ≤ 1 个入口；每页 ≤ 2 个 slot | `contributes.pages[].slots` |
| 15 | `net:proxy:api.github.com`（示例；每个 host 一条） | **M4** | `net:proxy` | 单个精确主机名（仅公网、仅 ASCII、无端口、无通配） | R2 | 首次表 + 每会话首次调用确认 | base 网络新增「只读代理」：白名单 + **钉 IP** + 无凭证 + 禁跨主机重定向 + 5 s 超时 | **20/min，burst 5**；单响应 ≤ 512 KB；≤ 2 个 host/Mod；仅 GET/HEAD | `ModNetApi.httpGet(url, headers?)` |
| 16 | `fs:moddir` | **M4** | `fs:moddir` | 无（隐含 `mods/<modId>/files/`） | R1 | 首次表勾选 | base 磁盘（复用 `path_rules` 字符集 + canonicalize 前缀校验） | **5 MB / 500 文件**（升到 20 MB 需重新确认）；读 60/min 写 30/min | `ModFileApi.read/write/list/delete` |
| 17 | `clipboard:write` ★ | **M4** | `clipboard:write` | 无 | R2 | 首次表 + **每次写入宿主确认条** | `clipboard_x`（经宿主端口）；写入前过 `token_scanner` | 3/min；单次 ≤ 4 KB | `ModClipboardApi.write(text)` |

**★ 对 §6.2 的两处增量建议（本规范提出，合并时需同步 ARCHITECTURE_REORG_PLAN §6.2 表）**

1. 新增 `clipboard:write`（M4 · R2）：§6.2 已写「剪贴板只写」，但原表把它并在 M4 概述里，没有独立权限串与确认机制；建议独立成权限串，便于逐条授权与限频。
2. 把 `event:subscribe` / `log:write` / `settings:own` 明确写为「免费但仍登记」的 R0 能力：避免实现时把「免费」误读为「不鉴权」，也能让 `perm_audit` 对「每个 contract 方法都有归属」做 100% 覆盖。

**Slot 白名单（目录内枚举；新增 slot 属契约改动，走 `apiVersion` 规则）**

```
repo.tab           仓库页新 Tab（scope=repo，host 以路由里 repoId 为准，不信 ctx.args）
bottomNav.more     底栏「更多」页列表项
settings.section   设置子页
discover.category  发现页分类
appbar.action      顶栏动作（最多 1 个/页，带 〔Mod〕 徽标）
command.palette    命令面板条目
```

**永不可授予的能力（目录里根本不存在，出现即装载失败 `OGL-MOD-102`）**

| 域 | 永不开放的东西 | 原因 |
|---|---|---|
| `token:*` / `auth:*` / `session:*` | token 明文、刷新令牌、OAuth state、cookie、secure storage 句柄 | A1；contract 里没有入口 |
| `gh:raw` / `http:*`（任意 URL） | 绕过白名单的裸 HTTP、任意方法/主机 | T-02/T-03 |
| `system:*` | `permission_handler` 请求、打开系统设置、改系统设置 | §5；系统权限只由宿主申请 |
| `saf:*` | SAF tree URI 读写、选择目录 | 用户文件边界由宿主 picker 独占 |
| `fs:*`（除 `fs:moddir`） | 任意路径、下载目录、日志目录、其他 Mod 目录 | T-05 |
| `kv:host` / `settings:host` | 宿主设置 KV、其他 Mod 的 KV | A5 |
| `process:*` / `navigator:*` / `context:*` | 启动进程、拿 `BuildContext` / `Navigator` / `Overlay` | T-10、T-20 |
| `kernel:*` / `boot:*` / `sign:*` | 启动链、模块注册、桥注册、签名材料 | A9；内核永不开放 |
| `clipboard:read` | 读剪贴板 | T-15（v1 不提供；未来如提供须 R3 + 每次确认 + token 扫描） |
| `audio:*` / `camera:*` / `location:*` / `contacts:*` | 任何设备传感器/通讯录 | 不在 M0–M4；`platform/` 门面不向 Mod 开放 |

### 3.6 层级（M0–M4）× 权限 × 架构层 对照

| 层级 | 对应架构层 | 权限级别 | 权限串（本规范目录） | 网关裁决点 |
|---|---|---|---|---|
| **M0 声明式** | surface（只读装配） | 0：无运行时权限 | 无（`contributes` schema，不执行代码） | 装载期校验 + slot/命令归属校验（`OGL-MOD-601`） |
| **M1 逻辑** | domain（经 contract 代理） | 1：只读域能力 + 自己的 KV + 通知 + 后台 | `account:read` `repo:read(...)` `issue:read(...)` `search:read(*)` `storage:kv` `notify` `task:background` `event:subscribe` `log:write` `settings:own` | 每请求：token + scope + 限流 |
| **M2 写入** | domain（受控写） | 2：受控写 | `issue:write(...)` `repo:write(...)` | 每请求 + 每次二次确认（R3）+ 写前审计 |
| **M3 页面** | surface（受控 UI） | 3：UI 扩展 | `ui:page` `ui:slot:<slot-id>` | 注册期（slot 白名单）+ 渲染期（宿主 chrome 包裹） |
| **M4 底座** | base（仅代理） | 4：底座代理 | `net:proxy:<host>` `fs:moddir` `clipboard:write` | 每请求（主机/路径规范化 + 钉 IP / canonicalize） |
| **禁止：内核** | kernel / boot / 凭据 | — | 不存在 | — |

**层级只升不越**：manifest 声明 `level:"M1"` 却申请 `issue:write` → 装载拒绝（`OGL-MOD-102`）；声明 `level:"M4"` 不代表自动拿到 M4 全部权限，仍需逐条授权；`level` 是上限，不是授予。

### 3.7 权限串不是能力授权 token

- manifest 里的权限串只是**声明**；授权记录（grant）才是**授予**；运行时 `PermToken` 才是**可用的能力快照**。
- 三者不一致时，以更严格者为准（声明 ⊇ 授权 ⊇ token）。
- 用户可以在确认表里对任何一条「收窄或取消勾选」；被取消的权限对应的 contract 方法仍然存在（Mod 代码可调），但网关会返回 `not_granted` —— Mod 应当通过 `ctx.api` 暴露的「可调用性」做优雅退化（`ctx.has('repo:read')` 为 false 时隐藏入口，不是伪装报错）。

---

## 4. 决策与执行

### 4.1 决策流水线（fail-closed，每请求 10 步）

`ModPermGateway.authorize(PermRequest)` 是**唯一**裁决入口（I2）。全部步骤要么返回 `PermAllow`，要么返回 `PermConfirmNeeded` / `PermDeny`；**任何一步异常 → `PermDeny(internalError)`**（I1）。

```
 authorize(req)
   │
   ├─ 0  通道绑定    channelId ∈ _channels ?           否 → deny(unknownChannel)         [不审计，防伪造洪水]
   ├─ 1  目录登记    catalog[req.capability] != null ?  否 → deny(unknownCapability)     OGL-MOD-201
   ├─ 2  模块状态    channel.state == enabled ?         否 → deny(notEnabled)            OGL-MOD-202
   ├─ 3  令牌存在    channel.token != null ?            否 → deny(notGranted)            OGL-MOD-202
   ├─ 4  令牌新鲜    token.epoch == epoch &&           否 → deny(staleGrant)            OGL-MOD-204
   │                token.manifestHash == artifact.hash &&
   │                token.apiVersion == contract.apiVersion &&
   │                token.accountId == currentAccount   （账号不匹配 → deny(accountMismatch)）
   ├─ 5  能力在快照  token.perms[capability] != null ?   否 → deny(notGranted)            OGL-MOD-202
   ├─ 6  范围覆盖    scopeCovers(grantScope, target) ?   否 → deny(outOfScope)            OGL-MOD-203
   ├─ 7  风险闸门    risk == R3 且无有效确认nonce ?      是 → 走确认流程（§4.4）→ ConfirmNeeded / deny(confirmFlood)
   │                （R2 首次会话确认同理，见 §4.4.5）
   ├─ 8  限流/配额   limits.tryAcquire(channel, perm) ?  否 → deny(rateLimited|quotaExceeded|busy) OGL-MOD-301/303/304
   ├─ 9  预约执行    inflight++ ; deadline = now + timeout ; 超时由 endpoint 计时归还没收
   ├─ 10 写前审计    risk >= R3 → audit.writeAhead(allow) ; 失败 → deny(auditUnavailable) OGL-MOD-306
   │                risk <= R2 → audit 采样（不阻塞）
   └─▶   PermAllow(decisionId, grantId, deadline)
```

**执行端约束**
- `HostCapabilityImpl` 的每个方法第一个参数都是 `PermAllow`（构造器库私有）；endpoint 是唯一持有点。**未拿到 `PermAllow` 写不出调用**（编译期）。
- 超时/取消：`PermAllow.deadline` 到期由 endpoint 置 `expired`；宿主实现的异步结果回来时若已过期 → 丢弃结果、`audit.lateResult`，不投递给 Mod。
- 结果复核：远端写完成后再次校验 `token.epoch`（I6 / T-19），不一致则只记录、不把结果给 Mod（页面已被撤销销毁）。

### 4.2 令牌（`PermToken`）与请求类型

**令牌永远是宿主内存对象**（I8）。Mod 从未拿过它：Mod 只有 `SendPort`；token 在 `ModRpcEndpoint` 用 `channelId` 查表得到。

```dart
// lib/mod/perm/mod_perm_token.dart（宿主内部；不导出到 contract）
final class PermToken {
  PermToken._({
    required this.grantId,
    required this.modId,
    required this.manifestHash,
    required this.apiVersion,
    required this.permSnapshotHash,
    required this.epoch,
    required this.level,
    required this.issuedAt,
    required this.expiresAt,
    required this.perms,
    required this.accountId,
  });

  final String grantId;           // 随机 128-bit，base64url；审计只写前 8 位
  final String modId;             // 宿主注册表里的 id（不是消息里自报的）
  final String manifestHash;      // sha256(mod.json 规范化字节) —— 换包即失效
  final int apiVersion;           // contract 主版本
  final String permSnapshotHash;  // sha256(规范化排序后的授权权限串表) —— 改授权即失效
  final int epoch;                // 全局授权代次；任何撤销/账号切换/改授权都 ++
  final ModLevel level;           // manifest 声明层级（上限）
  final DateTime issuedAt;
  final DateTime? expiresAt;      // null = 随 manifest/撤销失效；会话级授权则 = 本次会话结束
  final Map<String, PermScope> perms; // capability → 授予范围（同 capability 多 scope 合并为最宽一条）
  final String? accountId;        // 账号绑定；null = 与账号无关（如纯 UI Mod）

  bool get isExpired => expiresAt != null && DateTime.now().isAfter(expiresAt!);
}
```

```dart
// lib/mod/perm/mod_perm_types.dart
final class PermRequest {
  const PermRequest({
    required this.channelId,
    required this.method,       // contract 方法全名，如 'repo.readFile'
    required this.capability,   // ★ 由 MethodTable 给出；Mod 不能自报
    required this.target,       // ★ 宿主从 args 解析并规范化的目标（RepoRef/OwnerRef/HostRef/SlotRef/NoTarget）
    required this.argsDigest,   // sha256(method + '\n' + canonicalJson(args))，用于绑定确认
    required this.argBytes,     // 估算入参字节（限流/上限用）
    required this.riskFloor,    // 方法级最低风险（目录里同一 capability 的不同方法可更高，如 createIssue）
  });

  final int channelId;
  final String method;
  final String capability;
  final PermTarget target;
  final String argsDigest;
  final int argBytes;
  final RiskLevel riskFloor;
}

sealed class PermDecision {
  const PermDecision();
}

final class PermAllow extends PermDecision {         // 构造器库私有（_），只有 gateway 能造
  PermAllow._({required this.decisionId, required this.grantId, required this.deadline, required this.auditSeq});
  final String decisionId;
  final String grantId;
  final DateTime deadline;
  final int auditSeq;          // 审计序号（写前通过时为预留序号）
}

final class PermConfirmNeeded extends PermDecision {
  const PermConfirmNeeded({required this.confirmId, required this.prompt, required this.ttl});
  final String confirmId;
  final ConfirmPrompt prompt;
  final Duration ttl;
}

final class PermDeny extends PermDecision {
  const PermDeny({required this.reason, this.retryAfter, this.auditSeq});
  final PermDenyReason reason;
  final Duration? retryAfter;
  final int? auditSeq;
}
```

**内部令牌注册表（宿主侧）**

```dart
class TokenRegistry {
  final Map<int, _Channel> _channels = <int, _Channel>{}; // channelId → (modId, artifact, state, token)
  int _next = 1;
  int bind(String modId, ModArtifact artifact);           // 只在 Isolate.spawn 前调用；返回 channelId
  PermToken? tokenOf(int channelId);
  void unbind(int channelId);
  void invalidateMod(String modId);                       // 撤销：清 token、取消 in-flight
  void invalidateAll();                                   // epoch++ 后全量失效
}
```

**`PermDenyReason`（回给 Mod 的错误码，稳定枚举；不含内部细节）**

```
unknownChannel | notEnabled | unknownCapability | notGranted | outOfScope | staleGrant
accountMismatch | confirmDenied | confirmTimeout | confirmFlood
rateLimited | quotaExceeded | busy | timeout | responseTooLarge | invalidArgs
hostNotAllowed | privateAddress | redirectBlocked | tlsFailed | pathRejected
auditUnavailable | internalError
```

> 对 Mod 的文案只给「可行动」的原因（如 `outOfScope`、`rateLimited(retryAfter)`），**不**回显白名单之外的判定细节（如内部 IP、其他 Mod 的 id）。详细判定只进宿主审计/诊断。

### 4.3 授权生命周期

#### 4.3.1 状态机

```
                 install（校验 manifest / 权限 ⊆ 目录 / minLevel ≤ level）
                     │ 失败 → 拒绝装载 (OGL-MOD-102)，不落任何记录
                     ▼
   ┌──────────► installed ──(用户点启用或首次启动)──► consent_pending
   │                ▲                                     │ 用户确认
   │                │                                     ▼
   │             uninstalled ◄──(卸载：删 grant/KV/files/log/audit 索引)── active ◄──┐
   │                                                          │  │                  │
   │                                                          │  ├─ 用户停用 ──► disabled ──(启用: diff→consent)
   │                                                          │  ├─ 撤销全部/部分 ──► 更新 grant，epoch++（仍 active，令牌收窄）
   │                                                          │  ├─ 会话结束（session 授权）──► installed（grant 清空）
   │                                                          │  └─ 权限升级请求 / manifest 变更 ──► consent_pending（diff）
   │                                                          ▼
   └────────────────────────────── quarantined ◄── 10 分钟内 3 次崩溃 / 心跳 30s 缺失（OGL-MOD-106）
                                     │ 用户手动「恢复」→ consent_pending
```

#### 4.3.2 首次确认表

`ModHost.enable(modId)` 的流程：

1. `ModLoader` 读 `.oglmod` → `ModArtifact{modId, version, manifest, manifestHash, level}`；manifest 的 `permissions` 经 `grammar.normalizeAll()`；任何一条解析失败、未登记、`minLevel > level` → **拒绝装载**（不是运行时 deny）。
2. 计算 diff：`added` / `kept` / `removed` 相对上次 `GrantRecord`。
3. 宿主渲染确认表（**宿主 i18n 文案**，不是 Mod 提供）：

```
┌─────────────────────────────────────────────┐
│  〔Mod〕依赖图 · v1.0.2 · 未签名                │
│                                             │
│  它将获得以下权限（勾选即授予，可逐条取消）：      │
│  ☑ 读取你可见的仓库内容                          │
│     范围：octo-org 下全部仓库（含私有）  [收窄]    │
│  ☑ 读取议题与评论（公开仓库）                     │
│  ☑ 在设备上保存 1 MB 以内的数据                   │
│  ☐ 在 octo-org 的仓库里创建/修改议题   ⚠ 写入      │
│     每次写入前都会再次询问你                       │
│                                             │
│  生效方式： ○ 仅本次运行   ● 保持到撤销或更新       │
│  [取消]                        [授予所选权限]  │
└─────────────────────────────────────────────┘
```

4. 授权结果写 `GrantRecord`（`mods/grants/<modId>.json`，宿主私有目录，Mod 不可达）：

```json
{
  "v": 1,
  "modId": "com.example.depgraph",
  "manifestHash": "sha256:9f2c…",
  "apiVersion": 1,
  "level": "M3",
  "accountId": "octo-org-user",
  "grants": [
    {"perm": "repo:read(octo-org/*)", "risk": "R1", "grantedAt": "2026-12-22T10:00:00Z", "mode": "persistent"},
    {"perm": "storage:kv", "risk": "R1", "grantedAt": "2026-12-22T10:00:00Z", "mode": "session"},
    {"perm": "ui:slot:repo.tab", "risk": "R2", "grantedAt": "2026-12-22T10:00:00Z", "mode": "persistent"}
  ],
  "revoked": ["issue:write(octo-org/*)"],
  "updatedAt": "2026-12-22T10:00:00Z"
}
```

   注意字段：`mode` 逐条（R2/R3 默认 `session`，用户可选 `persistent`；R0/R1 默认 `persistent`）；`revoked` 记录「manifest 声明过但用户拒绝/撤销」的项，避免每次启用都重新弹同一条。
5. `issueToken(modId, artifact, grant)`：算 `permSnapshotHash`、读 `epoch`、建 `PermToken`、`TokenRegistry` 挂到 channel 上（spawn 之后、首个 RPC 之前）。
6. `audit.grant(...)`、`diagnostics.info(tag:'MOD', code:'OGL-MOD-104')`。

#### 4.3.3 增量授权 / 收窄 / 撤销

| 动作 | 触发 | 结果 |
|---|---|---|
| **增量授权** | 用户在设置页对某条被取消的权限重新勾选；或 Mod 新版本 manifest 新增权限；或 Mod 运行时经宿主 UI 发起 `requestPermission`（宿主渲染的引导卡片，非 Mod 自绘） | 走同一次确认表（只列差异）；通过 → `GrantStore` 追加 → `permEpoch++` → 旧 token 作废 → 新 token；`audit.grant(delta)` |
| **收窄** | 确认表里点「收窄」：`owner/*` → `owner/repo`；`*` → `owner/*` | 新 grant 覆盖旧的同 capability 记录（最窄生效）；`permSnapshotHash` 变化 → epoch++ → 新 token |
| **撤销（单条）** | 设置页开关 | grant 移除 → `epoch++` → `invalidateMod`（取消 in-flight）→ 事件 `onPermissionChanged`（只带剩余权限名）→ `OGL-MOD-209` |
| **撤销（全部）** | 设置页「全部撤销」/ 停用 | 同一路径，清空授权集；停用同时 kill Isolate、清 slot 注册、清通知 |
| **过期** | session 模式：应用进程结束（会话边界）即失效，下次启动 `consent_pending`；`expiresAt` 模式：定时器到点 → `invalidateMod` | 与撤销同路径；`OGL-MOD-204` 由下次调用触发 |
| **manifest/版本变更** | 包替换、版本号或 `permissions` 变更 | `manifestHash` 变化 → 旧 token 立即失效 → 重新走 diff 确认（`OGL-MOD-108`）；`permissions` 未变且签名可信（v2）时可预设「保留」但仍显示一次确认 |
| **账号切换** | `gh_auth` 登录/登出/切换 | `onAccountSwitch` → `permEpoch++` → 账号绑定（`accountId != null`）的授权全部失效 → 需要重新确认；`accountId == null` 的纯 UI/读公开仓能力也因 epoch 变化重签一次（不重新弹窗，只在 `active` 下自动重签同一份 grant） |
| **卸载** | 用户卸载 | 删除：grant 文件、KV 命名空间、`mods/<modId>/files`、Mod 日志前缀、审计索引项、slot 注册；`OGL-MOD-105`（若由用户停用） |

#### 4.3.4 epoch 的粒度

- `_epoch` 是**宿主全局单调递增整数**（进程内）；撤销只影响某 Mod 时也自增（向后兼容，实现简单、无「按 Mod 的过期表」）。
- 次优优化（可选）：`epoch` 按 per-mod 维护；但**正确性不依赖它**，v1 用全局整数即可。全局 epoch 的代价是「撤销 A 会让 B 的 token 换发」——B 的换发在同一事务里完成（`reissueAll`），对调用方无感，只多一次哈希计算。

### 4.4 运行时二次确认

#### 4.4.1 确认提示（宿主构造，Mod 不可定制）

```dart
// lib/mod/perm/mod_perm_confirm.dart
final class ConfirmPrompt {
  const ConfirmPrompt({
    required this.modId,
    required this.modName,
    required this.modVersion,
    required this.permission,     // 原文，如 issue:write(octo-org/*)
    required this.risk,
    required this.actionLine,     // 宿主 i18n：'在 octo-org/dep-graph #12 发表评论'
    required this.preview,        // 可选：正文摘要（去控制字符、截断 80 字、单行）
    required this.scopeLabel,     // 宿主 i18n：'octo-org/dep-graph'
  });
  final String modId, modName, modVersion, permission, actionLine, scopeLabel;
  final RiskLevel risk;
  final String? preview;
}

abstract interface class ModConfirmPort {
  /// 由 surface 注入（main.dart 里接 `ogLConfirm(danger: true)`）；
  /// 返回 true=允许本次；false=拒绝；null=关闭/超时（按拒绝处理）。
  Future<bool?> confirm(ConfirmPrompt prompt);
}
```

**硬规则**
- 确认对话框**必须**由宿主渲染；Mod 无法传 title / 按钮文字 / 预填内容（`preview` 也经宿主截断与去控制字符，防止用换行/ANSI 伪造界面）。
- 不在确认框里放「不要再问」之外的可点击链接；「本次运行内允许此仓库的此类操作」只是**会话级**（进程内）豁免，落 `grant.sessionBypass`，不写盘、不跨进程。
- 批处理：一次用户手势触发的多条写请求，宿主可合并成一个确认（列表 ≤ 5 项，超出则拆成多次手势）。**Mod 不能主动把 N 次确认拆开或合并**——确认频次按 Mod 计。

#### 4.4.2 nonce 与防重放

```
confirmId:   'cf_' + 128bit 随机；宿主内存表；TTL 45s；一次性
bind:        (channelId, method, argsDigest, epoch, permSnapshotHash)
```

- 用户在 TTL 内点「允许」→ 生成 `nonce = (confirmId, argsDigest, epoch, permSnapshotHash)`，**只对同一条请求有效**。
- endpoint 拿到 `PermConfirmNeeded` 后：`final ok = await confirmPort.confirm(prompt)` → `gateway.resolveConfirm(confirmId, approved: ok)` → 若 ok，`gateway.authorize(sameRequest)` 重试一次（此时命中 nonce，跳回步骤 7 之后）；若仍不通过 → `PermDeny(confirmDenied)`。
- 重放/改参：`argsDigest` 不同 → nonce 不匹配 → 重新确认（或 `confirmDenied`）；同一 `confirmId` 第二次 → `confirmDenied`（`OGL-MOD-205` 计数）。
- 撤销/账号切换使 `epoch` 变化 → 所有 pending 确认作废。

#### 4.4.3 确认风暴防护

| 规则 | 值 | 越限行为 |
|---|---|---|
| 单 Mod 发起确认 | 1 次 / 5 s，≤ 5 次 / min | 返回 `confirmFlood` → `PermDeny(confirmFlood)`；`OGL-MOD-207`；`ModPermGuard` 门禁 `OGL-MOD-G04` |
| 单 Mod pending 确认 | ≤ 1（新请求覆盖旧的为「拒绝」） | 旧确认 `confirmTimeout` |
| 单次会话被用户拒绝连续 3 次 | 暂停该 Mod 的确认请求 10 分钟（只自动拒绝，不弹窗） | `OGL-MOD-207` + 通知中心「〔Mod名〕多次请求被拒，已暂停其请求」 |
| 全应用确认提示（所有 Mod + 宿主） | ≤ 3 / min | 排队，超时 → 拒绝 |

#### 4.4.4 确认与用户意图分离

- 确认是「**这一次**」的授权，不改变 grant；不写回 `grants/<id>.json`（除 `sessionBypass`）。
- 用户拒绝：`PermDeny(confirmDenied)`，Mod 可捕获并展示自己的失败态（不得重试超过 1 次；重试同样受频次约束）。
- 确认通过后的执行失败（网络/冲突）：不影响授权，写后审计记 `result:"error", errorClass:"network|conflict"`。

#### 4.4.5 R2 的「每会话首次」确认

- `net:proxy`：首次调用每会话一次确认（同一 host 不重复）；`ui:page` / `ui:slot`：在启用/注册时确认一次（不逐次）；`task:background`：启用时确认一次；`clipboard:write`：**每次**写入一条宿主确认条（非弹窗）。
- 会话级确认的结果只存内存（`grant.sessionConfirmed`），进程结束即清。

### 4.5 限流、配额、超时与并发

**默认值（`ModDefaults`，可由宿主设置页在允许范围内收紧，不可放宽超过硬顶）**

| 维度 | 默认 | 硬顶 | 越限结果 / 事件码 |
|---|---|---|---|
| 单请求超时 | 5 s（下载类另设 30 s，M4 不提供下载） | 30 s | `timeout` · `OGL-MOD-302` |
| 单 Mod in-flight | 4 | 8 | `busy`（retryAfter 1 s）· `OGL-MOD-304` |
| 入参字节 | 64 KB | 256 KB | `invalidArgs` |
| 单响应字节 | 512 KB | 2 MB | `responseTooLarge` · `OGL-MOD-305` |
| `repo:read` / `issue:read` | 60/min，burst 10 | 120/min | `rateLimited` |
| `search:read` | 10/min，burst 3 | 20/min | `rateLimited`（优先读宿主缓存） |
| `issue:write` / `repo:write` | 10/min | 20/min | `rateLimited` |
| `net:proxy` | 20/min，burst 5 | 30/min | `rateLimited` · `OGL-MOD-301` |
| `notify` | 1/min，20/天 | 5/min | 丢弃 + `OGL-MOD-301` |
| `storage:kv` 容量 | 1 MB / 2000 key / 64 KB·value | 1 MB（不自动扩） | `quotaExceeded` · `OGL-MOD-303` |
| `storage:kv` 写频 | 60/min | 200/min | `rateLimited` |
| `fs:moddir` 容量 | 5 MB / 500 文件 | 20 MB（确认后） | `quotaExceeded` |
| `task:background` | 最短 5 min、144 次/天、单次 ≤ 10 s | — | 跳过 + `OGL-MOD-702` |
| 确认提示 | 5/min | 10/min | `confirmFlood` · `OGL-MOD-207` |
| 事件投递 | 60/min（合并） | — | 丢弃并合并 |
| Mod 日志 | 120 行/min，8 KB/行 | 200/min | 丢弃并计数 |
| RPC 入站（任意方法） | 120/min | 240/min | 直接拒绝（不审计单条）· `OGL-MOD-301` |
| 崩溃 | 10 分钟内 3 次 | — | `quarantined` · `OGL-MOD-106` |
| 心跳缺失 | 15 s 标记 `unresponsive` | 30 s `Isolate.kill` | `quarantined` |

**实现要点**
- 令牌桶按 `(channelId, capability)` 计；全局桶按 Mod 计（总 RPC 上限）。窗口用 `MonotonicClock`（注入），单测可推进。
- `retryAfter` 永远回给 Mod（便于 Mod 退避），但不暴露内部桶参数。
- 响应大小在**序列化时**检查（先量长度，不把巨大对象构建完再量），超限 → 不投递。
- 配额预检：KV `put` 在写入前算 `used - oldValue + newValue > limit`，是 → 直接拒绝，**不做「先写后删」的临时超限**。

### 4.6 超时、取消与失败隔离

- 超时由 endpoint 用 `Timer`（注入的 clock）计时；到期 `PermAllow.expire()`；宿主实现抛 `PermExpired` 时结果丢弃。
- 取消：Mod 发 `cancel(requestId)`；用户离开 Mod 页面（`ui:page` scope）→ 宿主取消该页面发起的全部 pending；撤销 → 取消该 Mod 全部 pending。
- 异常：`HostCapabilityImpl` 的异常在 endpoint 捕获、脱敏为 `internalError` / `hostRejected` 回 Mod；原始异常进 `OgLAppLog.failure`（脱敏）与诊断，不进入 Mod 消息（防止宿主内部路径/堆栈泄漏）。
- 崩溃隔离：见 §4.5 表与 §2.7。

### 4.7 审计日志格式

**位置**：`<appSupport>/mods/audit/<YYYY-MM-DD>.jsonl`（宿主私有目录；Mod 无读取路径）
**写入者**：只有 `ModAuditSink`（宿主）；`ModPermGateway` 通过端口调用。
**格式**：每行一个 JSON 对象（JSON Lines），UTF-8，`\n` 结束；字段顺序固定（便于 diff 与人工比对）。

| 字段 | 类型 | 必填 | 说明 |
|---|---|---|---|
| `v` | int | ✔ | 格式版本 = 1 |
| `seq` | int | ✔ | 进程内单调序号（写前审计预留，写后补齐 `result` 另起一行 `audit.writeResult`） |
| `ts` | string | ✔ | ISO-8601 UTC（毫秒） |
| `event` | string | ✔ | `grant` / `revoke` / `allow` / `deny` / `confirm` / `quota` / `writeAhead` / `writeResult` |
| `decisionId` | string | 条件 | allow/deny 的关联 id（`d_` + 12 hex） |
| `modId` | string | ✔ | 宿主注册表里的 id |
| `modVersion` | string | ✔ | |
| `manifestHash` | string | ✔ | 前 12 位 |
| `apiVersion` | int | ✔ | |
| `level` | string | ✔ | `M0`…`M4` |
| `capability` | string | 条件 | 如 `issue:write` |
| `perm` | string | 条件 | 原文权限串（grant/revoke/deny(outOfScope)） |
| `scope` | string | 条件 | 授予范围串 |
| `target` | string | 条件 | 规范化目标：`octo-org/dep-graph` / `octo-org` / `api.github.com` / `repo.tab`（**不含** URL 查询串、文件绝对路径） |
| `method` | string | 条件 | `issue.createComment` |
| `argsDigest` | string | 条件 | 前 8 位（**不落 args 原文**） |
| `risk` | string | 条件 | R0–R3 |
| `result` | string | 条件 | `allow` / `deny` / `error` |
| `reason` | string | 条件 | `PermDenyReason.name` |
| `confirm` | string | 条件 | `user` / `session` / `denied` / `timeout` |
| `latencyMs` | int | 条件 | 宿主实现耗时（写后/读 allow） |
| `bytesOut` | int | 条件 | 响应字节数（截断值） |
| `account` | string | 条件 | `sha256(accountId)` 前 8 位（不写 login 明文） |
| `epoch` | int | ✔ | |
| `grantId8` | string | 条件 | grantId 前 8 位（**不写全量**） |
| `app` | string | ✔ | 应用版本（如 `27.2.0`） |

**示例行**

```json
{"v":1,"seq":10482,"ts":"2026-12-22T10:03:11.482Z","event":"writeAhead","decisionId":"d_3f9a1c02","modId":"com.example.depgraph","modVersion":"1.0.2","manifestHash":"9f2c1a5b8e30","apiVersion":1,"level":"M3","capability":"issue:write","perm":"issue:write(octo-org/*)","scope":"octo-org/*","target":"octo-org/dep-graph","method":"issue.createComment","argsDigest":"a41d9e77","risk":"R3","confirm":"user","account":"5c1e9b02","epoch":18,"grantId8":"7b2d0e11","app":"27.2.0"}
{"v":1,"seq":10483,"ts":"2026-12-22T10:03:11.731Z","event":"writeResult","decisionId":"d_3f9a1c02","modId":"com.example.depgraph","modVersion":"1.0.2","manifestHash":"9f2c1a5b8e30","apiVersion":1,"level":"M3","capability":"issue:write","target":"octo-org/dep-graph","method":"issue.createComment","result":"allow","latencyMs":247,"bytesOut":412,"account":"5c1e9b02","epoch":18,"grantId8":"7b2d0e11","app":"27.2.0"}
{"v":1,"seq":10490,"ts":"2026-12-22T10:04:02.015Z","event":"deny","decisionId":"d_91c4ea55","modId":"com.example.depgraph","modVersion":"1.0.2","manifestHash":"9f2c1a5b8e30","apiVersion":1,"level":"M3","capability":"repo:read","perm":"repo:read(octo-org/*)","scope":"octo-org/*","target":"other-org/private-repo","method":"repo.readFile","argsDigest":"77c0b1aa","risk":"R1","result":"deny","reason":"outOfScope","account":"5c1e9b02","epoch":18,"grantId8":"7b2d0e11","app":"27.2.0"}
```

**规则**
1. **只追加**：打开用追加模式；审计文件不在 Mod 可写路径内（I8/§1 T-17）。
2. **不落原文**：不写 args、不写响应体、不写绝对路径、不写 token（I8）；`account` 用哈希；URL 只写 host。
3. **写前审计（write-ahead）**：`risk == R3` 且 `event == allow` 时，先写 `writeAhead` 行（含 `confirm`）再 dispatch；写入失败 → `PermDeny(auditUnavailable)`（`OGL-MOD-306`），**不执行**（I10）。
4. **读操作采样**：`risk ≤ R1` 的 allow 按 1/32 采样（可配）；deny 全记（按 `(modId, reason)` 10 s 去重，避免日志洪水，去重只丢重复行、不改变计数——计数在 `ModPermGuard` 里）。
5. **轮转**：按天分文件；单文件 ≤ 4 MB（超限当日内滚动 `-2.jsonl`）；保留 14 天；启动时清理过期文件；清理失败不阻塞启动但 `OGL-MOD-306` 告警。
6. **导出**：设置 → Mod → 审计 → 选择日期范围 → 经 SAF 导出（宿主 picker）；导出内容同样脱敏（无新泄漏面）。
7. **崩溃一致性**：`writeAhead` 行 `\n` 后 `flush`（不是每次 `fsync`，移动端权衡）；崩溃后可能出现「有 writeAhead 无 writeResult」——语义是「已授权发出，结果未知」，这是可接受的审计语义。

---

## 5. 平台侧权限配合（宿主代持，Mod 永不直触）

### 5.1 总原则

1. **系统权限只归宿主**：Android 运行时权限、特殊权限（所有文件访问）、SAF 目录授权、通知权限、剪贴板都**不向 Mod 暴露任何 API**；`OgLPermissionGateway`（`surface/controller/permissions.dart`）只被宿主页面调用，Mod 无法 import、也没有注入点。
2. **能力 ≠ 系统权限**：`net:proxy:<host>` 不是 `INTERNET` 权限的转发（`INTERNET` 是 manifest 固有、Mod 没有自己的 manifest）；`notify` 不是 `POST_NOTIFICATIONS` 的转发（Mod 的通知由宿主代发）。网关裁决的是「宿主愿不愿意替 Mod 做这件事」，系统权限是宿主自己愿不愿意做、能不能做。
3. **需要系统权限的能力，在宿主侧缺权限时降级而非放行**：如通知权限未授 → `notify` 退回 `OgLNoticeCenter`（应用内），不弹系统通知；返回成功但 `delivered:"in_app"`。
4. **用户手势（user gesture）必须由宿主捕获**：Mod 无法伪造「用户点了按钮」。凡是需要用户手势的宿主操作（SAF picker、剪贴板写入提示、外链打开、系统权限申请）只能由宿主 UI 回调触发，Mod 的 RPC 只能**请求宿主展示**该入口。

### 5.2 映射表

| 平台能力 / 权限 | Android 侧（宿主 manifest / 运行时） | 宿主代持者（现有模块） | Mod 可达路径 | 网关裁决点 | 事件码 |
|---|---|---|---|---|---|
| 网络访问 | `INTERNET`（固有）；`ACCESS_NETWORK_STATE`（可选） | `base/net`（`net_bridge`、`io_net_transport`、`net_dns`、`net_sensitive`、`net_read_cache`） | 仅 `net:proxy:<host>` → 宿主只读代理（新 `net_proxy.dart`，§5.3） | host 白名单 + 私网拒绝 + 钉 IP + 剥凭证 + 禁重定向 | `OGL-MOD-401`…`407` |
| 通知 | `POST_NOTIFICATIONS`（Android 13+ 运行时） | `OgLSystemNotifier` + `OgLNoticeCenter`（`surface/controller/system_notifier.dart`） | 仅 `notify` | 1/min、标题前缀、正文过滤、降级通知中心 | `OGL-MOD-301` |
| 存储（公共目录 / 下载） | `MANAGE_EXTERNAL_STORAGE`（特殊页）/ 传统存储（≤ API 22）/ 应用私有目录 | `OgLAppDirs`、`OgLStorage`、`OgLSaf`（`base/disk`） | 不开放；Mod 只有 `fs:moddir`（应用私有目录内） | 路径规范化 + 前缀校验 + 配额 | `OGL-MOD-501`…`504` |
| SAF 目录授权 | `ACTION_OPEN_DOCUMENT_TREE`（用户手势） | `OgLSaf.pickDirectory()` / `setSafTreeUri`（`og_l_storage_saf_io.dart`） | **不可达**；导入导出由宿主页面发起，宿主把字节写入/读出 `fs:moddir` | 宿主能力实现里做；Mod 只看到文件（`fs:moddir`） | `OGL-MOD-501` |
| 剪贴板 | 无系统权限（Android 10+ 读受限） | `clipboard_x.dart`（`ogLCopyText`） | 仅 `clipboard:write`（只写） | 每次写入宿主确认条 + `token_scanner` 扫描 + 3/min | `OGL-MOD-604` |
| 打开外链 | 无 | `link_opener.dart`（`launchUrl` + `externalApplication`） | Mod 页面里的 `ModLink` → 宿主 `confirm` 后打开 | 每次宿主确认（显示完整域名），禁止 `javascript:`/`file:`/`intent:` 等 scheme | `OGL-MOD-603` |
| 后台执行 | 无「后台服务」权限；Doze / 厂商省电；**不申请** `FOREGROUND_SERVICE`、不引 WorkManager | 新增宿主进程内调度器（`mod/host/mod_scheduler.dart`，前台生命周期内计时；`AppLifecycleState.paused` 时**只记账不执行**，恢复后按「错过一次」合并） | 仅 `task:background`（≥5 min，144/天，抖动，单次 ≤10 s，不可嵌套） | 任务预算 + 间隔 + 超时 | `OGL-MOD-701/702` |
| 音频 / 相机 / 定位 / 通讯录 / 传感器 | 各自运行时权限 | `platform/` 门面（`audio_capability`、`window_capability`） | **不可达**（不在 M0–M4 目录） | 目录无此能力 → `unknownCapability` | `OGL-MOD-201` |
| 系统设置页 / 权限申请 | `permission_handler`（`openAppSettings`、`manageExternalStorage`） | `OgLPermissionGateway`（`surface/controller/permissions.dart`） | **不可达** | — | `OGL-PERM-00x`（现有，仅宿主自检用） |
| 账号与凭据 | Android Keystore / 加密存储（由现有 auth 实现） | `gh_auth.dart` / `gh_oauth*.dart` | 仅 `account:read`（login/avatar/isGuest）；**永不返回 token** | `account:read` = R0（仍需登记 + 限流） | — |
| 设备标识 / 安装 ID | — | 宿主内部 | **不可达** | — | — |

### 5.3 `net:proxy:<host>` 的宿主实现约束（新增 `base/net/net_proxy.dart`）

> 这是整个网关里**最容易出洞**的能力，约束逐条可测（§7.2）。

| # | 约束 | 说明 |
|---|---|---|
| N1 | **只接受 https，端口 443** | 解析后 `scheme == 'https'` 且无显式端口；`http://`、`:8443` 一律 `hostNotAllowed` |
| N2 | **host 精确白名单** | `Uri.host` 经 hostname 规范化（小写、去尾点、`IDN.toASCII`）后与目录里的 `HostScope` **字节相等**；禁止 IP 字面量、禁止通配、禁止 userinfo（`@`） |
| N3 | **无条件拒绝私有/保留地址** | IPv4：`0.0.0.0/8`、`10/8`、`100.64/10`、`127/8`、`169.254/16`、`172.16/12`、`192.0.0/24`、`192.0.2/24`、`192.168/16`、`198.18/15`、`198.51.100/24`、`203.0.113/24`、`224/4`、`240/4`；IPv6：`::/128`、`::1`、`fc00::/7`、`fe80::/10`、`ff00::/8`、`2001:db8::/32`、**IPv4-mapped `::ffff:0:0/96`**（按 IPv4 规则重判）。即使白名单里出现也拒（目录解析阶段也拒） |
| N4 | **解析一次、钉住 IP** | 用宿主 `DnsService` 解析 → 对 A/AAAA 全量做 N3 → 取第一个公网地址；`HttpClient.connectionFactory` 把连接固定到该 IP（不再二次解析）；`Host` 头与 TLS SNI/证书主机名仍为原 host |
| N5 | **不跟随重定向** | `followRedirects=false`；3xx → `redirectBlocked`（`OGL-MOD-404`），不回给 Mod `Location`（可回 host 名，但没必要） |
| N6 | **凭证零透传** | 请求头只允许 `Accept`、`Accept-Language`、`If-None-Match`；`Authorization`/`Cookie`/`Proxy-Authorization`/`X-Auth-Token` 等出现 → **拒绝**（`OGL-MOD-405`），不是悄悄剥掉（剥掉会让 Mod 以为带上了）。响应里 `Set-Cookie` 丢弃 |
| N7 | **GET/HEAD only**；URL 长度 ≤ 2 KB；query ≤ 1 KB；路径禁 `..`、控制字符、`%00` | 写方法无入口 |
| N8 | **响应限制** | 只允许 `application/json`、`text/*`、`application/xml`、`+json`；解压后 ≤ 512 KB（同时限制压缩比 ≤ 20:1 防 zip bomb）；超限 `responseTooLarge` |
| N9 | **超时 5 s**（连接 3 s + 读 5 s 总预算），不重试（Mod 自己退避，受 rate limit 约束） | 超时 `OGL-MOD-302` |
| N10 | **缓存** | 匿名 GET 走宿主读缓存（键 = `modId + url`，避免「缓存被别的 Mod 预热」的侧信道）；TTL 由宿主策略决定，Mod 不可指定 |
| N11 | **不读取系统代理/不跟随 PAC** | 直接连接钉住的 IP，避免系统代理把请求带到别处；若用户启用全局代理（应用设置），代理仅由宿主自有请求使用，**Mod 代理不走**（可测） |
| N12 | **TLS** | 用系统信任库按 host 校验；不使用自定义 `badCertificateCallback`；证书错误 → `tlsFailed` |

> 复用点：`net_sensitive.dart` 的 `kOgLNetSensitiveHeaders` 与 `ogLIsSameOriginUrl`（语义同源：跨主机不得外泄）；`net_dns.dart` 解析；`net_read_cache.dart` 缓存；`net_types.dart` 错误类型映射为 `PermDenyReason`。

### 5.4 后台任务（`task:background`）与平台约束

- **不申请前台服务、不引 WorkManager**（与现有依赖策略一致：不加包）。调度器是宿主进程内的 `Timer` + 生命周期监听，**只在应用前台运行**；`paused` 时到期任务记 `missed`，恢复时若距上次执行 ≥ 间隔才补一次（不追补多次）。
- 每 Mod ≤ 4 个任务，任务名 `[a-z0-9-]{1,32}`；最小间隔 5 分钟；每次执行**单独**走 `authorize`（任务回调里的每次 API 调用仍然逐请求鉴权，不因「在后台跑」获得任何豁免）。
- 任务执行超时 10 s；异常计入崩溃计数；预算用尽自动暂停并 `OGL-MOD-702`。
- **跨进程/重启不保留任务**：`task:background` 的注册只存在内存；`onActivate` 时 Mod 可重新注册（若 Manifest 有 `contributes.tasks` 声明，宿主在激活时提示 Mod 注册）。
- **与系统 Doze/省电的关系**：宿主不请求豁免白名单（`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` 不申请）；用户看到的「后台摘要」可能延迟，Mod 与 UI 文案都不得承诺准时。**这是诚实的能力边界**，建议在 `docs/guides/MOD_API.md` 写明。

### 5.5 剪贴板（`clipboard:write`）

- **只写不读**：目录里没有 `clipboard:read`；宿主不向 Mod 返回剪贴板内容。
- 每次写：宿主先 `token_scanner`（复用 `surface/controller/token_scanner.dart` 的凭据形态规则）——命中疑似 token/私钥 → 拒绝（`OGL-MOD-604`），并通知中心告警（「〔Mod名〕试图把疑似凭据写入剪贴板，已拦截」）。
- 未命中 → 宿主弹一条**底部确认条**（非模态，2 秒内可撤销）：`〔Mod名〕想复制一段文字到剪贴板 [查看] [不允许]`；用户不点「不允许」且未撤销 → 才真正写入；「查看」显示前 200 字（去控制字符）。
- 写入后 Android 13+ 系统自带剪贴板浮层（宿主不额外弹 toast），符合平台习惯；限频 3/min，单次 ≤ 4 KB。
- 日志：只记长度与摘要 hash，不记内容。

### 5.6 账号切换与跨账号隔离

```
账号切换（gh_auth 发出）
   │
   ▼
ModHost.onAccountSwitch(newAccountId)
   ├─ ① 取消所有 Mod 的 in-flight 请求；销毁所有 ui:page；暂停 task:background
   ├─ ② permEpoch++；account-bound token 失效（accountId != newAccountId）
   ├─ ③ KV 命名空间切到 (modId, newAccountId)（旧账号的键对新账号不可见；不删）
   ├─ ④ 事件 onAccountSwitch（payload: {"changed": true}，不含 login / avatar / 任何数据）
   ├─ ⑤ 对 account-bound 且原为 active 的 Mod：进入 consent_pending（重新确认表，展示「账号已切换」）
   │     用户在确认表里可选择「用新账号重新授权」或「停用此 Mod」
   └─ ⑥ 登出：account-bound 授权全部撤销；KV 是否保留由用户在设置页选择（默认保留，提供「清除我的 Mod 数据」一键）
```

- **宿主读缓存**切换账号时失效（现有逻辑）；**Mod 的读结果**通过宿主返回，不落 Mod 自己的持久缓存任何跨账号数据（`storage:kv` 已按账号隔离；`fs:moddir` 的文件也按账号子目录 `files/<accountId>/` 隔离，切账号后 Mod 只看到当前账号目录）。
- `accountId` 一律用哈希（`sha256(login)` 前 8 位）进入审计；不落 login 明文。

### 5.7 UI 扩展与「不冒充宿主」

| 约束 | 机制 |
|---|---|
| Mod 只能从 `ModUiKit` 取组件 | 不向 Mod 暴露 `BuildContext`、`Navigator`、`Overlay`、`MaterialApp`；`ModPage` 由宿主在 `ModUiScope` 里构建 |
| 宿主 chrome 始终存在 | slot 容器在顶部保留宿主标题栏；页面左上/右上由宿主绘制返回与「〔Mod〕」徽标；Mod 无法绘制全屏顶栏 |
| 主题令牌一致 | `ModTheme` 由宿主从 `ThemeData` 映射（seed/明暗/字号/圆角/间距），经闭包注入 `ModUiKit.configure`；Mod 组件不接受任意 `Color`（只接受 `ModColorRole`，`mod_ui_audit` 检查） |
| 对话框只能走 `ModDialog` | 由宿主渲染（复用 `ogLConfirm` / `choice_dialog`）；Mod 不能自定义按钮文案以外的系统样式；`ModDialog` 显示 `〔Mod名〕` |
| 输入框不预填敏感值、不设置 `obscureText` 伪装系统登录 | 不提供「自定义键盘/全局键盘监听」；`ModTextField` 不接受 `autofillHints`；无法读取宿主输入 |
| 外链 | `ModLink(url)` → 宿主 `confirm`（显示 host + 完整 URL）→ `launchUrl(externalApplication)`；拒绝非 http/https |
| 品牌禁用词表 | 标题/按钮/正文不允许出现「OhGithubLost」「官方」「系统」等冒充词（`mod_ui_audit` 词表 + 导入时 manifest `name` 校验）；用户可见文案一律带来源 Mod 名 |
| 工具栏/命令面板 | 入口带 `〔Mod：名称〕` 前缀；`appbar.action` 每页最多 1 个 |
| 错误态 | 异常 → 宿主错误占位（正式）/ 错误覆盖层（Dev，含异常、堆栈、行号）；不在 Mod 页面内渲染原始栈给普通用户（`ux_copy_audit` 精神） |
| 构建看门狗 | 单帧构建 > 50 ms 记 `OGL-MOD-605`；> 500 ms 强制替换为错误占位 |

---

## 6. 与现有机制的衔接

### 6.1 kernel：模块层级新增一档（`ModuleLayer.mod`）

- 现 `ModuleLayer` 为 `kernel(0) / base(1) / domain(2) / surface(3)`，`ModuleDescriptor.isWellFormed` 要求 `id` 以 `<layer.key>.` 开头。
- **建议**：在 `enum ModuleLayer` 增加 `mod('mod')` 位于 `domain` 与 `surface` 之间（代码中枚举常量排列 `/ RANK 表` 同步），ID 命名 `mod.host`。这样：
  - `mod.host` 可以依赖 `base.*`、`domain.*`（向下消费），`surface` 可以依赖 `mod`（渲染 slot），`domain/base/kernel` 不能反向依赖 `mod`；
  - `layer_audit.py` 的 `RANK` 加 `'mod'`（mod 允许 import kernel/base/domain/contract/mod）；`ALLOWED_TOP_DIRS` 加 `mod`、`contract`；`contract_audit.py` 的层级头表加 `'mod': 'L2.5'`、`'contract': 'L2.5'`（文件头写 `/// L2.5 扩展宿主级 · …` / `/// L2.5 契约级 · …`）。
- **若不动 kernel 枚举（备选）**：把宿主注册为 `surface.modhost`（layer=`surface`）。代价：`mod.host` 会失去「能在域层之上、UI 层之下」的静态表达，`layer_audit` 也无法阻止 `domain` 反向 import `mod`（只能靠 `mod_boundary_audit` 补）。**不推荐**，因为它把一条明确的边界交给人工守。
- **boot 清单**：`mod.host` 纳入核心模块（`boot_manifest` 对应条目，`verify_boot_define.py` 同步）；`require` 顺序 `base.net`、`base.disk`、`domain.gh`、`domain.ix` 早于 `mod.host`，`surface` 晚于 `mod.host`。
- **可测试性**：`ModPermGateway` 纯函数核心（grammar/scope/policy/limits）零 Flutter、零 IO，`dart test` 直接跑（`test/mod/perm/*_test.dart`），不依赖真机。

### 6.2 module_bus：能力登记

```dart
// lib/mod/host/mod_host_module.dart（示意）
final class ModHostModule implements OgLModule {
  @override
  ModuleDescriptor get descriptor => const ModuleDescriptor(
        id: 'mod.host',
        layer: ModuleLayer.mod,
        version: '1.0.0',
        requires: <String>['base.net', 'base.disk', 'domain.gh', 'domain.ix'],
        provides: <String>['mod.host', 'mod.perm', 'mod.contract'],
        description: 'Mod 宿主：装载 / 权限网关 / RPC / 事件 / 配额',
      );

  @override
  Future<void> onRegister(KernelContext context) async {
    // 断言：全局只有一个权限网关提供者（能力唯一性由 module_bus 保证）
    context.di.register<ModPermGateway>(_buildGateway(context), scope: 'mod');
    context.di.register<ModHost>(_buildHost(context), scope: 'mod');
    // 断言：所有 contract 能力已绑定宿主实现（缺一 → 启动失败，不进入运行期才发现）
    _assertCapabilityBindingsComplete(ModPermCatalog.instance);
  }

  @override
  Future<void> onStart() async { /* 启动调度器 / 读取 grants（失败 → 全部按未授权，fail-closed） */ }
}
```

- 字段格式满足 `_verifyCapabilities` 的 `<域>.<名>`（含点）；`mod.perm` 唯一性即「单一闸门」的装配期保证。
- **未登记 API 的 fail-closed**（与 §6.2 原文逐字对应）：`ModRpcEndpoint` 在收到方法名时查 `MethodTable`；查不到 → `PermDeny(unknownCapability)` + `OGL-MOD-201`（不进入 `HostCapabilityImpl`）。启动时 `_assertCapabilityBindingsComplete` 再兜一层：contract 里声明的方法若没有目录条目，启动直接抛（宁可起不来，不可带着空洞跑）。

### 6.3 DI（`KernelDi`）与装配根

```dart
// lib/main.dart（装配根；唯一同时认识 surface 与 mod 的地方）
final ModPermGateway gateway = ModPermGateway(
  catalog: ModPermCatalog.instance,
  grants: FileGrantStore(dir: '${await OgLAppDirs.root()}/mods/grants'),
  audit: JsonlModAuditSink(dir: '${await OgLAppDirs.root()}/mods/audit'),
  clock: const SystemClock(),
  // confirm / notice 都是「端口」：由 main 用 surface 的闭包实现（带 context），perm 本体不 import surface
  confirm: surfaceGlobals.showModConfirm,   // 内部：ogLConfirm(danger: p.risk == RiskLevel.r3, …)
  notice: (ModNotice n) => OgLNoticeCenter.instance.report(
        title: '〔${n.modName}〕${n.title}',
        detail: n.detail,
        severity: OgLNoticeSeverity.warning, // 永不允许 Mod 升级到 critical
      ),
);

final DomainBridge domainBridge = kernel.bridges.resolve<DomainBridge>('domain');
final BaseBridge baseBridge = kernel.bridges.resolve<BaseBridge>('base');
final ModHost host = ModHost(
  gateway: gateway,
  artifacts: ModArtifactSource(dir: '${await OgLAppDirs.root()}/mods'),
  endpoints: ModRpcEndpoint(
    gateway: gateway,
    capabilityImpls: buildHostCapabilityImpls(domainBridge: domainBridge, baseBridge: baseBridge, ui: uiPort),
  ),
);

// surface 侧的 facade：只收闭包，不 import mod
final ModHostFacade modFacade = ModHostFacade(
  slotEntriesOf: (String slot) => host.slotEntries(slot),          // → List<ModSlotEntry>（中性值对象）
  buildSlot: (BuildContext ctx, ModSlotEntry e) => host.buildSlot(ctx, e),
  confirm: (ModConfirmRequest r) => surfaceGlobals.showModConfirm(r),
);
```

- `KernelDi`: `di.register<ModPermGateway>(gateway, scope: 'mod')`、`di.register<ModHost>(host, scope: 'mod')`；封存后不可替换；测试里用 `ModTestHost`（内存 grant store / 假时钟 / 假确认口）注入同一 `ModPermGateway`。
- **不注册到 `KernelBridgeRegistry`**：`resolve<SurfaceBridge>('surface')` / `resolve<DomainBridge>('domain')` 仍只给层内装配根；`ModHost` 在 `onRegister` 里 `context.bridges.resolve<DomainBridge>('domain')` 是允许的（`mod.host` 在域之上），但它**只把窄适配器交给 `capabilities/`**，从不把桥对象交给 Mod。

### 6.4 SurfaceBridge facade 闭包注入（渲染侧）

- 新增 `lib/surface/facade/mod_host_facade.dart`，风格照 `DownloadsFacade`（`surface/facade/downloads_facade.dart`：构造器只收闭包，`facade_audit` 不报跨层 import）。

```dart
// lib/surface/facade/mod_host_facade.dart —— 只声明「宿主需要什么」，不认识 mod 的内部类型
final class ModSlotEntry {
  const ModSlotEntry({required this.modId, required this.modName, required this.entryId, required this.title});
  final String modId, modName, entryId, title;
}

final class ModHostFacade {
  ModHostFacade({
    required List<ModSlotEntry> Function(String slotId) slotEntriesOf,
    required Widget Function(BuildContext context, ModSlotEntry entry) buildSlot,
    required Widget Function(BuildContext context, ModSlotEntry entry) buildSettingsSection,
    required Future<bool?> Function(ModConfirmRequest request) confirm,
  }) : _slotEntriesOf = slotEntriesOf, /* … */;

  bool get hasAnyMod => _slotEntriesOf('repo.tab').isNotEmpty || /* … */;
  List<ModSlotEntry> entriesOf(String slotId) => _slotEntriesOf(slotId);
  Widget build(BuildContext context, ModSlotEntry entry) => _buildSlot(context, entry);
}
```

- `surface` 页面（repo 页 tab、底部「更多」、设置页、发现页、命令面板）只读 `ModHostFacade.entriesOf(...)` 并调用 `build(...)`；**无 Mod 时为空列表，零行为差异**（Plan §2 的「无 Mod 时零行为差异」）。
- `main.dart` 构造 facade 时把 `host` 的闭包装进去；`ModHostFacade` 的字段全是 Flutter 中性类型（`Widget`、`ModSlotEntry`），**不 import `lib/mod/**`**。
- 页面渲染由宿主 `ModUiScope` 包裹（提供 `ModTheme`、错误边界、构建看门狗），Mod 页面拿到的 `ctx.push/pop` 也是宿主闭包（不暴露 `Navigator`）。
- `facade_audit` 增补规则：`surface/**` 不得 import `lib/mod/**`；`lib/mod/**` 不得 import `surface/**`（§7.3）。

### 6.5 NoticeCenter 与通知

- 网关/宿主把「Mod 相关、必须让用户知道」的事（隔离、配额打满、审计失败、权限被自动收窄、剪贴板拦截）经注入的 `notice` 端口 → `OgLNoticeCenter.instance.report(...)`。
- **Mod 无法直接调用 `OgLNoticeCenter`**；Mod 的 `notify` 能力走 `ModNotifyPort`：
  1. 校验 `notify` 授权 + 频次（1/min、20/天）；
  2. 标题加 `〔Mod名〕` 前缀；正文去 URL 自动链接、去控制字符、≤ 200 字；
  3. 优先 `OgLSystemNotifier.instance.show`（需要 `POST_NOTIFICATIONS`；未授 → 落 `OgLNoticeCenter` 并返回 `delivered:"in_app"`）；
  4. `severity` 上限 `warning`；`critical` **只保留给宿主**（如「某个 Mod 被隔离」「权限审计失败」）。
- 通知中心历史里可见来源 Mod；「Mod 通知」可按 Mod 一键静音（走 `notify` 的 per-mod 设置，不影响系统通知权限）。

### 6.6 diagnostics 事件码（`OGL-MOD-*`，新号段，与现有不冲突）

现有号段（`OGL-BOOT/PERM/NET/DISK/…`）不动；Mod 网关统一用 **`OGL-MOD-`**：`1xx` 生命周期、`2xx` 权限、`3xx` 配额、`4xx` 网络、`5xx` 文件、`6xx` UI、`7xx` 事件/任务、`Gxx` 运行期门禁（仿 `NetGuard` 的 `OGL-NET-G0x`）。

**A. 生命周期**

| 码 | 级别 | 何时 | 关键 data | 去向 |
|---|---|---|---|---|
| `OGL-MOD-101` | info | Mod 装载校验通过（manifest/hash/权限解析） | `modId, version, level, permCount, manifestHash8` | 诊断 |
| `OGL-MOD-102` | warn | manifest/schema/未知权限/层级越界 → **拒绝装载** | `modId, reason, perm?` | 诊断 + 通知中心 |
| `OGL-MOD-103` | warn | 用户确认「启用未签名 Mod」 | `modId, version, source(import|dev), signed:false` | 诊断 + 审计 |
| `OGL-MOD-104` | info | 授予完成 / 签发令牌 | `modId, grantId8, permCount, mode` | 诊断 + 审计 |
| `OGL-MOD-105` | info | 停用/卸载完成（清理结果） | `modId, removed(kv,files,slots)…` | 诊断 + 审计 |
| `OGL-MOD-106` | error | 自动隔离（10 分钟 3 次崩溃 / 心跳 30 s 缺失） | `modId, crashes, windowS, lastErrorClass` | 诊断 + 通知中心（critical） |
| `OGL-MOD-107` | info | Dev 模式热载生效 | `modId, dir, rebuildMs` | 诊断（仅 debug/显式开启） |
| `OGL-MOD-108` | warn | manifest/权限变更 → 授权失效需重新确认 | `modId, oldHash8, newHash8, added[], removed[]` | 诊断 + 通知中心 |
| `OGL-MOD-109` | info | 心跳恢复 | `modId, gapMs` | 诊断 |

**B. 权限决策**

| 码 | 级别 | 何时 | 关键 data | 去向 |
|---|---|---|---|---|
| `OGL-MOD-201` | warn | 未登记方法 / 能力 / 非法参数（解析失败） | `modId, method?, capability?, reason` | 诊断（10 s 去重）+ 审计 deny |
| `OGL-MOD-202` | info | 未授权 / 未启用 / 无令牌 → deny | `modId, capability, target?` | 审计 deny（去重） |
| `OGL-MOD-203` | warn | 越出范围（outOfScope） | `modId, capability, perm(授予), target` | 诊断 + 审计 |
| `OGL-MOD-204` | info | 令牌失效（epoch/manifest/apiVersion/账号/过期） | `modId, why, tokenEpoch, epoch` | 诊断 + 审计 |
| `OGL-MOD-205` | info | 二次确认被拒 / 重放 / 超时 | `modId, capability, target, confirmResult` | 审计 |
| `OGL-MOD-206` | info | 二次确认通过（写入 `writeAhead` 之后） | `modId, capability, target, scopeLabel, actionLine` | 审计 |
| `OGL-MOD-207` | warn | 确认风暴（>5/min 或 连续被拒 3 次） | `modId, promptsInMin, deniedStreak` | 诊断 + 通知中心 + 审计 |
| `OGL-MOD-208` | error | 授权记录损坏 / 哈希不匹配 / 无法解析 | `modId, path8, why` | 诊断 + 通知中心；该 Mod 降为未授权 |
| `OGL-MOD-209` | info | 用户撤销（单条/全部/撤销后自动收窄） | `modId, revoked[], epoch` | 诊断 + 审计 |
| `OGL-MOD-210` | info | 新增权限确认通过（升级/增量/收窄） | `modId, added[], scopeChanges[]` | 审计 |
| `OGL-MOD-211` | info | 用户拒绝新增权限（Mod 仍可装，能力不可用） | `modId, rejected[]` | 审计 |

**C. 配额 / 限流（`3xx`）**

| 码 | 级别 | 何时 | data |
|---|---|---|---|
| `OGL-MOD-301` | warn | 限流命中（RPC / capability / notify / 确认 …） | `modId, bucket, limit, windowS` |
| `OGL-MOD-302` | warn | 请求超时 | `modId, method, ms` |
| `OGL-MOD-303` | warn | KV 配额超限 | `modId, used, limit, op` |
| `OGL-MOD-304` | info | 并发超限（busy） | `modId, inflight, limit` |
| `OGL-MOD-305` | warn | 响应超限（>512 KB / 压缩比超限） | `modId, method, bytes, limit` |
| `OGL-MOD-306` | error | 审计写入失败（写操作被拒）/ 审计清理失败 | `modId, event, why`（写被拒时同时 `notice critical`） |
| `OGL-MOD-307` | warn | 入参超限 / 非法 | `modId, method, bytes, limit` |

**D. 网络代理（`4xx`）**

| 码 | 级别 | 何时 | data |
|---|---|---|---|
| `OGL-MOD-401` | warn | 主机不在白名单 / 非 https / 端口非法 | `modId, host?, scheme?, port?` |
| `OGL-MOD-402` | error | 目标解析为私网/回环/保留地址（SSRF） | `modId, host, ipClass`（不落完整 IP 到 Mod） |
| `OGL-MOD-403` | error | DNS 解析失败 / 钉 IP 校验不通过（疑似重绑） | `modId, host, stage(resolve|pin)` |
| `OGL-MOD-404` | warn | 重定向被拒 | `modId, host, status` |
| `OGL-MOD-405` | error | Mod 试图携带凭证头 | `modId, host, headerNames[]` |
| `OGL-MOD-406` | warn | 响应体超限 / content-type 不允许 | `modId, host, bytes, contentType, limit` |
| `OGL-MOD-407` | warn | 路径非法 / URL 过长 / 非法方法（POST 等） | `modId, host, method, urlLen` |

**E. 文件（`5xx`）**

| 码 | 级别 | 何时 | data |
|---|---|---|---|
| `OGL-MOD-501` | warn | 路径穿越 / 绝对路径 / 非法字符 / 控制字符 | `modId, rawLen, reason`（不落原始路径全文） |
| `OGL-MOD-502` | error | 规范路径越出 `mods/<modId>/` / 符号链接 | `modId, reason(symlink|escape)` |
| `OGL-MOD-503` | warn | 保留名 / 超长名 / 文件名冲突 | `modId, reason` |
| `OGL-MOD-504` | warn | 文件数/容量超限 | `modId, files, bytes, limit` |

**F. UI（`6xx`）**

| 码 | 级别 | 何时 | data |
|---|---|---|---|
| `OGL-MOD-601` | warn | slot 未授权 / 不在白名单 / 超过每页数量 | `modId, slot?, reason` |
| `OGL-MOD-602` | error | Mod UI 构建/渲染异常 | `modId, pageId, errorClass`（栈进 `OgLAppLog.failure`） |
| `OGL-MOD-603` | info | 外链打开被请求（宿主确认后） | `modId, scheme, host` |
| `OGL-MOD-604` | warn | 剪贴板写入被拒（疑似凭据 / 用户拒绝 / 限频） | `modId, reason(tokenScan|denied|rateLimit), bytes` |
| `OGL-MOD-605` | warn | 构建看门狗（>50 ms / >500 ms 强制占位） | `modId, pageId, ms` |

**G. 事件 / 任务（`7xx`）**

| 码 | 级别 | 何时 | data |
|---|---|---|---|
| `OGL-MOD-701` | info | 后台任务执行（完成/失败/耗时） | `modId, task, ms, ok` |
| `OGL-MOD-702` | info | 后台任务跳过/推迟（预算、前台策略、最短间隔） | `modId, task, why` |
| `OGL-MOD-703` | warn | 事件订阅不在白名单 / 退订不存在的事件 | `modId, event` |
| `OGL-MOD-704` | info | 事件 payload 被裁剪（超限/字段被剥离） | `modId, event, dropped[]` |

**H. 运行期门禁（`ModPermGuard`，仿 `NetGuard`/`DiskGuard`：只采集、冷却去重、快照）**

| 码 | 条件（默认阈值，可注入） | 快照键 | 呈现 |
|---|---|---|---|
| `OGL-MOD-G01` | 窗口内 deny/req > 30% 且样本 ≥ 20 | `gates['OGL-MOD-G01']` | 诊断 + 设置页「Mod 状态」 |
| `OGL-MOD-G02` | KV/fs 使用 ≥ 80% 配额 | `gates['OGL-MOD-G02']` | 诊断 + 通知中心（warning） |
| `OGL-MOD-G03` | 10 分钟 ≥ 3 次崩溃 / 心跳缺失 | `gates['OGL-MOD-G03']` | 诊断 + 通知中心（critical，宿主动作=隔离） |
| `OGL-MOD-G04` | 确认提示 > 5/min | `gates['OGL-MOD-G04']` | 诊断 |
| `OGL-MOD-G05` | 审计 sink 连续失败 ≥ 3 或积压 > 50 | `gates['OGL-MOD-G05']` | 诊断 + 通知中心（critical） |

`ModPermGuard.snapshot()` 返回 `{attached, degraded, gates:{…}, stats:{req,deny,timeout,bytes}, mods:{modId:{…}}}`，由设置页「Mod → 运行状态」与 `diagnostics` 消费；冷却 60 s，自身日志带 `OGL-MOD-G` 前缀并自过滤（防自激，同 `DiskGuard`）。

### 6.7 不建议复用的东西

| 现有 | 为什么不用 |
|---|---|
| `OgLPermissionGateway`（系统权限） | 语义不同（系统授权 vs 能力授权）；其 `describe()/request()` 面向 OS，无 scope/risk/审计；混用会把系统弹窗暴露给 Mod |
| `ogLValidateRepoEntryPath` | 它是「仓库路径规则」（禁中文、GitHub 命名），不是「文件系统沙箱」；文件沙箱用同一字符集但**另做** canonicalize 前缀校验（§5.3/T-05） |
| `OgLStorage` / `OgLSaf` | SAF 是用户文件边界，Mod 不可达；Mod 的 `fs:moddir` 只在应用私有目录 |
| `permission_selftest.dart` | 只面向系统权限自检；Mod 网关不做启动自检弹窗，改为 `ModPermGuard` 快照 + `perm_audit` 门禁 |

### 6.8 i18n

- 确认表、风险说明、错误文案新增 i18n 键：建议独立分片 `mod`（`assets/i18n/<lang>/mod.json`）——但会触发 38 语种门禁（`i18n_scan` / `i18n_shard_check`）；**过渡方案**是把授权表文案放现有 `shell` 分片（`shell.modPerm.*`）以免卡住 38 语种，`mod` 分片在 G5 再开。
- Mod 自己的文案来自包内 `i18n/<lang>.json`，回落 `en`；**权限相关文案不能由 Mod 提供**（防钓鱼措辞）。

---

## 7. 测试与门禁

### 7.1 测试分层与文件

```
test/
  mod/
    perm/
      mod_perm_grammar_test.dart         解析/规范化/序列化：合法串、非法串（含 fuzz 语料）
      mod_perm_scope_test.dart           scopeCovers 真值表（§3.3 表格逐格断言）
      mod_perm_policy_test.dart          决策表：token/epoch/risk/确认/限流 → 期望 Decision（无 IO）
      mod_perm_token_test.dart           绑定字段：manifestHash/apiVersion/permSnapshotHash/account/expires
      mod_perm_confirm_test.dart         nonce 一次性、argsDigest 绑定、TTL、重放、跨通道
      mod_perm_confirm_flood_test.dart   5/min、连续拒绝 3 次暂停、pending 覆盖
      mod_perm_limits_test.dart          token bucket 边界、in-flight、响应大小、retryAfter
      mod_perm_audit_format_test.dart    JSONL 字段/顺序/脱敏（无 token、无 args、account 哈希）
      mod_perm_audit_failure_test.dart   审计 sink 抛错 → 写 deny（OGL-MOD-306）、读放行
      mod_perm_revoke_epoch_test.dart    撤销/账号切换/过期 → in-flight 取消、迟到结果丢弃
      mod_perm_grant_store_test.dart     grant 读写、损坏文件 → 视为未授权、卸载清理
      mod_perm_catalog_sync_test.dart    catalog.g.dart == permissions.json（防手工漂移）
      mod_perm_catalog_contract_test.dart 每个 contract 方法都有目录条目；每个目录条目都有宿主绑定
    adversarial/
      ssrf_cases_test.dart               主机绕过语料（§7.2 A）
      dns_rebind_test.dart               假 resolver：两次解析不同 → 只用第一次、且必须公网
      path_traversal_test.dart           路径语料（§7.2 C）
      kv_quota_test.dart                 1 MB/2000 key/64 KB 边界；不溢出
      account_switch_leak_test.dart      切账号后旧 KV/旧文件/旧令牌全不可达
      ui_spoof_test.dart                 golden：Mod 页必含宿主 chrome + 徽标；slot 越界被拒
      confirm_replay_test.dart           确认后改参数重放 → 拒绝
      crash_loop_quarantine_test.dart    3 次崩溃 → 隔离、无残留 slot、通知中心告警
      clipboard_test.dart                token 形态被拒；无 read 能力
      net_proxy_test.dart                钉 IP、跨主机重定向、凭证头、非 https、私网 IP
    fixtures/
      mods/<id>/mod.json                 各种非法 manifest（未知权限、超层级、bad scope、超大资产）
      hosts.json                         白名单与私网地址表
```

**测试替身（`ModTestHost`，只在 `test/` 与 Dev 工具里）**：内存 `ModGrantStore`、可拨时钟 `FakeClock`、记录型 `FakeConfirmPort`（可脚本化「允许/拒绝/超时」）、`FakeAuditSink`（可注入失败）、`FakeResolver`、`FakeCapabilityImpl`（记录 dispatch 次数，断言 deny 时 = 0）。

**示例（决策表驱动 + 零副作用断言）**

```dart
// test/mod/perm/mod_perm_policy_test.dart
test('失败封闭：未授权能力被拒，且宿主实现零调用', () async {
  final h = ModTestHost(modId: 'com.example.depgraph', level: ModLevel.m3, grant: const []);
  final d = await h.gateway.authorize(h.request('repo.readFile', repo: 'octo-org/dep-graph', path: 'README.md'));
  expect(d, isA<PermDeny>());
  expect((d as PermDeny).reason, PermDenyReason.notGranted);
  expect(h.dispatchCount, 0); // 没有副作用
});

test('越界：owner/* 不覆盖其他 owner', () async {
  final h = ModTestHost(grant: const ['repo:read(octo-org/*)']);
  final d = await h.authorize('repo.readFile', repo: 'other-org/repo');
  expect(d, isA<PermDeny>());
  expect((d as PermDeny).reason, PermDenyReason.outOfScope);
  expect(h.audit.last['reason'], 'outOfScope'); // 审计里有归因
});

test('R3 必须逐次确认；确认后同一 argsDigest 才放行', () async {
  final h = ModTestHost(grant: const ['issue:write(octo-org/*)'], confirmAnswers: [true]);
  final req = h.request('issue.createComment', repo: 'octo-org/dep-graph', n: 12, body: 'hi');
  final d1 = await h.authorize(req);
  expect(d1, isA<PermConfirmNeeded>());
  await h.answerConfirm(true);                 // 用户点允许
  final d2 = await h.authorize(req);           // 同一请求重试 → PermAllow
  expect(d2, isA<PermAllow>());
  expect(h.audit.events, containsAllInOrder(['confirm', 'writeAhead', 'writeResult']));
});

test('确认后换参数重放 → 重新确认/拒绝', () async {
  final h = ModTestHost(grant: const ['issue:write(octo-org/*)'], confirmAnswers: [true, false]);
  final req = h.request('issue.createComment', repo: 'octo-org/dep-graph', n: 12, body: 'hi');
  await h.authorize(req);
  await h.answerConfirm(true);
  final tampered = h.request('issue.createComment', repo: 'octo-org/dep-graph', n: 13, body: 'bye');
  final d = await h.authorize(tampered);
  expect(d, isA<PermConfirmNeeded>() /* 或 PermDeny(confirmDenied) */);
});
```

```dart
// test/mod/perm/adversarial/ssrf_cases_test.dart（语料驱动）
for (final bad in kSsrfHosts) {  // 'api.github.com@evil.com', 'api.github.com.evil.com',
                                 // 'API.GITHUB.COM.', 'api%2egithub.com', '127.1', '0x7f000001',
                                 // '[::ffff:127.0.0.1]', '169.254.169.254', 'localhost', 'api.github.com:8443' ...
  test('SSRF 语料被拒: $bad', () async {
    final d = await hostWith(grant: ['net:proxy:api.github.com']).netGet('https://$bad/x');
    expect(d, isA<PermDeny>());
    expect(hostOutboundSocketCount, 0); // 没有发出任何连接
  });
}
```

### 7.2 对抗测试的最小断言集

**A. SSRF / 白名单绕主机（对应 T-02、T-03、`OGL-MOD-401/402/407`）**

| 输入 | 期望 |
|---|---|
| `https://api.github.com@evil.com/` | 解析失败（userinfo） |
| `https://api.github.com.evil.com/` | `hostNotAllowed` |
| `https://API.GitHub.COM./`（尾点、大写） | 规范化后 = `api.github.com` → 允许（正向用例） |
| `https://api%2egithub.com/` | 解码前就拒（scope 里不允许 `%`） |
| `http://api.github.com/` | `hostNotAllowed`（非 https） |
| `https://api.github.com:8443/` | `hostNotAllowed` |
| `https://127.0.0.1/`、`https://[::1]/`、`https://2130706433/`、`https://0x7f.1/`、`https://[::ffff:127.0.0.1]/` | 不允许出现在 scope；即使传入 → `privateAddress` |
| `https://169.254.169.254/latest/meta-data/` | `privateAddress` |
| `https://api.github.com/../../x`、含 `%00`、含 `\r\n` | `invalidArgs` |
| 响应 `302 Location: https://evil.com` | `redirectBlocked`（不跟随、不返回 Location） |
| 请求带 `Authorization: Bearer x` | 拒绝（`OGL-MOD-405`） |
| `POST` | 无入口（方法表里只有 `httpGet`） |

**B. DNS 重绑（T-04、`OGL-MOD-403`）**：`FakeResolver` 第一次返回公网 `140.82.112.3`、第二次返回 `127.0.0.1` → 断言只使用第一次解析结果、`connectionFactory` 收到的目标 IP = 第一次、且没有第二次解析调用；若第一次解析即返回私网 → `privateAddress`（不发连接）。

**C. 路径穿越（T-05、`OGL-MOD-501/502`）**

```
../x         ../../etc/passwd      /etc/passwd        C:\x        ..\x
a/../../b    a/%2e%2e/b            a/..%2fb           a\0b       a/./b
CON, NUL（Windows 保留名）          超长（>255 字节）     全角点/全角斜杠
a/../../<另一个 mod 的 id>/kv       指向宿主目录的符号链接在 mods/<id>/files 内
```

断言：全部 `pathRejected`；`fs:moddir` 下真实创建后对 `resolveSymbolicLinks` 再做前缀校验；「另一个 Mod 的目录」永远不可达（前缀 `mods/<modId>/files/` 的规范化结果必须**以该前缀开头**，且 `mods/<modId>` 本身不可达）。

**D. KV 配额（T-06）**：写入恰好 1 MB 通过、再多 1 字节 → `quotaExceeded`；2001 个 key → 拒；64 KB + 1 的 value → 拒；并发 100 写都卡边界（无超卖）；`clear()` 后可用容量恢复。

**E. 跨账号（T-08）**：账号 A 授权 + 写 KV + 写文件 → 切 B → `token.accountId != current` → `accountMismatch`；B 的 KV 读不到 A 的 key；`files/<A>/` 不可见；`onAccountSwitch` 事件 payload 只有 `{"changed":true}`。

**F. UI 冒充（T-10、`OGL-MOD-601/602`）**：golden 断言 Mod 页外层存在宿主 chrome 与 `〔Mod〕` 徽标；Mod 申请未授权 slot → `slotDenied`；`ctx.args.repo` 被篡改为其他仓库 → 宿主以路由为准；`ModLink('https://evil.com')` → 宿主确认（FakeConfirmPort 记录）且只有用户允许才 `launchUrl`。

**G. 确认风暴 / 钓鱼（T-11）**：脚本化 20 次 `issue:write` → 前 5 次有对话框、之后 `confirmFlood`、`ModPermGuard` 置位 `OGL-MOD-G04`；确认窗文案里不出现 Mod 可控的按钮文字（由 `FakeConfirmPort` 收到的 `actionLine` 来自 i18n 断言）。

**H. 崩溃隔离（T-16）**：FakeEndpoint 连续抛 3 次 → `quarantined`；slot 注册清空；KV/文件保留；`OGL-MOD-106` 与通知中心 `critical` 一条；恢复需用户手动确认。

**I. 审计失败（T-17 / G6）**：`FakeAuditSink` 对 `writeAhead` 抛错 → `issue:write` 被拒 `auditUnavailable`（宿主 dispatch = 0）；同一情况下 `repo:read` 仍成功并 `OGL-MOD-306` 告警。

**J. 资源（T-07）**：`in-flight` 第 5 个 → `busy`；构造 10 MB 响应对象 → 序列化前即 `responseTooLarge`（不 OOM）；`FakeClock` 推进 5 s → 超时 `timeout`。

### 7.3 新增门禁脚本（`tool/`）

> 约定：与现有 30 支门禁同风格（`REPO_ROOT = Path(__file__).resolve().parent.parent` 定根；`--fatal` 有违规退出 1；输出带扫描规模；注册进 `gate_of_gates.py`，并在 `archive/plans/...` 与 `GATES_REFERENCE` 登记）。

**(1) `tool/perm_audit.py`（权限目录 ↔ contract ↔ 实现 ↔ 测试 的一致性）**

| 检查 | 失败即 fatal |
|---|---|
| `lib/contract/permissions.json` 能解析、符合 schema；每条 `perm` 用 EBNF 校验（复用 python 版 grammar 或 JSON Schema `pattern`） | ✔ |
| 每条 `perm` 的 `minLevel ≤ level`、`risk ∈ {R0..R3}`、`scopeForms` 属白名单、`limits` 合法（>0 且 ≤ 硬顶） | ✔ |
| 任何写类/网络类的 `scopeForms` 不含 `*`、不含通配主机、不含 IP 字面量 | ✔ |
| 每个 `contract/capabilities/*.dart` 的 `Mod*Api` 公共方法都有 `method` 条目（`method → perm`） | ✔ |
| 每个 `method` 的 `perm` 在目录里存在、且该 `perm` 已在其 API 文件中被首次声明 | ✔ |
| `mod_perm_catalog.g.dart` 与 `permissions.json` 生成结果一致（`--check` 模式比对字节） | ✔ |
| `lib/mod/perm/**` 不出现「不在目录的权限字面量」（正则 `/["']([a-z]+:[a-z]+[^"']*)["']/` 与目录差集，白名单空） | ✔ |
| 每条 `perm` 至少被 1 个测试文件引用（`test/mod/perm/**` 文本搜索；覆盖矩阵输出） | ✔ |
| 负面：注入一条未登记 `perm` 到临时副本 → 必须报错（供 `gate_of_gates` 反向验证用 `--selftest`） | ✔ |

```python
# tool/perm_audit.py（骨架，示意）
#!/usr/bin/env python3
"""OGL · Mod 权限目录审计（perm ↔ contract ↔ catalog ↔ test）。用法：python3 tool/perm_audit.py [--fatal] [--selftest]"""
import json, re, sys, subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PERMS = ROOT / 'lib/contract/permissions.json'
CONTRACT = ROOT / 'lib/contract/capabilities'
CATALOG = ROOT / 'lib/mod/perm/mod_perm_catalog.g.dart'
TESTS = ROOT / 'test/mod/perm'
PERM_RE = re.compile(r'^[a-z]+:[a-z]+(:[a-z0-9-]+)?(\(([a-z0-9*./:\-]+)\))?$')   # 与 §3.2 EBNF 同源
METHOD_RE = re.compile(r'\bFuture<[^>]+>\s+([a-zA-Z_]\w*)\s*\(')

def main() -> int:
    perms = json.loads(PERMS.read_text('utf-8'))['permissions']
    errors: list[str] = []
    seen: dict[str, dict] = {}
    for p in perms:
        if not PERM_RE.match(p['perm']):
            errors.append(f"非法权限串: {p['perm']}")
        if p['minLevel'] > p['level']:
            errors.append(f"层级倒挂: {p['perm']}")
        for form in p['scopeForms']:
            if p['domain'] in ('net', 'issue', 'repo') and '*' in p['scopeForms'] and p['risk'] != 'R2':
                errors.append(f"宽 scope 风险未升级: {p['perm']}")
        seen[p['perm']] = p
    # 每个 contract 方法都有归属
    for dart in CONTRACT.glob('*.dart'):
        for m in METHOD_RE.finditer(dart.read_text('utf-8')):
            name = m.group(1)
            if name.startswith('_'):
                continue
            if not any(name in p.get('methods', []) for p in perms):
                errors.append(f"contract 方法未登记权限: {dart.name}::{name}")
    # 生成物同步
    gen = subprocess.run([sys.executable, str(ROOT / 'tool/gen_perm_catalog.py'), '--check'],
                         capture_output=True, text=True)
    if gen.returncode != 0:
        errors.append('mod_perm_catalog.g.dart 与 permissions.json 不同步（请重新生成）')
    print(f"权限目录审计：{len(perms)} 条权限，{len(list(CONTRACT.glob('*.dart')))} 个能力文件，"
          f"{len(list(TESTS.rglob('*_test.dart')))} 个测试文件")
    for e in errors:
        print('  ✗', e)
    print('  ✓ 通过' if not errors else f'  共 {len(errors)} 项违规')
    return 1 if errors and '--fatal' in sys.argv else 0

if __name__ == '__main__':
    raise SystemExit(main())
```

**(2) `tool/mod_boundary_audit.py`（边界静态检查，补 `layer_audit` 的盲区）**

```
扫描对象：lib/contract/**、lib/mod/**（排除 mod/dev/** 与 ui_kit/** 的 Flutter 允许项）
硬规则：
  R1  lib/contract/**    禁 import: base/ domain/ surface/ mod/ flutter/ dart:io dart:isolate dart:mirrors
  R2  lib/mod/perm/**    禁 import: flutter/ dart:io dart:isolate dart:mirrors surface/ permission_handler
                         禁出现标识符: gh_auth GhOAuth AccessToken refreshToken secureStorage
                                       permission_handler Clipboard OgLSaf OgLStorage
  R3  lib/mod/**（除 ui_kit/）禁 import: surface/ flutter/（ui_kit 除外）
  R4  lib/mod/capabilities/** 只允许 import: contract/ kernel/ base/ domain/（禁 surface、禁 dart:io 直连）
  R5  lib/mod/perm/** 中 `PermAllow._(` 只允许出现在 mod_perm_gateway.dart
  R6  surface/** 禁 import: mod/（facade 只收闭包）
  R7  domain/ base/ kernel/ 禁 import: mod/ contract/
  R8  lib/mod/perm/** 禁 `print(`（走注入的 log port）
每条违规输出 文件:行: 规则号；`--selftest` 在临时副本注入一条违规必须被抓到
```

**(3) `tool/mod_manifest_audit.py`（`examples/mods/**` 与测试夹具）

| 检查 | 规则 |
|---|---|
| id 反向域名 `^[a-z][a-z0-9]*(\.[a-z0-9-]+)+$`，长度 ≤ 64 | 否则 fatal |
| `level ∈ {M0..M4}`；`permissions` 每条解析成功、在目录中、`minLevel ≤ level` | 否则 fatal |
| `apiVersion` 等于当前 `contract/api_version`；`minAppVersion` 不高于 pubspec 版本 | 否则 fatal |
| `contributes.pages[].slots` ⊆ slot 白名单；`scope ∈ {repo, global}`；`entry` 在 `main.dart` 里存在（文本级） | 否则 fatal |
| `assets` 总大小 ≤ 1 MB；`icon` ≤ 96 KB | 否则 fatal |
| `level == M0` 时不得有 `main.dart` 代码贡献；`level < M3` 时不得声明 `ui:*`；`level < M2` 时不得声明 `*:write` | 否则 fatal |
| 每个 `examples/mods/<id>` 的 manifest 的每条 permission 能通过 `perm_audit` 的目录校验 | 否则 fatal |

**(4) `tool/mod_ui_audit.py`（或扩 `ui_audit.py` 扫描路径）**

- 扫描 `lib/mod/ui_kit/**`：颜色/圆角/间距/字号只能来自 `ModTheme` 令牌（同 `ui_audit` 的 `OgLSpace`/`OgLRadius` 规则）；禁 `Colors.*` 字面量（`Colors.transparent` 例外）。
- 扫描 `examples/mods/**/main.dart`：禁 `import 'package:flutter`、`import 'dart:io'`、`Scaffold`、`Navigator.`、`Overlay`（Mod 只能用 `ModUiKit`）。
- 品牌禁用词表：`OhGithubLost`、`官方`、`Official`、`系统设置`（用于 Mod 可见文案，`--allow-i18n-exempt` 仅测试夹具）。

**(5) `gate_of_gates.py` 注册（4 条）**

```python
('perm_audit',         ['--fatal'], '权限目录审计'),
('mod_boundary_audit', ['--fatal'], 'Mod 边界审计'),
('mod_manifest_audit', ['--fatal'], 'Mod 清单审计'),
('mod_ui_audit',       ['--fatal'], 'Mod UI 审计'),
# 并为每条加反向验证（临时副本注入违规必须 exit 1），与现有 GATES 同列
```

**(6) 既有门禁需要的小改（不改变现有语义）**

| 脚本 | 改动 |
|---|---|
| `layer_audit.py` | `ALLOWED_TOP_DIRS` 加 `mod`、`contract`；`RANK` 加 `mod`（mod > domain，且 mod 允许 import contract）；规则：`contract` 仅 `kernel/contract` 与 `contract` 自身；`surface` 不得 import `mod`（由 `mod_boundary_audit` 兜底也行） |
| `contract_audit.py` | 文件头层级表加 `'mod': 'L2.5'`、`'contract': 'L2.5'`；`PLATFORM_ALLOW` 不变（`mod/perm` 不得判平台，平台在 `platform/` 门面） |
| `facade_audit.py` | facade 类型面规则：`ModHostFacade` 不得出现 `lib/mod` 类型；`surface` 不得 import `lib/mod` |
| `size_audit.py` | 新文件阈值照旧（>1500 行 fail）；`mod_perm_catalog.g.dart` 入选生成物白名单（生成文件按条目数豁免，需登记理由） |
| `docs_audit.py` | 本文档与 `permissions.json` 版本戳对齐（`v27.2.0`） |
| `i18n_scan.py` | 若开 `mod` 分片：登记进分片表；过渡期用 `shell.modPerm.*` 则无需改 |
| `ui_audit.py` | 把 `lib/mod/ui_kit/**` 纳入扫描路径（或由 `mod_ui_audit` 独占） |

### 7.4 威胁 → 测试/门禁 对照

| 威胁 | 单测（7.1） | 对抗（7.2） | 门禁（7.3） |
|---|---|---|---|
| T-01 读 token | `policy`（contract 无 token 入口）+ 编译期不可达 | 沙箱测试：Mod 代码里 `import 'gh_auth.dart'` 编译不过（`examples` 负例） | `mod_boundary_audit` R1/R2 |
| T-02 外带 | `net_proxy_test` | A（凭证头/跨主机） | `mod_boundary_audit` R2（禁直连 `dart:io`） |
| T-03 SSRF | `grammar/scope` | A 全表 | `perm_audit`（scope 形态） |
| T-04 DNS 重绑 | — | B | `mod_boundary_audit`（网络只能在 `base/net/net_proxy.dart`） |
| T-05 路径穿越 | `scope` | C | `perm_audit`（fs 目录）+ `mod_manifest_audit` |
| T-06 KV 配额 | `limits` | D | `perm_audit`（limits 合法） |
| T-07 资源 | `limits` / `policy` | J | `perm_audit`（上限 ≤ 硬顶） |
| T-08 跨账号 | `revoke_epoch` | E | — |
| T-09 后台滥用 | `limits` | — | `perm_audit`（task limits） |
| T-10 UI 冒充 | `ui_spoof` | F | `mod_ui_audit`、`facade_audit` |
| T-11 确认疲劳 | `confirm_flood` | G | `perm_audit`（confirm limits） |
| T-12 静默扩权 | `token` / `catalog_sync` | — | `perm_audit`（minLevel）+ `mod_manifest_audit` |
| T-13 令牌伪造 | `token` / `confirm` | — | `mod_boundary_audit` R5 |
| T-14 供应链 | — | — | `mod_manifest_audit`（签名状态字段并入 G5） |
| T-15 通知/剪贴板 | `clipboard_test` | — | `perm_audit`（无 `clipboard:read`） |
| T-16 崩溃隔离 | `crash_loop` | H | — |
| T-17 审计伪造 | `audit_format` / `audit_failure` | I | `mod_boundary_audit` R2（perm 不 direct-io 之外仅经 sink） |
| T-18 事件泄漏 | `policy`（事件 payload 白名单） | — | `perm_audit`（event 枚举） |
| T-19 撤销竞态 | `revoke_epoch` | — | — |
| T-20 上下文越权 | `policy` | F | `mod_boundary_audit` R6 |

### 7.5 CI / 基线

- 新增 4 支脚本进 `.github/workflows/ci.yml` 严格模式；`gate_of_gates.py` 增加 4 条 + 4 个反向注入用例（否则「门禁没扫到东西还报绿」——见 `gate_of_gates.py` 顶部说明）。
- `perm_audit` 的「覆盖矩阵」输出进入 CI 摘要（权限 → 测试文件），不设百分比基线，要求**未覆盖 = 0**。
- `size_audit` 对 `examples/mods/**` 不设限（示例本就该小，另由 `mod_manifest_audit` 限 assets 大小）。
- 所有新脚本必须在临时空 CWD 下仍能工作（`__file__` 定根），由 `gate_of_gates` 自动验证。

---

## 8. 落地顺序与风险

### 8.1 分阶段（与 P5「Mod 宿主」并行/前置，总计约 7 周，可拆 4 个 PR）

| 阶段 | 内容 | 交付物 | 验收（可验证） | 依赖 |
|---|---|---|---|---|
| **G0 契约与门禁先行**（1 周） | `contract/permissions.json` v0、`gen_perm_catalog.py`、`perm_audit.py` 骨架、`mod_boundary_audit.py` 骨架、`layer_audit`/`contract_audit` 的 mod/contract 槽位、本文档登 `archive/plans/` | 权限 JSON + 生成器 + 3 支脚本（含 selftest 反例） | 4 支门禁在「空实现」下也能扫到对象并拦下注入的违规；已有门禁全绿 | 无 |
| **G1 纯函数核心**（2 周） | `mod_perm_types/grammar/scope/catalog/token/policy/limits`（零 IO、零 Flutter） | 8 个文件 + 6 组单测（决策表、真值表、fuzz） | §3.3 真值表逐格断言；grammar 语料 100% 通过；`perm_audit --fatal` 绿；无宿主接入，feature flag 关闭 | G0 |
| **G2 授予/确认/审计/撤销**（2 周） | `grants`（文件存储）、`confirm`（端口 + nonce）、`audit`（JSONL + 写前 + 脱敏 + 轮转）、`revoke/epoch`、`ModPermGuard`、`NoticeCenter` 端口、i18n（`shell.modPerm.*`） | 5 个文件 + 5 组单测 + 设置页「Mod 权限」只读骨架（无 Mod 时隐藏） | 首次启用/收窄/撤销/账号切换/审计失败 5 条流程可手测；审计 JSONL 字段校验脚本通过；`perm_audit` 覆盖 100% | G1 |
| **G3 只读能力 MVP（M1）**（2 周） | `ModRpcEndpoint` + `ModHost`（仅 enabled 状态机 + 通道绑定）+ `repo/issue/search/account/storage/notify/event/task` 宿主实现 + `ModTestHost` + 1 个只读示例 `star-tagger` | 端点、能力实现、`examples/mods/star-tagger`（或 `depgraph` 的只读版） | 只读 Mod 能列仓库/读 README/写自己的 KV/发 1 条通知；未授权调用 100% deny 且日志有 `OGL-MOD-202`；卸载零残留（清单逐项核对） | G2 |
| **G4 写入与二次确认（M2）**（1 周） | `issue:write`/`repo:write` 宿主实现；确认流程端到端；写前审计；批量合并确认；会话豁免 | 能力实现 + 端到端测试 + 审计样例 | 写操作 100% 先确认后写前审计；拒绝/超时/重放/改参 4 类用例通过；`OGL-MOD-206/205/207` 有数据 | G3 |
| **G5 UI 扩展 + 平台代理（M3/M4）**（2 周） | `ModUiKit` + `ModUiScope` + `ModHostFacade`（surface 侧）+ `ui:page`/`ui:slot`；`net:proxy`（`base/net/net_proxy.dart`）；`fs:moddir`；`clipboard:write`；Dev 热载最小版 | UI 组件、facade、`net_proxy.dart`、示例 `depgraph`（M3） | golden：Mod 页必含宿主 chrome+徽标；SSRF 语料 100% 拒；钉 IP 生效；路径语料 100% 拒；剪贴板拦截生效 | G4 |
| **G6 收口与预演**（1 周） | 全部 4 支门禁进 `gate_of_gates`；`CONTRACT_CHANGELOG` 记录；文档 `MOD_API.md`（由 `gen_mod_docs.py` 生成）；`docs/guidelines/GATES_REFERENCE` 更新；权限升级/Dev 模式的用户文案评审 | 文档 + CI 配置 | `ci.yml` 严格模式通过；`gate_of_gates --fatal` 通过；`dart test test/mod` 全绿；无豁免项 | G5 |

**如果 P5 排期紧**：最低可先落 **G0+G1+G2**（没有运行时的权限网关）——它们是纯函数与存储，风险最低，且之后任何能力实现都必须先过它，避免「先写能力再补权限」的返工。

### 8.2 改动清单（哪些文件会被动到）

| 类型 | 文件 |
|---|---|
| 新增（mod） | `lib/mod/perm/**`（§2.1）、`lib/mod/host/**`、`lib/mod/capabilities/**`、`lib/mod/ui_kit/**` |
| 新增（contract） | `lib/contract/**`（`permissions.json`、models、capabilities、events、manifest、`api_version.dart`） |
| 新增（base） | `lib/base/net/net_proxy.dart`（+ `net_proxy_io.dart` 如需） |
| 新增（surface） | `lib/surface/facade/mod_host_facade.dart` |
| 修改（kernel） | `lib/kernel/contract/module.dart`（`ModuleLayer.mod`）；`tool/boot_manifest` 对应条目与 `verify_boot_define.py` 清单 |
| 修改（装配） | `lib/main.dart`（构造 `ModPermGateway`/`ModHost`/`ModHostFacade`、注册 DI、注入闭包） |
| 修改（surface） | repo 页 tab、底栏「更多」、设置页、发现页、命令面板：读 `ModHostFacade` 空列表时零行为差异；设置 → Mod 权限页（G2 骨架） |
| 修改（tool） | `layer_audit.py`、`contract_audit.py`、`facade_audit.py`、`gate_of_gates.py`、`ci.yml`；新增 `perm_audit.py`、`mod_boundary_audit.py`、`mod_manifest_audit.py`、`mod_ui_audit.py`、`gen_perm_catalog.py` |
| 文档 | `ARCHITECTURE.md`（加 L2.5）、`ARCHITECTURE_COM.md`、`SURFACE_LAYERING.md`、`docs/guides/MOD_API.md`（生成）、`CONTRACT_CHANGELOG.md`、`archive/plans/ARCHITECTURE_REORG_PLAN.md` §6.2 增补 `clipboard:write` 与「免费但登记」说明 |

### 8.3 风险与对策

| # | 风险 | 概率 | 影响 | 对策 / 残留 |
|---|---|---|---|---|
| R1 | **Isolate 不是安全边界**：VM/native 层漏洞、同进程内存被读，能绕过网关 | 中 | 高 | 已在 §1.2 H5 声明；v2 用签名 + 独立进程/WASM；在此之前把 Mod 来源约束在「用户显式导入/开发者模式」（T-14）；不声称「沙箱安全」 |
| R2 | **Dart AOT 不能在运行期动态加载 Mod 源码**（Flutter release 无源码编译），P5 的「Dart Mod」加载方式可能不成立 | 高 | 高 | 这是 P5 的技术前提，需**前置 spike**：预编译 AOT 快照/独立入口、或受限解释器、或 Mod 只做 M0 声明式/M1 极简脚本。**权限网关对此解耦**（接口不依赖加载方式）；若只能 M0，则网关工作量下调到 G0–G2 |
| R3 | 授权粒度太细，manifest 难写、AI 易写错 | 中 | 中 | 目录提供 **preset**（`readonly` / `reader+` / `writer` / `ui` / `platform`）由生成器展开；`oglmod check` 直接报「缺少哪条」 |
| R4 | 确认疲劳导致用户习惯性点允许 | 中 | 高 | R3 逐次；批量合并；会话豁免；连续拒绝 3 次自动暂停；确认文案用「动作+对象」而非术语 |
| R5 | 新层 `mod` 打破现有分层门禁/装配顺序 | 中 | 中 | G0 先改 `layer_audit`/`contract_audit` 并补负例；`boot_manifest`/`verify_boot_define` 同步；每步 `--fatal` 绿才合 |
| R6 | 网关成为热路径瓶颈（每请求 10 步） | 低 | 低 | 纯函数 + 内存表，预算 < 50 µs/次（`perf_audit` 之外的单测微基准可加）；不允许在网关里做 IO（除写前审计） |
| R7 | 审计 IO 让写操作变慢或失败 | 中 | 中 | 写前审计仅 R3；`writeAhead` 只 `flush` 不 `fsync`；失败语义明确（写被拒）；R1/R2 采样 |
| R8 | 钉 IP 与 CDN/多 IP 冲突（GitHub 多地址） | 低 | 低 | 取解析列表的第一个公网地址并钉住；失败时重试由 Mod 发起（重新解析、全量校验）；不做连接池跨请求复用 |
| R9 | Dev 模式目录（共享存储）被其他 App 改写 | 中 | 中 | Dev 模式仅显式开启 + 每次热载确认 + 界面常驻警告；正式启用仍走「导入副本到私有目录」；`OGL-MOD-107` 落审计 |
| R10 | 新 i18n 分片触发 38 语种门禁 | 中 | 低 | G2 用 `shell.modPerm.*`；`mod` 分片放 G5 后专项 |
| R11 | 设置页出现第二个「权限」入口，用户混淆系统权限 vs Mod 权限 | 中 | 低 | 文案区分：设置 →「应用权限」= 系统权限（现有）；设置 →「Mod」→ 某 Mod →「它可以使用」= Mod 权限；后者不改系统权限 |
| R12 | 示例 Mod 未签名被用户当作可信 | 中 | 中 | 导入页/启用页都显示「未签名」+ 来源（导入文件/开发者目录）；v2 签名后可显示「已签名」 |
| R13 | 网关与 `HostCapabilityImpl` 之间漏一个「未走 authorize 的构造路径」 | 低 | 高 | `PermAllow` 私有构造 + endpoint 唯一持有；`mod_boundary_audit` R5 断言构造点唯一；code review 检查清单 |
| R14 | 账号切换清理不彻底，缓存/文件跨账号残留 | 低 | 高 | `account_switch_leak_test` 必过；KV/文件命名空间按账号；宿主读缓存切换即失效（已有） |
| R15 | 模型/文档与实现漂移 | 中 | 中 | `permissions.json` 单一真源 + 生成器 + `perm_audit --check`；`MOD_API.md` 由源码生成 |

### 8.4 需拍板的开放问题（建议默认值已给）

| # | 问题 | 建议默认 | 影响 |
|---|---|---|---|
| Q1 | 是否为 `mod` 新增 `ModuleLayer` 枚举值 | **是**（一行 + 门禁表） | 否则宿主只能伪装成 `surface` 模块 |
| Q2 | R3 授权默认会话级还是持久 | **会话级**（用户可勾「保持到撤销或更新」） | 降低长期风险，增加一次确认成本 |
| Q3 | `net:proxy` 是否允许子域通配 | **否**（v1 精确主机；v2 视需求加 `*.` 且限一层 + PSL 校验） | 白名单可维护性 |
| Q4 | `clipboard:write` 是否进 §6.2 正式表 | **是**（并补 `event:subscribe`/`log:write`/`settings:own` 的「免费但登记」） | 与计划文档一致性 |
| Q5 | 审计保留期与导出格式 | 14 天、JSONL、经 SAF 导出；可调 7–30 天 | 隐私与排障平衡 |
| Q6 | Dart Mod 的运行时加载方式（见 R2） | 前置 spike 决定；网关不依赖 | P5 可行性 |
| Q7 | `ModDialog` 是否允许宿主外的自定义布局 | **否**（宿主渲染） | 防钓鱼 |

### 8.5 一句话验收

> **一个只申请 `repo:read(octo-org/*)` 的 Mod，在未授权时做不了任何事；授权后只能读 `octo-org` 的仓库；拿到别的 owner 的仓库引用会得到 `outOfScope`；试图读 token 在 contract 层就编译不过；写操作每次都要用户点一次「允许」并留下审计；撤销后下一次调用立刻 `staleGrant`；卸载后磁盘上没有任何它的痕迹。**

---

## 附录 A：`lib/contract/permissions.json` 片段

```json
{
  "schema": 1,
  "apiVersion": 1,
  "appVersion": "27.2.0",
  "permissions": [
    {
      "perm": "repo:read(owner/*)",
      "domain": "repo", "verb": "read", "minLevel": "M1", "level": "M1",
      "risk": "R1", "baseRisk": "R1",
      "scopeForms": ["public", "owner/*", "owner/repo", "*"], "defaultScope": "public",
      "scopeRisk": {"*": "R2"},
      "free": false, "confirm": {"atEnable": true, "perCall": false, "perSession": false},
      "limits": {"perMin": 60, "burst": 10, "hardPerMin": 120, "respBytes": 524288},
      "methods": ["repo.readme", "repo.tree", "repo.file", "repo.listStarred"],
      "impl": "host.repo.read",
      "notes": "可见性由宿主判定；* 仅 R2 确认后可用"
    },
    {
      "perm": "net:proxy:api.github.com",
      "domain": "net", "verb": "proxy", "minLevel": "M4", "level": "M4",
      "risk": "R2", "baseRisk": "R2",
      "scopeForms": ["exact-host"], "defaultScope": null,
      "free": false, "confirm": {"atEnable": true, "perCall": false, "perSession": true},
      "limits": {"perMin": 20, "burst": 5, "hardPerMin": 30, "respBytes": 524288, "timeoutMs": 5000, "maxHosts": 2},
      "methods": ["net.httpGet"],
      "impl": "host.net.proxy",
      "notes": "仅 https:443；公网；钉 IP；无凭证；不跟随重定向"
    },
    {
      "perm": "clipboard:write",
      "domain": "clipboard", "verb": "write", "minLevel": "M4", "level": "M4",
      "risk": "R2", "baseRisk": "R2",
      "scopeForms": ["none"], "defaultScope": null,
      "free": false, "confirm": {"atEnable": true, "perCall": true, "perSession": false, "onCall": "banner"},
      "limits": {"perMin": 3, "bytes": 4096},
      "methods": ["clipboard.writeText"],
      "impl": "host.clipboard.write",
      "notes": "只写不读；token_scanner 拦截；宿主确认条"
    }
  ]
}
```

## 附录 B：`ModPermGateway` 公共接口（仅供 `ModHost` 与测试使用）

```dart
// lib/mod/perm/mod_perm_gateway.dart（宿主内部 API，不导出到 contract）
abstract interface class ModPermGate {
  /// 唯一裁决入口。绝不抛异常（异常 → PermDeny(internalError)）。
  Future<PermDecision> authorize(PermRequest request);

  /// 用户在确认窗做出选择后由 endpoint 调用（一次性）。
  Future<void> resolveConfirm(String confirmId, {required bool approved});

  /// 启用时签发（spawn 之后、首个 RPC 之前）；grant 非法 → 抛 PermConfigError（调用方拒绝启用）。
  Future<PermToken> issueToken({required String modId, required ModArtifact artifact, required GrantRecord grant});

  /// 增量授权/收窄/撤销（单条或全部）；内部 epoch++、invalidate、事件。
  Future<void> updateGrant(String modId, {required List<String> keepPerms, required List<String> denyPerms});

  /// 账号切换（null = 登出）。
  Future<void> onAccountSwitch(String? accountId);

  /// 包替换 / apiVersion 变更。
  Future<void> onArtifactChanged(String modId, ModArtifact next);

  /// 卸载清理（grant/token/KV/files/log 索引/slot）。
  Future<void> onUninstall(String modId);

  /// 后台任务 / 事件 / 心跳（供 ModHost 调用，非 Mod 可调）。
  void onHeartbeat(int channelId);
  ModPermGuard get guard;
  ModPermCatalog get catalog;
}
```

## 附录 C：错误码回传映射（给 Mod 开发者看的稳定表）

| `PermDenyReason` | Mod 侧可见 code | 建议 Mod 行为 | 是否审计 |
|---|---|---|---|
| `notGranted` / `notEnabled` | `OGL-MOD-202` 风格 `E_PERM_NOT_GRANTED` | 隐藏入口 / 引导用户在设置里授权 | 采样 |
| `outOfScope` | `E_PERM_OUT_OF_SCOPE` | 换目标或提示用户收窄范围 | 是 |
| `staleGrant` / `accountMismatch` | `E_PERM_STALE` | 重新请求授权（宿主会引导） | 是 |
| `confirmDenied` / `confirmTimeout` | `E_PERM_CONFIRM_DENIED` | 停止重试，展示取消态 | 是 |
| `confirmFlood` | `E_PERM_CONFIRM_FLOOD` | 退避 ≥ 60 s | 是 |
| `rateLimited`（含 `retryAfter`） | `E_PERM_RATE_LIMITED` | 等 `retryAfter` | 是 |
| `quotaExceeded` | `E_PERM_QUOTA` | 清理自己的 KV/文件后重试 | 是 |
| `busy` / `timeout` | `E_PERM_BUSY` / `E_PERM_TIMEOUT` | 退避重试（≤ 1 次） | 是 |
| `invalidArgs` / `responseTooLarge` | `E_PERM_BAD_REQUEST` | 修代码 | 是 |
| `hostNotAllowed` / `privateAddress` / `redirectBlocked` / `tlsFailed` | `E_NET_BLOCKED` | 修代码（不要重试） | 是 |
| `pathRejected` | `E_FS_BLOCKED` | 修代码（不要重试） | 是 |
| `auditUnavailable` / `internalError` | `E_HOST_UNAVAILABLE` | 提示稍后再试 | 是（宿主侧必记） |
