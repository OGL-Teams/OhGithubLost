# 版本制度 / Versioning Policy

> **状态 / Status**：权威契约 / Normative contract
> **生效 / Effective**：自 v29.0.0 起 / Since v29.0.0
> **适用 / Scope**：版本号（`MAJOR.MINOR.PATCH`）、预发布命名、构建号、git tag、发布说明文件、升版流程 / Version numbers, pre-release naming, build numbers, git tags, release-note files, and the version-bump procedure

> **更新时间 / Last Updated**：2027-01-02 03:25:00　**对应版本 / Version**：v29.0.1

本文件确立唯一的版本命名制度，从属于 [`DOCUMENT_STYLE.md`](DOCUMENT_STYLE.md)。
既有文件（`docs/guides/RELEASE_RUNBOOK.md`、`AGENTS.md`、`release_notes/README.md`）
与本文件冲突时以本文件为准；本文件只规定**命名与升版规则**，
发布操作步骤以 `docs/guides/RELEASE_RUNBOOK.md` 为准。
This document establishes the single version-naming policy and is subordinate to
[`DOCUMENT_STYLE.md`](DOCUMENT_STYLE.md). Where existing files conflict, this document prevails;
it governs **naming and the bump procedure** only; operational steps live in
`docs/guides/RELEASE_RUNBOOK.md`.

---

## 一、版本号语义 / Version-number semantics

版本号采用三段式语义化版本 **`MAJOR.MINOR.PATCH`**（Semantic Versioning 2.0.0 的三段形式）。
Version numbers use the three-part semantic form **`MAJOR.MINOR.PATCH`**
(the three-part form of Semantic Versioning 2.0.0).

### 1.1 三段的含义 / Meaning of the parts

| 段 / Part | 含义 / Meaning |
| --- | --- |
| `MAJOR` | 整体换代：界面、交互或数据模型出现不兼容变更；一个 MAJOR 内不承诺跨代兼容 / Generation change: incompatible changes to UI, interaction or data model; no cross-generation compatibility is promised |
| `MINOR` | 向后兼容的功能增量；一条「功能泳道」收口即升一位 / Backward-compatible feature increment; one closed feature lane raises this digit |
| `PATCH` | 向后兼容的缺陷修复、文案与资源小修 / Backward-compatible defect fixes, wording and asset touch-ups |

### 1.2 升位判定表 / Bump decision table

| 变更性质 / Nature of change | 升位 / Bump | 例 / Example |
| --- | --- | --- |
| 整版视觉与交互重做；页面结构、路由或本地数据格式不兼容 | `MAJOR` | `28.14.0` → `29.0.0`（整版重做） |
| 新增页面、新功能、成批体验改动，且旧数据可继续使用 | `MINOR` | `28.12.0` → `28.13.0` |
| 修缺陷、改文案、换资源、内部重构且外部行为不变 | `PATCH` | `26.3.1` → `26.3.2` |
| 仅文档、CI、门禁、构建脚本改动，不带发行包 | 不升版，或下一版顺带 | 见 §五注 |

判定顺序 / Decision order：先判是否发生不兼容变更（是 → `MAJOR`），
再判是否引入新功能（是 → `MINOR`），否则 `PATCH`。升位时低位归零。
Sequence: check for incompatibility first (`MAJOR`), then for new capability (`MINOR`), else `PATCH`.
Higher digits reset to zero on a bump.

### 1.3 历史口径 / Historical anchoring

`28.x` 系列全部为 `MINOR` 递增（`28.1.0` … `28.14.0`，每条为一条功能泳道），
`28.14.0` → `29.0.0` 为整版重做触发的 `MAJOR` 递增。
`28.x` was a pure `MINOR` sequence (one feature lane per release); `28.14.0` → `29.0.0`
was a `MAJOR` bump caused by a full-generation rewrite.

---

## 二、预发布命名 / Pre-release naming

预发布后缀写在 `PATCH` 之后，形式为 `-<通道>.<序号>`，序号从 `1` 起。
A pre-release suffix follows `PATCH` in the form `-<channel>.<ordinal>`; the ordinal starts at `1`.

