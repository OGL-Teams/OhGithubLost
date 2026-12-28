#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 推送前自证（pre-push check）。

## 为什么需要它
推送前要跑的东西散在多处：`sort_imports --dry-run --fatal` 单独一条、
`gate_runner --fatal` 又一条，跑完还要自己从输出里翻哪个 id 红了、该怎么修。
本脚本把「一条命令自证当前工作区可推」固定下来：

1. `python3 tool/sort_imports.py --dry-run --fatal`（import 顺序，含 --fatal）；
2. `python3 tool/gate_runner.py --fatal`（manifest 驱动的全量门禁）；
3. 打印「下一步该看什么」：失败项逐个给出 id 与修法提示，并用退出码 0/1 收口。

只做只读检查：不写盘、不 git add/commit/push。

用法：
    python3 tool/prepush_check.py            # 全量自证（失败清单 + 修法提示）
    python3 tool/prepush_check.py --quick    # 只跑第 1 步 + fatal 级门禁（跳过 warn 级）
    python3 tool/prepush_check.py --json     # 末尾附机器可读 JSON

退出码：0 = 可推；1 = 有失败项。
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# 失败项 → 修法提示（按门禁 id / 步骤名）。没登记的统一给「看输出末尾」。
FIX_HINTS: dict[str, str] = {
    'sort_imports': 'python3 tool/sort_imports.py（自动重排 import）',
    'build.sort_imports': 'python3 tool/sort_imports.py（自动重排 import）',
    'build.format': 'dart format --language-version=3.6 --output=none lib test 后按差异手工/工具修',
    'build.dart_syntax': 'dart format --output=none 定位无法解析的文件（多为括号/引号不配对）',
    'build.meta': 'python3 tool/gate_of_gates.py --fatal 看红掉的那支，修完单独重跑该门禁',
    'build.gate_coverage': 'python3 tool/gate_coverage_audit.py（按打印的缺失列表：补 ci.yml 步骤或 gate_of_gates 注册表）',
    'build.ci_config': 'python3 tool/ci_config_audit.py --fatal 看逐条问题（缓存键/权限/超时）',
    'build.action_pin': '把 uses: 钉到 40 位 SHA 并登记 tool/action_pin_audit.py 的 ALLOWED',
    'arch.layering': 'python3 tool/arch_audit.py --fatal 看越层 import，改成依赖契约或下层',
    'arch.surface': 'python3 tool/surface_audit.py --fatal 看 R1–R9 编号，按规则调整依赖方向',
    'arch.contract': 'python3 tool/contract_audit.py --fatal 看缺失的文件头 L0–L3 / 坏链',
    'arch.facade': 'python3 tool/facade_audit.py --fatal 看新增的服务类/字段，收回到类型门面',
    'arch.contract_diff': 'python3 tool/contract_diff_audit.py --fatal 看被删/改名的契约符号（破坏性变更）',
    'arch.domain_result': 'python3 tool/domain_result_coverage.py --fatal（补齐 DomainResult 实接面）',
    'style.ui': 'python3 tool/ui_audit.py --fatal 看字面值，换设计令牌或登记 ALLOW',
    'style.perf': 'python3 tool/perf_audit.py --fatal 看反模式行号，改结构或登记 SHADER_ALLOW',
    'style.motion': 'python3 tool/motion_audit.py --fatal 看硬编码 Duration，改用档位表',
    'style.contrast': 'python3 tool/contrast_audit.py 看语义色对对比度',
    'content.i18n_scan': 'python3 tool/i18n_scan.py --check（中文字面量/分片键不一致）',
    'content.i18n_shards': 'python3 tool/gate_i18n_shards.py --fatal 看具体语种与分片',
    'content.i18n_key': 'python3 tool/i18n_key_audit.py --fatal（页面 _t() 键需存在于分片）',
    'content.docs': 'python3 tool/docs_audit.py --fatal（版本戳/死链/发布说明缺失）',
    'content.readme_fact': 'python3 tool/readme_fact_audit.py --fatal（README 数字与 CI 版本对齐）',
    'content.version_sync': 'python3 tool/version_sync.py --fix（同步 pubspec / main.dart / 文档头）',
    'size.audit': 'python3 tool/size_audit.py --fatal（拆文件或降行数；新文件硬阈值 1500 行）',
    'content.ux_copy': 'python3 tool/ux_copy_audit.py --fatal（文案改走 ogLUserError）',
    'content.log_fidelity': 'python3 tool/log_fidelity_audit.py --fatal（失败要留痕，不许空 catch）',
    'content.legal': 'python3 tool/legal_audit.py --fatal（文案需指向 LICENSE 权威）',
    'content.voice': 'python3 tool/voice_audit.py --fatal（口风：去感叹号/绝对化承诺）',
    'content.i18n_dead': 'python3 tool/i18n_dead_keys.py（清理 zh 分片死键）',
}


