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
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/anim/anim_preload.dart';
import '../view/widgets/rows/og_l_list.dart';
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
part 'repo/repo_page_actions_part.dart';
part 'repo/repo_page_meta_part.dart';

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

  /// 共享元素来源域（`home` / `search` / `user`；空串 = 本边不做共享）。
  ///
  /// 必须与**打开本页的那个列表**一致，否则 tag 不匹配、Hero 静默不飞。
  /// 来源页若没有对应的共享元素（动态流卡片、搜索里的文件命中…），必须传
  /// 空串：目标侧也就不挂 Hero，不留单向死代码。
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

  /// ★ v30 批8-C（RP-15）：分支选择在途闸门。
  ///
  /// 此前点分支条要等最多 5 页串行请求、期间零反馈，连点两次还会拉两轮 +
  /// 弹两个 sheet。现在入口置位（分支条显示 spinner）、`finally` 复位。
  bool _branchBusy = false;

  /// ★ v30 批8-C（RP-6 / RP-20）：星标 / fork 的**本地增量**。
  ///
  /// 写成功只改 `_starred`、不动 `_repo.stars`，横幅就会出现「图标亮了、
  /// 数字没加」的自相矛盾（fork 同理：fork 后本页 fork 数偏小）。`_repo` 是
  /// 不可变 DTO，用增量叠加最省：成功 ±1，失败不动（非乐观更新 → 无需回滚）。
  /// `_repo` 被新详情（`_loadRepoPermissions`）/ 本地编辑（`onRepoChanged`）
  /// 整体替换时清零 —— 那份数据已经包含本次变更。
  int _starsDelta = 0;
  int _forksDelta = 0;

  /// 横幅 / 星标弹层共享的星标数（`_repo.stars` + 本地增量，不为负）。
  int get _starsCount {
    final int sum = _repo.stars + _starsDelta;
    return sum < 0 ? 0 : sum;
  }

  /// fork 数（同 [_starsCount]）。
  int get _forksCount {
    final int sum = _repo.forks + _forksDelta;
    return sum < 0 ? 0 : sum;
  }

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

  /// 本页是否参与共享元素（`sharedScope` 为空 = 这条跳转边"不做共享"）。
  ///
  /// Hero 必须**两侧成对**：调用方（来源页）若没有对应的 Hero（例如发现页的
  /// 动态流卡片、搜索结果里的文件命中），必须传空串让目标侧也不挂，否则又会
  /// 留下"单向死代码"。
  bool get _sharedEnabled => widget.sharedScope.isNotEmpty;

  /// 应用栏图标（有来源 Hero 时才包共享元素）。
  Widget _sharedIcon(Widget child) => _sharedEnabled
      ? OgLSharedElement(
          tag: ogLSharedTagRepoIcon(_full, scope: widget.sharedScope),
          material: false,
          child: child,
        )
      : child;

  /// 应用栏标题（有来源 Hero 时才包共享元素）。
  Widget _sharedTitle(Widget child) => _sharedEnabled
      ? OgLSharedTitle(
          tag: ogLSharedTagRepoTitle(_full, scope: widget.sharedScope),
          child: child,
        )
      : child;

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
        // 新详情已包含本次变更 → 本地增量清零（在途写不予清零，避免把
        // 尚未反映到服务端的那一次 ±1 抹掉）。
        if (!_starBusy) {
          _starsDelta = 0;
        }
        if (!_forkBusy) {
          _forksDelta = 0;
        }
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

  /// 写操作（星标 / fork）前的登录判定。
  ///
  /// ★ 审计 b4c #16：游客态 / 无激活账号时直接发请求只会吃 401，再被翻译成
  ///   「令牌失效/未授权」——用户以为应用坏了。这里前置拦下并如实说"先登录"。
  ///   读取账号本身也可能失败（安全存储异常），同样要兜住并留痕。
  Future<GhAccount?> _ensureSignedIn(String message) async {
    GhAccount? account;
    try {
      account = await widget.surface.domain.auth.activeAccount();
    } catch (error) {
      if (mounted) {
        _notifier
            .warning(repoT('actionFailed', {'error': ogLUserError(error)}));
      }
      return null;
    }
    if (!mounted) {
      return null;
    }
    if (widget.surface.domain.auth.isGuest || account == null) {
      _notifier.warning(message);
      return null;
    }
    // ★ RP-21：把账号带回去 —— `_fork` 的「不能 fork 自己的仓库」校验直接用
    //   这里的 `login`，不再额外发一次不缓存的 `GET /user`。
    return account;
  }

  Future<void> _toggleStar() async {
    if (_starBusy) {
      return;
    }
    if (await _ensureSignedIn(
            OgLI18n.instance.t('settings', 'starLoginFirst')) ==
        null) {
      return;
    }
    if (!mounted) {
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
        setState(() {
          _starred = target;
          // ★ RP-6：星标数同步 ±1（横幅 / 星标弹层同口径），避免图标与数字打架。
          _starsDelta += target ? 1 : -1;
        });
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
    // ★ 审计 b4c #16：fork 是写操作，游客态先拦下（否则只能吃 401）。
    final GhAccount? account =
        await _ensureSignedIn(OgLI18n.instance.t('settings', 'notLoggedIn'));
    if (account == null) {
      return;
    }
    if (!mounted) {
      return;
    }
    // ★ 前置校验：GitHub 不允许 fork 自己的仓库（返回 422，且此前错误被
    //   静默吞掉，用户看到"没反应"）。这里先判断 owner 是否当前账号。
    // ★ RP-21：登录名取自 `_ensureSignedIn` 已经拿到的账号（此前又发了一个
    //   不缓存的 `GET /user`，限流/离线时还会先报「forkFailed」）。
    final String owner = _full.split('/').first;
    final String me = account.login;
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
        // ★ RP-20：fork 成功后本页 fork 数 +1（与 star 的增量同机制）。
        setState(() => _forksDelta += 1);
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

  Future<void> _copyCloneUrl() async {
    await ogLCopyText('https://github.com/$_full.git', tag: '克隆链接');
    if (mounted) {
      _notifier.success(repoT('cloneUrlCopied'));
    }
  }

  /// 拉取分支选择弹层要展示的分支（最多 5 页 × 100 = 500 个）。
  ///
  /// ★ audit15 b1c #13：此前只取 `perPage: 100` 一页 —— 分支数 > 100 的仓库
  /// 只能选到按字母排在前 100 的，其余（如 `z-*`）不可见也不可选。这里按页
  /// 拉（与 `RepoBranchesTab` 同口径的 `per_page: 100`），不满页即停。
  static const int _kBranchPickerPageSize = 100;
  static const int _kBranchPickerMaxPages = 5;

  Future<List<GhBranch>> _fetchBranchesForPicker() async {
    final List<GhBranch> out = <GhBranch>[];
    for (int page = 1; page <= _kBranchPickerMaxPages; page++) {
      final List<GhBranch> chunk = await widget.surface.domain.api.branches(
        _full,
        perPage: _kBranchPickerPageSize,
        page: page,
      );
      out.addAll(chunk);
      if (chunk.length < _kBranchPickerPageSize) {
        break;
      }
    }
    return out;
  }

  /// 选择分支（Material 底部弹层 + 搜索）。
  Future<void> _pickBranch() async {
    if (_branchBusy) {
      return; // ★ RP-15：在途闸门（连点不再拉两轮 / 弹两个 sheet）。
    }
    setState(() => _branchBusy = true);
    List<GhBranch> branches;
    try {
      branches = await _fetchBranchesForPicker();
    } catch (error) {
      // await 之后弹通知：页面可能已退出（UI 审计 U4）。
      if (mounted) {
        setState(() => _branchBusy = false);
        _notifier
            .warning(repoT('branchesFailed', {'error': ogLUserError(error)}));
      }
      return;
    }
    if (mounted) {
      // 分支列表到手：收起 spinner，再弹选择器。
      setState(() => _branchBusy = false);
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
        // ★ audit15 b1c #13：是否已触及拉取上限（更多分支没列出来）。
        truncated:
            branches.length >= _kBranchPickerPageSize * _kBranchPickerMaxPages,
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

  /// 分支切换（AC-15）：依赖分支的五个 tab 换 key 时做一次淡入切换
  /// （旧内容淡出 → 新内容淡入），而不是硬切到骨架。
  ///
  /// `tag` 仍含 `_repoEpoch`（改名后旧缓存键作废的语义不能丢）。
  /// 档位 0 / 系统「减少动效」时直接返回（零时长、不建额外 `Stack`）。
  Widget _branchSwitch(String tag, Widget child) {
    final Widget keyed = KeyedSubtree(key: ValueKey<String>(tag), child: child);
    return OgLAnim.enabled(context) ? OgLSurfaceSwitch(child: keyed) : keyed;
  }

  /// 星标图标状态切换（AC-13）：`star ↔ starBorder` 淡入切换，不再硬跳。
  Widget _starSwitch(Widget icon) {
    if (!OgLAnim.enabled(context)) {
      return icon;
    }
    return OgLSurfaceSwitch(
      child: KeyedSubtree(key: ValueKey<bool>(_starred), child: icon),
    );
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
        // 元信息条按分支取：改名后旧值属于旧分支名，先清掉再重取。
        _clearRepoMeta();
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
        _clearRepoMeta();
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
      _branchSwitch(
        'code-$_repoEpoch-$_branch',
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
      _branchSwitch(
        'rel-$_repoEpoch-$branchKey',
        RepoReleasesTab(
          key: ValueKey<String>('rel-$_repoEpoch-$branchKey'),
          surface: widget.surface,
          fullName: _full,
          branch: _branch,
          canWrite: canWrite,
        ),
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
      // ★ v30 批8-C（RP-3b）：标签与分支无关 —— key 不再含 `$branchKey`，
      //   否则「切分支 → 销毁重建 → 重拉全部标签页（`/tags` 不在读缓存
      //   白名单里）」。改名仍靠 `$_repoEpoch` 重建。
      _TagsTab(
        key: ValueKey<String>('tags-$_repoEpoch'),
        surface: widget.surface,
        fullName: _full,
        canWrite: canWrite,
      ),
      _branchSwitch(
        'cmt-$_repoEpoch-$branchKey',
        RepoCommitsTab(
          key: ValueKey<String>('cmt-$_repoEpoch-$branchKey'),
          surface: widget.surface,
          fullName: _full,
          branch: _branch,
        ),
      ),
      _branchSwitch(
        'act-$_repoEpoch-$branchKey',
        RepoActionsTab(
          key: ValueKey<String>('act-$_repoEpoch-$branchKey'),
          surface: widget.surface,
          fullName: _full,
          branch: _branch,
          canWrite: canWrite,
        ),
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
            setState(() {
              _repo = fresh;
              // 本地编辑返回的是最新详情：本地增量作废（同 _loadRepoPermissions）。
              _starsDelta = 0;
              _forksDelta = 0;
            });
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
          //   不影响导航。`sharedScope` 为空串时源侧没有 Hero → 这里也不挂
          //   （否则就是"单向死代码"，见 [_sharedScope]）。
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _sharedIcon(
                Icon(
                  _repo.isPrivate
                      ? OgLIcons.lockOutline
                      : OgLIcons.folderOutlined,
                  size: OgLIconSize.md,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: OgLSpace.sm),
              Flexible(
                child: _sharedTitle(
                  Text(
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
          // ★ v30 批8-C（RP-12）：顶栏动作数 ≤ 3（`docs/UI_GRADING.md` §13
          //   V-34）。此前是 4 个（search / star / fork / more）→ 320dp 下
          //   动作区占 192dp，标题只剩约 80dp（`owner/repo` 被截成 `o…`）。
          //   收敛：**star 与 fork 保持外露**（用户点名：fork 就在 star 旁边，
          //   不动这两个的可见性），把低频的「仓库内搜索」收进 `…` 菜单。
          actions: <Widget>[
            // 星标态用角标提示当前仓库已收藏；0 = 不显示。
            Badge(
              isLabelVisible: _starred,
              child: IconButton(
                // ★ v30 批5-C（AC-13）：星标图标淡入切换，不再硬跳。
                icon: _starSwitch(
                  Icon(_starred ? OgLIcons.star : OgLIcons.starBorder),
                ),
                tooltip: _starred ? repoT('unstar') : repoT('star'),
                onPressed: _starBusy ? null : _toggleStar,
              ),
            ),
            // ★ v29：fork 从 `…` 菜单拆出来放到 star 旁边（用户要求）。
            //   逻辑零改动 —— 复用既有的 [_fork]（登录判定 / fork 自己仓库
            //   的前置校验 / 确认弹窗 + 名称与「仅默认分支」选项 / 防重都在里面）。
            IconButton(
              icon: const Icon(OgLIcons.callSplit),
              tooltip: repoT('forkTitle'),
              onPressed: _forkBusy ? null : () => unawaited(_fork()),
            ),
            PopupMenuButton<String>(
              icon: const Icon(OgLIcons.moreVert),
              tooltip: repoT('more'),
              onSelected: (String key) {
                switch (key) {
                  case 'search':
                    unawaited(_openSearch());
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
                  value: 'search',
                  child: Text(repoT('searchInRepo')),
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
            // 分支条（保持 56dp）+ 仓库横幅（v29：单行「图标 + 紧凑数值」统计条）。
            _branchBar(theme),
            _repoMetaBar(theme),
            // ★ v29 B7：档位 0 / 减少动效时禁用 TabBarView 的拖拽/吸附动画
            //   （框架自带动画无公开时长，与 `search_discover` 同口径）。
            Expanded(
              child: TabBarView(
                physics: OgLAnim.enabled(context)
                    ? null
                    : const NeverScrollableScrollPhysics(),
                children: tabViews,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 懒加载「最后提交 / 最新 Release」；失败静默（元信息不是主功能）。
  ///
  /// ★ audit15 b1c #11：
  /// - `commits` 成功而 `releases` 失败时，此前**两个值都不写**（setState 在
  ///   releases 之后）→ 元信息条整条空白。现在两段各自 try：谁成功写谁。
  /// - 切分支 / 分支改名时先清掉旧分支的值（见 [_clearRepoMeta] 的调用点），
  ///   避免新分支首屏显示旧分支的最后提交时间与 release。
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
      setState(
          () => _lastCommitAt = commits.isEmpty ? null : commits.first.date);
    } on Object {
      // 元信息失败不影响浏览；不弹错误、不落噪日志。
    }
    if (!mounted || gen != _metaGeneration) {
      return;
    }
    try {
      final List<GhRelease> releases =
          await widget.surface.domain.api.releases(_full, perPage: 1);
      if (!mounted || gen != _metaGeneration) {
        return;
      }
      setState(() {
        if (releases.isNotEmpty) {
          _latestReleaseTag = releases.first.tagName;
          _latestReleaseAt =
              releases.first.publishedAt ?? releases.first.createdAt;
        } else {
          _latestReleaseTag = '';
          _latestReleaseAt = null;
        }
      });
    } on Object {
      // 同上：Release 取不到不影响「最后提交」的展示。
    }
  }

  /// 清掉元信息条里的分支相关值（切分支 / 改名时调用，避免显示旧分支的数据）。
  void _clearRepoMeta() {
    _lastCommitAt = null;
    _latestReleaseTag = '';
    _latestReleaseAt = null;
  }

  /// 分支条下的仓库元信息：最后提交时间 + 最新 Release。
  ///
  /// 整条可点 → 全屏仓库洞察页；左侧所有者头像单独点 → 用户主页。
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
          stars: _starsCount,
          forks: _forksCount,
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
    // ★ RP-5：本页详情只在 initState 取一次（`/repos/o/r` 还有 60s 缓存）→
    //   页内没有刷新路径。从洞察页返回时补一次详情（命中缓存则零成本），
    //   star / fork / issue 等变化才能自愈。
    if (mounted) {
      unawaited(_loadRepoPermissions());
    }
  }

  /// 星标详情：谁点过星（分页 + 下拉刷新 + 点进用户主页）。
  Future<void> _showStargazers() async {
    await showRepoStargazersSheet(
      context,
      surface: widget.surface,
      fullName: _full,
      totalStars: _starsCount,
      onOpenUser: (String login) => unawaited(_openUser(login)),
    );
  }

  Future<void> _onBranchPicked(String next) async {
    final String previousPath = _codePath;
    // 先让新分支的根目录可用：不复位就请求，`RepoCodeTab` 会拿旧路径打 404。
    setState(() {
      _branch = next;
      _codePath = '';
      _codeInitialPath = null;
      // 元信息条是分支相关的：先清旧分支的值，再由下面的重新拉取填回。
      _clearRepoMeta();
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
      // 新分支没有这个路径：轻提示一次，留在根目录（非错误语气）。
      // ★ audit15 b1c #47：文案是「该分支下没有此路径」，对文件同样成立 ——
      //   此前注释写「子目录」会误导（在文件视图里切分支时路径是文件）。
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
