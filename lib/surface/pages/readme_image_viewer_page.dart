/// L3 展示级 · README 图片全屏查看页（双指缩放 / 点任意处或返回关闭 / 共享元素接力）。
///
/// ## 为什么在这一层
/// 「点图 → 打开全屏页」「点任意处 → 关闭」是**导航交互**，属于页面层职责。
/// `view/**` 拿不到 `Navigator`（surface_audit R3）：README 里的图片构件只负责
/// 画与回调，真正 push / maybePop 在页面层完成 —— 调用方把
/// [showReadmeImageViewer] 包成 `ReadmeView.onOpenImage` 注入即可。
///
/// ## 与缩略图共享元素
/// 全屏页里的 [ReadmeImage] 与缩略图用**同一个 heroTag**，`OgLSharedElement`
/// 负责接力；低档位 / 减少动效时自动退化为普通页面过渡。
library;

import 'package:flutter/material.dart';

import '../core/i18n/og_l_i18n.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/content/readme_image.dart';

/// 取 `common` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'common', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 打开 README 图片的全屏查看（双指缩放 / 点任意处或返回关闭）。
///
/// 页面层专用：`view/**` 通过 [ReadmeImageOpenCallback] 回调到这里。
Future<void> showReadmeImageViewer(
  BuildContext context, {
  required ReadmeImageSource source,
  required String alt,
  String? heroTag,
}) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (BuildContext context) => ReadmeImageViewerPage(
          source: source,
          alt: alt,
          heroTag: heroTag,
        ),
      ),
    );

/// 全屏图片查看页：`InteractiveViewer` 缩放 + 点任意处关闭 + 共享元素接力。
class ReadmeImageViewerPage extends StatelessWidget {
  /// 创建。
  const ReadmeImageViewerPage({
    required this.source,
    required this.alt,
    this.heroTag,
    super.key,
  });

  /// 取图方式（与缩略图同一份：字节缓存命中，不会重下一遍）。
  final ReadmeImageSource source;

  /// `alt` 文案。
  final String alt;

  /// 共享元素 tag（与缩略图一致才会飞）。
  final String? heroTag;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextStyle fallback =
        theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant) ??
            const TextStyle();
    // 全屏页里的图片本身不再可点（点任意处即关闭，见外层 GestureDetector）。
    final Widget image = ReadmeImage(
      source: source,
      alt: alt,
      fallbackStyle: fallback,
      heroTag: heroTag,
      maxHeight: double.infinity,
      highRes: true,
    );
    return Scaffold(
      backgroundColor: scheme.scrim,
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).maybePop(),
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: OgLSpace.lg,
                      vertical: OgLSpace.xl,
                    ),
                    child: image,
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: AlignmentDirectional.topEnd,
              child: Padding(
                padding: const EdgeInsets.all(OgLSpace.sm),
                child: IconButton.filledTonal(
                  tooltip: _t('close'),
                  icon: const Icon(OgLIcons.close),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
