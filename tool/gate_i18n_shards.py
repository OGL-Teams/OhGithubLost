#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · i18n 分片门禁（38 语种一次跑完）

此前 `i18n_shard_check.py` 只接受单个语种参数，CI 从未调用（审计 10B P1-3），
导致「值置空 / 占位符被删 / 与英文同形」没有主干门禁。本脚本在同一进程里
**只读一次 zh / en**，再逐语种比对（不 spawn 38 个进程）。

用法：
    python3 tool/gate_i18n_shards.py            # 打印汇总
    python3 tool/gate_i18n_shards.py --fatal    # 有问题即 exit 1（进 gate_runner / CI）
    python3 tool/gate_i18n_shards.py --lang de  # 只跑某几个（逗号分隔）
    python3 tool/gate_i18n_shards.py --json     # 机器可读
"""
from __future__ import annotations

import argparse
import collections
import json
import os
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent

# 与 i18n_shard_check.py 保持同一套判据（该脚本仍可单独跑单语种）。
PH = re.compile(r'%\d*\$?[@a-zA-Z]|\{\w+\}|\$\d+|\\n|\\t')
KEEP = {'github', 'release', 'actions', 'pr', 'token', 'pages', 'commit', 'ohgithublost',
        'gist', 'readme', 'doh', 'dns', 'issue', 'sha', 'apk', 'api', 'ui', 'url', 'oauth',
        'yaml', 'json', 'git', 'id', 'ok', 'http', 'https', 'md', 'css', 'html', 'debug', 'info', 'log',
        'feedissue', 'githubpages', 'notosanssc', 'notoserifsc', 'lxgwwenkai', 'pullrequests',
        'dnsserver', 'downloadzip'}
ENT = {'lzh', 'nyan', 'pirate', 'shakespeare', 'uwu', 'chuuni', 'paper'}


def load(p: Path):
    return json.loads(p.read_text(encoding='utf-8'))


def check_lang(lang: str, zh: dict, en: dict, i18n: Path) -> list[str]:
    d = i18n / lang
    out: list[str] = []
    for sh, src in zh.items():
        dp = d / f'{sh}.json'
        if not dp.exists():
            out.append(f'{sh}: 缺失')
            continue
        dst = load(dp)
        if list(dst) != list(src):
            out.append(f'{sh}: 键集合/顺序不一致')
            continue
        ens = en.get(sh) or {}
        for k, v in src.items():
            val = dst[k]
            if not isinstance(val, str) or not val.strip():
                out.append(f'{sh}/{k}: 值非字符串或空')
                continue
            if collections.Counter(PH.findall(val)) != collections.Counter(PH.findall(v)):
                out.append(f'{sh}/{k}: 占位符不一致')
                continue
            en_val = ens.get(k)
            if lang != 'en' and en_val is not None and val.strip() == en_val.strip():
                norm = en_val.strip().lower().replace(' ', '')
                pure_symbol = not re.search(r'[\w\u4e00-\u9fff\uac00-\ud7af]', en_val.strip())
                multi = len(en_val.strip().split()) >= 2
                if lang not in ENT and not pure_symbol and norm not in KEEP and multi:
                    out.append(f'{sh}/{k}: 与英文基线同形「{en_val[:24]}」')
    return out


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description='i18n 分片门禁（全语种）')
    ap.add_argument('--fatal', action='store_true', help='任一语种有问题即 exit 1')
    ap.add_argument('--lang', default='', help='只跑指定语种（逗号分隔）')
    ap.add_argument('--json', action='store_true', help='输出 JSON')
    a = ap.parse_args(argv)

    i18n = ROOT / 'assets' / 'i18n'
    zh_dir = i18n / 'zh'
    if not zh_dir.is_dir():
        print('i18n 分片门禁：缺少 assets/i18n/zh')
        return 1
    zh = {p.stem: load(p) for p in sorted(zh_dir.glob('*.json'))}
    en = {p.stem: load(p) for p in sorted((i18n / 'en').glob('*.json'))} if (i18n / 'en').is_dir() else {}
    langs = sorted(p.name for p in i18n.iterdir() if p.is_dir())
    if a.lang:
        want = {x.strip() for x in a.lang.split(',') if x.strip()}
        langs = [l for l in langs if l in want]

    bad: dict[str, list[str]] = {}
    for lang in langs:
        probs = check_lang(lang, zh, en, i18n)
        if probs:
            bad[lang] = probs

    if a.json:
        print(json.dumps({'langs': len(langs), 'shards': len(zh), 'bad': bad}, ensure_ascii=False, indent=2))
    else:
        total = sum(len(v) for v in bad.values())
        print(f'i18n 分片门禁：{len(langs)} 语种 × {len(zh)} 分片 / {total} 处问题')
        for lang, items in bad.items():
            print(f'  {lang}: {len(items)} 处')
            for it in items[:6]:
                print(f'    {it}')
            if len(items) > 6:
                print(f'    … 另 {len(items) - 6} 处')
    if a.fatal and bad:
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
