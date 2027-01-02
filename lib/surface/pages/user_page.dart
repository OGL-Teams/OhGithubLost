/// L3 展示级 · 用户主页（抖音 / 快手式沉浸封面 + 数据看板 + 仓库流）。
///
/// 入口：
/// - 搜索结果「用户」分类（[SearchResultsPage]）；
/// - 仓库页所有者头像 / 议题与 PR 作者头像 / 提交作者头像（[RepoPage]）；
/// - 仓库洞察页贡献者行与所有者头像（[RepoInsightsPage]）。
///
/// ## 数据来源（全部走已打桩的 GhApi 端点）
/// - `userProfile(username)` → `GET /users/{u}`（类型化 DTO：头像/简介/公司/统计）
/// - `isFollowingUser` / `setFollowingUser` → `GET/PUT/DELETE /user/following/{u}`
/// - `userContribution(username)` → `/search/issues?q=author:{u}` 的近似计数
/// - `userRepos(username)` → `GET /users/{u}/repos`
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../kernel/contract/event_bus.dart';
import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/link_opener.dart';
import '../controller/feedback/notifier.dart';
import '../controller/state/async_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/async/skeleton.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/rows/flat_list.dart';
import './repo_page.dart';

/// 取 `user_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'user_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 封面高度（不含状态栏；滚动时与顶部齐平）。
const double _kCoverHeight = 176;

/// 头像直径。
const double _kAvatarSize = 96;

/// 头像描边宽度（压住封面与正文交界）。
const double _kAvatarBorder = 3;

/// 封面装饰字形尺寸（巨大淡色图标）。
const double _kCoverGlyph = 144;

/// 行入场错峰只给首屏前几行：其后（含懒加载滚动进视口）静态上屏。
const int _kStaggerRows = 8;

/// 紧凑数字：星标 / 粉丝数在窄屏大字下不撑破统计格。
String _compactCount(int n) {
  if (n < 0) {
    return '0';
  }
  if (n < 1000) {
    return '$n';
  }
  if (n < 1000000) {
    return '${(n / 1000).toStringAsFixed(n < 10000 ? 1 : 0)}k';
  }
  return '${(n / 1000000).toStringAsFixed(1)}M';
}

/// `YYYY-MM-DD`（★ UP-6：转本地时区 —— `created_at` 是 UTC，此前东八区会差一天）。
String _dateOf(DateTime? value) {
  if (value == null) {
    return '—';
  }
  final DateTime local = value.toLocal();
  return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';
}

