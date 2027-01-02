/// L3 展示级 · 仓库页「actions」标签切片（`lib/surface/pages/repo/`）。
///
/// 由 `repo_page.dart` 拆出：只依赖 [repo_shared] 与公共层，不与其它切片互相 import。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../controller/feedback/notifier.dart';
import '../../controller/format/gh_format.dart';
import '../../controller/state/paged_controller.dart';
import '../../surface_bridge.dart';
import '../../view/async/async_view.dart';
import '../../view/motion/animations.dart';
import '../../view/theme.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_space.dart';
import '../../view/widgets/rows/og_l_md3_row.dart';
import '../action_run_page.dart';
import '../workflow_dispatch_page.dart';
import './repo_shared.dart';

class RepoActionsTab extends StatefulWidget {
  const RepoActionsTab({
    required this.surface,
    required this.fullName,
    required this.branch,
    required this.canWrite,
    super.key,
  });

  final SurfaceBridge surface;
  final String fullName;
  final String branch;

  /// 是否可写（只有 push 权限者才显示「手动触发」）。
  final bool canWrite;

  @override
  State<RepoActionsTab> createState() => _RepoActionsTabState();
}

class _RepoActionsTabState extends State<RepoActionsTab> {
  String _filter = 'all';
  late final PagedController<Map<String, dynamic>> _paged =
      PagedController<Map<String, dynamic>>(
    loader: _load,
    keyOf: (Map<String, dynamic> m) => ghInt(m, 'id'),
    cacheKey: 'actions:${widget.fullName}:${widget.branch}',
    // 同上：与 per_page 对齐，避免第一页即判 done。
    pageSize: kRepoHeavyPageSize,
    onManualRefresh: () => widget.surface.domain.api.invalidateReadCache(),
  );

  Future<List<Map<String, dynamic>>> _load(int page) =>
      widget.surface.domain.api.workflowRuns(
        widget.fullName,
        branch: widget.branch,
        perPage: kRepoHeavyPageSize,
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
    super.dispose();
  }

  Future<void> _dispatch() async {
    final bool? triggered = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => WorkflowDispatchPage(
          surface: widget.surface,
          fullName: widget.fullName,
          defaultBranch: widget.branch,
        ),
      ),
    );
    if (triggered == true && mounted) {
      OgLNotifier.of(context).info(repoT('workflowTriggered'));
      await _paged.refresh();
    }
  }

  bool _matches(Map<String, dynamic> run) {
    if (_filter == 'all') {
      return true;
    }
    final String status = ghStr(run, 'status');
    final String conclusion = ghStr(run, 'conclusion');
    switch (_filter) {
      case 'running':
        return status != 'completed';
      case 'success':
        return conclusion == 'success';
      case 'failure':
        return conclusion == 'failure' || conclusion == 'timed_out';
      default:
        return true;
    }
  }

  IconData _iconFor(String status, String conclusion) {
    if (status != 'completed') {
      return OgLIcons.sync;
    }
    switch (conclusion) {
      case 'success':
        return OgLIcons.checkCircle;
      case 'failure':
      case 'timed_out':
        return OgLIcons.error;
      case 'cancelled':
      case 'skipped':
        return OgLIcons.cancel;
      default:
        return OgLIcons.helpOutline;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _paged,
      builder: (BuildContext context, Widget? _) {
        final List<Map<String, dynamic>> shown =
            _paged.items.where(_matches).toList();
        return Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  OgLSpace.md, OgLSpace.sm, OgLSpace.md, OgLSpace.xxs),
              child: Row(
                children: <Widget>[
                  if (widget.canWrite) ...<Widget>[
                    FilledButton.tonal(
                        onPressed: _dispatch,
                        child: Text(repoT('manualTrigger'))),
                    const SizedBox(width: OgLSpace.md),
                  ],
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          for (final MapEntry<String, String> entry
                              in <String, String>{
                            'all': repoT('all'),
                            'running': repoT('runInProgress'),
                            'success': repoT('runSuccess'),
                            'failure': repoT('runFailed'),
                          }.entries)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(
                                  end: OgLSpace.sm),
                              child: ChoiceChip(
                                label: Text(entry.value),
                                selected: _filter == entry.key,
                                onSelected: (bool on) {
                                  if (on) {
                                    setState(() => _filter = entry.key);
                                  }
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: shown.isEmpty && _paged.items.isNotEmpty
                  ? OgLAsyncEmptyPane(
                      icon: OgLIcons.filterAltOffOutlined,
                      text: repoT('noRunsFiltered'),
                    )
                  : repoPagedBody<Map<String, dynamic>>(
                      context,
                      _paged,
                      (BuildContext context, Map<String, dynamic> run,
                          int index) {
                        final String status = ghStr(run, 'status');
                        final String conclusion = ghStr(run, 'conclusion');
                        return OgLMd3Row(
                          leading: Icon(
                            _iconFor(status, conclusion),
                            color: conclusion == 'success'
                                ? (Theme.of(context)
                                        .extension<OgLSemanticColors>()
                                        ?.success ??
                                    Theme.of(context).colorScheme.primary)
                                : conclusion == 'failure' ||
                                        conclusion == 'timed_out'
                                    ? Theme.of(context).colorScheme.error
                                    : Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                          ),
                          title: ogLSharedRunTitle(
                            ghStr(run, 'display_title'),
                            ghStr(run, 'name'),
                          ),
                          // ★ v30 批3-B（P1-1）：共享标题文案走 ogLSharedRunTitle，
                          //   运行详情页应用栏调用同一函数 → 飞行中不换字
                          //   （原来目标侧只显示 `#N`，运行编号改到页面正文里）。
                          titleWidget: OgLSharedTitle(
                            tag: ogLSharedTagRunTitle(
                                widget.fullName, ghInt(run, 'id')),
                            child: Text(
                              ogLSharedRunTitle(
                                ghStr(run, 'display_title'),
                                ghStr(run, 'name'),
                              ),
                              style: Theme.of(context).textTheme.bodyLarge,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          subtitle:
                              '${ghStr(run, 'name')} · ${ghStr(run, 'event')} · '
                              '${status.isEmpty ? '—' : status}'
                              '${conclusion.isEmpty ? '' : ' / $conclusion'}',
                          trailing: const Icon(OgLIcons.chevronRight),
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (BuildContext context) => ActionRunPage(
                                surface: widget.surface,
                                fullName: widget.fullName,
                                run: run,
                              ),
                            ),
                          ),
                        );
                      },
                      emptyIcon: OgLIcons.playCircleOutline,
                      emptyText: repoT('noWorkflowRuns'),
                      items: shown,
                    ),
            ),
          ],
        );
      },
    );
  }
}
