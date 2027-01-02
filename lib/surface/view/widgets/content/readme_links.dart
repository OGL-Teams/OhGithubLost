/// L3 展示级 · README 链接 / 图片地址解析（**纯函数**，可离线单测）。
///
/// 从 `readme_sanitize.dart` 拆出：这里只做 URI 解析与 scheme 守卫，
/// 与净化管线互不依赖。
///
/// 三条硬规则：
/// 1. scheme 白名单（`http`/`https`/`mailto`）大小写无关；`javascript:` /
///    `data:` / `file:` / `intent:` 一律返回 `null`；
/// 2. 相对地址一律"基址目录内"解析：`/x` 走**仓库根**（不是 host 根），
///    `..` 不得越出基址目录（否则会指向别的仓库甚至别的 org）；
/// 3. 控制字符与超长 href 直接拒绝（`java\nscript:` 绕过 + Binder 限制）。
library;

/// 可交给系统浏览器的 scheme（与 `link_opener.dart` 的白名单同口径）。
const Set<String> kReadmeAllowedSchemes = <String>{'http', 'https', 'mailto'};

/// 图片可用 scheme（**只有** http/https；`data:`/`file:` 一律拒绝）。
const Set<String> kReadmeImageSchemes = <String>{'http', 'https'};

/// 原始 scheme 是否允许打开（大小写无关）。
bool isReadmeAllowedScheme(String scheme) =>
    kReadmeAllowedSchemes.contains(scheme.toLowerCase());

/// 控制字符（`\n` 类换行是 `javascript:` 绕过的经典招式）。
final RegExp _controlChars = RegExp(r'[\x00-\x1f\x7f]');

/// 单条 href 的长度上限（再长会撞 Android Intent 的 Binder 限制）。
const int kReadmeMaxHrefChars = 2048;

/// 把 `raw` 解析成**基址目录内**的相对地址（`/x` 走仓库根、`..` 不越界）。
///
/// 为什么不用 `base.resolve(raw)`：`Uri.resolve('/img.png')` 会把路径解析到
/// **host 根**（`https://raw.githubusercontent.com/img.png`）—— 丢掉了
/// `/o/r/main/` 前缀；`../../x` 甚至会逃出仓库指向别的仓库。这里改成
/// 逐段归一，并拒绝逃出基址目录的结果（返回 `null`）。
Uri? resolveInBase(Uri base, String raw) {
  if (raw.startsWith('//')) {
    // 协议相对地址（`//cdn.x/y.png`）：沿用基址的 scheme。
    return Uri.tryParse('${base.scheme}:$raw');
  }
  final Uri? ref = Uri.tryParse(raw);
  if (ref == null) {
    return null;
  }
  String relPath = ref.path;
  final bool rooted = relPath.startsWith('/');
  if (rooted) {
    relPath = relPath.substring(1);
  }
  final String basePath = base.path;
  final int slash = basePath.lastIndexOf('/');
  final String baseDir = slash < 0 ? '' : basePath.substring(0, slash + 1);
  final List<String> stack = <String>[
    for (final String seg in baseDir.split('/'))
      if (seg.isNotEmpty) seg,
  ];
  final int floor = stack.length;
  for (final String seg in relPath.split('/')) {
    if (seg.isEmpty || seg == '.') {
      continue;
    }
    if (seg == '..') {
      if (stack.length <= floor) {
        return null; // 越出基址目录：拒绝（不猜、不夹带）
      }
      stack.removeLast();
      continue;
    }
    stack.add(seg);
  }
  final String path = '/${stack.join('/')}';
  return base.replace(
    path: path,
    query: ref.hasQuery ? ref.query : null,
    fragment: ref.hasFragment ? ref.fragment : null,
  );
}

/// 把 Markdown 里的链接地址解析成**绝对** URI（取不到就 `null`）。
///
/// - 控制字符 / 超长 → `null`；
/// - 已带 scheme → 仅白名单（大小写无关）；
/// - `#标题` → 拼到基址上；
/// - 相对路径 → [resolveInBase]（`/x` 走仓库根、`..` 不越界）；
/// - 无基址的裸域名（`x.io/a`）→ 补 `https://`；
/// - 其余 → `null`（调用方提示用户）。
Uri? resolveReadmeUri(String href, {Uri? base}) {
  final String raw = href.trim();
  if (raw.isEmpty || raw.length > kReadmeMaxHrefChars) {
    return null;
  }
  if (_controlChars.hasMatch(raw)) {
    return null;
  }
  // 未编码的空格：Markdown 里 `](my file.md)` 很常见，补编码而不是直接判死。
  final String normalized =
      raw.contains(' ') ? raw.replaceAll(' ', '%20') : raw;
  final Uri? direct = Uri.tryParse(normalized);
  if (direct != null && direct.scheme.isNotEmpty) {
    return isReadmeAllowedScheme(direct.scheme) ? direct : null;
  }
  if (base == null) {
    return _bareHost.hasMatch(normalized)
        ? Uri.tryParse('https://$normalized')
        : null;
  }
  if (normalized.startsWith('#')) {
    return base.replace(fragment: normalized.substring(1));
  }
  final Uri? resolved = resolveInBase(base, normalized);
  if (resolved == null) {
    return null;
  }
  return isReadmeAllowedScheme(resolved.scheme) ? resolved : null;
}

