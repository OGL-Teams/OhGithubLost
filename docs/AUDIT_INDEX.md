# 审计总索引（九批 + 规范专项）

> 现行执行工作流见 [`guides/AUDIT_WORKFLOW.md`](guides/AUDIT_WORKFLOW.md)（批次设计、三视角分工、cross 裁决、文件所有权派单、时间盒与 backlog）。
> 历史批次约定见 [`AUDIT_PLAN.md`](AUDIT_PLAN.md)：每批 A/B/C 三视角并行、只审不改，主会话交叉裁决。
> 本索引是审计记录的总账；**新增任何审计报告必须同时更新本文件**。
> 目录职责 / Directory responsibilities：历史一次性审计（批次 / 专项 / 修复笔记）在仓库根 [`archive/legacy/`](../archive/legacy/)；
> 已迁出的系统性审计（任务书 / 报告 / 席位子目录）在 [`archive/audits/`](../archive/audits/)；旧计划与方法快照在 [`archive/plans/`](../archive/plans/)；
> `docs/` 内只剩仍在用的 [`audits/audit16/`](audits/audit16/README.md) 与 [`plans/`](plans/)（v29 计划 + 两份规范）；
> 归档总说明见 [`archive/README.md`](../archive/README.md)；使用与运维手册在 [`guides/`](guides/)；顶层仅留长期规范与本索引（见 [`README.md`](README.md)）。
> 本索引中指向 `archive/` 的条目均为**历史快照**（结论有日期，不随现行规范更新）。

> **更新时间 / Last Updated**：2027-01-02 05:10:00　**对应版本 / Version**：v29.0.1

## 汇总表

| 批次 | 范围 | A / B / C 报告 | 交叉报告 | 状态 |
|---|---|---|---|---|
| 1 | 网络传输层 | [`audit_b1_a.md`](../archive/legacy/audit_b1_a.md) / [`b`](../archive/legacy/audit_b1_b.md) / [`c`](../archive/legacy/audit_b1_c.md) | [`audit_b1_cross.md`](../archive/legacy/audit_b1_cross.md) | 已收口 |
| 2 | 磁盘一致性层 | [`audit_b2_a.md`](../archive/legacy/audit_b2_a.md) / [`b`](../archive/legacy/audit_b2_b.md) / [`c`](../archive/legacy/audit_b2_c.md) | [`audit_b2_cross.md`](../archive/legacy/audit_b2_cross.md) | 已收口 |
| 3 | GitHub API 层 | [`audit_b3_a.md`](../archive/legacy/audit_b3_a.md) / [`b`](../archive/legacy/audit_b3_b.md) / [`c`](../archive/legacy/audit_b3_c.md) | [`audit_b3_cross.md`](../archive/legacy/audit_b3_cross.md) | 已收口 |
| 4 | 下载管理链路 | [`audit_b4_a.md`](../archive/legacy/audit_b4_a.md) / [`b`](../archive/legacy/audit_b4_b.md) / [`c`](../archive/legacy/audit_b4_c.md) | [`audit_b4_cross.md`](../archive/legacy/audit_b4_cross.md) | 已收口 |
| 5 | 认证 / 会话 / 权限 | [`audit_b5_a.md`](../archive/legacy/audit_b5_a.md) / [`b`](../archive/legacy/audit_b5_b.md) / [`c`](../archive/legacy/audit_b5_c.md) | [`audit_b5_cross.md`](../archive/legacy/audit_b5_cross.md) | 部分（G1 测试缺口列为专项） |
| 6 | UI 层与状态管理 | [`audit_b6_a.md`](../archive/legacy/audit_b6_a.md) / [`b`](../archive/legacy/audit_b6_b.md) / [`c`](../archive/legacy/audit_b6_c.md) | [`audit_b6_cross.md`](../archive/legacy/audit_b6_cross.md) | 已收口（切号失效链路 P1 记录） |
| 7 | 主题 / 字体 / 令牌警告 | [`audit_b7_a.md`](../archive/legacy/audit_b7_a.md) / [`b`](../archive/legacy/audit_b7_b.md) / [`c`](../archive/legacy/audit_b7_c.md) | [`audit_b7_cross.md`](../archive/legacy/audit_b7_cross.md) | 已收口 |
| 8 | i18n 与门禁体系 | [`audit_b8_a.md`](../archive/legacy/audit_b8_a.md) / [`b`](../archive/legacy/audit_b8_b.md) / [`c`](../archive/legacy/audit_b8_c.md) | [`audit_b8_cross.md`](../archive/legacy/audit_b8_cross.md)（事后补写） | 部分（批 9 修 7 项，余 8 项按 P2 排队） |
| 9 | 规范专项审查（分层桥接 / UI 动效 / 门禁契约） | [`audit_spec_a.md`](../archive/legacy/audit_spec_a.md) / [`b`](../archive/legacy/audit_spec_b.md) / [`c`](../archive/legacy/audit_spec_c.md) | [`audit_spec_cross.md`](../archive/legacy/audit_spec_cross.md) | 已收口（修复记录 `audit_spec_a_c_fixed.md` / `audit_spec_b_fixed.md`；剩余见收敛总表） |
| 10 | 发布后复查（下载 / DNS 功能） | [`postrelease_download_audit.md`](../archive/legacy/postrelease_download_audit.md) / [`postrelease_dns_audit.md`](../archive/legacy/postrelease_dns_audit.md) | 主会话交叉 | 已收口（12.6.1 / 12.6.2 修复） |
| 11 | UI 全面审查（控件语义 / 动效 / 操作逻辑 / 屏幕尺寸 / 输入方式） | [`audit_ui_full.md`](../archive/legacy/audit_ui_full.md) | 主会话交叉 | 部分（P1/P2 已修，真机专项按报告排期） |
| audit15 | 强化工作流全仓审计：7 批 × 3 视角（kernel / domain / base / mod / surface / 并发 / 发布·构建·CI） | 13 份报告，见 [`archive/audits/audit15/README.md`](../archive/audits/audit15/README.md) | 主对话逐批裁决（见 README 与 [`AUDIT_WORKFLOW.md`](guides/AUDIT_WORKFLOW.md)） | 批 1–5 已收口（P1 已修，CI 绿）；批 6、7 未执行 |

