/// L3 展示级 · 仓库页 `meta` 段（`repo_page.dart` 的 part）。
///
/// v28.8：按方法边界机械切出；以 extension on `_RepoPageState` 访问私有成员（不含 setState/override/protected）。
part of '../repo_page.dart';

extension on _RepoPageState {
  Widget _repoMetaBar(ThemeData theme) {
    if (_lastCommitAt == null && _latestReleaseTag.isEmpty) {
      return const SizedBox.shrink();
    }
    String date(DateTime? value) =>
        value == null ? '—' : value.toIso8601String().split('T').first;
    final TextStyle? style = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final Color accent = theme.colorScheme.onSurfaceVariant;
    final String releaseText = _latestReleaseTag.isEmpty
        ? '—'
        : '$_latestReleaseTag · ${date(_latestReleaseAt)}';
    final String starsText =
        OgLI18n.instance.t('search_page', 'starsCount', args: <String, String>{
      'count': '${_repo.stars}',
    });
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: InkWell(
        onTap: () => unawaited(_openInsights()),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            OgLSpace.lg,
            OgLSpace.sm,
            OgLSpace.md,
            OgLSpace.sm,
          ),
          child: Row(
            children: <Widget>[
              OgLRepoGitAvatar(
                login: _repo.owner.login,
                avatarUrl: _repo.owner.avatarUrl,
                size: OgLIconSize.xl,
                onTap: () => unawaited(_openUser(_repo.owner.login)),
              ),
              const SizedBox(width: OgLSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(OgLIcons.commit,
                            size: OgLIconSize.xs, color: accent),
                        const SizedBox(width: OgLSpace.xxs),
                        Flexible(
                          child: Text(
                            '${repoT('commits')} ${date(_lastCommitAt)}',
                            style: style,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: OgLSpace.md),
                        Icon(OgLIcons.localOfferOutlined,
                            size: OgLIconSize.xs, color: accent),
                        const SizedBox(width: OgLSpace.xxs),
                        Flexible(
                          child: Text(
                            '${repoT('releases')} $releaseText',
                            style: style,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: OgLSpace.xxs),
                    Row(
                      children: <Widget>[
                        // 星标统计：点开「谁 star 了这个仓库」详情弹层。
                        Semantics(
                          button: true,
                          label: starsText,
                          child: InkWell(
                            borderRadius: OgLRadius.cPill,
                            onTap: () => unawaited(_showStargazers()),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: OgLSpace.sm,
                                vertical: 2,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    _starred
                                        ? OgLIcons.star
                                        : OgLIcons.starBorder,
                                    size: OgLIconSize.xs,
                                    color: _starred
                                        ? theme.colorScheme.primary
                                        : accent,
                                  ),
                                  const SizedBox(width: OgLSpace.xxs),
                                  Text(starsText, style: style),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: OgLSpace.sm),
                        Icon(OgLIcons.callSplit,
                            size: OgLIconSize.xs, color: accent),
                        const SizedBox(width: OgLSpace.xxs),
                        Text('${_repo.forks}', style: style),
                        const SizedBox(width: OgLSpace.sm),
                        Icon(OgLIcons.visibilityOutlined,
                            size: OgLIconSize.xs, color: accent),
                        const SizedBox(width: OgLSpace.xxs),
                        // ★ v28 F10：这里展示真正的关注者（subscribers_count），
                        //   而不是 GitHub 遗留的 watchers_count（= stars）。
                        Text('${_repo.subscribersCount}', style: style),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(OgLIcons.chevronRight, size: OgLIconSize.sm, color: accent),
            ],
          ),
        ),
      ),
    );
  }

  /// 打开用户主页（仓库所有者头像 / 列表作者头像共用）。

  Widget _branchBar(ThemeData theme) {
    final bool isDefault = _branch.isEmpty || _branch == _repo.defaultBranch;
    final String shown = _branch.isEmpty ? _repo.defaultBranch : _branch;
    return Semantics(
      button: true,
      label: repoT('selectBranch'),
      child: Material(
        color: theme.colorScheme.surfaceContainer,
        child: InkWell(
          onTap: _pickBranch,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: OgLSpace.lg,
              vertical: OgLSpace.sm,
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: OgLRadius.cSm,
                  ),
                  child: Icon(
                    OgLIcons.accountTreeOutlined,
                    size: OgLIconSize.sm,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: OgLSpace.sm),
                Expanded(
                  child: Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          shown.isEmpty ? repoT('defaultBranch') : shown,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isDefault) ...<Widget>[
                        const SizedBox(width: OgLSpace.sm),
                        OgLStatusPill(repoT('defaultLabel')),
                      ],
                    ],
                  ),
                ),
                Icon(
                  OgLIcons.unfoldMore,
                  size: OgLIconSize.md,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 切换分支（surface 层决策；domain 的 404 语义不变）。
  ///
  /// 为什么在这里处理路径失效：用户在 A 分支进入子目录后切到 B 分支，
  /// B 分支可能没有该子目录 —— `listDirectory` 抛 404 会顶出错误面板。
  /// 404 在这里（且只在这里）是**预期内**的探测结果：旧目录在新分支不
  /// 存在不是故障。做法：先把路径复位到根并加载根目录，再用单路径探测
  /// （[GhApi.content]，404 返回 null 而不抛）尝试恢复原目录；探测失败
  /// 就安静停在根目录，并给一次轻提示（复用既有 i18n 键，不新增）。
}
