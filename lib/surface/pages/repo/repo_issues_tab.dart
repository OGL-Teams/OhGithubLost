/// L3 展示级 · 仓库页「issues」标签切片（`lib/surface/pages/repo/`）。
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
import '../../surface_bridge.dart';
import '../../view/motion/animations.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_space.dart';
import '../../view/widgets/actions/scroll_aware_action.dart';
import '../../view/widgets/rows/og_l_md3_row.dart';
import '../issue_page.dart';
import '../new_issue_page.dart';
import './repo_shared.dart';

class RepoIssuesTab extends StatefulWidget {
  const RepoIssuesTab({
    super.key,
    required this.surface,
    required this.fullName,
    required this.canWrite,
  });

  final SurfaceBridge surface;
  final String fullName;

  /// 关闭 / 重开 issue 需要 triage 以上权限；`permissions` 只有 push/admin，
  /// 按 canWrite 保守收敛（无权限访客不再看到"点了就 403"的按钮）。
  final bool canWrite;

  @override
  State<RepoIssuesTab> createState() => _RepoIssuesTabState();
}

class _RepoIssuesTabState extends State<RepoIssuesTab> {
  String _state = 'open';

  /// 写操作防重入（close/lock 等；4-2 反馈闭环）。
  bool _busy = false;

