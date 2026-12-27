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

import '../../../kernel/log/og_l_log_file.dart';
import '../gh_client.dart';
import 'gh_oauth_cancel.dart';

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
  String scope = 'repo read:user gist notifications',
  GhOAuthCancelToken? cancelToken,
  Duration timeout = const Duration(minutes: 3),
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
  // 最近一次回调响应的完成 Future：关闭 server 前等它 flush（失败分支立即
  // 抛错时尤其需要，否则用户看到的是「连接已重置」而不是提示页）。
  Future<void>? pendingRespond;
  void respond(HttpResponse response, int status, String html) {
    pendingRespond = _respond(response, status, html);
  }

  void fail(String message, int statusCode) {
    if (!codeCompleter.isCompleted) {
      codeCompleter.completeError(
        GhAuthException(message, statusCode: statusCode),
      );
    }
  }

  void Function()? onCancel;
  StreamSubscription<HttpRequest>? sub;
  try {
    if (cancelToken != null && cancelToken.isCancelled) {
      throw const GhAuthException('用户已取消授权', statusCode: 401);
    }
    onCancel = () => fail('用户已取消授权', 499);
    cancelToken?.addListener(onCancel);

    sub = server.listen((HttpRequest request) async {
      final Uri uri = request.uri;
      final HttpResponse response = request.response;
      // ★ 回调不锁死路径：只要 query 里带 code / error 就当作回调处理
      //   （GitHub 会按我们传的 redirect_uri 原样回跳；万一将来加了尾斜杠
      //   之类差异也不会被判成 404 而一直等到超时）。
      final bool looksCallback = uri.path == '/callback' ||
          uri.queryParameters.containsKey('code') ||
          uri.queryParameters.containsKey('error');
      if (!looksCallback) {
        // 浏览器的 /favicon.ico 等杂请求：静默 404。
        response.statusCode = 404;
        await response.close();
        return;
      }
      response.headers.contentType = ContentType.html;
      // ★ 审计 b1b P1：登录已经结束（成功/取消/超时）之后到达的回调
      //   不能再回「授权成功」页——那会让用户以为又一次授权成功。浏览器
      //   重试、书签重访都可能触发。
      if (codeCompleter.isCompleted) {
        respond(
          response,
          410,
          _page('本次登录已结束，请回到应用重新发起', 'err'),
        );
        return;
      }
      final String? err = uri.queryParameters['error'];
      final String? code = uri.queryParameters['code'];
      final String? gotState = uri.queryParameters['state'];
      OgLLogFile.line(
        '登录',
        'OAuth 回调到达：${uri.path} code=${code?.length ?? 0}位 '
            'error=${err ?? '-'} stateMatch=${gotState == state}',
      );
      // ★ state 优先：乱入的请求（state 缺失/不符）只回 400 提示页，
      //   **不**结束等待——否则本机任意进程都能打断正在进行的登录。
      if (gotState != state) {
        respond(
          response,
          400,
          _page('state 校验失败（可能是伪造回调），请回到应用重试', 'err'),
        );
        return;
      }
      if (err != null) {
        fail('用户取消了授权（$err）', 401);
        respond(response, 200, _page('授权已取消', 'err'));
        return;
      }
      if (code == null || code.isEmpty) {
        fail('回调缺少 code 参数', 400);
        respond(response, 400, _page('回调缺少 code 参数', 'err'));
        return;
      }
      // ★★ 关键顺序：**先 complete，再写响应**（响应写完与否不影响登录）。
      if (!codeCompleter.isCompleted) {
        codeCompleter.complete(code);
      }
      respond(response, 200, _page('授权成功，请回到应用', 'ok'));
    });

    await openUrl(authorize.toString());
    OgLLogFile.line('登录', 'OAuth Web Flow：已请求浏览器打开授权页');

    final String code = await codeCompleter.future.timeout(
      timeout,
      onTimeout: () {
        throw const GhAuthException('等待浏览器授权超时', statusCode: 408);
      },
    );
    OgLLogFile.line('登录', 'OAuth Web Flow：开始用 code 换取令牌');
    return await _exchangeToken(
      clientId: clientId,
      clientSecret: clientSecret,
      code: code,
      redirectUri: redirectUri,
      codeVerifier: codeVerifier,
    );
  } finally {
    if (onCancel != null) {
      cancelToken?.removeListener(onCancel);
    }
    final Future<void>? pending = pendingRespond;
    if (pending != null) {
      // 给浏览器一点时间把提示页读走（最多 400ms）。
      // ui-allow: debounce — 等待浏览器读走响应不是动画
      try {
        await pending.timeout(const Duration(milliseconds: 400));
      } catch (_) {/* 超时/取消都继续 */}
    }
    await sub?.cancel();
    await server.close(force: true);
  }
}

