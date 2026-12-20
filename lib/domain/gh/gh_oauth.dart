/// L2 · GitHub OAuth App **标准 Web Flow** 登录（Authorization Code + PKCE）。
///
/// ## 流程（GitHub 官方 "Authorizing OAuth apps" · Web application flow）
/// 1. 浏览器打开 `https://github.com/login/oauth/authorize`（带 client_id、
///    redirect_uri、scope、state、code_challenge、code_challenge_method）；
/// 2. 用户点 Authorize 后 GitHub 回跳 `http://127.0.0.1:<随机端口>/callback?code=…`；
/// 3. 应用 POST `https://github.com/login/oauth/access_token`，带
///    client_id + client_secret + code + redirect_uri + code_verifier 换 token。
///
/// ## 凭据：优先走服务端中继，不再把 client_secret 编进安装包
/// GitHub 的 OAuth App token 端点对 web flow **必须**校验 client_secret
/// （文档：Required；实测不带 secret 或仅带 PKCE 均返回
/// `incorrect_client_credentials`）。
/// 现在把「code → token」这一步交给 Netlify Function 中继（`OGL_OAUTH_EXCHANGE_URL`）：
/// 客户端只持有公开的 client_id，secret 只存在中继的环境变量里。
/// 仅在未配置中继 URL 的开发构建里，才允许回退到本地 client_secret。
///
/// ## 不再使用 Device Flow
/// Device Flow（抄码 + 轮询）已移除；本应用只走标准 OAuth App Web Flow。
library;

import 'dart:async';

import 'gh_oauth_stub.dart' if (dart.library.io) 'gh_oauth_io.dart' as impl;

/// OAuth App 的 Client ID（构建注入；空串 = 未启用 OAuth 登录）。
const String kOgLGitHubClientId = String.fromEnvironment(
  'OGL_GITHUB_CLIENT_ID',
  defaultValue: '',
);

/// OAuth App 的 Client Secret（**仅本地开发回退**；生产构建不再注入）。
const String kOgLGitHubClientSecret = String.fromEnvironment(
  'OGL_GITHUB_CLIENT_SECRET',
  defaultValue: '',
);

/// OAuth code→token 交换中继地址（如 Netlify Function）。非空时优先走中继，
/// 客户端不再需要 client_secret。
const String kOgLGitHubExchangeUrl = String.fromEnvironment(
  'OGL_OAUTH_EXCHANGE_URL',
  defaultValue: '',
);

/// GitHub OAuth **Web Flow**（浏览器授权 + 本地回环回调）。
///
/// 一次跳转完成：打开系统浏览器 → 用户点 Authorize → GitHub 回跳
/// `127.0.0.1:<随机端口>/callback` → 用 code + client_secret + PKCE 换 token。
class GhOAuthWebFlow {
  /// 创建流程。`clientId` 必需；`exchangeUrl` 与 `clientSecret` 至少有一个。
  GhOAuthWebFlow({
    required this.clientId,
    this.clientSecret = '',
    this.exchangeUrl = '',
  }) {
    if (clientId.isEmpty) {
      throw ArgumentError('缺少 OGL_GITHUB_CLIENT_ID（--dart-define 注入）');
    }
    if (clientSecret.isEmpty && exchangeUrl.isEmpty) {
      throw ArgumentError(
          '缺少 OAuth 凭据：需 OGL_OAUTH_EXCHANGE_URL 或 OGL_GITHUB_CLIENT_SECRET');
    }
  }

  /// OAuth App 的 Client ID。
  final String clientId;

  /// OAuth App 的 Client Secret（旧路径 / 本地开发）。
  final String clientSecret;

  /// code→token 交换中继地址（优先于 clientSecret）。
  final String exchangeUrl;

  /// 发起：打开浏览器等待授权，返回 `gho_…` 原始令牌。
  ///
  /// [openUrl] 由展示层注入（系统浏览器打开能力）。
  Future<String> authorize({
    required Future<void> Function(String url) openUrl,
  }) =>
      impl.startWebFlow(
        clientId: clientId,
        clientSecret: clientSecret,
        exchangeUrl: exchangeUrl,
        openUrl: openUrl,
      );
}
