#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 架构升级 v2 分层依赖矩阵审计（arch_audit）。

## 用法
    python3 tool/arch_audit.py                  # 打印中文审计报告
    python3 tool/arch_audit.py --fatal          # 有违规即退出 1（供 CI / 门禁）
    python3 tool/arch_audit.py --json           # 输出机器可读 JSON
    python3 tool/arch_audit.py --list-rules     # 打印分层矩阵与例外白名单
    python3 tool/arch_audit.py --root <DIR>     # 扫描指定项目的 lib/（默认仓库根，CWD 无关）

## 分层依赖矩阵（源层 → 允许依赖的层）
    kernel   → kernel                                     （L0 内核契约层）
    base     → kernel, base                               （L1 底座：网络 / 硬盘 / 日志）
    platform → kernel, platform                           （L1 平台能力门面）
    domain   → kernel, base, domain                       （L2 领域逻辑）
    surface  → kernel, platform, domain, base, surface    （L3 展示层）
    mod      → kernel, base, domain, mod, contract        （若存在；禁止 surface）
    contract → dart:* 与 kernel, contract                 （若存在；禁止第三方包与其它层）
    main.dart→ 全部层                                      （lib/main.dart 装配根）

    其它未登记的顶层目录 / 根文件 → 违规
    （登记目录与 layer_audit 的 ALLOWED_TOP_DIRS 一致：
      kernel / base / domain / surface / platform，若已有 mod / contract 目录也登记）。

## 例外白名单（跨层但合法的装配根 / 门面）
    surface/surface_bridge.dart
    surface/types.dart
    domain/domain_bridge.dart
    base/base_bridge.dart
    lib/main.dart（装配根，矩阵内已放行全部层，同时列入白名单备查）

## 扫描口径
    - 只扫 `lib/**/*.dart`；根目录由 REPO_ROOT = Path(__file__).resolve().parent.parent
      决定，与 CWD 无关。
    - 解析 import / export / part / part of：
      单/双引号、三引号、`r'...'` 原始字符串、`package:ohgithublost/...` 自引用、
      相对路径归一化、条件导入 `import ... if (...) '...'` 的所有分支。
    - 注释被剔除（支持嵌套块注释），字符串内的伪 import 语句不会被误判。
    - 相对路径越出 lib/ 视为违规；未登记的源/目标层视为违规。

## 输出
    首行固定：`分层审计 v2（arch_audit）：扫描 N 文件，违规 M 处`
    每条违规：`<相对仓库根的路径>:<行号>  <源层>→<目标层>  (import '<URI>')`
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
from pathlib import Path

# ★ 门禁定根：CI 里若 CWD 不在仓库根，相对 'lib' 会扫到 0 文件却报绿。
REPO_ROOT = Path(__file__).resolve().parent.parent

# 本包名（用于 `package:ohgithublost/...` 自引用的解析）。
SELF_PKG = 'ohgithublost'

# 固定的顶层登记目录（与 layer_audit.ALLOWED_TOP_DIRS 一致）。
BASE_TOP_DIRS = ('kernel', 'base', 'domain', 'surface', 'platform')
# 可选目录：存在才登记进矩阵。
OPTIONAL_TOP_DIRS = ('mod', 'contract')
# 顶层唯一允许的根文件（装配根）。
ALLOWED_ROOT_FILES = ('main.dart',)

# 分层依赖矩阵：源层 → 允许依赖的层集合。
# 'main' 是 lib/main.dart 装配根，允许全部层（额外放行下面所有层名）。
MATRIX = {
    'kernel': {'kernel'},
    # ★ 评审裁决（2026-12-22）：platform 是位于 base 之下的能力门面（只依赖 kernel），
    #   base 需要平台探测（ogLDetectPlatform）等能力，允许 base → platform。
    'base': {'kernel', 'base', 'platform'},
    'platform': {'kernel', 'platform', 'contract'},
    'domain': {'kernel', 'base', 'domain'},
    # ★ v2 收紧：surface 不得直接依赖 base / domain 实现（装配根 surface_bridge 与
    #   类型门面 types.dart 在 ALLOW 白名单里）；surface 只可依赖 domain/contract/*（契约类型）。
    'surface': {'kernel', 'platform', 'surface'},
    'mod': {'kernel', 'base', 'domain', 'mod', 'contract', 'platform'},
    'contract': {'kernel', 'contract'},  # 另：dart:* 放行；第三方包放行与否见 check
}
# 装配根 main.dart：允许依赖全部已知层。
MAIN_ALLOWED = set(BASE_TOP_DIRS) | set(OPTIONAL_TOP_DIRS)

