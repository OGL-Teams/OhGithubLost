/// L3 展示级 · 首页（我的仓库 / 星标仓库，分页）。
///
/// - 分段切换：`SegmentedButton`（我的 / 星标）；
/// - 列表：MD3 `ListTile` + 下拉刷新 + 自动加载下一页；
/// - 四态（载 / 空 / 错 / 有数据）统一收敛；错误可见且可重试。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/feedback/notifier.dart';
import '../controller/guard/star_signal.dart';
import '../controller/notice_center.dart';
import '../controller/state/paged_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/actions/scroll_aware_action.dart';
import '../view/widgets/anim/anim_preload.dart';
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
/// 分隔线走 `OgLDivider(indent:)`，缩进到文字起点（HIG inset 分隔）。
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
    final int slash = title.indexOf('/');
    final String owner = slash > 0 ? title.substring(0, slash) : '';
    final String name = slash > 0 ? title.substring(slash + 1) : title;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
      minTileHeight: 76,
      // 普通仓库行用裸图标：音调方块在密集列表中过于抢眼（用户反馈）。
      // ★ 该图标与仓库页标题左侧图标**共享同一 tag**：跳转时图标从行内
      //   生长到应用栏（图形接力，无文字重排问题）。
      leading: OgLSharedElement(
        tag: ogLSharedTagRepoIcon(repo.fullName),
        material: false,
        child: Icon(
          repo.isPrivate ? OgLIcons.lockOutline : OgLIcons.folderOutlined,
          size: OgLIconSize.md,
          color: scheme.onSurfaceVariant,
        ),
      ),
      title: OgLSharedTitle(
        tag: ogLSharedTagRepoTitle(repo.fullName),
        child: Text.rich(
          TextSpan(
            children: <InlineSpan>[
              if (owner.isNotEmpty)
                TextSpan(
                  text: '$owner / ',
                  style:
                      text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
                ),
              TextSpan(
                text: name,
                style: text.bodyLarge?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Icon(
        OgLIcons.chevronRight,
        // v30 批6-B V-24：行尾 chevron 统一 lg(20)。
        size: OgLIconSize.lg,
        color: scheme.onSurfaceVariant,
      ),
      onTap: onTap,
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

  /// 星标页脏标记：在别处加/取消星后，下次进入星标页强制刷新一次。
  bool _starredDirty = false;

  /// 游客判定缓存（首帧后由 [_resolveGuest] 填）：true = 未登录。
  /// 只影响空态 CTA 文案与分流；建仓入口本身再做一次实时判定，不依赖它。
  bool _guestNoAccount = true;

  /// 列表滚动位置：交给 [ScrollAwareAction] 判定"下滑收边 / 上滑弹回 / 近底部收起"。
  final ScrollController _scroll = ScrollController();
  late final PagedController<GhRepo> _mine = PagedController<GhRepo>(
    pageSize: _kPageSize,
    // 按 fullName 去重：翻页期间有新提交会让游标位移、上一页末尾在下一页
    // 重复出现（重复行 + 同 tag Hero 冲突）。
    keyOf: (GhRepo r) => r.fullName,
    onManualRefresh: widget.surface.domain.api.invalidateReadCache,
    // 游客/未登录：不发注定 401 的 /user/repos，直接给空列表（空态引导登录）。
    loader: (int page) async {
      if (await _activeAccountOrNull() == null) {
        return const <GhRepo>[];
      }
      return widget.surface.domain.api.myRepos(
        perPage: _kPageSize,
        page: page,
        sort: 'pushed',
      );
    },
  );
  late final PagedController<GhRepo> _starred = PagedController<GhRepo>(
    pageSize: _kPageSize,
    keyOf: (GhRepo r) => r.fullName,
    onManualRefresh: widget.surface.domain.api.invalidateReadCache,
    loader: (int page) async {
      if (await _activeAccountOrNull() == null) {
        return const <GhRepo>[];
      }
      final List<GhRepo> rows = await widget.surface.domain.api
          .starredRepos(perPage: _kPageSize, page: page);
      // 星标接口不支持服务端 sort：按最后推送时间降序（越新越前），
      // 缺 pushedAt 时回落 updatedAt，稳定排序。
      rows.sort((GhRepo a, GhRepo b) {
        final DateTime ta = a.pushedAt ?? a.updatedAt ?? DateTime(1970);
        final DateTime tb = b.pushedAt ?? b.updatedAt ?? DateTime(1970);
        return tb.compareTo(ta);
      });
      return rows;
    },
  );

  PagedController<GhRepo> get _active => _segment == 0 ? _mine : _starred;

  @override
  void initState() {
    super.initState();
    // ★ 自动加载：滚动到距底部 300px 时触发当前分页控制器的 loadMore。
    _scroll.addListener(_onScroll);
    ogLStarRevision.addListener(_onStarChanged);
    // ★ 认证状态可观察：登录 / 登出 / 切号 / 游客态变化都会通知——
    //   此前只在 initState 读一次，别处登录后本页仍当自己是游客、列表不换。
    widget.surface.domain.auth.addListener(_onAuthChanged);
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

  /// 认证状态变化：重判游客态、重取当前列表、重登记头像。
  void _onAuthChanged() {
    if (!mounted) {
      return;
    }
    unawaited(_resolveGuest());
    unawaited(_preloadAccountAvatar());
    // 账号变化后旧列表属于旧账号（或游客的空列表），必须重取。
    //
    // ★ audit15 b1c #35：此前只在 `_segment == 1` 时刷新星标段 —— 停在「我的」
    //   段切号后，星标段里仍是**上一个账号**的星标列表（切过去也不会刷新：
    //   `_starredDirty` 只在加/取消星时置位）。这里两个列表都无条件重取。
    unawaited(_mine.refresh());
    unawaited(_starred.refresh());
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
    final PagedController<GhRepo> p = _segment == 0 ? _mine : _starred;
    if (p.loading || p.done) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 300) {
      unawaited(p.loadMore());
    }
  }

  @override
  void dispose() {
    widget.surface.domain.auth.removeListener(_onAuthChanged);
    _mine.dispose();
    ogLStarRevision.removeListener(_onStarChanged);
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
    // 切到星标页且期间发生过加/取消星：强制刷新一次（缓存随后回源，
    // 与 PagedController 的快照/过期逻辑不冲突）。
    if (value == 1 && _starredDirty && !_starred.loading) {
      _starredDirty = false;
      unawaited(_starred.refresh());
      return;
    }
    // 已有数据就不再重拉：每次切段都 refresh 会让列表先清空、再重新请求，
    // 用户看到的是"一切回就白一下"。空或出错时才自动去取。
    final PagedController<GhRepo> active = _active;
    if (active.items.isEmpty && !active.loading) {
      unawaited(_refreshActive());
    }
  }

  /// 其它页面加/取消星：正在星标页 → 立即刷新；否则记脏，下次进入刷新。
  void _onStarChanged() {
    if (!mounted) {
      return;
    }
    if (_segment == 1) {
      unawaited(_starred.refresh());
    } else {
      _starredDirty = true;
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
        builder: (BuildContext context) => OgLAnimPreloadBoundary(
          group: _kNotificationsRouteGroup,
          kinds: <OgLAnimPreloadKind>[OgLAnimPreloadKind.currentPage],
          // ★ F15：通知中心含「站内通知」一段 → 需要表面桥。
          child: NotificationsPage(surface: widget.surface),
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
      // 新建仓库常驻入口：不依赖 FAB 的滚动收边（用户反馈"入口消失"）。
      IconButton(
        icon: const Icon(OgLIcons.add),
        tooltip: _t('newRepo'),
        onPressed: _createRepoOrLogin,
      ),
      // ★ 搜索入口（全局可发现性）：顶栏图标一步直达仓库搜索结果页。
      IconButton(
        icon: const Icon(OgLIcons.search),
        tooltip: _t('searchTooltip'),
        onPressed: _openRepoSearch,
      ),
      ValueListenableBuilder<int>(
        valueListenable: OgLAppLog.instance.alertCount,
        builder: (BuildContext context, int alerts, Widget? _) => Badge(
          label: Text('$alerts'),
          isLabelVisible: alerts > 0,
          child: IconButton(
            icon: const Icon(OgLIcons.notificationsOutlined),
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
              icon: const Icon(OgLIcons.downloadOutlined),
              tooltip: _t('downloads'),
              onPressed: _openDownloads,
            ),
          );
        },
      ),
    ];

    // 顶栏：紧凑标题（大标题在滚动时只占空间）；信息顺序 = 搜索 → 筛选 → 列表。
    Widget content = CustomScrollView(
      controller: _scroll,
      slivers: <Widget>[
        OgLSliverAppBar(
          title: Text(_t('home')),
          actions: actions,
        ),
        SliverToBoxAdapter(
          child: OgLReveal(
            delay: Duration.zero,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg,
                OgLSpace.md,
                OgLSpace.lg,
                OgLSpace.sm,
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
                            OgLIcons.search,
                            size: OgLIconSize.lg,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: OgLSpace.md),
                          Expanded(
                            child: Text(
                              _t('searchHint'),
                              style: text.bodyMedium
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Icon(
                            OgLIcons.arrowForward,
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
        ),
        SliverToBoxAdapter(
          child: OgLReveal(
            delay: Duration.zero,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg,
                OgLSpace.sm,
                OgLSpace.lg,
                OgLSpace.md,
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
        ),
        // -- 四态列表 --
        ListenableBuilder(
          listenable: _active,
          builder: (BuildContext context, Widget? _) {
            final PagedController<GhRepo> p = _active;
            // ★ 批5-A（AA-01）：非数据三态（载 / 错 / 空）此前是裸 `return`，
            //   状态之间与「空 → 有数据」全是硬切。sliver 不能塞进
            //   `OgLSurfaceSwitch`（其内部是 `Stack`，sliver 无 box 约束 →
            //   直接报无界高度），因此用 `OgLReveal`（单子层，布局零改动）
            //   按状态键入场：状态一变就换 key → 新状态淡入一次；同一状态
            //   反复 rebuild（下拉刷新 / 分页）键不变 → 不重播。
            if (p.items.isEmpty && p.loading) {
              return SliverToBoxAdapter(
                // 真实行 = `_RepoRow`（ListTile 76、左侧裸图标、标题 + 副标题）。
                child: OgLReveal(
                  key: const ValueKey<String>('dash-state-loading'),
                  delay: Duration.zero,
                  child: const OgLAsyncTopSkeleton(
                    rows: 4,
                    rowHeight: 76,
                    showLeading: true,
                    leadingSize: OgLIconSize.xl,
                    leadingRadius: OgLRadius.cXs,
                  ),
                ),
              );
            }
            if (p.items.isEmpty && p.error != null) {
              return SliverFillRemaining(
                hasScrollBody: false,
                child: OgLReveal(
                  key: const ValueKey<String>('dash-state-error'),
                  delay: Duration.zero,
                  child: OgLAsyncErrorPane(
                    message: p.error!,
                    onRetry: p.refresh,
                  ),
                ),
              );
            }
            if (p.items.isEmpty) {
              return SliverFillRemaining(
                hasScrollBody: false,
                // 键含分段：切分段时空态文案换了一条，也要走同一段入场。
                child: OgLReveal(
                  key: ValueKey<String>('dash-state-empty-$_segment'),
                  delay: Duration.zero,
                  child: OgLAsyncEmptyPane(
                    topAligned: true,
                    icon: OgLIcons.folderOutlined,
                    text: _segment == 0 ? _t('emptyMine') : _t('emptyStarred'),
                    action: _segment == 0
                        ? FilledButton.icon(
                            onPressed: _createRepoOrLogin,
                            icon: const Icon(OgLIcons.add),
                            label: Text(_guestNoAccount
                                ? OgLI18n.instance.t('login', 'signIn')
                                : _t('newRepo')),
                          )
                        : FilledButton.tonalIcon(
                            onPressed: _goDiscover,
                            icon: const Icon(OgLIcons.search),
                            label:
                                Text(OgLI18n.instance.t('shell', 'goSearch')),
                          ),
                  ),
                ),
              );
            }
            return SliverList.separated(
              itemCount: p.items.length + (p.done ? 0 : 1),
              separatorBuilder: (BuildContext context, int index) => OgLDivider(
                indent: OgLSpace.lg + 40 + OgLSpace.md,
                endIndent: OgLSpace.lg,
                // 分隔线被回收：必须 animate: false（v30 批6-B V-57）。
                animate: false,
              ),
              itemBuilder: (BuildContext context, int index) {
                if (index == p.items.length) {
                  return const Padding(
                    padding: EdgeInsets.all(OgLSpace.md),
                    // 翻页尾骨：嵌在 ListView 行里，不自包滚动容器。
                    child: Center(
                      child: OgLAsyncSkeleton(
                        rows: 2,
                        showLeading: true,
                        leadingSize: OgLIconSize.xl,
                        leadingRadius: OgLRadius.cXs,
                        padding: EdgeInsets.zero,
                        scrollable: false,
                      ),
                    ),
                  );
                }
                final GhRepo repo = p.items[index];
                return OgLReveal(
                  // ★ 批5-A（AA-02）：稳定 Key —— 行身份 = 分段 + 仓库全名。
                  //   没有 Key 时切分段 / 刷新换了仓库，按位置复用的 Element 会
                  //   让上一段的 `_shown` 落到新行上 → 列表整块硬换字。
                  //   同一分段内刷新（仓库集合不变）键不变 → 不重播入场。
                  key: ValueKey<String>(
                    'dash-row-${_segment == 0 ? 'mine' : 'star'}-${repo.fullName}',
                  ),
                  delay: OgLAnim.staggerOf(context, index),
                  // 模糊只给前几项：每层 ImageFiltered 都是一次 saveLayer。
                  allowBlur: index < 6,
                  horizontal: true,
                  slideDirection: index.isEven ? 1 : -1,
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
      floatingActionButton: ScrollAwareAction(
        controller: _scroll,
        child: FloatingActionButton.extended(
          onPressed: _createRepoOrLogin,
          icon: const Icon(OgLIcons.add),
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
