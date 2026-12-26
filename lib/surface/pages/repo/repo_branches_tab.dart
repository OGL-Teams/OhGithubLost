/// L3 展示级 · 仓库页「branches」标签切片（`lib/surface/pages/repo/`）。
///
/// 由 `repo_page.dart` 拆出：只依赖 [repo_shared] 与公共层，不与其它切片互相 import。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../controller/feedback/error_presenter.dart';
import '../../controller/feedback/notifier.dart';
import '../../controller/feedback/overlays.dart';
import '../../controller/format/gh_format.dart';
import '../../controller/notice_center.dart';
import '../../controller/state/paged_controller.dart';
import '../../core/i18n/og_l_i18n.dart';
import '../../surface_bridge.dart';
import '../../types.dart';
import '../../view/async/async_view.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_radius.dart';
import '../../view/tokens/og_l_space.dart';
import '../../view/widgets/actions/scroll_aware_action.dart';
import '../../view/widgets/rows/og_l_md3_row.dart';
import './repo_shared.dart';

class RepoBranchesTab extends StatefulWidget {
  const RepoBranchesTab({
    super.key,
    required this.surface,
    required this.fullName,
    required this.defaultBranch,
    required this.onBranchChanged,
    required this.onBranchDeleted,
    required this.canWrite,
  });
  final SurfaceBridge surface;
  final String fullName;
  final String defaultBranch;

  /// 分支重命名/创建成功（父页据此更新当前浏览分支，避免继续用旧名 404）。
  final void Function(String oldName, String newName) onBranchChanged;

  /// 分支被删除成功（父页据此切回默认分支）。
  final void Function(String deletedName) onBranchDeleted;

  /// 是否有写权限（R3：无 push 权限则不给"新建 / 重命名 / 删除分支"入口）。
  final bool canWrite;
  @override
  State<RepoBranchesTab> createState() => _RepoBranchesTabState();
}

class _RepoBranchesTabState extends State<RepoBranchesTab> {
  late final PagedController<GhBranch> _paged = PagedController<GhBranch>(
    loader: (int page) => widget.surface.domain.api.branches(
      widget.fullName,
      perPage: kRepoPageSize,
      page: page,
    ),
    cacheKey: 'branches:${widget.fullName}',
    keyOf: (GhBranch b) => b.name,
    onManualRefresh: () => widget.surface.domain.api.invalidateReadCache(),
  );
  final TextEditingController _createName = TextEditingController();
  final TextEditingController _renameName = TextEditingController();
  final TextEditingController _search = TextEditingController();
  String _query = '';

