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
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../controller/accel.dart';
import '../controller/clipboard_x.dart';
import '../controller/download_proxy.dart';
import '../controller/error_presenter.dart';
import '../controller/file_preview.dart';
import '../controller/gh_format.dart';
import '../controller/link_opener.dart';
import '../controller/notice_center.dart';
import '../controller/notifier.dart';
import '../controller/og_l_diagnostics.dart';
import '../controller/overlays.dart';
import '../controller/paged_controller.dart';
import '../controller/path_rules.dart';
import '../controller/star_signal.dart';
import '../controller/token_exit_warning.dart';
import '../core/i18n/og_l_i18n.dart';
import '../settings.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
// TOKEN-EXIT-01: 下载令牌出设备警告弹窗（不可关闭）。
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/theme.dart';
import '../view/tokens/file_icons.dart';
import '../view/tokens/og_l_font.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/anim/anim_preload.dart';
import '../view/widgets/code_editor_field.dart';
import '../view/widgets/og_l_list.dart';
import '../view/widgets/og_l_md3_row.dart';
import '../view/widgets/readme_view.dart';
import '../view/widgets/scroll_aware_action.dart';
import './code_editor_page.dart';
import './download_manager_page.dart';
import './file_preview_page.dart';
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

/// README 图片的**估算**内存：渲染侧把它压到 320 高，但解码出来的是原图，
/// 按截图量级估 512 KiB。
const int _kReadmeImageBytes = 512 * 1024;

/// **子层级**预登记的 README 图片张数。
///
/// 一篇 README 动辄几十张图：整篇登记会瞬间打满数量 / 内存额度，所以只取头两张。
const int _kReadmeImageLeads = 2;

