#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 版本命名门禁：校验版本号 / 预发布 / 构建号 / tag 是否符合 `docs/VERSIONING.md`。

## 校验项
  R1 版本号语法：`MAJOR.MINOR.PATCH[-alpha.N|-beta.N|-rc.N]`，三段各 ∈ [0, 99]（MAJOR ≥ 1），
     预发布必须带序号且序号 ≥ 1（`29.0.0-beta.0`、`29.0.0-b1`、`29.0.0-beta` 均非法）。
  R2 构建号公式：`+BUILD = MAJOR*10000 + MINOR*100 + PATCH`（`pubspec.yaml` 必须满足）。
  R3 发布说明文件：`release_notes/v<版本>.md` 必须存在（预发布同样要求）。
  R4 tag 命名：`v` 前缀 + 版本号，且必须与目标版本一致（`--tag` 时比对 `--version` 或 pubspec）。
  R5 遗留 tag（`--git-tags`）：制度生效前的旧式命名只报 WARN，不失败；`--strict-legacy` 时失败。

## 用法
    python3 tool/version_format_audit.py --fatal
    python3 tool/version_format_audit.py --version 29.0.0-beta.1 --fatal
    python3 tool/version_format_audit.py --tag v29.0.0-beta.1 --fatal
    python3 tool/version_format_audit.py --git-tags
    python3 tool/version_format_audit.py --selftest
    python3 tool/version_format_audit.py --no-pubspec --version 29.0.0

## 退出码
    0 通过（含仅告警） / 1 存在问题（`--fatal` 时）或自测失败 / 2 读不到输入
