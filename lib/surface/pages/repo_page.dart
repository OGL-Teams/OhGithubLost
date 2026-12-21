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
import '../view/widgets/settings/settings_group.dart';
import './action_run_page.dart';
import './code_editor_page.dart';
import './commit_page.dart';
import './download_manager_page.dart';
import './file_preview_page.dart';
import './issue_page.dart';
import './new_issue_page.dart';
import './new_release_page.dart';
import './pull_page.dart';
import './release_detail_page.dart';
import './repo_insights_page.dart';
import './repo_stargazers_sheet.dart';
import './repo_tags_page.dart';
import './search_page.dart';
import './user_page.dart';
import './workflow_dispatch_page.dart';

/// 取 `repo` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'repo', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 每页条数（统一）。
const int _kPageSize = 30;

/// 重负载端点（发布 / Actions）每页条数。
///
/// 这两类响应**单条就很大**（发布含全部附件、Actions 含全部作业），
/// 按 30 条一次拉取会产出数百 KB 到数 MB 的响应体——既慢，又容易在弱网下中断。
const int _kHeavyPageSize = 10;

// ── 分级预加载（页面级登记）─────────────────────────────────────────────
// 本页是 **push 出来的路由**（首页 / 搜索页），所以作用域用 `route:repo:<fullName>`：
// push 方会用**同名**的 `OgLAnimPreloadBoundary` 把本页包起来 —— pop 即整组取消、
// 归还额度（见 `dashboard_page._openRepo` / `search_page._open`）。
// 档位口径全在 `widgets/anim/anim_preload.dart` 的策略表里；这里只登记。

/// 本页的路由作用域（`route:repo:<fullName>`）。
///
/// ★ 跨文件约定：`dashboard_page` / `search_page` 的 push 侧用**同一条**字符串 ——
/// 只有逐字一致，父子两层才是同一个作用域。
String _preloadGroupOf(String fullName) => 'route:repo:$fullName';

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

/// 菜单项（label + onSelected；onSelected 为 null 表示禁用）。
typedef Md3MenuItem = ({String label, VoidCallback? onSelected});

class _Md3MenuAction extends StatelessWidget {
  const _Md3MenuAction({required this.items});