| 通道 / Channel | 形式 / Form | 用途 / Use |
| --- | --- | --- |
| `beta`（主用 / primary） | `29.0.0-beta.1`、`29.0.0-beta.2` … | 面向测试者的公开预发布 / public pre-releases for testers |
| `rc` | `29.0.0-rc.1`（同版最多 2 个 / at most two per version） | 正式发布前的最后校验 / final verification before a stable release |
| `alpha` | `29.0.0-alpha.1` | 仅内部试用或异常情况（如需要提前验证一条高风险链路）/ internal trials or exceptional cases only |

规则 / Rules：

1. **beta 为主通道**；`alpha` 与 `rc` 只在上述用途成立时使用，不得与 `beta` 并列发同一构建。
   `beta` is the primary channel; `alpha` and `rc` are used only as described and never in parallel
   for the same build.
2. **只递增 beta 段**：同一目标版本的预发布只在末尾序号上递增（`beta.1` → `beta.2`），
   `MAJOR.MINOR.PATCH` 在 beta 期间不得变动；beta 期间不引入新功能，只做缺陷修复与收尾。
   During a beta series only the ordinal advances; `MAJOR.MINOR.PATCH` stays fixed and no new
   features are introduced.
3. **不重发同号**：已发布的预发布不删除、不覆盖、不复用同一序号；发现缺陷即发下一个序号。
   Published pre-releases are never deleted, overwritten or re-used; a defect is answered by the
   next ordinal.
4. **序号必写**：预发布必须带序号（`-beta.1`），裸通道后缀（`-beta`）自本制度生效起不再使用；
   生效前已有的历史 tag 与文件不追溯（见 §七）。
   A pre-release always carries an ordinal; bare channel suffixes are no longer produced; historical
   ones are not rewritten (§七).
5. **预发布不得跨越正式版**：目标版本 `X.Y.Z` 发布正式版后，该版本的 beta 序列即终止，
   后续改动进入 `X.Y.Z+1` 或 `X.(Y+1).0`。
   After `X.Y.Z` ships as stable, its beta series ends; further work targets the next version.
6. **从 beta 到正式版**：beta 序列停止后发布同名正式版 `X.Y.Z`（不带任何后缀），
   正式版不得与任何预发布同名或复用其序号。
   When the beta series stops, `X.Y.Z` ships bare; a stable version never shares a name with a
   pre-release.

---

## 三、构建号 / Build number

`pubspec.yaml` 的 `version` 字段形如 `version: X.Y.Z+B`；`B` 为构建号（正整数）。
`pubspec.yaml` carries `version: X.Y.Z+B`; `B` is the build number (positive integer).

**稳定版公式 / Stable formula**

```
B = MAJOR × 10000 + MINOR × 100 + PATCH
```

- 约束 / Constraints：`MAJOR ∈ [1, 99]`、`MINOR ∈ [0, 99]`、`PATCH ∈ [0, 99]`；
  `B` 为六位以内十进制整数，三个字段占位固定，不随数值变宽。
  `B` is a decimal integer of at most six digits; the three fields keep fixed positions.
- 单调性 / Monotonicity：版本三元组序与 `B` 的数值序一致；升位必须使 `B` 严格增大。
  The ordering of `(MAJOR, MINOR, PATCH)` agrees with the numeric order of `B`.
- 历史校验点 / Historical checkpoints：`28.14.0` → `28×10000 + 14×100 + 0 = 281400`；
  `29.0.0` → `29×10000 + 0 + 0 = 290000`；`29.0.1` → `290001`。
- 不追溯 / No retroactive rewrite：本制度生效前更早的构建号（例如 `26.3.1+260310`）保留原值，
  不重算。Earlier build numbers keep their original values.

**预发布 / Pre-releases**

预发布的 `+B` 与目标正式版同号（`29.0.0-beta.1+290000`）；beta 序号不进入 `B`。
A pre-release reuses the build number of its target stable version (`29.0.0-beta.1+290000`);
the beta ordinal does not enter `B`.

