/// L3 展示级 · GitHub 站内通知（**尚未接线**：目前没有任何页面 push 它）。
///
/// 与 `notifications_page.dart`（本机运行日志）是两回事：这里读的是
/// `GET /notifications` 的站内通知，并支持已读 / 全部已读。
///
/// - 顶部筛选：全部 / 仅参与；
/// - 右上角「全部已读」（`PUT /notifications`）；
/// - 点一行：标为已读（`PUT /notifications/threads/{id}`）；
/// - 下拉刷新。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/async_controller.dart';
import '../controller/error_presenter.dart';
import '../controller/gh_format.dart';
import '../controller/notifier.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/og_l_list.dart';

/// 取 `github_notifications_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'github_notifications_page', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// GitHub 站内通知列表页（未接线）。
class GithubNotificationsPage extends StatefulWidget {
  /// 创建页面。
  const GithubNotificationsPage({required this.surface, super.key});

  /// 表面桥。
  final SurfaceBridge surface;

  @override
  State<GithubNotificationsPage> createState() =>
      _GithubNotificationsPageState();
}

class _GithubNotificationsPageState extends State<GithubNotificationsPage> {
  AsyncController<List<Map<String, dynamic>>>? _items;

  /// false = 全部（默认）；true = 仅参与（`participating=true`）。
  bool _participating = false;

  /// 正在「全部已读」时禁用按钮。
  bool _markingAll = false;

  @override
  void initState() {
    super.initState();
    _itemsC().loadIfNeeded();
  }

  @override
  void dispose() {
    _items?.dispose();
    super.dispose();
  }

  AsyncController<List<Map<String, dynamic>>> _itemsC() {
    final AsyncController<List<Map<String, dynamic>>>? existing = _items;
    if (existing != null) {
      return existing;
    }
    final AsyncController<List<Map<String, dynamic>>> controller =
        AsyncController<List<Map<String, dynamic>>>(
      label: _t('title'),
      isEmpty: (List<Map<String, dynamic>> value) => value.isEmpty,
      loader: () => widget.surface.domain.api
          .notifications(participating: _participating, perPage: 50),
    );
    _items = controller;
    return controller;
  }

  /// 切换筛选：销毁旧控制器（带着旧的 participating）再建新的。
  Future<void> _setFilter(bool participating) async {
    if (_participating == participating) {
      return;
    }
    setState(() {
      _participating = participating;
    });
    _items?.dispose();
    _items = null;
    await _itemsC().load();
  }

  bool _isUnread(Map<String, dynamic> item) => item['unread'] == true;

  String _repoOf(Map<String, dynamic> item) {
    final Object? repo = item['repository'];
    if (repo is Map<Object?, Object?>) {
      final Object? full = repo['full_name'];
      if (full is String) {
        return full;
      }
    }
    return '';
  }

  String _subjectOf(Map<String, dynamic> item) {
    final Object? subject = item['subject'];
    if (subject is Map<Object?, Object?>) {
      final Object? title = subject['title'];
      if (title is String && title.isNotEmpty) {
        return title;
      }
    }
    return ghStr(item, 'id');
  }

  Future<void> _markRead(Map<String, dynamic> item) async {
    final String id = ghStr(item, 'id');
    if (id.isEmpty || !_isUnread(item)) {
      return;
    }
    try {
      await widget.surface.domain.api.markNotificationThreadRead(id);
      if (mounted) {
        await _itemsC().load();
      }
    } on Object catch (error) {
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('markReadFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  Future<void> _markAllRead() async {
    if (_markingAll) {
      return;
    }
    setState(() => _markingAll = true);
    try {
      await widget.surface.domain.api.markAllNotificationsRead();
      if (mounted) {
        OgLNotifier.of(context).info(_t('allReadDone'));
        await _itemsC().load();
      }
    } on Object catch (error) {
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('markReadFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _markingAll = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: OgLAppBar(
        title: Text(_t('title')),
        actions: <Widget>[
          TextButton(
            onPressed: _markingAll ? null : () => unawaited(_markAllRead()),
            child: Text(_t('markAllRead')),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg, OgLSpace.sm, OgLSpace.lg, OgLSpace.sm),
            child: Row(
              children: <Widget>[
                ChoiceChip(
                  label: Text(_t('filterAll')),
                  selected: !_participating,
                  onSelected: (bool _) => unawaited(_setFilter(false)),
                ),
                const SizedBox(width: OgLSpace.sm),
                ChoiceChip(
                  label: Text(_t('filterParticipating')),
                  selected: _participating,
                  onSelected: (bool _) => unawaited(_setFilter(true)),
                ),
              ],
            ),
          ),
          Expanded(
            child: AsyncView<List<Map<String, dynamic>>>(
              controller: _itemsC(),
              emptyIcon: Icons.notifications_none_outlined,
              emptyText: _t('empty'),
              builder: (
                BuildContext context,
                List<Map<String, dynamic>> items,
              ) =>
                  OgLRefreshIndicator(
                onRefresh: () => _itemsC().load(),
                child: ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: items.length,
                  separatorBuilder: (BuildContext context, int index) =>
                      const Divider(height: 1),
                  itemBuilder: (BuildContext context, int index) {
                    final Map<String, dynamic> item = items[index];
                    final bool unread = _isUnread(item);
                    return OgLReveal(
                      delay: OgLAnim.staggerOf(context, index),
                      allowBlur: index < 6,
                      child: OgLListRow(
                        leading: unread
                            ? OgLTonalIcon(
                                Icons.notifications_active_outlined,
                                tone: OgLTone.primary,
                              )
                            : const OgLTonalIcon(Icons.notifications_none),
                        title: _subjectOf(item),
                        subtitle: <String>[
                          _repoOf(item),
                          ghDate(item, 'updated_at'),
                        ].where((String s) => s.isNotEmpty).join(' · '),
                        trailing: unread
                            ? Text(_t('unread'),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.primary,
                                ))
                            : null,
                        onTap: () => unawaited(_markRead(item)),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
