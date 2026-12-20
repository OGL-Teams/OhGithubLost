// Netlify Function · OAuth App code→token 交换中继。
//
// ## 为什么需要它
// GitHub OAuth App 的 Web Flow 换 token 时 **必须** 带上 client_secret
// （文档：Required；PKCE 不免）。把 secret 编进桌面/移动安装包等于公开它。
// 这个中继只做一件事：接收客户端拿到的 `code`（+ PKCE `code_verifier`），
// 在服务端补上 `client_id` / `client_secret` 转发给 GitHub，原样返回响应。
//
// ## 安全约束
// - 只接受 POST；只允许 `redirect_uri` 为 loopback（`http://127.0.0.1:*` /
//   `http://localhost:*`）——本应用只走 RFC 8252 本地回环回调，杜绝被当作
//   通用授权码交换器；
// - 不记录请求体/响应体（不落 code、token）；不设缓存；
// - 跨域只放行应用站点自身（`OGL_OAUTH_ALLOWED_ORIGIN`，默认 oghapp 站点）。
//
// ## 环境变量（Netlify 站点设置 → Environment variables）
// - `OGL_GITHUB_CLIENT_ID`     OAuth App Client ID（公开值）
// - `OGL_GITHUB_CLIENT_SECRET` OAuth App Client Secret（**只存在这里**）
// - `OGL_OAUTH_ALLOWED_ORIGIN` 可选，默认 `https://oghapp.344977.xyz`

const TOKEN_URL = 'https://github.com/login/oauth/access_token';
const DEFAULT_ORIGIN = 'https://oghapp.344977.xyz';

function json(status, body, origin) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
      ...(origin ? { 'access-control-allow-origin': origin, vary: 'Origin' } : {}),
    },
  });
}

function isLoopbackRedirect(value) {
  try {
    const url = new URL(value);
    if (url.protocol !== 'http:') {
      return false;
    }
    return (
      url.hostname === '127.0.0.1' ||
      url.hostname === 'localhost' ||
      url.hostname === '[::1]'
    );
  } catch {
    return false;
  }
}

export default async function handler(req) {
  const allowedOrigin = (process.env.OGL_OAUTH_ALLOWED_ORIGIN || DEFAULT_ORIGIN).trim();
  const reqOrigin = req.headers.get('origin') || '';
  const corsOrigin =
    reqOrigin === '' || reqOrigin === allowedOrigin ? (reqOrigin || allowedOrigin) : null;

  if (req.method === 'OPTIONS') {
    if (!corsOrigin) {
      return new Response(null, { status: 403 });
    }
    return new Response(null, {
      status: 204,
      headers: {
        'access-control-allow-origin': corsOrigin,
        'access-control-allow-methods': 'POST, OPTIONS',
        'access-control-allow-headers': 'content-type',
        'access-control-max-age': '600',
      },
    });
  }
  if (req.method !== 'POST') {
    return json(405, { error: 'method_not_allowed' }, null);
  }
  // 浏览器跨站 POST：Origin 不在白名单直接拒绝（同源/原生 App 无 Origin）。
  if (reqOrigin !== '' && reqOrigin !== allowedOrigin) {
    return json(403, { error: 'origin_not_allowed' }, null);
  }

  let code = '';
  let verifier = '';
  let redirectUri = '';
  try {
    const contentType = (req.headers.get('content-type') || '').toLowerCase();
    if (contentType.includes('application/json')) {
      const body = await req.json();
      code = String(body?.code || '');
      verifier = String(body?.code_verifier || '');
      redirectUri = String(body?.redirect_uri || '');
    } else {
      const form = new URLSearchParams(await req.text());
      code = form.get('code') || '';
      verifier = form.get('code_verifier') || '';
      redirectUri = form.get('redirect_uri') || '';
    }
  } catch {
    return json(400, { error: 'bad_request' }, corsOrigin);
  }

  if (!code || !verifier || !redirectUri) {
    return json(400, { error: 'missing_parameters' }, corsOrigin);
  }
  if (code.length > 512 || verifier.length > 256) {
    return json(400, { error: 'parameter_too_long' }, corsOrigin);
  }
  if (!isLoopbackRedirect(redirectUri)) {
    return json(400, { error: 'redirect_uri_not_loopback' }, corsOrigin);
  }

  const clientId = (process.env.OGL_GITHUB_CLIENT_ID || '').trim();
  const clientSecret = (process.env.OGL_GITHUB_CLIENT_SECRET || '').trim();
  if (!clientId || !clientSecret) {
    return json(500, { error: 'relay_not_configured' }, corsOrigin);
  }

  let upstream;
  try {
    upstream = await fetch(TOKEN_URL, {
      method: 'POST',
      headers: {
        accept: 'application/json',
        'content-type': 'application/x-www-form-urlencoded',
        'user-agent': 'OhGithubLost-oauth-relay',
      },
      body: new URLSearchParams({
        client_id: clientId,
        client_secret: clientSecret,
        code,
        redirect_uri: redirectUri,
        code_verifier: verifier,
      }).toString(),
    });
  } catch {
    return json(502, { error: 'github_unreachable' }, corsOrigin);
  }

  const text = await upstream.text();
  let data;
  try {
    data = JSON.parse(text);
  } catch {
    data = { error: 'bad_github_response' };
  }
  // 只回传 GitHub 的 JSON（access_token / error / error_description…），
  // 不附带任何额外信息；成功用 200，失败沿用上游状态码（最小 400）。
  const status = upstream.ok && data && data.access_token ? 200 : Math.max(400, upstream.status);
  const origin = reqOrigin === '' ? allowedOrigin : corsOrigin;
  return json(status, data, origin);
}

export const config = {
  path: '/.netlify/functions/oauth-exchange',
};
