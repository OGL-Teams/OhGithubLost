/// L2 · GitHub OAuth App **标准 Web Flow**（Authorization Code + PKCE）。
///
/// ## 流程（GitHub 官方「Authorizing OAuth apps」· Web application flow）
/// 1. 浏览器打开 `https://github.com/login/oauth/authorize`（带 client_id、
///    redirect_uri、scope、state、code_challenge、code_challenge_method）；
/// 2. 用户点 Authorize 后 GitHub 回跳 `http://127.0.0.1:<随机端口>/callback?code=…`；
/// 3. 应用 POST `https://github.com/login/oauth/access_token`，带
///    client_id + client_secret + code + redirect_uri + code_verifier 换 access token。
///
/// ## 为什么需要 client_secret
/// GitHub 的 OAuth App token 端点对 web flow **必须**校验 client_secret
/// （实测：不带 secret 或仅带 PKCE 均返回 `incorrect_client_credentials`）。
/// 本应用无服务端，client_secret 作为构建注入项（`--dart-define`）随包分发。
///
/// ## 为什么需要 Loopback 回调
/// GitHub 允许 `http://127.0.0.1:<任意端口>/<path>` 作为 redirect_uri：端口无需
/// 与注册的回调 URL 一致，只要 path 匹配（RFC 8252）。OAuth App 设置里的
/// Authorization callback URL 需登记 `http://127.0.0.1/callback`。
///
/// ## 平台适用
/// 桌面（Windows/macOS/Linux）系统浏览器直接可用；Android 走系统浏览器
/// （Custom Tab）同样能回跳 `127.0.0.1`（Chrome 会代理到应用本机回环）。
/// Web（dart.library.io 不可用）走 stub，明确提示不支持。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart' show sha256;

import '../../kernel/log/og_l_log_file.dart';
import 'gh_client.dart';

const String _authorizeUrl = 'https://github.com/login/oauth/authorize';
const String _tokenUrl = 'https://github.com/login/oauth/access_token';

/// 申请一次性授权（打开浏览器等待用户点 Authorize）。
///
/// [openUrl] 由展示层注入（系统浏览器 / Custom Tab 打开能力），Domain 层
/// 不直接依赖 url_launcher。返回 `gho_…` 原始令牌。
Future<String> startWebFlow({
  required String clientId,
  required String clientSecret,
  required Future<void> Function(String url) openUrl,
  String scope = 'repo read:user',
  Duration timeout = const Duration(minutes: 10),
}) async {
  // 随机回环端口 + state（CSRF 防护：回调必须携带同一 state）。
  final HttpServer server = await HttpServer.bind(
    InternetAddress.loopbackIPv4,
    0,
  );
  final int port = server.port;
  final String redirectUri = 'http://127.0.0.1:$port/callback';
  // ★ 第6批A P2-1：state 必须密码学不可预测（RFC 8252）。
  final String state = 'ogl-${_randomToken(32)}';
  // ★ PKCE（RFC 7636）：GitHub 官方 docs 标为 strongly recommended。
  final String codeVerifier = _randomToken(32);
  final List<int> digest = sha256.convert(utf8.encode(codeVerifier)).bytes;
  final String codeChallenge = base64Url.encode(digest).replaceAll('=', '');

  final Uri authorize =
      Uri.parse(_authorizeUrl).replace(queryParameters: <String, String>{
    'client_id': clientId,
    'redirect_uri': redirectUri,
    'scope': scope,
    'state': state,
    'code_challenge': codeChallenge,
    'code_challenge_method': 'S256',
  });
  OgLLogFile.line('登录', 'OAuth Web Flow：监听 $redirectUri');

  final Completer<String> codeCompleter = Completer<String>();
  StreamSubscription<HttpRequest>? sub;
  try {
    sub = server.listen((HttpRequest request) async {
      final Uri uri = request.uri;
      // 回调页给浏览器一个友好结果（无论成败都关监听）。
      final HttpResponse response = request.response;
      response.headers.contentType = ContentType.html;
      if (uri.path == '/callback') {
        final String? err = uri.queryParameters['error'];
        final String? code = uri.queryParameters['code'];
        final String? gotState = uri.queryParameters['state'];
        if (err != null) {
          response.statusCode = 200;
          response.write(_page('授权已取消', 'err'));
          await response.close();
          if (!codeCompleter.isCompleted) {
            codeCompleter.completeError(
              GhAuthException('用户取消了授权（$err）', statusCode: 401),
            );
          }
          return;
        }
        if (gotState != state) {
          response.statusCode = 400;
          response.write(_page('state 校验失败，请重试', 'err'));
          await response.close();
          if (!codeCompleter.isCompleted) {
            codeCompleter.completeError(
              const GhAuthException('回调 state 不匹配（可能的 CSRF）', statusCode: 400),
            );
          }
          return;
        }
        if (code == null || code.isEmpty) {
          response.statusCode = 400;
          response.write(_page('回调缺少 code 参数', 'err'));
          await response.close();
          // ★ 第6批A P2-2：必须结束 completer，否则用户白等 10 分钟超时。
          if (!codeCompleter.isCompleted) {
            codeCompleter.completeError(
              const GhAuthException('回调缺少 code 参数', statusCode: 400),
            );
          }
          return;
        }
        response.statusCode = 200;
        response.write(_page('授权成功，请回到应用', 'ok'));
        await response.close();
        if (!codeCompleter.isCompleted) {
          codeCompleter.complete(code);
        }
        return;
      }
      // 非 /callback 路径（浏览器 favicon 请求等）：静默 404。
      response.statusCode = 404;
      await response.close();
    });

    await openUrl(authorize.toString());

    final String code = await codeCompleter.future.timeout(timeout);
    return await _exchangeToken(
      clientId: clientId,
      clientSecret: clientSecret,
      code: code,
      redirectUri: redirectUri,
      codeVerifier: codeVerifier,
    );
  } finally {
    await sub?.cancel();
    await server.close(force: true);
  }
}

