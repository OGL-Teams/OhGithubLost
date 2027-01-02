# 审计工作流（强化版） / Audit Workflow (Hardened)

> **更新时间 / Last Updated**：2026-12-28 22:42:00　**对应版本 / Version**：v28.14.0

本指南规定全仓多批审计的执行工作流。适用范围：`docs/AUDIT_PLAN.md` 之外的新一轮批次审计
（每批 3 视角只读审计 → cross 裁决 → 按文件所有权派单修复 → 主对话验收 → 归档与索引）。
首轮执行样本为 audit15，归档见 [`archive/audits/audit15/README.md`](../../archive/audits/audit15/README.md)。

关联文档：[`docs/AUDIT_PLAN.md`](../AUDIT_PLAN.md)（历史批次约定）·
[`docs/AUDIT_INDEX.md`](../AUDIT_INDEX.md)（审计总账）·
[`docs/guides/GATES_REFERENCE.md`](GATES_REFERENCE.md)（门禁命令参考）·
[`docs/QUALITY_STANDARD.md`](../QUALITY_STANDARD.md)（质量原则）·
[`docs/DOCUMENT_STYLE.md`](../DOCUMENT_STYLE.md)（文档体例契约）。

## 一、角色与权限 / Roles

| 角色 | 职责 | 禁止 |
| --- | --- | --- |
| 主对话（编排） | 定批次、派审计、写 cross 裁决、派修复、验收、提交推送、更新台账 | 不直接改 `lib/` / `test/` / `tool/`；例外：仅当条目本身是门禁或文档修复 |
| 审计子代理（只读） | 只读审计，报告写入工作区 `auditN/b{N}{X}_{主题}.md` | 不改仓库任何文件（含 `docs/`） |
| cross 裁决（主对话或独立裁决代理） | 三视角报告合并为确证清单，裁决矛盾修法 | 不新增发现；未经复读不把单方条目列入确证 |
| 修复子代理 | 只改被分配的文件，交付回执与自证结果 | 不改范围外文件；不 `git add/commit/push`；不等待 CI 才交回执 |

## 二、批次设计 / Batch design

全仓按「层 + 横切面」切 7 批，每批 3 个审计视角并行；同一文件不在两批重复审计。

| 批 | 范围 |
| --- | --- |
| 1 | kernel / contract / platform；`domain/gh`（API / OAuth / 模型 / 客户端 / 文件服务）；surface 仓库页 / 搜索 / 仪表盘 / 个人页 |
| 2 | base（disk / net / log）；`domain/ix` + `mod` + `platform` + `contract`；其余 pages（issue / release / commit / pull / gist / action_log / preview / user / insights） |
| 3 | `surface/controller`；`surface/view` + settings / profile / about / drafts / license；导航路由 · 跨层数据流 · 错误传播与文案 |
| 4 | 横切：并发与竞态；生命周期与资源泄漏；状态机与边界（空 / 错 / 重试 / 取消 / 非法迁移 / 游客） |
| 5 | 发布 · 构建 · CI：`tool/*.py` 门禁脚本、`.github/workflows/*`、文档事实一致性 |
| 6 | 测试质量：单测覆盖与断言有效性、静态断言脆弱性、截图矩阵、测试替身失真 |
| 7 | 工具链与发布 · i18n 工程化（语种 / 分片 / 死键） |

任务书必带项：

| 项 | 要求 |
| --- | --- |
| 范围 | 明确到目录 / 文件清单；跨层核对所需的只读文件单独列出 |
| 严重度口径 | P0 = 数据丢失 / 越权可见 / 功能全面失效；P1 = 明显功能缺陷或高概率误判；P2 = 边界 / 体验 / 防御性 / 一致性 |
| 输出格式 | 每条 `# | 文件:行号 | 现象与证据 | 影响 | 严重度 | 建议修法`；行号须为实测值 |
| 只读约束 | 禁止修改仓库任何文件；只写工作区报告 |
| 已核实小节 | 须列出「已核实无缺陷」项，供后续避免误报 |
| 时限 | 审计 10–12 分钟；`rg` 驱动，不逐行通读大文件 |

