/// L3 展示级 · 仓库「星标详情」弹层（谁 star 了这个仓库）。
///
/// 从仓库页元信息栏的星标计数点开：分页列出 stargazers（GitHub 返回
/// `starred_at`，方便展示「何时点的星」），支持下拉刷新与触底加载。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/rows/og_l_list.dart';

String _t(String shard, String key, [Map<String, Object?>? args]) =>
    OgLI18n.instance.t(
      shard,
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 展示星标详情弹层。
Future<void> showRepoStargazersSheet(
  BuildContext context, {
  required SurfaceBridge surface,
  required String fullName,
  required int totalStars,
  required void Function(String login) onOpenUser,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (BuildContext sheetContext) => _StargazersSheet(
        surface: surface,
        fullName: fullName,
        totalStars: totalStars,
        onOpenUser: onOpenUser,
      ),
    );

class _StargazersSheet extends StatefulWidget {
  const _StargazersSheet({
    required this.surface,
    required this.fullName,
    required this.totalStars,
    required this.onOpenUser,
  });

  final SurfaceBridge surface;
  final String fullName;
  final int totalStars;
  final void Function(String login) onOpenUser;

  @override
  State<_StargazersSheet> createState() => _StargazersSheetState();
}

class _StargazersSheetState extends State<_StargazersSheet> {
  static const int _pageSize = 30;

  final List<Map<String, dynamic>> _users = <Map<String, dynamic>>[];
  bool _loading = false;
  bool _more = true;
  bool _failed = false;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  Future<void> _load({required bool reset}) async {
    if (_loading) {
      return;
    }
    if (!reset && !_more) {
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final List<Map<String, dynamic>> page =
          await widget.surface.domain.api.repoStargazers(
        widget.fullName,
        perPage: _pageSize,
        page: reset ? 1 : _page + 1,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        if (reset) {
          _users
            ..clear()
            ..addAll(page);
          _page = 1;
        } else {
          _users.addAll(page);
          _page++;
        }
        _more = page.length >= _pageSize;
        _loading = false;
      });
    } on Object {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  String _dateOf(Map<String, dynamic> item) {
    final String raw = (item['starred_at'] ?? '').toString();
    if (raw.isEmpty) {
      return '';
    }
    return raw.length >= 10 ? raw.substring(0, 10) : raw;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final double height = MediaQuery.sizeOf(context).height * 0.72;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: height,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: OgLSpace.sm),
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: OgLRadius.cPill,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg,
                OgLSpace.md,
                OgLSpace.sm,
                OgLSpace.sm,
              ),
              child: Row(
                children: <Widget>[
                  const OgLTonalIcon(OgLIcons.star, tone: OgLTone.primary),
                  const SizedBox(width: OgLSpace.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          _t('repo', 'starred'),
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          _t('search_page', 'starsCount', <String, Object?>{
                            'count': '${widget.totalStars}',
                          }),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: _t('common', 'close'),
                    icon: const Icon(OgLIcons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(child: _body(theme)),
          ],
        ),
      ),
    );
  }

  Widget _body(ThemeData theme) {
    if (_users.isEmpty && _loading) {
      return const OgLAsyncSkeleton(
        rows: 6,
        rowHeight: 60,
        showLeading: true,
      );
    }
    if (_users.isEmpty && _failed) {
      return OgLAsyncErrorPane(
        message: _t('common', 'empty'),
        onRetry: () => _load(reset: true),
      );
    }
    if (_users.isEmpty) {
      return OgLAsyncEmptyPane(
        icon: OgLIcons.starBorder,
        text: _t('search_page', 'starsCount', <String, Object?>{'count': '0'}),
      );
    }
    return OgLRefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: OgLSpace.xl),
        itemCount: _users.length + 1,
        separatorBuilder: (BuildContext context, int index) => const Divider(
          height: 1,
          indent: OgLSpace.lg,
          endIndent: OgLSpace.lg,
        ),
        itemBuilder: (BuildContext context, int index) {
          if (index >= _users.length) {
            if (_loading) {
              return const Padding(
                padding: EdgeInsets.all(OgLSpace.lg),
                child: Center(child: OgLInlineSpinner()),
              );
            }
            if (_more) {
              return Padding(
                padding: const EdgeInsets.all(OgLSpace.md),
                child: Center(
                  child: OutlinedButton(
                    onPressed: () => unawaited(_load(reset: false)),
                    child: Text(_t('common', 'emptyActionRetry')),
                  ),
                ),
              );
            }
            return const SizedBox(height: OgLSpace.lg);
          }
          final Map<String, dynamic> item = _users[index];
          final String login = (item['login'] ?? '').toString();
          final String avatar = (item['avatar_url'] ?? '').toString();
          final String date = _dateOf(item);
          return ListTile(
            leading: CircleAvatar(
              radius: 20,
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
              backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar),
              child: avatar.isEmpty
                  ? Text(
                      login.isEmpty ? '?' : login[0].toUpperCase(),
                      style: theme.textTheme.titleSmall,
                    )
                  : null,
            ),
            title: Text(
              login,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: date.isEmpty
                ? null
                : Text(
                    _t('repo', 'releasePublishedAt', <String, Object?>{
                      'date': date,
                    }),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
            trailing: const Icon(OgLIcons.chevronRight),
            onTap: login.isEmpty ? null : () => widget.onOpenUser(login),
          );
        },
      ),
    );
  }
}
