<div align="center">

# OhGithubLost

**For anyone who works in repositories every day: a local GitHub repository manager · Current version: see [Releases](https://github.com/OGL-Teams/OhGithubLost/releases)**

Android · Windows · Linux · Web

Browse and commit repositories, handle Issues / PRs / Releases / Actions, and manage Gists in one desktop window — without switching to a browser tab for routine work. Tokens stay on your machine; failures are reported as they are, never silently swallowed.

[![Release](https://img.shields.io/github/v/release/OGL-Teams/OhGithubLost?label=release&color=blue)](https://github.com/OGL-Teams/OhGithubLost/releases)
[![License](https://img.shields.io/badge/license-Apache--2.0%20%2B%20No%20Claude%20NC--2.0-blue)](LICENSE)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen)](#contributing)
[![Issues](https://img.shields.io/github/issues/OGL-Teams/OhGithubLost)](https://github.com/OGL-Teams/OhGithubLost/issues)
[![Platform](https://img.shields.io/badge/platform-Android%20%7C%20Windows%20%7C%20Linux%20%7C%20Web-informational)](#platform-support)
[![i18n](https://img.shields.io/badge/i18n-38%20languages-informational)](docs/guides/I18N.md)

<br>

<img width="49%" alt="Star history" src="https://fastly.jsdelivr.net/gh/OGL-Teams/OhGithubLost@stats/stats/star-history.png">
<img width="49%" alt="Commit history" src="https://fastly.jsdelivr.net/gh/OGL-Teams/OhGithubLost@stats/stats/commit-history.png">

<sub>The `stats` branch refreshes these charts every 10 minutes and purges the jsDelivr cache afterwards.</sub>

</div>

<br>


## Contributing

Want to write code? Contact us on QQ 3449776312 — we will open a dedicated branch for you, and after one week of quality review decide whether to bring you into mainline development.
We also welcome help with outreach and with Apple-platform builds; those contributors are added to the acknowledgements.

> Before submitting, read [`AGENTS.md`](AGENTS.md) and [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md): layering violations, non-localized strings, motion bypasses and quality anti-patterns are all blocked by CI.

## About

OhGithubLost (OGL) brings everyday GitHub work into a local app window: repository browsing and commits, Issue / PR handling, Release / Action monitoring, and Gist management. Editing a file or replying to an Issue no longer means opening another browser tab.

Two engineering rules govern its behavior — data reliability and visible failures: no silent degradation, no bundled acceleration proxies, no hiding merge conflicts. When something fails you see the real cause, not a swallowed error.

Users install from release artifacts; developers can read [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for the layer structure and dependency gates.

## A position we hold

We open-source this code because we want more people to use it, change it, and make it work for them. Open source is not unconditional, though: **this licence does not allow Anthropic (the Claude models, Claude Code, its crawlers and APIs) or its affiliates to read, train on, or use this code** — so on top of the Apache-2.0 grant, the project carries the [No Claude addendum (NC-2.0 STRICT)](LICENSE). Everyone else (an individual, a company, any non-Excluded Party) is licensed as usual; not a word of Apache-2.0 was removed.

This is not aimed at any individual user. It is just a position on "feeding other people's open-source work into a model for free, then competing with its authors". There is exactly one LICENSE — the one shipped in this repository — and it is **the only binding text**. Settings → About → Licences shows a locally typeset copy of that same text: no external link, no other version.

## Features

- **Full repository support**: directory browsing, file preview and README rendering; create, edit, delete, rename (including directories); commits and conflict handling.
- **Collaboration panel**: Issues / Pull Requests / Releases / Actions / Gists, including PR diffs, Action logs and manual workflow dispatch.
- **Multi-account and token safety**: switch accounts freely; tokens live only in the system keystore on-device, are masked in UI and logs, and are deleted on sign-out.
- **Downloads and drafts**: multi-connection chunked downloads with resume; the editor persists uncommitted drafts and restores them when you reopen the file.
- **Network resilience**: built-in DoH, automatic retry and rate-limit backoff; failures are reported as they are, never silently swallowed. Release-asset downloads may use a **user-supplied acceleration proxy** (off by default; the app ships no proxy of its own).
- **Internationalization and motion**: 38 interface languages (30 standard + 8 fun languages, including Simplified Chinese / Traditional Chinese / English / Deutsch / Français / Русский / 日本語 / 한국어 / Español); zero hardcoded strings, enforced by CI. Motion has seven levels (0–6: off / low / middle / high / xhigh / max / ultra) — lowering the level cuts cost, not effects.

## Platform support

| Platform | Status | Artifacts |
| --- | --- | --- |
| Android | Supported | 4-ABI APKs (arm64-v8a / armeabi-v7a / x86_64 / universal) + AAB |
| Windows | Source-supported (currently Android artifacts only) | x64 / arm64 |
| Linux | Supported | x64 / arm64; deb / AppImage (plus rpm on x64); **glibc ≥ 2.35** |
| Web | Supported | <https://oghapp.344977.xyz/> (dart2wasm primary, dart2js fallback) |
| macOS / iOS | Discontinued | Last supported release: v5.3.0 |

Not supported: 32-bit desktop, musl-libc, Windows 7 / 8.1.

## Install

Download from [**Releases**](https://github.com/OGL-Teams/OhGithubLost/releases). Every artifact ships as both `.zip` and `.7z` (max compression) — either works.

| Platform | File | Install |
| --- | --- | --- |
| Android | `OGL-<version>-Android.<abi>.zip` / `.AAB.zip` / `OGL-<version>-Android.universal-APK.zip` | Unzip and install the APK |
| Windows | `OGL-<version>-Windows.<arch>.zip` | Run `oghl.exe` from the unzipped folder |
| Linux | `ohgithublost_<version>_amd64.deb` / `ohgithublost_<version>_arm64.deb`, `ohgithublost-<version>-amd64.AppImage` / `-arm64.AppImage` (plus `ohgithublost-<version>-1.x86_64.rpm` on x64) | `sudo dpkg -i *.deb` or `sudo rpm -i *.rpm`; AppImage runs directly (no FUSE needed) |
| Web | Use online | <https://oghapp.344977.xyz/> |

`<version>` looks like `v27.0.0` in `OGL-` assets; Linux packages omit the `v` (e.g. `ohgithublost_27.0.0_amd64.deb`); `<arch>` looks like `x64` / `arm64`.

## Build from source

Requires Flutter **3.47.5** (Dart 3.13) plus the toolchain for your target platform.

```bash
flutter pub get
flutter run                    # development
flutter build apk              # Android
flutter build windows          # Windows
flutter build linux            # Linux (built on the host; glibc floor documented in CI)
flutter build web --release --wasm --no-web-resources-cdn   # Web
```

## Architecture

The codebase has five layers with strictly downward dependencies (`surface → domain → base → kernel`; `platform` depends only on `kernel`), enforced in CI by `tool/layer_audit.py --fatal`, alongside i18n, motion-level and performance anti-pattern gates. Full details in [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

```
lib/
  platform/  platform layer  window / audio capabilities (kernel only)
  kernel/    boot layer    boot manifest, Ed25519 signing, trust root
  base/      hardware layer  network (DoH / retry / backoff), disk (atomic writes / cache)
  domain/    logic layer     GitHub API, local deep info
  surface/   interaction layer  UI, settings, i18n
```

## Usage

First-time users: [`docs/guides/USAGE.md`](docs/guides/USAGE.md) covers sign-in, first-run permission setup, home / search / repository pages, the code editor (including conflict handling), download management, the notification center, settings and troubleshooting.

## Documentation

- [`docs/guides/USAGE.md`](docs/guides/USAGE.md) — task-driven usage guide with troubleshooting
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — layered architecture and dependency gates
- [`docs/guides/NETWORK.md`](docs/guides/NETWORK.md) — network overview (egress hosts / resource fetching / Web limitations)
- [`docs/guides/I18N.md`](docs/guides/I18N.md) — localization maintenance manual
- [`CHANGELOG.md`](CHANGELOG.md) — full version history
- <https://oglb.344977.xyz/> — changelog site (per-version, bilingual)

## Documentation map

- [`docs/README.md`](docs/README.md) — categorized docs index (normative / design / audits / operations)
- [`AGENTS.md`](AGENTS.md) — engineering overview (layering, gates, quantified standards)
- [`docs/QUALITY_STANDARD.md`](docs/QUALITY_STANDARD.md) — quality standard: 59 principles
- [`docs/AUDIT_INDEX.md`](docs/AUDIT_INDEX.md) — audit master index
- [`docs/guides/CI_BUILD_BASELINE.md`](docs/guides/CI_BUILD_BASELINE.md) — measured CI build baseline
- [`release_notes/`](release_notes/) — per-version release notes (bilingual)

## License and acknowledgements

This project is open source under [Apache-2.0 + the No Claude addendum (NC-2.0 STRICT)](LICENSE): the Apache-2.0 terms apply as before, with an added clause that bars Anthropic (the Claude family) and its affiliates from using this work in any way — a copy without that addendum is not a valid licence. There are 20 runtime dependencies (19 third-party + `flutter_localizations` from the SDK), grouped by licence: 9 BSD-3-Clause, 10 MIT, 1 Apache-2.0 — all permissive, with no copyleft (GPL / AGPL / LGPL) dependency; the full list (including bundled font and SDK licence notes) lives in [`NOTICE`](NOTICE) and the in-app Licenses page.

<br>

<sub>Star and commit history are shown in the charts above; data comes from `history.json` on the `stats` branch.</sub>
