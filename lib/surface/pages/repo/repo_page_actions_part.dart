/// L3 展示级 · 仓库页 `actions` 段（`repo_page.dart` 的 part）。
///
/// 按方法边界机械切出；以 extension on `_RepoPageState` 保留对私有成员的访问。
part of '../repo_page.dart';

extension on _RepoPageState {
  Future<void> _toggleStar() async {
    if (_starBusy) {
      return;
    }
    _starGeneration++;
    setState(() => _starBusy = true);
    final bool target = !_starred;
    try {
      await widget.surface.domain.api.setStarred(_full, target);
      OgLAppLog.instance
          .result('仓库', target ? repoT('starred') : repoT('unstarred'), _full);
      ogLStarChanged();
      if (mounted) {
        setState(() => _starred = target);
        _notifier.success(target ? repoT('starred') : repoT('unstarred'));
      }
    } catch (error) {
      // 页面可能已在请求返回前退出（星标后立刻返回列表是高频操作）：
      // 在已 dispose 的 State 上弹通知会抛异常。
      if (mounted) {
        _notifier
            .warning(repoT('actionFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _starBusy = false);
      }
    }
  }

  /// 下载仓库归档（ZIP）。
  ///
  /// 归档地址是 `https://github.com/{o}/{r}/archive/refs/heads/{branch}.zip`
  /// （302 → codeload）。是否走加速由 `OgLAccelScope.repoArchive`（**默认关**）
  /// 决定；命中就只给 `前缀 + 归档地址` 这一项，**没有降级、没有兜底**。
  ///
  /// 私有仓库的归档必须带令牌（归档端点没有签名机制）：与 raw 族同规则，
  /// 只有用户已知情接受「令牌会交给第三方通道」才放行，且命中加速时**不再
  /// 带认证头**的语义与 `planRepoFileDownload` 一致 —— 私有 + 加速仍带令牌
  /// （代理会原样转发 Authorization），不加速则直连同地址 + 令牌。

  Future<void> _downloadZip() async {
    final OgLSettings current = widget.surface.settings.settings;
    final String zipUrl = 'https://github.com/$_full/archive/refs/heads/'
        '${Uri.encodeComponent(_branch)}.zip';
    final List<String> candidates = ogLAccelCandidates(
      url: zipUrl,
      prefixes: current.accelPrefixesFor(OgLAccelScope.repoArchive),
      // 归档体积大：bytes 置 null = 按「值得加速」处理（阈值判定见 download_proxy）。
      family: OgLAccelFamily.raw,
      repoPrivate: _repo.isPrivate,
      privateAccelAccepted: current.accelPrivateRepoAccepted,
    );
    final Map<String, String> headers = _repo.isPrivate
        ? await widget.surface.downloadAuthHeaders()
        : const <String, String>{};
    // TOKEN-EXIT-01: 加速时令牌经第三方通道，与其它下载入口同一道门禁
    // （B4-A-02/B4-B-02：此前本入口是唯一漏网处）。直连 github.com 域
    // （无加速或不带令牌）不会触发弹窗。
    if (!mounted) {
      return;
    }
    final bool allowed = await ogLGuardTokenExitDownload(
      context,
      url: candidates.first,
      headers: headers,
      targetSummary: '${_full.split('/').last}-$_branch.zip',
    );
    if (!allowed) {
      if (mounted) {
        _notifier.warning(repoT('tokenExitCancelled', <String, Object?>{
          'host': Uri.tryParse(candidates.first)?.host ?? candidates.first,
        }));
      }
      return;
    }
    try {
      await widget.surface.domain.downloads.enqueue(
        url: candidates.first,
        fallbackUrls: candidates.skip(1).toList(),
        headers: headers,
        fileName: '${_full.split('/').last}-$_branch.zip',
        category: IxDownloadCategory.repo,
        connections: widget.surface.settings.settings.downloadConnections,
      );
      if (!mounted) {
        return;
      }
      OgLDownloadNotice.instance.show(context, widget.surface,
          message: repoT('downloadQueuedZip', {'branch': _branch}));
    } catch (error) {
      if (mounted) {
        _notifier.warning(
            repoT('downloadFailedZip', {'error': ogLUserError(error)}));
      }
    }
  }

  /// 仓库内搜索：跳到搜索结果页，模式=代码（0 仓库 / 1 代码）。
  ///
  /// 预填 `repo:<fullName> ` 前缀？不预填——GitHub 代码搜索支持限定词，
  /// 但用户更常搜的是**全站**内容；仓库内搜索用 `repo:` 限定词由用户自填，
  /// 搜索页的 hintText 已说明。这里只负责把入口递出去。

  Future<void> _openSearch() async {
    if (!mounted) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => SearchResultsPage(
          surface: widget.surface,
          query: '',
          mode: 1,
          repoScope: _full,
        ),
      ),
    );
  }

