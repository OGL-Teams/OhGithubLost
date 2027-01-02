/// L3 展示级 · README / Markdown 渲染（离线安全 + 排版直接取自主题）。
///
/// ## 为什么先做一次"净化"
/// 直接把 GitHub 的 Markdown 丢给渲染器在真机上会踩三个坑：
/// 1. 大量 HTML 包裹（`<div align="center">`、`<p>`…）在移动端没有意义；
/// 2. 巨型 README（几万字符）一次构建上万个 Widget，滚动直接掉帧；
/// 3. 图片既有相对路径（`docs/a.png`）也有第三方绝对地址。
///
/// 净化管线在 `readme_sanitize.dart`（纯函数，可离线单测）；本文件只负责
/// Widget 层：记忆化净化结果、主题排版、链接 / 图片回调。
///
/// ## 链接与图片为什么必须给基址
/// README 里 `](LICENSE)`、`![](docs/a.png)` 这类写法是**相对**的。
/// 相对 URI 没有 scheme，系统浏览器打不开（表现为"点了没反应"），
/// `Image.network` 也无从下手。因此这里统一用 [ReadmeView.linkBase]
/// （GitHub `blob` 基址）与 [ReadmeView.imageBase]（`raw` 基址）解析成绝对地址。
///
/// ## 图片渲染（v29 · 图片专项）
/// 1. **HTML `<img width="250">`**：`<div align="center">` + 多张这种图是 README
///    最常见的排版。净化会把 `<img>` 拍平成 `![]()`（宽度与并排关系随之丢失），
///    所以这里**先**用 [splitReadmeBlocks] 把"纯 `<img>` 行"整段摘出来，
///    交给 [ReadmeImageRow]（`Wrap`）按 `width` 摆；其余文本照常净化 + 渲染；
/// 2. **相对路径**：一律走既有的 `imageBase` / `imageProxyPrefix` /
///    `imageLoader` 三件套（[ReadmeView] 的既有机制），本文件只把它算成
///    [ReadmeImageSource]（`api` 取字节 / `network` 直连或代理）；
/// 3. **加载 / 失败 / 全屏**：[ReadmeImage] 给骨架占位、失败占位（点重试）、
///    点图全屏（`InteractiveViewer` + `OgLSharedElement` 元素共享）。
///
/// ## 鲁棒性要点（v29）
/// - 所有"能崩溃 / 能卡死 / 能 OOM"的路径都被前置挡掉：畸形 percent-encoding
///   不抛、未闭合围栏自动闭合后照常净化、超长输入先熔断、徽章行线性判定；
/// - 截断说明**不混进 Markdown 文本**，而是独立 Widget（不会被代码块吞掉）；
/// - 图片一律带 `cacheWidth`（按显示宽度算，上限 2048 / 全屏 3072）。
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../../../core/i18n/og_l_i18n.dart';
import '../../theme.dart';
import '../../tokens/og_l_font.dart';
import '../../tokens/og_l_radius.dart';
import '../../tokens/og_l_space.dart';
import 'readme_html.dart';
import 'readme_image.dart';
import 'readme_links.dart';
import 'readme_sanitize.dart';

export 'readme_html.dart';
export 'readme_image.dart';
export 'readme_links.dart';
export 'readme_sanitize.dart';

/// 取 `common` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'common', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 去掉文案里的 Markdown 强调标记（`_README 过长…_` → 纯文本）。
///
/// 这些文案是历史写成 Markdown 斜体的；现在截断说明由独立 `Text` 渲染，
/// 不剥掉就会把下划线原样显示给用户。**不改文案值本身**（i18n 键不动）。
String _plainNote(String text) {
  String s = text.trim();
  while (s.length > 1 && (s.startsWith('_') || s.startsWith('*'))) {
    s = s.substring(1);
  }
  while (s.length > 1 && (s.endsWith('_') || s.endsWith('*'))) {
    s = s.substring(0, s.length - 1);
  }
  return s.trim();
}

/// Markdown 视图：净化 + 主题排版 + 链接/图片回调。
///
/// 有状态：净化结果按入参记忆化，父级重建（主题 / `MediaQuery` 变化）时
/// 不再重跑整条管线（24k 文本重跑一次是实打实的开销）。
class ReadmeView extends StatefulWidget {
  /// 清空进程内的 README 图片字节缓存（切账号 / 清缓存时调用）。
  ///
  /// ★ v29 2批A B1：字节缓存键不含账号，必须靠这里的世代自增整批失效，
  /// 否则切号后 B 账号能在 README 里看到 A 账号私有仓库的图片。
  static void clearImageCaches() => ReadmeImageCache.clear();

