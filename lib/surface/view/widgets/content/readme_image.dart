/// L3 展示级 · README 内嵌图片（骨架占位 / 失败重试 / 全屏缩放 / 元素共享）。
///
/// ## 取图方式由调用方决定，这里只管"怎么显示"
/// [ReadmeImageSource] 只有两条路（与 `ReadmeView` 既有机制完全一致）：
/// - `api`：仓库内相对路径 → 由调用方注入的 `loader` 取字节（Contents API），
///   不碰 `raw.githubusercontent.com`（私有仓库唯一可行，也避开 DNS 污染）；
/// - `network`：绝对地址（第三方图床 / `raw + 加速前缀`），交给 `Image.network`。
///
/// 本文件不再自己算基址 —— 那一层在 `readme_view.dart` 的 `_sourceOf`。
///
/// ## 为什么是 StatefulWidget
/// 三条状态都必须可见且可恢复：
/// 1. **加载中** → 骨架灰块（`OgLSkeletonBox`，与全站骨架同一套填充 / 圆角）；
/// 2. **失败** → 图标 + 文案 + 「重试」（点击重试；网络图靠换 `Key` 重新发起，
///    API 字节靠重新走一次 loader）；
/// 3. **成功** → 图片 + 点击全屏（`InteractiveViewer` 双指缩放）。
///
/// 全屏查看用 `OgLSharedElement`（Hero 的唯一实现）做元素共享：缩略图与全屏
/// 两侧用**同一个 tag**，低档位 / 减少动效时它自动退化为普通页面过渡。
///
/// ## 导航不在这一层（surface_audit R3）
/// `view/**` 不得调 `Navigator`：点图全屏走 [ReadmeImageOpenCallback]（由页面
/// 层注入，通常是 `pages/readme_image_viewer_page.dart` 的
/// `showReadmeImageViewer`）。回调为 `null` 时图片**不可点**（只是不响应点击，
/// 不会自己导航）。
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/i18n/og_l_i18n.dart';
import '../../async/skeleton.dart';
import '../../motion/animations.dart';
import '../../tokens/og_l_icons.dart';
import '../../tokens/og_l_radius.dart';
import '../../tokens/og_l_space.dart';

/// 取 `common` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'common', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 未给宽度的图片（Markdown 图 / 无 `width` 的 HTML 图）的显示高度上限（dp）。
const double kReadmeImageMaxHeight = 320;

/// 给了 `width` 的 HTML 图片的高度上限（dp）。
///
/// 比 [kReadmeImageMaxHeight] 高：README 截图多是手机长截图（250×540），
/// 320 的上限会把它们压回 148 宽，"并排三张"的排版意图就没了。
const double kReadmeImageWideMaxHeight = 480;

/// 普通模式下的解码宽度上限（px）。外链大图此前完全没设 `cacheWidth`，
/// 8000×8000 的 PNG 解压后 250MB 直接 OOM。
const int kReadmeImageMaxDecodePx = 2048;

/// 全屏查看时的解码宽度上限（px）：放大看细节需要更高分辨率，但仍要封顶。
const int kReadmeImageFullDecodePx = 3072;

/// 骨架占位的高度比例（先按"方图偏扁"占位，图片到达后自然撑开）。
const double _kSkeletonAspect = 0.62;

/// 无宽度图片的骨架高度（dp）。
const double _kSkeletonHeight = OgLSpace.huge * 2;

/// 「点图看全屏」的回调：**导航由页面层做**（view 层无 `Navigator`）。
///
/// 页面层接线：`onOpen: (ctx, source, alt, tag) =>
/// showReadmeImageViewer(ctx, source: source, alt: alt, heroTag: tag)`。
typedef ReadmeImageOpenCallback = void Function(
  BuildContext context,
  ReadmeImageSource source,
  String alt,
  String? heroTag,
);

/// 取图方式（由 `ReadmeView` 按仓库 / 加速 / 令牌策略算好后传入）。
class ReadmeImageSource {
  /// 直连 / 代理：绝对 http(s) 地址（可选认证头）。
  const ReadmeImageSource.network(Uri this.url, {this.headers})
      : path = null,
        scope = '',
        loader = null;

