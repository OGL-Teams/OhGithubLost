#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 文档同步门禁（doc sync gate）。

## 为什么有这个门禁
仓库里代码一路在改、文档停在原地：分层边界动了 `docs/ARCHITECTURE.md` 没动、
加了门禁 `docs/guides/GATES_REFERENCE.md` 没动、改了文案 `docs/guides/I18N.md`
没动——单看每一次 CI 都是绿的，只有读文档的人被坑。这个门禁把「代码变更
必须带文档变更」变成可执行契约，并拦住「文档没补齐就发 release」。

## 两条用法
1. **变更门禁（默认）**：对 `git diff <base>...HEAD` 的文件名分类，命中
   「触发区」却没有任何「响应区」文件被改 → 失败（`--fatal` 时退出 1）。
   CI 里 PR 用 `base.sha`、push 用 `github.event.before`；本地
   `python3 tool/doc_sync_gate.py --base HEAD~1`（缺省 `origin/main` → `HEAD~1`）。
2. **发布拦截（`--release-check`）**：自**上一个正式 tag**（`vX.Y.Z`，
   预发布 tag 不算）以求代码区有改动时，目标版本的「三件套」必须齐备：
   `release_notes/v<ver>.md` + `CHANGELOG.md` 里有该版本条目 +
   `changed/_content/v<ver>.md`；缺任意一件 → 失败（`build.yml` 的 release job
   在「Checkout」之后立刻跑这一步，不通过就不创建 GitHub Release）。

## 显式豁免
commit message 或 PR 描述里写 `[docs-skip] <理由>`，理由 ≥ 10 个字（去空白后
计字符）才放行，并把理由原样打印出来；只写 `[docs-skip]` 不给理由 = 不放行。
豁免只给「确实不需要改文档」的提交（纯重构补测试、纯配置回滚等），不是日常通道。

## 退出码
    0  通过 / 显式豁免 / 无 git 历史或无法比较（**大声打印** SKIP 行后放行）
    1  --fatal 下存在违规（变更门禁未满足 / 发布三件套缺失 / 豁免理由不足）
    2  用法错误（argparse：未知参数 / 缺参数值）

## 设计取舍
* 只依赖 Python 3 标准库 + 仓库自带的 git。
* 「无法比较」（没有 git、浅克隆缺 base、新建分支 before=000…）不崩溃、也不
  静默报绿：统一打印 `⚠ SKIP` 并说明原因，退出 0（CI 里 `fetch-depth: 0`
  已经保证能比较；真到这一步说明是环境问题而不是提交问题）。