# 跨层但合法的例外白名单（相对 lib/ 的路径）。
ALLOW = {
    'surface/surface_bridge.dart',
    'surface/types.dart',
    'domain/domain_bridge.dart',
    'base/base_bridge.dart',
    'main.dart',
}

# 跨层前缀特批（仅层间契约类型区，不含实现）：
#   - surface → domain/contract/*（R-ARCH-10）
#   - mod     → domain/contract/*（R-ARCH-11；domain/gh/ports/ 待 P2-01 建目录后再评审追加）
PREFIX_ALLOW = {
    'surface': ('domain/contract/',),
    'mod': ('domain/contract/',),
}

# contract 层额外禁用项（dart:* 整体放行，但这两类一律违规，R-ARCH-12）。
CONTRACT_FORBIDDEN = ('dart:io', 'package:flutter/')

# 规则清单（`--list-rules --json` 输出；与 tool/arch_rules.json 同步维护）。
ARCH_RULES = [
    {'id': 'R-ARCH-01', 'desc': 'kernel（L0）只允许依赖 kernel。'},
    {'id': 'R-ARCH-02', 'desc': 'base（L1）允许依赖 kernel / base / platform。'},
    {'id': 'R-ARCH-03', 'desc': 'platform（L1 平台能力门面）允许依赖 kernel / platform / contract。'},
    {'id': 'R-ARCH-04', 'desc': 'domain（L2）允许依赖 kernel / base / domain；domain/contract 属层内。'},
    {'id': 'R-ARCH-05', 'desc': 'surface（L3）允许依赖 kernel / platform / surface；不得直连 base / domain 实现。'},
    {'id': 'R-ARCH-06', 'desc': 'mod（L2.5）允许依赖 kernel / base / platform / mod / contract；禁止 surface 与 domain 实现。'},
    {'id': 'R-ARCH-07', 'desc': 'contract（L0.5）允许依赖 kernel / contract 与 dart:*；禁止第三方包与其它层。'},
    {'id': 'R-ARCH-08', 'desc': '未登记的顶层目录 / 根 .dart 文件即违规。'},
    {'id': 'R-ARCH-09', 'desc': 'lib/main.dart 是装配根，允许依赖全部已登记层。'},
    {'id': 'R-ARCH-10', 'desc': 'surface → domain/contract/* 前缀放行（仅层间契约类型）。'},
    {'id': 'R-ARCH-11', 'desc': 'mod → domain/contract/* 前缀放行（仅层间契约类型）。'},
    {'id': 'R-ARCH-12', 'desc': 'contract 层禁止 dart:io 与 package:flutter/。'},
    {'id': 'R-ARCH-13', 'desc': '跨层白名单 ALLOW 五项；新增须主代理评审。'},
    {'id': 'R-ARCH-14', 'desc': '相对路径解析后越出 lib/ 即违规。'},
]

# 可选：把矩阵/白名单导出到 tool/arch_rules.json（唯一可导出的矩阵副本）；
# 文件存在时以它为准（改矩阵必须改 JSON），缺失时退回上面内置默认值。
_RULES_FILE = REPO_ROOT / 'tool' / 'arch_rules.json'
if _RULES_FILE.exists():
    try:
        _rules_data = json.loads(_RULES_FILE.read_text(encoding='utf-8'))
    except (OSError, ValueError):
        _rules_data = {}
    if isinstance(_rules_data, dict):
        _matrix = _rules_data.get('matrix')
        if isinstance(_matrix, dict):
            for _key, _value in _matrix.items():
                if _key in MATRIX and isinstance(_value, list):
                    MATRIX[_key] = set(_value)
        _prefix = _rules_data.get('prefix_allow')
        if isinstance(_prefix, dict):
            for _key, _value in _prefix.items():
                if isinstance(_value, list):
                    PREFIX_ALLOW[_key] = tuple(_value)
        _allow = _rules_data.get('allow')
        if isinstance(_allow, list):
            ALLOW.clear()
            for _item in _allow:
                if isinstance(_item, str):
                    ALLOW.add(_item[4:] if _item.startswith('lib/') else _item)
        _forbidden = _rules_data.get('contract_forbidden')
        if isinstance(_forbidden, list):
            CONTRACT_FORBIDDEN = tuple(_forbidden)

