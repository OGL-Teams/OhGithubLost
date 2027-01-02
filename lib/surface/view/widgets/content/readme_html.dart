/// L3 展示级 · README 内 HTML 图片（`<img src width>`）的**纯函数**解析。
///
/// ## 为什么单独一个文件
/// GitHub README 里最常见的排版是：
///
/// ```html
/// <div align="center">
///   <img src="docs/images/a.png" width="250">
///   <img src="docs/images/b.png" width="250">
/// </div>
/// ```
///
/// 净化管线会把 `<img>` 拍平成 `![]()`（否则图永远加载不出来），但**宽度与
/// 并排关系一起丢了** —— 三张 250dp 的截图各自按整屏宽铺开，README 立刻变成
/// 一条长卷。因此渲染层在净化**之前**把这类"纯图片行"整段摘出来
/// （[ReadmeBlock]），交给渲染层用 `Wrap` 按 `width` 摆；本文件只做字符串
/// 解析（无 Widget、无 I/O，可离线单测）。
///
/// 解析纪律：
/// - 只认显式 `<img …>`，属性解析失败（缺 `src`）的标签直接丢弃，不崩；
/// - `width="99999"` 这类畸形值钳到 [kReadmeMaxHtmlImageSize]（否则一行撑成
///   几屏宽）；
/// - `max-width` / `data-width` 之类的**复合属性名不算 `width`**（负向后顾）。
library;

/// HTML `width` / `height` 的上限（dp）。
const double kReadmeMaxHtmlImageSize = 4096;

/// HTML `width` / `height` 的下限（dp）。
const double kReadmeMinHtmlImageSize = 16;

/// 一张 HTML `<img>` 的解析结果。
class ReadmeHtmlImage {
  /// 创建。
  const ReadmeHtmlImage({
    required this.src,
    this.alt = '',
    this.width,
    this.widthFraction,
    this.height,
  });

  /// 原始 `src`（仓库内相对路径或绝对地址；解析在渲染层按 `imageBase` 做）。
  final String src;

  /// `alt`（可能为空：调用方再用文件名兜底）。
  final String alt;

  /// 固定宽度（逻辑 dp，来自 `width="250"` / `width="250px"`）。
  final double? width;

  /// 百分比宽度（0..1，来自 `width="60%"`）；由布局按可用宽度换算。
  final double? widthFraction;

  /// 固定高度（逻辑 dp，来自 `height="200"`）。
  final double? height;
}

/// README 的一个排版块：Markdown 文本，或一组可并排的 HTML 图片。
class ReadmeBlock {
  /// Markdown 文本块（交给净化管线 + `MarkdownBody`）。
  const ReadmeBlock.markdown(String this.markdown)
      : images = null,
        center = false;

  /// HTML 图片块（`<p align="center">` + 多张 `<img width>` 这类）。
  const ReadmeBlock.images(this.images, {this.center = false})
      : markdown = null;

  /// Markdown 原文；图片块为 `null`。
  final String? markdown;

  /// 图片列表；文本块为 `null`。
  final List<ReadmeHtmlImage>? images;

  /// 是否要求居中（`<div align="center">` / `<p align="center">` / `<center>`）。
  final bool center;
}

/// `<img …>` 整体。
final RegExp _imgTag = RegExp(r'<img\b[^>]*>', caseSensitive: false);

/// 属性名**前面不能是标识符字符或 `-`**：`max-width="600"` 不算 `width`。
final RegExp _attrSrc = RegExp(
  r'''(?<![\w-])src\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>"']+))''',
  caseSensitive: false,
);
final RegExp _attrAlt = RegExp(
  r'''(?<![\w-])alt\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>"']+))''',
  caseSensitive: false,
);
final RegExp _attrWidth = RegExp(
  r'''(?<![\w-])width\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>"']+))''',
  caseSensitive: false,
);
final RegExp _attrHeight = RegExp(
  r'''(?<![\w-])height\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>"']+))''',
  caseSensitive: false,
);

/// 允许出现在"纯图片行"里的包装标签（`<p align="center">` / `<br>` …）。
final RegExp _wrapTag = RegExp(
  r'</?(?:p|div|center|span|br|hr|figure|figcaption|picture|source)\b[^>]*>',
  caseSensitive: false,
);

/// 任意标签（用于判断"这一行有没有可见文字"）。
final RegExp _anyTag = RegExp(r'<[^>]*>');

