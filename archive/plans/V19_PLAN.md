# OGL · 下一阶段计划 v19（运行期可信与收口）

> **更新时间 / Last Updated**：2026-12-30 08:10:00　**对应版本 / Version**：v28.14.0
> 上一阶段：[`V18_REFACTOR_PLAN.md`](V18_REFACTOR_PLAN.md)（结构重构，**已收口**）
> 上一阶段审计：[`../audits/audit15/README.md`](../audits/audit15/README.md)（批 1–5 已修）
> 层级功能拟合：[`../audits/audit16/LAYER_FIT_REPORT.md`](../../docs/audits/audit16/LAYER_FIT_REPORT.md)（待归档）

## 0. 为什么有这一阶段

v18 把「**结构纪律**」做完了：五层边界 + 35 支门禁 + 错误语义单一出口 + 状态收口 +
分域拆文件。v18 结束时仍欠着的三类债，恰好都不是「结构」问题，而是**运行期可信**问题：

1. **体量债还在**：27 个文件 >800 行（1 个 1915 行），`size_audit` 的目标线仍写着
   「离重构目标还差」；
2. **接线债**：138 个 `GhApi` 方法里 35 个没有任何页面/控制器调用；事件系统 8 个里
   仅剩 1 个零订阅（audit16 已修 1 个）；
3. **验证债**：只有 x86_64 一条测试腿（ARM 差异在 x64 上永远测不出来）、没有覆盖率
   门槛、没有真机性能/崩溃基线、audit15 批 6/7 从未执行。

一句话：**v18 让代码「看起来对」，v19 要让代码「在别的机器上、在真机上、在半年后
仍然对」。**

## 1. 范围与验收指标

| 工作包 | 内容 | 现状 → 目标 | 优先级 |
|---|---|---|---|
| **A 大文件收口** | 27 个 >800 行文件分批拆（`repo_file_service` 1915 / `issue_page` 1430 / `net_dns` 1298 / `settings` 1254 / `disk_cache` 1236 / …） | >800 行文件 27 → 0；`size_audit` 重构目标线归零 | P1 |
| **B GhApi 门面收敛** | 18 个域 `part` 文件已拆（最大 326 行）；门面公开方法 136 → ≤30（按域暴露域门面 `api.repos` / `api.issues` / …，调用点迁移） | 136 → ≤30 | P1 |
| **C 预备役 API 登记** | audit16 清单 35 个（PR 详情 12 / 组织与用户 8 / 通知订阅 6 / 其他 9）**按 2027-01-01 裁决是预备役，不接线**；改由 [`../RESERVE_API.md`](../../docs/RESERVE_API.md) 唯一登记，与「忘了接 / 死代码」区分 | 35 个已登记（不再计为缺陷） | ✅ 已落 |
| **D 测试质量与覆盖率** | 执行 audit15 **批 6**（断言有效性、替身失真、静态断言脆弱性）；接入覆盖率采集（`flutter test --coverage`）与**分阶段门槛**（先报告、后 gate） | 覆盖率未知 → 有基线 + 门槛；批 6 结案 | P1 |
| **E ARM64 验证腿** | **E1（本批已落）** `arm64-ci.yml`：ubuntu-24.04-arm 跑全量 `flutter test` + UI 渲染矩阵；**E2** arm64 Linux 桌面构建腿常开（现藏在 `ENABLE_OTHER_PLATFORMS = False`）；**E3** ARM 渲染截图与 x64 基线 diff | E1 ✅ → E2/E3 | P1 |
| **F 文档考古层迁出** | `docs/{archive,audits,plans}` 168 项 → ≤60（README/文档内的相对链接批量重写 + 归档到独立分支/仓库） | 168 → ≤60 | P2 |
| **G i18n 工程化** | 执行 audit15 **批 7**：38 语种键集一致性、占位符、死键（现 WARN）、分片完整性，接门禁 | 批 7 结案；`content.i18n_dead` 从 WARN 清零 | P2 |
| **H 运行期基线** | 启动耗时 / jank / 内存 / 崩溃聚合（先采集再定门槛）；`DownloadEngine.close()` 等「无调用点的生命周期」复查 | 有基线数据 | P2 |