# 一条 import/export 语句（可跨行，以分号结尾；分号在字符串里已被抹掉）。
DEP_STMT_RE = re.compile(r'^[ \t]*(?:import|export)\b[^;]*;', re.M | re.S)
# part / part of 语句。
PART_STMT_RE = re.compile(r'^[ \t]*part\b[^;]*;', re.M | re.S)

# 字符串字面量：三引号优先于单引号；支持 r 前缀（前面不能是标识符字符）。
RE_TRIPLE_S = r"'''(?:\\[\s\S]|[^\\])*?'''"
RE_TRIPLE_D = r'"""(?:\\[\s\S]|[^\\])*?"""'
RE_SINGLE = r"'(?:\\[\s\S]|[^'\\\n])*'"
RE_DOUBLE = r'"(?:\\[\s\S]|[^"\\\n])*"'
STRING_RE = re.compile(
    r'(?<![A-Za-z0-9_$])(?:r)?(?:%s|%s|%s|%s)'
    % (RE_TRIPLE_S, RE_TRIPLE_D, RE_SINGLE, RE_DOUBLE))


def _scan_literals(text: str):
    """扫描注释与字符串字面量的区间，返回 (注释区间列表, 字符串区间列表)。

    Dart 支持嵌套块注释；字符串支持单/双引号、三引号与 r 原始前缀。
    """
    comments = []
    strings = []
    i = 0
    n = len(text)
    while i < n:
        if text.startswith('//', i):
            j = text.find('\n', i)
            if j < 0:
                j = n
            comments.append((i, j))
            i = j
            continue
        if text.startswith('/*', i):
            depth = 1
            j = i + 2
            while j < n and depth:
                if text.startswith('/*', j):
                    depth += 1
                    j += 2
                elif text.startswith('*/', j):
                    depth -= 1
                    j += 2
                else:
                    j += 1
            comments.append((i, j))
            i = j
            continue
        start = i
        quote_pos = i
        # r 前缀：只有紧挨引号且前面不是标识符字符时才算原始字符串前缀。
        if (text[i] == 'r' and i + 1 < n and text[i + 1] in "'\""
                and (i == 0 or not (text[i - 1].isalnum()
                                    or text[i - 1] in '_$'))):
            quote_pos = i + 1
        c = text[quote_pos] if quote_pos < n else ''
        if c in "'\"":
            if text.startswith(c * 3, quote_pos):
                quote = c * 3
                i = quote_pos + 3
                while i < n:
                    if text.startswith(quote, i):
                        i += 3
                        break
                    i += 1
            else:
                i = quote_pos + 1
                while i < n:
                    if text[i] == '\\' and i + 1 < n:
                        i += 2
                        continue
                    if text[i] == c:
                        i += 1
                        break
                    if text[i] == '\n':
                        # 单行字符串未闭合：停在此行末尾，避免吞掉整个文件。
                        break
                    i += 1
            strings.append((start, i))
            continue
        i += 1
    return comments, strings


def _blank_spans(text: str, spans) -> str:
    """把给定区间替换成空格（保留换行，保证行号偏移不变）。"""
    if not spans:
        return text
    chars = list(text)
    for start, end in spans:
        for k in range(start, end):
            if chars[k] != '\n':
                chars[k] = ' '
    return ''.join(chars)