/// 单个容器标签的形状（`<p align="center">` / `</p>`）。
final RegExp _wrapperShape =
    RegExp(r'^<\s*(/?)\s*([a-zA-Z][a-zA-Z0-9]*)[^>]*>$');

/// 居中意图（`align="center"` / `align=center` / `text-align: center` / `<center>`）。
final RegExp _centerHint = RegExp(
  r'''align\s*=\s*["']?center|text-align\s*:\s*center|<center\b''',
  caseSensitive: false,
);

/// 取一个属性的值（第 1/2/3 组依次是双引号 / 单引号 / 裸值）。
String? _attr(RegExp re, String tag) {
  final RegExpMatch? m = re.firstMatch(tag);
  if (m == null) {
    return null;
  }
  return m.group(1) ?? m.group(2) ?? m.group(3);
}

/// 解析 `width` / `height`：支持 `250`、`250px`、`60%`。
({double? fixed, double? fraction}) _parseSize(String? raw) {
  if (raw == null) {
    return (fixed: null, fraction: null);
  }
  final String s = raw.trim().toLowerCase();
  if (s.isEmpty) {
    return (fixed: null, fraction: null);
  }
  if (s.endsWith('%')) {
    final double? p = double.tryParse(s.substring(0, s.length - 1).trim());
    if (p == null || p <= 0) {
      return (fixed: null, fraction: null);
    }
    final double f = p / 100;
    return (fixed: null, fraction: f > 1 ? 1 : f);
  }
  final String numPart = s.endsWith('px') ? s.substring(0, s.length - 2) : s;
  final double? v = double.tryParse(numPart.trim());
  if (v == null || v <= 0) {
    return (fixed: null, fraction: null);
  }
  return (
    fixed: v > kReadmeMaxHtmlImageSize
        ? kReadmeMaxHtmlImageSize
        : (v < kReadmeMinHtmlImageSize ? kReadmeMinHtmlImageSize : v),
    fraction: null,
  );
}

/// 解析一行里的全部 `<img>` 标签（保持出现顺序）。
///
/// 缺 `src` 的标签丢弃（不抛、不产出半条记录）。
List<ReadmeHtmlImage> parseReadmeHtmlImages(String line) {
  final List<ReadmeHtmlImage> out = <ReadmeHtmlImage>[];
  if (!line.contains('<')) {
    return out;
  }
  for (final Match m in _imgTag.allMatches(line)) {
    final String tag = m.group(0) ?? '';
    final String src = (_attr(_attrSrc, tag) ?? '').trim();
    if (src.isEmpty) {
      continue;
    }
    final String alt = (_attr(_attrAlt, tag) ?? '').trim();
    final ({double? fixed, double? fraction}) w =
        _parseSize(_attr(_attrWidth, tag));
    final ({double? fixed, double? fraction}) h =
        _parseSize(_attr(_attrHeight, tag));
    out.add(ReadmeHtmlImage(
      src: src,
      alt: alt,
      width: w.fixed,
      widthFraction: w.fraction,
      height: h.fixed,
    ));
  }
  return out;
}

/// 该行是否**只**由 `<img>` 与包装标签构成（`<p align="center"><img …></p>`）。
///
/// 这些行整行交给图片块渲染（而不是净化成 `![]()`），宽度与并排关系才留得住。
bool isReadmeHtmlImageLine(String line) {
  if (!line.contains('<')) {
    return false;
  }
  if (!_imgTag.hasMatch(line)) {
    return false;
  }
  final String rest =
      line.replaceAll(_imgTag, '').replaceAll(_wrapTag, '').trim();
  return rest.isEmpty;
}

/// 该行是否只有 HTML 标签、没有可见文字（容器行 / 换行行）。
bool isReadmeHtmlWrapperLine(String line) {
  if (!line.contains('<')) {
    return false;
  }
  return line.replaceAll(_anyTag, '').trim().isEmpty;
}

/// 该行是否要求居中。
bool readmeRequestsCenter(String line) => _centerHint.hasMatch(line);

/// 容器行解析：`</p>` → `(name: 'p', closing: true)`；非单个标签行 → `null`。
({String name, bool closing})? readmeWrapperTag(String line) {
  final RegExpMatch? m = _wrapperShape.firstMatch(line);
  if (m == null) {
    return null;
  }
  return (name: (m.group(2) ?? '').toLowerCase(), closing: m.group(1) == '/');
}
