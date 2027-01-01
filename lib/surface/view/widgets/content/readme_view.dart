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
/// ## 鲁棒性要点（v29）
/// - 所有"能崩溃 / 能卡死 / 能 OOM"的路径都被前置挡掉：畸形 percent-encoding
///   不抛、未闭合围栏自动闭合后照常净化、超长输入先熔断、徽章行线性判定；
/// - 截断说明**不混进 Markdown 文本**，而是独立 Widget（不会被代码块吞掉）；
/// - `Image.network` 一律带 `cacheWidth`（上限 2048），外链大图不再全尺寸解码。
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../../../core/i18n/og_l_i18n.dart';
import '../../async/progress_ring.dart';
import '../../theme.dart';
import '../../tokens/og_l_font.dart';
import '../../tokens/og_l_radius.dart';
import '../../tokens/og_l_space.dart';
import 'readme_links.dart';
import 'readme_sanitize.dart';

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
  static void clearImageCaches() => _ReadmeImage.clearCaches();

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

  @override
  State<ReadmeView> createState() => _ReadmeViewState();
}

class _ReadmeViewState extends State<ReadmeView> {
  late ReadmeSanitizeResult _result;

  @override
  void initState() {
    super.initState();
    _result = _sanitizeNow();
  }

  @override
  void didUpdateWidget(ReadmeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.markdown != widget.markdown ||
        oldWidget.maxChars != widget.maxChars ||
        oldWidget.loadImages != widget.loadImages ||
        oldWidget.maxImages != widget.maxImages) {
      _result = _sanitizeNow();
    }
  }

  ReadmeSanitizeResult _sanitizeNow() => sanitizeReadme(
        widget.markdown,
        maxChars: widget.maxChars,
        keepImages: widget.loadImages,
        maxImages: widget.maxImages,
      );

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

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool loadImages = widget.loadImages;
    final Uri? imgBase = loadImages ? widget.imageBase : null;
    final Future<Uint8List?> Function(String path)? loader =
        loadImages ? widget.imageLoader : null;
    final ReadmeSanitizeResult result = _result;
    final TextStyle body = theme.textTheme.bodyMedium ?? const TextStyle();
    final TextStyle mono = const TextStyle(fontFamily: kOglMonoFamily);

    final Widget markdown = MarkdownBody(
      data: result.md,
      selectable: true,
      shrinkWrap: true,
      onTapLink: _handleTapLink,
      // 说明：`imageBuilder` 在当前 flutter_markdown 版本已标记 deprecated，
      // 但本项目**尚未迁移**到替代方案（`builders` + 自定义
      // MarkdownElementBuilder），而这里需要的是"按 URI 决定取字节还是直连"
      // 这一层钩子 —— 迁移需单独批次评估，故暂留并显式说明理由，
      // 而不是让一个无注释的 ignore 留在代码里。
      // ignore: deprecated_member_use
      imageBuilder: (Uri uri, String? title, String? alt) {
        final String label = (alt == null || alt.trim().isEmpty)
            ? _lastSegment(uri)
            : alt.trim();
        final TextStyle fallback =
            body.copyWith(color: scheme.onSurfaceVariant);
        // ① 加速路径：**自定义通道 + 公开仓库**（或私有仓库且用户已知情接受）
        //    时，仓库内图片走 **raw + 代理**。
        //    私有仓库的 raw 必须带令牌（匿名是 404）：令牌由 [imageHeaders]
        //    以 `Authorization` 头给出（`Image.network` 支持 headers，通道会
        //    原样转发）；没有它就是取不到内容，调用方应保持 proxy 为空。
        //    比 API 取字节更好：raw 不限流（API 认证后也只有 5000 次/小时）。
        final String proxy = widget.imageProxyPrefix ?? '';
        if (proxy.isNotEmpty && !uri.hasScheme) {
          final Uri? raw = resolveReadmeImageUri(uri.toString(), base: imgBase);
          if (raw != null) {
            return _ReadmeImage.net(
              url: Uri.parse('$proxy$raw'),
              alt: label,
              fallbackStyle: fallback,
              headers: widget.imageHeaders,
            );
          }
        }
        // ② 仓库内相对路径 → 走 API 取字节（私有仓库唯一可行；也不碰 raw 域名）。
        if (!uri.hasScheme && loader != null) {
          final String path = repoRelativePathOf(uri);
          if (path.isNotEmpty) {
            return _ReadmeImage.api(
              path: path,
              // 缓存作用域 = 该仓库+分支的基址，防止跨仓库串图。
              scope: imgBase?.toString() ?? '',
              alt: label,
              fallbackStyle: fallback,
              loader: loader,
            );
          }
        }
        // ③ 绝对 http/https（第三方图床）→ 直连，或按独立开关走通道。
        final Uri? target = uri.hasScheme
            ? resolveReadmeImageUri(uri.toString())
            : resolveReadmeImageUri(uri.toString(), base: imgBase);
        if (target == null) {
          return Text(_t('readmeImageAlt', {'alt': label}), style: fallback);
        }
        final String externalProxy = widget.externalImageProxyPrefix ?? '';
        final Uri finalUrl = (uri.hasScheme &&
                externalProxy.isNotEmpty &&
                !target.toString().startsWith(externalProxy))
            ? Uri.parse('$externalProxy$target')
            : target;
        return _ReadmeImage.net(
            url: finalUrl, alt: label, fallbackStyle: fallback);
      },
      styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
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
      ),
    );

    if (!result.truncated) {
      return markdown;
    }
    // 截断说明**独立渲染**（不进 md 文本）：混进文本时会被代码围栏吞掉，
    // 用户还以为 README 就这么短。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        markdown,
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

