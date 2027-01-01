/// README 渲染鲁棒性（纯函数层）：链接 / 图片解析守卫、围栏、截断、折叠。
///
/// 覆盖 v29 的 P0 项：
/// - `Uri.decodeComponent` 畸形 `%` 不抛（此前在 `imageBuilder` 里直接红屏）；
/// - 未闭合围栏 / 混用围栏不再让净化失效；
/// - 截断不落在围栏中间（补关闭围栏），且截断说明不混进 `md`；
/// - 徽章行改成线性判定（不再有回溯炸弹）；
/// - scheme 白名单 + 相对地址"基址内"解析（`/x` 不掉到 host 根）。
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

  group('resolveReadmeUri', () {
    final Uri blob = Uri.parse('https://github.com/o/r/blob/main/');

    test('scheme 白名单（大小写无关），危险协议一律拒绝', () {
      expect(resolveReadmeUri('javascript:alert(1)'), isNull);
      expect(resolveReadmeUri('JavaScript:alert(1)'), isNull);
      expect(resolveReadmeUri('data:text/html,<b>x</b>'), isNull);
      expect(resolveReadmeUri('file:///etc/passwd'), isNull);
      expect(resolveReadmeUri('intent://x#Intent;end'), isNull);
      expect(resolveReadmeUri('java\nscript:alert(1)'), isNull);
      expect(resolveReadmeUri('https://example.com/a').toString(),
          'https://example.com/a');
      expect(resolveReadmeUri('HTTPS://example.com/a').toString(),
          'https://example.com/a');
      expect(resolveReadmeUri('mailto:a@b.c').toString(), 'mailto:a@b.c');
    });

    test('相对地址在基址目录内解析：/x 不再掉到 host 根，.. 不越界', () {
      expect(resolveReadmeUri('/LICENSE', base: blob).toString(),
          'https://github.com/o/r/blob/main/LICENSE');
      expect(resolveReadmeUri('docs/a.md', base: blob).toString(),
          'https://github.com/o/r/blob/main/docs/a.md');
      expect(resolveReadmeUri('../x.md', base: blob), isNull,
          reason: '越出基址目录必须拒绝（否则指向别的仓库）');
      expect(resolveReadmeUri('../../x.md', base: blob), isNull);
      expect(resolveReadmeUri('my file.md', base: blob).toString(),
          'https://github.com/o/r/blob/main/my%20file.md');
      final Uri? anchor = resolveReadmeUri('#安装', base: blob);
      expect(anchor, isNotNull);
      expect(Uri.decodeComponent(anchor!.fragment), '安装');
    });

    test('空串 / 裸域名 / 超长 href', () {
      expect(resolveReadmeUri(''), isNull);
      expect(resolveReadmeUri('   '), isNull);
      expect(resolveReadmeUri('example.com/a').toString(),
          'https://example.com/a');
      expect(resolveReadmeUri('https://a.com/${'x' * 2100}'), isNull,
          reason: '超长 href 会撞 Android Intent 的 Binder 限制');
    });
  });

  group('resolveReadmeImageUri', () {
    final Uri raw = Uri.parse('https://raw.githubusercontent.com/o/r/main/');

    test('/x 走基址目录、../ 越界拒绝、data: 拒绝', () {
      expect(resolveReadmeImageUri('/img.png', base: raw).toString(),
          'https://raw.githubusercontent.com/o/r/main/img.png');
      expect(resolveReadmeImageUri('sub/x.png', base: raw).toString(),
          'https://raw.githubusercontent.com/o/r/main/sub/x.png');
      expect(resolveReadmeImageUri('../../x.png', base: raw), isNull);
      expect(resolveReadmeImageUri('data:image/png;base64,AAAA'), isNull);
      expect(resolveReadmeImageUri('file:///sdcard/a.png'), isNull);
      expect(
          resolveReadmeImageUri('//cdn.example.com/y.png', base: raw)
              .toString(),
          'https://cdn.example.com/y.png');
      expect(resolveReadmeImageUri('x.png'), isNull, reason: '无基址的相对图');
    });
  });

  group('repoRelativePathOf', () {
    test('畸形 percent-encoding 不抛（旧实现 ArgumentError → 红屏）', () {
      expect(() => repoRelativePathOf(Uri.parse('a%ZZ.png')), returnsNormally);
      expect(repoRelativePathOf(Uri.parse('a%ZZ.png')), 'a%ZZ.png');
    });

    test('.. 段归一 / 越界拒绝 / 前导 ./ 与 / 去掉', () {
      expect(repoRelativePathOf(Uri.parse('../../etc/passwd')), '');
      expect(repoRelativePathOf(Uri.parse('sub/../x.png')), 'x.png');
      expect(repoRelativePathOf(Uri.parse('./docs/a.md')), 'docs/a.md');
      expect(repoRelativePathOf(Uri.parse('/docs/./a.md')), 'docs/a.md');
    });
  });

  group('isBadgeRowLine（线性判定）', () {
    test('徽章行', () {
      expect(
          isBadgeRowLine('[![badge](https://img.shields.io/x.svg)](https://x)'),
          isTrue);
      expect(isBadgeRowLine('[![a](b)](c)  [![d](e)](f)'), isTrue);
    });

    test('普通行 / 尾随杂字符 / 超长行', () {
      expect(isBadgeRowLine('正文'), isFalse);
      expect(isBadgeRowLine('  [![a](b)](c) x'), isFalse);
      expect(isBadgeRowLine('${'  [![a](b)](c)' * 15} x'), isFalse);
      expect(isBadgeRowLine('[![a](b)](c)' * 400), isFalse,
          reason: '超长行直接短路，不进扫描');
    });
  });

  group('sanitizeReadme / simplifyReadme', () {
    test('未闭合围栏自动闭合（净化不再因它失效）', () {
      final String md = simplifyReadme('```\ncode\n');
      expect(md.trim().endsWith('```'), isTrue);
      expect(md.contains('code'), isTrue);
    });

    test('~~~ 不会被 ``` 关闭（混用围栏）', () {
      final String md = simplifyReadme('~~~\n<div>a</div>\n```\n<div>b</div>');
      expect(md.contains('<div>b</div>'), isTrue,
          reason: '仍在 ~~~ 围栏内（代码块原样保留）');
      expect(md.trim().endsWith('~~~'), isTrue);
    });

    test('跨行 HTML 注释被清除；script/style 内容不泄漏', () {
      expect(simplifyReadme('a\n<!-- hidden\nmore -->\nb').contains('hidden'),
          isFalse);
      expect(
          simplifyReadme('<script>alert(1)</script>\ntext').contains('alert'),
          isFalse);
      expect(
          simplifyReadme('<style>body{color:red}</style>\nx').contains('body{'),
          isFalse);
    });

    test('未知 <…> 转义成文本（不静默丢内容）', () {
      expect(simplifyReadme('a <y && y> b').contains('&lt;y && y>'), isTrue);
      expect(simplifyReadme('a <y && y> b').contains(' b'), isTrue);
    });

    test('截断切在围栏内时补关闭围栏，且说明不混进 md', () {
      final String src =
          '```\n${List<String>.filled(300, 'line of code here').join('\n')}\n```';
      final ReadmeSanitizeResult r = sanitizeReadme(src, maxChars: 200);
      expect(r.truncated, isTrue);
      expect(r.md.trimRight().endsWith('```'), isTrue,
          reason: '截断后的代码块必须成对，否则后续说明会被吞进代码块');
      expect(r.md.contains('已截断'), isFalse, reason: '说明由独立 Widget 渲染');
      final String legacy = simplifyReadme(src, maxChars: 200);
      expect(legacy.split('---').first.trimRight().endsWith('```'), isTrue);
      expect(legacy.contains('已截断'), isTrue);
    });

    test('超长单行 / 超深嵌套 / 空输入不抛', () {
      final String long = 'x' * 50000;
      final ReadmeSanitizeResult r = sanitizeReadme(long, maxChars: 500);
      expect(r.truncated, isTrue);
      expect(r.md.length <= 520, isTrue);
      expect(simplifyReadme('${'>' * 200} x').length < 40, isTrue);
      expect(simplifyReadme(''), '');
      expect(simplifyReadme('   \n\n  '), '');
      expect(sanitizeReadme('abc').truncated, isFalse);
    });

    test('构造化输入不回溯爆炸', () {
      final Stopwatch sw = Stopwatch()..start();
      simplifyReadme('${'  [![a](b)](c)' * 15} x');
      simplifyReadme('<a ' * 5000);
      simplifyReadme('<!--' * 2000);
      sw.stop();
      expect(sw.elapsedMilliseconds < 500, isTrue, reason: '线性判定，不该出现秒级卡顿');
    });

    test('幂等：净化两次结果一致', () {
      for (final String src in <String>[
        '<!-- c -->\n<div align="center">标题</div>\n```\n<div>x</div>\n```',
        'a <y && y> b\n\n\n\n正文 ![logo](logo.png) 结束',
      ]) {
        final String once = simplifyReadme(src);
        expect(simplifyReadme(once), once);
      }
    });
  });

  group('foldReadme（块边界折叠）', () {
    test('超长代码块折叠后围栏成对', () {
      final String src = '```\n${'x\n' * 600}```';
      final String folded = foldReadme(src, maxChars: 1200);
      expect(folded.endsWith('…'), isTrue);
      expect('```'.allMatches(folded).length.isEven, isTrue,
          reason: '折叠不能切出未闭合围栏');
    });

    test('短文本原样；长散文按安全边界切', () {
      expect(foldReadme('hi', maxChars: 1200), 'hi');
      final String prose =
          List<String>.filled(200, 'paragraph text here').join('\n\n');
      final String folded = foldReadme(prose, maxChars: 300);
      expect(folded.length <= 400, isTrue);
      expect(folded.endsWith('…'), isTrue);
    });
  });
}