/// 写回浏览器回调页：返回 close 的 Future（由调用方决定是否短暂等待）。
Future<void> _respond(HttpResponse response, int status, String html) {
  response.statusCode = status;
  response.headers.contentType = ContentType.html;
  response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
  response.headers.set('X-Content-Type-Options', 'nosniff');
  response.headers.set(
    'Content-Security-Policy',
    "default-src 'none'; style-src 'unsafe-inline'; "
        "script-src 'unsafe-inline'; img-src data:",
  );
  response.write(html);
  return response.close().catchError((Object _) {});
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
    final String body = await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 15));
    // ★ 1批B P2-3：响应体无超时 + `as Map` 裸强转会击穿 GhAuthException 契约。
    Map<String, dynamic>? decoded;
    try {
      final Object? parsed = jsonDecode(body);
      if (parsed is Map<String, dynamic>) {
        decoded = parsed;
      }
    } catch (_) {
      decoded = null;
    }
    if (decoded == null) {
      OgLLogFile.line(
        '登录',
        'OAuth 换取令牌响应非 JSON 对象（HTTP ${response.statusCode}）',
        level: 'WARN',
      );
      throw GhAuthException(
        '换取令牌失败：服务端响应异常（HTTP ${response.statusCode}）',
        statusCode: response.statusCode,
      );
    }
    final Object? rawToken = decoded['access_token'];
    final String? token = rawToken is String ? rawToken : null;
    if (token == null || token.isEmpty) {
      OgLLogFile.line(
        '登录',
        'OAuth 换取令牌失败：HTTP ${response.statusCode} '
            '${decoded['error'] ?? ''} ${decoded['error_description'] ?? ''}',
        level: 'WARN',
      );
      final Object? rawError = decoded['error'];
      final Object? rawDesc = decoded['error_description'];
      final String error =
          rawError is String && rawError.isNotEmpty ? rawError : body;
      final String desc = rawDesc is String ? rawDesc : '';
      throw GhAuthException(
        '换取令牌失败：$error${desc.isEmpty ? '' : '（$desc）'}',
        statusCode: response.statusCode,
      );
    }
    OgLLogFile.line('登录', 'OAuth Web Flow：令牌获取成功（长度 ${token.length}）');
    return token;
  } finally {
    client.close(force: true);
  }
}

/// 密码学随机的 base64url 令牌（无填充）。
String _randomToken(int byteCount) {
  final math.Random rng = math.Random.secure();
  final List<int> bytes =
      List<int>.generate(byteCount, (_) => rng.nextInt(256));
  return base64Url.encode(bytes).replaceAll('=', '');
}

