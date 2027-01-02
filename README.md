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

**GitHub 的日常活儿，在一扇自己的窗口里干完。**

翻仓库、改一个文件、回一条 Issue、看一眼 Action 有没有跑挂——这些事不必再为它开八个浏览器标签页。
OhGithubLost（简称 OGL）是给每天都要跟仓库打交道的人写的 GitHub 客户端。

Android · Windows · Linux · Web（[网页版直接打开](https://oghapp.344977.xyz/)）

[![ci](https://github.com/OGL-Teams/OhGithubLost/actions/workflows/ci.yml/badge.svg)](https://github.com/OGL-Teams/OhGithubLost/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/OGL-Teams/OhGithubLost?label=release&color=blue)](https://github.com/OGL-Teams/OhGithubLost/releases)
[![License](https://img.shields.io/badge/license-Apache--2.0%20%2B%20No%20Claude%20NC--2.0-blue)](LICENSE)
[![i18n](https://img.shields.io/badge/i18n-38%20languages-informational)](docs/guides/I18N.md)
[![Platform](https://img.shields.io/badge/platform-Android%20%7C%20Windows%20%7C%20Linux%20%7C%20Web-informational)](#平台支持--platform-support)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen)](#参与进来--contributing)

**界面之外没有服务器。** 令牌只写进这台设备的系统密钥库；失败就照实说原因，不悄悄降级。

</div>

> **现在**：v29 已发布（安装包在 [Releases](https://github.com/OGL-Teams/OhGithubLost/releases)）· 38 种界面语言 · 合并前要过全部门禁，
> 想知道现在有多少道：`python3 tool/gate_runner.py --list | wc -l`。

<details>
<summary><b>目录</b></summary>

- [它是什么](#它是什么)
- [它不做什么](#它不做什么)
- [看看它长什么样](#看看它长什么样)
- [怎么装](#怎么装)
- [功能清单](#功能清单)
- [平台支持](#平台支持)
- [代码和门禁](#代码和门禁)
- [文档在哪](#文档在哪)
- [常见问题](#常见问题)
- [参与进来](#参与进来)
- [许可证](#许可证)
- [状态与路线](#状态与路线)

</details>

---

## 它是什么

一个能装在自己设备上的 GitHub 客户端：仓库浏览与提交、Issue / PR / Release / Actions、Gist 管理，都收在同一个应用里。

它是按「本地优先」写的：界面、草稿、缓存都在你这台机器上，项目没有自建服务端，也不需要你额外注册什么。
改一行 README 不该先等浏览器转圈，这是我做它的起点。

用起来大概是这几个感觉：

- **改文件不用离开仓库页。** 目录树、文件预览、README 渲染、分支切换都在一处；编辑、提交、看差异在同一个页面内完成。
- **协作的事有专门的页面。** Issues 能回评论、改标签、开关状态；PR 能看差异；Release 能建、能挂附件；Actions 能看运行日志、能手动触发 workflow。
- **写了一半的东西不会丢。** 编辑器会自动存草稿，下次打开同一个文件接着写，不逼你一口气提交。
- **出错时会说实话。** 版本冲突、写入被拒、下载断了、校验不过——界面给的是原因和日志，不是一句「失败了，请重试」。

## 它不做什么

先说清楚，免得你下载完发现不是想的那样：

- 它不是 `git`。不克隆本地仓库、不执行 git 命令；提交是通过 GitHub API 发出去的。
- 它不运行你的代码、不托管你的仓库，也不提供团队协作后端。
- 它不是 GitHub 官方客户端，跟 GitHub, Inc. 没有任何隶属或背书关系。
- 它不负责翻墙。默认就是直连，不预置任何代理地址；要加速通道或自定义 DNS，得你自己填、自己挨个开。

说白了，它是 GitHub 网页的一个本地替身：把每天重复点的那些东西收进一个应用。至于 git
本身好用的那部分，还是留给终端吧——那玩意儿我抢不过。

## 看看它长什么样

<p align="center">
  <img src="docs/images/readme/welcome.png" width="250">
  <img src="docs/images/readme/home.png" width="250">
  <img src="docs/images/readme/repo.png" width="250">
</p>
<p align="center"><sub>首次启动 · 首页（你的仓库） · 仓库页（代码 / Issues / PR / Releases / Actions）</sub></p>

<p align="center">
  <img src="docs/images/readme/editor.png" width="250">
  <img src="docs/images/readme/account.png" width="250">
  <img src="docs/images/readme/settings.png" width="250">
</p>
<p align="center"><sub>编辑器（语法高亮 + 草稿）· 账号（多账号切换）· 设置</sub></p>

<sub>这些图不是摆拍：CI 每次跑测试都会用真实界面把测试页面渲染一遍，这里挑的是其中六张（英文界面，数据是测试夹具，所以你会看到 octocat 和 Demo issue）。换成中文界面，布局一样，字换了。</sub>

## 怎么装

| 我想… | 怎么走 |
| --- | --- |
| 装在 Android 手机上 | 去 [Releases](https://github.com/OGL-Teams/OhGithubLost/releases) 下一个 APK（`arm64-v8a` / `armeabi-v7a` / `x86_64` / `universal` 都有，压缩包解压即是） |
| 不装，先用一下 | 浏览器打开 <https://oghapp.344977.xyz/> |
| 自己编译 | 见下面的折叠块，需要 Flutter **3.47.5** |

每个产物同时给 `.zip` 和 `.7z`（极限压缩），挑一个下就行。**目前正式发布的产物只有 Android**；Windows 和 Linux 的源码是能编的，只是我不发安装包——发布流水线只养了 Android 这一条，桌面端现在只能自己编。

<details>
<summary><b>从源码构建</b></summary>

仓库只提交 Dart 源码与资源，不提交平台工程脚手架（`android/`、`windows/`、`linux/`、`web/` 由 `flutter create` 生成，只补缺失项、不覆盖已有文件）。
需要 Flutter **3.47.5**（Dart 3.13）和目标平台工具链。

```bash
flutter pub get

# 生成需要的平台脚手架（按需保留平台名）
flutter create --platforms=android,linux,windows --org com.yingo --project-name ohgithublost .

flutter run                                                     # 开发调试
flutter build apk                                               # Android
flutter build windows                                           # Windows
flutter build linux                                             # Linux（宿主直编，glibc 下限见 CI）
flutter build web --release --wasm --no-web-resources-cdn       # Web
```

CI 的 `.github/workflows/build.yml` 走的就是这套步骤。

</details>

## 功能清单

<details>
<summary><b>展开看全部（十四项，规格都在这一块里）</b></summary>

| 模块 | 能做 |
| --- | --- |
| 仓库浏览 | 目录树、文件预览、README 渲染、分支切换；仓库页内分「代码、提交、Issues、PR、Releases、Actions、设置」标签；另有洞察、标签、Star 用户面板 |
| 文件与代码编辑 | 新建、编辑、删除、重命名（含目录）；提交；冲突时给出保留远端或覆盖的确认；语法高亮与代码编辑器 |
| 协作面板 | Issues（评论、标签、元数据、开关状态）、Pull Requests（差异查看）、Releases（新建、附件）、Actions（运行日志、手动触发 workflow）、Gist |
| 发现与搜索 | 搜索页（仓库与代码）；发现页（动态、推荐、Issues 三个左右滑动的子标签） |
| 通知 | 官方通知流 + 本地通知 |
| 下载管理 | 多连接分片下载、断点续传、任务列表；下载失败如实报错 |
| 草稿 | 编辑器自动保存未提交草稿，再次打开同一文件时自动恢复 |
| 多账号与令牌 | OAuth 授权登录或个人访问令牌；多账号自由切换；令牌存系统密钥库、界面与日志脱敏、退出登录即删 |
| 网络 | 自定义 DNS 与 DoH、自动重试、限流避让；加速通道默认关闭、由用户逐类开启 |
| 启动与信任 | 启动时校验 Ed25519 签名的引导清单与模块完整性，异常时进入安全模式，并在「关于 → 启动诊断」给出原因 |
| 设置与外观 | 主题（含 Android 12+ 动态取色）、字体、存储、网络、加速、代码与编辑器设置、日志 |
| 国际化 | 38 种界面语言（30 种常规 + 8 种娱乐语言，含简体中文 / 繁體中文 / English / Deutsch / Français / Русский / 日本語 / 한국어 / Español 等）；文案零硬编码，由 CI 校验 |
| 动效 | 七档动效等级（0–6：关闭 / low / middle / high / xhigh / max / ultra），降档降低开销、不删效果 |
| 扩展（实验） | 把 Mod 包目录放到应用根的 `mods/` 下，启动空闲期自动扫描安装；第三方 Mod 启动时给出信任告警，权限受沙箱约束 |

</details>

### 平台支持 / Platform support

| 平台 | 状态 | 产物 |
| --- | --- | --- |
| Android | 支持 | 4 架构 APK（arm64-v8a / armeabi-v7a / x86_64 / universal）+ AAB |
| Windows | 源码支持（当前仅发布 Android 产物） | x64 / arm64 |
| Linux | 源码支持（当前仅发布 Android 产物） | 源码：x64 / arm64，**glibc ≥ 2.35**；不发布安装包 |
| Web | 支持 | <https://oghapp.344977.xyz/>（dart2wasm 主载，dart2js 兜底） |
| macOS / iOS | 弃用 | 最后支持版本 v5.3.0 |

不支持桌面 32 位、musl-libc、Windows 7 / 8.1。版本号的玩法写在 [`docs/VERSIONING.md`](docs/VERSIONING.md)，
想自己打一个预发布版也照它来。

## 代码和门禁

这个项目对「质量」的态度有点轴：凡是用机器能判断的规矩，都写成了脚本门禁。改一行代码，CI 会拿一整排门禁挨个问你——分层有没有越界、文案有没有没本地化、动效是不是绕过了档位表、性能反模式有没有出现、文档和代码对不对得上。全绿才合并。

具体多少道我不写死，你自己数：

| 想看什么 | 跑什么 |
| --- | --- |
| 现在有多少道门禁 | `python3 tool/gate_runner.py --list | wc -l` |
| 每道门禁是干嘛的 | 见 [`docs/guides/GATES_REFERENCE.md`](docs/guides/GATES_REFERENCE.md) |
| 全量跑一遍 | `python3 tool/gate_runner.py` |
| 测试有多少 | `rg -o '^\s*(test|testWidgets)\(' test | wc -l`（离线可跑，不联网） |
| 静态分析 | CI 独立 job 跑 `flutter analyze --fatal-infos --fatal-warnings`，报警即红 |

<details>
<summary><b>它内部长什么样（给想改代码的人）</b></summary>

代码按五层组织，依赖只能往下走：`surface → domain → base → kernel`，`platform` 只依赖 `kernel`。越界由 `tool/layer_audit.py --fatal` 在 CI 拦下。

```
lib/
  kernel/    启动层  引导清单、Ed25519 签名、信任根、模块总线
  base/      硬件层  网络（DoH / 重试 / 限流）、磁盘（原子写 / 缓存）
  domain/    逻辑层  GitHub API、本地深层信息
  surface/   交互层  UI、设置、i18n
  platform/  平台层  窗口 / 音频能力（仅依赖 kernel）
  mod/       扩展层  Mod 装载、沙箱与权限
```

更细的边界与例外见 [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) 与 [`AGENTS.md`](AGENTS.md)。

</details>

## 文档在哪

| 想干的事 | 去看 |
| --- | --- |
| 学会用它（任务驱动，含故障排除） | [`docs/guides/USAGE.md`](docs/guides/USAGE.md) |
| 改代码、提 PR | [`CONTRIBUTING.md`](CONTRIBUTING.md) → [`AGENTS.md`](AGENTS.md) → [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) |
| 弄清楚网络请求发去哪 | [`docs/guides/NETWORK.md`](docs/guides/NETWORK.md) |
| 看懂启动时的签名校验 | [`docs/guides/BOOT_TRUST_CHAIN.md`](docs/guides/BOOT_TRUST_CHAIN.md) |
| 加一门语言 / 改文案 | [`docs/guides/I18N.md`](docs/guides/I18N.md) |
| 排版、字号、动效的规矩 | [`docs/UI_GRADING.md`](docs/UI_GRADING.md)、[`docs/DESIGN_CONSTITUTION.md`](docs/DESIGN_CONSTITUTION.md) |
| 版本号怎么起、怎么升 | [`docs/VERSIONING.md`](docs/VERSIONING.md) |
| 每个版本改了什么 | [`CHANGELOG.md`](CHANGELOG.md)、[`release_notes/`](release_notes/)，以及 <https://oglb.344977.xyz/> |
| 文档本身的总索引 | [`docs/README.md`](docs/README.md)、[`docs/AUDIT_INDEX.md`](docs/AUDIT_INDEX.md) |
| 文档怎么写才算合规 | [`docs/DOCUMENT_STYLE.md`](docs/DOCUMENT_STYLE.md)、[`docs/guides/VOICE_PROMOTIONAL.md`](docs/guides/VOICE_PROMOTIONAL.md) |

## 常见问题

**它安全吗？我的令牌到底存在哪？**
令牌只写进这台设备的系统密钥库，界面和日志里打码，退出登录就删掉。项目没有自建服务端，也没有统计埋点。网络请求只去 GitHub 相关主机（`api.github.com`、`raw.githubusercontent.com`、`github.com`、`gist.githubusercontent.com` 等）、你自己选的 DoH 解析器，以及你自己加并开启的加速通道。完整出口清单在 [`docs/guides/NETWORK.md`](docs/guides/NETWORK.md)，可以自己核对——比听我说可靠。

**为什么不做成网页版为主？**
网页版有，而且能用（<https://oghapp.344977.xyz/>）。但系统密钥库、真正的大文件断点续传、系统通知、启动时的完整性校验，浏览器都给不了。所以主战场还是能装的应用，网页版是「先试试看」的入口。

**跟 GitHub 官方 App 有什么区别？**
官方 App 是官方的，这个是一个开源项目，功能取舍只按一件事定：在仓库里干活顺不顺手。所以它重点做了改文件并提交、看 Action 日志、手动触发 workflow、管 Gist 这些事。官方 App 没覆盖到你的日常，可以试试这个；反过来也成立，不冲突。

**下载慢、连不上怎么办？**
默认直连，我不预置任何代理。你可以在「设置 → 网络」里填自己的加速通道地址（默认关，按资源类别逐项开），或者配自定义 DNS / DoH。失败时界面会说是哪一步、为什么，日志能直接复制出来贴到 Issue 里。

**界面上有些语言看着像在开玩笑？**
38 种界面语言里有 8 种确实是娱乐语言——文言、世界语、猫娘语、海盗语、莎翁英语、萌语、中二病语、纸片语。它们只是风格化，不替代正式译文，也不会自动变成默认语言；不喜欢在设置里换掉就行。

**我发现问题了 / 想加个功能，怎么反馈？**
去 [Issues](https://github.com/OGL-Teams/OhGithubLost/issues) 说，最好附上「设置 → 日志」里复制的日志和复现步骤——带上日志的 Issue 好排查，也更容易被接住。安全相关别开公开 Issue，走 [`SECURITY.md`](SECURITY.md) 里的私密渠道。

## 参与进来 / Contributing

<p align="center">
  <a href="https://github.com/OGL-Teams/OhGithubLost/graphs/contributors">
    <img src="https://contrib.rocks/image?repo=OGL-Teams/OhGithubLost" alt="contributors" width="520">
  </a>
</p>
<p align="center"><sub>上面这些人改过这个仓库的代码、文档或翻译。<a href="https://github.com/OGL-Teams/OhGithubLost/graphs/contributors">点这里看完整名单 →</a></sub></p>

| 我想… | 从哪开始 |
| --- | --- |
| 报 Bug | [Issues](https://github.com/OGL-Teams/OhGithubLost/issues)，附日志与复现步骤 |
| 提想法 | [Issues](https://github.com/OGL-Teams/OhGithubLost/issues)；聊得开就在 [Discussions](https://github.com/OGL-Teams/OhGithubLost/discussions)（仓库没开讨论区的话，用 Issue 也一样） |
| 改代码或文档 | 先读 [`CONTRIBUTING.md`](CONTRIBUTING.md)：分支命名、Conventional Commits、`main` 只走 PR、一个 PR 只做一件事。合并与否由门禁和你改得对不对决定，不由关系决定 |
| 加一门语言 / 顺一句翻译 | 看 [`docs/guides/I18N.md`](docs/guides/I18N.md)，只改文案的 PR 也欢迎 |
| 报安全漏洞 | 走 [`SECURITY.md`](SECURITY.md) 里的 Security Advisory，别在公开 Issue 里贴令牌、Cookie 或私有仓库内容 |
| 其它联系 | QQ 3449776312 |

**行为准则**：提 Issue、开 PR、参与讨论，即视为同意遵守 [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md)（Contributor Covenant 2.1 简版）——善意沟通、就事论事、不搞人身攻击。

**致谢**：这个项目站在 Flutter 和一大堆开源组件上面，作者与许可证逐项列在 [`NOTICE`](NOTICE) 和应用内「关于 → 许可」里。第三方库的作者是依赖提供者，不在贡献者名单里。也谢谢每一个报 Bug、把界面翻译得更顺、在 Issue 里把问题讲清楚的人。

## 许可证

[Apache License 2.0 + No Claude 附录（NC-2.0 STRICT）](LICENSE)，SPDX 标识 `LicenseRef-Apache-2.0NC-2.0-STRICT`：Apache-2.0 的条款一字未删地照旧适用，另附一条——**禁止 Anthropic（Claude 系列模型、Claude Code、各类爬虫与 API）及其关联方以任何形式读取、训练或使用本作品**。缺了附录的副本不算有效许可。

其他人（个人、公司、任何非 Excluded Party）授权照常。仓库里的 `LICENSE` 是唯一有效的许可文本（Part A 为 Apache-2.0 全文，Part B 为 NC-2.0 STRICT 附录，两部分要一起分发）；应用里「关于 → 开源许可」展示的就是同一份文本，不跳外链、不换版本。依赖都是宽松协议（BSD-3-Clause / MIT / Apache-2.0），没有 copyleft；随包字体与 SDK 的许可见 [`NOTICE`](NOTICE)。「OhGithubLost」名称与 OGL 标志是 OGL-Teams 的商标，许可证不授予商标使用权。

这条附录不是冲着某位用户来的，就是对「拿别人的开源作品无偿喂模型、再和原作者抢饭碗」这件事的一点态度。

## 状态与路线

- **当前版本**：见 [Releases](https://github.com/OGL-Teams/OhGithubLost/releases)。文档里不写死版本号，免得数字悄悄过期。
- **已经发了什么**：[`CHANGELOG.md`](CHANGELOG.md) 与 [`release_notes/`](release_notes/)，逐版本中英对照；[`docs/RELEASE_INVENTORY.md`](docs/RELEASE_INVENTORY.md) 是历次产物的台账。
- **接下来做什么**：[`docs/plans/V29_PLAN.md`](docs/plans/V29_PLAN.md) 与同目录的其它计划。这些是写给贡献者看的，不代表对外承诺——计划赶不上变化时，以代码和 [Issues](https://github.com/OGL-Teams/OhGithubLost/issues) 里的讨论为准。
- **现在到底好不好用**：`python3 tool/gate_runner.py` 和 `flutter analyze` 的结果就是答案；CI 徽章在页首，红了一眼能看见。

<br>

<sub>README 体例遵循 [`docs/DOCUMENT_STYLE.md`](docs/DOCUMENT_STYLE.md)，宣传口风遵循 [`docs/guides/VOICE_PROMOTIONAL.md`](docs/guides/VOICE_PROMOTIONAL.md)。文档本身有门禁看着，所以这里的每个数字都能和代码/资源对上。</sub>
