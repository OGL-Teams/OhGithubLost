#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 架构度量快照（arch_snapshot · 架构升级 v3 / P0-01）。

## 为什么有它
`ARCHITECTURE_UPGRADE_V3_OPERATIONAL_PLAN.md` §1 的体量 / 引用数字必须可复算：
每个 Phase 末复跑本脚本并与基线对比，劣化超阈值即拦下（门禁 `size.arch_snapshot`，warn 级）。

## 统计口径（全部纯 Python 遍历，按 REPO_ROOT 定根，CWD 无关）
- 层体量：`lib/<层>/**/*.dart` 的文件数与行数（7 层：kernel / base / platform /
  domain / surface / mod / contract；`lib/main.dart` 单列 root）；
- Top10 大文件：`lib/**/*.dart` 按行数降序前 10；
- 测试：`test/**/*.dart` 文件数与 `test(` 出现次数；
- `DomainResult` 领域覆盖：`lib/domain` + `lib/surface` 中含 `DomainResult` 的文件数
  （等价 `rg -l 'DomainResult' lib/domain lib/surface | wc -l`）；
- `OgLDomainBus.instance.on(` 订阅数（`OgLDomainBus.emit(` 发射数一并给出）；
- 辅助指标：`FormController` 页面数、`OgLPageScaffold` / `OgLAsyncSection` 消费页数、
  `Semantics(`、`liveRegion`、页面 `setState(`、`Map<String, dynamic>` 计数。

## 用法与退出语义
    python3 tool/arch_snapshot.py              # 打印快照（报告模式，rc=0）
    python3 tool/arch_snapshot.py --json       # 机器可读
    python3 tool/arch_snapshot.py --write      # 写基线 tool/arch_baseline_v3.json
    python3 tool/arch_snapshot.py --check      # 与基线对比；任一指标偏差超过
                                               # 20%（行数/文件数，基线为 0 的指标跳过）
                                               # 或基线缺失 → rc=1，否则 rc=0
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
BASELINE = REPO_ROOT / 'tool' / 'arch_baseline_v3.json'
VERSION = 'v28.0.0'
LAYERS = ('kernel', 'base', 'platform', 'domain', 'surface', 'mod', 'contract')
THRESHOLD = 0.20  # 相对基线允许的最大偏差（20%）

TEST_CASE_RE = re.compile(r'\btest\s*\(')
SUB_RE = re.compile(r'OgLDomainBus\s*\.\s*instance\s*\.\s*on\s*\(')
EMIT_RE = re.compile(r'OgLDomainBus\s*\.\s*emit\s*\(')


def _read(path: Path) -> str:
    return path.read_text(encoding='utf-8-sig', errors='replace')


def _line_count(text: str) -> int:
    if not text:
        return 0
    return text.count('\n') + (0 if text.endswith('\n') else 1)


def snapshot(root: Path) -> dict:
    lib = root / 'lib'
    dart_files = sorted(lib.rglob('*.dart')) if lib.is_dir() else []

    layers = {name: {'files': 0, 'lines': 0} for name in LAYERS}
    root_files = {'files': 0, 'lines': 0}
    file_rows = []
    for path in dart_files:
        rel = path.relative_to(lib).as_posix()
        text = _read(path)
        lines = _line_count(text)
        file_rows.append({'file': 'lib/%s' % rel, 'lines': lines})
        if '/' not in rel:
            root_files['files'] += 1
            root_files['lines'] += lines
            continue
        top = rel.split('/', 1)[0]
        if top in layers:
            layers[top]['files'] += 1
            layers[top]['lines'] += lines

    top_files = sorted(file_rows, key=lambda r: (-r['lines'], r['file']))[:10]

    # 测试体量
    test_dir = root / 'test'
    test_files = sorted(test_dir.rglob('*.dart')) if test_dir.is_dir() else []
    test_cases = 0
    for path in test_files:
        test_cases += len(TEST_CASE_RE.findall(_read(path)))

    # 引用类指标
    domain_result_files = []
    for sub in ('domain', 'surface'):
        base = lib / sub
        if not base.is_dir():
            continue
        for path in sorted(base.rglob('*.dart')):
            if 'DomainResult' in _read(path):
                domain_result_files.append(path.relative_to(root).as_posix())

    subs = 0
    emits = 0
    semantics = 0
    live_region = 0
    set_state = 0
    map_dynamic = 0
    for path in dart_files:
        text = _read(path)
        subs += len(SUB_RE.findall(text))
        emits += len(EMIT_RE.findall(text))
        rel = path.relative_to(lib).as_posix()
        if rel.startswith('surface/'):
            semantics += text.count('Semantics(')
            live_region += text.count('liveRegion')
            if rel.startswith('surface/pages/'):
                set_state += text.count('setState(')
                map_dynamic += text.count('Map<String, dynamic>')

    pages_dir = lib / 'surface' / 'pages'
    page_texts = []
    if pages_dir.is_dir():
        for path in sorted(pages_dir.rglob('*.dart')):
            page_texts.append(_read(path))

    def _pages_with(needle: str) -> int:
        return sum(1 for t in page_texts if needle in t)

    return {
        'version': VERSION,
        'layers': layers,
        'root': root_files,
        'top_files': top_files,
        'tests': {'files': len(test_files), 'cases': test_cases},
        'domain_result_files': len(domain_result_files),
        'domain_result_paths': domain_result_files,
        'event_bus_subs': subs,
        'event_bus_emits': emits,
        'form_pages': _pages_with('FormController'),
        'page_kit': {
            'scaffold': _pages_with('OgLPageScaffold'),
            'async_section': _pages_with('OgLAsyncSection'),
        },
        'semantics': semantics,
        'live_region': live_region,
        'set_state': set_state,
        'map_dynamic': map_dynamic,
    }


