/// L2 中枢级 · GitHub OAuth 的 Web 桩（暂不支持，明确报错）。
library;

import 'gh_oauth_cancel.dart';

/// Web Flow 起步（Web 版无本地回环监听能力，不支持）。
Future<String> startWebFlow({
  required String clientId,
  required String clientSecret,
  required Future<void> Function(String url) openUrl,
  String scope = 'repo read:user gist notifications',
  GhOAuthCancelToken? cancelToken,
  Duration timeout = const Duration(minutes: 3),
}) async {
  throw UnsupportedError('OAuth 网页授权暂不支持网页版，请使用令牌登录');
}
