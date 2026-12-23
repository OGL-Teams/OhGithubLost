#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 契约层导出符号差异审计（contract_diff_audit · 架构升级 v3 / P1-05）。

## 为什么有它
`lib/contract/**` 是 App 与 Mod 共用的 L0.5 稳定契约（ADR-V3-04）。破坏性变更
（删除 / 改名导出符号）靠人眼看不出来：本脚本把导出符号集合与
`tool/contract_baseline.json` 求差，**删除即阻断**，新增允许。

## 抽取口径
`lib/contract/**/*.dart` 的顶层声明与静态常量（正则覆盖关键字
`class|enum|mixin|extension|typedef|const|final|var|Future|String|void|bool|int`）：
- 顶层 `class / enum / mixin / extension / typedef`（含 `abstract` / `final` / `base` / `sealed` 修饰）；
- 顶层 `const / final / var` 与顶层函数 / getter；
- 类内 `static const` / `const` 成员（`statusRead` 这类能力/权限常量删除同样算破坏性）。
符号键为 `<相对仓库路径>::<符号名>`；同名不同文件不会互相抵消。

## 用法与退出语义
    python3 tool/contract_diff_audit.py            # 报告差异
    python3 tool/contract_diff_audit.py --write    # 用当前符号集写基线（首次建立）
    python3 tool/contract_diff_audit.py --fatal    # 有删除（含改名）→ rc=1；新增照常放行
    python3 tool/contract_diff_audit.py --json     # 机器可读
基线缺失且未带 `--write` → 提示先 `--write`，rc=1（不能拿空基线报绿）。
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
BASELINE_NAME = 'tool/contract_baseline.json'
CONTRACT_DIR = 'lib/contract'
VERSION = 'v28.0.0'

# 顶层声明（行首非空白）：class / enum / mixin / extension / typedef
TOP_TYPE_RE = re.compile(
    r'^(?:(?:abstract|final|base|interface|sealed|mixin)\s+)*'
    r'(?:class|enum|mixin|extension(?:\s+type)?|typedef)\s+([A-Za-z_]\w*)')
# 顶层 const / final / var：`const String kOgLContractVersion = '...';`
TOP_VAR_RE = re.compile(
    r'^(?:const|final|var)\s+(?:[A-Za-z_][\w<>,?.\s]*\s+)?([A-Za-z_]\w*)\s*=')
# 顶层函数：返回类型（含 Future<...> / String / void / bool / int …）+ 名字 + `(`
TOP_FUNC_RE = re.compile(
    r'^(?!if\b|for\b|while\b|switch\b|return\b|throw\b|assert\b|await\b|new\b)'
    r'(?:[A-Za-z_][\w<>,?.\s]*\s+)?([A-Za-z_]\w*)\s*'
    r'(?:<[^>]*>)?\s*\([^;]*\)\s*(?:async\*?\s*)?(?:=>|\{)')
# 顶层 getter：`String get name =>`
TOP_GETTER_RE = re.compile(
    r'^(?:[A-Za-z_][\w<>,?.\s]*\s+)?get\s+([A-Za-z_]\w*)\s*(?:=>|\{)')
# 类内静态常量：`  static const String storageRead = ...`
MEMBER_CONST_RE = re.compile(
    r'^\s+(?:static\s+)?const\s+(?:[A-Za-z_][\w<>,?.\s]*\s+)?([A-Za-z_]\w*)\s*=')

KEYWORDS = {
    'class', 'enum', 'mixin', 'extension', 'typedef', 'const', 'final', 'var',
    'import', 'export', 'part', 'library', 'return', 'throw', 'await', 'new',
}


def _read(path: Path) -> str:
    return path.read_text(encoding='utf-8-sig', errors='replace')


def extract_symbols(text: str) -> set[str]:
    """抽取一个 Dart 文件里的声明符号名（顶层 + 类内静态常量）。"""
    symbols = set()
    in_block_comment = False
    for raw in text.split('\n'):
        line = raw.rstrip('\r')
        stripped = line.strip()
        if in_block_comment:
            if '*/' in stripped:
                in_block_comment = False
            continue
        if stripped.startswith('/*'):
            if '*/' not in stripped:
                in_block_comment = True
            continue
        if not stripped or stripped.startswith('//'):
            continue
        if not line[:1].isspace():
            for pattern in (TOP_TYPE_RE, TOP_VAR_RE, TOP_FUNC_RE, TOP_GETTER_RE):
                m = pattern.match(line)
                if m:
                    name = m.group(1)
                    if name not in KEYWORDS:
                        symbols.add(name)
                    break
        else:
            m = MEMBER_CONST_RE.match(line)
            if m and m.group(1) not in KEYWORDS:
                symbols.add(m.group(1))
    return symbols


