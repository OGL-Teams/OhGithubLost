/// L3 展示级 · 仓库详情页（八标签 + 分支切换）。
///
/// ## 4.1 仓库浏览增强
/// - **分支切换**：AppBar 下方常驻分支栏，切换后代码 / 提交 / 发布 / Actions 同步；
/// - **新建文件**：代码标签提供 FAB 入口；
/// - **目录内筛选**：当前目录按名称过滤；
/// - **图片预览**：图片文件直接在应用内预览（不再显示二进制乱码）；
/// - **分页**：仓库列表与仓库页各列表统一「加载更多」。
///
/// ## 控件规范
/// 全部使用 Material 3；「新建」类主操作统一为 [FloatingActionButton]，
/// 次要操作收进 [PopupMenuButton]，空/错/载三态统一收敛。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/feedback/clipboard_x.dart';
import '../controller/feedback/download_proxy.dart';
import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/link_opener.dart';
import '../controller/feedback/notifier.dart';
import '../controller/feedback/overlays.dart';
import '../controller/guard/accel.dart';
import '../controller/guard/star_signal.dart';
import '../controller/guard/token_exit_warning.dart';
import '../controller/notice_center.dart';
import '../controller/state/paged_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../settings.dart';
import '../surface_bridge.dart';
import '../types.dart';
// TOKEN-EXIT-01: 下载令牌出设备警告弹窗（不可关闭）。
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/anim/anim_preload.dart';
import '../view/widgets/og_l_list.dart';
import './download_manager_page.dart';
import './repo/code/repo_code_tab.dart';
import './repo/repo_actions_tab.dart';
import './repo/repo_branch_sheet.dart';
import './repo/repo_branches_tab.dart';
import './repo/repo_commits_tab.dart';
import './repo/repo_issues_tab.dart';
import './repo/repo_pulls_tab.dart';
import './repo/repo_releases_tab.dart';
import './repo/repo_settings_tab.dart';
import './repo/repo_shared.dart';
import './repo_insights_page.dart';
import './repo_stargazers_sheet.dart';
import './repo_tags_page.dart';
import './search_page.dart';

// ── 分级预加载（页面级登记）─────────────────────────────────────────────
// 本页是 **push 出来的路由**（首页 / 搜索页），所以作用域用 `route:repo:<fullName>`：
// push 方会用**同名**的 `OgLAnimPreloadBoundary` 把本页包起来 —— pop 即整组取消、
// 归还额度（见 `dashboard_page._openRepo` / `search_page._open`）。
// 档位口径全在 `widgets/anim/anim_preload.dart` 的策略表里；这里只登记。

/// owner 头像的幂等键（同一资源同一 id）。
///
/// ★ 跨文件约定：push 方在跳转前会用 `childLevel` 先登记**同一个 id**
///（档位 3 时抢在本页首帧之前解码）—— 所以这里的重复登记是安全的、无成本的。
String _ownerAvatarId(String fullName) => 'avatar:repo:$fullName';

/// 头像的**估算**内存（GitHub 头像 10–40 KB 量级）。
///
/// 图片项的默认估算是 2 MiB；按默认给会让几项就吃掉大半内存额度。
const int _kAvatarBytes = 96 * 1024;

/// 仓库详情页。
class RepoPage extends StatefulWidget {
  /// 创建页面。
  const RepoPage({
    required this.surface,
    required this.repo,
    this.initialPath,
    this.sharedScope = 'home',
    super.key,
  });

  /// 共享元素来源域（`home` / `search`）。
  ///
  /// 必须与**打开本页的那个列表**一致，否则 tag 不匹配、Hero 静默不飞。
  final String sharedScope;

  /// 表面桥。
  final SurfaceBridge surface;

  /// 仓库。
  final GhRepo repo;

  /// 初始路径（从代码搜索直达；可空）。
  final String? initialPath;

  @override
  State<RepoPage> createState() => _RepoPageState();
}

/// 仓库页的 TabBar 包装：实现 [PreferredSizeWidget]，其 build context 天然
/// 位于 DefaultTabController 之下——这样 onTap 里才能取到 controller 并用
/// 档位化时长/曲线驱动切换（框架默认 200ms/ease，与其它页面不一致）。
class _RepoTabBar extends StatelessWidget implements PreferredSizeWidget {
  const _RepoTabBar({required this.tabs});