## 各批 P0 / P1 口径

P0/P1 计数取自各交叉报告**确证并裁决后**的口径（原始发现数见各 cross 文件头部，普遍大于确证数；候选经复读否决的不计入）：

| 批次 | 确证 P0 | 确证 P1 | 备注 |
|---|---|---|---|
| 1 | 0（2 个 P0 候选复核降级为 P1） | 多组确证 | 206 回执、凭证头集合、DoH 降级等 |
| 2 | 2（B2-A-01 / B2-A-05；1 个 P0 候选降级待议） | 6 组 | 53 条原始发现 |
| 3 | 1（`lockIssue` 用 PATCH） | 7 组确证中含 | 48 条原始发现，已修 7 组（含 1 P0），G4 经 CI 裁决否决 |
| 4 | 1（归档下载绕过令牌门禁） | 3 | 41 条原始发现 |
| 5 | 0 确证（G1 测试缺口 C-11 标 P0 未修，列专项） | 多组（guest 状态机、401 误标、KV 损坏等） | 37 条原始发现 |
| 6 | 2（四线新增 UI 绕过 generation 防线） | 1（另 1 P0 候选否决） | 65 条原始发现 |
| 7 | 1（refreshState 通知自激回归） | 多组（主题 TextStyle、字体缓存等） | — |
| 8 | 2（B8-A-01 i18n dict 值、B8-C-01 门禁死描述）——**均由批 9 修复** | 含 B8-C-02 门禁 CWD（批 9 修复） | 可核对 15 项：已修 7 / 未修 8 |
| 9 | 1 确证（X-01 门禁在错误 CWD 静默全绿，批 9 已修） | 报告分布 P1×16（A4/B5/C7） | 53 条原始发现（A13/B23/C17） |
| audit15 | 0 确证（各报告均列「已核实无缺陷」小节） | ≈ 40–50 条（批 1–5 逐表计数 49 条） | 13 份报告、≈ 350 条原始发现（逐表计数 326 条）；P1 与关键 P2 已修，CI 绿 |

> 批 1–7 的逐条 P0/P1 编号以各 cross 报告正文的裁决表为准；本表只给量级与要点。
> 批 8 遗留缺口（供应链、i18n 插值转义、runtime 接线）见 `audit_b8_cross.md`「批 9 仍明确留下的缺口」。

## audit15（2026-12-27 – 2026-12-28，落实强化工作流）

