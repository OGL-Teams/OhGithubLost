#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 状态规范 WARN 审计（仅提示、不阻断）。

检查两类规范：

  A. Feature Slice 目录规范
     ① lib/surface/pages/ 下已存在的子目录（repo/ settings/ issue/）必须有 README.md
     ② 页面文件单文件 > 800 行（列前 10）
  B. 页面状态规范
     ③ 页面文件 initState 内直接 api./surface. 发起 Future 且未用控制器（列前 10）
        （启发式：只认 `api.`/`surface.` 后的方法调用 `xxx(`；排除
         addListener/removeListener 这类同步注册；正文出现 Controller/StateKit
         即视为已走控制器，跳过）
     ④ 页面文件出现 showDialog( 而非 ogLShowDialog(/_showOgLDialog( 的（列前 10）

门禁口径
  WARN 级：默认永远 exit 0；`--fatal` 时若有任意 WARN 命中才 exit 1。
  `--json` 输出结构化结果：
    {pageTooBig, initStateDirect, rawShowDialog, missingReadme, total}

约束
  纯 Python 正则/逐行扫描，不调用 dart/dart analyze。
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
LIB = REPO_ROOT / 'lib'
PAGES = LIB / 'surface' / 'pages'

PAGE_BIG_LINES = 800
TOP = 10

# Feature Slice 已知子目录（存在才检查 README）
SLICE_DIRS = ('repo', 'settings', 'issue')

# 页面文件：lib/surface/pages/*_page.dart（与题面一致，仅顶层）
PAGE_GLOB = '*_page.dart'

# initState 内「直接发请求」的启发式：
#   widget.surface.domain.api.xxx(...) / api.xxx(...) / surface.xxx(...)
# 只认「方法调用」（后面跟 `(`），排除 addListener/removeListener 这类同步注册；
# 纯属性读取（widget.surface.settings.settings）不算发 Future。
DIRECT_API_CALL_RE = re.compile(r'\b(?:api|surface)\s*\.[\w.]+?\s*\(')
# 字符串字面量（粗略，单/双引号，不含插值的复杂情况）
STRING_RE = re.compile(r"'(?:[^'\\]|\\.)*'|\"(?:[^\"\\]|\\.)*\"")
# 同步监听注册，不算「发起 Future」
SYNC_SUFFIXES = ('addListener(', 'removeListener(')
# 控制器/状态组件使用痕迹（出现任一即视为「已走控制器」，不算命中）
CONTROLLER_RE = re.compile(r'\b(?:AsyncController|PagedController|StateKit|Controller)\b')

# 裸 showDialog( —— 排除 ogLShowDialog( / _showOgLDialog( / showGeneralDialog 等
RAW_SHOWDIALOG_RE = re.compile(r'(?<![\w])showDialog\s*\(')


def _rel(p: Path) -> str:
    return str(p.relative_to(REPO_ROOT)).replace('\\', '/')


def _is_comment_line(line: str) -> bool:
    s = line.lstrip()
    return s.startswith('//') or s.startswith('/*') or s.startswith('*')


def _line_count(text: str) -> int:
    return text.count('\n') + (0 if text.endswith('\n') or not text else 1)


INITSTATE_RE = re.compile(r'\bvoid\s+initState\s*\(')
BRACE_RE = re.compile(r'[{}]')


def _init_state_bodies(text: str) -> list[tuple[int, str]]:
    """粗提取每个 initState() 方法体（花括号配对，C 级正则扫描，够快）。

    返回 [(起始行号, body 文本), ...]
    """
    out: list[tuple[int, str]] = []
    for m in INITSTATE_RE.finditer(text):
        line_start = text.rfind('\n', 0, m.start()) + 1
        head = text[line_start:m.start()]
        if head.lstrip().startswith('//'):
            continue
        brace = text.find('{', m.end())
        if brace == -1:
            continue
        depth = 0
        end = -1
        for bm in BRACE_RE.finditer(text, brace):
            if bm.group(0) == '{':
                depth += 1
            else:
                depth -= 1
                if depth == 0:
                    end = bm.start()
                    break
        if end == -1:
            continue
        out.append((text.count('\n', 0, m.start()) + 1, text[brace:end + 1]))
    return out


def _strip_comments(text: str) -> str:
    lines = text.splitlines()
    return '\n'.join(l for l in lines if not _is_comment_line(l))


def scan() -> dict:
    pages = sorted(PAGES.glob(PAGE_GLOB)) if PAGES.is_dir() else []

    page_too_big: list[dict] = []
    init_direct: list[dict] = []
    raw_showdialog: list[dict] = []
    missing_readme: list[dict] = []

    for p in pages:
        try:
            text = p.read_text(encoding='utf-8')
        except (UnicodeDecodeError, OSError):
            text = p.read_text(encoding='utf-8', errors='replace')
        rel = _rel(p)

        # ① 页面文件 > 800 行
        n = _line_count(text)
        if n > PAGE_BIG_LINES:
            page_too_big.append({'file': rel, 'line': 1, 'lines': n})

        # ② initState 直接 api./surface. 且未用控制器
        for start_line, body in _init_state_bodies(text):
            clean = _strip_comments(body)
            clean = STRING_RE.sub("''", clean)
            hits = [
                m.group(0)
                for m in DIRECT_API_CALL_RE.finditer(clean)
                if not m.group(0).rstrip().endswith(SYNC_SUFFIXES)
            ]
            if not hits:
                continue
            if CONTROLLER_RE.search(clean):
                continue
            init_direct.append({
                'file': rel,
                'line': start_line,
                'text': 'initState 内直接 %s 发起 Future（未用控制器）' % hits[0],
            })
            break  # 单文件只报一次

        # ③ 裸 showDialog(
        for i, line in enumerate(text.splitlines(), 1):
            s = line.lstrip()
            if s.startswith('//') or s.startswith('/*') or s.startswith('*'):
                continue
            m = RAW_SHOWDIALOG_RE.search(line)
            if m:
                raw_showdialog.append({
                    'file': rel,
                    'line': i,
                    'text': line.strip()[:120],
                })

    page_too_big.sort(key=lambda d: (-d['lines'], d['file']))

    # ④ Feature Slice 子目录 README.md
    for name in SLICE_DIRS:
        d = PAGES / name
        if d.is_dir() and not (d / 'README.md').is_file():
            missing_readme.append({
                'file': _rel(d) + '/README.md',
                'line': 1,
                'text': 'Feature Slice 子目录缺少 README.md',
            })

    res = {
        'pageTooBig': {'count': len(page_too_big), 'items': page_too_big[:TOP]},
        'initStateDirect': {'count': len(init_direct), 'items': init_direct[:TOP]},
        'rawShowDialog': {'count': len(raw_showdialog), 'items': raw_showdialog[:TOP]},
        'missingReadme': {'count': len(missing_readme), 'items': missing_readme},
    }
    res['total'] = sum(
        res[k]['count']
        for k in ('pageTooBig', 'initStateDirect', 'rawShowDialog', 'missingReadme')
    )
    return res


def report(res: dict, page_count: int) -> None:
    print('state_audit：扫描 %d 个 lib/surface/pages/*_page.dart' % page_count)

    print('--- ① 页面文件 > %d 行：%d 个（列前 %d）---'
          % (PAGE_BIG_LINES, res['pageTooBig']['count'], TOP))
    for it in res['pageTooBig']['items']:
        print('WARN pageTooBig %s:%d %d 行（> %d）'
              % (it['file'], it['line'], it['lines'], PAGE_BIG_LINES))

    print('--- ② initState 内直接 api./surface. 且未用控制器：%d 个（列前 %d）---'
          % (res['initStateDirect']['count'], TOP))
    for it in res['initStateDirect']['items']:
        print('WARN initStateDirect %s:%d %s' % (it['file'], it['line'], it['text']))

    print('--- ③ 裸 showDialog( 而非 ogLShowDialog(/_showOgLDialog(：%d 处（列前 %d）---'
          % (res['rawShowDialog']['count'], TOP))
    for it in res['rawShowDialog']['items']:
        print('WARN rawShowDialog %s:%d %s' % (it['file'], it['line'], it['text']))

    print('--- ④ Feature Slice 子目录缺少 README.md：%d 个 ---'
          % res['missingReadme']['count'])
    for it in res['missingReadme']['items']:
        print('WARN missingReadme %s:%d %s' % (it['file'], it['line'], it['text']))

    print('state_audit：%d 项 WARN' % res['total'])


def main() -> int:
    ap = argparse.ArgumentParser(description='OGL 状态规范 WARN 审计')
    ap.add_argument('--fatal', action='store_true',
                    help='有任意 WARN 时 exit 1（留给将来转正门禁）')
    ap.add_argument('--json', action='store_true', help='输出 JSON')
    args = ap.parse_args()

    pages = list(PAGES.glob(PAGE_GLOB)) if PAGES.is_dir() else []
    res = scan()
    if args.json:
        print(json.dumps(res, ensure_ascii=False, indent=2))
    else:
        report(res, len(pages))

    if args.fatal and res['total'] > 0:
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
