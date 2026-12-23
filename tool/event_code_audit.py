#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 事件码表审计（event_code_audit）。

## 为什么有它
`lib/kernel/contract/event_bus.dart` 的注释引用了 `docs/EVENT_CODES.md`，
但该文件长期不存在：事件常量、发射点、订阅者与文档之间没有可执行的对账。
本脚本把三件事变成机器断言：

1. `lib/kernel/contract/event_bus.dart` 的每个事件常量（`OgLDomainEvents`）都必须
   出现在 `docs/EVENT_CODES.md` 的事件登记表（按常量名或事件名 type 匹配均可）；
2. `lib/**/*.dart` 里 `OgLDomainBus.emit(OgLDomainEvents.<常量>` 引用的每个事件
   都必须登记（未使用常量直接 emit 的也逐处报出，无法对账）；
3. 登记表里登记的每个事件都必须有至少一个 emit 引用（只登记不发射 = 死事件）。

## 退出语义
- 默认只报告；`--fatal` 且有问题 → 1；
- 空扫（事件常量 0 个）→ 无论是否 `--fatal` 都 1（空扫即失败）。

## 用法
    python3 tool/event_code_audit.py            # 报告
    python3 tool/event_code_audit.py --fatal    # 门禁（arch.event_codes）
    python3 tool/event_code_audit.py --json     # 机器可读
    python3 tool/event_code_audit.py --root <DIR>
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
EVENT_BUS = 'lib/kernel/contract/event_bus.dart'
EVENT_DOC = 'docs/EVENT_CODES.md'

# OgLDomainEvents 里的 `static const String <name> = '<type>';`
CONST_RE = re.compile(
    r"static\s+const\s+String\s+(\w+)\s*=\s*'([^']*)'\s*;")
# 源码发射点：OgLDomainBus.emit(... OgLDomainEvents.<name> ...)（可跨行）
EMIT_RE = re.compile(
    r"OgLDomainBus\s*\.\s*emit\s*\(\s*OgLDomainEvents\s*\.\s*(\w+)", re.S)
# 任何 emit 调用（用于发现「未走常量」的发射点）
ANY_EMIT_RE = re.compile(r"OgLDomainBus\s*\.\s*emit\s*\(", re.S)
# 登记表区块：从 `## 1` 二级标题到下一个二级标题
SECTION_RE = re.compile(r"^##\s+1[^\n]*\n(.*?)(?=^##\s|\Z)", re.M | re.S)
BACKTICK_RE = re.compile(r"`([^`\n]+)`")


def read(path: Path) -> str:
    return path.read_text(encoding='utf-8-sig', errors='replace')


def load_constants(root: Path):
    """返回 (constName -> typeValue, errors)。"""
    bus = root / EVENT_BUS
    if not bus.is_file():
        return {}, ['缺少事件总线文件：%s' % EVENT_BUS]
    consts = {}
    for name, value in CONST_RE.findall(read(bus)):
        consts[name] = value
    errs = []
    if not consts:
        errs.append('%s 未发现任何 OgLDomainEvents 事件常量' % EVENT_BUS)
    return consts, errs


def load_registry(root: Path, consts: dict):
    """从 docs/EVENT_CODES.md 的事件登记区块提取已登记事件（常量名或 type 均可）。"""
    doc = root / EVENT_DOC
    if not doc.is_file():
        return set(), ['缺少登记表：%s' % EVENT_DOC]
    text = read(doc)
    m = SECTION_RE.search(text)
    region = m.group(1) if m else text
    known_const = set(consts.keys())
    known_type = set(consts.values())
    registered = set()
    for token in BACKTICK_RE.findall(region):
        tok = token.strip()
        if tok in known_const:
            registered.add(tok)
        elif tok in known_type:
            # type 名反查常量名
            for name, value in consts.items():
                if value == tok:
                    registered.add(name)
    return registered, []


