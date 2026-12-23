/// L3 展示级 · 发现页（紧凑行式信息流 + 三个左右滑动子标签）。
///
/// - **动态**：GitHub 官方 `/notifications` 通知流，紧凑行式布局——
///   左侧 4px 状态竖条（未读 primary / 已读透明），一行标题 + 一行
///   元信息（仓库 · 类型 · 相对时间），条目间 Divider，行高 ≤64；
/// - **推荐**：热门仓库双列网格（≥600px 两列 / 窄屏单列），含描述 /
///   折叠的 README 切片 / 星数·语言·最新版本号 meta 行；
/// - **Issues**：聚合「我提出的」与「star 仓库新提出的」open issue，
///   紧凑行式，FilterChip 横滑筛选行；
/// - 搜索入口在仓库页右上角（搜索图标）与首页空态；本页不再承担搜索框。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../kernel/log/og_l_log_file.dart';
import '../controller/async_controller.dart';
import '../controller/clipboard_x.dart';
import '../controller/error_presenter.dart';
import '../controller/gh_format.dart';
import '../controller/link_opener.dart';
import '../controller/notifier.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/file_icons.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/tokens/og_l_window_widths.dart';
import '../view/widgets/discover_rows.dart';
import '../view/widgets/og_l_list.dart';
import './issue_page.dart';
import './pull_page.dart';
import './repo_page.dart';
import './user_page.dart';

/// 取 `search_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'search_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// ISO 8601 时间 → 相对时间（人眼扫信息流时「3 小时前」比「2026-07-14」省力）。
///
/// 现有 `gh_format` 只有绝对日期（[ghDate]），没有相对时间，这里就地补一个
/// 页面级实现：只到天（>30 天回落绝对日期），避免引入新依赖。
String _relativeTime(String iso) {
  final DateTime? time = DateTime.tryParse(iso)?.toLocal();
  if (time == null) {
    return '';
  }
  final Duration delta = DateTime.now().difference(time);
  if (delta.inMinutes < 1) {
    return _t('timeJustNow');
  }
  if (delta.inMinutes < 60) {
    return _t('timeMinutesAgo', {'count': delta.inMinutes});
  }
  if (delta.inHours < 24) {
    return _t('timeHoursAgo', {'count': delta.inHours});
  }
  if (delta.inDays < 30) {
    return _t('timeDaysAgo', {'count': delta.inDays});
  }
  return iso.split('T').first;
}

/// 骨架块：加载态统一用主题色圆角块代替转圈。
class _SkeletonBox extends StatelessWidget {
  const _SkeletonBox({required this.height, this.width});

  final double height;
  final double? width;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        width: width,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: OgLRadius.cSm,
        ),
      );
}

