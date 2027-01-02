<div align="center">

[English](README-en.md) | **中文**

```
 ██████╗  ██████╗ ██╗
██╔═══██╗██╔════╝ ██║
██║   ██║██║  ███╗██║
██║   ██║██║   ██║██║
╚██████╔╝╚██████╔╝███████╗
 ╚═════╝  ╚═════╝ ╚══════╝
```

# OhGithubLost · OGL

**本地 GitHub 仓库管理客户端 / A local GitHub repository manager**

给每天都要跟仓库打交道的人：在一个应用窗口里浏览与提交仓库、处理 Issue / PR / Release / Actions、管理 Gist。
For anyone who lives inside repositories all day: browse and commit repositories, handle Issues / PRs / Releases / Actions and manage Gists in one window.

Android · Windows · Linux · Web —— 当前版本见 [Releases](https://github.com/OGL-Teams/OhGithubLost/releases)

[![ci](https://github.com/OGL-Teams/OhGithubLost/actions/workflows/ci.yml/badge.svg)](https://github.com/OGL-Teams/OhGithubLost/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/OGL-Teams/OhGithubLost?label=release&color=blue)](https://github.com/OGL-Teams/OhGithubLost/releases)
[![License](https://img.shields.io/badge/license-Apache--2.0%20%2B%20No%20Claude%20NC--2.0-blue)](LICENSE)
[![i18n](https://img.shields.io/badge/i18n-38%20languages-informational)](docs/guides/I18N.md)
[![Platform](https://img.shields.io/badge/platform-Android%20%7C%20Windows%20%7C%20Linux%20%7C%20Web-informational)](#平台支持--platform-support)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen)](#社区--community)

令牌只存本机系统密钥库；失败如实可见，不静默降级。
Tokens stay in the on-device keystore; failures are reported as they are, never silently swallowed.

</div>

<details>
<summary><b>目录 / Contents</b></summary>

- [这是什么 / What OGL is](#这是什么--what-ogl-is)
- [为什么是 OGL / Why OGL](#为什么是-ogl--why-ogl)
- [功能一览 / Features](#功能一览--features)
- [平台支持 / Platform support](#平台支持--platform-support)
- [快速开始 / Quick start](#快速开始--quick-start)
- [界面预览 / What it looks like](#界面预览--what-it-looks-like)
- [架构与质量 / Architecture and quality](#架构与质量--architecture-and-quality)
- [文档地图 / Documentation map](#文档地图--documentation-map)
- [社区 / Community](#社区--community)
- [许可证 / License](#许可证--license)
- [常见问题 / FAQ](#常见问题--faq)
- [状态与路线 / Status and roadmap](#状态与路线--status-and-roadmap)

</details>

---

## 这是什么 / What OGL is

OhGithubLost（简称 OGL）把 GitHub 的日常操作收进一个本地应用窗口：仓库浏览与提交、Issue / PR 处理、Release / Action 监控、Gist 管理。改一个文件或回一条 Issue，不必再为此开一个浏览器标签页。

OhGithubLost (OGL) puts everyday GitHub work in one local app window: repository browsing and commits, Issue / PR handling, Release / Action monitoring, Gist management.

- **仓库即工作台**：目录树、文件预览、README 渲染、提交与冲突处理都在仓库页内完成，编辑、提交、查看差异不需要来回切页。
- **常用协作不离开应用**：Issues、Pull Requests、Releases、Actions（含日志与手动触发）、Gist 各有面板。
- **令牌只存本机**：登录凭证存进系统密钥库，界面与日志中脱敏，退出登录即删除。
- **失败如实可见**：不静默降级、不预置加速通道、不掩盖版本冲突；出问题时看到的是真实原因，而不是被吞掉的错误。
- **可读、可改、可验证**：以 Apache-2.0 开源，附禁止特定主体使用的附加条款；38 种界面语言的文案零硬编码，全部由 CI 校验。

## 为什么是 OGL / Why OGL

不比较功能清单的长短，只把设计取向写清楚，便于你判断它是否合手。

| 取向 / Stance | OGL 的做法 / What OGL does | 你会得到 / What you get |
| --- | --- | --- |
| 本地优先 / Local first | 界面、草稿、缓存都在本机；没有项目自建的服务端 | 不需要额外注册任何服务，草稿与已缓存内容留在本机 |
| 诚实反馈 / Honest failure | 失败路径一律上报真实原因；版本冲突、写入被拒、校验失败都明确提示 | 不用猜是网络问题还是操作被拒 |
| 不预置通道 / No bundled proxy | 不预置任何代理地址；要用加速通道需自己提供地址并逐类开启 | 流量去向由你决定 |
| 质量可验证 / Verifiable quality | 分层依赖、本地化、动效分级、性能反模式等由 CI 门禁裁决，改动越界即红 | 判断「这版能不能用」有公开依据 |
| 开源但有限制 / Open, with a limit | Apache-2.0 授权，附加一份禁止 Anthropic 及其关联方使用本作品的条款 | 见 [许可证](#许可证--license) |

**它不做什么**（免得误会）：不替代 `git` 命令行（不克隆本地仓库、不执行 git 命令，改动经 GitHub API 提交）、不运行你的代码、不托管仓库、不提供团队协作后端。

## 功能一览 / Features

| 模块 / Module | 能做 / What you can do |
| --- | --- |
| 仓库浏览 / Repository | 目录树、文件预览、README 渲染、分支切换；仓库页内分「代码、提交、Issues、PR、Releases、Actions、设置」标签；另有洞察、标签、Star 用户面板 |
| 文件与代码编辑 / Editing | 新建、编辑、删除、重命名（含目录）；提交；冲突时给出保留远端或覆盖的确认；语法高亮与代码编辑器 |
| 协作面板 / Collaboration | Issues（评论、标签、元数据、开关状态）、Pull Requests（差异查看）、Releases（新建、附件）、Actions（运行日志、手动触发 workflow）、Gist |
| 发现与搜索 / Discover & search | 搜索页（仓库与代码）；发现页（动态、推荐、Issues 三个左右滑动的子标签） |
| 通知 / Notifications | 官方通知流 + 本地通知 |
| 下载管理 / Downloads | 多连接分片下载、断点续传、任务列表；下载失败如实报错 |
| 草稿 / Drafts | 编辑器自动保存未提交草稿，再次打开同一文件时自动恢复 |
| 多账号与令牌 / Accounts & tokens | OAuth 授权登录或个人访问令牌；多账号自由切换；令牌存系统密钥库、界面与日志脱敏、退出登录即删 |
| 网络 / Network | 自定义 DNS 与 DoH、自动重试、限流避让；加速通道默认关闭、由用户逐类开启 |
| 启动与信任 / Boot & trust | 启动时校验 Ed25519 签名的引导清单与模块完整性，异常时进入安全模式并在「关于 → 启动诊断」给出原因 |
| 设置与外观 / Settings | 主题（含 Android 12+ 动态取色）、字体、存储、网络、加速、代码与编辑器设置、日志 |
| 国际化 / i18n | 38 种界面语言（30 种常规 + 8 种娱乐语言，含简体中文 / 繁體中文 / English / Deutsch / Français / Русский / 日本語 / 한국어 / Español 等）；文案零硬编码，由 CI 校验 |
| 动效 / Motion | 七档动效等级（0–6：关闭 / low / middle / high / xhigh / max / ultra），降档降低开销、不删效果 |
| 扩展 / Mod（实验） | 把 Mod 包目录放到应用根的 `mods/` 下，启动空闲期自动扫描安装；第三方 Mod 在启动时给出信任告警，权限受沙箱约束 |

## 平台支持 / Platform support

| 平台 / Platform | 状态 / Status | 产物 / Artifacts |
| --- | --- | --- |
| Android | 支持 / Supported | 4 架构 APK（arm64-v8a / armeabi-v7a / x86_64 / universal）+ AAB |
| Windows | 源码支持（当前仅发布 Android 产物） / Source-supported | x64 / arm64 |
| Linux | 源码支持（当前仅发布 Android 产物） / Source-supported | 源码：x64 / arm64，**glibc ≥ 2.35**；当前不发布 Linux 安装包 |
| Web | 支持 / Supported | <https://oghapp.344977.xyz/>（dart2wasm 主载，dart2js 兜底） |
| macOS / iOS | 弃用 / Discontinued | 最后支持版本 v5.3.0 |

不支持桌面 32 位、musl-libc、Windows 7 / 8.1。

## 快速开始 / Quick start

### 从 Releases 安装 / Install from Releases

到 [**Releases**](https://github.com/OGL-Teams/OhGithubLost/releases) 页下载对应产物。当前发布产物只有 Android；每个产物同时提供 `.zip` 与 `.7z`（极限压缩），任选其一。

| 平台 / Platform | 文件 / File | 安装 / Install |
| --- | --- | --- |
| Android | `OGL-<version>-Android.<abi>.zip` / `.AAB.zip` / `OGL-<version>-Android.universal-APK.zip` | 解压后安装 APK |
| Windows | `OGL-<version>-Windows.<arch>.zip` | 运行解压目录下的 `oghl.exe` |
| Linux | 当前不发布安装包（deb / rpm / AppImage 均不再生成） | 源码支持，见「从源码构建」 |
| Web | 在线访问 | <https://oghapp.344977.xyz/> |

`<version>` 在 `OGL-` 前缀资产中形如 `v27.0.0`；`<arch>` 形如 `x64` / `arm64`。

### 从源码构建 / Build from source

本仓库只提交 Dart 源码与资源，不提交平台工程脚手架（`android/`、`windows/`、`linux/`、`web/` 等由 `flutter create` 生成，只补齐缺失项、不覆盖已有文件）。需要 Flutter **3.47.5**（Dart 3.13）及目标平台工具链。

```bash
flutter pub get

# 生成目标平台脚手架（按需保留平台名）
flutter create --platforms=android,linux,windows --org com.yingo --project-name ohgithublost .

flutter run                                                     # 开发调试
flutter build apk                                               # Android
flutter build windows                                           # Windows
flutter build linux                                             # Linux（宿主直编，glibc 下限见 CI）
flutter build web --release --wasm --no-web-resources-cdn       # Web
```

CI 的构建流水线（`.github/workflows/build.yml`）用的就是这套步骤。

## 界面预览 / What it looks like

仓库不提交截图文件。界面由 CI 在每次运行中真实渲染后，作为 Actions 产物上传，可自行下载查看：

| 产物 / Artifact | 内容 / Contents |
| --- | --- |
| `ui-shots` | 主壳在多套主题 × 多种屏幕形态下的渲染快照 PNG（保留 14 天） |
| `ui-flow` | `test/flows` 的页面流程截图与 UI 细节报告（可点目标尺寸、语义标签等） |

入口：Actions → `ci` → 任一次运行 → Artifacts。

## 架构与质量 / Architecture and quality

代码按五层组织（依赖门禁按 kernel / base / domain / surface 四层 + `platform` 门面层计），依赖方向只能向下：`surface → domain → base → kernel`，`platform` 仅依赖 `kernel`。由 `tool/layer_audit.py --fatal` 在 CI 强制。

```
lib/
  kernel/    启动层  引导清单、Ed25519 签名、信任根、模块总线
  base/      硬件层  网络（DoH / 重试 / 限流）、磁盘（原子写 / 缓存）
  domain/    逻辑层  GitHub API、本地深层信息
  surface/   交互层  UI、设置、i18n
  platform/  平台层  窗口 / 音频能力（仅依赖 kernel）
  mod/       扩展层  Mod 装载、沙箱与权限
```

质量用门禁说话，不用形容词：

| 项目 / Item | 怎么验 / How to verify |
| --- | --- |
| 门禁总数 | `python3 tool/gate_runner.py --list \| wc -l` —— 实测 35 道（分层、契约、i18n、动效分级、性能反模式、体积、文档、README 事实等），逐项说明见 [`docs/guides/GATES_REFERENCE.md`](docs/guides/GATES_REFERENCE.md) |
| 测试 | `rg -o '^\s*(test\|testWidgets)\(' test \| wc -l` —— 数百项，离线可跑 |
| 静态分析 | CI 独立 job 执行 `flutter analyze --fatal-infos --fatal-warnings`，报警即红 |
| 全量门禁 | `python3 tool/gate_runner.py` |

## 文档地图 / Documentation map

- [`docs/guides/USAGE.md`](docs/guides/USAGE.md) —— 使用说明（任务驱动，含故障排除）
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) —— 分层架构与依赖门禁
- [`docs/guides/GATES_REFERENCE.md`](docs/guides/GATES_REFERENCE.md) —— 门禁脚本参考
- [`docs/guides/NETWORK.md`](docs/guides/NETWORK.md) —— 网络连接总览（出口主机 / 资源取法 / Web 端限制）
- [`docs/guides/BOOT_TRUST_CHAIN.md`](docs/guides/BOOT_TRUST_CHAIN.md) —— 启动信任链参考
- [`docs/guides/I18N.md`](docs/guides/I18N.md) —— 多语言维护手册
- [`docs/DOCUMENT_STYLE.md`](docs/DOCUMENT_STYLE.md) —— 文档体例契约
- [`docs/README.md`](docs/README.md) —— 文档分类索引（规范 / 设计 / 审计 / 运维）
- [`AGENTS.md`](AGENTS.md) —— 工程总纲（分层、门禁与量化口径）
- [`docs/QUALITY_STANDARD.md`](docs/QUALITY_STANDARD.md) —— 质量标准
- [`docs/AUDIT_INDEX.md`](docs/AUDIT_INDEX.md) —— 审计总索引
- [`CHANGELOG.md`](CHANGELOG.md) —— 版本历史；[`release_notes/`](release_notes/) —— 逐版本发布说明（中英对照）
- <https://oglb.344977.xyz/> —— 更新日志站点（逐版本中英对照）

---

## 社区 / Community

| 想做的事 / I want to… | 去哪 / Where |
| --- | --- |
| 参与开发或文档 / Contribute | 先读 [`CONTRIBUTING.md`](CONTRIBUTING.md)（贡献流程与提交前检查）；动手前再读 [`AGENTS.md`](AGENTS.md) 与 [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) |
| 报一个 Bug / Report a bug | [Issues](https://github.com/OGL-Teams/OhGithubLost/issues)，附「设置 → 日志」中复制的日志与复现步骤 |
| 提一个想法 / Suggest a feature | [Issues](https://github.com/OGL-Teams/OhGithubLost/issues) |
| 提交改动 / Open a PR | 由 CI 门禁裁决：分层违规、未本地化文案、动效绕档与质量反模式都会让流水线变红 |
| 讨论 / Discuss | [GitHub Discussions](https://github.com/OGL-Teams/OhGithubLost/discussions)（若该仓库未开启讨论区，请改用 Issues） |
| 报告安全漏洞 / Report a vulnerability | [Security Advisory](https://github.com/OGL-Teams/OhGithubLost/security/advisories/new)；公开 Issue 里不要贴令牌、Cookie 或私有仓库内容 |
| 其它联系 / Other contact | QQ 3449776312 |

**行为准则**：参与本项目（Issue、讨论、Pull Request 或其它协作）即视为同意遵守 [Contributor Covenant 行为准则 2.1](https://www.contributor-covenant.org/version/2/1/code_of_conduct/)：善意沟通、就事论事、拒绝骚扰与人身攻击。

**致谢 / Acknowledgements**：本项目使用 Flutter 及其生态中的多项开源组件，作者与许可证逐项列在 [`NOTICE`](NOTICE) 与应用内「关于 → 许可」页面。第三方库的作者是依赖提供者，不在本项目的贡献者名单中。也感谢每一个提 Issue、报 Bug、把界面翻译得更顺的人。

## 许可证 / License

本项目以 [Apache License 2.0 + No Claude 附录（NC-2.0 STRICT）](LICENSE) 开源，SPDX 标识为 `LicenseRef-Apache-2.0NC-2.0-STRICT`：Apache-2.0 的授权条款一字未删地照旧适用，另附一份**禁止 Anthropic（Claude 系列模型、Claude Code、各类爬虫与 API）及其关联方以任何形式读取、训练或使用本作品**的附加条款——不含该附录的副本不算有效许可。

对其他人（个人、公司、任何非 Excluded Party）授权照常。仓库里的 `LICENSE` 是**唯一有效**的许可文本（Part A 为 Apache-2.0 全文，Part B 为 NC-2.0 STRICT 附录，两部分须一并分发）；应用内「关于 → 开源许可」展示的是同一份文本的本地排版，不跳外链、不换版本。

依赖均为宽松协议（BSD-3-Clause / MIT / Apache-2.0），无 copyleft（GPL / AGPL / LGPL）；完整清单（含随包字体与 SDK 的许可说明）见 [`NOTICE`](NOTICE)。「OhGithubLost」名称与 OGL 标志为 OGL-Teams 的商标，许可证不授予商标使用权。

这不是针对某位用户，而是对「拿别人的开源作品无偿喂模型、再和原作者竞争」这件事的一点态度。

## 常见问题 / FAQ

**这是 GitHub 官方客户端吗？**
不是。这是一个独立的开源项目，通过 GitHub 的公开 API 工作，与 GitHub, Inc. 没有隶属或背书关系。

**应用会把我的数据发给谁？**
没有项目自建的服务端，也没有统计或埋点。网络请求只发往 GitHub 相关主机（`api.github.com`、`raw.githubusercontent.com`、`github.com` 与 `gist.githubusercontent.com` 等）、你选择的 DoH 解析器，以及你自己添加并开启的加速通道；完整出口清单见 [`docs/guides/NETWORK.md`](docs/guides/NETWORK.md)。令牌只保存在本机系统密钥库，界面与日志中脱敏，退出登录即删除。

**为什么有 Android，也有桌面和 Web？**
同一份 Dart 代码按平台构建：Android 是当前发布产物的默认目标，桌面平台以源码支持，Web 版可在浏览器里直接用。不支持或已弃用的平台（桌面 32 位、musl-libc、Windows 7 / 8.1、macOS / iOS）在「平台支持」写明。

**下载很慢 / 连不上怎么办？**
默认直连，应用不预置任何代理。可以自带加速通道地址（默认关闭，按资源类别逐项开启），或到「设置 → 网络」配置自定义 DNS 与 DoH。失败时界面会给出真实原因与日志，不静默降级。

**发现问题怎么反馈？**
在 [Issues](https://github.com/OGL-Teams/OhGithubLost/issues) 提交，附「设置 → 日志」中复制的日志与复现步骤；安全相关问题请走 [Security Advisory](https://github.com/OGL-Teams/OhGithubLost/security/advisories/new)。

## 状态与路线 / Status and roadmap

- **当前版本**：见 [Releases](https://github.com/OGL-Teams/OhGithubLost/releases)（不在文档里写死版本号，避免数字静默过期）。
- **已发布的改动**：[`CHANGELOG.md`](CHANGELOG.md) 与 [`release_notes/`](release_notes/)，逐版本中英对照。
- **路线与重构计划**：[`docs/plans/V29_PLAN.md`](docs/plans/V29_PLAN.md) 与同目录的其它计划；这些是贡献者看的内部文档，不具备对外承诺效力。
- **质量现状**：`python3 tool/gate_runner.py` 与 `flutter analyze` 的结果即当前口径；CI 徽章在页首，失败会直接显示。

<br>

<sub>README 体例遵循 [`docs/DOCUMENT_STYLE.md`](docs/DOCUMENT_STYLE.md)，宣传口风遵循 [`docs/guides/VOICE_PROMOTIONAL.md`](docs/guides/VOICE_PROMOTIONAL.md)。</sub>
