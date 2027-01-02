# CI 命名规范 / CI Naming Conventions

> **更新时间 / Last Updated**：2027-01-02　**对应版本 / Version**：v29.0.1

参照主流开源仓库（`vuejs/core`、`vercel/next.js`、`flutter/flutter`、`denoland/deno`）的
GitHub Actions 命名风格，本仓库统一如下。新增/改动 workflow 时照此执行。

## 规则

| 对象 | 规则 | 例 |
| --- | --- | --- |
| workflow `name` | 小写 kebab-case，短 | `ci`、`build`、`web`、`stats`、`release-verify`、`i18n-translate` |
| job `id` | 小写 kebab-case（不变） | `quality`、`manifest`、`build`、`release` |
| job `name` | 小写短词组，不用中文、不用括号 | `quality gate`、`verify android`、`update charts` |
| matrix job `name` | 用 `${{ matrix.label }}`（标签沿用既有平台名；i18n 用 `${{ matrix.lang }}`） | `Android · arm64-v8a`、`translate ja` |
| step `name` | 英文祈使/名词短语，句首大写，尽量 ≤ 32 字符；括号补充说明仅在必要处使用（如 `Build … (release)`） | `Checkout`、`Set up Flutter`、`Layer audit`、`Upload artifacts` |
| artifact `name` | 小写 kebab-case；build 平台腿用 `${{ matrix.label }}`（GitHub 会把空格/`·` 规范成 `.`，发布资产形如 `OGL-v<ver>-Android.arm64-v8a.zip`） | `boot-manifest`、`ui-shots`、`ui-shots-<tag>` |

### 说明

- 详细中文说明写 **YAML 注释**（文件里本来就有大量注释），不进 `name`：
  `# ★ 缓存依赖解析结果（2026-11-10 加）：……`。
- 括号/`·`/长中文描述一律移入注释；步骤名只留一眼能认出的动作。
- 统一用词：`Checkout` / `Set up Flutter` / `Install dependencies` / `Upload artifacts` /
  `Verify ...` / `... audit` / `... self-test`。
  文档同步门禁用 `Doc sync gate`（ci.yml quality job 的阻断步）与
  `Doc sync gate (release)`（build.yml release job 的发布拦截步，括号体例沿用 `Build … (release)`）。
- 门禁脚本**不得依赖步骤名**（用 run 内容或产物判断）。历史上 `ci_config_audit`
  曾按 `整理产物` 匹配步骤，改名时一并改成按 `zip -r -9` 的 run 内容匹配。

## 现役 workflow

| 文件 | workflow name | jobs |
| --- | --- | --- |
| `ci.yml` | `ci` | `analyze` / `quality` (quality gate) / `audits` (audits ${{ matrix.shard }}) |
| `arm64-ci.yml` | `arm64-ci` | `arm64-test` (name `arm64-test (ubuntu-24.04-arm)`) |
| `build.yml` | `build` | `manifest` / `plan` / `build` (${{ matrix.label }}) / `release` |
| `release-verify.yml` | `release-verify` | `resolve` / `verify android` / `verify linux` / `verify windows` / `verify macos` / `verify ios` / `verify ui` |
| `web.yml` | `web` | `build-web` |
| `stats.yml` | `stats` | `update` |
| `i18n_translate.yml` | `i18n-translate` | `translate` (name `translate ${{ matrix.lang }}`) / `collect` (name `collect and commit`) |

`build.yml` dispatch 校验的落点（v29 新增，不改 job 结构）：`manifest` job 的
`Validate inputs`（未 checkout，兜底形态正则）与 `Validate version against pubspec`
（checkout 后，调 `python3 tool/version_format_audit.py --version "$VN" --fatal`
做权威命名校验 + pubspec 对账 + 通道/后缀一致性）；`release` job 的 `Compute tag`
输出 `tag` 与 `prerelease` 两个 output，Pre-release 标记由版本名后缀判定。

文档同步门禁的两个落点（v29 新增，均不改 job 结构）：`ci.yml` quality job 的 step
`Doc sync gate`（`tool/doc_sync_gate.py --base "$DOC_SYNC_BASE" --fatal`，失败写
`FAIL: doc_sync_gate` 进严格模式汇总）；`build.yml` release job 的 step
`Doc sync gate (release)`（`tool/doc_sync_gate.py --release-check --fatal`，紧跟 Checkout，
不通过即不创建 GitHub Release）。

`build.yml` dispatch 校验的第三轮修订：`version_number`（Android `versionCode`）不再要求等于
`pubspec.yaml` 的 `+B`，改由 `python3 tool/version_format_audit.py --version "$VN" --number "$VNUM"
--fatal` 判定（正式版 `= MAJOR*10000+MINOR*100+PATCH`；预发布 `= base − 100 + 序号`，永远小于同版
正式版，见 `docs/VERSIONING.md` §3.1）；`Validate inputs` 步只保留「正整数」兜底。

`release-verify.yml` 的 macOS / iOS 版本校验（第三轮）：由前缀匹配 `case "$ver" in
"$expect_version"*)` 改为与 Android / Linux / Windows 同款**候选集**（完整版本名 + 旧式裸通道剥离串），
精确命中候选或候选后接 `.` / `+` 尾巴；iOS 段改为在 `dist/` 下 glob 取包并校验
`CFBundleShortVersionString`（无包即失败）。

## Android 版本护栏（v29 修订）

- `--split-per-abi` 时 Flutter 会给 versionCode 加 ABI 偏移：`armeabi-v7a +1000`、`arm64-v8a +2000`、`x86_64 +4000`（universal APK 不加）。`build.yml` 的「Check Android version name」按文件名推出偏移后再比对（基准 = `inputs.version_number`）。
- AAB 的版本回读优先 `output-metadata.json`，缺失时退回 AGP 合并后的 `AndroidManifest.xml`（`merged_manifests*/release`）；两者都找不到即报错，不静默放行。
- release job 的「Release 已存在」三态检查在 `bash -e` 下必须用 `|| RC=$?` 接退出码（v29 修复：`OUT=$(gh api)` 直接触发 `-e` 静默退出）。
