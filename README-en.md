<div align="center">

[中文](README.md) | **English**

```
 ██████╗  ██████╗ ██╗
██╔═══██╗██╔════╝ ██║
██║   ██║██║  ███╗██║
██║   ██║██║   ██║██║
╚██████╔╝╚██████╔╝███████╗
 ╚═════╝  ╚═════╝ ╚══════╝
```

# OhGithubLost · OGL

**All the everyday GitHub chores, done in a window of your own.**

Browsing a repository, fixing one file, answering an Issue, checking whether an Action just went red —
none of that should cost you eight browser tabs.
OhGithubLost (OGL for short) is a GitHub client for people who are in repositories all day.

Android · Windows · Linux · Web ([open the web build](https://oghapp.344977.xyz/))

[![ci](https://github.com/OGL-Teams/OhGithubLost/actions/workflows/ci.yml/badge.svg)](https://github.com/OGL-Teams/OhGithubLost/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/OGL-Teams/OhGithubLost?label=release&color=blue)](https://github.com/OGL-Teams/OhGithubLost/releases)
[![License](https://img.shields.io/badge/license-Apache--2.0%20%2B%20No%20Claude%20NC--2.0-blue)](LICENSE)
[![i18n](https://img.shields.io/badge/i18n-38%20languages-informational)](docs/guides/I18N.md)
[![Platform](https://img.shields.io/badge/platform-Android%20%7C%20Windows%20%7C%20Linux%20%7C%20Web-informational)](#platform-support)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen)](#contributing)

**There is no server behind the interface.** Tokens go straight into this device's system keystore; when
something fails, the app tells you why instead of quietly downgrading.

</div>

> **Right now**: v29 has shipped (installers on [Releases](https://github.com/OGL-Teams/OhGithubLost/releases)) · 38 interface languages · nothing merges until every gate is green,
> and if you want to know how many that is today: `python3 tool/gate_runner.py --list | wc -l`.

<details>
<summary><b>Contents</b></summary>

- [What it is](#what-it-is)
- [What it does not do](#what-it-does-not-do)
- [What it looks like](#what-it-looks-like)
- [How to install](#how-to-install)
- [Features](#features)
- [Platform support](#platform-support)
- [Code and gates](#code-and-gates)
- [Where the docs are](#where-the-docs-are)
- [FAQ](#faq)
- [Contributing](#contributing)
- [License](#license)
- [Status and roadmap](#status-and-roadmap)

</details>

---

## What it is

A GitHub client you install on your own device: repository browsing and commits, Issues / PRs / Releases / Actions,
Gist management — all in one app.

It is written local-first: the interface, your drafts and the cache live on this machine. The project runs no
server of its own, and there is nothing extra to sign up for.
Fixing one line in a README should not start with a browser spinner. That is where I started this thing.

What it feels like day to day:

- **Editing a file never leaves the repository page.** Directory tree, file preview, rendered README and branch
  switching all live in one place; you edit, commit and read the diff on the same screen.
- **Collaboration gets dedicated pages.** Issues take comments, labels and open/close; PRs show their diffs;
  Releases can be created and given attachments; Actions shows run logs and lets you dispatch a workflow by hand.
- **Half-finished work does not get lost.** The editor saves a draft as you go, and the next time you open that
  file it is waiting for you. Nobody is making you commit in one sitting.
- **When it breaks, it says so.** Version conflicts, refused writes, dropped downloads, failed verification —
  you get a reason and a log, not a shrug reading "failed, please try again".

## What it does not do

Let's get this out of the way before you download it and wonder what you actually got:

- It is not `git`. No local clones, no git commands — commits go out through the GitHub API.
- It does not run your code, host your repositories, or hand you a team-collaboration backend.
- It is not an official GitHub client. No affiliation with GitHub, Inc., and no endorsement from it.
- It does not get you past a firewall. Direct connections are the default and no proxy address is baked in;
  an acceleration channel or custom DNS is something you fill in and enable yourself, one resource category at a time.

Put plainly, it is a local stand-in for github.com in a browser, collecting the things you click every day into
one app. The parts of git that are genuinely pleasant to use stay in the terminal — that is a fight I am not
going to win.

## What it looks like

<p align="center">
  <img src="docs/images/readme/welcome.png" width="250">
  <img src="docs/images/readme/home.png" width="250">
  <img src="docs/images/readme/repo.png" width="250">
</p>
<p align="center"><sub>First launch · Home (your repositories) · Repository page (Code / Issues / PRs / Releases / Actions)</sub></p>

<p align="center">
  <img src="docs/images/readme/editor.png" width="250">
  <img src="docs/images/readme/account.png" width="250">
  <img src="docs/images/readme/settings.png" width="250">
</p>
<p align="center"><sub>Editor (syntax highlighting + drafts) · Accounts (switch between them) · Settings</sub></p>

<sub>These are not staged shots. Every CI run renders the real interface for its test pages, and these six are
picked from that output (English UI, fixture data — hence octocat and a Demo issue). Switch the interface to
Chinese and the layout is identical, only the words change.</sub>

## How to install

| I want to… | How |
| --- | --- |
| Put it on an Android phone | Grab an APK from [Releases](https://github.com/OGL-Teams/OhGithubLost/releases) (`arm64-v8a` / `armeabi-v7a` / `x86_64` / `universal` all included; unzip the archive and you are done) |
| Try it without installing | Open <https://oghapp.344977.xyz/> in a browser |
| Build it myself | See the fold-out box below; it needs Flutter **3.47.5** |

Every artifact ships as both `.zip` and `.7z` (maximum compression) — take whichever you prefer.
**Android is the only thing actually released at the moment.** The Windows and Linux sources do build, I just
do not publish installers for them: the release pipeline only feeds the Android line, so desktop stays
build-it-yourself for now.

<details>
<summary><b>Build from source</b></summary>

The repository commits Dart sources and assets only, never the platform scaffolding (`android/`, `windows/`,
`linux/` and `web/` are produced by `flutter create`, which fills in what is missing without overwriting
existing files). You need Flutter **3.47.5** (Dart 3.13) and the toolchain for your target platform.

```bash
flutter pub get

# Generate the platform scaffolding you need (keep only the platforms you use)
flutter create --platforms=android,linux,windows --org com.yingo --project-name ohgithublost .

flutter run                                                     # development
flutter build apk                                               # Android
flutter build windows                                           # Windows
flutter build linux                                             # Linux (built on the host; glibc floor documented in CI)
flutter build web --release --wasm --no-web-resources-cdn       # Web
```

The `.github/workflows/build.yml` job in CI runs exactly these steps.

</details>

## Features

<details>
<summary><b>Open it all up (fourteen items, the specs live in this box)</b></summary>

| Module | What you can do |
| --- | --- |
| Repository browsing | Directory tree, file preview, rendered README, branch switching; the repository page splits into Code, Commits, Issues, PRs, Releases, Actions and Settings tabs; plus insights, labels and stargazers panels |
| Files and code editing | Create, edit, delete and rename (directories included); commit; a conflict asks whether to keep the remote side or overwrite; syntax highlighting and a code editor |
| Collaboration panels | Issues (comments, labels, metadata, open/closed state), Pull Requests (diff view), Releases (create, attach assets), Actions (run logs, manual workflow dispatch), Gist |
| Discover and search | Search page (repositories and code); Discover page (feed, recommendations and Issues as three sub-tabs you swipe between) |
| Notifications | The official notification feed plus local notifications |
| Downloads | Multi-connection chunked downloads, resume after interruption, a task list; a failed download reports the real error |
| Drafts | The editor saves uncommitted drafts as you go and restores them when you reopen the same file |
| Accounts and tokens | OAuth sign-in or a personal access token; switch freely between accounts; tokens live in the system keystore, are masked in the UI and logs, and are deleted on sign-out |
| Network | Custom DNS and DoH, automatic retry, rate-limit backoff; the acceleration channel is off by default and you enable it one resource type at a time |
| Startup and trust | At startup the Ed25519-signed boot manifest and module integrity are verified; on an anomaly the app enters safe mode and gives you the reason under About → Boot diagnostics |
| Settings and appearance | Theme (including Android 12+ dynamic color), fonts, storage, network, acceleration, code and editor settings, logs |
| Internationalization | 38 interface languages (30 standard + 8 fun ones, including Simplified Chinese / Traditional Chinese / English / Deutsch / Français / Русский / 日本語 / 한국어 / Español); zero hardcoded strings, checked by CI |
| Motion | Seven motion levels (0–6: off / low / middle / high / xhigh / max / ultra); a lower level cuts cost, not effects |
| Mods (experimental) | Drop a Mod package directory under `mods/` in the app root and it is scanned and installed while the app sits idle after startup; third-party Mods raise a trust warning at startup and are confined by a sandbox |

</details>

### Platform support

| Platform | Status | Artifacts |
| --- | --- | --- |
| Android | Supported | 4-ABI APKs (arm64-v8a / armeabi-v7a / x86_64 / universal) + AAB |
| Windows | Source-supported (only Android artifacts are published at the moment) | x64 / arm64 |
| Linux | Source-supported (only Android artifacts are published at the moment) | Source: x64 / arm64, **glibc ≥ 2.35**; no installers published |
| Web | Supported | <https://oghapp.344977.xyz/> (dart2wasm primary, dart2js fallback) |
| macOS / iOS | Discontinued | Last supported release: v5.3.0 |

Not supported: 32-bit desktop, musl-libc, Windows 7 / 8.1. How version numbers work — and how to cut a
pre-release of your own — is written down in [`docs/VERSIONING.md`](docs/VERSIONING.md).

## Code and gates

This project is a bit stubborn about what "quality" means: anything a machine can judge has been turned into a
script gate. Change a line of code and CI lines up a whole row of gates to ask you about it — did a layer
boundary get crossed, is any string still untranslated, did motion slip around the level table, did a
performance anti-pattern sneak in, do the docs still match the code. All green, or it does not merge.

I am not going to hard-code how many there are — count them yourself:

| What you want to know | What to run |
| --- | --- |
| How many gates there are today | `python3 tool/gate_runner.py --list \| wc -l` |
| What each gate is for | See [`docs/guides/GATES_REFERENCE.md`](docs/guides/GATES_REFERENCE.md) |
| Run the whole set once | `python3 tool/gate_runner.py` |
| How many tests there are | `rg -o '^\s*(test\|testWidgets)\(' test \| wc -l` (they run offline, no network) |
| Static analysis | A dedicated CI job runs `flutter analyze --fatal-infos --fatal-warnings`; one warning and it turns red |

<details>
<summary><b>What it looks like inside (for anyone planning to change the code)</b></summary>

The code is organized in five layers, and dependencies only ever point downwards: `surface → domain → base → kernel`, with `platform` depending on `kernel` alone. Cross a boundary and `tool/layer_audit.py --fatal` stops you in CI.

```
lib/
  kernel/    boot layer         boot manifest, Ed25519 signing, trust root, module bus
  base/      hardware layer     network (DoH / retry / backoff), disk (atomic writes / cache)
  domain/    logic layer        GitHub API, local deep info
  surface/   interaction layer  UI, settings, i18n
  platform/  platform layer     window / audio capabilities (kernel only)
  mod/       extension layer    Mod loading, sandbox and permissions
```

The finer boundaries and their exceptions are in [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) and [`AGENTS.md`](AGENTS.md).

</details>

## Where the docs are

| I want to… | Go read |
| --- | --- |
| Learn to use it (task-driven, troubleshooting included) | [`docs/guides/USAGE.md`](docs/guides/USAGE.md) |
| Change code, open a PR | [`CONTRIBUTING.md`](CONTRIBUTING.md) → [`AGENTS.md`](AGENTS.md) → [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) |
| Find out where network requests go | [`docs/guides/NETWORK.md`](docs/guides/NETWORK.md) |
| Understand the signature check at startup | [`docs/guides/BOOT_TRUST_CHAIN.md`](docs/guides/BOOT_TRUST_CHAIN.md) |
| Add a language / change a string | [`docs/guides/I18N.md`](docs/guides/I18N.md) |
| Rules for layout, type sizes, motion | [`docs/UI_GRADING.md`](docs/UI_GRADING.md), [`docs/DESIGN_CONSTITUTION.md`](docs/DESIGN_CONSTITUTION.md) |
| How version numbers are chosen and bumped | [`docs/VERSIONING.md`](docs/VERSIONING.md) |
| What changed in each release | [`CHANGELOG.md`](CHANGELOG.md), [`release_notes/`](release_notes/), and <https://oglb.344977.xyz/> |
| The index of the docs themselves | [`docs/README.md`](docs/README.md), [`docs/AUDIT_INDEX.md`](docs/AUDIT_INDEX.md) |
| What makes a doc compliant | [`docs/DOCUMENT_STYLE.md`](docs/DOCUMENT_STYLE.md), [`docs/guides/VOICE_PROMOTIONAL.md`](docs/guides/VOICE_PROMOTIONAL.md) |

## FAQ

**Is it safe? Where does my token actually live?**
Tokens go only into this device's system keystore, are masked in the interface and the logs, and are deleted when
you sign out. The project runs no server of its own and has no analytics. Network requests go to GitHub-related
hosts (`api.github.com`, `raw.githubusercontent.com`, `github.com`, `gist.githubusercontent.com` and the like), to
the DoH resolver you picked, and to any acceleration channel you added and switched on yourself. The full egress
list is in [`docs/guides/NETWORK.md`](docs/guides/NETWORK.md) — check it for yourself; that beats taking my word
for it.

**Why isn't the web build the main thing?**
The web build exists and works (<https://oghapp.344977.xyz/>). But a system keystore, real resumable
downloads of large files, system notifications and an integrity check at startup are things a browser cannot give
you. So the installed app is where the real work happens; the web build is the "have a look first" door.

**How is this different from the official GitHub app?**
The official app is official. This is an open-source project that makes its trade-offs around one question: does
it make working in a repository easier? Which is why it leans on editing files and committing them, reading
Action logs, dispatching workflows by hand and managing Gists. If the official app does not cover your daily
loop, try this one. If it does, that is fine too — the two do not fight.

**Downloads are slow, or I cannot connect. What now?**
Direct connections by default; I bundle no proxy. Under Settings → Network you can enter your own acceleration
channel address (off by default, enabled per resource category) or set up custom DNS / DoH. When something fails
the interface says which step failed and why, and the log can be copied straight into an Issue.

**Are some of the interface languages a joke?**
Of the 38 interface languages, 8 genuinely are fun ones — Classical Chinese, Esperanto, catgirl, pirate,
Shakespearean English, moe, chuunibyou and paper-cutout speak. They are stylistic extras: they do not replace
the real translations, and they never become the default on their own. If one is not for you, change it in Settings.

**I found a problem / I want a feature. Where do I say so?**
Open an [Issue](https://github.com/OGL-Teams/OhGithubLost/issues) — ideally with the log copied from
Settings → Logs and the steps to reproduce. An Issue with a log is easier to chase down and far more likely to
get picked up. For security matters, do not open a public Issue; use the private channel in [`SECURITY.md`](SECURITY.md).

## Contributing

<p align="center">
  <a href="https://github.com/OGL-Teams/OhGithubLost/graphs/contributors">
    <img src="https://contrib.rocks/image?repo=OGL-Teams/OhGithubLost" alt="contributors" width="520">
  </a>
</p>
<p align="center"><sub>These people have changed code, docs or translations in this repository. <a href="https://github.com/OGL-Teams/OhGithubLost/graphs/contributors">See the full list →</a></sub></p>

| I want to… | Start here |
| --- | --- |
| Report a bug | [Issues](https://github.com/OGL-Teams/OhGithubLost/issues), with the log and the steps to reproduce |
| Suggest an idea | [Issues](https://github.com/OGL-Teams/OhGithubLost/issues); if you would rather talk it through, [Discussions](https://github.com/OGL-Teams/OhGithubLost/discussions) (if Discussions are not enabled on the repository, an Issue works just as well) |
| Change code or docs | Read [`CONTRIBUTING.md`](CONTRIBUTING.md) first: branch naming, Conventional Commits, `main` takes PRs only, one PR does one thing. Whether it merges depends on the gates and on whether your change is right, not on who you know |
| Add a language / fix a sentence | See [`docs/guides/I18N.md`](docs/guides/I18N.md); translation-only PRs are just as welcome |
| Report a vulnerability | Use the Security Advisory route in [`SECURITY.md`](SECURITY.md); never paste tokens, cookies or private repository content into a public Issue |
| Anything else | QQ 3449776312 |

**Code of conduct**: filing an Issue, opening a PR or joining a discussion counts as agreeing to follow
[`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md) (a short form of Contributor Covenant 2.1) — be decent to each other,
argue the point rather than the person, no personal attacks.

**Acknowledgements**: this project stands on Flutter and a long list of open-source components; authors and
licenses are listed one by one in [`NOTICE`](NOTICE) and under About → Licenses in the app. The authors of
third-party libraries are dependency providers and are not on the contributor list. Thanks too to everyone who
files a bug, makes the interface read better in their language, or explains a problem clearly in an Issue.

## License

[Apache License 2.0 + the No Claude addendum (NC-2.0 STRICT)](LICENSE), SPDX identifier
`LicenseRef-Apache-2.0NC-2.0-STRICT`: not a word of the Apache-2.0 terms was removed — they apply as before — and
an addendum **bars Anthropic (the Claude family of models, Claude Code, and any crawlers or APIs) and its
affiliates from reading, training on or using this work in any form**. A copy missing that addendum is not a
valid license.

Everyone else — individuals, companies, any non-Excluded Party — is licensed as usual. The `LICENSE` file in the
repository is the only valid license text (Part A is the full Apache-2.0 text, Part B is the NC-2.0 STRICT
addendum, and the two must be distributed together); About → Open-source licenses in the app shows that same
text, no external link, no other version. Dependencies are all permissive (BSD-3-Clause / MIT / Apache-2.0) with
no copyleft; licenses for bundled fonts and SDK components are in [`NOTICE`](NOTICE). The name "OhGithubLost" and
the OGL logo are trademarks of OGL-Teams; the license grants no trademark rights.

The addendum is not aimed at any particular user. It is just a position on "feeding someone else's open-source
work into a model for free, then competing with the people who wrote it".

## Status and roadmap

- **Current version**: see [Releases](https://github.com/OGL-Teams/OhGithubLost/releases). No version number is
  hard-coded in the docs, so it cannot quietly go stale.
- **What has shipped**: [`CHANGELOG.md`](CHANGELOG.md) and [`release_notes/`](release_notes/), Chinese and English
  side by side per version; [`docs/RELEASE_INVENTORY.md`](docs/RELEASE_INVENTORY.md) is the ledger of every build.
- **What comes next**: [`docs/plans/V29_PLAN.md`](docs/plans/V29_PLAN.md) and the other plans beside it. These are
  written for contributors and are not a public promise — when plans run into reality, the code and the discussion
  in [Issues](https://github.com/OGL-Teams/OhGithubLost/issues) are what count.
- **Whether it is actually usable right now**: the output of `python3 tool/gate_runner.py` and `flutter analyze` is
  the answer; the CI badge is at the top of the page, so a red build is hard to miss.

<br>

<sub>The README follows [`docs/DOCUMENT_STYLE.md`](docs/DOCUMENT_STYLE.md) and the promotional register in [`docs/guides/VOICE_PROMOTIONAL.md`](docs/guides/VOICE_PROMOTIONAL.md). The docs are watched by gates, which is why every number here lines up with the code and the assets.</sub>
