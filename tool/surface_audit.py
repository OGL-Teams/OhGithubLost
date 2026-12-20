#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · L3 展示层内部子层审计（view / controller / core / pages）。

## 规范来源
`docs/SURFACE_LAYERING.md` —— L3 内部双子层契约。

## 依赖方向（单向，不可逆）
```
pages  →  controller  →  view  →  core
pages  →  view
controller → view（只许读令牌常量，不许实例化视觉件）
view   ↛  controller / pages / app
controller ↛ pages
```

## 规则
R1 `view/**` 不得 import `controller/`、`app/`、`pages/`、装配根与门面。
R2 `view/**` 不得出现业务面符号：`SurfaceBridge`、`.domain.`、`widget.surface`。
R3 `view/**` 不得直接调交互 API：`Navigator.of`、`showDialog`、`showModalBottomSheet`、
   `OgLNotifier`、`ogLShowDialog`（对话框一律经回调注入）。
R4 `controller/**` 不得 import `pages/`。
R5 `controller/**` 不得实例化 `view/` 的 Widget 类（读常量放行）。
R6 `core/**` 只许被 view / controller / pages 依赖，不得反向依赖三者。
R7 文件头 `/// L3-view` / `/// L3-controller` / `/// L3-core` 前缀须与目录一致。
R8 `pages/**` 不得直接 import `dart:io` / `package:crypto`（IO/哈希属底座）。
   `package:flutter/services` 本身是个大桶：页面可以用它的**表单输入**能力
   （`TextInputFormatter`）与 `rootBundle`（资源读取）；但不得用它做**交互通道**
   （`HapticFeedback` / `SystemChrome` / `Clipboard`）——那属 controller。
R9 `controller/**` 不得**定义** Widget 类（`class X extends StatelessWidget|StatefulWidget`）——
   交互包装壳属历史裁决，全部登记迁移基线（见 `R9_ALLOW`），不得新增。

## 迁移期豁免
`MIGRATION_ALLOW` 登记存量例外（文件 → 规则集合），每条带到期版本；
到期未清理即视为违规（豁免不是永久通行证）。

## 用法
    python3 tool/surface_audit.py            # 打印报告
    python3 tool/surface_audit.py --fatal    # 有违规即退出 1（供 CI 使用）
"""
import argparse
import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
SURFACE = REPO_ROOT / 'lib' / 'surface'

# 四个子层与其目录前缀
SUBLAYERS = {
    'view': 'view/',
    'controller': 'controller/',
    'core': 'core/',
    'pages': 'pages/',
}

# 顶层遗留（L3 门面 / 装配根 / 设置控制器）—— 不属于任何子层，规则另行约定。
TOP_LEVEL_FILES = {'types.dart', 'surface_bridge.dart', 'settings.dart'}

# R3：view 层禁止的交互 API
FORBIDDEN_IN_VIEW = [
    (re.compile(r'\bNavigator\.(of|push|pushNamed|pop)\b'), 'R3 交互 API（导航）'),
    (re.compile(r'\bshowDialog\b|\bshowModalBottomSheet\b'), 'R3 交互 API（弹层）'),
    (re.compile(r'\bOgLNotifier\b'), 'R3 交互 API（提示通道）'),
    (re.compile(r'\bogLShowDialog\b|\bogLShowSheet\b'), 'R3 交互 API（项目弹层封装）'),
    (re.compile(r'\bOgLSettingsController\b'), 'R3 交互 API（设置控制器）'),
    # ★ 第 4 批审查：SURFACE_LAYERING §五 早就写着要拦这两个，门禁却没实现。
    (re.compile(r'\bshowSnackBar\b'), 'R3 交互 API（SnackBar）'),
    (re.compile(r'\bSharedPreferences\b'), 'R3 持久化（SharedPreferences）'),
]

# R2：view 层禁止的业务面符号
FORBIDDEN_IN_VIEW_SERVICE = [
    (re.compile(r'\bSurfaceBridge\b'), 'R2 业务面（SurfaceBridge）'),
    (re.compile(r'\.domain\.'), 'R2 业务面（domain 访问）'),
    (re.compile(r'\bwidget\.surface\b'), 'R2 业务面（页面注入的桥）'),
]

# R5：controller 层不得实例化的 view Widget 类
VIEW_WIDGET_RE = re.compile(
    r'^(?:abstract\s+)?(?:final\s+)?class\s+(\w+)'
    r'(?:<[^>]*>)?\s+extends\s+(?:StatelessWidget|StatefulWidget)',
    re.M)

# ★ 2026-12-19 补：单/双引号 + r'' 前缀 + 条件 import 的多分支 + part/part of。
#   此前只认「行首单引号」，双引号 / `import 'a' if (dart.library.io) 'b'` 能绕过。
_STR = r"""(?:r?'[^']*'|r?"[^"]*")"""
IMPORT_RE = re.compile(
    r"^\s*(?:import|export|part|part\s+of)\s+((?:\S+\s+|\s*)?" + _STR + r")"
    r"(?:\s*if\s*\([^)]*\)\s*" + _STR + r")?",
    re.M)
