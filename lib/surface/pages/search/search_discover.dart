/// L3 展示级 · 发现页（`DiscoverPage`）：动态 / 推荐 / Issues 三个左右滑动的子标签。
///
/// v29 重写（用户需求「发现页面代码完全重写，改为小红书类似布局」）：
///
/// - 三个 tab 的数据源、分页、世代替换、失败回滚、已读标记、路由分发
///   **逐条保留**（见 `discover_card.dart` / `discover_layout.dart`）；
/// - 呈现层从「紧凑行清单 + 等高双列网格」统一改成**小红书式双列瀑布流**：
///   不等高卡片、两列错落、圆角承载面、标题 → 摘要 → meta 分层，
///   实现在 `discover_layout.dart`（装箱 + 分块 `SliverList`）与
///   `discover_card_view.dart`（三类卡片渲染）；
/// - 本文件只负责**状态机 + 数据 + 路由**（原 1229 行 → 薄壳），
///   三个 tab 的构建方法名 `_buildFeedTab` / `_buildRecommendedTab` /
///   `_buildIssuesTab` 与段注释保持原样（回归断言锚点）。
///
/// 共用小件（`_t` / 骨架 / 推荐卡 / 搜索命中）在 `search_shared.dart`；
/// 搜索结果页在 `search_results.dart`（两页都为 `search_page.dart` 的
/// `export` 透出，外部 import 路径与构造签名不变）。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../kernel/log/og_l_log_file.dart';
import '../../controller/feedback/clipboard_x.dart';
import '../../controller/feedback/error_presenter.dart';
import '../../controller/feedback/link_opener.dart';
import '../../controller/feedback/notifier.dart';
import '../../controller/feedback/overlays.dart';
import '../../controller/format/gh_format.dart';
import '../../controller/state/async_controller.dart';
import '../../core/i18n/og_l_i18n.dart';
import '../../surface_bridge.dart';
import '../../types.dart';
import '../../view/async/async_view.dart';
import '../../view/async/progress_ring.dart';
import '../../view/motion/animations.dart';
import '../../view/og_l_app_bar.dart';
import '../../view/refresh_indicator.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_space.dart';
import '../../view/widgets/rows/discover_rows.dart';
import '../issue_page.dart';
import '../pull_page.dart';
import '../repo_page.dart';
import './discover_card.dart';
import './discover_card_view.dart';
import './discover_layout.dart';
import './discover_skeleton.dart';
import './search_results.dart';
import './search_shared.dart';

/// 保持与拆分前一致的 `_t` 绑定（i18n_key_audit 也从本文件分片名识别）。
String _t(String key, [Map<String, Object?>? args]) => ogLSearchT(key, args);

/// 发现页。
class DiscoverPage extends StatefulWidget {
  /// 创建页面。
  const DiscoverPage({required this.surface, super.key});

