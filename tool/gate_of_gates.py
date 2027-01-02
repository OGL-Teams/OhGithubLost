#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 门禁之门禁（gate-of-gates，批 9 交叉 X-01）。

## 为什么需要它
批 8 就点名过、批 9 三视角交叉再次确证：`layer_audit.py` 与
`i18n_scan.py` 曾依赖 CWD —— 在 /tmp 下跑 `--fatal` / `--check`
会输出「文件总数 0 / [check] 通过」并 exit 0。**门禁失去能力时
不是报错而是报绿**，直接违反「失败必须如实可见」。

本工具把「每支门禁确实扫到了东西」和「每支门禁确实能拦下缺陷」变成可执行契约：
1. 把 CWD 切到一个**临时空目录**，用绝对路径调用各门禁；
2. 断言退出码为 0 **且** 输出里出现非零的扫描对象计数
   （或在输出里明确声明自己的扫描范围）；
3. `NEGATIVES`：在**临时仓库副本**里为每支门禁注入一支能把它打红的反例，
   断言门禁返回非 0（打不红 = 规则写了但没人验证它真能拦 = 假绿）；
4. `SKIPPED`：确实做不到反例自测的门禁在此逐条写明原因（不许静默缺席）。
   `tool/gate_coverage_audit.py` 会对账「manifest 的 fatal 门禁 × GATES ×
   NEGATIVES × SKIPPED」，三者缺一即红。

用法：
    python3 tool/gate_of_gates.py            # 报告
    python3 tool/gate_of_gates.py --fatal    # CI：有问题退出 1