  /// 仓库内相对路径 → 字节（Contents API）。
  const ReadmeImageSource.api({
    required String this.path,
    required this.scope,
    required Future<Uint8List?> Function(String path) this.loader,
  })  : url = null,
        headers = null;

  /// 绝对地址；`api` 路为 `null`。
  final Uri? url;

  /// 认证头（仅"私有仓库 + 加速"时非空）。
  final Future<Map<String, String>>? headers;

  /// 仓库内相对路径；`network` 路为 `null`。
  final String? path;

  /// 字节缓存命名空间（仓库 + 分支的基址），防止跨仓库串图。
  final String scope;

  /// 字节加载器（参数是仓库内相对路径）。
  final Future<Uint8List?> Function(String path)? loader;

  /// 稳定标识（用于判断"换图了"与网络图的重试 Key）。
  String get cacheKey => path != null
      ? 'api|$scope|$path'
      : 'net|${url?.toString() ?? ''}|${headers == null ? 0 : 1}';

  /// 是否 SVG（按扩展名；`url.path` 已不含查询串与锚点）。
  bool get isSvg {
    final String p = (path ?? url?.path ?? '').toLowerCase();
    return p.endsWith('.svg');
  }
}

/// README 图片的字节缓存（`api` 路专用）。
///
/// 键包含 [scope]（仓库 + 分支）与**世代号**：切账号 / 清缓存时调用 [clear]
/// 让旧键整批失效（键本身不含账号，不做世代就可能在切号后看到上一个账号
/// 私有仓库的图）。上限按总字节数（32MB）LRU 淘汰 —— 只限张数的话，连翻大图
/// 会把原始字节攒到上百 MB。
abstract final class ReadmeImageCache {
  /// 字节预算（32MB）。
  static const int _maxBytes = 32 << 20;

  static final Map<String, Uint8List> _cache = <String, Uint8List>{};
  static final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};
  static int _bytes = 0;
  static int _epoch = 0;

  /// 清空缓存与在途去重表，并让旧键整体失效。
  static void clear() {
    _cache.clear();
    _inFlight.clear();
    _bytes = 0;
    _epoch++;
  }

  /// 缓存键：世代 + 命名空间 + 仓库内路径。
  static String keyOf(String scope, String path) => '$_epoch|$scope|$path';

  /// 取已缓存的字节（命中即同步返回）。
  static Uint8List? lookup(String key) => _cache[key];

  /// 写入（超预算的整张图直接不缓存：照常显示，只是下次再取）。
  static void _put(String key, Uint8List bytes) {
    final Uint8List? old = _cache.remove(key);
    if (old != null) {
      _bytes -= old.length;
    }
    if (bytes.length > _maxBytes) {
      return;
    }
    while (_bytes + bytes.length > _maxBytes && _cache.isNotEmpty) {
      final String oldest = _cache.keys.first;
      _bytes -= _cache.remove(oldest)?.length ?? 0;
    }
    _cache[key] = bytes;
    _bytes += bytes.length;
  }

  /// 取字节（同一张图在途时复用同一个 Future，避免重复请求）。
  ///
  /// 失败返回 `null`（不抛）：调用方据此显示可重试的失败占位。
  static Future<Uint8List?> load(
    String key,
    Future<Uint8List?> Function() run,
  ) {
    final Future<Uint8List?>? existing = _inFlight[key];
    if (existing != null) {
      return existing;
    }
    final Future<Uint8List?> f = () async {
      try {
        final Uint8List? bytes = await run();
        if (bytes != null && bytes.isNotEmpty) {
          // 世代已变（切号 / 清缓存）→ 不写回，避免旧账号的字节污染新世代。
          if (key.startsWith('$_epoch|')) {
            _put(key, bytes);
          }
          return bytes;
        }
      } catch (_) {
        // 取不到：交给调用方显示失败占位（可点击重试）。
      }
      return null;
    }();
    _inFlight[key] = f;
    unawaited(f.whenComplete(() {
      if (identical(_inFlight[key], f)) {
        _inFlight.remove(key);
      }
    }));
    return f;
  }
}

