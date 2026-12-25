/// L2 中枢级 · OAuth Web Flow 契约回归。
///
/// 离线断言范围：Client ID / Client Secret 守卫与 GhOAuthWebFlow 构造契约——
/// 端点常量与回调地址由 gh_oauth_webflow_io.dart 现场使用，真实 HTTP 往返
/// 由登录页执行，端点语义以 GitHub 官方文档（Authorizing OAuth apps）裁决。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/domain/gh/oauth/gh_oauth.dart';

void main() {
  group('OAuth Web Flow 契约', () {
    test('Client ID 为空 → ArgumentError（未注入构建参数时登录页隐藏入口）', () {
      expect(
        () => GhOAuthWebFlow(clientId: '', clientSecret: 'sec'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('Client Secret 为空 → ArgumentError（web flow 换 token 必需）', () {
      expect(
        () => GhOAuthWebFlow(clientId: 'Ov23liTEST', clientSecret: ''),
        throwsA(isA<ArgumentError>()),
      );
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
