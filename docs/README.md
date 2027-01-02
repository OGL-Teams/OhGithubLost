# docs · 文档目录 / Documentation Index

> 本索引是文档域唯一入口，按 **Diátaxis 四型**组织：**教程 / Tutorial**（照做即成）、
> **操作 / How-to**（完成任务）、**参考 / Reference**（事实查询）、**阐释 / Explanation**（理解设计）。
> 历史审计报告不属四型，按目录职责归档；全部审计记录的索引见 [`AUDIT_INDEX.md`](AUDIT_INDEX.md)。
> 状态标注 / Status marks：✅ 现行有效 · 🕒 状态快照（结论有日期，引用前先核对现状）。

> **更新时间 / Last Updated**：2027-01-02 03:25:00　**对应版本 / Version**：v29.0.1

## 目录职责 / Directory responsibilities

| 目录 / Directory | 职责 / Responsibility | 读者 / Audience |
| --- | --- | --- |
| `docs/` 顶层 / Top level | 长期规范与总索引：本文件、`ARCHITECTURE.md`、`QUALITY_STANDARD.md`、`CONSISTENCY.md`、`DOCUMENT_STYLE.md`、`AUDIT_INDEX.md`、`AUDIT_PLAN.md` / Normative contracts and master indexes | 贡献者、审阅者 / Contributors, reviewers |
| [`docs/archive/`](archive/) | 历史一次性审计报告与修复笔记（结论有日期，按契约不改写） / Historical one-shot audits and fix notes (dated, not rewritten) | 追溯者 / Historians |
| [`docs/audits/`](audits/) | 近期系统性审计：任务书、报告、席位审计子目录 / Recent systematic audits: briefs, reports, seat-level audit subtrees | 审阅者 / Reviewers |
| [`docs/plans/`](plans/) | 已完成或过期计划、任务书、状态快照 / Completed or superseded plans, briefs, status snapshots | 贡献者 / Contributors |
| [`docs/guides/`](guides/) | 使用与运维手册、参考与操作指南 / User-facing and operations guides, references and how-tos | 使用者、运维者 / Users, operators |

## 规范 / Normative（长期裁决依据，本域最高权威）

| 文件 / File | 类型 / Type | 状态 / Status |
| --- | --- | --- |
| [`DOCUMENT_STYLE.md`](DOCUMENT_STYLE.md) | 文档体例契约 / Style contract | ✅ 自 v12.6.10 生效 |
| [`guides/VOICE_TECHNICAL.md`](guides/VOICE_TECHNICAL.md) | 技术人员文档口风细则 / Technical voice | ✅ |
| [`guides/VOICE_USAGE.md`](guides/VOICE_USAGE.md) | 使用文档口风细则 / Usage voice | ✅ |
| [`guides/VOICE_PROMOTIONAL.md`](guides/VOICE_PROMOTIONAL.md) | 宣传文档口风细则 / Promotional voice | ✅ |
| [`DESIGN_CONSTITUTION.md`](DESIGN_CONSTITUTION.md) | 设计宪法（**纯 MD3** 视觉权威） / Design constitution | ✅ 自 v17.2.0 生效 |
| [`MD3_PURE_REWRITE_SPEC.md`](MD3_PURE_REWRITE_SPEC.md) | 纯 MD3 重写规格（组件处置裁决 + 门禁） / Pure-MD3 rewrite spec | ✅ 自 v17.2.0 生效 |
| [`UI_GRADING.md`](UI_GRADING.md) | UI 分级规范（字阶/间距/圆角/图标/动效/CTA 上限/行型） / UI grading spec | ✅ 自 v28.14.0 生效 |
| [`VERSIONING.md`](VERSIONING.md) | 版本制度（三段语义、beta 命名、构建号、tag 与升版流程） / Versioning policy | ✅ 自 v29.0.0 生效 |
| [`SURFACE_LAYERING.md`](SURFACE_LAYERING.md) | L3 内部双子层契约（view / controller / core） / L3 internal layering | ✅ 自 v17.1.0 生效 |
| [`QUALITY_STANDARD.md`](QUALITY_STANDARD.md) | 质量原则（参考） / Reference | ✅ |
| [`ARCHITECTURE.md`](ARCHITECTURE.md) | 架构说明（阐释+参考） / Explanation+Reference | ✅ 2026-11-19 修订（KNOWN 归零） |
| [`ARCHITECTURE_COM.md`](ARCHITECTURE_COM.md) | 层级通信契约（门面/子门面/端点套路） / Reference | ✅ 新 |
| [`CONSISTENCY.md`](CONSISTENCY.md) | 缓存一致性 D1–D9（参考） / Reference | ✅ |
| [`AUDIT_INDEX.md`](AUDIT_INDEX.md) | 审计总账（参考） / Reference | ✅ 持续登记 |
| [`AUDIT_PLAN.md`](AUDIT_PLAN.md) | 批次审计方法与约定 / Reference | 🕒 历史方法 |
| [`RESERVE_API.md`](RESERVE_API.md) | 预备役 API 登记表（已实现未接线的 GhApi 方法） / Reference | ✅ 2027-01-01 |

