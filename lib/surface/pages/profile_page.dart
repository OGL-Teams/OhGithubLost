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
import '../controller/async_controller.dart';
import '../controller/error_presenter.dart';
import '../controller/notice_center.dart';
import '../controller/notifier.dart';
import '../controller/overlays.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/flat_list.dart';
import '../view/widgets/og_l_list.dart';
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
    _accounts?.dispose();
    super.dispose();
  }

  /// 认证状态变化（登录 / 登出 / 切号 / 游客态）：账号列表立即重取。
  void _onAuthChanged() {
    if (!mounted) {
      return;
    }
    unawaited(_accountsC().load());
    unawaited(_loadDraftCount());
    unawaited(_backfillAvatar());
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
    await _accountsC().load();
    // 会话里的账号信息必须跟着切换走，否则中枢层仍认为自己还是旧账号。
    await widget.surface.domain.session.refreshAccount();
    await widget.onAccountsChanged();
    // 草稿按账号分域：切号/移除不会触发 draftsChanged，角标需主动重算。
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
      await widget.surface.clearAllCaches();
      clearOgLRepoPageCaches();
      await _refresh();
    } catch (error) {
      OgLAppLog.instance.add(
        _t('accounts'),
        _t('switchFailed', {'error': ogLUserError(error)}),
        severity: OgLNoticeSeverity.critical,
      );
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('switchFailed', {'error': ogLUserError(error)}));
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
      OgLAppLog.instance.add(
        _t('accounts'),
        _t('removeFailed', {'error': ogLUserError(error)}),
        severity: OgLNoticeSeverity.critical,
      );
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('removeFailed', {'error': ogLUserError(error)}));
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
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: OgLAppBar(
        title: Text(_t('mine')),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.person_add_alt),
            tooltip: _t('addAccount'),
            onPressed: _addAccount,
          ),
        ],
      ),
      body: OgLRefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: OgLRevealList.of(context, <Widget>[
            // ★ 批 1 · A 席 P0-1：账号摘要 + 快捷入口是**稳定锚点**，
            //   不受 accounts 异步态影响；只有账号列表那一小段随加载切换。
            //   此前整个 body 交给 AsyncView，首帧只剩居中骨架 → 整屏全白。
            OgLSectionHeader(_t('accounts')),
            if (controller.isFirstLoading)
              Padding(
                padding: OgLSpace.pageHorizontal,
                child: OgLAsyncSkeleton(
                  rows: 1,
                  rowHeight: 72,
                  leadingSize: 40,
                  showLeading: true,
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
                  icon: Icons.key_outlined,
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
              Column(
                children: <Widget>[
                  for (final GhAccount account in accounts)
                    _accountTile(theme, account),
                ],
              ),
            const Divider(
                height: 1, indent: OgLSpace.lg, endIndent: OgLSpace.lg),
            OgLSectionHeader(_t('content')),
            ...ogLFlatRows(<Widget>[
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: OgLSpace.lg,
                  vertical: OgLSpace.xxs,
                ),
                leading: const OgLTonalIcon(Icons.edit_note),
                title: Text(_t('drafts')),
                subtitle: Text(
                  _draftCount == 0
                      ? _t('noDrafts')
                      : _t('draftCount', {'count': '$_draftCount'}),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _openDrafts,
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: OgLSpace.lg,
                  vertical: OgLSpace.xxs,
                ),
                leading: const OgLTonalIcon(Icons.article_outlined),
                title: Text(_t('gists')),
                subtitle: Text(_t('gistsDesc')),
                trailing: const Icon(Icons.chevron_right),
                onTap: _openGists,
              ),
            ]),
            OgLSectionHeader(_t('settings')),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: OgLSpace.lg,
                vertical: OgLSpace.xxs,
              ),
              leading: const OgLTonalIcon(Icons.settings_outlined),
              title: Text(_t('settings')),
              subtitle: Text(_t('settingsDesc')),
              trailing: const Icon(Icons.chevron_right),
              onTap: _openSettings,
            ),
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
                  borderRadius: OgLRadius.cLg,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      _t('logoutDesc'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: OgLSpace.md),
                    OutlinedButton.icon(
                      onPressed: _activeId == null || accounts.isEmpty
                          ? null
                          : () async {
                              final GhAccount? current = _currentOf(accounts);
                              if (current != null) {
                                await _remove(current);
                              }
                            },
                      icon: const Icon(Icons.logout),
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
            const SizedBox(height: OgLSpace.xl),
          ]),
        ),
      ),
    );
  }

  /// 账号头像：有地址就显示真实头像（圆裁），失败/无地址回落图标。
  Widget _accountAvatar(GhAccount account, bool active) {
    final Widget fallback = OgLTonalIcon(
      active ? Icons.check_circle : Icons.account_circle_outlined,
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
        cacheWidth: 120,
        loadingBuilder:
            (BuildContext context, Widget child, ImageChunkEvent? progress) =>
                progress == null ? child : fallback,
        errorBuilder: (BuildContext context, Object error, StackTrace? st) =>
            fallback,
      ),
    );
  }

  /// 单行账号：切换 / 移除。行高由 MD2 双行列表决定（72dp）。
  Widget _accountTile(ThemeData theme, GhAccount account) {
    final bool active = account.id == _activeId;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: OgLSpace.lg,
        vertical: OgLSpace.xxs,
      ),
      minTileHeight: 72,
      leading: _accountAvatar(account, active),
      title: Text(
        '@${account.login}',
        style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        active ? _t('currentAccount') : _t('switchable'),
        style: theme.textTheme.bodySmall
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
      onTap: active ? null : () => _switchTo(account),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (!active)
            TextButton(
              onPressed: () => _switchTo(account),
              child: Text(_t('switch')),
            ),
          IconButton(
            icon: const Icon(OgLIcons.delete),
            tooltip: _t('remove'),
            onPressed: () => _remove(account),
          ),
        ],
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
