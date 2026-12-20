/// L3 展示级 · 用户主页（他人主页：资料卡 + 统计 + 贡献 + 仓库列表）。
///
/// ## 未接线
/// 本页**没有任何导航/路由入口引用**——预留给后续版本接入
/// （`Navigator.push(UserPage(surface: ..., username: login))`）。
/// 所以它不会影响现在的正常逻辑，只是先把页面与端点接好、等你的排期。
///
/// ## 数据来源（全部走已打桩的 GhApi 端点）
/// - `userProfile(username)` → `GET /users/{u}`（类型化 DTO：头像/简介/公司/统计）
/// - `isFollowingUser` / `setFollowingUser` → `GET/PUT/DELETE /user/following/{u}`
/// - `userContribution(username)` → `/search/issues?q=author:{u}` 的近似计数
/// - `userRepos(username)` → `GET /users/{u}/repos`
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/async_controller.dart';
import '../controller/error_presenter.dart';
import '../controller/link_opener.dart';
import '../controller/notifier.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/og_l_list.dart';

/// 取 `user_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'user_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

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

  /// 读取关注态失败：按钮不会出现 —— 资料区给可重试入口，不永久沉默。
  bool _followError = false;

  @override
  void initState() {
    super.initState();
    _profileC().loadIfNeeded();
    _reposC().loadIfNeeded();
    _contributionC().loadIfNeeded();
    unawaited(_loadFollowState());
  }

  @override
  void dispose() {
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
      // 正在切换关注态：此刻读到的可能是切换前的旧值，丢弃。
      return;
    }
    final int rev = ++_followRev;
    try {
      final GhAccount? account =
          await widget.surface.domain.auth.activeAccount();
      if (account == null) {
        return;
      }
      final bool following =
          await widget.surface.domain.api.isFollowingUser(widget.username);
      if (!mounted || rev != _followRev) {
        return;
      }
      setState(() {
        _following = following;
        _followKnown = true;
        _followError = false;
      });
    } on Object {
      // 失败不能全吞：否则按钮永远不出现，用户不知道为什么。
      if (!mounted || rev != _followRev) {
        return;
      }
      setState(() => _followError = true);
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
    try {
      await widget.surface.domain.api.setFollowingUser(widget.username, target);
      if (mounted && rev == _followRev) {
        setState(() => _following = target);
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
    }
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
    // ★ 5批C：/users/{u} 有 60s 只读缓存，下拉刷新必须先失效。
    await widget.surface.domain.api.invalidateReadCache();
    await Future.wait<void>(<Future<void>>[
      _profileC().load(),
      _reposC().load(),
      _contributionC().load(),
      _loadFollowState(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: OgLAppBar(title: Text(widget.username)),
      body: AsyncView<GhUserProfile?>(
        controller: _profileC(),
        emptyIcon: Icons.person_off_outlined,
        emptyText: _t('notFound'),
        builder: (BuildContext context, GhUserProfile? profile) {
          if (profile == null) {
            return const SizedBox.shrink();
          }
          return OgLRefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(OgLSpace.lg),
              children: <Widget>[
                ...OgLRevealList.of(context, <Widget>[
                  _header(context, profile),
                  ..._metaRows(context, profile),
                  _statsRow(context, profile),
                  _contributionCard(context),
                  _reposSection(context),
                ]),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _header(BuildContext context, GhUserProfile profile) {
    final ThemeData theme = Theme.of(context);
    final String? avatar = profile.avatarUrl;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ClipOval(
          child: avatar != null && avatar.isNotEmpty
              ? Image.network(
                  avatar,
                  width: 64,
                  height: 64,
                  fit: BoxFit.cover,
                  errorBuilder: (BuildContext _, Object __, StackTrace? ___) =>
                      const Icon(Icons.person_outline,
                          size: OgLIconSize.avatar),
                )
              : const Icon(Icons.person_outline, size: OgLIconSize.avatar),
        ),
        const SizedBox(width: OgLSpace.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                profile.name?.isNotEmpty == true
                    ? profile.name!
                    : profile.login,
                style: theme.textTheme.titleLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: OgLSpace.xxs),
              Text(
                '@${profile.login}',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (profile.bio != null) ...<Widget>[
                const SizedBox(height: OgLSpace.sm),
                Text(profile.bio!, style: theme.textTheme.bodyMedium),
              ],
              const SizedBox(height: OgLSpace.sm),
              if (_followKnown)
                FilledButton.tonal(
                  onPressed:
                      _followBusy ? null : () => unawaited(_toggleFollow()),
                  child: _followBusy
                      ? const SizedBox(
                          width: OgLSpace.md,
                          height: OgLSpace.md,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(_following ? _t('following') : _t('follow')),
                )
              else if (_followError)
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        _t('followStateFailed'),
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.error),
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
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _metaRows(BuildContext context, GhUserProfile profile) {
    final ThemeData theme = Theme.of(context);
    final List<Widget> rows = <Widget>[];
    void add(IconData icon, String text) {
      rows.add(Padding(
        padding: const EdgeInsets.only(top: OgLSpace.sm),
        child: Row(
          children: <Widget>[
            Icon(icon,
                size: OgLIconSize.sm,
                color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: OgLSpace.sm),
            Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
          ],
        ),
      ));
    }

    /// 可点开的外链行（博客地址）。
    void addLink(IconData icon, String text, VoidCallback onTap) {
      rows.add(Padding(
        padding: const EdgeInsets.only(top: OgLSpace.sm),
        child: InkWell(
          onTap: onTap,
          borderRadius: OgLRadius.cSm,
          child: Row(
            children: <Widget>[
              Icon(icon,
                  size: OgLIconSize.sm,
                  color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: OgLSpace.sm),
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ],
          ),
        ),
      ));
    }

    // 空串 / 纯空白不渲染（GitHub 对未填字段常回空串，此前会多出空行）。
    final String? company = profile.company?.trim();
    if (company != null && company.isNotEmpty) {
      add(Icons.business_outlined, company);
    }
    final String? location = profile.location?.trim();
    if (location != null && location.isNotEmpty) {
      add(Icons.location_on_outlined, location);
    }
    final String? blog = profile.blog?.trim();
    if (blog != null && blog.isNotEmpty) {
      addLink(Icons.link_outlined, blog, () => unawaited(_openBlog(blog)));
    }
    final DateTime? joined = profile.createdAt;
    if (joined != null) {
      add(
        Icons.event_outlined,
        _t('joined', <String, Object?>{
          'date':
              '${joined.year}-${joined.month.toString().padLeft(2, '0')}-${joined.day.toString().padLeft(2, '0')}',
        }),
      );
    }
    return rows;
  }

  Widget _statsRow(BuildContext context, GhUserProfile profile) {
    Widget cell(String label, int value) => Expanded(
          child: Column(
            children: <Widget>[
              Text('$value', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: OgLSpace.xxs),
              Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(top: OgLSpace.lg),
      child: Card(
        elevation: 0,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: OgLSpace.md),
          child: Row(
            children: <Widget>[
              cell(_t('repos'), profile.publicRepos),
              cell(_t('followers'), profile.followers),
              cell(_t('followingLabel'), profile.following),
            ],
          ),
        ),
      ),
    );
  }

  Widget _contributionCard(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: OgLSpace.md),
      child: AsyncView<({int issues, int prs})>(
        controller: _contributionC(),
        fill: false,
        emptyText: _t('noContribution'),
        builder: (BuildContext context, ({int issues, int prs}) value) => Card(
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.all(OgLSpace.md),
            child: Row(
              children: <Widget>[
                Text(_t('contribution'),
                    style: Theme.of(context).textTheme.labelLarge),
                const Spacer(),
                Text('${value.issues} Issue · ${value.prs} PR',
                    style: Theme.of(context).textTheme.bodyMedium),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _reposSection(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: OgLSpace.lg),
      child: AsyncView<List<GhRepo>>(
        controller: _reposC(),
        fill: false,
        emptyIcon: Icons.folder_open_outlined,
        emptyText: _t('noRepos'),
        builder: (BuildContext context, List<GhRepo> repos) => Column(
          children: <Widget>[
            for (final GhRepo repo in repos)
              OgLListRow(
                title: repo.name,
                subtitle: repo.description,
                leading: const OgLTonalIcon(Icons.folder_outlined),
                trailing: Text(
                  '★ ${repo.stars}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
