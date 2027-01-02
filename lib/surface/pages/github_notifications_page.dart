/// L3 展示级 · GitHub 站内通知（已接入：`NotificationsPage` 顶部分段「站内通知」）。
///
/// 与 `notifications_page.dart` 的「运行日志」段（本机事件）是两回事：这里读的是
/// `GET /notifications` 的站内通知，并支持已读 / 全部已读。
///
/// - 顶部筛选：全部 / 仅参与；
/// - 右上角「全部已读」（`PUT /notifications`）；
/// - 点一行：未读标为已读（`PUT /notifications/threads/{id}`，成功后就地更新，
///   不整页重载）；已读行点一下展开 / 收起详情（类型与原因）；
/// - 分页：触底自动加载下一页，并有「加载更多」按钮兜底；
/// - 下拉刷新。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/notifier.dart';
import '../controller/format/gh_format.dart';
import '../controller/state/paged_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/async/progress_ring.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/rows/og_l_list.dart';

/// 取 `github_notifications_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'github_notifications_page', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// GitHub 站内通知列表页。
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
  /// 每页条数（也是「到底」的判据：本页返回数 < perPage）。
  static const int _perPage = 50;

  /// 分页控制器：累积列表 + 加载更多 + 请求代次（旧响应丢弃）。
  PagedController<Map<String, dynamic>>? _items;

  /// false = 全部（默认）；true = 仅参与（`participating=true`）。
  bool _participating = false;

  /// 正在「全部已读」时禁用按钮。
  bool _markingAll = false;

  /// 筛选代次：切筛选即自增；旧的「全部已读」完成时据此判断该刷新谁。
  int _filterRev = 0;

  /// 正在标为已读的线程 id：按 id 闸门（双击只发一次 PUT）。
  final Set<String> _markingIds = <String>{};

  /// 本地已标为已读的 id：成功后**就地更新条目**（不整页 `load()`，滚动不跳）。
  final Set<String> _readIds = <String>{};

  /// 已展开详情的已读行 id。
  final Set<String> _expandedIds = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(_itemsC().refresh());
  }

  @override
  void dispose() {
    _items?.dispose();
    super.dispose();
  }

  PagedController<Map<String, dynamic>> _itemsC() {
    final PagedController<Map<String, dynamic>>? existing = _items;
    if (existing != null) {
      return existing;
    }
    final PagedController<Map<String, dynamic>> controller =
        PagedController<Map<String, dynamic>>(
      loader: (int page) => widget.surface.domain.api.notifications(
        participating: _participating,
        perPage: _perPage,
        page: page,
      ),
      pageSize: _perPage,
      keyOf: (Map<String, dynamic> item) => ghStr(item, 'id'),
    );
    _items = controller;
    return controller;
  }

  /// 切换筛选：销毁旧控制器（带着旧的 participating）再建新的。
  Future<void> _setFilter(bool participating) async {
    if (_participating == participating) {
      return;
    }
    // 代次自增：在途的「全部已读」完成后据此改走「按当前筛选重拉」，
    // 不会把旧状态写进新筛选的列表、也不会把 load() 落到已销毁的旧控制器。
    _filterRev++;
    setState(() {
      _participating = participating;
      _expandedIds.clear();
      _items?.dispose();
      _items = null;
    });
    await _itemsC().refresh();
  }

  bool _isUnread(Map<String, dynamic> item) {
    if (item['unread'] != true) {
      return false;
    }
    final String id = ghStr(item, 'id');
    // ★ 5批C：空 id 不能显示「未读」（点不动）。
    if (id.isEmpty) {
      return false;
    }
    return !_readIds.contains(id);
  }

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

  String _subjectTypeOf(Map<String, dynamic> item) {
    final Object? subject = item['subject'];
    if (subject is Map<Object?, Object?>) {
      final Object? type = subject['type'];
      if (type is String) {
        return type;
      }
    }
    return '';
  }

  String _reasonOf(Map<String, dynamic> item) {
    final Object? reason = item['reason'];
    return reason is String ? reason : '';
  }

  /// 标为已读：按 id 防重入（双击只发一次 PUT）；成功后**本地更新**条目，
  /// 不再整页 `load()`（否则滚动位置被重置）。
  Future<void> _markRead(Map<String, dynamic> item) async {
    final String id = ghStr(item, 'id');
    if (id.isEmpty || !_isUnread(item) || _markingIds.contains(id)) {
      return;
    }
    setState(() => _markingIds.add(id));
    try {
      await widget.surface.domain.api.markNotificationThreadRead(id);
      if (mounted) {
        setState(() => _readIds.add(id));
      }
    } on Object catch (error) {
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('markReadFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _markingIds.remove(id));
      }
    }
  }

  Future<void> _markAllRead() async {
    if (_markingAll) {
      return;
    }
    final int rev = _filterRev;
    setState(() => _markingAll = true);
    try {
      await widget.surface.domain.api.markAllNotificationsRead();
      if (!mounted) {
        return;
      }
      OgLNotifier.of(context).info(_t('allReadDone'));
      if (rev != _filterRev) {
        // 期间已切筛选：按**当前**筛选态重新拉取，旧结果不覆盖新列表。
        await _itemsC().refresh();
        return;
      }
      final PagedController<Map<String, dynamic>> paged = _itemsC();
      setState(() {
        for (final Map<String, dynamic> item in paged.items) {
          final String id = ghStr(item, 'id');
          if (id.isNotEmpty) {
            _readIds.add(id);
          }
        }
      });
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

  void _toggleExpanded(String id) {
    if (id.isEmpty) {
      return;
    }
    setState(() {
      if (!_expandedIds.remove(id)) {
        _expandedIds.add(id);
      }
    });
  }

  /// 列表尾部：分页错误（可重试）/ 加载下一页 / 「加载更多」。
  Widget? _footer(
    BuildContext context,
    ThemeData theme,
    PagedController<Map<String, dynamic>> paged,
  ) {
    final String? error = paged.error;
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.all(OgLSpace.md),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Flexible(
              child: Text(error, style: theme.textTheme.bodySmall),
            ),
            const SizedBox(width: OgLSpace.sm),
            TextButton(
              onPressed:
                  paged.loading ? null : () => unawaited(paged.loadMore()),
              child: Text(OgLI18n.instance.t('common', 'retry')),
            ),
          ],
        ),
      );
    }
    if (paged.loading) {
      return const Padding(
        padding: EdgeInsets.all(OgLSpace.md),
        child: Center(child: OgLInlineSpinner()),
      );
    }
    if (paged.done) {
      return null;
    }
    return Padding(
      padding: const EdgeInsets.all(OgLSpace.md),
      child: Center(
        child: OutlinedButton(
          onPressed: () => unawaited(paged.loadMore()),
          child: Text(_t('loadMore')),
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    ThemeData theme,
    Map<String, dynamic> item,
    int index,
  ) {
    final String id = ghStr(item, 'id');
    final bool unread = _isUnread(item);
    final bool marking = _markingIds.contains(id);
    final bool expanded = _expandedIds.contains(id);
    final String subtitle = <String>[
      _repoOf(item),
      ghDate(item, 'updated_at'),
    ].where((String s) => s.isNotEmpty).join(' · ');
    return OgLReveal(
      delay: OgLAnim.staggerOf(context, index),
      allowBlur: index < 6,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          OgLListRow(
            leading: unread
                ? const OgLTonalIcon(
                    OgLIcons.notificationsActiveOutlined,
                    tone: OgLTone.primary,
                  )
                : const OgLTonalIcon(OgLIcons.notificationsNone),
            title: _subjectOf(item),
            subtitle: subtitle,
            trailing: marking
                ? const SizedBox(
                    width: OgLSpace.md,
                    height: OgLSpace.md,
                    child: OgLProgressRing(strokeWidth: 2),
                  )
                : (unread
                    ? Text(
                        _t('unread'),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      )
                    : null),
            // 未读：点一下标为已读；已读：点一下展开 / 收起详情
            //（此前已读行的 onTap 直接早退，整行点了没任何反馈）。
            onTap: () {
              if (unread) {
                unawaited(_markRead(item));
              } else {
                _toggleExpanded(id);
              }
            },
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg,
                0,
                OgLSpace.lg,
                OgLSpace.md,
              ),
              child: Text(
                _t('detailMeta', <String, Object?>{
                  'type':
                      _subjectTypeOf(item).isEmpty ? '—' : _subjectTypeOf(item),
                  'reason': _reasonOf(item).isEmpty ? '—' : _reasonOf(item),
                }),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, ThemeData theme) {
    final PagedController<Map<String, dynamic>> paged = _itemsC();
    if (paged.items.isEmpty && paged.loading) {
      return const Align(
        alignment: Alignment.topCenter,
        // 真实行 = OgLListRow（音调方块 40 + 标题 + 副标题 + 未读 trailing）。
        child: OgLAsyncSkeleton(
          rows: 4,
          showLeading: true,
          showTrailing: true,
        ),
      );
    }
    if (paged.error != null && paged.items.isEmpty) {
      return OgLAsyncErrorPane(
        message: paged.error!,
        onRetry: paged.refresh,
      );
    }
    if (paged.items.isEmpty) {
      return OgLAsyncEmptyPane(
        icon: OgLIcons.notificationsNoneOutlined,
        text: _t('empty'),
      );
    }
    final List<Map<String, dynamic>> items = paged.items;
    final Widget? footer = _footer(context, theme, paged);
    return OgLRefreshIndicator(
      onRefresh: paged.refresh,
      child: NotificationListener<ScrollNotification>(
        onNotification: (ScrollNotification n) {
          if (n.metrics.pixels >= n.metrics.maxScrollExtent - 300 &&
              !paged.loading &&
              !paged.done &&
              paged.error == null) {
            unawaited(paged.loadMore());
          }
          return false;
        },
        child: ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: items.length + (footer == null ? 0 : 1),
          separatorBuilder: (BuildContext context, int index) =>
              const Divider(height: 1),
          itemBuilder: (BuildContext context, int index) {
            if (index >= items.length) {
              return footer ?? const SizedBox.shrink();
            }
            return _tile(context, theme, items[index], index);
          },
        ),
      ),
    );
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
            child: ListenableBuilder(
              listenable: _itemsC(),
              builder: (BuildContext context, Widget? child) =>
                  _body(context, theme),
            ),
          ),
        ],
      ),
    );
  }
}
