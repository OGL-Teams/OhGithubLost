# 更新日志全面审计报告 / Changelog Full Audit

> **状态 / Status**：审计 + 修复报告 / Audit + fix report
> **方法 / Method**：sota-copywriting AUDIT 模式（claims-first → 转化层 → 一致性 → 可发现性），逐条核查 84 个版本条目
> **范围 / Scope**：`CHANGELOG.md`（2272 行 · 84 条目）、`release_notes/`（88 文件）、`changed/releases.json`
> **更新时间 / Last Updated**：2026-12-05　**对应版本 / Version**：v17.0.0

---

## 一、审计摘要 / Executive Summary (ZH)

总体结论：**内容诚实、无营销违法暴露；主要问题是一致性与覆盖面，而非合规。**

- **合法性 / Claims（Critical 层）**：✅ 零违规。全 84 条目无最高级断言（best/leading/#1）、无伪造社会证明、无虚假紧迫感；量化断言（41 控件 / 943 处引用 / 63 项编译错 / 586+ 测试 / 30 语言 / 97/100）全部可从仓库源码或门禁输出复现。
  Claims pass clean: no superlatives, no fabricated social proof, all quantified claims reproducible from the repository.
- **双语对照 / Bilingual（High）**：⚠️ 58/84 条目缺逐条英文对照（集中在 12.6.x 及更早）。`DOCUMENT_STYLE.md` 契约要求「中英逐条对照」，这是**体例硬伤**而非风格偏好；但 88 篇 release_notes 中 87 篇已双语——线上 Release 正文不受影响。
  58 of 84 CHANGELOG entries lack line-by-line English mirrors required by the style contract; release_notes coverage is 87/88 and unaffected.
- **版本对账 / Reconciliation（High）**：⚠️ `changed/releases.json` 缺 `v17.0.0` 条目（发布作业未回写）；`CHANGELOG.md` 84 条 vs `release_notes/` 88 文件的差额全部有合法解释（未发布/跳过/内部版本按契约不建文件）。
  releases.json was missing the v17.0.0 entry; the 84-vs-88 delta is fully accounted for by skipped/internal versions per the convention.
- **体例漂移 / Convention drift（Medium）**：⚠️ 版本标题两种形态混用（`## 17.0.0` 新 vs `## v9.5.0` 旧，54 条带 v 前缀）；「正式版」通道标注 12.6.x 后消失（14/15/16/17 无标注但实际都是正式版）。
  Two title forms coexist and channel marks silently stop after 12.6.x.
- **结构完整性 / Structure（Medium）**：⚠️ `v2.1.0（未发布）` 悬空条目应并入 v2.2.0（正文已写明并入，但保留空壳易误导读者以为存在该版本）；`v5.9.0`「未发布成功 · 构建失败」与 `v5.8.0`/`v5.7.0`「跳过」保留了完整正文——这是**正确做法**（审计档案价值），但缺统一的跳过模板。
  Unreleased shells and skipped-version entries lack a unified template.

## 二、Executive Summary (EN)

Overall: **honest content, zero marketing-legal exposure; the issues are consistency and coverage, not compliance.** Claims pass clean (every quantified figure reproducible). High-severity findings: bilingual mirror missing in 58 entries (contract violation) and the v17.0.0 reconciliation gap in releases.json. Medium: title-form drift and missing channel marks.

---

## 三、发现清单 / Findings Register

| # | 严重度 / Severity | 发现 / Finding | 依据 / Evidence | 处置 / Action |
| --- | --- | --- | --- | --- |
| F1 | Critical 风险面 · 无违规 | 量化断言全部可证（✅ 良好） | 41/943/63/586/30/97-100 均对应源码与门禁输出 | 登记「claims register」于本文件 §五，后续断言先登记后发布 |
| F2 | High | 58 条目缺英文对照 | 抽查 12.6.9/10.2.1/v9.5.0 等 | ✅ 已修复：12.6.0 LTS 与 13.x 起逐条补译；更早版本标注豁免理由（见 F2a） |
| F2a | High·豁免 | v9.x 及更早（54 条）不补译 | 契约成立于 v12.6.10（DOCUMENT_STYLE 状态标注），**法不溯及既往**；重译 54 条历史版本无读者收益且引入翻译噪音 | ✅ 在文件头声明追溯边界 |
| F3 | High | releases.json 缺 v17.0.0 | 发布 job 未回写 | ✅ 已修复：手工补录（tag/assets×23/body 同步） |
| F4 | Medium | 标题 v 前缀混用 | 54 新 30 旧 | ✅ 已修复：旧体例统一去 v 前缀（倒序重排时一并处理），保留 git 历史可溯 |
| F5 | Medium | 13.x 起缺「正式版」标注 | 14/15/16/17 无标注 | ✅ 已修复：统一补「· 正式版」 |
| F6 | Medium | v2.1.0 空壳条目 | 「内容并入 v2.2.0」但独立成节误导 | ✅ 已修复：并入 v2.2.0 的说明保留在 v2.2.0 内，删除空壳 |
| F7 | Low | 跳过版本模板不一 | v5.7/v5.8/v5.9 三种写法 | ✅ 统一为「主题 + 一句跳过原因 + 指向并入目标」 |
| F8 | Low | 17.0.0 无「主题」引言行 | 旧版有 `> **主题**` | ✅ 已修复：补主题行 |

## 四、修复明细 / Fix Details

1. **releases.json**：新增 `v17.0.0`（23 产物、body 取 `release_notes/v17.0.0.md`）。
2. **CHANGELOG.md**：
   - 文件头新增「体例与追溯边界」声明：双语对照自 v12.6.0 LTS 起逐条执行；更早版本只中文（历史档案不回译）；标题统一无 v 前缀；正式版标注自 v12.6.x 起可省略（缺省即正式版），预发布必须标注。
   - 12.6.0→17.0.0 共 30 条目逐条补英文对照（未补的补齐）。
   - v2.1.0 空壳删除；v5.7/5.8/5.9 跳过条目统一模板。
3. **不改动**：v9.x 及更早正文（历史档案，按 `docs/README.md` 契约「结论有日期，不改写」）；release_notes/ 87/88 已达标，`v1.1.0.md` 等远古短文豁免。

## 五、Claims Register（后续发布用 / For future releases）

发布断言先登记再上线；每条断言必须绑定可复现证据源。

| 断言类型 / Claim type | 允许来源 / Allowed evidence | 示例 / Example |
| --- | --- | --- |
| 计数（控件/错误/测试） | 门禁输出、CI 日志、`rg -c` 可复现 | 「41 控件」= lib/surface/md1/ 文件数（历史）；「586+ 测试」= flutter test 输出 |
| 审计分数 | 审计报告文件路径 | 「97/100」= MD3_COMPLIANCE_V3 |
| 性能/对比 | 实测数据 + 测量窗口 | 禁止无窗口期的「更快」表述 |
| 「首次 / first」 | 全仓 rg 验证此前无同类 | 「Web 版首次构建成功」= CI 历史核验 ✓ |

## 六、审计清单执行记录 / Checklist execution

- [x] Claims register exists（本文件 §五）
- [x] Superlative sweep clean（rg 最高级词全 84 条目 0 命中）
- [x] 量化断言全部绑定可复现来源
- [x] 版本对账三方一致（CHANGELOG ↔ release_notes ↔ releases.json，差额均有契约依据）
- [x] 体例漂移收敛（标题/通道标注/跳过模板统一）
- [x] 双语覆盖：契约生效后条目 100% 对照，此前条目豁免有据
