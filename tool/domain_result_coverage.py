#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · `DomainResult` 领域接入覆盖门禁（v3 P2 · M-04 / P2-06）。

统计 `lib/domain` 与 `lib/surface` 中：
- `Future<DomainResult` 的出现次数（返回 `DomainResult` 的异步方法/签名）；
- 引用 `DomainResult` 的文件数（真正接入的文件面）。

用法：
    python3 tool/domain_result_coverage.py             # 打印中文报告
    python3 tool/domain_result_coverage.py --fatal     # 低于阈值即退出 1
    python3 tool/domain_result_coverage.py --json      # 机器可读 JSON
    python3 tool/domain_result_coverage.py --fatal --json

阈值：`Future<DomainResult` ≥ 5 处 且 引用文件 ≥ 2 个。
输出首行固定：`DomainResult 覆盖：X 处 Future<DomainResult> / Y 文件`
JSON：`{covered, files, ratio, byFile, min_occurrences, min_files, ok}`
（`covered` 为 `Future<DomainResult` 出现次数，与 v3 计划口径一致）。
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# ★ 门禁定根：与 CWD 无关（CI 里 CWD 未必在仓库根）。
SCAN_DIRS = ('lib/domain', 'lib/surface')
FUTURE_RE = re.compile(r'Future<DomainResult\b')
REF_RE = re.compile(r'\bDomainResult\b')
MIN_OCCURRENCES = 5
MIN_FILES = 2


def scan() -> dict:
    occurrences = 0
    files = 0
    by_file: dict[str, dict[str, int]] = {}
    for rel_dir in SCAN_DIRS:
        base = ROOT / rel_dir
        if not base.is_dir():
            continue
        for path in sorted(base.rglob('*.dart')):
            text = path.read_text(encoding='utf-8', errors='replace')
            fut = len(FUTURE_RE.findall(text))
            ref = len(REF_RE.findall(text))
            if fut == 0 and ref == 0:
                continue
            rel = str(path.relative_to(ROOT)).replace('\\', '/')
            by_file[rel] = {'future': fut, 'refs': ref}
            occurrences += fut
            if ref > 0:
                files += 1
    total_fut = occurrences
    ratio = round(total_fut / MIN_OCCURRENCES, 3) if MIN_OCCURRENCES else 0.0
    ok = total_fut >= MIN_OCCURRENCES and files >= MIN_FILES
    return {
        'covered': total_fut,
        'files': files,
        'ratio': ratio,
        'byFile': by_file,
        'min_occurrences': MIN_OCCURRENCES,
        'min_files': MIN_FILES,
        'ok': ok,
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--fatal', action='store_true')
    ap.add_argument('--json', action='store_true')
    args = ap.parse_args()

    data = scan()
    if args.json:
        print(json.dumps(data, ensure_ascii=False, indent=2))
    else:
        print(
            f"DomainResult 覆盖：{data['covered']} 处 Future<DomainResult> / "
            f"{data['files']} 文件")
        for rel, stat in sorted(data['byFile'].items()):
            print(f"  {rel}: Future<DomainResult> {stat['future']} / 引用 {stat['refs']}")
        print(
            f"阈值：Future<DomainResult> ≥ {MIN_OCCURRENCES} 且文件 ≥ {MIN_FILES}"
            f"（当前 {'通过' if data['ok'] else '未通过'}）")
    if args.fatal and not data['ok']:
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