"""

import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PUBSPEC = ROOT / 'pubspec.yaml'
NOTES_DIR = ROOT / 'release_notes'

# 版本名（不含 v 前缀）：三段 + 可选预发布通道与序号
VERSION_RE = re.compile(
    r'^(?P<maj>[0-9]+)\.(?P<min>[0-9]+)\.(?P<pat>[0-9]+)'
    r'(?:-(?P<ch>alpha|beta|rc)(?:\.(?P<num>[0-9]+))?)?$'
)
# 制度生效前的旧式 tag：vX.Y.Z、vX.Y.Z-beta（裸通道）、vX.Y（两段）、vX.Y.Z-ui-baseline 等
# 历史命名：以 `v<三段>` 开头、后缀不在受控通道集内者，仅在历史扫描（allow_legacy）中放行。
LEGACY_TAG_RE = re.compile(
    r'^v[0-9]+\.[0-9]+(?:\.[0-9]+)?(?:[-.][0-9A-Za-z.-]+)?$'
)
PUBSPEC_RE = re.compile(r'^version:\s*(\S+)\s*$', re.M)
CHANNELS = ('alpha', 'beta', 'rc')


def parse_version(name: str):
    """解析版本名；返回 (info, errors)。info 为 dict 或 None。"""
    errs: list[str] = []
    m = VERSION_RE.match(name)
    if not m:
        return None, ['%s：不符合 `MAJOR.MINOR.PATCH[-alpha.N|-beta.N|-rc.N]`' % name]
    maj, mnr, pat = int(m.group('maj')), int(m.group('min')), int(m.group('pat'))
    ch, num = m.group('ch'), m.group('num')
    for label, val in (('MAJOR', maj), ('MINOR', mnr), ('PATCH', pat)):
        if val > 99:
            errs.append('%s：%s=%d 超过上限 99（构建号仅三段、各两位）' % (name, label, val))
    if maj < 1:
        errs.append('%s：MAJOR 必须 ≥ 1' % name)
    ordinal = None
    if ch is not None:
        if num is None:
            errs.append('%s：预发布必须带序号（形如 `%d.%d.%d-%s.1`）' % (name, maj, mnr, pat, ch))
        else:
            ordinal = int(num)
            if ordinal < 1:
                errs.append('%s：预发布序号必须 ≥ 1（`-%s.0` 非法）' % (name, ch))
            elif ordinal > 99:
                errs.append('%s：预发布序号 %d 超过上限 99' % (name, ordinal))
    info = {
        'name': name, 'major': maj, 'minor': mnr, 'patch': pat,
        'channel': ch, 'ordinal': ordinal,
        'build': maj * 10000 + mnr * 100 + pat,
    }
    return info, errs


def read_pubspec():
    """返回 (version_name, build_or_None, errors)。"""
    if not PUBSPEC.is_file():
        return None, None, ['读不到 pubspec.yaml']
    m = PUBSPEC_RE.search(PUBSPEC.read_text(encoding='utf-8'))
    if not m:
        return None, None, ['pubspec.yaml 无 `version:` 字段']
    raw = m.group(1)
    if '+' not in raw:
        return raw, None, ['pubspec version `%s` 缺 `+BUILD`（应形如 X.Y.Z+B）' % raw]
    name, build = raw.split('+', 1)
    if not build.isdigit():
        return name, None, ['pubspec version `%s` 的构建号不是十进制整数' % raw]
    return name, int(build), []


def check_version(name: str, want_build=None, want_stable=None):
    """校验单个版本名；返回 (errs, warns)。"""
    info, errs = parse_version(name)
    warns: list[str] = []
    if info is None:
        return errs, warns
    if want_build is not None and info['build'] != want_build:
        errs.append('%s：构建号 %d ≠ 公式值 %d（MAJOR*10000 + MINOR*100 + PATCH）'
                    % (name, want_build, info['build']))
    if want_stable is not None and info['channel'] is not None:
        errs.append('%s：该位置要求正式版（不得带预发布后缀）' % name)
    return errs, warns


def check_tag(tag: str, target: str | None, allow_legacy: bool = False):
    """校验 tag 命名；返回 (errs, legacy_bool)。"""
    if not tag.startswith('v'):
        return ['tag `%s` 缺 `v` 前缀（应为 `v<版本>`）' % tag], False
    body = tag[1:]
    info, errs = parse_version(body)
    if info is None or errs:
        # 语法不合规：历史扫描允许旧式命名降级为遗留告警
        if allow_legacy and LEGACY_TAG_RE.match(tag):
            return [], True
        return errs, False
    if target is not None and body != target:
        errs.append('tag `%s` 与目标版本 `%s` 不一致' % (tag, target))
    return errs, False


def check_notes(name: str):
    """发布说明文件存在性；返回 (errs, warns)。"""
    p = NOTES_DIR / ('v%s.md' % name)
    if not NOTES_DIR.is_dir():
        return ['缺少 release_notes/ 目录'], []
    if not p.is_file():
        return ['release_notes/v%s.md 缺失（发布说明必须与版本同名）' % name], []
    return [], []


def git_tags():
    try:
        out = subprocess.run(['git', 'tag', '--list'], cwd=str(ROOT),
                             capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.SubprocessError) as exc:  # pragma: no cover
        return None, '读不到 git tag：%s' % exc
    if out.returncode != 0:
        return None, 'git tag 失败：%s' % (out.stderr or '').strip()
    return [t for t in out.stdout.split() if t], ''


SELFTEST = [
    # (版本名, 期望是否有错)
    ('29.0.0', False),
    ('29.0.0-beta.1', False),
    ('29.0.0-beta.12', False),
    ('29.0.0-alpha.1', False),
    ('29.0.1-rc.2', False),
    ('28.14.0', False),
    ('29.0.0-beta.0', True),
    ('29.0.0-beta', True),
    ('29.0.0-b1', True),
    ('29.0', True),
    ('29.0.0.1', True),
    ('29.0.0-beta.x', True),
    ('29.100.0', True),
    ('v29.0.0', True),
    ('0.9.0', True),
]
SELFTEST_TAGS = [
    # (tag, 目标版本, 期望是否有错, 期望是否遗留)
    ('v29.0.0', '29.0.0', False, False),
    ('v29.0.0-beta.1', '29.0.0-beta.1', False, False),
    ('v29.0.0-beta.1', '29.0.0', True, False),
    ('v29.0.0-beta', '29.0.0-beta', False, True),
    ('29.0.0', '29.0.0', True, False),
    ('v9.5.0', '29.0.0', True, False),
]


def selftest() -> int:
    bad = 0
    for name, want_err in SELFTEST:
        errs, _ = check_version(name)
        if bool(errs) != want_err:
            bad += 1
            print('  SELFTEST FAIL 版本 %s：期望%s错，实际 %s'
                  % (name, '' if want_err else '无', errs or '无错'))
    for tag, target, want_err, want_legacy in SELFTEST_TAGS:
        errs, legacy = check_tag(tag, target, allow_legacy=True)
        if bool(errs) != want_err or legacy != want_legacy:
            bad += 1
            print('  SELFTEST FAIL tag %s（目标 %s）：errs=%s legacy=%s'
                  % (tag, target, errs or '无', legacy))
    # 构建号公式：历史校验点
    for name, build in (('28.14.0', 281400), ('29.0.0', 290000), ('29.0.1', 290001)):
        info, _ = parse_version(name)
        if info is None or info['build'] != build:
            bad += 1
            print('  SELFTEST FAIL 构建号 %s：期望 %d，实际 %s'
                  % (name, build, None if info is None else info['build']))
    print('[version_format] 自测%s（%d 例）'
          % ('通过' if bad == 0 else '失败 %d 处' % bad,
             len(SELFTEST) + len(SELFTEST_TAGS) + 3))
    return 0 if bad == 0 else 1


def main() -> int:
    ap = argparse.ArgumentParser(description='OGL 版本命名门禁')
    ap.add_argument('--version', action='append', default=[],
                    metavar='X.Y.Z[-beta.N]',
                    help='校验一个版本名（可多次；单独给出时只查语法，不比对 pubspec）')
    ap.add_argument('--tag', action='append', default=[], metavar='vX.Y.Z',
                    help='校验一个 git tag（可多次），须与目标版本一致')
    ap.add_argument('--git-tags', action='store_true',
                    help='扫描 `git tag` 列表；旧式命名只告警')
    ap.add_argument('--strict-legacy', action='store_true',
                    help='把遗留 tag 也视为失败')
    ap.add_argument('--no-pubspec', action='store_true',
                    help='不校验 pubspec.yaml（版本号 / 构建号 / 发布说明）')
    ap.add_argument('--fatal', action='store_true', help='有问题时以退出码 1 结束')
    ap.add_argument('--selftest', action='store_true', help='运行内置自测')
    args = ap.parse_args()

    if args.selftest:
        return selftest()

    errs: list[str] = []
    warns: list[str] = []
    target: str | None = None

    for v in args.version:
        e, w = check_version(v)
        errs += e
        warns += w
        target = v

    if not args.no_pubspec:
        name, build, e = read_pubspec()
        errs += e
        if name is not None:
            e2, w2 = check_version(name, want_build=build)
            errs += e2
            warns += w2
            if build is not None and not e2:
                e3, w3 = check_notes(name)
                errs += e3
                warns += w3
            if target is None or not args.version:
                target = name

    for t in args.tag:
        e, legacy = check_tag(t, target)
        if legacy:
            warns.append('tag `%s` 为制度生效前的旧式命名，按历史保留' % t)
        errs += e

    if args.git_tags:
        tags, msg = git_tags()
        if tags is None:
            errs.append(msg)
        else:
            legacy_n = 0
            skipped = 0
            for t in tags:
                if not t.startswith('v'):
                    # 非发布 tag（辅助快照 / 归档标记）不参与版本命名校验
                    skipped += 1
                    continue
                e, legacy = check_tag(t, None, allow_legacy=True)
                if legacy:
                    legacy_n += 1
                    continue
                errs += e
            if skipped:
                warns.append('忽略非发布 tag %d 个（不以 `v` 开头，非发布命名）' % skipped)
            if legacy_n:
                line = '遗留 tag %d 个（制度生效前命名，按历史保留，不追溯）' % legacy_n
                if args.strict_legacy:
                    errs.append(line + '；`--strict-legacy` 视为失败')
                else:
                    warns.append(line)

    for w in warns:
        print('[version_format] WARN  %s' % w)
    for e in errs:
        print('[version_format] FAIL  %s' % e)
    if not errs:
        extra = '（仅告警 %d 条）' % len(warns) if warns else ''
        print('[version_format] 通过%s' % extra)
        return 0
    print('[version_format] 共 %d 处问题' % len(errs))
    return 1 if args.fatal else 0


if __name__ == '__main__':
    sys.exit(main())
