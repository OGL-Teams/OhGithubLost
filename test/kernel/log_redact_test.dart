/// 日志脱敏回归：OAuth/API 错误体里的复合键凭证必须被抹掉。
///
/// 第6批B P1-1：`client_secret` / `id_token` / `private_key` 等键名此前
/// 因「精确枚举」白名单而原样落盘，构成凭据泄露。本测试守住这批样本，
/// 并确认非敏感键（`status_code` / `client_id`）不被误伤。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/kernel/log/og_l_log_redact.dart';

void main() {
  group('ogLRedactSecrets · 复合键凭证', () {
    const List<String> secrets = <String>[
      'SUPERSECRET123',
      'eyJhbGciOi.SECRET',
      'code_abcdef123',
      'ACCESS_LEAK123',
    ];

    for (final String secret in secrets) {
      test('JSON 复合键中的 $secret 被遮蔽', () {
        final String out = ogLRedactSecrets('{"client_secret":"$secret"}');
        expect(out.contains(secret), isFalse, reason: 'JSON 复合键凭证不得原样落盘');
      });
    }

    test('id_token / private_key / authorization_code 均被遮蔽', () {
      for (final String key in <String>[
        'id_token',
        'private_key',
        'authorization_code',
        'session_key',
      ]) {
        final String out = ogLRedactSecrets('{"$key":"LEAK_ME_123456"}');
        expect(out.contains('LEAK_ME_123456'), isFalse, reason: '$key 未脱敏');
      }
    });

    test('kv 形态的复合键也被遮蔽', () {
      final String out = ogLRedactSecrets('client_secret=SUPERSECRET123');
      expect(out.contains('SUPERSECRET123'), isFalse);
    });

    test('非敏感键不被误伤', () {
      expect(
        ogLRedactSecrets('{"status_code":200,"message":"ok"}'),
        '{"status_code":200,"message":"ok"}',
      );
      expect(
        ogLRedactSecrets('client_id=public_client_123'),
        'client_id=public_client_123',
      );
    });
  });
}
