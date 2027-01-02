/// L3 展示级 · README 净化管线与链接解析（**纯函数**，可离线单测）。
///
/// 从 `readme_view.dart` 抽出：这里只做字符串处理（不碰 Widget / 不碰
/// `BuildContext`），因此可以在 `flutter test` 里毫秒级跑完大量畸形输入。
///
/// 管线顺序（顺序即契约，改动需同步 `ReadmeSanitizeResult` 的说明）：
/// 0. 快速熔断：原文 > `maxChars * 4` 先切掉，避免 1MB 级输入全量扫描；
/// 1. 围栏切段（记录围栏字符与长度，同字符且长度 ≥ 开启长度才算闭合；
///    EOF 仍未闭合 → 自动补一条同长度围栏，**净化不再因未闭合围栏失效**）；
/// 2. 段外（围栏之外）整段去多行 `<!-- … -->` 注释与危险元素块；
/// 3. 逐行：`<img>` → `![]()`、徽章行（线性判定，防回溯）、图片配额、
///    白名单剥标签 / 非白名单 `<` 转义、嵌套深度与行长钳制；
/// 4. 压连续空行；
/// 5. 截断：围栏感知 + 安全边界回退（切点不会落在链接/围栏中间）。
library;

import '../../../core/i18n/og_l_i18n.dart';
import 'readme_html.dart';

/// 取 `common` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'common', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 净化结果：正文 + 是否截断 + 保留 / 原始字符数。
///
/// 截断说明**不再**拼进 `md`：由 `ReadmeView` 作为独立 Widget 渲染，
/// 从根上避免"提示被代码块吞掉"。
typedef ReadmeSanitizeResult = ({
  String md,
  bool truncated,
  int keptChars,
  int totalChars,
});

/// 单个自然行上限（超过就按字符断行，避免一个 10 万字符的段落）。
const int kReadmeMaxLineChars = 2000;

/// 标题行上限（3.2× 字号下 200 字符标题会占满整屏）。
const int kReadmeMaxHeadingChars = 120;

/// 引用 / 列表的嵌套深度上限。
const int kReadmeMaxNesting = 6;

/// 徽章行：`[![alt](图片)](链接)`（可重复；装饰用，整行删除）。
///
/// 旧实现是正则 `^(\s*\[!\[[^\)]*\)\]\([^)]*\)\s*)+$` —— 内部 `\s*` 重叠 +
/// 外层 `+` 是经典的回溯炸弹（构造化输入能在 UI 线程卡死）。这里改成
/// **线性逐字符扫描**，并对超长行短路。
bool isBadgeRowLine(String line) {
  if (line.length > kReadmeMaxLineChars) {
    return false;
  }
  int i = 0;
  bool sawAny = false;
  while (i < line.length) {
    while (i < line.length && _isBlank(line.codeUnitAt(i))) {
      i++;
    }
    if (i >= line.length) {
      break;
    }
    if (!line.startsWith('[![', i)) {
      return false;
    }
    // 徽章的一段是 `[![alt](图片)](链接)`：图片以 `)]` 收尾、紧跟 `(`。
    int p = line.indexOf(')', i + 3);
    while (p >= 0 &&
        !(p + 2 < line.length && line[p + 1] == ']' && line[p + 2] == '(')) {
      p = line.indexOf(')', p + 1);
    }
    if (p < 0) {
      return false;
    }
    final int urlClose = line.indexOf(')', p + 3);
    if (urlClose < 0) {
      return false;
    }
    i = urlClose + 1;
    sawAny = true;
  }
  return sawAny;
}

bool _isBlank(int unit) => unit == 0x20 || unit == 0x09;

/// 图片语法：`![alt](url "title")`。
final RegExp _image = RegExp(r'!\[([^\]]*)\]\(([^)\s]*)(?:\s+"[^"]*")?\)');

/// HTML `<img src="…" alt="…">`。
final RegExp _htmlImage = RegExp(
  r'''<img\b[^>]*?\bsrc\s*=\s*["']([^"']+)["'][^>]*>''',
  caseSensitive: false,
);

/// 多行 HTML 注释（在**整段**文本上应用，才能吃掉跨行注释）。
final RegExp _htmlComment = RegExp(r'<!--[\s\S]*?-->');

