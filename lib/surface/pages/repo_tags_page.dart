/// L3 展示级 · 仓库标签管理（单层平铺 / 零气泡）。
///
/// 数据来源 / Data source: `SurfaceBridge.domain.api.tags`（L2）。
/// 写操作 / Writes: `createTag` / `deleteTag`，删除前按设置二次确认。
library;

import 'package:flutter/material.dart';

import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/notifier.dart';
import '../controller/feedback/overlays.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/rows/og_l_list.dart';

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

/// 行入场错峰只给首屏前几行：其后（含翻页追加）`delay: null` = 静态上屏。
const int _kStaggerRows = 8;

class _RepoTagsPageState extends State<RepoTagsPage> {
  final List<GhTag> _items = <GhTag>[];
  bool _loading = false;
  bool _more = true;
  int _page = 1;
  Object? _error;
  bool _busy = false;

  /// 请求代次：`reset` 时自增，旧代次的响应一律丢弃。
  ///
  /// 此前 `reset: true` 在 `_loading` 为真时被直接挡掉 —— 写后刷新 / 下拉刷新
  /// 被静默丢弃，列表停在旧数据；而若简单放行，旧请求的响应又可能晚到并
  /// `addAll` 进新列表（重复条目）。
  int _rev = 0;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  /// 按名称排序（聚合后整体排，而不是只在单页内排）。
  ///
  /// `GhTag` 没有时间字段：`updated`（按更新）实际只能按名称倒序 ——
  /// 选项已如实改名为「按名称倒序」（`nameDesc`）。
  void _sortItems() {
    final bool desc = widget.surface.settings.settings.tagSort == 'nameDesc';
    _items.sort((GhTag a, GhTag b) =>
        desc ? b.name.compareTo(a.name) : a.name.compareTo(b.name));
  }

