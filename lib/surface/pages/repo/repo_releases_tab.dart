/// L3 展示级 · 仓库页「releases」标签切片（`lib/surface/pages/repo/`）。
///
/// 由 `repo_page.dart` 拆出：只依赖 [repo_shared] 与公共层，不与其它切片互相 import。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../controller/feedback/notifier.dart';
import '../../controller/state/paged_controller.dart';
import '../../core/i18n/og_l_i18n.dart';
import '../../surface_bridge.dart';
import '../../types.dart';
import '../../view/async/async_view.dart';
import '../../view/motion/animations.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_radius.dart';
import '../../view/tokens/og_l_space.dart';
import '../../view/widgets/actions/scroll_aware_action.dart';
import '../../view/widgets/rows/og_l_md3_row.dart';
import '../new_release_page.dart';
import '../release_detail_page.dart';
import './repo_shared.dart';

class RepoReleasesTab extends StatefulWidget {
  const RepoReleasesTab({
    required this.surface,
    required this.fullName,
    required this.branch,
    required this.canWrite,
    super.key,
  });
  final SurfaceBridge surface;
  final String fullName;
  final String branch;

  /// 是否有写权限（R3：无 push 权限则不给"新建发布"入口）。
  final bool canWrite;
  @override
  State<RepoReleasesTab> createState() => _RepoReleasesTabState();
}

class _RepoReleasesTabState extends State<RepoReleasesTab> {
  late final PagedController<GhRelease> _paged = PagedController<GhRelease>(
    loader: (int page) async {
      final List<GhRelease> list = await widget.surface.domain.api.releases(
        widget.fullName,
        perPage: kRepoHeavyPageSize,
        page: page,
      );
      // 严格从新到旧：publishedAt 优先，草稿回落到 createdAt。
      list.sort((GhRelease a, GhRelease b) {
        final DateTime da = a.publishedAt ??
            a.createdAt ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final DateTime db = b.publishedAt ??
            b.createdAt ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return db.compareTo(da);
      });
      return list;
    },
    keyOf: (GhRelease r) => r.tagName,
    // ★ audit15 b1c #2：快照键必须含分支维度 —— 此前只有 `releases:fullName`，
    //   而 RepoPage 切分支时会重建本标签（key 含 branchKey），新分支首屏就会
    //   命中旧分支 6s 内写下的快照，发布列表 6s 内显示的是旧分支的数据。
    //   口径对齐 commits / actions 的 `:${widget.branch}`。
    cacheKey: 'releases:${widget.fullName}:${widget.branch}',
    // 必须与 loader 的 per_page 一致：否则 done 判定（list.length < pageSize）
    // 会在第一页就成立（10 < 30），列表被截断到 10 条且永远不出「加载更多」。
    pageSize: kRepoHeavyPageSize,
    onManualRefresh: () => widget.surface.domain.api.invalidateReadCache(),
  );

  /// 列表滚动位置：`ScrollAwareAction` 读它判定「收边 / 弹回 / 近底部」。
  final ScrollController _scroll = ScrollController();

  /// 版本搜索（按 tag / 标题过滤，客户端筛选，不影响分页）。
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => unawaited(_paged.refresh()));
  }

  @override
  void dispose() {
    _search.dispose();
    _paged.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final GhRelease? created = await Navigator.of(context).push<GhRelease>(
      MaterialPageRoute<GhRelease>(
        builder: (BuildContext context) => NewReleasePage(
          surface: widget.surface,
          fullName: widget.fullName,
          defaultBranch: widget.branch,
        ),
      ),
    );
    if (created != null && mounted) {
      OgLNotifier.of(context)
          .success(repoT('releaseCreated', {'tag': created.tagName}));
      await _paged.refresh();
    }
  }

  Future<void> _openDetail(GhRelease release) async {
    final bool? changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => ReleaseDetailPage(
          surface: widget.surface,
          fullName: widget.fullName,
          release: release,
        ),
      ),
    );
    if (changed == true && mounted) {
      await _paged.refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      // 「新建 Release」悬浮按钮：下滑收边、上滑弹回，近底部收起。
      floatingActionButton: widget.canWrite
          ? ScrollAwareAction(
              controller: _scroll,
              child: FloatingActionButton.extended(
                onPressed: _create,
                icon: const Icon(OgLIcons.add),
                label: Text(repoT('newRelease')),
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
                final List<GhRelease> filtered = _query.isEmpty
                    ? _paged.items
                    : _paged.items
                        .where((GhRelease r) =>
                            r.tagName.toLowerCase().contains(_query) ||
                            (r.name ?? '').toLowerCase().contains(_query))
                        .toList();
                if (filtered.isEmpty && _query.isNotEmpty) {
                  return OgLAsyncEmptyPane(
                    icon: OgLIcons.searchOff,
                    text: repoT('noMatchingEntries'),
                  );
                }
                return repoPagedBody<GhRelease>(
                  context,
                  _paged,
                  (BuildContext context, GhRelease release, int index) {
                    final List<String> marks = <String>[
                      if (release.isDraft) repoT('draft'),
                      if (release.isPrerelease) repoT('prerelease'),
                    ];
                    // ★ v30 批3-B（P1-1）：共享标题文案走 ogLSharedReleaseTitle，
                    //   发布详情页应用栏调用同一函数 → 飞行中不换字。
                    final String relTitle =
                        ogLSharedReleaseTitle(release.tagName, release.name);
                    return OgLMd3Row(
                      leading: const Icon(OgLIcons.newReleasesOutlined),
                      title: relTitle,
                      titleWidget: OgLSharedTitle(
                        tag: ogLSharedTagReleaseTitle(
                            widget.fullName, release.tagName),
                        child: Text(
                          relTitle,
                          style: Theme.of(context).textTheme.bodyLarge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      subtitle: <String>[
                        if (release.publishedAt != null)
                          repoT('releasePublishedAt', {
                            'date': release.publishedAt!
                                .toIso8601String()
                                .split('T')
                                .first,
                          }),
                        if (marks.isNotEmpty) marks.join(' / '),
                        repoT('releaseAssetsCount',
                            {'count': release.assets.length}),
                      ].join(' · '),
                      trailing: const Icon(OgLIcons.chevronRight),
                      onTap: () => unawaited(_openDetail(release)),
                    );
                  },
                  emptyIcon: OgLIcons.newReleasesOutlined,
                  emptyText: repoT('noReleases'),
                  controller: _scroll,
                  emptyAction: widget.canWrite
                      ? FilledButton.tonal(
                          onPressed: _create,
                          child: Text(repoT('newRelease')),
                        )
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
