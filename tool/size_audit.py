#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 文件体积门禁：防止 God 文件继续膨胀。

硬阈值
  FATAL  单文件 > 1500 行
  WARN   单文件 > 800 行 / 存量基线文件单类 > 60 个公有方法（gh_api.dart 历史例外；仅提醒，不拦截）

存量基线（BASELINE）按当前 HEAD 登记，只允许**变小**；新文件超过阈值即失败。
清理目标见 archive/plans/ 的重构计划（P3）。
"""
import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LIB = ROOT / 'lib'

# 存量基线（行数）——只许下降。达到目标后从表中删除。
# 存量基线（行数）——只许下降。达到目标后从表中删除。
# 值为 `(当前基线上限, 重构目标)`：`--report` 会打印离目标还差多少。
BASELINE = {
    'lib/surface/pages/repo_page.dart': (5905, 400),
    # v28.2：设置页接入 Mod 贡献分组（+2 行）→ 2970 实测。
    # v28.7：按段 part 拆分（918 行）；上限收紧到新基线（只降不升）。
    # audit15 批3B #1/#3/#9/#14：重置按落盘结果分流提示、分组展开偏好改
    # 「唯一 '1' 才采用 + 串行写」、选择行尾值加 Flexible 省略、返回键 tooltip
    # 语义修正（+26 行）→ 944 实测。
    'lib/surface/pages/settings_page.dart': (961, 500),
    'lib/domain/gh/gh_api.dart': (1032, 400),
    # v28.13：审计 b1b 补 base_tree/blob/tree 空值守卫（+12 行）。
    # v28.13：审计 b2b #8（create 走 commitFiles CAS，+11 行）。
    'lib/domain/gh/repo_file_service.dart': (1915, 600),
    # v28：download.stateChanged 事件发射（_emitState + 两处调用）→ 1677。
    # v28.5：下载通知 titleKey（5 处 push，+4 行）。
        # v28.8：分片/收尾/导出三段 part（安全规则，无 protected/static）+1078 行。
    # audit15 批2B #2：全局单增回合号源（_roundSeq，+9 行）。
    # audit15 批4-A #1/#2 + b4c #3-#9 + b4b #2：回合 fetch 串行、终态守卫、
    #   限流/事件/表清理与 engine.close（+128 行）→ 1222 实测。
    'lib/domain/ix/ix_download.dart': (1222, 600),
    'lib/surface/pages/search_page.dart': (1987, 600),
    # v28.4：审计 B1 功能接线（里程碑选择器 + 指派人候选弹窗 +189 行）。
    # v28.5：里程碑 CRUD 弹窗接线（+47 行）。
    'lib/surface/pages/issue_page.dart': (1647, 600),
    # audit15 批2A #2/#13：策略代次（在途旧策略解析不回写缓存）+ 明文 UDP /
    # IPv6 字面量地址过滤（与 DoH 同口径，+13 行）。
    'lib/base/net/net_dns.dart': (1298, 600),
    'lib/surface/settings.dart': (1295, 60),
    # v28.13：审计 b2a D5/D3 修复（回读不造假 + 重读失败归 server，+20 行）。
    # audit15 批4-A #7/#13：purge 串行化 / 写序调整 / 强制清空（+48 行）→ 1232 实测。
    'lib/base/disk/disk_cache.dart': (1232, 600),
    # v28 F10：GhRepo 新增 subscribersCount 字段（真正关注者）。
    'lib/domain/gh/gh_models.dart': (1042, 600),
}

# 单类公有方法上限（`class X { ... }` 里 `  Type name(` 形的方法计数）。
MAX_PUBLIC_METHODS = 60

FATAL_LINES = 1500
WARN_LINES = 800


def _public_methods_per_class(text: str) -> list[tuple[str, int]]:
    """扫 `class X` 块里的公有方法（`  Type name(` 顶层缩进、非下划线/构造）。"""
    out: list[tuple[str, int]] = []
    cur: str | None = None
    cnt = 0
    for line in text.splitlines():
        m = re.match(r'^(?:abstract\s+)?(?:final\s+)?class\s+(\w+)', line)
        if m:
            if cur is not None:
                out.append((cur, cnt))
            cur, cnt = m.group(1), 0
            continue
        if cur is None:
            continue
        m2 = re.match(r'^  (?:Future<[^=;]+>|[A-Za-z_<>?, ]+?)\s+(?!_)(\w+)\s*\(', line)
        if m2 and m2.group(1) != cur and 'class ' not in line:
            cnt += 1
    if cur is not None:
        out.append((cur, cnt))
    return out


def scan():
    fatal, warn = [], []
    for p in sorted(LIB.rglob('*.dart')):
        rel = str(p.relative_to(ROOT)).replace('\\', '/')
        text = p.read_text(encoding='utf-8')
        n = text.count('\n') + (0 if text.endswith('\n') else 1)
        entry = BASELINE.get(rel)
        if entry is not None:
            base = entry[0] if isinstance(entry, tuple) else entry
            if n > base + 5:
                fatal.append((rel, n, '超过基线 %d（+5 容差）' % base))
            # 单类公有方法数也查（此前 docstring 写了没实现）。
            for cls, cnt in _public_methods_per_class(text):
                if cnt > MAX_PUBLIC_METHODS and not rel.endswith('gh_api.dart'):
                    # 存量类超 60 公有方法：按 WARN 提醒（见 docstring 口径）。
                    warn.append((rel, cnt, '类 %s 公有方法 %d > %d' % (cls, cnt, MAX_PUBLIC_METHODS)))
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
    # 存量基线离目标的差距（不失败，只提示）。
    gaps = []
    for rel, (base, target) in BASELINE.items():
        p = ROOT / rel
        if not p.exists():
            continue
        n = p.read_text(encoding='utf-8').count('\n')
        if n > target:
            gaps.append('%s %d→%d' % (rel.split('/')[-1], n, target))
    if gaps:
        print('  （存量基线离重构目标还差：%s）' % '；'.join(gaps))
    if not fatal:
        print('体积审计通过：无新增 God 文件 ✅')
        return 0
    return 1 if args.fatal else 0


if __name__ == '__main__':
    sys.exit(main())