def _comparable(snap: dict) -> dict:
    """取出参与基线对比的标量指标（层体量 + 测试 + 引用计数）。"""
    out = {}
    for name in LAYERS:
        layer = snap.get('layers', {}).get(name, {})
        out['layers.%s.files' % name] = layer.get('files', 0)
        out['layers.%s.lines' % name] = layer.get('lines', 0)
    out['tests.files'] = snap.get('tests', {}).get('files', 0)
    out['tests.cases'] = snap.get('tests', {}).get('cases', 0)
    out['domain_result_files'] = snap.get('domain_result_files', 0)
    out['event_bus_subs'] = snap.get('event_bus_subs', 0)
    return out


# 绝对变化下限（防小层噪声）：相对超阈值且绝对变化不小于以下值才判偏差。
# 文件数类指标至少变 3 个、行数类至少变 250 行、其它计数至少变 5 —— 小层（如 contract）
# 多一个文件不会反复触发基线告警，大层 20% 以上的真实膨胀仍会被拦下。
MIN_ABS_DELTA = {'files': 3, 'lines': 250, 'default': 5}


def _abs_floor(key: str) -> int:
    for suffix, floor in MIN_ABS_DELTA.items():
        if suffix != 'default' and key.endswith('.' + suffix):
            return floor
    return MIN_ABS_DELTA['default']


def compare(current: dict, baseline: dict, threshold: float = THRESHOLD):
    """返回 [(指标, 基线值, 当前值, 相对变化), ...]（仅列超阈值项）。"""
    cur = _comparable(current)
    base = _comparable(baseline)
    bad = []
    for key, base_value in sorted(base.items()):
        cur_value = cur.get(key, 0)
        if base_value == 0:
            if cur_value != 0 and abs(cur_value) >= _abs_floor(key):
                bad.append((key, base_value, cur_value, None))
            continue
        delta = (cur_value - base_value) / base_value
        if abs(delta) > threshold and abs(cur_value - base_value) >= _abs_floor(key):
            bad.append((key, base_value, cur_value, delta))
    return bad


