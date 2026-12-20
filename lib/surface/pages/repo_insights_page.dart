/// L3 展示级 · 仓库洞察（语言占比 / 主题 / 许可证 / 贡献者 / 星标与 Fork 数）。
///
/// ## 未接线
/// 本页**没有任何导航/路由入口引用**——预留给后续版本接入
/// （`Navigator.push(RepoInsightsPage(surface: ..., fullName: ...))`）。
/// 它不影响现在的正常逻辑，只是把页面与已打桩的端点先接好、等排期。
///
/// ## 数据来源（全部走已打桩的 GhApi 端点）
/// - `repoLanguages(fullName)` → `GET /repos/{r}/languages`
/// - `repoTopicNames(fullName)` → `GET /repos/{r}/topics`
/// - `repoLicense(fullName)` → `GET /repos/{r}/license`
/// - `repoContributors(fullName)` → `GET /repos/{r}/contributors`
library;

import 'package:flutter/material.dart';

import '../controller/async_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/og_l_list.dart';

/// 取 `repo_insights_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'repo_insights_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 仓库洞察页。
class RepoInsightsPage extends StatefulWidget {
  /// 创建页面。
  const RepoInsightsPage({
    required this.surface,
    required this.fullName,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 仓库全名（`owner/name`）。
  final String fullName;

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
    // ★ 5批C：4 个端点有 30s 只读缓存，下拉刷新必须先失效。
    await widget.surface.domain.api.invalidateReadCache();
    await Future.wait<void>(<Future<void>>[
      _langC().load(),
      _topicC().load(),
      _licenseC().load(),
      _contributorC().load(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: OgLAppBar(title: Text(_t('title'))),
      body: OgLRefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(OgLSpace.lg),
          children: OgLRevealList.of(context, <Widget>[
            _section(
              context,
              _t('languages'),
              AsyncView<Map<String, int>>(
                controller: _langC(),
                fill: false,
                emptyIcon: Icons.code_outlined,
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
                emptyIcon: Icons.sell_outlined,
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
                emptyIcon: Icons.gavel_outlined,
                emptyText: _t('noLicense'),
                builder: (BuildContext context, Map<String, dynamic>? value) {
                  final String name = (value?['name'] ?? '').toString();
                  final String spdx = (value?['spdx_id'] ?? '').toString();
                  final String label = spdx.isNotEmpty && spdx != 'NOASSERTION'
                      ? '$name ($spdx)'
                      : name;
                  return OgLListRow(
                    leading: const OgLTonalIcon(Icons.gavel_outlined),
                    title: label,
                  );
                },
              ),
            ),
            _section(
              context,
              _t('contributors'),
              AsyncView<List<Map<String, dynamic>>>(
                controller: _contributorC(),
                fill: false,
                emptyIcon: Icons.people_outline,
                emptyText: _t('noContributors'),
                builder:
                    (BuildContext context, List<Map<String, dynamic>> list) =>
                        Column(
                  children: <Widget>[
                    for (int i = 0; i < list.length && i < 30; i++)
                      _contributorRow(context, list[i]),
                  ],
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _section(BuildContext context, String title, Widget child) {
    return Padding(
      padding: const EdgeInsets.only(bottom: OgLSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: OgLSpace.sm),
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          child,
        ],
      ),
    );
  }

  /// 语言占比条：Top 6 + 其它合并。
  Widget _languageBars(BuildContext context, Map<String, int> value) {
    final ThemeData theme = Theme.of(context);
    final int total = value.values.fold<int>(0, (int a, int b) => a + b);
    if (total <= 0) {
      return Text(_t('noLanguages'),
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant));
    }
    final List<MapEntry<String, int>> sorted = value.entries.toList()
      ..sort((MapEntry<String, int> a, MapEntry<String, int> b) =>
          b.value.compareTo(a.value));
    final List<MapEntry<String, int>> top = sorted.take(6).toList();
    // ★ 5C P1-2：Top 6 之外必须并入「其它」段——否则 Expanded 会把 Top 6
    //   内部比例归一化到整行 100%，与图例百分比自相矛盾（其它语言被吞掉）。
    final int topSum =
        top.fold<int>(0, (int a, MapEntry<String, int> e) => a + e.value);
    final int rest = total - topSum;
    final List<MapEntry<String, int>> parts = <MapEntry<String, int>>[
      ...top,
      if (rest > 0) MapEntry<String, int>(_t('others'), rest),
    ];
    Color colorOf(int i) => i < top.length
        ? _langColor(theme, i)
        : theme.colorScheme.surfaceContainerHighest;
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
        const SizedBox(height: OgLSpace.sm),
        Wrap(
          spacing: OgLSpace.md,
          runSpacing: OgLSpace.xxs,
          children: <Widget>[
            for (int i = 0; i < parts.length; i++)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: OgLSpace.sm,
                    height: OgLSpace.sm,
                    decoration: BoxDecoration(
                      color: colorOf(i),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: OgLSpace.xxs),
                  Text(
                    '${parts[i].key} ${(parts[i].value * 100 / total).toStringAsFixed(1)}%',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Color _langColor(ThemeData theme, int index) {
    final List<Color> palette = <Color>[
      theme.colorScheme.primary,
      theme.colorScheme.tertiary,
      theme.colorScheme.secondary,
      theme.colorScheme.primaryContainer,
      theme.colorScheme.tertiaryContainer,
      theme.colorScheme.secondaryContainer,
    ];
    return palette[index % palette.length];
  }

  Widget _topicChips(BuildContext context, List<String> value) {
    return Wrap(
      spacing: OgLSpace.sm,
      runSpacing: OgLSpace.sm,
      children: <Widget>[
        for (final String topic in value) Chip(label: Text(topic)),
      ],
    );
  }

  Widget _contributorRow(BuildContext context, Map<String, dynamic> item) {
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
                errorBuilder: (BuildContext _, Object __, StackTrace? ___) =>
                    const Icon(Icons.person_outline, size: OgLIconSize.avatar),
              )
            : const Icon(Icons.person_outline, size: OgLIconSize.avatar),
      ),
      title: login,
      subtitle: _t('contributions', <String, Object?>{'count': contributions}),
    );
  }
}
