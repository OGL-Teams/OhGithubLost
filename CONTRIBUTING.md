# 贡献指南 / Contributing

> **状态 / Status**：社区契约 / Community contract
> **适用 / Scope**：`OGL-Teams/OhGithubLost` 的全部外部贡献与维护者合并操作 / all external contributions and maintainer merges
> **体例从属 / Subordinate to**：[`docs/DOCUMENT_STYLE.md`](docs/DOCUMENT_STYLE.md)、[`docs/VERSIONING.md`](docs/VERSIONING.md)

> **更新时间 / Last Updated**：2027-01-02 03:25:00　**对应版本 / Version**：v29.0.0

## 一、基本规则 / Ground rules

**代码不得直接推送到 `main`，一律走 Pull Request。**
Direct pushes to `main` are not allowed; every code change goes through a pull request.

| 事项 / Item | 规则 / Rule |
| --- | --- |
| 合并入口 / Merge entry | 仅 Pull Request / pull requests only |
| `main` 保护 / `main` protection | 需 PR、需 CI 通过、需至少 1 位维护者 approve、禁止直推与强推 / PR required, CI required, at least one maintainer approval, no direct pushes or force pushes |
| 合并方式 / Merge method | Squash merge（一个 PR 对应一条提交）/ squash merge, one commit per pull request |
| 发布来源 / Release source | `main` 为发布分支；预发布与正式版由 `build.yml` 的 `workflow_dispatch` 通道触发 / `main` is the release branch; releases are dispatched through `build.yml` |

## 二、分支命名 / Branch naming

在 fork 中新建分支，从 `main` 拉出；分支名格式为 `<类型>/<短描述>`（小写 kebab-case）。
Create a branch in the fork from `main`; branch names use `<type>/<short-description>` in lowercase
kebab-case.

| 前缀 / Prefix | 适用 / Use | 例 / Example |
| --- | --- | --- |
| `feat/` | 新功能、新页面 / new feature or page | `feat/download-undo-bar` |
| `fix/` | 缺陷修复 / defect fix | `fix/editor-find-overflow` |
| `docs/` | 只改文档 / documentation only | `docs/versioning-policy` |
| `chore/` | 依赖、CI、脚本、仓库整理 / deps, CI, scripts, housekeeping | `chore/bump-flutter-sdk` |
| `refactor/` | 不改外部行为的重构 / behaviour-preserving refactor | `refactor/disk-storage-group` |
| `test/` | 只改测试 / tests only | `test/boot-define-injection` |
| `perf/` | 性能改动 / performance work | `perf/discover-prefetch` |

**一个 PR 只做一件事。** 一个功能、一个修复或一次整理；混合改动将被要求拆分。
**One pull request, one change.** Mixed changes are asked to be split.

## 三、提交信息 / Commit messages

采用 Conventional Commits。类型取下列之一，`scope` 可省，动作可用 `!` 标记不兼容变更。
Conventional Commits are used; one of the types below, an optional scope, and `!` for a breaking
change.

```
<type>(<scope>): <summary>
```

| 类型 / Type | 适用 / Use | 例 / Example |
| --- | --- | --- |
| `feat` | 新功能 / new feature | `feat(repo): release card shows version only` |
| `fix` | 缺陷修复 / bug fix | `fix(download): keep row identity stable on retry` |
| `docs` | 只改文档 / documentation | `docs(versioning): add beta naming rules` |
| `chore` | 依赖、CI、脚本、清理 / deps, CI, scripts, cleanup | `chore(ci): cache pub dependencies` |
| `refactor` | 重构 / refactor | `refactor(surface): split controller from view` |
| `test` | 测试 / tests | `test(boot): cover injected manifest` |
| `perf` | 性能 / performance | `perf(discover): chunked waterfall loading` |
| `release` | 升版与发布三件套 / version bump and release set | `release: v29.0.0` |

## 四、Pull Request 要求 / Pull request requirements

PR 描述必须写全以下四项，模板见 [`.github/PULL_REQUEST_TEMPLATE.md`](.github/PULL_REQUEST_TEMPLATE.md)。
The description shall cover the four items below; the template is
[`.github/PULL_REQUEST_TEMPLATE.md`](.github/PULL_REQUEST_TEMPLATE.md).

1. **改动目的**：解决什么问题、依据哪条 Issue / **Purpose**: the problem solved and the linked issue.
2. **影响页面**：列出受影响的页面或模块；无界面影响写「无」 / **Affected pages**: affected pages or modules, or "none".
3. **是否更新文档**：说明改了哪些文档；确无文档影响时写 `[docs-skip] <理由>` / **Documentation**: which documents changed, or `[docs-skip] <reason>`.
4. **截图**：界面改动须附改动前后截图（移动端须含竖屏与横屏）；无界面改动写「无 UI 变更」 / **Screenshots**: before and after for UI changes, portrait and landscape; otherwise "no UI change".

同一 PR 内不得混入无关格式化或无关重排；不得新增未翻译的 i18n 键
（新增文案须同时补齐语种资源，流程见 [`docs/guides/I18N.md`](docs/guides/I18N.md)）。
Unrelated reformatting shall not be mixed in; no untranslated i18n keys may be added (see
[`docs/guides/I18N.md`](docs/guides/I18N.md)).

