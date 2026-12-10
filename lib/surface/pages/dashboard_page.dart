/// L3 展示级 · 首页（我的仓库 / 星标仓库，分页）。
///
/// - 分段切换：`SegmentedButton`（我的 / 星标）；
/// - 列表：MD3 `ListTile` + 下拉刷新 + 自动加载下一页；
/// - 四态（载 / 空 / 错 / 有数据）统一收敛；错误可见且可重试。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/error_presenter.dart';
import '../controller/notice_center.dart';
import '../controller/notifier.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/anim/anim_preload.dart';
import '../view/widgets/scroll_aware_action.dart';
import './download_manager_page.dart';
import './login_page.dart';
import './new_repo_page.dart';
import './notifications_page.dart';
import './repo_page.dart';
import './search_page.dart';

/// 取 `dashboard_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'dashboard_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 每页条数。
const int _kPageSize = 30;

// ── 分级预加载（页面级登记）─────────────────────────────────────────────
// 策略表在 `widgets/anim/anim_preload.dart`：档位 0 不预加载 / 档位 1 仅当前页面 /
// 档位 2 追加"全屏动画"且额度最大 / 档位 3 再追加"下一子层级"。本页只**登记**，
// 准入与拒收全由那张表决定（这里不写任何 `if (level >= n)`）。

/// 首页预加载作用域：**与壳里的 group 逐字一致**（`client_shell.dart` 用
/// `'ogl-tab-${tab.name}'` 包住每个 tab 页）。
///
/// 一致才有意义：切走 tab 时壳会整组取消本页未完成的预加载并归还额度 ——
/// 预加载因此不会"人走了还在偷偷烧"。本页不自己再套一层 boundary。
const String _kPreloadGroup = 'ogl-tab-home';

/// 预登记"列表前几项"的条数。
///
/// **不能逐项登记**：一屏 30 条会在登记时把数量 / 内存额度瞬间打满，
/// 而且和 `OgLReveal` 的**视口驱动**重复（没进视口的行本来就不该提前解码）。
const int _kPreloadLeads = 3;

/// 头像的**估算**内存（GitHub 头像 10–40 KB 量级）。
///
/// 图片项的默认估算是 2 MiB；照默认给，4 项就预扣 8 MiB —— 档位 1 的总额度只有
/// 4 MiB，等于把别的页面的额度挤没了。估算按实际量级给才是"不要过了"。
const int _kAvatarBytes = 96 * 1024;

/// 账号头像的幂等键（同一资源同一 id）。
String _accountAvatarId(String login) => 'avatar:account:$login';

/// 仓库 owner 头像的幂等键。
///
/// ★ 跨文件约定：`repo_page`（子页自己）与 `search_page`（结果行 / push 侧）
/// 用的是**同一个** id —— 同一张头像在整条链路上只解一次。
String _repoAvatarId(String fullName) => 'avatar:repo:$fullName';

/// 子页（仓库页）的路由作用域：`route:repo:<fullName>`。
///
/// ★ 跨文件约定：`repo_page` 的自身登记用同一条规则，push 出来的子页也会被包上
/// **同名**的 `OgLAnimPreloadBoundary`（pop = 整组取消，不留下的在途项）。
String _repoRouteGroup(String fullName) => 'route:repo:$fullName';

/// 通知中心的路由作用域（本页是它的 push 方；`notifications_page` 用同一条）。
const String _kNotificationsRouteGroup = 'route:notifications';

