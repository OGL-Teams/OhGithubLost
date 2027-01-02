/// L3 展示级 · 客户端主壳（登录门 + 四页导航）。
///
/// ## 形态（Material 3 原生）
/// - 手机（< 600）：`NavigationBar` 底栏；
/// - 平板 / 桌面（≥ 600）：`NavigationRail` 导航轨（≥ 1200 展开标签）。
///
/// ## 两个产品级细节
/// 1. **懒挂载**：只构建访问过的标签页，避免冷启动时多个页面同时发请求；
/// 2. **登录门**：未登录时展示登录页；游客模式可跳过（只读浏览公开内容）。
///
/// "设置"不再是独立标签，而是「我的」页内的入口（打开设置页）。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../kernel/kernel.dart';
import '../controller/feedback/haptics.dart';
import '../controller/feedback/notifier.dart';
import '../controller/guard/back_guard.dart';
import '../controller/notice_center.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/shell/shell_slide.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_window_widths.dart';
import '../view/widgets/anim/anim_preload.dart';
import 'dashboard_page.dart';
import 'login_page.dart';
import 'onboarding_page.dart';
import 'profile_page.dart';
import 'search_page.dart';

/// 壳内的四个页面（导航值）。
enum OgLShellTab {
  /// 仓库（我的仓库 / 星标）。
  home,

  /// 发现（搜索 / 星标动态 / 推荐）。
  discover,

  /// 我的（账户管理 / 多账号切换 / Gist / 草稿 / 危险区 / 设置入口）。
  profile,
}

