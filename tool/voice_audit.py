#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""文档口风门禁：只检查三类面向读者的真资产，避免过度扩张误报。

范围（收敛）：
  - 宣传：README.md / README-en.md 的**卷首价值陈述区**（h1 到第一个 `## ` 之前），
    不检查贡献者/开发章节——那里本就属技术文档口径。
  - 使用：docs/guides/USAGE.md、changed/_content/v*.md（用户日志）。
  - 技术：docs/DOCUMENT_STYLE.md（口风契约本身）、docs/guides/VOICE_*.md（三份细则）
    的示例之外的正文，只查感叹号与表情——这类文档元描述里会出现「我们」一词，不查人称。

规则（只对铁定违规下手）：
  通用：正文禁用感叹号（Markdown 图片 `![]` 与代码块豁免）、表情符号。
  宣传卷首：禁无证最高级与假社会证明；禁对读者喊话（「你值得」类）。
  使用文档：禁类名/源码路径/脚本名泄漏（用户看不到这些）；禁绝对化承诺。

历史档案（archive/legacy/、archive/audits/）与状态标记 emoji（✅🕒）按契约豁免。
用法：python3 tool/voice_audit.py [--fatal]
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# 状态标记（允许出现在文档表格中）
STATUS_MARKS = '✅🕒⚠️'
EMOJI = re.compile('[\U0001F300-\U0001FAFF\u2600-\u27BF]')
# 绝对化承诺：针对产品/体验的承诺，不匹配「响应最快的服务器」等机制描述
SUPERLATIVE = re.compile(r'史上最|最(?:强|好|棒|牛)的(?:客户端|体验|产品|应用)|革命性|第一品牌|唯一选择|百万用户|绝对(?:安全|不)')
HARD_SELL = re.compile(r'你值得|你还在|立即抢购|不容错过')
# 用户向文档不该出现的内部符号（用户日志与 USAGE）
INTERNAL = re.compile(
    r'\bOgL[A-Z]\w*|\bGhApi\b|\b\w+\.dart\b|\b\w+\.py\b|'
    r'\btool/|\blib/|\btest/|github-actions|\b_?t\(|\bcommit [0-9a-f]{6,}\b'
)


def banner_end(text: str) -> str:
    """README 卷首区：h1 之后、第一个二级标题之前。"""
    lines = text.split('\n')
    for i, line in enumerate(lines):
        if i > 0 and line.startswith('## '):
            return '\n'.join(lines[:i])
    return text


def strip_exempt(text: str) -> str:
    # 用等长的空行替换代码块，保留换行结构，否则后续行号会塌陷、报错位置不准。
    text = re.sub(r'```.*?```',
                  lambda m: '\n' * m.group(0).count('\n'), text, flags=re.S)
    text = re.sub(r'`[^`]*`', lambda m: ' ' * len(m.group(0)), text)  # 行内代码等长抹除
    text = text.replace('![]', '   ').replace('![](', '   (')
    for m in STATUS_MARKS:
        text = text.replace(m, ' ' * len(m))
    return text


def scan(text: str, rules: list[tuple[str, re.Pattern]]) -> list[str]:
    text = strip_exempt(text)
    out = []
    in_counter = False
    for no, line in enumerate(text.split('\n'), 1):
        if line.startswith('反例：'):
            in_counter = True
            continue
        if line.startswith('正例：'):
            in_counter = False
            continue
        if in_counter:
            continue
        if EMOJI.search(line):
            out.append(f'{no}: 表情符号')
        if '！' in line or ('!' in line and not re.search(r'\[[^\]]*\]\([^)]*\)', line)):
            out.append(f'{no}: 感叹号')
        for name, pat in rules:
            m = pat.search(line)
            if m:
                out.append(f'{no}: {name}「{m.group(0)}」')
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--fatal', action='store_true')
    args = ap.parse_args()

    total = 0
    checked = 0

    def run(path: Path, rules: list[tuple[str, re.Pattern]], banner_only: bool = False):
        nonlocal total, checked
        text = path.read_text(encoding='utf-8')
        issues = scan(banner_end(text) if banner_only else text, rules)
        checked += 1
        if issues:
            print(f'\n{path.relative_to(ROOT)}')
            for i in issues[:8]:
                print('  ', i)
            if len(issues) > 8:
                print(f'   … 另 {len(issues)-8} 处')
            total += len(issues)

    for name in ('README.md', 'README-en.md'):
        run(ROOT / name, [('无证最高级', SUPERLATIVE), ('硬广喊话', HARD_SELL)], banner_only=True)
    run(ROOT / 'docs/guides/USAGE.md', [('内部术语', INTERNAL), ('绝对化承诺', SUPERLATIVE)])
    for p in sorted((ROOT / 'changed/_content').glob('v*.md')):
        run(p, [('内部术语', INTERNAL), ('绝对化承诺', SUPERLATIVE)])
    run(ROOT / 'docs/DOCUMENT_STYLE.md', [])
    for p in sorted((ROOT / 'docs/guides').glob('VOICE_*.md')):
        run(p, [])

    print(f'\n口风门禁：检查 {checked} 篇，问题 {total} 处')
    if checked < 4:
        print('  [fatal] 空扫：扫描到的文档数异常少（路径无效？）')
        return 1
    if total and args.fatal:
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