/// 未闭合注释：一直吃到段尾（否则注释内文会整段显示给用户）。
final RegExp _htmlCommentOpen = RegExp(r'<!--[\s\S]*$');

/// 危险元素：整块（含内容）删除 —— 只剥标签会把 CSS/JS 源码当正文显示。
final RegExp _dangerousBlock = RegExp(
  r'<(script|style|iframe|object|embed|noscript|svg|math)\b[^>]*>'
  r'[\s\S]*?</\1\s*>',
  caseSensitive: false,
);

/// 未闭合的危险元素：吃到段尾。
final RegExp _dangerousOpen = RegExp(
  r'<(script|style|iframe|object|embed|noscript|svg|math)\b[^>]*>[\s\S]*$',
  caseSensitive: false,
);

/// 标签名（`<div align="center">` → `div`）。
final RegExp _tagName = RegExp(r'^</?\s*([a-zA-Z][a-zA-Z0-9]*)');

/// 已知（可安全剥离）的 HTML 标签白名单。
///
/// 只剥**已知标签**；未知的 `<…>` 一律转义成可见文本 —— 旧实现"删掉一切
/// 像标签的东西"会把 `a <y && y> b` 这类正文静默吃掉。
const Set<String> _kKnownTags = <String>{
  'a',
  'abbr',
  'b',
  'blockquote',
  'br',
  'caption',
  'center',
  'code',
  'dd',
  'del',
  'details',
  'div',
  'dl',
  'dt',
  'em',
  'figcaption',
  'figure',
  'font',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'hr',
  'i',
  'img',
  'ins',
  'kbd',
  'li',
  'mark',
  'ol',
  'p',
  'picture',
  'pre',
  'q',
  's',
  'small',
  'source',
  'span',
  'strike',
  'strong',
  'sub',
  'summary',
  'sup',
  'table',
  'tbody',
  'td',
  'tfoot',
  'th',
  'thead',
  'tr',
  'u',
  'ul',
  'wbr',
};

/// 自动链接：`<https://…>` / `<mailto:…>` / `<a@b.c>`。
final RegExp _autoLinkScheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:[^\s>]+$');
final RegExp _autoLinkMail = RegExp(r'^[^@\s<>]+@[^@\s<>]+\.[^@\s<>]+$');

/// 剥 HTML 标签，但保护**行内代码**与**自动链接**。
///
/// 已知白名单标签 → 剥掉；其余 `<…>` → 转义为 `&lt;`（保留为可见文本）。
String stripHtmlOutsideCode(String line) {
  final StringBuffer out = StringBuffer();
  int i = 0;
  while (i < line.length) {
    final String ch = line[i];
    if (ch == '`') {
      int ticks = 0;
      while (i + ticks < line.length && line[i + ticks] == '`') {
        ticks++;
      }
      final String fence = '`' * ticks;
      final int close = line.indexOf(fence, i + ticks);
      if (close < 0) {
        out.write(line.substring(i));
        break;
      }
      out.write(line.substring(i, close + ticks));
      i = close + ticks;
      continue;
    }
    if (ch == '<') {
      final int close = line.indexOf('>', i);
      if (close > 0) {
        final String inner = line.substring(i + 1, close);
        if (_autoLinkScheme.hasMatch(inner) || _autoLinkMail.hasMatch(inner)) {
          out.write(line.substring(i, close + 1));
          i = close + 1;
          continue;
        }
        final Match? m = _tagName.firstMatch(line.substring(i, close + 1));
        final String name = (m?.group(1) ?? '').toLowerCase();
        if (name.isNotEmpty && _kKnownTags.contains(name)) {
          i = close + 1; // 已知标签：剥掉
          continue;
        }
      }
      out.write('&lt;');
      i++;
      continue;
    }
    out.write(ch);
    i++;
  }
  return out.toString();
}

/// 一块内容：围栏代码块（含围栏行）或普通文本。
class _Chunk {
  _Chunk({required this.code, required this.lines});

  final bool code;
  final List<String> lines;

  /// 未闭合的围栏（EOF 仍在围栏内）—— 需要自动补一条关闭围栏。
  String? unclosedFence;
}

/// 围栏标记（字符 + 长度），只有"同字符且长度 ≥ 开启长度、且无 info"才算闭合。
class _Fence {
  const _Fence(this.char, this.length);

