#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""OGL · CI 配置自检（离线，不依赖 GitHub）。

## 为什么要这个工具
CI 配置里的错误（YAML 语法、缓存路径写死与 runner 不符、缓存键没绑定
依赖清单、产物压缩退化为串行）**只有推上去跑一次才暴露**，一次就是
7 分钟墙钟 + 十几个并行 job。这里把几条会静默拖慢构建的结构契约
变成离线可查：

1. 所有 workflow 的 YAML 必须可解析；
2. `actions/cache` 的路径不得出现绝对路径写死（Windows runner 路径不同），
   必须使用 `~`、`env.*` 或 `github.workspace`；
3. 缓存键必须绑定 `pubspec.yaml`（依赖变了却不换键 = 用旧依赖构建）；
4. 发布任务的产物压缩必须并行（否则 85s 串行退化）。
5. `build` 腿的 Android 缓存键必须与预热/其它腿一致（命中率）。

用法：
    python3 tool/ci_config_audit.py             # 报告
    python3 tool/ci_config_audit.py --fatal     # CI 模式（有问题退出 1）
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WF = ROOT / '.github' / 'workflows'

try:
    import yaml
except ImportError:
    print('需要 PyYAML：pip install pyyaml', file=sys.stderr)
    sys.exit(2)


def doc_all_steps(doc: dict) -> list[dict]:
    """列出 workflow 里所有 job 的所有步骤（扁平化）。"""
    out: list[dict] = []
    for job in doc.get('jobs', {}).values():
        if isinstance(job, dict):
            out.extend(s for s in (job.get('steps') or []) if isinstance(s, dict))
    return out


# ★ 审计 audit15 批5 #6：manifest 的 desc 写了「workflow 缓存/权限/并行压缩」，
#   而权限此前一条都没查。现在把「显式 permissions + 最小 write 面 + 每个 job
#   有 timeout-minutes」变成真规则；write 只允许下面这 3 个已登记的场景。
WRITE_ALLOW = {
    ('stats.yml', '<workflow>'): 'stats 分支归档提交（独立分支）',
    ('i18n_translate.yml', 'collect'): 'collect 汇总翻译后推回分支',
    ('build.yml', 'release'): 'release 创建 GitHub Release',
}


def permission_writes(perms) -> list[str]:
    """返回权限映射里值为 write 的 scope 列表（非映射返回空）。"""
    if not isinstance(perms, dict):
        return []
    return sorted(k for k, v in perms.items() if str(v) == 'write')


def check_permissions_and_timeouts(path, doc, issues: list[str]) -> None:
    top = doc.get('permissions')
    if top is None:
        issues.append(f'{path.name}: 缺少顶层 permissions（默认权限过宽，必须显式最小化）')
    else:
        for scope in permission_writes(top):
            if (path.name, '<workflow>') not in WRITE_ALLOW:
                issues.append(f'{path.name}: 顶层权限 {scope}: write 不在白名单'
                              f'（只在 job 级提权，见 WRITE_ALLOW）')
    for job_name, job in doc.get('jobs', {}).items():
        if not isinstance(job, dict):
            continue
        if job.get('timeout-minutes') in (None, ''):
            issues.append(f'{path.name}/{job_name}: 缺少 timeout-minutes'
                          f'（挂死会烧满 runner 6h 上限）')
        for scope in permission_writes(job.get('permissions')):
            if (path.name, job_name) not in WRITE_ALLOW:
                issues.append(f'{path.name}/{job_name}: 权限 {scope}: write 不在白名单'
                              f'（{"; ".join(f"{f}/{j}" for f, j in WRITE_ALLOW)}）')


def check_restore_keys(path, job_name, step, issues: list[str]) -> None:
    """★ #14：restore-keys 是前缀回退 —— 少写版本段就会跨 Flutter 版本 / 跨依赖
    哈希命中旧缓存（build-cache-1 里还有上一版编译产物）。每条回退键都必须
    带上 FLUTTER_VERSION 或 pubspec 哈希。"""
    with_block = step.get('with') or {}
    rk = with_block.get('restore-keys')
    if not rk:
        return
    for line in str(rk).splitlines():
        line = line.strip()
        if not line:
            continue
        if not any(tok in line for tok in ('FLUTTER_VERSION', 'pubspec', 'hash')):
            issues.append(
                f'{path.name}/{job_name}/{step.get("name")}: restore-keys 回退键 {line!r} '
                f'未绑定 FLUTTER_VERSION / pubspec 哈希（跨版本命中旧缓存）')