## 五、必须通过的 CI / Required checks

合并前以下检查必须全绿 / all of the following must pass before merge:

| 检查 / Check | 内容 / Contents | 工作流 / Workflow |
| --- | --- | --- |
| `ci` | `analyze`（静态分析）、`quality`（formatter、导入排序、内容门禁、`flutter analyze`、`flutter test`）、`audits`（分层、契约、i18n、版本、文档等只读门禁） / static analysis, quality gate, read-only audits | `ci.yml` |
| `arm64-ci` | arm64 运行测试 / arm64 test run | `arm64-ci.yml` |
| `build`（冒烟） | 手动 `workflow_dispatch` 的构建冒烟，用于发布前验证 / manual dispatch smoke build before a release | `build.yml` |

门禁全表与单项命令见 [`docs/guides/GATES_REFERENCE.md`](docs/guides/GATES_REFERENCE.md)。
The full gate list and per-gate commands are in
[`docs/guides/GATES_REFERENCE.md`](docs/guides/GATES_REFERENCE.md).

本地预跑 / Run locally before opening a pull request:

```bash
python3 tool/gate_runner.py --fatal
python3 tool/version_sync.py
python3 tool/version_format_audit.py --fatal
python3 changed/check_content.py --check
flutter analyze --fatal-infos --fatal-warnings
flutter test
```

## 六、审阅与合并 / Review and merge

1. 至少 1 位维护者 approve；作者不得自行批准自己的 PR。
   At least one maintainer approval; authors do not approve their own pull requests.
2. 全部必需检查通过，且无未解决的评审意见。
   All required checks pass and no review thread remains unresolved.
3. 由具备写权限的维护者执行 squash merge；合并后删除源分支。
   A maintainer with write access performs the squash merge and deletes the branch afterwards.
4. 评审关注点：分层归属（[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)）、
   UI 分级（[`docs/UI_GRADING.md`](docs/UI_GRADING.md)）、
   文档与代码一致性（[`docs/DOCUMENT_STYLE.md`](docs/DOCUMENT_STYLE.md)）。
   Review focus: layering, UI grading, and document-code consistency.

## 七、文档同步门禁 / Documentation sync gate

改动涉及代码、CI、界面文案或版本时，须同步更新对应文档；「不更文档不准发 release」由
`tool/doc_sync_gate.py` 把关（规则见 [`docs/VERSIONING.md`](docs/VERSIONING.md) §六）。
Changes touching code, CI, UI wording or versions require the matching documents to be updated;
the documentation-sync gate `tool/doc_sync_gate.py` enforces this (rules in
[`docs/VERSIONING.md`](docs/VERSIONING.md) §六).

**豁免**：确无文档影响时，在 PR 描述中写明 `[docs-skip] <理由>`，由审阅者核对后放行。
**Waiver**: when there is no documentation impact, declare `[docs-skip] <reason>` in the pull-request
description; the reviewer validates the reason.

## 八、版本与发布 / Versions and releases

版本号语义、预发布命名（`X.Y.Z-beta.N`）、构建号与 tag 规则见
[`docs/VERSIONING.md`](docs/VERSIONING.md)；发布操作步骤见
[`docs/guides/RELEASE_RUNBOOK.md`](docs/guides/RELEASE_RUNBOOK.md)。
预发布（beta / rc / alpha）与正式版都由 `workflow_dispatch` 的 `channel` 通道触发，
贡献者不直接创建 tag 或 Release。
Version semantics, pre-release naming, build numbers and tag rules are defined in
[`docs/VERSIONING.md`](docs/VERSIONING.md); operational steps are in
[`docs/guides/RELEASE_RUNBOOK.md`](docs/guides/RELEASE_RUNBOOK.md). Both stable and pre-release
publications are dispatched through the `channel` input of `workflow_dispatch`; contributors do not
create tags or releases directly.

## 九、行为准则、安全与反馈 / Conduct, security and feedback

| 事项 / Item | 去处 / Where |
| --- | --- |
| 行为准则 / Code of conduct | [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md) |
| 安全漏洞 / Security vulnerability | [`SECURITY.md`](SECURITY.md)（经 GitHub Security Advisory 私下报告，勿开公开 Issue / report privately via GitHub Security Advisory, never a public issue） |
| 缺陷报告 / Bug report | [`.github/ISSUE_TEMPLATE/bug_report.yml`](.github/ISSUE_TEMPLATE/bug_report.yml) |
| 功能建议 / Feature request | [`.github/ISSUE_TEMPLATE/feature_request.yml`](.github/ISSUE_TEMPLATE/feature_request.yml) |
| 使用问题 / Usage questions | 先查阅 [`docs/guides/USAGE.md`](docs/guides/USAGE.md)，仍无法解决再开 Issue / check the usage guide first, then open an issue |

## 十、许可 / License

提交贡献即表示同意以 [`LICENSE`](LICENSE)（Apache-2.0 与随附附录）授权该贡献。
By submitting a contribution, the contributor agrees to license it under the terms of
[`LICENSE`](LICENSE).