/// README 内嵌图片：骨架占位 → 图片（可点开全屏）/ 失败占位（可点重试）。
class ReadmeImage extends StatefulWidget {
  /// 创建。
  const ReadmeImage({
    required this.source,
    required this.alt,
    required this.fallbackStyle,
    this.width,
    this.heroTag,
    this.maxHeight,
    this.highRes = false,
    this.onOpen,
    super.key,
  });

  /// 取图方式。
  final ReadmeImageSource source;

  /// 点图看全屏（**页面层注入**）；`null` = 图片不可点（本层不做任何导航）。
  final ReadmeImageOpenCallback? onOpen;

  /// 无障碍文本 / 失败文案（`alt`）。
  final String alt;

  /// 失败文案样式。
  final TextStyle fallbackStyle;

  /// 显示宽度（逻辑 dp，来自 HTML `width="250"`）；`null` = 按内容宽度自适应。
  final double? width;

  /// 共享元素 tag（`null` = 不参与元素共享）。
  final String? heroTag;

  /// 显示高度上限；`null` = 按是否给了宽度取默认（320 / 480）。
  final double? maxHeight;

  /// 是否全屏查看（解码宽度上限放宽到 [kReadmeImageFullDecodePx]）。
  final bool highRes;

  @override
  State<ReadmeImage> createState() => _ReadmeImageState();
}

