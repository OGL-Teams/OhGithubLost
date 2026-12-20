/// 信任根一致性：Dart 端内嵌公钥与发布工具 `tool/verify_boot_define.py` 必须逐字符一致。
///
/// 任何一侧轮换密钥而另一侧未同步，都会导致「构建注入校验通过、应用内验签失败」
/// （或反之）。本测试把两侧绑定为同源。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/kernel/boot/release_trust_root.dart';

void main() {
  test('Dart 公钥常量与 verify_boot_define.py 的 PUBLIC_KEY_B64 一致', () {
    final String script = File('tool/verify_boot_define.py').readAsStringSync();
    final RegExpMatch? m =
        RegExp(r'''PUBLIC_KEY_B64\s*=\s*['"]([^'"]+)['"]''').firstMatch(script);
    expect(m, isNotNull, reason: '脚本中应定义 PUBLIC_KEY_B64');
    expect(kOgLReleasePublicKeyBase64.trim(), m!.group(1)!.trim());
  });
}