/// 回调页 HTML（用户在浏览器里看到的临时页）。
///
/// 自包含（无外链资源 / 无脚本依赖）：深浅色跟随系统，成功用墨黑+余烬橙
/// 品牌色，失败用暖红；整页只做一件事——明确告诉用户「好了，回应用」。
String _page(String message, String kind) {
  // ★ 1批B P3-3：插入 HTML 前统一转义（当前 message 均为常量，纵深防御）。
  final String safeMessage = const HtmlEscape().convert(message);
  final bool ok = kind == 'ok';
  final String headline = ok ? '授权成功' : '授权未完成';
  final String hint =
      ok ? '可以关闭此页面，回到 OhGithubLost 继续。' : '请回到 OhGithubLost 重新发起授权。';
  final String en = ok
      ? 'Authorization complete · You can close this tab now'
      : 'Authorization not completed · Please try again in the app';
  final String accent = ok ? '#e85d2a' : '#c2410c';
  final String accentSoft = ok ? 'rgba(232,93,42,.14)' : 'rgba(194,65,12,.14)';
  final String mark = ok
      ? '<path d="M5 12.5l4.2 4.2L19 6.8" fill="none" stroke="currentColor" '
          'stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>'
      : '<path d="M6.5 6.5l11 11M17.5 6.5l-11 11" fill="none" stroke="currentColor" '
          'stroke-width="2.6" stroke-linecap="round"/>';
  final String closeBtn =
      ok ? '<button type="button" onclick="window.close()">关闭页面</button>' : '';
  return '<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">'
      '<meta name="viewport" content="width=device-width,initial-scale=1">'
      '<title>$headline · OhGithubLost</title><style>'
      ':root{color-scheme:light dark;'
      '--bg:#f6f4f0;--bg2:#efece6;--card:#fffdfa;--ink:#141416;--muted:#6b6b70;'
      '--line:rgba(20,20,22,.08);--shadow:0 24px 60px -28px rgba(20,20,22,.28);'
      '--accent:$accent;--accent-soft:$accentSoft;--btn:#141416;--btn-ink:#fff}'
      '@media(prefers-color-scheme:dark){:root{'
      '--bg:#0b0c0e;--bg2:#101114;--card:#141518;--ink:#f2f0ec;--muted:#9a9aa2;'
      '--line:rgba(255,255,255,.08);--shadow:0 24px 60px -28px rgba(0,0,0,.8);'
      '--btn:#f2f0ec;--btn-ink:#111}}'
      '*{box-sizing:border-box}html,body{height:100%}'
      'body{margin:0;display:grid;place-items:center;padding:24px;'
      'font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC",'
      '"Hiragino Sans GB","Microsoft YaHei",system-ui,sans-serif;'
      'background:radial-gradient(1200px 600px at 50% -10%,var(--bg2),var(--bg) 60%);'
      'color:var(--ink);-webkit-font-smoothing:antialiased}'
      'main{width:100%;max-width:420px;background:var(--card);'
      'border:1px solid var(--line);border-radius:24px;padding:44px 36px 34px;'
      'text-align:center;box-shadow:var(--shadow)}'
      '.badge{width:72px;height:72px;margin:0 auto 22px;border-radius:50%;'
      'display:grid;place-items:center;color:var(--accent);background:var(--accent-soft);'
      'box-shadow:0 0 0 8px var(--accent-soft)}'
      '.badge svg{width:34px;height:34px}'
      'h1{margin:0 0 10px;font-size:24px;line-height:1.25;font-weight:650;'
      'letter-spacing:.01em}'
      '.desc{margin:0;font-size:15px;line-height:1.6;color:var(--muted)}'
      '.hint{margin:14px 0 0;font-size:14px;line-height:1.6}'
      'button{margin-top:26px;appearance:none;border:0;border-radius:999px;'
      'padding:11px 22px;font:inherit;font-size:14px;font-weight:600;'
      'background:var(--btn);color:var(--btn-ink);cursor:pointer;'
      'transition:transform .15s ease,opacity .15s ease}'
      'button:hover{opacity:.86}button:active{transform:scale(.97)}'
      'footer{margin-top:26px;padding-top:18px;border-top:1px solid var(--line);'
      'display:flex;align-items:center;justify-content:center;gap:8px;'
      'font-size:12px;color:var(--muted);letter-spacing:.02em}'
      '.dot{width:8px;height:8px;border-radius:50%;background:#e85d2a}'
      '.en{margin:10px 0 0;font-size:12px;color:var(--muted);opacity:.8}'
      '</style></head><body><main>'
      '<div class="badge" aria-hidden="true"><svg viewBox="0 0 24 24">$mark</svg></div>'
      '<h1>$headline</h1>'
      '<p class="desc">$safeMessage</p>'
      '<p class="hint">$hint</p>'
      '$closeBtn'
      '<p class="en">$en</p>'
      '<footer><span class="dot"></span><span>OhGithubLost · GitHub OAuth</span></footer>'
      '</main></body></html>';
}