  final List<Widget> tabs;

  @override
  Size get preferredSize => const Size.fromHeight(kTextTabBarHeight);

  @override
  Widget build(BuildContext context) {
    return TabBar(
      tabs: tabs,
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      labelPadding: const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
      onTap: (int index) {
        final TabController controller = DefaultTabController.of(context);
        if (!OgLAnim.enabled(context)) {
          controller.index = index;
          return;
        }
        controller.animateTo(
          index,
          duration: OgLAnim.shellDuration(context),
          curve: OgLAnim.curve(context),
        );
      },
    );
  }
}

class _RepoPageState extends State<RepoPage> {
  late GhRepo _repo = widget.repo;
  late String _branch = widget.repo.defaultBranch;
  bool _starred = false;
  DateTime? _lastCommitAt;
  String _latestReleaseTag = '';
  DateTime? _latestReleaseAt;
  bool _starBusy = false;
  bool _forkBusy = false;

  /// 仓库数据修订号：本地编辑（onRepoChanged）自增，让在途的
  /// `_loadRepoPermissions` 旧响应作废——否则旧的详情请求晚返回时会覆盖
  /// 用户刚在设置页保存的改名/改描述（界面与服务端不一致）。
  int _repoRevision = 0;

  /// 仓库全名变更（改名）代号：作废并重建所有标签页 State（★ 3批C P1-4）。
  int _repoEpoch = 0;

  /// 「最后提交 / 最新 Release」的世代：切分支会让旧请求作废，避免旧分支的
  /// 提交时间覆盖新分支的元信息条。
  int _metaGeneration = 0;

  String get _full => _repo.fullName;

  /// 代码标签当前目录（**由页面持有**：`TabBarView` 会销毁不可见标签页，
  /// 目录若跟着标签 State 一起消失，切走再切回就回到根目录）。
  String _codePath = '';

