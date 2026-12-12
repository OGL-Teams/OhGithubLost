/// L3 交互层 · 提交前 Token / 密钥泄露检测。
///
/// 用户反馈：代码编辑器提交时可能把 `sk-…` / `ghp_…` 之类凭证一起上传。
/// 本检测器在提交前扫描文本，返回**行号 + 前缀 + 脱敏位置**；不保存原文，
/// 日志里也只记前缀与行号，绝不记明文。
///
/// 检测的是"看起来像密钥"的片段（前缀 + 足够长度），会有误报（如示例文档），
/// 因此只**提示用户确认**，不擅自阻断——但默认开启，符合安全优先。
library;

/// 一个可疑凭证命中。
class OgLTokenHit {
  /// 创建。
  const OgLTokenHit({
    required this.line,
    required this.prefix,
    required this.column,
  });

  /// 1 起行号。
  final int line;

  /// 命中的前缀（如 `sk-` / `ghp_`），不含后续密钥体。
  final String prefix;

  /// 1 起列号。
  final int column;

  @override
  String toString() => 'L$line:$column $prefix***';

  @override
  bool operator ==(Object other) =>
      other is OgLTokenHit &&
      other.line == line &&
      other.column == column &&
      other.prefix == prefix;

  @override
  int get hashCode => Object.hash(line, column, prefix);
}

/// 常见密钥前缀（10+）。按长度降序匹配，避免 `gh` 抢先命中 `ghp_`。
const List<String> kOgLTokenPrefixes = <String>[
  'github_pat_', // GitHub fine-grained PAT
  'ghp_', // GitHub classic PAT
  'gho_', // GitHub OAuth
  'ghu_', // GitHub user-to-server
  'ghs_', // GitHub server-to-server
  'ghr_', // GitHub refresh
  'sk-ant-', // Anthropic
  'sk-proj-', // OpenAI project
  'sk-live-', // Stripe live
  'sk_test_', // Stripe test
  'sk-', // OpenAI / generic secret key
  'rk_live_', // Stripe restricted live
  'AKIA', // AWS access key id
  'ASIA', // AWS temporary
  'xoxb-', // Slack bot
  'xoxp-', // Slack user
  'AIza', // Google API key
  'ya29.', // Google OAuth access token
  'SG.', // SendGrid
];

/// 可疑片段的最小长度（前缀之后的字符数）；低于此视为示例文本。
const int kOgLTokenMinBody = 16;

/// 扫描文本中的可疑凭证（全文，逐行，返回全部命中）。
List<OgLTokenHit> ogLScanTokens(String text) {
  final List<OgLTokenHit> hits = <OgLTokenHit>[];
  final List<String> lines = text.split('\n');
  // 长前缀优先，避免短前缀抢匹配。
  final List<String> ordered = List<String>.from(kOgLTokenPrefixes)
    ..sort((String a, String b) => b.length.compareTo(a.length));
  for (int i = 0; i < lines.length; i++) {
    final String line = lines[i];
    for (final String prefix in ordered) {
      int from = 0;
      while (true) {
        final int at = line.indexOf(prefix, from);
        if (at < 0) break;
        final int bodyStart = at + prefix.length;
        // 前缀后至少 kOgLTokenMinBody 个连续"密钥体"字符才算命中。
        int end = bodyStart;
        while (end < line.length &&
            (RegExp(r'[A-Za-z0-9_\-]').hasMatch(line[end]))) {
          end++;
        }
        if (end - bodyStart >= kOgLTokenMinBody) {
          hits.add(
            OgLTokenHit(line: i + 1, prefix: prefix, column: at + 1),
          );
        }
        from = at + prefix.length;
      }
    }
  }
  // 同一行同前缀可能重复命中，去重。
  return hits.toSet().toList()
    ..sort((OgLTokenHit a, OgLTokenHit b) => a.line.compareTo(b.line) == 0
        ? a.column.compareTo(b.column)
        : a.line.compareTo(b.line));
}

/// 摘要文案（给用户看：几处、在哪几行，不含明文）。
String ogLTokenSummary(List<OgLTokenHit> hits) =>
    hits.map((OgLTokenHit h) => h.toString()).join(', ');