/// README 内嵌图片：优先走 **API 字节**，第三方绝对地址才直连。
class _ReadmeImage extends StatelessWidget {
  /// 走 API：参数是仓库内相对路径。
  const _ReadmeImage.api({
    required String path,

    /// 缓存作用域（仓库 + 分支的基址）。字节缓存必须区分仓库：
    /// 只以仓库内相对路径为键时，`assets/logo.png` 这类同名文件会在
    /// 两个仓库之间命中同一份缓存，显示成另一个仓库的图且无任何提示。
    String scope = '',
    required this.alt,
    required this.fallbackStyle,
    required Future<Uint8List?> Function(String path) loader,
  })  : _path = path,
        _scope = scope,
        _url = null,
        _loader = loader,
        _headers = null;

  /// 直连：绝对 http/https 地址。
  const _ReadmeImage.net({
    required Uri url,
    required this.alt,
    required this.fallbackStyle,
    Future<Map<String, String>>? headers,
  })  : _url = url,
        _headers = headers,
        _scope = '',
        _path = null,
        _loader = null;

  final String? _path;

  /// 请求头（仅"私有仓库 + 加速"时非空：raw 必须带令牌，否则必然 404）。
  final Future<Map<String, String>>? _headers;

  /// 字节缓存的命名空间（仓库 + 分支）；直连图片为空串。
  final String _scope;

  final Uri? _url;
  final Future<Uint8List?> Function(String path)? _loader;

  /// 无障碍文本 / 失败时的替代文案。
  final String alt;

  /// 失败文案样式。
  final TextStyle fallbackStyle;

  /// 字节缓存：同一张图重复出现或重建时不再请求。
  ///
  /// 键包含 [_scope]（仓库 + 分支），否则不同仓库的同名图片会互相串用。
  /// 上限按**总字节数**（32MB）LRU 淘汰——此前只限张数（32 张），连翻
  /// 大图会把原始字节攒到上百 MB，进程级存活导致内存单调增长。
  ///
  /// Dart 的 `Map` 默认保插入序：`remove` 再 `[]=` 即"最近使用"，
  /// `keys.first` 即最旧 —— O(1)，不用每次写入都扫一遍找最小值。
  static const int _cacheMaxBytes = 32 << 20;
  static final Map<String, Uint8List> _cache = <String, Uint8List>{};
  static int _cacheBytes = 0;

  /// 缓存世代（★ v29 2批A B1）：键里带世代号 → [clearCaches] 之后所有旧键
  /// 立刻失效（切号 / 清缓存不必逐条删也能拒绝旧字节）。
  static int _cacheEpoch = 0;

  /// 清空 README 图片字节缓存与在途去重表（切账号 / 清缓存时调用）。
  static void clearCaches() {
    _cache.clear();
    _cacheBytes = 0;
    _inFlight.clear();
    _cacheEpoch++;
  }

  /// 字节缓存键：世代 + 命名空间（仓库/分支）+ 仓库内路径。
  ///
  /// 键本身不含账号 → 必须靠世代在切号时整批失效（[clearCaches]）。
  static String _keyOf(String scope, String path) =>
      '$_cacheEpoch|$scope|$path';

  static void _cachePut(String key, Uint8List bytes) {
    final Uint8List? old = _cache.remove(key);
    if (old != null) {
      _cacheBytes -= old.length;
    }
    if (bytes.length > _cacheMaxBytes) {
      return; // 单张就超预算：不缓存（照常显示，只是下次再取）
    }
    while (_cacheBytes + bytes.length > _cacheMaxBytes && _cache.isNotEmpty) {
      final String oldest = _cache.keys.first;
      _cacheBytes -= _cache.remove(oldest)?.length ?? 0;
    }
    _cache[key] = bytes;
    _cacheBytes += bytes.length;
  }

  /// 解码宽度上限：外链图此前**完全没设** `cacheWidth` → 超大图全尺寸解码
  /// （8000×8000 的 PNG 解压后 250MB）直接 OOM。上限 2048 兼顾清晰度与内存。
  static const int _maxDecodeWidth = 2048;

