#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""本地分析噪声过滤器：环境缺 Flutter CLI/dart:ui 时，只报告「真实」问题。

做法：
  1. 读 .dart_tool/package_config.json，找出 rootUri 不存在的包（broken）。
  2. 任何 import `package:<broken>`、`dart:ui`、以及依赖 dart:ui 的
     `package:flutter/{material,widgets,cupertino,rendering,painting,...}` 的文件，
     整份标记为「无法类型检查」。
  3. 相对 import 指向被标记文件的，也传递标记（避免级联噪声）。
  4. 跑 `dart analyze --format machine lib`，只输出未被标记文件的问题。
"""
import json
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path('/root/OhGithubLost')
LIB = ROOT / 'lib'
DART = '/opt/dart/bin/dart'

IMPORT_RE = re.compile(r"^\s*(?:import|export|part)\s+'([^']+)'", re.M)
UI_PKGS = (
    'flutter/material.dart', 'flutter/widgets.dart', 'flutter/cupertino.dart',
    'flutter/rendering.dart', 'flutter/painting.dart', 'flutter/gestures.dart',
    'flutter/scheduler.dart', 'flutter/services.dart', 'flutter/animation.dart',
    'flutter_localizations/', 'flutter_test/',
)


def project_symbols():
    """收集 lib/ 里**由本项目定义**的全部 OgL 顶层符号。

    只有落在该集合里的 "undefined" 才是真错误（漏 import / 漏定义）；
    `Color` / `Size` 之类来自 dart:ui 的符号不在此列，仍按噪声处理。
    """
    pat = re.compile(
        r"^\s*(?:abstract\s+|final\s+|sealed\s+|base\s+)*"
        r"(?:class|mixin|enum|typedef|extension)\s+"
        r"(OgL[A-Za-z0-9_]*)", re.M)
    found = set()
    for p in LIB.rglob('*.dart'):
        try:
            found.update(pat.findall(p.read_text(encoding='utf-8')))
        except Exception:
            pass
    return found


def project_members():
    """收集 lib/ 里**本项目声明过**的成员名（字段 / 方法 / getter）。

    用途：`OgL 类型上没有这个成员` 只有在"该成员名本项目确实有声明"时才是真
    错误（拼错 / 拆文件后忘记导入）。`Color` / `Size` 这类来自 dart:ui 的名字
    不在集合里，仍按噪声处理。
    """
    pats = (
        re.compile(r"\bfinal\s+[A-Za-z_][\w<>,?\s]*\s([A-Za-z_]\w*)\s*;"),
        re.compile(r"\b(?:void|Future<[^>]*>|[A-Z][\w<>?,]*)\s+([A-Za-z_]\w*)\s*\("),
        re.compile(r"\bstatic\s+(?:final\s+)?[A-Za-z_][\w<>,?\s]*\s([A-Za-z_]\w*)\s*[;=]"),
    )
    found = set()
    for p in LIB.rglob('*.dart'):
        try:
            text = p.read_text(encoding='utf-8')
        except Exception:
            continue
        for pat in pats:
            found.update(pat.findall(text))
    return found


def broken_packages():
    cfg = json.loads((ROOT / '.dart_tool' / 'package_config.json').read_text())
    base = (ROOT / '.dart_tool').resolve()
    broken = set()
    known = set()
    for p in cfg['packages']:
        known.add(p['name'])
        uri = p['rootUri']
        if uri.startswith('file://'):
            path = Path(uri[7:])
        else:
            path = (base / uri).resolve()
        if not path.exists():
            broken.add(p['name'])
    return broken, known


def main():
    broken, known = broken_packages()
    files = sorted(LIB.rglob('*.dart'))
    imports = {}
    for f in files:
        body = f.read_text(encoding='utf-8', errors='ignore')
        imports[f] = IMPORT_RE.findall(body)

    skip = set()
    for f, imps in imports.items():
        for imp in imps:
            if imp == 'dart:ui' or any(imp.startswith('package:' + x) for x in UI_PKGS):
                skip.add(f); break
            if imp.startswith('package:'):
                name = imp.split('/')[0][len('package:'):]
                if name in broken or name not in known:
                    skip.add(f); break
    # 传递标记
    changed = True
    while changed:
        changed = False
        for f, imps in imports.items():
            if f in skip:
                continue
            for imp in imps:
                if imp.startswith('.'):
                    target = (f.parent / imp).resolve()
                    if target in skip:
                        skip.add(f); changed = True; break

    out = subprocess.run([DART, 'analyze', '--format', 'machine', 'lib'],
                         capture_output=True, text=True, cwd=str(ROOT))
    real = []
    skipped_noise = 0
    SYMBOLS = project_symbols()
    MEMBERS = project_members()
    for line in out.stdout.splitlines():
        parts = line.split('|', 7)
        if len(parts) < 8:
            continue
        sev, typ, code, path, ln, col, length, msg = parts
        p = Path(path).resolve()
        # ★ 关键：OgL 前缀是本项目自定义符号，**不依赖任何外部包**。
        #   "缺依赖文件"里的 UNDEFINED_IDENTIFIER/UNDEFINED_METHOD 若指向
        #   OgL*，一定是真错误（漏 import / 漏定义），绝不能被当作噪声过滤。
        #   这正是"缺 import 一路混到 CI"的根因：过滤器把整个文件跳过，
        #   把真错误和外部包噪声一起扔了。
        if p in skip:
            if re.search(r"\bOgL[A-Za-z0-9_]*\b", msg or '') and code in (
                'UNDEFINED_IDENTIFIER', 'UNDEFINED_METHOD', 'UNDEFINED_GETTER',
                'UNDEFINED_CLASS', 'CREATION_WITH_NON_TYPE',
                'UNDEFINED_FUNCTION', 'UNDEFINED_PREFIX',
            ):
                # 未定义的符号是消息里**第一个**引号内容：
                #   The method 'X' isn't defined for the type 'Y'.  → X
                #   Undefined name 'X'.                            → X
                # ★ 解析必须用**精确模式**，不能用通用引号正则：
                #   消息里含 `isn't` 这类撇号，通用 `'([^']+)'` 会把
                #   "The method 'X' isn't defined for the type 'Y'" 切错。
                def _ogL_undefined(message: str, symbols) -> bool:  # noqa: N802
                    m = re.search(
                        r"'(OgL[A-Za-z0-9_]*)'\s+isn't defined", message)
                    if m and m.group(1) in symbols:
                        return True
                    # 「OgL 类型上没有该成员」：还需该成员名本项目确有声明，
                    # 否则 `Color` / `Size` 这类 dart:ui 名字会被误判。
                    m = re.search(
                        r"'(\w+)'\s+isn't defined for the type "
                        r"'(OgL[A-Za-z0-9_]*)'", message)
                    if m and m.group(2) in symbols and m.group(1) in MEMBERS:
                        return True
                    m = re.search(r"Undefined (?:name|class) '(OgL[A-Za-z0-9_]*)'",
                                  message)
                    return bool(m and m.group(1) in symbols)

                if _ogL_undefined(msg or '', SYMBOLS):
                    real.append((sev, code, path, ln, msg))
                    continue
            skipped_noise += 1
            continue
        real.append((sev, code, str(p.relative_to(ROOT)), ln, msg))

    print('无法类型检查（缺依赖，已过滤）文件：%d / %d' % (len(skip), len(files)))
    print('已过滤噪声条目：%d' % skipped_noise)
    if not real:
        print('真实问题：0 ✅')
        return 0
    print('真实问题：%d' % len(real))
    for sev, code, path, ln, msg in real[:200]:
        print('  %s %s %s:%s %s' % (sev, code, path, ln, msg))
    return 1


if __name__ == '__main__':
    sys.exit(main())