  /// 列表滚动位置：`ScrollAwareAction` 读它判定「收边 / 弹回 / 近底部」。
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => unawaited(_paged.refresh()));
  }

  @override
  void dispose() {
    _paged.dispose();
    _createName.dispose();
    _renameName.dispose();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!widget.canWrite) {
      OgLNotifier.of(context).warning(repoT('noWritePerm'));
      return;
    }
    _createName.clear();
    final String? input = await ogLShowDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(repoT('newBranch')),
        content: TextField(
          controller: _createName,
          autofocus: true,
          decoration: InputDecoration(
            labelText: repoT('branchName'),
            hintText: 'feature/xxx',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(repoT('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(_createName.text),
            child: Text(repoT('create')),
          ),
        ],
      ),
    );
    final String trimmed = input?.trim() ?? '';
    if (trimmed.isEmpty || !mounted) {
      return;
    }
    try {
      await widget.surface.domain.api.createBranch(
        widget.fullName,
        name: trimmed,
        fromBranch: widget.defaultBranch,
      );
      OgLAppLog.instance
          .result(repoT('branches'), repoT('branchCreated'), trimmed);
      await _paged.refresh();
      if (!mounted) {
        return;
      }
      widget.onBranchChanged('', trimmed);
    } catch (error) {
      if (mounted) {
        OgLNotifier.of(context).warning(
            repoT('branchCreateFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  Future<void> _rename(GhBranch branch) async {
    if (!widget.canWrite) {
      OgLNotifier.of(context).warning(repoT('noWritePerm'));
      return;
    }
    _renameName.text = branch.name;
    final String? input = await ogLShowDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(repoT('renameBranch')),
        content: TextField(
          controller: _renameName,
          autofocus: true,
          decoration: InputDecoration(labelText: repoT('newName')),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(repoT('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(_renameName.text),
            child: Text(repoT('rename')),
          ),
        ],
      ),
    );
    final String trimmed = input?.trim() ?? '';
    if (trimmed.isEmpty || trimmed == branch.name || !mounted) {
      return;
    }
    try {
      await widget.surface.domain.api
          .renameBranch(widget.fullName, branch.name, trimmed);
      OgLAppLog.instance.result(repoT('branches'), repoT('branchRenamed'),
          '${branch.name} → $trimmed');
      await _paged.refresh();
      if (!mounted) {
        return;
      }
      widget.onBranchChanged(branch.name, trimmed);
      OgLNotifier.of(context).success(repoT('branchRenamed'));
    } catch (error) {
      if (mounted) {
        OgLNotifier.of(context).warning(
            repoT('branchRenameFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  Future<void> _delete(GhBranch branch) async {
    if (!widget.canWrite) {
      OgLNotifier.of(context).warning(repoT('noWritePerm'));
      return;
    }
    final bool? confirmed = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(repoT('deleteBranchTitle')),
        content: Text(repoT('deleteBranchDesc', {'name': branch.name})),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(repoT('cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(repoT('delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    try {
      await widget.surface.domain.api
          .deleteBranch(widget.fullName, branch.name);
      OgLAppLog.instance
          .result(repoT('branches'), repoT('branchDeleted'), branch.name);
      await _paged.refresh();
      if (!mounted) {
        return;
      }
      widget.onBranchDeleted(branch.name);
      OgLNotifier.of(context).success(repoT('branchDeleted'));
    } catch (error) {
      if (mounted) {
        OgLNotifier.of(context).warning(
            repoT('branchDeleteFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      // 「新建分支」悬浮按钮：下滑收边、上滑弹回，近底部收起。
      floatingActionButton: widget.canWrite
          ? ScrollAwareAction(
              controller: _scroll,
              child: FloatingActionButton.extended(
                onPressed: _create,
                icon: const Icon(OgLIcons.add),
                label: Text(repoT('newBranch')),
              ),
            )
          : null,
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg, OgLSpace.sm, OgLSpace.lg, OgLSpace.xxs),
            child: TextField(
              controller: _search,
              onChanged: (String value) =>
                  setState(() => _query = value.trim().toLowerCase()),
              style: Theme.of(context).textTheme.bodyMedium,
              decoration: InputDecoration(
                hintText: OgLI18n.instance.t('shell', 'search'),
                prefixIcon: const Icon(OgLIcons.search, size: OgLIconSize.sm),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(OgLIcons.close, size: OgLIconSize.md),
                        tooltip: OgLI18n.instance.t('common', 'close'),
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                      ),
              ),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: _paged,
              builder: (BuildContext context, Widget? _) {
                final List<GhBranch> filtered = _query.isEmpty
                    ? _paged.items
                    : _paged.items
                        .where((GhBranch b) =>
                            b.name.toLowerCase().contains(_query))
                        .toList();
                if (filtered.isEmpty && _query.isNotEmpty) {
                  return OgLAsyncEmptyPane(
                    icon: OgLIcons.searchOff,
                    text: repoT('noMatchingBranch'),
                  );
                }
                return repoPagedBody<GhBranch>(
                  context,
                  _paged,
                  (BuildContext context, GhBranch branch, int index) {
                    final bool isDefault = branch.name == widget.defaultBranch;
                    return OgLMd3Row(
                      leading: Icon(
                        branch.isProtected
                            ? OgLIcons.lockOutline
                            : OgLIcons.accountTreeOutlined,
                      ),
                      title: branch.name,
                      subtitle: '${ghShortSha(branch.sha)}'
                          '${isDefault ? repoT('defaultBranchTag') : ''}'
                          '${branch.isProtected ? repoT('protectedTag') : ''}',
                      // ★ 4A P1-1：R3 只读用户不显示写入口菜单（与 FAB/空态一致）。
                      trailing: widget.canWrite
                          ? OgLRepoMenuAction(
                              items: <Md3MenuItem>[
                                (
                                  label: repoT('rename'),
                                  onSelected: isDefault
                                      ? null
                                      : () => unawaited(_rename(branch)),
                                ),
                                (
                                  label: repoT('delete'),
                                  onSelected: isDefault
                                      ? null
                                      : () => unawaited(_delete(branch)),
                                ),
                              ],
                            )
                          : const Icon(OgLIcons.chevronRight),
                    );
                  },
                  emptyIcon: OgLIcons.accountTreeOutlined,
                  emptyText: repoT('noBranches'),
                  controller: _scroll,
                  emptyAction: widget.canWrite
                      ? FilledButton.tonal(
                          onPressed: _create, child: Text(repoT('newBranch')))
                      : null,
                  items: filtered,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