def extract_uris(text: str):
    """提取文本中所有依赖 URI，返回 [(行号, uri), ...]。

    覆盖 import / export / part / part of；语句内的所有字符串都取出，
    因此条件导入 `import ... if (...) '...'` 的所有分支都会被校验。
    """
    comments, strings = _scan_literals(text)
    # ① 抹掉注释（保留字符串）用于取 URI / 偏移；
    # ② 再抹掉字符串内容，用于可靠地匹配语句结构（避免文档字符串里的伪 import）。
    no_comments = _blank_spans(text, comments)
    structure = _blank_spans(no_comments, strings)

    result = []
    for pattern in (DEP_STMT_RE, PART_STMT_RE):
        for match in pattern.finditer(structure):
            stmt = no_comments[match.start():match.end()]
            for lit in STRING_RE.finditer(stmt):
                raw = lit.group(0)
                if raw.startswith('r') and len(raw) > 1 and raw[1] in "'\"":
                    raw = raw[1:]
                if raw.startswith("'''") or raw.startswith('"""'):
                    uri = raw[3:-3]
                else:
                    uri = raw[1:-1]
                if not uri:
                    continue
                line = text.count('\n', 0, match.start()) + 1
                result.append((line, uri))
    return result


def resolve_uri(rel: str, uri: str):
    """把 import URI 解析成相对 lib/ 的路径。

    返回 (target, kind)：
      - kind='dart'   → dart: 内置库
      - kind='self'   → 解析成功，target 是相对 lib/ 的路径
      - kind='third'  → 第三方 package
      - kind='escape' → 解析后跑到了 lib/ 之外
    """
    if uri.startswith('dart:'):
        return uri, 'dart'
    if uri.startswith('package:'):
        if uri.startswith('package:%s/' % SELF_PKG):
            return uri[len('package:%s/' % SELF_PKG):], 'self'
        return uri, 'third'
    joined = os.path.join(os.path.dirname(rel), uri)
    target = os.path.normpath(joined).replace(os.sep, '/')
    if target in ('..', '.') or target.startswith('../'):
        return target, 'escape'
    return target, 'self'


def layer_of(rel: str, top_dirs):
    """由相对 lib/ 的路径取层名；main.dart → 'main'；未登记 → None。"""
    if rel == 'main.dart':
        return 'main'
    if '/' not in rel:
        return None
    top = rel.split('/', 1)[0]
    return top if top in top_dirs else None


def collect_top_dirs(lib: Path):
    """登记目录 = 固定五层 + 实际存在的 mod / contract。"""
    top_dirs = set(BASE_TOP_DIRS)
    for name in OPTIONAL_TOP_DIRS:
        if (lib / name).is_dir():
            top_dirs.add(name)
    return top_dirs