强化工作流的规范见 [`guides/AUDIT_WORKFLOW.md`](guides/AUDIT_WORKFLOW.md)。报告归档在
[`archive/audits/audit15/`](../archive/audits/audit15/README.md)，批次构成与统计以该 README 为准；本节只登记路径与结论量级。

| 批 | 范围 | 报告（audits/audit15/） |
|---|---|---|
| 1 | kernel / contract / platform；`domain/gh`；仓库页 / 搜索 / 仪表盘 / 个人页 | [`b1a_kernel.md`](../archive/audits/audit15/b1a_kernel.md) · [`b1b_domain_gh.md`](../archive/audits/audit15/b1b_domain_gh.md) · [`b1c_repo_search.md`](../archive/audits/audit15/b1c_repo_search.md) |
| 2 | base（disk / net / log）；`domain/ix` + `mod` + `platform` + `contract`；其余 pages | [`b2a_base.md`](../archive/audits/audit15/b2a_base.md) · [`b2b_ix_mod.md`](../archive/audits/audit15/b2b_ix_mod.md) · [`b2c_pages_rest.md`](../archive/audits/audit15/b2c_pages_rest.md) |
| 3 | `surface/controller`；`surface/view` + settings / profile / about / drafts / license；导航 · 跨层数据流 · 错误文案 | [`b3a_controller.md`](../archive/audits/audit15/b3a_controller.md) · [`b3b_view_settings.md`](../archive/audits/audit15/b3b_view_settings.md) · [`b3c_nav_flow.md`](../archive/audits/audit15/b3c_nav_flow.md) |
| 4 | 并发与竞态；生命周期与资源泄漏；状态机与边界 | [`b4a_concurrency.md`](../archive/audits/audit15/b4a_concurrency.md) · [`b4b_lifecycle.md`](../archive/audits/audit15/b4b_lifecycle.md) · [`b4c_states.md`](../archive/audits/audit15/b4c_states.md) |
| 5 | 发布 · 构建 · CI（`tool/*.py` 门禁脚本、`.github/workflows/*`、文档事实一致性） | [`b5_release_ci.md`](../archive/audits/audit15/b5_release_ci.md) |
| 6 / 7 | 测试质量；工具链 · 发布 · i18n 工程化 | 未执行 → 转入 v19-6 / v19-7（见 [`V19_PLAN.md`](../archive/plans/V19_PLAN.md)） |

## v18 专项（2026-12-11）

| 报告 | 主题 | 状态 |
|---|---|---|
| [`DEEP_AUDIT_2026-12-11.md`](../archive/audits/DEEP_AUDIT_2026-12-11.md) | v18 全面审计：分层真实状态、God 文件、错误语义、UI 细节、门禁盲区、宣发/仓库规整 | 进行中（P0/P1/P2 已落地，P3 分文件待续） |
| [`V18_REFACTOR_PLAN.md`](../archive/plans/V18_REFACTOR_PLAN.md) | v18 破坏性重构计划（P0–P5 阶段、验收、回滚、度量目标） | 已收口（P3 按分域拆分口径；P5 文档迁出转 v19-8） |

## v19 专项（2026-12-30）

| 报告 | 主题 | 状态 |
|---|---|---|
| [`V19_PLAN.md`](../archive/plans/V19_PLAN.md) | v19 下一阶段计划：运行期可信与收口（大文件 / 门面收敛 / 未接线 API / 覆盖率 / arm64 / 文档迁出 / i18n） | 进行中（v19-1 已落） |
| [`LAYER_FIT_REPORT.md`](audits/audit16/LAYER_FIT_REPORT.md) | audit16 层级功能拟合：6 个自动判定（层间矩阵 / 桥出口 / 页面可达 / 设置字段 / 事件闭环 / GhApi 接线率），P1×1 已修 | 已结案（结案说明见 [`README.md`](audits/audit16/README.md)） |
| [`V29_PLAN.md`](plans/V29_PLAN.md) | v29：UI 迭代（仓库/下载/发现页重写/设置时序/共享元素/UI 分级/README 鲁棒性）+ 7 批 × 3 代理审计 + 发布 v29 | 进行中 |
| [`RESERVE_API.md`](RESERVE_API.md) | 预备役 API 登记表（35 个已实现未接线的 GhApi 方法） | ✅ 唯一登记处 |

## 批外专项审计（一次性，同样需登记）

