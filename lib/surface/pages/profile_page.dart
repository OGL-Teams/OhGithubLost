/// L3 展示级 · 我的（账户管理）。
///
/// - 账户列表：切换 / 移除（破坏性操作二次确认）；
/// - 新增账户：复用登录页（令牌向导）；
/// - Gist 片段入口（列表、详情、新建、编辑、删除）；
/// - 危险区：退出登录（删除本机令牌，远端数据不受影响）。
///
/// ## 首屏锚点（批 1 · A 席 P0-1）
/// 账号摘要 / 草稿 / Gist / 设置入口是**稳定锚点**：accounts 异步加载期间
/// 只局部替换账号列表那一段，绝不让整个 body 退回居中骨架（首帧全白）。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../kernel/kernel.dart';
import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/notifier.dart';
import '../controller/feedback/overlays.dart';
import '../controller/notice_center.dart';
import '../controller/state/async_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/async/skeleton.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/rows/flat_list.dart';
import '../view/widgets/rows/og_l_list.dart';
import './drafts_page.dart';
import './gists_page.dart';
import './login_page.dart';
import './repo_page.dart';
import './settings_page.dart';

/// 取 `profile_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'profile_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 我的页。
class ProfilePage extends StatefulWidget {
  /// 创建页面。
  const ProfilePage({
    required this.surface,
    required this.onAccountsChanged,
    this.report,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 启动报告（透传给设置页 → 关于页；为 null 时关于页只显示兜底内容）。
  final KernelReport? report;

  /// 账户变更回调（主壳用它重新过登录门）。
  final Future<void> Function() onAccountsChanged;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  AsyncController<List<GhAccount>>? _accounts;
  String? _activeId;

  /// 草稿数量缓存：`draftCount()` 会读盘，绝不能放在 build/ListenableBuilder
  /// 里（每次重建都会重新读）。只在进入页面与"草稿变更"信号时刷新一次。
  int _draftCount = 0;
  Future<void> _loadDraftCount() async {
    try {
      final int n = await widget.surface.domain.api.draftCount();
      if (mounted && n != _draftCount) {
        setState(() => _draftCount = n);
      }
    } catch (_) {
      // 计数失败不打扰用户：保持上一次的值（0 就是"没有草稿"）。
    }
  }

  @override
  void initState() {
    super.initState();
    // ★ 4批D P0：必须监听账号控制器——此前重写丢了监听，加载完成后
    //   不重建，页面永久停在骨架屏。
    _accountsC().addListener(_onAccountsChanged);
    _accountsC().loadIfNeeded();
    // 草稿变更可观察：编辑保存 / 提交清稿后角标实时刷新。
    widget.surface.domain.api.draftsChanged.addListener(_onDraftsChanged);
    // ★ 认证状态可观察：登录 / 登出 / 切号 / 游客态变化都会通知。
    //   此前不监听：访客态进入本页后（或别处登录后）列表与「未登录」提示
    //   要手动下拉刷新才更新——用户看到的是一份过期的账号快照。
    widget.surface.domain.auth.addListener(_onAuthChanged);
    unawaited(_loadDraftCount());
    unawaited(_backfillAvatar());
  }

  @override
  void dispose() {
    widget.surface.domain.auth.removeListener(_onAuthChanged);
    widget.surface.domain.api.draftsChanged.removeListener(_onDraftsChanged);
    _accounts?.removeListener(_onAccountsChanged);
    _accounts?.dispose();
    super.dispose();
  }

  /// 账号控制器变化 → 重建（骨架 → 列表 / 错误态）。
  void _onAccountsChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  /// 认证状态变化（登录 / 登出 / 切号 / 游客态）：账号列表立即重取。
  void _onAuthChanged() {
    if (!mounted) {
      return;
    }
    _resetDraftCount();
    unawaited(_accountsC().load());
    unawaited(_loadDraftCount());
    unawaited(_backfillAvatar());
  }

  /// 草稿按账号分域：切号 / 登出时先把角标归零。
  ///
  /// ★ 审计 b3b #17：`_loadDraftCount` 读取失败时会保留上一个值 —— 若不先
  /// 清零，切号后一次读取失败就会继续显示**上一个账号**的草稿数。
  void _resetDraftCount() {
    if (_draftCount != 0 && mounted) {
      setState(() => _draftCount = 0);
    }
  }

  /// 给当前账号补拉一次头像地址。
  ///
  /// 旧版本登录时没把 `avatarUrl` 存进账号元数据（GhAccount.avatarUrl 恒空），
  /// 那些账号的头像永远显示不出来；这里在进入页面/认证变化时补一次：
  /// 取 `GET /user` 的 avatar_url 写回账号并重载列表。失败静默（头像只是装饰）。
  Future<void> _backfillAvatar() async {
    try {
      final auth = widget.surface.domain.auth;
      final GhAccount? active = await auth.activeAccount();
      if (active == null) {
        return;
      }
      if (active.avatarUrl != null && active.avatarUrl!.isNotEmpty) {
        return;
      }
      final GhToken? token = await auth.activeToken();
      if (token == null) {
        return;
      }
      final GhUser me = await widget.surface.domain.api.currentUser();
      final String? avatar = me.avatarUrl;
      if (avatar == null || avatar.isEmpty) {
        return;
      }
      await auth.saveAccount(active.copyWith(avatarUrl: avatar), token);
      if (mounted) {
        unawaited(_accountsC().load());
      }
    } catch (_) {
      // 头像补拉失败不打扰用户：下次进入页面会再试。
    }
  }

  void _onDraftsChanged() {
    unawaited(_loadDraftCount());
    if (mounted) {
      setState(() {});
    }
  }

  AsyncController<List<GhAccount>> _accountsC() {
    final existing = _accounts;
    if (existing != null) {
      return existing;
    }
    final controller = AsyncController<List<GhAccount>>(
      label: _t('accounts'),
      isEmpty: (List<GhAccount> value) => value.isEmpty,
      loader: () async {
        final List<GhAccount> list =
            await widget.surface.domain.auth.accounts();
        _activeId = await widget.surface.domain.auth.activeAccountId();
        return list;
      },
    );
    _accounts = controller;
    return controller;
  }

  Future<void> _refresh() async {
    // 草稿按账号分域：切号/移除不会触发 draftsChanged，角标需主动重算，
    // 且先清零（读取失败时不能沿用上一个账号的数字）。
    _resetDraftCount();
    await _accountsC().load();
    // 会话里的账号信息必须跟着切换走，否则中枢层仍认为自己还是旧账号。
    await widget.surface.domain.session.refreshAccount();
    await widget.onAccountsChanged();
    unawaited(_loadDraftCount());
  }

  Future<void> _switchTo(GhAccount account) async {
    try {
      final bool ok = await widget.surface.domain.auth.switchTo(account.id);
      if (!mounted) {
        return;
      }
      if (!ok) {
        OgLNotifier.of(context)
            .warning(_t('noTokenSwitch', {'login': account.login}));
        return;
      }
      OgLAppLog.instance.result(
        _t('accounts'),
        _t('switched'),
        '@${account.login}',
      );
      // 多用户安全：缓存不含账号维度（分页快照 / 仓库缓存都不含），
      // 切换后必须**清空所有缓存**，避免"用 B 账号看到 A 账号的私有数据"。
      // ★ 审计 b3b #16：清缓存失败不能把「已切换成功」报成切换失败，也不能
      //   跳过 _refresh()（会话 / 登录门 / 草稿角标都要跟着切号刷新）。
      try {
        await widget.surface.clearAllCaches();
        clearOgLRepoPageCaches();
      } catch (error) {
        final String shownMsg = ogLUserError(error);
        OgLAppLog.instance.add(
          _t('accounts'),
          _t('switchFailed', {'error': shownMsg}),
          severity: OgLNoticeSeverity.warning,
        );
        if (mounted) {
          OgLNotifier.of(context)
              .warning(_t('switchFailed', {'error': shownMsg}));
        }
      }
      await _refresh();
    } catch (error) {
      // ★ 审计 b3c #13：同一次失败只翻译一次（ogLUserError 自己已落日志）。
      final String shownMsg = ogLUserError(error);
      OgLAppLog.instance.add(
        _t('accounts'),
        _t('switchFailed', {'error': shownMsg}),
        severity: OgLNoticeSeverity.critical,
      );
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('switchFailed', {'error': shownMsg}));
      }
    }
  }