  /// 创建视图。
  const ReadmeView({
    required this.markdown,
    this.onOpenLink,
    this.linkBase,
    this.imageBase,
    this.maxChars = 24000,
    this.loadImages = true,
    this.maxImages = 40,
    this.imageLoader,
    this.imageProxyPrefix,
    this.externalImageProxyPrefix,
    this.imageHeaders,
    this.onInvalidLink,
    this.onOpenImage,
    super.key,
  });

  /// 原文（Markdown）。
  final String markdown;

  /// 链接点击（收到已解析的绝对 URL）。
  final void Function(Uri url)? onOpenLink;

  /// 链接基址（例如 `https://github.com/o/r/blob/main/`，必须以 `/` 结尾）。
  final Uri? linkBase;

  /// 图片基址（例如 `https://raw.githubusercontent.com/o/r/main/`）。
  final Uri? imageBase;

  /// 图片**加速前缀**（非空 = 仓库内图片走 `前缀 + raw 地址`）。
  ///
  /// 为什么不直接用 Contents API：`.imageLoader` 那条路会消耗 API 配额
  /// （认证后 5000 次/小时），而一次 README 就可能要几十张图；`raw` 端点
  /// 则不限流。因此**自定义通道 + 公开仓库**（或私有仓库且用户已知情接受）
  /// 时改走 raw + 代理。
  ///
  /// 私有仓库走这条路**必须带令牌**：`raw` 没有签名机制，匿名访问是 404；
  /// 通道会原样转发 `Authorization`，所以由调用方通过 [imageHeaders] 提供
  /// 认证头（`Image.network` 支持 headers）。拿不到令牌时调用方不该启用
  /// [imageProxyPrefix]，退回 `imageLoader`（API 取字节）。
  final String? imageProxyPrefix;

  /// README **外链图片**（第三方图床，绝对 http/https 地址）的加速前缀。
  ///
  /// 由 `OgLAccelScope.readmeExternalImage` 控制（默认关）。开启后走
  /// `前缀 + 原址` 这一项，无降级无兜底；第三方会看到你正在读哪个仓库
  /// 引用了哪些外链，因此设置页有「易泄露」警示。
  final String? externalImageProxyPrefix;

  /// 加速图片的**认证头**（`Future`：令牌要读一次安全保险库）。
  ///
  /// 仅"私有仓库 + 已启用加速"时非空 —— 那时 raw 必须带令牌，否则必然 404。
  /// 为 `null` 或解析成空 map 时不带任何头（公开仓库的常态）。
  final Future<Map<String, String>>? imageHeaders;

  /// 截断阈值（字符数）。
  final int maxChars;

  /// 是否真正加载图片（关闭则退化为 `（图：alt）` 文本）。
  final bool loadImages;

  /// 单次最多加载的图片数（防巨型 README 拖垮滚动）。
  final int maxImages;

  /// 图片字节加载器（**走 API**）。
  ///
  /// 参数是**仓库内相对路径**，返回字节后交给 `Image.memory`。
  /// 这样图片不经过 `raw.githubusercontent.com`，避开 DNS 污染；
  /// 为 `null` 时只认绝对地址（http/https）。
  final Future<Uint8List?> Function(String path)? imageLoader;

  /// 链接无法解析时的提示回调（由页面接 OgLNotifier——view 不依赖控制器）。
  final void Function(String message)? onInvalidLink;

  /// 点图看全屏（**页面层注入**：`view/**` 不得调 `Navigator`，见 surface R3）。
  ///
  /// 页面接线：`onOpenImage: (ctx, source, alt, tag) =>
  /// showReadmeImageViewer(ctx, source: source, alt: alt, heroTag: tag)`；
  /// 为 `null` 时图片不可点（不导航）。
  final ReadmeImageOpenCallback? onOpenImage;

  @override
  State<ReadmeView> createState() => _ReadmeViewState();
}

/// 一段排版内容：净化后的 Markdown，或一组按 `width` 并排的 HTML 图片。
class _ReadmeSegment {
  const _ReadmeSegment.md(ReadmeSanitizeResult this.result)
      : images = null,
        center = false,
        omitted = 0;

