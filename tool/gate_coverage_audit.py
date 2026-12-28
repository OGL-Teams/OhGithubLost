#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 门禁覆盖元校验（gate coverage audit）。

## 为什么需要它
`tool/gate_manifest.json` 是门禁的单一事实来源，但**登记了不等于会被执行**：
`arch.contract_diff` / `arch.domain_result` / `size.arch_snapshot` 曾经只在
manifest 里躺着，CI 从未跑过（audit15 批5 #1）；`docs_audit` / `voice_audit`
一度进了 manifest 却没人知道它落在哪个入口。这类「假绿」只有把
「manifest × 执行入口」变成可执行对账才能根除。

本门禁对账三份事实：
1. `tool/gate_manifest.json` 的 gates 列表（id / level / cmd）；
2. `.github/workflows/ci.yml` 里**真的被调用**的命令（audits 分片、quality
   job，以及 `gate_runner --only <id>` 的间接调用）；
3. `tool/gate_of_gates.py` 的 `GATES` / `NEGATIVES` / `SKIPPED` 三个注册表。

判据（只对 `level: fatal` 的 manifest 门禁硬性要求）：
- **执行覆盖**：门禁的脚本（或 `dart format` 这类子命令）必须在 ci.yml 的某一行
  连同 manifest 要求的参数（`--fatal` / `--check` / `--dry-run` …）一起出现，
  或被 `gate_runner --only <id>` 点名；否则必须作为脚本名出现在
  `gate_of_gates.py` 的 `GATES` 列表里（两者都没有 = CI 与元门禁都不执行它）。
- **反例覆盖**：该脚本必须登记在 `gate_of_gates.py` 的 `NEGATIVES` 里（有一支
  能打红它的反例），或在 `SKIPPED` 白名单里写明为什么做不到。
- 反向对账：`GATES` / `NEGATIVES` / `SKIPPED` 里不许出现 manifest 没有的孤儿项。

用法：
    python3 tool/gate_coverage_audit.py              # 报告
    python3 tool/gate_coverage_audit.py --fatal      # CI：有缺失即退出 1
    python3 tool/gate_coverage_audit.py --json       # 机器可读
    python3 tool/gate_coverage_audit.py --root DIR   # 指定仓库根（反例自测用）
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST_REL = 'tool/gate_manifest.json'
CI_REL = '.github/workflows/ci.yml'
OF_GATES_REL = 'tool/gate_of_gates.py'


def _flags(cmd: list[str]) -> list[str]:
    """命令里的长参数（--fatal / --check / --dry-run …）。"""
    return [c for c in cmd if str(c).startswith('--')]


def _target(cmd: list[str]) -> str:
    """门禁的「脚本体 / 子命令」标识。

    - `python3 tool/arch_audit.py --fatal` → `arch_audit.py`
    - `dart format --language-version=3.6 …` → `dart format`
    """
    for item in cmd:
        if str(item).endswith('.py'):
            return str(item).replace('\\', '/').rsplit('/', 1)[-1]
    if len(cmd) >= 2 and str(cmd[0]) == 'dart':
        return 'dart %s' % cmd[1]
    return ' '.join(str(x) for x in cmd[:2])


def _stem(target: str) -> str:
    """`arch_audit.py` → `arch_audit`（gate_of_gates 注册表里的键）。"""
    return target[:-3] if target.endswith('.py') else target


