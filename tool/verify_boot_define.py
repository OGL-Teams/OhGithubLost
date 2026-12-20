#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""引导清单注入校验（构建腿用，防空注入回归）。

用法： python3 tool/verify_boot_define.py dart_define.json

校验 dart_define.json 的 OGL_BOOT_MANIFEST：非空、可解析、schema 受支持、
模块条目合法、签名能被内嵌公钥验证。

为什么不走 `flutter test`：那条路要起 flutter_test（Linux 腿实测 109s）；
`dart run` 也会触发 build hooks（实测 98s）。这里用标准库 + openssl 验签，
秒级完成。校验规则与 `lib/kernel/boot/boot_manifest.dart` 及
`test/kernel/boot_define_injection_test.dart` 保持一致（改那里要同步这里）。
"""
from __future__ import annotations

import base64
import json
import subprocess
import sys
import tempfile
from pathlib import Path

# 与 lib/kernel/boot/release_trust_root.dart 的 kOgLReleasePublicKeyBase64 一致。
PUBLIC_KEY_B64 = 'Qaojo9YuV4nQoNbyfDiwoYofhUg/sPrKhOkDyW5DQ8s='
# 与 lib/kernel/boot/boot_manifest.dart 的 kSupportedManifestSchema 一致。
SUPPORTED_MANIFEST_SCHEMA = 1
# Ed25519 SubjectPublicKeyInfo 的固定前缀（DER）+ 32 字节公钥。
_ED25519_SPKI_PREFIX = bytes.fromhex('302a300506032b6570032100')


def _fail(message: str) -> int:
    sys.stderr.write('FAIL: %s\n' % message)
    return 1


def _canonical(value) -> str:
    """复刻 Dart 的 canonicalJsonEncode：键排序、无空白、非 ASCII 原样。"""
    if value is None:
        return 'null'
    if value is True:
        return 'true'
    if value is False:
        return 'false'
    if isinstance(value, (int, float)):
        if isinstance(value, float) and (value != value or value in (float('inf'), float('-inf'))):
            raise ValueError('规范化 JSON 不支持 NaN / Infinity')
        return json.dumps(value)
    if isinstance(value, str):
        return json.dumps(value, ensure_ascii=False)
    if isinstance(value, list):
        return '[' + ','.join(_canonical(v) for v in value) + ']'
    if isinstance(value, dict):
        return '{' + ','.join(
            json.dumps(k, ensure_ascii=False) + ':' + _canonical(value[k])
            for k in sorted(value.keys())
        ) + '}'
    raise ValueError('规范化 JSON 不支持的类型：%r' % type(value))


def main() -> int:
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path('dart_define.json')
    try:
        data = json.loads(path.read_text(encoding='utf-8'))
    except Exception as error:  # noqa: BLE001
        return _fail('%s 读取/解析失败：%s' % (path, error))
    raw = data.get('OGL_BOOT_MANIFEST') if isinstance(data, dict) else None
    if not isinstance(raw, str) or not raw:
        return _fail('未注入 OGL_BOOT_MANIFEST')
    try:
        manifest = json.loads(raw)
    except Exception as error:  # noqa: BLE001
        return _fail('OGL_BOOT_MANIFEST 不是合法 JSON：%s' % error)
    if not isinstance(manifest, dict):
        return _fail('OGL_BOOT_MANIFEST 不是 JSON 对象')

    signature = manifest.get('signature')
    payload = {k: v for k, v in manifest.items() if k != 'signature'}
    if not isinstance(signature, str) or not signature:
        return _fail('注入的清单没有签名')
    schema = payload.get('schema')
    if not isinstance(schema, int) or schema < 1 or schema > SUPPORTED_MANIFEST_SCHEMA:
        return _fail('清单 schema 不受支持（%r）' % (schema,))
    # ★ 7 批 P3：纵深校验——版本/构建号/核心指纹必须存在且格式合法
    #   （防旧版本签名清单被复用到新版本注入）。
    import re as _re
    app_version = payload.get('appVersion')
    if not isinstance(app_version, str) or not _re.fullmatch(r'\d+\.\d+(\.\d+)?', app_version):
        return _fail('清单 appVersion 缺失或格式非法（%r）' % (app_version,))
    build_id = payload.get('buildId')
    if not isinstance(build_id, (int, str)) or str(build_id).strip() in ('', '0'):
        return _fail('清单 buildId 缺失或非法（%r）' % (build_id,))
    core_digest = payload.get('coreDigest')
    if not isinstance(core_digest, str) or not _re.fullmatch(r'[0-9a-f]{64}', core_digest):
        return _fail('清单 coreDigest 缺失或不是 64 位小写十六进制')
    modules = payload.get('modules')
    if not isinstance(modules, list):
        return _fail('清单缺少 modules 数组')
    for item in modules:
        if not isinstance(item, dict):
            return _fail('清单含畸形模块条目（非对象）')
        for field in ('id', 'layer', 'path', 'sha256', 'version'):
            value = item.get(field)
            if not isinstance(value, str) or not value:
                return _fail('模块条目不合法（缺 %s）' % field)

    try:
        payload_bytes = _canonical(payload).encode('utf-8')
        signature_bytes = base64.b64decode(signature)
    except Exception as error:  # noqa: BLE001
        return _fail('规范化/签名解码失败：%s' % error)

    public_key = base64.b64decode(PUBLIC_KEY_B64)
    spki = _ED25519_SPKI_PREFIX + public_key
    pem = ('-----BEGIN PUBLIC KEY-----\n'
           + base64.b64encode(spki).decode('ascii')
           + '\n-----END PUBLIC KEY-----\n')

    with tempfile.TemporaryDirectory() as tmp:
        key_path = Path(tmp) / 'pub.pem'
        msg_path = Path(tmp) / 'payload.bin'
        sig_path = Path(tmp) / 'sig.bin'
        key_path.write_text(pem, encoding='ascii')
        msg_path.write_bytes(payload_bytes)
        sig_path.write_bytes(signature_bytes)
        result = subprocess.run(
            ['openssl', 'pkeyutl', '-verify', '-pubin', '-inkey', str(key_path),
             '-rawin', '-in', str(msg_path), '-sigfile', str(sig_path)],
            capture_output=True,
        )
    if result.returncode != 0:
        return _fail('注入清单的签名无法被内嵌公钥验证（信任链断裂）')

    print('引导清单注入校验通过（%s）' % payload.get('appVersion', '?'))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
