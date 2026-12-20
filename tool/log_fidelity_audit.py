#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 日志保真门禁：用户看到人话，日志必须留下原始异常。

检测两类反模式：
  R1 `catch (e)` 块里，若把 `e` 直接拼进 `_t(...)` 的用户文案（未经 ogLUserError），
     说明原始异常既没进日志、又漏给了用户（`ux_copy_audit` 也拦，这里双保险）。
  R2 `catch (_) {}` 空体且前后 6 行无任何 `OgLAppLog` / `_notifier` / `log`，
     视为静默吞异常，仅提示（部分 best-effort 合理，不 fatal）。

本门禁默认只报告；`--fatal` 时 R1 失败。
"""
import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LIB = ROOT / 'lib'
RAW = re.compile(r"\{\s*'error'\s*:\s*(?<![\w.])([A-Za-z_]\w*)(?![\w.])\s*\}")


def scan():
    r1, r2 = [], []
    for p in sorted(LIB.rglob('*.dart')):
        rel = str(p.relative_to(ROOT)).replace('\\', '/')
        if rel.endswith('error_presenter.dart'):
            continue
        lines = p.read_text(encoding='utf-8').split('\n')
        for i, line in enumerate(lines):
            for m in RAW.finditer(line):
                val = m.group(1)
                if val == 'ogLUserError' or val.startswith('_') or '.' in val:
                    continue
                # 已人话化的局部变量（surface 侧命名约定）
                if val in ('shownMsg', 'shownErr', 'errorMsg'):
                    continue
                r1.append((rel, i + 1, val))
            if re.search(r'catch\s*\(\s*_\s*\)\s*\{\s*\}', line):
                lo, hi = max(0, i - 6), min(len(lines), i + 7)
                block = '\n'.join(lines[lo:hi])
                if not re.search(r'OgLAppLog|_notifier|\.notify|log\(', block):
                    r2.append((rel, i + 1))
    return r1, r2


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--fatal', action='store_true')
    args = ap.parse_args()
    r1, r2 = scan()
    print('日志保真审计：原始异常直出 %d 处；静默空 catch %d 处' % (len(r1), len(r2)))
    for rel, ln, val in r1:
        print('  FAIL %s:%d  {%s}' % (rel, ln, val))
    for rel, ln in r2:
        print('  NOTE %s:%d  空 catch 且附近无日志（确认是否合理）' % (rel, ln))
    if not r1:
        print('日志保真通过：用户异常均经 ogLUserError ✅')
        return 0
    return 1 if args.fatal else 0


if __name__ == '__main__':
    sys.exit(main())