def load_manifest(root: Path):
    """返回 (gates, issues)。gates 为规范化后的 [{id, level, cmd, target, stem, flags}]。"""
    path = root / MANIFEST_REL
    if not path.exists():
        return [], ['缺少 %s（门禁的单一事实来源不在 = 无从对账）' % MANIFEST_REL]
    try:
        data = json.loads(path.read_text(encoding='utf-8'))
    except Exception as exc:  # noqa: BLE001
        return [], ['%s 解析失败：%s' % (MANIFEST_REL, exc)]
    raw = data.get('gates')
    if not isinstance(raw, list) or not raw:
        return [], ['%s 的 gates 为空（空清单不等于全部合规）' % MANIFEST_REL]
    gates, issues, seen = [], [], set()
    for g in raw:
        gid = g.get('id') if isinstance(g, dict) else None
        if not gid or not isinstance(g.get('cmd'), list) or not g['cmd']:
            issues.append('manifest 条目缺少 id/stage 字段：%r' % (g,))
            continue
        if gid in seen:
            issues.append('manifest 门禁 id 重复：%s' % gid)
            continue
        seen.add(gid)
        target = _target(g['cmd'])
        gates.append({
            'id': gid,
            'level': g.get('level', 'fatal'),
            'category': g.get('category', '?'),
            'cmd': g['cmd'],
            'target': target,
            'stem': _stem(target),
            'flags': _flags(g['cmd']),
        })
    return gates, issues


def ci_coverage(ci_text: str, gates: list[dict]) -> dict[str, str]:
    """返回 {gate id: 命中位置}：ci.yml 里真正带参数调用该门禁（或 gate_runner 点名）的行。"""
    lines = ci_text.splitlines()
    covered: dict[str, str] = {}
    for g in gates:
        target, flags = g['target'], g['flags']
        for no, line in enumerate(lines, 1):
            if target and target in line and all(f in line for f in flags):
                covered[g['id']] = 'ci.yml:%d %s' % (no, line.strip()[:90])
                break
        if g['id'] in covered:
            continue
        # `gate_runner --only a,b` 间接执行：口径上等价于真跑（runner 读 manifest 的 cmd）。
        for no, line in enumerate(lines, 1):
            if 'gate_runner' not in line:
                continue
            m = re.search(r'--only[= ]\s*([\w.,:-]+)', line)
            if not m:
                continue
            ids = {x.strip() for x in m.group(1).split(',') if x.strip()}
            if g['id'] in ids:
                covered[g['id']] = 'ci.yml:%d gate_runner --only（间接执行）' % no
                break
    return covered


def load_of_gates(root: Path):
    """读取 gate_of_gates.py 的三个注册表；返回 (GATES, NEGATIVES, SKIPPED, issues)。"""
    path = root / OF_GATES_REL
    if not path.exists():
        return {}, set(), {}, ['缺少 %s（元门禁不在 = 无法确认致命门禁有反例自测）' % OF_GATES_REL]
    try:
        spec = importlib.util.spec_from_file_location('_ogl_gate_of_gates_probe', path)
        mod = importlib.util.module_from_spec(spec)
        assert spec and spec.loader
        spec.loader.exec_module(mod)
    except Exception as exc:  # noqa: BLE001
        return {}, set(), {}, ['%s 无法解析注册表：%s' % (OF_GATES_REL, exc)]
    gates = {}
    for entry in getattr(mod, 'GATES', []) or []:
        try:
            name, extra, _need = entry[0], list(entry[1]), entry[2]
        except Exception:  # noqa: BLE001
            continue
        gates[str(name)] = set(str(x) for x in extra)
    negatives = {str(e[0]) for e in (getattr(mod, 'NEGATIVES', []) or []) if e}
    skipped = dict(getattr(mod, 'SKIPPED', {}) or {})
    return gates, negatives, skipped, []