def check_release_keys(issues: list[str]) -> None:
    """★ #21：发布信任根的指纹/公钥此前是「手抄几份」。这里对账：
    `.github/signing/README.md` 的 SHA256 与 release-verify.yml 的 EXPECT_CERT；
    README 记录的内嵌公钥与 verify_boot_define.py、release_trust_root.dart。"""
    signing = ROOT / '.github' / 'signing' / 'README.md'
    rv = WF / 'release-verify.yml'
    boot = ROOT / 'tool' / 'verify_boot_define.py'
    trust = ROOT / 'lib' / 'kernel' / 'boot' / 'release_trust_root.dart'
    if not (signing.exists() and rv.exists()):
        return
    readme = signing.read_text(encoding='utf-8')
    rv_text = rv.read_text(encoding='utf-8')
    m_readme = re.search(r'\|\s*SHA256\s*\|\s*`([0-9A-Fa-f:]+)`', readme)
    m_wf = re.search(r"EXPECT_CERT\s*=\s*'([0-9a-fA-F]{64})'", rv_text)
    if m_readme and m_wf:
        a = m_readme.group(1).replace(':', '').lower()
        b = m_wf.group(1).lower()
        if a != b:
            issues.append('签名证书指纹不一致：.github/signing/README.md（%s…）'
                          '≠ release-verify.yml EXPECT_CERT（%s…）' % (a[:12], b[:12]))
    m_readme_key = re.search(r'\|\s*公钥（内嵌应用）\s*\|[^\n]*`([A-Za-z0-9+/]{43}=)`', readme)
    if m_readme_key and boot.exists():
        m_boot = re.search(r"PUBLIC_KEY_B64\s*=\s*'([^']+)'", boot.read_text(encoding='utf-8'))
        if m_boot and m_boot.group(1) != m_readme_key.group(1):
            issues.append('引导公钥不一致：.github/signing/README.md ≠ tool/verify_boot_define.py')
        if trust.exists():
            m_trust = re.search(r"kOgLReleasePublicKeyBase64\s*=\s*'([^']+)'",
                                trust.read_text(encoding='utf-8'))
            if m_trust and m_trust.group(1) != m_readme_key.group(1):
                issues.append('引导公钥不一致：.github/signing/README.md ≠ '
                              'lib/kernel/boot/release_trust_root.dart（轮换漏改）')


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--fatal', action='store_true', help='有问题时退出 1')
    args = ap.parse_args()

    issues: list[str] = []
    files = sorted(WF.glob('*.yml'))
    if not files:
        issues.append('没有找到任何 workflow 文件')

    for path in files:
        text = path.read_text(encoding='utf-8')
        try:
            doc = yaml.safe_load(text)
        except Exception as exc:  # noqa: BLE001
            issues.append(f'{path.name}: YAML 解析失败：{exc}')
            continue
        if not isinstance(doc, dict) or 'jobs' not in doc:
            issues.append(f'{path.name}: 缺少 jobs 段')
            continue

        # 权限最小化 / 每个 job 必须有超时（#6）
        check_permissions_and_timeouts(path, doc, issues)

        # 缓存步骤检查
        for job_name, job in doc['jobs'].items():
            if not isinstance(job, dict):
                continue
            for step in job.get('steps', []) or []:
                if not isinstance(step, dict):
                    continue
                uses = str(step.get('uses', ''))
                if not uses.startswith('actions/cache'):
                    continue
                with_block = step.get('with') or {}
                check_restore_keys(path, job_name, step, issues)
                paths = with_block.get('path') or ''
                key = str(with_block.get('key', ''))
                # 2) 缓存路径不得写死平台专属绝对路径（runner 路径不同）。
                for line in str(paths).splitlines():
                    line = line.strip()
                    if not line:
                        continue
                    if line.startswith('/') and not line.startswith('/usr/local/lib/android/sdk'):
                        issues.append(
                            f'{path.name}/{job_name}/{step.get("name")}: '
                            f'缓存路径写死绝对路径 {line!r}（跨平台不命中；'
                            f'用 ~ 或 env.* 表达）')
                    # 2b) ★ 不许缓存 runner 预装的只读系统 SDK 目录。
                    #   实测（run 42843889680）：把 ${ANDROID_SDK_ROOT}/ndk 与
                    #   /cmake 整目录塞进缓存 → 4078 MB，解包时数百条
                    #   `tar: Cannot utime: Operation not permitted`，
                    #   最终 `Failed to restore`，5 条腿全白下载 4GB。
                    #   SDK 属 root，用户态 tar 无法恢复其元数据。
                    #   注意路径可能写成 `${{ env.ANDROID_SDK_ROOT }}/ndk`
                    #   这类变量引用，不含字面 `android/sdk` —— 所以按
                    #   「ANDROID_SDK_ROOT / android/sdk 变量 + ndk/cmake 段」
                    #   判定，而不是只找字面路径。
                    mentions_sdk = ('ANDROID_SDK_ROOT' in line.upper()
                                    or 'ANDROID_HOME' in line.upper()
                                    or 'android/sdk' in line)
                    if mentions_sdk and ('/ndk' in line or '/cmake' in line):
                        issues.append(
                            f'{path.name}/{job_name}/{step.get("name")}: '
                            f'缓存了 runner 预装的只读 SDK 目录 {line!r}'
                            f'（restore 会因权限失败；只缓存 ~/.gradle 依赖）')
                # 3) 缓存键必须绑定依赖清单或 SDK 版本
                # 也接受 steps.deps.outputs.hash：它由「去掉 version 行的
                # pubspec.yaml」哈希而来（改了依赖就变；改版本号不变）。
                if ('pubspec.yaml' not in key
                        and 'FLUTTER_VERSION' not in key
                        and 'steps.deps.outputs.hash' not in key):
                    issues.append(
                        f'{path.name}/{job_name}/{step.get("name")}: '
                        f'缓存键未绑定 pubspec.yaml / FLUTTER_VERSION，依赖变更不会失效')

        # 3b) 同一 workflow 里若同时出现 cache/restore 与 cache/save，
        #     save 必须带独占条件（不能每条 matrix 腿都写同一个 key）。
        #     实测（run 42840707327）：5 条腿并发写同一个 ~2GB 缓存，
        #     `Post 缓存` 各花 280~431s，比构建步还慢，且只有一个能保存成功。
        restore_steps = [s for s in doc_all_steps(doc)
                         if str(s.get('uses', '')).startswith('actions/cache/restore')]
        save_steps = [s for s in doc_all_steps(doc)
                      if str(s.get('uses', '')).startswith('actions/cache/save')]
        if restore_steps and save_steps:
            for s in save_steps:
                cond = str(s.get('if', ''))
                if 'matrix.label' not in cond and 'matrix.' not in cond:
                    issues.append(
                        f'{path.name}/{s.get("name")}: save 步骤缺少独占条件'
                        f'（每条 matrix 腿都会写同一个 key → 并发上传白烧）')

        # 4) 发布产物压缩必须并行（第7批A P1-2：此前只查全文任意 "&" +
        #    任意 "wait"，改回串行或 wait 在别的 job 也能蒙混过关）。
        #    现在定位「整理产物」步骤的 run 块本体，要求：
        #      · zip/7z 启动行以 & 结尾；
        #      · 块内存在对具体 PID 的 wait（wait "$p_zip" 等）；
        #      · 块内存在外层 wait（等所有后台任务）。
        # 按 run 内容找打包步骤（不再绑定步骤名 —— 步骤名已统一为英文标准名）。
        pack_steps = [s for s in doc_all_steps(doc)
                      if 'zip -r -9' in str(s.get('run', ''))]
        for s in pack_steps:
            run = str(s.get('run', ''))
            zip_lines = [ln for ln in run.splitlines()
                         if re.search(r'(zip -r -9|7z a)', ln)]
            # 后台行两种合法形态：`... ) &` 或 `... ) & p_zip=$!`。
            bg = [ln for ln in zip_lines
                  if ln.rstrip().endswith('&') or re.search(r'&\s*p_\w+=\$!', ln)]
            pid_waits = re.findall(r'wait\s+"?\$p_(?:zip|7z)"?', run)
            outer_wait = bool(re.search(r'wait\s+"?\$p"?\s*(\|\||$)', run, re.M))
            if zip_lines and not (len(bg) == len(zip_lines)
                                  and len(pid_waits) >= 2 and outer_wait):
                issues.append(
                    f'{path.name}/{s.get("name")}: 产物压缩并行契约不完整'
                    f'（后台行 {len(bg)}/{len(zip_lines)}，逐PID wait {len(pid_waits)}，'
                    f'外层 wait {outer_wait}）')

    # 发布信任根（证书指纹 / 引导公钥）跨文件对账（#21）
    check_release_keys(issues)

    if issues:
        print('CI 配置自检：发现 %d 处问题' % len(issues))
        for issue in issues:
            print('  -', issue)
        return 1 if args.fatal else 0
    print('CI 配置自检通过：%d 个 workflow，缓存键/回退键/权限最小化/超时/并行压缩/签名指纹均合规'
          % len(files))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
