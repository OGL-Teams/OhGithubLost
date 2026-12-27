#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 统一门禁执行器（gate runner）

## 为什么有它
此前门禁散落在 `ci.yml` 的几十个 step 与 `/tmp/gates.sh` 的手写循环里：
分类不清、看不到 WARN 层、失败要逐个 grep。本执行器读 `tool/gate_manifest.json`
（单一事实来源），按类别执行并给出统一结论。

## 三级结果
    PASS   rc==0
    WARN   level=="warn" 的门禁有提示（默认不影响退出码）
    FAIL   level=="fatal" 的门禁 rc!=0

## 用法
    python3 tool/gate_runner.py                  # 全部：fatal + warn
    python3 tool/gate_runner.py --fatal          # 有 fatal 失败则退出 1（与既有门禁契约一致）
    python3 tool/gate_runner.py --category arch  # 只跑某一类（arch/style/content/build/size/state）
    python3 tool/gate_runner.py --only style.ui  # 只跑某几支（逗号分隔 id）
    python3 tool/gate_runner.py --list           # 列出门禁
    python3 tool/gate_runner.py --json           # 机器可读结果
    python3 tool/gate_runner.py --upgrade-warn   # 把 warn 级也当 fatal（预演"全部转正"）

## 退出码
    0  无 fatal 失败（或未带 --fatal）
    1  --fatal 且有 fatal 失败
    2  用法错误：--only 的 id 未登记 / --category 未知 / 筛选后空选集
       （空选集不是「通过」，静默放行会让门禁从 CI 绿里消失）
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / 'tool' / 'gate_manifest.json'
CATEGORIES = ['arch', 'style', 'content', 'build', 'size', 'state']
CAT_LABEL = {
    'arch': '架构与契约', 'style': '样式·动效·性能', 'content': '文案·i18n·法律·文档',
    'build': '构建·CI·工具链', 'size': '体量·死代码', 'state': '页面·状态规范',
}
GREEN, YELLOW, RED, DIM, RESET = '\033[32m', '\033[33m', '\033[31m', '\033[2m', '\033[0m'


def load_manifest() -> list[dict]:
    data = json.loads(MANIFEST.read_text(encoding='utf-8'))
    if int(data.get('schema', 0)) < 1:
        raise SystemExit('gate_manifest.json: schema 缺失或过旧')
    gates = data.get('gates') or []
    for g in gates:
        for key in ('id', 'category', 'level', 'cmd'):
            if key not in g:
                raise SystemExit(f'gate_manifest.json: 门禁 {g.get("id")} 缺少字段 {key}')
        if g['category'] not in CATEGORIES:
            raise SystemExit(f'gate_manifest.json: 未知类别 {g["category"]}（{g["id"]}）')
        if g['level'] not in ('fatal', 'warn'):
            raise SystemExit(f'gate_manifest.json: 未知级别 {g["level"]}（{g["id"]}）')
        if not isinstance(g['cmd'], list) or not g['cmd']:
            raise SystemExit(f'gate_manifest.json: cmd 必须是数组（{g["id"]}）')
    return gates