/// 客户端主壳（含登录门）。
class OgLClientShell extends StatefulWidget {
  /// 创建主壳。
  const OgLClientShell({
    required this.surface,
    required this.report,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 启动报告（关于页需要）。
  final KernelReport report;

  @override
  State<OgLClientShell> createState() => _OgLClientShellState();
}

class _OgLClientShellState extends State<OgLClientShell> {
  OgLShellTab _tab = OgLShellTab.home;
  bool _checked = false;
  bool _guest = false;
  String? _accountId;

  /// 是否已完成首次引导（设置在 `runApp` 之前已加载，直接读取即可）。
  bool _onboardingDone = false;

  /// 已经访问过的页面（**懒挂载**）。
  final Set<OgLShellTab> _visited = <OgLShellTab>{OgLShellTab.home};

  @override
  void initState() {
    super.initState();
    _onboardingDone = widget.surface.settings.settings.onboardingDone;
    // ★ 认证是全局可观察状态：登录 / 失效 / 切号 / 登出都自动联动。
    widget.surface.domain.auth.addListener(_onAuthChanged);
    _check();
  }

  @override
  void dispose() {
    widget.surface.domain.auth.removeListener(_onAuthChanged);
    super.dispose();
  }

  void _onAuthChanged() {
    if (mounted) {
      _check();
    }
  }

  int _checkGeneration = 0;

  Future<void> _check() async {
    // ★ B7-A-01：世代号防重入——新触发的 _check 使旧 _check 的回写作废，
    //   避免 refreshState → notify → _check 的连环触发堆积并发读盘。
    final int generation = ++_checkGeneration;
    String? accountId;
    try {
      // ★ B5-A-02/C-14：接线 refreshState——启动态探测不再用 activeAccount
      //   近似代替「令牌存在」，令牌被系统清空的账号在此被登录门拦下，
      //   而不是先假登录再被 401 拉回（OGL-AUTH-101 告警也由此触发）。
      // ★ 4C P1-1：只在「首次探测」或非终态时 refreshState——否则 401
      //   触发的 markExpired 会被立刻按磁盘元数据冲回 signedIn，登录门永不出现。
      final GhAuthState st = widget.surface.domain.auth.state;
      if (!_checked ||
          st == GhAuthState.unknown ||
          st == GhAuthState.signedOut ||
          st == GhAuthState.guest) {
        await widget.surface.domain.auth.refreshState();
      }
      final account = await widget.surface.domain.auth.activeAccount();
      accountId = account?.id;
    } catch (error) {
      // 读取失败不能把应用卡在"启动中"（没有恢复路径）：
      // 按未登录处理并留痕，用户至少能到达登录门 / 游客模式。
      OgLAppLog.instance.add(
        '账户',
        '启动时账户读取失败（按未登录处理）：$error',
        severity: OgLNoticeSeverity.warning,
      );
      accountId = null;
    }
    if (!mounted || generation != _checkGeneration) {
      return;
    }
    setState(() {
      _accountId = accountId;
      _checked = true;
      // pending-* 是登录中的占位账号，不能据此清掉游客态（否则游客一点
      // 登录就失去游客身份、整棵主壳被换掉）。
      if (accountId != null && !accountId.startsWith('pending-')) {
        _guest = false;
      }
    });
  }

  /// 返回键状态机（「双击退出」的时序逻辑在 [OgLBackGuard] 里，可单测）。
  final OgLBackGuard _backGuard = OgLBackGuard();

  /// 返回链**重入闸门**：`_handleBack` 处理期间（含 `await` 挂起点）拒绝再次进入。
  ///
  /// 系统返回键 / 手势返回**没有节流**，`PopScope` 回调可在极短时间内连发；
  /// 没有此闸门时，第二次调用会落在第一层尚未处理完的链路上，表现为
  /// "快速连按穿两层"——第一击刚关掉弹窗 / 二级页，第二击就直接落进壳状态机
  ///（切 tab / 触发「再按一次退出」）。
  bool _backHandling = false;

  /// 抽屉状态需要它（返回键优先关抽屉，而不是切 tab / 退出）。
  ///
  /// 注：本应用当前**无抽屉**（[OgLBackAction.closeDrawer] 分支不可达），
  /// 该 key 保留，以备将来加入侧边面板。
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  /// 统一返回键处理：二级页/弹窗 → 抽屉 → 回首页 → 双击退出。
  ///
  /// **一次误按绝不退出应用**：这是用户明确抱怨的点（返回键行为不佳）。
  ///
  /// 入口带重入保护（[_backHandling]）与 [mounted] 检查：前者防"连按穿层"；
  /// 后者防壳已卸载（element 失效）后仍被调用——`Navigator.maybeOf(context)`
  /// 在 defunct element 上会抛。
  Future<void> _handleBack() async {
    if (!mounted) {
      return;
    }
    if (_backHandling) {
      return;
    }
    _backHandling = true;
    try {
      final NavigatorState? navigator = Navigator.maybeOf(context);
      // ★ 返回链接力（G-11/F-13）：用 maybePop() 让目标路由自己的 PopScope
      //（如 dirty 表单的「放弃修改？」确认）决定是否可退，而不是硬 pop 绕过。
      if (navigator != null && navigator.canPop()) {
        await navigator.maybePop();
        return;
      }
      // 壳是否已真正可见（四页导航在树里）：引导页 / 启动检查 / 登录门
      // 阶段壳还没构建（[_buildShell] 提前 return，没有 tab bar）。
      final bool pendingLogin = _accountId?.startsWith('pending-') ?? false;
      final bool gateShowing = (_accountId == null ||
              pendingLogin ||
              widget.surface.domain.auth.state == GhAuthState.expired) &&
          !_guest;
      final bool shellVisible = _onboardingDone && _checked && !gateShowing;
      final bool atHome = shellVisible && _tab == OgLShellTab.home;
      final OgLBackAction action = _backGuard.decide(
        atHome: atHome,
        shellVisible: shellVisible,
        drawerOpen: _scaffoldKey.currentState?.isDrawerOpen ?? false,
        now: DateTime.now(),
      );
      switch (action) {
        case OgLBackAction.closeDrawer:
          // 本应用当前无抽屉，此分支不可达；保留以备将来加入侧边面板。
          _scaffoldKey.currentState?.closeDrawer();
        case OgLBackAction.goHome:
          _select(OgLShellTab.home);
        case OgLBackAction.armExit:
          if (!mounted) {
            return;
          }
          OgLNotifier.of(context)
              .info(OgLI18n.instance.t('shell', kOgLBackExitHintKey));
        case OgLBackAction.exit:
          await ogLExitApp();
      }
    } finally {
      _backHandling = false;
    }
  }

  void _select(OgLShellTab tab) {
    // 切 tab 即清除「待退出」：避免刚提示过又误触退出。
    _backGuard.reset();
    if (tab == _tab) {
      return;
    }
    // 触感反馈：移动端切 tab 的"物理确认"（桌面无触感时静默无效）。
    unawaited(ogLSelectionHaptic());
    setState(() {
      _tab = tab;
      _visited.add(tab);
    });
  }

  /// 某一页的实例（懒挂载：只有访问过的 tab 才会被构建）。
  Widget _pageFor(OgLShellTab tab) {
    switch (tab) {
      case OgLShellTab.home:
        return DashboardPage(
          key: ValueKey<String>('dash-${_accountId ?? 'guest'}'),
          surface: widget.surface,
        );
      case OgLShellTab.discover:
        return DiscoverPage(
          key: ValueKey<String>('search-${_accountId ?? 'guest'}'),
          surface: widget.surface,
        );
      case OgLShellTab.profile:
        return ProfilePage(
          surface: widget.surface,
          onAccountsChanged: _check,
          report: widget.report,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    // ★ 审计 b3c #6：`canPop` 此前取 `Navigator.maybeOf(context)?.canPop()`
    //   —— 那是 **build 期的栈快照**，而 NavigatorState 不会让壳随路由栈
    //   变化重建：子路由被 pop 走后残留的 `canPop: true` 会让根路由的
    //   popDisposition 变成 bubble → Android 直接 finish()，一次误按就退出
    //   应用（绕过「再按一次退出」）。恒 `canPop: false`，把「上方还有可退
    //   路由吗」交给 [_handleBack] 每次现算（它内部已有 maybePop 分支）。
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) {
          return;
        }
        unawaited(_handleBack());
      },
      child: _buildShell(context),
    );
  }

  /// 壳层阶段切换的统一包装（引导 → 检查 → 登录门 → 壳）。
  ///
  /// ★ v29 B10 批2-A（P0-3）：这四个阶段此前由 `setState` 直接换掉整棵子树
  ///   —— 引导完成 / 登录成功 / 游客跳过都是"瞬切"（全站观感最大的一次硬切）。
  ///   这里给每个阶段的子树一个稳定的 `ValueKey`，外面套 `OgLSurfaceSwitch`
  ///   （淡入 + 极轻缩放；时长 / 曲线取自档位表）。档位 `0` 或系统「减少动效」
  ///   时 `stateSwapDuration` 本身就是 0 → 瞬时切换，功能不变。
  Widget _shellStage(String stage, Widget child) => OgLSurfaceSwitch(
        child: KeyedSubtree(
          key: ValueKey<String>('shell-$stage'),
          child: child,
        ),
      );

  /// 原 shell 构建（被 [build] 包在 `PopScope` 里）。
  Widget _buildShell(BuildContext context) {
    // 首次引导优先于登录门：先让用户知道"这个应用会碰什么、不碰什么"。
    if (!_onboardingDone) {
      return _shellStage(
        'onboarding',
        OnboardingPage(
          surface: widget.surface,
          onFinished: () => setState(() => _onboardingDone = true),
        ),
      );
    }
    if (!_checked) {
      // 批 1b：登录态检查的中间态骨架化（不再裸转圈）。
      return _shellStage(
        'checking',
        const Scaffold(
          body: Align(
              alignment: Alignment.topCenter, child: OgLAsyncSkeleton(rows: 4)),
        ),
      );
    }
    // ★ 4C P1-2：登录过程中暂存的 `pending-<id>` 账号仍算「未登录」——
    //   不能把 LoginPage 从树里换掉（那样真实的校验失败文案与输入都会丢）。
    //   该前缀是 login_page.dart 的既有约定（见其 pendingAccountId）。
    final bool pendingLogin = _accountId?.startsWith('pending-') ?? false;
    if ((_accountId == null ||
            pendingLogin ||
            widget.surface.domain.auth.state == GhAuthState.expired) &&
        !_guest) {
      return _shellStage(
        'login',
        LoginPage(
          surface: widget.surface,
          onLoggedIn: _check,
          onSkip: () async {
            // 同步 domain 会话级游客态：让 activeAccount() 返回 null，
            // 与外壳登录门同源，避免 expired 账号元数据被页面当成已登录。
            widget.surface.domain.auth.markGuest();
            setState(() => _guest = true);
          },
        ),
      );
    }

    // 隐藏页**停表**：`TickerMode(enabled: false)` 让不可见页面的动画不再推进
    //（下载进度条、入场动画等），避免"看不见的页面在偷偷烧帧"。
    //
    // 每页外面再套一层**分级预加载作用域**（透明、不改布局 / 不改动效语义）：
    // - 可见时按当前档位把核心（档位质量表 / 过渡主题）预热，并交给页面一个
    //   登记入口（页面自己 register 的项按 `group` 归组）；
    // - 切走 / 卸载时**取消本组未完成的预加载并归还额度**（不留下可达对象）。
    final List<Widget> pages = <Widget>[
      for (final OgLShellTab tab in OgLShellTab.values)
        _visited.contains(tab)
            ? TickerMode(
                enabled: tab == _tab,
                child: OgLAnimPreloadBoundary(
                  group: 'ogl-tab-${tab.name}',
                  enabled: tab == _tab,
                  child: _pageFor(tab),
                ),
              )
            : const SizedBox.shrink(),
    ];
    final int index = OgLShellTab.values.indexOf(_tab);
    final double width = MediaQuery.sizeOf(context).width;
    // ★ G-05（外壳锚定）：不再把整个页面 Scaffold 裁成居中块。
    //   此前 Center + ConstrainedBox(maxWidth: 720) 包住整页（含各页自带
    //   AppBar），宽屏两侧露裸 surface、顶栏不贴窗边——这是用户"漂浮感"
    //   的直接来源。此处移除外层限宽：各页 Scaffold 拿到全宽约束，AppBar
    //   作为窗口级组件自然 full-bleed。
    //   待办（需改 pages，超出本批 4 文件范围）：把 720 阅读限宽下沉到各页
    //   body 内部，使长行不失控；本批先保证顶栏锚定与整块不裁切。
    final Widget body = OgLShellSlide(
      index: index,
      child: IndexedStack(index: index, children: pages),
    );

    // ── 手机：底栏 ──
    if (width < OgLWindowWidths.compact) {
      return _shellStage(
        'shell',
        Scaffold(
          key: _scaffoldKey,
          body: body,
          // 内容延伸到导航栏下方（内容在栏下滚过时仍可见）。
          extendBody: true,
          // MD3 导航栏（Material 3 `NavigationBar`）：选中态走 indicator pill，
          // 颜色与字号由 `NavigationBarThemeData` 统一给出（不在这里裸写）。
          bottomNavigationBar: NavigationBar(
            backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
            elevation: 0,
            // indicator pill 的移动时长跟随动效档位（低档直接落位）。
            animationDuration: OgLAnim.medium(context),
            selectedIndex: index,
            onDestinationSelected: (int value) =>
                _select(OgLShellTab.values[value]),
            destinations: <NavigationDestination>[
              NavigationDestination(
                icon: const Icon(OgLIcons.folderOutlined),
                selectedIcon: const Icon(OgLIcons.folder),
                label: OgLI18n.instance.t('shell', 'home'),
              ),
              NavigationDestination(
                icon: const Icon(OgLIcons.search),
                label: OgLI18n.instance.t('shell', 'discover'),
              ),
              NavigationDestination(
                icon: const Icon(OgLIcons.personOutline),
                selectedIcon: const Icon(OgLIcons.person),
                label: OgLI18n.instance.t('shell', 'profile'),
              ),
            ],
          ),
        ),
      );
    }

    // ── 平板 / 桌面：导航轨 ──
    final bool extended = width >= OgLWindowWidths.large;
    return _shellStage(
      'shell',
      Scaffold(
        key: _scaffoldKey,
        body: Row(
          children: <Widget>[
            // ★ v29 B10 批2-A（P2-1）：桌面导航轨的指示器位移**没有公开时长参数**
            //   （`NavigationRail` 至今未暴露 `animationDuration`，不能像底栏那样接
            //   `OgLAnim.medium`）。已在 `docs/UI_GRADING.md` §5.2「框架驱动且无公开
            //   开关」例外表登记；切 tab 的其它观感预算（`OgLShellSlide` 的 2% 位移）
            //   仍按档位走，M0 下静止。
            NavigationRail(
              selectedIndex: index,
              onDestinationSelected: (int value) =>
                  _select(OgLShellTab.values[value]),
              extended: extended,
              labelType: extended
                  ? NavigationRailLabelType.none
                  : NavigationRailLabelType.all,
              destinations: <NavigationRailDestination>[
                NavigationRailDestination(
                  icon: const Icon(OgLIcons.folderOutlined),
                  selectedIcon: const Icon(OgLIcons.folder),
                  label: Text(OgLI18n.instance.t('shell', 'home')),
                ),
                NavigationRailDestination(
                  icon: const Icon(OgLIcons.search),
                  label: Text(OgLI18n.instance.t('shell', 'discover')),
                ),
                NavigationRailDestination(
                  icon: const Icon(OgLIcons.personOutline),
                  selectedIcon: const Icon(OgLIcons.person),
                  label: Text(OgLI18n.instance.t('shell', 'profile')),
                ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}
