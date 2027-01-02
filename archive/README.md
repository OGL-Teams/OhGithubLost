# archive · 历史快照归档 / Historical snapshots

> **性质 / What this is**：主仓 `docs/` 之外的历史快照归档。这里放的是**一次性文档**——
> 旧审计报告、旧计划、旧设计方案、旧状态快照——按 [`docs/QUALITY_STANDARD.md`](../docs/QUALITY_STANDARD.md) §56
> 「文档只收持续有效的手册；一次性规划落地后移除，不留考古层」从 `docs/` 迁出。
> **不随现行规范更新 / Frozen**：结论有日期，作者、门禁、路径都以当时为准；引用前先核对 `docs/` 的现行文档。
> 不改写、不删除、不追溯勘误（勘误请写进现行文档并在此处说明去向）。
> **主仓规范不在本目录**：架构 / 质量 / 文档体例 / 门禁 / 版本制度见 [`docs/README.md`](../docs/README.md)。
> **归档时间 / Archived**：2027-01-02（v29.0.1；`docs/{archive,audits,plans}` 173 项 → 迁出 163 个文件 + 目录，`docs/` 侧仅余 6 项在用文档）。

## 布局 / Layout

| 目录 / Directory | 来源（迁移前） / Moved from | 内容 / Contents | 文件数 |
| --- | --- | --- | --- |
| [`legacy/`](legacy/) | `docs/archive/` | 最早的一次性审计报告与修复笔记（九批审计、规范专项、批外专项、i18n 一次性报告） | 53 |
| [`audits/`](audits/) | `docs/audits/` | 系统性审计：任务书 / 报告 / 席位与批次子目录（`audit15/`、`FUNC_AUDIT/`、`UI_AUDIT_V2/`、`UX_CROSS_AUDIT/` 等） | 78 |
| [`plans/`](plans/) | `docs/plans/` | 已完成或已过期的计划、任务书、架构升级总纲、状态快照 | 32 |

> 仍留在 `docs/` 的（未迁移，现行 / 仍被引用）：[`docs/plans/V29_PLAN.md`](../docs/plans/V29_PLAN.md)（当前版本计划）、
> [`docs/plans/PERMISSION_GATEWAY_SPEC.md`](../docs/plans/PERMISSION_GATEWAY_SPEC.md)（`lib/mod` 权限网关契约，preview）、
> [`docs/plans/LAYER_COLLABORATION_SPEC.md`](../docs/plans/LAYER_COLLABORATION_SPEC.md)（`lib/kernel/contract` 层级协作契约）、
> [`docs/audits/audit16/`](../docs/audits/audit16/README.md)（层级功能拟合，已结案但被 `docs/RESERVE_API.md` 与 `docs/guides/AUDIT_WORKFLOW.md` 现行引用）。

## 索引 / Index

### legacy/ —— 旧一次性审计与修复笔记

| 分组 | 文件 |
| --- | --- |
| 九批审计（1–8 批 A/B/C + cross） | `audit_b1_a.md` … `audit_b8_cross.md`（32 份） |
| 规范专项（第 9 批） | `audit_spec_a.md` · `audit_spec_b.md` · `audit_spec_c.md` · `audit_spec_cross.md` · `audit_spec_a_c_fixed.md` · `audit_spec_b_fixed.md` |
| 批外专项 | `audit_206.md` · `audit_ui.md` · `audit_ui_full.md` · `audit_net_data.md` · `audit_submit_download.md` · `audit_debug_empty_fail.md` · `audit_layering_principles.md` · `postrelease_download_audit.md` · `postrelease_dns_audit.md` |
| 修复笔记 / 遗留待办 | [`discover_polish_notes.md`](legacy/discover_polish_notes.md) · [`download_fix_notes.md`](legacy/download_fix_notes.md) · [`5layer-audit-todo.md`](legacy/5layer-audit-todo.md) |
| i18n 一次性报告 | [`i18n_delta_report.md`](legacy/i18n_delta_report.md) · [`i18n_polish_report.md`](legacy/i18n_polish_report.md) · [`i18n_shard_report.md`](legacy/i18n_shard_report.md) |

### audits/ —— 旧系统性审计

| 条目 | 内容 | 文件数 |
| --- | --- | --- |
| `audit15/` | audit15 强化工作流全仓审计（7 批 × 3 视角，批 1–5 收口、批 6/7 未执行），入口 [`audit15/README.md`](audits/audit15/README.md) | 15 |
| `FUNC_AUDIT/` · `FUNC_AUDIT_BRIEF.md` · `FUNC_AUDIT_REPORT.md` | 功能交叉审计 | 17 |
| `UI_AUDIT_V2/` · `UI_AUDIT_V2_BRIEF.md` · `UI_AUDIT_V2_REPORT.md` | UI 深度复审 | 17 |
| `UX_CROSS_AUDIT/` | UX 交叉审计 15 份分报告 | 15 |
| `DEEP_AUDIT_2026-12-11.md` | v18 全面审计（架构 / UX / UI / 门禁盲区） | 1 |
| `DESIGN_DIRECTION.md` · `HIG_AUDIT.md` | 视觉转型 Art Direction · HIG 差距审计 | 2 |
| `MD3_AUDIT.md` · `MD3_AUDIT_V2.md` · `MD3_COMPLIANCE_V3.md` | MD3 合规审计 | 3 |
| `TEN_BATCH_AUDIT_REPORT.md` · `TEN_BATCH_FIX_REPORT.md` | 十批审计与修复报告 | 2 |
| `UX_WRITING_AUDIT.md` · `DOCS_CONTENT_AUDIT.md` · `CHANGELOG_AUDIT.md` · `FRONTEND_ROAST.md` | 文案 / 文档 / 变更日志 / 前端评审 | 4 |
| `UI_AUDIT_B1_A_DENSITY.md` · `UI_AUDIT_B1_C_CONSISTENCY.md` | 批 1 密度与一致性审计 | 2 |

