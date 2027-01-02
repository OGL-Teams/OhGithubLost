/// 展示层 · **共享元素（跨页组件变形）** 的成对性回归锁。
///
/// 背景：`Hero` 只有在「当前路由」与「目标路由」上**同时**存在同 tag 的实例
/// 时才会飞。此前项目只在首页包了 `OgLSharedTitle`、仓库页没包——单向 Hero
/// 是**死代码**：不报错、也永远不动，于是"共享元素"看起来"没实现"。
///
/// 这里用源码级断言把已知的共享 tag 前缀钉成"必须两侧都有"，避免再出现
/// 单向死代码。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _src(String relative) =>
    File('lib/surface/pages/$relative').readAsStringSync();

/// 搜索页已拆为入口壳 + `search/` 三件（v28.6）：静态断言要读全部源码。
String _srcSearch() => <String>[
      _src('search_page.dart'),
      _src('search/search_discover.dart'),
      _src('search/search_results.dart'),
      _src('search/search_shared.dart'),
    ].join('\n');

/// 议题页已拆为入口壳 + `issue/` 切片（v28.6）。
String _srcIssue() => <String>[
      _src('issue_page.dart'),
      for (final String f in <String>[
        'issue/issue_meta.dart',
        'issue/issue_comments.dart',
        'issue/issue_actions.dart',
        'issue/issue_dialogs.dart',
      ])
        _src(f),
    ].join('\n');

