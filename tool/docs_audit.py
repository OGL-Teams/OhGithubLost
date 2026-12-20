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
