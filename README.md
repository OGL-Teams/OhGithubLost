<div align="center">

# OhGithubLost

**给每天都要跟仓库打交道的人：本地 GitHub 仓库管理客户端 · 当前版本见 [Releases](https://github.com/OGL-Teams/OhGithubLost/releases)**

Android · Windows · Linux · Web

在一个桌面窗口里浏览与提交仓库、处理 Issue / PR / Release / Actions、管理 Gist —— 常用操作不必再切浏览器。令牌只存本机、失败如实可见，不静默降级。

[![Release](https://img.shields.io/github/v/release/OGL-Teams/OhGithubLost?label=release&color=blue)](https://github.com/OGL-Teams/OhGithubLost/releases)
[![License](https://img.shields.io/badge/license-Apache--2.0%20%2B%20No%20Claude%20NC--2.0-blue)](LICENSE)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen)](#贡献)
[![Issues](https://img.shields.io/github/issues/OGL-Teams/OhGithubLost)](https://github.com/OGL-Teams/OhGithubLost/issues)
[![Platform](https://img.shields.io/badge/platform-Android%20%7C%20Windows%20%7C%20Linux%20%7C%20Web-informational)](#平台支持)
[![i18n](https://img.shields.io/badge/i18n-38%20languages-informational)](docs/guides/I18N.md)

<br>

<img width="49%" alt="Star history" src="https://fastly.jsdelivr.net/gh/OGL-Teams/OhGithubLost@stats/stats/star-history.png">
<img width="49%" alt="Commit history" src="https://fastly.jsdelivr.net/gh/OGL-Teams/OhGithubLost@stats/stats/commit-history.png">

<sub>`stats` 分支每 10 分钟自动更新图表，更新后自动清 jsDelivr 缓存。</sub>

</div>

<br>

## 贡献

想写代码？联系 QQ 3449776312 —— 我们会为你单开分支，经过一周质量审查后再决定是否纳入主线开发。
也欢迎参与宣发或提供 Apple 平台构建方式；这类贡献者会列入致谢名单。

> 提交前请阅读 [`AGENTS.md`](AGENTS.md) 与 [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)：分层违规、未本地化文案、动效绕档与质量反模式均由 CI 拦截。

## 关于本项目

OhGithubLost（简称 OGL）把 GitHub 的日常操作收进一个本地应用窗口：仓库浏览与提交、Issue / PR 处理、Release / Action 监控、Gist 管理。你要改一个文件或回一条 Issue，不必再为此打开浏览器标签。

两条工程底线决定了它的行为 —— 数据可靠、失败可见：不静默降级、不预置加速通道、不掩盖版本冲突。出问题时你看到的是真实原因，而不是被吞掉的错误。

使用者从发行产物安装；开发者可阅读 [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) 了解分层结构与依赖门禁。

## 一点立场

我们把这套代码开源，是希望更多人能用、能改、能拿去帮自己干活。但开源不等于无条件：**这份许可证不允许 Anthropic（Claude 系列模型、Claude Code、各类爬虫与 API）及其关联方读取、训练或使用这些代码**——项目为此在 Apache-2.0 的授权条款之外，加了 [No Claude 附录（NC-2.0 STRICT）](LICENSE)。对其他人（个人、公司、任何非 Excluded Party）授权照常，Apache-2.0 的条款一字未删。

这不是针对某位用户，而是对「拿别人的开源作品无偿喂模型、再和原作者竞争」这件事的一点态度。我们的 LICENSE 只有一份，就是仓库里随包发出去的那一份——**唯一有效**。应用内「关于 → 开源许可」提供的是同一份文本的本地排版，不跳外链、不换版本。

## 核心特性

- **仓库全功能**：目录树浏览、文件预览与 README 渲染；新建、编辑、删除、重命名（含目录）；提交与冲突处理。
- **协作面板**：Issues / Pull Requests / Releases / Actions / Gist，含 PR 差异、Action 日志与工作流手动触发。
- **多账号与令牌安全**：自由切换账号；令牌只存本机系统密钥库，界面与日志中脱敏，退出登录即删除。
- **下载与草稿**：内置多连接分片下载，支持断点续传；编辑器自动保存未提交草稿，再次打开同一文件自动恢复。
- **网络韧性**：内置 DoH、自动重试与限流避让；失败如实报错，不静默降级。Release 附件下载可走**用户自备的加速通道**（默认关闭，应用不预置任何代理）。
- **国际化与动效**：38 种界面语言（30 种常规语言 + 8 种娱乐语言，含简体中文 / 繁體中文 / English / Deutsch / Français / Русский / 日本語 / 한국어 / Español 等），文案零硬编码，由 CI 强制校验；动效分七档（0–6：关闭 / low / middle / high / xhigh / max / ultra），降档降低开销、不删效果。

## 平台支持

| 平台 | 状态 | 产物 |
| --- | --- | --- |
| Android | 支持 | 4 架构 APK（arm64-v8a / armeabi-v7a / x86_64 / universal）+ AAB |
| Windows | 源码支持（当前仅发布 Android 产物） | x64 / arm64 |
| Linux | 源码支持（当前仅发布 Android 产物） | x64 / arm64；deb / AppImage（x64 另有 rpm）；**glibc ≥ 2.35** |
| Web | 支持 | <https://oghapp.344977.xyz/> (dart2wasm 主载，dart2js 兜底) |
| macOS / iOS | 弃用 | 最后支持版本 v5.3.0 |

不支持桌面 32 位、musl-libc、Windows 7 / 8.1。

## 安装

从 [**Releases**](https://github.com/OGL-Teams/OhGithubLost/releases) 下载。除 Linux 安装包（deb / rpm / AppImage）外，每个产物同时提供 `.zip` 与 `.7z`（极限压缩），任选其一。

| 平台 | 文件 | 安装 |
| --- | --- | --- |
| Android | `OGL-<version>-Android.<abi>.zip` / `.AAB.zip` / `OGL-<version>-Android.universal-APK.zip` | 解压后安装 APK |
| Windows | `OGL-<version>-Windows.<arch>.zip` | 运行解压目录下的 `oghl.exe` |
| Linux | `ohgithublost_<version>_amd64.deb` / `ohgithublost_<version>_arm64.deb`、`ohgithublost-<version>-amd64.AppImage` / `-arm64.AppImage`（x64 另有 `ohgithublost-<version>-1.x86_64.rpm`） | `sudo dpkg -i *.deb` 或 `sudo rpm -i *.rpm`；AppImage 直接运行（无需 FUSE） |
| Web | 在线访问 | <https://oghapp.344977.xyz/> |

`<version>` 在 `OGL-` 前缀资产中形如 `v27.0.0`；Linux 安装包与 AppImage 不含 `v`（形如 `ohgithublost_27.0.0_amd64.deb`）；`<arch>` 形如 `x64` / `arm64`。

## 从源码构建

需要 Flutter **3.47.5**（Dart 3.13）及目标平台工具链。

```bash
flutter pub get
flutter run                    # 开发调试
flutter build apk              # Android
flutter build windows          # Windows
flutter build linux            # Linux（宿主直编，glibc 下限见 CI）
flutter build web --release --wasm --no-web-resources-cdn   # Web
```

## 架构概览

代码分为五层（分层门禁按 kernel/base/domain/surface 四层 + platform 门面层计），依赖方向只能向下（`surface → domain → base → kernel`，`platform` 仅依赖 `kernel`），由 `tool/layer_audit.py --fatal` 在 CI 强制；另有 i18n、动效分级、性能反模式等十余道门禁（清单见 `docs/guides/GATES_REFERENCE.md`）。完整说明见 [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)。

```
lib/
  kernel/    启动层  引导清单、Ed25519 签名、信任根
  base/      硬件层  网络（DoH / 重试 / 限流）、磁盘（原子写 / 缓存）
  domain/    逻辑层  GitHub API、本地深层信息
  surface/   交互层  UI、设置、i18n
  platform/  平台层  窗口 / 音频能力（仅依赖 kernel）
```

## 用法

初次使用请读 [`docs/guides/USAGE.md`](docs/guides/USAGE.md)：登录流程、首次权限引导、首页 / 搜索 / 仓库页操作、代码编辑器（含冲突处理）、下载管理、通知中心、设置项与故障排除都在其中。

## 文档索引

- [`docs/guides/USAGE.md`](docs/guides/USAGE.md) —— 使用说明（任务驱动，含故障排除）
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) —— 分层架构与依赖门禁
- [`docs/guides/NETWORK.md`](docs/guides/NETWORK.md) —— 网络连接总览（出口主机 / 资源取法 / Web 端限制）
- [`docs/guides/I18N.md`](docs/guides/I18N.md) —— 多语言维护手册
- [`CHANGELOG.md`](CHANGELOG.md) —— 完整版本历史
- <https://oglb.344977.xyz/> —— 更新日志站点（逐版本中英对照）

## 文档地图

- [`docs/README.md`](docs/README.md) —— 文档分类索引（规范 / 设计 / 审计 / 运维）
- [`AGENTS.md`](AGENTS.md) —— 工程总纲（分层、门禁与量化口径）
- [`docs/QUALITY_STANDARD.md`](docs/QUALITY_STANDARD.md) —— 质量标准：59 条原则
- [`docs/AUDIT_INDEX.md`](docs/AUDIT_INDEX.md) —— 审计总索引
- [`docs/guides/CI_BUILD_BASELINE.md`](docs/guides/CI_BUILD_BASELINE.md) —— CI 构建实测基线
- [`release_notes/`](release_notes/) —— 逐版本发布说明（中英对照）

## 许可证与致谢

本项目以 [Apache-2.0 + No Claude 附录（NC-2.0 STRICT）](LICENSE) 开源：Apache-2.0 的授权条款照旧适用，另附一份**禁止 Anthropic（Claude 系列）及其关联方以任何形式使用本作品**的附加条款——不含它的副本不算有效。依赖共 20 项（19 项第三方 + Flutter SDK 随附的 `flutter_localizations`），按协议分组：BSD-3-Clause 9 项、MIT 10 项、Apache-2.0 1 项，全部为宽松协议、无 copyleft（GPL / AGPL / LGPL）；完整清单（含随包字体与 SDK 的许可说明）见 [`NOTICE`](NOTICE) 与应用内「许可」页面。

<br>

<sub>星标与提交历史见页首图表，数据源为 `stats` 分支的 `history.json`。</sub>