def collect(root: Path):
    """返回 (sorted symbols, errors)。"""
    base = root / CONTRACT_DIR
    if not base.is_dir():
        return [], ['缺少契约层目录：%s' % CONTRACT_DIR]
    symbols = set()
    errors = []
    for path in sorted(base.rglob('*.dart')):
        rel = path.relative_to(root).as_posix()
        for name in extract_symbols(_read(path)):
            symbols.add('%s::%s' % (rel, name))
    if not symbols:
        errors.append('空扫：%s 未抽到任何导出符号' % CONTRACT_DIR)
    return sorted(symbols), errors


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description='OGL 契约层导出符号差异审计（contract_diff_audit）')
    ap.add_argument('--root', default=str(REPO_ROOT), help='项目根目录（默认仓库根）')
    ap.add_argument('--write', action='store_true', help='用当前符号集写基线')
    ap.add_argument('--fatal', action='store_true', help='有删除（破坏性）即 rc=1')
    ap.add_argument('--json', action='store_true', help='输出机器可读 JSON')
    args = ap.parse_args(argv)

    root = Path(args.root).resolve()
    symbols, errors = collect(root)
    base_path = root / BASELINE_NAME

    if args.write:
        if errors:
            for e in errors:
                print('::error::%s' % e)
            return 1
        data = {
            'schema': 1,
            'version': VERSION,
            'comment': 'contract_diff_audit.py --write 生成的契约导出符号基线；'
                       '删除/改名即破坏性（--fatal rc=1），新增允许。',
            'count': len(symbols),
            'symbols': symbols,
        }
        base_path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n',
                             encoding='utf-8')
        if args.json:
            print(json.dumps({'ok': True, 'written': BASELINE_NAME,
                              'count': len(symbols), 'symbols': symbols},
                             ensure_ascii=False, indent=2))
        else:
            print('已写入契约基线：%s（%d 个符号）' % (BASELINE_NAME, len(symbols)))
        return 0

    if not base_path.is_file():
        msg = '缺少基线 %s，请先运行 python3 tool/contract_diff_audit.py --write' % BASELINE_NAME
        if args.json:
            print(json.dumps({'ok': False, 'error': msg}, ensure_ascii=False))
        else:
            print('::error::%s' % msg)
        return 1
    try:
        baseline = json.loads(base_path.read_text(encoding='utf-8'))
    except (OSError, ValueError) as error:
        msg = '基线无法解析：%s（%s）' % (BASELINE_NAME, error)
        if args.json:
            print(json.dumps({'ok': False, 'error': msg}, ensure_ascii=False))
        else:
            print('::error::%s' % msg)
        return 1
    base_symbols = set(baseline.get('symbols') or [])
    current = set(symbols)

    added = sorted(current - base_symbols)
    removed = sorted(base_symbols - current)
    problems = list(errors)
    for sym in removed:
        problems.append('删除或改名（破坏性）：%s' % sym)

    ok = not problems
    if args.json:
        print(json.dumps({
            'ok': ok,
            'baseline': BASELINE_NAME,
            'baseline_count': len(base_symbols),
            'current_count': len(current),
            'added': added,
            'removed': removed,
            'added_count': len(added),
            'removed_count': len(removed),
            'problems': problems,
            'headline': '契约差异审计：新增 %d / 删除 %d' % (len(added), len(removed)),
        }, ensure_ascii=False, indent=2))
    else:
        print('契约差异审计：新增 %d / 删除 %d' % (len(added), len(removed)))
        print('扫描 %s（当前 %d 符号 / 基线 %d 符号，基线 %s）'
              % (CONTRACT_DIR, len(current), len(base_symbols), BASELINE_NAME))
        for sym in added:
            print('  + %s' % sym)
        for sym in removed:
            print('  - %s' % sym)
        for p in problems:
            print('  FAIL %s' % p)
        if ok:
            print('契约差异审计通过 ✅（无破坏性变更）')

    if not ok:
        return 1 if args.fatal else 0
    return 0


if __name__ == '__main__':
    sys.exit(main())