class _ReadmeImageState extends State<ReadmeImage> {
  Uint8List? _bytes;
  bool _loading = false;
  bool _failed = false;
  int _attempt = 0;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant ReadmeImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source.cacheKey != widget.source.cacheKey) {
      _request++; // 旧请求作废
      _bytes = null;
      _loading = false;
      _failed = false;
      _attempt = 0;
      _start();
    }
  }

  /// `api` 路：同步命中缓存就不发请求，否则发起并等字节回来。
  void _start() {
    final ReadmeImageSource source = widget.source;
    final String? path = source.path;
    if (path == null) {
      return; // 网络路：交给 Image.network / SvgPicture.network
    }
    final Future<Uint8List?> Function(String path)? loader = source.loader;
    if (loader == null) {
      _failed = true;
      return;
    }
    final String key = ReadmeImageCache.keyOf(source.scope, path);
    final Uint8List? hit = ReadmeImageCache.lookup(key);
    if (hit != null && hit.isNotEmpty) {
      _bytes = hit;
      _loading = false;
      _failed = false;
      return;
    }
    _bytes = null;
    _loading = true;
    _failed = false;
    final int request = ++_request;
    ReadmeImageCache.load(key, () => loader(path)).then((Uint8List? bytes) {
      if (!mounted || request != _request) {
        return;
      }
      setState(() {
        _loading = false;
        _bytes = bytes;
        _failed = bytes == null || bytes.isEmpty;
      });
    });
  }

  /// 点击重试：`api` 路重新取字节，网络路换 Key 重新发请求。
  void _retry() {
    _request++;
    setState(() {
      _attempt++;
      _failed = false;
      _bytes = null;
      _loading = false;
    });
    if (widget.source.path != null) {
      setState(_start);
    }
  }

  /// 解码宽度（px）：按**显示宽度**算（`width="250"` 的图不再按整屏解码），
  /// 并封顶在 [kReadmeImageMaxDecodePx] / [kReadmeImageFullDecodePx]。
  int _decodeWidth(BuildContext context) {
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    final double logical = widget.width ?? MediaQuery.sizeOf(context).width;
    final int px = (logical * dpr).round();
    if (px < 64) {
      return 64;
    }
    final int cap =
        widget.highRes ? kReadmeImageFullDecodePx : kReadmeImageMaxDecodePx;
    return px > cap ? cap : px;
  }

  double _heightCap() {
    final double? given = widget.maxHeight;
    if (given != null) {
      return given;
    }
    return widget.width != null
        ? kReadmeImageWideMaxHeight
        : kReadmeImageMaxHeight;
  }

  /// 外层统一约束：宽度（若有 `width`）与高度上限**只约束图片**，
  /// 失败文案不受高度限制（3.2× 字号下不被裁）。
  Widget _frame(Widget child) => Padding(
        padding: const EdgeInsets.symmetric(vertical: OgLSpace.sm),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: widget.width ?? double.infinity,
            maxHeight: _heightCap(),
          ),
          child: child,
        ),
      );

  /// 加载中占位：骨架灰块（宽度对齐 `width`，高度按占位比例）。
  Widget _skeleton(BuildContext context) {
    final double? w = widget.width;
    final double h = w == null
        ? _kSkeletonHeight
        : (w * _kSkeletonAspect) > kReadmeImageWideMaxHeight
            ? kReadmeImageWideMaxHeight
            : (w * _kSkeletonAspect);
    return OgLSkeletonPulse(
      child: OgLSkeletonBox(
        width: w ?? double.infinity,
        height: h,
        radius: OgLRadius.cMd,
      ),
    );
  }

  /// 失败占位：图标 + 文案 + 「重试」，整块可点。
  Widget _failedBox(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: _retry,
        borderRadius: OgLRadius.cSm,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: OgLSpace.sm,
            vertical: OgLSpace.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                OgLIcons.brokenImageOutlined,
                size: OgLIconSize.lg,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(height: OgLSpace.xxs),
              Text(
                widget.alt.isEmpty
                    ? _t('readmeImageOmitted')
                    : _t('readmeImageAlt', {'alt': widget.alt}),
                style: widget.fallbackStyle,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: OgLSpace.xxs),
              Text(
                _t('retry'),
                style: theme.textTheme.labelMedium
                    ?.copyWith(color: scheme.primary),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 图片本体：点图 → 交给页面层注入的 [ReadmeImage.onOpen]（共享元素接力）。
  Widget _tappable(BuildContext context, Widget image) {
    final String? tag = widget.heroTag;
    final Widget shared = tag == null
        ? image
        : OgLSharedElement(tag: tag, material: false, child: image);
    final ReadmeImageOpenCallback? open = widget.onOpen;
    if (open == null) {
      return shared; // 没接回调：不可点（view 层不自己导航）
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => open(context, widget.source, widget.alt, tag),
      child: shared,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ReadmeImageSource source = widget.source;
    return _frame(
      source.path != null
          ? _apiView(context, source)
          : _network(context, source),
    );
  }

  Widget _apiView(BuildContext context, ReadmeImageSource source) {
    if (_loading) {
      return _skeleton(context);
    }
    final Uint8List? bytes = _bytes;
    if (_failed || bytes == null || bytes.isEmpty) {
      return _failedBox(context);
    }
    if (source.isSvg) {
      // SVG：矢量渲染（`flutter_svg` 已在依赖里）。
      return _tappable(
        context,
        SvgPicture.memory(
          bytes,
          width: widget.width,
          fit: BoxFit.contain,
          placeholderBuilder: (BuildContext context) => _skeleton(context),
        ),
      );
    }
    return _tappable(
      context,
      Image.memory(
        bytes,
        cacheWidth: _decodeWidth(context),
        width: widget.width,
        fit: BoxFit.contain,
        alignment: Alignment.center,
        semanticLabel: widget.alt.isEmpty ? null : widget.alt,
        errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
            _failedBox(context),
      ),
    );
  }

  Widget _network(BuildContext context, ReadmeImageSource source) {
    final Uri? url = source.url;
    if (url == null) {
      return _failedBox(context);
    }
    final Future<Map<String, String>>? headers = source.headers;
    if (headers == null) {
      return _networkView(context, source, url, const <String, String>{});
    }
    // 私有仓库 + 加速：令牌要读一次安全保险库，先等它到位再发请求
    //（否则 raw 匿名必然 404，用户看到的是莫名其妙的失败占位）。
    return FutureBuilder<Map<String, String>>(
      future: headers,
      builder: (BuildContext context, AsyncSnapshot<Map<String, String>> snap) {
        if (snap.connectionState != ConnectionState.done) {
          return _skeleton(context);
        }
        return _networkView(
          context,
          source,
          url,
          snap.data ?? const <String, String>{},
        );
      },
    );
  }

  Widget _networkView(
    BuildContext context,
    ReadmeImageSource source,
    Uri url,
    Map<String, String> headers,
  ) {
    final Map<String, String>? headerArg = headers.isEmpty ? null : headers;
    if (source.isSvg) {
      return _tappable(
        context,
        SvgPicture.network(
          url.toString(),
          headers: headerArg,
          width: widget.width,
          fit: BoxFit.contain,
          placeholderBuilder: (BuildContext context) => _skeleton(context),
        ),
      );
    }
    return _tappable(
      context,
      Image.network(
        url.toString(),
        // `_attempt` 进 Key：重试时换一份 ImageProvider，重新发起请求。
        key: ValueKey<String>('readme-img-${source.cacheKey}-$_attempt'),
        width: widget.width,
        fit: BoxFit.contain,
        alignment: Alignment.center,
        cacheWidth: _decodeWidth(context),
        semanticLabel: widget.alt.isEmpty ? null : widget.alt,
        headers: headerArg,
        errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
            _failedBox(context),
        // 用 frameBuilder 而不是 loadingBuilder：后者在"响应头都没到"时
        // `progress == null` 会直接空白（用户以为图是空的）。
        frameBuilder: (BuildContext context, Widget child, int? frame,
                bool wasSynchronouslyLoaded) =>
            wasSynchronouslyLoaded || frame != null
                ? child
                : _skeleton(context),
      ),
    );
  }
}

/// 一个已解析好取法的图片位（`ReadmeView` 按基址 / 加载器算好 [source] 后传入）。
class ReadmeImageSlot {
  /// 创建。
  const ReadmeImageSlot({
    required this.source,
    required this.alt,
    required this.fallbackStyle,
    this.width,
    this.widthFraction,
    this.heroTag,
    this.onOpen,
  });

  /// 取图方式；`null` = 无法解析（只显示 alt 文案，如关闭了图片加载）。
  final ReadmeImageSource? source;

  /// `alt` 文案。
  final String alt;

  /// 失败 / 降级文案样式。
  final TextStyle fallbackStyle;

  /// 固定宽度（逻辑 dp）。
  final double? width;

  /// 百分比宽度（0..1）。
  final double? widthFraction;

  /// 共享元素 tag。
  final String? heroTag;

  /// 点图看全屏（页面层注入）；`null` = 不可点。
  final ReadmeImageOpenCallback? onOpen;
}

/// HTML 图片块：`<div align="center">` + 多张 `<img width="250">` 的并排布局。
///
/// 用 `Wrap`：放得下并排，放不下自动换行 —— 320dp 宽屏上三张 250dp 图会各占
/// 一行（而不是被压成 100dp 宽谁也看不清）。没有 `width` 的图按内容宽度自适应。
class ReadmeImageRow extends StatelessWidget {
  /// 创建。
  const ReadmeImageRow({
    required this.slots,
    this.center = false,
    this.spacing = OgLSpace.sm,
    this.onOpen,
    super.key,
  });

  /// 图片位（顺序即原文顺序）。
  final List<ReadmeImageSlot> slots;

  /// 是否居中（`align="center"` / `<center>`）。
  final bool center;

  /// 并排 / 换行间距。
  final double spacing;

  /// 点图看全屏（页面层注入）；`null` = 不可点。
  final ReadmeImageOpenCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    if (slots.isEmpty) {
      return const SizedBox.shrink();
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double avail =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 0;
        return Wrap(
          alignment: center ? WrapAlignment.center : WrapAlignment.start,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: spacing,
          runSpacing: spacing,
          children: <Widget>[
            for (final ReadmeImageSlot slot in slots)
              _slotWidget(context, slot, avail),
          ],
        );
      },
    );
  }

  Widget _slotWidget(
    BuildContext context,
    ReadmeImageSlot slot,
    double avail,
  ) {
    final double? fraction = slot.widthFraction;
    double? width =
        slot.width ?? (fraction != null && avail > 0 ? avail * fraction : null);
    if (width != null && avail > 0 && width > avail) {
      width = avail; // 固定宽超出可用宽（`width="250"` 撞上窄屏）→ 收敛到可用宽
    }
    final ReadmeImageSource? source = slot.source;
    if (source == null) {
      return Text(
        _t('readmeImageAlt', {'alt': slot.alt}),
        style: slot.fallbackStyle,
      );
    }
    return ReadmeImage(
      source: source,
      alt: slot.alt,
      fallbackStyle: slot.fallbackStyle,
      width: width,
      heroTag: slot.heroTag,
      onOpen: slot.onOpen ?? onOpen,
    );
  }
}
