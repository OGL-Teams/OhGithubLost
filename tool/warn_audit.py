#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 代码卫生 WARN 审计（仅提示、不阻断）。

扫描 lib/**/*.dart，输出五类「技术债」提示：

  ① todo          TODO / FIXME / HACK / XXX 注释（列前 20 条）
  ② bigFiles      行数 > 800 的文件（按行数降序，列前 15 个）
  ③ emptyCatch    空 catch（catch (_) {} / catch (e) {}）（列前 15 条）
  ④ prints        print( 调用（列前 10 条）
  ⑤ setStateHeavy 单文件 setState( > 15 次（列前 10 个，提示该用控制器/StateKit）

门禁口径
  本脚本永远是 WARN 级：默认 exit 0（即便有命中）。
  `--fatal` 时只要有任意 WARN 命中就 exit 1，留给将来「转正」硬门禁用。
  `--json` 输出结构化结果：
    {todo, bigFiles, emptyCatch, prints, setStateHeavy}
  每个字段形如 {"count": N, "items": [...]}，items 按需截断到展示上限。

约束
  纯 Python 单遍逐行扫描，不调用 dart/dart analyze，整个 lib/ 约 1s 量级。
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
LIB = REPO_ROOT / 'lib'
REPO_ROOT_S = str(REPO_ROOT)

# 展示上限
TOP_TODO = 20
TOP_BIG = 15
TOP_CATCH = 15
TOP_PRINT = 10
TOP_SETSTATE = 10

BIG_FILE_LINES = 800
SETSTATE_HEAVY = 15

# TODO/FIXME/HACK/XXX —— 只在「注释片段」里找，避免误报字符串字面量。
TODO_RE = re.compile(r'\b(TODO|FIXME|HACK|XXX)\b')
# 空 catch（允许跨行空白体）
EMPTY_CATCH_RE = re.compile(r'\bcatch\s*\([^)]*\)\s*\{\s*\}')
# print( —— 排除 debugPrint( / .print( / sprint( 等
PRINT_RE = re.compile(r'(?<![\w.])print\s*\(')
SETSTATE_RE = re.compile(r'\bsetState\s*\(')


def _rel(p: Path) -> str:
    s = str(p)
    if s.startswith(REPO_ROOT_S + '/'):
        return s[len(REPO_ROOT_S) + 1:]
    return s


def _scan_todo(text: str) -> list[tuple[int, str, str]]:
    """返回 (line, tag, 注释片段)。逐行找注释片段，再在其中找标记。"""
    out: list[tuple[int, str, str]] = []
    in_block = False
    for i, line in enumerate(text.splitlines(), 1):
        comment = ''
        if in_block:
            end = line.find('*/')
            if end == -1:
                comment = line
            else:
                comment = line[:end]
                in_block = False
                rest = line[end + 2:]
                c = rest.find('//')
                if c != -1:
                    comment += ' ' + rest[c:]
        else:
            # 行内注释：找 // 和 /* 中更早的那个（粗略，够用；跳过 http://）
            j = -1
            pos = 0
            while True:
                k = line.find('//', pos)
                if k == -1:
                    break
                if k > 0 and line[k - 1] == ':':
                    pos = k + 2
                    continue
                j = k
                break
            b = line.find('/*')
            if j != -1 and (b == -1 or j < b):
                comment = line[j:]
            elif b != -1:
                end = line.find('*/', b + 2)
                if end == -1:
                    comment = line[b:]
                    in_block = True
                else:
                    comment = line[b:end + 2]
        if not comment:
            continue
        m = TODO_RE.search(comment)
        if m:
            out.append((i, m.group(1), comment.strip()[:120]))
    return out


def scan() -> dict:
    dart_files = sorted(LIB.rglob('*.dart'))
    if not dart_files:
        dart_files = sorted(LIB.glob('**/*.dart'))

    todo: list[dict] = []
    empty_catch: list[dict] = []
    prints: list[dict] = []
    sizes: list[tuple[str, int]] = []
    setstate: list[tuple[str, int]] = []

    for p in dart_files:
        rel = _rel(p)
        try:
            with open(p, encoding='utf-8') as f:
                text = f.read()
        except (UnicodeDecodeError, OSError):
            with open(p, encoding='utf-8', errors='replace') as f:
                text = f.read()

        # ① TODO / FIXME / HACK / XXX（注释内）
        for line, tag, snippet in _scan_todo(text):
            todo.append({'file': rel, 'line': line, 'tag': tag, 'text': snippet})

        # ② 行数
        n = text.count('\n') + (0 if text.endswith('\n') or not text else 1)
        if n > BIG_FILE_LINES:
            sizes.append((rel, n))

        # ③ 空 catch（整文件一次 C 级扫描）
        for m in EMPTY_CATCH_RE.finditer(text):
            empty_catch.append({
                'file': rel,
                'line': text.count('\n', 0, m.start()) + 1,
                'text': m.group(0),
            })

        # ④ print( + ⑤ setState( —— 同一遍逐行循环
        cnt = 0
        for i, line in enumerate(text.splitlines(), 1):
            s = line.lstrip()
            if s.startswith('//') or s.startswith('/*') or s.startswith('*'):
                continue
            cnt += len(SETSTATE_RE.findall(line))
            if PRINT_RE.search(line):
                prints.append({'file': rel, 'line': i,
                               'text': line.strip()[:120]})
        if cnt > SETSTATE_HEAVY:
            setstate.append((rel, cnt))

    sizes.sort(key=lambda t: (-t[1], t[0]))
    setstate.sort(key=lambda t: (-t[1], t[0]))

    return {
        'todo': {'count': len(todo), 'items': todo[:TOP_TODO]},
        'bigFiles': {
            'count': len(sizes),
            'items': [{'file': f, 'line': 1, 'lines': n} for f, n in sizes[:TOP_BIG]],
        },
        'emptyCatch': {'count': len(empty_catch), 'items': empty_catch[:TOP_CATCH]},
        'prints': {'count': len(prints), 'items': prints[:TOP_PRINT]},
        'setStateHeavy': {
            'count': len(setstate),
            'items': [
                {'file': f, 'line': 1, 'calls': c} for f, c in setstate[:TOP_SETSTATE]
            ],
        },
    }


def total_warns(res: dict) -> int:
    return sum(res[k]['count'] for k in
               ('todo', 'bigFiles', 'emptyCatch', 'prints', 'setStateHeavy'))


def report(res: dict, scoped: int) -> None:
    print('warn_audit：扫描 %d 个 lib/**/*.dart' % scoped)
    print('--- ① TODO/FIXME/HACK/XXX 注释：%d 处（列前 %d）---'
          % (res['todo']['count'], TOP_TODO))
    for it in res['todo']['items']:
        print('WARN todo %s:%d %s %s' % (it['file'], it['line'], it['tag'], it['text']))
    if res['todo']['count'] > TOP_TODO:
        print('  ... 另有 %d 处未列出' % (res['todo']['count'] - TOP_TODO))

    print('--- ② 行数 > %d 的文件：%d 个（降序，列前 %d）---'
          % (BIG_FILE_LINES, res['bigFiles']['count'], TOP_BIG))
    for it in res['bigFiles']['items']:
        print('WARN bigFiles %s:%d %d 行（> %d）'
              % (it['file'], it['line'], it['lines'], BIG_FILE_LINES))

    print('--- ③ 空 catch：%d 处（列前 %d）---'
          % (res['emptyCatch']['count'], TOP_CATCH))
    for it in res['emptyCatch']['items']:
        print('WARN emptyCatch %s:%d %s' % (it['file'], it['line'], it['text']))

    print('--- ④ print( 调用：%d 处（列前 %d）---'
          % (res['prints']['count'], TOP_PRINT))
    for it in res['prints']['items']:
        print('WARN prints %s:%d %s' % (it['file'], it['line'], it['text']))

    print('--- ⑤ setState( > %d 次/文件：%d 个（列前 %d，提示改用控制器/StateKit）---'
          % (SETSTATE_HEAVY, res['setStateHeavy']['count'], TOP_SETSTATE))
    for it in res['setStateHeavy']['items']:
        print('WARN setStateHeavy %s:%d %d 次 setState(（> %d）'
              % (it['file'], it['line'], it['calls'], SETSTATE_HEAVY))

    print('汇总：todo=%d bigFiles=%d emptyCatch=%d prints=%d setStateHeavy=%d'
          % (res['todo']['count'], res['bigFiles']['count'],
             res['emptyCatch']['count'], res['prints']['count'],
             res['setStateHeavy']['count']))
    print('warn_audit：共 %d 项 WARN（WARN 级，不阻断）' % total_warns(res))


def main() -> int:
    ap = argparse.ArgumentParser(description='OGL 代码卫生 WARN 审计')
    ap.add_argument('--fatal', action='store_true',
                    help='有任意 WARN 时 exit 1（留给将来转正门禁）')
    ap.add_argument('--json', action='store_true', help='输出 JSON')
    args = ap.parse_args()

    res = scan()
    if args.json:
        print(json.dumps(res, ensure_ascii=False, indent=2))
    else:
        scoped = len(list(LIB.rglob('*.dart')))
        report(res, scoped)

    if args.fatal and total_warns(res) > 0:
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