批间调度：审计只读、不占文件，批 N 的修复可与批 N+1 的审计并行；同一批的 3 个审计视角并行。

## 三、三视角分工 / Three perspectives

| 视角 | 关注 | 典型判据 |
| --- | --- | --- |
| A 实现正确性 | 逻辑 bug、竞态、状态机、错误分支、代次 / 单飞 / 取消 | 代码路径与注释 / 契约不一致；可复现的竞态窗口 |
| B 安全与数据 | 凭证出口、SSRF、原子性、失败可见性、数据丢失 | 令牌 / 密钥外泄路径；写后读陈旧；失败被伪装为空 |
| C 契约与规范 | 质量原则、分层依赖、命名、测试覆盖、文档一致性 | `QUALITY_STANDARD.md` 条目；门禁登记与 CI 是否真跑 |

一个缺陷只报一次；同一缺陷被两个视角从不同角度发现，在 cross 阶段合并并升级为「两方命中」。

## 四、cross 裁决 / Cross adjudication（强制前置）

三视角原始报告**必须先出 cross 裁决再派修复**；修复子代理只接收 cross 确证清单，不接收三份原始报告。

| 命中数 | 裁决 | 处理 |
| --- | --- | --- |
| 三方命中 | 确证 | 进修复清单（优先级最高） |
| 两方命中 | 复核 | 主对话复读两方证据与行号，确证后进清单，否则降级待议 |
| 单方命中 | 待议 | 主对话亲自读出处文件确证；未确证不得进清单；高影响项标 P1 复核 |
| 修法矛盾 | 当场裁决 | 取其一并写明理由；被否的修法记入 cross 的「已否决」段 |
| 低置信语义改动 | 归 P2 | 改语义且会打翻既有测试的条目不得以单方命中直接修 |

cross 产物命名 `cross_b{N}.md`，与审计报告同目录，归档时一并复制。cross 内容：确证清单（编号、文件:行、
一句修法、归属文件）· 复核 / 待议项 · 已否决项与理由。

## 五、文件所有权派单 / File-ownership dispatch

1. **同一文件只允许一个修复子代理改动**：按 `条目 → 文件` 聚合，白名单互不相交才可并行派单；不相交则串行。
2. 跨报告命中同一文件的条目，合并给同一代理（不得拆成两单）。
3. 任务书必带：可改文件白名单 · 禁改清单（范围外目录、其他代理已占用文件）· 条目编号与对应 cross 行 · 自证命令 · 回执模板。
4. **改前读**：修改前用 `rg -n` 复核目标行号并引用当前原文到回执；报告中的行号可能已随前序修复漂移。
5. 沙箱无 Flutter SDK，本地不能编译：改动 API 签名前须 `rg` 全部实现 / 覆盖点（override、测试双），把签名改动降到最低。
6. 不为了过门禁修改门禁脚本、基线文件或测试断言；门禁类缺陷以条目编号单独派单。

## 六、修复回执模板 / Fix receipt template

```
修复回执（auditN · 批K · <代理代号>）
1. 改动文件：<path>（+x/-y 行），逐文件一行
2. 条目逐条：<编号> <文件:行（实测）> 一句修法 + 修前 / 修后行为差异
3. 自证命令与结果：逐条给出命令与末行输出（rc）
   - python3 tool/prepush_check.py
   - python3 tool/gate_runner.py
   - python3 tool/docs_audit.py --fatal / tool/readme_fact_audit.py --fatal（涉及文档时）
4. 未修项与原因（写进 backlog）：<编号> <原因>
5. 风险与连带影响：契约 / 事件码 / i18n 键 / 测试 / 文档
```

## 七、主对话验收清单 / Orchestrator acceptance checklist

- [ ] `git diff --stat` 的改动集合等于回执白名单，无范围外文件
- [ ] **P1 条目逐条读 diff**：不看回执直接推送为不合格；核对修前 / 修后行为差异
- [ ] 契约变更（kernel / contract 导出、事件码、i18n 键）已同步常量表与文档
- [ ] 自证命令全部 rc=0（WARN 级须确认为已知不阻断）
- [ ] 提交信息带批号：`fix(auditN-批K): …`
- [ ] 推送后盯 CI；失败按「九、CI 节流」处理
- [ ] 归档：报告 + cross + backlog 进 `docs/audits/auditN/`；更新 `docs/AUDIT_INDEX.md` 与 `docs/AUDIT_PLAN.md`