## 使用者文档 / User-facing（`guides/`）

| 文件 | 类型 / Type | 状态 / Status |
| --- | --- | --- |
| [`USAGE.md`](guides/USAGE.md) | 使用说明（教程+操作） / Tutorial+How-to | ✅ |
| [`NETWORK.md`](guides/NETWORK.md) | 网络出口与加速（参考） / Reference | ✅ |
| [`PERF.md`](guides/PERF.md) | 性能三线现状（阐释） / Explanation | ✅ |
| [`COLD_START.md`](guides/COLD_START.md) | 冷启动路径（阐释） / Explanation | ✅ |
| [`OAUTH_ORG_SETUP.md`](guides/OAUTH_ORG_SETUP.md) | OAuth App 创建指引（操作） / How-to | ✅ |
| [`I18N.md`](guides/I18N.md) | 新增文案与页面（操作） / How-to | ✅ |
| [`GATES_REFERENCE.md`](guides/GATES_REFERENCE.md) | 门禁命令参考 / Reference | ✅ |
| [`AUDIT_WORKFLOW.md`](guides/AUDIT_WORKFLOW.md) | 审计工作流（强化版）：批次设计 / cross 裁决 / 文件所有权派单 / 时间盒 / 归档与 backlog / How-to | ✅ |
| [`RELEASE_RUNBOOK.md`](guides/RELEASE_RUNBOOK.md) | 发布运行手册 / How-to | ✅ |
| [`BOOT_TRUST_CHAIN.md`](guides/BOOT_TRUST_CHAIN.md) | 引导信任链 / Reference | ✅ |
| [`CI_BUILD_BASELINE.md`](guides/CI_BUILD_BASELINE.md) | CI 实测基线 / Status snapshot | 🕒 实测快照 |
| [`CI_NAMING.md`](guides/CI_NAMING.md) | CI 命名规范 / Reference | ✅ |
| [`INDEX_TRANSLATE_API.md`](guides/INDEX_TRANSLATE_API.md) | 翻译 API 契约 / Reference | ✅ |
| [`fonts.md`](guides/fonts.md) | 字体决策记录 / Historical decision | 🕒 |
| [`REPO_HYGIENE.md`](guides/REPO_HYGIENE.md) | 文档整理报告 / Historical report | 🕒 含勘误注记 |

## 计划与状态 / Plans & Status（`plans/`，一次性或周期性产物）