### 3.1 Android `versionCode`（第三轮定稿 / final in round 3）

`versionCode` 取自 `workflow_dispatch` 的 `version_number` 输入，与 `+B` 是**两套号**。
`versionCode` comes from the `version_number` dispatch input and is **independent** of `+B`.

```
base = MAJOR × 10000 + MINOR × 100 + PATCH
正式版 / stable        : versionCode = base
预发布 / pre-release   : versionCode = base − 100 + 序号   （序号 ∈ [1, 99]）
```

- **预留号段 / reserved band**：相邻 MINOR 的 `base` 相差 100，预发布占用
  `(base − 100, base)` 这 99 个整数，正式版占 `base` 本身。
- **只对 `PATCH = 0` 的版本发预发布**（`X.Y.0-beta.N`）：`PATCH ≥ 1` 的版本 `base` 与前一个
  `base` 只差 1，中间没有号段，`tool/version_format_audit.py` 直接判失败。
  A pre-release is only for `PATCH = 0` versions; `PATCH ≥ 1` has no room and is rejected.
- **单调且不冲突 / monotone and collision-free**：

  | 版本 | `versionCode` |
  | --- | --- |
  | `28.14.0` | `281400` |
  | `29.0.0-beta.1` | `289901` |
  | `29.0.0-beta.2` | `289902` |
  | `29.0.0-beta.99` | `289999` |
  | `29.0.0` | `290000` |
  | `29.0.1` | `290001` |
  | `29.1.0-beta.1` | `290001` ⚠ 仅当 `29.0.1` 未发布时可用 → 见下条 |

  三条硬约束：
  1. `beta.1 < beta.2 < … < 同版正式版`：预发布号**永远小于**其目标正式版的 `base`，
     于是从 beta 覆盖安装正式版是**升级**（旧方案的 `base + 序号` 会被系统当成降级拒绝，
     已作废）。
  2. 预发布号必须 **> 已发布的最后一个正式版号**：上一 MINOR 的补丁位恰好占据
     `(base − 100, base)`（例：`29.1.0` 的预留带 = `29.0.1 … 29.0.99` 的编号）。
     若上一 MINOR 已发过补丁版 `X.(Y−1).k`，序号从 `k + 1` 起（`29.0.3` 已发 →
     `29.1.0-beta.4`），不得撞号。
  3. 同号不重发、序号只增不倒退（§二.3）。
- **校验 / Enforcement**：`tool/version_format_audit.py`
  - `--version X.Y.Z[-beta.N] --number N`：单个版本与 `versionCode` 对账（正式版 = `base`，
    预发布 = `base − 100 + 序号`）；`build.yml` 的「Validate version against pubspec」步即此判定。
  - `--check-sequence a,b,c,…`：发布顺序的 `versionCode` 必须**严格递增**——
    拦「beta 号 ≥ 正式版号」「序号倒退」「同号重发」「撞号」（约束 2）。
  - 示例：`python3 tool/version_format_audit.py --check-sequence 29.0.0-beta.1,29.0.0-beta.2,29.0.0`。

---

## 四、git tag、Release 与发布说明文件 / Tags, Releases and release-note files

| 对象 / Object | 规则 / Rule | 例 / Example |
| --- | --- | --- |
| git tag | `v` + 版本号；预发布带通道与序号 / `v` + version, channel and ordinal for pre-releases | `v29.0.0`、`v29.0.0-beta.1` |
| Release 标题 / title | 与 tag 完全相同 / identical to the tag | `v29.0.0-beta.1` |
| Pre-release 标记 / flag | 通道非 `stable` 时**必须**勾选 Pre-release / mandatory for non-stable channels | `prerelease: true` |
| 发布说明文件 / notes file | `release_notes/v<版本>.md`，预发布同样建文件 / one file per release, pre-releases included | `release_notes/v29.0.0.md`、`release_notes/v29.0.0-beta.1.md` |
| `CHANGELOG.md` 标题 / heading | 版本号不带 `v` 前缀；预发布须在标题上标注通道与序号 / no `v` prefix; pre-releases marked | `## 29.0.0-beta.1（2027-01-05 · 预发布）` |
| 产物名 / artifact name | `OGL-v<版本>-<平台标签>.zip`（由 `build.yml` 生成）/ produced by `build.yml` | `OGL-v29.0.0-beta.1-Android.arm64-v8a.zip` |