def format_report(snap: dict) -> list[str]:
    lines = ['架构度量快照（arch_snapshot · %s）' % snap['version']]
    lines.append('层体量（lib/<层>/**/*.dart）：')
    for name in LAYERS:
        layer = snap['layers'][name]
        lines.append('  %-9s %4d 文件 / %6d 行' % (name, layer['files'], layer['lines']))
    lines.append('  %-9s %4d 文件 / %6d 行（lib/main.dart 等根文件）'
                 % ('root', snap['root']['files'], snap['root']['lines']))
    lines.append('Top10 大文件：')
    for i, row in enumerate(snap['top_files'], 1):
        lines.append('  %2d. %-58s %6d 行' % (i, row['file'], row['lines']))
    lines.append('测试：%d 文件 / %d 用例（test( 计数）'
                 % (snap['tests']['files'], snap['tests']['cases']))
    lines.append('DomainResult 领域覆盖：%d 文件（lib/domain + lib/surface 含 DomainResult）'
                 % snap['domain_result_files'])
    lines.append('事件总线：订阅 %d 处（OgLDomainBus.instance.on）/ 发射 %d 处（OgLDomainBus.emit）'
                 % (snap['event_bus_subs'], snap['event_bus_emits']))
    lines.append('辅助指标：FormController 页 %d / OgLPageScaffold 页 %d / OgLAsyncSection 页 %d / '
                 'Semantics(%d) / liveRegion(%d) / setState(%d) / Map<String, dynamic>(%d)'
                 % (snap['form_pages'], snap['page_kit']['scaffold'],
                    snap['page_kit']['async_section'], snap['semantics'],
                    snap['live_region'], snap['set_state'], snap['map_dynamic']))
    return lines


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description='OGL 架构度量快照（arch_snapshot v3）')
    ap.add_argument('--root', default=str(REPO_ROOT), help='项目根目录（默认仓库根）')
    ap.add_argument('--json', action='store_true', help='输出机器可读 JSON')
    ap.add_argument('--write', '--write-baseline', dest='write', action='store_true',
                    help='把当前快照写入基线 tool/arch_baseline_v3.json')
    ap.add_argument('--check', action='store_true',
                    help='与基线对比；偏差超阈值（默认 20%%）或基线缺失 → rc=1')
    ap.add_argument('--threshold', type=float, default=THRESHOLD,
                    help='允许的相对偏差（默认 0.20）')
    args = ap.parse_args(argv)

    root = Path(args.root).resolve()
    lib = root / 'lib'
    if not lib.is_dir():
        msg = '无法读取 lib 目录：%s' % lib
        if args.json:
            print(json.dumps({'ok': False, 'error': msg}, ensure_ascii=False))
        else:
            print('::error::%s' % msg)
        return 1

    snap = snapshot(root)
    total_files = sum(layer['files'] for layer in snap['layers'].values()) + snap['root']['files']

    if args.write:
        payload = {
            'schema': 1,
            'version': VERSION,
            'comment': 'arch_snapshot.py --write 生成的基线；--check 对偏差 >20% 报警。'
                       '升/降基线须单独提交并在 commit message 写 baseline-bump 与理由。',
            'threshold': args.threshold,
            'snapshot': snap,
        }
        target = root / 'tool' / 'arch_baseline_v3.json'
        target.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + '\n',
                          encoding='utf-8')
        if args.json:
            print(json.dumps({'ok': True, 'written': str(target),
                              'snapshot': snap}, ensure_ascii=False, indent=2))
        else:
            print('\n'.join(format_report(snap)))
            print('已写入基线：%s' % target.relative_to(root).as_posix())
        return 0

    if args.check:
        base_path = root / 'tool' / 'arch_baseline_v3.json'
        if not base_path.is_file():
            msg = '缺少基线 %s，请先运行 python3 tool/arch_snapshot.py --write' \
                  % base_path.relative_to(root).as_posix()
            if args.json:
                print(json.dumps({'ok': False, 'error': msg}, ensure_ascii=False))
            else:
                print('::error::%s' % msg)
            return 1
        try:
            payload = json.loads(base_path.read_text(encoding='utf-8'))
            baseline = payload.get('snapshot', payload)
        except (OSError, ValueError) as error:
            msg = '基线无法解析：%s（%s）' % (base_path.name, error)
            if args.json:
                print(json.dumps({'ok': False, 'error': msg}, ensure_ascii=False))
            else:
                print('::error::%s' % msg)
            return 1
        bad = compare(snap, baseline, args.threshold)
        ok = not bad
        if args.json:
            print(json.dumps({
                'ok': ok,
                'files_scanned': total_files,
                'threshold': args.threshold,
                'baseline': str(base_path.relative_to(root).as_posix()),
                'deviations': [
                    {'metric': k, 'baseline': b, 'current': c,
                     'delta': None if d is None else round(d, 4)}
                    for k, b, c, d in bad
                ],
                'snapshot': snap,
            }, ensure_ascii=False, indent=2))
        else:
            print('\n'.join(format_report(snap)))
            print('基线对比（%s，阈值 ±%d%%）：%d 项指标，偏差超阈值 %d 处'
                  % (base_path.relative_to(root).as_posix(),
                     int(round(args.threshold * 100)), len(_comparable(snap)), len(bad)))
            for key, base_v, cur_v, delta in bad:
                if delta is None:
                    print('  FAIL %s：基线 %s → 当前 %s（基线为 0 的新增指标）'
                          % (key, base_v, cur_v))
                else:
                    print('  FAIL %s：基线 %s → 当前 %s（%+.1f%%）'
                          % (key, base_v, cur_v, delta * 100))
            if ok:
                print('架构度量检查通过 ✅')
        return 0 if ok else 1

    if args.json:
        print(json.dumps({'ok': True, 'files_scanned': total_files,
                          'snapshot': snap}, ensure_ascii=False, indent=2))
    else:
        print('\n'.join(format_report(snap)))
        print('扫描 %d 文件（lib/**/*.dart）' % total_files)
    return 0


if __name__ == '__main__':
    sys.exit(main())
