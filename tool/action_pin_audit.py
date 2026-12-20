"""OGL · workflow 第三方 Action 版本守卫。

所有 `uses:` 必须钉 40 位 commit SHA（`owner/repo@<40hex> # vN` 注释可选但推荐），
禁止浮动分支（@main/@master/@HEAD/@latest）与只写 major tag（@v4 会随上游漂移）。
新增/升级 Action 必须显式更新本文件的 ALLOWED 并写清版本注释。
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WF = ROOT / '.github' / 'workflows'

# 已审基线：action@版本（全部为官方 major tag，非浮动分支）。
ALLOWED = {
    'actions/cache/restore@0057852bfaa89a56745cba8c7296529d2fc39830',
    'actions/cache/save@0057852bfaa89a56745cba8c7296529d2fc39830',
    'actions/cache@0057852bfaa89a56745cba8c7296529d2fc39830',
    'actions/checkout@11d5960a326750d5838078e36cf38b85af677262',
    'actions/download-artifact@d3f86a106a0bac45b974a628896c90dbdf5c8093',
    'actions/setup-python@a26af69be951a213d495a4c3e4e4022e16d87065',
    'actions/upload-artifact@ea165f8d65b6e75b540449e92b4886f43607fa02',
    'softprops/action-gh-release@3bb12739c298aeb8a4eeaf626c5b8d85266b0e65',
    'subosito/flutter-action@65e5822761c45b7f5db6a348c78e39e77e3ff2dc',
}
FLOATING = re.compile(r'@(main|master|HEAD|latest)\b')
SHA = re.compile(r'@[0-9a-f]{40}$')
USES = re.compile(r'^\s*-?\s*uses:\s*([^\s#]+)')


def audit() -> list[str]:
    issues: list[str] = []
    for path in sorted(WF.glob('*.yml')):
        for lineno, line in enumerate(
                path.read_text(encoding='utf-8').splitlines(), 1):
            m = USES.match(line)
            if not m:
                continue
            spec = m.group(1).strip().strip('"\'')
            if spec.startswith('./') or spec.startswith('docker://'):
                continue  # 本地 action / 容器镜像另论
            if '@' not in spec:
                issues.append(f'{path.name}:{lineno} {spec} 缺少版本')
            elif FLOATING.search(spec):
                issues.append(f'{path.name}:{lineno} {spec} 使用浮动分支')
            elif not SHA.search(spec):
                issues.append(
                    f'{path.name}:{lineno} {spec} 未钉 40 位 SHA（@vN 可随上游漂移）')
            elif spec not in ALLOWED:
                issues.append(
                    f'{path.name}:{lineno} {spec} 不在已审基线（新增/升级需登记）')
    return issues


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--fatal', action='store_true')
    args = ap.parse_args()
    if not list(WF.glob('*.yml')):
        print('[fatal] Action 版本守卫：未找到任何 workflow 文件')
        return 1
    issues = audit()
    print('Action 版本守卫：%d 处' % len(issues))
    for i in issues:
        print('  ' + i)
    if args.fatal and issues:
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