  Future<void> _fork() async {
    if (_forkBusy) {
      return;
    }
    // ★ 前置校验：GitHub 不允许 fork 自己的仓库（返回 422，且此前错误被
    //   静默吞掉，用户看到"没反应"）。这里先判断 owner 是否当前账号。
    final String owner = _full.split('/').first;
    final String me;
    try {
      me = (await widget.surface.domain.api.currentUser()).login;
    } catch (error) {
      if (mounted) {
        _notifier.warning(repoT('forkFailed', {'error': ogLUserError(error)}));
      }
      return;
    }
    if (!mounted) {
      return;
    }
    if (me.toLowerCase() == owner.toLowerCase()) {
      _notifier.warning(repoT('forkSelfNotAllowed'));
      return;
    }
    // ★ 弹窗带参数（和新建仓库一样）：目标名称 + 是否只复刻默认分支。
    final TextEditingController nameCtl = TextEditingController(
      text: _full.split('/').last,
    );
    bool defaultBranchOnly = false;
    final bool? confirmed = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext dialogContext, StateSetter setDialogState) =>
            AlertDialog(
          title: Text(repoT('forkTitle')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(repoT('forkDesc', {'full': _full})),
              const SizedBox(height: OgLSpace.md),
              TextField(
                controller: nameCtl,
                decoration: InputDecoration(
                  labelText: repoT('forkName'),
                  prefixIcon: const Icon(OgLIcons.driveFileRenameOutline),
                ),
              ),
              const SizedBox(height: OgLSpace.sm),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  repoT('forkDefaultBranchOnly'),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                value: defaultBranchOnly,
                onChanged: (bool v) =>
                    setDialogState(() => defaultBranchOnly = v),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(repoT('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(repoT('fork')),
            ),
          ],
        ),
      ),
    );
    final String targetName = nameCtl.text.trim();
    nameCtl.dispose();
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _forkBusy = true);
    try {
      final GhRepo forked = await widget.surface.domain.api.fork(
        _full,
        name: targetName.isEmpty ? null : targetName,
        defaultBranchOnly: defaultBranchOnly,
      );
      OgLAppLog.instance
          .result(repoT('repo'), repoT('forked'), forked.fullName);
      if (mounted) {
        _notifier.success(repoT('forkedAs', {'name': forked.fullName}));
      }
    } catch (error) {
      if (mounted) {
        _notifier.warning(repoT('forkFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _forkBusy = false);
      }
    }
  }

  void _openInBrowser() {
    final String url = _repo.htmlUrl ?? 'https://github.com/${_repo.fullName}';
    unawaited(openLinkOrCopy(context, url, tag: '仓库'));
  }

  Future<void> _copyCloneUrl() async {
    await ogLCopyText('https://github.com/$_full.git', tag: '克隆链接');
    if (mounted) {
      _notifier.success(repoT('cloneUrlCopied'));
    }
  }

  /// 选择分支（Material 底部弹层 + 搜索）。

  Future<void> _pickBranch() async {
    List<GhBranch> branches;
    try {
      branches = await widget.surface.domain.api.branches(_full, perPage: 100);
    } catch (error) {
      // await 之后弹通知：页面可能已退出（UI 审计 U4）。
      if (mounted) {
        _notifier
            .warning(repoT('branchesFailed', {'error': ogLUserError(error)}));
      }
      return;
    }
    if (!mounted) {
      return;
    }
    final String? picked = await ogLShowSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => RepoBranchSheet(
        branches: branches,
        current: _branch,
        defaultBranch: _repo.defaultBranch,
      ),
    );
    if (picked == null || !mounted) {
      return;
    }
    final String next =
        picked == kRepoDefaultBranchMark ? _repo.defaultBranch : picked;
    if (next == _branch) {
      return;
    }
    // 路径回退 / 恢复逻辑在 [_onBranchPicked]（含子目录 404 回根的决策）。
    unawaited(_onBranchPicked(next));
  }

  /// 分支改名/新建成功：若改的是当前浏览分支，同步 `_branch` 并清代码路径。

  void _onBranchRenamed(String oldName, String newName) {
    if (!mounted) {
      return;
    }
    setState(() {
      if (_branch == oldName) {
        _branch = newName;
        _codePath = '';
        _codeInitialPath = null;
      }
    });
    if (_branch == newName) {
      unawaited(_loadRepoMeta());
    }
  }

  /// 分支删除成功：当前浏览的正是被删分支时切回默认分支。

  void _onBranchDeleted(String deletedName) {
    if (!mounted) {
      return;
    }
    setState(() {
      if (_branch == deletedName) {
        _branch = _repo.defaultBranch;
        _codePath = '';
        _codeInitialPath = null;
      }
    });
    if (_branch == _repo.defaultBranch) {
      unawaited(_loadRepoMeta());
    }
  }
}