## 2. 批次编排（每批独立可回滚，过 CI 再进下一批）

| 批 | 内容 | 验收 | 状态 |
|---|---|---|---|
| **v19-1** | E1：`arm64-ci.yml`（arm64 runner 跑 flutter test + 截图矩阵）；顺带把 audit16 报告归档到 `docs/audits/audit16/` | arm64-ci 首跑绿；ci 绿 | ✅ **已完成**（run 53128418167：aarch64 上 876 测试全过，artifact `arm64-ui-shots` 7.2 MB） |
| **v19-1b** | 用户流程模拟（CI 自动化功能测试）：`test/flows/ui_flow_test.dart` + 共享夹具 `flow_harness.dart`——**全部 30 个页面**逐个点击可交互控件（每页上限 40 个），断言不崩不溢出；产出 `ui-flow` artifact（页面 PNG + `ui_detail_report.txt`：可点目标 <44dp、无 tooltip 的 IconButton 清单） | 交互烟雾绿；UI 细节报告落盘 | ✅ **已完成**（run 53146344582：溢出 0 / 崩溃 0 / 零尺寸 0 / <44dp 36 处（MD3 紧凑段按钮 40dp 与 Tab 高度）/ 无 tooltip 0） |
| **v19-2** | C（改口径）：35 个未接线 API **不接线**，落 [`../RESERVE_API.md`](../../docs/RESERVE_API.md) 登记表 + audit16 结案说明 | 登记表落盘；audit16 标已结案 | ✅ **已完成**（2027-01-01 主对话裁决） |
| v19-3 | B：GhApi 门面收敛到域门面（先加域门面，再迁移调用点，最后删平铺方法） | 门面方法 ≤30；调用点 0 残留 | 待做 |
| v19-4 | A（1）：`repo_file_service` / `issue_page` / `net_dns` 三拆 | 三文件 ≤800；门禁通过 | 待做 |
| v19-5 | A（2）：其余 24 个 >800 行文件 | >800 行文件 0 | 待做 |
| v19-6 | D：批 6 审计 + 覆盖率采集与门槛 | 覆盖率基线 + 批 6 报告归档 | 待做 |
| v19-7 | G：批 7 审计（i18n 工程化） | 批 7 报告归档；死键门禁转 fatal | 待做 |
| v19-8 | F：文档考古层迁出 | `docs/{archive,audits,plans}` ≤60 | 待做 |
| v19-9 | E2/E3 + H：arm64 桌面构建腿常开、渲染 diff、运行期基线 | 构建腿常开；基线数据落盘 | 待做 |

## 3. 硬约束（沿用 v18 与 audit 工作流）

- **单文件 ≤800 行 / 单类 ≤60 公有方法**（`size_audit` 是 WARN，但 v19 的目标是）
  目标是让它变成 **0 个 WARN**；
- **不新增 god 文件**：拆文件时优先 `part` / 数据+视图+控制三层分离；
- **每次拆分「先搬家后下沉」**：第一批只做文件搬家 + 改 import（行为零变更），
  第二批再下沉逻辑；
- **新增门禁必须先基线后 fatal**（`--baseline` 报告 → 清零 → `--fatal`）；
- **CI 是真源**：本地无 flutter，任何 Dart 改动以 CI 绿为准；
- 子代理只用于「读+改同一批文件」的孤岛任务，主对话负责派发/验收/裁决；
  跨文件结构判定（层间依赖、接线率、事件闭环）一律走脚本，不派子代理（audit16 教训）。

## 4. 风险与缓解

