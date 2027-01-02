#!/usr/bin/env python3
"""OGL · UI 细节度门禁（设计令牌一致性）。

## 它防的是什么
本仓库曾出现：卡片圆角 2/6/8/12/24 五种并存、间距 10/20/28 等非刻度值散落、
同一角色的按钮两处圆角不同、硬编码 `Colors.red` 绕过 `colorScheme`。
这些都不是语法问题，编译器不会报错，但会让界面"看着不对劲"。

因此把**设计令牌之外的字面值**设为门禁：

| 规则 | 说明 |
| --- | --- |
| 裸 `EdgeInsets.*(数字)` | 必须用 `OgLSpace.*` |
| 裸 `SizedBox(height/width: 数字)` | 必须用 `OgLSpace.*` |
| 裸 `BorderRadius.circular(数字)` | 必须用 `OgLRadius.*` |
| 裸 `fontSize: 数字`（非等宽字体） | 必须用 `textTheme.*` |
| `Colors.<名>` / `Color(0x…)` | 必须用 `colorScheme.*` 或 `OgLSemanticColors` |
| `Duration(milliseconds: 数字)`（motion.dart 外） | 动效必须走档位表 |
| `Curves.<名>`（允许清单外） | 曲线必须走档位表 |
| 裸动作图标 `Icon(Icons.content_copy/copy_all_outlined/open_in_new/delete_outline/refresh/restart_alt)` | 复制/批量复制/外部打开/删除/刷新/重试全部必须经 `OgLIcons.*` 语义层 |
| 裸 `Icon(..., size: 数字)` | 图标尺寸必须取 `OgLIconSize.*` 档位（v29 P1-8：`code_editor_page` 曾裸写 32） |
| 令牌派生值 `OgLSpace.x / 数字` | 刻度外派生值（v29 P1-2：`OgLSpace.xxs / 2` 曾产出 2dp，静态查不到） |
| 裸 `Hero(` | 共享元素必须经 `OgLSharedElement`（唯一实现，带 `OgLAnim.sharedElement` 门控） |
| `VisualDensity.compact` | 触控目标 ≥48dp：密度只由主题层 `ogLDensityOf()` 决定（§11） |

例外一律登记在 [ALLOW]，并写明**为什么它是数据而不是设计漂移**。

用法：
    python3 tool/ui_audit.py            # 报告
    python3 tool/ui_audit.py --fatal    # CI：有问题即失败
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LIB = ROOT / 'lib'

# ── 例外登记（文件 → 理由）────────────────────────────────────────────────
# 只登记"这些字面值本身就是数据"的文件，**不登记**"懒得改"的文件。
ALLOW = {
    # ★ v2：值从「理由」改为「(理由, 允许的规则标签集合)」——只免登记过的规则，
    #   同一文件里的其它规则照常检查。没有命中任何规则的条目已删除（不再整文件豁免）。
    'lib/surface/view/tokens/og_l_space.dart': ('间距令牌定义自身', {'裸 EdgeInsets'}),
    'lib/surface/view/tokens/og_l_radius.dart': ('圆角 / 图标令牌定义自身', {'裸 BorderRadius'}),
    'lib/surface/view/tokens/og_l_icons.dart': ('图标语义层定义自身', {'裸动作图标'}),
    'lib/surface/view/theme.dart': ('组件级主题 —— 设计令牌的唯一来源（含密度档位 ogLDensityOf 的唯一实现）', {'字面色', '裸 BorderRadius', '裸曲线', '裸动画时长', '裸 fontSize', '裸 EdgeInsets', '禁 VisualDensity.compact'}),
    'lib/surface/view/tokens/file_icons.dart': ('文件类型图标色（GitHub 语言色，属数据）', {'字面色'}),
    'lib/surface/view/tokens/og_l_code_palette.dart': ('代码配色色板（用户可选外观，属数据）', {'字面色'}),
    'lib/surface/view/widgets/editor/code_editor_field.dart': ('代码高亮配色（语法着色，属数据）', {'字面色'}),
    'lib/surface/view/boot_splash.dart': ('首帧占位屏 —— 渲染时主题尚未编译，只能字面色/字号', {'字面色', '裸 fontSize'}),
    'lib/surface/view/motion/shader_warmup.dart': ('着色器预热 —— 离屏绘制，用户不可见', {'字面色', '自绘控件'}),
    'lib/surface/view/motion/motion.dart': ('动效档位表 —— 时长/曲线唯一来源', {'裸动画时长', '裸曲线'}),
    'lib/surface/view/motion/animations.dart': ('共享元素（Hero）唯一实现', {'裸 Hero'}),
    'lib/main.dart': ('全局 ErrorWidget 兜底 —— 主题尚未存在时的字面色', {'字面色', '裸 fontSize'}),
    'lib/base/disk/disk_cache.dart': ('读回延迟（缓存策略，非动画）', {'裸动画时长'}),
    'lib/base/net/net_retry.dart': ('重试退避（网络策略，非动画）', {'裸动画时长'}),
    'lib/surface/pages/action_log_page.dart': ('日志查找防抖窗口（打字节流，非动效时长）', {'裸动画时长'}),
    'lib/surface/pages/search_page.dart': ('搜索输入防抖窗口（打字节流，非动效时长）', {'裸动画时长'}),
    'lib/surface/pages/code_editor_page.dart': ('草稿自动保存防抖（非动画）', {'裸动画时长'}),
}

# 间距 / 圆角刻度（出现这些值以外的一律算漂移）
SPACE_SCALE = {'4', '8', '12', '16', '24', '32', '48', '64'}
RADIUS_SCALE = {'4', '8', '12', '16', '24', '999'}

NUM = r'(\d+(?:\.\d+)?)'

RULES = [
    ('裸 EdgeInsets', re.compile(r'EdgeInsets\.(?:all|symmetric|only|fromLTRB)\(([^)]*)\)')),
    ('裸 SizedBox', re.compile(r'SizedBox\((?:height|width): ' + NUM + r'\)')),
    ('裸 BorderRadius', re.compile(r'BorderRadius\.circular\(' + NUM + r'\)')),
    ('裸 fontSize', re.compile(r'(?:fontSize|selectedFontSize|unselectedFontSize): ' + NUM)),
    ('字面色', re.compile(r'(?:Colors\.[a-z]+|Color\(0x[0-9A-Fa-f]{6,8}\))')),
    ('裸动画时长', re.compile(r'Duration\(milliseconds: ' + NUM + r'\)')),
    ('裸曲线', re.compile(r'Curves\.([a-zA-Z]+)')),
    # ★ C 席 P1-2：动作图标语义层单向收编；定义 og_l_icons.dart 自身豁免。
    ('裸动作图标', re.compile(
        r'Icon\(Icons\.(?:content_copy|copy_all_outlined|open_in_new|'
        r'delete_outline|refresh|restart_alt)\b')),
    # ★ v17.2 纯 MD3 化（R-MD3-1）：除代码高亮（语法着色属领域数据渲染）
    #   外，界面层零自绘 —— 一切形状由 MD3 组件表达。
    ('自绘控件', re.compile(
        r'\bCustomPainter\b|\bCustomPaint\b|\bCanvas\b|'
        r'\bdrawRect\b|\bdrawPath\b|\bdrawCircle\b|\bPaint\(')),
    # ★ v17.2 MD3 规范对齐（R-MD3-3）：形状档必须走 MD3 刻度，
    #   禁止在主题层用非 MD3 数值（形状归 MD3 档位，见 m3 规范形状表）。
    ('非 MD3 形状档', re.compile(
        r'BorderRadius\.circular\(\s*(?:5|6|7|9|1[0-5]|1[7-9]|2[0-7]|29|3[0-9]|4[0-9]|5[0-9]|6[0-9]|7[0-9]|8[0-9]|9[0-9])\s*\)')),
    # ★ v17.2 纯 MD3 化（R-MD3-2）：**已被 MD3 原生组件取代**的旧件不得再现。
    #   这些件有 MD3 一一对应的原生组件，且项目内已无调用点 —— 保留它们
    #   只会形成"第二套组件库"，日后改版必漏。
    ('禁组件（MD3 已替代）', re.compile(
        r'\bOgLGlassContainer\b|\bOgLFlatTile\b|\bOgLFlatSectionLabel\b|'
        r'\bOgLFeedRow\b|\bBottomNavigationBar\b|\bElevatedButton\b|'
        r'\bRaisedButton\b')),
    # ★ v29 UI 分级（`docs/UI_GRADING.md`）：三条**零违规**新规则（落地时全仓
    #   0 命中，属防回归）。加规则前已实测：R1 仅剩注释里的历史叙述（本扫描
    #   跳过注释行）；R2 只拦「除以数字」，`OgLSpace.lg * 2` 这类算式不拦；
    #   R3 的实现只有 animations.dart 一处，已登记 ALLOW 标签「裸 Hero」。
    ('裸 Icon size', re.compile(r'\bIcon\([^)]*size:\s*\d')),
    ('令牌派生值', re.compile(r'OgL(?:Space|Radius|IconSize|Font)\.[a-zA-Z]+\s*/\s*\d')),
    ('裸 Hero', re.compile(r'\bHero\s*\(')),
    # ★ v29 B7（`docs/UI_GRADING.md` §11）：`VisualDensity.compact` 会把按钮 /
    #   分段控件 / IconButton 的命中区从 48dp 削到 40dp，破坏触控目标下限。
    #   密度只由主题层 `ogLDensityOf()` 决定（`view/theme.dart` 已登记 ALLOW，
    #   属"密度档位实现自身"）。落地前全仓 0 命中（注释里的历史叙述本扫描
    #   跳过注释行，不算命中）。
    ('禁 VisualDensity.compact', re.compile(r'VisualDensity\.compact')),
]

# 动作图标语义层本身允许用裸 Icons.* 定义常量（唯一事实源）。
ICON_SEMANTIC_SOURCE = 'lib/surface/view/tokens/og_l_icons.dart'

# 曲线允许清单 —— 与档位表（app/motion.dart 各档 curve/largeCurve/settleCurve）
# 实际使用的曲线族严格一致：easeOut、easeOutCubic、easeOutQuart、easeOutQuint、
# easeOutBack、linear（档位 0 关档用）。
# ★ B12 收紧：此前还放行 easeInOut / easeInOutCubic / fastOutSlowIn /
#   decelerate —— 四者全仓 0 处使用且不在档位表内，属「纸面白名单」漏洞。
CURVES_ALLOWED = {
    'easeOut', 'easeOutCubic', 'easeOutQuart', 'easeOutQuint',
    'easeOutBack', 'linear',
}

# 颜色允许清单（中性值，不属于设计漂移）
COLOR_NEUTRAL = {'Colors.transparent'}

# ★ v17.2 R-MD3-1 自绘例外：语法高亮是**领域数据渲染**（把 token 流画成彩色文字），
#   不是控件造型；MD3 无对应物，故登记豁免并写明理由。
PAINT_EXEMPT = {
    'lib/surface/view/widgets/editor/code_editor_field.dart':
        '语法高亮渲染器：领域数据渲染（token→彩色片段），非控件造型',
}


def rel(p: Path) -> str:
    # ★ 审计 audit15 批5 #12：支持 `--lib <临时副本>` 时仍输出 `lib/...` 形状的相对
    #   路径 —— ALLOW / PAINT_EXEMPT 的键是 `lib/...`，否则整份豁免表失效。
    try:
        return str(p.relative_to(LIB.parent)).replace('\\', '/')
    except ValueError:
        return str(p).replace('\\', '/')


def allow_entry(relpath: str):
    for k, v in ALLOW.items():
        if k.endswith('*'):
            if relpath.startswith(k[:-1]):
                return v
        elif relpath == k:
            return v
    return None


def rule_allowed(relpath: str, label: str) -> bool:
    e = allow_entry(relpath)
    return bool(e and label in e[1])


def scan() -> list[tuple[str, str, int, str]]:
    hits: list[tuple[str, str, int, str]] = []
    for p in sorted(LIB.rglob('*.dart')):
        r = rel(p)
        lines = p.read_text(encoding='utf-8').split('\n')
        for i, line in enumerate(lines, 1):
            stripped = line.strip()
            if stripped.startswith('//') or stripped.startswith('///'):
                continue

            # 1) EdgeInsets：参数里出现"刻度外"的数字
            for m in RULES[0][1].finditer(line):
                for num in re.findall(NUM, m.group(1)):
                    if num in ('0', '0.0'):
                        continue
                    if num not in SPACE_SCALE:
                        hits.append(('裸 EdgeInsets', r, i, stripped[:110]))
                        break

            # 2) SizedBox 数字
            m = RULES[1][1].search(line)
            if m and m.group(1) not in ('0', '0.0'):
                hits.append(('裸 SizedBox', r, i, stripped[:110]))

            # 3) BorderRadius 数字
            m = RULES[2][1].search(line)
            if m and m.group(1) not in RADIUS_SCALE:
                hits.append(('裸 BorderRadius', r, i, stripped[:110]))

            # 4) fontSize 字面量（等宽字体上下文放行）
            m = RULES[3][1].search(line)
            if m:
                ctx = '\n'.join(lines[max(0, i - 3):i + 2])
                if 'monospace' not in ctx and 'kOglMonoFamily' not in ctx:
                    hits.append(('裸 fontSize', r, i, stripped[:110]))

            # 5) 字面色
            for m in RULES[4][1].finditer(line):
                tok = m.group(0)
                if tok in COLOR_NEUTRAL:
                    continue
                if tok == 'Colors.entries':
                    continue
                # 「OgLSemanticColors.dark/light」是语义色令牌引用，含
                # Colors. 子串但不是字面色——判定要求 Colors 前不是标识符字符。
                if tok.startswith('Colors.') and m.start() > 0 and (
                        line[m.start() - 1].isalnum() or line[m.start() - 1] == '_'):
                    continue
                hits.append(('字面色', r, i, stripped[:110]))
                break

            # 6) 动画时长（motion.dart 是令牌来源，已白名单外）
            if RULES[5][1].search(line):
                # 行内豁免：等待/防抖时长不是动画，显式标注后可放行。
                ctx = '\n'.join(lines[max(0, i - 3):i])
                if 'ui-allow: debounce' not in ctx:
                    hits.append(('裸动画时长', r, i, stripped[:110]))

            # 7) 曲线
            m = RULES[6][1].search(line)
            if m and m.group(1) not in CURVES_ALLOWED:
                hits.append(('裸曲线', r, i, stripped[:110]))

            # 8) 裸动作图标（OgLIcons 语义层定义自身豁免）
            if r != ICON_SEMANTIC_SOURCE and RULES[7][1].search(line):
                hits.append(('裸动作图标', r, i, stripped[:110]))

            # 9) 自绘控件（除语法高亮渲染器登记例外）
            if r not in PAINT_EXEMPT and RULES[8][1].search(line):
                hits.append(('自绘控件', r, i, stripped[:110]))

            # 10) 禁组件（MD3 原生已替代的旧件）
            if RULES[9][1].search(line):
                hits.append(('禁组件（MD3 已替代）', r, i, stripped[:110]))

            # 11) 裸 Icon size（尺寸须取 OgLIconSize 档位）
            if RULES[11][1].search(line):
                hits.append(('裸 Icon size', r, i, stripped[:110]))

            # 12) 令牌派生值（刻度外算术派生）
            if RULES[12][1].search(line):
                hits.append(('令牌派生值', r, i, stripped[:110]))

            # 13) 裸 Hero（共享元素唯一实现是 OgLSharedElement）
            if RULES[13][1].search(line):
                hits.append(('裸 Hero', r, i, stripped[:110]))

            # 14) 禁 VisualDensity.compact（触控目标 ≥48dp；密度只由主题层定）
            if RULES[14][1].search(line):
                hits.append(('禁 VisualDensity.compact', r, i, stripped[:110]))
    # ★ v2：按（文件, 规则）过滤豁免——只免登记过的规则，其余照常拦截。
    return [h for h in hits if not rule_allowed(h[1], h[0])]


def main() -> int:
    global LIB
    ap = argparse.ArgumentParser()
    ap.add_argument('--fatal', action='store_true')
    ap.add_argument('--lib', default='', help='扫描根目录（默认仓库 lib/；门禁自测传临时副本）')
    args = ap.parse_args()
    if args.lib:
        LIB = Path(args.lib).resolve()

    dart_files = sorted(LIB.rglob('*.dart'))
    if not dart_files:
        print('[fatal] UI 细节度审计扫描到 0 个 Dart 文件（--lib 路径无效？）')
        return 1
    hits = scan()
    print('UI 细节度扫描（lib/，%d 个文件）：%d 处' % (len(dart_files), len(hits)))
    by_rule: dict[str, list] = {}
    for label, r, i, text in hits:
        by_rule.setdefault(label, []).append((r, i, text))

    for label in sorted(by_rule):
        rows = by_rule[label]
        print('\n## %s（%d）' % (label, len(rows)))
        for r, i, text in rows[:40]:
            print('  %s:%d  %s' % (r, i, text))
        if len(rows) > 40:
            print('  … 其余 %d 处' % (len(rows) - 40))

    if args.fatal and hits:
        print('\n[fatal] UI 细节度不合规：%d 处' % len(hits))
        return 1
    print('\nUI 细节度审计通过：0 处令牌外字面值' if not hits else '')
    return 0


if __name__ == '__main__':
    sys.exit(main())
