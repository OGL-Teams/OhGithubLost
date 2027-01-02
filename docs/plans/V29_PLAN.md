# v29 计划：UI 迭代 + 7×3 全量审计 + 发布

> **更新时间 / Last Updated**：2027-01-01　**对应版本 / Version**：v29.0.1（目标 v29.0.0）
> 前置：[`V19_PLAN.md`](../../archive/plans/V19_PLAN.md)（v19 收口） · 审计方法：[`../guides/AUDIT_WORKFLOW.md`](../guides/AUDIT_WORKFLOW.md)
> 发布手册：[`../guides/RELEASE_RUNBOOK.md`](../guides/RELEASE_RUNBOOK.md)

## 0. 用户指令（原文要点）

1. **UI 迭代方向（全部落地）**
   - 下载页面加强；
   - 仓库加强：横幅用英文缩短长度、尽量挤到单行；release 仅版本号、其余图标即可；
     仓库详情页 / 个人信息**所有信息条目可点击跳转**（语言条目例外）；UI 也得加强；
     把 fork 按钮拆到 star 旁边；
   - 发现页面**代码完全重写**：改成小红书式布局（双列瀑布流卡片），动画与 UI 质量提升；
   - 部分页面有严重缓存 / UI 时序问题：设置页面信息内容加载、元素共享的位置预留；
   - UI 分级还需要更规范；
   - **README 页面（rendered README 视图）鲁棒性史诗级加强** —— 指 `lib/surface/view/widgets/content/readme_view.dart` 及其调用页（repo / issue / PR / release detail）的 markdown 渲染健壮性，不是 README.md 文档。
2. 派 **21 个子代理分 7 批**全面检查代码，每批合并结果完成修复，最后**发布 v29**。

## 1. 7 批 × 3 代理审计（运行时排队上限决定「批内 3 并发、批间串行」）

| 批 | 3 个代理的分工 | 产出 | 状态 |
|---|---|---|---|
| 1 | 仓库页 + 个人信息页 UI 迭代；下载页加强；发现页重写方案 | `v29/b1_a|b|c.md` | 进行中 |
| 2 | 设置页缓存/时序；共享元素位置预留；UI 分级规范 | `v29/b2_*.md` | 待做 |
| 3 | **README 渲染鲁棒性**（`readme_view.dart` 及调用页：畸形 markdown / 超长行 / 巨大表格 / 图片失败 / 链接 scheme 安全 / HTML 注入 / 超大文本性能）；文件预览与代码编辑器；通知与下载状态时序 | `v29/b3_*.md` | 待做 |
| 4 | 逐页 UI 细节审计（30 页分 3 组）：溢出 / 对齐 / 间距 / 文案 / 空错态 | `v29/b4_*.md` | 待做 |
| 5 | 交互与状态机：加载→空→错→重试→成功 四态闭环；共享元素与 Hero 时序；缓存失效 | `v29/b5_*.md` | 待做 |
| 6 | 测试与门禁：流程模拟扩展、UI 细节报告清零、门禁补齐 | `v29/b6_*.md` | 待做 |
| 7 | 发布链与文档：版本四处同步、release_notes / CHANGELOG / changed、docs 版本戳 | `v29/b7_*.md` | 待做 |

纪律：**文件所有权**（同一 `.dart` 文件只许一个修复代理改）· 批内 3 个只读审计 → 主对话合并去重 →
再派修复 · 每批完成即跑 `prepush_check` + CI · 跨文件判定走脚本不派代理。

## 2. UI 迭代清单（合并代码后逐项打勾）

- [ ] 仓库页横幅：英文缩短、单行；release 徽标仅版本号、其余为图标
- [ ] 仓库页：fork 按钮移到 star 旁边（并列同组）
- [ ] 仓库详情页 + 个人信息页：所有信息条目可点击跳转（语言条目例外）
- [ ] 仓库页 / 下载页 UI 加强（间距、层级、空错态、动效）
- [ ] 发现页：完全重写为小红书式双列瀑布流 + 动画与 UI 质量提升
- [ ] 设置页：信息加载时序（无骨架闪烁 / 无陈旧数据闪现）
- [ ] 共享元素：位置预留（无跳动）
- [ ] UI 分级规范补齐（字号/间距/圆角/动效分级）
- [ ] **README 页面鲁棒性**史诗级加强（渲染器对畸形 markdown / 超长行 / 代码块 / 图片 / 链接 scheme / 表格 / HTML 注入 / 超大文本的健壮性 + 不崩页面）
- [ ] 上轮 UI 清单：`workflow_dispatch` 404 错误态；`issue` 评论区骨架僵死；`<44dp` 可点目标口径

## 3. 发布 v29（全部完成后）

1. 版本四处同步：`pubspec.yaml`（29.0.0+290000）→ `python3 tool/version_sync.py --fix` → 文档版本戳
   （`docs/ARCHITECTURE.md` / `QUALITY_STANDARD.md` / `SURFACE_LAYERING.md` / `DESIGN_CONSTITUTION.md` / guides）；
2. `release_notes/v29.0.0.md` + `CHANGELOG.md` + `changed/_content/v29.0.0.md`，`python3 changed/check_content.py --check`；
3. 全套门禁 + CI 全绿 → `build.yml` `workflow_dispatch`（stable / 29.0.0 / 290000）→ `release-verify`；
4. 发布后复核：Release 资产齐全、boot manifest 签名、README 事实审计。
