#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 四层分层审计（kernel / base / domain / surface，L0–L3）。

## 四层与允许的方向
    L0 kernel   —— 内核契约层：谁都不依赖它之外的层（契约）
    L1 base     —— 底座层：网络 + 硬盘
    L2 domain   —— 逻辑层：API 与服务
    L3 surface  —— 展示层：UI 及其它

**依赖只能向下**（surface → domain → base → kernel）。

## 两个"合法性例外"（装配根 / 类型门面）
1. `domain/domain_bridge.dart`、`surface/surface_bridge.dart`：每层的**装配根**。
2. `surface/types.dart`：展示层的**类型门面**。

## platform 层（非 L 编号的五层之一）
只许依赖 kernel（AGENTS §1）。违反即违规。

## 扫描范围（第 3 批审查后加固）
- **import 写法**：单/双引号、`r'...'`、三引号、`package:ohgithublost/...` 自引用、
  `import ... if (...) '...'` 条件导入的所有分支、`part` / `part of`、`export`。
  此前只认「行首单引号 import」，双引号 / 三引号 / 条件分支 / package 自引用
  全都能绕过。
- **顶层目录**：`lib/` 下未登记的目录或根文件直接判违规（新增 `lib/media/`
  之类的层不会被静默漏统计）。

## 用法
    python3 tool/layer_audit.py            # 打印报告
    python3 tool/layer_audit.py --fatal    # 有违规即退出 1（供 CI 使用）
"""
import argparse
import os
import re
import sys
from pathlib import Path

# ★ 门禁定根：CI 里若 CWD 不在仓库根，相对 'lib' 会扫到 0 文件却报绿。
REPO_ROOT = Path(__file__).resolve().parent.parent

LAYERS = ['kernel', 'base', 'domain', 'surface']
LAYER_LABEL = {'kernel': 'L0 kernel', 'base': 'L1 base',
               'domain': 'L2 domain', 'surface': 'L3 surface'}
RANK = {name: index for index, name in enumerate(LAYERS)}
# platform 层：仅依赖 kernel。
PLATFORM_ONLY_KERNEL = {'platform'}
# 允许出现在 lib/ 顶层的目录与文件（其余即「未登记的顶层目录/文件」）。
# ★ Mod 扩展宿主层（L2.5）：arch_audit 已登记 mod 矩阵，本旧门禁同步放行顶层目录
#   （mod 不在 LAYERS 四层内，逐文件依赖边由 arch_audit 的 mod 矩阵负责）。
ALLOWED_TOP_DIRS = {'kernel', 'base', 'domain', 'surface', 'platform', 'mod', 'contract'}
ALLOWED_ROOT_FILES = {'main.dart'}

# 允许跨层 import 自己的"装配根 / 门面"。
ALLOW = {
    'domain/domain_bridge.dart',
    'surface/surface_bridge.dart',
    'surface/types.dart',
}

# 本包名（用于 `package:ohgithublost/...` 自引用的解析）。
SELF_PKG = 'ohgithublost'

# 一条 import/export 语句（可跨行，以分号结尾）。
DEP_STMT_RE = re.compile(r'^\s*(?:import|export)\b.*?;', re.M | re.S)
# 语句内的字符串字面量（单/双引号、三引号、可选 r 前缀）。
STRING_RE = re.compile(r"""(?:^|[^A-Za-z0-9_$])(?:r)?('''|\"\"\"|'|\")(.*?)\1""", re.S)
# part / part of
PART_RE = re.compile(r'^\s*part\s+(?:of\s+)?(?:r)?[\'"]([^\'"]+)[\'"]', re.M)


def layer_of(rel):
    parts = rel.split('/')
    return parts[0] if parts and parts[0] in LAYERS else None


def resolve_uri(rel, uri):
    """把 import 的 URI 解析成相对 lib/ 的路径。

    返回 (target, kind)：
      - kind='self'   → 解析成功，target 是相对 lib/ 的路径
      - kind='dart'   → dart: 内置库（不是层间依赖边）
      - kind='third'  → 第三方 package（不是层间依赖边）
      - kind='escape' → 解析后跑到 lib/ 之外（违规）
    """
    if uri.startswith('dart:'):
        return uri, 'dart'
    if uri.startswith('package:'):
        if uri.startswith('package:%s/' % SELF_PKG):
            return uri[len('package:%s/' % SELF_PKG):], 'self'
        return uri, 'third'
    target = os.path.normpath(
        os.path.join(os.path.dirname(rel), uri)).replace(os.sep, '/')
    if target.startswith('../') or target == '..':
        return target, 'escape'
    return target, 'self'


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--lib', default=str(REPO_ROOT / 'lib'))
    parser.add_argument('--fatal', action='store_true')
    args = parser.parse_args()

    violations = []
    total = 0

    # ① 未登记的顶层目录 / 文件（新增的层不会被静默漏统计）。
    try:
        top = sorted(os.listdir(args.lib))
    except OSError as error:
        print('::error::无法读取 lib 目录：%s' % error)
        return 1
    for entry in top:
        full = os.path.join(args.lib, entry)
        if os.path.isdir(full):
            if entry not in ALLOWED_TOP_DIRS:
                violations.append((entry + '/', '-', '未登记的顶层目录'))
        elif entry.endswith('.dart') and entry not in ALLOWED_ROOT_FILES:
            violations.append((entry, '-', '未登记的顶层文件'))

    for dirpath, _dirs, files in os.walk(args.lib):
        for name in sorted(files):
            if not name.endswith('.dart'):
                continue
            full = os.path.join(dirpath, name)
            rel = os.path.relpath(full, args.lib).replace(os.sep, '/')
            lay = layer_of(rel)
            is_platform = rel.startswith('platform/')
            if lay is None and not is_platform:
                continue
            total += 1
            if rel in ALLOW:
                continue
            with open(full, encoding='utf-8') as handle:
                text = handle.read()

            # ② import / export：整条语句内所有字符串都按 URI 校验
            #    （覆盖条件导入的所有分支；`if (dart.library.io) '...'`）。
            uris = []
            for stmt in DEP_STMT_RE.findall(text):
                for _quote, body in STRING_RE.findall(stmt):
                    if body:
                        uris.append(body)
            # ③ part / part of 也是依赖边：part 与被 part 的库必须同层。
            for uri in PART_RE.findall(text):
                uris.append(uri)

            for uri in uris:
                target, kind = resolve_uri(rel, uri)
                if kind in ('dart', 'third'):
                    continue
                if kind == 'escape':
                    violations.append(
                        (rel, uri, '依赖解析到 lib/ 之外（%s）' % target))
                    continue
                tlay = layer_of(target)
                if is_platform:
                    if tlay is not None and tlay != 'kernel':
                        violations.append(
                            (rel, uri, 'platform 只许依赖 kernel，发现 %s' % tlay))
                    continue
                if tlay is None or tlay == lay or tlay == 'kernel':
                    continue  # 同层 / 内核契约：允许
                if RANK[tlay] > RANK[lay]:
                    violations.append((rel, uri, '向上依赖 %s' % tlay))
                else:
                    violations.append((rel, uri, '%s 应经桥/门面' % tlay))

    print('文件总数：%d' % total)
    if total == 0:
        print('::error::分层审计扫描到 0 个 Dart 文件（--lib=%s 无效？）' % args.lib)
        return 1
    print('违规：%d 处' % len(violations))
    for rel, imp, why in violations:
        print('  %-46s %-42s %s' % (rel, imp, why))
    if args.fatal and violations:
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
