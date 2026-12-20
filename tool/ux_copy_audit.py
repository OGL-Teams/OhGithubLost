#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 用户文案门禁：禁止把原始异常直接插进用户可见文案。

规则
  R1 `_t(..., {'error': X})` 中 X 必须是 `ogLUserError(...)` 调用，
     不允许裸变量（`error` / `e` / `ex` …）——裸变量会被 `'$v'` 渲染成
     `GhAuthException(401): …` 这类技术黑话。
  R2 `{'detail': X}` 同样不得为裸异常变量（`detail` 允许为字符串变量）。
  R3 不得把 catch 变量裸存进 `*Error` 状态（`_xError = error;`）——后面
     往往直接 `Text('$_xError')` 直出；正确写法是 `= ogLUserError(error)`。
  R4 不得把 `error.message` / `e.message` 直出用户（notifier / Text / _t args）；
     异常 message 可含状态码 / 原始 body / CSRF token，必须经 presenter。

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
SAFE = re.compile(
    r"^(ogLUserError\s*\(|'|\"|_t\s*\(|errorText|detailText|errorMsg|shownMsg|shownErr|"
    r"OgLI18n\.instance\.t\s*\(|_[A-Za-z]|result\.|conflict)")
# 字符串字面量里插值原始异常同样会泄露（`'$error'` / `'${e}'`）
INTERP = re.compile(r"\$\{?\s*(error|e)\s*\}?")
# R3: catch 变量裸存进 *Error / *Message 状态
RAW_STATE = re.compile(
    r"(\b_[A-Za-z0-9]*(?:Error|Message))\s*=\s*(error|e|ex)\s*;")
# R4: 异常 .message 直出用户
RAW_MESSAGE = re.compile(
    r"(notifier\.(?:warning|error|info|success)|_t\s*\(|Text\s*\(|\b_[A-Za-z0-9]*(?:Error|Message)\s*=)"
    r"[^;\n]*\b(?:error|e|ex)\.message\b")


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
        full = p.read_text(encoding='utf-8')
        # ★ 7 批 P3：补扫跨行 map（逐行正则对 `{\n 'error': x,\n}` 漏判）。
        for mm in re.finditer(r"\{\s*'(error|detail)'\s*:\s*([^{}]+?)\s*\}",
                              full, re.S):
            frag = mm.group(0)
            if '\n' not in frag:
                continue
            val = mm.group(2).strip()
            if unsafe(val):
                ln = full.count('\n', 0, mm.start()) + 1
                hits.append((rel, ln, mm.group(1), val[:80]))
        for i, line in enumerate(full.split('\n'), 1):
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
            if RAW_STATE.search(line):
                hits.append((rel, i, 'state', line.strip()[:80]))
            if RAW_MESSAGE.search(line):
                hits.append((rel, i, 'message', line.strip()[:80]))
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
