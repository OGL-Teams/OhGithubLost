#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""将线上 Release 正文同步为本地 release_notes/v<tag>.md（1:1 对齐）。

⚠️ 已默认停用 / DISABLED BY DEFAULT（2026-12-16）
---------------------------------------------------------------
本脚本会把线上 Release 正文**原样覆盖**本地 release_notes/v*.md。
release_notes/ 现已按 docs/DOCUMENT_STYLE.md 的最新体例重整
（固定小节 + 中英逐条对照 + 文档戳）。原样回写会**摧毁**这些整理成果，
因此默认 fail-closed：不带 `--i-know-this-overwrites-local` 时直接退出，
不联网、不写任何文件。CI / 定时任务即便误触发也无害。

此外，本脚本历史上存在 P1-4：tag 已含 `v` 前缀，再拼 `v%s.md` 会生成
`vv<tag>.md` 双前缀文件（见 archive/audits/FUNC_AUDIT/5-C-workflows.md）。
如确需从线上重建正文，须同时修复该文件名 bug 并人工复核后再显式启用。

用法：
    python3 release_notes/sync_releases.py [--token-file 路径] [--dry-run]
    # 显式确认覆盖本地文件：
    python3 release_notes/sync_releases.py --i-know-this-overwrites-local

行为（仅在显式启用后）：
  - 拉取线上全部 Release；
  - 每个 tag 写 release_notes/v<tag>.md（正文原样保存，含中英对照）；
  - 已存在且内容相同的跳过；
  - 不覆盖本地手工维护的 README.md。
"""
from __future__ import annotations

import argparse
import json
import os
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
API = 'https://api.github.com/repos/OGL-Teams/OhGithubLost/releases?per_page=50'


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--token-file', default=os.path.join(HERE, '..', '..', '_setup', '.gh_token'))
    ap.add_argument('--dry-run', action='store_true')
    ap.add_argument('--i-know-this-overwrites-local', action='store_true',
                    help='显式确认：允许用线上正文原样覆盖本地 release_notes/（危险）')
    args = ap.parse_args()

    # fail-closed：默认拒绝，防止 CI / 定时任务 / 误触摧毁按最新体例重整过的发布说明。
    if not args.i_know_this_overwrites_local:
        print('[停用] sync_releases.py 默认停用：该脚本会用线上正文原样覆盖本地发布说明，')
        print('       会毁掉按 docs/DOCUMENT_STYLE.md 体例重整过的文件，且 CI 中无合法调用场景。')
        print('       若确需同步，请显式传 --i-know-this-overwrites-local，并接受本地文件被覆盖。')
        return 2

    try:
        token = open(args.token_file, encoding='utf-8').read().strip()
    except OSError as exc:
        print('无法读取 token：', exc)
        return 2

    req = urllib.request.Request(API, headers={
        'Authorization': 'Bearer ' + token,
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'ogl-release-notes-sync',
    })
    with urllib.request.urlopen(req, timeout=60) as resp:
        releases = json.loads(resp.read().decode('utf-8'))

    written = skipped = unchanged = 0
    for rel in releases:
        tag = rel['tag_name']
        body = rel.get('body') or ''
        if tag == 'README':  # 防误写
            continue
        # tag 已含 `v` 前缀（如 v15.0.0）；文件名直接用 tag，避免 vv 双前缀（P1-4）。
        name = tag if tag.startswith('v') else 'v' + tag
        path = os.path.join(HERE, '%s.md' % name)
        if os.path.isfile(path):
            existing = open(path, encoding='utf-8').read()
            if existing == body:
                unchanged += 1
                continue
        if args.dry_run:
            print('[dry-run] 将写入', path)
            written += 1
            continue
        with open(path, 'w', encoding='utf-8') as handle:
            handle.write(body)
        print('[ok]', path, '(%dB)' % len(body))
        written += 1

    print('合计：线上 %d 个；新写 %d，跳过已存在 %d，内容未变 %d' % (
        len(releases), written, skipped, unchanged))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())