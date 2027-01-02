/// L3 展示级 · 登录页（令牌向导）—— 全客户端的入口门。
///
/// ## 四步为什么必须可见
/// 登录会依次做：① 暂存待验证账户 → ② `GET /user` 验证令牌 →
/// ③ 转正并切换 → ④ **保险库回读自检**（防"存进去读不出来"的往返损坏）。
/// 任何一步失败都会让"看起来登上了、实际没有令牌"，
/// 因此每一步都摊开显示状态，失败时错误原样给用户看（并写日志）。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/link_opener.dart';
import '../controller/notice_center.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/forms/og_l_form_error.dart';
import '../view/widgets/forms/og_l_form_padding.dart';
import '../view/widgets/rows/og_l_list.dart';
import './onboarding_page.dart';
import './repo_page.dart';

/// 取 `login` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'login', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 登录页。
class LoginPage extends StatefulWidget {
  /// 创建登录页。
  const LoginPage({
    required this.surface,
    required this.onLoggedIn,
    this.onSkip,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 登录成功回调（由宿主决定去留）。
  final Future<void> Function() onLoggedIn;

  /// 可选：游客模式（跳过登录）。
  final Future<void> Function()? onSkip;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  /// 跳过按钮的防重入闸门（skip 可能含异步逻辑）。
  bool _skipping = false;

  final TextEditingController _input = TextEditingController();
  bool _busy = false;

  /// 主按钮门禁：token 为空时「Sign In」必须禁用（★ v29 P1 · V1-45）。
  ///
  /// 此前只有 `_busy` 一个闸：空输入也能点，点下去必然得到一次失败提示。
  /// 这里只读 `_input.text`（onChanged 会 setState 驱动重建）。
  bool get _canSubmit => _input.text.trim().isNotEmpty;

  /// 正在进行的 OAuth 流程（用于「取消授权」按钮）。
  GhOAuthWebFlow? _activeOAuthFlow;
  bool _obscure = true;
  String? _error;
  String _phase = '';

  /// OAuth Web Flow 的错误（null = 无）。
  String? _oauthError;

  @override
  void initState() {
    super.initState();
    // ★ 审计 C1#4：OAuth 卡片在缺少客户端凭据时会被隐藏（见 build 里的
    //   `kOgLGitHubClientId.isNotEmpty`）——隐藏本身是对的（点不了的按钮更糟），
    //   但必须**留痕**：只在首次进入登录页记一条告警日志，不新增 i18n 键。
    if (kOgLGitHubClientId.isEmpty) {
      OgLAppLog.instance.add(
        OgLI18n.instance.t('login', 'signIn'),
        'OAuth 未配置客户端凭据，已隐藏网页登录入口（OGL-AUTH-OAUTH-001）',
        severity: OgLNoticeSeverity.warning,
      );
    }
  }

  @override
  void dispose() {
    _activeOAuthFlow?.cancel();
    _input.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_busy) {
      return; // 回车连按 / 与按钮互斥：防双重提交
    }
    final String raw = _input.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = OgLI18n.instance.t('login', 'tokenRequired'));
      return;
    }
    final GhToken token = GhToken(raw);
    if (!token.looksValid) {
      setState(
        () => _error = OgLI18n.instance.t('login', 'tokenShapeInvalid'),
      );
      return;
    }
    await _finishLogin(token);
  }

  /// OAuth 登录：GitHub OAuth App **标准 Web Flow**（Authorization Code + PKCE）。
  ///
  /// 浏览器点一次 Authorize 即完成：本地回环收到 code → 带 client_secret +
  /// code_verifier 换 `gho_…` 令牌。不再使用 Device Flow。
  Future<void> _loginWithOAuth() async {
    const String clientId = kOgLGitHubClientId;
    const String clientSecret = kOgLGitHubClientSecret;
    if (clientId.isEmpty || clientSecret.isEmpty) {
      setState(() {
        _oauthError = OgLI18n.instance.t('login', 'oauthClientMissing');
      });
      return;
    }
    final GhOAuthWebFlow webFlow = GhOAuthWebFlow(
      clientId: clientId,
      clientSecret: clientSecret,
    );
    setState(() {
      _busy = true;
      _oauthError = null;
      _error = null;
      _activeOAuthFlow = webFlow;
      _phase = OgLI18n.instance.t('login', 'oauthWaiting');
    });
    try {
      final String raw = await webFlow.authorize(
        openUrl: (String url) async {
          final bool ok = await openExternalLink(
            Uri.parse(url),
            tag: '登录',
          );
          if (!ok) {
            // 抛出认证异常；UI 侧经 ogLUserError 转成原因文案（不直出 message）。
            throw const GhAuthException(
              'browser-open-failed',
              statusCode: 490,
            );
          }
        },
      );
      // ★ 不因「页面已 unmount」而放弃：授权成功意味着令牌已经到手，
      //   `_finishLogin` 内部的 setState 都有 mounted 守卫，照常走完
      //   落库 + 回读自检，宿主经 auth 通知刷新。
      if (mounted) {
        setState(() {
          _phase = OgLI18n.instance.t('login', 'verifying');
        });
      }
      if (mounted) {
        _activeOAuthFlow = null;
      }
      await _finishLogin(GhToken(raw));
    } on GhAuthException catch (error) {
      // ★ 4批B P1-2：用户取消（499）静默回待机，不弹"权限/令牌"错误。
      final String msg = ogLUserError(
        error,
        area: '登录', // i18n-allow: 日志区域名
        action: 'OAuth 授权', // i18n-allow: 日志动作名
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _oauthError = error.statusCode == 499 ? null : msg;
        _busy = false;
        _phase = '';
        _activeOAuthFlow = null;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _oauthError = ogLUserError(error);
        _busy = false;
        _phase = '';
        _activeOAuthFlow = null;
      });
    }
  }

  /// PAT 与 OAuth 共用的验证链：暂存 → 验证 → 转正 → 清缓存 → 回读自检。
  Future<void> _finishLogin(GhToken token) async {
    // ★ 4C P2-1：OAuth 返回时页面可能已卸载（用户返回/被替换），首行
    //   setState 必须有 mounted 守卫，否则验证结果落库前就抛异常。
    if (mounted) {
      setState(() {
        _busy = true;
        _error = null;
        _phase = OgLI18n.instance.t('login', 'verifying');
      });
    }

    final auth = widget.surface.domain.auth;
    final api = widget.surface.domain.api;
    final String pendingId = 'pending-${DateTime.now().millisecondsSinceEpoch}';
    // 记住登录前的激活账号：失败回滚时要回到**它**，而不是"最旧的账号"。
    // ★ 读它也必须包在保护内：此前这一行在 try 之外，一旦抛异常
    //   catch/finally 都不执行 → _busy 永久 true（按钮永久禁用、也无提示）。
    String? previousActive;
    String? promotedId;
    bool verified = false;
    // ★ 审计 b4c #17：记住登录前是否为游客态——失败回滚要恢复它
    //   （游客态下 previousActive 恒为 null，回滚分支否则什么都不做）。
    bool wasGuest = false;
    try {
      try {
        wasGuest = auth.isGuest;
        previousActive = await auth.activeAccountId();
      } on Object catch (error) {
        OgLAppLog.instance.add(_t('signIn'), '读取当前激活账号失败：$error');
      }
      OgLAppLog.instance.add(_t('signIn'), '1/4 暂存待验证账户（$pendingId）');
      await auth.saveAccount(
          GhAccount(
              id: pendingId,
              login: OgLI18n.instance.t('login', 'pendingSuffix')),
          token);
      // ★ 审计 b4c #10：占位账号只有登录流程自己能切（域层默认拒绝 pending-*），
      //   且此时状态记 signingIn 而不是 signedIn。
      await auth.switchTo(pendingId, allowPending: true);

      if (mounted) {
        setState(() {
          _phase = OgLI18n.instance.t('login', 'phaseVerify');
        });
      }
      OgLAppLog.instance.add(_t('signIn'), '2/4 验证令牌（GET /user）…');
      final me = await api.currentUser();
      OgLAppLog.instance.add(_t('signIn'), '3/4 验证成功：@${me.login}');

      if (mounted) {
        setState(() {
          _phase = OgLI18n.instance.t('login', 'phasePromote');
        });
      }
      // ★ 记下转正后的账号 id：回读失败回滚时要连它一起清掉（此前只清
      //   了 pendingId，失败登录会在保险库留下读不回 token 的半成品账号）。
      promotedId = 'user-${me.id}';
      await auth.saveAccount(
        GhAccount(
          id: promotedId,
          login: me.login,
          name: me.name,
          // ★ 头像地址必须存下来：此前不存 → GhAccount.avatarUrl 恒空，
          //   首页/个人页的头像永远不显示（只能显示占位图标）。
          avatarUrl: me.avatarUrl,
        ),
        token,
      );
      // ★ 4批B P1-1：先证明令牌能读回，再 switchTo 放行登录门；
      //   否则门在自检前就切到主壳，失败时用户看不到任何原因。
      final GhToken? probe = await auth.tokenFor(promotedId);
      if (probe == null) {
        throw StateError(OgLI18n.instance.t('login', 'vaultReadBackFailed'));
      }
      await auth.switchTo(promotedId);
      await auth.removeAccount(pendingId);
      await widget.surface.clearAllCaches();
      clearOgLRepoPageCaches();

      if (mounted) {
        setState(() {
          _phase = OgLI18n.instance.t('login', 'phaseVault');
        });
      }
      final readBack = await auth.activeToken();
      OgLAppLog.instance.add(
        _t('signIn'),
        '4/4 保险库回读：${readBack?.masked ?? "读取失败（令牌可能未落库）"}',
      );
      // 回读自检是**门**，不是日志：读不回来说明令牌没有真正落库，
      // 放行会得到"看起来登上了、处处 401"的假登录。
      if (readBack == null) {
        throw StateError(OgLI18n.instance.t('login', 'vaultReadBackFailed'));
      }
      // ★ 验证已全部通过：打上标记后退出 try。
      //   此前 onLoggedIn() 在 try 内——它若抛错会被当成"登录失败"回滚，
      //   可 token 其实已经正确落库。
      verified = true;
    } on Object catch (error) {
      try {
        // 回滚到登录前的激活账号（若有），再清掉本次的临时/半成品账号。
        // 顺序：先恢复激活态，避免 removeAccount 把 activeKey 清成"最旧账号"。
        if (previousActive != null && previousActive != pendingId) {
          await auth.switchTo(previousActive);
        } else if (wasGuest) {
          // ★ 审计 b4c #17：游客态登录失败要恢复游客身份——`switchTo(pending)`
          //   已清掉 `_guestMode`，不回滚就会「外壳仍在游客主壳、域层 isGuest
          //   却是 false / state 为 signedOut」的两边分叉。
          auth.markGuest();
        }
        await auth.removeAccount(pendingId);
        if (promotedId != null && promotedId != previousActive) {
          await auth.removeAccount(promotedId);
        }
      } on Object catch (cleanupError) {
        OgLAppLog.instance.add(
          _t('signIn'),
          '清理待验证账户失败：$cleanupError',
          severity: OgLNoticeSeverity.warning,
        );
      }
      // ★ 4批B P1-1：异常必须无条件落日志（即使页面已卸载）。
      final String shownMsg = ogLUserError(error);
      if (mounted) {
        setState(() {
          _error = OgLI18n.instance.t('login', 'verifyFailed',
              args: <String, String>{'error': shownMsg});
          _phase = '';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
    // ★ 登录成功后的宿主回调（通常 pop / 切页）放在 try 之外：它失败不该
    //   触发上面的回滚。这里只记日志。
    if (verified && mounted) {
      try {
        await widget.onLoggedIn();
      } on Object catch (error) {
        OgLAppLog.instance.add(
          _t('signIn'),
          '登录后跳转失败：$error',
          severity: OgLNoticeSeverity.warning,
        );
      }
    }
  }

  /// 打开引导页（**回顾模式**：不改动"已引导"标志，也不影响登录状态）。
  Future<void> _openOnboarding() async {
    // 先在同步段取好 Navigator：弹层关闭时不再依赖 builder 的 context。
    final NavigatorState navigator = Navigator.of(context);
    await navigator.push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => OnboardingPage(
          surface: widget.surface,
          review: true,
          onFinished: () => navigator.pop(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Future<void> Function()? skip = widget.onSkip;
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: OgLAppBar(
        title: Text(OgLI18n.instance.t('login', 'title')),
        // 左上角：**重新触发引导**（商业规范：引导只自动弹一次，
        // 之后由用户在这里主动唤起；设置页也有对应入口）。
        automaticallyImplyLeading: false,
        leading: IconButton(
          icon: const Icon(OgLIcons.schoolOutlined),
          // 可点但没有说明的图标，对屏幕阅读器（与普通用户）都是谜：
          // 补 tooltip 说明它打开引导。
          tooltip: OgLI18n.instance.t('common', 'guide'),
          onPressed: _busy ? null : () => unawaited(_openOnboarding()),
        ),
        actions: <Widget>[
          if (skip != null)
            TextButton(
              onPressed: _busy || _skipping
                  ? null
                  : () async {
                      setState(() => _skipping = true);
                      try {
                        await skip();
                      } catch (error) {
                        // ★ 4C P2-4：跳过失败不能成为未处理异步异常。
                        OgLAppLog.instance.failure(
                          '登录',
                          '跳过登录',
                          error,
                        );
                        if (mounted) {
                          final String msg = ogLUserError(error);
                          setState(() => _error = msg);
                        }
                      } finally {
                        if (mounted) {
                          setState(() => _skipping = false);
                        }
                      }
                    },
              child: Text(OgLI18n.instance.t('login', 'skip')),
            ),
        ],
      ),
      body: OgLReveal(
          delay: Duration.zero,
          child: ListView(
            padding: ogLFormPadding(context),
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(OgLSpace.lg),
                decoration: BoxDecoration(
                  // ★ v29 P1（V1-43）：提示卡原本是 `primaryContainer.withAlpha(28)`，
                  //   在页面底色（surfaceContainerLow 级）上对比只有 1.02:1 且无描边，
                  //   卡片边界读不出来（悬空的三行字）。改用实色阶 + 1dp 描边，
                  //   色相语义不变（仍是中性容器，不引入新的语义色）。
                  color: cs.surfaceContainerHigh,
                  borderRadius: OgLRadius.cMd,
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const OgLTonalIcon(OgLIcons.security,
                        tone: OgLTone.primary),
                    const SizedBox(width: OgLSpace.md),
                    Expanded(
                      child: Text(
                        // 保险库说明：`vaultNote`（含平台与域名等专有名词，不译）。
                        OgLI18n.instance.t('login', 'vaultNote'),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: OgLSpace.lg),
              TextField(
                controller: _input,
                obscureText: _obscure,
                enabled: !_busy,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.visiblePassword,
                autofillHints: const <String>[],
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: OgLI18n.instance.t('login', 'tokenLabel'),
                  hintText: 'ghp_… / github_pat_…',
                  // ★ v29 P2（V1-44）：placeholder 与真实输入值原本同级（同色同重），
                  //   空框容易被误读成"已经填了 token"。降一档：onSurfaceVariant 再淡一点。
                  hintStyle: TextStyle(
                    color: cs.onSurfaceVariant.withValues(alpha: 0.75),
                  ),
                  prefixIcon: const Icon(OgLIcons.key),
                  // ★ v30 批5-B（AB-23）：明文/密文图标此前硬换（`obscureText`
                  //   本身按「不该加动画」保持硬切，只给图标加档位化淡入）。
                  suffixIcon: IconButton(
                    icon: AnimatedSwitcher(
                      duration: OgLAnim.fast(context),
                      switchInCurve: OgLAnim.curve(context),
                      switchOutCurve: OgLAnim.curve(context),
                      child: Icon(
                        _obscure ? OgLIcons.visibility : OgLIcons.visibilityOff,
                        key: ValueKey<bool>(_obscure),
                      ),
                    ),
                    tooltip: _obscure
                        ? OgLI18n.instance.t('login', 'showToken')
                        : OgLI18n.instance.t('login', 'hideToken'),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
                onSubmitted: (String _) async {
                  // ★ LG-05：按钮禁用不等于键盘提交也被拦——连按 Enter
                  //   会重复发起登录。与按钮同一把闸。
                  if (_busy) {
                    return;
                  }
                  await _login();
                },
                onChanged: (String _) {
                  // 每次输入变化都要重建：主按钮的可用性跟着 `_canSubmit` 走
                  // （空 → 禁用，有内容 → 可点）；同时顺手清掉旧的失败提示。
                  setState(() => _error = null);
                },
              ),
              const SizedBox(height: OgLSpace.md),
              // ★ v30 批5-B（AB-22）：提交中此前是「spinner 行 ↔ 文案」整块硬换；
              //   现在两态淡入淡出（档位 0 瞬时）。按钮占满整行宽（ListView 的
              //   紧约束），宽度不会因两态文案长度不同而跳。
              FilledButton(
                onPressed: _busy || !_canSubmit ? null : _login,
                child: AnimatedSwitcher(
                  duration: OgLAnim.fast(context),
                  switchInCurve: OgLAnim.curve(context),
                  switchOutCurve: OgLAnim.curve(context),
                  layoutBuilder: (Widget? current, List<Widget> previous) =>
                      Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      ...previous,
                      if (current != null) current,
                    ],
                  ),
                  child: _busy
                      ? Row(
                          key: const ValueKey<String>('login-busy'),
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            SizedBox(
                              width: 16,
                              height: 16,
                              child: OgLInlineSpinner(),
                            ),
                            SizedBox(width: OgLSpace.sm),
                            Text(OgLI18n.instance.t('login', 'verifying')),
                          ],
                        )
                      : Text(
                          OgLI18n.instance.t('login', 'signIn'),
                          key: const ValueKey<String>('login-idle'),
                        ),
                ),
              ),
              // ★ v30 批5-B（AB-22）：以下四处（阶段文案 / 取消按钮 / 错误卡 /
              //   OAuth 错误）此前都是裸条件直接插进 `ListView.children` ——
              //   出现/消失时列表下方整体下移。现在各自占**固定槽位**（空态用
              //   `SizedBox(width: double.infinity)` 保住宽度，高度收拢），
              //   槽内走档位化过渡。`_phase` 是高频文案刷新，只做淡入（不
              //   AnimatedSize，避免"呼吸"感）。
              AnimatedSwitcher(
                duration: OgLAnim.fast(context),
                switchInCurve: OgLAnim.curve(context),
                switchOutCurve: OgLAnim.curve(context),
                layoutBuilder: (Widget? current, List<Widget> previous) =>
                    Stack(
                  alignment: Alignment.topCenter,
                  children: <Widget>[
                    ...previous,
                    if (current != null) current,
                  ],
                ),
                child: _phase.isEmpty
                    ? const SizedBox.shrink(key: ValueKey<String>('phase-none'))
                    : Padding(
                        key: const ValueKey<String>('phase-on'),
                        padding: const EdgeInsets.only(top: OgLSpace.sm),
                        child: Text(
                          _phase,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
              ),
              // ★ 1批B P1-1：浏览器授权等待期间允许取消（否则关掉标签页会
              //   把登录页锁到超时）。
              AnimatedSize(
                duration: OgLAnim.fast(context),
                curve: OgLAnim.curve(context),
                alignment: Alignment.topCenter,
                child: _activeOAuthFlow == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: OgLSpace.sm),
                        child: TextButton(
                          onPressed: () => _activeOAuthFlow?.cancel(),
                          child: Text(OgLI18n.instance.t('common', 'cancel')),
                        ),
                      ),
              ),
              AnimatedSize(
                duration: OgLAnim.medium(context),
                curve: OgLAnim.curve(context),
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: OgLAnim.fast(context),
                  switchInCurve: OgLAnim.curve(context),
                  switchOutCurve: OgLAnim.curve(context),
                  layoutBuilder: (Widget? current, List<Widget> previous) =>
                      Stack(
                    alignment: Alignment.topCenter,
                    children: <Widget>[
                      ...previous,
                      if (current != null) current,
                    ],
                  ),
                  child: _error == null
                      ? const SizedBox(
                          key: ValueKey<String>('error-none'),
                          width: double.infinity,
                        )
                      : Padding(
                          key: const ValueKey<String>('error-on'),
                          padding: const EdgeInsets.only(top: OgLSpace.md),
                          child: OgLFormErrorCard(
                            // 错误详情：保留原始异常 + 引导去「关于」页复制。
                            OgLI18n.instance.t(
                              'login',
                              'errorDetail',
                              args: <String, String>{'error': _error ?? ''},
                            ),
                          ),
                        ),
                ),
              ),
              // ── OAuth App 标准 Web Flow（Client ID/Secret 未注入时整块隐藏）──
              if (kOgLGitHubClientId.isNotEmpty &&
                  kOgLGitHubClientSecret.isNotEmpty) ...<Widget>[
                const SizedBox(height: OgLSpace.lg),
                Row(
                  children: <Widget>[
                    const Expanded(child: Divider()),
                    Padding(
                      padding:
                          const EdgeInsets.symmetric(horizontal: OgLSpace.md),
                      child: Text(
                        OgLI18n.instance.t('login', 'orDivider'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    const Expanded(child: Divider()),
                  ],
                ),
                const SizedBox(height: OgLSpace.lg),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _loginWithOAuth,
                  icon: const Icon(OgLIcons.openExternal),
                  label: Text(OgLI18n.instance.t('login', 'oauthButton')),
                ),
                // ★ v30 批5-B（AB-22）：OAuth 错误同样占固定槽位 + 档位化过渡。
                AnimatedSize(
                  duration: OgLAnim.medium(context),
                  curve: OgLAnim.curve(context),
                  alignment: Alignment.topCenter,
                  child: AnimatedSwitcher(
                    duration: OgLAnim.fast(context),
                    switchInCurve: OgLAnim.curve(context),
                    switchOutCurve: OgLAnim.curve(context),
                    layoutBuilder: (Widget? current, List<Widget> previous) =>
                        Stack(
                      alignment: Alignment.topCenter,
                      children: <Widget>[
                        ...previous,
                        if (current != null) current,
                      ],
                    ),
                    child: _oauthError == null
                        ? const SizedBox(
                            key: ValueKey<String>('oauth-error-none'),
                            width: double.infinity,
                          )
                        : Padding(
                            key: const ValueKey<String>('oauth-error-on'),
                            padding: const EdgeInsets.only(top: OgLSpace.md),
                            child: Text(
                              _oauthError!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                  ),
                ),
              ],
            ],
          )),
    );
  }
}
