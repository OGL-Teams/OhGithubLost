/// L3 展示级 · 仓库标签管理（单层平铺 / 零气泡）。
///
/// 数据来源 / Data source: `SurfaceBridge.domain.api.tags`（L2）。
/// 写操作 / Writes: `createTag` / `deleteTag`，删除前按设置二次确认。
library;

import 'package:flutter/material.dart';

import '../controller/error_presenter.dart';
import '../controller/notifier.dart';
import '../controller/overlays.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/theme.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/og_l_list.dart';

String _t(String key, [Map<String, String>? args]) =>
    OgLI18n.instance.t('repo_tags', key, args: args);

/// 标签列表页。
class RepoTagsPage extends StatefulWidget {
  const RepoTagsPage({
    required this.surface,
    required this.fullName,
    this.canWrite = false,
    this.embedded = false,
    super.key,
  });

  final SurfaceBridge surface;
  final String fullName;
  final bool canWrite;

  /// 内嵌在仓库页标签里：不再套一层 Scaffold + AppBar（否则多出一条带返回
  /// 箭头的「标签」标题栏，与仓库页的 TabBar 重复）。
  final bool embedded;

  @override
  State<RepoTagsPage> createState() => _RepoTagsPageState();
}

class _RepoTagsPageState extends State<RepoTagsPage> {
  final List<GhTag> _items = <GhTag>[];
  bool _loading = false;
  bool _more = true;
  int _page = 1;
  Object? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    // reset=true 是写后显式刷新：此时 _busy 正为 true，若一起拦会永不刷新（B7-B P1-5）。
    if (_loading || (!reset && _busy)) {
      return;
    }
    if (reset) {
      _page = 1;
      _more = true;
      _items.clear();
    }
    if (!_more) {
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<GhTag> page = await widget.surface.domain.api.tags(
        widget.fullName,
        perPage: widget.surface.settings.settings.tagsPerPage,
        page: _page,
      );
      if (!mounted) {
        return;
      }
      final String sort = widget.surface.settings.settings.tagSort;
      final List<GhTag> sorted = List<GhTag>.of(page);
      if (sort == 'updated') {
        sorted.sort((GhTag a, GhTag b) => b.name.compareTo(a.name));
      } else {
        sorted.sort((GhTag a, GhTag b) => a.name.compareTo(b.name));
      }
      setState(() {
        _items.addAll(sorted);
        _more = page.length >= widget.surface.settings.settings.tagsPerPage;
        _page += 1;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _create() async {
    final _TagDraft? draft = await ogLShowDialog<_TagDraft>(
      context: context,
      builder: (BuildContext dialogContext) => const _CreateTagDialog(),
    );
    if (draft == null || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.surface.domain.api.createTag(
        widget.fullName,
        name: draft.name,
        sha: draft.sha,
      );
      if (mounted) {
        await _load(reset: true);
      }
    } on Object catch (error) {
      if (mounted) {
        OgLNotifier.of(context).warning(ogLUserError(error));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _delete(GhTag tag) async {
    if (widget.surface.settings.settings.tagDeleteConfirm) {
      final bool ok = (await ogLDangerConfirm(
            context: context,
            title: _t('deleteTitle'),
            body: _t('deleteBody', <String, String>{'name': tag.name}),
            actionText: _t('delete'),
          )) ??
          false;
      if (!ok) {
        return;
      }
    }
    setState(() => _busy = true);
    try {
      await widget.surface.domain.api.deleteTag(widget.fullName, tag.name);
      if (mounted) {
        await _load(reset: true);
      }
    } on Object catch (error) {
      if (mounted) {
        OgLNotifier.of(context).warning(ogLUserError(error));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      return _buildBody(context);
    }
    return Scaffold(
      appBar: OgLAppBar(
        title: Text(_t('title')),
        actions: <Widget>[
          if (widget.canWrite)
            IconButton(
              tooltip: _t('create'),
              icon: const Icon(Icons.add, size: OgLIconSize.md),
              onPressed: _busy ? null : () => _create(),
            ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    // ★ 三态统一：错误 / 空态用标准组件（与其它列表页同结构、同按钮类型、
    //   同状态切换淡入），不再自造 Center+Column（见动效审查 C2）。
    if (_error != null && _items.isEmpty) {
      return OgLAsyncErrorPane(
        message: _t('loadFailed'),
        onRetry: () => _load(reset: true),
      );
    }
    if (_items.isEmpty && _loading) {
      return const Align(
        alignment: Alignment.topCenter,
        child: OgLAsyncSkeleton(rows: 4),
      );
    }
    if (_items.isEmpty) {
      return OgLAsyncEmptyPane(
        icon: Icons.local_offer_outlined,
        text: _t('empty'),
        action: widget.canWrite
            ? FilledButton.tonal(
                onPressed: _busy ? null : _create,
                child: Text(_t('create')),
              )
            : null,
      );
    }
    return OgLRefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: NotificationListener<ScrollNotification>(
        onNotification: (ScrollNotification n) {
          if (n.metrics.pixels >= n.metrics.maxScrollExtent - 200 &&
              !_loading &&
              _more) {
            _load();
          }
          return false;
        },
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: _items.length + (_more ? 1 : 0),
          itemBuilder: (BuildContext context, int index) {
            if (index >= _items.length) {
              return const Padding(
                padding: EdgeInsets.all(OgLSpace.lg),
                child: Center(child: OgLAsyncSkeleton(rows: 2)),
              );
            }
            final GhTag tag = _items[index];
            return OgLReveal(
              delay: OgLAnim.staggerOf(context, index),
              allowBlur: index < 6,
              child: _tagTile(context, tag),
            );
          },
        ),
      ),
    );
  }

  /// 单行标签：统一用 OgLListRow（与其它列表页同款，见动效审查 D2）。
  Widget _tagTile(BuildContext context, GhTag tag) {
    final ThemeData theme = Theme.of(context);
    return OgLListRow(
      leading: const OgLTonalIcon(Icons.local_offer_outlined),
      title: tag.name,
      subtitle: tag.sha.length > 7 ? tag.sha.substring(0, 7) : tag.sha,
      titleMono: true,
      trailing: widget.canWrite
          ? IconButton(
              tooltip: _t('delete'),
              icon: const Icon(OgLIcons.delete, size: OgLIconSize.md),
              onPressed: _busy ? null : () => _delete(tag),
            )
          : null,
    );
  }
}

/// 创建标签的输入结果。
class _TagDraft {
  const _TagDraft({required this.name, required this.sha});
  final String name;
  final String sha;
}

/// 创建弹窗：标签名 + 目标提交 SHA（Git refs 轻量标签）。
class _CreateTagDialog extends StatefulWidget {
  const _CreateTagDialog();

  @override
  State<_CreateTagDialog> createState() => _CreateTagDialogState();
}

class _CreateTagDialogState extends State<_CreateTagDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _sha = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _sha.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_t('createTitle')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            controller: _name,
            autofocus: true,
            decoration: InputDecoration(labelText: _t('tagName')),
          ),
          const SizedBox(height: OgLSpace.md),
          TextField(
            controller: _sha,
            decoration: InputDecoration(labelText: _t('targetSha')),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(OgLI18n.instance.t('common', 'cancel')),
        ),
        FilledButton(
          onPressed: () {
            final String name = _name.text.trim();
            final String sha = _sha.text.trim();
            if (name.isEmpty || sha.isEmpty) {
              return;
            }
            Navigator.of(context).pop(_TagDraft(name: name, sha: sha));
          },
          child: Text(_t('create')),
        ),
      ],
    );
  }
}