  /// 列表滚动位置：`ScrollAwareAction` 读它判定「收边 / 弹回 / 近底部」。
  final ScrollController _scroll = ScrollController();
  late final PagedController<Map<String, dynamic>> _paged =
      PagedController<Map<String, dynamic>>(
    loader: _load,
    // 去重键：翻页期间有新提交会整体位移 → 不传 keyOf 会出现重复行，
    // 且重复行会撞出两个同 tag 的 Hero（debug 断言崩）。
    keyOf: (Map<String, dynamic> m) => ghInt(m, 'number'),
    onManualRefresh: () => widget.surface.domain.api.invalidateReadCache(),
  );
  Future<List<Map<String, dynamic>>> _load(int page) =>
      widget.surface.domain.api.issues(
        widget.fullName,
        state: _state,
        perPage: kRepoPageSize,
        page: page,
      );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => unawaited(_paged.refresh()));
  }

  @override
  void dispose() {
    _paged.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!widget.canWrite) {
      OgLNotifier.of(context).warning(repoT('noWritePerm'));
      return;
    }
    final bool? created = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => NewIssuePage(
          surface: widget.surface,
          fullName: widget.fullName,
        ),
      ),
    );
    if (created == true && mounted) {
      OgLNotifier.of(context).info(repoT('issueCreated'));
      await _paged.refresh();
    }
  }

  Future<void> _close(int number) async {
    if (_busy) {
      return;
    }
    final bool? confirmed = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(repoT('closeIssue', {'number': number})),
        content: Text(repoT('closeIssueHint')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(repoT('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(repoT('close')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.surface.domain.api
          .updateIssue(widget.fullName, number, state: 'closed');
      OgLAppLog.instance.result('议题', repoT('issueClosed'), '#$number');
      // 关闭议题成功确认（依赖 4-1 的 success 语气 SnackBar）。
      if (mounted) {
        OgLNotifier.of(context).success(repoT('issueClosed'));
      }
      await _paged.refresh();
    } catch (error) {
      if (mounted) {
        OgLNotifier.of(context)
            .warning(repoT('closeFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _openIssue(Map<String, dynamic> item) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => IssuePage(
          surface: widget.surface,
          fullName: widget.fullName,
          issue: item,
          sharedTitleKey: '${widget.fullName}#${ghInt(item, 'number')}',
        ),
      ),
    );
    // 详情页可关闭/重开/改标题/改标签/评论：返回后刷新列表（否则状态陈旧）。
    if (mounted) {
      unawaited(_paged.refresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      // 「新建议题」悬浮按钮：下滑收边、上滑弹回，近底部收起（不挡列表尾部）。
      // ★ 4批A P1-3：无写权限不给「新建议题」入口。
      floatingActionButton: widget.canWrite
          ? ScrollAwareAction(
              controller: _scroll,
              child: FloatingActionButton.extended(
                onPressed: _create,
                icon: const Icon(OgLIcons.add),
                label: Text(repoT('newIssue')),
              ),
            )
          : null,
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg, OgLSpace.md, OgLSpace.lg, OgLSpace.xxs),
            child: SegmentedButton<String>(
              expandedInsets: EdgeInsets.zero,
              segments: <ButtonSegment<String>>[
                ButtonSegment<String>(
                    value: 'open', label: Text(repoT('openState'))),
                ButtonSegment<String>(
                    value: 'closed', label: Text(repoT('issueClosed'))),
                ButtonSegment<String>(value: 'all', label: Text(repoT('all'))),
              ],
              selected: <String>{_state},
              showSelectedIcon: false,
              onSelectionChanged: (Set<String> selection) {
                if (selection.isNotEmpty && selection.first != _state) {
                  setState(() => _state = selection.first);
                  unawaited(_paged.refresh());
                }
              },
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: _paged,
              builder: (BuildContext context, Widget? _) {
                // ★ 1批A P1-1：GitHub issues 端点同时返回 PR；在**显示层**
                //   过滤（而不是 API 内过滤），否则返回数 < perPage 会让
                //   PagedController 误判已到底、截断后续页。
                final List<Map<String, dynamic>> visible = _paged.items
                    .where((Map<String, dynamic> m) =>
                        !m.containsKey('pull_request'))
                    .toList();
                if (visible.isEmpty &&
                    !_paged.done &&
                    !_paged.loading &&
                    _paged.error == null) {
                  WidgetsBinding.instance.addPostFrameCallback(
                      (_) => unawaited(_paged.loadMore()));
                }
                return repoPagedBody<Map<String, dynamic>>(
                  context,
                  _paged,
                  (BuildContext context, Map<String, dynamic> item, int index) {
                    final int number = ghInt(item, 'number');
                    final String login = ghLogin(item);
                    return OgLMd3Row(
                      leading: OgLRepoGitAvatar(
                        login: login,
                        avatarUrl: repoAvatarUrlOfUserField(item),
                        onTap: login.trim().isEmpty
                            ? null
                            : () => unawaited(repoPushUserPage(
                                  context,
                                  widget.surface,
                                  login,
                                )),
                      ),
                      title:
                          ogLSharedNumberedTitle(number, ghStr(item, 'title')),
                      // ★ 标题 → 议题详情应用栏共享元素（跨页组件变形）。
                      //   v30 批3-B（P1-1）：标题文案改走 ogLSharedNumberedTitle，
                      //   详情页应用栏调用同一函数 → 飞行中不换字。
                      titleWidget: OgLSharedTitle(
                        tag: ogLSharedTagIssueTitle(widget.fullName, number),
                        child: Text(
                          ogLSharedNumberedTitle(number, ghStr(item, 'title')),
                          style: Theme.of(context).textTheme.bodyLarge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      subtitle: repoT('issueMeta', <String, Object?>{
                        'author': ghLogin(item),
                        'comments': ghInt(item, 'comments'),
                        'date': ghDate(item, 'created_at')
                      }),
                      trailing:
                          ghStr(item, 'state') == 'open' && widget.canWrite
                              ? IconButton(
                                  icon: const Icon(OgLIcons.taskAlt),
                                  tooltip: repoT('close'),
                                  onPressed: () => _close(number),
                                )
                              : const Icon(OgLIcons.chevronRight),
                      onTap: () => unawaited(_openIssue(item)),
                    );
                  },
                  emptyIcon: OgLIcons.taskAlt,
                  emptyText: _state == 'all'
                      ? repoT('noIssues')
                      : repoT('noIssuesFiltered'),
                  controller: _scroll,
                  emptyAction: widget.canWrite
                      ? FilledButton.tonal(
                          onPressed: _create, child: Text(repoT('newIssue')))
                      : null,
                  items: visible,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
