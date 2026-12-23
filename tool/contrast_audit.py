#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 语义色 WCAG 对比度门禁（明暗双档）。

解析 `lib/surface/view/theme.dart` 中 `OgLSemanticColors.light / .dark`，
对**明、暗两档**分别按 Material 3 的 `surface` 与 `surfaceContainerHighest`
底色计算 WCAG 2.1 对比度：

- 正文级：语义色（success / warning / info）对两种 surface ≥ **4.5:1**（v2 起；
  此前只对暗色 `surface` 查 3.0，浅色容器底上 3.78 的退化被漏掉）；
- 色块内文字：`onSuccess/onWarning/onInfo` 对各自色块 ≥ 4.5:1；
- 图标/强调级：语义色对 `surface` ≥ 3.0:1（由上面的 4.5 自动覆盖）。

底色取「GitHub 蓝 #0969DA 种子下的 M3 实测值」：
  dark : surface #121212 / surfaceContainerHighest #1C2128
  light: surface #F9F9FF / surfaceContainerHighest #E2E2E9
（调色板时改 theme.dart；若主题改种子色，需要同步这里的实测底色。）

用法：python3 tool/contrast_audit.py [--fatal]
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
THEME = ROOT / 'lib' / 'surface' / 'view' / 'theme.dart'

# M3 实测底色（种子 #0969DA）。
SURFACES = {
    'dark': {'surface': '0xFF121212', 'surfaceContainerHighest': '0xFF1C2128'},
    'light': {'surface': '0xFFF9F9FF', 'surfaceContainerHighest': '0xFFE2E2E9'},
}
TEXT_MIN = 4.5


def _srgb_to_linear(c: float) -> float:
    if c <= 0.03928:
        return c / 12.92
    return ((c + 0.055) / 1.055) ** 2.4


def _relative_luminance(r: int, g: int, b: int) -> float:
    return (
        0.2126 * _srgb_to_linear(r / 255)
        + 0.7152 * _srgb_to_linear(g / 255)
        + 0.0722 * _srgb_to_linear(b / 255)
    )


def contrast(fg_hex: str, bg_hex: str) -> float:
    """WCAG 2.1 对比度（两值均形如 0xFFRRGGBB）。"""
    def lum(h: str) -> float:
        v = int(h, 16)
        return _relative_luminance((v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF)
    l1, l2 = lum(fg_hex), lum(bg_hex)
    hi, lo = max(l1, l2), min(l1, l2)
    return (hi + 0.05) / (lo + 0.05)


def _extract_colors(source: str, dark: bool) -> dict[str, str]:
    """提取 OgLSemanticColors.light / .dark 的语义色。"""
    key = 'dark' if dark else 'light'
    m = re.search(
        r'static const OgLSemanticColors ' + key + r' = OgLSemanticColors\((.*?)\n  \);',
        source, re.S)
    if not m:
        return {}
    body = m.group(1)

    def token(name: str) -> str | None:
        mm = re.search(r'(?<![A-Za-z])' + name + r':\s*(?:const\s+)?Color\((0x[0-9A-Fa-f]{8})\)', body)
        if mm:
            return mm.group(1)
        mm = re.search(r'(?<![A-Za-z])' + name + r':\s*Colors\.(white|black)', body)
        if mm:
            return '0xFFFFFFFF' if mm.group(1) == 'white' else '0xFF000000'
        return None

    out: dict[str, str] = {}
    for n in ('success', 'onSuccess', 'warning', 'onWarning', 'info', 'onInfo'):
        v = token(n)
        if v:
            out[n] = v
    return out


def audit_mode(source: str, dark: bool) -> list[str]:
    mode = 'dark' if dark else 'light'
    problems: list[str] = []
    c = _extract_colors(source, dark=dark)
    if not c:
        return [f'[{mode}] 未在 theme.dart 找到 OgLSemanticColors 定义']

    # 色块内文字（on* 对各自色块底）≥ 4.5
    for fg_name, bg_name, desc in (
        ('onSuccess', 'success', 'success 色块内文字'),
        ('onWarning', 'warning', 'warning 色块内文字'),
        ('onInfo', 'info', 'info 色块内文字'),
    ):
        fg, bg = c.get(fg_name), c.get(bg_name)
        if fg is None or bg is None:
            problems.append(f'[{mode}] {fg_name}/{bg_name} 未定义')
            continue
        ratio = contrast(fg, bg)
        if ratio < TEXT_MIN:
            problems.append(f'[{mode}] {fg_name} 对 {bg_name} {ratio:.2f}:1 < {TEXT_MIN}（{desc}）')

    # 语义色本体对两种 surface ≥ 4.5（正文级；标签/内联文字会用它当文字色）
    for name in ('success', 'warning', 'info'):
        v = c.get(name)
        if v is None:
            problems.append(f'[{mode}] {name} 未定义')
            continue
        for surf_name, surf_hex in SURFACES[mode].items():
            ratio = contrast(v, surf_hex)
            if ratio < TEXT_MIN:
                problems.append(
                    f'[{mode}] {name} 对 {surf_name} {ratio:.2f}:1 < {TEXT_MIN}（文字级）')
    return problems


def audit() -> list[str]:
    source = THEME.read_text(encoding='utf-8')
    return audit_mode(source, dark=True) + audit_mode(source, dark=False)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description='语义色对比度审计（明暗双档）')
    ap.add_argument('--fatal', action='store_true', help='有问题即 exit 1')
    a = ap.parse_args(argv)
    problems = audit()
    print('语义色对比度审计（明暗双档）：%d 处问题' % len(problems))
    for p in problems:
        print('  - ' + p)
    return 1 if (problems and a.fatal) else (1 if problems else 0)


if __name__ == '__main__':
    sys.exit(main())
