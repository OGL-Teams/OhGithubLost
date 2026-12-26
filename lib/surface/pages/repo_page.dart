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

part './repo/repo_page_actions_part.dart';
part './repo/repo_page_lifecycle_part.dart';
part './repo/repo_page_meta_part.dart';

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

  int _starGeneration = 0;

  OgLNotifier get _notifier => OgLNotifier(ScaffoldMessenger.of(context));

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
