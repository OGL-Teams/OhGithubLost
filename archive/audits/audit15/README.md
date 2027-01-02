# audit15 · 强化工作流全仓审计（2026-12-27 – 2026-12-28）

> **更新时间 / Last Updated**：2026-12-28 22:42:00　**对应版本 / Version**：v28.14.0

本目录是 audit15（强化工作流首轮）审计报告的归档位置。报告原文由只读审计子代理写入工作区
`/var/minis/workspace/audit15/`，本目录保存其中全部 `.md` 报告（不含草稿 `*.draft.md`、
修复脚本 `fix_b1c_apply.py` 与 `fix_b1c_backup/`）；执行方法与规范见
[`docs/guides/AUDIT_WORKFLOW.md`](../../../docs/guides/AUDIT_WORKFLOW.md)。

## 批次构成 / Batch composition

共设计 7 批、每批 3 个审计视角（A 实现正确性 · B 安全与数据 · C 契约与规范），每批对应 1 个修复派单；
本次实际执行批 1–5（13 份报告），批 6（测试质量）、批 7（工具链与发布 · i18n 工程化）未执行。

| 批 | 范围 | 报告 | 状态 |
|---|---|---|---|
| 1 | kernel / contract / platform；`domain/gh`（API · OAuth · 模型 · 客户端 · 文件服务）；surface 仓库页 / 搜索 / 仪表盘 / 个人页 | [`b1a_kernel.md`](b1a_kernel.md) · [`b1b_domain_gh.md`](b1b_domain_gh.md) · [`b1c_repo_search.md`](b1c_repo_search.md) | 已收口（P1 已修） |
| 2 | base（disk / net / log）；`domain/ix` + `mod` + `platform` + `contract`；其余 pages（issue / release / commit / pull / gist / action_log / preview / user / insights） | [`b2a_base.md`](b2a_base.md) · [`b2b_ix_mod.md`](b2b_ix_mod.md) · [`b2c_pages_rest.md`](b2c_pages_rest.md) | 已收口（P1 已修） |
| 3 | `surface/controller`；`surface/view` + settings / profile / about / drafts / license；导航路由 · 跨层数据流 · 错误传播与文案 | [`b3a_controller.md`](b3a_controller.md) · [`b3b_view_settings.md`](b3b_view_settings.md) · [`b3c_nav_flow.md`](b3c_nav_flow.md) | 已收口（P1 已修） |
| 4 | 并发与竞态；生命周期与资源泄漏；状态机与边界（空 / 错 / 重试 / 取消 / 非法迁移 / 游客） | [`b4a_concurrency.md`](b4a_concurrency.md) · [`b4b_lifecycle.md`](b4b_lifecycle.md) · [`b4c_states.md`](b4c_states.md) | 已收口（P1 已修） |
| 5 | 发布 · 构建 · CI：`tool/*.py` 门禁脚本、`.github/workflows/*`、文档事实一致性 | [`b5_release_ci.md`](b5_release_ci.md) | 已收口（P1 已修） |
| 6 | 测试质量（单测覆盖与断言有效性、静态断言脆弱性、截图矩阵、测试替身） | — | 未执行 |
| 7 | 工具链 · 发布 · 文档事实 · i18n 工程化（38 语种 / 分片 / 死键） | — | 未执行 |

## 统计 / Statistics

| 项 | 值 |
|---|---|
| 审计报告 | 13 份（批 1–4 各 3 份 + 批 5 1 份） |
| 原始发现 | ≈ 350 条（逐表机械计数 326 条；另有少量「已核实无缺陷」行不重复计入） |
| P0 | 0 条确证（各报告均列出「已核实无缺陷」小节，用于避免后续误报） |
| P1 | ≈ 40–50 条（逐表计数 49 条） |
| P2 | 其余为 P2 级（边界 / 体验 / 防御性 / 一致性），按 backlog 排队 |
| 修复 | P1 与关键 P2 已落地；主会话登记 CI 绿汇总提交 `0643179c`，本仓库 `git log --grep audit15` 对应 批1 `409759bc` / 批2 `f28064ba` / 批3 `81c215f7` / 批4+5 `ff6919de`，CI 收尾 `0f9c93ce`、`f0437993`、`51c13c2b` |
| 未执行项 | 批 6、批 7；批 1–5 的剩余 P2 与超时未修条目进 backlog |

## backlog / 待办去处

- 超时未修条目与批内剩余 P2 记入本目录 `backlog.md`（若该文件尚未建立，则在下一次审计批次开头补齐并优先处理）。
- 新发现的报告仍按「三视角原始报告 + cross 裁决」落盘，并在 [`docs/AUDIT_INDEX.md`](../../../docs/AUDIT_INDEX.md) 汇总表登记。
