# CI 命名规范 / CI Naming Conventions

> **更新时间 / Last Updated**：2026-12-20 10:00:00　**对应版本 / Version**：v27.2.0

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