## 八、自证命令 / Self-verification

| 命令 | 用途 | 通过判据 |
| --- | --- | --- |
| `python3 tool/prepush_check.py` | 推送前合成自证：`sort_imports --dry-run --fatal` + `gate_runner --fatal`，失败项给出门禁 id 与修法提示（只读，不写盘、不做 git 操作） | rc=0 |
| `python3 tool/gate_runner.py` | 全量门禁（fatal + warn），输出 FAIL 计数 | FAIL 0 |
| `python3 tool/gate_runner.py --fatal` | 与 CI 同口径：fatal 失败即退出 1 | rc=0 |
| `python3 tool/gate_runner.py --only <id,...>` | 定向跑（id 未登记返回 2，不静默 PASS） | rc=0 |
| `python3 tool/gate_coverage_audit.py --fatal` | `gate_manifest.json` 的 fatal 门禁在 CI 实际执行的覆盖对账（含反例自测登记） | rc=0 |
| `python3 tool/docs_audit.py --fatal` | 文档版本戳、相对链接、release_notes 对账 | rc=0 |
| `python3 tool/readme_fact_audit.py --fatal` | README 事实（语言数、Flutter 版本） | rc=0 |
| `python3 tool/sort_imports.py --dry-run --fatal` | import 排序 | rc=0 |

`tool/prepush_check.py` 与 `tool/gate_coverage_audit.py` 为 audit15 批 5 落地的新工具，
分别对应「修复代理 / 主对话的一键自证」与「manifest × CI 覆盖元校验」；
两者的详细参数见脚本头部用法说明与 [`GATES_REFERENCE.md`](GATES_REFERENCE.md)。

## 九、CI 节流 / CI throttling

| 规则 | 内容 |
| --- | --- |
| 单批 CI 轮次硬上限 | **3 轮**。第 4 轮仍未绿：停止重试，`git revert` 该批未通过提交到前一个绿点，剩余条目写入 backlog |
| 推送前门槛 | 本地 `python3 tool/prepush_check.py` 与 `python3 tool/gate_runner.py` 均须通过，未通过不得推送 |
| 失败处理顺序 | 读日志定位到具体步骤与文件 → 归类（analyze 类 / 测试类 / 门禁类）→ 一次改净同类问题 → 再推 |
| 不得事项 | 同一失败原因不重复推送；不为过 CI 放宽门禁、基线或断言 |
| 沙箱限制 | 本地无 Flutter SDK，类型错误只能在 CI 暴露；因此语法 / 签名 / override 一致性须靠静态自证与 `rg` 覆盖检查前置拦截 |

## 十、时间盒 / Time box（单批 45 分钟）

| 时刻 | 动作 |
| --- | --- |
| T+0 | 派 3 个审计子代理（A 正确性 / B 安全与数据 / C 契约与规范），只读 |
| T+12 | 收报告，主对话写 `cross_b{N}.md`（确证 / 复核 / 待议 / 已否决） |
| T+18 | 按文件所有权派 1–2 个修复子代理；任务书 = cross 确证清单 + 白名单 + 禁改清单 + 自证命令 + 回执模板 |
| T+40 | 收回执 → 跑 `tool/prepush_check.py` 与 `tool/gate_runner.py` → 逐条读 P1 diff |
| T+45 | 提交并推送 → 盯 CI（失败进入下一轮修复，受九、的 3 轮上限约束） |
| 超时 | 未修条目写进 `docs/audits/auditN/backlog.md`，已改文件先自证后提交，下一批开头优先处理 |
| 收尾 | 报告归档到 `docs/audits/auditN/`，更新 `docs/AUDIT_INDEX.md` 与 `docs/AUDIT_PLAN.md` |

CI 耗时不计入时间盒（推送后等待属后台环节）。

