#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 文档规整门禁：防止主仓继续堆积一次性考古层。

  R1 `docs/archive` + `docs/audits` + `docs/plans` 文件数超过上限即提示
     （QUALITY_STANDARD §56：一次性规划落地后移除，不留考古层）。
  R2 主仓规范文档的「对应版本」必须与 pubspec 版本一致（版本戳漂移）。
  R3 文档内引用的本地相对链接必须真实存在（防死链）。

默认只报告；`--fatal` 时 R2/R3 失败。
"""
import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / 'docs'
ARCHIVE_DIRS = ('archive', 'audits', 'plans')
ARCHIVE_LIMIT = 60


def pubspec_version():
    m = re.search(r'^version:\s*([0-9.]+)', (ROOT / 'pubspec.yaml').read_text(encoding='utf-8'), re.M)
    return m.group(1) if m else None


def scan():
    notes, errs = [], []
    n_arch = sum(len(list((DOCS / d).rglob('*'))) for d in ARCHIVE_DIRS if (DOCS / d).exists())
    if n_arch > ARCHIVE_LIMIT:
        notes.append('docs/{%s} 共 %d 项，超过提醒线 %d（§56：一次性文档应迁出）'
                     % (','.join(ARCHIVE_DIRS), n_arch, ARCHIVE_LIMIT))

    ver = pubspec_version()
    # ★ 审计 audit15 批5 #24：当前 pubspec 版本必须有 release_notes —— 缺文件时
    #   发布 job 只会 warning 退回自动模板，Release 页就成了信息量最少的兜底稿。
    #   （同处只校验「releases.json 的 tag 都有 release_notes」这一个方向。）
    if ver is not None and not (ROOT / 'release_notes' / ('v%s.md' % ver)).exists():
        errs.append('release_notes/v%s.md 缺失（pubspec 版本 %s 没有发布说明）' % (ver, ver))
    for name in ('ARCHITECTURE.md', 'QUALITY_STANDARD.md', 'SURFACE_LAYERING.md',
                 'DESIGN_CONSTITUTION.md'):
        p = DOCS / name
        if not p.exists() or ver is None:
            continue
        s = p.read_text(encoding='utf-8')
        m = re.search(r'对应版本[^v\n]*v([0-9]+\.[0-9]+\.[0-9]+)', s)
        if m and m.group(1) != ver:
            errs.append('%s 版本戳 v%s ≠ pubspec v%s' % (p.name, m.group(1), ver))

    link = re.compile(r'\]\((?!https?:|#|mailto:)([^)\n]+\.md)(?:#[^)]*)?\)')
    # ★ v28 Q10：guides 必须有版本戳（存在性）；release_notes 标题/版本号要与文件名一致、
    #   且每个正式（非 -alpha/-beta/-rc）发布 tag 都要有对应说明文件。
    for gp in sorted((DOCS / 'guides').glob('*.md')) if (DOCS / 'guides').exists() else []:
        if '对应版本' not in gp.read_text(encoding='utf-8'):
            errs.append('guides/%s 缺少「对应版本 / Version」戳' % gp.name)

    notes_dir = ROOT / 'release_notes'
    if notes_dir.exists():
        prerelease = re.compile(r'-(alpha|beta|rc|pre)')
        for rp in sorted(notes_dir.glob('v*.md')):
            if rp.name == 'README.md' or prerelease.search(rp.stem):
                continue
            m = re.match(r'^v(\d+\.\d+(?:\.\d+)?)\.md$', rp.name)
            if not m:
                errs.append('release_notes/%s 文件名不是 vX.Y.Z.md' % rp.name)
                continue
            first = rp.read_text(encoding='utf-8').split('\n', 1)[0]
            if m.group(1) not in first:
                errs.append('release_notes/%s 标题未写版本号 %s' % (rp.name, m.group(1)))
            for i, line in enumerate(rp.read_text(encoding='utf-8').split('\n'), 1):
                for lm in link.finditer(line):
                    target = (rp.parent / lm.group(1)).resolve()
                    if not target.exists():
                        errs.append('release_notes/%s:%d 死链 %s' % (rp.name, i, lm.group(1)))
        rels_path = ROOT / 'changed' / 'releases.json'
        if rels_path.exists():
            import json as _json
            rels = _json.loads(rels_path.read_text(encoding='utf-8'))
            if isinstance(rels, dict):
                for tag in rels:
                    if not (isinstance(tag, str) and tag.startswith('v')) or prerelease.search(tag):
                        continue
                    if not (notes_dir / ('%s.md' % tag)).exists():
                        errs.append('release_notes 缺 %s.md（changed/releases.json 有该 tag）' % tag)
                # ★ 台账方向 #24：releases.json 的最大正式 tag 落后 pubspec 时只提示
                #   （台账靠 refresh_releases.py 在有 token 时刷新，离线重生成会失真）。
                if ver is not None:
                    def _key(t: str):
                        m = re.match(r'^v(\d+(?:\.\d+)*)$', t)
                        return tuple(int(x) for x in m.group(1).split('.')) if m else None
                    stable = [k for k in rels if _key(k)]
                    if stable:
                        newest = max(stable, key=_key)
                        if _key(newest) < _key('v' + ver):
                            notes.append('台账待同步：changed/releases.json 最新正式版 %s 落后 pubspec v%s'
                                         % (newest, ver))

    for p in DOCS.rglob('*.md'):
        if any(part in ARCHIVE_DIRS for part in p.parts):
            continue
        for i, line in enumerate(p.read_text(encoding='utf-8').split('\n'), 1):
            for m in link.finditer(line):
                target = (p.parent / m.group(1)).resolve()
                if not target.exists():
                    errs.append('%s:%d 死链 %s' % (p.relative_to(ROOT), i, m.group(1)))
    return n_arch, notes, errs


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--fatal', action='store_true')
    args = ap.parse_args()
    n_arch, notes, errs = scan()
    print('文档规整审计：考古层 %d 项；问题 %d 处' % (n_arch, len(notes) + len(errs)))
    for x in notes:
        print('  NOTE', x)
    for x in errs:
        print('  FAIL', x)
    if not errs:
        print('文档规整通过（考古层提醒不阻塞）✅')
        return 0
    return 1 if args.fatal else 0


if __name__ == '__main__':
    sys.exit(main())
