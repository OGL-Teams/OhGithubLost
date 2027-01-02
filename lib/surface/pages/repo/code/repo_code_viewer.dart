/// L3 展示级 · 仓库「代码」标签的查看件（文件头 / 内联查看器 / README 面板）
/// 与 Markdown 图片取法（[RepoCodeMedia]）。
///
/// 由 `repo_page.dart` 的 `_CodeTabState` 抽出：这些渲染件只读「仓库 / 分支 /
/// 是否私有」三项上下文与少量回调，故以显式参数（或 [RepoCodeMedia]）传入。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../controller/feedback/link_opener.dart';
import '../../../controller/feedback/notifier.dart';
import '../../../controller/guard/accel.dart';
import '../../../controller/notice_center.dart';
import '../../../surface_bridge.dart';
import '../../../types.dart';
import '../../../view/async/async_view.dart';
import '../../../view/async/progress_ring.dart';
import '../../../view/theme.dart';
import '../../../view/tokens/og_l_font.dart';
import '../../../view/tokens/og_l_icons.dart';
import '../../../view/tokens/og_l_space.dart';
import '../../../view/widgets/content/readme_view.dart';
import '../../../view/widgets/editor/code_editor_field.dart';
import '../../readme_image_viewer_page.dart';
import '../repo_shared.dart';

/// README / Markdown 图片的取法参数（基址 + 加速前缀 + 认证头）。
typedef RepoReadmeImagePlan = ({
  Uri? base,
  String? proxy,
  String? extProxy,
  Future<Map<String, String>>? headers
});

