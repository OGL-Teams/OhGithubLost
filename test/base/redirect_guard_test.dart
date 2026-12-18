/// 网络重定向守卫（第7批A P2-2）：分片下载与传输层共用的目标安全判定。
///
/// 这些是纯函数——不需要起 HTTP server 就能钉死「https→http 降级、
/// 私网/云元数据、localhost、敏感头」必须拒绝的契约。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/base/net/net_sensitive.dart';
import 'package:ohgithublost/base/net/net_transport.dart';

void main() {
  group('ogLIsSafeRedirectTarget', () {
    test('只允许 https', () {
      expect(
          ogLIsSafeRedirectTarget(Uri.parse('https://github.com/a')), isTrue);
      expect(ogLIsSafeRedirectTarget(Uri.parse('http://github.com/a')), isFalse,
          reason: 'https→http 明文降级必须拒绝');
      expect(ogLIsSafeRedirectTarget(Uri.parse('ftp://github.com/a')), isFalse);
    });

    test('拒绝 localhost 与私网 / 云元数据字面量', () {
      for (final String url in <String>[
        'https://localhost/a',
        'https://api.localhost/a',
        'https://127.0.0.1/a',
        'https://10.0.0.1/a',
        'https://192.168.1.1/a',
        'https://169.254.169.254/latest/meta-data',
      ]) {
        expect(ogLIsSafeRedirectTarget(Uri.parse(url)), isFalse, reason: url);
      }
    });
  });

  group('ogLCarriesSensitiveHeader', () {
    test('识别全部敏感头（大小写不敏感）', () {
      for (final String key in <String>[
        'authorization',
        'Cookie',
        'X-Api-Key',
        'proxy-authorization',
      ]) {
        expect(
            ogLCarriesSensitiveHeader(<String, String>{key: 'secret'}), isTrue,
            reason: key);
      }
    });

    test('普通头不误判', () {
      expect(
        ogLCarriesSensitiveHeader(<String, String>{
          'accept': 'application/json',
          'user-agent': 'ogl',
        }),
        isFalse,
      );
    });
  });

  group('ogLIsSameOriginUrl', () {
    test('大小写与末尾点等价，端口/协议不同则不同源', () {
      expect(
        ogLIsSameOriginUrl('https://GitHub.com./a', 'https://github.com/b'),
        isTrue,
      );
      expect(
        ogLIsSameOriginUrl('https://github.com/a', 'https://github.com:8443/a'),
        isFalse,
      );
    });
  });
}