/// 用户主页（别人的主页）。
class UserPage extends StatefulWidget {
  /// 创建页面。
  const UserPage({
    required this.surface,
    required this.username,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 目标用户登录名（不带 `@`）。
  final String username;

  @override
  State<UserPage> createState() => _UserPageState();
}

class _UserPageState extends State<UserPage> {
  AsyncController<GhUserProfile?>? _profile;
  AsyncController<List<GhRepo>>? _repos;
  AsyncController<({int issues, int prs})>? _contribution;

  /// 当前登录用户是否关注了目标用户（访客态保持 false，不请求）。
  bool _following = false;
  bool _followKnown = false;

  /// 关注态的请求代次：读 / 写任一发起即自增；旧代次的读取结果一律丢弃
  /// （否则在途的「读关注态」晚到，会把用户刚切换好的按钮覆盖回去）。
  int _followRev = 0;

  /// 关注 / 取关请求在途（闸门 + 按钮禁用并转圈，防连点发两次请求）。
  bool _followBusy = false;

  /// 关注切换结束信号：`_loadFollowState` 撞上在途切换时据此等它落定再读
  /// （而不是直接跳过 —— 见 audit15 b1c #6）。
  Completer<void>? _followSettled;

  /// 读取关注态失败：按钮不会出现 —— 资料区给可重试入口，不永久沉默。
  bool _followError = false;

  /// ★ v30 批8-C（FL-1 / UP-1）：本页是**未登录（游客）**态。
  ///
  /// 此前「未登录」与「首次加载中」渲染成同一件事（什么都没有）→ 游客不知道
  /// 这页可以关注人，登录用户则看到按钮凭空冒出把下面内容推下去。现在三态分开：
  /// 游客 → 同高的「登录」占位按钮；加载中 → 同高的 spinner 占位；已知 → 真按钮。
  bool _followGuest = false;

  /// ★ FL-2 / UP-2：关注成功后本页「关注者」计数的本地增量（±1）。
  ///
  /// `profile` 来自 `AsyncController`（`/users/{u}` 还有 60s 读缓存），关注成功
  /// 不会让它变 → 此前按钮变「已关注」而上面的「关注者 N」纹丝不动，用户以为
  /// 没生效又反复点（每次一个 PUT/DELETE）。下拉刷新重新拉到资料时清零。
  int _followersDelta = 0;

  /// ★ FL-4：账号切换订阅句柄（切号后重读关注态，避免用 B 的令牌操作 A 的状态）。
  OgLEventSubscription? _accountSub;

  /// 「仓库」段标题的锚点：点统计格的「仓库」直接滚到这里（页内跳转，
  /// 不新开页面 —— 仓库表就在本页下面）。
  final GlobalKey _reposHeaderKey = GlobalKey();

  /// 页面滚动控制器（v29：统计格「仓库」页内跳转需要它做兜底滚动）。
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _profileC().loadIfNeeded();
    _reposC().loadIfNeeded();
    _contributionC().loadIfNeeded();
    unawaited(_loadFollowState());
    // ★ FL-4：本页是 push 出来的路由（在根 Navigator 之上，不随 `_accountId`
    //   重建）→ 切号 / 令牌过期重登后页面仍显示上一账号的关注态。订阅切号事件，
    //   重置并重读（订阅只在 initState 一次、dispose 取消）。
    _accountSub = OgLDomainBus.instance.on(
      OgLDomainEvents.accountSwitched,
      (DomainEvent _) => _onAccountSwitched(),
    );
  }

  /// 切号（含进出游客态）：关注态整体作废并重读（FL-4）。
  void _onAccountSwitched() {
    if (!mounted) {
      return;
    }
    setState(() {
      _followKnown = false;
      _followError = false;
      _following = false;
      // 回到「加载中」态（由 _loadFollowState 决定是游客还是新账号的结果）。
      _followGuest = false;
      _followersDelta = 0;
    });
    unawaited(_loadFollowState());
  }

  @override
  void dispose() {
    _accountSub?.cancel();
    _accountSub = null;
    _scroll.dispose();
    _profile?.dispose();
    _repos?.dispose();
    _contribution?.dispose();
    super.dispose();
  }

  AsyncController<GhUserProfile?> _profileC() {
    final AsyncController<GhUserProfile?>? existing = _profile;
    if (existing != null) {
      return existing;
    }
    final AsyncController<GhUserProfile?> controller =
        AsyncController<GhUserProfile?>(
      label: _t('title'),
      isEmpty: (GhUserProfile? value) => value == null,
      loader: () => widget.surface.domain.api.userProfile(widget.username),
    );
    _profile = controller;
    return controller;
  }

  AsyncController<List<GhRepo>> _reposC() {
    final AsyncController<List<GhRepo>>? existing = _repos;
    if (existing != null) {
      return existing;
    }
    final AsyncController<List<GhRepo>> controller =
        AsyncController<List<GhRepo>>(
      label: _t('repos'),
      isEmpty: (List<GhRepo> value) => value.isEmpty,
      loader: () => widget.surface.domain.api.userRepos(widget.username),
    );
    _repos = controller;
    return controller;
  }

  AsyncController<({int issues, int prs})> _contributionC() {
    final AsyncController<({int issues, int prs})>? existing = _contribution;
    if (existing != null) {
      return existing;
    }
    final AsyncController<({int issues, int prs})> controller =
        AsyncController<({int issues, int prs})>(
      label: _t('contribution'),
      isEmpty: (({int issues, int prs}) value) =>
          value.issues == 0 && value.prs == 0,
      loader: () => widget.surface.domain.api.userContribution(widget.username),
    );
    _contribution = controller;
    return controller;
  }

  /// 读关注状态：游客（未登录）不发请求——`GET /user/following/...` 会 401。
  ///
  /// 代次 [_followRev]：若期间用户点了关注 / 取关或又发起了一次读取，
  /// 这次的结果直接丢弃（旧值不能覆盖新状态）。
  Future<void> _loadFollowState() async {
    if (_followBusy) {
      // ★ audit15 b1c #6：正在切换关注态。此前直接 return（刷新被静默跳过 →
      //   关注态可能是旧值）。现在等这次切换落定后再读一次，除非期间又有人
      //   发起读取 / 切换（代次已变）。
      final int revBefore = _followRev;
      final Completer<void>? settled = _followSettled;
      if (settled != null) {
        await settled.future;
      }
      if (!mounted || revBefore != _followRev) {
        return;
      }
    }
    final int rev = ++_followRev;
    try {
      final GhAccount? account =
          await widget.surface.domain.auth.activeAccount();
      if (account == null) {
        // ★ FL-1：游客态**显式落一个标志**（此前静默 return → 与「加载中」
        //   完全同视觉：整块空白）。
        if (!mounted || rev != _followRev) {
          return;
        }
        setState(() {
          _followGuest = true;
          _followKnown = false;
          _followError = false;
          _following = false;
        });
        return;
      }
      final bool following =
          await widget.surface.domain.api.isFollowingUser(widget.username);
      if (!mounted || rev != _followRev) {
        return;
      }
      // ★ FL-4：结果回来后再校验「还是不是同一个账号」——期间切了号就丢弃
      //   （与 `gh_client` 的读缓存同口径；新账号由 accountSwitched 触发重读）。
      bool sameAccount = true;
      try {
        final GhAccount? now = await widget.surface.domain.auth.activeAccount();
        sameAccount = now != null && now.id == account.id;
      } on Object {
        sameAccount = false;
      }
      if (!mounted || rev != _followRev) {
        return;
      }
      if (!sameAccount) {
        return;
      }
      setState(() {
        _following = following;
        _followKnown = true;
        _followError = false;
        _followGuest = false;
      });
    } on Object {
      // 失败不能全吞：否则按钮永远不出现，用户不知道为什么。
      if (!mounted || rev != _followRev) {
        return;
      }
      setState(() {
        _followError = true;
        // 读失败（含读盘异常）不再算「未登录」：错误行 + 重试优先。
        _followGuest = false;
      });
    }
  }

  Future<void> _toggleFollow() async {
    if (!_followKnown || _followBusy) {
      return;
    }
    final bool target = !_following;
    // 用户操作：作废在途的读取（它的结果属于切换前）。
    final int rev = ++_followRev;
    setState(() => _followBusy = true);
    final Completer<void> settled = Completer<void>();
    _followSettled = settled;
    try {
      await widget.surface.domain.api.setFollowingUser(widget.username, target);
      if (mounted && rev == _followRev) {
        setState(() {
          _following = target;
          // ★ FL-2 / UP-2：本页「关注者」计数同步 ±1（失败不动 → 无需回滚）。
          _followersDelta += target ? 1 : -1;
        });
        // ★ FL-3：成功也给反馈（此前只有失败有 toast，与仓库页 star 不一致）。
        //   文案复用既有键：关注 → `following`；取关 → `common.changeRemoved`
        //   （本次不新增 i18n 键）。
        OgLNotifier.of(context).success(
          target
              ? _t('following')
              : OgLI18n.instance.t('common', 'changeRemoved'),
        );
      }
    } on Object catch (error) {
      if (mounted) {
        OgLNotifier.of(context).warning(
          _t('followFailed', <String, Object?>{'error': ogLUserError(error)}),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _followBusy = false);
      }
      if (_followSettled == settled) {
        _followSettled = null;
      }
      if (!settled.isCompleted) {
        settled.complete();
      }
    }
  }

  /// 统一外链入口（复用仓库页同一套 [openLinkOrCopy]：协议白名单 +
  /// 打不开就复制链接并可见提示）。
  ///
  /// ★ v29：资料条目（公司 / 位置 / 关注者 / 关注 / 贡献）都走这里，
  ///   不新开第二套「打开外链」实现。
  Future<void> _openExternal(String url) =>
      openLinkOrCopy(context, url, tag: 'User');

  /// 页面内跳到「仓库」段（点统计格的「仓库」时用；不新开页面）。
  void _scrollToRepos() {
    final BuildContext? target = _reposHeaderKey.currentContext;
    if (target != null) {
      unawaited(
        Scrollable.ensureVisible(
          target,
          duration: OgLAnim.medium(context),
          curve: OgLAnim.curve(context),
          alignment: 0.05,
        ),
      );
      return;
    }
    // 仓库段标题被懒加载回收（滚得很远时才会发生）：退到列表底部 ——
    // 仓库流是本页最后一个区块，底部即仓库段。
    if (_scroll.hasClients) {
      unawaited(
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: OgLAnim.medium(context),
          curve: OgLAnim.curve(context),
        ),
      );
    }
  }