def _run(cmd: list[str]) -> tuple[int, str, int]:
    """跑一条命令，返回 (rc, 输出, 毫秒)。"""
    t0 = time.time()
    p = subprocess.run(cmd, cwd=str(ROOT), capture_output=True, text=True)
    return p.returncode, (p.stdout or '') + (p.stderr or ''), int((time.time() - t0) * 1000)


def _tail(text: str, n: int = 6) -> list[str]:
    return [ln for ln in text.splitlines() if ln.strip()][-n:]


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description='推送前自证：sort_imports + 全量门禁 + 修法提示')
    ap.add_argument('--json', action='store_true', help='机器可读 JSON')
    ap.add_argument('--quick', action='store_true',
                    help='只跑第 1 步（sort_imports）与 fatal 级门禁（跳过 warn 级）')
    args = ap.parse_args(argv)

    steps: list[dict] = []
    print('═══ 推送前自证 / pre-push check ═══\n')

    # 第 1 步：import 顺序（dry-run：只报告不写盘）
    rc1, out1, ms1 = _run([sys.executable, 'tool/sort_imports.py', '--dry-run', '--fatal'])
    print('[1/2] sort_imports --dry-run --fatal：%s（%dms）' % ('✅ 通过' if rc1 == 0 else '❌ 失败', ms1))
    for ln in _tail(out1, 8):
        print('      ' + ln)
    steps.append({'step': 'sort_imports', 'rc': rc1, 'ms': ms1, 'tail': _tail(out1, 8)})

    # 第 2 步：全量门禁（gate_runner 读 manifest；--fatal 让它对 fatal 失败返回 1）
    runner = [sys.executable, 'tool/gate_runner.py', '--fatal']
    if args.quick:
        runner.insert(2, '--level')
        runner.insert(3, 'fatal')
    rc2, out2, ms2 = _run(runner)
    lines2 = [ln for ln in out2.splitlines() if ln.strip()]
    summary = lines2[-1] if lines2 else ''
    print('\n[2/2] gate_runner%s：%s（%dms）'
          % (' --level fatal --fatal' if args.quick else ' --fatal',
             '✅ 通过' if rc2 == 0 else '❌ 失败', ms2))
    for ln in lines2[-14:]:
        print('      ' + ln)
    steps.append({'step': 'gate_runner', 'rc': rc2, 'ms': ms2, 'summary': summary,
                  'tail': lines2[-14:]})

    # 失败项收集：从 gate_runner 的汇总行解析（「失败：a, b, c」），不再跑第二遍。
    failed_ids: list[str] = []
    if rc1 != 0:
        failed_ids.append('sort_imports')
    for ln in lines2:
        if ln.startswith('失败：'):
            failed_ids += [x.strip() for x in ln[len('失败：'):].split(',') if x.strip()]
    if rc2 != 0 and not any(ln.startswith('失败：') for ln in lines2):
        failed_ids.append('<gate_runner 未列出 id>')

    print('\n── 下一步 / next ──')
    if not failed_ids and rc1 == 0 and rc2 == 0:
        print('✅ 可推：import 顺序与全部 fatal 门禁通过。')
        if args.json:
            print(json.dumps({'ok': True, 'steps': steps, 'failed': []}, ensure_ascii=False, indent=2))
        return 0
    seen = set()
    for fid in failed_ids:
        if fid in seen:
            continue
        seen.add(fid)
        print('  ❌ %s  →  %s' % (fid, FIX_HINTS.get(fid, '看该门禁自身输出的末尾几行')))
    if not failed_ids:
        print('  ❌ 有步骤非零退出但未解析出 id：看上面 [1/2] / [2/2] 的输出')
    print('\n共 %d 项失败；修完重跑：python3 tool/prepush_check.py' % max(len(seen), 1))
    if args.json:
        print(json.dumps({'ok': False, 'steps': steps, 'failed': sorted(seen)},
                         ensure_ascii=False, indent=2))
    return 1


if __name__ == '__main__':
    raise SystemExit(main())