## 十一、报告归档与索引 / Archiving and index

1. 归档位置：`docs/audits/auditN/`（与仍在用的 `audit16/` 同级）。**结案且不再被现行引用的批次迁出 `docs/`**——整目录移到仓库根 [`archive/audits/`](../../archive/audits/)（v29.0.1 起 `audit15/` 及其前序批次已迁，见 [`archive/README.md`](../../archive/README.md)）；迁移后 `docs_audit.py` 的考古层计数（上限 60 项）才算达标。
2. 只复制 `.md` 报告：不复制草稿 `*.draft.md`、修复脚本、备份目录。
3. 目录内必含 `README.md`：批次构成表（7 批，未执行者写明「未执行」）· 统计（报告数、原始发现、P0 / P1、修复与 CI 状态）· backlog 指向。
4. 目录内必含 `backlog.md`：超时未修条目与未执行批次。
5. 更新 [`docs/AUDIT_INDEX.md`](../AUDIT_INDEX.md)：汇总表加一行（链接到 `audits/auditN/README.md`，已迁出的写 `../archive/audits/auditN/README.md`）· 「各批 P0 / P1 口径」加一行 · 新增一个 `auditN` 专节列各批报告链接。
6. 更新 [`docs/AUDIT_PLAN.md`](../AUDIT_PLAN.md)：文件头版本戳随 `pubspec.yaml`；「机制」表补充本轮新增规则；末尾追加「auditN 执行记录」。
7. 版本戳以 `pubspec.yaml` 的 `version:` 为准（当前为 28.14.0 系列），改完执行 `python3 tool/docs_audit.py --fatal` 与 `python3 tool/readme_fact_audit.py --fatal`。
8. 全部相对链接必须指向真实存在的文件（`docs_audit` 的 R3 校验）。

## 十二、超时与 backlog / Timeout and backlog

| 项 | 约定 |
| --- | --- |
| 去处 | `docs/audits/auditN/backlog.md` |
| 每条字段 | 条目编号（指向报告）· `文件:行`（落地当天 `rg -n` 实测）· 归属文件所有权 · 验收口径 |
| 处理顺序 | 下一批开头先清 backlog，再开新审计；backlog 项优先于新 P2 |
| 未执行批次 | 同样进 backlog，并注明未执行原因与建议批次 |
| 不许积压项 | P0 与已确证 P1 不进 backlog；当日修或回滚并在索引登记 |

## 十三、禁止事项 / Prohibited

- 无 cross 裁决即派修复；把单方待议条目当确证修。
- 两个修复子代理共享同一文件；修复代理改白名单外文件。
- 修复代理执行 `git add` / `commit` / `push`，或自行等待 CI。
- 为通过门禁而修改门禁、基线、断言或删除测试。
- 删除、改写历史审计报告；新增报告不登记 `docs/AUDIT_INDEX.md`。
- 归档时复制草稿、脚本与备份目录。

## 十四、跨文件结构判定走脚本 / Structural checks are scripted

audit16 的教训：把 288 个模块切成 20 片派 20 个子代理，子代理排队超过并发上限
（每轮 ≤3 个、队列 ≤10），且每个子代理都在重复阅读 import 语句 —— **效率极低**。
正确的分工：

| 任务形状 | 用什么 |
|---|---|
| 跨文件结构判定（层间依赖矩阵、桥出口消费率、页面可达性、事件/设置闭环、API 接线率） | **主对话脚本**（一次扫全仓，秒级），不派子代理 |
| 逐文件长文阅读（找逻辑 bug、竞态、状态机缺陷） | 子代理，一次只喂一片、且片要小 |
| 真正动手改代码（孤岛文件、明确文件所有权） | 子代理，按第五节派单 |

并发纪律：**每轮最多 3 个 delegation**（与运行时上限一致），不要在一天内攒出 10+ 个
排队 —— 排队中的任务不会因为排到了就更聪明，只会让「派发→验收」的回路变长。
判定类脚本的产出必须落盘（如 `docs/audits/audit16/LAYER_FIT_REPORT.md`），并在
`docs/AUDIT_INDEX.md` 登记。