| 文件 | 类型 / Type | 状态 / Status |
| --- | --- | --- |
| [`FOUR_RELEASE_ROADMAP.md`](plans/FOUR_RELEASE_ROADMAP.md) | v13.x→v14 发布路线（操作计划） / Plan | 🕒 2026-11-19 |
| [`TAGS_FEATURE_PLAN.md`](plans/TAGS_FEATURE_PLAN.md) | Tags 功能分层计划 / Plan | ✅ 双语正式 |
| [`WEB_LITE_PLAN.md`](plans/WEB_LITE_PLAN.md) | Web 版裁剪方案 / Plan | ✅ |
| [`LTS_1260_CHECKLIST.md`](plans/LTS_1260_CHECKLIST.md) | LTS 12.6.0 验收清单 / Checklist | 🕒 发布前快照 |
| [`CONVERGENCE_STATUS.md`](plans/CONVERGENCE_STATUS.md) | 待收敛条现状总表 / Status snapshot | 🕒 实测快照 |
| [`MD1_REWRITE_SPEC.md`](plans/MD1_REWRITE_SPEC.md) · [`MD1_REWRITE_PROGRESS.md`](plans/MD1_REWRITE_PROGRESS.md) | MD1 重写规范与进度（**v17 已退役**：MD1→MD3+HIG，见设计宪法） / Spec and progress (**retired in v17**) | 🕒 |
| [`MD3_SEAT_A_PROGRESS.md`](plans/MD3_SEAT_A_PROGRESS.md) · [`MD3_SEAT_B_TASK.md`](plans/MD3_SEAT_B_TASK.md) · [`MD3_SEAT_B_PROGRESS.md`](plans/MD3_SEAT_B_PROGRESS.md) · [`MD3_SEAT_C_TASK.md`](plans/MD3_SEAT_C_TASK.md) | MD3 迁移席位任务书与进度（v17 执行记录） / MD3 migration seat briefs and progress | 🕒 |
| [`MD2_MIGRATION_BRIEF.md`](plans/MD2_MIGRATION_BRIEF.md) · [`MD2_MIGRATION_REPORT.md`](plans/MD2_MIGRATION_REPORT.md) | MD2 迁移任务书与报告（**v17 已超越**：MD2→MD3+HIG） / Brief and report (**superseded in v17**) | 🕒 |
| [`I18N_AUTONOMOUS_STATE.md`](plans/I18N_AUTONOMOUS_STATE.md) · [`I18N_DELTA_BRIEF.md`](plans/I18N_DELTA_BRIEF.md) · [`I18N_SHARD_TRANSLATION_BRIEF.md`](plans/I18N_SHARD_TRANSLATION_BRIEF.md) | i18n 迭代状态与子代理任务书 / State and briefs | 🕒 |
| [`UX_STABILITY_PLAN.md`](plans/UX_STABILITY_PLAN.md) · [`UX_CROSS_AUDIT_BRIEF.md`](plans/UX_CROSS_AUDIT_BRIEF.md) · [`UI_POLISH_EXEC_BRIEF.md`](plans/UI_POLISH_EXEC_BRIEF.md) | UX 稳定性与打磨任务书 / Plans and briefs | 🕒 |
| [`FIX_ROUND_3_BRIEF.md`](plans/FIX_ROUND_3_BRIEF.md) · [`FIX_ROUND_3_REPORT.md`](plans/FIX_ROUND_3_REPORT.md) · [`UX_FIX_AGENT_RULES.md`](plans/UX_FIX_AGENT_RULES.md) | 修复任务书与纪律 / Fix briefs and rules | 🕒 |

## 系统性审计 / Systematic audits（`audits/`）

| 文件 / File | 类型 / Type | 状态 / Status |
| --- | --- | --- |
| [`DEEP_AUDIT_2026-12-11.md`](audits/DEEP_AUDIT_2026-12-11.md) | v18 全面审计（架构 / UX / UI / 门禁盲区） / v18 deep audit | ✅ 2026-12-11 |
| [`FUNC_AUDIT_BRIEF.md`](audits/FUNC_AUDIT_BRIEF.md) · [`FUNC_AUDIT_REPORT.md`](audits/FUNC_AUDIT_REPORT.md) · [`FUNC_AUDIT/`](audits/FUNC_AUDIT/) | 功能交叉审计 / Functional cross-audit | 🕒 |
| [`UI_AUDIT_V2_BRIEF.md`](audits/UI_AUDIT_V2_BRIEF.md) · [`UI_AUDIT_V2_REPORT.md`](audits/UI_AUDIT_V2_REPORT.md) · [`UI_AUDIT_V2/`](audits/UI_AUDIT_V2/) | UI 深度复审 / UI deep review | 🕒 |
| [`TEN_BATCH_AUDIT_REPORT.md`](audits/TEN_BATCH_AUDIT_REPORT.md) · [`TEN_BATCH_FIX_REPORT.md`](audits/TEN_BATCH_FIX_REPORT.md) | 十批审计与修复报告 / Ten-batch audit and fix | 🕒 |
| [`UX_WRITING_AUDIT.md`](audits/UX_WRITING_AUDIT.md) · [`DOCS_CONTENT_AUDIT.md`](audits/DOCS_CONTENT_AUDIT.md) | UX 文案与文档内容审计 / Writing and docs audits | 🕒 |
| [`MD3_AUDIT.md`](audits/MD3_AUDIT.md) · [`MD3_AUDIT_V2.md`](audits/MD3_AUDIT_V2.md) | MD3 合规审计 / MD3 compliance audits | 🕒 |
| [`UI_AUDIT_B1_A_DENSITY.md`](audits/UI_AUDIT_B1_A_DENSITY.md) · [`UI_AUDIT_B1_C_CONSISTENCY.md`](audits/UI_AUDIT_B1_C_CONSISTENCY.md) · [`UX_CROSS_AUDIT/`](audits/UX_CROSS_AUDIT/) | 批 1 与 UX 交叉审计 / Batch 1 and UX cross-audit | 🕒 |
| [`audit15/`](audits/audit15/README.md) | audit15 强化工作流全仓审计（7 批 × 3 视角，批 1–5 已收口，批 6/7 未执行） / audit15 hardened-workflow audit | 🕒 2026-12-27 – 28 |

