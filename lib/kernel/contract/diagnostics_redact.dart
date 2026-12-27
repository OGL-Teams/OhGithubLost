/// L0 内核级 · **轻量凭证脱敏**（诊断内存日志与审计导出共用）。
///
/// 与 `kernel/log/og_l_log_redact.dart` 同口径（同一组正则），但放在 kernel/contract
/// 之下，使不依赖日志落盘后端的 `KernelDiagnostics` 也能在写入内存缓冲与 sink 前
/// 脱敏 message / data，避免 `KernelReport.toJson()` 与审计导出带出明文凭证。
///
/// 纯 Dart、纯函数、绝不抛（日志链路不能因为脱敏而断掉）。
library;

final RegExp _bearer =
    RegExp(r'Bearer\s+[A-Za-z0-9._\-]+', caseSensitive: false);
final RegExp _ghToken = RegExp(r'\b(gh[pousrs]|github_pat)_[A-Za-z0-9_]+');
final RegExp _kvSecret = RegExp(
  r'''((?:[\w-]*(?:token|password|passwd|secret|credential|private|session[_-]?key|api[_-]?key|authorization|cookie)[\w-]*)\s*[:=]\s*)("?)([^\s,;&"']+)''',
  caseSensitive: false,
);
final RegExp _awsKey = RegExp(r'\bAKIA[0-9A-Z]{16}\b');
final RegExp _skKey = RegExp(r'\bsk-[A-Za-z0-9_-]{16,}');
// 支持 JSON 双引号与单引号两种形态（{'access_token':'abc'} 此前会原样落盘）。
final RegExp _jsonSecret = RegExp(
  r'''(["']?[\w-]*(?:token|password|passwd|secret|credential|private|session[_-]?key|api[_-]?key|authorization|cookie)[\w-]*["']?\s*:\s*)(["'])([^"']*)\2''',
  caseSensitive: false,
);
final RegExp _sigSecret = RegExp(
  r'''((?<![\w-])(?:x-amz-signature|x-amz-sig|signature|sig)\s*[:=]\s*)("?)([^\s,;&"']+)''',
  caseSensitive: false,
);
final RegExp _jsonSigSecret = RegExp(
  r'''(["']?(?:x-amz-signature|x-amz-sig|signature|sig)["']?\s*:\s*)(["'])([^"']*)\2''',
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
String ogLRedactDiagnostics(String text) {
  try {
    return text
        .replaceAll(_bearer, 'Bearer ***')
        .replaceAllMapped(_ghToken, (Match m) => '${m.group(1)}_***')
        .replaceAll(_awsKey, 'AKIA***')
        .replaceAll(_skKey, 'sk-***')
        .replaceAll(_xoxTok, 'xox*-***')
        // Basic 必须在 _kvSecret 之前：否则 "Authorization: Basic xxx" 会漏 base64 段。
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
  } on Object {
    // 脱敏不该让日志写不进去：失败就返回原文。
    return text;
  }
}

/// 对结构化 `data` 里的字符串值递归脱敏（键名本身不脱敏，只脱敏感键的值）。
Object? ogLRedactData(Object? value, {bool redactKey = false}) {
  if (value is String) {
    return redactKey ? ogLRedactDiagnostics(value) : value;
  }
  if (value is Map) {
    final Map<String, Object?> out = <String, Object?>{};
    for (final Object? key in value.keys) {
      final String k = '$key';
      out[k] = ogLRedactData(
        value[key],
        redactKey: RegExp(
          r'(?:token|password|passwd|secret|credential|private|session[_-]?key|api[_-]?key|authorization|cookie|^sig$)',
          caseSensitive: false,
        ).hasMatch(k),
      );
    }
    return out;
  }
  if (value is List) {
    return <Object?>[
      for (final Object? item in value) ogLRedactData(item),
    ];
  }
  return value;
}
