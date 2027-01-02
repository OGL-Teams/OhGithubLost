/// L3 展示级 · 仓库页「提交」标签切片（`lib/surface/pages/repo/`）。
///
/// 由 `repo_page.dart` 拆出：只依赖 [repo_shared] 与公共层，不与其它切片互相 import。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../controller/format/gh_format.dart';
import '../../controller/state/paged_controller.dart';
import '../../surface_bridge.dart';
import '../../types.dart';
import '../../view/motion/animations.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/widgets/rows/og_l_md3_row.dart';
import '../commit_page.dart';
import './repo_shared.dart';

/// 提交列表标签。
class RepoCommitsTab extends StatefulWidget {
  /// 创建标签。
  const RepoCommitsTab({
    required this.surface,
    required this.fullName,
    required this.branch,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 仓库全名。
  final String fullName;

  /// 分支名。
  final String branch;

  @override
  State<RepoCommitsTab> createState() => _RepoCommitsTabState();
}

class _RepoCommitsTabState extends State<RepoCommitsTab> {
  late final PagedController<GhCommit> _paged = PagedController<GhCommit>(
    loader: (int page) => widget.surface.domain.api.commits(
      widget.fullName,
      branch: widget.branch,
      perPage: kRepoPageSize,
      page: page,
    ),
    cacheKey: 'commits:${widget.fullName}:${widget.branch}',
    keyOf: (GhCommit c) => c.sha,
    onManualRefresh: () => widget.surface.domain.api.invalidateReadCache(),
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _paged,
      builder: (BuildContext context, Widget? _) => repoPagedBody<GhCommit>(
        context,
        _paged,
        (BuildContext context, GhCommit commit, int index) {
          final String login = (commit.authorLogin ?? '').trim();
          return OgLMd3Row(
            leading: OgLRepoGitAvatar(
              login: login,
              avatarUrl: repoAvatarUrlOfCommit(commit),
              onTap: login.isEmpty
                  ? null
                  : () => unawaited(
                        repoPushUserPage(context, widget.surface, login),
                      ),
            ),
            title: commit.subject,
            // ★ v30 批3-B（P1-1）：共享标题文案走 ogLSharedCommitTitle，
            //   提交详情页应用栏调用同一函数 → 飞行中不换字（原来目标侧是短 SHA）。
            titleWidget: OgLSharedTitle(
              tag: ogLSharedTagCommitTitle(widget.fullName, commit.sha),
              child: Text(
                ogLSharedCommitTitle(commit.subject, ghShortSha(commit.sha)),
                style: Theme.of(context).textTheme.bodyLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            subtitle: '${ghCommitAuthor(commit)} · '
                '${commit.date?.toIso8601String().split('T').first ?? ''} · '
                '${ghShortSha(commit.sha)}',
            trailing: const Icon(OgLIcons.chevronRight),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (BuildContext context) => CommitPage(
                  surface: widget.surface,
                  fullName: widget.fullName,
                  commit: commit,
                ),
              ),
            ),
          );
        },
        emptyIcon: OgLIcons.history,
        emptyText: repoT('noCommits'),
      ),
    );
  }
}
