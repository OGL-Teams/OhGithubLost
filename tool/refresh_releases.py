#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""安全刷新 changed/releases.json 的发布元数据（只写元数据与产物，不碰 release_notes 正文）。

与 release_notes/sync_releases.py 的区别：
  - 本脚本**只更新 changed/releases.json**（发布列表数据源），
    绝不修改 release_notes/v*.md 的正文——后者是体例重整过的正式发布说明。
  - token 从环境变量 GITHUB_TOKEN / GH_TOKEN 读取，禁止硬编码、不打印。
  - 保留本地已有的 body 字段（若有），只用线上元数据覆盖 tag/name/日期/预发布标记/产物。

用法：
    GITHUB_TOKEN=<token> python3 tool/refresh_releases.py [--dry-run]

CI 可安全调用：即便 token 缺失也只报错退出，不会写入任何文件。
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
API = 'https://api.github.com/repos/OGL-Teams/OhGithubLost/releases?per_page=100'
OUT = ROOT / 'changed' / 'releases.json'


def version_key(k: str):
    m = re.match(r'v?(\d+)\.(\d+)\.(\d+)', k)
    return tuple(int(x) for x in m.groups()) if m else (0, 0, 0)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--dry-run', action='store_true')
    args = ap.parse_args()

    token = os.environ.get('GITHUB_TOKEN') or os.environ.get('GH_TOKEN')
    if not token:
        print('[错误] 缺少 GITHUB_TOKEN / GH_TOKEN 环境变量；未写入任何文件。', file=sys.stderr)
        return 2

    req = urllib.request.Request(API, headers={
        'Authorization': 'Bearer ' + token,
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'ogl-release-metadata-refresh',
    })
    with urllib.request.urlopen(req, timeout=90) as resp:
        releases = json.load(resp)

    existing = json.loads(OUT.read_text(encoding='utf-8')) if OUT.exists() else {}
    added = updated = 0
    for rel in releases:
        tag = rel['tag_name']
        entry = {
            'tag': tag,
            'name': rel.get('name') or tag,
            'html_url': rel['html_url'],
            'published_at': rel['published_at'],
            'prerelease': bool(rel.get('prerelease')),
            'assets': [
                {'name': a['name'], 'size': a['size'], 'url': a['browser_download_url']}
                for a in rel.get('assets', [])
            ],
        }
        if tag in existing:
            if 'body' in existing[tag]:
                entry['body'] = existing[tag]['body']
            if (existing[tag].get('published_at') != entry['published_at']
                    or len(existing[tag].get('assets', [])) != len(entry['assets'])):
                updated += 1
        else:
            added += 1
        existing[tag] = entry

    ordered = dict(sorted(existing.items(), key=lambda x: version_key(x[0]), reverse=True))
    print(f'线上 {len(releases)} 个；新增 {added}，元数据更新 {updated}，最终 {len(ordered)} 条')
    if args.dry_run:
        print('[dry-run] 未写入')
        return 0
    OUT.write_text(json.dumps(ordered, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print('已写入', OUT.relative_to(ROOT))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