  const _ReadmeSegment.images(
    List<ReadmeHtmlImage> this.images, {
    required this.center,
    required this.omitted,
  }) : result = null;

  /// 文本段（净化结果）。
  final ReadmeSanitizeResult? result;

  /// 图片段（`<img>` 解析结果）。
  final List<ReadmeHtmlImage>? images;

  /// 是否居中。
  final bool center;

  /// 因超过 [ReadmeView.maxImages] 被省略的张数。
  final int omitted;
}

class _ReadmeViewState extends State<ReadmeView> {
  /// 视图身份（静态自增）：同一页面可能同时挂着多个 `ReadmeView`（README 面板
  /// + 文件预览），tag 必须跨实例互不相同。
  static int _nextViewId = 0;
  late final int _viewId = _nextViewId++;

  late List<_ReadmeSegment> _segments;
  late bool _truncated;

  @override
  void initState() {
    super.initState();
    _rebuild();
  }

  @override
  void didUpdateWidget(ReadmeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.markdown != widget.markdown ||
        oldWidget.maxChars != widget.maxChars ||
        oldWidget.loadImages != widget.loadImages ||
        oldWidget.maxImages != widget.maxImages) {
      _rebuild();
    }
  }

  /// 切块 → 净化（文本段）/ 配额裁剪（图片段）。
  ///
  /// 字符预算与图片配额**跨段累计**：原文是一整篇 README，分块只是渲染层的
  /// 组织方式，不改变"单次最多 maxChars 字 / maxImages 张图"的口径。
  void _rebuild() {
    final List<_ReadmeSegment> segments = <_ReadmeSegment>[];
    int budget = widget.maxChars;
    int imagesLeft = widget.maxImages;
    bool truncated = false;
    for (final ReadmeBlock block in splitReadmeBlocks(widget.markdown)) {
      if (truncated) {
        break;
      }
      final List<ReadmeHtmlImage>? imgs = block.images;
      if (imgs != null) {
        final List<ReadmeHtmlImage> kept = <ReadmeHtmlImage>[];
        for (final ReadmeHtmlImage img in imgs) {
          if (imagesLeft <= 0) {
            break;
          }
          imagesLeft--;
          kept.add(img);
        }
        segments.add(_ReadmeSegment.images(
          kept,
          center: block.center,
          omitted: imgs.length - kept.length,
        ));
        continue;
      }
      final String md = block.markdown ?? '';
      if (md.trim().isEmpty) {
        continue;
      }
      final ReadmeSanitizeResult result = sanitizeReadme(
        md,
        maxChars: budget,
        keepImages: widget.loadImages,
        maxImages: imagesLeft,
      );
      budget -= result.md.length;
      imagesLeft -= _kMarkdownImage.allMatches(result.md).length;
      segments.add(_ReadmeSegment.md(result));
      if (result.truncated) {
        truncated = true;
      }
    }
    _segments = segments;
    _truncated = truncated;
  }

  /// Markdown 图片语法计数（用于跨段累计配额）。
  static final RegExp _kMarkdownImage = RegExp(r'!\[');

  void _handleTapLink(String text, String? href, String title) {
    final void Function(Uri url)? open = widget.onOpenLink;
    if (href == null) {
      widget.onInvalidLink?.call(_t('linkInvalid'));
      return;
    }
    final Uri? uri = resolveReadmeUri(href, base: widget.linkBase);
    if (uri == null || open == null) {
      // 打不开时**可见地**告诉用户，而不是点了没反应。
      // 走统一提示通道（样式 / 时长 / 语气全局一致）。
      widget.onInvalidLink?.call(_t('linkInvalid'));
      return;
    }
    open(uri);
  }

  /// 共享元素 tag：视图 id + **段序号** + 段内序号。
  ///
  /// 为什么不用一个全局自增序号：`MarkdownBody` 的 `imageBuilder` 是在**它自己**
  /// 的 build 里被调用的（晚于本视图的 build），全局序号会随重建顺序漂移，
  /// 极端情况下两张图撞同一个 tag（Hero 会断言）。按段 + 段内计数则天然唯一：
  /// 同一段里第 k 张图永远是同一个 tag。
  String _imageTag(int segment, int index) =>
      'ogl-readme-img:$_viewId:$segment:$index';

  /// 把图片地址算成取图方式（沿用既有三件套：加速前缀 / API 字节 / 直连）。
  ///
  /// 三条路与 v28 完全一致，只是现在**两种图片入口共用它**（Markdown 图与
  /// HTML `<img>`）—— 免得两处各写一套、行为漂移。
  ReadmeImageSource? _sourceOf(Uri uri) {
    final Uri? imgBase = widget.loadImages ? widget.imageBase : null;
    final Future<Uint8List?> Function(String path)? loader =
        widget.loadImages ? widget.imageLoader : null;
    // ① 加速路径：**自定义通道 + 公开仓库**（或私有仓库且用户已知情接受）
    //    时，仓库内图片走 **raw + 代理**（raw 不限流；API 认证后也只 5000 次/小时）。
    //    私有仓库的 raw 必须带令牌：令牌由 [imageHeaders] 给出，通道原样转发。
    final String proxy = widget.imageProxyPrefix ?? '';
    if (proxy.isNotEmpty && !uri.hasScheme) {
      final Uri? raw = resolveReadmeImageUri(uri.toString(), base: imgBase);
      if (raw != null) {
        return ReadmeImageSource.network(
          Uri.parse('$proxy$raw'),
          headers: widget.imageHeaders,
        );
      }
    }
    // ② 仓库内相对路径 → 走 API 取字节（私有仓库唯一可行；也不碰 raw 域名）。
    if (!uri.hasScheme && loader != null) {
      final String path = repoRelativePathOf(uri);
      if (path.isNotEmpty) {
        return ReadmeImageSource.api(
          path: path,
          // 缓存作用域 = 该仓库+分支的基址，防止跨仓库串图。
          scope: imgBase?.toString() ?? '',
          loader: loader,
        );
      }
    }
    // ③ 绝对 http/https（第三方图床）→ 直连，或按独立开关走通道。
    final Uri? target = uri.hasScheme
        ? resolveReadmeImageUri(uri.toString())
        : resolveReadmeImageUri(uri.toString(), base: imgBase);
    if (target == null) {
      return null;
    }
    final String externalProxy = widget.externalImageProxyPrefix ?? '';
    final Uri finalUrl = (uri.hasScheme &&
            externalProxy.isNotEmpty &&
            !target.toString().startsWith(externalProxy))
        ? Uri.parse('$externalProxy$target')
        : target;
    return ReadmeImageSource.network(finalUrl);
  }

  /// Markdown 图：`![alt](src)`。
  Widget _markdownImage(
    Uri uri,
    String? alt,
    TextStyle fallback,
    String tag,
  ) {
    final String label =
        (alt == null || alt.trim().isEmpty) ? _lastSegment(uri) : alt.trim();
    final ReadmeImageSource? source = _sourceOf(uri);
    if (source == null) {
      return Text(_t('readmeImageAlt', {'alt': label}), style: fallback);
    }
    return ReadmeImage(
      source: source,
      alt: label,
      fallbackStyle: fallback,
      heroTag: tag,
      onOpen: widget.onOpenImage,
    );
  }

  /// HTML 图片段：按 `width` 并排（`Wrap`），解析不了就退化为 alt 文案。
  Widget _imageRow(_ReadmeSegment segment, TextStyle fallback, int segIndex) {
    final List<ReadmeHtmlImage> imgs =
        segment.images ?? const <ReadmeHtmlImage>[];
    final List<ReadmeImageSlot> slots = <ReadmeImageSlot>[];
    int k = 0;
    for (final ReadmeHtmlImage img in imgs) {
      final String label =
          img.alt.isNotEmpty ? img.alt : _fileNameOfSrc(img.src);
      ReadmeImageSource? source;
      if (widget.loadImages) {
        final Uri? uri = Uri.tryParse(img.src);
        source = uri == null ? null : _sourceOf(uri);
      }
      slots.add(ReadmeImageSlot(
        source: source,
        alt: label,
        fallbackStyle: fallback,
        width: img.width,
        // `height` 忽略：按图片自身比例显示，避免并排图被压扁。
        widthFraction: img.widthFraction,
        heroTag: source == null ? null : _imageTag(segIndex, k++),
        onOpen: widget.onOpenImage,
      ));
    }
    final Widget row = ReadmeImageRow(
      slots: slots,
      center: segment.center,
      onOpen: widget.onOpenImage,
    );
    final int omitted = segment.omitted;
    if (omitted <= 0) {
      return row;
    }
    return Column(
      crossAxisAlignment:
          segment.center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        row,
        Text(_t('readmeImageOmitted'), style: fallback),
      ],
    );
  }

  Widget _markdownBody(
    String data,
    MarkdownStyleSheet sheet,
    TextStyle fallback,
    int segIndex,
  ) {
    int k = 0;
    return MarkdownBody(
      data: data,
      selectable: true,
      shrinkWrap: true,
      onTapLink: _handleTapLink,
      // 说明：`imageBuilder` 在当前 flutter_markdown 版本已标记 deprecated，
      // 但本项目**尚未迁移**到替代方案（`builders` + 自定义
      // MarkdownElementBuilder），而这里需要的是"按 URI 决定取字节还是直连"
      // 这一层钩子 —— 迁移需单独批次评估，故暂留并显式说明理由，
      // 而不是让一个无注释的 ignore 留在代码里。
      // ignore: deprecated_member_use
      imageBuilder: (Uri uri, String? title, String? alt) =>
          _markdownImage(uri, alt, fallback, _imageTag(segIndex, k++)),
      styleSheet: sheet,
    );
  }

  MarkdownStyleSheet _styleSheet(ThemeData theme) {
    final ColorScheme scheme = theme.colorScheme;
    final TextStyle body = theme.textTheme.bodyMedium ?? const TextStyle();
    final TextStyle mono = const TextStyle(fontFamily: kOglMonoFamily);
    return MarkdownStyleSheet.fromTheme(theme).copyWith(
      p: body.copyWith(height: 1.5),
      h1: theme.textTheme.headlineSmall,
      h2: theme.textTheme.titleLarge,
      h3: theme.textTheme.titleMedium,
      code: mono.copyWith(
        fontSize: OgLFont.monoMd,
        backgroundColor: scheme.surfaceContainerHighest,
      ),
      codeblockDecoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: OgLRadius.cSm,
      ),
      blockquoteDecoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: scheme.outlineVariant, width: 3),
        ),
      ),
      // 链接不止靠颜色：色觉障碍用户需要形状线索（下划线）。
      a: TextStyle(
        color: scheme.primary,
        decoration: TextDecoration.underline,
      ),
      img: body,
      listBullet: body,
      blockSpacing: 12,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextStyle body = theme.textTheme.bodyMedium ?? const TextStyle();
    final TextStyle fallback = body.copyWith(color: scheme.onSurfaceVariant);
    final MarkdownStyleSheet sheet = _styleSheet(theme);

    final List<Widget> children = <Widget>[];
    for (int i = 0; i < _segments.length; i++) {
      final _ReadmeSegment segment = _segments[i];
      final ReadmeSanitizeResult? result = segment.result;
      if (result != null) {
        if (result.md.trim().isEmpty) {
          continue;
        }
        children.add(_markdownBody(result.md, sheet, fallback, i));
        continue;
      }
      children.add(_imageRow(segment, fallback, i));
    }
    if (children.isEmpty) {
      return const SizedBox.shrink();
    }
    final Widget content = children.length == 1
        ? children.first
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: children,
          );
    if (!_truncated) {
      return content;
    }
    // 截断说明**独立渲染**（不进 md 文本）：混进文本时会被代码围栏吞掉，
    // 用户还以为 README 就这么短。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        content,
        Padding(
          padding: const EdgeInsets.only(top: OgLSpace.sm),
          child: Text(
            _plainNote(_t('readmeTruncated')),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// 取 URI 文件名（不含目录）作为 alt 兜底 —— 长路径在 320dp 下占多行。
String _lastSegment(Uri uri) {
  final List<String> segments = uri.pathSegments;
  for (int i = segments.length - 1; i >= 0; i--) {
    if (segments[i].isNotEmpty) {
      return segments[i];
    }
  }
  return uri.path;
}

/// 取 `src` 的文件名（去查询串与锚点）作为 alt 兜底。
String _fileNameOfSrc(String src) {
  final String path = src.split('#').first.split('?').first;
  final int slash = path.lastIndexOf('/');
  final String name = slash < 0 ? path : path.substring(slash + 1);
  final String decoded;
  try {
    decoded = Uri.decodeComponent(name);
  } catch (_) {
    return name.isEmpty ? src : name; // 畸形 % 序列：原样用，绝不抛
  }
  return decoded.isEmpty ? src : decoded;
}
