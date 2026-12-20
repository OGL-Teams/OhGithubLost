/// L2 · GitHub OAuth App **标准 Web Flow** 登录（Authorization Code + PKCE）。
///
/// ## 流程（GitHub 官方 "Authorizing OAuth apps" · Web application flow）
/// 1. 浏览器打开 `https://github.com/login/oauth/authorize`（带 client_id、
///    redirect_uri、scope、state、code_challenge、code_challenge_method）；
/// 2. 用户点 Authorize 后 GitHub 回跳 `http://127.0.0.1:<随机端口>/callback?code=…`；
/// 3. 应用 POST `https://github.com/login/oauth/access_token`，带
///    client_id + client_secret + code + redirect_uri + code_verifier 换 token。
///
/// ## 为什么需要 client_secret
/// GitHub 的 OAuth App token 端点对 web flow **必须**校验 client_secret
/// （实测：不带 secret 或仅带 PKCE 均返回 `incorrect_client_credentials`）。
/// 本应用无服务端，client_secret 作为构建注入项（`--dart-define`）随包分发。
///
/// ## 不再使用 Device Flow
/// Device Flow（抄码 + 轮询）已移除；本应用只走标准 OAuth App Web Flow。
library;

import 'dart:async';

import 'gh_oauth_cancel.dart';
import 'gh_oauth_stub.dart' if (dart.library.io) 'gh_oauth_io.dart' as impl;

export 'gh_oauth_cancel.dart';

/// 默认申请权限：仓库读写 + 账号资料 + Gist + 通知。
const String kOgLGitHubOAuthScope = 'repo read:user gist notifications';

/// OAuth App 的 Client ID（构建注入；空串 = 未启用 OAuth 登录）。
const String kOgLGitHubClientId = String.fromEnvironment(
  'OGL_GITHUB_CLIENT_ID',
  defaultValue: '',
);

/// OAuth App 的 Client Secret（构建注入；空串 = 未启用 OAuth 登录）。
const String kOgLGitHubClientSecret = String.fromEnvironment(
  'OGL_GITHUB_CLIENT_SECRET',
  defaultValue: '',
);

/// GitHub OAuth **Web Flow**（浏览器授权 + 本地回环回调）。
///
/// 一次跳转完成：打开系统浏览器 → 用户点 Authorize → GitHub 回跳
/// `127.0.0.1:<随机端口>/callback` → 用 code + client_secret + PKCE 换 token。
class GhOAuthWebFlow {
  /// 创建流程。`clientId` / `clientSecret` 为空抛 [ArgumentError]。
  ///
  /// [scope] 默认包含 `gist` 与 `notifications`（Gist / 通知中心接口需要）。
  GhOAuthWebFlow({
    required this.clientId,
    required this.clientSecret,
    this.scope = kOgLGitHubOAuthScope,
  }) {
    if (clientId.isEmpty) {
      throw ArgumentError('缺少 OGL_GITHUB_CLIENT_ID（--dart-define 注入）');
    }
    if (clientSecret.isEmpty) {
      throw ArgumentError('缺少 OGL_GITHUB_CLIENT_SECRET（--dart-define 注入）');
    }
  }

  /// OAuth App 的 Client ID。
  final String clientId;

  /// OAuth App 的 Client Secret。
  final String clientSecret;

  /// 申请的权限范围（空格分隔）。
  final String scope;

  /// 授权取消令牌：`cancel()` 可立即结束等待（浏览器标签被关/用户放弃）。
  final GhOAuthCancelToken cancelToken = GhOAuthCancelToken();

  /// 取消正在进行的授权等待。
  void cancel() => cancelToken.cancel();

  /// 发起：打开浏览器等待授权，返回 `gho_…` 原始令牌。
  ///
  /// [openUrl] 由展示层注入（系统浏览器打开能力）。
  Future<String> authorize({
    required Future<void> Function(String url) openUrl,
  }) =>
      impl.startWebFlow(
        clientId: clientId,
        clientSecret: clientSecret,
        scope: scope,
        cancelToken: cancelToken,
        openUrl: openUrl,
      );
}
