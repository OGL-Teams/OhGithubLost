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
  Future<void> _loadFollowState() async {
    try {
      final GhAccount? account =
          await widget.surface.domain.auth.activeAccount();
      if (account == null) {
        return;
      }
      final bool following =
          await widget.surface.domain.api.isFollowingUser(widget.username);
      if (mounted) {
        setState(() {
          _following = following;
          _followKnown = true;
        });
      }
    } on Object {
      // 关注态只是装饰：失败保持未展示（不打扰用户）。
    }
  }

  Future<void> _toggleFollow() async {
    if (!_followKnown) {
      return;
    }
    final bool target = !_following;
    try {
      await widget.surface.domain.api.setFollowingUser(widget.username, target);
      if (mounted) {
        setState(() => _following = target);
      }
    } on Object catch (error) {
      if (mounted) {
        OgLNotifier.of(context).warning(
          _t('followFailed', <String, Object?>{'error': ogLUserError(error)}),
        );
      }
    }
  }

  Future<void> _refresh() async {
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
                  onPressed: _toggleFollow,
                  child: Text(_following ? _t('following') : _t('follow')),
                ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _metaRows(BuildContext context, GhUserProfile profile) {
    final List<Widget> rows = <Widget>[];
    void add(IconData icon, String text) {
      rows.add(Padding(
        padding: const EdgeInsets.only(top: OgLSpace.sm),
        child: Row(
          children: <Widget>[
            Icon(icon,
                size: OgLIconSize.sm,
                color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(width: OgLSpace.sm),
            Expanded(
                child:
                    Text(text, style: Theme.of(context).textTheme.bodyMedium)),
          ],
        ),
      ));
    }

    if (profile.company != null) {
      add(Icons.business_outlined, profile.company!);
    }
    if (profile.location != null) {
      add(Icons.location_on_outlined, profile.location!);
    }
    if (profile.blog != null) {
      add(Icons.link_outlined, profile.blog!);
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