/// 代码标签的「媒体取法」上下文：README 图片参数 / 图片字节 / raw 直链。
class RepoCodeMedia {
  /// 创建媒体上下文。
  const RepoCodeMedia({
    required this.surface,
    required this.fullName,
    required this.branch,
    required this.repoPrivate,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 仓库全名。
  final String fullName;

  /// 当前分支。
  final String branch;

  /// 仓库是否私有。
  final bool repoPrivate;

  /// README 图片的取法参数（基址 + 加速前缀 + 认证头）。
  ///
  /// 与 [SurfaceBridge.planRepoFileDownload] **同一套规则**
  ///（`repoFileAccelerated`）：
  ///
  /// - **加速（自定义通道 + 公开仓库，或私有仓库且用户已知情接受）** →
  ///   给 `raw` 基址 + 代理前缀，图片走 `代理 + raw`：
  ///   raw 不限流，而 Contents API 认证后也只有 5000 次/小时，一次 README
  ///   几十张图很容易吃掉配额。
  /// - **否则** → 都不给，界面退回 `imageLoader`（Contents API 取字节）。
  /// - **私有仓库**：raw 匿名是 404，走加速必须带令牌（通道会原样转发
  ///   `Authorization`），因此额外给出认证头 Future；公开仓库为 `null`。
  RepoReadmeImagePlan readmeImagePlan(String dir) {
    // README 图片是**独立的一类**：很多前缀式代理能转发 Release 附件，
    // 却转发不了仓库内图片，所以它有自己的开关。
    //
    // ★ 私有仓库与下载路径同规则：**知情接受后才允许**（见
    //   `repoFileAccelerated` 的 privateOk）。`Image.network` 本身支持
    //   headers（通道会原样转发 `Authorization`），令牌由下面的 headers
    //   Future 提供，所以这条路对私有仓库同样成立；未接受时照旧退回
    //   API 取字节（那条带令牌）。
    final bool accel = surface.repoFileAccelerated(
      repoPrivate: repoPrivate,
      size: null,
      scope: OgLAccelScope.readmeImage,
    );
    final List<String> prefixes =
        surface.settings.settings.accelPrefixesFor(OgLAccelScope.readmeImage);
    if (!accel || prefixes.isEmpty) {
      return (
        base: null,
        proxy: null,
        extProxy: surface.settings.settings
            .accelPrefixesFor(OgLAccelScope.readmeExternalImage)
            .firstOrNull,
        headers: null,
      );
    }
    final String encodedDir = dir
        .split('/')
        .where((String seg) => seg.isNotEmpty)
        .map(Uri.encodeComponent)
        .join('/');
    final String base = 'https://raw.githubusercontent.com/$fullName/'
        '${Uri.encodeComponent(branch)}/'
        '${encodedDir.isEmpty ? '' : '$encodedDir/'}';
    // ★ B7-B-01（P0）：私有仓库的图片**绝不经第三方代理**——每张图都会把
    //   PAT 发给通道运营者，且 Image.network 无法做逐次确认与留痕。宁可
    //   图片显示不出来，也不零交互外泄令牌：加速命中时改走「API 取字节」
    //   （带令牌、目标始终是 api.github.com），代理前缀置空。
    if (repoPrivate) {
      return (
        base: null,
        proxy: null,
        extProxy: surface.settings.settings
            .accelPrefixesFor(OgLAccelScope.readmeExternalImage)
            .firstOrNull,
        headers: null,
      );
    }
    return (
      base: Uri.parse(base),
      proxy: prefixes.first,
      extProxy: surface.settings.settings
          .accelPrefixesFor(OgLAccelScope.readmeExternalImage)
          .firstOrNull,
      headers: null,
    );
  }

  /// README / 文件内 Markdown 图片：仓库内相对路径 → 字节（Contents API）。
  Future<Uint8List?> readImageBytes(String path) async {
    if (path.isEmpty) {
      return null;
    }
    final String ref = branch;
    try {
      final GhContent? content =
          await surface.domain.api.content(fullName, path, branch: ref);
      if (content == null) {
        return null;
      }
      final String encoding = '${content.raw['encoding'] ?? ''}';
      final String encoded = '${content.raw['content'] ?? ''}';
      // >1 MB 的图片 Contents API 不回内容（isTooLarge），如实退化为替代文本。
      if (encoded.isEmpty) {
        return null;
      }
      if (encoding == 'base64') {
        return base64Decode(encoded.replaceAll('\n', ''));
      }
      return Uint8List.fromList(utf8.encode(encoded));
    } catch (error) {
      OgLAppLog.instance.add('README', '图片取回失败：$path（$error）',
          severity: OgLNoticeSeverity.warning);
      return null;
    }
  }

  /// 仓库文件的 raw 直链（**仅展示用**：详情弹窗"直链"、内联图片兜底）。
  ///
  /// ⚠️ 它**不是**下载用的地址：私有仓库的 raw 直链取不到内容（必须带令牌），
  /// 真正的下载取法一律走 [SurfaceBridge.planRepoFileDownload]。
  String? rawUrlOf(GhContent entry) {
    if (entry.isDirectory) {
      return null;
    }
    final String encodedPath =
        entry.path.split('/').map(Uri.encodeComponent).join('/');
    return 'https://raw.githubusercontent.com/$fullName/'
        '${Uri.encodeComponent(branch)}/$encodedPath';
  }
}

/// 相对路径 → 仓库内真实路径（处理 `./`、`../`、查询串与锚点）。
String repoCodeRepoPath(String dir, String raw) {
  final String stripped = raw.split('?').first.split('#').first;
  final List<String> stack = <String>[
    for (final String seg in dir.split('/'))
      if (seg.isNotEmpty) seg,
  ];
  for (final String seg in Uri.decodeComponent(stripped).split('/')) {
    if (seg.isEmpty || seg == '.') {
      continue;
    }
    if (seg == '..') {
      if (stack.isNotEmpty) {
        stack.removeLast();
      }
      continue;
    }
    stack.add(seg);
  }
  return stack.join('/');
}

/// 目录部分（`a/b/c.md` → `a/b`）。
String repoCodeDirOf(String path) {
  final int i = path.lastIndexOf('/');
  return i <= 0 ? '' : path.substring(0, i);
}

bool repoCodeIsImage(String path) {
  final String lower = path.toLowerCase();
  for (final String ext in <String>[
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.webp',
    '.bmp',
    '.ico',
  ]) {
    if (lower.endsWith(ext)) {
      return true;
    }
  }
  return false;
}

/// README 面板（`ExpansionTile`，展开前不构建子项）。
Widget repoCodeReadmeTile({
  required BuildContext context,
  required String markdown,
  required RepoCodeMedia media,
}) {
  if (markdown.trim().isEmpty) {
    return const SizedBox.shrink();
  }
  // 一次求值：取法判定（含加速范围判断）不该在同一个 build 里跑两遍 ——
  // 两次调用之间若设置变化，会拿到不自洽的 base / proxy 组合。
  final RepoReadmeImagePlan plan = media.readmeImagePlan('');
  return ExpansionTile(
    title: const Text('README'),
    subtitle: Text(repoT('expandCollapse')),
    childrenPadding:
        const EdgeInsets.fromLTRB(OgLSpace.lg, 0, OgLSpace.lg, OgLSpace.lg),
    children: <Widget>[
      ReadmeView(
        markdown: markdown,
        // 链接基址：README 里的 `](LICENSE)`、`](docs/x.md)`、`](#标题)` 全是
        // 相对地址 —— 不给基址它们一律解析失败并弹"链接无效"（误导）。
        linkBase: githubBlobBase(media.fullName, branch: media.branch),
        imageBase: plan.base,
        imageProxyPrefix: plan.proxy,
        externalImageProxyPrefix: plan.extProxy,
        imageHeaders: plan.headers,
        imageLoader: (String p) =>
            media.readImageBytes(repoCodeRepoPath('', p)),
        onInvalidLink: (String m) => OgLNotifier.of(context).warning(m),
        onOpenLink: (Uri uri) {
          unawaited(openExternalLink(uri, tag: 'README'));
        },
        onOpenImage: (BuildContext ctx, ReadmeImageSource source, String alt,
                String? tag) =>
            showReadmeImageViewer(ctx, source: source, alt: alt, heroTag: tag),
      ),
    ],
  );
}

/// 正在查看的文件顶栏（返回 / 路径 / 编辑 / 更多菜单）。
Widget repoCodeFileHeader({
  required BuildContext context,
  required GhContent file,
  required bool canWrite,
  required VoidCallback onBack,
  required void Function(GhContent file) onEdit,
  required Future<void> Function(String path) onCopyPath,
  required void Function(GhContent file) onDelete,
  required void Function(GhContent file) onOpenInBrowser,
}) {
  final ColorScheme scheme = Theme.of(context).colorScheme;
  return Material(
    color: scheme.surfaceContainerHighest,
    child: Row(
      children: <Widget>[
        IconButton(
          icon: const Icon(OgLIcons.arrowBack),
          tooltip: repoT('backToDir'),
          onPressed: () => onBack(),
        ),
        Expanded(
          child: Text(
            file.path,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontFamily: kOglMonoFamily, fontSize: OgLFont.monoMd),
          ),
        ),
        if (!file.isTooLarge && canWrite)
          IconButton(
            icon: const Icon(OgLIcons.editOutlined),
            tooltip: repoT('edit'),
            onPressed: () => onEdit(file),
          ),
        OgLRepoMenuAction(
          items: <Md3MenuItem>[
            (
              label: repoT('copyPath'),
              onSelected: () => unawaited(onCopyPath(file.path)),
            ),
            (
              label: repoT('openInBrowser'),
              onSelected: () => onOpenInBrowser(file),
            ),
            // 删除属写操作：仅在有 push 权限时出现（R3）。
            if (canWrite)
              (
                label: repoT('deleteFileAction'),
                onSelected: () => onDelete(file),
              ),
          ],
        ),
      ],
    ),
  );
}

/// 文件内联查看器（图片 / 过大 / 无文本 / Markdown / 代码）。
Widget repoCodeFileViewer({
  required BuildContext context,
  required GhContent file,
  required TextStyle codeStyle,
  required OgLCodeTheme theme,
  required RepoCodeMedia media,
  required void Function(GhContent file) onOpenInBrowser,
}) {
  if (repoCodeIsImage(file.path)) {
    final String? url = media.rawUrlOf(file);
    if (url == null) {
      return OgLAsyncEmptyPane(
        icon: OgLIcons.imageNotSupportedOutlined,
        text: repoT('noImageUrl'),
      );
    }
    return Center(
      child: InteractiveViewer(
        minScale: 0.5,
        maxScale: 4,
        child: Image.network(
          url,
          fit: BoxFit.contain,
          // ★ 按屏幕宽度降采样解码：README 里常引用 4K 截图，全分辨率解码
          //   既吃内存（一张 12MP ≈ 48MB）又在首帧卡一次；按视口宽 ×3
          //   （最大 4x 缩放需留余量）解码即可。
          cacheWidth:
              (MediaQuery.sizeOf(context).width * 3).clamp(360, 2048).toInt(),
          loadingBuilder:
              (BuildContext context, Widget child, ImageChunkEvent? progress) =>
                  progress == null
                      ? child
                      : const Padding(
                          padding: EdgeInsets.all(OgLSpace.xl),
                          child: OgLProgressRing(),
                        ),
          errorBuilder:
              (BuildContext context, Object error, StackTrace? stack) =>
                  OgLAsyncEmptyPane(
            icon: OgLIcons.brokenImageOutlined,
            text: repoT('imageLoadFailed'),
          ),
        ),
      ),
    );
  }
  if (file.isTooLarge) {
    return OgLAsyncEmptyPane(
      icon: OgLIcons.warningAmberRounded,
      text: repoT('fileTooLarge'),
      action: FilledButton.tonal(
          onPressed: () => onOpenInBrowser(file),
          child: Text(repoT('openInBrowser'))),
    );
  }
  final String? text = file.text;
  if (text == null) {
    return OgLAsyncEmptyPane(
      icon: OgLIcons.helpOutline,
      text: repoT('noTextContent'),
      action: FilledButton.tonal(
          onPressed: () => onOpenInBrowser(file),
          child: Text(repoT('openInBrowser'))),
    );
  }
  if (file.path.toLowerCase().endsWith('.md')) {
    final RepoReadmeImagePlan plan =
        media.readmeImagePlan(repoCodeDirOf(file.path));
    return SingleChildScrollView(
      padding: const EdgeInsets.all(OgLSpace.lg),
      child: ReadmeView(
        markdown: text,
        // 与 README 面板同一套基址（目录深度取当前 .md 所在目录）。
        linkBase: githubBlobBase(
          media.fullName,
          branch: media.branch,
          dir: repoCodeDirOf(file.path),
        ),
        imageBase: plan.base,
        imageProxyPrefix: plan.proxy,
        externalImageProxyPrefix: plan.extProxy,
        imageHeaders: plan.headers,
        imageLoader: (String p) =>
            media.readImageBytes(repoCodeRepoPath(repoCodeDirOf(file.path), p)),
        onInvalidLink: (String m) => OgLNotifier.of(context).warning(m),
        onOpenLink: (Uri uri) {
          unawaited(openExternalLink(uri, tag: repoT('file')));
        },
        onOpenImage: (BuildContext ctx, ReadmeImageSource source, String alt,
                String? tag) =>
            showReadmeImageViewer(ctx, source: source, alt: alt, heroTag: tag),
      ),
    );
  }
  // 交给库渲染（自带双向滚动 / 行号 / 高亮），不再自建滚动包裹层。
  return OgLCodeViewer(
    code: text,
    path: file.path,
    fontSize: codeStyle.fontSize ?? OgLFont.monoMd,
    highlight: true,
    codeTheme: theme,
  );
}