def run_gate(gate: dict, timeout: int) -> dict:
    """执行单个门禁；返回 {id, status, rc, ms, tail}。"""
    t0 = time.time()
    try:
        p = subprocess.run(
            gate['cmd'], cwd=str(ROOT), capture_output=True, text=True, timeout=timeout,
        )
        rc, out = p.returncode, (p.stdout or '') + (p.stderr or '')
    except FileNotFoundError as e:
        rc, out = 127, f'命令不存在：{e}'
    except subprocess.TimeoutExpired:
        rc, out = 124, f'超时（{timeout}s）'
    ms = int((time.time() - t0) * 1000)
    lines = [l for l in out.splitlines() if l.strip()]
    if gate['level'] == 'warn':
        # WARN 级门禁：失败是 WARN；成功但输出里有 WARN 行也记 WARN（提示可见）
        status = 'WARN' if (rc != 0 or 'WARN' in out) else 'PASS'
    elif rc == 0:
        status = 'PASS'
    else:
        status = 'FAIL'
    return {'id': gate['id'], 'category': gate['category'], 'level': gate['level'],
            'status': status, 'rc': rc, 'ms': ms, 'tail': lines[-6:]}


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description='统一门禁执行器（tool/gate_manifest.json 驱动）')
    ap.add_argument('--category', action='append', default=[], help='只跑指定类别（可重复）')
    ap.add_argument('--only', default='', help='只跑指定 id（逗号分隔）')
    ap.add_argument('--level', choices=['all', 'fatal', 'warn'], default='all', help='按级别筛选')
    ap.add_argument('--list', action='store_true', help='列出门禁后退出')
    ap.add_argument('--json', action='store_true', help='输出 JSON 结果')
    ap.add_argument('--fatal', action='store_true', help='有 fatal 失败则退出 1')
    ap.add_argument('--upgrade-warn', action='store_true', help='把 warn 级也当 fatal（预演）')
    ap.add_argument('--timeout', type=int, default=300, help='单个门禁超时秒数（默认 300）')
    a = ap.parse_args(argv)

    gates = load_manifest()
    if a.list:
        for g in gates:
            print(f"{g['level']:5s} {g['category']:8s} {g['id']:24s} {g.get('desc', '')}")
        return 0

    sel = gates
    # ★ 审计 audit15 批5 #2：筛选参数拼错 / 选中集为空时必须报错，绝不静默
    #   「0 支 → PASS」放行（那是唯一能让门禁从 CI 绿里消失的路径）。
    known_ids = {g['id'] for g in gates}
    known_cats = {g['category'] for g in gates}
    if a.category:
        bad_cats = [c for c in a.category if c not in known_cats]
        if bad_cats:
            print('错误：--category 未知类别 %s（可选：%s）'
                  % (', '.join(bad_cats), ', '.join(CATEGORIES)), file=sys.stderr)
            return 2
        sel = [g for g in sel if g['category'] in a.category]
    if a.only:
        want = {x.strip() for x in a.only.split(',') if x.strip()}
        unknown = sorted(want - known_ids)
        if unknown:
            print('错误：--only 里有未登记的门禁 id：%s（用 --list 查看全部 %d 支）'
                  % (', '.join(unknown), len(gates)), file=sys.stderr)
            return 2
        if not want:
            print('错误：--only 为空（逗号分隔 id，如 --only build.dart_syntax,build.format）',
                  file=sys.stderr)
            return 2
        sel = [g for g in sel if g['id'] in want]
    if a.level != 'all':
        sel = [g for g in sel if g['level'] == a.level]
    if (a.only or a.category or a.level != 'all') and not sel:
        print('错误：筛选条件（--only / --category / --level）没有选中任何门禁；'
              '空选集不等于通过，拒绝返回 0。', file=sys.stderr)
        return 2

    results = []
    for g in sel:
        r = run_gate(g, a.timeout)
        results.append(r)
        if not a.json:
            color = {'PASS': GREEN, 'WARN': YELLOW, 'FAIL': RED}[r['status']]
            print(f"{color}{r['status']:4s}{RESET} {r['id']:24s} {r['ms']:6d}ms")
            if r['status'] != 'PASS':
                for line in r['tail']:
                    print(f'       {DIM}{line[:200]}{RESET}')

    fails = [r for r in results if r['status'] == 'FAIL']
    warns = [r for r in results if r['status'] == 'WARN']
    if a.upgrade_warn:
        fails = fails + warns
        warns = []

    if a.json:
        print(json.dumps({'results': results, 'fails': len(fails), 'warns': len(warns)},
                         ensure_ascii=False, indent=2))
    else:
        print(f'\n门禁汇总：{len(results)} 支 → PASS {len(results) - len(fails) - len(warns)} / '
              f'WARN {len(warns)} / FAIL {len(fails)}')
        if fails:
            print('失败：' + ', '.join(r['id'] for r in fails))
        if warns:
            print('警告（不阻断）：' + ', '.join(r['id'] for r in warns))

    if a.fatal and fails:
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
