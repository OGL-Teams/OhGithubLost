# 安全策略 / Security Policy

> **状态 / Status**：社区契约 / Community contract
> **体例从属 / Subordinate to**：[`docs/DOCUMENT_STYLE.md`](docs/DOCUMENT_STYLE.md)

> **更新时间 / Last Updated**：2027-01-02 03:25:00　**对应版本 / Version**：v29.0.0

## 报告漏洞 / Reporting a vulnerability

**不得在公开 Issue、讨论区或 Pull Request 中披露漏洞细节。**
Vulnerability details shall not be disclosed in public issues, discussions or pull requests.

报告渠道 / Channel：GitHub 仓库 **Security → Report a vulnerability**（Security Advisory，私密）。
Channel: the repository's **Security → Report a vulnerability** (private Security Advisory).

```
https://github.com/OGL-Teams/OhGithubLost/security/advisories/new
```

无法使用该渠道时，可通过仓库 Issue 仅说明「需要私密渠道」，不附细节，由维护者回复接入方式。
When the advisory channel is unavailable, open an issue stating only that a private channel is
needed, without details; a maintainer replies with an alternative.

## 报告内容 / What to include

| 项 / Item | 说明 / Note |
| --- | --- |
| 受影响版本 / Affected version | 版本号或 tag（如 `v29.0.0`）/ version or tag |
| 平台与构建 / Platform and build | Android 版本、ABI、产物类型（APK / AAB）/ Android version, ABI, artifact type |
| 复现步骤 / Steps | 最小可复现路径 / minimal reproduction |
| 影响 / Impact | 数据泄露、越权、拒绝服务等 / data leak, privilege bypass, denial of service |
| 证据 / Evidence | 日志、抓包、截图；勿附真实凭据 / logs, captures, screenshots; no real credentials |

## 响应 / Response

| 阶段 / Stage | 目标 / Target |
| --- | --- |
| 确认收到 / Acknowledgement | 7 日内 / within 7 days |
| 初步评估 / Initial assessment | 14 日内给出严重度与处置方向 / severity and plan within 14 days |
| 修复与披露 / Fix and disclosure | 修复版本发布后公开致谢；披露时点与报告者协商 / credit after the fixed release; timing agreed with the reporter |

## 范围 / Scope

适用 / In scope：

- 本仓库源代码与构建产物中的认证、凭据存储、更新与引导清单校验逻辑；
  authentication, credential storage, update and boot-manifest verification in this repository.
- 发布产物（APK / AAB / 压缩包）的完整性与签名链路。
  integrity and signing chain of released artifacts.

不适用 / Out of scope：

- 依赖库自身的公开漏洞且本项目未受影响的。
  Public vulnerabilities in dependencies that do not affect this project.
- 需物理接触设备或已 root 设备的攻击面。
  Attacks requiring physical access to, or a rooted, device.
- 与本项目无关的第三方服务。
  Third-party services unrelated to this project.

已知并按低信任场景接受的项（如仓库固定的发布签名方式）记录在
[`docs/guides/RELEASE_RUNBOOK.md`](docs/guides/RELEASE_RUNBOOK.md) §4，重复报告按已知项处理。
Items already recorded as accepted under the low-trust distribution model (for example the fixed
release signing scheme) are listed in §4 of the release runbook; repeat reports are treated as known.

## 安全相关文档 / Related documents

- [`docs/guides/BOOT_TRUST_CHAIN.md`](docs/guides/BOOT_TRUST_CHAIN.md) — 引导信任链 / boot trust chain
- [`docs/guides/OAUTH_ORG_SETUP.md`](docs/guides/OAUTH_ORG_SETUP.md) — OAuth 应用配置 / OAuth app setup
- [`docs/guides/RELEASE_RUNBOOK.md`](docs/guides/RELEASE_RUNBOOK.md) — 发布手册与签名说明 / release runbook and signing notes
