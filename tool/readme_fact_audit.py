#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · README 事实门禁：宣发文案必须与代码/资源一致。

  R1 语言数量：README / README-en 的 "N 种界面语言" 与 badge `i18n-N` 必须等于
     `assets/i18n` 的语言目录数（与 `OgLI18n.locales` 一致，i18n_scan 已守）。
  R2 禁止未完成占位：README 中不得出现 "截图待补" / "Screenshots pending"。
  R3 版本号：README 若声明 Flutter 版本，必须与 CI 的 FLUTTER_VERSION 一致；
     且**全部** `.github/workflows/*.yml` 声明的 Flutter 版本必须彼此一致
     （★ 审计 audit15 批5 #22：此前只取 ci.yml/build.yml 里第一个匹配，
     build/web/release-verify 之间的版本漂移无人校验）。
"""
import argparse
import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WF = ROOT / '.github' / 'workflows'
# 版本声明的两种写法：顶层 env `FLUTTER_VERSION: 'x'` 与
# `flutter-version: 'x'`（后者写 `${{ env.FLUTTER_VERSION }}` 时不算声明）。
FLUTTER_DECL = (
    re.compile(r"FLUTTER_VERSION:\s*'([^']+)'"),
    re.compile(r"flutter-version:\s*'([^']+)'"),
)


def locales_count():
    return len([d for d in (ROOT / 'assets' / 'i18n').iterdir() if d.is_dir()])


def ci_flutter():
    """返回 (version, errs)：跨 workflow 收集 Flutter 版本并断言一致。"""
    found: list[tuple[str, str]] = []
    for p in sorted(WF.glob('*.yml')) if WF.exists() else []:
        text = p.read_text(encoding='utf-8')
        for rx in FLUTTER_DECL:
            for m in rx.finditer(text):
                found.append((p.name, m.group(1)))
    if not found:
        return None, ['未在 .github/workflows/*.yml 找到 Flutter 版本声明（FLUTTER_VERSION / flutter-version）']
    versions = {v for _, v in found}
    if len(versions) > 1:
        detail = ', '.join('%s=%s' % (n, v) for n, v in found)
        return (Counter(v for _, v in found).most_common(1)[0][0],
                ['workflow 间 Flutter 版本不一致（升版必须全部同步）：' + detail])
    return versions.pop(), []


def scan():
    errs = []
    n = locales_count()
    flutter, wf_errs = ci_flutter()
    errs.extend(wf_errs)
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
