#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · README 事实门禁：宣发文案必须与代码/资源一致。

  R1 语言数量：README / README-en 的 "N 种界面语言" 与 badge `i18n-N` 必须等于
     `assets/i18n` 的语言目录数（与 `OgLI18n.locales` 一致，i18n_scan 已守）。
  R2 禁止未完成占位：README 中不得出现 "截图待补" / "Screenshots pending"。
  R3 版本号：README 若声明 Flutter 版本，必须与 CI 的 FLUTTER_VERSION 一致。
"""
import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def locales_count():
    return len([d for d in (ROOT / 'assets' / 'i18n').iterdir() if d.is_dir()])


def ci_flutter():
    for name in ('ci.yml', 'build.yml'):
        p = ROOT / '.github' / 'workflows' / name
        if not p.exists():
            continue
        m = re.search(r"FLUTTER_VERSION:\s*'([^']+)'", p.read_text(encoding='utf-8'))
        if m:
            return m.group(1)
        m = re.search(r"flutter-version:\s*'([^']+)'", p.read_text(encoding='utf-8'))
        if m:
            return m.group(1)
    return None


def scan():
    errs = []
    n = locales_count()
    flutter = ci_flutter()
    for name in ('README.md', 'README-en.md'):
        p = ROOT / name
        if not p.exists():
            continue
        s = p.read_text(encoding='utf-8')
        for m in re.finditer(r'i18n-(\d+)%20languages', s):
            if int(m.group(1)) != n:
                errs.append('%s badge 写 %s 种语言，实际 %d' % (name, m.group(1), n))
        for m in re.finditer(r'(\d+)\s*(?:种界面语言|interface languages)', s):
            if int(m.group(1)) != n:
                errs.append('%s 正文写 %s 种语言，实际 %d' % (name, m.group(1), n))
        if '截图待补' in s or 'Screenshots pending' in s:
            errs.append('%s 含未完成占位（截图待补）' % name)
        if flutter:
            for m in re.finditer(r'Flutter\s*\*\*([0-9][^*]+)\*\*|Flutter\s+\*\*([0-9][^*]+)\*\*', s):
                v = (m.group(1) or m.group(2)).strip()
                if v != flutter:
                    errs.append('%s 写 Flutter %s，CI 用 %s' % (name, v, flutter))
    return n, flutter, errs


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--fatal', action='store_true')
    args = ap.parse_args()
    n, flutter, errs = scan()
    print('README 事实审计：语言 %d 种，CI Flutter %s' % (n, flutter or '?'))
    for e in errs:
        print('  FAIL', e)
    if not errs:
        print('README 事实一致 ✅')
        return 0
    return 1 if args.fatal else 0


if __name__ == '__main__':
    sys.exit(main())
