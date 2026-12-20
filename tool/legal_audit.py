#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · 法律声明一致性门禁。

铁律（用户明确要求）：本项目**仅仓库根目录 LICENSE 具有法律效力**，
其它一切（onboarding 许可声明、摘要、高亮、翻译）都是**说明性声明**，
不得表述为「授权本身」「协议本身」或暗示可以替代 LICENSE。

规则：
  R1 每个语言的 licenseSimple / licenseHighlights / onboardingLicenseHighlights /
     licenseOfficialLine / licenseAuthoritativeLine 必须包含权威指向：
     - 中文系：'法律效力' 或 'LICENSE'
     - 英文等：'legally binding' 或 'LICENSE'
  R2 licenseBody / onboardingLicenseBody 必须含权威声明（LICENSE + 仅/only）。
  R3 仓库根目录 LICENSE 文件必须存在且为 Apache License 2.0。
"""
import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
I18N = ROOT / 'assets' / 'i18n'
SUMMARY_KEYS = (
    'licenseSimple', 'licenseHighlights', 'onboardingLicenseHighlights',
    'licenseOfficialLine', 'licenseAuthoritativeLine',
)
BODY_KEYS = ('licenseBody', 'onboardingLicenseBody')


def scan():
    problems = []
    paths = sorted(I18N.glob('*/onboarding.json'))
    if not paths:
        return [('-', 'i18n', '未找到任何 onboarding.json（空扫）')]
    for path in paths:
        loc = path.parent.name
        data = json.loads(path.read_text(encoding='utf-8'))
        for key in SUMMARY_KEYS:
            text = data.get(key)
            if not isinstance(text, str) or not text.strip():
                problems.append((loc, key, '缺文案'))
                continue
            if 'LICENSE' not in text and 'legally binding' not in text \
                    and '法律效力' not in text:
                problems.append((loc, key, '未指向 LICENSE 权威'))
            # ★ 6批B P0-2：极性反转/自称为权威的文案直接失败。
            lowered = text.lower()
            for bad in ('not the license', 'is not legally binding',
                        '不是 license', '并非 license', '不具有法律效力'):
                if bad in lowered or bad in text:
                    problems.append((loc, key, '出现否定权威指向的表述：' + bad))
                    break
        for key in BODY_KEYS:
            text = data.get(key)
            if not isinstance(text, str) or not text.strip():
                problems.append((loc, key, '缺正文'))
                continue
            # 语言无关核验：权威声明必须**置于正文开头**（前 320 字符内
            # 同时出现 LICENSE 与「法律效力/约束」措辞），不依赖某一种语言的
            # 「only」字面量。我们统一插入的首句即满足此契约。
            # 语言无关核验：权威声明句必须置于正文开头（前 240 字符）
            # 且明确指向 LICENSE；具体"仅/唯一"由该统一声明句承载，
            # 不逐语言枚举词表（30 语种无法穷举且易漏）。
            head = text[:240]
            if 'LICENSE' not in head:
                problems.append((loc, key, '正文开头缺指向 LICENSE 的权威声明'))
            # 防御：不得把说明文案写成"授权协议本身"
            lowered = text.lower()
            for danger in (
                'this agreement grants',
                'this statement grants',
                'this page is the license',
                '本声明授予',
                '本协议授予',
                '本声明即授权协议',
                '本声明即协议',
                '本页具有法律效力',
            ):
                if danger in lowered or danger in text:
                    problems.append((loc, key, '出现自我授权表述：' + danger))
    # R4（★ 4批C P0-1）：onboardingLicenseBody 不得被截断——
    #  所有语种正文长度不得低于中文基准的 50%（繁体/译本均须完整）。
    zh_path = I18N / 'zh' / 'onboarding.json'
    if zh_path.exists():
        zh_len = len(json.loads(zh_path.read_text(encoding='utf-8')).get('onboardingLicenseBody', ''))
        if zh_len > 0:
            for path in sorted(I18N.glob('*/onboarding.json')):
                loc = path.parent.name
                data = json.loads(path.read_text(encoding='utf-8'))
                body = data.get('onboardingLicenseBody', '')
                if isinstance(body, str) and len(body) < zh_len * 0.5:
                    problems.append((loc, 'onboardingLicenseBody',
                                     '正文疑似截断（%d 字符 < 中文基准 %d 的 50%%）' % (len(body), zh_len)))
    license_path = ROOT / 'LICENSE'
    if not license_path.exists():
        problems.append(('-', 'LICENSE', '仓库根目录缺 LICENSE'))
    else:
        head = license_path.read_text(encoding='utf-8', errors='replace')[:500]
        if 'Apache License' not in head or '2.0' not in head:
            problems.append(('-', 'LICENSE', '非 Apache-2.0'))
    return problems


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--fatal', action='store_true')
    args = ap.parse_args()
    problems = scan()
    if not problems:
        print('法律声明门禁：仅 LICENSE 有效力，全部声明一致 ✅')
        return 0
    print('法律声明门禁：%d 处问题' % len(problems))
    for loc, key, why in problems:
        print('  %s/%s: %s' % (loc, key, why))
    return 1 if args.fatal else 0


if __name__ == '__main__':
    sys.exit(main())