def audit(root: Path):
    """扫描 root/lib，返回 (files_scanned, violations)。

    每条 violation 为 dict：
      file / line / source_layer / target_layer / uri / reason
    """
    lib = root / 'lib'
    if not lib.is_dir():
        raise FileNotFoundError('无法读取 lib 目录：%s' % lib)

    top_dirs = collect_top_dirs(lib)
    violations = []

    # ① 未登记的顶层目录 / 根文件（新增的层不会被静默漏统计）。
    for entry in sorted(os.listdir(lib)):
        full = lib / entry
        if full.is_dir():
            if entry not in top_dirs:
                violations.append({
                    'file': 'lib/%s/' % entry,
                    'line': 0,
                    'source_layer': '未登记',
                    'target_layer': '-',
                    'uri': '',
                    'reason': '未登记的顶层目录',
                })
        elif entry.endswith('.dart') and entry not in ALLOWED_ROOT_FILES:
            violations.append({
                'file': 'lib/%s' % entry,
                'line': 0,
                'source_layer': '未登记',
                'target_layer': '-',
                'uri': '',
                'reason': '未登记的顶层文件',
            })

    files = sorted(lib.rglob('*.dart'))
    total = len(files)

    # ② 逐文件校验依赖边。
    for path in files:
        rel = path.relative_to(lib).as_posix()
        src_layer = layer_of(rel, top_dirs)
        if src_layer is None:
            continue  # 未登记的顶层目录/文件已在上面报过
        if rel in ALLOW:
            continue  # 例外白名单：装配根 / 门面
        try:
            text = path.read_text(encoding='utf-8-sig', errors='replace')
        except OSError as error:
            violations.append({
                'file': 'lib/%s' % rel,
                'line': 0,
                'source_layer': src_layer,
                'target_layer': '?',
                'uri': '',
                'reason': '无法读取文件：%s' % error,
            })
            continue

        for line, uri in extract_uris(text):
            target, kind = resolve_uri(rel, uri)

            # 装配根 main.dart：允许依赖全部已知层（dart/third 自然放行）。
            if src_layer == 'main':
                if kind in ('dart', 'third'):
                    continue
                if kind == 'escape':
                    violations.append({
                        'file': 'lib/%s' % rel,
                        'line': line,
                        'source_layer': src_layer,
                        'target_layer': '外部',
                        'uri': uri,
                        'reason': '依赖解析到 lib/ 之外（%s）' % target,
                    })
                    continue
                dst_layer = layer_of(target, top_dirs)
                if dst_layer is None:
                    violations.append({
                        'file': 'lib/%s' % rel,
                        'line': line,
                        'source_layer': src_layer,
                        'target_layer': '未登记',
                        'uri': uri,
                        'reason': '目标层未登记（%s）' % target,
                    })
                continue

            # contract 层：只允许 dart:* 与 kernel、contract（第三方包也违规）；
            # 另：dart:io 与 package:flutter/ 单列断言（R-ARCH-12）。
            if src_layer == 'contract':
                if kind == 'dart':
                    if any(uri.startswith(bad) for bad in CONTRACT_FORBIDDEN
                           if bad.startswith('dart:')):
                        violations.append({
                            'file': 'lib/%s' % rel,
                            'line': line,
                            'source_layer': src_layer,
                            'target_layer': 'dart 内置',
                            'uri': uri,
                            'reason': 'contract 禁止 %s（R-ARCH-12）' % uri,
                        })
                    continue
                if kind == 'third':
                    reason = ('contract 禁止 package:flutter/（R-ARCH-12）'
                              if uri.startswith('package:flutter/') else
                              'contract 禁止依赖第三方包（仅 dart:* 与 kernel/contract）')
                    violations.append({
                        'file': 'lib/%s' % rel,
                        'line': line,
                        'source_layer': src_layer,
                        'target_layer': '第三方包',
                        'uri': uri,
                        'reason': reason,
                    })
                    continue
                if kind == 'escape':
                    violations.append({
                        'file': 'lib/%s' % rel,
                        'line': line,
                        'source_layer': src_layer,
                        'target_layer': '外部',
                        'uri': uri,
                        'reason': '依赖解析到 lib/ 之外（%s）' % target,
                    })
                    continue
                dst_layer = layer_of(target, top_dirs)
                if dst_layer not in MATRIX['contract']:
                    violations.append({
                        'file': 'lib/%s' % rel,
                        'line': line,
                        'source_layer': src_layer,
                        'target_layer': dst_layer or '未登记',
                        'uri': uri,
                        'reason': '违反分层矩阵（contract 只允许 dart:* 与 kernel/contract）',
                    })
                continue

            # 其它层：第三方包与 dart:* 不是层间依赖边。
            if kind in ('dart', 'third'):
                continue
            if kind == 'escape':
                violations.append({
                    'file': 'lib/%s' % rel,
                    'line': line,
                    'source_layer': src_layer,
                    'target_layer': '外部',
                    'uri': uri,
                    'reason': '依赖解析到 lib/ 之外（%s）' % target,
                })
                continue

            dst_layer = layer_of(target, top_dirs)
            if dst_layer is None:
                violations.append({
                    'file': 'lib/%s' % rel,
                    'line': line,
                    'source_layer': src_layer,
                    'target_layer': '未登记',
                    'uri': uri,
                    'reason': '目标层未登记（%s）' % target,
                })
                continue

            allowed = MATRIX.get(src_layer, set())
            # 前缀特批：surface / mod 访问 domain/contract/*（层间契约类型，不含实现）
            prefix_ok = any(target.startswith(prefix)
                            for prefix in PREFIX_ALLOW.get(src_layer, ()))
            if dst_layer not in allowed and not prefix_ok:
                violations.append({
                    'file': 'lib/%s' % rel,
                    'line': line,
                    'source_layer': src_layer,
                    'target_layer': dst_layer,
                    'uri': uri,
                    'reason': '违反分层矩阵（%s 不允许依赖 %s）' % (src_layer, dst_layer),
                })

    violations.sort(key=lambda v: (v['file'], v['line'], v['uri'], v['target_layer']))
    return total, violations


