# 文档体系统一规范 / Documentation Style Guide

> **状态 / Status**：权威契约 / Normative contract  
> **生效 / Effective**：自 v12.6.10 起 / Since v12.6.10  
> **适用 / Scope**：本仓库全部 Markdown 文档 / All Markdown documents in this repository

> **更新时间 / Last Updated**：2026-12-20 10:00:00　**对应版本 / Version**：v27.2.0

本文件确立唯一的文档体例。各目录既有规范（如 `changed/_content/_STYLE.md`、
`release_notes/README.md`）不得与本文件冲突；冲突时以本文件为准。
This document establishes the single documentation convention. Directory-level
guides shall not conflict with it; where they do, this document prevails.

---

## 一、通用文风 / General Style

**文档戳 / Document stamp**：每篇技术文档在标题（及既有引言引用块）之后、正文之前，
必须标注一行引用块戳：**更新时间精确到秒**（取该文档在 git 中的最后提交时间）与
**对应版本**。历史审计报告的戳反映其撰写时刻，不随版本重写。新文档创建时即加戳。
**Document stamp**: every technical document carries, immediately after its title
(and any existing lead quote block) and before the body, a quote-block stamp with
**last-updated time to the second** (from the document's latest git commit) and the
**corresponding version**. Stamps on historical audit reports reflect their writing
time and are not rewritten per release. New documents are stamped at creation.

| 项 / Item | 规范 / Rule |
| --- | --- |
| 语体 / Register | 正式书面语；陈述事实，不作评价 / Formal written register; state facts, not opinions |
| 人称 / Person | 不使用「我们」「你」「大家」；使用被动或无人称 / No first- or second-person pronouns |
| 禁用 / Prohibited | 口语、营销语、感叹号、表情符号 / Colloquialisms, marketing tone, exclamation marks, emoji |
| 术语 / Terminology | 首次出现的中英并列；其后一致 / Introduce terms bilingually on first use, then keep consistent |
| 数字 / Figures | 不写死版本、文件数、测试数等量值；以工具实测为准 / No hard-coded versions or counts; derive from tooling |
| 引用 / References | 相对链接必须有效；禁止悬空路径 / Relative links must resolve; no dangling paths |

## 一·五、三类文档口风 / Voice by Document Class

文档按读者与目的分为三类，目录归属见 §三。同一段落只使用一种口风。
Documents fall into three voice classes by reader and purpose; a paragraph must not mix classes.

**优先规则**：本表对人称、语体、句式、禁用项按文档类别细化；与前文 §一 表格不一致者，
以本表为准。§一 的人称与禁用条款仅适用于技术人员文档。


| 类 / Class | 读者 / Reader | 目的 / Purpose | 人称 / Person | 语体 / Register | 句式 / Sentence | 允许 / Allowed | 禁止 / Prohibited |
|---|---|---|---|---|---|---|---|
| **技术人员文档** Technical | 贡献者、审阅者、构建发布工程师 | 读者能据此修改并验证代码 | 无人称、被动；「读者可…」「须…」 | 精确、可证伪；符号与路径必须与代码一致 | 短陈述句；条件与结果分明 | 类名、路径、门禁命令、具体量值（以实测为准） | 营销语、感叹号、情绪词、对用户喊话 |
| **使用文档** Usage | 终端使用者 | 读者能完成一个具体任务 | 第二人称可省；用「可」「请」；不出现「我们」 | 平实、可操作；一次一个动作 | 祈使或「先…再…」；步骤编号 | 用户可见的名词、平台名、按钮名 | 类名、内部路径、CI、实现机制、版本号堆砌 |
| **宣传文档** Promotional | 潜在用户、访客 | 读者决定是否尝试 | 面向读者但克制；不用「我们」自夸 | 具体、有据；先讲收益，再用特性证明 | 短句、主动；首屏回答「是什么/给谁/做什么」 | 可核实的价值陈述、真实数字（带出处） | 无证最高级、伪造社会证明、假紧迫、感叹号 |

三类文档都要遵守：

1. 同一概念在界面、文档、宣传、API 里用同一个名字。改名按迁移处理，同时更新各处。
2. 断言要有对应等级的证据。技术文档的符号指向源码；宣传文档的客观断言要有可核实依据，没有依据就删掉。
3. 写清出错时的情形。技术文档写失败模式与排查，使用文档写「出错后怎么办」，宣传文档不承诺做不到的体验。

细则与良好示例见：技术人员文档 `guides/VOICE_TECHNICAL.md`、使用文档 `guides/VOICE_USAGE.md`、
宣传文档 `guides/VOICE_PROMOTIONAL.md`；界面内文案另见 `archive/audits/DESIGN_DIRECTION.md` 的 Content voice 一节。

## 二、中英双语格式 / Bilingual Format

正式规范与发布说明采用**中英逐条对照**：中文在前，英文紧随，
以 ` / ` 分隔标题，段落之间不交替整篇译文。
Normative and release documents use **line-by-line bilingual presentation**:
Chinese first, English immediately after; section titles separated by ` / `.
Do not append a full translation as a separate block.

示例 / Example：

```
## 新增 / Added

- 新增离线缓存；网络中断时仍可查看最近内容。
  Added offline caching; recent content remains available when the network is unavailable.

## 修复 / Fixed

- 修复同名文件覆盖；下载时自动选择不冲突的文件名。
  Fixed same-name overwrite; downloads now select a non-conflicting file name.
```

## 三、目录职责 / Directory Responsibilities

**层级口径 / Layer terminology**：代码依赖门禁按四层 L0–L3
（kernel / base / domain / surface）计层，`lib/platform` 为独立平台门面层，
只依赖 kernel。`ARCHITECTURE.md` 的「五层」描述包含该门面层，两者并不矛盾；
引用时须写明所采口径，不得混用。
The dependency gate counts four layers L0–L3 (kernel / base / domain / surface);
`lib/platform` is a separate platform-facade layer depending only on kernel.
The "five layers" wording in `ARCHITECTURE.md` includes that facade. State which
convention is used; do not mix the two.

语言与格式按**读者**区分；同一目录内不得混用不同代际的体例。
Language and format follow the **audience**; a single directory shall not mix
conventions from different generations.

| 目录 / Directory | 读者 / Audience | 口风类 / Voice | 语言 / Language | 体例 / Format |
| --- | --- | --- | --- | --- |
| `release_notes/v*.md` | 用户、Release 页 / Users, Release page | 宣传（公告）/ Promotional | 中英逐条对照 / Bilingual | 固定小节 / Fixed sections |
| `CHANGELOG.md` | 贡献者 / Contributors | 技术人员 / Technical | 中英对照要点 / Bilingual entries | 版本倒序 / Reverse-chronological |
| `changed/_content/v*.md` 与 `_posts/` | 网站读者 / Site readers | 使用 / Usage | 中文书面语 / Formal Chinese | 面向使用者，见 `_STYLE.md` / User-facing, see `_STYLE.md` |
| `docs/` 顶层 / Top level | 贡献者、审阅者 / Contributors, reviewers | 技术人员 / Technical | 中文为主；术语双语 / Chinese with bilingual terms | 长期规范与总索引 / Normative contracts and master indexes |
| `archive/legacy/` | 追溯者 / Historians | 技术人员 / Technical | 中文 / Chinese | 历史一次性审计与修复笔记（不改写） / Dated one-shot audits, not rewritten |
| `archive/audits/` | 审阅者 / Reviewers | 技术人员 / Technical | 中文为主 / Chinese | 近期系统性审计：任务书、报告、席位子目录 / Recent systematic audits |
| `archive/plans/` | 贡献者 / Contributors | 技术人员 / Technical | 中文为主 / Chinese | 已完成或过期计划、任务书、状态快照 / Completed or superseded plans |
| `docs/guides/` | 使用者、运维者 / Users, operators | 使用（USAGE）/ 技术人员（其余）/ Usage or Technical | 中文为主 / Chinese | 使用与运维指南 / User-facing and operations guides |
| `docs/plans/`（在用）/ `docs/audits/`（在用） | 贡献者、审阅者 / Contributors, reviewers | 技术人员 / Technical | 中文为主，术语双语 / Chinese with bilingual terms | 仍在用的计划与设计规范、仍在引用的审计目录；一次性产物落地即迁至仓库根 `archive/` / Live plans and specs only; one-shot artifacts move out to `archive/` |
| `README.md` 卷首 | 访客 / Visitors | 宣传 / Promotional | 中文为主；关键术语双语 / Chinese with bilingual key terms | 地图式，不写量值 / Index-style, no counts |
| `README.md` 其余、`README-en.md`、`AGENTS.md` | 贡献者 / Contributors | 技术人员 / Technical | 中文为主；关键术语双语 / Chinese with bilingual key terms | 地图式，不写量值 / Index-style, no counts |

发布说明固定小节（无内容则整节删除；`合规 / Compliance` 仅在涉及许可/法律声明时出现）/ Fixed release-note sections
(omit an empty section entirely)：

`新增 / Added` → `改进 / Improved` → `修复 / Fixed` →
`变更 / Changed` → `已知限制 / Known limitations` → `产物 / Artifacts`。

## 四、历史分界 / Historical Boundary

v12.6.10 之前的文件保留原始体例，不追溯改写：一次性报告是当时的原始记录，
批量重写会失真并制造死链。撕裂指的是**同一目录内代际混用**，
由本文件划定分界后不再新增异体。
Files predating v12.6.10 retain their original style and shall not be rewritten
retrospectively: historical reports are contemporaneous records, and bulk
rewriting would distort them and break links. "Inconsistency" denotes
generation mixing **within one directory**; this document closes that boundary.

- `release_notes/README.md`：仅保留体例与自动化说明，删除过期的版本清单。
  Retain convention and automation notes only; remove the stale version table.
- `changed/_content/_STYLE.md`：与本文对齐，不另立冲突条款。
  Align with this document; introduce no conflicting rules.
- `docs/guides/REPO_HYGIENE.md` 等历史整理报告：保留原表，以「现状勘误」标注当前口径。
  Historical hygiene reports keep their tables and mark current figures via an erratum.

## 五、维护纪律 / Maintenance Discipline

1. 新增文档先判定所属目录，再套用对应体例 / Classify the directory before writing.
2. 规范类文档的修改须中英双语、正式、成对 / Changes to normative documents shall be bilingual, formal, and paired.
3. 发布说明正文与线上 Release 正文必须一致 / Release-note files and published Release bodies must match.
4. 新增审计/审查报告须登记于 `docs/AUDIT_INDEX.md` / Register new reports in `docs/AUDIT_INDEX.md`.
5. 每次整理后实测死链与全量门禁 / Verify dead links and run all gates after each cleanup.