### plans/ —— 旧计划与状态快照

| 分组 | 文件 |
| --- | --- |
| 架构主线（v27–v29 规划） | [`ARCHITECTURE_UPGRADE_V2.md`](plans/ARCHITECTURE_UPGRADE_V2.md) · [`ARCHITECTURE_UPGRADE_V3_OPERATIONAL_PLAN.md`](plans/ARCHITECTURE_UPGRADE_V3_OPERATIONAL_PLAN.md) · [`ARCHITECTURE_REORG_PLAN.md`](plans/ARCHITECTURE_REORG_PLAN.md) · [`ARCHITECTURE_TREE.md`](plans/ARCHITECTURE_TREE.md) · [`API_EXPANSION_3STEPS.md`](plans/API_EXPANSION_3STEPS.md) · [`FURTHER_DEFECT_PLAN.md`](plans/FURTHER_DEFECT_PLAN.md) |
| 版本计划 / 清单 | [`V18_REFACTOR_PLAN.md`](plans/V18_REFACTOR_PLAN.md) · [`V19_PLAN.md`](plans/V19_PLAN.md) · [`V28_REFACTOR_CHECKLIST.md`](plans/V28_REFACTOR_CHECKLIST.md) · [`FOUR_RELEASE_ROADMAP.md`](plans/FOUR_RELEASE_ROADMAP.md) · [`LTS_1260_CHECKLIST.md`](plans/LTS_1260_CHECKLIST.md) · [`WEB_LITE_PLAN.md`](plans/WEB_LITE_PLAN.md) · [`TAGS_FEATURE_PLAN.md`](plans/TAGS_FEATURE_PLAN.md) |
| MD1 / MD2 / MD3 迁移 | [`MD1_REWRITE_SPEC.md`](plans/MD1_REWRITE_SPEC.md) · [`MD1_REWRITE_PROGRESS.md`](plans/MD1_REWRITE_PROGRESS.md) · [`MD2_MIGRATION_BRIEF.md`](plans/MD2_MIGRATION_BRIEF.md) · [`MD2_MIGRATION_REPORT.md`](plans/MD2_MIGRATION_REPORT.md) · [`MD3_SEAT_A_PROGRESS.md`](plans/MD3_SEAT_A_PROGRESS.md) · [`MD3_SEAT_B_TASK.md`](plans/MD3_SEAT_B_TASK.md) · [`MD3_SEAT_B_PROGRESS.md`](plans/MD3_SEAT_B_PROGRESS.md) · [`MD3_SEAT_C_TASK.md`](plans/MD3_SEAT_C_TASK.md) |
| UX / UI 任务书与报告 | [`UX_STABILITY_PLAN.md`](plans/UX_STABILITY_PLAN.md) · [`UX_CROSS_AUDIT_BRIEF.md`](plans/UX_CROSS_AUDIT_BRIEF.md) · [`UX_FIX_AGENT_RULES.md`](plans/UX_FIX_AGENT_RULES.md) · [`UI_POLISH_EXEC_BRIEF.md`](plans/UI_POLISH_EXEC_BRIEF.md) · [`FIX_ROUND_3_BRIEF.md`](plans/FIX_ROUND_3_BRIEF.md) · [`FIX_ROUND_3_REPORT.md`](plans/FIX_ROUND_3_REPORT.md) · [`TEN_BATCH_AUDIT_PLAN.md`](plans/TEN_BATCH_AUDIT_PLAN.md) |
| i18n 迭代状态 | [`I18N_AUTONOMOUS_STATE.md`](plans/I18N_AUTONOMOUS_STATE.md) · [`I18N_DELTA_BRIEF.md`](plans/I18N_DELTA_BRIEF.md) · [`I18N_SHARD_TRANSLATION_BRIEF.md`](plans/I18N_SHARD_TRANSLATION_BRIEF.md) |
| 状态快照 | [`CONVERGENCE_STATUS.md`](plans/CONVERGENCE_STATUS.md) |

## 使用约定 / How to use

- **查历史结论**：从本文件或 [`docs/AUDIT_INDEX.md`](../docs/AUDIT_INDEX.md) 进入；索引里的 `archive/…` 链接就是这里。
- **写新文档**：现行规范 / 指南写进 `docs/`（按 [`docs/README.md`](../docs/README.md) 目录职责）；一次性规划落地后**直接删或迁到本目录**，不要留在 `docs/`。
- **审计流程**：新审计批次仍按 [`docs/guides/AUDIT_WORKFLOW.md`](../docs/guides/AUDIT_WORKFLOW.md) 落到 `docs/audits/auditN/`；结案并过期后再迁到 `archive/audits/`。
- **迁移规则**：`docs/archive/` → `archive/legacy/`；`docs/audits/` → `archive/audits/`；`docs/plans/` → `archive/plans/`（目录层级保持原样；文内相对链接已按新位置重算）。
- **门禁**：`python3 tool/docs_audit.py --fatal` 会统计 `docs/{archive,audits,plans}` 的项数（上限 60 项）并检查 `docs/` 内链；本目录在 `docs/` 之外，不计入考古层计数。
