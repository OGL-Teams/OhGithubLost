/// L3 展示级 · 仓库页「pulls」标签切片（`lib/surface/pages/repo/`）。
///
/// 由 `repo_page.dart` 拆出：只依赖 [repo_shared] 与公共层，不与其它切片互相 import。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../controller/format/gh_format.dart';
import '../../controller/state/paged_controller.dart';
import '../../surface_bridge.dart';
import '../../view/motion/animations.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_space.dart';
import '../../view/widgets/rows/og_l_md3_row.dart';
import '../pull_page.dart';
import './repo_shared.dart';

class RepoPullsTab extends StatefulWidget {
  const RepoPullsTab(
      {super.key, required this.surface, required this.fullName});

  final SurfaceBridge surface;
  final String fullName;

  @override
  State<RepoPullsTab> createState() => _RepoPullsTabState();
}

class _RepoPullsTabState extends State<RepoPullsTab> {
  String _state = 'open';
  late final PagedController<Map<String, dynamic>> _paged =
      PagedController<Map<String, dynamic>>(
    loader: _load,
    keyOf: (Map<String, dynamic> m) => ghInt(m, 'number'),
    onManualRefresh: () => widget.surface.domain.api.invalidateReadCache(),
  );
  Future<List<Map<String, dynamic>>> _load(int page) =>
      widget.surface.domain.api.pulls(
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
    super.dispose();
  }

  Future<void> _openPull(Map<String, dynamic> item) async {
    final int number = ghInt(item, 'number');
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => PullPage(
          surface: widget.surface,
          fullName: widget.fullName,
          pull: item,
          number: number,
        ),
      ),
    );
    // ★ 4A P2-5：详情页可合并/关闭/评论，返回后刷新列表（对齐 _openIssue）。
    if (mounted) {
      unawaited(_paged.refresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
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
            builder: (BuildContext context, Widget? _) =>
                repoPagedBody<Map<String, dynamic>>(
              context,
              _paged,
              (BuildContext context, Map<String, dynamic> item, int index) {
                final String login = ghLogin(item);
                return OgLMd3Row(
                  leading: OgLRepoGitAvatar(
                    login: login,
                    avatarUrl: repoAvatarUrlOfUserField(item),
                    onTap: login.trim().isEmpty
                        ? null
                        : () => unawaited(
                              repoPushUserPage(context, widget.surface, login),
                            ),
                  ),
                  title: ogLSharedNumberedTitle(
                    ghInt(item, 'number'),
                    ghStr(item, 'title'),
                  ),
                  // ★ v30 批3-B（P1-1）：标题文案走 ogLSharedNumberedTitle，
                  //   PR 详情页应用栏调用同一函数 → 飞行中不换字。
                  titleWidget: OgLSharedTitle(
                    tag: ogLSharedTagPullTitle(
                        widget.fullName, ghInt(item, 'number')),
                    child: Text(
                      ogLSharedNumberedTitle(
                        ghInt(item, 'number'),
                        ghStr(item, 'title'),
                      ),
                      style: Theme.of(context).textTheme.bodyLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  subtitle: repoT('prMeta', {
                    'author': ghLogin(item),
                    'date': ghDate(item, 'created_at')
                  }),
                  trailing: const Icon(OgLIcons.chevronRight),
                  onTap: () => _openPull(item),
                );
              },
              emptyIcon: OgLIcons.callMerge,
              emptyText:
                  _state == 'all' ? repoT('noPulls') : repoT('noPullsFiltered'),
            ),
          ),
        ),
      ],
    );
  }
}
