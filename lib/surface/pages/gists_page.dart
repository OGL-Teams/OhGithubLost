/// L3 展示级 · Gist 列表。
///
/// - 一行一条：描述（缺省用首个文件名）/ 文件数 / 可见性 / 更新时间；
/// - 点击进入详情页（详情页支持查看、编辑、删除）；
/// - 右上角可新建；也可用系统浏览器打开。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/async_controller.dart';
import '../controller/gh_format.dart';
import '../controller/link_opener.dart';
import '../controller/notifier.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/og_l_list.dart';
import '../view/widgets/scroll_aware_action.dart';
import './gist_detail_page.dart';
import './new_gist_page.dart';

/// 取 `gists_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'gists_page', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// Gist 列表页。
class GistsPage extends StatefulWidget {
  /// 创建页面。
  const GistsPage({required this.surface, super.key});

  /// 表面桥。
  final SurfaceBridge surface;

  @override
  State<GistsPage> createState() => _GistsPageState();
}

class _GistsPageState extends State<GistsPage> {
  AsyncController<List<Map<String, dynamic>>>? _gists;

  /// 列表滚动位置：交给 [ScrollAwareAction] 判定「下滑收边 / 上滑弹回」。
  /// （此前 FAB 未包 ScrollAwareAction，与首页/仓库页的滚动手势反馈不一致。）
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _gistsC().loadIfNeeded();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _gists?.dispose();
    super.dispose();
  }

  AsyncController<List<Map<String, dynamic>>> _gistsC() {
    final existing = _gists;
    if (existing != null) {
      return existing;
    }
    final controller = AsyncController<List<Map<String, dynamic>>>(
      label: 'Gist',
      isEmpty: (List<Map<String, dynamic>> value) => value.isEmpty,
      loader: () => widget.surface.domain.api.gists(perPage: 100),
    );
    _gists = controller;
    return controller;
  }

  /// 描述缺省时用文件名（GitHub 网页端也是这个行为）。
  String _titleOf(Map<String, dynamic> gist) {
    final Object? description = gist['description'];
    if (description is String && description.trim().isNotEmpty) {
      return description.trim();
    }
    final Object? files = gist['files'];
    if (files is Map<Object?, Object?> && files.isNotEmpty) {
      return '${files.keys.first}';
    }
    return _t('noDescription');
  }

  int _fileCountOf(Map<String, dynamic> gist) {
    final Object? files = gist['files'];
    return files is Map<Object?, Object?> ? files.length : 0;
  }

  Future<void> _openDetail(Map<String, dynamic> gist) async {
    final String id = ghStr(gist, 'id');
    if (id.isEmpty) {
      if (mounted) {
        OgLNotifier.of(context).info(_t('missingId'));
      }
      return;
    }
    final bool? changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => GistDetailPage(
          sharedGistId: '${gist['id']}',
          surface: widget.surface,
          gistId: id,
        ),
      ),
    );
    if (changed == true && mounted) {
      await _gistsC().load();
    }
  }

  Future<void> _create() async {
    final bool? created = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => NewGistPage(surface: widget.surface),
      ),
    );
    if (created == true && mounted) {
      OgLNotifier.of(context).info(_t('created'));
      await _gistsC().load();
    }
  }

  Future<void> _openInBrowser(Map<String, dynamic> gist) async {
    final String url = ghStr(gist, 'html_url');
    if (url.isEmpty) {
      if (mounted) {
        OgLNotifier.of(context).info(_t('noOpenLink'));
      }
      return;
    }
    await openLinkOrCopy(context, url, tag: 'Gist');
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: OgLAppBar(title: Text(_t('title'))),
      floatingActionButton: ScrollAwareAction(
        controller: _scroll,
        child: FloatingActionButton.extended(
          onPressed: _create,
          icon: const Icon(Icons.add),
          label: Text(_t('new')),
        ),
      ),
      body: AsyncView<List<Map<String, dynamic>>>(
        controller: _gistsC(),
        emptyIcon: Icons.article_outlined,
        emptyText: _t('empty'),
        emptyAction: FilledButton.tonal(
          onPressed: _create,
          child: Text(OgLI18n.instance.t('common', 'emptyActionGoCreate')),
        ),
        builder: (
          BuildContext context,
          List<Map<String, dynamic>> gists,
        ) =>
            OgLRefreshIndicator(
          onRefresh: () => _gistsC().load(),
          child: ListView.separated(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: gists.length + (gists.length >= 100 ? 1 : 0),
            separatorBuilder: (BuildContext context, int index) =>
                const Divider(height: 1),
            itemBuilder: (BuildContext context, int index) {
              if (index >= gists.length) {
                return Padding(
                  padding: const EdgeInsets.all(OgLSpace.md),
                  child: Text(
                    _t('gistsMore'),
                    style: theme.textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                );
              }
              final Map<String, dynamic> gist = gists[index];
              final bool isPublic = gist['public'] == true;
              return OgLReveal(
                delay: OgLAnim.staggerOf(context, index),
                allowBlur: index < 6,
                child: OgLListRow(
                  leading: OgLSharedElement(
                    tag: ogLSharedTagGistIcon('${gist['id']}'),
                    material: false,
                    child: const OgLTonalIcon(Icons.article_outlined),
                  ),
                  title: _titleOf(gist),
                  subtitle: '${_t('fileCount', {'count': _fileCountOf(gist)})}'
                      ' · ${ghDate(gist, 'updated_at')}',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      OgLStatusPill(
                        isPublic ? _t('public') : _t('private'),
                        tone: isPublic ? OgLTone.primary : OgLTone.neutral,
                      ),
                      IconButton(
                        icon: const Icon(OgLIcons.openExternal),
                        tooltip: _t('openInBrowser'),
                        onPressed: () => unawaited(_openInBrowser(gist)),
                      ),
                    ],
                  ),
                  onTap: () => unawaited(_openDetail(gist)),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