  static int _targetWidth(BuildContext context) {
    final double width = MediaQuery.sizeOf(context).width *
        MediaQuery.devicePixelRatioOf(context);
    final int rounded = width.round();
    if (rounded < 64) {
      return 64;
    }
    return rounded > _maxDecodeWidth ? _maxDecodeWidth : rounded;
  }

  @override
  Widget build(BuildContext context) {
    final String? path = _path;
    if (path == null) {
      return _network(context);
    }
    final String cacheKey = _keyOf(_scope, path);
    final Uint8List? cached = _cache[cacheKey];
    if (cached != null) {
      return _memory(cached, context);
    }
    return FutureBuilder<Uint8List?>(
      future: _loadOnce(path, cacheKey),
      builder: (BuildContext context, AsyncSnapshot<Uint8List?> snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const _ReadmeImageSpinner();
        }
        final Uint8List? bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) {
          return _altText();
        }
        return _memory(bytes, context);
      },
    );
  }

  Widget _memory(Uint8List bytes, BuildContext context) => _frame(
        RepaintBoundary(
          child: Image.memory(
            bytes,
            cacheWidth: _targetWidth(context),
            fit: BoxFit.contain,
            alignment: AlignmentDirectional.centerStart,
            semanticLabel: alt.isEmpty ? null : alt,
          ),
        ),
      );

  /// 在途加载去重：`build()` 里直接 `_load(path)` 会在每次重建时新建
  /// 一个 Future，缓存尚未写入就并发重复请求同一张图。按 cacheKey 复用。
  static final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};

  Future<Uint8List?> _loadOnce(String path, String cacheKey) {
    final Future<Uint8List?>? existing = _inFlight[cacheKey];
    if (existing != null) {
      return existing;
    }
    final Future<Uint8List?> f = _load(path, cacheKey).whenComplete(() {
      _inFlight.remove(cacheKey);
    });
    _inFlight[cacheKey] = f;
    return f;
  }

  Future<Uint8List?> _load(String path, String cacheKey) async {
    final Future<Uint8List?> Function(String path)? loader = _loader;
    if (loader == null) {
      return null;
    }
    try {
      final Uint8List? bytes = await loader(path);
      if (bytes != null && bytes.isNotEmpty) {
        // 与 build() 用同一套键（世代 + 作用域 + 仓库内路径）。
        _cachePut(cacheKey, bytes);
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Widget _network(BuildContext context) {
    final Future<Map<String, String>>? headers = _headers;
    if (headers == null) {
      return _image(context, const <String, String>{});
    }
    // 私有仓库 + 加速：令牌要读一次安全保险库，先等它到位再发起图片请求
    //（否则 raw 匿名必然 404，用户看到的是莫名其妙的替代文本）。
    return FutureBuilder<Map<String, String>>(
      future: headers,
      builder: (BuildContext context, AsyncSnapshot<Map<String, String>> snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const _ReadmeImageSpinner();
        }
        return _image(context, snap.data ?? const <String, String>{});
      },
    );
  }

  Widget _image(BuildContext context, Map<String, String> headers) => _frame(
        RepaintBoundary(
          child: Image.network(
            _url.toString(),
            fit: BoxFit.contain,
            alignment: AlignmentDirectional.centerStart,
            // 外链图此前没有 cacheWidth：超大图全尺寸解码会 OOM。
            cacheWidth: _targetWidth(context),
            semanticLabel: alt.isEmpty ? null : alt,
            // 空 map = 一个头都不带（公开仓库的常态；取不到令牌时如实退化为匿名）。
            headers: headers.isEmpty ? null : headers,
            errorBuilder:
                (BuildContext context, Object error, StackTrace? stack) =>
                    _altText(),
            // 用 frameBuilder 而不是 loadingBuilder：后者在"响应头都没到"时
            // `progress == null` 会直接显示空白（用户以为图片是空的）。
            frameBuilder: (BuildContext context, Widget child, int? frame,
                    bool wasSynchronouslyLoaded) =>
                wasSynchronouslyLoaded || frame != null
                    ? child
                    : const _ReadmeImageSpinner(),
          ),
        ),
      );

  /// 失败 / 不支持时的替代文案（**不**受图片高度约束，3.2× 下不被裁）。
  Widget _altText() => Padding(
        padding: const EdgeInsets.symmetric(vertical: OgLSpace.sm),
        child: Text(
          _t('readmeImageAlt', {'alt': alt}),
          style: fallbackStyle,
        ),
      );

  /// 只约束**图片**本身：此前把失败文案一起塞进 `maxHeight: 320`，
  /// 3.2× 字号下替代文本会被裁掉。
  Widget _frame(Widget child) => Padding(
        padding: const EdgeInsets.symmetric(vertical: OgLSpace.sm),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: child,
        ),
      );
}

/// 图片加载中的小指示（减少动效下由 [OgLProgressRing] 退化为静态弧）。
class _ReadmeImageSpinner extends StatelessWidget {
  const _ReadmeImageSpinner();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: OgLSpace.sm),
        child: OgLProgressRing(size: 18, strokeWidth: 2),
      );
}