/// 首页仓库行（MD3 `ListTile` + Hero 共享标题）。
///
/// 内容层保持不透明：底色用 `colorScheme.surface`，与玻璃顶栏 / 底栏严格分层。
/// 分隔线走 `Divider(indent:)`，缩进到文字起点（HIG inset 分隔）。
class _RepoRow extends StatelessWidget {
  const _RepoRow({
    required this.repo,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final GhRepo repo;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme text = Theme.of(context).textTheme;
    return OgLSharedTitle(
      tag: 'ogl-repo:${repo.fullName}',
      child: Material(
        color: scheme.surface,
        child: ListTile(
          leading: Icon(
            repo.isPrivate ? Icons.lock_outline : Icons.folder_outlined,
          ),
          title: Text(
            title,
            style: text.titleMedium,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            subtitle,
            style: text.bodySmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
      ),
    );
  }
}

/// 首页。
class DashboardPage extends StatefulWidget {
  /// 创建页面。
  const DashboardPage({required this.surface, super.key});

  /// 表面桥。
  final SurfaceBridge surface;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  int _segment = 0;

  /// 游客判定缓存（首帧后由 [_resolveGuest] 填）：true = 未登录。
  /// 只影响空态 CTA 文案与分流；建仓入口本身再做一次实时判定，不依赖它。
  bool _guestNoAccount = true;

  /// 列表滚动位置：交给 [ScrollAwareAction] 判定"下滑收边 / 上滑弹回 / 近底部收起"。
  final ScrollController _scroll = ScrollController();
  late final _RepoPaged _mine = _RepoPaged(
    loader: (int page) => widget.surface.domain.api.myRepos(
      perPage: _kPageSize,
      page: page,
      sort: 'updated',
    ),
  );
  late final _RepoPaged _starred = _RepoPaged(
    loader: (int page) =>
        widget.surface.domain.api.starredRepos(perPage: _kPageSize, page: page),
  );

  _RepoPaged get _active => _segment == 0 ? _mine : _starred;

  @override
  void initState() {
    super.initState();
    // ★ 自动加载：滚动到距底部 300px 时触发当前分页控制器的 loadMore。
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_bootstrap()),
    );
    unawaited(_resolveGuest());
    // 分级预加载：本页主视觉的图片资源 = 身份头像。
    // - 账号头像 → `currentPage`（档位 ≥1）；
    // - 列表前几项的 owner 头像 → 数据落地后才登记（见 [_preloadRepoAvatars]）。
    // 登记动作本身不碰 UI、不持有 context；档位不够时被策略表**拒收**（不排队）。
    unawaited(_preloadAccountAvatar());
  }

  /// 游客态判定（供「新建仓库」按钮分流）：未登录时不弹创建页，
  /// 改引导去登录。首帧后判定一次，与本页头像预加载同节奏。
  Future<void> _resolveGuest() async {
    final GhAccount? account = await _activeAccountOrNull();
    if (!mounted) {
      return;
    }
    setState(() => _guestNoAccount = account == null);
  }

  /// 「新建仓库」/空态 CTA：已登录 → 创建页；游客 → 登录页（复用
  /// `client_shell` 同一条登录导航：`LoginPage` 带 `onLoggedIn` 回调）。
  Future<void> _createRepoOrLogin() async {
    final GhAccount? account = await _activeAccountOrNull();
    if (!mounted) {
      return;
    }
    if (account == null) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext routeContext) => LoginPage(
            surface: widget.surface,
            onLoggedIn: () async {
              if (!routeContext.mounted) {
                return;
              }
              Navigator.of(routeContext).pop();
            },
          ),
        ),
      );
      if (mounted) {
        await _resolveGuest();
        await _mine.refresh();
      }
      return;
    }
    await _createRepo();
  }

  /// 首帧后拉第一页；数据落地即登记（列表前几项的）owner 头像。
  Future<void> _bootstrap() async {
    await _mine.refresh();
    _preloadRepoAvatars();
  }

  /// 滚动自动加载（★ 替代手动「加载更多」按钮）：距底 300px 触发；
  /// loading/done 由分页控制器自身闸门防重入。
  void _onScroll() {
    if (!_scroll.hasClients) return;
    final _RepoPaged p = _segment == 0 ? _mine : _starred;
    if (p.loading || p.done) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 300) {
      unawaited(p.loadMore());
    }
  }

  @override
  void dispose() {
    _mine.dispose();
    _starred.dispose();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  /// 打开**仓库搜索结果页**（空查询、仓库模式）。
  ///
  /// 为什么是这里而不是 DiscoverPage：用户反馈「搜索仓库功能没有看到」——
  /// 搜索功能一直都在（`SearchResultsPage`），只是入口埋在发现页里。
  /// 首页给它一个**一步直达**的入口：不预填任何词，进来就能搜。
  void _openRepoSearch() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            SearchResultsPage(surface: widget.surface, query: '', mode: 0),
      ),
    );
  }

  /// 跳到发现页（星标为空时给一条"去哪逛逛"的路）。
  void _goDiscover() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            DiscoverPage(surface: widget.surface),
      ),
    );
  }

  void _segmentChanged(int value) {
    setState(() => _segment = value);
    // 已有数据就不再重拉：每次切段都 refresh 会让列表先清空、再重新请求，
    // 用户看到的是"一切回就白一下"。空或出错时才自动去取。
    final _RepoPaged active = _active;
    if (active.items.isEmpty && !active.loading) {
      unawaited(_refreshActive());
    }
  }

  /// 刷新当前分段，并按新数据重新登记头像（同 id 幂等，重复调用无成本）。
  Future<void> _refreshActive() async {
    await _active.refresh();
    _preloadRepoAvatars();
  }

  /// 登记当前账号头像（`currentPage`：档位 ≥1 准入，否则被策略表拒收）。
  ///
  /// 头像是本页身份区**唯一的网络图片资源**（`GhAccount.avatarUrl`）；解码结果进
  /// Flutter 自己的 `ImageCache`，键 = 图片地址 —— 与之后真正绘制头像的控件共用
  /// 同一条缓存项。取不到账号（未登录 / 保险库读失败）时**安静跳过**：
  /// 预加载是可选优化，不该反过来打扰用户。
  Future<void> _preloadAccountAvatar() async {
    final GhAccount? account = await _activeAccountOrNull();
    if (account == null) {
      return;
    }
    final String? url = account.avatarUrl;
    if (url == null || url.isEmpty) {
      return;
    }
    if (OgLAnimPreload.register(
      OgLAnimPreloadJob.image(
        id: _accountAvatarId(account.login),
        group: _kPreloadGroup,
        kind: OgLAnimPreloadKind.currentPage,
        image: NetworkImage(url),
        weightBytes: _kAvatarBytes,
      ),
    )) {
      OgLAnimPreload.schedule();
    }
  }

  /// 当前账号；取不到就是 `null`（未登录 / 安全保险库读取失败都算"没有头像可预热"）。
  Future<GhAccount?> _activeAccountOrNull() async {
    try {
      return await widget.surface.domain.auth.activeAccount();
    } catch (_) {
      return null;
    }
  }

  /// 登记列表**前 [_kPreloadLeads] 项**仓库的 owner 头像。
  ///
  /// 档位口径（照抄库文档的判定）：
  /// - 第 1 项是"整页 loading → data"替换完成后首帧里的**第一张图** →
  ///   `fullScreen`（档位 ≥2，本档额度最大，正是为它准备的）；
  /// - 其余项是**列表单项入场**（`OgLReveal`，视口驱动）→ `currentPage`（档位 ≥1）。
  void _preloadRepoAvatars() {
    final List<GhRepo> items = _active.items;
    final int take =
        items.length < _kPreloadLeads ? items.length : _kPreloadLeads;
    bool registered = false;
    for (int i = 0; i < take; i++) {
      final GhRepo repo = items[i];
      final String? url = repo.owner.avatarUrl;
      if (url == null || url.isEmpty) {
        continue;
      }
      registered = OgLAnimPreload.register(
            OgLAnimPreloadJob.image(
              id: _repoAvatarId(repo.fullName),
              group: _kPreloadGroup,
              kind: i == 0
                  ? OgLAnimPreloadKind.fullScreen
                  : OgLAnimPreloadKind.currentPage,
              image: NetworkImage(url),
              weightBytes: _kAvatarBytes,
              // 首屏首图先跑（优先级小的先跑）。
              priority: i == 0 ? -1 : 0,
            ),
          ) ||
          registered;
    }
    if (registered) {
      OgLAnimPreload.schedule();
    }
  }

  /// 为**即将 push** 的子页登记它首帧要用的图（`childLevel`：**仅档位 3** 准入）。
  ///
  /// 用 [OgLAnimPreloadBoundary] 把子页包成 `route:repo:<fullName>` 作用域：
  /// 子页自己（`repo_page`）会用**同一个 group + 同一个 id** 再登记一次 ——
  /// 档位 3 下这一条先跑（子页首帧前就已解码），档位 1 / 2 下它被拒收，
  /// 子页仍会按 `currentPage` 自行登记。**幂等键相同**，所以不会重复解码。
  void _preloadChildRepoRoute(GhRepo repo) {
    final String? url = repo.owner.avatarUrl;
    if (url == null || url.isEmpty) {
      return;
    }
    if (OgLAnimPreload.register(
      OgLAnimPreloadJob.image(
        id: _repoAvatarId(repo.fullName),
        group: _repoRouteGroup(repo.fullName),
        kind: OgLAnimPreloadKind.childLevel,
        image: NetworkImage(url),
        weightBytes: _kAvatarBytes,
        priority: -1,
      ),
    )) {
      OgLAnimPreload.schedule();
    }
  }

  /// 打开仓库页；返回 `true` 表示该仓库**已被删除**，此时刷新当前列表。
  Future<void> _openRepo(GhRepo repo) async {
    _preloadChildRepoRoute(repo);
    final bool? deleted = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => OgLAnimPreloadBoundary(
          group: _repoRouteGroup(repo.fullName),
          // 声明本作用域要参与的两类（子页自己登记 currentPage，父页替它登记
          // childLevel）；真正准入仍由档位策略表决定。
          kinds: const <OgLAnimPreloadKind>[
            OgLAnimPreloadKind.currentPage,
            OgLAnimPreloadKind.childLevel,
          ],
          child: RepoPage(surface: widget.surface, repo: repo),
        ),
      ),
    );
    if (deleted == true && mounted) {
      await _active.refresh();
    }
  }

  void _openDownloads() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            DownloadManagerPage(surface: widget.surface),
      ),
    );
  }

  void _openNotifications() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        // 子页是 push 出来的路由：包一层路由作用域 `route:notifications`
        //（`notifications_page` 自己也按这条登记），pop 时整组取消未完成项。
        builder: (BuildContext context) => const OgLAnimPreloadBoundary(
          group: _kNotificationsRouteGroup,
          kinds: <OgLAnimPreloadKind>[OgLAnimPreloadKind.currentPage],
          child: NotificationsPage(),
        ),
      ),
    );
  }

  Future<void> _createRepo() async {
    final GhRepo? created = await Navigator.of(context).push<GhRepo>(
      MaterialPageRoute<GhRepo>(
        builder: (BuildContext context) => NewRepoPage(surface: widget.surface),
      ),
    );
    if (created == null || !mounted) {
      return;
    }
    OgLAppLog.instance.result(_t('home'), _t('repoCreated'), created.fullName);
    OgLNotifier.of(context)
        .success(_t('repoCreatedName', {'name': created.fullName}));
    await _mine.refresh();
    if (mounted) {
      setState(() => _segment = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme text = Theme.of(context).textTheme;
    final List<Widget> actions = <Widget>[
      // ★ 搜索入口（全局可发现性）：顶栏图标一步直达仓库搜索结果页。
      IconButton(
        icon: const Icon(Icons.search),
        tooltip: _t('searchTooltip'),
        onPressed: _openRepoSearch,
      ),
      ValueListenableBuilder<int>(
        valueListenable: OgLAppLog.instance.alertCount,
        builder: (BuildContext context, int alerts, Widget? _) => Badge(
          label: Text('$alerts'),
          isLabelVisible: alerts > 0,
          child: IconButton(
            icon: const Icon(Icons.notifications_outlined),
            tooltip: _t('notifications'),
            onPressed: _openNotifications,
          ),
        ),
      ),
      ListenableBuilder(
        listenable: widget.surface.domain.downloads,
        builder: (BuildContext context, Widget? _) {
          final int running = widget.surface.domain.downloads.runningCount;
          return Badge(
            label: Text('$running'),
            isLabelVisible: running > 0,
            child: IconButton(
              icon: const Icon(Icons.download_outlined),
              tooltip: _t('downloads'),
              onPressed: _openDownloads,
            ),
          );
        },
      ),
    ];

    // -- MD3 大标题顶栏：SliverAppBar.large 随滚动收缩（MD3 Large Top App Bar） --
    // 内容从顶栏下方滚过（extendBodyBehindAppBar），被 sigma20 blur 透出。
    // FlexibleSpaceBar 的 title 在展开态用 34pt Regular、收缩到 17pt w600。
    final double expandedHeight = kToolbarHeight + 104;
    Widget content = CustomScrollView(
      controller: _scroll,
      slivers: <Widget>[
        SliverAppBar.large(
          pinned: true,
          expandedHeight: expandedHeight,
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          actions: actions,
          // MD3 大标题展开区：背景走 `surfaceContainer` 色阶，
          // 标题在展开/收起两态间按高度插值（MD3 Large Top App Bar 语义）。
          flexibleSpace: ColoredBox(
            color: scheme.surfaceContainer,
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double t = (constraints.maxHeight - kToolbarHeight) /
                    (expandedHeight - kToolbarHeight);
                final double clamped = t.clamp(0.0, 1.0).toDouble();
                final TextStyle? collapsed = text.titleMedium?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                );
                final TextStyle? expanded = text.displaySmall?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w400,
                );
                // t=1 展开：大标题；t=0 收缩：标准 AppBar 标题。
                // 操作区由 SliverAppBar.actions 绘制，这里只画大标题。
                return FlexibleSpaceBar(
                  title: Text(
                    _t('home'),
                    style: TextStyle.lerp(collapsed, expanded, clamped),
                  ),
                  titlePadding: const EdgeInsetsDirectional.only(
                    start: OgLSpace.lg,
                    bottom: OgLSpace.md,
                  ),
                );
              },
            ),
          ),
        ),
        // -- 分段控件 --
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              OgLSpace.lg,
              OgLSpace.md,
              OgLSpace.lg,
              OgLSpace.xxs,
            ),
            child: SegmentedButton<int>(
              segments: <ButtonSegment<int>>[
                ButtonSegment<int>(value: 0, label: Text(_t('mine'))),
                ButtonSegment<int>(value: 1, label: Text(_t('starred'))),
              ],
              selected: <int>{_segment},
              showSelectedIcon: false,
              onSelectionChanged: (Set<int> selection) {
                if (selection.isNotEmpty) {
                  _segmentChanged(selection.first);
                }
              },
            ),
          ),
        ),
        // -- 搜索入口（真实可点；此前是"长得像搜索框却不可点"的静态卡片）--
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              OgLSpace.lg,
              OgLSpace.sm,
              OgLSpace.lg,
              OgLSpace.lg,
            ),
            child: Semantics(
              button: true,
              label: _t('searchHint'),
              child: Material(
                color: scheme.surfaceContainerHigh,
                borderRadius: OgLRadius.cLg,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _openRepoSearch,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: OgLSpace.lg,
                      vertical: OgLSpace.md,
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.search,
                          size: OgLIconSize.lg,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: OgLSpace.md),
                        Expanded(
                          child: Text(
                            _t('searchHint'),
                            style: text.bodyMedium
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                        Icon(
                          Icons.arrow_forward,
                          size: OgLIconSize.sm,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // -- 四态列表 --
        ListenableBuilder(
          listenable: _active,
          builder: (BuildContext context, Widget? _) {
            final _RepoPaged p = _active;
            if (p.items.isEmpty && p.loading) {
              return const SliverToBoxAdapter(
                child: OgLAsyncTopSkeleton(
                  rows: 4,
                  rowHeight: 72,
                  leadingSize: 40,
                ),
              );
            }
            if (p.items.isEmpty && p.error != null) {
              return SliverToBoxAdapter(
                child: OgLAsyncErrorPane(
                  message: p.error!,
                  onRetry: p.refresh,
                ),
              );
            }
            if (p.items.isEmpty) {
              return SliverToBoxAdapter(
                child: OgLAsyncEmptyPane(
                  topAligned: true,
                  icon: Icons.folder_outlined,
                  text: _segment == 0 ? _t('emptyMine') : _t('emptyStarred'),
                  action: _segment == 0
                      ? FilledButton.icon(
                          onPressed: _createRepoOrLogin,
                          icon: const Icon(Icons.add),
                          label: Text(_guestNoAccount
                              ? OgLI18n.instance.t('login', 'signIn')
                              : _t('newRepo')),
                        )
                      : FilledButton.tonalIcon(
                          onPressed: _goDiscover,
                          icon: const Icon(Icons.search),
                          label: Text(OgLI18n.instance.t('shell', 'goSearch')),
                        ),
                ),
              );
            }
            return SliverList.separated(
              itemCount: p.items.length + (p.done ? 0 : 1),
              separatorBuilder: (BuildContext context, int index) =>
                  const Divider(indent: OgLSpace.lg + 40 + OgLSpace.md),
              itemBuilder: (BuildContext context, int index) {
                if (index == p.items.length) {
                  return const Padding(
                    padding: EdgeInsets.all(OgLSpace.md),
                    child: Center(child: OgLAsyncSkeleton(rows: 2)),
                  );
                }
                final GhRepo repo = p.items[index];
                return OgLReveal(
                  delay: OgLAnim.staggerOf(context, index),
                  child: _RepoRow(
                    repo: repo,
                    title: repo.fullName,
                    subtitle: _repoSubtitle(repo),
                    onTap: () => _openRepo(repo),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
    // 下拉刷新：CustomScrollView 需要 RefreshIndicator 的 Scrollable 后代。
    content = OgLRefreshIndicator(onRefresh: _refreshActive, child: content);

    return Scaffold(
      extendBodyBehindAppBar: true,
      // 顶栏浮在内容之上：MD3 SliverAppBar + surfaceContainer 底色，
      // 滚动时由 scrolledUnderElevation 表达抬升。
      floatingActionButton: ScrollAwareAction(
        controller: _scroll,
        child: FloatingActionButton.extended(
          onPressed: _createRepoOrLogin,
          icon: const Icon(Icons.add),
          label: Text(_guestNoAccount
              ? OgLI18n.instance.t('login', 'signIn')
              : _t('newRepo')),
        ),
      ),
      body: content,
    );
  }

  String _repoSubtitle(GhRepo repo) {
    final List<String> meta = <String>[
      if (repo.language != null && repo.language!.isNotEmpty) repo.language!,
      _t('starsCount', {'count': repo.stars}),
      if (repo.isPrivate) _t('private'),
    ];
    final String? desc = repo.description;
    if (desc == null || desc.isEmpty) {
      return meta.join(' · ');
    }
    return '${meta.join(' · ')} — $desc';
  }
}

/// 分页仓库源。
class _RepoPaged extends ChangeNotifier {
  _RepoPaged({required this.loader});

  final Future<List<GhRepo>> Function(int page) loader;

  final List<GhRepo> items = <GhRepo>[];
  int _page = 1;
  bool loading = false;
  bool done = false;
  String? error;

  bool _disposed = false;

  /// 刷新排队标记：刷新请求在途时置位，等当前请求结束后**重放**。
  bool _refreshQueued = false;

  /// 请求代次：每次刷新 +1；过期响应（旧代次）一律丢弃。
  ///
  /// 这解决两个真实竞态：快速下拉刷新时「第一页永久缺失」，
  /// 以及切换筛选 / 加载更多交错时的「重复条目、显示与筛选不符的数据」。
  int _generation = 0;

  /// 释放后不再通知（在途回写静默丢弃）。
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (_disposed) {
      return;
    }
    notifyListeners();
  }

  Future<void> loadMore() async {
    if (_disposed || loading || done) {
      return;
    }
    final int generation = _generation;
    loading = true;
    error = null;
    _notify();
    try {
      final List<GhRepo> list = await loader(_page);
      if (_disposed || generation != _generation) {
        return;
      }
      items.addAll(list);
      if (list.length < _kPageSize) {
        done = true;
      }
      _page++;
    } catch (e) {
      if (_disposed || generation != _generation) {
        return;
      }
      error = ogLUserError(e);
    } finally {
      loading = false;
      _notify();
      if (_refreshQueued && !_disposed) {
        _refreshQueued = false;
        unawaited(refresh());
      }
    }
  }

  Future<void> refresh() async {
    // 先作废在途请求：它的响应属于"上一代"数据（旧筛选 / 旧快照）。
    _generation++;
    if (loading) {
      // 在途请求还没回来：**排队重放**，而不是静默丢弃这次刷新
      // （否则快速操作会表现成"点了没反应 / 第一页缺失"）。
      _refreshQueued = true;
      return;
    }
    items.clear();
    _page = 1;
    done = false;
    error = null;
    await loadMore();
  }
}

// 消息面板：Phase 5 后半已收敛到 `surface/app/async.dart` —— 空态用
// [OgLAsyncEmptyPane]、失败用 [OgLAsyncErrorPane]（自带重试）；原私有
// `_RepoMessage` 与前者实现逐字相同，属重复代码，已删除。

/// 首页顶部的**搜索框样式入口按钮**。
///
/// ## 为什么长得像输入框却是个按钮
/// 用户对"搜索"的心理模型是一根输入条（搜索引擎 / 文件管理器都这样）；
/// 把入口做成同款外观，可发现性远高于一枚 IconButton。但**语义仍是导航**：
/// 点击跳转 `SearchResultsPage`，输入发生在那边（本页不持输入状态）。
///
/// ## 实现取舍
/// - 用 `InkWell` + 主题输入框同款底色（`surfaceContainerHighest`）+ 描边，
///   视觉与真输入框一致；圆角 / 间距 / 颜色全部走令牌；
/// - 文案用 `onSurfaceVariant`（占位符的"灰"），不抢真输入框的戏。
