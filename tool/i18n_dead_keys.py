#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · i18n 死键扫描（WARN 级，不阻断）。

问题：`assets/i18n/zh/<分片>.json` 里的键若在 `lib/` 里**从未以字面量出现**，
它要么是历史遗留（删键减少译量），要么是动态拼键（需在 ALLOW_KEYS 登记）。
`i18n_scan` / `i18n_key_audit` 只保证「用到的键存在」，不查反向。

判据（粗粒度但零误报方向安全）：
- 语义：一个键只要在 `lib/**/*.dart` 里出现过同名引号字面量即视为被使用；
- 覆盖有限：动态拼接（如 `'netDiag' + x`）不在字面量里 → 用 ALLOW_KEYS 登记。

用法：python3 tool/i18n_dead_keys.py [--json]
输出：`i18n 死键扫描：N 个（WARN）`；永远 exit 0（WARN 级）。
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ZH = ROOT / 'assets' / 'i18n' / 'zh'
LIB = ROOT / 'lib'

# 动态键白名单（前缀匹配）：这些键由运行时拼接，字面量扫描看不到。
ALLOW_PREFIXES: tuple[str, ...] = (
    'netDiag',
    # `OgLAccelScope.labelKey` 拼接：`accelScope${Id}`（settings_page 动态取键）
    'accelScope',
)


def _used_literals() -> set[str]:
    used: set[str] = set()
    lit = re.compile(r"'([a-zA-Z0-9_]+)'|\"([a-zA-Z0-9_]+)\"")
    for p in LIB.rglob('*.dart'):
        try:
            text = p.read_text(encoding='utf-8')
        except OSError:
            continue
        for m in lit.finditer(text):
            used.add(m.group(1) or m.group(2))
    return used


def scan() -> list[tuple[str, str]]:
    used = _used_literals()
    dead: list[tuple[str, str]] = []
    for shard in sorted(ZH.glob('*.json')):
        data = json.loads(shard.read_text(encoding='utf-8'))
        if not isinstance(data, dict):
            continue
        for key in sorted(data.keys()):
            if key in used:
                continue
            if any(key.startswith(p) for p in ALLOW_PREFIXES):
                continue
            dead.append((shard.stem, key))
    return dead


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description='i18n 死键扫描（WARN）')
    ap.add_argument('--json', action='store_true')
    args = ap.parse_args(argv)
    dead = scan()
    # 防空扫：zh 分片至少要扫到 100 个键。
    total = sum(
        len(json.loads(p.read_text(encoding='utf-8')))
        for p in ZH.glob('*.json')
        if isinstance(json.loads(p.read_text(encoding='utf-8')), dict)
    )
    if total < 100:
        print('i18n 死键扫描：异常空扫（仅 %d 键）' % total)
        return 1
    if args.json:
        print(json.dumps({'total': total, 'dead': dead}, ensure_ascii=False))
        return 0
    print('i18n 死键扫描：%d 个（WARN）' % len(dead))
    for shard, key in dead[:40]:
        print('  WARN deadKey %s: %s' % (shard, key))
    return 0


if __name__ == '__main__':
    sys.exit(main())