/// README 图片地址的提取正则（形状与渲染层解析 `![alt](url "title")` 一致）。
final RegExp _kReadmeImageSource =
    RegExp(r'!\[[^\]]*\]\(([^)\s]*)(?:\s+"[^"]*")?\)');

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
      _CodeTab(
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
    // 先让新分支的根目录可用：不复位就请求，`_CodeTab` 会拿旧路径打 404。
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

/// 统一渲染分页列表（空 / 错 / 载三态 + 加载更多 + 下拉刷新）。
///
/// [items] 为空时渲染 `paged.items` 全量；给了则只渲染该子集
/// （用于**客户端筛选**：筛选只影响展示，不影响分页状态）。
///
/// [controller] 由接入 `ScrollAwareAction` 的标签页传入：收边判定需要读
/// 同一个滚动视图的位置（`pixels` / `maxScrollExtent` / `viewportDimension`）。
// ─────────────────────────────────────────────────────────────────────────────
// 代码标签
// ─────────────────────────────────────────────────────────────────────────────

class _CodeTab extends StatefulWidget {
  const _CodeTab({
    required this.surface,
    required this.fullName,
    required this.branch,
    required this.canWrite,
    required this.repoPrivate,
    required this.path,
    required this.onPathChanged,
    required this.onInitialPathConsumed,
    this.initialPath,
    super.key,
  });

  final SurfaceBridge surface;
  final String fullName;
  final String branch;

  /// 仓库是否私有 —— 决定仓库文件的取法：私有只能走 API 带认证
  /// （raw 没有签名机制，交给代理等于送令牌）。
  final bool repoPrivate;

  /// 当前用户是否对该仓库有写权限（`permissions.push`，不允许降级猜测）。
  final bool canWrite;

  /// 当前目录（**由 `RepoPage` 持有**，标签页被销毁重建后不丢）。
  final String path;

  /// 目录变化回调（把新目录写回 `RepoPage`）。
  final ValueChanged<String> onPathChanged;

  /// 直达路径（代码搜索）已消费回调（只跳一次，不反复跳回）。
  final VoidCallback onInitialPathConsumed;

  final String? initialPath;

  @override
  State<_CodeTab> createState() => _CodeTabState();
}

class _CodeTabState extends State<_CodeTab> {
  /// 当前目录：由页面（[RepoPage]）持有 —— 标签页会随 `TabBarView`
  /// 销毁重建，目录必须活在页面级，切走再切回才不会回到根目录。
  String get _path => widget.path;
  late final PagedController<GhContent> _entries = PagedController<GhContent>(
    loader: _loadPage,
    cacheKey: _keyFor(''),
    onManualRefresh: () => widget.surface.domain.api.invalidateReadCache(),
  );
  final TextEditingController _filter = TextEditingController();
  final TextEditingController _newPath = TextEditingController();

  /// 排序缓存：[PagedController] 复用**同一个 List 对象**（clear + addAll
  /// 原地改写），因此 `identical` 恒为真，单靠身份无法判断内容已变。
  /// 必须同时比较长度与首尾指纹，否则换目录后仍会显示上一目录的排序结果
  /// （典型表现：code 页「切目录不刷新 / 看起来是空的」）。
  List<GhContent>? _sortedCache;
  List<GhContent>? _sortedSource;
  int _sortedSourceLength = -1;
  Object? _sortedSourceFirst;
  Object? _sortedSourceLast;

  /// 缓存签名里的「文件夹优先」值：开关切换后必须重排（items 身份没变）。
  bool? _sortedCacheDirFirst;

  /// 目录排序视图（目录在前，其余按名称），带内容指纹缓存。
  List<GhContent> _sortedItems() {
    final List<GhContent> source = _entries.items;
    final bool dirFirstNow = widget.surface.settings.settings.foldersFirst;
    final int lengthNow = source.length;
    final Object? firstNow = source.isEmpty ? null : source.first;
    final Object? lastNow = source.isEmpty ? null : source.last;
    if (identical(_sortedSource, source) &&
        _sortedCache != null &&
        _sortedCacheDirFirst == dirFirstNow &&
        _sortedSourceLength == lengthNow &&
        identical(_sortedSourceFirst, firstNow) &&
        identical(_sortedSourceLast, lastNow)) {
      return _sortedCache!;
    }
    // 「文件夹优先」是**真实开关**：此前排序无条件把目录排在前面，
    // 设置里的 foldersFirst 存了却从没被读——关掉它没有任何效果。
    final List<GhContent> sorted = List<GhContent>.of(source)
      ..sort((GhContent a, GhContent b) {
        if (dirFirstNow && a.isDirectory != b.isDirectory) {
          return a.isDirectory ? -1 : 1;
        }
        return ghPathName(a.path)
            .toLowerCase()
            .compareTo(ghPathName(b.path).toLowerCase());
      });
    _sortedSource = source;
    _sortedCache = sorted;
    _sortedCacheDirFirst = dirFirstNow;
    _sortedSourceLength = lengthNow;
    _sortedSourceFirst = firstNow;
    _sortedSourceLast = lastNow;
    return sorted;
  }

  /// 文件列表滚动位置：`ScrollAwareAction` 读它判定「收边 / 弹回 / 近底部」。
  final ScrollController _scroll = ScrollController();

  GhContent? _file;
  bool _busy = false;

  /// 写操作进行中的状态行（列表顶部显示；空串 = 不显示）。
  ///
  /// 由 [RepoFileService] 的进度回调 [_onRepoProgress] 更新；只在
  /// [_busy] 为真且非空时渲染（见 [build]）。
  String _operationStatus = '';
  String? _readme;
  bool _readmeTried = false;

  /// 目录列表"是否强制回源"（下拉刷新 / 写操作后置真；平时走缓存）。
  bool _forceList = false;

  String _keyFor(String path) =>
      'code:${widget.fullName}:${widget.branch}:$path';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => unawaited(_bootstrap()));
  }

  @override
  void dispose() {
    _entries.dispose();
    _filter.dispose();
    _newPath.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    if (!mounted) {
      return;
    }
    final String? initial = widget.initialPath;
    if (initial != null && initial.isNotEmpty) {
      // 直达路径只消费一次（否则每次标签页重建都会跳回初始文件）。
      widget.onInitialPathConsumed();
      final bool ok = await _openPath(initial);
      // ★ 3批C P1-3：直达路径未命中时不能停在「目录为空」死胡同。
      if (!ok && mounted && _entries.items.isEmpty && !_entries.loading) {
        _entries.cacheKey = _keyFor('');
        await _entries.refresh();
      }
      return;
    }
    if (widget.path.isNotEmpty) {
      // 标签页被切走后重建：回到页面持有的目录（不重置到根目录），
      // 快照键跟随目录，避免拿到"上一个目录"的快照。
      _entries.cacheKey = _keyFor(widget.path);
      await _entries.refresh();
      return;
    }
    await _entries.refresh();
    unawaited(_loadReadme());
  }

  /// 目录内容一次性返回（Contents API 不分页），因此第 2 页起即结束。
  ///
  /// 缓存交给底座：默认走缓存（目录 TTL 1 分钟），仅下拉刷新 / 写操作后
  /// （[_forceList]）才强制回源——此前这里恒为 `true`，导致缓存永不命中、
  /// 每次切目录 / 切标签都重新下载。
  Future<List<GhContent>> _loadPage(int page) async {
    if (page > 1) {
      return const <GhContent>[];
    }
    final bool force = _forceList;
    _forceList = false;
    return widget.surface.domain.api.listDirectory(
      widget.fullName,
      _path,
      branch: widget.branch,
      refresh: force,
    );
  }

  /// 重新拉取当前目录（[force] 为真时绕过 HTTP 缓存）。
  Future<void> _reload({bool force = true}) async {
    _forceList = force;
    await _entries.refresh();
  }

  /// 服务进度回调 → 列表顶部的状态行（[_operationStatus]）。
  ///
  /// 阶段名走 i18n（`repo` 分片），计数是动态数据；`done` 只保持当前文本 ——
  /// 状态行的清理由操作结束的 `finally` 统一做，避免收尾间隙闪一帧转圈。
  void _onRepoProgress(RepoFileProgress progress) {
    if (!mounted || progress.phase == RepoFilePhase.done) {
      return;
    }
    final String label = switch (progress.phase) {
      RepoFilePhase.preparing => repoT('opPreparing'),
      RepoFilePhase.reading => repoT('opReading'),
      RepoFilePhase.uploading => repoT('opUploading'),
      RepoFilePhase.committing => repoT('opCommitting'),
      // 上面的早退已排除 `done`；保留空臂仅为 switch 的穷尽性。
      RepoFilePhase.done => '',
    };
    final String text = progress.total > 0
        ? '$label ${progress.current}/${progress.total}'
        : label;
    setState(() => _operationStatus = text);
  }

  /// 消费服务结果：把**失败项**逐条报给用户（同一文案只报一次）。
  ///
  /// [RepoFileService] 永不抛：网络 / 冲突 / 校验失败都折叠在 `result.items`
  /// 里，这里是把它们摊开显示的唯一位置；整体成败只看 `result.ok`（由调用方
  /// 判断成功路径）。目录级失败会展开成成百条同因条目（如批次冲突后统一标
  /// `aborted`），同一条文案只报一次，避免重复 SnackBar 淹没界面。

  /// 仓库文件逐项失败码 → 本地化人话（★ 3批C P1-2）。
  String _repoFileErrorLabel(String code) {
    String shell(String key) => OgLI18n.instance.t('shell', key);
    switch (code) {
      case 'exists':
        return repoT('alreadyExists');
      case 'notFound':
        return shell('errorNotFound');
      case 'conflict':
      case 'staleSha':
        return shell('errorConflict');
      case 'rateLimit':
        return shell('errorRateLimited');
      case 'auth':
      case 'forbidden':
        return shell('errorAuth');
      default:
        return shell('errorUnknown');
    }
  }

  void _reportRepoFailures(
    RepoFileResult result,
    String Function(String error) wrap,
  ) {
    // 页面可能已退出（写操作在途返回上一页）：不要在已卸载 State 上弹通知。
    if (!mounted) {
      return;
    }
    // ① 通知中心 / 调试日志：**每个失败项各记一条**，带文件路径，不去重、
    //    不截断数量——这是普通用户能看到的"最大日志源"，丢了就没处查。
    if (!result.ok) {
      OgLAppLog.instance.add(
        repoT('repo'),
        ogLDiagnoseBatch(result),
        severity: OgLNoticeSeverity.warning,
        logLevel: 'ERR',
      );
      for (final RepoFileItemResult item in result.items) {
        if (item.ok) {
          continue;
        }
        OgLAppLog.instance.add(
          repoT('repo'),
          ogLDiagnoseItem(item),
          severity: OgLNoticeSeverity.warning,
          logLevel: 'ERR',
        );
      }
    }
    // ② 用户提示：同因失败聚合，但**列出受影响文件**，让人分得清
    //    「002 错误」发生在哪些文件上（此前按文案去重，文件全丢了）。
    final Map<String, List<String>> byError = <String, List<String>>{};
    for (final RepoFileItemResult item in result.items) {
      if (item.ok) continue;
      // ★ 3批C P1-2：RepoFileItemResult.error 形如 "code: 逐文件中文说明"，
      //   按 code 分组才能聚合；界面文案由 _repoFileErrorLabel 映射人话。
      final String raw = item.error ?? 'failed';
      final int sep = raw.indexOf(':');
      final String code = sep > 0 ? raw.substring(0, sep) : raw;
      byError.putIfAbsent(code, () => <String>[]).add(item.path);
    }
    for (final MapEntry<String, List<String>> entry in byError.entries) {
      final String files = entry.value.length <= 3
          ? entry.value.join(' / ')
          : '${entry.value.take(3).join(' / ')} '
              '${repoT('andNMoreFiles', {
                  'count': '${entry.value.length - 3}'
                })}';
      final String message = '${wrap(_repoFileErrorLabel(entry.key))}（$files）';
      _notifier.warning(message);
    }
  }

  /// 统一提示入口（Phase 5 后半收敛）：**提示长什么样、什么语气只有一处定义**
  /// （见 [OgLNotifier]，即 `surface/app/notifier.dart`）—— 本页不再自造 SnackBar。
  ///
  /// 语气分工：[OgLNotifier.success] 操作已生效 / [OgLNotifier.info] 普通说明 /
  /// [OgLNotifier.warning] 失败与"被拦下"（权限不足、目标不存在、写回失败…）。
  OgLNotifier get _notifier => OgLNotifier(ScaffoldMessenger.of(context));

  Future<void> _loadReadme() async {
    if (_readmeTried) {
      return;
    }
    _readmeTried = true;
    try {
      final String? text = await widget.surface.domain.api
          .readme(widget.fullName, branch: widget.branch);
      if (mounted) {
        setState(() => _readme = text);
      }
      if (mounted && text != null && text.isNotEmpty) {
        // README 正文到手才知道里面有哪些图 —— 于是就在这里做**子层级**登记。
        unawaited(_preloadReadmeImages(text));
      }
    } catch (_) {
      // README 缺失不是错误。
    }
  }

  /// **子层级**预登记：README 面板（`ExpansionTile`，**展开前不构建**子项）里的
  /// 头几张图。
  ///
  /// 为什么按 [OgLAnimPreloadKind.childLevel] 登记：这块内容要用户点开 README 才
  /// 出现 —— 正是库文档里"即将展开的**子层级**"的口径（**仅档位 3** 准入；
  /// 档位 1 / 2 会被策略表拒收，不在这里判档位）。
  ///
  /// 只登记**渲染路径真的会走 `Image.network` 的地址**：
  /// - 第三方绝对地址（`https://…`）本来就直连；
  /// - 仓库内相对路径**只有在加速通道给出代理前缀时**才走 `raw + 代理`
  ///  （见 [_readmeImagePlan]）；否则渲染层退回"API 取字节"（`Image.memory`），
  ///   那条路预加载**命中不了** —— 登记它只是白花钱，所以这里跳过。
  Future<void> _preloadReadmeImages(String markdown) async {
    final List<String> sources = _readmeImageSources(markdown);
    if (sources.isEmpty) {
      return;
    }
    // 与渲染层**同一套**取法参数（基址 / 代理前缀 / 认证头）。
    final ({
      Uri? base,
      String? proxy,
      String? extProxy,
      Future<Map<String, String>>? headers
    }) plan = _readmeImagePlan('');
    final String proxy = plan.proxy ?? '';
    final Uri? base = plan.base;
    Map<String, String> headers = const <String, String>{};
    final Future<Map<String, String>>? headerFuture = plan.headers;
    if (headerFuture != null) {
      try {
        headers = await headerFuture;
      } catch (_) {
        headers = const <String, String>{};
      }
    }
    if (!mounted) {
      // 页面已经离开：不为"人已经走了"的页面占额度。
      return;
    }
    bool registered = false;
    int taken = 0;
    for (final String src in sources) {
      if (taken >= _kReadmeImageLeads) {
        break;
      }
      final Uri? direct = Uri.tryParse(src);
      Uri? url;
      if (direct != null && direct.hasScheme) {
        url = resolveReadmeImageUri(src);
      } else if (proxy.isNotEmpty) {
        final Uri? raw = resolveReadmeImageUri(src, base: base);
        if (raw != null) {
          url = Uri.parse('$proxy$raw');
        }
      }
      if (url == null) {
        continue;
      }
      taken++;
      registered = OgLAnimPreload.register(
            OgLAnimPreloadJob.image(
              // 幂等键 = 真正要取的那张图：同一个地址（同一资源）只会登记一次。
              id: 'readme-img:${widget.fullName}:$url',
              group: repoPreloadGroupOf(widget.fullName),
              kind: OgLAnimPreloadKind.childLevel,
              image: NetworkImage(
                url.toString(),
                // 与渲染层同一口径：**空 map 等同不带任何头**，空就传 null
                //（`NetworkImage` 的相等性含 headers —— 传空 map 会变成另一个
                //  缓存条目，等于白解一遍）。
                headers: headers.isEmpty ? null : headers,
              ),
              weightBytes: _kReadmeImageBytes,
            ),
          ) ||
          registered;
    }
    if (registered) {
      OgLAnimPreload.schedule();
    }
  }

  /// 从 README 原文里取头几个图片地址。
  ///
  /// 先跑一次与渲染层**完全相同**的净化 [simplifyReadme]：HTML `<img>` 会被规范成
  /// Markdown 图、**徽章行整行删除**（shields.io 之类的装饰图不该占预加载额度）、
  /// 超长按行截断 —— 于是这里取到的地址就是渲染层真会加载的那些。
  List<String> _readmeImageSources(String markdown) {
    final List<String> out = <String>[];
    for (final RegExpMatch match
        in _kReadmeImageSource.allMatches(simplifyReadme(markdown))) {
      final String src = (match.group(1) ?? '').trim();
      if (src.isEmpty || out.contains(src)) {
        continue;
      }
      out.add(src);
      // 多取几个候选：头几个可能落在"API 取字节"那条路上（见上文的跳过规则）。
      if (out.length >= _kReadmeImageLeads * 2) {
        break;
      }
    }
    return out;
  }

  /// 页面级路径变化（目录导航 / 搜索直达文件回写父目录）后的统一处理。
  ///
  /// 此前把「改 cacheKey + refresh」写在 `_goTo` 里，而此时 `widget.path`
  /// 还是旧值 → 「新键拉旧目录」的竞态快照。现在在 didUpdateWidget 里做
  /// （此时 widget.path 已是新值），`_loadPage` 读到的路径与 cacheKey 一致。
  @override
  void didUpdateWidget(covariant _CodeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _entries.cacheKey = _keyFor(widget.path);
      unawaited(_entries.refresh());
      if (widget.path.isEmpty) {
        _readmeTried = false;
        unawaited(_loadReadme());
      }
    }
  }

  Future<void> _goTo(String path) async {
    // ★ 4A P2-6：换目录时清掉目录筛选词，否则新目录被旧关键词筛成「无匹配」。
    if (path != widget.path) {
      _filter.clear();
    }
    setState(() => _file = null);
    if (path == widget.path) {
      // 同一目录（例如重复点当前目录）：didUpdateWidget 不会触发，这里自己刷。
      _entries.cacheKey = _keyFor(path);
      await _entries.refresh();
      return;
    }
    // 目录写回页面（标签页重建后仍是这个目录）；刷新由 didUpdateWidget 统一做。
    widget.onPathChanged(path);
  }

  Future<bool> _openPath(String path) async {
    if (!mounted || _busy) {
      return false;
    }
    setState(() => _busy = true);
    var ok = false;
    try {
      // 走缓存（30 秒 TTL）：同一文件短时间内重复打开不再回源。
      final GhContent? content = await widget.surface.domain.api.content(
        widget.fullName,
        path,
        branch: widget.branch,
      );
      if (!mounted) {
        return false;
      }
      if (content == null) {
        _notifier.warning(repoT('pathNotFound', {'path': path}));
        return false;
      }
      ok = true;
      if (content.isDirectory) {
        await _goTo(content.path);
      } else {
        setState(() => _file = content);
        // P2：打开**文件**也把其父目录写回页面级路径——
        // 此前只有目录才写回：从搜索直达 `a/b/c.dart` 后切到别的标签再回来，
        // `_codePath` 仍是空串，用户被丢回仓库根目录（路径"割裂"）。
        final String parent = _dirOf(content.path);
        if (parent != widget.path) {
          // 父目录变了 → didUpdateWidget 会刷新目录列表。
          widget.onPathChanged(parent);
        } else if (_entries.items.isEmpty && !_entries.loading) {
          // 父目录没变（如搜索直达根目录文件）：目录列表从未加载过，
          // 现在补一次——否则按返回会显示「目录为空」。
          _entries.cacheKey = _keyFor(parent);
          unawaited(_entries.refresh());
        }
      }
    } catch (error) {
      if (mounted) {
        _notifier.warning(repoT('readFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
    return ok;
  }

  /// 点击文件的**默认行为**。
  ///
  /// 位图与音频「当文本看」毫无意义（二进制是乱码），所以直接进预览；
  /// SVG / XML / 其它文本仍走既有的内联查看 —— 源码本身是有意义的内容，
  /// 想渲染的话从「打开方式」里选。
  void _openEntryDefault(GhContent entry) {
    final OgLPreviewKind kind = ogLPreviewKindOf(entry.path);
    if (ogLPreviewFirst(kind)) {
      unawaited(_openPreview(entry, kind));
      return;
    }
    unawaited(_openFile(entry));
  }

  /// 打开预览页。
  Future<void> _openPreview(GhContent entry, OgLPreviewKind kind) =>
      Navigator.of(context).push<void>(MaterialPageRoute<void>(
        builder: (BuildContext context) => FilePreviewPage(
          surface: widget.surface,
          fullName: widget.fullName,
          path: entry.path,
          branch: widget.branch,
          kind: kind,
          repoPrivate: widget.repoPrivate,
          size: entry.size,
        ),
      ));

  /// 「打开方式」：同一份文件在不同场景下要用不同方式看。
  ///
  /// 默认项排在最前并标出 —— 图片默认就是渲染出来看，SVG 默认看源码。
  Future<void> _showOpenWith(GhContent entry) async {
    final OgLPreviewKind kind = ogLPreviewKindOf(entry.path);
    await ogLShowSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            OgLMd3Row(
              leading: const Icon(OgLIcons.openExternal),
              title: OgLI18n.instance.t('common', 'openWith'),
              subtitle: ghPathName(entry.path),
            ),
            const Divider(height: 1, thickness: 1),
            // ① 内置预览（默认项）
            OgLMd3Row(
              leading: Icon(
                ogLCanRenderInline(kind)
                    ? OgLIcons.imageOutlined
                    : OgLIcons.previewOutlined,
              ),
              title: OgLI18n.instance.t('common', ogLPreviewKindKey(kind)),
              trailing: Chip(label: Text(repoT('defaultAction'))),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(_openPreview(entry, kind));
              },
            ),
            // ② 编辑器：**仅文本类**可进。位图 / 音频等二进制按文本解码
            //（`allowMalformed`）会产出乱码，保存后就是"用乱码覆盖原文件" ——
            // 这是数据损坏路径，必须拦在入口。
            OgLMd3Row(
              enabled: ogLCanEditAsText(kind),
              leading: const Icon(OgLIcons.editOutlined),
              title: OgLI18n.instance.t('common', 'openInEditor'),
              subtitle: ogLCanEditAsText(kind) ? null : repoT('binaryNoEdit'),
              onTap: ogLCanEditAsText(kind)
                  ? () {
                      Navigator.of(sheetContext).pop();
                      unawaited(_openEditor(entry));
                    }
                  : null,
            ),
            // ③ 浏览器
            OgLMd3Row(
              leading: const Icon(OgLIcons.public),
              title: repoT('openInBrowser'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _openFileInBrowser(entry);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openFile(GhContent entry) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      // 走缓存（30 秒 TTL）。
      final GhContent? content = await widget.surface.domain.api.content(
        widget.fullName,
        entry.path,
        branch: widget.branch,
      );
      if (!mounted) {
        return;
      }
      if (content == null) {
        _notifier.warning(repoT('readFailedFileGone'));
        return;
      }
      setState(() => _file = content);
    } catch (error) {
      if (mounted) {
        _notifier.warning(repoT('readFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _openEditor(GhContent file) async {
    if (_busy) {
      return;
    }
    _busy = true;
    GhContent? latest;
    try {
      latest = await widget.surface.domain.api.content(
        widget.fullName,
        file.path,
        branch: widget.branch,
        refresh: true,
      );
    } catch (error) {
      _busy = false;
      if (!mounted) return;
      // ★ 4A P1-4：编辑前的回源此前没有 try/catch（unawaited 调用点），
      //   断网/限流时点「编辑」什么都没发生，异常也不留痕。
      _notifier.warning(repoT('readFailed', {'error': ogLUserError(error)}));
      return;
    }
    _busy = false;
    if (!mounted) return;
    final String? latestText = latest?.text;
    if (latest == null ||
        latest.isDirectory ||
        latest.isTooLarge ||
        latestText == null) {
      _notifier.warning(repoT('readFailedEditor'));
      return;
    }
    final bool? saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => CodeEditorPage(
          surface: widget.surface,
          fullName: widget.fullName,
          path: file.path,
          initialText: latestText,
          baseSha: latest!.sha,
          branch: widget.branch,
          repoPrivate: widget.repoPrivate,
        ),
      ),
    );
    if (saved == true && mounted) {
      await _refreshFile(file.path);
      await _reload();
    }
  }

  Future<void> _refreshFile(String path) async {
    try {
      // 刚从编辑器写回：必须回源（写路径已失效本地缓存，这里是双保险）。
      final GhContent? fresh = await widget.surface.domain.api.content(
        widget.fullName,
        path,
        branch: widget.branch,
        refresh: true,
      );
      if (mounted && fresh != null) {
        setState(() => _file = fresh);
      }
    } catch (_) {
      // 刷新失败不阻塞（旧内容仍在）。
    }
  }

  /// 新建条目（文件 / 目录）。**单一 "+" 入口**。
  ///
  /// - 路径以 `/` 结尾 → **建目录**（用 `.gitkeep` 占位；Git 不跟踪空目录）；
  /// - 否则 → **建文件**，内容**必填**（禁止空文件）；
  /// - 路径禁止中文 / 全角 / 特殊字符（见 `util/path_rules.dart`）。
  Future<void> _createFile() async {
    if (!widget.canWrite) {
      _notifier.warning(repoT('noWritePerm'));
      return;
    }
    // 防重复点按：写操作在途时不再开新的新建对话框。
    if (_busy) {
      return;
    }
    _newPath.text = _path.isEmpty ? '' : '$_path/';
    final TextEditingController content = TextEditingController();
    final bool? ok = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setLocal) {
          final bool directory = _newPath.text.trim().endsWith('/');
          // ★ 校验在对话框**内**实时做（UI 审计 U1）：校验后置会导致
          //   "关框才发现非法 → content 已 dispose → 用户多行输入全丢"。
          final String raw = _newPath.text.trim();
          final String? pathError = raw.isEmpty
              ? null
              : ogLValidateRepoEntryPath(raw, directory: directory);
          final String? contentError =
              directory ? null : ogLValidateFileContent(raw, content.text);
          final bool canCreate =
              raw.isNotEmpty && pathError == null && contentError == null;
          return AlertDialog(
            title: Text(directory ? repoT('newDirectory') : repoT('newFile')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  TextField(
                    controller: _newPath,
                    autofocus: true,
                    onChanged: (String _) => setLocal(() {}),
                    decoration: InputDecoration(
                      labelText: repoT('pathLabel'),
                      hintText: repoT('pathHint'),
                      helperText: repoT('pathHintSlash'),
                      errorText: pathError,
                    ),
                  ),
                  const SizedBox(height: OgLSpace.md),
                  if (directory)
                    Text(repoT('gitkeepHint'))
                  else
                    TextField(
                      controller: content,
                      minLines: 4,
                      maxLines: 8,
                      // ★ 必须 onChanged：否则输入正文不触发 setLocal，canCreate 不会重算，
                      //   「创建」按钮永远禁用（校验也在 builder 里实时做）。
                      onChanged: (String _) => setLocal(() {}),
                      style: const TextStyle(
                        fontFamily: kOglMonoFamily,
                        fontSize: OgLFont.monoMd,
                      ),
                      decoration: InputDecoration(
                        labelText: repoT('contentRequired'),
                        errorText: contentError,
                      ),
                    ),
                  const SizedBox(height: OgLSpace.sm),
                  Text(
                    repoT('pathCharsetHint'),
                    style: TextStyle(fontSize: OgLFont.monoSm),
                  ),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(repoT('cancel')),
              ),
              FilledButton(
                onPressed: canCreate
                    ? () => Navigator.of(dialogContext).pop(true)
                    : null,
                child: Text(repoT('create')),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true || !mounted) {
      content.dispose();
      return;
    }
    // 对话框期间可能已有另一个写操作在途（快速连点 FAB 会叠出多个对话框）：
    // 确认时再拦一次，保证同一时刻只有一次写。
    if (_busy) {
      content.dispose();
      return;
    }
    final String raw = _newPath.text.trim();
    final bool directory = raw.endsWith('/');
    final String? pathError =
        ogLValidateRepoEntryPath(raw, directory: directory);
    if (pathError != null) {
      content.dispose();
      _notifier.warning(pathError);
      return;
    }
    final String path = directory ? ogLGitKeepPathFor(raw) : raw;
    final String? contentError = ogLValidateFileContent(path, content.text);
    if (contentError != null) {
      content.dispose();
      _notifier.warning(contentError);
      return;
    }
    // 同名条目已存在 → 先拦下（GitHub 同名 PUT 会 422，这里给清晰原因）。
    final bool exists = _entries.items.any((GhContent e) => e.path == path);
    if (exists) {
      content.dispose();
      _notifier.warning(repoT('alreadyExists', {'path': path}));
      return;
    }
    setState(() => _busy = true);
    try {
      // 新建走文件操作服务（`RepoFileService.create`）：路径与内容先在服务端
      // 规则里校验，写入带**文件级基线**（create 不覆盖既有文件）。
      final RepoFileResult result = await widget.surface.repoFiles.create(
        widget.fullName,
        widget.branch,
        path,
        content.text,
        message: directory ? 'chore: add directory $raw' : 'chore: add $path',
      );
      if (!result.ok) {
        _reportRepoFailures(
          result,
          (String shownErr) => repoT('branchCreateFailed', {'error': shownErr}),
        );
        return;
      }
      OgLAppLog.instance.result(
        '仓库',
        directory ? repoT('dirCreated') : repoT('fileCreated'),
        path,
      );
      if (!mounted) {
        return;
      }
      _notifier.success(
        directory
            ? repoT('createdDir', {'path': raw})
            : repoT('createdPath', {'path': path}),
      );
      await _reload();
    } catch (error) {
      // 服务契约是"永不抛"；这里兜底，任何漏网异常仍以同一文案提示。
      if (mounted) {
        _notifier.warning(
            repoT('branchCreateFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      content.dispose();
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _deleteEntry(GhContent entry) async {
    if (!widget.canWrite) {
      _notifier.warning(repoT('noWritePerm'));
      return;
    }
    if (_busy) {
      return;
    }
    if (entry.isDirectory) {
      await _deleteDirectory(entry);
      return;
    }
    final bool? confirmed = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(repoT('deleteFileAction')),
        content: Text(repoT('deleteFileDesc', {'path': entry.path})),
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
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      // 删除走文件操作服务（`RepoFileService.delete`）：服务先探测目标、
      // 用**文件级基线**删除（乐观锁：不会删错版本），失败折叠进 `items`。
      final RepoFileResult result = await widget.surface.repoFiles.delete(
        widget.fullName,
        widget.branch,
        entry.path,
        message: 'chore: delete ${entry.path}',
        expectedFileSha: entry.sha,
      );
      if (!result.ok) {
        _reportRepoFailures(
          result,
          (String shownErr) => repoT('branchDeleteFailed', {'error': shownErr}),
        );
        return;
      }
      OgLAppLog.instance.result('仓库', repoT('branchDeleted'), entry.path);
      if (!mounted) {
        return;
      }
      if (_file?.path == entry.path) {
        setState(() => _file = null);
      }
      _notifier.success(repoT('deletedPath', {'path': entry.path}));
      await _reload();
    } catch (error) {
      // 服务契约是"永不抛"；这里兜底，任何漏网异常仍以同一文案提示。
      if (mounted) {
        _notifier.warning(
            repoT('branchDeleteFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 删除**目录**（含其下全部文件，一次原子提交）。
  ///
  /// 为什么单列：Git 不跟踪空目录，目录本身只是一组文件路径的前缀，
  /// 因此"删目录"= 删掉该前缀下的**全部 blob**。实际删除交给文件操作服务
  /// （`isDirectory: true`）：服务端重新展开前缀、按 ≤200 个文件一批串行提交
  /// （基线链式推进），**不再有页面级 200 文件上限**；这里的预扫描只用于
  /// 确认对话框的文件计数，以及提前拦下截断 / 空目录。
  Future<void> _deleteDirectory(GhContent entry) async {
    final String prefix = '${entry.path}/';
    final List<String> paths = <String>[];
    try {
      final GhTree tree = await widget.surface.domain.api.tree(
        widget.fullName,
        branch: widget.branch,
      );
      if (tree.truncated) {
        if (mounted) {
          _notifier.warning(repoT('dirTooLarge'));
        }
        return;
      }
      for (final GhTreeEntry node in tree.entries) {
        if (node.isFile && node.path.startsWith(prefix)) {
          paths.add(node.path);
        }
      }
    } catch (error) {
      if (mounted) {
        _notifier
            .warning(repoT('readDirFailed', {'error': ogLUserError(error)}));
      }
      return;
    }
    if (!mounted) {
      return;
    }
    if (paths.isEmpty) {
      _notifier.warning(repoT('noDeletableFiles'));
      return;
    }
    if (!mounted) {
      return;
    }
    final bool? confirmed = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(repoT('deleteDirAction')),
        content: Text(
          repoT('deleteDirDesc', {'path': entry.path, 'count': paths.length}) +
              repoT('deleteDirDesc2'),
        ),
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
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _operationStatus = repoT('opPreparing');
    });
    try {
      // 目录递归删除走文件操作服务：服务端展开 → 逐批提交（≤200/批，基线
      // 链式推进）；进度经 [onProgress] 摊到列表顶部（见 [_onRepoProgress]）。
      final RepoFileResult result = await widget.surface.repoFiles.delete(
        widget.fullName,
        widget.branch,
        entry.path,
        isDirectory: true,
        message: 'chore: delete directory ${entry.path}',
        onProgress: _onRepoProgress,
      );
      if (!result.ok) {
        _reportRepoFailures(
          result,
          (String shownErr) => repoT('deleteDirFailed', {'error': shownErr}),
        );
        return;
      }
      OgLAppLog.instance.result('仓库', repoT('dirDeleted'),
          repoT('dirDeletedMeta', {'path': entry.path, 'count': paths.length}));
      if (!mounted) {
        return;
      }
      _notifier.success(repoT('dirDeletedPath', {'path': entry.path}));
      await _reload();
    } catch (error) {
      // 服务契约是"永不抛"；这里兜底，任何漏网异常仍以同一文案提示。
      if (mounted) {
        _notifier
            .warning(repoT('deleteDirFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _operationStatus = '';
        });
      }
    }
  }

  /// 重命名**文件**（一次提交：新增新路径 + 删除旧路径，由文件操作服务完成）。
  ///
  /// 目录重命名不在此支持：它需要逐个文件搬运内容，代价与风险都高，
  /// 会明确提示用户（不静默失败）。
  Future<void> _renameEntry(GhContent entry) async {
    if (!widget.canWrite) {
      _notifier.warning(repoT('noWritePerm'));
      return;
    }
    if (entry.isDirectory) {
      _notifier.warning(repoT('renameDirUnsupported'));
      return;
    }
    final TextEditingController target =
        TextEditingController(text: entry.path);
    final bool? ok = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(repoT('renameFileTitle')),
        content: TextField(
          controller: target,
          autofocus: true,
          decoration: InputDecoration(
            labelText: repoT('newPath'),
            helperText: repoT('pathCharsetHintShort'),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(repoT('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(repoT('rename')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) {
      target.dispose();
      return;
    }
    final String next = target.text.trim();
    target.dispose();
    if (next == entry.path) {
      return;
    }
    final String? pathError = ogLValidateRepoEntryPath(next, directory: false);
    if (pathError != null) {
      _notifier.warning(pathError);
      return;
    }
    if (ogLIsGitKeep(next)) {
      _notifier.warning(repoT('gitkeepNotRenamable'));
      return;
    }
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _operationStatus = repoT('opPreparing');
    });
    try {
      // 重命名走文件操作服务：服务内部先读旧内容（文本走 `commitFiles`、
      // 二进制 / 符号链接 / 大文件走 Blobs 或 sha 引用，字节精确），再一次
      // 提交「写新路径 + 删旧路径」——不经过页面缓存，旧内容不会被回写。
      final RepoFileResult result = await widget.surface.repoFiles.rename(
        widget.fullName,
        widget.branch,
        entry.path,
        next,
        message: 'chore: rename ${entry.path} -> $next',
        onProgress: _onRepoProgress,
      );
      if (!result.ok) {
        _reportRepoFailures(
          result,
          (String shownErr) => repoT('branchRenameFailed', {'error': shownErr}),
        );
        return;
      }
      OgLAppLog.instance
          .result('仓库', repoT('branchRenamed'), '${entry.path} → $next');
      if (!mounted) {
        return;
      }
      _notifier.success(repoT('renamedTo', {'path': next}));
      await _reload();
    } catch (error) {
      // 服务契约是"永不抛"；这里兜底，任何漏网异常仍以同一文案提示。
      if (mounted) {
        _notifier.warning(
            repoT('branchRenameFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _operationStatus = '';
        });
      }
    }
  }

  /// 原始下载直链（路径分段做 URL 编码）。
  Future<void> _downloadEntry(GhContent entry) async {
    if (entry.isDirectory) {
      _notifier.warning(repoT('noDownloadLink'));
      return;
    }
    try {
      // 取法由表面桥统一决定（见 `SurfaceBridge.planRepoFileDownload`）：
      // 不加速 → API + 认证；加速（公开仓库 + 自备通道）→ 代理 + raw 链接。
      final ({List<String> urls, Map<String, String> headers}) plan =
          await widget.surface.planRepoFileDownload(
        fullName: widget.fullName,
        path: entry.path,
        branch: widget.branch,
        repoPrivate: widget.repoPrivate,
        size: entry.size,
      );
      // TOKEN-EXIT-01: 计划里的最终地址若带令牌发往非 GitHub 主机，先警告。
      if (!mounted) {
        return;
      }
      final bool allowed = await ogLGuardTokenExitDownload(
        context,
        url: plan.urls.first,
        headers: plan.headers,
        targetSummary: ghPathName(entry.path),
      );
      if (!allowed) {
        if (mounted) {
          _notifier.warning(repoT('tokenExitCancelled', <String, Object?>{
            'host': Uri.tryParse(plan.urls.first)?.host ?? plan.urls.first,
          }));
        }
        return;
      }
      await widget.surface.domain.downloads.enqueue(
        url: plan.urls.first,
        fallbackUrls: plan.urls.skip(1).toList(),
        headers: plan.headers,
        fileName: ghPathName(entry.path),
        category: IxDownloadCategory.repo,
        connections: widget.surface.settings.settings.downloadConnections,
      );
      if (!mounted) {
        return;
      }
      OgLDownloadNotice.instance.show(context, widget.surface,
          message: repoT('addedToDownload', {'name': ghPathName(entry.path)}));
    } catch (error) {
      if (mounted) {
        _notifier.warning(
            repoT('addDownloadFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  void _showEntryDetails(GhContent entry) {
    final ThemeData theme = Theme.of(context);
    final String url = _rawUrlOf(entry) ?? '';
    ogLShowDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(ghPathName(entry.path)),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _detailRow(theme, repoT('pathLabel'), entry.path),
              _detailRow(theme, repoT('typeLabel'),
                  entry.isDirectory ? repoT('dir') : repoT('file')),
              if (!entry.isDirectory)
                _detailRow(theme, repoT('sizeLabel'), ghSizeText(entry.size)),
              _detailRow(theme, 'SHA', entry.sha.isEmpty ? '—' : entry.sha),
              if (url.isNotEmpty) _detailRow(theme, repoT('directLink'), url),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () async {
              await ogLCopyText(entry.path, tag: '路径');
              if (dialogContext.mounted) {
                Navigator.of(dialogContext).pop();
                _notifier.success(repoT('pathCopied'));
              }
            },
            child: Text(repoT('copyPath')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(repoT('close')),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(ThemeData theme, String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: OgLSpace.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(label, style: theme.textTheme.labelSmall),
            SelectableText(
              value,
              style: const TextStyle(
                  fontFamily: kOglMonoFamily, fontSize: OgLFont.monoSm),
            ),
          ],
        ),
      );

  Future<void> _showEntryMenu(GhContent entry) async {
    final ThemeData theme = Theme.of(context);
    await ogLShowSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: Icon(
                ogLFileVisualFor(entry.path, isDirectory: entry.isDirectory)
                    .icon,
                color:
                    ogLFileVisualFor(entry.path, isDirectory: entry.isDirectory)
                        .color,
              ),
              title: Text(
                ghPathName(entry.path),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(entry.isDirectory ? repoT('dir') : repoT('file')),
            ),
            const Divider(height: 1),
            if (!entry.isDirectory)
              ListTile(
                leading: const Icon(OgLIcons.openExternal),
                title: Text(OgLI18n.instance.t('common', 'openWith')),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(_showOpenWith(entry));
                },
              ),
            if (!entry.isDirectory)
              ListTile(
                leading: const Icon(OgLIcons.downloadOutlined),
                title: Text(repoT('download')),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(_downloadEntry(entry));
                },
              ),
            ListTile(
              leading: const Icon(OgLIcons.infoOutline),
              title: Text(repoT('detailInfo')),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _showEntryDetails(entry);
              },
            ),
            if (widget.canWrite && !entry.isDirectory)
              ListTile(
                leading: const Icon(OgLIcons.driveFileRenameOutline),
                title: Text(repoT('rename')),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(_renameEntry(entry));
                },
              ),
            if (widget.canWrite)
              ListTile(
                leading: Icon(OgLIcons.delete, color: theme.colorScheme.error),
                title: Text(
                  entry.isDirectory
                      ? repoT('deleteDirAction')
                      : repoT('deleteFileAction'),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(_deleteEntry(entry));
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _breadcrumb(BuildContext context) {
    final List<String> parts =
        _path.split('/').where((String p) => p.isNotEmpty).toList();
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding:
          const EdgeInsets.fromLTRB(OgLSpace.md, OgLSpace.sm, OgLSpace.md, 0),
      child: Row(
        children: <Widget>[
          TextButton(onPressed: () => _goTo(''), child: Text(repoT('rootDir'))),
          for (int i = 0; i < parts.length; i++) ...<Widget>[
            Icon(OgLIcons.chevronRight,
                size: OgLIconSize.sm, color: scheme.outline),
            TextButton(
              onPressed: i == parts.length - 1
                  ? null
                  : () => _goTo(parts.sublist(0, i + 1).join('/')),
              child: Text(parts[i]),
            ),
          ],
        ],
      ),
    );
  }

  /// README / Markdown 里图片的**仓库内相对路径** → 字节。
  ///
  /// 走 **GitHub Contents API**（同一套 DoH / 镜像传输层），
  /// 因此不碰 `raw.githubusercontent.com`，避开 DNS 污染。
  /// 仓库文件的 **raw 直链**（仅用于**展示**：详情弹窗里的"直链"、内联图片兜底）。
  ///
  /// ⚠️ 它**不是**下载用的地址：私有仓库的 raw 直链取不到内容（必须带令牌），
  /// 且内联图片分支在「图片默认进预览页」之后已不可达。真正的下载取法一律走
  /// [SurfaceBridge.planRepoFileDownload]（不加速 → API + 认证；加速 → 代理 + raw）。
  String? _rawUrlOf(GhContent entry) {
    if (entry.isDirectory) {
      return null;
    }
    final String encodedPath =
        entry.path.split('/').map(Uri.encodeComponent).join('/');
    return 'https://raw.githubusercontent.com/${widget.fullName}/'
        '${Uri.encodeComponent(widget.branch)}/$encodedPath';
  }

  /// README 图片的取法参数（基址 + 加速前缀 + 认证头）。
  ///
  /// 与 [SurfaceBridge.planRepoFileDownload] **同一套规则**
  ///（`repoFileAccelerated`）：
  ///
  /// - **加速（自定义通道 + 公开仓库，或私有仓库且用户已知情接受）** →
  ///   给 `raw` 基址 + 代理前缀，图片走 `代理 + raw`：
  ///   raw 不限流，而 Contents API 认证后也只有 5000 次/小时，一次 README
  ///   几十张图很容易吃掉配额。
  /// - **否则** → 都不给，界面退回 `imageLoader`（Contents API 取字节）。
  /// - **私有仓库**：raw 匿名是 404，走加速必须带令牌（通道会原样转发
  ///   `Authorization`），因此额外给出认证头 Future；公开仓库为 `null`。
  ({
    Uri? base,
    String? proxy,
    String? extProxy,
    Future<Map<String, String>>? headers
  }) _readmeImagePlan(String dir) {
    // README 图片是**独立的一类**：很多前缀式代理能转发 Release 附件，
    // 却转发不了仓库内图片，所以它有自己的开关。
    //
    // ★ 私有仓库与下载路径同规则：**知情接受后才允许**（见
    //   `repoFileAccelerated` 的 privateOk）。`Image.network` 本身支持
    //   headers（通道会原样转发 `Authorization`），令牌由下面的 headers
    //   Future 提供，所以这条路对私有仓库同样成立；未接受时照旧退回
    //   API 取字节（那条带令牌）。
    final bool accel = widget.surface.repoFileAccelerated(
      repoPrivate: widget.repoPrivate,
      size: null,
      scope: OgLAccelScope.readmeImage,
    );
    final List<String> prefixes = widget.surface.settings.settings
        .accelPrefixesFor(OgLAccelScope.readmeImage);
    if (!accel || prefixes.isEmpty) {
      return (
        base: null,
        proxy: null,
        extProxy: widget.surface.settings.settings
            .accelPrefixesFor(OgLAccelScope.readmeExternalImage)
            .firstOrNull,
        headers: null,
      );
    }
    final String encodedDir = dir
        .split('/')
        .where((String seg) => seg.isNotEmpty)
        .map(Uri.encodeComponent)
        .join('/');
    final String base = 'https://raw.githubusercontent.com/${widget.fullName}/'
        '${Uri.encodeComponent(widget.branch)}/'
        '${encodedDir.isEmpty ? '' : '$encodedDir/'}';
    // ★ B7-B-01（P0）：私有仓库的图片**绝不经第三方代理**——每张图都会把
    //   PAT 发给通道运营者，且 Image.network 无法做逐次确认与留痕。宁可
    //   图片显示不出来，也不零交互外泄令牌：加速命中时改走「API 取字节」
    //   （带令牌、目标始终是 api.github.com），代理前缀置空。
    if (widget.repoPrivate) {
      return (
        base: null,
        proxy: null,
        extProxy: widget.surface.settings.settings
            .accelPrefixesFor(OgLAccelScope.readmeExternalImage)
            .firstOrNull,
        headers: null,
      );
    }
    return (
      base: Uri.parse(base),
      proxy: prefixes.first,
      extProxy: widget.surface.settings.settings
          .accelPrefixesFor(OgLAccelScope.readmeExternalImage)
          .firstOrNull,
      headers: null,
    );
  }

  Future<Uint8List?> _readImageBytes(String path) async {
    if (path.isEmpty) {
      return null;
    }
    final String ref = widget.branch;
    try {
      final GhContent? content = await widget.surface.domain.api
          .content(widget.fullName, path, branch: ref);
      if (content == null) {
        return null;
      }
      final String encoding = '${content.raw['encoding'] ?? ''}';
      final String encoded = '${content.raw['content'] ?? ''}';
      // >1 MB 的图片 Contents API 不回内容（isTooLarge），如实退化为替代文本。
      if (encoded.isEmpty) {
        return null;
      }
      if (encoding == 'base64') {
        return base64Decode(encoded.replaceAll('\n', ''));
      }
      return Uint8List.fromList(utf8.encode(encoded));
    } catch (error) {
      OgLAppLog.instance.add('README', '图片取回失败：$path（$error）',
          severity: OgLNoticeSeverity.warning);
      return null;
    }
  }

  /// 相对路径 → 仓库内真实路径（处理 `./`、`../`、查询串与锚点）。
  static String _repoPath(String dir, String raw) {
    final String stripped = raw.split('?').first.split('#').first;
    final List<String> stack = <String>[
      for (final String seg in dir.split('/'))
        if (seg.isNotEmpty) seg,
    ];
    for (final String seg in Uri.decodeComponent(stripped).split('/')) {
      if (seg.isEmpty || seg == '.') {
        continue;
      }
      if (seg == '..') {
        if (stack.isNotEmpty) {
          stack.removeLast();
        }
        continue;
      }
      stack.add(seg);
    }
    return stack.join('/');
  }

  /// 目录部分（`a/b/c.md` → `a/b`）。
  static String _dirOf(String path) {
    final int i = path.lastIndexOf('/');
    return i <= 0 ? '' : path.substring(0, i);
  }

  Widget _readmeTile() {
    final String? md = _readme;
    if (md == null || md.trim().isEmpty) {
      return const SizedBox.shrink();
    }
    // 一次求值：取法判定（含加速范围判断）不该在同一个 build 里跑两遍 ——
    // 两次调用之间若设置变化，会拿到不自洽的 base / proxy 组合。
    final ({
      Uri? base,
      String? proxy,
      String? extProxy,
      Future<Map<String, String>>? headers
    }) plan = _readmeImagePlan('');
    return ExpansionTile(
      title: const Text('README'),
      subtitle: Text(repoT('expandCollapse')),
      childrenPadding:
          const EdgeInsets.fromLTRB(OgLSpace.lg, 0, OgLSpace.lg, OgLSpace.lg),
      children: <Widget>[
        ReadmeView(
          markdown: md,
          imageBase: plan.base,
          imageProxyPrefix: plan.proxy,
          externalImageProxyPrefix: plan.extProxy,
          imageHeaders: plan.headers,
          imageLoader: (String p) => _readImageBytes(_repoPath('', p)),
          onInvalidLink: (String m) => OgLNotifier.of(context).warning(m),
          onOpenLink: (Uri uri) {
            unawaited(openExternalLink(uri, tag: 'README'));
          },
        ),
      ],
    );
  }

  Widget _buildFileHeader(GhContent file) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      child: Row(
        children: <Widget>[
          IconButton(
            icon: const Icon(OgLIcons.arrowBack),
            tooltip: repoT('backToDir'),
            onPressed: () => setState(() => _file = null),
          ),
          Expanded(
            child: Text(
              file.path,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontFamily: kOglMonoFamily, fontSize: OgLFont.monoMd),
            ),
          ),
          if (!file.isTooLarge && widget.canWrite)
            IconButton(
              icon: const Icon(OgLIcons.editOutlined),
              tooltip: repoT('edit'),
              onPressed: () => _openEditor(file),
            ),
          OgLRepoMenuAction(
            items: <Md3MenuItem>[
              (
                label: repoT('copyPath'),
                onSelected: () => unawaited(_copyPath(file.path)),
              ),
              (
                label: repoT('openInBrowser'),
                onSelected: () => _openFileInBrowser(file),
              ),
              // 删除属写操作：仅在有 push 权限时出现（R3）。
              if (widget.canWrite)
                (
                  label: repoT('deleteFileAction'),
                  onSelected: () => unawaited(_deleteFromFile(file)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _deleteFromFile(GhContent file) => _deleteEntry(file);

  Future<void> _copyPath(String path) async {
    await ogLCopyText(path, tag: '路径');
    if (mounted) {
      _notifier.success(repoT('pathCopied'));
    }
  }

  void _openFileInBrowser(GhContent file) {
    final String? url = file.htmlUrl;
    if (url == null || url.isEmpty) {
      _notifier.warning(repoT('noOpenLink'));
      return;
    }
    unawaited(openLinkOrCopy(context, url, tag: repoT('file')));
  }

  static bool _isImage(String path) {
    final String lower = path.toLowerCase();
    for (final String ext in <String>[
      '.png',
      '.jpg',
      '.jpeg',
      '.gif',
      '.webp',
      '.bmp',
      '.ico',
    ]) {
      if (lower.endsWith(ext)) {
        return true;
      }
    }
    return false;
  }

  Widget _buildViewer(GhContent file, TextStyle codeStyle, OgLCodeTheme theme) {
    if (_isImage(file.path)) {
      final String? url = _rawUrlOf(file);
      if (url == null) {
        return OgLAsyncEmptyPane(
          icon: OgLIcons.imageNotSupportedOutlined,
          text: repoT('noImageUrl'),
        );
      }
      return Center(
        child: InteractiveViewer(
          minScale: 0.5,
          maxScale: 4,
          child: Image.network(
            url,
            fit: BoxFit.contain,
            // ★ 按屏幕宽度降采样解码：README 里常引用 4K 截图，全分辨率解码
            //   既吃内存（一张 12MP ≈ 48MB）又在首帧卡一次；按视口宽 ×3
            //   （最大 4x 缩放需留余量）解码即可。
            cacheWidth:
                (MediaQuery.sizeOf(context).width * 3).clamp(360, 2048).toInt(),
            loadingBuilder: (BuildContext context, Widget child,
                    ImageChunkEvent? progress) =>
                progress == null
                    ? child
                    : const Padding(
                        padding: EdgeInsets.all(OgLSpace.xl),
                        child: CircularProgressIndicator(),
                      ),
            errorBuilder:
                (BuildContext context, Object error, StackTrace? stack) =>
                    OgLAsyncEmptyPane(
              icon: OgLIcons.brokenImageOutlined,
              text: repoT('imageLoadFailed'),
            ),
          ),
        ),
      );
    }
    if (file.isTooLarge) {
      return OgLAsyncEmptyPane(
        icon: OgLIcons.warningAmberRounded,
        text: repoT('fileTooLarge'),
        action: FilledButton.tonal(
            onPressed: () => _openFileInBrowser(file),
            child: Text(repoT('openInBrowser'))),
      );
    }
    final String? text = file.text;
    if (text == null) {
      return OgLAsyncEmptyPane(
        icon: OgLIcons.helpOutline,
        text: repoT('noTextContent'),
        action: FilledButton.tonal(
            onPressed: () => _openFileInBrowser(file),
            child: Text(repoT('openInBrowser'))),
      );
    }
    if (file.path.toLowerCase().endsWith('.md')) {
      final ({
        Uri? base,
        String? proxy,
        String? extProxy,
        Future<Map<String, String>>? headers
      }) plan = _readmeImagePlan(_dirOf(file.path));
      return SingleChildScrollView(
        padding: const EdgeInsets.all(OgLSpace.lg),
        child: ReadmeView(
          markdown: text,
          imageBase: plan.base,
          imageProxyPrefix: plan.proxy,
          externalImageProxyPrefix: plan.extProxy,
          imageHeaders: plan.headers,
          imageLoader: (String p) =>
              _readImageBytes(_repoPath(_dirOf(file.path), p)),
          onInvalidLink: (String m) => OgLNotifier.of(context).warning(m),
          onOpenLink: (Uri uri) {
            unawaited(openExternalLink(uri, tag: repoT('file')));
          },
        ),
      );
    }
    // 交给库渲染（自带双向滚动 / 行号 / 高亮），不再自建滚动包裹层。
    return OgLCodeViewer(
      code: text,
      path: file.path,
      fontSize: codeStyle.fontSize ?? OgLFont.monoMd,
      highlight: true,
      codeTheme: theme,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final GhContent? file = _file;
    if (_busy && _operationStatus.isEmpty) {
      // 其余忙态（打开文件 / 新建）没有可读进度：维持转圈；
      // 带进度状态的写操作在下方列表顶部显示状态行，不遮住内容。
      return const Center(child: CircularProgressIndicator());
    }
    if (file != null) {
      return Column(
        children: <Widget>[
          _buildFileHeader(file),
          Expanded(
            child: _buildViewer(
              file,
              const TextStyle(
                  fontFamily: kOglMonoFamily, fontSize: OgLFont.monoMd),
              OgLCodeTheme.fromScheme(theme.colorScheme),
            ),
          ),
        ],
      );
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      // 「新建文件 / 目录」悬浮按钮：下滑收边（只露 1/4，点击弹出）、上滑弹回、近底部收起。
      floatingActionButton: widget.canWrite
          ? ScrollAwareAction(
              controller: _scroll,
              child: FloatingActionButton.extended(
                onPressed: _createFile,
                icon: const Icon(OgLIcons.add),
                label: Text(repoT('newFileOrDir')),
              ),
            )
          : null,
      body: Column(
        children: <Widget>[
          // 写操作进行中：列表顶部摊开进度状态（`_operationStatus`）。
          if (_busy && _operationStatus.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  OgLSpace.md, OgLSpace.sm, OgLSpace.md, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _operationStatus,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
          if (_path.isNotEmpty) _breadcrumb(context),
          Padding(
            padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg, OgLSpace.sm, OgLSpace.lg, OgLSpace.xxs),
            child: TextFormField(
              controller: _filter,
              onChanged: (String value) => setState(() {}),
              style: theme.textTheme.bodyMedium,
              decoration: InputDecoration(
                hintText: repoT('filterCurrentDir'),
                prefixIcon: const Icon(OgLIcons.search, size: OgLIconSize.sm),
                isDense: true,
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerHigh,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: OgLSpace.md,
                  vertical: OgLSpace.md,
                ),
                border: OutlineInputBorder(
                  borderRadius: OgLRadius.cLg,
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: OgLRadius.cLg,
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: OgLRadius.cLg,
                  borderSide: BorderSide(
                    color: theme.colorScheme.primary,
                    width: 1.5,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: _entries,
              builder: (BuildContext context, Widget? _) {
                final String q = _filter.text.trim().toLowerCase();
                // 排序结果按列表身份缓存：过滤框每敲一个字符只重跑过滤，
                // 不再对整目录做 O(n log n) 拷贝 + 排序（大目录逐字卡顿）。
                final List<GhContent> sorted = _sortedItems();
                final List<GhContent> shown = q.isEmpty
                    ? sorted
                    : sorted
                        .where((GhContent e) =>
                            ghPathName(e.path).toLowerCase().contains(q))
                        .toList();
                if (_entries.items.isEmpty && _entries.loading) {
                  // 批 1b：目录列表加载骨架化。
                  return const Align(
                      alignment: Alignment.topCenter,
                      child: OgLAsyncSkeleton(rows: 4));
                }
                if (_entries.items.isEmpty && _entries.error != null) {
                  return OgLAsyncErrorPane(
                    message: _entries.error!,
                    onRetry: _entries.refresh,
                  );
                }
                if (sorted.isEmpty) {
                  return OgLAsyncEmptyPane(
                    icon: OgLIcons.folderOpen,
                    text: repoT('dirEmpty'),
                    action: widget.canWrite
                        ? FilledButton.tonal(
                            onPressed: _createFile,
                            child: Text(repoT('newFile')))
                        : null,
                  );
                }
                return OgLRefreshIndicator(
                  onRefresh: () => _reload(),
                  child: CustomScrollView(
                    controller: _scroll,
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: <Widget>[
                      // 头部（常量级）：父目录 / README / 空态提示。
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            if (_path.isNotEmpty)
                              OgLMd3Row(
                                leading: const Icon(OgLIcons.arrowUpward),
                                title: repoT('parentDir'),
                                onTap: () {
                                  final int cut = _path.lastIndexOf('/');
                                  unawaited(_goTo(
                                      cut <= 0 ? '' : _path.substring(0, cut)));
                                },
                              ),
                            if (_path.isEmpty) _readmeTile(),
                            if (shown.isEmpty)
                              Padding(
                                padding: EdgeInsets.all(OgLSpace.xl),
                                child: Center(
                                    child: Text(repoT('noMatchingEntries'))),
                              )
                          ],
                        ),
                      ),
                      // 数据行：按需构建（长目录不再一次性构建）。
                      SliverList.builder(
                        itemCount: shown.length,
                        itemBuilder: (BuildContext context, int index) {
                          final GhContent entry = shown[index];
                          final OgLFileVisual visual = ogLFileVisualFor(
                            entry.path,
                            isDirectory: entry.isDirectory,
                          );
                          return OgLReveal(
                            delay: OgLAnim.staggerOf(context, index),
                            allowBlur: index < 6,
                            child: OgLListRow(
                              leading: OgLTonalIcon(
                                visual.icon,
                                color: visual.color,
                              ),
                              title: ghPathName(entry.path),
                              titleMono: true,
                              subtitle: entry.isDirectory
                                  ? null
                                  : ghSizeText(entry.size),
                              trailing: entry.isDirectory
                                  ? Icon(
                                      OgLIcons.chevronRight,
                                      size: OgLIconSize.sm,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    )
                                  : null,
                              onTap: () {
                                if (entry.isDirectory) {
                                  unawaited(_goTo(entry.path));
                                } else {
                                  _openEntryDefault(entry);
                                }
                              },
                              onLongPress: () =>
                                  unawaited(_showEntryMenu(entry)),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 议题 / PR
// ─────────────────────────────────────────────────────────────────────────────

// ─────────────────────────────────────────────────────────────────────────────
// 发布
// ─────────────────────────────────────────────────────────────────────────────

/// 标签 Tab：复用独立页面（内嵌 Scaffold，TabBarView 允许）。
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