/// 统一加载骨架行（三 tab 共用）：与紧凑行式对齐——
/// 左侧状态条占位 + 标题行 + 元信息行。
class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow({required super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: OgLSpace.lg,
          vertical: OgLSpace.sm,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const _SkeletonBox(height: OgLSpace.xxl, width: OgLSpace.xxs),
            const SizedBox(width: OgLSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const _SkeletonBox(height: OgLSpace.md),
                  const SizedBox(height: OgLSpace.xxs),
                  Row(
                    children: <Widget>[
                      const Expanded(
                        flex: 3,
                        child: _SkeletonBox(height: OgLSpace.sm),
                      ),
                      const SizedBox(width: OgLSpace.sm),
                      Expanded(
                          flex: 2, child: _SkeletonBox(height: OgLSpace.sm)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

/// 统一加载骨架列表（三 tab 共用）。
///
/// ★ 与真实列表的节奏对齐：动态 / Issues 的数据态用 `ListView.separated`
///   的 `Divider(height: 1)` 分隔行，骨架态此前的 `ListView.builder` 没有
///   分隔符——加载完成时每行间多出 1px，整列累计 5px 的闪跳。
///   这里同样用 `separated` 补上等高分隔符，行块总高与数据态一致。
class _SkeletonList extends StatelessWidget {
  const _SkeletonList({super.key});

  @override
  Widget build(BuildContext context) => ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: OgLSpace.sm),
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 6,
        separatorBuilder: (BuildContext context, int index) =>
            const Divider(height: 1),
        itemBuilder: (BuildContext context, int index) =>
            _SkeletonRow(key: ValueKey<String>('skeleton-$index')),
      );
}

/// 一条搜索命中（结果页共用）。
class _SearchHit {
  const _SearchHit({
    required this.title,
    required this.subtitle,
    this.repo,
    this.initialPath,
    this.user,
    this.avatarUrl,
  });

  final String title;
  final String subtitle;
  final GhRepo? repo;
  final String? initialPath;

  /// 用户搜索命中：登录名（非空时点击进入用户主页）。
  final String? user;

  /// 用户搜索命中的头像地址。
  final String? avatarUrl;
}

/// 推荐仓库卡（网格单元）：仓库名 + 两行描述 + 折叠的 README 切片 +
/// meta 行（★数 · 语言 · 版本号）。README 默认折叠，点击展开。
class _RepoCard extends StatefulWidget {
  const _RepoCard({
    required this.repo,
    required this.excerpt,
    required this.version,
    required this.onOpen,
    required this.onActions,
    super.key,
  });

  final GhRepo repo;
  final String excerpt;
  final String? version;
  final Future<void> Function(GhRepo) onOpen;
  final Future<void> Function(BuildContext, GhRepo) onActions;

  @override
  State<_RepoCard> createState() => _RepoCardState();
}

class _RepoCardState extends State<_RepoCard> {
  bool _readmeExpanded = false;

  /// ★ 数紧凑记法：12345 → 12.3k；1234567 → 1.2M。不足 1 万原样。
  /// 星标数是推荐卡最重的信号，裸数字在双列网格里会把 meta 行挤满。
  static String _compactCount(int n) {
    if (n >= 1000000) {
      final double v = n / 1000000;
      return '${v.toStringAsFixed(v < 10 ? 1 : 0)}M';
    }
    if (n >= 10000) {
      final double v = n / 1000;
      return '${v.toStringAsFixed(v < 100 ? 1 : 0)}k';
    }
    return '$n';
  }

  /// 语言 → GitHub 品牌色（经 token 层取色，不在页面里裸写色值）。
  /// 借 `ogLFileVisualFor` 的扩展名映射：把语言名映射成典型扩展名后取色；
  /// 未知语言返回 `null`（跟随主题前景色），不硬编码兜底色。
  static Color? _languageColor(String? language) {
    if (language == null || language.isEmpty) {
      return null;
    }
    final String ext = switch (language.toLowerCase()) {
      'dart' => 'dart',
      'typescript' => 'ts',
      'javascript' => 'js',
      'rust' => 'rs',
      'python' => 'py',
      'go' => 'go',
      'java' => 'java',
      'c++' => 'cpp',
      'c' => 'c',
      'swift' => 'swift',
      'kotlin' => 'kt',
      'ruby' => 'rb',
      'php' => 'php',
      _ => language.toLowerCase(),
    };
    return ogLFileVisualFor('lang.$ext').color;
  }

  /// 最新提交（`pushedAt`）的相对时间；无提交时间返回空串。
  String get _lastPush {
    final DateTime? pushed = widget.repo.pushedAt ?? widget.repo.updatedAt;
    return pushed == null ? '' : _relativeTime(pushed.toIso8601String());
  }

  String get _subtitle {
    final String? desc = widget.repo.description;
    return (desc == null || desc.isEmpty) ? (widget.repo.language ?? '') : desc;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final GhRepo repo = widget.repo;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: OgLRadius.cLg),
      // a11y：可点击仓库行补 button 语义，读屏用户知道「这行能点」
      // 并念出标题与副标题（F-22 / 5-B A-S4）。
      child: Semantics(
        button: true,
        label: '${repo.fullName}, $_subtitle',
        onTap: () => unawaited(widget.onOpen(repo)),
        onLongPress: () => unawaited(widget.onActions(context, repo)),
        // excludeSemantics 会连卡片内「更多操作」按钮一起排除，读屏用户
        // 无法触达——把该动作补进自定义语义动作。
        customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
          CustomSemanticsAction(
            label: OgLI18n.instance.t('search_page', 'actions'),
          ): () => unawaited(widget.onActions(context, repo)),
        },
        excludeSemantics: true,
        child: OgLPressScale(
          // 整卡可点：Material 水波在卡片上偏弱，补按压缩放给出更明确的
          // "按住了"反馈；静默档位 OgLPressScale 内部不缩放。
          onTap: () => unawaited(widget.onOpen(repo)),
          onLongPress: () => unawaited(widget.onActions(context, repo)),
          child: InkWell(
            // ★ 批 9 · B18：Card 有圆角，水波纹必须同圆角裁剪，
            //   否则按下时方角溢出卡片轮廓。
            borderRadius: OgLRadius.cMd,
            onTap: () => unawaited(widget.onOpen(repo)),
            onLongPress: () => unawaited(widget.onActions(context, repo)),
            child: Padding(
              padding: const EdgeInsets.all(OgLSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      // ★ 与仓库页应用栏共享（scope: search）：底栏 IndexedStack
                      //   让首页与本页同时存活，必须用**独立 tag 组**才不会撞车。
                      OgLSharedElement(
                        tag: ogLSharedTagRepoIcon(repo.fullName,
                            scope: 'search'),
                        material: false,
                        child: OgLTonalIcon(
                          repo.isPrivate
                              ? OgLIcons.lockOutline
                              : OgLIcons.folderOutlined,
                          size: 36,
                          iconSize: 18,
                        ),
                      ),
                      const SizedBox(width: OgLSpace.sm),
                      Expanded(
                        child: OgLSharedTitle(
                          tag: ogLSharedTagRepoTitle(repo.fullName,
                              scope: 'search'),
                          child: Text(
                            repo.fullName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      ),
                      // ★ IN-02：动作面板必须有**可见入口**——旧实现只留
                      //   onLongPress，桌面鼠标没有长按习惯 → 事实不可达。
                      //   双入口模式对齐 issue_page 评论操作（长按 + IconButton）。
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(OgLIcons.moreHoriz,
                            size: OgLIconSize.md),
                        tooltip: OgLI18n.instance.t('search_page', 'actions'),
                        onPressed: () =>
                            unawaited(widget.onActions(context, repo)),
                      ),
                    ],
                  ),
                  const SizedBox(height: OgLSpace.xxs),
                  Text(
                    _subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                  // README 切片：默认折叠（点击展开 / 再点收起），长文本不刷屏。
                  if (widget.excerpt.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: OgLSpace.xxs),
                      child: Semantics(
                        button: true,
                        expanded: _readmeExpanded,
                        label: widget.excerpt,
                        child: InkWell(
                          onTap: () => setState(
                              () => _readmeExpanded = !_readmeExpanded),
                          borderRadius: OgLRadius.cXs,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: OgLSpace.xxs,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    widget.excerpt,
                                    maxLines: _readmeExpanded ? null : 2,
                                    overflow: _readmeExpanded
                                        ? null
                                        : TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: OgLSpace.xxs),
                                Icon(
                                  _readmeExpanded
                                      ? OgLIcons.expandLess
                                      : OgLIcons.expandMore,
                                  size: OgLIconSize.sm,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ), // Semantics README 折叠切片
                    ),
                  const SizedBox(height: OgLSpace.sm),
                  // meta 行：★数 · [语言色点] 语言 · 版本号；下一行补最新提交。
                  // ★ 精修：语言前加 GitHub 品牌色点（经 OgLFileVisual 取色，
                  //   页面不裸写色值），star / 语言 / 版本均省略防长值挤爆双列。
                  Builder(
                    builder: (BuildContext context) {
                      final bool hasLang =
                          repo.language != null && repo.language!.isNotEmpty;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Icon(
                                OgLIcons.starBorder,
                                size: OgLIconSize.sm,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: OgLSpace.xxs),
                              Text(
                                _compactCount(repo.stars),
                                style: theme.textTheme.bodySmall,
                              ),
                              if (hasLang)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    left: OgLSpace.sm,
                                  ),
                                  child: Container(
                                    width: OgLSpace.xxs,
                                    height: OgLSpace.xxs,
                                    decoration: BoxDecoration(
                                      color: _languageColor(repo.language) ??
                                          theme.colorScheme.onSurfaceVariant,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                              if (hasLang) const SizedBox(width: OgLSpace.xxs),
                              if (hasLang)
                                Flexible(
                                  child: Text(
                                    repo.language!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              if (widget.version != null &&
                                  widget.version!.isNotEmpty)
                                Flexible(
                                  child: Padding(
                                    padding: const EdgeInsets.only(
                                      left: OgLSpace.xxs,
                                    ),
                                    child: Text(
                                      widget.version!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.right,
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color:
                                            theme.colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          // 最新提交：把「最近有动静」提到卡片上，双列也能一眼扫到。
                          if (_lastPush.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: OgLSpace.xxs),
                              child: Text(
                                _t('repoUpdated', {'time': _lastPush}),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ), // Semantics
    );
  }
}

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

  @override
  void initState() {
    super.initState();
    _repoScroll.addListener(_onRepoScroll);
    _feed = AsyncController<List<Map<String, dynamic>>>(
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
    unawaited(_feed!.load());
    unawaited(_loadMoreRepos());
    unawaited(_loadIssues());
  }

  @override
  void dispose() {
    // 显式移除再释放：ScrollController.dispose() 虽会清监听，但顺序写清楚
    // 可避免以后有人改成复用 controller 时静默泄漏。
    _repoScroll.removeListener(_onRepoScroll);
    _tab.dispose();
    _repoScroll.dispose();
    _feed?.dispose();
    _issues?.dispose();
    super.dispose();
  }

  /// 滚动到距底部 300px 时自动加载下一页（**无限下拉刷新**）。
  void _onRepoScroll() {
    // ★ 已有错误时滚动不再自动重试（否则反复触发失败请求）、由尾行按钮
    //   显式重试。
    if (_repoError != null) {
      return;
    }
    if (_repoScroll.position.pixels >=
        _repoScroll.position.maxScrollExtent - 300) {
      unawaited(_loadMoreRepos());
    }
  }

  /// 分页拉推荐仓库，并为每张卡片补 README 切片 + 最新版本号。
  ///
  /// 两项补充都是**按需、限并发、失败不阻断**（小字没有也不影响卡片）。
  Future<void> _loadMoreRepos() async {
    if (_repoLoading || _repoDone) {
      return;
    }
    _repoLoading = true;
    _repoError = null;
    final int myGeneration = _repoGeneration;
    if (mounted) {
      setState(() {});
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
        _repoDone = true;
      } else {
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
        // 每页最多 10 个，串行补充即可（避免一次打满 Search 配额）。
        for (final GhRepo repo in page) {
          if (myGeneration != _repoGeneration) {
            return;
          }
          if (!_readmeOf.containsKey(repo.fullName)) {
            final String readme =
                await widget.surface.domain.api.readmeExcerpt(repo.fullName);
            if (myGeneration != _repoGeneration) return;
            _readmeOf[repo.fullName] = readme;
          }
          if (!_versionOf.containsKey(repo.fullName)) {
            final String? version =
                await widget.surface.domain.api.latestVersionOf(repo.fullName);
            if (myGeneration != _repoGeneration) return;
            _versionOf[repo.fullName] = version;
          }
          if (mounted) {
            setState(() {});
          }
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
          setState(() {});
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
  bool _feedUnreadOf(Map<String, dynamic> item) =>
      ghStr(item, 'unread') == 'true' || item['unread'] == true;

  /// 点击通知行：issue/PR → IssuePage；release → 仓库页；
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
            setState(() {});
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
                sharedScope: 'search',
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

  /// 通知流条目 → 可读类型（元信息行用）。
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
            ? const AlwaysScrollableScrollPhysics()
            : const NeverScrollableScrollPhysics(),
        children: <Widget>[
          _buildFeedTab(),
          _buildRecommendedTab(),
          _buildIssuesTab(),
        ],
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
    setState(() => _markingAllFeed = true);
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
        setState(() => _markingAllFeed = false);
      }
    }
  }

  // ── tab 1：动态（官方通知流，紧凑行式信息流）────────────────────────

  /// 单条动态的紧凑行：4px 状态竖条（未读 primary / 已读透明）+
  /// 一行标题 + 一行元信息（仓库 · 类型 · 相对时间），行高 ≤64。
  ///
  /// ★ 行渲染走 MD3 ListTile：未读状态用 leading 徽标点表达；若用
  ///   `Row(crossAxisAlignment: stretch)` 撑满行高，纵向 ListView 的
  ///   **无界**子项高度会让整行在 release 下不绘制（动态 tab 整页空白）。
  ///   自绘竖条会在无界高度里崩溃（已修），徽标点无此问题。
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

  Widget _buildFeedRow(BuildContext context, Map<String, dynamic> item) {
    final String repoName = _feedRepoOf(item);
    final Object? subject = item['subject'];
    final String title = subject is Map<Object?, Object?>
        ? ghStr(Map<String, dynamic>.from(subject), 'title')
        : '';
    // MD3 列表行：未读用 `leading` 徽标点（MD3 `Badge` 语义），
    // 元信息走 `subtitle`。
    final bool unread = _feedUnreadOf(item);
    return ListTile(
      leading: unread
          ? Icon(
              OgLIcons.circle,
              size: OgLIconSize.sm,
              color: Theme.of(context).colorScheme.primary,
            )
          : null,
      title: Text(
        _feedDisplayTitle(item, title),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '$repoName · ${_feedTypeOf(item)} · '
        '${_relativeTime(ghStr(item, 'updated_at'))}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => unawaited(_openFeedItem(item)),
    );
  }

  Widget _buildFeedTab() {
    if (_feed == null) {
      return _SkeletonList(key: const ValueKey<String>('feed-skeleton'));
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
                  setState(() => _feedUnreadOnly = index == 1);
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: OgLSpace.lg),
              child: TextButton(
                onPressed: _markingAllFeed
                    ? null
                    : () => unawaited(_markAllFeedRead()),
                child: _markingAllFeed
                    ? const SizedBox(
                        width: OgLIconSize.sm,
                        height: OgLIconSize.sm,
                        child: CircularProgressIndicator(strokeWidth: 2),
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
                return ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(vertical: OgLSpace.sm),
                  itemCount: shown.length,
                  separatorBuilder: (BuildContext context, int index) =>
                      const Divider(height: 1),
                  itemBuilder: (BuildContext context, int index) => OgLReveal(
                    delay: OgLAnim.staggerOf(context, index),
                    // 模糊只给前几项：每层 ImageFiltered 都是一次 saveLayer。
                    allowBlur: index < 6,
                    child: _buildFeedRow(context, shown[index]),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  // ── tab 2：推荐（双列网格 + 无限下拉）────────────────────────────────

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
                setState(() {
                  _repoCategory = category;
                  _repoGeneration++; // ★ B6-A-01：作废在途旧分类请求
                  _repos.clear();
                  _readmeOf.clear();
                  _versionOf.clear();
                  _repoPage = 1;
                  _repoDone = false;
                  _repoError = null;
                  // ★ 修复「选语言后永远空」：在途旧请求仍占着 _repoLoading，
                  //   新分类的 _loadMoreRepos 会被防重入闸门直接 return，
                  //   列表已清空 → 永远「暂无推荐」。旧请求已被世代作废，
                  //   它的 finally 只复位自己的标志，这里同步解锁。
                  _repoLoading = false;
                });
                unawaited(_loadMoreRepos());
              }
            },
          ),
        ),
        Expanded(
          child: OgLRefreshIndicator(
            onRefresh: () async {
              _repoGeneration++; // ★ B6-A-01：作废在途旧页请求
              _repos.clear();
              _readmeOf.clear();
              _versionOf.clear();
              _repoPage = 1;
              _repoDone = false;
              // ★ 3A-P1-1：在途旧请求已作废，它的 finally 不会复位新世代的
              //   闸门；不同步解锁，_loadMoreRepos 会被重入闸门直接 return，
              //   列表永久卡在骨架（与分类分支 1068 行同一坑）。
              _repoLoading = false;
              await _loadMoreRepos();
            },
            child: _repos.isEmpty && _repoLoading
                ? const _SkeletonList(key: ValueKey<String>('repos-skeleton'))
                : _repos.isEmpty && _repoError != null
                    ? OgLAsyncErrorPane(
                        message: '$_repoError',
                        onRetry: _loadMoreRepos,
                      )
                    : _repos.isEmpty
                        ? OgLAsyncEmptyPane(
                            icon: OgLIcons.folderOpen,
                            text: _t('recommendedEmpty'),
                          )
                        : LayoutBuilder(
                            builder: (BuildContext context,
                                BoxConstraints constraints) {
                              // ★ 宽屏（≥compact 断点）双列拉满信息密度；窄屏单列。
                              final int columns = constraints.maxWidth >=
                                      OgLWindowWidths.compact
                                  ? 2
                                  : 1;
                              final int rows =
                                  (_repos.length + columns - 1) ~/ columns;
                              return ListView.builder(
                                key: ValueKey<String>(
                                    'repos-$_repoCategory-$columns'),
                                controller: _repoScroll,
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.fromLTRB(
                                  OgLSpace.md,
                                  OgLSpace.sm,
                                  OgLSpace.md,
                                  OgLSpace.lg,
                                ),
                                // +1 尾行：加载中骨架或空占位。
                                itemCount: rows + 1,
                                itemBuilder: (BuildContext context, int row) {
                                  if (row == rows) {
                                    if (_repoDone) {
                                      return const SizedBox.shrink();
                                    }
                                    // ★ 翻页失败时给可重试尾行，不再永久转骨架、
                                    //   也不让 _onRepoScroll 反复触发失败请求。
                                    if (_repoError != null) {
                                      return Padding(
                                        padding:
                                            const EdgeInsets.all(OgLSpace.md),
                                        child: OutlinedButton(
                                          onPressed: () =>
                                              unawaited(_loadMoreRepos()),
                                          child: Text(_t('categoryRetry')),
                                        ),
                                      );
                                    }
                                    return const Padding(
                                      padding: EdgeInsets.all(OgLSpace.md),
                                      child: _SkeletonRow(
                                        key: ValueKey<String>('repos-more'),
                                      ),
                                    );
                                  }
                                  return Row(
                                    key: ValueKey<String>(
                                        'repos-row-$row-$columns'),
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      for (int col = 0; col < columns; col++)
                                        Expanded(
                                          child: row * columns + col <
                                                  _repos.length
                                              ? Padding(
                                                  padding: const EdgeInsets.all(
                                                      OgLSpace.xxs),
                                                  child: _RepoCard(
                                                    key: ValueKey<String>(
                                                      'repo-${_repos[row * columns + col].fullName}',
                                                    ),
                                                    repo: _repos[
                                                        row * columns + col],
                                                    excerpt: _readmeOf[_repos[
                                                                row * columns +
                                                                    col]
                                                            .fullName] ??
                                                        '',
                                                    version: _versionOf[_repos[
                                                            row * columns + col]
                                                        .fullName],
                                                    onOpen: _openRepo,
                                                    onActions: _showRepoActions,
                                                  ),
                                                )
                                              : const SizedBox.shrink(),
                                        ),
                                    ],
                                  );
                                },
                              );
                            },
                          ),
          ),
        ),
      ],
    );
  }

  /// 推荐卡片长按菜单：打开仓库 / 复制克隆地址 / 在浏览器打开。
  Future<void> _showRepoActions(BuildContext context, GhRepo repo) async {
    final String? action = await showModalBottomSheet<String>(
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

  // ── tab 3：Issues（紧凑行式 + FilterChip 横滑筛选）────────────────────

  /// Issues 筛选档 → chip 文案。
  String _issuesFilterLabel(int filter) => switch (filter) {
        1 => _t('issuesMine'),
        2 => _t('issuesStar'),
        _ => _t('issuesAll'),
      };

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
              setState(() => _issuesFilter = filter);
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
                ? _SkeletonList(key: const ValueKey<String>('issues-skeleton'))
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
                        return ListView.separated(
                          padding:
                              const EdgeInsets.symmetric(vertical: OgLSpace.sm),
                          itemCount: shown.length,
                          separatorBuilder: (BuildContext context, int index) =>
                              const Divider(height: 1),
                          itemBuilder: (BuildContext context, int index) {
                            final Map<String, dynamic> item = shown[index];
                            final bool mine = _mineUrls.contains(
                              ghStr(item, 'html_url'),
                            );
                            final ThemeData theme = Theme.of(context);
                            // ★ 精修：状态由「仅色点」升级为**文字徽标**——
                            //   开放/已关闭一眼可辨，读屏也拿到状态词；同时修掉
                            //   此前把 issue_page 的加载态文案 openNow（「打开中」）
                            //   误当「开放」状态词的缺陷。
                            final String state = ghStr(item, 'state');
                            final bool closed = state == 'closed';
                            final String stateLabel = closed
                                ? _t('issueStateClosed')
                                : _t('issueStateOpen');
                            // 状态色（closed = 次要色，open = 主色），供徽标取用。
                            final Color stateColor = closed
                                ? theme.colorScheme.secondaryContainer
                                : theme.colorScheme.primaryContainer;
                            // a11y：可点击议题行补 button 语义，状态词进 label。
                            return Semantics(
                              button: true,
                              label: '$stateLabel, ${ghStr(item, 'title')}, '
                                  '${_repoFullOf(item)} #${ghInt(item, 'number')}',
                              onTap: () => unawaited(_openIssue(item)),
                              excludeSemantics: true,
                              child: InkWell(
                                key: ValueKey<String>(
                                  'issue-${ghStr(item, 'html_url')}',
                                ),
                                onTap: () => unawaited(_openIssue(item)),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: OgLSpace.lg,
                                    vertical: OgLSpace.sm,
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.center,
                                              children: <Widget>[
                                                // 状态徽标：文字 + 容器色底，
                                                // 全部取自 colorScheme，无裸色值。
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: OgLSpace.sm,
                                                    vertical: OgLSpace.xxs,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: stateColor,
                                                    borderRadius: OgLRadius.cXs,
                                                  ),
                                                  child: Text(
                                                    stateLabel,
                                                    style: theme
                                                        .textTheme.labelSmall
                                                        ?.copyWith(
                                                      color: closed
                                                          ? theme.colorScheme
                                                              .onSecondaryContainer
                                                          : theme.colorScheme
                                                              .onPrimaryContainer,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(
                                                    width: OgLSpace.sm),
                                                Expanded(
                                                  child: Text(
                                                    ghStr(item, 'title'),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: theme
                                                        .textTheme.titleMedium,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(
                                                height: OgLSpace.xxs),
                                            Text(
                                              '${mine ? '@me · ' : ''}'
                                              '${_repoFullOf(item)} '
                                              '#${ghInt(item, 'number')} · '
                                              '${ghLogin(item)} · '
                                              '${_relativeTime(ghStr(item, 'created_at'))}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                color: theme.colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: OgLSpace.sm),
                                      // 右侧：评论数 + 进入箭头。
                                      Semantics(
                                        label: _t('issuesComments', {
                                          'count': ghInt(item, 'comments'),
                                        }),
                                        excludeSemantics: true,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: <Widget>[
                                            Icon(
                                              OgLIcons.chatBubbleOutline,
                                              size: OgLIconSize.sm,
                                              color: theme
                                                  .colorScheme.onSurfaceVariant,
                                            ),
                                            const SizedBox(width: OgLSpace.xxs),
                                            Text(
                                              '${ghInt(item, 'comments')}',
                                              style: theme.textTheme.bodySmall,
                                            ),
                                            const SizedBox(width: OgLSpace.xxs),
                                            Icon(
                                              OgLIcons.chevronRight,
                                              size: OgLIconSize.md,
                                              color: theme
                                                  .colorScheme.onSurfaceVariant,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ), // Semantics 议题行
                            );
                          },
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

/// 搜索结果页（独立路由）：仓库 / 代码两种模式，输入即搜（300ms 防抖）。
class SearchResultsPage extends StatefulWidget {
  /// 创建结果页。
  const SearchResultsPage({
    required this.surface,
    required this.query,
    required this.mode,
    this.repoScope,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 初始查询词。
  final String query;

  /// 初始模式（0 仓库 / 1 代码 / 2 用户）。
  final int mode;

  /// 仓库内搜索作用域（`owner/name`）：代码搜索自动附加 `repo:` 限定。
  final String? repoScope;

  @override
  State<SearchResultsPage> createState() => _SearchResultsPageState();
}

class _SearchResultsPageState extends State<SearchResultsPage> {
  late final TextEditingController _input;
  late int _mode;
  late String _query;
  AsyncController<List<_SearchHit>>? _results;
  Timer? _debounce;

  static const Duration _debounceWindow = Duration(milliseconds: 300);

  @override
  void initState() {
    super.initState();
    _input = TextEditingController(text: widget.query);
    _mode = widget.mode;
    _query = widget.query;
    unawaited(_run());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _input.dispose();
    _results?.dispose();
    super.dispose();
  }

  void _scheduleSearch() {
    _debounce?.cancel();
    _debounce = Timer(_debounceWindow, () {
      if (mounted) {
        unawaited(_run());
      }
    });
  }

  Future<void> _run() async {
    final String rawQuery = _input.text.trim();
    // ★ 6A-01：空查询不得拼出 `repo:owner/repo `（否则进页即搜代码）。
    final String q = rawQuery.isEmpty
        ? ''
        : (widget.repoScope != null &&
                widget.repoScope!.isNotEmpty &&
                _mode == 1 &&
                !rawQuery.contains('repo:'))
            ? 'repo:${widget.repoScope} $rawQuery'
            : rawQuery;
    if (q.isEmpty) {
      // ★ 清空搜索词：必须清掉上一次结果，否则输入框空了却还显示旧命中。
      _debounce?.cancel();
      _results?.dispose();
      if (mounted) {
        setState(() {
          _results = null;
          _query = '';
        });
      }
      return;
    }
    if (q == _query && _results != null) {
      return;
    }
    _query = q;
    final AsyncController<List<_SearchHit>> controller =
        AsyncController<List<_SearchHit>>(
      label: _t(
        _mode == 0
            ? 'repoSearch'
            : _mode == 1
                ? 'codeSearch'
                : 'userSearch',
      ),
      isEmpty: (List<_SearchHit> value) => value.isEmpty,
      loader: () async {
        if (_mode == 0) {
          final List<GhRepo> repos =
              await widget.surface.domain.api.searchRepos(q, perPage: 30);
          return repos
              .map(
                (GhRepo repo) => _SearchHit(
                  title: repo.fullName,
                  subtitle: _repoSubtitle(repo),
                  repo: repo,
                ),
              )
              .toList();
        }
        if (_mode == 2) {
          final List<Map<String, dynamic>> items =
              await widget.surface.domain.api.searchUsers(q, perPage: 30);
          return items.map((Map<String, dynamic> item) {
            final String login = ghStr(item, 'login');
            final String kind = ghStr(item, 'type') == 'Organization'
                ? _t('orgKind')
                : _t('userKind');
            return _SearchHit(
              title: login,
              subtitle: kind,
              user: login,
              avatarUrl: ghStr(item, 'avatar_url'),
            );
          }).toList();
        }
        final List<Map<String, dynamic>> items =
            await widget.surface.domain.api.searchCode(q, perPage: 30);
        return items.map(_hitFromCode).toList();
      },
    );
    final AsyncController<List<_SearchHit>>? old = _results;
    setState(() => _results = controller);
    old?.dispose();
    unawaited(controller.load());
  }

  _SearchHit _hitFromCode(Map<String, dynamic> item) {
    final String path = ghStr(item, 'path');
    final String name = ghStr(item, 'name');
    final Object? matches = item['text_matches'];
    String fragment = '';
    if (matches is List<Object?>) {
      for (final Object? match in matches) {
        if (match is Map<Object?, Object?>) {
          final String text = ghStr(
            Map<String, dynamic>.from(match),
            'fragment',
          ).trim();
          if (text.isNotEmpty) {
            fragment = text.replaceAll(RegExp(r'\s+'), ' ').trim();
            break;
          }
        }
      }
    }
    final Object? repoRaw = item['repository'];
    final GhRepo repo = repoRaw is Map<Object?, Object?>
        ? GhRepo.fromJson(Map<String, dynamic>.from(repoRaw))
        : GhRepo.fromJson(const <String, dynamic>{});
    return _SearchHit(
      title: path.isEmpty ? name : path,
      subtitle: fragment.isEmpty ? _t('openFileHint') : fragment,
      repo: repo.fullName.isEmpty ? null : repo,
      initialPath: path.isEmpty ? null : path,
    );
  }

  String _repoSubtitle(GhRepo repo) {
    final List<String> meta = <String>[
      if (repo.language != null && repo.language!.isNotEmpty) repo.language!,
      _t('starsCount', {'count': repo.stars}),
      if (repo.isPrivate) _t('private'),
    ];
    final String? desc = repo.description;
    return desc == null || desc.isEmpty
        ? meta.join(' · ')
        : '${meta.join(' · ')} — $desc';
  }

  Future<void> _open(_SearchHit hit) async {
    final String? user = hit.user;
    if (user != null && user.isNotEmpty) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext context) =>
              UserPage(surface: widget.surface, username: user),
        ),
      );
      return;
    }
    final GhRepo? repo = hit.repo;
    if (repo == null) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => RepoPage(
          surface: widget.surface,
          repo: repo,
          initialPath: hit.initialPath,
          // 与搜索结果的共享元素 scope 一致（否则 Hero tag 不匹配、静默不飞）。
          sharedScope: 'search',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AsyncController<List<_SearchHit>>? controller = _results;
    return Scaffold(
      appBar: OgLAppBar(title: Text(_t('searchResults'))),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OgLSpace.lg,
              OgLSpace.md,
              OgLSpace.lg,
              OgLSpace.xxs,
            ),
            child: Column(
              children: <Widget>[
                SegmentedButton<int>(
                  segments: <ButtonSegment<int>>[
                    ButtonSegment<int>(value: 0, label: Text(_t('tabRepos'))),
                    ButtonSegment<int>(value: 1, label: Text(_t('tabCode'))),
                    ButtonSegment<int>(value: 2, label: Text(_t('tabUsers'))),
                  ],
                  selected: <int>{_mode},
                  showSelectedIcon: false,
                  onSelectionChanged: (Set<int> selection) {
                    if (selection.isNotEmpty && selection.first != _mode) {
                      setState(() {
                        _mode = selection.first;
                        _query = '';
                      });
                      unawaited(_run());
                    }
                  },
                ),
                const SizedBox(height: OgLSpace.md),
                TextField(
                  controller: _input,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: _t('queryHint'),
                    prefixIcon: const Icon(OgLIcons.search),
                  ),
                  onChanged: (String _) => _scheduleSearch(),
                  onSubmitted: (String _) => unawaited(_run()),
                ),
              ],
            ),
          ),
          Expanded(
            child: controller == null
                ? OgLAsyncEmptyPane(
                    icon: OgLIcons.search,
                    text: _t('startHint'),
                    topAligned: true,
                  )
                : AsyncView<List<_SearchHit>>(
                    controller: controller,
                    emptyIcon: OgLIcons.searchOff,
                    emptyText: _t('noResults', {'query': _query}),
                    // 3A-P2-3：重搜必须真正发请求。`_run()` 在 q 未变且
                    //    结果非空时会提前 return，空态按钮因此是空操作。
                    emptyAction: FilledButton.tonal(
                      onPressed: () {
                        _query = '';
                        unawaited(_run());
                      },
                      child: Text(_t('searchAgain')),
                    ),
                    builder: (BuildContext context, List<_SearchHit> hits) =>
                        ListView.separated(
                      itemCount: hits.length,
                      separatorBuilder: (BuildContext context, int index) =>
                          const Divider(height: 1),
                      itemBuilder: (BuildContext context, int index) {
                        final _SearchHit hit = hits[index];
                        return OgLReveal(
                          delay: OgLAnim.staggerOf(context, index),
                          // 模糊只给前几项：每层 ImageFiltered 都是一次 saveLayer。
                          allowBlur: index < 6,
                          child: ListTile(
                            leading: hit.user != null &&
                                    hit.avatarUrl != null &&
                                    hit.avatarUrl!.isNotEmpty
                                ? ClipOval(
                                    child: Image.network(
                                      hit.avatarUrl!,
                                      width: OgLIconSize.avatar,
                                      height: OgLIconSize.avatar,
                                      fit: BoxFit.cover,
                                      semanticLabel: hit.title,
                                      errorBuilder: (BuildContext _, Object __,
                                              StackTrace? ___) =>
                                          const Icon(
                                        OgLIcons.personOutline,
                                        size: OgLIconSize.avatar,
                                      ),
                                    ),
                                  )
                                : Icon(
                                    hit.user != null
                                        ? OgLIcons.personOutline
                                        : hit.initialPath == null
                                            ? OgLIcons.folderOutlined
                                            : OgLIcons.descriptionOutlined,
                                  ),
                            title: Text(
                              hit.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              hit.subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => unawaited(_open(hit)),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
