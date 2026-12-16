#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 契约审计（补 layer_audit / motion_audit / perf_audit 的结构盲区）。

批次 1/2 的 C 视角共同点名：三支门禁只扫 lib/surface、不解析 export、
不查文件头与平台门面，导致 lib/base 与 lib/domain 的语义缺陷能在
CI 全绿下共存。本脚本只做**可静态确证**的结构检查：

  1. 相对 `export` 是否指向真实文件、是否跨层向上；
  2. 全部四层（kernel L0 / base L1 / domain L2 / surface L3）的文件头
     层级前缀是否与所在层一致（kernel 不再豁免 —— 曾有 kernel/contract/
     下三个文件自称 L1 而无门禁可拦）；
  3. `defaultTargetPlatform` 是否绕过 `lib/platform` 门面（白名单外）；
  4. `docs/` 中被引用为契约出处的文档是否真实存在（仅扫 docs/ 内的活文档，
     `audit_*.md` 历史快照为记录时点性质，不在契约引用扫描范围）。

用法：
    python3 tool/contract_audit.py
    python3 tool/contract_audit.py --fatal     # 有确证违规退出 1
"""
from __future__ import annotations

import argparse
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LIB = os.path.join(ROOT, 'lib')
DOCS = os.path.join(ROOT, 'docs')

LAYERS = ['kernel', 'base', 'domain', 'surface']
RANK = {name: i for i, name in enumerate(LAYERS)}

IMPORT_RE = re.compile(r"^\s*(?:import|export)\s+'([^']+)'", re.M)
HEADER_RE = re.compile(r'^///\s*(L[0-3])\b', re.M)
PLATFORM_RE = re.compile(r'\bdefaultTargetPlatform\b')
# ★ 平台判定不止 defaultTargetPlatform：`Platform.isAndroid` 等同样是在判平台。
PLATFORM_IO_RE = re.compile(r'\bPlatform\.(?:is\w+|operatingSystem\w*)\b')
# `dart:io` 在 lib/platform 与 lib/surface 里明确禁止（platform.dart 的承诺）。
DART_IO_RE = re.compile(r"^\s*import\s+['\"]dart:io['\"]", re.M)

# 允许直接用 dart:io 的底层实现文件（待收敛到 platform 的存量清单）。
PLATFORM_IO_ALLOW = {
    'base/disk/app_dirs_fs_io.dart',
    'base/disk/platform_io_impl.dart',
    'base/disk/og_l_storage_saf_io.dart',
    'domain/sys/sys_platform_io.dart',
    'domain/gh/gh_oauth_io.dart',
    'domain/ix/ix_action_logs.dart',
}

# ★ surface 层仍直接用 dart:io 的存量（待收敛：应下沉到 base/platform）。
#   显式登记而非静默放过——第 3 批审查发现的新缺口。
SURFACE_DART_IO_ALLOW = {
    'surface/pages/settings_page.dart',      # 字体选盘写盘（_registerPickedFont）
    'surface/controller/font_loader.dart',   # 字体文件落盘
    'surface/controller/font_pick.dart',     # 字体文件选择
}
DOC_REF_RE = re.compile(r'docs/[A-Z0-9_.-]+\.md', re.I)

# 允许直接使用平台判定的门面文件（其余必须经 lib/platform）。
PLATFORM_ALLOW = {
    'platform/platform.dart',
    'platform/window_capability.dart',
    'surface/controller/permissions.dart',  # 历史例外：仅用于分派，已登记
    'surface/controller/system_notifier.dart',  # 通知插件需按平台传参，属适配分派
    'main.dart',  # 组合根：诊断展示平台名
}

# 允许缺失层级头注释的文件（转发导出、契约、生成物）。
HEADER_EXEMPT = {
    'base/net/net_types.dart',
    'base/disk/disk_store.dart',
    'base/disk/disk_types.dart',
    'kernel/contract/module.dart',
}


def layer_of(rel: str) -> str | None:
    parts = rel.split('/')
    return parts[0] if parts and parts[0] in LAYERS else None


def dart_files() -> dict[str, str]:
    out: dict[str, str] = {}
    for dirpath, _dirs, files in os.walk(LIB):
        for name in sorted(files):
            if not name.endswith('.dart'):
                continue
            full = os.path.join(dirpath, name)
            rel = os.path.relpath(full, LIB).replace(os.sep, '/')
            with open(full, encoding='utf-8') as handle:
                out[rel] = handle.read()
    return out


def check_exports(files: dict[str, str]) -> list[str]:
    issues: list[str] = []
    for rel, text in files.items():
        lay = layer_of(rel)
        if lay is None:
            continue
        for imp in IMPORT_RE.findall(text):
            if imp.startswith('package:') or imp.startswith('dart:') or 'if (' in imp:
                continue
            target = os.path.normpath(
                os.path.join(os.path.dirname(rel), imp)).replace(os.sep, '/')
            if not os.path.isfile(os.path.join(LIB, target)):
                issues.append('%s: export/import 指向不存在的文件 %s' % (rel, imp))
                continue
            tlay = layer_of(target)
            if tlay and tlay != lay and tlay != 'kernel' and RANK[tlay] > RANK[lay]:
                issues.append('%s: 向上导出/导入 %s（%s）' % (rel, imp, tlay))
    return issues


def check_headers(files: dict[str, str]) -> list[str]:
    issues: list[str] = []
    want = {'base': 'L1', 'domain': 'L2', 'surface': 'L3', 'kernel': 'L0'}
    for rel, text in files.items():
        lay = layer_of(rel)
        # ★ A-06 规范落地：platform/ 不属四层，但必须统一「平台实现层」
        #   前缀（此前 6 个文件已有该前缀，只是门禁不检查）。
        if rel.startswith('platform/'):
            if not text.lstrip().startswith('/// 平台实现层'):
                issues.append('%s: platform 文件头须为「平台实现层」' % rel)
            continue
        # ★ 批 9 · X-05：此前 `lay == 'kernel'` 直接跳过，
        #   于是 kernel/contract/ 下三个文件自称「L1 底座级」
        #   （实为 L0）永远不会被发现。L0 同样要有正确的层级头。
        if lay is None or rel in HEADER_EXEMPT:
            continue
        head = text[:400]
        m = HEADER_RE.search(head)
        if m is None:
            issues.append('%s: 文件头缺 %s 层级前缀' % (rel, want[lay]))
        elif m.group(1) != want[lay]:
            issues.append('%s: 文件头层级为 %s，应为 %s'
                         % (rel, m.group(1), want[lay]))
    return issues


def check_platform(files: dict[str, str]) -> list[str]:
    issues: list[str] = []
    for rel, text in files.items():
        # 注释里提到 `Platform.isXxx` 不算违规（文档/说明文字）。
        code = '\n'.join(
            ln for ln in text.split('\n') if not ln.lstrip().startswith(('//', '///'))
        )
        if rel not in PLATFORM_ALLOW and PLATFORM_RE.search(code):
            issues.append('%s: 直接使用 defaultTargetPlatform，应经 lib/platform 门面'
                         % rel)
        # Platform.isXxx 同样是判平台（白名单外即违规）。
        if rel not in PLATFORM_IO_ALLOW and PLATFORM_IO_RE.search(code):
            issues.append('%s: 直接使用 Platform.isXxx，应经 lib/platform 门面'
                         % rel)
        # lib/platform 与 lib/surface 不得 import dart:io（platform.dart 的承诺）。
        if (rel.startswith('platform/') or rel.startswith('surface/')) \
                and rel not in SURFACE_DART_IO_ALLOW \
                and DART_IO_RE.search(code):
            issues.append('%s: %s 层不得 import dart:io'
                         % (rel, rel.split('/')[0]))
    return issues


def check_doc_refs() -> list[str]:
    issues: list[str] = []
    for name in sorted(os.listdir(DOCS)):
        if not name.endswith(('.md',)):
            continue
        # 审计快照（audit_*.md）是历史记录而非活契约：里面叙述性提及的
        # 文档名（含「未落地」标注）不构成契约引用，不在扫描范围。
        if name.startswith('audit_'):
            continue
        with open(os.path.join(DOCS, name), encoding='utf-8') as handle:
            text = handle.read()
        for ref in set(DOC_REF_RE.findall(text)):
            if re.search(r'(YYYY|bN|_N|\bN\b)', ref):
                continue  # 计划文档里的模板占位符，不是真实引用
            if not os.path.isfile(os.path.join(ROOT, ref)):
                issues.append('docs/%s: 引用的契约文档不存在：%s' % (name, ref))
    return issues


def check_boot_order(files: dict[str, str]) -> list[str]:
    """A-13：装配顺序 L1→L2→L3 的静态验证。

    main.dart 里的模块装配列表（`bootstrap.modules` → `domainLayerModules()`
    → `surfaceModule`）依赖顺序即拓扑；ModuleBus 在运行时会校验依赖图，
    但若有人把新模块插错位置且各模块恰好未声明依赖，运行时不会报错。
    这里按「分层模块所属层单调不减」静态断言装配顺序。
    """
    issues: list[str] = []
    text = files.get('main.dart')
    if text is None:
        return issues
    m = re.search(r'<OgLModule>\[', text)
    if not m:
        return issues  # 装配写法变更时不误报，交由运行时拓扑校验兜底
    # 模块构造名 → 所属层（按 lib/ 内定义文件判定）。
    layer_of_module: dict[str, str] = {}
    for rel, body in files.items():
        lay = layer_of(rel)
        if lay is None:
            continue
        for cls in re.findall(r'^class (\w+)\s+extends\s+\w*Module\b',
                              body, re.M):
            layer_of_module[cls] = lay
    # 模块变量（surfaceModule 等 camelCase 名）→ 通过其构造点回查：
    # `final XxxModule surfaceModule = SurfaceLayerModule();`
    var_of: dict[str, str] = {}
    for m2 in re.finditer(r'\bfinal\s+[\w<>, ?]*?(\w+)\s*=\s*(\w+)\s*\(', text):
        var_of[m2.group(1)] = m2.group(2)
    RANK_MODULE = {'kernel': 0, 'base': 1, 'domain': 2, 'surface': 3}
    # 层工厂函数名 → 层（domainLayerModules() / baseLayerModules…）。
    FACTORY_LAYER = {'baseLayerModules': 'base', 'baseLayerModulesOnPlatform': 'base',
                     'domainLayerModules': 'domain', 'surfaceLayerModules': 'surface'}
    body = text[m.start():text.find('];', m.start())]
    # 展开序列：`...factory()` / 裸变量 / 直接构造。
    seq: list[tuple[str, str | None]] = []
    for token in re.findall(r'\.\.\.(\w+)\(\)|\b([A-Za-z]\w*)\b', body):
        if token[0]:
            if token[0] in FACTORY_LAYER:
                seq.append((token[0] + '()', FACTORY_LAYER[token[0]]))
            continue
        name = token[1]
        if name in ('OgLModule', 'modules', 'const', 'final'):
            continue
        cls = var_of.get(name, name)
        lay = layer_of_module.get(cls)
        if lay is not None:
            seq.append((name, lay))
    prev_rank = -1
    prev_name = '?'
    prev_lay = '?'
    issues: list[str] = []
    for name, lay in seq:
        rank = RANK_MODULE[lay]
        if rank < prev_rank:
            issues.append('main.dart: 模块 %s(%s) 排在 %s(%s) 之后，'
                          '装配顺序违反 L0→L3 拓扑'
                          % (name, lay, prev_name, prev_lay))
        prev_rank, prev_name, prev_lay = max(rank, prev_rank), name, lay
    return issues


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument('--fatal', action='store_true')
    args = parser.parse_args()

    files = dart_files()
    sections = {
        'export/import 结构与指向': check_exports(files),
        '文件头层级前缀': check_headers(files),
        '平台门面': check_platform(files),
        '文档契约引用': check_doc_refs(),
        '装配顺序（L0→L3）': check_boot_order(files),
    }
    total = 0
    for title, issues in sections.items():
        print('%s：%d 处' % (title, len(issues)))
        for item in issues:
            print('  ' + item)
        total += len(issues)
    print('合计：%d 处' % total)
    if args.fatal and total:
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