  /// 表面桥。
  final SurfaceBridge surface;

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage>
    with SingleTickerProviderStateMixin {
  /// 三个子标签：**动态 / 推荐 / Issues**（左右滑动，仿仓库页 TabBar）。
  late final TabController _tab = TabController(length: 3, vsync: this);

  /// **动态**：GitHub 官方 `/notifications` 通知流（一次请求，
  /// 不再是逐 star 仓库轮询 N 次）。
  AsyncController<List<Map<String, dynamic>>>? _feed;

  /// **推荐**：高星仓库分页列表（滚动到底自动加载更多）。
  final List<GhRepo> _repos = <GhRepo>[];
  final Map<String, String> _readmeOf = <String, String>{};
  final Map<String, String?> _versionOf = <String, String?>{};
  int _repoPage = 1;

  /// ★ B6-A-01：推荐 tab 的世代计数——分类切换 / 下拉刷新时自增，
  ///   在途 `_loadMoreRepos()` 回写前校验，防止旧分类数据混入新列表。
  int _repoGeneration = 0;
  bool _repoLoading = false;
  bool _repoDone = false;
  Object? _repoError;
  final ScrollController _repoScroll = ScrollController();

  /// 推荐 tab 的分类筛选（0 热门 / 1 TypeScript / 2 Dart / 3 Flutter / 4 Rust）。
  int _repoCategory = 0;

  /// 分类 → 搜索限定词（热门不给限定符）。
  static const List<String> _kCategoryQueries = <String>[
    'stars:>10000',
    'language:TypeScript stars:>5000',
    'language:Dart stars:>2000',
    'topic:flutter stars:>2000',
    'language:Rust stars:>3000',
    'language:Python stars:>5000',
    'language:Go stars:>3000',
    'language:JavaScript stars:>5000',
  ];

  /// 动态 tab：只看未读。
  bool _feedUnreadOnly = false;

  /// 动态 tab：标记全部已读进行中。
  bool _markingAllFeed = false;

  /// Issues 聚合（保留原有语义）。
  AsyncController<List<Map<String, dynamic>>>? _issues;
  final Set<String> _mineUrls = <String>{};
  final Set<String> _starUrls = <String>{};
  int _issuesFilter = 0;

  /// 页面状态版本号：三个 tab 的数据区**壳实例恒定**（见 [_tabPages]），
  /// 页面 rebuild 不再重建壳的 `build` —— 内容刷新靠这条通知驱动。
  ///
  /// ★ v29 b8-C（「动画闪回」根因 1）：`TabBarView` 在父级每次 rebuild 时都会
  ///   给 `children` 重新套 `KeyedSubtree`（`ensureUniqueKeysForList`）；只要
  ///   传进去的 widget 实例变了，整页就被**卸载重挂** → 数据区的入场淡入
  ///   （`OgLReveal`）重播一次。壳实例恒定后这条重播路径不再存在。
  final ValueNotifier<int> _revision = ValueNotifier<int>(0);

  /// 三个 tab 的数据区壳：**只建一次**（见 [_revision]）。
  late final List<Widget> _tabPages = <Widget>[
    _DiscoverTabShell(revision: _revision, builder: _buildFeedTab),
    _DiscoverTabShell(revision: _revision, builder: _buildRecommendedTab),
    _DiscoverTabShell(revision: _revision, builder: _buildIssuesTab),
  ];

  /// 已播过入场的数据区（`feed` / `repos` / `issues`）。
  ///
  /// ★ v29 b8-C（根因 2）：入场只在**每个数据区的首个数据帧**播一次；之后无论
  ///   是刷新、分页追加、切 tab 回来还是别的 rebuild，都按静态渲染
  ///   （`animateChunks: 0`）。账本放在页面 State 上，而不是只靠
  ///   `OgLReveal._shown` —— 子树一旦被卸载重挂（划走 tab / 列数变化），
  ///   子树里的标记就没了，入场会重播。
  final Set<String> _entranceDone = <String>{};

  /// 入场窗口内的数据区（窗口结束才转静态，避免动画中途被切断）。
  final Set<String> _entranceLive = <String>{};

  /// 入场窗口计时器（`dispose` 里取消，避免回调持有已卸载的 State）。
  final Map<String, Timer> _entranceTimers = <String, Timer>{};

  @override
  void initState() {
    super.initState();
    _repoScroll.addListener(_onRepoScroll);
    _feed = _makeFeedController();
    unawaited(_feed!.load());
    unawaited(_loadMoreRepos());
    unawaited(_loadIssues());
  }

  /// 造一个 Feed 控制器（★ v29 P1 · V2-42：抽成方法，`_buildFeedTab` 的兜底
  /// 失败态「重试」也能重新造一个并加载 —— 此前该分支只有骨架，控制器一旦
  /// 没建起来，Feed tab 就永久停在加载态，既到不了空态也到不了错误态）。
  AsyncController<List<Map<String, dynamic>>> _makeFeedController() {
    return AsyncController<List<Map<String, dynamic>>>(
      label: _t('tabFeed'),
      isEmpty: (List<Map<String, dynamic>> value) => value.isEmpty,
      loader: () async {
        // ★ 修复「动态不可用」：不用 auth.state 判登录——它由壳的
        //   _check 异步填充，发现页初始化时可能仍是 unknown，且同值
        //   短路后不再有通知。直接探测登录事实（activeAccount 非空，
        //   读的是保险库元数据，结果可靠），未登录返回空（如实显示
        //   「暂无动态」，不发注定 401 的请求）。
        final account = await widget.surface.domain.auth.activeAccount();
        if (account == null) {
          return <Map<String, dynamic>>[];
        }
        // ★ 官方 API：GitHub 自己的通知流，覆盖关注/star/参与仓库的
        //   Release、Issue、PR 等新事项，按 updated_at 倒序（新的在上）。
        final List<Map<String, dynamic>> items = await widget.surface.domain.api
            .notifications(perPage: 30, all: true);
        return items
          ..sort((Map<String, dynamic> a, Map<String, dynamic> b) {
            final DateTime da = DateTime.tryParse(ghStr(a, 'updated_at')) ??
                DateTime.fromMillisecondsSinceEpoch(0);
            final DateTime db = DateTime.tryParse(ghStr(b, 'updated_at')) ??
                DateTime.fromMillisecondsSinceEpoch(0);
            return db.compareTo(da);
          });
      },
    );
  }

  /// Feed 兜底失败态的「重试」：没有控制器就现造一个，然后重新加载。
  Future<void> _retryFeed() async {
    final AsyncController<List<Map<String, dynamic>>> controller =
        _feed ?? _makeFeedController();
    _feed = controller;
    if (mounted) {
      _update(() {});
    }
    await controller.load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 依赖变化（字号 / 主题 / 语言 / 键盘）→ tab 壳的内容也得重建一次：
    // 壳实例恒定（见 [_tabPages]），内容模板读的是**本页**的 context。
    _scheduleTabRefresh();
  }

  @override
  void didUpdateWidget(covariant DiscoverPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 父级重建（语言 / 主题 / 换 surface）→ 同样要让壳的内容重建一次
    // （壳的 widget 实例恒定，父级 rebuild 不会驱动它的 `build`）。
    _scheduleTabRefresh();
  }

  /// 下一帧把三个 tab 壳的内容重建一次（不在 build 阶段通知）。
  void _scheduleTabRefresh() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _revision.value = _revision.value + 1;
      }
    });
  }

  /// 改状态并通知三个 tab 壳重建（替代裸 `setState`；见 [_revision]）。
  void _update(VoidCallback mutate) {
    setState(mutate);
    _revision.value = _revision.value + 1;
  }

  /// 该数据区此刻是否还要播入场（**每个数据区一生只播一次**）。
  ///
  /// 返回 `false` 时调用方传 `animateChunks: 0` → 瀑布流静态渲染，
  /// 任何 rebuild / 重挂都不会再淡入一遍。
  bool _entranceActive(BuildContext context, String scope) {
    if (_entranceDone.contains(scope)) {
      return false;
    }
    if (_entranceLive.add(scope)) {
      // 首个数据帧：播一次入场。窗口 = 最后一块的错峰延迟 + 一次淡入时长；
      // 窗口结束后转静态（不 setState —— 下一次 rebuild 自然读到）。
      final Duration window = OgLAnim.medium(context) +
          (OgLAnim.staggerOf(context, 3) ?? Duration.zero);
      _entranceTimers[scope]?.cancel();
      _entranceTimers[scope] = Timer(window, () {
        _entranceTimers.remove(scope);
        _entranceLive.remove(scope);
        _entranceDone.add(scope);
      });
    }
    return true;
  }

  @override
  void dispose() {
    // 显式移除再释放：ScrollController.dispose() 虽会清监听，但顺序写清楚
    // 可避免以后有人改成复用 controller 时静默泄漏。
    _repoScroll.removeListener(_onRepoScroll);
    for (final Timer timer in _entranceTimers.values) {
      timer.cancel();
    }
    _entranceTimers.clear();
    _revision.dispose();
    _tab.dispose();
    _repoScroll.dispose();
    _feed?.dispose();
    _issues?.dispose();
    super.dispose();
  }

  /// 滚动到距底部 400px 时自动加载下一页（**无限下拉刷新**）。
  void _onRepoScroll() {
    // ★ 已有错误时滚动不再自动重试（否则反复触发失败请求）、由尾行按钮
    //   显式重试。
    if (_repoError != null) {
      return;
    }
    if (_repoScroll.position.pixels >=
        _repoScroll.position.maxScrollExtent - 400) {
      unawaited(_loadMoreRepos());
    }
  }

  /// 分页拉推荐仓库，并为每张卡片补 README 切片 + 最新版本号。
  ///
  /// 两项补充都是**按需、限并发、失败不阻断**（小字没有也不影响卡片）；
  /// 按页合并一次 `setState`（原实现每卡一次 → 重建风暴）。
  Future<void> _loadMoreRepos() async {
    if (_repoLoading || _repoDone) {
      return;
    }
    _repoLoading = true;
    _repoError = null;
    final int myGeneration = _repoGeneration;
    if (mounted) {
      _update(() {});
    }
    try {
      final List<GhRepo> page = await widget.surface.domain.api.searchRepos(
        _kCategoryQueries[_repoCategory],
        perPage: 10,
        page: _repoPage,
      );
      // ★ B6-A-01：请求期间分类可能已切换 / 刷新可能已重置——旧世代
      //   的一切回写（列表、页码、README/版本缓存）全部丢弃。
      if (myGeneration != _repoGeneration) {
        return;
      }
      if (page.isEmpty) {
        // ★ v29 b8-C：首页空结果 = 这一维**真没有内容** —— 此时必须清掉旧列表
        //   （刷新 / 切分类在途时旧卡片仍留着），否则新分类空结果会被旧分类的
        //   卡片冒充，永远到不了「暂无推荐」。
        if (_repoPage == 1) {
          _repos.clear();
          _readmeOf.clear();
          _versionOf.clear();
        }
        _repoDone = true;
      } else {
        // ★ v29 b8-C：**首页（`_repoPage == 1`）整表替换而不是追加**。
        //   刷新 / 切分类前不再先 `_repos.clear()` —— 旧卡片在请求在途时
        //   仍留在屏幕上（不落骨架、不出现「数据 → 骨架 → 数据」的闪回），
        //   新数据到达后一次换新（旧世代已被 `_repoGeneration` 作废）。
        if (_repoPage == 1) {
          _repos.clear();
          _readmeOf.clear();
          _versionOf.clear();
        }
        // 3A-P2-9：跨页漂移会让同一 fullName 出现在两页 → 重复 Hero tag
        //   （debug 断言 / release 错飞）。按 fullName 去重，整页重复则停页。
        final Set<String> seen = _repos.map((GhRepo r) => r.fullName).toSet();
        int added = 0;
        for (final GhRepo repo in page) {
          if (seen.add(repo.fullName)) {
            _repos.add(repo);
            added++;
          }
        }
        if (added == 0) {
          _repoDone = true;
        }
        _repoPage++;
        if (page.length < 10) {
          _repoDone = true;
        }
        if (mounted) {
          _update(() {});
        }
        // 每页最多 10 个，串行补充即可（避免一次打满 Search 配额）。
        for (final GhRepo repo in page) {
          if (myGeneration != _repoGeneration) {
            return;
          }
          if (!_readmeOf.containsKey(repo.fullName)) {
            final String readme =
                await widget.surface.domain.api.readmeExcerpt(repo.fullName);
            if (myGeneration != _repoGeneration) {
              return;
            }
            _readmeOf[repo.fullName] = readme;
          }
          if (!_versionOf.containsKey(repo.fullName)) {
            final String? version =
                await widget.surface.domain.api.latestVersionOf(repo.fullName);
            if (myGeneration != _repoGeneration) {
              return;
            }
            _versionOf[repo.fullName] = version;
          }
        }
        if (mounted) {
          _update(() {});
        }
      }
    } on Object catch (error) {
      // ★ 旧世代请求的错误不得覆盖新分类的错误状态。
      if (myGeneration != _repoGeneration) {
        return;
      }
      _repoError = ogLUserError(
        error,
        area: '发现', // i18n-allow: 日志区域名
        action: '加载仓库', // i18n-allow: 日志动作名
      );
    } finally {
      // ★ 旧世代请求也不得复位新世代的防重入闸门。
      if (myGeneration == _repoGeneration) {
        _repoLoading = false;
        if (mounted) {
          _update(() {});
        }
      }
    }
  }

  /// Issues 聚合：`author:@me` + star 仓库范围内的 open issue，
  /// 合并去重后按创建时间倒序（新的在上）。
  Future<void> _loadIssues() async {
    final AsyncController<List<Map<String, dynamic>>>? existing = _issues;
    if (existing != null) {
      await existing.load();
      return;
    }
    _issues = AsyncController<List<Map<String, dynamic>>>(
      label: _t('issuesFeed'),
      isEmpty: (List<Map<String, dynamic>> value) => value.isEmpty,
      loader: () async {
        // ★ 审计 b1c #5：未登录时直接返回空——此前游客进「议题」分类会发
        //   `author:@me` 搜索，必 401（与「动态」分类的修复对齐）。
        final account = await widget.surface.domain.auth.activeAccount();
        if (account == null) {
          return <Map<String, dynamic>>[];
        }
        final String? starredQuery = await _starredReposQuery();
        final List<Map<String, dynamic>> mine = await widget.surface.domain.api
            .searchIssues('is:issue is:open author:@me', sort: 'created');
        List<Map<String, dynamic>> starred = const <Map<String, dynamic>>[];
        try {
          starred = starredQuery == null
              ? const <Map<String, dynamic>>[]
              : await widget.surface.domain.api.searchIssues(
                  'is:issue is:open $starredQuery',
                  sort: 'created',
                );
          if (starredQuery != null) {
            _issuesStarFailed = false;
          }
        } on Object catch (error) {
          // ★ B6-A-05：starred 请求失败时**保留 mine 的筛选集**——此前
          //   `_mineUrls` 已被覆盖成空，筛选行与数据版本不一致。
          _issuesStarFailed = true;
          OgLLogFile.line(
            'GH',
            'starred 议题聚合失败（仅保留 mine）：$error',
            level: 'ERR',
          );
        }
        _mineUrls
          ..clear()
          ..addAll(mine.map((Map<String, dynamic> e) => ghStr(e, 'html_url')));
        _starUrls
          ..clear()
          ..addAll(
            starred.map((Map<String, dynamic> e) => ghStr(e, 'html_url')),
          );
        final Map<String, Map<String, dynamic>> merged =
            <String, Map<String, dynamic>>{};
        for (final Map<String, dynamic> item in <Map<String, dynamic>>[
          ...mine,
          ...starred,
        ]) {
          final String url = ghStr(item, 'html_url');
          if (url.isNotEmpty) {
            merged[url] = item;
          }
        }
        return merged.values.toList()
          ..sort((Map<String, dynamic> a, Map<String, dynamic> b) {
            final DateTime da = DateTime.tryParse(ghStr(a, 'created_at')) ??
                DateTime.fromMillisecondsSinceEpoch(0);
            final DateTime db = DateTime.tryParse(ghStr(b, 'created_at')) ??
                DateTime.fromMillisecondsSinceEpoch(0);
            return db.compareTo(da);
          });
      },
    );
    await _issues!.load();
  }

  /// starred 议题聚合失败标记（用于在 Issues tab 顶部给出可见提示）。
  bool _issuesStarFailed = false;

  Future<String?> _starredReposQuery() async {
    try {
      final List<GhRepo> repos = await widget.surface.domain.api.starredRepos(
        perPage: 20,
      );
      if (repos.isEmpty) {
        return null;
      }
      return repos.map((GhRepo r) => 'repo:${r.fullName}').join(' ');
    } on Object catch (error) {
      _issuesStarFailed = true;
      OgLLogFile.line('GH', 'starred 仓库列表拉取失败：$error', level: 'ERR');
      return null;
    }
  }

  /// 通知流条目 → 仓库全名（`repository.full_name`）。
  String _feedRepoOf(Map<String, dynamic> item) {
    final Object? repo = item['repository'];
    if (repo is Map<Object?, Object?>) {
      return ghStr(Map<String, dynamic>.from(repo), 'full_name');
    }
    return '';
  }

  /// 通知流条目 → `subject.type`（Release / Issue / PullRequest / Discussion…）。
  String _feedSubjectTypeOf(Map<String, dynamic> item) {
    final Object? subject = item['subject'];
    return subject is Map<Object?, Object?>
        ? ghStr(Map<String, dynamic>.from(subject), 'type')
        : '';
  }

  /// 通知流条目 → `subject.url`。
  String _feedSubjectUrlOf(Map<String, dynamic> item) {
    final Object? subject = item['subject'];
    return subject is Map<Object?, Object?>
        ? ghStr(Map<String, dynamic>.from(subject), 'url')
        : '';
  }

  /// 通知流条目 → 是否未读。
  bool _feedUnreadOf(Map<String, dynamic> item) => discoverFeedUnread(item);

  /// 点击通知卡：issue/PR → IssuePage；release → 仓库页；
  /// 都解析不出 → 降级用浏览器打开（openLinkOrCopy 内含复制兜底）。
  Future<void> _openFeedItem(Map<String, dynamic> item) async {
    // 未读动态点开即标为已读（GitHub 官方接口）；失败不影响跳转。
    if (_feedUnreadOf(item)) {
      final String threadId = ghStr(item, 'id');
      if (threadId.isNotEmpty) {
        try {
          await widget.surface.domain.api.markNotificationThreadRead(threadId);
          item['unread'] = false;
          if (mounted) {
            _update(() {});
          }
        } on Object {
          // 标记失败：保留未读状态，下次刷新会如实反映远端。
        }
      }
    }
    final String repoName = _feedRepoOf(item);
    final String subjectUrl = _feedSubjectUrlOf(item);
    final String subjectType = _feedSubjectTypeOf(item);
    final String issueNumber =
        subjectUrl.contains('/issues/') || subjectUrl.contains('/pulls/')
            ? subjectUrl.split('/').last
            : '';
    if (subjectType == 'Issue' || subjectType == 'PullRequest') {
      final String number = issueNumber;
      final int parsed = int.tryParse(number) ?? 0;
      if (repoName.isNotEmpty && parsed > 0 && mounted) {
        if (subjectType == 'PullRequest') {
          // PR 通知进 PR 详情（而不是议题页）：PullPage 会取一次详情。
          await Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (BuildContext context) => PullPage(
                surface: widget.surface,
                fullName: repoName,
                pull: <String, dynamic>{'number': parsed},
                number: parsed,
              ),
            ),
          );
        } else {
          await Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (BuildContext context) => IssuePage(
                surface: widget.surface,
                fullName: repoName,
                issue: <String, dynamic>{'number': parsed},
              ),
            ),
          );
        }
        return;
      }
    }
    if (repoName.isNotEmpty && mounted) {
      try {
        final GhRepo repo = await widget.surface.domain.api.repo(repoName);
        if (mounted) {
          await Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (BuildContext context) => RepoPage(
                surface: widget.surface,
                repo: repo,
                // ★ v30 3批A（P0-1b）：动态流卡片（`_FeedCard`）**没有**共享元素
                //   ——卡片标题是事件摘要，与仓库名不同，按 gist 先例
                //   （`gist_detail_page.dart`）不硬凑标题 Hero。传空串关闭目标侧
                //   Hero：两端都没有，不留单向死代码（也不能落默认 scope `home`，
                //   否则会误接首页的仓库卡）。
                sharedScope: '',
              ),
            ),
          );
        }
        return;
      } on Object {
        // 仓库拉取失败：降级为浏览器打开 subject 链接（无链接则静默返回，
        // 行的浏览器入口仍是兜底）。
      }
    }
    if (subjectUrl.isNotEmpty && mounted) {
      await openLinkOrCopy(context, subjectUrl, tag: 'Feed');
    }
  }

  /// 通知流条目 → 可读类型（卡片摘要用）。
  String _feedTypeOf(Map<String, dynamic> item) {
    final String type = _feedSubjectTypeOf(item);
    return switch (type) {
      'Release' => _t('feedRelease'),
      'Issue' => _t('feedIssue'),
      'PullRequest' => _t('feedPull'),
      _ => ghStr(item, 'reason').isEmpty ? type : ghStr(item, 'reason'),
    };
  }

  Future<void> _openRepo(GhRepo repo) async {
    if (!mounted) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => RepoPage(
          surface: widget.surface,
          repo: repo,
          sharedScope: 'search',
        ),
      ),
    );
  }

  Future<void> _openIssue(Map<String, dynamic> item) async {
    final String full = _repoFullOf(item);
    final int number = ghInt(item, 'number');
    if (full.isEmpty || number <= 0 || !mounted) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => IssuePage(
          surface: widget.surface,
          fullName: full,
          // 搜索结果是完整 issue 对象（含 state/user/comments）；IssuePage
          // 发现关键字段缺失时仍会自行拉一次详情。
          issue: item,
        ),
      ),
    );
  }

  String _repoFullOf(Map<String, dynamic> item) {
    final String url = ghStr(item, 'repository_url');
    final int at = url.indexOf('/repos/');
    return at < 0 ? '' : url.substring(at + '/repos/'.length);
  }

  /// 点击 tab 标签换页：用档位化时长 / 曲线重新驱动 [TabController]。
  ///
  /// Flutter 的 `TabBar` 点击内部走 `controller.animateTo(index)`，用的是
  /// 框架硬编码的 200ms / `Curves.ease`——既不读动效档位，也不理「减少动效」。
  /// 这里在 `onTap` 里以同一目标再驱动一次，把时长 / 曲线换成 [OgLAnim] 的
  /// 档位值；静默档直接 `controller.index = index`（降档 = 降质量，不砍功能）。
  /// 不再包 `AnimatedSwitcher` / 整页 `OgLReveal`：那会与 `TabBarView` 自带的
  /// 翻页动画及路由转场叠加成双重入场（第 2 批教训）。
  void _onTabTap(int index) {
    if (!OgLAnim.enabled(context)) {
      _tab.index = index;
      return;
    }
    _tab.animateTo(
      index,
      duration: OgLAnim.shellDuration(context),
      curve: OgLAnim.curve(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: OgLAppBar(
        title: Text(_t('discover')),
        actions: <Widget>[
          IconButton(
            tooltip: _t('search'),
            icon: const Icon(OgLIcons.search),
            onPressed: () => unawaited(_openSearch()),
          ),
        ],
        bottom: TabBar(
          controller: _tab,
          isScrollable: true,
          onTap: _onTabTap,
          tabs: <Widget>[
            Tab(text: _t('tabFeed')),
            Tab(text: _t('recommended')),
            Tab(text: _t('tabIssues')),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tab,
        // ★ 批 9 · B2：TabBarView 的**拖拽**滑动由框架动画驱动（没有公开的
        //   duration 参数，再包 AnimatedSwitcher 只会双重动画）。
        //   ★ 本次精修：点击 Tab 标签换页在 `onTap`（_onTabTap）里改用
        //   OgLAnim 档位时长 / 曲线驱动，替换框架硬编码的 200ms/ease。
        //   档位 0 / 系统减少动效时禁用拖拽物理、点击直接切 index 即时切换。
        physics: OgLAnim.enabled(context)
            ? null
            : const NeverScrollableScrollPhysics(),
        // ★ v29 b8-C：传**恒定的壳实例列表**（`_tabPages`）——每次 rebuild 都
        //   新造子 widget 会让 `TabBarView` 重挂整页，数据区的入场动画随之
        //   重播（「动画闪回」）。内容刷新由壳监听 `_revision` 驱动。
        children: _tabPages,
      ),
    );
  }

  /// 打开全局搜索（发现页顶栏入口）。
  Future<void> _openSearch() async {
    if (!mounted) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => SearchResultsPage(
          surface: widget.surface,
          query: '',
          mode: 0,
        ),
      ),
    );
  }

  /// 把整条动态流标记为已读（GitHub 官方接口），成功后重新拉取。
  Future<void> _markAllFeedRead() async {
    if (_markingAllFeed) {
      return;
    }
    _update(() => _markingAllFeed = true);
    try {
      await widget.surface.domain.api.markAllNotificationsRead();
      if (!mounted) {
        return;
      }
      await _feed?.load();
    } on Object catch (error) {
      if (mounted) {
        OgLNotifier.of(context).warning(
          ogLUserError(
            error,
            area: '发现', // i18n-allow: 日志区域名
            action: '标记动态已读', // i18n-allow: 日志动作名
          ),
        );
      }
    } finally {
      if (mounted) {
        _update(() => _markingAllFeed = false);
      }
    }
  }

  /// 当前字号倍率（列数判定用）。
  double _textScaleOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(14) / 14;

  /// 卡片视图：按 kind 分发点击 / 长按。
  Widget _cardView(DiscoverCard card) => DiscoverCardView(
        key: ValueKey<String>(card.key),
        card: card,
        onOpen: () => unawaited(_openCard(card)),
        onActions: () => unawaited(_longPressCard(card)),
      );

  /// 点击卡片：按种类路由（仓库 / 动态 / 议题）。
  Future<void> _openCard(DiscoverCard card) async {
    switch (card.kind) {
      case DiscoverCardKind.repo:
        await _openRepo(card.source! as GhRepo);
      case DiscoverCardKind.feed:
        await _openFeedItem(card.source! as Map<String, dynamic>);
      case DiscoverCardKind.issue:
        await _openIssue(card.source! as Map<String, dynamic>);
    }
  }

  /// 长按卡片：仓库给动作面板；动态 / 议题直接打开（与点击一致）。
  Future<void> _longPressCard(DiscoverCard card) async {
    if (card.kind == DiscoverCardKind.repo) {
      await _showRepoActions(context, card.source! as GhRepo);
      return;
    }
    await _openCard(card);
  }

  /// 瀑布流通用壳：按宽度 / 字号定列数 → 装箱 → 渲染。
  ///
  /// [animateChunks] 传 `0` = 静态渲染（入场已播过，见 [_entranceActive]）。
  Widget _waterfall(
    BuildContext context, {
    required List<DiscoverCard> cards,
    ScrollController? controller,
    Widget? header,
    Widget? Function(int columns)? tailFor,
    int animateChunks = 2,
    String keyName = 'discover-waterfall',
  }) {
    final double textScale = _textScaleOf(context);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final int columns =
            discoverColumnsForWidth(constraints.maxWidth, textScale);
        return DiscoverWaterfall(
          // ★ v29 b8-C：key **不含列数**（也不含分类）—— 列数/分类一变就换 key
          //   会让整棵列表重挂，`OgLReveal._shown` 随之清零 → 入场重播
          //   （窗口变化 / 横竖屏 / 切换分类都会闪一次）。
          key: ValueKey<String>(keyName),
          controller: controller,
          header: header,
          tail: tailFor?.call(columns),
          animateChunks: animateChunks,
          chunks: packDiscoverChunks(cards, columns: columns),
          cardBuilder: _cardView,
        );
      },
    );
  }

  // ── tab 1：动态（官方通知流，卡片信息流）──────────────────────────────

  /// 动态标题兜底：关闭的 PR / Issue 的 `subject.title` 可能为空，
  /// 此时按类型 + 编号给出可读标题（此前一律回落成「Release」，语义错误）。
  String _feedDisplayTitle(Map<String, dynamic> item, String title) {
    if (title.isNotEmpty) {
      return title;
    }
    final String url = _feedSubjectUrlOf(item);
    final String number = url.contains('/issues/') || url.contains('/pulls/')
        ? url.split('/').last
        : '';
    final String type = _feedSubjectTypeOf(item);
    final String label = switch (type) {
      'PullRequest' => _t('feedPull'),
      'Issue' => _t('feedIssue'),
      'Release' => _t('feedRelease'),
      _ => _feedTypeOf(item),
    };
    return number.isEmpty ? label : '$label #$number';
  }

  /// 单条动态 → 卡片模型（纯映射，兜底在 `discover_card.dart`）。
  DiscoverCard _feedCardOf(Map<String, dynamic> item, double textScale) {
    final Object? subject = item['subject'];
    final String title = subject is Map<Object?, Object?>
        ? ghStr(Map<String, dynamic>.from(subject), 'title')
        : '';
    return discoverCardFromFeed(
      item,
      title: _feedDisplayTitle(item, title),
      repoName: _feedRepoOf(item),
      type: _feedTypeOf(item),
      textScale: textScale,
    );
  }

  Widget _buildFeedTab() {
    if (_feed == null) {
      // ★ v29 P1（V2-42）：这里原本只有一条骨架 —— 控制器没建起来就永远停在
      //   加载态，用户看不到任何出口。改为真正的失败态：既有通用文案
      //   （`shell.errorUnknown`，不新增 i18n 键）+ 可点的重试（现造控制器再拉）。
      return OgLAsyncErrorPane(
        key: const ValueKey<String>('feed-missing'),
        message: OgLI18n.instance.t('shell', 'errorUnknown'),
        onRetry: _retryFeed,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: OgLIssuesFilterChips(
                selected: _feedUnreadOnly ? 1 : 0,
                labels: <String>[
                  _t('issuesAll'),
                  OgLI18n.instance.t('notifications_page', 'filterUnread'),
                ],
                onSelect: (int index) {
                  _update(() => _feedUnreadOnly = index == 1);
                },
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: OgLSpace.lg),
              child: TextButton(
                onPressed: _markingAllFeed
                    ? null
                    : () => unawaited(_markAllFeedRead()),
                child: _markingAllFeed
                    ? const SizedBox(
                        width: OgLSpace.sm,
                        height: OgLSpace.sm,
                        child: OgLProgressRing(strokeWidth: 2),
                      )
                    : Text(
                        OgLI18n.instance.t('notifications_page', 'markAllRead'),
                      ),
              ),
            ),
          ],
        ),
        Expanded(
          child: OgLRefreshIndicator(
            onRefresh: () => _feed!.load(),
            child: AsyncView<List<Map<String, dynamic>>>(
              controller: _feed!,
              emptyIcon: OgLIcons.notificationsNone,
              emptyText: _t('feedEmpty'),
              // 空态也给明确动作：重新探测登录 / 重新拉取通知流，
              // 而不是让用户对着空页无从下手。错误态由 AsyncView 自带的
              // OgLAsyncErrorPane(onRetry) 提供重试按钮，无需重复。
              emptyAction: FilledButton.tonalIcon(
                onPressed: () => unawaited(_feed!.load()),
                icon: const Icon(OgLIcons.refresh),
                label: Text(_t('feedReload')),
              ),
              builder:
                  (BuildContext context, List<Map<String, dynamic>> items) {
                final List<Map<String, dynamic>> shown = _feedUnreadOnly
                    ? items.where(_feedUnreadOf).toList(growable: false)
                    : items;
                if (shown.isEmpty) {
                  return OgLAsyncEmptyPane(
                    icon: OgLIcons.notificationsNone,
                    text: _t('feedEmpty'),
                  );
                }
                final double textScale = _textScaleOf(context);
                return _waterfall(
                  context,
                  keyName: 'feed-waterfall',
                  // ★ v29 b8-C：入场只在首个数据帧播一次（刷新 / 过滤 / 任意
                  //   rebuild 都静态渲染，不再整片重播淡入）。
                  animateChunks: _entranceActive(context, 'feed') ? 3 : 0,
                  cards: <DiscoverCard>[
                    for (final Map<String, dynamic> item in shown)
                      _feedCardOf(item, textScale),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  // ── tab 2：推荐（双列瀑布流 + 无限下拉）──────────────────────────────

  Widget _buildRecommendedTab() {
    return Column(
      children: <Widget>[
        // 分类筛选行：切换时重置分页状态并重新加载（换数据维度）。
        // ★ 批 11：改用 FilterChip 横滑行（复用 OgLIssuesFilterChips）——
        //   SegmentedButton 五档在窄屏接近临界溢出（audit_spec_b B17），
        //   且语言档此前是硬编码英文字面量（i18n 缺口）。两个 tab 的
        //   筛选控件统一为同一种行型，视觉语言一致、宽度永远自适应。
        Padding(
          padding: const EdgeInsets.symmetric(vertical: OgLSpace.sm),
          child: OgLIssuesFilterChips(
            selected: _repoCategory,
            labels: <String>[
              _t('catHot'),
              _t('catType'),
              _t('catDart'),
              _t('catFlutter'),
              _t('catRust'),
              _t('catPython'),
              _t('catGo'),
              _t('catJs'),
            ],
            onSelect: (int category) {
              if (category != _repoCategory) {
                _update(() {
                  _repoCategory = category;
                  _repoGeneration++; // ★ B6-A-01：作废在途旧分类请求
                  _repoPage = 1;
                  _repoDone = false;
                  _repoError = null;
                  // ★ 修复「选语言后永远空」：在途旧请求仍占着 _repoLoading，
                  //   新分类的 _loadMoreRepos 会被防重入闸门直接 return，
                  //   列表已清空 → 永远「暂无推荐」。旧请求已被世代作废，
                  //   它的 finally 只复位自己的标志，这里同步解锁。
                  _repoLoading = false;
                  // ★ v29 b8-C：**不在这里清空 `_repos`** —— 旧分类卡片在
                  //   请求在途时仍可见（不落骨架、不闪回），首页到达后由
                  //   `_loadMoreRepos` 整表替换（`_repoPage == 1` 分支）。
                });
                unawaited(_loadMoreRepos());
              }
            },
          ),
        ),
        Expanded(
          child: OgLRefreshIndicator(
            onRefresh: _refreshRepos,
            child: _buildRecommendedBody(),
          ),
        ),
      ],
    );
  }

  /// 下拉刷新推荐列表：**旧列表一直在屏幕上**，首页结果到达后整表替换。
  ///
  /// ★ v29 b8-C（「动画闪回」根因 3）：此前这里先 `_repos.clear()` → 主体落到
  ///   骨架（`_repos.isEmpty && _repoLoading`）→ 数据回来再整片重播入场，
  ///   一次下拉刷新 = 「数据 → 骨架 → 数据」闪回。与设置页的
  ///   `loadPending && !isLoaded` 门控同一思路：**只有"还没有任何可展示数据"
  ///   时才画占位**，已有数据就留到新数据到达。
  ///   失败时旧列表仍在（无需回滚），错误挂到尾部重试行（`_repoTail`）。
  Future<void> _refreshRepos() async {
    _repoGeneration++; // ★ B6-A-01：作废在途旧页请求
    _repoPage = 1;
    _repoDone = false;
    _repoError = null;
    // ★ 3A-P1-1：在途旧请求已作废，它的 finally 不会复位新世代的
    //   闸门；不同步解锁，_loadMoreRepos 会被重入闸门直接 return。
    _repoLoading = false;
    await _loadMoreRepos();
  }

  /// 推荐 tab 主体：骨架 / 错误 / 空 / 瀑布流四态。
  ///
  /// ★ 加载门控（对齐设置页 `loadPending && !isLoaded`）：**只有"还没有任何
  ///   可展示数据、且加载在途"**才画骨架；已有数据时（刷新 / 切分类在途）
  ///   旧卡片一直留在屏幕上，新数据到达后由 `_loadMoreRepos` 整表替换。
  Widget _buildRecommendedBody() {
    if (_repos.isEmpty && _repoLoading) {
      return const OgLDiscoverSkeleton(key: ValueKey<String>('repos-skeleton'));
    }
    if (_repos.isEmpty && _repoError != null) {
      return OgLAsyncErrorPane(message: '$_repoError', onRetry: _loadMoreRepos);
    }
    if (_repos.isEmpty) {
      return OgLAsyncEmptyPane(
        icon: OgLIcons.folderOpen,
        text: _t('recommendedEmpty'),
      );
    }
    final double textScale = _textScaleOf(context);
    final List<DiscoverCard> cards = <DiscoverCard>[
      for (final GhRepo repo in _repos)
        discoverCardFromRepo(
          repo,
          excerpt: _readmeOf[repo.fullName] ?? '',
          version: _versionOf[repo.fullName],
          textScale: textScale,
        ),
    ];
    return _waterfall(
      context,
      // ★ v29 b8-C：key 不含分类 —— 切分类时列表原地换内容，不整棵重挂。
      keyName: 'repos-waterfall',
      controller: _repoScroll,
      cards: cards,
      // 入场只播一次（首次数据帧）；刷新 / 分页追加 / 切分类都静态。
      animateChunks: _entranceActive(context, 'repos') ? 2 : 0,
      tailFor: _repoTail,
    );
  }

  /// 瀑布流尾行三态：加载完 → 无；翻页失败 → 重试按钮；否则 → 骨架块。
  ///
  /// ★ 回归断言锁定：重试文案必须用本分片的 `categoryRetry`。
  Widget? _repoTail(int columns) {
    if (_repoDone) {
      return null;
    }
    if (_repoError != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          OgLSpace.md,
          0,
          OgLSpace.md,
          OgLSpace.lg,
        ),
        child: OutlinedButton(
          onPressed: () => unawaited(_loadMoreRepos()),
          child: Text(_t('categoryRetry')),
        ),
      );
    }
    return OgLDiscoverTail(columns: columns);
  }

  /// 推荐卡片长按菜单：打开仓库 / 复制克隆地址 / 在浏览器打开。
  ///
  /// ★ v29 B10 批2-A（P0-5）：此前是裸 `showModalBottomSheet`（进出场时长由
  ///   框架控制器决定，M0 下仍会动），改走 [ogLShowSheet]（按动效档位给时长）。
  Future<void> _showRepoActions(BuildContext context, GhRepo repo) async {
    final String? action = await ogLShowSheet<String>(
      context: context,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(OgLIcons.openExternal),
              title: Text(_t('actionOpenRepo')),
              onTap: () => Navigator.of(sheetContext).pop('open'),
            ),
            ListTile(
              leading: const Icon(OgLIcons.copy),
              title: Text(_t('actionCopyClone')),
              subtitle: Text(
                'https://github.com/${repo.fullName}.git',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => Navigator.of(sheetContext).pop('clone'),
            ),
            ListTile(
              leading: const Icon(OgLIcons.openExternal),
              title: Text(_t('actionOpenBrowser')),
              onTap: () => Navigator.of(sheetContext).pop('browser'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) {
      return;
    }
    switch (action) {
      case 'open':
        await _openRepo(repo);
      case 'clone':
        await ogLCopyText(
          'https://github.com/${repo.fullName}.git',
          tag: _t('actionCopyClone'),
        );
        if (context.mounted) {
          OgLNotifier.of(context).info(_t('cloneCopied'));
        }
      case 'browser':
        if (!context.mounted) {
          return;
        }
        await openLinkOrCopy(
          context,
          'https://github.com/${repo.fullName}',
          tag: 'Repo',
        );
    }
  }

  // ── tab 3：Issues（卡片信息流 + FilterChip 横滑筛选）─────────────────

  /// Issues 筛选档 → chip 文案。
  String _issuesFilterLabel(int filter) => switch (filter) {
        1 => _t('issuesMine'),
        2 => _t('issuesStar'),
        _ => _t('issuesAll'),
      };

  /// 单条议题 → 卡片模型（状态词走 i18n 键，无硬编码标点语义）。
  DiscoverCard _issueCardOf(Map<String, dynamic> item, double textScale) {
    final bool mine = _mineUrls.contains(ghStr(item, 'html_url'));
    final bool closed = ghStr(item, 'state') == 'closed';
    final String stateLabel =
        closed ? _t('issueStateClosed') : _t('issueStateOpen');
    final String repoFull = _repoFullOf(item);
    final int number = ghInt(item, 'number');
    final String login = ghLogin(item);
    final String rel = ogLSearchRelativeTime(ghStr(item, 'created_at'));
    final List<String> meta = <String>[
      if (mine) '@me',
      if (repoFull.isNotEmpty) '$repoFull #$number',
      if (login.isNotEmpty) login,
      if (rel.isNotEmpty) rel,
    ];
    return discoverCardFromIssue(
      item,
      stateLabel: stateLabel,
      closed: closed,
      mine: mine,
      meta: meta,
      textScale: textScale,
    );
  }

  Widget _buildIssuesTab() => Column(
        // ★ 修复「胶囊文字溢出」：Column 默认 crossAxisAlignment.center，
        //   子项按内容宽度收缩并居中——横向 ListView 于是按内容宽度定位，
        //   超出屏幕宽的部分被裁掉（实测首个胶囊左缘 x=28 被切）。
        //   stretch 让筛选行满宽。
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // 分类筛选：FilterChip 横滑行（比 SegmentedButton 省宽度，可扩档）。
          // ★ 高度由内容决定（此前写死 32dp，把标签文字挤到了胶囊之外）。
          OgLIssuesFilterChips(
            selected: _issuesFilter,
            labels: <String>[
              _issuesFilterLabel(0),
              _issuesFilterLabel(1),
              _issuesFilterLabel(2),
            ],
            onSelect: (int filter) {
              _update(() => _issuesFilter = filter);
            },
          ),
          if (_issuesStarFailed)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  OgLSpace.lg, OgLSpace.sm, OgLSpace.lg, 0),
              child: Text(
                _t('issuesStarFailed'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          Expanded(
            child: _issues == null
                ? const OgLSearchSkeletonList(
                    key: ValueKey<String>('issues-skeleton'),
                  )
                : OgLRefreshIndicator(
                    onRefresh: () => _issues!.load(),
                    child: AsyncView<List<Map<String, dynamic>>>(
                      controller: _issues!,
                      emptyIcon: OgLIcons.inboxOutlined,
                      emptyText: _t('issuesEmpty'),
                      builder: (BuildContext context,
                          List<Map<String, dynamic>> items) {
                        final List<Map<String, dynamic>> shown = items
                            .where((Map<String, dynamic> item) =>
                                _matchFilter(item))
                            .toList();
                        if (shown.isEmpty) {
                          return OgLAsyncEmptyPane(
                            icon: OgLIcons.inboxOutlined,
                            text: _t('issuesEmpty'),
                          );
                        }
                        final double textScale = _textScaleOf(context);
                        return _waterfall(
                          context,
                          keyName: 'issues-waterfall',
                          // ★ v29 b8-C：入场只在首个数据帧播一次。
                          animateChunks:
                              _entranceActive(context, 'issues') ? 3 : 0,
                          cards: <DiscoverCard>[
                            for (final Map<String, dynamic> item in shown)
                              _issueCardOf(item, textScale),
                          ],
                        );
                      },
                    ),
                  ),
          ),
        ],
      );

  bool _matchFilter(Map<String, dynamic> item) {
    final String url = ghStr(item, 'html_url');
    return switch (_issuesFilter) {
      1 => _mineUrls.contains(url),
      2 => _starUrls.contains(url) && !_mineUrls.contains(url),
      _ => true,
    };
  }
}

/// 发现页一个 tab 的**数据区壳**（实例恒定，见 `_DiscoverPageState._revision`）。
///
/// 为什么需要这层壳（v29 b8-C「动画闪回」根因）：
/// - `TabBarView` 每次父级 rebuild 都会给 `children` 重新套
///   `KeyedSubtree`（`ensureUniqueKeysForList`）；传进去的 widget 实例一变，
///   整页就被卸载重挂 → 数据区的入场淡入（`OgLReveal`）**重播**；
/// - `TabBarView` 还会销毁不可见的标签页（页面里其它同款注释可证）——
///   切走再切回来同样是重挂 + 重播。
///
/// 因此壳实例只在 `initState` 建一次（`_tabPages`），内容由 `revision` 驱动
/// 重建；同时用 `AutomaticKeepAliveClientMixin` 让划走的 tab 不被销毁
/// （切回来不重播，也保住滚动位置与卡片展开态）。
class _DiscoverTabShell extends StatefulWidget {
  const _DiscoverTabShell({required this.revision, required this.builder});

  /// 页面状态版本号（页面 `_update` 时 +1）。
  final ValueNotifier<int> revision;

  /// 内容构建器（`_buildFeedTab` / `_buildRecommendedTab` / `_buildIssuesTab`）。
  final Widget Function() builder;

  @override
  State<_DiscoverTabShell> createState() => _DiscoverTabShellState();
}

class _DiscoverTabShellState extends State<_DiscoverTabShell>
    with AutomaticKeepAliveClientMixin<_DiscoverTabShell> {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ValueListenableBuilder<int>(
      valueListenable: widget.revision,
      builder: (BuildContext context, int revision, Widget? child) =>
          widget.builder(),
    );
  }
}