非发布 tag（不以 `v` 开头的辅助标记，如 CI 快照）不属于本制度的校验范围。
Non-release tags (auxiliary markers not starting with `v`, such as CI snapshots) are outside this
policy's scope.

预发布的发布说明与正式版同体例（中英逐条、固定小节，见 `docs/DOCUMENT_STYLE.md`）；
无内容的小节整节删除。发布说明正文与线上 Release 正文必须一致。
Pre-release notes follow the same convention as stable notes; empty sections are dropped and the
file body must match the published Release body.

---

## 五、升版流程清单 / Version-bump checklist

适用：任何改变 `pubspec.yaml` 版本字段的提交（正式版与预发布）。按序执行。
Applies to any commit that changes the `pubspec.yaml` version field, stable or pre-release.

| # | 步骤 / Step | 命令或文件 / Command or file |
| --- | --- | --- |
| 1 | 按 §一判定升位（正式版）或按 §二确定通道与序号（预发布） / decide the bump or the channel ordinal | 本文件 §一、§二 |
| 2 | 改 `pubspec.yaml` 的 `version:` 为 `X.Y.Z+B` / set the version field | `pubspec.yaml` |
| 3 | 同步设备端版本常量 / sync the in-app version constant | `python3 tool/version_sync.py --fix` |
| 4 | 校验版本号、构建号、`versionCode`、tag 与发布说明命名 / validate naming | `python3 tool/version_format_audit.py --fatal`；预发布再跑 `--version <版本> --number <versionCode> --fatal` 与 `--check-sequence <上一版>,<本版>` |
| 5 | 备齐发布说明三件套 / prepare the three release documents | `release_notes/v<版本>.md`、`CHANGELOG.md`、`changed/_content/v<版本>.md` |
| 6 | 内容门禁 / content gate | `python3 changed/check_content.py --check` |
| 7 | 文档同步门禁 / documentation sync gate | `python3 tool/doc_sync_gate.py --fatal` |
| 8 | 门禁总检 / full gate check | `python3 tool/gate_of_gates.py --fatal` |
| 9 | 触发构建 / dispatch the build | `build.yml`：`channel`、`version_name`、`version_number` |
| 10 | 发布后核验 / post-release verification | `release-verify.yml`，见 `docs/guides/RELEASE_RUNBOOK.md` §5 |
| 11 | 归档 / archive | `tool/refresh_releases.py`、`changed/generate_posts.py`、`tool/gen_release_inventory.py` |

**批准 / Approval**：步骤 1–8 的改动以 Pull Request 提交，须至少 1 位维护者 approve 且 CI 全绿；
步骤 9–11 由具备仓库写权限的维护者执行。贡献流程见 [`../CONTRIBUTING.md`](../CONTRIBUTING.md)。
Steps 1–8 land as a Pull Request with at least one maintainer approval and all-green CI; steps 9–11
are run by a maintainer with write access.

**纯文档或 CI 改动 / Documentation-only or CI-only changes**：不产生发行包时不升版；
此类改动仍须过步骤 7、8 的门禁。Changes that ship no artifact do not bump the version but still
pass the gates in steps 7–8.

---

## 六、「不更文档不准发 release」的落点 / Documentation-sync gate

「文档未同步即禁止发布」由 `tool/doc_sync_gate.py` 执行，**已全链接线（第三轮升 fatal）**：
The rule "no release without documentation sync" is enforced by `tool/doc_sync_gate.py`, now fully
wired and fatal (round 3):