"""
from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOLS = ROOT / 'tool'

# 每支门禁：脚本名（tool/<name>.py）、参数、期望输出里必须出现的
# 「确实扫到了东西」的证据关键字（脚本自报的扫描规模，不含精确数字）。
GATES: list[tuple[str, list[str], str]] = [
    ('layer_audit', ['--fatal'], '文件总数：'),
    # ★ v17.1：L3 内部双子层门禁（view / controller / core 依赖方向）。
    ('surface_audit', ['--fatal'], 'L3 子层审计'),
    ('contract_audit', ['--fatal'], '合计：'),
    ('ui_audit', ['--fatal'], '审计'),
    ('motion_audit', ['--fatal'], '扫描'),
    ('perf_audit', ['--fatal'], '审计'),
    ('ci_config_audit', ['--fatal'], 'workflow'),
    ('i18n_scan', ['--check'], '语言清单一致'),
    ('facade_audit', ['--fatal'], '门面类型面审计'),
    ('action_pin_audit', ['--fatal'], 'Action 版本守卫'),
    ('motion_coverage_audit', ['--fatal'], '动效档位覆盖守卫'),
    # ★ 整理仓库时补：version_sync 曾依赖 CWD 且未被纳入元验证；
    #   现已 __file__ 定根，并要求输出带真实版本号证据。
    ('version_sync', [], '[version_sync] 一致：'),
    # ★ v29 版本制度（第二轮）：版本命名门禁（docs/VERSIONING.md）——版本号语法、
    #   预发布序号、构建号公式、tag 与发布说明文件名。与 build.yml 的 dispatch
    #   校验共用同一份实现，故 CI 与本地口径不会漂移。
    ('version_format_audit', ['--fatal'], '[version_format] 通过'),
    # ★ M3 Accessibility 收口：语义色 WCAG 对比度门禁（调色回归拦截）。
    #   audit15 强化：参数此前与 manifest 不一致（缺 --fatal），已对齐。
    ('contrast_audit', ['--fatal'], '语义色对比度审计'),
    # ★ v28 架构门禁（§16 Q2：反向验证/错 CWD 覆盖扩到新门禁）。
    ('arch_audit', ['--fatal'], '分层审计 v2'),
    ('gate_i18n_shards', ['--fatal'], 'i18n 分片门禁'),
    ('warn_audit', [], 'warn_audit'),
    ('state_audit', [], 'state_audit'),
    ('size_audit', ['--fatal'], '体积审计'),
    ('ux_copy_audit', ['--fatal'], '用户文案门禁'),
    ('log_fidelity_audit', ['--fatal'], '日志保真通过'),
    ('i18n_dead_keys', [], 'i18n 死键扫描'),
    # ★ v3 Phase 0（P0-03）：事件码表对账（docs/EVENT_CODES.md × OgLDomainEvents × emit 发射点）。
    ('event_code_audit', ['--fatal'], '事件码审计'),
    # ★ audit15 强化：manifest 里已登记、此前既不在 GATES 也没有反例的 9 支
    #   （contract_diff / i18n_key / legal / docs / readme_fact / voice /
    #    sort_imports / domain_result / gate_coverage）全部补齐。
    ('contract_diff_audit', ['--fatal'], '契约差异审计：'),
    ('i18n_key_audit', ['--fatal'], '页面 i18n 键门禁：'),
    ('legal_audit', ['--fatal'], '法律声明门禁：'),
    ('docs_audit', ['--fatal'], '文档规整审计：'),
    ('readme_fact_audit', ['--fatal'], 'README 事实审计：'),
    ('voice_audit', ['--fatal'], '口风门禁：'),
    ('sort_imports', ['--dry-run', '--fatal'], '（dry-run）'),
    ('domain_result_coverage', ['--fatal'], 'DomainResult 覆盖：'),
    ('gate_coverage_audit', ['--fatal'], '门禁覆盖审计'),
    # ★ 文档同步门禁（v29 第三轮升级为 fatal）：`--base HEAD` 表示「HEAD 与 HEAD 之间」
    #   零文件变更 —— 只验证「门禁能在任意 CWD 下跑起来且自报变更范围」，反例见
    #   negative_special() 里合成的真 git 仓（元门禁的仓库副本不带 .git）。
    ('doc_sync_gate', ['--base', 'HEAD', '--fatal'], '变更范围：'),
]

# 做不到「在元门禁里做反例自测」的门禁：键 = gate_manifest.json 的 id，
# 值 = 为什么做不到（必须写清替代保障，不许留空）。
SKIPPED: dict[str, str] = {
    'build.dart_syntax': '单次扫描 390 个 dart 文件实测约 122s（dart format 解析），'
                         '放进元门禁会把整体预算推到 4 分钟以上；替代保障：quality job 的 '
                         'gate_runner --only build.dart_syntax 每次都跑，失败即阻断。',
    'build.format': '门禁本体是 dart format（需要 dart 工具链，元门禁的 Python 环境里没有 dart）；'
                    '替代保障：quality job 的 gate_runner --only build.format 每次执行。',
    'build.meta': '本脚本自身：元门禁调用自己会无限递归，无法自举；'
                  '替代保障：ci.yml shard 2 每次直接执行它，且 gate_coverage_audit 对账注册表。',
}

# 反例注册表：(脚本名, 反例说明, 注入操作)
# 注入操作在「临时仓库副本」上执行（不碰工作树），由 _apply_ops 逐条落盘并在
# 用完后回滚。支持的操作见 _apply_ops。
NEGATIVES: list[tuple[str, str, list[tuple] | None]] = [
    ('arch_audit',
     'lib/surface 注入越层 import（surface → base）',
     [('write', 'lib/surface/__gate_probe_arch__.dart',
       "import '../base/base_bridge.dart';\n\nint ogLProbeArch() => 0;\n")]),
    ('layer_audit',
     'lib/kernel 注入越层 import（kernel → surface）',
     [('write', 'lib/kernel/__gate_probe_layer__.dart',
       "import '../surface/surface_bridge.dart';\n\nint ogLProbeLayer() => 0;\n")]),
    ('surface_audit',
     'pages 注入 import dart:io（R8）',
     [('write', 'lib/surface/pages/__gate_probe_surface__.dart',
       "import 'dart:io';\n\nint ogLProbeSurface() => 0;\n")]),
    ('contract_audit',
     'lib/surface 新增没有 L3 层级文件头的 dart 文件',
     [('write', 'lib/surface/__gate_probe_contract__.dart',
       'int ogLProbeContract() => 0;\n')]),
    ('facade_audit',
     'surface_bridge.dart 注入新的服务类公开字段（NetProbeService）',
     [('replace', 'lib/surface/surface_bridge.dart', 'class SurfaceBridge {',
       'class SurfaceBridge {\n  final NetProbeService netProbe;')]),
    ('event_code_audit',
     'emit 一个未在 docs/EVENT_CODES.md 登记的 OgLDomainEvents 常量',
     [('write', 'lib/kernel/__gate_probe_event__.dart',
       'void ogLProbeEvent() {\n  OgLDomainBus.emit(OgLDomainEvents.__gateProbe);\n}\n')]),
    ('ui_audit',
     'view 注入自绘（CustomPainter）与禁用玻璃容器',
     [('write', 'lib/surface/view/__gate_probe__.dart',
       "import 'package:flutter/material.dart';\n"
       "class _Probe extends CustomPainter {\n"
       "  @override\n"
       "  void paint(Canvas canvas, Size size) {}\n"
       "}\n"
       "Widget probe() => const OgLGlassContainer(child: SizedBox());\n")]),
    ('perf_audit',
     '注入 shrinkWrap: true（未登记豁免）',
     [('write', 'lib/surface/__gate_probe_perf__.dart',
       'Widget ogLProbePerf() => ListView(shrinkWrap: true);\n')]),
    ('motion_audit',
     '注入硬编码 Duration(milliseconds: 321)',
     [('write', 'lib/surface/__gate_probe_motion__.dart',
       'const Duration ogLProbeMotion = Duration(milliseconds: 321);\n')]),
    ('motion_coverage_audit',
     '注入裸 AnimatedOpacity + 硬编码时长（未走 OgLAnim 档位表）',
     [('write', 'lib/surface/__gate_probe_motioncov__.dart',
       'Widget ogLProbeMotionCov(Widget child) => AnimatedOpacity('
       'opacity: 1, duration: Duration(milliseconds: 321), child: child);\n')]),
    ('contrast_audit',
     '浅色 success 调成近白（对比度崩到约 1.1:1）',
     [('replace', 'lib/surface/view/theme.dart',
       'Color(0xFF116329)', 'Color(0xFFEFEFEF)')]),
    ('ci_config_audit',
     '新增一个缺 permissions / timeout-minutes 的 workflow',
     [('write', '.github/workflows/__gate_probe__.yml',
       'name: probe\non: push\njobs:\n  probe:\n    runs-on: ubuntu-latest\n'
       '    steps:\n      - run: echo hi\n')]),
    ('action_pin_audit',
     'workflow 注入未钉 40 位 SHA 的 uses: actions/checkout@v4',
     [('write', '.github/workflows/__gate_probe_pin__.yml',
       'name: probe\non: push\npermissions:\n  contents: read\njobs:\n  probe:\n'
       '    runs-on: ubuntu-latest\n    timeout-minutes: 5\n    steps:\n'
       '      - uses: actions/checkout@v4\n')]),
    ('sort_imports',
     '注入组序颠倒的 import 块（package: 在 dart: 之前）',
     [('write', 'lib/__gate_probe_imports__.dart',
       "import 'package:flutter/material.dart';\n\nimport 'dart:async';\n")]),
    ('version_sync',
     'pubspec 版本改成 9.9.9（与 main.dart 的 kOgLAppVersion 不一致）',
     [('regex', 'pubspec.yaml', r'^version:\s*.*$', 'version: 9.9.9')]),
    ('version_format_audit',
     'pubspec 版本注入非法预发布序号 29.0.0-beta.0（VERSIONING §二：序号从 1 起）',
     [('regex', 'pubspec.yaml', r'^version:\s*.*$', 'version: 29.0.0-beta.0+290000')]),
    ('i18n_key_audit',
     '页面注入分片里不存在的 _t() 键',
     [('append', 'lib/surface/pages/onboarding_page.dart',
       "\nString __ogLGateProbe() => _t('__gate_probe_missing__');\n")]),
    ('i18n_scan',
     'de 分片注入 dict 值（值类型必须是字符串）',
     [('json_dict_first', 'assets/i18n/de/common.json')]),
    ('legal_audit',
     '删掉仓库根 LICENSE（法律声明失去权威来源）',
     [('delete', 'LICENSE')]),
    ('docs_audit',
     'docs/ 下注入指向不存在文件的死链',
     [('write', 'docs/__gate_probe_dead__.md',
       '# 探针\n\n[x](__gate_probe_missing__.md)\n')]),
    ('readme_fact_audit',
     'README 注入语言数写错的徽章（i18n-99%20languages）',
     [('append', 'README.md',
       '\n\n![i18n](https://img.shields.io/badge/i18n-99%20languages-blue)\n')]),
    ('voice_audit',
     'USAGE.md 注入感叹号与硬广喊话',
     [('append', 'docs/guides/USAGE.md', '\n立即抢购！\n')]),
    ('size_audit',
     '新增 1600 行文件（超过 1500 行硬阈值）',
     [('write_lines', 'lib/surface/__gate_probe_big__.dart', 1600,
       'final int __ogLProbeBig = 0;')]),
    ('ux_copy_audit',
     "注入 {'error': e}（原始异常直出用户文案）",
     [('write', 'lib/surface/__gate_probe_ux__.dart',
       "Widget ogLProbeUx(String e) => Text(_t('x', {'error': e}));\n")]),
    ('log_fidelity_audit',
     "注入 catch (e) 里把原始异常插进 _t 的 {'error': e}",
     [('write', 'lib/surface/__gate_probe_log__.dart',
       "void ogLProbeLog() {\n  try {\n    ogLDo();\n  } catch (e) {\n"
       "    _t('x', {'error': e});\n  }\n}\n")]),
    ('gate_i18n_shards',
     'de 分片首个键的值置空（值非空规则）',
     [('json_empty_first', 'assets/i18n/de/common.json')]),
    ('contract_diff_audit',
     '删除 lib/contract/api_version.dart（基线符号被删 = 破坏性变更）',
     [('delete', 'lib/contract/api_version.dart')]),
    ('domain_result_coverage',
     '把 Future<DomainResult> 的返回类型改名（覆盖数归零）',
     [('replace_in', ['lib/domain', 'lib/surface'], 'Future<DomainResult',
       'Future<DomainResultProbe')]),
    # 元校验的反例不在仓库副本上做（要合成一个假仓），见 negative_special()。
    ('gate_coverage_audit',
     '合成的假仓：manifest 有 fatal 门禁，但 ci.yml 与 gate_of_gates 都没有 → 必须报缺失',
     None),
    # ★ 第三轮：文档同步门禁（fatal）的反例也要在**带 git 历史**的合成仓里做 ——
    #   元门禁的仓库副本不含 .git（copytree 忽略），变更门禁在无 git 时只会 ⚠ SKIP
    #   并返回 0，那样测不出「能不能拦」。故见 negative_special()。
    ('doc_sync_gate',
     '合成真 git 仓：只改 lib/ 不改任何文档 → code 规则必须打红',
     None),
]


def _snapshot(path: Path) -> str | None:
    return path.read_text(encoding='utf-8') if path.exists() else None


def _restore(path: Path, original: str | None) -> None:
    if original is None:
        if path.exists():
            path.unlink()
    else:
        path.write_text(original, encoding='utf-8')


def _apply_ops(repo: Path, ops: list[tuple]) -> list[tuple[Path, str | None]]:
    """在仓库副本上执行注入操作，返回可回滚的 (路径, 原文) 列表。"""
    saved: list[tuple[Path, str | None]] = []

    def touch(path: Path) -> None:
        saved.append((path, _snapshot(path)))

    for op in ops:
        kind = op[0]
        if kind == 'write':
            path = repo / op[1]
            touch(path)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(op[2], encoding='utf-8')
        elif kind == 'write_lines':
            path = repo / op[1]
            touch(path)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('\n'.join([op[3]] * int(op[2])) + '\n', encoding='utf-8')
        elif kind == 'append':
            path = repo / op[1]
            touch(path)
            path.write_text(path.read_text(encoding='utf-8') + op[2], encoding='utf-8')
        elif kind == 'delete':
            path = repo / op[1]
            touch(path)
            path.unlink()
        elif kind == 'replace':
            path = repo / op[1]
            touch(path)
            text = path.read_text(encoding='utf-8')
            if op[2] not in text:
                raise RuntimeError('注入锚点不在 %s：%r' % (op[1], op[2][:60]))
            path.write_text(text.replace(op[2], op[3], 1), encoding='utf-8')
        elif kind == 'regex':
            path = repo / op[1]
            touch(path)
            text = path.read_text(encoding='utf-8')
            new = re.sub(op[2], op[3], text, count=1, flags=re.M)
            if new == text:
                raise RuntimeError('正则注入未命中 %s：%r' % (op[1], op[2]))
            path.write_text(new, encoding='utf-8')
        elif kind == 'replace_in':
            for rel_dir in op[1]:
                base = repo / rel_dir
                if not base.is_dir():
                    continue
                for path in sorted(base.rglob('*.dart')):
                    text = path.read_text(encoding='utf-8')
                    if op[2] in text:
                        saved.append((path, text))
                        path.write_text(text.replace(op[2], op[3]), encoding='utf-8')
        elif kind == 'json_empty_first':
            path = repo / op[1]
            touch(path)
            data = json.loads(path.read_text(encoding='utf-8'))
            data[next(iter(data))] = ''
            path.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding='utf-8')
        elif kind == 'json_dict_first':
            path = repo / op[1]
            touch(path)
            data = json.loads(path.read_text(encoding='utf-8'))
            data[next(iter(data))] = {'de': 'x'}
            path.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding='utf-8')
        else:
            raise RuntimeError('未知注入操作：%s' % kind)
    return saved


def run_gate(name: str, extra: list[str], cwd: str,
             root: Path | None = None) -> tuple[int, str]:
    """在指定 CWD 下用绝对路径跑一支门禁（root 为空 = 本仓库）。"""
    script = (root or ROOT) / 'tool' / (name + '.py')
    proc = subprocess.run(
        [sys.executable, str(script)] + list(extra),
        cwd=cwd, capture_output=True, text=True, timeout=180,
    )
    return proc.returncode, (proc.stdout + proc.stderr)


def negative_tests(problems: list[str]) -> tuple[int, int]:
    """逐支门禁的反例自测。返回 (通过数, 应测数)。

    只在**临时仓库副本**里注入缺陷（不写工作树），每测完立刻回滚。
    """
    passed = 0
    total = 0
    gate_args = {name: extra for name, extra, _need in GATES}
    with tempfile.TemporaryDirectory() as tmp:
        repo = Path(tmp) / 'repo'
        shutil.copytree(
            ROOT, repo,
            ignore=shutil.ignore_patterns('.git', 'build', '.dart_tool'))
        for name, why, ops in NEGATIVES:
            if ops is None:
                continue  # 合成假仓类反例，见 negative_special()
            total += 1
            extra = gate_args.get(name)
            if extra is None:
                problems.append('反例 %s 未在 GATES 登记（注册表不一致）' % name)
                continue
            saved: list[tuple[Path, str | None]] = []
            rc, out = 0, ''
            try:
                saved = _apply_ops(repo, ops)
                rc, out = run_gate(name, extra, tmp, root=repo)
            except Exception as exc:  # noqa: BLE001
                problems.append('反例 %s 注入失败（%s）：%s' % (name, why, exc))
                rc, out = 0, ''
            finally:
                for path, original in reversed(saved):
                    _restore(path, original)
            if rc == 0:
                tail = ' / '.join(l.strip() for l in out.splitlines() if l.strip())[:160]
                problems.append('反例未拦下：%s（%s）——门禁返回 0；输出：%s'
                                % (name, why, tail or '（空）'))
                print(' %-22s ❌ %s' % (name, why))
            else:
                passed += 1
                print(' %-22s ✅ %s' % (name, why))
    return passed, total


def negative_special(problems: list[str]) -> tuple[int, int]:
    """需要合成假仓的反例（不在仓库副本上做）。返回 (通过数, 应测数)。"""
    passed = 0
    total = 3
    with tempfile.TemporaryDirectory() as tmp:
        # 1) gate_coverage_audit：manifest 有 fatal 门禁，但 ci.yml / gate_of_gates 都没有。
        fake = Path(tmp) / 'fake-root'
        (fake / 'tool').mkdir(parents=True)
        (fake / '.github' / 'workflows').mkdir(parents=True)
        (fake / 'tool' / 'gate_manifest.json').write_text(json.dumps({
            'schema': 1,
            'gates': [{'id': 'arch.layering', 'category': 'arch', 'level': 'fatal',
                       'cmd': ['python3', 'tool/arch_audit.py', '--fatal'],
                       'desc': '探针'}],
        }, ensure_ascii=False), encoding='utf-8')
        (fake / '.github' / 'workflows' / 'ci.yml').write_text(
            'name: probe\non: push\njobs:\n  noop:\n    runs-on: ubuntu-latest\n'
            '    steps:\n      - run: echo hi\n', encoding='utf-8')
        proc = subprocess.run(
            [sys.executable, str(TOOLS / 'gate_coverage_audit.py'), '--fatal',
             '--root', str(fake)],
            cwd=tmp, capture_output=True, text=True, timeout=120,
        )
        why = '合成假仓：manifest 的 fatal 门禁既不在 ci.yml 也不在 gate_of_gates → 必须报缺失'
        if proc.returncode == 0:
            problems.append('反例未拦下：gate_coverage_audit（%s）——返回 0' % why)
            print(' %-22s ❌ %s' % ('gate_coverage_audit', why))
        else:
            passed += 1
            print(' %-22s ✅ %s' % ('gate_coverage_audit', why))

        # 2) 空扫即失败：layer_audit 传一个空 --lib 目录必须失败（不是报绿）。
        empty = Path(tmp) / 'empty-lib'
        empty.mkdir()
        proc = subprocess.run(
            [sys.executable, str(TOOLS / 'layer_audit.py'), '--fatal', '--lib', str(empty)],
            cwd=tmp, capture_output=True, text=True, timeout=120,
        )
        if proc.returncode == 0:
            problems.append('layer_audit 空扫仍返回 0（空扫即失败规则失效）')
            print(' %-22s ❌ 空扫即失败' % 'layer_audit')
        else:
            passed += 1
            print(' %-22s ✅ 空扫即失败（--lib 空目录）' % 'layer_audit')

        # 3) doc_sync_gate（v29 第三轮升 fatal）：「只改 lib 不改文档」必须失败。
        #    变更门禁要 `git diff <base>...HEAD`，而元门禁的仓库副本不带 `.git`
        #    （无 git 时脚本只会 ⚠ SKIP 并返回 0，测不出能力）—— 故合成一个真 git 仓：
        #    提交① 放基线（lib/ + docs/），提交② 只改 lib/ 一行、文档一份都不动。
        why = '合成真 git 仓：只改 lib/ 不改任何文档 → code 规则必须打红'
        ds = Path(tmp) / 'docsync-root'
        (ds / 'tool').mkdir(parents=True)
        shutil.copy2(TOOLS / 'doc_sync_gate.py', ds / 'tool' / 'doc_sync_gate.py')
        (ds / 'lib').mkdir()
        (ds / 'lib' / 'a.dart').write_text('int a() => 1;\n', encoding='utf-8')
        (ds / 'docs').mkdir()
        (ds / 'docs' / 'X.md').write_text('# X\n', encoding='utf-8')
        g = ['git', '-C', str(ds), '-c', 'user.email=gate@example.invalid',
             '-c', 'user.name=gate-probe']
        ok_git = True
        try:
            subprocess.run(g + ['init', '-q'], cwd=tmp, capture_output=True,
                           text=True, timeout=60, check=True)
            subprocess.run(g + ['add', '-A'], cwd=tmp, capture_output=True,
                           text=True, timeout=60, check=True)
            subprocess.run(g + ['commit', '-q', '-m', 'base'], cwd=tmp,
                           capture_output=True, text=True, timeout=60, check=True)
            (ds / 'lib' / 'a.dart').write_text('int a() => 2;\n', encoding='utf-8')
            subprocess.run(g + ['add', '-A'], cwd=tmp, capture_output=True,
                           text=True, timeout=60, check=True)
            subprocess.run(g + ['commit', '-q', '-m', 'lib only'], cwd=tmp,
                           capture_output=True, text=True, timeout=60, check=True)
        except (OSError, subprocess.SubprocessError) as exc:  # pragma: no cover
            ok_git = False
            problems.append('反例 doc_sync_gate 注入失败（%s）：%s' % (why, exc))
            print(' %-22s ❌ %s（合成 git 仓失败）' % ('doc_sync_gate', why))
        proc = None
        if ok_git:
            proc = subprocess.run(
                [sys.executable, str(ds / 'tool' / 'doc_sync_gate.py'),
                 '--base', 'HEAD~1', '--fatal'],
                cwd=tmp, capture_output=True, text=True, timeout=120,
            )
        if proc is not None and proc.returncode == 0:
            problems.append('反例未拦下：doc_sync_gate（%s）——门禁返回 0；输出：%s'
                            % (why, (proc.stdout + proc.stderr).strip()[:160]))
            print(' %-22s ❌ %s' % ('doc_sync_gate', why))
        elif proc is not None:
            passed += 1
            print(' %-22s ✅ %s' % ('doc_sync_gate', why))
    return passed, total


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--fatal', action='store_true')
    args = ap.parse_args()

    issues: list[str] = []
    with tempfile.TemporaryDirectory() as cwd:
        print('临时 CWD：%s（模拟 CI 参数/CWD 错位）\n' % cwd)
        for name, extra, need in GATES:
            code, out = run_gate(name, extra, cwd)
            ok = code == 0 and need in out
            # 空跑检测：输出里不能出现「0 个文件」这类静默空扫。
            # `i18n_scan` 正常输出含「共 0 处（待本地化）」且同时含
            # 「语言清单一致」——那是"0 处未本地化"的成功态，不是空扫，
            # 故 B 项需与「无语言清单一致」同时成立才算空扫；A 项独立判定。
            empty_sweep = ('文件总数：0' in out or '共 0 处（待本地化' in out
                           and '语言清单一致' not in out)
            if empty_sweep:
                ok = False
            print(' %-22s exit=%d  证据「%s」=%s  %s' % (
                name, code, need, '有' if need in out else '无',
                '✅' if ok else '❌'))
            if not ok:
                issues.append('%s 在临时 CWD 下未通过或缺少扫描证据' % name)

        print('\n反例自测（门禁必须能拦下人为注入的缺陷；在临时仓库副本上做）：')
        passed, total = negative_tests(issues)
        s_pass, s_total = negative_special(issues)
        passed += s_pass
        total += s_total
        print(' 反例/属性校验通过 %d / %d（门禁反例 %d 支 + 空扫即失败 1 项）；'
              'SKIPPED %d 支（见下）'
              % (passed, total, total - 1, len(SKIPPED)))
        for sid, why in sorted(SKIPPED.items()):
            print('   · %s：%s' % (sid, why))

    if issues:
        print('\ngate-of-gates：发现 %d 处问题' % len(issues))
        for i in issues:
            print('  -', i)
        return 1 if args.fatal else 0
    print('\ngate-of-gates 通过：%d 支门禁在错误 CWD 下仍有能力，'
          '反例/属性校验 %d 项全部被拦下（SKIPPED %d 支已注明原因）'
          % (len(GATES), passed, len(SKIPPED)))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