STR_LIT_RE = re.compile(r'r?\'([^\']*)\'|r?"([^"]*)"')

def import_targets(line: str) -> list[str]:
    """从一条 import/export/part 行里抽出所有字符串字面量（含条件分支）。"""
    return [a or b for a, b in STR_LIT_RE.findall(line)]


# 迁移期豁免：{相对路径: (规则集合, 到期版本)}
MIGRATION_ALLOW: dict[str, tuple[set[str], str]] = {
    # 例：'app/async.dart': ({'R1'}, 'v18.0.0'),
}

# R8：pages 不得直接 import 这些（IO / 哈希 / 平台通道）——存量豁免，到期清零。
R8_ALLOW: dict[str, str] = {
    'pages/settings_page.dart': '字体选盘写盘待下沉 controller/platform',
}

# R9：controller 里**定义** Widget 类的存量（交互包装壳）；不得新增，迁出即删。
R9_ALLOW: dict[str, str] = {
    'controller/desktop_window.dart': 'OgLTitleBar / OgLWindowFrame（自绘标题栏壳）',
    'controller/keyboard_guard.dart': 'OgLKeyboardGuard（交互包装）',
    'controller/shortcuts.dart': 'OgLShortcuts（交互包装）',
    'controller/notice_center.dart': 'OgLNoticeHost（通知宿主，需 Navigator）',
}

R8_FORBIDDEN = re.compile(
    r"^\s*import\s+(?:'dart:io'|'package:crypto/[^']*')",
    re.M)
# pages 里 services 用在交互通道（触觉/系统 UI/剪贴板）也算 R8（表单格式化器与 rootBundle 放行）。
R8_SERVICES_INTERACTION = re.compile(
    r'\b(HapticFeedback|SystemChrome|Clipboard)\b')

CONTROLLER_WIDGET_DEF_RE = re.compile(
    r'^\s*(?:abstract\s+)?(?:final\s+)?class\s+\w+(?:<[^>]*>)?\s+extends\s+'
    r'(?:StatelessWidget|StatefulWidget)',
    re.M)



def all_imports(text: str) -> list[str]:
    """逐行扫 import/export/part，返回全部被引用的目标路径（含条件分支）。"""
    out: list[str] = []
    for line in text.splitlines():
        if not re.match(r'^\s*(?:import|export|part)\b', line):
            continue
        out.extend(import_targets(line))
    return out

def norm(path: Path) -> str:
    return path.relative_to(SURFACE).as_posix()


def sublayer_of(rel: str) -> str | None:
    for name, prefix in SUBLAYERS.items():
        if rel.startswith(prefix):
            return name
    return None


def resolve(rel: str, imp: str) -> str | None:
    """把 import 目标解析为相对 surface 的路径；越出 surface 根返回 None。"""
    base = rel.rsplit('/', 1)[0] if '/' in rel else ''
    parts = [p for p in base.split('/') if p]
    for part in imp.split('/'):
        if part == '..':
            if not parts:
                # ★ 7A P2-3：越界相对路径明确判为 None（此前被拼成怪路径漏判）。
                return None
            parts.pop()
        elif part in ('.', ''):
            continue
        else:
            parts.append(part)
    return '/'.join(parts)