| 落点 / Where | 现状 / Current state |
| --- | --- |
| `tool/gate_manifest.json` | `content.doc_sync` 已由 `warn` 升为 **`fatal`**（第三轮）：`gate_runner.py --fatal` / `gates.sh` 本地即按 fatal 计数 |
| `tool/gate_of_gates.py` | `GATES` 登记 `doc_sync_gate`（任意 CWD 下可跑、自报「变更范围：」）；`NEGATIVES` + 合成真 git 仓反例「只改 `lib/` 不改文档 → 必须打红」 |
| `ci.yml`（quality job） | 步骤 `Doc sync gate`：`--base "$DOC_SYNC_BASE" --fatal`，失败写 `FAIL: doc_sync_gate` 进严格模式汇总并阻断合并 |
| `build.yml`（release job） | 步骤 `Doc sync gate (release)`：`--release-check --fatal`，发布三件套缺失即不创建 GitHub Release |
| 本文件 §五 步骤 7 | 升版清单里的本地入口 `python3 tool/doc_sync_gate.py --fatal` |

**豁免 / Waiver**：确无文档影响的改动，在 commit message 或 PR 描述中写明 `[docs-skip] <理由>`，
理由去空白后须 ≥ 10 字，由审阅者核对该理由后放行；只写标记不给理由不放行。
A change with no documentation impact declares `[docs-skip] <reason>` in the commit message or
pull-request description; the reason must be at least 10 non-space characters and the reviewer
validates it.

---

## 七、现状差距与已知限制 / Current gaps and known limitations

三轮收敛后的台账（已完成的划掉并写明落点；未完成的写明由谁做或本阶段不做）。
Ledger after three rounds: closed items are struck through with their landing point; open items
name the owner round or are explicitly out of scope.

| 项 / Item | 现状 / Current state | 轮次 / Round |
| --- | --- | --- |
| ~~`build.yml` 的 `version_name` 校验正则只接受 `X.Y` 或 `X.Y.Z`，不接受 `-beta.N` 后缀~~ ✅ **已落地（第二轮）** | 校验改为由 `tool/version_format_audit.py --version "$VN" --fatal` 权威判定（保留放宽到 `-(alpha\|beta\|rc)\.[1-9][0-9]*` 的 grep 兜底），并新增「通道 ↔ 后缀」一致性校验；Release 的 Pre-release 标记改由**版本名后缀**判定（`-beta.N`/`-rc.N` → 必勾，正式版必不勾） | 第二轮 ✅ |
| ~~`tool/version_sync.py` 的 `pubspec` 正则只接受 `X.Y.Z(+B)`，不接受预发布后缀~~ ✅ **已落地（第二轮）** | 正则已接受 `-(alpha\|beta\|rc).N`，与 `kOgLAppVersion` 按**完整版本串**比对（预发布期即 `29.0.0-beta.1`） | 第二轮 ✅ |
| ~~`release-verify.yml` 剥离 `-(beta\|alpha\|rc)$`，不剥离带序号的 `-beta.N`~~ ✅ **已落地（第二轮）** | Android 的 `expect_version` 与 Linux/Windows 的 `asset_ver` 改为候选集：`{tag 去 v 的完整串}` + `{剥掉旧式裸通道后缀的串}`；带序号的预发布按完整串比对，正式版候选唯一、行为不变 | 第二轮 ✅ |
| ~~`tool/version_format_audit.py` 尚未登记进 `tool/gate_manifest.json`~~ ✅ **已落地（第二轮）** | 已登记为 `content.version_format`（fatal）：`ci.yml` audits shard 3 执行、`gate_of_gates.py` 的 `GATES` 与 `NEGATIVES` 均有反例（注入 `29.0.0-beta.0`） | 第二轮 ✅ |
| ~~预发布 `versionCode` 高于其目标正式版（`base + N` 对 `base`），从 beta 覆盖安装同号正式版被系统拒绝~~ ✅ **已落地（第三轮）** | 改为 §3.1 的预留号段：正式版 `= base`，预发布 `= base − 100 + 序号`（`29.0.0-beta.1 = 289901 < … < 29.0.0 = 290000`，覆盖安装是升级）；`build.yml` 的 `version_number` 校验改由 `--version "$VN" --number "$VNUM" --fatal` 判定（不再要求 `version_number == pubspec 的 +B`）；新增 `--check-sequence` 拦非单调组合；`--selftest` 覆盖 54 例 | 第三轮 ✅ |
| ~~`release-verify.yml` 的 macOS / iOS 版本校验仍是前缀匹配（`case "$ver" in "$expect_version"*)`），正式版 tag 会放行 `-beta.N` 产物，且 iOS 段根本没有版本校验~~ ✅ **已落地（第三轮）** | macOS / iOS 均改为与 Android 同款**候选集**：`{tag 去 v 的完整串}` + `{旧式裸通道剥离串}`；精确命中候选或候选后接 `.` / `+` 尾巴（`29.0.0.1`、`29.0.0+build`）；正式版不再放行预发布产物；iOS 段改为在 `dist/` 下按 glob 取包并校验 `CFBundleShortVersionString`（无包即失败） | 第三轮 ✅ |
| ~~`content.doc_sync` 在 `gate_manifest.json` 里登记为 `warn`（本地 `gate_runner --fatal` 不计数）~~ ✅ **已落地（第三轮）** | 升为 `fatal`：`gate_runner --fatal` 本地即阻断；`gate_of_gates.py` 增加 `GATES` 条目与「只改 `lib/` 不改文档 → 必须打红」的合成 git 仓反例；`gate_coverage_audit --fatal` 的 fatal 门禁数 32 → 33 | 第三轮 ✅ |
| `release_notes/` 与 `CHANGELOG.md` 的**归档台账**（`changed/releases.json`、站点文章）落后多个版本 | 与本制度无关的历史欠账（audit15 批5 #24）；`docs_audit.py` 只校验「releases.json 里的 tag 都有 `release_notes` 文件」，不校验台账是否落后 pubspec | 本阶段不做（另立任务） |
| `archive/audits/audit15/*` 等审计报告里的旧口径（`base + 序号`）未回改 | 审计报告是历史快照，按「不追溯」保留；活文档（本文件、`RELEASE_RUNBOOK.md`、`GATES_REFERENCE.md`、`CI_NAMING.md`）已同步 | 本阶段不做（历史快照） |