  final String char;
  final int length;

  String get text => char * length;
}

_Fence? _openFence(String trimmed) {
  if (trimmed.length < 3) {
    return null;
  }
  final String ch = trimmed[0];
  if (ch != '`' && ch != '~') {
    return null;
  }
  int n = 0;
  while (n < trimmed.length && trimmed[n] == ch) {
    n++;
  }
  if (n < 3) {
    return null;
  }
  final String info = trimmed.substring(n).trim();
  if (ch == '`' && info.contains('`')) {
    return null; // CommonMark：反引号围栏的 info 不能再含反引号
  }
  return _Fence(ch, n);
}

bool _closesFence(String trimmed, _Fence open) {
  if (trimmed.isEmpty || trimmed[0] != open.char) {
    return false;
  }
  int n = 0;
  while (n < trimmed.length && trimmed[n] == open.char) {
    n++;
  }
  return n >= open.length && trimmed.substring(n).trim().isEmpty;
}

/// 按围栏把原文切成代码块 / 普通文本块（EOF 未闭合的围栏会被标记）。
List<_Chunk> _chunkByFence(String source) {
  final List<_Chunk> chunks = <_Chunk>[];
  List<String> prose = <String>[];
  List<String>? code;
  _Fence? open;

  void flushProse() {
    if (prose.isNotEmpty) {
      chunks.add(_Chunk(code: false, lines: prose));
      prose = <String>[];
    }
  }

  for (final String rawLine in source.split('\n')) {
    final String trimmed = rawLine.trim();
    if (code != null) {
      code.add(rawLine);
      final _Fence? f = open;
      if (f != null && _closesFence(trimmed, f)) {
        chunks.add(_Chunk(code: true, lines: code));
        code = null;
        open = null;
      }
      continue;
    }
    final _Fence? started = _openFence(trimmed);
    if (started != null) {
      flushProse();
      code = <String>[rawLine];
      open = started;
      continue;
    }
    prose.add(rawLine);
  }
  if (code != null) {
    final _Chunk chunk = _Chunk(code: true, lines: code);
    if (open != null) {
      chunk.unclosedFence = open.text;
    }
    chunks.add(chunk);
  }
  flushProse();
  return chunks;
}

/// 段外：去注释（含多行）与危险元素块（含其内容）。
String _cleanProseChunk(String text) {
  String s = text.replaceAll(_htmlComment, '');
  s = s.replaceAll(_htmlCommentOpen, '');
  s = s.replaceAll(_dangerousBlock, '');
  s = s.replaceAll(_dangerousOpen, '');
  return s;
}

/// 嵌套深度钳制：引用 `>` 与列表缩进各不超过 [kReadmeMaxNesting]。
String _clampNesting(String line) {
  // 引用：逐字符吃 `>`（允许前导空格），超过上限就不再补 `>`。
  int i = 0;
  int depth = 0;
  while (i < line.length) {
    int j = i;
    while (j < line.length && line[j] == ' ') {
      j++;
    }
    if (j < line.length && line[j] == '>') {
      depth++;
      i = j + 1;
      continue;
    }
    break;
  }
  if (depth <= kReadmeMaxNesting) {
    return line;
  }
  final String rest = line.substring(i).trimLeft();
  final String prefix = '> ' * kReadmeMaxNesting;
  return '$prefix$rest';
}

/// 超长行按字符断行（只在不破坏行内语法的空白 / 标点处断）。
String _wrapLongLine(String line) {
  if (line.length <= kReadmeMaxLineChars) {
    return line;
  }
  final StringBuffer out = StringBuffer();
  int start = 0;
  while (line.length - start > kReadmeMaxLineChars) {
    final int limit = start + kReadmeMaxLineChars;
    int cut = -1;
    for (int k = limit; k > start + kReadmeMaxLineChars ~/ 2; k--) {
      final String c = line[k - 1];
      if (c == ' ' || c == '\t') {
        cut = k;
        break;
      }
    }
    if (cut <= 0) {
      cut = limit;
    }
    out.writeln(line.substring(start, cut).trimRight());
    start = cut;
  }
  out.write(line.substring(start));
  return out.toString();
}

