/// L3 展示级 · 仓库页 `lifecycle` 段（`repo_page.dart` 的 part）。
///
/// 按方法边界机械切出；以 extension on `_RepoPageState` 保留对私有成员的访问。
part of '../repo_page.dart';

extension on _RepoPageState {
  @override
  void initState() {
    super.initState();
    _codeInitialPath = widget.initialPath;
    unawaited(_loadStarred());
    unawaited(_loadRepoPermissions());
    unawaited(_loadRepoMeta());
    // 分级预加载：本页主视觉的图片资源 = 仓库 owner 头像（`currentPage`：档位 ≥1）。
    // 只登记**一项** —— 目录 / 列表里的图片交给 `OgLReveal` 的视口驱动，
    // 逐项登记既会打满上限，也和视口驱动重复。
    _preloadOwnerAvatar();
  }

  /// 登记 owner 头像（幂等：同一个 id 只跑一次）。
  ///
  /// 与 push 侧的关系：首页 / 搜索页在跳转前会先按 `childLevel` 登记**同一个 id**。
  /// 档位 3 下那条先跑（本页首帧前就已经在解码）；档位 1 / 2 下那条被策略表拒收，
  /// 于是由本条按 `currentPage` 登记 —— 两种档位各走各的路，且永远不会解两遍。

  void _preloadOwnerAvatar() {
    final String? url = _repo.owner.avatarUrl;
    if (url == null || url.isEmpty) {
      return;
    }
    if (OgLAnimPreload.register(
      OgLAnimPreloadJob.image(
        id: _ownerAvatarId(_full),
        group: repoPreloadGroupOf(_full),
        kind: OgLAnimPreloadKind.currentPage,
        image: NetworkImage(url),
        weightBytes: _kAvatarBytes,
      ),
    )) {
      OgLAnimPreload.schedule();
    }
  }

  /// 拉取**单仓库详情**（`GET /repos/{owner}/{repo}`）。
  ///
  /// 为什么必须做：`permissions`（写权限）**只有该接口会返回**——
  /// 收藏 / 搜索 / 列表接口都不带它。若只用 `widget.repo`，则 `canPush` 恒为
  /// null → 连自己的仓库也会被判定为"不可写"，写入口全部消失。

  Future<void> _loadRepoPermissions() async {
    final int myRev = ++_repoRevision;
    try {
      final GhRepo fresh = await widget.surface.domain.api.repo(_full);
      if (!mounted || myRev != _repoRevision) {
        return;
      }
      setState(() {
        _repo = fresh;
        if (_branch.isEmpty) {
          _branch = fresh.defaultBranch;
        }
      });
    } catch (error) {
      // 拿不到详情**不静默**：留痕（通知中心可见）；此时按"不可写"处理。
      OgLAppLog.instance.add(
        '仓库',
        repoT('readFailedWritePerm', {'error': ogLUserError(error)}),
        severity: OgLNoticeSeverity.warning,
      );
    }
  }

  /// 星标状态代次：用户点了星标后自增，作废在途的初始查询。

  Future<void> _loadStarred() async {
    final int gen = _starGeneration;
    try {
      final bool starred = await widget.surface.domain.api.isRepoStarred(_full);
      // 用户已手动点过星标（代次变了）→ 丢弃这份旧结果（不能覆盖刚点亮的星）。
      if (mounted && gen == _starGeneration) {
        setState(() => _starred = starred);
      }
    } catch (_) {
      // 未登录 / 无权限：保持未星标状态即可，不打扰用户。
    }
  }

  /// 统一提示入口（Phase 5 后半收敛）：**提示长什么样、什么语气只有一处定义**
  /// （见 [OgLNotifier]，即 `surface/app/notifier.dart`）—— 本页不再自造 SnackBar。
  ///
  /// 语气分工：[OgLNotifier.success] 操作已生效 / [OgLNotifier.info] 普通说明 /
  /// [OgLNotifier.warning] 失败与"被拦下"（权限不足、目标不存在、写回失败…）。

  Future<void> _openUser(String login) =>
      repoPushUserPage(context, widget.surface, login);

  /// 全屏仓库洞察（数据看板 + 语言占比 + 主题 / 许可证 / 贡献者）。
}