  /// 代码搜索直达文件：只在首次交给代码标签，之后由 [_codePath] 接管，
  /// 避免标签页重建时反复跳回初始文件。
  String? _codeInitialPath;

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
  int _starGeneration = 0;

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
  OgLNotifier get _notifier => OgLNotifier(ScaffoldMessenger.of(context));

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

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String branchKey = _branch.isEmpty ? 'default' : _branch;
    // R3：只有对自己有 push 权限的仓库才暴露"写入类"入口（新建文件 / 仓库设置）。
    // 判据唯一：`repo.permissions.push`。
    //
    // P1：permissions 只由 `GET /repos` 返回——star / 搜索 / 列表进入时
    // `canPush == null`，随后 `_loadRepoPermissions` 才补齐。若在未决期间
    // 按"不可写"渲染（7 个标签），详情返回后变 8 个标签，
    // `DefaultTabController` 的 length 变化会重建 TabController、把用户
    // 弹回第一个标签（正是"路径割裂"的主要来源）。因此：**权限未决
    // （null）时按可写占位**，标签数量从首帧起保持稳定；详情返回后若确认
    // 不可写，再收敛为只读。
    // 两个判据分工（此前混用同一个宽松判据 → 游客/未决态误放写入口）：
    //  · showSettingsTab：只决定**标签数量**是否稳定（含"未决"占位），
    //    避免 permissions 异步返回导致 TabController 重建、用户被弹回第一个标签。
    //  · canWrite：**真正的写入许可**，严格按 `canPush == true`。
    //    游客（无 permissions 字段）与详情请求失败（canPush 仍为 null）
    //    一律视为**只读**——写入口不显示，而不是点了到服务端才 401。
    final bool showSettingsTab = _repo.isWritableIncludeUnknown;
    // ★ 4A P2-1：归档仓库一切写入都会 403，写入口按不可写收敛。
    final bool canWrite = _repo.isWritable && !_repo.isArchived;
    final List<Tab> tabs = <Tab>[
      Tab(text: OgLI18n.instance.t('repo', 'code')),
      Tab(text: OgLI18n.instance.t('repo', 'issues')),
      Tab(text: OgLI18n.instance.t('repo', 'pulls')),
      Tab(text: OgLI18n.instance.t('repo', 'releases')),
      Tab(text: OgLI18n.instance.t('repo', 'branches')),
      Tab(text: OgLI18n.instance.t('repo', 'tags')),
      Tab(text: OgLI18n.instance.t('repo', 'commits')),
      Tab(text: OgLI18n.instance.t('repo', 'actions')),
      if (showSettingsTab)
        Tab(text: OgLI18n.instance.t('repo', 'repoSettings')),
    ];
    final List<Widget> tabViews = <Widget>[
      RepoCodeTab(
        // ★ key 只含分支：路径**不再**参与 key。
        //   带路径时，「搜索直达子目录文件」流（_openPath 设 _file 后回写父目录）
        //   会让 key 变化 → State 被销毁重建 → 刚设的文件丢了、落到父目录列表。
        //   路径变化改由 `didUpdateWidget` 统一处理（刷新目录）。
        key: ValueKey<String>('code-$_repoEpoch-$_branch'),
        surface: widget.surface,
        fullName: _full,
        branch: _branch,
        canWrite: canWrite,
        // P6：用**当前**的 _repo（详情返回后 isPrivate 可能与入口对象不同，
        // star/搜索入口的对象常缺省）——下载加速据此决定是否带认证头。
        repoPrivate: _repo.isPrivate,
        initialPath: _codeInitialPath,
        path: _codePath,
        onPathChanged: (String path) => setState(() => _codePath = path),
        onInitialPathConsumed: () => setState(() => _codeInitialPath = null),
      ),
      RepoIssuesTab(
        key: ValueKey<String>('issues-$_repoEpoch'),
        surface: widget.surface,
        fullName: _full,
        canWrite: canWrite,
      ),
      RepoPullsTab(
        key: ValueKey<String>('pulls-$_repoEpoch'),
        surface: widget.surface,
        fullName: _full,
      ),
      RepoReleasesTab(
        key: ValueKey<String>('rel-$_repoEpoch-$branchKey'),
        surface: widget.surface,
        fullName: _full,
        branch: _branch,
        canWrite: canWrite,
      ),
      RepoBranchesTab(
        key: ValueKey<String>('branches-$_repoEpoch'),
        surface: widget.surface,
        fullName: _full,
        defaultBranch: _repo.defaultBranch,
        onBranchChanged: _onBranchRenamed,
        onBranchDeleted: _onBranchDeleted,
        canWrite: canWrite,
      ),
      _TagsTab(
        key: ValueKey<String>('tags-$_repoEpoch-$branchKey'),
        surface: widget.surface,
        fullName: _full,
        canWrite: canWrite,
      ),
      RepoCommitsTab(
        key: ValueKey<String>('cmt-$_repoEpoch-$branchKey'),
        surface: widget.surface,
        fullName: _full,
        branch: _branch,
      ),
      RepoActionsTab(
        key: ValueKey<String>('act-$_repoEpoch-$branchKey'),
        surface: widget.surface,
        fullName: _full,
        branch: _branch,
        canWrite: canWrite,
      ),
      if (showSettingsTab)
        RepoSettingsTab(
          surface: widget.surface,
          repo: _repo,
          onRepoChanged: (GhRepo fresh) {
            // 本地编辑是更晚的事实：自增修订号作废在途的旧详情请求。
            _repoRevision++;
            if (fresh.fullName != _repo.fullName) {
              // ★ 3批C P1-4：改名后清分页快照并重建标签页（缓存键含旧全名）。
              PagedController.clearCaches();
              _codePath = '';
              _codeInitialPath = null;
              _repoEpoch++;
            }
            setState(() => _repo = fresh);
          },
        ),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        // MD3 统一应用栏：OgLAppBar（PreferredSizeWidget），TabBar 走
        // `bottom`，不再用 body Column + Builder hack。
        appBar: OgLAppBar(
          // ★ 与首页 / 搜索页的仓库行**共享同一组 tag**：图标与标题从列表行
          //   生长到应用栏（跨页组件变形）。低档位 OgLSharedElement 直接透传，
          //   不影响导航。
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              OgLSharedElement(
                tag: ogLSharedTagRepoIcon(_full, scope: widget.sharedScope),
                material: false,
                child: Icon(
                  _repo.isPrivate
                      ? OgLIcons.lockOutline
                      : OgLIcons.folderOutlined,
                  size: OgLIconSize.md,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: OgLSpace.sm),
              Flexible(
                child: OgLSharedTitle(
                  tag: ogLSharedTagRepoTitle(_full, scope: widget.sharedScope),
                  child: Text(
                    _repo.fullName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
          // 9 个标签在窄屏放不下：MD3 用 isScrollable + 每页最小宽度，
          // 让标签横向滚动而不是把文字挤成竖排/裁切（截图实证）。
          bottom: _RepoTabBar(tabs: tabs),
          actions: <Widget>[
            IconButton(
              icon: const Icon(OgLIcons.search),
              tooltip: repoT('searchInRepo'),
              onPressed: () => unawaited(_openSearch()),
            ),
            // 星标态用角标提示当前仓库已收藏；0 = 不显示。
            Badge(
              isLabelVisible: _starred,
              child: IconButton(
                icon: Icon(_starred ? OgLIcons.star : OgLIcons.starBorder),
                tooltip: _starred ? repoT('unstar') : repoT('star'),
                onPressed: _starBusy ? null : _toggleStar,
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(OgLIcons.moreVert),
              tooltip: repoT('more'),
              onSelected: (String key) {
                switch (key) {
                  case 'fork':
                    unawaited(_fork());
                  case 'zip':
                    unawaited(_downloadZip());
                  case 'clone':
                    _copyCloneUrl();
                  case 'browser':
                    _openInBrowser();
                  case 'insights':
                    unawaited(_openInsights());
                }
              },
              itemBuilder: (BuildContext menuContext) =>
                  <PopupMenuEntry<String>>[
                PopupMenuItem<String>(
                  value: 'fork',
                  child: Text(repoT('forkTitle')),
                ),
                PopupMenuItem<String>(
                  value: 'zip',
                  child: Text(repoT('downloadZip')),
                ),
                PopupMenuItem<String>(
                  value: 'clone',
                  child: Text(repoT('copyCloneUrl')),
                ),
                PopupMenuItem<String>(
                  value: 'insights',
                  child: Text(repoT('detailInfo')),
                ),
                PopupMenuItem<String>(
                  value: 'browser',
                  child: Text(repoT('openInBrowser')),
                ),
              ],
            ),
          ],
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // 分支条（保持 56dp）+ 仓库元信息（最后提交 / 最新 Release）。
            _branchBar(theme),
            _repoMetaBar(theme),
            Expanded(child: TabBarView(children: tabViews)),
          ],
        ),
      ),
    );
  }

  /// 懒加载「最后提交 / 最新 Release」；失败静默（元信息不是主功能）。
  Future<void> _loadRepoMeta() async {
    final int gen = ++_metaGeneration;
    try {
      final List<GhCommit> commits = await widget.surface.domain.api.commits(
        _full,
        branch: _branch,
        perPage: 1,
      );
      if (!mounted || gen != _metaGeneration) {
        return;
      }
      final List<GhRelease> releases =
          await widget.surface.domain.api.releases(_full, perPage: 1);
      if (!mounted || gen != _metaGeneration) {
        return;
      }
      setState(() {
        _lastCommitAt = commits.isEmpty ? null : commits.first.date;
        if (releases.isNotEmpty) {
          _latestReleaseTag = releases.first.tagName;
          _latestReleaseAt =
              releases.first.publishedAt ?? releases.first.createdAt;
        }
      });
    } on Object {
      // 元信息失败不影响浏览；不弹错误、不落噪日志。
    }
  }

  /// 分支条下的仓库元信息：最后提交时间 + 最新 Release。
  ///
  /// 整条可点 → 全屏仓库洞察页；左侧所有者头像单独点 → 用户主页。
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
  Future<void> _openUser(String login) =>
      repoPushUserPage(context, widget.surface, login);

  /// 全屏仓库洞察（数据看板 + 语言占比 + 主题 / 许可证 / 贡献者）。
  Future<void> _openInsights() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => RepoInsightsPage(
          surface: widget.surface,
          fullName: _full,
          description: _repo.description,
          stars: _repo.stars,
          forks: _repo.forks,
          watchers: _repo.subscribersCount,
          openIssues: _repo.openIssues,
          lastCommitAt: _lastCommitAt,
          latestReleaseTag: _latestReleaseTag,
          latestReleaseAt: _latestReleaseAt,
          ownerLogin: _repo.owner.login,
          ownerAvatarUrl: _repo.owner.avatarUrl,
        ),
      ),
    );
  }

  /// 星标详情：谁点过星（分页 + 下拉刷新 + 点进用户主页）。
  Future<void> _showStargazers() async {
    await showRepoStargazersSheet(
      context,
      surface: widget.surface,
      fullName: _full,
      totalStars: _repo.stars,
      onOpenUser: (String login) => unawaited(_openUser(login)),
    );
  }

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
  Future<void> _onBranchPicked(String next) async {
    final String previousPath = _codePath;
    // 先让新分支的根目录可用：不复位就请求，`RepoCodeTab` 会拿旧路径打 404。
    setState(() {
      _branch = next;
      _codePath = '';
      _codeInitialPath = null;
    });
    OgLAppLog.instance.result('仓库', repoT('branchSwitched'), next);
    // 切换分支后「最后提交时间」是分支相关的，必须重取（B6-A P1-10）。
    unawaited(_loadRepoMeta());
    if (previousPath.isEmpty) {
      return;
    }
    // 原目录作为「若存在则进入」的意图：单路径探测（404 → null）。
    final GhContent? probed;
    try {
      probed = await widget.surface.domain.api.content(
        _full,
        previousPath,
        branch: next,
      );
    } catch (_) {
      // 探测失败（网络 / 限流）：安静停在根目录，不打断用户。
      return;
    }
    // ★ mounted 单独判：此前与「目录不存在」共用一个分支，页面已退出
    //   仍会走 _notifier.info（ScaffoldMessenger.of 命中去激活 element → 抛）。
    // ★ 再校验「现在还是不是目标分支」：连续切分支时旧探测不能回写新分支路径。
    if (!mounted || _branch != next) {
      return;
    }
    if (probed == null || !probed.isDirectory) {
      // 新分支没有这个子目录：轻提示一次，留在根目录（非错误语气）。
      _notifier.info(repoT('backToRootBecausePathMissing', <String, Object?>{
        'path': previousPath,
      }));
      return;
    }
    // 目录在新分支存在（上方已守卫）：恢复原浏览位置。
    // 局部非空化：流分析跨 notice 调用不传播提升，显式收窄。
    final GhContent dir = probed;
    setState(() => _codePath = dir.path);
  }
}

