/// L0 内核级 · **日志脱敏**：写盘前统一抹掉凭证类内容。
///
/// ## 为什么必须有它
/// 磁盘日志此前直接写入调用方拼好的字符串，**没有任何脱敏钩子**——脱敏只
/// 存在于 surface 层的内存诊断串里（`og_l_diagnostics._snippet`），与写盘
/// 路径完全割裂。于是 `error.body`、异常串里带的 token / Bearer 头会原样落盘。
///
/// 只做「形态明确、必然敏感」的替换（宁可少替也不误伤正文），并且是纯函数、
/// **绝不抛**（日志链路不能因为脱敏而断掉）。
library;

final RegExp _bearer = RegExp(r'Bearer\s+[A-Za-z0-9._\-]+');
final RegExp _ghToken = RegExp(r'\b(gh[pousr]|github_pat)_[A-Za-z0-9_]+');
final RegExp _kvSecret = RegExp(
  r'''((?:token|password|passwd|secret|api[_-]?key|authorization|cookie)\s*[:=]\s*)([^\s,;&"']+)''',
  caseSensitive: false,
);
final RegExp _awsKey = RegExp(r'\bAKIA[0-9A-Z]{16}\b');

/// 把文本里的凭证类内容替换为掩码。纯函数、不抛。
String ogLRedactSecrets(String text) {
  try {
    String out = text
        .replaceAll(_bearer, 'Bearer ***')
        .replaceAllMapped(_ghToken, (Match m) => '${m.group(1)}_***')
        .replaceAll(_awsKey, 'AKIA***')
        .replaceAllMapped(_kvSecret, (Match m) => '${m.group(1)}***');
    return out;
  } on Object {
    // 脱敏不该让日志写不进去：失败就返回原文（调用方仍能落盘）。
    return text;
  }
}