/// 用 code 换 access token（OAuth App 标准 Web Flow）。
///
/// GitHub 要求 client_secret；带 PKCE 时还须回传 code_verifier 与同一
/// redirect_uri（docs：「Required if code_challenge was sent」）。
Future<String> _exchangeToken({
  required String clientId,
  required String clientSecret,
  required String code,
  required String redirectUri,
  required String codeVerifier,
}) async {
  final HttpClient client = HttpClient();
  try {
    final HttpClientRequest request =
        await client.postUrl(Uri.parse(_tokenUrl)).timeout(
              const Duration(seconds: 15),
            );
    request.headers.set('Accept', 'application/json');
    request.headers.set('Content-Type', 'application/x-www-form-urlencoded');
    request.headers.set('User-Agent', 'OhGithubLost');
    request.write(
      'client_id=${Uri.encodeComponent(clientId)}'
      '&client_secret=${Uri.encodeComponent(clientSecret)}'
      '&code=${Uri.encodeComponent(code)}'
      '&redirect_uri=${Uri.encodeComponent(redirectUri)}'
      '&code_verifier=${Uri.encodeComponent(codeVerifier)}',
    );
    final HttpClientResponse response =
        await request.close().timeout(const Duration(seconds: 15));
    final String body = await response.transform(utf8.decoder).join();
    final Map<String, dynamic> decoded =
        jsonDecode(body) as Map<String, dynamic>;
    final String? token = decoded['access_token'] as String?;
    if (token == null || token.isEmpty) {
      final String error = decoded['error'] as String? ?? body;
      final String desc = decoded['error_description'] as String? ?? '';
      throw GhAuthException(
        '换取令牌失败：$error${desc.isEmpty ? '' : '（$desc）'}',
        statusCode: response.statusCode,
      );
    }
    OgLLogFile.line('登录', 'OAuth Web Flow：令牌获取成功（${token.substring(0, 4)}…）');
    return token;
  } finally {
    client.close(force: true);
  }
}

/// 密码学随机的 base64url 令牌（无填充）。
String _randomToken(int byteCount) {
  final List<int> bytes = List<int>.generate(
    byteCount,
    (_) => math.Random.secure().nextInt(256),
  );
  return base64Url.encode(bytes).replaceAll('=', '');
}

/// 回调页 HTML（用户在浏览器里看到的临时页）。
String _page(String message, String kind) =>
    '<!doctype html><html><head><meta charset="utf-8">'
    '<meta name="viewport" content="width=device-width,initial-scale=1">'
    '<title>OhGithubLost</title><style>'
    'body{font-family:system-ui,sans-serif;display:flex;align-items:center;'
    'justify-content:center;height:100vh;margin:0;background:#0d1117;color:#e6edf3}'
    'div{text-align:center}h1{font-size:20px;font-weight:600}'
    'p{color:#8b949e}</style></head><body><div>'
    '<h1>${kind == 'ok' ? '✓' : '✕'} $message</h1>'
    '<p>OhGithubLost · OAuth</p></div></body></html>';
