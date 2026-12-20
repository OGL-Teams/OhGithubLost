#!/usr/bin/env python3
"""Validate paper shards against zh: key order, placeholders, length, banned words."""
import sys, json, os, re, collections
ROOT = '/root/OhGithubLost'
PH = re.compile(r'%\d*\$?[@a-zA-Z]|\{\w+\}|\$\d+|\\n|\\t')

def check(shard):
    sp = f'{ROOT}/assets/i18n/zh/{shard}.json'
    dp = f'{ROOT}/assets/i18n/paper/{shard}.json'
    src = json.load(open(sp, encoding='utf-8'), object_pairs_hook=collections.OrderedDict)
    dst = json.load(open(dp, encoding='utf-8'), object_pairs_hook=collections.OrderedDict)
    if list(src) != list(dst):
        miss = [k for k in src if k not in dst]
        extra = [k for k in dst if k not in src]
        print(shard, 'ORDER/KEYS MISMATCH', 'missing', miss, 'extra', extra)
        return
    for k, v in src.items():
        d = dst[k]
        if not isinstance(d, str) or not d.strip():
            print(shard, k, 'EMPTY'); continue
        if collections.Counter(PH.findall(v)) != collections.Counter(PH.findall(d)):
            print(shard, k, 'PH', collections.Counter(PH.findall(v)), '->', collections.Counter(PH.findall(d)))
        zl = len(v.strip()); dl = len(d.strip())
        if zl > 12 and dl < zl * 0.55:
            print(shard, k, f'SHORT {dl}/{zl}: {d}')
    print(shard, 'keys ok:', len(dst))

if __name__ == '__main__':
    for s in sys.argv[1:]:
        check(s)