def scan_emits(root: Path, consts: dict):
    """扫描 lib/**/*.dart 的发射点。

    返回 (sites, untyped, files_scanned)：
      sites   = [(rel, line, constName)]（常量名已解析，未知常量保留原文）
      untyped = [(rel, line)]（emit 调用未使用 OgLDomainEvents 常量）
    """
    lib = root / 'lib'
    sites = []
    untyped = []
    files_scanned = 0
    for path in sorted(lib.rglob('*.dart')):
        files_scanned += 1
        rel = path.relative_to(root).as_posix()
        text = read(path)
        if 'OgLDomainBus' not in text:
            continue
        for m in EMIT_RE.finditer(text):
            line = text.count('\n', 0, m.start()) + 1
            sites.append((rel, line, m.group(1)))
        # 未走常量：emit( 之后下一非空白 token 不是 OgLDomainEvents.
        for m in ANY_EMIT_RE.finditer(text):
            tail = text[m.end():m.end() + 200].lstrip()
            if not tail.startswith('OgLDomainEvents'):
                line = text.count('\n', 0, m.start()) + 1
                untyped.append((rel, line))
    return sites, untyped, files_scanned


def audit(root: Path):
    consts, problems = load_constants(root)
    registered, reg_errs = load_registry(root, consts)
    problems.extend(reg_errs)

    sites, untyped, files_scanned = scan_emits(root, consts)
    emitted = {name for _, _, name in sites}

    # ① 常量 → 登记表
    for name in sorted(set(consts) - registered):
        problems.append('常量 %s（%s）未在 %s 登记'
                        % (name, consts[name], EVENT_DOC))
    # ② 源码发射 → 常量表 & 登记表
    for rel, line, name in sites:
        if name not in consts:
            problems.append('%s:%d 发射了未知常量 OgLDomainEvents.%s'
                            % (rel, line, name))
        elif name not in registered:
            problems.append('%s:%d 发射的 %s（%s）不在登记表'
                            % (rel, line, name, consts[name]))
    for rel, line in untyped:
        problems.append('%s:%d 调用 OgLDomainBus.emit 未使用 OgLDomainEvents 常量（无法对账）'
                        % (rel, line))
    # ③ 登记表 → 至少一个 emit 引用
    for name in sorted(registered - emitted):
        problems.append('登记表事件 %s（%s）没有任何 emit 引用（死事件）'
                        % (name, consts.get(name, '?')))

    # 空扫即失败
    if not consts:
        problems.append('空扫：事件常量 0 个（%s）' % EVENT_BUS)

    summary = {
        'consts': consts,
        'registered': sorted(registered),
        'emit_sites': [
            {'file': rel, 'line': line, 'const': name,
             'type': consts.get(name, '?')}
            for rel, line, name in sites
        ],
        'emit_count': len(sites),
        'event_count': len(consts),
        'files_scanned': files_scanned,
        'problems': problems,
    }
    return summary


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description='OGL 事件码表审计（EVENT_CODES.md × event_bus.dart）')
    ap.add_argument('--root', default=str(REPO_ROOT), help='项目根目录（默认仓库根）')
    ap.add_argument('--fatal', action='store_true', help='有问题是退出 1')
    ap.add_argument('--json', action='store_true', help='输出机器可读 JSON')
    args = ap.parse_args(argv)

    root = Path(args.root).resolve()
    if not (root / 'lib').is_dir():
        msg = '无法读取 lib 目录：%s' % root
        if args.json:
            print(json.dumps({'ok': False, 'error': msg}, ensure_ascii=False))
        else:
            print('::error::%s' % msg)
        return 1

    s = audit(root)
    ok = not s['problems'] and s['event_count'] > 0
    if args.json:
        payload = dict(s)
        payload.update({
            'ok': ok,
            'headline': '事件码审计：%d 事件 / %d 发射点 / 问题 %d 处'
                        % (s['event_count'], s['emit_count'], len(s['problems'])),
        })
        print(json.dumps(payload, ensure_ascii=False, indent=2))
    else:
        print('事件码审计：%d 事件 / %d 发射点 / 问题 %d 处'
              % (s['event_count'], s['emit_count'], len(s['problems'])))
        print('扫描 %d 文件（lib/**/*.dart）；登记表：%s；常量表：%s'
              % (s['files_scanned'], EVENT_DOC, EVENT_BUS))
        for name, value in sorted(s['consts'].items()):
            mark = '✅' if name in s['registered'] else '❌'
            print('  %s %-24s %-26s *%d' % (
                mark, name, value,
                sum(1 for site in s['emit_sites'] if site['const'] == name)))
        for p in s['problems']:
            print('  FAIL %s' % p)
        if ok:
            print('事件码审计通过 ✅')

    if not ok:
        # 空扫（0 事件）无论是否 --fatal 都失败
        if s['event_count'] == 0:
            return 1
        return 1 if args.fatal else 0
    return 0


if __name__ == '__main__':
    sys.exit(main())
