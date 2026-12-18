/// L1 底座级 · 网络层共享常量：**跨主机不得外泄的凭证头** 与同源判定。
///
/// 抽成独立文件是为了让「传输层（io_net_transport）」与「换跳层
/// （net_transport.advanceHop）」用**同一份**集合与同一套同源语义：
/// 之前两处各写各的（换跳只认 `authorization`、重定向守卫认 6 个），
/// 于是镜像改写把 token 发往第三方时，cookie / x-auth-token 等原样带出。
library;

/// ★ 跨主机跳转（重定向 / 镜像改写）时**不得外泄**的请求头集合。
///
/// 小写比较。只要目标 host 与原始 host 不同源（scheme / host / port 任一
/// 不同），这些头必须整批剥掉——不是只剥 `authorization`。
const Set<String> kOgLNetSensitiveHeaders = <String>{
  'authorization',
  'proxy-authorization',
  'cookie',
  'x-auth-token',
  'api-key',
  'x-api-key',
};

/// 两个 URL 是否**同源**（scheme + host + port 全等）。
///
/// 只看 `host` 不够：同主机不同端口（`https://a.com` → `https://a.com:8443`）
/// 是**不同的信任域**，把凭证发过去等于发给了第三方；host 比较还要忽略
/// 大小写与末尾点（`GitHub.com.` 与 `github.com` 是同一主机，此前被误判
/// 为不同源 → 合法请求的凭证被误剥）。
bool ogLIsSameOriginUrl(String a, String b) {
  final Uri ua;
  final Uri ub;
  try {
    ua = Uri.parse(a);
    ub = Uri.parse(b);
  } on FormatException {
    return false;
  }
  return ua.scheme.toLowerCase() == ub.scheme.toLowerCase() &&
      _normalizeHost(ua.host) == _normalizeHost(ub.host) &&
      _effectivePort(ua) == _effectivePort(ub);
}

String _normalizeHost(String host) {
  String h = host.toLowerCase();
  while (h.endsWith('.')) {
    h = h.substring(0, h.length - 1);
  }
  return h;
}

int _effectivePort(Uri u) {
  // 显式端口优先：https://host:8443 与 https://host（443）是不同信任域，
  // 不能把带凭证的请求判为同源（第7批A 重定向守卫测试抓到）。
  if (u.hasPort) {
    return u.port;
  }
  final String s = u.scheme.toLowerCase();
  if (s == 'https') {
    return 443;
  }
  if (s == 'http') {
    return 80;
  }
  return 0;
}

/// 请求头是否携带任一跨主机不得外泄的凭证头（小写比较）。
///
/// dart:io 的自动重定向会原样重发全部头，跨主机跳转时等于把凭证送到
/// 第三方；传输层与分片下载器共用此判定决定是否拒绝/剥离。
bool ogLCarriesSensitiveHeader(Map<String, String> headers) {
  for (final String key in headers.keys) {
    if (kOgLNetSensitiveHeaders.contains(key.toLowerCase())) {
      return true;
    }
  }
  return false;
}
