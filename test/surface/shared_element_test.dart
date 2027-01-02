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
import 'package:ohgithublost/surface/view/motion/animations.dart';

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

  group('v30 批3-A：单侧共享元素补齐（P0-1a / b / c）', () {
    test('搜索结果页的仓库命中行与仓库页成对（P0-1a）', () {
      // 此前只 push 了 `sharedScope: 'search'`，结果行却没包 Hero →
      // 目标侧 Hero 是单向死代码（永不飞行）。
      final String results = _src('search/search_results.dart');
      expect(results.contains('ogLSharedTagRepoIcon'), isTrue,
          reason: '仓库命中行必须包图标共享元素（来源侧）');
      expect(results.contains('ogLSharedTagRepoTitle'), isTrue,
          reason: '仓库命中行必须包标题共享元素（来源侧）');
      expect(results.contains("scope: 'search'"), isTrue,
          reason: 'scope 必须与发现页仓库卡同族（search）');
      expect(results.contains("_isRepoRow(hit) ? 'search' : ''"), isTrue,
          reason: '推进仓库页的 scope 必须随「行内是否挂 Hero」变化：'
              '文件命中行没有源侧 Hero → 传空串关掉目标侧 Hero');
    });

    test('发现页只有仓库卡那条边走共享元素，动态流边明确不做（P0-1b）', () {
      // 动态流卡片（`_FeedCard`）没有任何 Hero，且标题是事件摘要 ≠ 仓库名；
      // 按 gist 先例不硬凑 → 该边传空 scope（两端都不挂），不能落默认 `home`。
      final String discover = _src('search/search_discover.dart');
      expect("sharedScope: 'search'".allMatches(discover).length, 1,
          reason: '只允许仓库卡边（_openRepo）用 search scope');
      expect(discover.contains("sharedScope: ''"), isTrue,
          reason: '动态流边必须显式关闭共享元素，而不是留目标侧单向 Hero');
    });

    test('用户主页仓库卡与仓库页成对（scope: user，P0-1c）', () {
      final String user = _src('user_page.dart');
      expect(user.contains('ogLSharedTagRepoIcon'), isTrue,
          reason: '仓库卡必须包图标共享元素（来源侧）');
      expect(user.contains('ogLSharedTagRepoTitle'), isTrue,
          reason: '仓库卡必须包标题共享元素（来源侧）');
      expect(user.contains("scope: 'user'"), isTrue,
          reason: '来源侧 tag 必须用 user scope');
      expect(user.contains("sharedScope: 'user'"), isTrue,
          reason: '自身递归 / 推仓库页时必须传同一 scope');
    });

    test('非首页来源推仓库页时必须显式交代 scope（不落默认 home）', () {
      // 落默认 `home` 会误接首页仓库卡的 Hero（首页与本页的仓库无关）。
      for (final String f in <String>[
        'user_page.dart',
        'search/search_results.dart',
        'search/search_discover.dart',
      ]) {
        final String s = _src(f);
        expect(s.contains('RepoPage('), isTrue, reason: '$f 应包含仓库页跳转');
        expect(s.contains('sharedScope:'), isTrue,
            reason: '$f 推仓库页必须显式传 sharedScope');
      }
    });

    test('新增两处仓库共享图标形态与仓库页一致（裸 Icon · md · onSurfaceVariant）', () {
      for (final String f in <String>[
        'search/search_results.dart',
        'user_page.dart',
      ]) {
        final String s = _src(f);
        final int at = s.indexOf('ogLSharedTagRepoIcon');
        expect(at, greaterThan(0), reason: '$f 缺少仓库图标共享元素');
        final String around = s.substring(at, at + 900);
        expect(around.contains('OgLTonalIcon'), isFalse,
            reason: '$f 共享图标不得用带方形底的 OgLTonalIcon');
        expect(around.contains('OgLIconSize.md'), isTrue,
            reason: '$f 共享图标尺寸必须与仓库页一致（OgLIconSize.md）');
        expect(around.contains('onSurfaceVariant'), isTrue,
            reason: '$f 共享图标颜色必须与仓库页一致（onSurfaceVariant）');
      }
    });

    test('空 scope = 该边不做共享：仓库页目标侧也不挂 Hero', () {
      final String repo = _src('repo_page.dart');
      expect(repo.contains('sharedScope.isNotEmpty'), isTrue,
          reason: '仓库页必须按 scope 是否为空决定挂不挂 Hero，'
              '否则「不做共享」的边又会留下单向死代码');
    });

    test('用户实体仍无共享元素（`ogLSharedTagUser*` 尚未建立）', () {
      // 用户头像 / 登录名的 tag 工厂还没建（在 `animations.dart`，本批不可改）。
      // 既然没有工厂，任何页面都不得自己拼裸 tag —— 明确不做，而非半成品。
      final String repo = _src('repo/repo_shared.dart');
      final String insights = _src('repo_insights_page.dart');
      expect(repo.contains("'ogl-user-"), isFalse);
      expect(insights.contains("'ogl-user-"), isFalse);
    });
  });

  group('v30 批3-B：共享标题文案两侧一致（P1-1）', () {
    // ★ 飞行外壳只淡入 `toHero.child`（`animations.dart` 的 `_ogLSharedFlight`）。
    //   两侧文案只要差一个字符，起飞瞬间文字就被换掉 —— 是"看得见的跳变"。
    //   做法：文案收敛成 `animations.dart` 里的纯函数，两侧调用**同一个函数**，
    //   编号 / 状态等挪到非共享的独立元素里（不为了对齐栽掉标题）。
    const List<List<String>> pairs = <List<String>>[
      <String>[
        'repo/repo_issues_tab.dart',
        'issue_page.dart',
        'ogLSharedNumberedTitle',
      ],
      <String>[
        'repo/repo_pulls_tab.dart',
        'pull_page.dart',
        'ogLSharedNumberedTitle',
      ],
      <String>[
        'repo/repo_releases_tab.dart',
        'release_detail_page.dart',
        'ogLSharedReleaseTitle',
      ],
      <String>[
        'repo/repo_commits_tab.dart',
        'commit_page.dart',
        'ogLSharedCommitTitle',
      ],
      <String>[
        'repo/repo_actions_tab.dart',
        'action_run_page.dart',
        'ogLSharedRunTitle',
      ],
    ];

    test('5 对共享标题：源侧与目标侧调用同一个文案函数', () {
      for (final List<String> pair in pairs) {
        final String source = _src(pair[0]);
        final String target = _src(pair[1]);
        expect(source.contains(pair[2]), isTrue,
            reason: '${pair[0]}（来源侧共享标题）必须调用 ${pair[2]}');
        expect(target.contains(pair[2]), isTrue,
            reason: '${pair[1]}（目标侧应用栏）必须调用同一个 ${pair[2]}，'
                '否则飞行中换字');
      }
    });

    test('文案函数输出（两侧逐字符一致，语义不丢）', () {
      expect(ogLSharedNumberedTitle(7, '标题'), '#7 标题');
      expect(ogLSharedReleaseTitle('v1.0.0', '夏日版'), 'v1.0.0 · 夏日版');
      expect(ogLSharedReleaseTitle('v1.0.0', null), 'v1.0.0');
      expect(ogLSharedReleaseTitle('v1.0.0', ''), 'v1.0.0');
      expect(ogLSharedCommitTitle('fix: 崩溃', 'a1b2c3d'), 'fix: 崩溃');
      expect(ogLSharedCommitTitle('', 'a1b2c3d'), 'a1b2c3d');
      expect(ogLSharedRunTitle('CI', 'build.yml'), 'CI');
      expect(ogLSharedRunTitle('', 'build.yml'), 'build.yml');
    });

    test('议题 / PR：目标侧不再只显示 `#N`', () {
      final String issue = _src('issue_page.dart');
      final String pull = _src('pull_page.dart');
      expect(issue.contains("Text('#\$_number'"), isFalse,
          reason: '议题应用栏此前只渲染 `#N`，与列表行 `#N 标题` 不一致');
      expect(pull.contains("'#\${widget.number}'"), isFalse,
          reason: 'PR 应用栏此前只渲染 `#N`，与列表行 `#N 标题` 不一致');
    });

    test('提交：目标侧不再只显示短 SHA（完整 SHA 仍在正文卡片里）', () {
      final String page = _src('commit_page.dart');
      expect(page.contains('commit.sha'), isTrue,
          reason: '完整 SHA 仍应在正文卡片里（标题共享的是 commit message 首行）');
      expect(page.contains('commit.message'), isTrue, reason: '完整提交信息仍在正文里');
      expect('ghShortSha'.allMatches(page).length, 1,
          reason: '短 SHA 只作为标题为空时的兜底出现，不再独占应用栏');
    });

    test('运行：`#N` 编号挪到正文（非共享元素），信息不丢', () {
      final String page = _src('action_run_page.dart');
      final int appBar = page.indexOf('ogLSharedTagRunTitle');
      final int numberAt = page.indexOf("_t('runNumber'");
      expect(appBar, greaterThan(0));
      expect(numberAt, greaterThan(appBar),
          reason: '编号必须在应用栏之后（正文里）出现，不应再占共享标题');
    });
  });

  group('v30 批3-B：共享 tag 工厂（P1-9）', () {
    test('文件 / 草稿 / 工作流 的 tag 工厂落在 animations.dart 且格式固定', () {
      final String anim =
          File('lib/surface/view/motion/animations.dart').readAsStringSync();
      for (final String fn in <String>[
        'ogLSharedTagFilePath',
        'ogLSharedTagDraft',
        'ogLSharedTagWorkflow',
      ]) {
        expect(anim.contains('String $fn('), isTrue,
            reason: '$fn 应由 animations.dart 单点产出（tag 工厂唯一出产地）');
      }
      expect(ogLSharedTagFilePath('o/r', 'lib/main.dart'),
          'ogl-file-title:o/r:lib/main.dart');
      expect(ogLSharedTagDraft('d1'), 'ogl-draft-title:d1');
      expect(ogLSharedTagWorkflow('o/r', 'ci.yml'),
          'ogl-workflow-title:o/r:ci.yml');
    });

    test('pages 层不写裸 `ogl-` tag 字面量（预加载组 `ogl-tab-` 除外）', () {
      // 裸字符串 tag 是"单向死代码"的常见成因：两侧各写各的（拼错了也不会报错）。
      // 这里扫全部页面文件，只放行 `AnimPreloadBoundary` 的 `ogl-tab-<tab>` 组名
      // （它不是 Hero tag，且由 `client_shell.dart` / `dashboard_page.dart` 自带）。
      final List<String> offenders = <String>[];
      for (final FileSystemEntity e
          in Directory('lib/surface/pages').listSync(recursive: true)) {
        if (e is! File || !e.path.endsWith('.dart')) {
          continue;
        }
        final String src = e.readAsStringSync();
        for (final int at in "'ogl-".allMatches(src).map(
              (Match m) => m.start,
            )) {
          final String rest = src.substring(at);
          if (rest.startsWith("'ogl-tab-")) {
            continue;
          }
          offenders.add('${e.path}:${rest.split('\n').first}');
        }
      }
      expect(offenders, isEmpty,
          reason: '共享元素 tag 一律走 animations.dart 的 ogLSharedTag* 工厂：'
              '$offenders');
    });
  });
}