* 规则、区域都在下面常量里，改规则只改这一处；`--list` 打印规则表。
"""
from __future__ import annotations

import argparse
import fnmatch
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# ─────────────────────────── 规则常量（可配置） ───────────────────────────
# 代码区：改这里 = 产物行为可能变了。`pubspec.yaml` 只算「依赖段」
# （dependencies / dev_dependencies / dependency_overrides）——只升版本号/改描述
# 不强迫写文档，否则每次发版的 pubspec 版本行都会误伤。
CODE_AREA = ('lib/**', 'assets/**')
PUBSPEC = 'pubspec.yaml'
DEP_SECTIONS = ('dependencies', 'dev_dependencies', 'dependency_overrides')

# 文档区：能「抵消」一次代码变更的文件（改了任意一份就算同步过文档）。
DOC_AREA = ('docs/**', 'README.md', 'CHANGELOG.md', 'release_notes/**', 'changed/**')

# 纯文档提交：只改这些 → 直接放行（不需要触发任何规则，也不需要写豁免）。
DOC_ONLY = ('docs/**', '*.md', 'changed/**', 'release_notes/**')

# 门禁/CI 自身的变更也要留痕：改了门禁却不更新门禁参考表 = 下一个人查不到。
CI_AREA = ('tool/**', '.github/workflows/**')
CI_DOC = ('docs/guides/GATES_REFERENCE.md', 'docs/guides/CI_NAMING.md')

# i18n 文案：38 个语种的文案策略写在 I18N.md，改文案要同步说明或写进 CHANGELOG。
I18N_AREA = ('assets/i18n/**',)
I18N_DOC = ('docs/guides/I18N.md', 'CHANGELOG.md')

# 架构层级边界：桥接件与 kernel 是「层级契约」本身，动了必须改架构文档。
ARCH_AREA = ('lib/surface/surface_bridge.dart', 'lib/domain/domain_bridge.dart', 'lib/kernel/**')
ARCH_DOC = ('docs/ARCHITECTURE.md', 'docs/ARCHITECTURE_COM.md')

# 规则表（`--list` 直接打印；执行逻辑见 evaluate()）。
RULES = (
    {
        'id': 'code',
        'title': '代码区变更 → 必须同步文档区',
        'trigger': 'lib/** · assets/** · pubspec.yaml 依赖段',
        'require': 'docs/** · README.md · CHANGELOG.md · release_notes/** · changed/**（任一份）',
        'why': '代码行为变了而文档没变，读文档的人拿到的就是过期事实；'
               '至少要在文档区留一处同步痕迹（改哪份由作者判断）。',
    },
    {
        'id': 'ci',
        'title': '门禁/CI 变更 → 必须同步门禁参考文档',
        'trigger': 'tool/** · .github/workflows/**',
        'require': 'docs/guides/GATES_REFERENCE.md 或 docs/guides/CI_NAMING.md',
        'why': '新增/改动门禁却不登记参考表，等于门禁对读者不存在；'
               '命名与落点变化必须落到 CI_NAMING。',
    },
    {
        'id': 'i18n',
        'title': 'i18n 文案变更 → 必须同步 I18N 指南或 CHANGELOG',
        'trigger': 'assets/i18n/**',
        'require': 'docs/guides/I18N.md 或 CHANGELOG.md',
        'why': '文案键/语种策略的变动要么写进 I18N 指南（长期事实），'
               '要么写进 CHANGELOG（版本事实）。',
    },
    {
        'id': 'arch',
        'title': '架构层级边界变更 → 必须同步架构文档',
        'trigger': 'lib/surface/surface_bridge.dart · lib/domain/domain_bridge.dart · lib/kernel/**',
        'require': 'docs/ARCHITECTURE.md 或 docs/ARCHITECTURE_COM.md',
        'why': '桥接面与 kernel 是层级契约的物理载体，改动即契约改动，'
               '架构文档必须同步，否则分层审计与文档互相矛盾。',
    },
)

# `[docs-skip] <理由>`：理由是「去空白后的字符数」≥ 10。
SKIP_MARK = re.compile(r'\[docs-skip\][:：\-—]?\s*([^\n]*)')
SKIP_MIN_CHARS = 10
# 豁免文本来源：commit message（base..head 的全部提交）+ PR 描述（CI 经环境变量传入）。
SKIP_ENV_KEYS = ('PR_BODY', 'PR_DESCRIPTION', 'DOC_SKIP_TEXT')

STABLE_TAG_RE = re.compile(r'^v\d+(?:\.\d+)*$')
ZERO_SHA_RE = re.compile(r'^0+$')


# ─────────────────────────── 基础工具 ───────────────────────────
def git(args: list[str], root: Path, timeout: int = 120) -> tuple[int, str, str]:
    """跑一条 git；返回 (rc, stdout, stderr)。git 不存在/超时都收敛成非 0。"""
    try:
        p = subprocess.run(['git', *args], cwd=str(root), capture_output=True,
                           text=True, timeout=timeout)
    except FileNotFoundError:
        return 127, '', 'git 命令不存在'
    except subprocess.TimeoutExpired:
        return 124, '', 'git 超时（%ss）' % timeout
    return p.returncode, (p.stdout or '').strip(), (p.stderr or '').strip()


def hit(rel: str, pat: str) -> bool:
    """路径是否命中模式。`dir/**` 递归；无斜杠的裸名只匹配仓库根；`*.md` 匹配任意层。"""
    rel = rel.replace('\\', '/')
    while rel.startswith('./'):
        rel = rel[2:]
    if pat.endswith('/**'):
        base = pat[:-3]
        return rel == base or rel.startswith(base + '/')
    if '/' not in pat and not pat.startswith('*'):
        return rel == pat
    if pat.startswith('*') and '/' not in pat:      # '*.md'：任意目录深度
        return fnmatch.fnmatchcase(rel.rsplit('/', 1)[-1], pat)
    return fnmatch.fnmatchcase(rel, pat)


def hit_any(rel: str, patterns) -> bool:
    return any(hit(rel, p) for p in patterns)


# ─────────────────────────── git 范围解析 ───────────────────────────
def resolve_base(root: Path, explicit: str | None) -> str:
    """显式 --base 优先；缺省 origin/main（存在的话）→ HEAD~1；都没有 → 空。"""
    if explicit is not None:
        return explicit.strip()
    if git(['rev-parse', '--verify', '--quiet', 'origin/main'], root)[0] == 0:
        return 'origin/main'
    if git(['rev-parse', '--verify', '--quiet', 'HEAD~1'], root)[0] == 0:
        return 'HEAD~1'
    return ''


def changed_files(root: Path, base: str, head: str) -> tuple[list[str] | None, str]:
    """`git diff --name-only base...head`（无 merge-base 时退回两点比较）。"""
    rc, out, err = git(['diff', '--name-only', '%s...%s' % (base, head)], root)
    if rc != 0:
        rc, out, err = git(['diff', '--name-only', base, head], root)
    if rc != 0:
        return None, err
    files = [l.strip() for l in out.splitlines() if l.strip()]
    # 两点比较拿不到重命名目标时补一遍重命名/新增的路径（--name-only 已含新路径）。
    return files, ''


def worktree_files(root: Path) -> list[str]:
    """未提交的改动 + 未跟踪文件（本地 `--include-worktree` 用）。"""
    out: list[str] = []
    for args in (['diff', '--name-only'], ['diff', '--name-only', '--cached'],
                 ['ls-files', '--others', '--exclude-standard']):
        rc, txt, _ = git(args, root)
        if rc == 0:
            out.extend(l.strip() for l in txt.splitlines() if l.strip())
    return out


def _dep_line_numbers(pubspec_text: str) -> set[int]:
    """pubspec 文本里落在依赖段（含段头自身）的行号集合（1 基）。"""
    lines = set()
    section = ''
    for no, line in enumerate(pubspec_text.splitlines(), 1):
        if line and not line[0].isspace() and not line.startswith('#'):
            m = re.match(r'^([A-Za-z_][\w-]*)\s*:', line)
            if m:
                section = m.group(1)
        if section in DEP_SECTIONS:
            lines.add(no)
    return lines


def pubspec_deps_changed(root: Path, base: str, head: str) -> tuple[bool, str]:
    """pubspec.yaml 的**依赖段**是否被改过。返回 (是否命中, 说明)。"""
    rc, out, err = git(['diff', '-U0', '%s...%s' % (base, head), '--', PUBSPEC], root)
    if rc != 0:
        rc, out, err = git(['diff', '-U0', base, head, '--', PUBSPEC], root)
    if rc != 0:
        return False, 'pubspec 差异不可读：%s' % err
    if not out.strip():
        return False, ''
    # 新侧行号范围：@@ -a,b +c,d @@；d=0 表示纯删除（取 c 与 c+1 作邻位）。
    touched: set[int] = set()
    for m in re.finditer(r'^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@', out, re.M):
        start = int(m.group(1))
        count = int(m.group(2)) if m.group(2) is not None else 1
        if count == 0:
            touched.update({max(1, start), start + 1})
        else:
            touched.update(range(start, start + count))
    txt = ''
    rc2, show, _ = git(['show', '%s:%s' % (head, PUBSPEC)], root)
    if rc2 == 0:
        txt = show
    elif (root / PUBSPEC).exists():
        txt = (root / PUBSPEC).read_text(encoding='utf-8', errors='replace')
    else:
        return True, 'pubspec.yaml 不可读，保守按「依赖段已改」处理'
    dep_lines = _dep_line_numbers(txt)
    if not dep_lines:
        return True, 'pubspec.yaml 依赖段解析不到，保守按「依赖段已改」处理'
    if touched & dep_lines:
        return True, 'pubspec.yaml 依赖段有改动（行 %s）' % ','.join(
            str(x) for x in sorted(touched & dep_lines)[:6])
    return False, ''


# ─────────────────────────── 豁免 ───────────────────────────
def collect_skip_texts(root: Path, base: str, head: str) -> list[tuple[str, str]]:
    """收集豁免文本：[(来源, 文本)]——PR 描述（环境变量）+ base..head 的 commit message。"""
    texts: list[tuple[str, str]] = []
    for key in SKIP_ENV_KEYS:
        val = os.environ.get(key, '')
        if val and '[docs-skip]' in val:
            texts.append(('环境变量 %s（PR 描述）' % key, val))
    if base:
        rc, out, _ = git(['log', '--format=%H%x01%B%x02', '%s..%s' % (base, head)], root)
        if rc == 0:
            for chunk in out.split('\x02'):
                if '\x01' not in chunk:
                    continue
                sha, body = chunk.split('\x01', 1)
                sha = sha.strip()
                if '[docs-skip]' in body:
                    texts.append(('commit %s' % sha[:12], body))
    return texts


def find_exemption(texts: list[tuple[str, str]]) -> tuple[str | None, str | None]:
    """返回 (有效理由, 不足 10 字的理由)。有效理由优先。"""
    short = None
    for source, text in texts:
        for m in SKIP_MARK.finditer(text):
            reason = m.group(1).strip()
            n = len(re.sub(r'\s', '', reason))
            if n >= SKIP_MIN_CHARS:
                return '%s｜%s' % (source, reason), short
            short = '%s｜理由「%s」只有 %d 字（要求 ≥ %d 字）' % (source, reason, n, SKIP_MIN_CHARS)
    return None, short


# ─────────────────────────── 变更门禁 ───────────────────────────
def evaluate(root: Path, files: list[str], base: str, head: str) -> list[dict]:
    """逐条规则求值，返回报告 [{id, title, triggers, violated, missing_text}]。"""
    reports: list[dict] = []

    def add(rule_id: str, triggers: list[str], ok: bool, need: str, extra: str = ''):
        rule = next(r for r in RULES if r['id'] == rule_id)
        reports.append({
            'id': rule_id,
            'title': rule['title'],
            'triggers': triggers,
            'violated': bool(triggers) and not ok,
            'need': need,
            'extra': extra,
        })

    has = lambda pats: [f for f in files if hit_any(f, pats)]  # noqa: E731

    # 1) code：lib/** · assets/** · pubspec 依赖段
    trig = has(CODE_AREA)
    dep_hit, dep_why = pubspec_deps_changed(root, base, head)
    if dep_hit:
        trig.append(PUBSPEC + '（依赖段）')
    add('code', trig, bool(has(DOC_AREA)), 'docs/** 或 README.md 或 CHANGELOG.md 或 release_notes/** 或 changed/**',
        dep_why)

    # 2) ci：tool/** · .github/workflows/**
    trig = has(CI_AREA)
    add('ci', trig, bool(has(CI_DOC)), 'docs/guides/GATES_REFERENCE.md 或 docs/guides/CI_NAMING.md')

    # 3) i18n：assets/i18n/**
    trig = has(I18N_AREA)
    add('i18n', trig, bool(has(I18N_DOC)), 'docs/guides/I18N.md 或 CHANGELOG.md')

    # 4) arch：桥接件 + kernel
    trig = has(ARCH_AREA)
    add('arch', trig, bool(has(ARCH_DOC)), 'docs/ARCHITECTURE.md 或 docs/ARCHITECTURE_COM.md')
    return reports


def cmd_change_gate(args, root: Path) -> int:
    base = resolve_base(root, args.base)
    head = args.head or 'HEAD'
    if args.base is not None and not base:
        # ★ CI 的 workflow_dispatch 事件既没有 pull_request.base.sha 也没有
        #   event.before，ci.yml 传进来的是空串 —— 没有可比基线就是「跳过并
        #   说明理由」，不能当成用法错误把 job 弄红（也不能悄悄报绿）。
        print('⚠ SKIP 未提供变更基线（--base 为空：workflow_dispatch 等事件没有可比基线）。')
        print('        PR 取 pull_request.base.sha、push 取 event.before；本地用 --base HEAD~1。')
        return 0
    if not base:
        print('⚠ SKIP 无法确定变更基线：仓库没有 origin/main 也没有 HEAD~1（单提交仓库或未 clone 历史）。')
        print('        提示：本地用 `--base <ref>` 指定基线（如 `--base HEAD~1`）。')
        return 0
    if ZERO_SHA_RE.match(base):
        print('⚠ SKIP 基线是全零 SHA（%s）= 新建分支/首次推送，没有可比的上一状态。' % base)
        return 0

    files, err = changed_files(root, base, head)
    if files is None:
        print('⚠ SKIP 无法比较 %s...%s：%s' % (base, head, err or '未知错误'))
        print('        提示：浅克隆缺历史时先 `git fetch --unshallow`（CI 用 fetch-depth: 0）。')
        return 0
    if args.include_worktree:
        files = sorted(set(files) | set(worktree_files(root)))

    print('[doc_sync_gate] 变更范围：%s...%s → %d 个文件' % (base, head, len(files)))
    if not files:
        print('✅ 无文件变更：无需文档同步。')
        return 0

    # 纯文档提交：直接放行（不触发任何规则）
    if all(hit_any(f, DOC_ONLY) for f in files):
        print('✅ 纯文档提交（%d 个文件都在 docs/** · *.md · changed/** · release_notes/**）：放行。' % len(files))
        return 0

    # 显式豁免：commit message / PR 描述里的 `[docs-skip] <理由>`
    good, short = find_exemption(collect_skip_texts(root, base, head))
    if good:
        print('✅ 显式豁免（[docs-skip]）：%s' % good)
        return 0

    reports = evaluate(root, files, base, head)
    violated = [r for r in reports if r['violated']]
    for r in reports:
        if not r['triggers']:
            print('  · %-4s 未触发' % r['id'])
        elif r['violated']:
            print('  ✗ %-4s 触发 %d 项，但未满足要求：需要改 %s' % (r['id'], len(r['triggers']), r['need']))
            for t in r['triggers'][:8]:
                print('        · %s' % t)
            if r['extra']:
                print('        · %s' % r['extra'])
        else:
            print('  ✓ %-4s 触发 %d 项，已有对应文档变更（%s）' % (r['id'], len(r['triggers']), r['need']))

    if violated:
        print('\n❌ 文档同步门禁失败：%d 条规则未满足。' % len(violated))
        print('   修法（任选）：① 补对应文档区的变更；② 若确实无需改文档，'
              '在 commit message 或 PR 描述里写 `[docs-skip] <理由（≥%d 字）>`。' % SKIP_MIN_CHARS)
        if short:
            print('   注意：找到了 [docs-skip] 但%s → 不放行。' % short)
        if args.fatal:
            return 1
        print('   （未带 --fatal：仅报告，退出 0）')
        return 0

    print('\n✅ 文档同步门禁通过：触发的规则都有对应文档变更。')
    return 0


# ─────────────────────────── 发布拦截 ───────────────────────────
def norm_version(v: str) -> str:
    v = (v or '').strip()
    if v.startswith('v') or v.startswith('V'):
        v = v[1:]
    return v.split('+')[0].strip()


def pubspec_version(root: Path) -> str:
    p = root / 'pubspec.yaml'
    if not p.exists():
        return ''
    m = re.search(r'^version:\s*([0-9][0-9A-Za-z.+-]*)', p.read_text(encoding='utf-8'), re.M)
    return norm_version(m.group(1)) if m else ''


def official_tags(root: Path) -> tuple[list[str] | None, str]:
    """正式版 tag（`vX.Y.Z`，排除 beta/alpha/rc），版本倒序、且必须是 HEAD 祖先。"""
    rc, out, err = git(['tag', '--list', 'v*', '--sort=-v:refname'], root)
    if rc != 0:
        return None, err
    tags = []
    for t in out.splitlines():
        t = t.strip()
        if not STABLE_TAG_RE.match(t):
            continue
        if git(['merge-base', '--is-ancestor', t, 'HEAD'], root)[0] != 0:
            continue
        tags.append(t)
    return tags, ''


def changelog_has(root: Path, ver: str) -> bool:
    p = root / 'CHANGELOG.md'
    if not p.exists():
        return False
    pat = re.compile(r'^#{1,4}\s*(?:\[)?v?' + re.escape(ver) + r'(?![\d.])', re.M)
    return bool(pat.search(p.read_text(encoding='utf-8', errors='replace')))


def cmd_release_check(args, root: Path) -> int:
    """自上一个正式 tag 以来代码区有改动 → 目标版本必须有三件套。"""
    ver = norm_version(args.version or os.environ.get('VN', '') or os.environ.get('VERSION_NAME', '')
                       or pubspec_version(root))
    channel = (os.environ.get('CH', '') or args.channel or 'stable').strip().lower()
    if not ver:
        print('⚠ SKIP 目标版本无法确定（--version / $VN / pubspec version 都读不到）。')
        return 0
    print('[doc_sync_gate] 发布拦截：目标版本 v%s（通道 %s）' % (ver, channel))

    tags, err = official_tags(root)
    if tags is None:
        print('⚠ SKIP 无法读取 git tag（%s）：发布拦截需要 tag 历史，CI 里用 fetch-depth: 0。' % (err or '未知错误'))
        return 0
    prev = next((t for t in tags if t != 'v' + ver), '')
    if not prev:
        print('⚠ SKIP 找不到上一个正式 tag（现有正式 tag：%s）。无基线可比 → 不拦。'
              % (', '.join(tags[:5]) or '无'))
        return 0
    print('   上一个正式 tag：%s → 比较 %s..HEAD' % (prev, prev))

    files, err = changed_files(root, prev, 'HEAD')
    if files is None:
        print('⚠ SKIP 无法比较 %s..HEAD：%s' % (prev, err or '未知错误'))
        return 0

    code_hits = [f for f in files if hit_any(f, CODE_AREA)]
    dep_hit, dep_why = pubspec_deps_changed(root, prev, 'HEAD')
    if dep_hit:
        code_hits.append(PUBSPEC + '（依赖段）')

    if not code_hits:
        print('✅ 自 %s 以来代码区无改动（%d 个文件全是文档/门禁类）：无需发布三件套，放行。'
              % (prev, len(files)))
        return 0

    print('   自 %s 以来代码区改动 %d 项（例：%s）→ 目标版本必须齐备三件套：'
          % (prev, len(code_hits), ', '.join(code_hits[:3])))
    if dep_why:
        print('        · %s' % dep_why)

    problems: list[str] = []
    # ① release_notes/v<ver>.md（预发布通道额外接受 v<ver>-<channel>.md，与 build.yml 的正文来源一致）
    notes = root / 'release_notes' / ('v%s.md' % ver)
    notes_alt = root / 'release_notes' / ('v%s-%s.md' % (ver, channel)) if channel != 'stable' else None
    if notes.exists():
        print('   ✓ ① release_notes/v%s.md' % ver)
    elif notes_alt is not None and notes_alt.exists():
        print('   ✓ ① release_notes/v%s-%s.md（预发布通道）' % (ver, channel))
    else:
        problems.append('缺 release_notes/v%s.md（发布说明的正规来源，Release 正文靠它）' % ver)

    # ② CHANGELOG.md 里有该版本条目（标题形如 `## 29.0.0（2027-01-01）`，无 v 前缀）
    if changelog_has(root, ver):
        print('   ✓ ② CHANGELOG.md 有 %s 条目' % ver)
    else:
        problems.append('CHANGELOG.md 没有 v%s 的版本条目（`## %s（日期）`）' % (ver, ver))

    # ③ changed/_content/v<ver>.md（仓库变更日志正文）
    content = root / 'changed' / '_content' / ('v%s.md' % ver)
    if content.exists():
        print('   ✓ ③ changed/_content/v%s.md' % ver)
    else:
        problems.append('缺 changed/_content/v%s.md（变更日志正文，站点靠它生成文章）' % ver)

    if problems:
        print('\n❌ 发布拦截：代码已改但文档没补齐，拒绝发布 v%s。' % ver)
        for i, p in enumerate(problems, 1):
            print('   %d. %s' % (i, p))
        print('   三件套齐备后才允许创建 Release（build.yml release job 的第一步就是本检查）。')
        if args.fatal:
            return 1
        print('   （未带 --fatal：仅报告，退出 0）')
        return 0
    print('\n✅ 发布三件套齐备：放行 v%s。' % ver)
    return 0


# ─────────────────────────── --list ───────────────────────────
def cmd_list() -> int:
    print('文档同步门禁规则表（tool/doc_sync_gate.py）')
    print('=' * 78)
    for i, r in enumerate(RULES, 1):
        print('%d. [%s] %s' % (i, r['id'], r['title']))
        print('   触发：%s' % r['trigger'])
        print('   要求：%s' % r['require'])
        print('   理由：%s' % r['why'])
    print('-' * 78)
    print('放行条件：')
    print('  · 纯文档提交（只改 %s）→ 放行。' % ' · '.join(DOC_ONLY))
    print('  · 显式豁免：commit message / PR 描述写 `[docs-skip] <理由>`，理由去空白后 ≥ %d 字 → 放行并打印理由。'
          % SKIP_MIN_CHARS)
    print('  · 无 git 历史 / 浅克隆缺 base / 全零 base → 打印 ⚠ SKIP 后退出 0（不误报、不崩溃）。')
    print('发布拦截（--release-check）：自上一个正式 tag（vX.Y.Z，预发布不算）以来代码区有改动 → 必须齐备')
    print('  release_notes/v<ver>.md + CHANGELOG.md 的 <ver> 条目 + changed/_content/v<ver>.md。')
    print('=' * 78)
    print('用法：python3 tool/doc_sync_gate.py --base <ref> [--fatal] [--include-worktree]')
    print('      python3 tool/doc_sync_gate.py --release-check [--version X.Y.Z] [--fatal]')
    print('      python3 tool/doc_sync_gate.py --list')
    return 0


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(
        description='OGL 文档同步门禁：代码变了文档没变 → 不许合并；文档没补齐 → 不许发 release')
    ap.add_argument('--base', default=None,
                    help='比较基线（CI：PR 用 base.sha / push 用 before；本地缺省 origin/main → HEAD~1）')
    ap.add_argument('--head', default='HEAD', help='比较终点（缺省 HEAD）')
    ap.add_argument('--fatal', action='store_true', help='有违规时退出 1（CI 用）')
    ap.add_argument('--list', action='store_true', help='打印规则表后退出')
    ap.add_argument('--release-check', action='store_true',
                    help='发布拦截模式：自上一个正式 tag 以来代码区有改动则要求发布三件套')
    ap.add_argument('--version', default='', help='发布拦截的目标版本（缺省 $VN → pubspec version）')
    ap.add_argument('--channel', default='', help='发布通道（缺省 $CH → stable）')
    ap.add_argument('--include-worktree', action='store_true',
                    help='本地：把未提交改动与未跟踪文件也算进变更范围')
    ap.add_argument('--root', default=str(ROOT), help='仓库根（缺省脚本所在仓库；测试用）')
    args = ap.parse_args(argv)

    if args.list:
        return cmd_list()
    root = Path(args.root).resolve()
    if not (root / '.git').exists() and git(['rev-parse', '--git-dir'], root)[0] != 0:
        if args.release_check:
            print('⚠ SKIP %s 不是 git 仓库：无法比较 tag/历史，发布拦截跳过。' % root)
            return 0
        print('⚠ SKIP %s 不是 git 仓库（没有 .git）：无法确定变更范围，跳过（不崩溃也不误报）。' % root)
        print('        提示：本地在仓库根运行，或用 --base <ref> 指定基线。')
        return 0

    if args.release_check:
        return cmd_release_check(args, root)
    return cmd_change_gate(args, root)


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