  final List<Md3MenuItem> items;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      icon: const Icon(Icons.more_vert),
      tooltip: _t('more'),
      onSelected: (int index) => items[index].onSelected?.call(),
      itemBuilder: (BuildContext context) => <PopupMenuEntry<int>>[
        for (int i = 0; i < items.length; i++)
          PopupMenuItem<int>(
            value: i,
            enabled: items[i].onSelected != null,
            child: Text(items[i].label),
          ),
      ],
    );
  }
}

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
        group: _preloadGroupOf(_full),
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
        _t('readFailedWritePerm', {'error': ogLUserError(error)}),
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
          .result('仓库', target ? _t('starred') : _t('unstarred'), _full);
      ogLStarChanged();
      if (mounted) {
        setState(() => _starred = target);
        _notifier.success(target ? _t('starred') : _t('unstarred'));
      }
    } catch (error) {
      // 页面可能已在请求返回前退出（星标后立刻返回列表是高频操作）：
      // 在已 dispose 的 State 上弹通知会抛异常。
      if (mounted) {
        _notifier.warning(_t('actionFailed', {'error': ogLUserError(error)}));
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
        _notifier.warning(_t('tokenExitCancelled', <String, Object?>{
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
          message: _t('downloadQueuedZip', {'branch': _branch}));
    } catch (error) {
      if (mounted) {
        _notifier
            .warning(_t('downloadFailedZip', {'error': ogLUserError(error)}));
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
        _notifier.warning(_t('forkFailed', {'error': ogLUserError(error)}));
      }
      return;
    }
    if (!mounted) {
      return;
    }
    if (me.toLowerCase() == owner.toLowerCase()) {
      _notifier.warning(_t('forkSelfNotAllowed'));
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
          title: Text(_t('forkTitle')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(_t('forkDesc', {'full': _full})),
              const SizedBox(height: OgLSpace.md),
              TextField(
                controller: nameCtl,
                decoration: InputDecoration(
                  labelText: _t('forkName'),
                  prefixIcon: const Icon(Icons.drive_file_rename_outline),
                ),
              ),
              const SizedBox(height: OgLSpace.sm),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  _t('forkDefaultBranchOnly'),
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
              child: Text(_t('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(_t('fork')),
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
      OgLAppLog.instance.result(_t('repo'), _t('forked'), forked.fullName);
      if (mounted) {
        _notifier.success(_t('forkedAs', {'name': forked.fullName}));
      }
    } catch (error) {
      if (mounted) {
        _notifier.warning(_t('forkFailed', {'error': ogLUserError(error)}));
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
      _notifier.success(_t('cloneUrlCopied'));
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
        _notifier.warning(_t('branchesFailed', {'error': ogLUserError(error)}));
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
      builder: (BuildContext sheetContext) => _BranchSheet(
        branches: branches,
        current: _branch,
        defaultBranch: _repo.defaultBranch,
      ),
    );
    if (picked == null || !mounted) {
      return;
    }
    final String next =
        picked == _kDefaultBranchMark ? _repo.defaultBranch : picked;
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
      _IssuesTab(
        key: ValueKey<String>('issues-$_repoEpoch'),
        surface: widget.surface,
        fullName: _full,
        canWrite: canWrite,
      ),
      _PullsTab(
        key: ValueKey<String>('pulls-$_repoEpoch'),
        surface: widget.surface,
        fullName: _full,
      ),
      _ReleasesTab(
        key: ValueKey<String>('rel-$_repoEpoch-$branchKey'),
        surface: widget.surface,
        fullName: _full,
        branch: _branch,
        canWrite: canWrite,
      ),
      _BranchesTab(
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
      _CommitsTab(
        key: ValueKey<String>('cmt-$_repoEpoch-$branchKey'),
        surface: widget.surface,
        fullName: _full,
        branch: _branch,
      ),
      _ActionsTab(
        key: ValueKey<String>('act-$_repoEpoch-$branchKey'),
        surface: widget.surface,
        fullName: _full,
        branch: _branch,
        canWrite: canWrite,
      ),
      if (showSettingsTab)
        _RepoSettingsTab(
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
                  _repo.isPrivate ? Icons.lock_outline : Icons.folder_outlined,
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
              icon: const Icon(Icons.search),
              tooltip: _t('searchInRepo'),
              onPressed: () => unawaited(_openSearch()),
            ),
            // 星标态用角标提示当前仓库已收藏；0 = 不显示。
            Badge(
              isLabelVisible: _starred,
              child: IconButton(
                icon: Icon(_starred ? Icons.star : Icons.star_border),
                tooltip: _starred ? _t('unstar') : _t('star'),
                onPressed: _starBusy ? null : _toggleStar,
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              tooltip: _t('more'),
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
                  child: Text(_t('forkTitle')),
                ),
                PopupMenuItem<String>(
                  value: 'zip',
                  child: Text(_t('downloadZip')),
                ),
                PopupMenuItem<String>(
                  value: 'clone',
                  child: Text(_t('copyCloneUrl')),
                ),
                PopupMenuItem<String>(
                  value: 'insights',
                  child: Text(_t('detailInfo')),
                ),
                PopupMenuItem<String>(
                  value: 'browser',
                  child: Text(_t('openInBrowser')),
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
              _GitUserAvatar(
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
                        Icon(Icons.commit, size: OgLIconSize.xs, color: accent),
                        const SizedBox(width: OgLSpace.xxs),
                        Flexible(
                          child: Text(
                            '${_t('commits')} ${date(_lastCommitAt)}',
                            style: style,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: OgLSpace.md),
                        Icon(Icons.local_offer_outlined,
                            size: OgLIconSize.xs, color: accent),
                        const SizedBox(width: OgLSpace.xxs),
                        Flexible(
                          child: Text(
                            '${_t('releases')} $releaseText',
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
                                    _starred ? Icons.star : Icons.star_border,
                                    size: OgLIconSize.xs,
                                    color: _starred
                                        ? theme.colorScheme.primary
                                        : accent,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(starsText, style: style),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: OgLSpace.sm),
                        Icon(Icons.call_split,
                            size: OgLIconSize.xs, color: accent),
                        const SizedBox(width: 3),
                        Text('${_repo.forks}', style: style),
                        const SizedBox(width: OgLSpace.sm),
                        Icon(Icons.visibility_outlined,
                            size: OgLIconSize.xs, color: accent),
                        const SizedBox(width: 3),
                        Text('${_repo.watchers}', style: style),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, size: OgLIconSize.sm, color: accent),
            ],
          ),
        ),
      ),
    );
  }

  /// 打开用户主页（仓库所有者头像 / 列表作者头像共用）。
  Future<void> _openUser(String login) =>
      _pushUserPage(context, widget.surface, login);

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
          watchers: _repo.watchers,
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
      label: _t('selectBranch'),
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
                    Icons.account_tree_outlined,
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
                          shown.isEmpty ? _t('defaultBranch') : shown,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isDefault) ...<Widget>[
                        const SizedBox(width: OgLSpace.sm),
                        OgLStatusPill(_t('defaultLabel')),
                      ],
                    ],
                  ),
                ),
                Icon(
                  Icons.unfold_more,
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
    OgLAppLog.instance.result('仓库', _t('branchSwitched'), next);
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
      _notifier.info(_t('backToRootBecausePathMissing', <String, Object?>{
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
const String _kDefaultBranchMark = '\u0000default';

/// 分支选择弹层（搜索 + 列表）。
class _BranchSheet extends StatefulWidget {
  const _BranchSheet({
    required this.branches,
    required this.current,
    required this.defaultBranch,
  });

  final List<GhBranch> branches;
  final String current;
  final String defaultBranch;

  @override
  State<_BranchSheet> createState() => _BranchSheetState();
}

class _BranchSheetState extends State<_BranchSheet> {
  String _filter = '';
  final TextEditingController _branchFilter = TextEditingController();

  @override
  void dispose() {
    _branchFilter.dispose();
    super.dispose();
  }

  /// 过滤结果缓存：分支可能有上千条，`build` 里每帧全量 where + toLowerCase
  /// 是纯浪费（输入框每敲一个字也只该过滤一次）。
  List<GhBranch>? _shownCache;
  String? _shownForFilter;
  List<GhBranch>? _shownForBranches;

  List<GhBranch> _shown() {
    final List<GhBranch>? cached = _shownCache;
    if (cached != null &&
        _shownForFilter == _filter &&
        identical(_shownForBranches, widget.branches)) {
      return cached;
    }
    final String needle = _filter.trim().toLowerCase();
    final List<GhBranch> out = needle.isEmpty
        ? widget.branches
        : widget.branches
            .where((GhBranch b) => b.name.toLowerCase().contains(needle))
            .toList();
    _shownCache = out;
    _shownForFilter = _filter;
    _shownForBranches = widget.branches;
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<GhBranch> shown = _shown();
    final String current =
        widget.current.isEmpty ? widget.defaultBranch : widget.current;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: OgLSpace.sm),
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: OgLRadius.cPill,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg,
                OgLSpace.md,
                OgLSpace.sm,
                OgLSpace.sm,
              ),
              child: Row(
                children: <Widget>[
                  const OgLTonalIcon(Icons.account_tree_outlined),
                  const SizedBox(width: OgLSpace.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(_t('selectBranch'),
                            style: theme.textTheme.titleMedium),
                        Text(
                          '${_t('branches')} · ${widget.branches.length}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: _t('close'),
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  OgLSpace.lg, 0, OgLSpace.lg, OgLSpace.sm),
              child: TextFormField(
                controller: _branchFilter,
                onChanged: (String value) => setState(() => _filter = value),
                decoration: InputDecoration(
                  labelText: _t('searchBranch'),
                  prefixIcon: const Icon(Icons.search, size: OgLIconSize.sm),
                  suffixIcon: _filter.isEmpty
                      ? null
                      : IconButton(
                          tooltip: _t('close'),
                          icon: const Icon(Icons.close, size: OgLIconSize.sm),
                          onPressed: () {
                            _branchFilter.clear();
                            setState(() => _filter = '');
                          },
                        ),
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: shown.isEmpty
                  ? OgLAsyncEmptyPane(
                      icon: Icons.account_tree_outlined,
                      text: _t('noMatchingBranch'),
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: shown.length,
                      separatorBuilder: (BuildContext context, int index) =>
                          const Divider(
                        height: 1,
                        indent: OgLSpace.lg + 40,
                        endIndent: OgLSpace.lg,
                      ),
                      itemBuilder: (BuildContext context, int index) {
                        final GhBranch branch = shown[index];
                        final bool isCurrent = branch.name == current;
                        final bool isDefault =
                            branch.name == widget.defaultBranch;
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: OgLSpace.lg,
                          ),
                          leading: OgLTonalIcon(
                            branch.isProtected
                                ? Icons.lock_outline
                                : Icons.account_tree_outlined,
                            tone: isCurrent ? OgLTone.primary : OgLTone.neutral,
                          ),
                          title: Row(
                            children: <Widget>[
                              Flexible(
                                child: Text(
                                  branch.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    fontWeight: isCurrent
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                              if (isDefault) ...<Widget>[
                                const SizedBox(width: OgLSpace.sm),
                                OgLStatusPill(_t('defaultLabel')),
                              ],
                            ],
                          ),
                          subtitle: Text(
                            ghShortSha(branch.sha),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontFamily: kOglMonoFamily,
                            ),
                          ),
                          trailing: isCurrent
                              ? Icon(Icons.check,
                                  color: theme.colorScheme.primary)
                              : null,
                          onTap: () => Navigator.of(context).pop(branch.name),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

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
Widget _pagedBody<T>(
  BuildContext context,
  PagedController<T> paged,
  Widget Function(BuildContext context, T item, int index) itemBuilder, {
  required String emptyText,
  IconData emptyIcon = Icons.inbox_outlined,
  Widget? emptyAction,
  List<T>? items,
  ScrollController? controller,
}) {
  final List<T> list = items ?? paged.items;
  if (paged.items.isEmpty && paged.loading) {
    // 批 1b：列表首屏加载骨架化（与最终行同形）。
    return const Align(
        alignment: Alignment.topCenter, child: OgLAsyncSkeleton(rows: 4));
  }
  // 错误优先于一切：有 error 就显示错误面板（可重试）。
  // 此前只判 `items.isEmpty && error != null` —— 若上一页成功、本页失败，
  // items 里还留着旧数据，错误会被"吃掉"，用户看到的是旧列表而不知请求已失败。
  if (paged.error != null) {
    return OgLAsyncErrorPane(message: paged.error!, onRetry: paged.refresh);
  }
  if (paged.items.isEmpty) {
    return OgLAsyncEmptyPane(
      icon: emptyIcon,
      text: emptyText,
      action: emptyAction,
    );
  }
  final Widget listView = ListView.separated(
    controller: controller,
    physics: const AlwaysScrollableScrollPhysics(),
    itemCount: list.length + (paged.done ? 0 : 1),
    separatorBuilder: (BuildContext context, int index) => const Divider(
      height: 1,
      thickness: 1,
    ),
    itemBuilder: (BuildContext context, int index) {
      if (index == list.length) {
        return Padding(
          padding: const EdgeInsets.all(OgLSpace.md),
          child: Center(
            child: paged.loading
                ? const Center(child: OgLInlineSpinner())
                : OutlinedButton(
                    onPressed: paged.loadMore,
                    child: Text(_t('loadMore', {'count': paged.items.length})),
                  ),
          ),
        );
      }
      return OgLReveal(
        delay: OgLAnim.staggerOf(context, index),
        allowBlur: index < 6,
        child: itemBuilder(context, list[index], index),
      );
    },
  );
  // 移动端国际惯例：滚动到距底部约一屏 1/3 时自动取下一页；
  // 仍保留下拉刷新与"加载更多"按钮（失败/手动兜底）。
  return OgLRefreshIndicator(
    onRefresh: paged.refresh,
    child: NotificationListener<ScrollNotification>(
      onNotification: (ScrollNotification notification) {
        if (notification.metrics.pixels >=
                notification.metrics.maxScrollExtent - 300 &&
            !paged.loading &&
            !paged.done) {
          unawaited(paged.loadMore());
        }
        return false;
      },
      child: listView,
    ),
  );
}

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
      RepoFilePhase.preparing => _t('opPreparing'),
      RepoFilePhase.reading => _t('opReading'),
      RepoFilePhase.uploading => _t('opUploading'),
      RepoFilePhase.committing => _t('opCommitting'),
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
        return _t('alreadyExists');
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
        _t('repo'),
        ogLDiagnoseBatch(result),
        severity: OgLNoticeSeverity.warning,
        logLevel: 'ERR',
      );
      for (final RepoFileItemResult item in result.items) {
        if (item.ok) {
          continue;
        }
        OgLAppLog.instance.add(
          _t('repo'),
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
              '${_t('andNMoreFiles', {'count': '${entry.value.length - 3}'})}';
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
              group: _preloadGroupOf(widget.fullName),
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
        _notifier.warning(_t('pathNotFound', {'path': path}));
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
        _notifier.warning(_t('readFailed', {'error': ogLUserError(error)}));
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
                    ? Icons.image_outlined
                    : Icons.preview_outlined,
              ),
              title: OgLI18n.instance.t('common', ogLPreviewKindKey(kind)),
              trailing: Chip(label: Text(_t('defaultAction'))),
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
              leading: const Icon(Icons.edit_outlined),
              title: OgLI18n.instance.t('common', 'openInEditor'),
              subtitle: ogLCanEditAsText(kind) ? null : _t('binaryNoEdit'),
              onTap: ogLCanEditAsText(kind)
                  ? () {
                      Navigator.of(sheetContext).pop();
                      unawaited(_openEditor(entry));
                    }
                  : null,
            ),
            // ③ 浏览器
            OgLMd3Row(
              leading: const Icon(Icons.public),
              title: _t('openInBrowser'),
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
        _notifier.warning(_t('readFailedFileGone'));
        return;
      }
      setState(() => _file = content);
    } catch (error) {
      if (mounted) {
        _notifier.warning(_t('readFailed', {'error': ogLUserError(error)}));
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
      _notifier.warning(_t('readFailed', {'error': ogLUserError(error)}));
      return;
    }
    _busy = false;
    if (!mounted) return;
    final String? latestText = latest?.text;
    if (latest == null ||
        latest.isDirectory ||
        latest.isTooLarge ||
        latestText == null) {
      _notifier.warning(_t('readFailedEditor'));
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
      _notifier.warning(_t('noWritePerm'));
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
            title: Text(directory ? _t('newDirectory') : _t('newFile')),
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
                      labelText: _t('pathLabel'),
                      hintText: _t('pathHint'),
                      helperText: _t('pathHintSlash'),
                      errorText: pathError,
                    ),
                  ),
                  const SizedBox(height: OgLSpace.md),
                  if (directory)
                    Text(_t('gitkeepHint'))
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
                        labelText: _t('contentRequired'),
                        errorText: contentError,
                      ),
                    ),
                  const SizedBox(height: OgLSpace.sm),
                  Text(
                    _t('pathCharsetHint'),
                    style: TextStyle(fontSize: OgLFont.monoSm),
                  ),
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(_t('cancel')),
              ),
              FilledButton(
                onPressed: canCreate
                    ? () => Navigator.of(dialogContext).pop(true)
                    : null,
                child: Text(_t('create')),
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
      _notifier.warning(_t('alreadyExists', {'path': path}));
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
          (String shownErr) => _t('branchCreateFailed', {'error': shownErr}),
        );
        return;
      }
      OgLAppLog.instance.result(
        '仓库',
        directory ? _t('dirCreated') : _t('fileCreated'),
        path,
      );
      if (!mounted) {
        return;
      }
      _notifier.success(
        directory
            ? _t('createdDir', {'path': raw})
            : _t('createdPath', {'path': path}),
      );
      await _reload();
    } catch (error) {
      // 服务契约是"永不抛"；这里兜底，任何漏网异常仍以同一文案提示。
      if (mounted) {
        _notifier
            .warning(_t('branchCreateFailed', {'error': ogLUserError(error)}));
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
      _notifier.warning(_t('noWritePerm'));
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
        title: Text(_t('deleteFileAction')),
        content: Text(_t('deleteFileDesc', {'path': entry.path})),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_t('delete')),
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
          (String shownErr) => _t('branchDeleteFailed', {'error': shownErr}),
        );
        return;
      }
      OgLAppLog.instance.result('仓库', _t('branchDeleted'), entry.path);
      if (!mounted) {
        return;
      }
      if (_file?.path == entry.path) {
        setState(() => _file = null);
      }
      _notifier.success(_t('deletedPath', {'path': entry.path}));
      await _reload();
    } catch (error) {
      // 服务契约是"永不抛"；这里兜底，任何漏网异常仍以同一文案提示。
      if (mounted) {
        _notifier
            .warning(_t('branchDeleteFailed', {'error': ogLUserError(error)}));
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
          _notifier.warning(_t('dirTooLarge'));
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
        _notifier.warning(_t('readDirFailed', {'error': ogLUserError(error)}));
      }
      return;
    }
    if (!mounted) {
      return;
    }
    if (paths.isEmpty) {
      _notifier.warning(_t('noDeletableFiles'));
      return;
    }
    if (!mounted) {
      return;
    }
    final bool? confirmed = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('deleteDirAction')),
        content: Text(
          _t('deleteDirDesc', {'path': entry.path, 'count': paths.length}) +
              _t('deleteDirDesc2'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_t('delete')),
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
      _operationStatus = _t('opPreparing');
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
          (String shownErr) => _t('deleteDirFailed', {'error': shownErr}),
        );
        return;
      }
      OgLAppLog.instance.result('仓库', _t('dirDeleted'),
          _t('dirDeletedMeta', {'path': entry.path, 'count': paths.length}));
      if (!mounted) {
        return;
      }
      _notifier.success(_t('dirDeletedPath', {'path': entry.path}));
      await _reload();
    } catch (error) {
      // 服务契约是"永不抛"；这里兜底，任何漏网异常仍以同一文案提示。
      if (mounted) {
        _notifier
            .warning(_t('deleteDirFailed', {'error': ogLUserError(error)}));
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
      _notifier.warning(_t('noWritePerm'));
      return;
    }
    if (entry.isDirectory) {
      _notifier.warning(_t('renameDirUnsupported'));
      return;
    }
    final TextEditingController target =
        TextEditingController(text: entry.path);
    final bool? ok = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('renameFileTitle')),
        content: TextField(
          controller: target,
          autofocus: true,
          decoration: InputDecoration(
            labelText: _t('newPath'),
            helperText: _t('pathCharsetHintShort'),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_t('rename')),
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
      _notifier.warning(_t('gitkeepNotRenamable'));
      return;
    }
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _operationStatus = _t('opPreparing');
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
          (String shownErr) => _t('branchRenameFailed', {'error': shownErr}),
        );
        return;
      }
      OgLAppLog.instance
          .result('仓库', _t('branchRenamed'), '${entry.path} → $next');
      if (!mounted) {
        return;
      }
      _notifier.success(_t('renamedTo', {'path': next}));
      await _reload();
    } catch (error) {
      // 服务契约是"永不抛"；这里兜底，任何漏网异常仍以同一文案提示。
      if (mounted) {
        _notifier
            .warning(_t('branchRenameFailed', {'error': ogLUserError(error)}));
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
      _notifier.warning(_t('noDownloadLink'));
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
          _notifier.warning(_t('tokenExitCancelled', <String, Object?>{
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
          message: _t('addedToDownload', {'name': ghPathName(entry.path)}));
    } catch (error) {
      if (mounted) {
        _notifier
            .warning(_t('addDownloadFailed', {'error': ogLUserError(error)}));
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
              _detailRow(theme, _t('pathLabel'), entry.path),
              _detailRow(theme, _t('typeLabel'),
                  entry.isDirectory ? _t('dir') : _t('file')),
              if (!entry.isDirectory)
                _detailRow(theme, _t('sizeLabel'), ghSizeText(entry.size)),
              _detailRow(theme, 'SHA', entry.sha.isEmpty ? '—' : entry.sha),
              if (url.isNotEmpty) _detailRow(theme, _t('directLink'), url),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () async {
              await ogLCopyText(entry.path, tag: '路径');
              if (dialogContext.mounted) {
                Navigator.of(dialogContext).pop();
                _notifier.success(_t('pathCopied'));
              }
            },
            child: Text(_t('copyPath')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(_t('close')),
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
              subtitle: Text(entry.isDirectory ? _t('dir') : _t('file')),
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
                leading: const Icon(Icons.download_outlined),
                title: Text(_t('download')),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(_downloadEntry(entry));
                },
              ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text(_t('detailInfo')),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _showEntryDetails(entry);
              },
            ),
            if (widget.canWrite && !entry.isDirectory)
              ListTile(
                leading: const Icon(Icons.drive_file_rename_outline),
                title: Text(_t('rename')),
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
                      ? _t('deleteDirAction')
                      : _t('deleteFileAction'),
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
          TextButton(onPressed: () => _goTo(''), child: Text(_t('rootDir'))),
          for (int i = 0; i < parts.length; i++) ...<Widget>[
            Icon(Icons.chevron_right,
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
      subtitle: Text(_t('expandCollapse')),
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
            icon: const Icon(Icons.arrow_back),
            tooltip: _t('backToDir'),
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
              icon: const Icon(Icons.edit_outlined),
              tooltip: _t('edit'),
              onPressed: () => _openEditor(file),
            ),
          _Md3MenuAction(
            items: <Md3MenuItem>[
              (
                label: _t('copyPath'),
                onSelected: () => unawaited(_copyPath(file.path)),
              ),
              (
                label: _t('openInBrowser'),
                onSelected: () => _openFileInBrowser(file),
              ),
              // 删除属写操作：仅在有 push 权限时出现（R3）。
              if (widget.canWrite)
                (
                  label: _t('deleteFileAction'),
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
      _notifier.success(_t('pathCopied'));
    }
  }

  void _openFileInBrowser(GhContent file) {
    final String? url = file.htmlUrl;
    if (url == null || url.isEmpty) {
      _notifier.warning(_t('noOpenLink'));
      return;
    }
    unawaited(openLinkOrCopy(context, url, tag: _t('file')));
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
          icon: Icons.image_not_supported_outlined,
          text: _t('noImageUrl'),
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
              icon: Icons.broken_image_outlined,
              text: _t('imageLoadFailed'),
            ),
          ),
        ),
      );
    }
    if (file.isTooLarge) {
      return OgLAsyncEmptyPane(
        icon: Icons.warning_amber_rounded,
        text: _t('fileTooLarge'),
        action: FilledButton.tonal(
            onPressed: () => _openFileInBrowser(file),
            child: Text(_t('openInBrowser'))),
      );
    }
    final String? text = file.text;
    if (text == null) {
      return OgLAsyncEmptyPane(
        icon: Icons.help_outline,
        text: _t('noTextContent'),
        action: FilledButton.tonal(
            onPressed: () => _openFileInBrowser(file),
            child: Text(_t('openInBrowser'))),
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
            unawaited(openExternalLink(uri, tag: _t('file')));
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
                icon: const Icon(Icons.add),
                label: Text(_t('newFileOrDir')),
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
                hintText: _t('filterCurrentDir'),
                prefixIcon: const Icon(Icons.search, size: OgLIconSize.sm),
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
                    icon: Icons.folder_open,
                    text: _t('dirEmpty'),
                    action: widget.canWrite
                        ? FilledButton.tonal(
                            onPressed: _createFile, child: Text(_t('newFile')))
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
                                leading: const Icon(Icons.arrow_upward),
                                title: _t('parentDir'),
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
                                    child: Text(_t('noMatchingEntries'))),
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
                                      Icons.chevron_right,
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

class _IssuesTab extends StatefulWidget {
  const _IssuesTab({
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
  State<_IssuesTab> createState() => _IssuesTabState();
}

class _IssuesTabState extends State<_IssuesTab> {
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
        perPage: _kPageSize,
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
      OgLNotifier.of(context).warning(_t('noWritePerm'));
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
      OgLNotifier.of(context).info(_t('issueCreated'));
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
        title: Text(_t('closeIssue', {'number': number})),
        content: Text(_t('closeIssueHint')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_t('close')),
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
      OgLAppLog.instance.result('议题', _t('issueClosed'), '#$number');
      // 关闭议题成功确认（依赖 4-1 的 success 语气 SnackBar）。
      if (mounted) {
        OgLNotifier.of(context).success(_t('issueClosed'));
      }
      await _paged.refresh();
    } catch (error) {
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('closeFailed', {'error': ogLUserError(error)}));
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
                icon: const Icon(Icons.add),
                label: Text(_t('newIssue')),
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
                    value: 'open', label: Text(_t('openState'))),
                ButtonSegment<String>(
                    value: 'closed', label: Text(_t('issueClosed'))),
                ButtonSegment<String>(value: 'all', label: Text(_t('all'))),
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
                if (visible.isEmpty && !_paged.done && !_paged.loading) {
                  WidgetsBinding.instance.addPostFrameCallback(
                      (_) => unawaited(_paged.loadMore()));
                }
                return _pagedBody<Map<String, dynamic>>(
                  context,
                  _paged,
                  (BuildContext context, Map<String, dynamic> item, int index) {
                    final int number = ghInt(item, 'number');
                    final String login = ghLogin(item);
                    return OgLMd3Row(
                      leading: _GitUserAvatar(
                        login: login,
                        avatarUrl: _avatarUrlOfUserField(item),
                        onTap: login.trim().isEmpty
                            ? null
                            : () => unawaited(_pushUserPage(
                                  context,
                                  widget.surface,
                                  login,
                                )),
                      ),
                      title: '#$number ${ghStr(item, 'title')}',
                      // ★ 标题 → 议题详情应用栏共享元素（跨页组件变形）。
                      titleWidget: OgLSharedTitle(
                        tag: ogLSharedTagIssueTitle(widget.fullName, number),
                        child: Text(
                          '#$number ${ghStr(item, 'title')}',
                          style: Theme.of(context).textTheme.bodyLarge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      subtitle: _t('issueMeta', <String, Object?>{
                        'author': ghLogin(item),
                        'comments': ghInt(item, 'comments'),
                        'date': ghDate(item, 'created_at')
                      }),
                      trailing:
                          ghStr(item, 'state') == 'open' && widget.canWrite
                              ? IconButton(
                                  icon: const Icon(Icons.task_alt),
                                  tooltip: _t('close'),
                                  onPressed: () => _close(number),
                                )
                              : const Icon(Icons.chevron_right),
                      onTap: () => unawaited(_openIssue(item)),
                    );
                  },
                  emptyIcon: Icons.task_alt,
                  emptyText:
                      _state == 'all' ? _t('noIssues') : _t('noIssuesFiltered'),
                  controller: _scroll,
                  emptyAction: FilledButton.tonal(
                      onPressed: _create, child: Text(_t('newIssue'))),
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

class _PullsTab extends StatefulWidget {
  const _PullsTab({super.key, required this.surface, required this.fullName});

  final SurfaceBridge surface;
  final String fullName;

  @override
  State<_PullsTab> createState() => _PullsTabState();
}

class _PullsTabState extends State<_PullsTab> {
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
        perPage: _kPageSize,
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
                  value: 'open', label: Text(_t('openState'))),
              ButtonSegment<String>(
                  value: 'closed', label: Text(_t('issueClosed'))),
              ButtonSegment<String>(value: 'all', label: Text(_t('all'))),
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
                _pagedBody<Map<String, dynamic>>(
              context,
              _paged,
              (BuildContext context, Map<String, dynamic> item, int index) {
                final String login = ghLogin(item);
                return OgLMd3Row(
                  leading: _GitUserAvatar(
                    login: login,
                    avatarUrl: _avatarUrlOfUserField(item),
                    onTap: login.trim().isEmpty
                        ? null
                        : () => unawaited(
                              _pushUserPage(context, widget.surface, login),
                            ),
                  ),
                  title: '#${ghInt(item, 'number')} ${ghStr(item, 'title')}',
                  titleWidget: OgLSharedTitle(
                    tag: ogLSharedTagPullTitle(
                        widget.fullName, ghInt(item, 'number')),
                    child: Text(
                      '#${ghInt(item, 'number')} ${ghStr(item, 'title')}',
                      style: Theme.of(context).textTheme.bodyLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  subtitle: _t('prMeta', {
                    'author': ghLogin(item),
                    'date': ghDate(item, 'created_at')
                  }),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _openPull(item),
                );
              },
              emptyIcon: Icons.call_merge,
              emptyText:
                  _state == 'all' ? _t('noPulls') : _t('noPullsFiltered'),
            ),
          ),
        ),
      ],
    );
  }
}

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

class _ReleasesTab extends StatefulWidget {
  const _ReleasesTab({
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
  State<_ReleasesTab> createState() => _ReleasesTabState();
}

class _ReleasesTabState extends State<_ReleasesTab> {
  late final PagedController<GhRelease> _paged = PagedController<GhRelease>(
    loader: (int page) async {
      final List<GhRelease> list = await widget.surface.domain.api.releases(
        widget.fullName,
        perPage: _kHeavyPageSize,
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
    cacheKey: 'releases:${widget.fullName}',
    // 必须与 loader 的 per_page 一致：否则 done 判定（list.length < pageSize）
    // 会在第一页就成立（10 < 30），列表被截断到 10 条且永远不出「加载更多」。
    pageSize: _kHeavyPageSize,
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
          .success(_t('releaseCreated', {'tag': created.tagName}));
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
                icon: const Icon(Icons.add),
                label: Text(_t('newRelease')),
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
                prefixIcon: const Icon(Icons.search, size: OgLIconSize.sm),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close, size: OgLIconSize.md),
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
                    icon: Icons.search_off,
                    text: _t('noMatchingEntries'),
                  );
                }
                return _pagedBody<GhRelease>(
                  context,
                  _paged,
                  (BuildContext context, GhRelease release, int index) {
                    final List<String> marks = <String>[
                      if (release.isDraft) _t('draft'),
                      if (release.isPrerelease) _t('prerelease'),
                    ];
                    final String relTitle = release.tagName +
                        (release.name == null || release.name!.isEmpty
                            ? ''
                            : ' · ${release.name}');
                    return OgLMd3Row(
                      leading: const Icon(Icons.new_releases_outlined),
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
                          _t('releasePublishedAt', {
                            'date': release.publishedAt!
                                .toIso8601String()
                                .split('T')
                                .first,
                          }),
                        if (marks.isNotEmpty) marks.join(' / '),
                        _t('releaseAssetsCount',
                            {'count': release.assets.length}),
                      ].join(' · '),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => unawaited(_openDetail(release)),
                    );
                  },
                  emptyIcon: Icons.new_releases_outlined,
                  emptyText: _t('noReleases'),
                  controller: _scroll,
                  emptyAction: widget.canWrite
                      ? FilledButton.tonal(
                          onPressed: _create,
                          child: Text(_t('newRelease')),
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

// ─────────────────────────────────────────────────────────────────────────────
// 分支
// ─────────────────────────────────────────────────────────────────────────────

class _BranchesTab extends StatefulWidget {
  const _BranchesTab({
    super.key,
    required this.surface,
    required this.fullName,
    required this.defaultBranch,
    required this.onBranchChanged,
    required this.onBranchDeleted,
    required this.canWrite,
  });
  final SurfaceBridge surface;
  final String fullName;
  final String defaultBranch;

  /// 分支重命名/创建成功（父页据此更新当前浏览分支，避免继续用旧名 404）。
  final void Function(String oldName, String newName) onBranchChanged;

  /// 分支被删除成功（父页据此切回默认分支）。
  final void Function(String deletedName) onBranchDeleted;

  /// 是否有写权限（R3：无 push 权限则不给"新建 / 重命名 / 删除分支"入口）。
  final bool canWrite;
  @override
  State<_BranchesTab> createState() => _BranchesTabState();
}

class _BranchesTabState extends State<_BranchesTab> {
  late final PagedController<GhBranch> _paged = PagedController<GhBranch>(
    loader: (int page) => widget.surface.domain.api.branches(
      widget.fullName,
      perPage: _kPageSize,
      page: page,
    ),
    cacheKey: 'branches:${widget.fullName}',
    keyOf: (GhBranch b) => b.name,
    onManualRefresh: () => widget.surface.domain.api.invalidateReadCache(),
  );
  final TextEditingController _createName = TextEditingController();
  final TextEditingController _renameName = TextEditingController();
  final TextEditingController _search = TextEditingController();
  String _query = '';

  /// 列表滚动位置：`ScrollAwareAction` 读它判定「收边 / 弹回 / 近底部」。
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => unawaited(_paged.refresh()));
  }

  @override
  void dispose() {
    _paged.dispose();
    _createName.dispose();
    _renameName.dispose();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!widget.canWrite) {
      OgLNotifier.of(context).warning(_t('noWritePerm'));
      return;
    }
    _createName.clear();
    final String? input = await ogLShowDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('newBranch')),
        content: TextField(
          controller: _createName,
          autofocus: true,
          decoration: InputDecoration(
            labelText: _t('branchName'),
            hintText: 'feature/xxx',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(_createName.text),
            child: Text(_t('create')),
          ),
        ],
      ),
    );
    final String trimmed = input?.trim() ?? '';
    if (trimmed.isEmpty || !mounted) {
      return;
    }
    try {
      await widget.surface.domain.api.createBranch(
        widget.fullName,
        name: trimmed,
        fromBranch: widget.defaultBranch,
      );
      OgLAppLog.instance.result(_t('branches'), _t('branchCreated'), trimmed);
      await _paged.refresh();
      if (!mounted) {
        return;
      }
      widget.onBranchChanged('', trimmed);
    } catch (error) {
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('branchCreateFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  Future<void> _rename(GhBranch branch) async {
    if (!widget.canWrite) {
      OgLNotifier.of(context).warning(_t('noWritePerm'));
      return;
    }
    _renameName.text = branch.name;
    final String? input = await ogLShowDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('renameBranch')),
        content: TextField(
          controller: _renameName,
          autofocus: true,
          decoration: InputDecoration(labelText: _t('newName')),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(_renameName.text),
            child: Text(_t('rename')),
          ),
        ],
      ),
    );
    final String trimmed = input?.trim() ?? '';
    if (trimmed.isEmpty || trimmed == branch.name || !mounted) {
      return;
    }
    try {
      await widget.surface.domain.api
          .renameBranch(widget.fullName, branch.name, trimmed);
      OgLAppLog.instance.result(
          _t('branches'), _t('branchRenamed'), '${branch.name} → $trimmed');
      await _paged.refresh();
      if (!mounted) {
        return;
      }
      widget.onBranchChanged(branch.name, trimmed);
      OgLNotifier.of(context).success(_t('branchRenamed'));
    } catch (error) {
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('branchRenameFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  Future<void> _delete(GhBranch branch) async {
    if (!widget.canWrite) {
      OgLNotifier.of(context).warning(_t('noWritePerm'));
      return;
    }
    final bool? confirmed = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('deleteBranchTitle')),
        content: Text(_t('deleteBranchDesc', {'name': branch.name})),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_t('delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    try {
      await widget.surface.domain.api
          .deleteBranch(widget.fullName, branch.name);
      OgLAppLog.instance
          .result(_t('branches'), _t('branchDeleted'), branch.name);
      await _paged.refresh();
      if (!mounted) {
        return;
      }
      widget.onBranchDeleted(branch.name);
      OgLNotifier.of(context).success(_t('branchDeleted'));
    } catch (error) {
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('branchDeleteFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      // 「新建分支」悬浮按钮：下滑收边、上滑弹回，近底部收起。
      floatingActionButton: widget.canWrite
          ? ScrollAwareAction(
              controller: _scroll,
              child: FloatingActionButton.extended(
                onPressed: _create,
                icon: const Icon(Icons.add),
                label: Text(_t('newBranch')),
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
                prefixIcon: const Icon(Icons.search, size: OgLIconSize.sm),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close, size: OgLIconSize.md),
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
                final List<GhBranch> filtered = _query.isEmpty
                    ? _paged.items
                    : _paged.items
                        .where((GhBranch b) =>
                            b.name.toLowerCase().contains(_query))
                        .toList();
                if (filtered.isEmpty && _query.isNotEmpty) {
                  return OgLAsyncEmptyPane(
                    icon: Icons.search_off,
                    text: _t('noMatchingBranch'),
                  );
                }
                return _pagedBody<GhBranch>(
                  context,
                  _paged,
                  (BuildContext context, GhBranch branch, int index) {
                    final bool isDefault = branch.name == widget.defaultBranch;
                    return OgLMd3Row(
                      leading: Icon(
                        branch.isProtected
                            ? Icons.lock_outline
                            : Icons.account_tree_outlined,
                      ),
                      title: branch.name,
                      subtitle: '${ghShortSha(branch.sha)}'
                          '${isDefault ? _t('defaultBranchTag') : ''}'
                          '${branch.isProtected ? _t('protectedTag') : ''}',
                      // ★ 4A P1-1：R3 只读用户不显示写入口菜单（与 FAB/空态一致）。
                      trailing: widget.canWrite
                          ? _Md3MenuAction(
                              items: <Md3MenuItem>[
                                (
                                  label: _t('rename'),
                                  onSelected: isDefault
                                      ? null
                                      : () => unawaited(_rename(branch)),
                                ),
                                (
                                  label: _t('delete'),
                                  onSelected: isDefault
                                      ? null
                                      : () => unawaited(_delete(branch)),
                                ),
                              ],
                            )
                          : const Icon(Icons.chevron_right),
                    );
                  },
                  emptyIcon: Icons.account_tree_outlined,
                  emptyText: _t('noBranches'),
                  controller: _scroll,
                  emptyAction: widget.canWrite
                      ? FilledButton.tonal(
                          onPressed: _create, child: Text(_t('newBranch')))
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

// ─────────────────────────────────────────────────────────────────────────────
// 提交
// ─────────────────────────────────────────────────────────────────────────────

class _CommitsTab extends StatefulWidget {
  const _CommitsTab({
    required this.surface,
    required this.fullName,
    required this.branch,
    super.key,
  });

  final SurfaceBridge surface;
  final String fullName;
  final String branch;

  @override
  State<_CommitsTab> createState() => _CommitsTabState();
}

class _CommitsTabState extends State<_CommitsTab> {
  late final PagedController<GhCommit> _paged = PagedController<GhCommit>(
    loader: (int page) => widget.surface.domain.api.commits(
      widget.fullName,
      branch: widget.branch,
      perPage: _kPageSize,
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
      builder: (BuildContext context, Widget? _) => _pagedBody<GhCommit>(
        context,
        _paged,
        (BuildContext context, GhCommit commit, int index) {
          final String login = (commit.authorLogin ?? '').trim();
          return OgLMd3Row(
            leading: _GitUserAvatar(
              login: login,
              avatarUrl: _avatarUrlOfCommit(commit),
              onTap: login.isEmpty
                  ? null
                  : () => unawaited(
                        _pushUserPage(context, widget.surface, login),
                      ),
            ),
            title: commit.subject,
            titleWidget: OgLSharedTitle(
              tag: ogLSharedTagCommitTitle(widget.fullName, commit.sha),
              child: Text(
                commit.subject,
                style: Theme.of(context).textTheme.bodyLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            subtitle: '${ghCommitAuthor(commit)} · '
                '${commit.date?.toIso8601String().split('T').first ?? ''} · '
                '${ghShortSha(commit.sha)}',
            trailing: const Icon(Icons.chevron_right),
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
        emptyIcon: Icons.history,
        emptyText: _t('noCommits'),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Actions
// ─────────────────────────────────────────────────────────────────────────────

class _ActionsTab extends StatefulWidget {
  const _ActionsTab({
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
  State<_ActionsTab> createState() => _ActionsTabState();
}

class _ActionsTabState extends State<_ActionsTab> {
  String _filter = 'all';
  late final PagedController<Map<String, dynamic>> _paged =
      PagedController<Map<String, dynamic>>(
    loader: _load,
    keyOf: (Map<String, dynamic> m) => ghInt(m, 'id'),
    cacheKey: 'actions:${widget.fullName}:${widget.branch}',
    // 同上：与 per_page 对齐，避免第一页即判 done。
    pageSize: _kHeavyPageSize,
    onManualRefresh: () => widget.surface.domain.api.invalidateReadCache(),
  );

  Future<List<Map<String, dynamic>>> _load(int page) =>
      widget.surface.domain.api.workflowRuns(
        widget.fullName,
        branch: widget.branch,
        perPage: _kHeavyPageSize,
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
      OgLNotifier.of(context).info(_t('workflowTriggered'));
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
      return Icons.sync;
    }
    switch (conclusion) {
      case 'success':
        return Icons.check_circle;
      case 'failure':
      case 'timed_out':
        return Icons.error;
      case 'cancelled':
      case 'skipped':
        return Icons.cancel;
      default:
        return Icons.help_outline;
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
                        onPressed: _dispatch, child: Text(_t('manualTrigger'))),
                    const SizedBox(width: OgLSpace.md),
                  ],
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          for (final MapEntry<String, String> entry
                              in <String, String>{
                            'all': _t('all'),
                            'running': _t('runInProgress'),
                            'success': _t('runSuccess'),
                            'failure': _t('runFailed'),
                          }.entries)
                            Padding(
                              padding:
                                  const EdgeInsets.only(right: OgLSpace.sm),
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
                      icon: Icons.filter_alt_off_outlined,
                      text: _t('noRunsFiltered'),
                    )
                  : _pagedBody<Map<String, dynamic>>(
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
                          title: ghStr(run, 'display_title').isEmpty
                              ? ghStr(run, 'name')
                              : ghStr(run, 'display_title'),
                          titleWidget: OgLSharedTitle(
                            tag: ogLSharedTagRunTitle(
                                widget.fullName, ghInt(run, 'id')),
                            child: Text(
                              ghStr(run, 'display_title').isEmpty
                                  ? ghStr(run, 'name')
                                  : ghStr(run, 'display_title'),
                              style: Theme.of(context).textTheme.bodyLarge,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          subtitle:
                              '${ghStr(run, 'name')} · ${ghStr(run, 'event')} · '
                              '${status.isEmpty ? '—' : status}'
                              '${conclusion.isEmpty ? '' : ' / $conclusion'}',
                          trailing: const Icon(Icons.chevron_right),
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
                      emptyIcon: Icons.play_circle_outline,
                      emptyText: _t('noWorkflowRuns'),
                      items: shown,
                    ),
            ),
          ],
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 仓库设置
// ─────────────────────────────────────────────────────────────────────────────

class _RepoSettingsTab extends StatefulWidget {
  const _RepoSettingsTab({
    required this.surface,
    required this.repo,
    required this.onRepoChanged,
  });

  final SurfaceBridge surface;
  final GhRepo repo;
  final ValueChanged<GhRepo> onRepoChanged;

  @override
  State<_RepoSettingsTab> createState() => _RepoSettingsTabState();
}

class _RepoSettingsTabState extends State<_RepoSettingsTab>
    with AutomaticKeepAliveClientMixin {
  late final TextEditingController _name =
      TextEditingController(text: widget.repo.name);
  final TextEditingController _cname = TextEditingController();

  /// 仓库描述的临时值（点击行弹编辑框，确认后落状态，保存时提交）。
  String? _descriptionValue;

  /// 主页 URL 的临时值。
  String? _homepageValue;

  /// Topics 的临时值（已归一化的小写列表）。
  List<String> _topicsValue = const <String>[];

  /// 仓库对象是否真的带 topics 字段（列表/搜索入口可能没有）。
  bool _topicsKnown = false;

  bool _busy = false;
  Future<Map<String, dynamic>?>? _pagesFuture;

  /// 自定义域名的初始值（异步读回后记录，用于脏检查）。
  String? _cnameInitial;

  String get _full => widget.repo.fullName;

  /// 所有可编辑草稿（仓库名 / 描述 / 主页 / Topics / CNAME）是否有未保存改动；
  /// 可见性开关即时生效带确认，不进入草稿。CNAME 初始值未读回时非空输入也算脏。
  bool get _dirty =>
      _name.text != widget.repo.name ||
      _descriptionValue != (widget.repo.description ?? '') ||
      _homepageValue != (widget.repo.homepage ?? '') ||
      _topicsValue.join(',') != _topicsOf(widget.repo).join(',') ||
      _cname.text.trim() != (_cnameInitial ?? '').trim();

  /// 返回前的「放弃确认」（复用 `code_editor_page` 分片的既有文案，语义一致）。
  Future<bool?> _confirmDiscard() => ogLConfirmDiscardChanges(context);

  void _onFieldChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant _RepoSettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 仓库改名（fullName 变化）：分支下拉/Pages 未来缓存都是按旧路径取的。
    // Pages 在 _saveBasic 里已按新路径重建；分支缓存一并作废。
    if (oldWidget.repo.fullName != widget.repo.fullName) {
      _branchesFuture = null;
    }
    // ★ 3批C P1-1：fresh 仓库对象晚到/更新时，同步「用户尚未改动」的字段，
    //   避免把旧/空 topics、description 回写覆盖服务端。
    if (oldWidget.repo != widget.repo) {
      if (_descriptionValue == (oldWidget.repo.description ?? '')) {
        _descriptionValue = widget.repo.description ?? '';
      }
      if (_homepageValue == (oldWidget.repo.homepage ?? '')) {
        _homepageValue = widget.repo.homepage ?? '';
      }
      if (_topicsValue.join(',') == _topicsOf(oldWidget.repo).join(',')) {
        _topicsValue = _topicsOf(widget.repo);
      }
      if (widget.repo.raw.containsKey('topics')) {
        _topicsKnown = true;
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _name.addListener(_onFieldChanged);
    _cname.addListener(_onFieldChanged);
    _descriptionValue = widget.repo.description ?? '';
    _homepageValue = widget.repo.homepage ?? '';
    _topicsValue = _topicsOf(widget.repo);
    _topicsKnown = widget.repo.raw.containsKey('topics');
    _pagesFuture = _loadPages();
    unawaited(_loadCname());
  }

  @override
  void dispose() {
    _name.removeListener(_onFieldChanged);
    _cname.removeListener(_onFieldChanged);
    _name.dispose();
    _cname.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>?> _loadPages([String? fullName]) async {
    try {
      return await widget.surface.domain.api.pagesInfo(fullName ?? _full);
    } on GhNotFoundException {
      // 只有 404 才是「未启用 Pages」；403/限流/断网照常抛出交给错误分支。
      return null;
    }
  }

  Future<void> _loadCname() async {
    try {
      final String? cname = await widget.surface.domain.api.readCname(_full);
      if (mounted && cname != null) {
        setState(() {
          _cnameInitial = cname;
          // 用户在异步读回前已经输入时，不覆盖其草稿。
          if (_cname.text.isEmpty) {
            _cname.text = cname;
          }
        });
      }
    } catch (_) {
      // 大多数仓库没有自定义域名。
    }
  }

  Future<void> _saveBasic() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final GhRepo updated = await widget.surface.domain.api.updateRepo(
        _full,
        name: _name.text.trim().isEmpty ? null : _name.text.trim(),
        description: _descriptionValue?.trim() ?? '',
        homepage: _homepageValue?.trim() ?? '',
        topics: _topicsKnown ? _topicsValue : null,
      );
      OgLAppLog.instance.result('仓库', _t('basicInfoUpdated'), _full);
      if (mounted) {
        setState(() {
          // 服务端返回值回显：改名（可能被规范化）与其余字段一并刷新。
          if (_name.text != updated.name) {
            _name.text = updated.name;
          }
          _descriptionValue = updated.description ?? '';
          _homepageValue = updated.homepage ?? '';
          _topicsValue = _topicsOf(updated);
          if (updated.raw.containsKey('topics')) {
            _topicsKnown = true;
          }
          // 改名后 Pages 地址随仓库路径变化，按新路径重新拉取。
          _pagesFuture = _loadPages(updated.fullName);
        });
        widget.onRepoChanged(updated);
        OgLNotifier.of(context).success(_t('saved'));
      }
    } catch (error) {
      _notifyError('saveFailed', error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 从仓库 raw 里取 topics（不扩展 GhRepo 模型）。
  static List<String> _topicsOf(GhRepo repo) {
    final Object? topics = repo.raw['topics'];
    if (topics is List<Object?>) {
      return topics.whereType<String>().toList(growable: false);
    }
    return const <String>[];
  }

  /// 归一化 Topics 输入：GitHub 只接受小写字母 / 数字 / 连字符。
  ///
  /// 返回（合法列表, 被丢弃的个数）；空串、重复项都收掉。
  static (List<String>, int) _normalizeTopics(String input) {
    final RegExp valid = RegExp(r'^[a-z0-9][a-z0-9-]*$');
    final List<String> result = <String>[];
    int dropped = 0;
    for (final String raw in input.split(RegExp(r'[,\s]+'))) {
      final String topic = raw.trim().toLowerCase();
      if (topic.isEmpty) {
        continue;
      }
      if (!valid.hasMatch(topic) || result.contains(topic)) {
        dropped++;
        continue;
      }
      result.add(topic);
    }
    return (result, dropped);
  }

  /// 弹多行编辑框；确认返回输入值，取消返回 null。
  Future<String?> _promptText({
    required String title,
    required String hint,
    required String initial,
    int maxLines = 3,
    TextInputType? keyboardType,
  }) {
    final TextEditingController controller =
        TextEditingController(text: initial);
    return ogLShowDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          maxLines: maxLines,
          autofocus: true,
          keyboardType: keyboardType,
          decoration: InputDecoration(
            hintText: hint,
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: Text(_t('confirm')),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }

  /// 统一失败提示：取当前语言的人话错误，带 mounted 守卫。
  void _notifyError(String key, Object error) {
    if (mounted) {
      OgLNotifier.of(context).warning(
        _t(key, {'error': ogLUserError(error)}),
      );
    }
  }

  /// 危险操作确认框：标题 + 后果说明 + 可选红色确认按钮。
  Future<bool?> _confirmDanger({
    required String title,
    required String message,
    String? confirmLabel,
    bool destructive = true,
  }) {
    return ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: Theme.of(dialogContext).colorScheme.error,
                  )
                : null,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmLabel ?? _t('confirm')),
          ),
        ],
      ),
    );
  }

  /// 仓库描述：行控件点开编辑框，确认落状态（随「保存基本信息」提交）。
  Future<void> _editDescription() async {
    final String? next = await _promptText(
      title: _t('editDescription'),
      hint: _t('editDescriptionDesc'),
      initial: _descriptionValue ?? '',
      maxLines: 4,
    );
    if (next == null || !mounted) {
      return;
    }
    setState(() => _descriptionValue = next);
  }

  /// 主页 URL：同描述模式。
  Future<void> _editHomepage() async {
    final String? next = await _promptText(
      title: _t('editHomepage'),
      hint: _t('editHomepageDesc'),
      initial: _homepageValue ?? '',
      maxLines: 1,
      keyboardType: TextInputType.url,
    );
    if (next == null || !mounted) {
      return;
    }
    setState(() => _homepageValue = next);
  }

  /// Topics：逗号 / 空格分隔 → 归一化 → 回显 chips。
  Future<void> _editTopics() async {
    final String? next = await _promptText(
      title: _t('editTopics'),
      hint: _t('editTopicsDesc'),
      initial: _topicsValue.join(', '),
      maxLines: 2,
    );
    if (next == null || !mounted) {
      return;
    }
    final (List<String> topics, int dropped) = _normalizeTopics(next);
    setState(() => _topicsValue = topics);
    if (dropped > 0) {
      OgLNotifier.of(context)
          .info(_t('topicsInvalidIgnored', {'count': dropped}));
    }
  }

  /// 可见性切换（**危险操作**：二次确认 + 影响面说明）。
  Future<void> _setVisibility(bool priv) async {
    if (_busy) {
      return;
    }
    if (priv == widget.repo.isPrivate) {
      return;
    }
    final bool? confirmed = await _confirmDanger(
      title: _t('visibility'),
      message: priv
          ? _t('visibilityChangeConfirmPrivate', {'full': _full})
          : _t('visibilityChangeConfirmPublic', {'full': _full}),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      final GhRepo updated =
          await widget.surface.domain.api.updateRepo(_full, private: priv);
      OgLAppLog.instance.result('仓库', _t('visibilityChanged'), _full);
      if (mounted) {
        widget.onRepoChanged(updated);
        OgLNotifier.of(context).success(_t('visibilityChanged'));
      }
    } catch (error) {
      _notifyError('saveFailed', error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 转移仓库（**危险操作**：二次确认 + 输入目标账号名）。
  Future<void> _transferRepo() async {
    if (_busy) {
      return;
    }
    final String? owner = await _promptText(
      title: _t('transferTitle'),
      hint: _t('transferNewOwnerLabel'),
      initial: '',
      maxLines: 1,
    );
    if (owner == null || !mounted) {
      return;
    }
    final String target = owner.trim();
    if (target.isEmpty) {
      OgLNotifier.of(context).info(_t('transferNewOwnerRequired'));
      return;
    }
    final bool? confirmed = await _confirmDanger(
      title: _t('transferTitle'),
      message: '${_t('transferDesc', {'full': _full})}\n\n'
          '${_t('transferWarning')}\n${_t('transferTo', {'owner': target})}',
      confirmLabel: _t('transferTo', {'owner': target}),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.surface.domain.api.transferRepo(_full, newOwner: target);
      OgLAppLog.instance.result(
        '仓库',
        _t('transferred', {'owner': target}),
        _full,
      );
      if (mounted) {
        // 202 = 待对方接受，仓库此刻仍在本账号名下；不退出详情页，
        // 不谎称已换址（B3-A-05）。
        OgLNotifier.of(context).success(_t('transferred', {'owner': target}));
      }
    } catch (error) {
      _notifyError('transferFailed', error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 分支列表（默认分支下拉用；懒加载一次）。
  Future<List<GhBranch>>? _branchesFuture;

  /// 设置默认分支（GitHub 侧 PATCH default_branch）。
  Future<void> _setDefaultBranch(String branch) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final GhRepo updated = await widget.surface.domain.api.updateRepo(
        _full,
        defaultBranch: branch,
      );
      if (mounted) {
        widget.onRepoChanged(updated);
        OgLNotifier.of(context).success(_t('saved'));
      }
    } catch (error) {
      _notifyError('saveFailed', error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 归档 / 取消归档（归档后仓库只读，属重要状态变更）。
  Future<void> _toggleArchive() async {
    if (_busy) {
      return;
    }
    final bool target = !widget.repo.isArchived;
    final bool? ok = await _confirmDanger(
      title: target ? _t('archiveRepo') : _t('unarchiveRepo'),
      message: target ? _t('archiveConfirm') : _t('unarchiveConfirm'),
      confirmLabel: OgLI18n.instance.t('common', 'confirm'),
      destructive: false,
    );
    if (ok != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      final GhRepo updated = await widget.surface.domain.api.updateRepo(
        _full,
        archived: target,
      );
      if (mounted) {
        widget.onRepoChanged(updated);
        OgLNotifier.of(context).success(_t('saved'));
      }
    } catch (error) {
      _notifyError('saveFailed', error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _saveCname() async {
    if (_busy) {
      return;
    }
    final String domain = _cname.text.trim();
    if (domain.isEmpty) {
      OgLNotifier.of(context).info(_t('domainRequired'));
      return;
    }
    setState(() => _busy = true);
    // 列表/搜索来的 repo 可能没有 defaultBranch（空串）。空串原样放进 PATCH body
    // 会 422；传 null 让服务端走默认分支（读路径本来就忽略空串）。
    final String? cnameBranch =
        widget.repo.defaultBranch.isEmpty ? null : widget.repo.defaultBranch;
    try {
      final GhContent? existing = await widget.surface.domain.api
          .content(_full, 'CNAME', branch: cnameBranch);
      if (existing == null) {
        await widget.surface.domain.api.putContent(
          _full,
          'CNAME',
          content: '$domain\n',
          message: 'chore: configure custom domain',
          branch: cnameBranch,
        );
      } else {
        final GhWriteResult result =
            await widget.surface.domain.api.putContentLocked(
          _full,
          'CNAME',
          content: '$domain\n',
          message: 'chore: configure custom domain',
          baseSha: existing.sha,
          branch: cnameBranch,
        );
        if (!result.ok) {
          // ★ 4A P1-5：detail 里是领域层原始异常文本，界面只放人话，
          //   原始值进日志（此前直接把「写入失败：NetException…」显示给用户）。
          if (result.detail != null) {
            OgLAppLog.instance.add(
              'CNAME',
              result.detail!,
              severity: OgLNoticeSeverity.warning,
            );
          }
          if (mounted) {
            OgLNotifier.of(context).warning(
              _t('cnameSaveFailed', {
                'error': ogLUserError(
                  result.detail ?? ghWriteConflictText(result.conflict),
                ),
              }),
            );
          }
          return;
        }
      }
      OgLAppLog.instance.result('仓库', _t('cnameSaved'), domain);
      if (mounted) {
        setState(() {
          _cname.text = domain;
          _cnameInitial = domain;
        });
        OgLNotifier.of(context).success(_t('cnameSavedShort'));
      }
    } catch (error) {
      _notifyError('cnameSaveFailed', error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 启用 / 停用 Pages：统一成功与失败反馈，并重新拉取状态。
  Future<void> _setPagesEnabled(bool enable) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      if (enable) {
        await widget.surface.domain.api
            .enablePages(_full, branch: widget.repo.defaultBranch);
      } else {
        await widget.surface.domain.api.disablePages(_full);
      }
      OgLAppLog.instance.result(
          '仓库', _t(enable ? 'pagesEnabled' : 'pagesDisabledHint'), _full);
      if (mounted) {
        setState(() => _pagesFuture = _loadPages());
        OgLNotifier.of(context).success(
          _t(enable ? 'pagesEnabledHint' : 'pagesDisabledHint'),
        );
      }
    } catch (error) {
      _notifyError(enable ? 'enableFailed' : 'disableFailed', error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 删除仓库（**危险操作**：说明后果 + 输入仓库名才放行）。
  Future<void> _deleteRepo() async {
    if (_busy) {
      return;
    }
    final TextEditingController typed = TextEditingController();
    bool matched = false;
    final bool? confirmed = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) =>
            AlertDialog(
          title: Text(_t('deleteRepo')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(_t('deleteRepoDesc', {'full': _full})),
              const SizedBox(height: OgLSpace.md),
              Text(_t('deleteTypeConfirm', {'name': widget.repo.name})),
              const SizedBox(height: OgLSpace.sm),
              TextField(
                controller: typed,
                autofocus: true,
                onChanged: (String value) {
                  final bool next = value.trim() == widget.repo.name;
                  if (next != matched) {
                    setDialogState(() => matched = next);
                  }
                },
                decoration: InputDecoration(hintText: widget.repo.name),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(_t('cancel')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
              ),
              onPressed:
                  matched ? () => Navigator.of(dialogContext).pop(true) : null,
              child: Text(_t('deleteForever')),
            ),
          ],
        ),
      ),
    ).whenComplete(typed.dispose);
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.surface.domain.api.deleteRepo(_full);
      OgLAppLog.instance.add('仓库', _t('repoDeleted', {'full': _full}),
          severity: OgLNoticeSeverity.warning);
      if (mounted) {
        // 带返回值：调用方（首页 / 搜索）据此刷新，已删仓库不再留在列表里。
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      _notifyError('deleteRepoFailed', error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 字段标题下的只读预览（空值显示提示文案）。
  Widget _fieldPreview(String value, String hint) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding:
          const EdgeInsets.fromLTRB(OgLSpace.lg, 0, OgLSpace.lg, OgLSpace.sm),
      child: Text(
        value.trim().isEmpty ? hint : value,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  // ★ 保持存活：TabBarView 会销毁不可见标签页。本页表单是 State 级草稿
  //   （输入到一半的改名/描述/homepage/topics/CNAME），被销毁即静默丢失，
  //   PopScope 的「放弃修改？」拦截也随之失效。切走不销毁。
  @override
  bool get wantKeepAlive => true;

  /// 设置页顶部的仓库概览卡：一眼确认正在修改哪个仓库（名称 / 可见性 /
  /// 默认分支 / 体量），避免在长表单里"改错仓库"。
  Widget _settingsOverview(ThemeData theme) {
    final ColorScheme scheme = theme.colorScheme;
    Widget metric(IconData icon, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: OgLIconSize.xs, color: scheme.onSurfaceVariant),
            const SizedBox(width: OgLSpace.xxs),
            Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        );
    return Container(
      padding: const EdgeInsets.all(OgLSpace.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: OgLRadius.cLg,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                widget.repo.isPrivate
                    ? Icons.lock_outline
                    : Icons.folder_outlined,
                size: OgLIconSize.md,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: OgLSpace.sm),
              Expanded(
                child: Text(
                  widget.repo.fullName,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              OgLStatusPill(
                widget.repo.isPrivate
                    ? _t('privateRepo')
                    : OgLI18n.instance.t('gists_page', 'public'),
              ),
            ],
          ),
          const SizedBox(height: OgLSpace.sm),
          Wrap(
            spacing: OgLSpace.md,
            runSpacing: OgLSpace.xxs,
            children: <Widget>[
              metric(Icons.star_border, '${widget.repo.stars}'),
              metric(
                Icons.call_split,
                '${widget.repo.forks}',
              ),
              metric(
                Icons.account_tree_outlined,
                '${_t('defaultBranchLabel')}: ${widget.repo.defaultBranch}',
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ThemeData theme = Theme.of(context);
    // 返回拦截：表单有未保存内容时先确认再离开（该标签页在仓库页内，
    // 拦截的是整个仓库页的后退，效果与代码编辑器一致）。
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop) {
          return;
        }
        final NavigatorState navigator = Navigator.of(context);
        final bool? leave = await _confirmDiscard();
        if (leave == true && mounted) {
          navigator.pop();
        }
      },
      child: ListView(
        padding: const EdgeInsets.all(OgLSpace.lg),
        children: <Widget>[
          // 仓库设置属 **admin** 级操作（改名/Pages/CNAME 都需要管理员权限）。
          // push-only 协作者与游客此前能看到整页表单，点下去才 403；现在直接说明。
          if (widget.repo.canAdmin != true)
            OgLAsyncEmptyPane(
              icon: Icons.lock_outline,
              text: _t('settingsNeedAdmin'),
            )
          else ...<Widget>[
            _settingsOverview(theme),
            const SizedBox(height: OgLSpace.lg),
            Text(_t('basicInfo'), style: theme.textTheme.titleMedium),
            const SizedBox(height: OgLSpace.sm),
            TextField(
              controller: _name,
              decoration: InputDecoration(
                labelText: _t('repoName'),
              ),
            ),
            const SizedBox(height: OgLSpace.md),
            Text(_t('detailInfo'), style: theme.textTheme.titleMedium),
            const SizedBox(height: OgLSpace.sm),
            OgLSettingsActionRow(
              title: _t('description'),
              onTap: _busy ? () {} : () => unawaited(_editDescription()),
            ),
            _fieldPreview(_descriptionValue ?? '', _t('editDescriptionDesc')),
            OgLSettingsActionRow(
              title: _t('homepageLabel'),
              onTap: _busy ? () {} : () => unawaited(_editHomepage()),
            ),
            _fieldPreview(_homepageValue ?? '', _t('editHomepageDesc')),
            OgLSettingsActionRow(
              title: _t('topicsLabel'),
              onTap: _busy ? () {} : () => unawaited(_editTopics()),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  OgLSpace.lg, 0, OgLSpace.lg, OgLSpace.sm),
              child: _topicsValue.isEmpty
                  ? Text(
                      _t('topicsEmptyHint'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  : Wrap(
                      spacing: OgLSpace.xxs,
                      runSpacing: OgLSpace.xxs,
                      children: <Widget>[
                        for (final String topic in _topicsValue)
                          Chip(
                            label: Text(topic),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: OgLSpace.md),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: _busy ? null : _saveBasic,
                child: Text(_t('saveBasicInfo')),
              ),
            ),
            const Divider(height: 32),
            // ── 可见性：即时生效（带确认），不随「保存基本信息」提交 ──
            Text(_t('visibility'), style: theme.textTheme.titleMedium),
            const SizedBox(height: OgLSpace.sm),
            // 写操作在途：可见性开关进禁用态（AbsorbPointer 吞事件 + 降透明度，
            // 不再用「空回调假可交互」）。OgLSettingsSwitchRow.onChanged 为
            // 非空类型、定义在 widgets 层（本批次改动范围外），故在调用点禁用。
            Opacity(
              opacity: _busy ? 0.55 : 1.0,
              child: AbsorbPointer(
                absorbing: _busy,
                child: OgLSettingsSwitchRow(
                  title: _t('privateRepo'),
                  subtitle: widget.repo.isPrivate
                      ? _t('privateHint')
                      : _t('publicHint'),
                  value: widget.repo.isPrivate,
                  onChanged: (bool value) => _setVisibility(value),
                ),
              ),
            ),
            const SizedBox(height: OgLSpace.md),
            const Divider(height: 32),
            // ── 其他仓库设置（此前只有改名/描述、Pages、CNAME、删除）──
            // GitHub 网页端还有两项最常用的：默认分支、归档。
            Text(_t('otherSettings'), style: theme.textTheme.titleMedium),
            const SizedBox(height: OgLSpace.sm),
            Text(
              _t('defaultBranchLabel'),
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: OgLSpace.xxs),
            FutureBuilder<List<GhBranch>>(
              future: _branchesFuture ??=
                  widget.surface.domain.api.branches(_full, perPage: 100),
              builder: (BuildContext context,
                  AsyncSnapshot<List<GhBranch>> snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return Text(_t('reading'));
                }
                if (snapshot.hasError) {
                  return Text(
                    _t('branchesFailed', {
                      'error': ogLUserError(snapshot.error ?? ''),
                    }),
                    style: TextStyle(color: theme.colorScheme.error),
                  );
                }
                final List<GhBranch> list = snapshot.data ?? const <GhBranch>[];
                if (list.isEmpty) {
                  return Text(_t('notEnabled'));
                }
                final String current = widget.repo.defaultBranch;
                final bool exists = list.any((GhBranch b) => b.name == current);
                return DropdownButtonFormField<String>(
                  // ★ 第8批：FormField 的 initialValue 只在首次挂载生效——
                  //   改默认分支后 widget 重建但下拉仍显示旧值。用 key 重建。
                  key: ValueKey<String>('default-branch-$current'),
                  initialValue: exists ? current : null,
                  isExpanded: true,
                  decoration: const InputDecoration(),
                  items: <DropdownMenuItem<String>>[
                    for (final GhBranch b in list)
                      DropdownMenuItem<String>(
                        value: b.name,
                        child: Text(b.name),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (String? value) {
                          if (value != null && value != current) {
                            unawaited(_setDefaultBranch(value));
                          }
                        },
                );
              },
            ),
            const SizedBox(height: OgLSpace.md),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    widget.repo.isArchived
                        ? _t('archivedHint')
                        : _t('archiveHint'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: OgLSpace.md),
                OutlinedButton(
                  onPressed: _busy ? null : () => unawaited(_toggleArchive()),
                  child: Text(
                    widget.repo.isArchived
                        ? _t('unarchiveRepo')
                        : _t('archiveRepo'),
                  ),
                ),
              ],
            ),
            const Divider(height: 32),
            Text(_t('pagesSection'), style: theme.textTheme.titleMedium),
            const SizedBox(height: OgLSpace.sm),
            FutureBuilder<Map<String, dynamic>?>(
              future: _pagesFuture,
              builder: (BuildContext context,
                  AsyncSnapshot<Map<String, dynamic>?> snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return Text(_t('reading'));
                }
                if (snapshot.hasError) {
                  // ★ 4A P1-3：失败不能再伪装成「未启用 Pages」。
                  return Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(_t('readFailed', {
                          'error': ogLUserError(snapshot.error ?? ''),
                        })),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() => _pagesFuture = _loadPages()),
                        child: Text(_t('retry')),
                      ),
                    ],
                  );
                }
                final Map<String, dynamic>? info = snapshot.data;
                if (info == null) {
                  return Text(_t('notEnabled'));
                }
                final String url = ghStr(info, 'html_url');
                final String status = ghStr(info, 'status');
                final String statusPart =
                    status.isEmpty ? _t('enabled') : status;
                final String urlPart =
                    url.isEmpty ? '' : '\n${_t('address', {'url': url})}';
                return Text(_t('statusLabel', {
                  'status': '$statusPart$urlPart',
                }));
              },
            ),
            const SizedBox(height: OgLSpace.sm),
            Wrap(
              spacing: 8,
              children: <Widget>[
                FilledButton.tonal(
                  onPressed:
                      _busy ? null : () => unawaited(_setPagesEnabled(true)),
                  child: Text(_t('enableDefaultBranch')),
                ),
                OutlinedButton(
                  onPressed:
                      _busy ? null : () => unawaited(_setPagesEnabled(false)),
                  child: Text(_t('disable')),
                ),
              ],
            ),
            const Divider(height: 32),
            Text(_t('cnameSection'), style: theme.textTheme.titleMedium),
            const SizedBox(height: OgLSpace.sm),
            TextField(
              controller: _cname,
              decoration: InputDecoration(
                labelText: _t('customDomain'),
                hintText: 'example.com',
              ),
            ),
            const SizedBox(height: OgLSpace.sm),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonal(
                onPressed: _busy ? null : _saveCname,
                child: Text(_t('saveCname')),
              ),
            ),
            const Divider(height: 32),
            Text(
              _t('dangerZone'),
              style: theme.textTheme.titleMedium
                  ?.copyWith(color: theme.colorScheme.error),
            ),
            const SizedBox(height: OgLSpace.sm),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(OgLSpace.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(_t('deleteRepoWarning')),
                    const SizedBox(height: OgLSpace.md),
                    OgLSettingsActionRow(
                      title: _t('transfer'),
                      icon: Icons.drive_file_move_outline,
                      onTap: _busy ? () {} : () => unawaited(_transferRepo()),
                    ),
                    const SizedBox(height: OgLSpace.sm),
                    // A1：删除仓库需要 **admin** 权限——仅 push 的协作者此前
                    // 也能看到按钮，点了只会 403。按权限收敛。
                    if (widget.repo.canAdmin == true)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: theme.colorScheme.error,
                        ),
                        onPressed: _busy ? null : _deleteRepo,
                        icon: _busy
                            ? const SizedBox(
                                width: OgLIconSize.sm,
                                height: OgLIconSize.sm,
                                child: SizedBox(
                                  width: OgLIconSize.sm,
                                  height: OgLIconSize.sm,
                                  child: OgLInlineSpinner(),
                                ),
                              )
                            : const Icon(OgLIcons.delete, size: OgLIconSize.md),
                        label: Text(_t('deleteRepo')),
                      )
                    else
                      Text(
                        _t('deleteRepoNoPermission'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: OgLSpace.xl),
          ], // ← admin 分支结束
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 通用
// ─────────────────────────────────────────────────────────────────────────────

// 消息面板：Phase 5 后半已收敛到 `surface/app/async.dart` —— 空态用
// [OgLAsyncEmptyPane]、失败用 [OgLAsyncErrorPane]（自带重试），与 AsyncView /
// OgLAsyncSliver 同一套视觉与文案；原私有 `_MessagePane` 与
// [OgLAsyncEmptyPane] 的实现逐字相同，属重复代码，已删除。

/// 议题 / PR 条目里的作者头像地址（`item.user.avatar_url`，缺省为空串）。
String _avatarUrlOfUserField(Map<String, dynamic> item) {
  final Object? user = item['user'];
  if (user is Map<Object?, Object?>) {
    return ghStr(Map<String, dynamic>.from(user), 'avatar_url');
  }
  return '';
}

/// 提交作者头像地址（`commit.author.avatar_url`，无关联账号时为空串）。
String _avatarUrlOfCommit(GhCommit commit) {
  final Object? author = commit.raw['author'];
  if (author is Map<Object?, Object?>) {
    return ghStr(Map<String, dynamic>.from(author), 'avatar_url');
  }
  return '';
}

/// 打开用户主页（登录名为空时不动作）。
Future<void> _pushUserPage(
  BuildContext context,
  SurfaceBridge surface,
  String login,
) async {
  final String name = login.trim();
  if (name.isEmpty) {
    return;
  }
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (BuildContext context) =>
          UserPage(surface: surface, username: name),
    ),
  );
}

/// 仓库列表行里的圆形用户头像：加载失败 / 没有头像时回落为轮廓图标。
class _GitUserAvatar extends StatelessWidget {
  const _GitUserAvatar({
    required this.login,
    this.avatarUrl,
    this.size = OgLIconSize.avatar,
    this.onTap,
  });

  final String login;
  final String? avatarUrl;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String url = avatarUrl ?? '';
    final Widget avatar = ClipOval(
      child: url.isNotEmpty
          ? Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              semanticLabel: login,
              errorBuilder: (BuildContext _, Object __, StackTrace? ___) =>
                  Icon(
                Icons.person_outline,
                size: size,
                color: scheme.onSurfaceVariant,
              ),
            )
          : Icon(
              Icons.person_outline,
              size: size,
              color: scheme.onSurfaceVariant,
            ),
    );
    if (onTap == null) {
      return avatar;
    }
    return InkResponse(
      onTap: onTap,
      radius: size,
      child: avatar,
    );
  }
}