  Future<void> _remove(GhAccount account) async {
    final bool? confirmed = await ogLDangerConfirm(
      context: context,
      title: _t('removeTitle'),
      body: _t('removeDesc', {'login': account.login}) + _t('removeDesc2'),
      actionText: _t('remove'),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    try {
      // 统一走表面桥：注销 + 清**全部**缓存。
      // 此前这里只清仓库缓存，会留下 DNS 缓存与页面分页快照 ——
      // 多账号下正是「用 B 账号看到 A 账号内容」的串台来源。
      await widget.surface.forgetAccount(account.id);
      clearOgLRepoPageCaches();
      OgLAppLog.instance.result(
        _t('accounts'),
        _t('removed'),
        '@${account.login}',
      );
      await _refresh();
    } catch (error) {
      final String shownMsg = ogLUserError(error);
      OgLAppLog.instance.add(
        _t('accounts'),
        _t('removeFailed', {'error': shownMsg}),
        severity: OgLNoticeSeverity.critical,
      );
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('removeFailed', {'error': shownMsg}));
      }
    }
  }

  Future<void> _addAccount() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext routeContext) => LoginPage(
          surface: widget.surface,
          onLoggedIn: () async {
            await _accountsC().load();
            await widget.onAccountsChanged();
            if (routeContext.mounted) {
              Navigator.of(routeContext).pop();
            }
          },
        ),
      ),
    );
  }

  void _openGists() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => GistsPage(surface: widget.surface),
      ),
    );
  }

  void _openDrafts() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => DraftsPage(surface: widget.surface),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            SettingsPage(surface: widget.surface, report: widget.report),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AsyncController<List<GhAccount>> controller = _accountsC();
    final List<GhAccount> accounts = controller.data ?? const <GhAccount>[];
    final GhAccount? active = _activeOf(accounts);
    final GhAccount? logoutTarget = _currentOf(accounts);
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: OgLAppBar(
        title: Text(_t('mine')),
        actions: <Widget>[
          IconButton(
            icon: const Icon(OgLIcons.personAddAlt),
            tooltip: _t('addAccount'),
            onPressed: _addAccount,
          ),
        ],
      ),
      body: OgLRefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: OgLSpace.xl),
          children: OgLRevealList.of(context, <Widget>[
            // ── 顶部：当前账号主卡（头像 / 昵称 / 登录名 / 快捷切换）──────
            _heroBanner(theme, controller, accounts, active),
            // ── 快捷入口：草稿 / Gist / 设置（三列卡片）────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg,
                OgLSpace.lg,
                OgLSpace.lg,
                OgLSpace.sm,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: _quickTile(
                      theme,
                      icon: OgLIcons.editNote,
                      label: _t('drafts'),
                      badge: _draftCount == 0 ? null : '$_draftCount',
                      onTap: _openDrafts,
                    ),
                  ),
                  const SizedBox(width: OgLSpace.sm),
                  Expanded(
                    child: _quickTile(
                      theme,
                      icon: OgLIcons.articleOutlined,
                      label: _t('gists'),
                      onTap: _openGists,
                    ),
                  ),
                  const SizedBox(width: OgLSpace.sm),
                  Expanded(
                    child: _quickTile(
                      theme,
                      icon: OgLIcons.settingsOutlined,
                      label: _t('settings'),
                      onTap: _openSettings,
                    ),
                  ),
                ],
              ),
            ),
            // ── 账户列表 ────────────────────────────────────────────
            OgLSectionHeader(_t('accounts')),
            if (controller.isFirstLoading)
              Padding(
                padding: OgLSpace.pageHorizontal,
                // 真实内容 = `_accountCard`（surfaceContainerLow 卡片 + 40 头像 +
                // 标题 + `@login` 副标题）。
                child: OgLSkeletonCards(
                  cards: 1,
                  leading: true,
                  lines: 0,
                  // 外层 Padding 已给页级左右留白（不许 16 + 16 双缩进）。
                  padding: EdgeInsets.zero,
                ),
              )
            else if (controller.failureMessage != null)
              Padding(
                padding: OgLSpace.pageHorizontal,
                child: OgLAsyncErrorPane(
                  message: controller.failureMessage!,
                  onRetry: controller.load,
                ),
              )
            else if (accounts.isEmpty)
              Padding(
                padding: OgLSpace.pageHorizontal,
                child: OgLAsyncEmptyPane(
                  icon: OgLIcons.keyOutlined,
                  text: _t('notLoggedIn'),
                  topAligned: true,
                  action: FilledButton.tonal(
                    onPressed: _addAccount,
                    child: Text(
                      OgLI18n.instance.t('common', 'emptyActionAddAccount'),
                    ),
                  ),
                ),
              )
            else
              Padding(
                padding: OgLSpace.pageHorizontal,
                child: Column(
                  children: <Widget>[
                    for (final GhAccount account in accounts)
                      _accountCard(theme, account),
                  ],
                ),
              ),
            // ── 危险区 ──────────────────────────────────────────────
            OgLSectionHeader(_t('dangerZone'), color: theme.colorScheme.error),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg,
                OgLSpace.sm,
                OgLSpace.lg,
                OgLSpace.lg,
              ),
              child: Container(
                padding: const EdgeInsets.all(OgLSpace.lg),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer.withAlpha(28),
                  borderRadius: OgLRadius.cMd,
                  border: Border.all(
                    color: theme.colorScheme.error.withAlpha(60),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(
                          OgLIcons.logout,
                          size: OgLIconSize.md,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(width: OgLSpace.sm),
                        Flexible(
                          child: Text(
                            _t('logout'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: OgLSpace.sm),
                    Text(
                      _t('logoutDesc'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: OgLSpace.md),
                    OutlinedButton.icon(
                      // ★ 审计 b3b #15：启用条件改判「激活账号是否真在列表里」——
                      //   此前只看 _activeId / accounts 非空，账号在别处被移除后
                      //   按钮可点但回调里 _currentOf 为 null → 静默无动作。
                      onPressed: logoutTarget == null
                          ? null
                          : () => _remove(logoutTarget),
                      icon: const Icon(OgLIcons.logout),
                      label: Text(_t('logout')),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                        side: BorderSide(color: theme.colorScheme.error),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  GhAccount? _activeOf(List<GhAccount> accounts) {
    for (final GhAccount account in accounts) {
      if (account.id == _activeId) {
        return account;
      }
    }
    return null;
  }

  /// 顶部主卡：当前账号（或未登录提示）。
  Widget _heroBanner(
    ThemeData theme,
    AsyncController<List<GhAccount>> controller,
    List<GhAccount> accounts,
    GhAccount? active,
  ) {
    final ColorScheme scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OgLSpace.lg,
        OgLSpace.lg,
        OgLSpace.lg,
        0,
      ),
      child: Container(
        padding: const EdgeInsets.all(OgLSpace.lg),
        decoration: BoxDecoration(
          borderRadius: OgLRadius.cXl,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              scheme.primaryContainer,
              scheme.surfaceContainerHigh,
            ],
          ),
        ),
        child: Row(
          children: <Widget>[
            if (active != null)
              _accountAvatar(active, true)
            else
              OgLTonalIcon(
                controller.isFirstLoading
                    ? OgLIcons.hourglassEmpty
                    : OgLIcons.personOutline,
                // ★ v30 批6-C（V-52）：裸 52/26 → 与其右侧账号头像同档
                //   （`avatar` 40 / `lg` 20；`OgLIconSize` 无 52/26 档）。
                size: OgLIconSize.avatar,
                iconSize: OgLIconSize.lg,
              ),
            const SizedBox(width: OgLSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    active != null
                        ? ((active.name ?? '').isNotEmpty
                            ? active.name!
                            : active.login)
                        : (accounts.isEmpty
                            ? _t('notLoggedIn')
                            : _t('accounts')),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: OgLSpace.xxs),
                  Text(
                    active != null
                        ? '@${active.login} · ${_t('currentAccount')}'
                        : (accounts.isEmpty
                            ? _t('addAccount')
                            : '${_t('accounts')} · ${accounts.length}'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: OgLSpace.sm),
            // ★ v29 B6：此前 `FittedBox` 包的是**整颗按钮** —— 320dp + 3.2×
            //   字号的实测把按钮等比压回 ~35dp，命中区跌破 MD3 的 48dp。
            //   现在只让**文字**缩放（`icon` 版按钮的 label 在框架里本就是
            //   Flexible，拿到的是有界 maxWidth）；按钮自身按
            //   filledButtonTheme 的 minimumSize(64×48) 撑高，不挤爆标题行。
            Flexible(
              child: FilledButton.tonalIcon(
                onPressed: _addAccount,
                icon: const Icon(OgLIcons.add, size: OgLIconSize.sm),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(_t('addAccount')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 快捷入口小卡（图标 + 名称 + 可选角标）。
  Widget _quickTile(
    ThemeData theme, {
    required IconData icon,
    required String label,
    String? badge,
    required VoidCallback onTap,
  }) {
    final ColorScheme scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: OgLRadius.cMd,
      child: InkWell(
        borderRadius: OgLRadius.cMd,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: OgLSpace.sm,
            vertical: OgLSpace.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              // ★ AC-11：草稿角标显隐淡入切换（不再硬显隐）。
              OgLSurfaceSwitch(
                child: KeyedSubtree(
                  key: ValueKey<String?>(badge),
                  child: Badge(
                    isLabelVisible: badge != null,
                    label: Text(badge ?? ''),
                    child: OgLTonalIcon(icon),
                  ),
                ),
              ),
              const SizedBox(height: OgLSpace.sm),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 账户卡片：当前账号高亮描边；非当前账号提供切换 / 移除。
  Widget _accountCard(ThemeData theme, GhAccount account) {
    final ColorScheme scheme = theme.colorScheme;
    final bool active = account.id == _activeId;
    return Padding(
      padding: const EdgeInsets.only(bottom: OgLSpace.sm),
      // ★ v30 批5-C（AC-11）：当前账号的描边色 / 宽度不再硬跳 —— 走
      //   `AnimatedContainer`（`OgLAnim.fast`，档位 0 瞬时到位）。
      child: AnimatedContainer(
        duration: OgLAnim.fast(context),
        curve: OgLAnim.curve(context),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: OgLRadius.cMd,
          border: Border.all(
            color: active ? scheme.primary : scheme.outlineVariant,
            width: active ? 1.5 : 1,
          ),
        ),
        // ★ ListTile 的墨水层画在最近 Material 上；外层 DecoratedBox 带底色会盖住它
        //   → 包一层透明 Material（320dp 窄屏 / 大字号回归暴露的断言）。
        child: Material(
          type: MaterialType.transparency,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: OgLSpace.md,
              vertical: OgLSpace.sm,
            ),
            leading: _accountAvatar(account, active),
            title: Row(
              children: <Widget>[
                Flexible(
                  child: Text(
                    (account.name ?? '').isNotEmpty
                        ? account.name!
                        : account.login,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                if (active) ...<Widget>[
                  const SizedBox(width: OgLSpace.sm),
                  // ★ 窄屏 / 3.2× 大字号：当前账号徽标可缩放，不把整行撑爆。
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: OgLStatusPill(_t('currentAccount')),
                    ),
                  ),
                ],
              ],
            ),
            subtitle: Text(
              '@${account.login}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            // ★ v30 批5-C（AC-11）：`IconButton ↔ Row(切换 + 删除)` 不再整颗
            //   替换 —— 按当前态 key 淡入切换（档位 0 瞬时）。
            trailing: OgLSurfaceSwitch(
              child: KeyedSubtree(
                key: ValueKey<bool>(active),
                child: active
                    ? IconButton(
                        tooltip: _t('remove'),
                        icon: Icon(
                          OgLIcons.delete,
                          color: scheme.onSurfaceVariant,
                        ),
                        onPressed: () => _remove(account),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          FilledButton.tonal(
                            onPressed: () => _switchTo(account),
                            child: Text(_t('switch')),
                          ),
                          IconButton(
                            tooltip: _t('remove'),
                            icon: const Icon(OgLIcons.delete),
                            onPressed: () => _remove(account),
                          ),
                        ],
                      ),
              ),
            ),
            onTap: active ? null : () => _switchTo(account),
          ),
        ),
      ),
    );
  }

  /// 账号头像：有地址就显示真实头像（圆裁），失败/无地址回落图标。
  Widget _accountAvatar(GhAccount account, bool active) {
    final Widget fallback = OgLTonalIcon(
      active ? OgLIcons.checkCircle : OgLIcons.accountCircleOutlined,
      tone: active ? OgLTone.primary : OgLTone.neutral,
    );
    final String? url = account.avatarUrl;
    if (url == null || url.isEmpty) {
      return fallback;
    }
    return ClipOval(
      child: Image.network(
        url,
        width: OgLIconSize.avatar,
        height: OgLIconSize.avatar,
        fit: BoxFit.cover,
        // 头像按 3 倍显示尺寸解码即可（40dp × 3 = 120px），别整张原图解码。
        cacheWidth: OgLAvatarDecode.avatar,
        loadingBuilder:
            (BuildContext context, Widget child, ImageChunkEvent? progress) =>
                progress == null ? child : fallback,
        errorBuilder: (BuildContext context, Object error, StackTrace? st) =>
            fallback,
      ),
    );
  }

  GhAccount? _currentOf(List<GhAccount> accounts) {
    for (final GhAccount account in accounts) {
      if (account.id == _activeId) {
        return account;
      }
    }
    // ★ 4批B P2-1：找不到当前激活账号时返回 null（此前回落第一个账号，
    //   游客态「退出登录」会误删无关账号的令牌）。
    return null;
  }
}