## 审计档案 / Audit archive（`archive/`，历史记录，按契约不改写）

九批 + 规范专项 + 批外专项：见 [`AUDIT_INDEX.md`](AUDIT_INDEX.md)（`audit_b1_*` … `audit_b8_*`、`audit_spec_*`、`postrelease_*`、`audit_ui_full.md`、`audit_206.md` 等）；
批外修复笔记：[`discover_polish_notes.md`](archive/discover_polish_notes.md)、[`download_fix_notes.md`](archive/download_fix_notes.md)；遗留待办：[`5layer-audit-todo.md`](archive/5layer-audit-todo.md)；
i18n 一次性报告：[`i18n_delta_report.md`](archive/i18n_delta_report.md)、[`i18n_polish_report.md`](archive/i18n_polish_report.md)、[`i18n_shard_report.md`](archive/i18n_shard_report.md)。

## 相关文档（仓库根目录）

| 文件 | 内容 |
| --- | --- |
| [`README.md`](../README.md) | 项目介绍与功能清单 |
| [`CONTRIBUTING.md`](../CONTRIBUTING.md) | 贡献指南（分支命名、提交信息、PR 要求、必需 CI） |
| [`CODE_OF_CONDUCT.md`](../CODE_OF_CONDUCT.md) | 行为准则（Contributor Covenant 简版） |
| [`SECURITY.md`](../SECURITY.md) | 安全策略（漏洞私密报告、范围、响应时限） |
| `.github/PULL_REQUEST_TEMPLATE.md` · `.github/ISSUE_TEMPLATE/` | PR 清单与 Issue 表单 |
| [`AGENTS.md`](../AGENTS.md) | 工程总纲（分层、门禁与量化口径） |
| [`CHANGELOG.md`](../CHANGELOG.md) | 完整版本历史（新版本在前） |
| [`release_notes/`](../release_notes) | 每版本一份发布说明，中英对照；索引见 [`release_notes/README.md`](../release_notes/README.md) |
| [`LICENSE`](../LICENSE) · [`NOTICE`](../NOTICE) | Apache-2.0 许可全文与声明（随构建产物分发） |

## 约定

- **发布说明**放在根目录 [`release_notes/`](../release_notes)，每版本一个文件；完整版本历史在根目录 [`CHANGELOG.md`](../CHANGELOG.md)；
- 历史审计记录**不删除、不追溯改写**，统一置于 `archive/` / `audits/` 并由 [`AUDIT_INDEX.md`](AUDIT_INDEX.md) 索引；**新增审计报告必须同时更新该总账**；
- 文档所引用的符号必须**真实存在**（改名时一并更新），路径写成可点击链接；不写死版本 / 计数等量值，以工具实测为准（见 [`DOCUMENT_STYLE.md`](DOCUMENT_STYLE.md)）；
- 新增文档先判定上表目录职责（含类型标注），再落盘。