**历史分界 / Boundary**：本制度自 v29.0.0 起生效。生效前的 tag（如 `v5.0.0-beta`、`v9.5.0`）
与构建号按当时口径保留，不追溯改写；`version_format_audit.py --git-tags` 将其列为遗留告警而非失败。
This policy takes effect at v29.0.0; earlier tags and build numbers are preserved as recorded and
reported as legacy warnings by `version_format_audit.py --git-tags`.

---

## 八、工具 / Tooling

| 工具 / Tool | 作用 / Purpose |
| --- | --- |
| `tool/version_format_audit.py` | 校验版本号、预发布命名、构建号公式、`versionCode`（`--number` / `--check-sequence`）、tag 与发布说明文件名 / validates version strings, pre-release naming, the build-number formula, `versionCode`, tags and note file names |
| `tool/version_sync.py` | `pubspec.yaml` 与 `lib/main.dart` 版本一致 / keeps pubspec and in-app version equal |
| `tool/docs_audit.py` | 文档版本戳、死链、发布说明存在性 / doc stamps, dead links, note existence |
| `tool/doc_sync_gate.py` | 文档同步门禁（§六，`fatal`）/ documentation sync gate (fatal) |

```bash
python3 tool/version_format_audit.py --fatal
python3 tool/version_format_audit.py --version 29.0.0-beta.1 --fatal
python3 tool/version_format_audit.py --version 29.0.0-beta.1 --number 289901 --fatal
python3 tool/version_format_audit.py --check-sequence 29.0.0-beta.1,29.0.0-beta.2,29.0.0
python3 tool/version_format_audit.py --tag v29.0.0-beta.1 --fatal
python3 tool/version_format_audit.py --selftest
```