/// 看起来像裸域名（`www.x.com/a`、`x.io`）——补 `https://` 还能救。
final RegExp _bareHost = RegExp(r'^[\w-]+(\.[\w-]+)+([/?#].*)?$');

/// 把图片地址解析成**绝对** URI（只接受 http/https）。
Uri? resolveReadmeImageUri(String src, {Uri? base}) {
  final String raw = src.trim();
  if (raw.isEmpty || raw.length > kReadmeMaxHrefChars) {
    return null;
  }
  if (_controlChars.hasMatch(raw)) {
    return null;
  }
  final Uri? direct = Uri.tryParse(raw);
  if (direct != null && direct.scheme.isNotEmpty) {
    return kReadmeImageSchemes.contains(direct.scheme.toLowerCase())
        ? direct
        : null;
  }
  if (base == null) {
    return null;
  }
  final Uri? resolved = resolveInBase(base, raw);
  if (resolved == null) {
    return null;
  }
  return kReadmeImageSchemes.contains(resolved.scheme.toLowerCase())
      ? resolved
      : null;
}

/// 取仓库内**相对路径**（去掉 `./`、前导 `/`、查询串与锚点）。
///
/// 三处容错（旧实现会抛异常 / 越界）：
/// 1. `Uri.decodeComponent` 对畸形 percent-encoding（`a%ZZ.png`）会抛
///    `ArgumentError`，且调用点在 `imageBuilder` 里 → 直接 ErrorWidget；
/// 2. 含 `..` 段的路径会传出仓库（Contents API 404 甚至越权路径）→ 拒绝；
/// 3. `..` 归一到空串后返回 `''`（调用方退化为替代文本）。
String repoRelativePathOf(Uri uri) {
  String p = uri.path;
  if (p.isEmpty) {
    return '';
  }
  while (p.startsWith('./')) {
    p = p.substring(2);
  }
  String decoded;
  try {
    decoded = Uri.decodeComponent(p);
  } catch (_) {
    decoded = p; // 畸形 % 序列：原样返回，绝不抛
  }
  final List<String> stack = <String>[];
  for (final String seg in decoded.split('/')) {
    if (seg.isEmpty || seg == '.') {
      continue;
    }
    if (seg == '..') {
      if (stack.isEmpty) {
        return ''; // 越界
      }
      stack.removeLast();
      continue;
    }
    stack.add(seg);
  }
  return stack.join('/');
}

/// GitHub `blob` 基址（`https://github.com/<fullName>/blob/<ref>/<dir>/`）。
///
/// 没有确切分支的页面用 `HEAD`（GitHub 会解析成默认分支）——
/// 总比"相对链接点了没反应 / 弹链接无效"实在。
Uri githubBlobBase(String fullName, {String branch = 'HEAD', String dir = ''}) {
  final String encodedDir = dir
      .split('/')
      .where((String seg) => seg.isNotEmpty)
      .map(Uri.encodeComponent)
      .join('/');
  final String ref = branch.trim().isEmpty ? 'HEAD' : branch.trim();
  return Uri.parse('https://github.com/$fullName/blob/'
      '${Uri.encodeComponent(ref)}/'
      '${encodedDir.isEmpty ? '' : '$encodedDir/'}');
}

/// 仓库 `raw` 基址（`https://raw.githubusercontent.com/<fullName>/<ref>/<dir>/`）。
///
/// 给**没有分支信息**的正文（议题 / PR / Release）用：分支写 `HEAD`（GitHub
/// 解析成默认分支），至少 README 里的 `![](docs/a.png)` 能取到图，而不是退化
/// 成「（图：a.png）」文案。
///
/// 与 `githubBlobBase` 同口径：`dir` 逐段 percent-encode，空段丢弃；`ref` 空缺时
/// 退回 `HEAD`。
Uri githubRawBase(String fullName, {String branch = 'HEAD', String dir = ''}) {
  final String encodedDir = dir
      .split('/')
      .where((String seg) => seg.isNotEmpty)
      .map(Uri.encodeComponent)
      .join('/');
  final String ref = branch.trim().isEmpty ? 'HEAD' : branch.trim();
  return Uri.parse('https://raw.githubusercontent.com/$fullName/'
      '${Uri.encodeComponent(ref)}/'
      '${encodedDir.isEmpty ? '' : '$encodedDir/'}');
}