void main() {
  group('共享元素成对性', () {
    test('仓库标题 tag：首页与仓库页都必须使用', () {
      final String dashboard = _src('dashboard_page.dart');
      final String repo = _src('repo_page.dart');
      expect(dashboard.contains('ogLSharedTagRepoTitle'), isTrue,
          reason: '首页仓库行应把标题包成共享元素（来源侧）');
      expect(repo.contains('ogLSharedTagRepoTitle'), isTrue,
          reason: '仓库页标题应使用同一 tag（目标侧），否则 Hero 永不飞行');
    });

    test('仓库图标 tag：首页与仓库页都必须使用', () {
      final String dashboard = _src('dashboard_page.dart');
      final String repo = _src('repo_page.dart');
      expect(dashboard.contains('ogLSharedTagRepoIcon'), isTrue);
      expect(repo.contains('ogLSharedTagRepoIcon'), isTrue);
    });

    test('首页与发现页必须使用**不同的 scope**（底栏 IndexedStack 同时存活）', () {
      // ★ 关键风险：client_shell 用 IndexedStack，首页 / 发现页**同时挂载**在
      //   同一个路由里。两页若用同一 Hero tag，Flutter 会断言
      //   "multiple heroes share the same tag"。
      //
      //   解法不是"发现页不准用"，而是**按来源分 scope**：tag = 前缀 + scope +
      //   key。这样两页可以各自接力，互不冲突。
      final String dashboard = _src('dashboard_page.dart');
      final String search = _srcSearch();
      expect(dashboard.contains("scope: 'search'"), isFalse,
          reason: '首页必须用默认 scope（home）');
      expect(search.contains("scope: 'search'"), isTrue,
          reason: '发现页必须显式使用 search scope');
    });

    test('仓库页按来源 scope 解析 tag（否则 Hero 静默不飞）', () {
      final String repo = _src('repo_page.dart');
      expect(repo.contains('widget.sharedScope'), isTrue,
          reason: '两侧 tag 必须由同一个 scope 生成，否则永不匹配');
    });

    test('议题标题 tag：仓库议题行与议题详情页都必须使用', () {
      // ★ repo 页已按 Feature Slice 拆分：议题行在 repo/repo_issues_tab.dart。
      final String repo =
          _src('repo_page.dart') + _src('repo/repo_issues_tab.dart');
      final String issue = _srcIssue();
      expect(repo.contains('ogLSharedTagIssueTitle'), isTrue,
          reason: '仓库议题列表行应把标题包成共享元素（来源侧）');
      expect(issue.contains('ogLSharedTagIssueTitle'), isTrue,
          reason: '议题详情应用栏应使用同一 tag（目标侧）');
    });

    test('发现页打开议题时不传 sharedTitleKey（无来源行可接力）', () {
      // 发现页的议题没有对应的列表行，传 key 会让目标侧有 Hero 而来源侧
      // 没有 → 仍然只是"单向死代码"，不如明确不传。
      final String search = _srcSearch();
      expect(search.contains('sharedTitleKey'), isFalse);
    });

    test('共享 tag 由函数生成（不写裸字符串，避免两侧拼写不一致）', () {
      // 裸字符串 tag 是"单向死代码"最常见的成因：两侧各写各的。
      expect(_src('dashboard_page.dart').contains("'ogl-repo"), isFalse,
          reason: '首页不应再出现裸 tag 字面量');
      expect(_src('repo_page.dart').contains("'ogl-repo"), isFalse,
          reason: '仓库页不应再出现裸 tag 字面量');
    });

    test('gist 标题不共享（两侧都为 0 —— 此前是详情页单侧的断言死代码）', () {
      // ★ v29 2批A C1：`gists_page` 只共享了图标，标题从未包过；详情页应用栏
      //   却用了 `ogLSharedTagGistTitle` → 单向 Hero 永不飞行。且详情页标题
      //   文案是静态「Gist 详情」，与列表行的 gist 描述内容不同（就算补上
      //   源侧，飞行中文字也会被换掉）。因此明确**不共享标题**，只共享图标。
      final String list = _src('gists_page.dart');
      final String detail = _src('gist_detail_page.dart');
      expect(list.contains('ogLSharedTagGistTitle'), isFalse);
      expect(detail.contains('ogLSharedTagGistTitle'), isFalse,
          reason: '详情页不得再单侧声明 gist 标题共享元素');
      // 图标共享仍然成对（列表行 ↔ 详情页应用栏）。
      expect(list.contains('ogLSharedTagGistIcon'), isTrue);
      expect(detail.contains('ogLSharedTagGistIcon'), isTrue);
    });

    test('设置入口 / 设置子页的图标与标题 tag 成对', () {
      final String root = _src('settings_page.dart');
      final String section = _src('settings_section_page.dart');
      expect(root.contains('ogLSharedTagSettingsIcon'), isTrue);
      expect(section.contains('ogLSharedTagSettingsIcon'), isTrue);
      expect(root.contains('ogLSharedTagSettingsTitle'), isTrue);
      expect(section.contains('ogLSharedTagSettingsTitle'), isTrue);
    });

    test('仓库图标的两端形态一致（同一尺寸，不再一端带 tonal 方形底）', () {
      // ★ v29 2批A C2：Hero 飞行期间只淡入 `toHero.child`。源侧是
      //   `OgLTonalIcon(size: 36, iconSize: 18)`、目标侧是裸 `Icon(size: md)`
      //   时，方形底在起飞瞬间消失、图标尺寸跳变。两侧必须是同一形态。
      final String search = _src('search/search_shared.dart');
      final String repo = _src('repo_page.dart');
      final int iconTag = search.indexOf('ogLSharedTagRepoIcon');
      expect(iconTag, greaterThan(0));
      final String around = search.substring(iconTag, iconTag + 900);
      expect(around.contains('OgLTonalIcon'), isFalse,
          reason: '搜索卡共享图标不得再用带方形底的 OgLTonalIcon');
      expect(around.contains('OgLIconSize.md'), isTrue,
          reason: '搜索卡共享图标尺寸应与仓库页一致（OgLIconSize.md）');
      expect(repo.contains('OgLIconSize.md'), isTrue);
    });

    test('gist 图标的两端形态一致（同为裸 Icon · md 尺寸 · onSurfaceVariant）', () {
      // ★ v29 B10 批2-A（P1-2）：源侧此前是 `OgLTonalIcon`（40dp 音调方形底 +
      //   20dp 图标）、目标侧是裸 `Icon(size: md)` —— Hero 飞行只淡入目标子控件，
      //   方形底会在起飞瞬间消失、图标尺寸跳变。两侧必须是同一形态。
      final String list = _src('gists_page.dart');
      final String detail = _src('gist_detail_page.dart');
      final int listTag = list.indexOf('ogLSharedTagGistIcon');
      final int detailTag = detail.indexOf('ogLSharedTagGistIcon');
      expect(listTag, greaterThan(0));
      expect(detailTag, greaterThan(0));
      final String listAround = list.substring(listTag, listTag + 700);
      final String detailAround = detail.substring(detailTag, detailTag + 700);
      expect(listAround.contains('OgLTonalIcon'), isFalse,
          reason: 'gist 列表行共享图标不得再用带方形底的 OgLTonalIcon');
      expect(listAround.contains('OgLIconSize.md'), isTrue,
          reason: 'gist 列表行共享图标尺寸应与详情页一致（OgLIconSize.md）');
      expect(detailAround.contains('OgLIconSize.md'), isTrue,
          reason: 'gist 详情页共享图标尺寸必须是 OgLIconSize.md');
      expect(detailAround.contains('onSurfaceVariant'), isTrue,
          reason: 'gist 详情页共享图标取 onSurfaceVariant（两端同色）');
    });
  });
}
