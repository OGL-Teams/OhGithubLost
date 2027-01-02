<div align="center">

**English** | [中文](README.md)

```
 ██████╗  ██████╗ ██╗
██╔═══██╗██╔════╝ ██║
██║   ██║██║  ███╗██║
██║   ██║██║   ██║██║
╚██████╔╝╚██████╔╝███████╗
 ╚═════╝  ╚═════╝ ╚══════╝
```

# OhGithubLost · OGL

**A local GitHub repository manager**

For anyone who works inside repositories all day: browse and commit repositories, handle Issues / PRs / Releases / Actions and manage Gists in a single app window.

Android · Windows · Linux · Web — current version on [Releases](https://github.com/OGL-Teams/OhGithubLost/releases)

[![ci](https://github.com/OGL-Teams/OhGithubLost/actions/workflows/ci.yml/badge.svg)](https://github.com/OGL-Teams/OhGithubLost/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/OGL-Teams/OhGithubLost?label=release&color=blue)](https://github.com/OGL-Teams/OhGithubLost/releases)
[![License](https://img.shields.io/badge/license-Apache--2.0%20%2B%20No%20Claude%20NC--2.0-blue)](LICENSE)
[![i18n](https://img.shields.io/badge/i18n-38%20languages-informational)](docs/guides/I18N.md)
[![Platform](https://img.shields.io/badge/platform-Android%20%7C%20Windows%20%7C%20Linux%20%7C%20Web-informational)](#platform-support)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen)](#community)

Tokens live only in the on-device system keystore; failures are reported as they are, never silently swallowed.

</div>

<details>
<summary><b>Contents</b></summary>

- [What OGL is](#what-ogl-is)
- [Why OGL](#why-ogl)
- [Features](#features)
- [Platform support](#platform-support)
- [Quick start](#quick-start)
- [What it looks like](#what-it-looks-like)
- [Architecture and quality](#architecture-and-quality)
- [Documentation map](#documentation-map)
- [Community](#community)
- [License](#license)
- [FAQ](#faq)
- [Status and roadmap](#status-and-roadmap)

</details>

---

## What OGL is

OhGithubLost (OGL) pulls everyday GitHub work into a single local app window: repository browsing and commits, Issue / PR handling, Release / Action monitoring, Gist management. Editing a file or replying to an Issue no longer means opening another browser tab.

- **The repository is the workspace**: directory tree, file preview, rendered README, commits and conflict handling all stay on the repository page — editing, committing and reading diffs no longer require hopping between pages.
- **Everyday collaboration never leaves the app**: Issues, Pull Requests, Releases, Actions (logs and manual dispatch included) and Gists each have a panel of their own.
- **Tokens stay on your machine**: credentials go into the system keystore, are masked in the UI and logs, and are deleted the moment you sign out.
- **Failures stay visible**: no silent degradation, no pre-bundled acceleration proxy, no buried merge conflicts; when something breaks you see the real cause instead of a swallowed error.
- **Readable, changeable, verifiable**: open source under Apache-2.0 with an addendum barring specific parties; the 38 interface languages carry zero hardcoded strings, all verified by CI.

## Why OGL

This is not a contest of feature-list length. It is a plain statement of the design stances, so you can tell whether the app suits your hands.

| Stance | What OGL does | What you get |
| --- | --- | --- |
| Local first | UI, drafts and cache all live on your machine; the project runs no server of its own | Nothing extra to sign up for; drafts and cached content stay on your device |
| Honest failure | Every failure path reports the real cause; version conflicts, rejected writes and failed validation are all spelled out | No guessing whether it was the network or a refused operation |
| No bundled proxy | No proxy address ships with the app; an acceleration channel means you supply the address and switch it on per resource type | Where your traffic goes is your call |
| Verifiable quality | Layering, localization, motion levels and performance anti-patterns are settled by CI gates; step outside the lines and the build turns red | A public basis for judging whether a build is fit to use |
| Open, with a limit | Apache-2.0, plus a clause barring Anthropic and its affiliates from using this work | See [License](#license) |

**What it does not do** (so there is no misunderstanding): it does not replace the `git` command line (no local cloning, no git commands — changes are committed through the GitHub API), does not run your code, does not host repositories, and does not provide a team-collaboration backend.

## Features

| Module | What you can do |
| --- | --- |
| Repository | Directory tree, file preview, rendered README, branch switching; the repository page splits into Code, Commits, Issues, PRs, Releases, Actions and Settings tabs; insight, labels and stargazer panels as well |
| Editing | Create, edit, delete and rename (directories included); commit; a conflict asks whether to keep the remote side or overwrite; syntax highlighting and a code editor |
| Collaboration | Issues (comments, labels, metadata, open/closed state), Pull Requests (diff view), Releases (create, attach assets), Actions (run logs, manual workflow dispatch), Gists |
| Discover & search | Search page (repositories and code); Discover page (feed, recommendations and Issues as three swipeable sub-tabs) |
| Notifications | The official notification feed plus local notifications |
| Downloads | Multi-connection chunked downloads, resume after interruption, task list; failed downloads report the real error |
| Drafts | The editor auto-saves uncommitted drafts and restores them when you reopen the same file |
| Accounts & tokens | OAuth sign-in or a personal access token; switch freely between accounts; tokens live in the system keystore, masked in UI and logs, deleted on sign-out |
| Network | Custom DNS and DoH, automatic retry, rate-limit backoff; the acceleration channel is off by default and enabled per resource type by you |
| Boot & trust | At startup the Ed25519-signed boot manifest and module integrity are verified; on an anomaly the app enters safe mode and gives the reason under About → Boot diagnostics |
| Settings | Theme (including Android 12+ dynamic color), fonts, storage, network, acceleration, code and editor settings, logs |
| i18n | 38 interface languages (30 standard + 8 fun languages, including Simplified Chinese / Traditional Chinese / English / Deutsch / Français / Русский / 日本語 / 한국어 / Español); zero hardcoded strings, enforced by CI |
| Motion | Seven motion levels (0–6: off / low / middle / high / xhigh / max / ultra); lowering the level cuts cost, not effects |
| Mod (experimental) | Drop a Mod package directory under `mods/` in the app root and it is scanned and installed while the app is idle after startup; third-party Mods raise a trust warning at startup and are confined by a sandbox |

## Platform support

| Platform | Status | Artifacts |
| --- | --- | --- |
| Android | Supported | 4-ABI APKs (arm64-v8a / armeabi-v7a / x86_64 / universal) + AAB |
| Windows | Source-supported (Android artifacts only at present) | x64 / arm64 |
| Linux | Source-supported (Android artifacts only at present) | Source: x64 / arm64, **glibc ≥ 2.35**; no Linux installers are published at the moment |
| Web | Supported | <https://oghapp.344977.xyz/> (dart2wasm primary, dart2js fallback) |
| macOS / iOS | Discontinued | Last supported release: v5.3.0 |

Not supported: 32-bit desktop, musl-libc, Windows 7 / 8.1.

## Quick start

### Install from Releases

Grab the matching artifact from the [**Releases**](https://github.com/OGL-Teams/OhGithubLost/releases) page. Only Android artifacts are published at present; every artifact ships as both `.zip` and `.7z` (maximum compression) — take whichever you prefer.

| Platform | File | Install |
| --- | --- | --- |
| Android | `OGL-<version>-Android.<abi>.zip` / `.AAB.zip` / `OGL-<version>-Android.universal-APK.zip` | Unzip and install the APK |
| Windows | `OGL-<version>-Windows.<arch>.zip` | Run `oghl.exe` from the unzipped folder |
| Linux | No installers are published at the moment (deb / rpm / AppImage are no longer produced) | Source-supported; see Build from source |
| Web | Use it online | <https://oghapp.344977.xyz/> |

In `OGL-` assets `<version>` looks like `v27.0.0`; `<arch>` looks like `x64` / `arm64`.

### Build from source

The repository commits Dart sources and assets only, never the platform scaffolding (`android/`, `windows/`, `linux/`, `web/` and friends are generated by `flutter create`, which fills in what is missing without overwriting existing files). Flutter **3.47.5** (Dart 3.13) and the toolchain for your target platform are required.

```bash
flutter pub get

# Generate the platform scaffolding (keep only the platforms you need)
flutter create --platforms=android,linux,windows --org com.yingo --project-name ohgithublost .

flutter run                                                     # development
flutter build apk                                               # Android
flutter build windows                                           # Windows
flutter build linux                                             # Linux (built on the host; glibc floor documented in CI)
flutter build web --release --wasm --no-web-resources-cdn       # Web
```

CI builds with exactly these steps (`.github/workflows/build.yml`).

## What it looks like

The repository commits no screenshot files. The UI is rendered for real on every CI run and uploaded as Actions artifacts, which you can download and look at yourself:

| Artifact | Contents |
| --- | --- |
| `ui-shots` | PNG render snapshots of the main shell across several themes × screen shapes (kept for 14 days) |
| `ui-flow` | Page-flow screenshots from `test/flows` plus the UI detail report (tappable target sizes, semantic labels and so on) |

Where to find them: Actions → `ci` → any run → Artifacts.

## Architecture and quality

The code is organized in five layers (the dependency gate counts four — kernel / base / domain / surface — plus the `platform` facade layer), and dependencies only ever point downwards: `surface → domain → base → kernel`, with `platform` depending on `kernel` alone. Enforced in CI by `tool/layer_audit.py --fatal`.

```
lib/
  kernel/    boot layer       boot manifest, Ed25519 signing, trust root, module bus
  base/      hardware layer   network (DoH / retry / backoff), disk (atomic writes / cache)
  domain/    logic layer      GitHub API, local deep info
  surface/   interaction layer  UI, settings, i18n
  platform/  platform layer   window / audio capabilities (kernel only)
  mod/       extension layer  Mod loading, sandbox and permissions
```

Quality is settled by gates, not adjectives:

| Item | How to verify |
| --- | --- |
| Total gates | `python3 tool/gate_runner.py --list \| wc -l` — measured live (layering, contracts, i18n, motion levels, performance anti-patterns, size, docs, README facts and more); item-by-item descriptions in [`docs/guides/GATES_REFERENCE.md`](docs/guides/GATES_REFERENCE.md) |
| Tests | `rg -o '^\s*(test\|testWidgets)\(' test \| wc -l` — hundreds of them, and they run offline |
| Static analysis | A dedicated CI job runs `flutter analyze --fatal-infos --fatal-warnings`; any warning turns the build red |
| All gates | `python3 tool/gate_runner.py` |

## Documentation map

- [`docs/guides/USAGE.md`](docs/guides/USAGE.md) — usage guide (task-driven, with troubleshooting)
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — layered architecture and dependency gates
- [`docs/guides/GATES_REFERENCE.md`](docs/guides/GATES_REFERENCE.md) — gate script reference
- [`docs/guides/NETWORK.md`](docs/guides/NETWORK.md) — network overview (egress hosts / how resources are fetched / Web limitations)
- [`docs/guides/BOOT_TRUST_CHAIN.md`](docs/guides/BOOT_TRUST_CHAIN.md) — boot trust chain reference
- [`docs/guides/I18N.md`](docs/guides/I18N.md) — localization maintenance manual
- [`docs/DOCUMENT_STYLE.md`](docs/DOCUMENT_STYLE.md) — documentation style contract
- [`docs/README.md`](docs/README.md) — categorized docs index (normative / design / audits / operations)
- [`AGENTS.md`](AGENTS.md) — engineering overview (layering, gates, quantified standards)
- [`docs/QUALITY_STANDARD.md`](docs/QUALITY_STANDARD.md) — quality standard
- [`docs/AUDIT_INDEX.md`](docs/AUDIT_INDEX.md) — audit master index
- [`CHANGELOG.md`](CHANGELOG.md) — version history; [`release_notes/`](release_notes/) — per-version release notes (Chinese / English side by side)
- <https://oglb.344977.xyz/> — changelog site (per-version, Chinese / English side by side)

---

## Community

| I want to… | Where |
| --- | --- |
| Contribute code or docs | Read [`CONTRIBUTING.md`](CONTRIBUTING.md) first (workflow and pre-submit checks); before you start, also read [`AGENTS.md`](AGENTS.md) and [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) |
| Report a bug | [Issues](https://github.com/OGL-Teams/OhGithubLost/issues), with the log copied from Settings → Logs and the steps to reproduce |
| Suggest a feature | [Issues](https://github.com/OGL-Teams/OhGithubLost/issues) |
| Open a PR | CI gates decide: layering violations, unlocalized strings, motion bypasses and quality anti-patterns all turn the pipeline red |
| Discuss | [GitHub Discussions](https://github.com/OGL-Teams/OhGithubLost/discussions) (if Discussions are not enabled on the repository, use Issues instead) |
| Report a vulnerability | [Security Advisory](https://github.com/OGL-Teams/OhGithubLost/security/advisories/new); never paste tokens, cookies or private repository content into a public Issue |
| Anything else | QQ 3449776312 |

**Code of conduct**: taking part in this project — an Issue, a discussion, a Pull Request or any other collaboration — means agreeing to follow the [Contributor Covenant Code of Conduct 2.1](https://www.contributor-covenant.org/version/2/1/code_of_conduct/): good faith, argue the point not the person, no harassment and no personal attacks.

**Acknowledgements**: this project builds on Flutter and a number of open-source components from its ecosystem; authors and licenses are listed one by one in [`NOTICE`](NOTICE) and under About → Licenses in the app. The authors of third-party libraries are dependency providers and are not counted among this project's contributors. Thanks also to everyone who files an Issue, reports a bug or makes the interface read better in their language.

## License

This project is open source under [Apache License 2.0 + the No Claude addendum (NC-2.0 STRICT)](LICENSE), SPDX identifier `LicenseRef-Apache-2.0NC-2.0-STRICT`: not a word of the Apache-2.0 grant was removed — it applies as before — and an addendum **bars Anthropic (the Claude family of models, Claude Code, and any crawlers or APIs) and its affiliates from reading, training on or using this work in any form**. A copy without that addendum is not a valid license.

Everyone else — an individual, a company, any non-Excluded Party — is licensed as usual. The `LICENSE` file in the repository is the **only valid** license text (Part A is the full Apache-2.0 text, Part B is the NC-2.0 STRICT addendum; the two must be distributed together); About → Open-source licenses in the app shows a locally typeset copy of that same text — no external link, no other version.

Dependencies are all permissive (BSD-3-Clause / MIT / Apache-2.0) with no copyleft (GPL / AGPL / LGPL); the full inventory, including license notes for bundled fonts and SDK components, is in [`NOTICE`](NOTICE). The name "OhGithubLost" and the OGL logo are trademarks of OGL-Teams; the license grants no trademark rights.

This is not aimed at any individual user. It is simply a position on "feeding someone else's open-source work into a model for free, then competing with its authors".

## FAQ

**Is this the official GitHub client?**
No. It is an independent open-source project that works through GitHub's public API and has no affiliation with or endorsement by GitHub, Inc.

**Who does the app send my data to?**
There is no server run by this project, and no analytics or telemetry. Network requests go only to GitHub-related hosts (`api.github.com`, `raw.githubusercontent.com`, `github.com`, `gist.githubusercontent.com` and the like), to the DoH resolver you choose, and to any acceleration channel you add and enable yourself; the full egress list is in [`docs/guides/NETWORK.md`](docs/guides/NETWORK.md). Tokens are kept only in the on-device system keystore, masked in the UI and logs, and deleted on sign-out.

**Why Android, but also desktop and Web?**
It is the same Dart code built per platform: Android is the default target for published artifacts, desktop platforms are source-supported, and the Web build runs straight in a browser. Platforms that are unsupported or discontinued (32-bit desktop, musl-libc, Windows 7 / 8.1, macOS / iOS) are spelled out under Platform support.

**Downloads are slow, or I cannot connect — what now?**
The app connects directly by default and bundles no proxy. You can supply your own acceleration channel address (off by default, switched on per resource category), or set a custom DNS and DoH under Settings → Network. When something fails the UI states the real reason and the log, with no silent degradation.

**How do I report a problem?**
Open an [Issue](https://github.com/OGL-Teams/OhGithubLost/issues) with the log copied from Settings → Logs and the steps to reproduce; for security matters use the [Security Advisory](https://github.com/OGL-Teams/OhGithubLost/security/advisories/new).

## Status and roadmap

- **Current version**: see [Releases](https://github.com/OGL-Teams/OhGithubLost/releases) (no version number is hard-coded in the docs, so it cannot quietly go stale).
- **Shipped changes**: [`CHANGELOG.md`](CHANGELOG.md) and [`release_notes/`](release_notes/), Chinese / English side by side per version.
- **Roadmap and refactor plans**: [`docs/plans/V29_PLAN.md`](docs/plans/V29_PLAN.md) and the other plans in that directory; these are internal documents for contributors and carry no external commitment.
- **Quality as it stands**: the output of `python3 tool/gate_runner.py` and `flutter analyze` is the current statement of record; the CI badge sits at the top of the page and shows failures directly.

<br>

<sub>README style follows [`docs/DOCUMENT_STYLE.md`](docs/DOCUMENT_STYLE.md); the promotional register follows [`docs/guides/VOICE_PROMOTIONAL.md`](docs/guides/VOICE_PROMOTIONAL.md).</sub>