/// 分支弹层的「默认分支」标记值。

/// 分支选择弹层（搜索 + 列表）。

// ─────────────────────────────────────────────────────────────────────────────
// 分页快照清理与统一列表渲染
// ─────────────────────────────────────────────────────────────────────────────

/// 清空所有"按目标缓存"的分页快照（快照本体已收敛到 [PagedController]）。
///
/// **切换账号时必须调用**：快照里可能含上一个账号可见的私有数据
/// （用户要求：切号清除所有缓存）。
void clearOgLRepoPageCaches() => PagedController.clearCaches();

class _TagsTab extends StatelessWidget {
  const _TagsTab({
    required this.surface,
    required this.fullName,
    required this.canWrite,
    super.key,
  });

  final SurfaceBridge surface;
  final String fullName;
  final bool canWrite;

  @override
  Widget build(BuildContext context) => RepoTagsPage(
        surface: surface,
        fullName: fullName,
        canWrite: canWrite,
        // 内嵌在仓库页的标签里：不再套一层 Scaffold+AppBar（否则多出一条
        // 带返回箭头的「标签」标题栏，与 TabBar 重复）。
        embedded: true,
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// 分支
// ─────────────────────────────────────────────────────────────────────────────

// ─────────────────────────────────────────────────────────────────────────────
// 提交
// ─────────────────────────────────────────────────────────────────────────────

// ─────────────────────────────────────────────────────────────────────────────
// Actions
// ─────────────────────────────────────────────────────────────────────────────

// ─────────────────────────────────────────────────────────────────────────────
// 通用
// ─────────────────────────────────────────────────────────────────────────────

// 消息面板：Phase 5 后半已收敛到 `surface/app/async.dart` —— 空态用
// [OgLAsyncEmptyPane]、失败用 [OgLAsyncErrorPane]（自带重试），与 AsyncView /
// OgLAsyncSliver 同一套视觉与文案；原私有 `_MessagePane` 与
// [OgLAsyncEmptyPane] 的实现逐字相同，属重复代码，已删除。
