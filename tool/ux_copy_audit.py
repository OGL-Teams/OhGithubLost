#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 用户文案门禁：禁止把原始异常直接插进用户可见文案。

规则
  R1 `_t(..., {'error': X})` 中 X 必须是 `ogLUserError(...)` 调用，
     不允许裸变量（`error` / `e` / `ex` …）——裸变量会被 `'$v'` 渲染成
     `GhAuthException(401): …` 这类技术黑话。
  R2 `{'detail': X}` 同样不得为裸异常变量（`detail` 允许为字符串变量）。

豁免：`error_presenter.dart` 自身与注释行。
"""
import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SURFACE = ROOT / 'lib' / 'surface'

# {'error': VALUE}
RAW = re.compile(r"\{\s*'error'\s*:\s*([^}]+?)\s*\}")
# {'detail': VALUE}
RAW_DETAIL = re.compile(r"\{\s*'detail'\s*:\s*([^}]+?)\s*\}")
EXEMPT = {'lib/surface/controller/error_presenter.dart'}
# 值若以此类形态开头，视为已人话化
SAFE = re.compile(r"^(ogLUserError\s*\(|'|\"|_t\s*\(|errorText|detailText|_[A-Za-z]|result\.|conflict)")
# 字符串字面量里插值原始异常同样会泄露（`'$error'` / `'${e}'`）
INTERP = re.compile(r"\$\{?\s*(error|e)\s*\}?")


def unsafe(val):
    v = val.strip()
    if v[:1] in ("'", '"') and INTERP.search(v):
        return True
    return not SAFE.match(v)


def scan():
    hits = []
    for p in sorted(SURFACE.rglob('*.dart')):
        rel = str(p.relative_to(ROOT)).replace('\\', '/')
        if rel in EXEMPT:
            continue
        for i, line in enumerate(p.read_text(encoding='utf-8').split('\n'), 1):
            s = line.strip()
            if s.startswith('//') or s.startswith('///'):
                continue
            for m in RAW.finditer(line):
                val = m.group(1).strip()
                if unsafe(val):
                    hits.append((rel, i, 'error', val[:80]))
            for m in RAW_DETAIL.finditer(line):
                val = m.group(1).strip()
                if unsafe(val):
                    hits.append((rel, i, 'detail', val[:80]))
    return hits


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--fatal', action='store_true')
    args = ap.parse_args()
    hits = scan()
    if not hits:
        print('用户文案门禁：0 处原始异常直出 ✅')
        return 0
    print('用户文案门禁：发现 %d 处原始值直出用户文案' % len(hits))
    for rel, ln, key, val in hits:
        print('  %s:%d  {%s: %s}' % (rel, ln, key, val))
    return 1 if args.fatal else 0


if __name__ == '__main__':
    sys.exit(main())