  /// 应用内打开某个用户主页（`user_page` 自身，递归使用同一页面组件）。
  Future<void> _openUser(String login) async {
    final String name = login.trim();
    if (name.isEmpty) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            UserPage(surface: widget.surface, username: name),
      ),
    );
  }

  /// 打开用户主页填写的博客 / 外链（只放行 http/https）。
  Future<void> _openBlog(String raw) async {
    final String href = _blogHref(raw);
    if (href.isEmpty) {
      if (mounted) {
        OgLNotifier.of(context)
            .warning(OgLI18n.instance.t('common', 'linkInvalid'));
      }
      return;
    }
    await openLinkOrCopy(context, href, tag: 'User');
  }

  /// 把 `blog` 字段归一成 http/https 链接；返回空串 = 拒绝（不安全的 scheme）。
  String _blogHref(String raw) {
    final String s = raw.trim();
    if (s.isEmpty) {
      return '';
    }
    final Uri? parsed = Uri.tryParse(s);
    if (parsed == null) {
      return '';
    }
    if (parsed.scheme == 'http' || parsed.scheme == 'https') {
      return s;
    }
    if (parsed.scheme.isEmpty) {
      // GitHub 的 blog 字段允许省略协议（如 example.com），补成 https://。
      return 'https://$s';
    }
    return '';
  }

  Future<void> _refresh() async {
    // /users/{u} 有 60s 只读缓存，下拉刷新必须先失效。
    await widget.surface.domain.api.invalidateReadCache();
    // 重新拉到的资料已包含本次关注变更 → 本地增量清零。
    _followersDelta = 0;
    await Future.wait<void>(<Future<void>>[
      _profileC().load(),
      _reposC().load(),
      _contributionC().load(),
      _loadFollowState(),
    ]);
  }

  Future<void> _openRepo(GhRepo repo) async {
    // ★ v30 批8-C（UP-12）：`RepoPage` 全文**没有** `pop(true)`（只有删仓库
    //   那条路径经由设置页 pop）→ 此前 `push<bool>` 的返回值几乎恒为 null，
    //   「在仓库里 star/fork 后回来自动刷新」是死代码。改为走完即轻量刷新：
    //   命中 60s 只读缓存时零成本，未命中才回源。
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => RepoPage(
          surface: widget.surface,
          repo: repo,
          // ★ v30 3批A（P0-1c）：与 `_repoCard` 的共享元素成对（scope: 'user'）。
          //   此前不传 → 落默认 `home`，与本页卡片（无 Hero）单向错配，还会误接
          //   首页的仓库卡。
          sharedScope: 'user',
        ),
      ),
    );
    if (!mounted) {
      return;
    }
    await Future.wait<void>(<Future<void>>[
      _reposC().load(),
      _profileC().load(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: OgLAppBar(
        title: Text(widget.username),
        actions: <Widget>[
          // ★ UP-16：`htmlUrl` 此前解析了但没用 → 没有「打开 GitHub 主页」入口。
          IconButton(
            icon: const Icon(OgLIcons.openExternal),
            tooltip: OgLI18n.instance.t('common', 'openInBrowser'),
            onPressed: () => unawaited(
              _openExternal(
                'https://github.com/${Uri.encodeComponent(widget.username)}',
              ),
            ),
          ),
        ],
      ),
      body: AsyncView<GhUserProfile?>(
        controller: _profileC(),
        emptyIcon: OgLIcons.personOffOutlined,
        emptyText: _t('notFound'),
        builder: (BuildContext context, GhUserProfile? profile) {
          if (profile == null) {
            return const SizedBox.shrink();
          }
          return OgLRefreshIndicator(
            onRefresh: _refresh,
            child: CustomScrollView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: <Widget>[
                SliverToBoxAdapter(child: _hero(context, profile)),
                SliverToBoxAdapter(child: _statsPanel(context, profile)),
                SliverToBoxAdapter(child: _followArea(context)),
                SliverToBoxAdapter(child: _metaChips(context, profile)),
                SliverToBoxAdapter(child: _contributionCard(context)),
                SliverToBoxAdapter(child: _reposHeader(context)),
                _reposSliver(context),
                const SliverToBoxAdapter(
                  child: SizedBox(height: OgLSpace.xxl),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// 沉浸封面 + 半压边头像 + 昵称 / 账号 / 加入时间 / 简介。
  Widget _hero(BuildContext context, GhUserProfile profile) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String? avatar = profile.avatarUrl;
    final String? rawName = profile.name?.trim();
    final String displayName =
        (rawName != null && rawName.isNotEmpty) ? rawName : profile.login;
    final String? bio = profile.bio?.trim();
    final DateTime? joined = profile.createdAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Container(
              height: _kCoverHeight,
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    scheme.primaryContainer,
                    scheme.secondaryContainer,
                  ],
                ),
              ),
              child: ExcludeSemantics(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: OgLSpace.lg),
                    child: Icon(
                      OgLIcons.person,
                      size: _kCoverGlyph,
                      color: scheme.onPrimaryContainer.withAlpha(18),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: OgLSpace.lg,
              bottom: -_kAvatarSize / 2,
              child: Container(
                width: _kAvatarSize,
                height: _kAvatarSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.surfaceContainerHighest,
                  border: Border.all(
                    color: scheme.surface,
                    width: _kAvatarBorder,
                  ),
                ),
                child: ClipOval(
                  child: avatar != null && avatar.isNotEmpty
                      ? Image.network(
                          avatar,
                          fit: BoxFit.cover,
                          // 96dp 头像按 3 倍屏解码（288px），别整张原图解码。
                          cacheWidth: OgLAvatarDecode.of(_kAvatarSize),
                          semanticLabel: profile.login,
                          errorBuilder:
                              (BuildContext _, Object __, StackTrace? ___) =>
                                  Icon(
                            OgLIcons.personOutline,
                            size: OgLIconSize.empty,
                            color: scheme.onSurfaceVariant,
                          ),
                        )
                      : Icon(
                          OgLIcons.personOutline,
                          size: OgLIconSize.empty,
                          color: scheme.onSurfaceVariant,
                        ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: _kAvatarSize / 2 + OgLSpace.md),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                displayName,
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: OgLSpace.xxs),
              Text(
                '@${profile.login}',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (joined != null) ...<Widget>[
                const SizedBox(height: OgLSpace.sm),
                Row(
                  children: <Widget>[
                    Icon(
                      OgLIcons.eventOutlined,
                      size: OgLIconSize.sm,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: OgLSpace.xxs),
                    Flexible(
                      child: Text(
                        _t('joined',
                            <String, Object?>{'date': _dateOf(joined)}),
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
              if (bio != null && bio.isNotEmpty) ...<Widget>[
                const SizedBox(height: OgLSpace.sm),
                Text(
                  bio,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// 数据看板：三格大数字（仓库 / 关注者 / 关注）。
  Widget _statsPanel(BuildContext context, GhUserProfile profile) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OgLSpace.lg,
        OgLSpace.lg,
        OgLSpace.lg,
        0,
      ),
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: OgLRadius.cMd,
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: OgLSpace.md),
          child: Row(
            children: <Widget>[
              _statCell(
                context,
                _t('repos'),
                profile.publicRepos,
                onTap: _scrollToRepos,
              ),
              _statCell(
                context,
                _t('followers'),
                // ★ FL-2 / UP-2：关注成功 +1 / 取关 -1（本地增量，不为负）。
                (profile.followers + _followersDelta) < 0
                    ? 0
                    : profile.followers + _followersDelta,
                onTap: () => unawaited(
                  _openExternal(
                    'https://github.com/${profile.login}?tab=followers',
                  ),
                ),
              ),
              _statCell(
                context,
                _t('followingLabel'),
                profile.following,
                onTap: () => unawaited(
                  _openExternal(
                    'https://github.com/${profile.login}?tab=following',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statCell(
    BuildContext context,
    String label,
    int value, {
    VoidCallback? onTap,
  }) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Widget body = Padding(
      padding: const EdgeInsets.symmetric(vertical: OgLSpace.xxs),
      child: Column(
        children: <Widget>[
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _compactCount(value),
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
              maxLines: 1,
            ),
          ),
          const SizedBox(height: OgLSpace.xxs),
          Text(
            label,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
    return Expanded(
      child: onTap == null
          ? body
          : Semantics(
              button: true,
              label: label,
              child: InkWell(
                // ★ UP-14：容器是 `cMd` → 水波纹圆角必须同档（此前 `cLg` 会
                //   溢出卡片圆角被裁）。
                borderRadius: OgLRadius.cMd,
                onTap: onTap,
                child: body,
              ),
            ),
    );
  }

  /// 关注按钮区：主操作通栏胶囊；加载中禁用并转圈；失败给重试入口。
  ///
  /// ★ v30 批5-C（AC-06 / AC-07）：「未关注 / 已关注 / 进行中 / 失败 / 未知」
  ///   五态此前是整颗 `FilledButton ↔ OutlinedButton` 互换 + 错误行硬插
  ///   （按钮高度与整块高度都硬跳）。现在外层**常驻** `AnimatedSize` 负责
  ///   高度收拢、内层 `OgLSurfaceSwitch` 按状态 key 淡入切换；M0 档两侧
  ///   时长均为 0 → 瞬时静默换态（功能不变）。
  Widget _followArea(BuildContext context) {
    // ★ FL-1 / UP-1：三态各自一个 key（此前「未登录」与「加载中」同 key
    //   'unknown'、同视觉 —— 整块空白）。
    final String key = !_followKnown
        ? (_followError
            ? 'error'
            : _followGuest
                ? 'guest'
                : 'loading')
        : 'known-${_following ? 'on' : 'off'}-${_followBusy ? 'busy' : 'idle'}';
    return AnimatedSize(
      duration: OgLAnim.medium(context),
      curve: OgLAnim.curve(context),
      alignment: Alignment.topCenter,
      child: OgLSurfaceSwitch(
        child: KeyedSubtree(
          key: ValueKey<String>(key),
          child: _followAreaBody(context),
        ),
      ),
    );
  }

  /// [_followArea] 的状态体（按当前状态渲染按钮 / 错误行 / 空）。
  Widget _followAreaBody(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    if (_followKnown) {
      final Widget content = _followBusy
          ? OgLInlineSpinner(
              size: OgLSpace.xl,
              strokeWidth: 2,
              // ★ FL-8：在途语义随当前方向（此前恒为「Follow」，读屏听不出
              //   是在关注还是取关）。
              semanticLabel: _following ? _t('following') : _t('follow'),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  _following ? OgLIcons.check : OgLIcons.personAddAlt,
                  size: OgLIconSize.md,
                ),
                const SizedBox(width: OgLSpace.sm),
                Flexible(
                  child: Text(
                    _following ? _t('following') : _t('follow'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            );
      // ★ v30 批6-A（V-05）：删掉手写 `styleFrom(minimumSize: Size(0,48),
      //   shape: StadiumBorder())` —— 尺寸/胶囊形状主题已给（`minButton`
      //   64×48 + `shapePill`）；`Size(0, …)` 还会抹掉最小宽度下限。
      final Widget button = _following
          ? OutlinedButton(
              onPressed: _followBusy ? null : () => unawaited(_toggleFollow()),
              child: content,
            )
          : FilledButton(
              onPressed: _followBusy ? null : () => unawaited(_toggleFollow()),
              child: content,
            );
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          OgLSpace.lg,
          OgLSpace.md,
          OgLSpace.lg,
          0,
        ),
        child: SizedBox(width: double.infinity, child: button),
      );
    }
    // ★ FL-1：未登录 → 同高的「登录」占位（点不了，但明确告诉游客这里可以
    //   关注人），不再整块空白；同时保持与按钮同高 → 登录后不会跳动。
    if (_followGuest) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          OgLSpace.lg,
          OgLSpace.md,
          OgLSpace.lg,
          0,
        ),
        child: SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: null,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(OgLIcons.accountCircleOutlined,
                    size: OgLIconSize.md),
                const SizedBox(width: OgLSpace.sm),
                Flexible(
                  child: Text(
                    OgLI18n.instance.t('shell', 'login'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (_followError) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          OgLSpace.lg,
          OgLSpace.md,
          OgLSpace.lg,
          0,
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                _t('followStateFailed'),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.error),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: OgLSpace.sm),
            TextButton(
              onPressed: () {
                setState(() => _followError = false);
                unawaited(_loadFollowState());
              },
              child: Text(OgLI18n.instance.t('common', 'retry')),
            ),
          ],
        ),
      );
    }
    // ★ UP-1：首次加载中 → 与按钮**同高**的占位（此前是 SizedBox.shrink()，
    //   按钮到达时下方整块内容被推下去）。禁用态 OutlinedButton 复用主题的
    //   `minButton` 高度，视觉上是"正在读关注态"。
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OgLSpace.lg,
        OgLSpace.md,
        OgLSpace.lg,
        0,
      ),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: null,
          child: OgLInlineSpinner(
            size: OgLSpace.lg,
            strokeWidth: 2,
            semanticLabel: OgLI18n.instance.t('common', 'loading'),
          ),
        ),
      ),
    );
  }

  /// 资料胶囊：公司 / 位置 / 博客（可点）/ 无内容整段不占位。
  Widget _metaChips(BuildContext context, GhUserProfile profile) {
    final List<Widget> chips = <Widget>[];
    final String? company = profile.company?.trim();
    if (company != null && company.isNotEmpty) {
      chips.add(
        _metaPill(
          context,
          OgLIcons.businessOutlined,
          company,
          onTap: () => unawaited(_openCompany(company)),
        ),
      );
    }
    final String? location = profile.location?.trim();
    if (location != null && location.isNotEmpty) {
      chips.add(
        _metaPill(
          context,
          OgLIcons.locationOnOutlined,
          location,
          onTap: () => unawaited(
            _openExternal(
              'https://github.com/search?q=location%3A%22'
              '${Uri.encodeQueryComponent(location)}%22&type=users',
            ),
          ),
        ),
      );
    }
    final String? blog = profile.blog?.trim();
    if (blog != null && blog.isNotEmpty) {
      chips.add(
        _metaPill(
          context,
          OgLIcons.linkOutlined,
          blog,
          onTap: () => unawaited(_openBlog(blog)),
        ),
      );
    }
    if (chips.isEmpty) {
      return const SizedBox.shrink();
    }
    final double maxWidth = MediaQuery.sizeOf(context).width - OgLSpace.lg * 2;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OgLSpace.lg,
        OgLSpace.md,
        OgLSpace.lg,
        0,
      ),
      child: Wrap(
        spacing: OgLSpace.sm,
        runSpacing: OgLSpace.sm,
        children: <Widget>[
          for (final Widget chip in chips)
            ConstrainedBox(
              constraints:
                  BoxConstraints(maxWidth: maxWidth < 0 ? 0 : maxWidth),
              child: chip,
            ),
        ],
      ),
    );
  }

  Widget _metaPill(
    BuildContext context,
    IconData icon,
    String text, {
    VoidCallback? onTap,
  }) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Widget content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: OgLSpace.md,
        vertical: OgLSpace.sm,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            icon,
            size: OgLIconSize.sm,
            color: onTap == null ? scheme.onSurfaceVariant : scheme.primary,
          ),
          const SizedBox(width: OgLSpace.sm),
          Flexible(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: onTap == null ? scheme.onSurface : scheme.primary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (onTap != null) ...<Widget>[
            const SizedBox(width: OgLSpace.xxs),
            Icon(
              OgLIcons.openExternal,
              size: OgLIconSize.xs,
              color: scheme.primary,
            ),
          ],
        ],
      ),
    );
    return Material(
      color: scheme.surfaceContainerLow,
      shape: StadiumBorder(
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: onTap == null
          ? content
          : Semantics(
              button: true,
              label: text,
              child: InkWell(
                onTap: onTap,
                customBorder: const StadiumBorder(),
                child: content,
              ),
            ),
    );
  }

  /// 公司字段：`@handle` 形式且是合法 GitHub login → 页内打开该用户主页；
  /// 否则退化为 GitHub 用户搜索（v29：所有资料条目可点，语言条目例外）。
  Future<void> _openCompany(String company) async {
    final String handle =
        company.startsWith('@') ? company.substring(1).trim() : company;
    final bool isLogin =
        RegExp(r'^[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})$').hasMatch(handle);
    if (isLogin) {
      await _openUser(handle);
    } else {
      await _openExternal(
        'https://github.com/search?q=${Uri.encodeQueryComponent(company)}'
        '&type=users',
      );
    }
  }

  /// 贡献看板：Issue / PR 两个大数字并排。
  Widget _contributionCard(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OgLSpace.lg,
        OgLSpace.lg,
        OgLSpace.lg,
        0,
      ),
      child: AsyncView<({int issues, int prs})>(
        controller: _contributionC(),
        fill: false,
        emptyIcon: OgLIcons.insights,
        emptyText: _t('noContribution'),
        builder: (BuildContext context, ({int issues, int prs}) value) {
          final ThemeData theme = Theme.of(context);
          final ColorScheme scheme = theme.colorScheme;
          final String login = widget.username;
          return Material(
            color: scheme.surfaceContainerLow,
            borderRadius: OgLRadius.cMd,
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: OgLSpace.lg),
              child: Row(
                children: <Widget>[
                  _contributionCell(
                    context,
                    _compactCount(value.issues),
                    _t('issuesLabel'),
                    onTap: () => unawaited(
                      _openExternal(
                        // ★ UP-10：路由参数可能含 `&` / `+` / 空格 → 必须编码
                        //   （否则搜索条件会被拆成两个限定词）。
                        'https://github.com/search?q=author%3A'
                        '${Uri.encodeQueryComponent(login)}+type%3Aissue',
                      ),
                    ),
                  ),
                  _contributionCell(
                    context,
                    _compactCount(value.prs),
                    _t('prsLabel'),
                    onTap: () => unawaited(
                      _openExternal(
                        'https://github.com/search?q=author%3A'
                        '${Uri.encodeQueryComponent(login)}+type%3Apr',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _contributionCell(
    BuildContext context,
    String value,
    String label, {
    VoidCallback? onTap,
  }) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Widget body = Padding(
      padding: const EdgeInsets.symmetric(vertical: OgLSpace.xxs),
      child: Column(
        children: <Widget>[
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: scheme.primary,
              ),
              maxLines: 1,
            ),
          ),
          const SizedBox(height: OgLSpace.xxs),
          Text(
            label,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
    return Expanded(
      child: onTap == null
          ? body
          : Semantics(
              button: true,
              label: label,
              child: InkWell(
                // ★ UP-14：容器是 `cMd` → 水波纹圆角必须同档（此前 `cLg` 会
                //   溢出卡片圆角被裁）。
                borderRadius: OgLRadius.cMd,
                onTap: onTap,
                child: body,
              ),
            ),
    );
  }

  Widget _reposHeader(BuildContext context) {
    // ★ v30 批6-A（V-29）：区块标题走唯一实现 [OgLSectionHeader]（T2
    //   `titleMedium` + 上 xl / 下 sm 节奏）；此前手写 `titleMedium?.copyWith`
    //   + 装饰圆点，是与组件并存的第二套实现（样式改不动）。
    return KeyedSubtree(
      key: _reposHeaderKey,
      child: OgLSectionHeader(_t('repos')),
    );
  }

  /// 仓库流（懒加载 SliverList）：每项一张冷暖对比的大卡，点击进入仓库页。
  Widget _reposSliver(BuildContext context) {
    return ListenableBuilder(
      listenable: _reposC(),
      builder: (BuildContext context, Widget? _) {
        final AsyncController<List<GhRepo>> controller = _reposC();
        if (!controller.hasLoaded) {
          if (controller.error != null && !controller.isLoading) {
            return SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
                child: OgLAsyncErrorPane(
                  message: controller.error ?? '',
                  onRetry: controller.load,
                ),
              ),
            );
          }
          return const SliverToBoxAdapter(
            child: OgLSkeletonCards(
              cards: 3,
              lines: 2,
              cardPadding: EdgeInsets.all(OgLSpace.lg),
            ),
          );
        }
        if (controller.isEmptyResult) {
          return SliverToBoxAdapter(
            child: OgLAsyncEmptyPane(
              icon: OgLIcons.folderOpenOutlined,
              text: _t('noRepos'),
            ),
          );
        }
        final List<GhRepo> list = controller.data ?? const <GhRepo>[];
        if (list.isEmpty) {
          return SliverToBoxAdapter(
            child: OgLAsyncEmptyPane(
              icon: OgLIcons.folderOpenOutlined,
              text: _t('noRepos'),
            ),
          );
        }
        final String? soft = controller.softError;
        return SliverMainAxisGroup(
          slivers: <Widget>[
            if (soft != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
                  child: OgLAsyncSoftErrorBar(
                    message: soft,
                    onDismiss: controller.dismissError,
                  ),
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
              sliver: SliverList.builder(
                itemCount: list.length,
                // ★ 批2-B P1-7：仓库卡错峰入场（`staggerOf` 自带档位限项；模糊限前 6 张）。
                // ★ v30 批5-C（AC-19）：只有首屏前几行错峰；滚动懒建的后继行
                //   `delay: null` = 静态上屏（不再每次滚进视口都"迟到"重播）。
                itemBuilder: (BuildContext context, int index) => OgLReveal(
                  delay: index < _kStaggerRows
                      ? OgLAnim.staggerOf(context, index)
                      : null,
                  allowBlur: index < 6,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: OgLSpace.sm),
                    child: _repoCard(context, list[index]),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _repoCard(BuildContext context, GhRepo repo) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String? desc = repo.description?.trim();
    final String? language = repo.language?.trim();
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: OgLRadius.cMd,
      child: InkWell(
        borderRadius: OgLRadius.cMd,
        onTap: () => unawaited(_openRepo(repo)),
        child: Padding(
          padding: const EdgeInsets.all(OgLSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Row(
                      children: <Widget>[
                        // ★ v30 3批A（P0-1c）：与仓库页应用栏**成对**共享图标 /
                        //   标题（scope: 'user'）。形态与 `repo_page` 应用栏一致
                        //   （裸 `Icon(size: md, onSurfaceVariant)`），标题必须是
                        //   完整 `fullName`——飞行外壳只淡入目标侧子控件，两侧
                        //   文案不同会在起飞瞬间"换字"。
                        OgLSharedElement(
                          tag: ogLSharedTagRepoIcon(
                            repo.fullName,
                            scope: 'user',
                          ),
                          material: false,
                          child: Icon(
                            repo.isPrivate
                                ? OgLIcons.lockOutline
                                : OgLIcons.folderOutlined,
                            size: OgLIconSize.md,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: OgLSpace.sm),
                        Expanded(
                          child: OgLSharedTitle(
                            tag: ogLSharedTagRepoTitle(
                              repo.fullName,
                              scope: 'user',
                            ),
                            child: Text(
                              repo.fullName,
                              style: theme.textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: OgLSpace.sm),
                  Icon(
                    OgLIcons.star,
                    size: OgLIconSize.sm,
                    color: scheme.tertiary,
                  ),
                  const SizedBox(width: OgLSpace.xxs),
                  Text(
                    _compactCount(repo.stars),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.tertiary,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                  ),
                ],
              ),
              if (desc != null && desc.isNotEmpty) ...<Widget>[
                const SizedBox(height: OgLSpace.sm),
                Text(
                  desc,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.35,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: OgLSpace.sm),
              Row(
                children: <Widget>[
                  // 私有锁已经在标题行左侧的共享图标上（见上），这里不再重复。
                  if (language != null && language.isNotEmpty) ...<Widget>[
                    Container(
                      width: OgLSpace.sm,
                      height: OgLSpace.sm,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: OgLSpace.xxs),
                    Flexible(
                      child: Text(
                        language,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  const Spacer(),
                  Icon(
                    OgLIcons.chevronRight,
                    size: OgLIconSize.md,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
