/// L2 中枢级 · OAuth Web Flow 契约回归。
///
/// 离线断言范围：Client ID / 凭据（中继 URL 或 Client Secret）守卫与构造契约——
/// 端点常量与回调地址由 gh_oauth_webflow_io.dart 现场使用，真实 HTTP 往返
/// 由登录页执行，端点语义以 GitHub 官方文档（Authorizing OAuth apps）裁决。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/domain/gh/gh_oauth.dart';

void main() {
  group('OAuth Web Flow 契约', () {
    test('Client ID 为空 → ArgumentError（未注入构建参数时登录页隐藏入口）', () {
      expect(
        () => GhOAuthWebFlow(clientId: '', clientSecret: 'sec'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('Secret 与中继 URL 都为空 → ArgumentError（换 token 必需其一）', () {
      expect(
        () => GhOAuthWebFlow(clientId: 'Ov23liTEST', clientSecret: ''),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('只有中继 URL（生产路径，无 secret）→ 构造成功', () {
      final GhOAuthWebFlow flow = GhOAuthWebFlow(
        clientId: 'Ov23liTEST',
        exchangeUrl:
            'https://example.netlify.app/.netlify/functions/oauth-exchange',
      );
      expect(flow.clientId, 'Ov23liTEST');
      expect(flow.clientSecret, '');
      expect(flow.exchangeUrl, contains('oauth-exchange'));
    });

    test('ID/Secret 非空 → 构造成功且字段保留', () {
      final GhOAuthWebFlow flow = GhOAuthWebFlow(
        clientId: 'Ov23liTEST',
        clientSecret: 'secretTEST',
      );
      expect(flow.clientId, 'Ov23liTEST');
      expect(flow.clientSecret, 'secretTEST');
    });
  });
}