/// 超长标题截断到 [kReadmeMaxHeadingChars]（保留 `#` 前缀）。
String _clampHeading(String line) {
  final String probe = line.trimLeft();
  if (!probe.startsWith('#')) {
    return line;
  }
  int hashes = 0;
  while (hashes < probe.length && probe[hashes] == '#') {
    hashes++;
  }
  if (hashes > 6 || hashes == probe.length) {
    return line;
  }
  if (probe.length <= kReadmeMaxHeadingChars) {
    return line;
  }
  final String lead = line.substring(0, line.length - probe.length);
  return '$lead${probe.substring(0, kReadmeMaxHeadingChars)}…';
}

/// 截断点：优先落在行边界，其次落在空白 / 标点，最后才硬切。
int _safeCut(String md, int limit) {
  final int lineCut = md.lastIndexOf('\n', limit);
  if (lineCut > 0) {
    return lineCut;
  }
  const String stops = ' \t，。；：、！？）】」';
  for (int k = limit; k > 0 && k > limit - 64; k--) {
    if (stops.contains(md[k - 1])) {
      return k;
    }
  }
  return limit;
}

/// 在 `head` 末尾补上未闭合的围栏（切点落在围栏内时必须闭合）。
String _closeOpenFence(String head) {
  final List<_Chunk> chunks = _chunkByFence(head);
  for (final _Chunk chunk in chunks) {
    final String? closing = chunk.unclosedFence;
    if (closing != null) {
      return '$head\n$closing';
    }
  }
  return head;
}

/// 净化 Markdown 并返回结构化结果（`ReadmeView` 用这个）。
ReadmeSanitizeResult sanitizeReadme(
  String source, {
  int maxChars = 24000,
  bool keepImages = true,
  bool keepBadges = false,
  int maxImages = 40,
}) {
  final int totalChars = source.length;
  try {
    return _sanitize(
      source,
      maxChars: maxChars,
      keepImages: keepImages,
      keepBadges: keepBadges,
      maxImages: maxImages,
      totalChars: totalChars,
    );
  } catch (_) {
    // 兜底：纯文本前 maxChars 个字符（绝不把异常抛到 build 里变成红屏）。
    final int limit =
        maxChars <= 0 ? 0 : (maxChars < totalChars ? maxChars : totalChars);
    final String plain = limit <= 0 ? '' : source.substring(0, limit);
    return (
      md: plain,
      truncated: limit < totalChars,
      keptChars: plain.length,
      totalChars: totalChars,
    );
  }
}

ReadmeSanitizeResult _sanitize(
  String source, {
  required int maxChars,
  required bool keepImages,
  required bool keepBadges,
  required int maxImages,
  required int totalChars,
}) {
  final int limit = maxChars <= 0 ? 0 : maxChars;
  bool truncated = false;
  String src = source;
  // 0) 快速熔断：1MB 级输入不做全量正则扫描。
  final int hard = limit > 0 && limit < (1 << 29) ? limit * 4 : totalChars;
  if (src.length > hard) {
    src = src.substring(0, hard);
    truncated = true;
  }

  final List<String> kept = <String>[];
  int images = 0;

  for (final _Chunk chunk in _chunkByFence(src)) {
    if (chunk.code) {
      // 代码块内部原样保留（代码里的 `<div>`、`![]`、注释都不该被改）。
      kept.addAll(chunk.lines);
      final String? closing = chunk.unclosedFence;
      if (closing != null) {
        kept.add(closing); // 未闭合围栏：自动闭合，后续净化不再失效
      }
      continue;
    }
    final String prose = _cleanProseChunk(chunk.lines.join('\n'));
    for (final String rawLine in prose.split('\n')) {
      final String line = rawLine.trimRight();
      String work = line;
      // HTML 内嵌图 → Markdown 图（alt 从 src 的文件名兜底）。
      if (work.contains('<')) {
        work = work.replaceAllMapped(_htmlImage, (Match m) {
          final String imgSrc = m.group(1)?.trim() ?? '';
          if (imgSrc.isEmpty) {
            return '';
          }
          final String name = imgSrc.split('/').last;
          return '![$name]($imgSrc)';
        });
      }
      final String bare = work.trim();
      if (bare.isEmpty) {
        kept.add('');
        continue;
      }
      if (!keepBadges && isBadgeRowLine(bare)) {
        continue;
      }
      if (work.contains('![')) {
        work = work.replaceAllMapped(_image, (Match m) {
          final String alt = m.group(1)?.trim() ?? '';
          final String url = m.group(2)?.trim() ?? '';
          if (keepImages && url.isNotEmpty && images < maxImages) {
            images++;
            return m.group(0) ?? '';
          }
          return alt.isEmpty
              ? _t('readmeImageOmitted')
              : _t('readmeImageAlt', {'alt': alt});
        });
      }
      if (work.contains('<')) {
        work = stripHtmlOutsideCode(work);
      }
      work = _clampNesting(work);
      work = _wrapLongLine(work);
      work = _clampHeading(work);
      kept.add(work.trimRight());
    }
  }

  // 压缩连续空行。
  final List<String> out = <String>[];
  int blanks = 0;
  for (final String line in kept) {
    if (line.trim().isEmpty) {
      blanks++;
      if (blanks > 1) {
        continue;
      }
    } else {
      blanks = 0;
    }
    out.add(line);
  }
  String md = out.join('\n').trim();

  if (limit <= 0) {
    return (
      md: '',
      truncated: md.isNotEmpty,
      keptChars: 0,
      totalChars: totalChars
    );
  }
  if (md.length <= limit) {
    // 熔断截断也要如实告知：正文可能不完整。
    return (
      md: md,
      truncated: truncated,
      keptChars: md.length,
      totalChars: totalChars,
    );
  }
  truncated = true;
  final int cut = _safeCut(md, limit);
  md = md.substring(0, cut).trimRight();
  // 切点落在代码围栏内 → 补关闭围栏（否则后续说明会被吞进代码块）。
  md = _closeOpenFence(md);
  return (
    md: md,
    truncated: truncated,
    keptChars: md.length,
    totalChars: totalChars,
  );
}

