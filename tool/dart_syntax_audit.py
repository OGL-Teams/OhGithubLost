#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · Dart 语法门禁：任何 .dart 文件必须能被完整解析。

## 为什么需要它
本地 `dart analyze` 遇到缺第三方依赖（dart:ui / re_editor / url_launcher…）
的文件会**跳过**，于是「括号不配对 / 语法错误」在本地检查里静默漏网，
只有 CI 的真实 Flutter SDK 才报错——已经因此红过多次。

`dart format` 只做**语法解析**（不解析依赖），对语法错误会输出
`Could not format because the source could not be parsed`。本门禁用它做
一次全仓解析，把语法错误在本地就挡住。

用法：python3 tool/dart_syntax_audit.py --fatal
"""
import argparse
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC_DIRS = ['lib', 'test']


def find_dart() -> str | None:
    for cand in ('dart', '/opt/dart/bin/dart'):
        if shutil.which(cand) or Path(cand).exists():
            return cand
    return None


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--fatal', action='store_true')
    args = ap.parse_args()

    dart = find_dart()
    if dart is None:
        # ★ 7A P2-10：--fatal 下找不到 dart 视为失败（不再静默绿）。
        print('Dart 语法门禁：未找到 dart' + ('（--fatal 下判定失败）' if args.fatal else '，跳过'))
        return 1 if args.fatal else 0

    files = []
    for d in SRC_DIRS:
        files.extend(sorted((ROOT / d).rglob('*.dart')))
    if not files:
        print('Dart 语法门禁：未找到 .dart 文件')
        return 1 if args.fatal else 0

    bad = []
    for path in files:
        rel = str(path.relative_to(ROOT)).replace('\\', '/')
        r = subprocess.run(
            [dart, 'format', '--language-version=3.6', '--output=none',
             str(path)],
            capture_output=True, text=True,
        )
        out = (r.stdout or '') + (r.stderr or '')
        # 语法错误信号：解析失败 / Could not format / unexpected token
        if ('Could not format' in out
                or 'could not be parsed' in out
                or re.search(r'Error: (Expected|Unexpected|Missing)', out)):
            detail = next(
                (line.strip() for line in out.splitlines()
                 if 'Error:' in line or 'Could not format' in line),
                'parse failed',
            )
            bad.append((rel, detail[:160]))

    if not bad:
        print(f'Dart 语法门禁：{len(files)} 个文件全部可解析 ✅')
        return 0

    print(f'Dart 语法门禁：{len(bad)} 个文件无法解析')
    for rel, detail in bad:
        print(f'  {rel}: {detail}')
    return 1 if args.fatal else 0


if __name__ == '__main__':
    sys.exit(main())
