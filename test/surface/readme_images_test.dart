/// README 图片渲染（纯函数层）：HTML `<img width>` 解析、图片块切分、相对图解析。
///
/// 锁住 v29 图片专项的三件事：
/// 1. `<img src="docs/…" width="250">` 的宽度 / alt / 百分比都能解析出来
///    （`max-width` 之类的复合属性名不能被误认成 `width`）；
/// 2. `splitReadmeBlocks` 把"纯 `<img>` 行"整段摘成图片块（并记住居中），
///    围栏里的 `<img>` 绝不能被当图片行切出来；
/// 3. 仓库 README 真的引用了 `docs/images/readme/*.png`，且这些文件真实存在，
///    相对路径经 `githubRawBase` 能解析成 raw 地址 —— 否则读者看到的是一串
///    「（图：xxx.png）」。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/core/i18n/og_l_i18n.dart';
import 'package:ohgithublost/surface/view/widgets/content/readme_view.dart';

void main() {
  setUpAll(() {
    final Map<String, String> common = <String, String>{
      for (final MapEntry<Object?, Object?> e
          in (jsonDecode(File('assets/i18n/zh/common.json').readAsStringSync())
                  as Map<Object?, Object?>)
              .entries)
        '${e.key}': '${e.value}',
    };
    OgLI18n.instance.debugInject('zh', <String, Map<String, String>>{
      'common': common,
    });
  });

  group('parseReadmeHtmlImages', () {
    test('width / alt / 百分比 / 大小写', () {
      final List<ReadmeHtmlImage> imgs = parseReadmeHtmlImages(
        '<img src="docs/images/readme/home.png" width="250">'
        '<IMG SRC=\'a b.png\' ALT="截图" WIDTH=60%>',
      );
      expect(imgs.length, 2);
      expect(imgs[0].src, 'docs/images/readme/home.png');
      expect(imgs[0].width, 250);
      expect(imgs[0].alt, '');
      expect(imgs[1].src, 'a b.png');
      expect(imgs[1].alt, '截图');
      expect(imgs[1].width, isNull);
      expect(imgs[1].widthFraction, closeTo(0.6, 0.0001));
    });

    test('max-width 不算 width；缺 src 丢弃；畸形 width 钳制', () {
      final List<ReadmeHtmlImage> imgs = parseReadmeHtmlImages(
        '<img src="a.png" max-width="600" width="99999">'
        '<img alt="no src">'
        '<img src="b.png" width="0">',
      );
      expect(imgs.length, 2);
      expect(imgs[0].width, kReadmeMaxHtmlImageSize, reason: '畸形宽度钳到上限');
      expect(imgs[1].width, isNull, reason: 'width="0" 视为未给宽度');
    });
  });

  group('行级判定', () {
    test('纯图片行 / 混合行 / 容器行', () {
      expect(isReadmeHtmlImageLine('<img src="a.png" width="250">'), isTrue);
      expect(
        isReadmeHtmlImageLine('<p align="center"><img src="a.png"></p>'),
        isTrue,
      );
      expect(isReadmeHtmlImageLine('文字 <img src="a.png">'), isFalse);
      expect(isReadmeHtmlImageLine('<img alt="无 src">'), isTrue,
          reason: '识别为图片行；解析不出 src 时渲染层直接丢弃（与旧行为一致）');
      expect(isReadmeHtmlWrapperLine('<p align="center">'), isTrue);
      expect(isReadmeHtmlWrapperLine('</p>'), isTrue);
      expect(isReadmeHtmlWrapperLine('<sub>说明</sub>'), isFalse);
    });

    test('居中意图与容器开闭标签', () {
      expect(readmeRequestsCenter('<p align="center">'), isTrue);
      expect(readmeRequestsCenter('align=center'), isTrue);
      expect(readmeRequestsCenter('<div>'), isFalse);
      expect(readmeWrapperTag('</p>'), (name: 'p', closing: true));
      expect(readmeWrapperTag('<div align="center">'),
          (name: 'div', closing: false));
      expect(readmeWrapperTag('<br><br>'), isNull);
    });
  });

  group('splitReadmeBlocks', () {
    test('并排图片块：宽度保留、居中记住、标注文字回到正文', () {
      final List<ReadmeBlock> blocks = splitReadmeBlocks('''
## 看看它长什么样

<p align="center">
  <img src="docs/images/readme/welcome.png" width="250">
  <img src="docs/images/readme/home.png" width="250">
</p>
<p align="center"><sub>首次启动 · 首页</sub></p>
''');
      expect(blocks.length, 3, reason: '正文 / 图片块 / 正文');
      expect(blocks[0].markdown!.contains('看看它长什么样'), isTrue);
      final List<ReadmeHtmlImage> imgs = blocks[1].images!;
      expect(imgs.length, 2);
      expect(imgs[0].src, 'docs/images/readme/welcome.png');
      expect(imgs[0].width, 250);
      expect(blocks[1].center, isTrue);
      expect(blocks[2].markdown!.contains('首次启动'), isTrue);
      expect(blocks[2].markdown!.contains('<img'), isFalse);
    });

    test('围栏里的 <img> 原样留在正文（不得被切成图片块）', () {
      final List<ReadmeBlock> blocks = splitReadmeBlocks(
        '```html\n<img src="in-code.png" width="100">\n```\n',
      );
      expect(blocks.length, 1);
      expect(blocks[0].images, isNull);
      expect(blocks[0].markdown!.contains('in-code.png'), isTrue);
    });

    test('注释里的 <img> 不产图；无图文本只有一块（保持单个 MarkdownBody）', () {
      expect(
        splitReadmeBlocks('<!--\n<img src="x.png" width="100">\n-->\n正文')
            .every((ReadmeBlock b) => b.images == null),
        isTrue,
      );
      final List<ReadmeBlock> plain = splitReadmeBlocks('# 标题\n\n正文内容');
      expect(plain.length, 1);
      expect(plain[0].markdown, '# 标题\n\n正文内容');
    });

    test('链接包着的图：`<a href>` 行被跳过、图仍成块', () {
      final List<ReadmeBlock> blocks = splitReadmeBlocks('''
<p align="center">
  <a href="https://example.com">
    <img src="https://example.com/x.png" alt="contributors" width="520">
  </a>
</p>
''');
      final List<ReadmeBlock> imgBlocks =
          blocks.where((ReadmeBlock b) => b.images != null).toList();
      expect(imgBlocks.length, 1);
      expect(imgBlocks.first.images!.single.alt, 'contributors');
      expect(imgBlocks.first.images!.single.width, 520);
      expect(
        blocks.any((ReadmeBlock b) =>
            b.markdown != null && b.markdown!.contains('<a href')),
        isFalse,
        reason: '被跳过的容器行若回到正文，净化后会留下空壳',
      );
    });
  });

  group('仓库 README 里的截图真的拿得到', () {
    test('docs/images/readme/*.png 都被 README 引用且文件存在', () {
      final String readme = File('README.md').readAsStringSync();
      final Set<String> referenced = <String>{};
      for (final ReadmeBlock block in splitReadmeBlocks(readme)) {
        for (final ReadmeHtmlImage img
            in block.images ?? const <ReadmeHtmlImage>[]) {
          referenced.add(img.src);
        }
      }
      final List<String> local =
          referenced.where((String s) => !s.contains('://')).toList()..sort();
      expect(local.isNotEmpty, isTrue, reason: 'README 里有相对路径截图');
      for (final String src in local) {
        expect(File(src).existsSync(), isTrue, reason: '$src 必须真实存在');
      }
      final List<String> onDisk = Directory('docs/images/readme')
          .listSync()
          .whereType<File>()
          .map((File f) => f.path.replaceAll('\\', '/'))
          .toList()
        ..sort();
      expect(
        local,
        onDisk,
        reason: '目录里每张截图都要在 README 里露面（否则是死文件），反之亦然',
      );
    });

    test('相对图 → raw 地址；/根路径走仓库根；../ 越界拒绝', () {
      final Uri raw = githubRawBase('OGL-Teams/OhGithubLost');
      expect(raw.toString(),
          'https://raw.githubusercontent.com/OGL-Teams/OhGithubLost/HEAD/');
      expect(
        resolveReadmeImageUri('docs/images/readme/home.png', base: raw)
            .toString(),
        'https://raw.githubusercontent.com/OGL-Teams/OhGithubLost/HEAD/'
        'docs/images/readme/home.png',
      );
      expect(resolveReadmeImageUri('/img.png', base: raw).toString(),
          'https://raw.githubusercontent.com/OGL-Teams/OhGithubLost/HEAD/img.png');
      expect(resolveReadmeImageUri('../other.png', base: raw), isNull);
      // API 字节路径用的仓库内相对路径与上面同源。
      expect(repoRelativePathOf(Uri.parse('./docs/images/readme/home.png')),
          'docs/images/readme/home.png');
      expect(
        githubRawBase('o/r', branch: 'main', dir: 'docs/images').toString(),
        'https://raw.githubusercontent.com/o/r/main/docs/images/',
      );
    });
  });

  group('分层（surface_audit R3）：全屏查看页在 pages 层', () {
    test('view 层图片构件不含导航交互 API', () {
      final String src = File(
        'lib/surface/view/widgets/content/readme_image.dart',
      ).readAsStringSync();
      final String code = src
          .split('\n')
          .where((String l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      expect(RegExp(r'\bNavigator\.(of|push|pushNamed|pop)\b').hasMatch(code),
          isFalse,
          reason: 'view 不得调 Navigator：点图全屏走 ReadmeImage.onOpen 回调');
      expect(code.contains('showReadmeImageViewer'), isFalse);
      expect(code.contains('ReadmeImageViewerPage'), isFalse);
      expect(code.contains('ReadmeImageOpenCallback'), isTrue,
          reason: '回调类型留在 view（页面层据此接线）');
    });

    test('页面层提供 showReadmeImageViewer / ReadmeImageViewerPage', () {
      final String page = File(
        'lib/surface/pages/readme_image_viewer_page.dart',
      ).readAsStringSync();
      expect(page.contains('Future<void> showReadmeImageViewer('), isTrue);
      expect(page.contains('class ReadmeImageViewerPage'), isTrue);
      expect(page.contains('Navigator.of(context).push'), isTrue);
      expect(page.contains('maybePop'), isTrue);
    });

    test('调用 ReadmeView 的页面都接上 onOpenImage', () {
      for (final String path in <String>[
        'lib/surface/pages/pull_page.dart',
        'lib/surface/pages/release_detail_page.dart',
        'lib/surface/pages/issue_page.dart',
        'lib/surface/pages/issue/issue_comments.dart',
        'lib/surface/pages/repo/code/repo_code_viewer.dart',
      ]) {
        final String src = File(path).readAsStringSync();
        final int views = 'ReadmeView('.allMatches(src).length;
        final int wired = 'onOpenImage:'.allMatches(src).length;
        expect(wired, views, reason: '$path 每个 ReadmeView 都要接 onOpenImage');
      }
    });
  });
}