/// 把 README 原文切成「Markdown 文本块 / HTML 图片块」两类段落（围栏感知）。
///
/// 为什么要先切：`<div align="center">` + 多张 `<img width="250">` 是 README
/// 最常见的排版，而净化会把 `<img>` 拍平成 `![]()` —— **宽度与并排关系随之
/// 丢失**。这里在**净化之前**把"纯 `<img>` 行"整段摘成
/// [ReadmeBlock.images]，其余文本照常交给 [sanitizeReadme]。
///
/// 三条纪律：
/// 1. 围栏内（代码块）原样保留，绝不当图片行切出来；
/// 2. 容器行（`<p align="center">` / `</div>` / `<br>`）不进正文，只用来
///    记住后续图片块是否居中（栈按开闭标签配对，乱序也不会崩）；
/// 3. 多行注释（`<!-- … -->`）整段跳过，不让注释里的 `<img>` 变成图。
List<ReadmeBlock> splitReadmeBlocks(String source) {
  final List<ReadmeBlock> blocks = <ReadmeBlock>[];
  final List<String> md = <String>[];
  final List<bool> centerStack = <bool>[];
  List<ReadmeHtmlImage>? images;
  bool center = false;
  bool inComment = false;

  void flushImages() {
    final List<ReadmeHtmlImage>? list = images;
    if (list != null && list.isNotEmpty) {
      blocks.add(ReadmeBlock.images(list, center: center));
    }
    images = null;
    center = false;
  }

  void flushMd() {
    if (md.isEmpty) {
      return;
    }
    final String text = md.join('\n');
    md.clear();
    if (text.trim().isEmpty) {
      return; // 纯空白块：不产段（否则渲染层会多出一个空 `MarkdownBody`）
    }
    blocks.add(ReadmeBlock.markdown(text));
  }

  for (final _Chunk chunk in _chunkByFence(source)) {
    if (chunk.code) {
      flushImages();
      md.addAll(chunk.lines);
      final String? closing = chunk.unclosedFence;
      if (closing != null) {
        md.add(closing); // 未闭合围栏自动闭合（与净化管线同口径）
      }
      continue;
    }
    for (final String rawLine in chunk.lines.join('\n').split('\n')) {
      final String line = rawLine.trim();
      if (inComment) {
        if (line.contains('-->')) {
          inComment = false;
        }
        continue;
      }
      if (line.contains('<!--') && !line.contains('-->')) {
        inComment = true;
        continue;
      }
      if (line.isEmpty) {
        flushImages();
        md.add('');
        continue;
      }
      if (isReadmeHtmlImageLine(line)) {
        final List<ReadmeHtmlImage> parsed = parseReadmeHtmlImages(line);
        if (parsed.isEmpty) {
          continue;
        }
        flushMd();
        images ??= <ReadmeHtmlImage>[];
        center =
            center || centerStack.contains(true) || readmeRequestsCenter(line);
        images!.addAll(parsed);
        continue;
      }
      if (isReadmeHtmlWrapperLine(line)) {
        // 容器行：不进正文（净化也会剥掉），但要记住它是否要求居中。
        final ({String name, bool closing})? tag = readmeWrapperTag(line);
        if (tag != null) {
          if (tag.closing) {
            if (centerStack.isNotEmpty) {
              centerStack.removeLast();
            }
          } else {
            centerStack.add(readmeRequestsCenter(line));
          }
        }
        continue;
      }
      flushImages();
      md.add(rawLine.trimRight());
    }
  }
  flushImages();
  flushMd();
  return blocks;
}

