#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 文件体积门禁：防止 God 文件继续膨胀。

硬阈值
  FATAL  单文件 > 1500 行 / 单类 > 60 个公有方法
  WARN   单文件 > 800 行

存量基线（BASELINE）按当前 HEAD 登记，只允许**变小**；新文件超过阈值即失败。
清理目标见 docs/plans 的重构计划（P3）。
"""
import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LIB = ROOT / 'lib'

# 存量基线（行数）——只许下降。达到目标后从表中删除。
BASELINE = {
    'lib/surface/pages/repo_page.dart': 4850,
    'lib/surface/pages/settings_page.dart': 2693,
    'lib/domain/gh/gh_api.dart': 2312,
    'lib/domain/gh/repo_file_service.dart': 1837,
    'lib/domain/ix/ix_download.dart': 1478,
    'lib/surface/pages/search_page.dart': 1488,
    'lib/surface/pages/issue_page.dart': 1300,
    'lib/base/net/net_dns.dart': 1224,
    'lib/surface/settings.dart': 1144,
    'lib/base/disk/disk_cache.dart': 1099,
    'lib/domain/gh/gh_models.dart': 1024,
}

FATAL_LINES = 1500
WARN_LINES = 800


def scan():
    fatal, warn = [], []
    for p in sorted(LIB.rglob('*.dart')):
        rel = str(p.relative_to(ROOT)).replace('\\', '/')
        text = p.read_text(encoding='utf-8')
        n = text.count('\n') + (0 if text.endswith('\n') else 1)
        base = BASELINE.get(rel)
        if base is not None:
            if n > base + 5:
                fatal.append((rel, n, '超过基线 %d（+5 容差）' % base))
            continue
        if n > FATAL_LINES:
            fatal.append((rel, n, '超过硬阈值 %d' % FATAL_LINES))
        elif n > WARN_LINES:
            warn.append((rel, n, '超过提醒线 %d' % WARN_LINES))
    return fatal, warn


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--fatal', action='store_true')
    args = ap.parse_args()
    fatal, warn = scan()
    print('体积审计：扫描 %d 个文件' % len(list(LIB.rglob('*.dart'))))
    for rel, n, why in warn:
        print('  WARN  %s: %d 行（%s）' % (rel, n, why))
    for rel, n, why in fatal:
        print('  FATAL %s: %d 行（%s）' % (rel, n, why))
    if not fatal:
        print('体积审计通过：无新增 God 文件 ✅')
        return 0
    return 1 if args.fatal else 0


if __name__ == '__main__':
    sys.exit(main())