| 报告 | 主题 |
|---|---|
| [`audit_206.md`](../archive/legacy/audit_206.md) | 206 分段响应回执专项 |
| [`audit_submit_download.md`](../archive/legacy/audit_submit_download.md) | 提交 / 下载链路专项 |
| [`audit_ui.md`](../archive/legacy/audit_ui.md) | UI 层专项 |
| [`audit_net_data.md`](../archive/legacy/audit_net_data.md) | 网络 + 数据层专项 |
| [`audit_debug_empty_fail.md`](../archive/legacy/audit_debug_empty_fail.md) | 启动空白排查 |
| [`5layer-audit-todo.md`](../archive/legacy/5layer-audit-todo.md) | 五层审计遗留待办 |
| [`audit_layering_principles.md`](../archive/legacy/audit_layering_principles.md) | 层级桥接与模块独立原则只读专项 |
| [`audit_spec_a_c_fixed.md`](../archive/legacy/audit_spec_a_c_fixed.md) | 批 9 规范 / 契约修复记录 |
| [`audit_spec_b_fixed.md`](../archive/legacy/audit_spec_b_fixed.md) | 批 9 UI 动效 / 细节修复与未修理由 |
| [`download_fix_notes.md`](../archive/legacy/download_fix_notes.md) | 下载三件套修复笔记（LTS 前） |
| [`discover_polish_notes.md`](../archive/legacy/discover_polish_notes.md) | 发现页打磨逐项记录 |
| [`DOCUMENT_STYLE.md`](DOCUMENT_STYLE.md) | **文档体系统一契约**（双语格式 / 目录职责 / 层级口径 / 历史分界） |
| [`TAGS_FEATURE_PLAN.md`](../archive/plans/TAGS_FEATURE_PLAN.md) | 仓库 Tags 大版本目标层级与分阶段计划（双语正式） |
| [`CONVERGENCE_STATUS.md`](../archive/plans/CONVERGENCE_STATUS.md) | **待收敛条权威现状总表**（实测口径，含第九节批 12 结论） |
| [`MD3_AUDIT.md`](../archive/audits/MD3_AUDIT.md) | Material 3 合规审计（2026-11-15，90/100；十类评分 + 建议） |
| [`PERF.md`](guides/PERF.md) | 性能预算与实测 |

## 文档体例与翻译审查（2026-12-16）

| 报告 | 主题 | 状态 |
|---|---|---|
| `docs/RELEASE_INVENTORY.md` | 发布列表与文档覆盖总览（由 `tool/gen_release_inventory.py` 从发布元数据生成） | 持续维护 |
| `docs/DOCUMENT_STYLE.md` | 文档体系统一契约（双语格式 / 目录职责 / 历史分界） | 已执行 v12.6.10+ 全量收敛 |

本轮执行记录（报告存于工作区 `/var/minis/workspace/ogl-audit/`）：

| 报告 | 主题 | 结论 |
|---|---|---|
| `20-i18n翻译审查-A组.md` | ar cs da de el es fi fr he hi 全键三步式翻译审查 | 353 处译文，信息零丢失 |
| `21-i18n翻译审查-B组.md` | it ja ko ms nl no pl pt ro ru 全键三步式翻译审查 | 373 处译文，信息零丢失 |
| `22-i18n翻译审查-C组.md` | sv th tr uk vi zh zh_Hant 翻译审查与 ar/he RTL 核查 | 258 处译文，RTL 数字顺序正确 |
| `23-i18n翻译审查总报告.md` | 30 语言 × 1334 键机械审计与未译规模汇总 | 硬问题 0；未译键 55 → 专名白名单外 0 |
| `24-release说明重整-A组.md` | v12.6.10–v14.0.0 发布说明体例收敛 | 小节白名单化 + 补戳，67 条对照 |
| `25-release说明重整-B组.md` | v15.0.0–v18.0.2 发布说明体例收敛 | 补译 34 条，65 条对照 |
| `26-release说明重整-C组.md` | v18.0.3–v26.2.0 发布说明体例收敛 | 补译 4 条，77 条对照 |

本轮新增门禁：`tool/i18n_key_audit.py`（页面 `_t` 键必须存在于其绑定分片，已接入 CI）。

## 纪律

1. 新增审计报告（无论批次还是专项）落盘当天，必须在「汇总表」或「批外专项」登记，给出范围、三份报告与交叉结论路径、状态。
2. 交叉报告状态变化（收口 / 部分修 / 新增遗留）要回写状态列。
3. 本索引只登记事实与路径，不复制结论；结论以各 cross 文件为准。
