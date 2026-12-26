/// L3 展示级 · 仓库洞察（全屏数据看板：概览 / 语言构成 / 主题 / 许可证 / 贡献者）。
///
/// 入口：仓库页顶部「最后提交 / 最新 Release」元信息条（[RepoPage] →
/// `_repoMetaBar`），点击后整页展开；贡献者头像与所有者头像可直达 [UserPage]。
///
/// ## 数据来源（全部走已打桩的 GhApi 端点）
/// - 概览数字 / 最近推送 / 最新发布：由仓库页传入（`GhRepo` + `_loadRepoMeta`），
///   进入页面即可首帧呈现，不必等四个列表端点；
/// - `repoLanguages(fullName)` → `GET /repos/{r}/languages`
/// - `repoTopicNames(fullName)` → `GET /repos/{r}/topics`
/// - `repoLicense(fullName)` → `GET /repos/{r}/license`
/// - `repoContributors(fullName)` → `GET /repos/{r}/contributors`
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/state/async_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/rows/flat_list.dart';
import '../view/widgets/rows/og_l_list.dart';
import './user_page.dart';

/// 取 `repo_insights_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'repo_insights_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 仓库洞察页（全屏）。
class RepoInsightsPage extends StatefulWidget {
  /// 创建页面。
  const RepoInsightsPage({
    required this.surface,
    required this.fullName,
    this.description,
    this.stars = 0,
    this.forks = 0,
    this.watchers = 0,
    this.openIssues = 0,
    this.lastCommitAt,
    this.latestReleaseTag = '',
    this.latestReleaseAt,
    this.ownerLogin = '',
    this.ownerAvatarUrl,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 仓库全名（`owner/name`）。
  final String fullName;

  /// 仓库描述（概览首屏即显示）。
  final String? description;

  /// 星标数。
  final int stars;

  /// 复刻数。
  final int forks;

  /// 关注数。
  final int watchers;

  /// 开放议题数。
  final int openIssues;

  /// 最近一次提交时间。
  final DateTime? lastCommitAt;

  /// 最新 Release 标签（空 = 暂无发布）。
  final String latestReleaseTag;

  /// 最新 Release 时间。
  final DateTime? latestReleaseAt;

  /// 仓库所有者登录名（头像可点进用户主页）。
  final String ownerLogin;

  /// 仓库所有者头像地址。
  final String? ownerAvatarUrl;

  @override
  State<RepoInsightsPage> createState() => _RepoInsightsPageState();
}

class _RepoInsightsPageState extends State<RepoInsightsPage> {
  AsyncController<Map<String, int>>? _languages;
  AsyncController<List<String>>? _topics;
  AsyncController<Map<String, dynamic>?>? _license;
  AsyncController<List<Map<String, dynamic>>>? _contributors;

  @override
  void initState() {
    super.initState();
    _langC().loadIfNeeded();
    _topicC().loadIfNeeded();
    _licenseC().loadIfNeeded();
    _contributorC().loadIfNeeded();
  }

  @override
  void dispose() {
    _languages?.dispose();
    _topics?.dispose();
    _license?.dispose();
    _contributors?.dispose();
    super.dispose();
  }

  AsyncController<Map<String, int>> _langC() {
    final AsyncController<Map<String, int>>? existing = _languages;
    if (existing != null) {
      return existing;
    }
    final AsyncController<Map<String, int>> controller =
        AsyncController<Map<String, int>>(
      label: _t('languages'),
      isEmpty: (Map<String, int> value) => value.isEmpty,
      loader: () => widget.surface.domain.api.repoLanguages(widget.fullName),
    );
    _languages = controller;
    return controller;
  }

  AsyncController<List<String>> _topicC() {
    final AsyncController<List<String>>? existing = _topics;
    if (existing != null) {
      return existing;
    }
    final AsyncController<List<String>> controller =
        AsyncController<List<String>>(
      label: _t('topics'),
      isEmpty: (List<String> value) => value.isEmpty,
      loader: () => widget.surface.domain.api.repoTopicNames(widget.fullName),
    );
    _topics = controller;
    return controller;
  }

  AsyncController<Map<String, dynamic>?> _licenseC() {
    final AsyncController<Map<String, dynamic>?>? existing = _license;
    if (existing != null) {
      return existing;
    }
    final AsyncController<Map<String, dynamic>?> controller =
        AsyncController<Map<String, dynamic>?>(
      label: _t('license'),
      isEmpty: (Map<String, dynamic>? value) => value == null,
      loader: () => widget.surface.domain.api.repoLicense(widget.fullName),
    );
    _license = controller;
    return controller;
  }

  AsyncController<List<Map<String, dynamic>>> _contributorC() {
    final AsyncController<List<Map<String, dynamic>>>? existing = _contributors;
    if (existing != null) {
      return existing;
    }
    final AsyncController<List<Map<String, dynamic>>> controller =
        AsyncController<List<Map<String, dynamic>>>(
      label: _t('contributors'),
      isEmpty: (List<Map<String, dynamic>> value) => value.isEmpty,
      loader: () => widget.surface.domain.api.repoContributors(widget.fullName),
    );
    _contributors = controller;
    return controller;
  }

  Future<void> _refresh() async {
    // 4 个端点有 30s 只读缓存，下拉刷新必须先失效。
    await widget.surface.domain.api.invalidateReadCache();
    await Future.wait<void>(<Future<void>>[
      _langC().load(),
      _topicC().load(),
      _licenseC().load(),
      _contributorC().load(),
    ]);
  }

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

  static String _dateOf(DateTime? value) {
    if (value == null) {
      return '—';
    }
    final DateTime local = value.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: OgLAppBar(title: Text(_t('title'))),
      body: OgLRefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: OgLSpace.xxl),
          children: OgLRevealList.of(context, <Widget>[
            _hero(context),
            _statsGrid(context),
            _activityCard(context),
            _section(
              context,
              _t('languages'),
              AsyncView<Map<String, int>>(
                controller: _langC(),
                fill: false,
                emptyIcon: OgLIcons.codeOutlined,
                emptyText: _t('noLanguages'),
                builder: (BuildContext context, Map<String, int> value) =>
                    _languageBars(context, value),
              ),
            ),
            _section(
              context,
              _t('topics'),
              AsyncView<List<String>>(
                controller: _topicC(),
                fill: false,
                emptyIcon: OgLIcons.sellOutlined,
                emptyText: _t('noTopics'),
                builder: (BuildContext context, List<String> value) =>
                    _topicChips(context, value),
              ),
            ),
            _section(
              context,
              _t('license'),
              AsyncView<Map<String, dynamic>?>(
                controller: _licenseC(),
                fill: false,
                emptyIcon: OgLIcons.gavelOutlined,
                emptyText: _t('noLicense'),
                builder: (BuildContext context, Map<String, dynamic>? value) =>
                    _licenseRow(context, value),
              ),
            ),
            _section(
              context,
              _t('contributors'),
              AsyncView<List<Map<String, dynamic>>>(
                controller: _contributorC(),
                fill: false,
                emptyIcon: OgLIcons.peopleOutline,
                emptyText: _t('noContributors'),
                builder:
                    (BuildContext context, List<Map<String, dynamic>> list) =>
                        _contributorsList(context, list),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  /// 概览主卡：全宽渐变容器 + 所有者头像 + 仓库名 + 描述（首屏张力所在）。
  Widget _hero(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String? desc = widget.description?.trim();
    final bool hasOwner = widget.ownerLogin.trim().isNotEmpty;
    return Container(
      margin: const EdgeInsets.fromLTRB(
        OgLSpace.lg,
        OgLSpace.lg,
        OgLSpace.lg,
        0,
      ),
      padding: const EdgeInsets.all(OgLSpace.xl),
      decoration: BoxDecoration(
        borderRadius: OgLRadius.cXl,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            scheme.primaryContainer,
            scheme.primaryContainer,
            scheme.secondaryContainer,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (hasOwner)
            Row(
              children: <Widget>[
                InkWell(
                  onTap: () => unawaited(
                    _openUser(widget.ownerLogin),
                  ),
                  customBorder: const StadiumBorder(),
                  child: ClipOval(
                    child: widget.ownerAvatarUrl != null &&
                            widget.ownerAvatarUrl!.isNotEmpty
                        ? Image.network(
                            widget.ownerAvatarUrl!,
                            width: OgLIconSize.xl,
                            height: OgLIconSize.xl,
                            fit: BoxFit.cover,
                            semanticLabel: widget.ownerLogin,
                            errorBuilder:
                                (BuildContext _, Object __, StackTrace? ___) =>
                                    const Icon(OgLIcons.personOutline,
                                        size: OgLIconSize.xl),
                          )
                        : const Icon(OgLIcons.personOutline,
                            size: OgLIconSize.xl),
                  ),
                ),
                const SizedBox(width: OgLSpace.sm),
                Flexible(
                  child: Text(
                    '@${widget.ownerLogin}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          if (hasOwner) const SizedBox(height: OgLSpace.md),
          Text(
            widget.fullName,
            style: theme.textTheme.headlineSmall?.copyWith(
              color: scheme.onPrimaryContainer,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (desc != null && desc.isNotEmpty) ...<Widget>[
            const SizedBox(height: OgLSpace.sm),
            Text(
              desc,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onPrimaryContainer,
                height: 1.4,
              ),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }

  /// 四项大数字指标：宽屏 4 列、窄屏 2×2（结构随宽度重排不挤压）。
  Widget _statsGrid(BuildContext context) {
    final List<({IconData icon, String label, int value})> items =
        <({IconData icon, String label, int value})>[
      (icon: OgLIcons.starOutline, label: _t('stars'), value: widget.stars),
      (icon: OgLIcons.callSplit, label: _t('forks'), value: widget.forks),
      (
        icon: OgLIcons.visibilityOutlined,
        label: _t('watchers'),
        value: widget.watchers
      ),
      (
        icon: OgLIcons.errorOutline,
        label: _t('openIssues'),
        value: widget.openIssues
      ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OgLSpace.lg,
        OgLSpace.md,
        OgLSpace.lg,
        0,
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final int columns = constraints.maxWidth >= 600 ? 4 : 2;
          const double gap = OgLSpace.sm;
          final double width =
              (constraints.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: <Widget>[
              for (final ({IconData icon, String label, int value}) item
                  in items)
                SizedBox(
                  width: width,
                  child: _statTile(
                    context,
                    item.icon,
                    item.label,
                    item.value,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _statTile(
    BuildContext context,
    IconData icon,
    String label,
    int value,
  ) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(OgLSpace.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: OgLRadius.cLg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: OgLIconSize.sm, color: scheme.onSurfaceVariant),
              const SizedBox(width: OgLSpace.xxs),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: OgLSpace.sm),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '$value',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }

  /// 活跃信号条：最近推送 + 最新发布（无数据整卡不渲染）。
  Widget _activityCard(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool hasPush = widget.lastCommitAt != null;
    final bool hasRelease = widget.latestReleaseTag.trim().isNotEmpty;
    if (!hasPush && !hasRelease) {
      return const SizedBox.shrink();
    }
    final String releaseText = hasRelease
        ? '${widget.latestReleaseTag}'
            '${widget.latestReleaseAt == null ? '' : ' · ${_dateOf(widget.latestReleaseAt)}'}'
        : _t('noRelease');
    return Container(
      margin: const EdgeInsets.fromLTRB(
        OgLSpace.lg,
        OgLSpace.md,
        OgLSpace.lg,
        0,
      ),
      padding: const EdgeInsets.all(OgLSpace.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: OgLRadius.cLg,
      ),
      child: Column(
        children: <Widget>[
          if (hasPush)
            _activityRow(
              context,
              OgLIcons.commit,
              _t('lastPush'),
              _dateOf(widget.lastCommitAt),
            ),
          if (hasPush && hasRelease) const Divider(height: OgLSpace.lg),
          if (hasRelease)
            _activityRow(
              context,
              OgLIcons.localOfferOutlined,
              _t('latestRelease'),
              releaseText,
            ),
        ],
      ),
    );
  }

  Widget _activityRow(
    BuildContext context,
    IconData icon,
    String label,
    String value,
  ) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Row(
      children: <Widget>[
        OgLTonalIcon(icon, tone: OgLTone.primary),
        const SizedBox(width: OgLSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                label,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: OgLSpace.xxs),
              Text(
                value,
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _section(BuildContext context, String title, Widget child) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        OgLSectionHeader(title),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
          child: child,
        ),
      ],
    );
  }

  /// 语言占比条：Top 6 + 其它；图例带逐条动画进度条。
  Widget _languageBars(BuildContext context, Map<String, int> value) {
    final ThemeData theme = Theme.of(context);
    final int total = value.values.fold<int>(0, (int a, int b) => a + b);
    if (total <= 0) {
      return Text(
        _t('noLanguages'),
        style: theme.textTheme.bodyMedium
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      );
    }
    final List<MapEntry<String, int>> sorted = value.entries.toList()
      ..sort((MapEntry<String, int> a, MapEntry<String, int> b) =>
          b.value.compareTo(a.value));
    final List<MapEntry<String, int>> top = sorted.take(6).toList();
    final int topSum =
        top.fold<int>(0, (int a, MapEntry<String, int> e) => a + e.value);
    final int rest = total - topSum;
    final List<MapEntry<String, int>> parts = <MapEntry<String, int>>[
      ...top,
      if (rest > 0) MapEntry<String, int>(_t('others'), rest),
    ];
    Color colorOf(int i) =>
        i < top.length ? _langColor(theme, i) : theme.colorScheme.outline;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ClipRRect(
          borderRadius: OgLRadius.cSm,
          child: Row(
            children: <Widget>[
              for (int i = 0; i < parts.length; i++)
                Expanded(
                  flex: (parts[i].value * 1000 / total).round().clamp(1, 1000),
                  child: Container(
                    height: OgLSpace.sm,
                    color: colorOf(i),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: OgLSpace.md),
        for (int i = 0; i < parts.length; i++)
          _languageLegend(
            context,
            parts[i].key,
            parts[i].value / total,
            colorOf(i),
          ),
      ],
    );
  }

  Widget _languageLegend(
    BuildContext context,
    String name,
    double share,
    Color color,
  ) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: OgLSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: OgLSpace.sm,
                height: OgLSpace.sm,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: OgLSpace.sm),
              Expanded(
                child: Text(
                  name,
                  style: theme.textTheme.bodyMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: OgLSpace.sm),
              Text(
                '${(share * 100).toStringAsFixed(1)}%',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: OgLSpace.xxs),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: 1),
            duration: OgLAnim.medium(context),
            curve: OgLAnim.curve(context),
            builder: (BuildContext context, double t, Widget? _) => ClipRRect(
              borderRadius: OgLRadius.cXs,
              child: LinearProgressIndicator(
                value: (share * t).clamp(0, 1),
                minHeight: OgLSpace.xxs,
                color: color,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color _langColor(ThemeData theme, int index) {
    final ColorScheme scheme = theme.colorScheme;
    final List<Color> palette = <Color>[
      scheme.primary,
      scheme.tertiary,
      scheme.secondary,
      scheme.error,
      scheme.primary.withAlpha(150),
      scheme.tertiary.withAlpha(150),
      scheme.secondary.withAlpha(150),
    ];
    return palette[index % palette.length];
  }

  Widget _topicChips(BuildContext context, List<String> value) {
    return Wrap(
      spacing: OgLSpace.sm,
      runSpacing: OgLSpace.sm,
      children: <Widget>[
        for (final String topic in value)
          Chip(
            label: Text(
              topic,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }

  Widget _licenseRow(BuildContext context, Map<String, dynamic>? value) {
    final String name = (value?['name'] ?? '').toString().trim();
    final String spdx = (value?['spdx_id'] ?? '').toString().trim();
    String label;
    if (spdx.isNotEmpty && spdx != 'NOASSERTION') {
      label = name.isEmpty ? spdx : '$name ($spdx)';
    } else if (name.isNotEmpty) {
      label = name;
    } else {
      label = _t('noLicense');
    }
    return OgLListRow(
      leading: const OgLTonalIcon(OgLIcons.gavelOutlined),
      title: label,
    );
  }

  Widget _contributorsList(
    BuildContext context,
    List<Map<String, dynamic>> list,
  ) {
    final int count = list.length < 30 ? list.length : 30;
    return Column(
      children: <Widget>[
        for (int i = 0; i < count; i++) _contributorRow(context, list[i]),
      ],
    );
  }

  Widget _contributorRow(BuildContext context, Map<String, dynamic> item) {
    final ThemeData theme = Theme.of(context);
    final String login = (item['login'] ?? '').toString();
    final String avatar = (item['avatar_url'] ?? '').toString();
    final int contributions = item['contributions'] is int
        ? item['contributions'] as int
        : int.tryParse('${item['contributions'] ?? 0}') ?? 0;
    return OgLListRow(
      leading: ClipOval(
        child: avatar.isNotEmpty
            ? Image.network(
                avatar,
                width: OgLIconSize.avatar,
                height: OgLIconSize.avatar,
                fit: BoxFit.cover,
                semanticLabel: login,
                errorBuilder: (BuildContext _, Object __, StackTrace? ___) =>
                    const Icon(OgLIcons.personOutline,
                        size: OgLIconSize.avatar),
              )
            : const Icon(OgLIcons.personOutline, size: OgLIconSize.avatar),
      ),
      title: login,
      subtitle: _t('contributions', <String, Object?>{'count': contributions}),
      trailing: Icon(
        OgLIcons.chevronRight,
        size: OgLIconSize.md,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      onTap: login.isEmpty ? null : () => unawaited(_openUser(login)),
    );
  }
}