def audit(root: Path) -> dict:
    issues: list[str] = []
    gates, man_issues = load_manifest(root)
    issues.extend(man_issues)
    by_id = {g['id']: g for g in gates}
    by_stem = {g['stem']: g for g in gates}
    fatal = [g for g in gates if g['level'] == 'fatal']

    ci_path = root / CI_REL
    ci_text = ci_path.read_text(encoding='utf-8') if ci_path.exists() else ''
    if not ci_text:
        issues.append('缺少 %s（CI 不在 = 无从确认门禁真的会被执行）' % CI_REL)
    ci_hit = ci_coverage(ci_text, gates) if ci_text else {}

    of_gates, negatives, skipped, of_issues = load_of_gates(root)
    issues.extend(of_issues)

    def of_gates_hit(g: dict) -> bool:
        """gate_of_gates 的 GATES 列表里是否有同名脚本且参数齐备。"""
        if g['stem'] not in of_gates:
            return False
        extra = of_gates[g['stem']]
        return all(f in extra for f in g['flags'])

    missing_exec: list[str] = []
    missing_neg: list[str] = []
    for g in fatal:
        if g['id'] not in ci_hit and not of_gates_hit(g):
            missing_exec.append(g['id'])
            issues.append(
                '❌ %s（fatal）：既未在 ci.yml 被执行，也不在 gate_of_gates.py 的 GATES 里；'
                '修法：在 ci.yml 的 audits 分片加一行 `%s`，或把它加入 gate_of_gates.py GATES'
                % (g['id'], ' '.join(str(x) for x in g['cmd'])))
        if g['stem'] not in negatives and g['id'] not in skipped:
            missing_neg.append(g['id'])
            issues.append(
                '❌ %s（fatal）：没有反例自测；修法：在 gate_of_gates.py NEGATIVES 里登记一支能打红 '
                '`%s` 的反例，或在 SKIPPED 写明做不到的原因' % (g['id'], g['stem']))

    # 反向对账：注册表里不许有 manifest 没登记的孤儿项（门禁从清单里删了、自测还留着）。
    for stem in sorted(of_gates):
        if stem not in by_stem:
            issues.append('⚠️ gate_of_gates.py GATES 里的 %s 不在 gate_manifest.json（孤儿自测）' % stem)
    for stem in sorted(negatives):
        if stem not in by_stem:
            issues.append('⚠️ gate_of_gates.py NEGATIVES 里的 %s 不在 gate_manifest.json（孤儿反例）' % stem)
    for sid in sorted(skipped):
        if sid not in by_id:
            issues.append('⚠️ gate_of_gates.py SKIPPED 里的 %s 不在 gate_manifest.json（孤儿豁免）' % sid)

    return {
        'total': len(gates),
        'fatal': len(fatal),
        'ci': ci_hit,
        'of_gates': of_gates,
        'negatives': sorted(negatives),
        'skipped': skipped,
        'missing_exec': missing_exec,
        'missing_neg': missing_neg,
        'issues': issues,
    }


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description='门禁覆盖元校验：manifest × ci.yml × gate_of_gates')
    ap.add_argument('--fatal', action='store_true', help='有缺失即 exit 1')
    ap.add_argument('--json', action='store_true', help='输出机器可读 JSON')
    ap.add_argument('--root', default=str(ROOT), help='仓库根（默认脚本所在仓库）')
    args = ap.parse_args(argv)

    root = Path(args.root).resolve()
    data = audit(root)
    if args.json:
        print(json.dumps(data, ensure_ascii=False, indent=2, default=list))
        return 1 if (args.fatal and data['issues']) else 0

    print('门禁覆盖审计：manifest %d 支（fatal %d / warn %d）'
          % (data['total'], data['fatal'], data['total'] - data['fatal']))
    print('  CI 直接/间接覆盖 %d 支；gate_of_gates GATES %d 支 / NEGATIVES %d 支 / SKIPPED %d 支'
          % (len(data['ci']), len(data['of_gates']), len(data['negatives']), len(data['skipped'])))
    for sid, why in sorted(data['skipped'].items()):
        print('  ℹ️ SKIPPED %s：%s' % (sid, why))
    for gid in data['missing_exec']:
        print('  ❌ 执行覆盖缺失：%s' % gid)
    for gid in data['missing_neg']:
        print('  ❌ 反例覆盖缺失：%s' % gid)
    for issue in data['issues']:
        if not issue.startswith(('❌ ', '⚠️ ')):
            print('  ❌ ' + issue)
    if data['issues']:
        print('\n门禁覆盖审计：发现 %d 处问题（%d 支 fatal 门禁未被执行、%d 支无 反例自测）'
              % (len(data['issues']), len(data['missing_exec']), len(data['missing_neg'])))
        return 1 if args.fatal else 0

    print('  ✅ 全部 %d 支 fatal 门禁都有执行入口（CI / gate_of_gates），'
          '且都有反例自测或 SKIPPED 豁免说明' % data['fatal'])
    print('门禁覆盖审计通过 ✅')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