/// 把原文净化成"手机友好"的 Markdown（兼容旧签名的字符串版）。
///
/// 规则（顺序很重要）：
/// 1. 去掉 HTML 注释（含跨行）与危险元素块；
/// 2. `<img src=x>` → `![x](x)`（否则图片永远加载不出来）；
/// 3. 徽章行整行删除（**仅** [keepBadges] 为 false 时）；
/// 4. 图片：`keepImages` 为 true 时保留语法（由渲染层真正取图），
///    超过 [maxImages] 张后的多余图片退化为 `（图：alt）`；
/// 5. 去掉已知 HTML 标签，其余 `<` 转义；未知标签不做"删内容"；
/// 6. 连续空行压成一行；
/// 7. 超长截断（围栏感知）并补一行说明。
String simplifyReadme(
  String source, {
  int maxChars = 24000,
  bool keepImages = true,
  bool keepBadges = false,
  int maxImages = 40,
}) {
  final ReadmeSanitizeResult result = sanitizeReadme(
    source,
    maxChars: maxChars,
    keepImages: keepImages,
    keepBadges: keepBadges,
    maxImages: maxImages,
  );
  if (!result.truncated) {
    return result.md;
  }
  return '${result.md}\n\n---\n\n${_t('readmeTruncated')}';
}

/// 在**块边界**（空行 / 围栏外）折叠长文本：绝不切在语法中间。
///
/// 旧实现是 `body.substring(0, 1200) + '…'` 的字符硬切 —— 会把代码围栏、
/// 链接、表格切成残缺语法，产物再过一次净化会把后面的大段内容吞掉。
String foldReadme(String md, {int maxChars = 1200}) {
  if (maxChars <= 0) {
    return '';
  }
  if (md.length <= maxChars) {
    return md;
  }
  final List<_Chunk> chunks = _chunkByFence(md);
  final List<String> out = <String>[];
  int length = 0;
  for (final _Chunk chunk in chunks) {
    final String text = chunk.lines.join('\n');
    if (length + text.length + 1 <= maxChars) {
      out.add(text);
      length += text.length + 1;
      continue;
    }
    // 这一块放不下了：在**块边界**收尾（绝不切在语法中间）。
    if (chunk.code) {
      // 代码块：按行收到预算内，并补上关闭围栏（否则残块会把后面全吞掉）。
      final _Fence? fence = _openFence(chunk.lines.first.trim());
      final List<String> kept = <String>[chunk.lines.first];
      int len = chunk.lines.first.length;
      for (int i = 1; i < chunk.lines.length; i++) {
        final String line = chunk.lines[i];
        if (i > 1 && length + len + line.length + 1 > maxChars) {
          break;
        }
        kept.add(line);
        len += line.length + 1;
      }
      if (fence != null) {
        kept.add(fence.text);
      }
      out.add(kept.join('\n'));
    } else if (out.isEmpty) {
      // 第一块就超长（单段长文）：按安全的字符边界切。
      out.add(text.substring(0, _safeCut(text, maxChars)).trimRight());
    }
    break;
  }
  String folded = out.join('\n').trimRight();
  folded = _closeOpenFence(folded);
  return '$folded…';
}