def _version_expired(until: str) -> bool:
    """until 形如 v1.2.3；与 pubspec 当前版本比较，已到期返回 True。"""
    import re as _re
    try:
        cur = ''
        for line in (ROOT / 'pubspec.yaml').read_text(encoding='utf-8').splitlines():
            if line.startswith('version:'):
                cur = line.split(':', 1)[1].strip().split('+')[0]
                break
        def num(v):
            m = _re.match(r'v?(\d+)\.(\d+)(?:\.(\d+))?', v.strip())
            return tuple(int(x or 0) for x in m.groups()) if m else None
        a, b = num(until), num(cur)
        return bool(a and b and b >= a)
    except Exception:
        return False


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument('--fatal', action='store_true')
    args = parser.parse_args()

    violations: list[tuple[str, str, str]] = []
    total = 0
    exempt_used: list[str] = []

    files = sorted(SURFACE.rglob('*.dart'))
    if not files:
        print('::error::surface_audit 扫描到 0 个 Dart 文件（路径无效？）')
        return 1

    # 先收集 view 层的 Widget 类名（R5 用）
    view_widgets: set[str] = set()
    for f in files:
        if not norm(f).startswith('view/'):
            continue
        text = f.read_text(encoding='utf-8')
        view_widgets |= set(VIEW_WIDGET_RE.findall(text))

    for f in files:
        rel = norm(f)
        total += 1
        text = f.read_text(encoding='utf-8')
        code = '\n'.join(l for l in text.split('\n')
                         if not l.strip().startswith('//'))
        layer = sublayer_of(rel)
        allow_rules, until = MIGRATION_ALLOW.get(rel, (set(), ''))
        if allow_rules:
            exempt_used.append('%s(%s)' % (rel, until or '无到期版本'))
            if until and _version_expired(until):
                violations.append((rel, 'EXEMPT-EXPIRED',
                                   '迁移豁免已到到期版本 %s，必须清理' % until))

        def exempt(rule: str) -> bool:
            return rule in allow_rules

        if layer == 'view':
            for imp in all_imports(text):
                if imp.startswith('package:'):
                    continue
                target = resolve(rel, imp)
                if target is None:
                    continue
                if target.startswith(('controller/', 'app/', 'pages/')):
                    if not exempt('R1'):
                        violations.append((rel, imp, 'R1 view 不得依赖 %s' %
                                          target.split('/')[0]))
                if target in ('surface_bridge.dart', 'types.dart', 'settings.dart'):
                    if not exempt('R1'):
                        violations.append((rel, imp, 'R1 view 不得依赖门面/装配根/设置控制器'))
            for pattern, why in FORBIDDEN_IN_VIEW_SERVICE:
                if not exempt('R2') and pattern.search(code):
                    violations.append((rel, why, 'R2'))
            for pattern, why in FORBIDDEN_IN_VIEW:
                if not exempt('R3') and pattern.search(code):
                    violations.append((rel, why, 'R3'))

        elif layer == 'controller':
            for imp in all_imports(text):
                if imp.startswith('package:'):
                    continue
                target = resolve(rel, imp)
                if target is None:
                    continue
                if target.startswith('pages/') and not exempt('R4'):
                    violations.append((rel, imp, 'R4 controller 不得依赖 pages'))
            if not exempt('R5'):
                for name in sorted(view_widgets):
                    if re.search(r'\b%s\s*[<(]' % re.escape(name), code):
                        violations.append((rel, name, 'R5 controller 不得实例化 view 组件'))
            # ★ R9：controller 不得**定义** Widget 类（存量登记 R9_ALLOW，不得新增）。
            if rel not in R9_ALLOW and CONTROLLER_WIDGET_DEF_RE.search(code):
                violations.append(
                    (rel, 'class ... extends StatelessWidget|StatefulWidget', 'R9 controller 不得定义 Widget 类'))

        elif layer == 'core':
            for imp in all_imports(text):
                if imp.startswith('package:'):
                    continue
                target = resolve(rel, imp)
                if target is None:
                    continue
                if target.startswith(('view/', 'controller/', 'pages/')):
                    if not exempt('R6'):
                        violations.append((rel, imp, 'R6 core 不得依赖上层'))

        # ★ R8：pages 不得直接 import dart:io / crypto；services 只许输入格式化器/rootBundle，
        #   不得做交互通道（Haptic / SystemChrome / Clipboard）。存量豁免 R8_ALLOW。
        if layer == 'pages' and rel not in R8_ALLOW:
            if R8_FORBIDDEN.search(code):
                violations.append(
                    (rel, 'dart:io | crypto', 'R8 pages 不得直接 import IO/哈希'))
            elif R8_SERVICES_INTERACTION.search(code):
                violations.append(
                    (rel, 'HapticFeedback | SystemChrome | Clipboard', 'R8 pages 不得用 services 做交互通道'))

        # R7：文件头前缀与目录一致
        if layer:
            m = re.match(r'///\s*L3-(view|controller|core|page)\b', text)
            if m and m.group(1) != ('page' if layer == 'pages' else layer):
                violations.append(
                    (rel, m.group(1), 'R7 文件头层级前缀与目录不符'))

    print('L3 子层审计（%s）：%d 个文件' % (SURFACE, total))
    print('view 组件类：%d 个（R5 基线）' % len(view_widgets))
    print('违规：%d 处' % len(violations))
    for rel, what, why in violations:
        print('  %-58s %-28s %s' % (rel, what, why))
    if exempt_used:
        print('迁移期豁免生效：%s' % ', '.join(exempt_used))
    if args.fatal and violations:
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