| 风险 | 缓解 |
|---|---|
| arm64 runner 无官方 Flutter SDK 归档（只能 git clone） | 复用 build.yml 的缓存键 `flutter-sdk-git-${FLUTTER_VERSION}-linux-arm64`；`schedule` 每周跑一次兜住上游漂移 |
| arm64 首次跑暴露真实 ARM 差异（数值/FFI） | 这是本阶段**要的结果**：红了就修，不要为绿而 skip |
| 拆 27 个文件引入回归 | 每批只拆 2–3 个；纯搬家优先；拆完跑全量 `flutter test` + 门禁 |
| 门面收敛改动面大（136 方法 / 多页调用） | 先加域门面（不改调用点）→ 逐域迁移 → 最后删平铺方法；每域一个提交 |
| 覆盖率门槛过严导致 CI 长期红 | 先 `--report`，达标后按「只锁不降」写入 baseline |

## 5. 度量目标（v19 验收）

| 指标 | v18 末 | v19 目标 |
|---|---:|---:|
| >800 行 `lib/**` 文件 | 27 | 0 |
| 最大单文件行数 | 1915 | ≤800 |
| `GhApi` 门面公开方法 | 136 | ≤30 |
| 未接线 API（audit16 清单） | 35 | **登记为预备役**（非缺陷，不接线） |
| 零订阅领域事件 | 0（audit16 已修 1） | 0 且门禁固守 |
| 测试腿（架构） | 1（x86_64） | 2（x86_64 + arm64） |
| 覆盖率 | 未知 | 有基线 + 门槛 |
| `docs/{archive,audits,plans}` 项数 | 168 | ≤60 |
| audit15 未执行批次 | 批 6、批 7 | 0 |

## 6. 与 audit15 / audit16 的衔接

- audit15 批 1–5 已修并归档；**批 6 / 批 7 转入本阶段 v19-6 / v19-7**，
  `archive/audits/audit15/backlog.md` 里对应的「未执行批次」两行随本文件生效改为「已排入 v19-6/v19-7」。
- audit16 的 35 条「已实现未接线 API」清单转入本阶段工作包 C；
  其余 P1（`modEntryEmitted` 补订阅）已修，报告归档到 `docs/audits/audit16/`。
- audit16 的方法论结论写进 [`../guides/AUDIT_WORKFLOW.md`](../../docs/guides/AUDIT_WORKFLOW.md)：
  **跨文件结构判定用脚本，子代理只做逐文件深读与实改**，并写明子代理并发上限
  （每轮 ≤3 个、队列 ≤10），避免再次出现「排队过多、效率低」。

## 7. v19-1b 流程模拟发现（2027-01-01，全 30 页逐个点击）

首轮全量跑（run 53151891781）抓到 3 条真 UI 缺陷，已修 1 条、余者入账：

| # | 页面 | 现象 | 处置 |
|---|---|---|---|
| 1 | `code_editor` | 打开查找面板后底部溢出 56px（`OgLCodeFindPanel` 的 `preferredSize` 仍按单行 40dp，而内容是「输入行 + 选项行」两行） | ✅ **已修**：`_kFindHeight = 96` / `_kReplaceRowHeight = 48`，`preferredSize` 随 replaceMode 变化 |
| 2 | `workflow_dispatch` | 接口 404 时永远停在骨架屏（无错误态） | 待修：`AsyncController` 错误分支要渲染错误卡片 + 重试 |
| 3 | `issue` | 评论区 0 条评论却一直显示骨架（comments 拉取失败无错误态）；状态徽章文案 "Opening…"（`openNow` 译文错误） | 错误态同上；文案已改 en `Open` / zh `打开` / zh_Hant `開啟`，其余 35 个语种里同错的值列入 v19-7 人工校对 |

补充：`ui_detail_report.txt` 里 <44dp 的可点目标 47 处（SegmentedButton 40 / TextButton 40 / Tab 46 高 / 快捷 InkWell 34 高 / Switch 60×40 / code_editor 工具按钮 40），属 MD3 紧凑控件与自绘快捷按钮，是否统一抬到 48dp 待定口径。
