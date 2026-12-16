#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 页面 i18n 键绑定门禁。

背景：i18n_scan.py 只校验「各语种同分片键集合一致」与「中文字面量已本地化」，
**从不校验源码里 `_t('key')` 的 key 是否存在于该文件绑定的分片**。因此
`code_editor_page.dart` 用 `_t('tokenFoundTitle')` 而键只在 `settings` 分片时，
30 个语种全部回退成裸键名，CI 却全绿。

本门禁：解析每个页面 `_t` 绑定的分片名，逐一断言 key 在 `assets/i18n/zh/<page>.json`
内；正向必须至少扫描到 1 个页面（防空扫）。

用法：python3 tool/i18n_key_audit.py [--fatal]
"""
from __future__ import annotations

import argparse
import glob
import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PAGES = ROOT / 'lib' / 'surface' / 'pages'
ZH = ROOT / 'assets' / 'i18n' / 'zh'

# Dart 里 _t 的典型定义：
#   String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
#       'code_editor_page', key, args: ...);
DEF_RE = re.compile(
    r"String\s+_t\s*\(\s*String\s+key[^)]*\)\s*=>\s*"
    r"OgLI18n\.instance\.t\s*\(\s*'([^']+)'"
)
USE_RE = re.compile(r"\b_t\(\s*'([^']+)'")
# ★ 第 5 批审查：直接 `OgLI18n.instance.t('分片', '键')` 的调用此前完全不在
#   扫描范围（全仓 107 处，含 client_shell.dart —— 它没定义 _t 包装）。
DIRECT_RE = re.compile(
    r"OgLI18n\.instance\.t\(\s*'([^']+)'\s*,\s*'([^']+)'"
)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--fatal', action='store_true')
    args = ap.parse_args()

    scanned = 0
    problems: list[str] = []
    def _keys_of(shard_name: str):
        shard_file = ZH / f'{shard_name}.json'
        if not shard_file.exists():
            return None
        return set(json.loads(shard_file.read_text(encoding='utf-8')).keys())

    for dart in sorted(PAGES.glob('*.dart')):
        src = dart.read_text(encoding='utf-8')
        m = DEF_RE.search(src)
        direct = DIRECT_RE.findall(src)
        if not m and not direct:
            continue
        scanned += 1
        if m:
            page = m.group(1)
            keys = _keys_of(page)
            if keys is None:
                problems.append(f'{dart.name}: 绑定分片不存在 {page}.json')
            else:
                for key in sorted(USE_RE.findall(src)):
                    if key not in keys:
                        problems.append(
                            f'{dart.name}: _t("{key}") 不在分片 {page}.json')
        # 直接调用：按 (分片, 键) 成对校验（token 等非分片调用不会命中此正则）。
        for shard_name, key in direct:
            keys = _keys_of(shard_name)
            if keys is None:
                problems.append(
                    f'{dart.name}: 直接 t() 的分片不存在 {shard_name}.json')
            elif key not in keys:
                problems.append(
                    f'{dart.name}: t(\'{shard_name}\', \'{key}\') 键不在分片里')

    print(f'页面 i18n 键门禁：扫描 {scanned} 个页面，问题 {len(problems)} 处')
    for p in problems:
        print(f'  {p}')
    if scanned == 0:
        print('  [fatal] 空扫：未发现任何页面 _t 绑定')
        return 1
    if problems:
        return 1 if args.fatal else 0
    print('页面 i18n 键绑定全部命中 ✅')
    return 0


if __name__ == '__main__':
    sys.exit(main())
