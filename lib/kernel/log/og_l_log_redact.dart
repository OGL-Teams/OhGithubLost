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

final RegExp _bearer =
    RegExp(r'Bearer\s+[A-Za-z0-9._\-]+', caseSensitive: false);
final RegExp _ghToken = RegExp(r'\b(gh[pousrs]|github_pat)_[A-Za-z0-9_]+');
// ★ 第6批B P1-1：从精确枚举改为「键名含敏感语义」——
//   client_secret / id_token / private_key / session_key / authorization_code
//   等复合键此前两面都漏（_kvSecret 与 _jsonSecret 均精确匹配）。
//   宁可多替也不让凭证原样落盘（正文误伤限于恰好含这些词的键名）。
final RegExp _kvSecret = RegExp(
  r'''((?:[\w-]*(?:token|password|passwd|secret|credential|private|session[_-]?key|api[_-]?key|authorization|cookie)[\w-]*)\s*[:=]\s*)("?)([^\s,;&"']+)''',
  caseSensitive: false,
);
final RegExp _awsKey = RegExp(r'\bAKIA[0-9A-Z]{16}\b');
// ★ 第 5 批审查补：此前只覆盖 GitHub/AWS/Bearer 与 key=value 形态，
//   下面三类会原样落盘：OpenAI/Stripe 前缀、Slack token、Basic 的 base64。
final RegExp _skKey = RegExp(r'\bsk-[A-Za-z0-9_-]{16,}');
// ★ 第 7 批审查补：JSON 引号键值形态（`{"access_token":"…"}`）与
//   `Authorization: token <secret>` —— 此前都会原样落盘。
// ★ 审计 b1a #19：JSON 引号键值形态同时覆盖双引号与单引号
//   （`{'access_token':'abc'}` 此前会原样落盘），并用反向引用保证引号成对。
final RegExp _jsonSecret = RegExp(
  r'''((?:["']?[\w-]*(?:token|password|passwd|secret|credential|private|session[_-]?key|api[_-]?key|authorization|cookie)[\w-]*["']?)\s*:\s*)(["'])([^"']*)\2''',
  caseSensitive: false,
);
// ★ 2批B P2-1：签名类短键单独用**词边界精确匹配**（此前 `sig` 作为子串吃掉了
//   `signatureValid`、`design`、`sig` 之外的词；而 JSON 形态 `{"sig":"…"}` 又漏脱）。
final RegExp _sigSecret = RegExp(
  r'''((?<![\w-])(?:x-amz-signature|x-amz-sig|signature|sig)\s*[:=]\s*)("?)([^\s,;&"']+)''',
  caseSensitive: false,
);
final RegExp _jsonSigSecret = RegExp(
  r'''((?:["']?(?:x-amz-signature|x-amz-sig|signature|sig)["']?)\s*:\s*)(["'])([^"']*)\2''',
  caseSensitive: false,
);
final RegExp _authToken = RegExp(
  r'\b(authorization|proxy-authorization)\s*[:=]\s*(?:token|bot)\s+\S+',
  caseSensitive: false,
);
final RegExp _xoxTok = RegExp(r'\bxox[baprs]-[A-Za-z0-9-]{10,}');
final RegExp _basic =
    RegExp(r'\bBasic\s+[A-Za-z0-9+/=]{8,}', caseSensitive: false);

/// 把文本里的凭证类内容替换为掩码。纯函数、不抛。
String ogLRedactSecrets(String text) {
  try {
    String out = text
        .replaceAll(_bearer, 'Bearer ***')
        .replaceAllMapped(_ghToken, (Match m) => '${m.group(1)}_***')
        .replaceAll(_awsKey, 'AKIA***')
        .replaceAll(_skKey, 'sk-***')
        .replaceAll(_xoxTok, 'xox*-***')
        // ★ Basic 必须在 _kvSecret 之前：否则 "Authorization: Basic xxx"
        //   会被 kv 规则先吃掉 "Basic"，base64 段留下（实测过）。
        .replaceAll(_basic, 'Basic ***')
        .replaceAllMapped(_jsonSecret,
            (Match m) => '${m.group(1)}${m.group(2)}***${m.group(2)}')
        .replaceAllMapped(_jsonSigSecret,
            (Match m) => '${m.group(1)}${m.group(2)}***${m.group(2)}')
        .replaceAllMapped(
            _sigSecret, (Match m) => '${m.group(1)}${m.group(2)}***')
        .replaceAllMapped(_authToken, (Match m) => '${m.group(1)}: ***')
        .replaceAllMapped(
            _kvSecret, (Match m) => '${m.group(1)}${m.group(2)}***');
    return out;
  } on Object {
    // 脱敏不该让日志写不进去：失败就返回原文（调用方仍能落盘）。
    return text;
  }
}