def print_rules():
    """打印分层矩阵与例外白名单。"""
    print('分层审计 v2（arch_audit）分层依赖矩阵：')
    order = ['kernel', 'base', 'platform', 'domain', 'surface', 'mod', 'contract']
    for src in order:
        deps = sorted(MATRIX[src])
        suffix = ''
        if src == 'contract':
            suffix = ' + dart:*（禁止第三方包）'
        if src == 'mod':
            suffix = '（禁止依赖 surface）'
        print('  %-9s → %s%s' % (src, ', '.join(deps), suffix))
    print('  %-9s → %s' % ('main.dart', ', '.join(sorted(MAIN_ALLOWED))))
    print('未登记的顶层目录 / 根文件 → 违规')
    print('登记顶层目录：%s（存在 mod / contract 时自动登记）'
          % ', '.join(BASE_TOP_DIRS))
    print('例外白名单（跨层但合法）：')
    for rel in sorted(ALLOW):
        note = '（装配根）' if rel == 'main.dart' else ''
        print('  lib/%s%s' % (rel, note))


def main(argv=None):
    parser = argparse.ArgumentParser(
        description='OGL 架构升级 v2 分层依赖矩阵审计（arch_audit）')
    parser.add_argument('--root', default=str(REPO_ROOT),
                        help='项目根目录（扫描其下 lib/），默认仓库根')
    parser.add_argument('--fatal', action='store_true',
                        help='有违规时以退出码 1 结束（供 CI 使用）')
    parser.add_argument('--json', action='store_true',
                        help='输出机器可读 JSON')
    parser.add_argument('--list-rules', action='store_true',
                        help='打印分层矩阵与例外白名单后退出')
    args = parser.parse_args(argv)

    if args.list_rules:
        if args.json:
            payload = {
                'rules': ARCH_RULES,
                'matrix': {key: sorted(MATRIX[key]) for key in
                           ('kernel', 'base', 'platform', 'domain', 'surface',
                            'mod', 'contract')},
                'main_allowed': sorted(MAIN_ALLOWED),
                'prefix_allow': {key: list(value) for key, value in
                                 sorted(PREFIX_ALLOW.items())},
                'contract_forbidden': list(CONTRACT_FORBIDDEN),
                'allow': sorted('lib/%s' % rel for rel in ALLOW),
                'rules_file': str(_RULES_FILE.relative_to(REPO_ROOT))
                if _RULES_FILE.exists() else None,
            }
            print(json.dumps(payload, ensure_ascii=False, indent=2))
        else:
            print_rules()
        return 0

    root = Path(args.root).resolve()
    try:
        total, violations = audit(root)
    except FileNotFoundError as error:
        if args.json:
            print(json.dumps({'ok': False, 'error': str(error)}, ensure_ascii=False))
        else:
            print('::error::%s' % error)
        return 1

    if args.json:
        payload = {
            'ok': total > 0 and not violations,
            'root': str(root),
            'files_scanned': total,
            'violation_count': len(violations),
            'violations': violations,
            'matrix': {k: sorted(v) for k, v in MATRIX.items()},
            'main_allowed': sorted(MAIN_ALLOWED),
            'allow': sorted('lib/%s' % rel for rel in ALLOW),
        }
        print(json.dumps(payload, ensure_ascii=False, indent=2))
    else:
        print('分层审计 v2（arch_audit）：扫描 %d 文件，违规 %d 处'
              % (total, len(violations)))
        if total == 0:
            print('::error::分层审计扫描到 0 个 Dart 文件（--root=%s 无效？）' % root)
        for v in violations:
            if v['line'] == 0:
                print('%s:0  %s→%s  (%s)'
                      % (v['file'], v['source_layer'], v['target_layer'],
                         v['reason']))
            elif v['uri']:
                print('%s:%d  %s→%s  (import \'%s\')'
                      % (v['file'], v['line'], v['source_layer'],
                         v['target_layer'], v['uri']))
            else:
                print('%s:%d  %s→%s  (%s)'
                      % (v['file'], v['line'], v['source_layer'],
                         v['target_layer'], v['reason']))

    if total == 0:
        return 1
    if args.fatal and violations:
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