  Future<void> _load({bool reset = false}) async {
    // reset=true 是写后显式刷新：此时 _busy 正为 true，若一起拦会永不刷新（B7-B P1-5）；
    // 且在途请求不应挡住刷新 —— 用代次作废旧响应，而不是丢弃这次刷新。
    if (!reset && (_loading || _busy)) {
      return;
    }
    if (reset) {
      _rev++;
      _page = 1;
      _more = true;
      _items.clear();
      _error = null;
    }
    if (!_more) {
      return;
    }
    final int rev = _rev;
    final int pageNo = _page;
    final int perPage = widget.surface.settings.settings.tagsPerPage;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<GhTag> page = await widget.surface.domain.api.tags(
        widget.fullName,
        perPage: perPage,
        page: pageNo,
      );
      // 旧代次的响应：期间已发生 reset，不能回写到新列表，也不能清掉
      // 新代次的加载态（`_loading` 只由当前代次设置）。
      if (!mounted || rev != _rev) {
        return;
      }
      setState(() {
        _items.addAll(page);
        _sortItems();
        _more = page.length >= perPage;
        _page = pageNo + 1;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted || rev != _rev) {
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
      // 内嵌在仓库页标签里：不再套一层 AppBar；但必须仍有「新建标签」入口
      //（此前内嵌模式只有空态才有创建按钮，列表有数据后无处新建）。
      final Widget body = _buildBody(context);
      if (!widget.canWrite || _items.isEmpty) {
        return body;
      }
      return Stack(
        children: <Widget>[
          Positioned.fill(child: body),
          Positioned(
            right: OgLSpace.lg,
            bottom: OgLSpace.lg,
            child: FloatingActionButton.extended(
              onPressed: _busy ? null : () => _create(),
              icon: const Icon(OgLIcons.add),
              label: Text(_t('create')),
            ),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: OgLAppBar(
        title: Text(_t('title')),
        actions: <Widget>[
          if (widget.canWrite)
            IconButton(
              tooltip: _t('create'),
              icon: const Icon(OgLIcons.add, size: OgLIconSize.md),
              onPressed: _busy ? null : () => _create(),
            ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  /// 列表尾部占位：分页失败（已有数据时）显示「加载失败 + 重试」行；
  /// 加载下一页时显示骨架（仅在 `_loading && _more` 时）。
  Widget? _footer(BuildContext context) {
    if (_error != null && _items.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.all(OgLSpace.md),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Flexible(
              child: Text(
                _t('loadFailed'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            const SizedBox(width: OgLSpace.sm),
            TextButton(
              onPressed: _loading ? null : () => _load(),
              child: Text(OgLI18n.instance.t('common', 'retry')),
            ),
          ],
        ),
      );
    }
    if (_loading && _more) {
      return const Padding(
        padding: EdgeInsets.all(OgLSpace.lg),
        // 翻页尾骨：嵌在 ListView 行里，不再自包滚动容器、也不再加内边距。
        child: OgLAsyncSkeleton(
          rows: 2,
          showLeading: true,
          showTrailing: true,
          padding: EdgeInsets.zero,
          scrollable: false,
        ),
      );
    }
    return null;
  }

  /// 骨架 / 错误 / 空态三态走统一的淡入切换（与 `AsyncView` 同口径）；
  /// 数据态不经过它（避开 `Stack` 与无界高度打架）。档位 0 直接返回。
  ///
  /// ★ v30 批5-C（AC-20）：此前注释宣称「同状态切换淡入」但实现是三条 `if`
  ///   直返硬切（文件内 `OgLSurfaceSwitch` 计数为 0）。
  Widget _stateSwitch(BuildContext context, String state, Widget child) {
    if (!OgLAnim.enabled(context)) {
      return child;
    }
    return OgLSurfaceSwitch(
      child: KeyedSubtree(key: ValueKey<String>(state), child: child),
    );
  }

  Widget _buildBody(BuildContext context) {
    // ★ 三态统一：错误 / 空态用标准组件（与其它列表页同结构、同按钮类型、
    //   同状态切换淡入），不再自造 Center+Column（见动效审查 C2）。
    if (_error != null && _items.isEmpty) {
      return _stateSwitch(
        context,
        'error',
        OgLAsyncErrorPane(
          message: _t('loadFailed'),
          onRetry: () => _load(reset: true),
        ),
      );
    }
    if (_items.isEmpty && _loading) {
      return _stateSwitch(
        context,
        'loading',
        const Align(
          alignment: Alignment.topCenter,
          // 真实行 = OgLListRow（音调方块 40 + 等宽标题 + SHA 副标题 + 删除按钮）。
          child: OgLAsyncSkeleton(
            rows: 4,
            showLeading: true,
            showTrailing: true,
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return _stateSwitch(
        context,
        'empty',
        OgLAsyncEmptyPane(
          icon: OgLIcons.localOfferOutlined,
          text: _t('empty'),
          action: widget.canWrite
              ? FilledButton.tonal(
                  onPressed: _busy ? null : _create,
                  child: Text(_t('create')),
                )
              : null,
        ),
      );
    }
    final Widget? footer = _footer(context);
    return OgLRefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: NotificationListener<ScrollNotification>(
        onNotification: (ScrollNotification n) {
          if (n.metrics.pixels >= n.metrics.maxScrollExtent - 200 &&
              !_loading &&
              !_busy &&
              _more &&
              _error == null) {
            _load();
          }
          return false;
        },
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: _items.length + (footer == null ? 0 : 1),
          itemBuilder: (BuildContext context, int index) {
            if (index >= _items.length) {
              return footer ?? const SizedBox.shrink();
            }
            final GhTag tag = _items[index];
            return OgLReveal(
              // ★ AC-19：只有首屏前几行错峰；其后（含翻页追加）静态上屏。
              delay: index < _kStaggerRows
                  ? OgLAnim.staggerOf(context, index)
                  : null,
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
    return OgLListRow(
      leading: const OgLTonalIcon(OgLIcons.localOfferOutlined),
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

  /// 校验失败时内联提示（此前空输入静默 return，点了「创建」零反馈）。
  bool _showError = false;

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
            onChanged: (_) {
              if (_showError) {
                setState(() => _showError = false);
              }
            },
            decoration: InputDecoration(
              labelText: _t('tagName'),
              errorText: _showError ? _t('nameRequired') : null,
            ),
          ),
          const SizedBox(height: OgLSpace.md),
          TextField(
            controller: _sha,
            onChanged: (_) {
              if (_showError) {
                setState(() => _showError = false);
              }
            },
            decoration: InputDecoration(
              labelText: _t('targetSha'),
              errorText: _showError ? _t('shaRequired') : null,
            ),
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
              setState(() => _showError = true);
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
