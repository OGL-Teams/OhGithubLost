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

import '../controller/error_presenter.dart';
import '../controller/link_opener.dart';
import '../controller/notice_center.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/theme.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/og_l_form_error.dart';
import '../view/widgets/og_l_form_padding.dart';
import '../view/widgets/og_l_list.dart';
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
  bool _obscure = true;
  String? _error;
  String _phase = '';

  /// OAuth Device Flow 状态（null = 未启动）。
  /// Web Flow 状态直接写 `_phase`（复用页面现有提示行，无独立字段）。
  GhOAuthStatus? _oauthStatus;
  GhOAuthCode? _oauthCode;
  String? _oauthError;

  @override
  void dispose() {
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

  /// OAuth 登录：**Web Flow 优先**（浏览器点一次 Continue 即完成，无抄码
  /// 无轮询），平台不支持或用户取消时回落 Device Flow（手动输码）。
  /// 两者产出的都是 OAuth App `gho_…` 令牌（永不过期，除非手动撤销）。
  Future<void> _loginWithOAuth() async {
    const String clientId = kOgLGitHubClientId;
    if (clientId.isEmpty) {
      setState(() {
        _oauthError = OgLI18n.instance.t('login', 'oauthClientMissing');
      });
      return;
    }
    setState(() {
      _busy = true;
      _oauthError = null;
      _error = null;
      _phase = '';
      _oauthStatus = null;
    });
    try {
      // ── 第一优先：Web Flow（本地回环回调）───────────────────────────
      if (mounted) {
        setState(() => _phase = OgLI18n.instance.t('login', 'oauthWaiting'));
      }
      final GhOAuthWebFlow webFlow = GhOAuthWebFlow(clientId: clientId);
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
              statusCode: 400,
            );
          }
        },
        onStatus: null,
      );
      if (!mounted) {
        return;
      }
      await _finishLogin(GhToken(raw));
    } on UnsupportedError {
      // Web 平台无本地监听能力 → 直接走 Device Flow。
      await _loginWithDeviceFlow();
    } on GhAuthException catch (error) {
      if (!mounted) {
        return;
      }
      // 用户在浏览器点了取消 / 回调失败 → 回落 Device Flow（还能救）。
      // 判定用 statusCode（domain 层语义），不匹配中文字面量。
      final bool userCancelled = error.statusCode == 401;
      if (userCancelled) {
        await _loginWithDeviceFlow();
        return;
      }
      setState(() {
        _oauthError = ogLUserError(
          error,
          area: '登录', // i18n-allow: 日志区域名
          action: 'OAuth 授权', // i18n-allow: 日志动作名
        );
        _busy = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _oauthError = ogLUserError(error);
        _busy = false;
      });
    }
  }

  /// OAuth Device Flow 登录（抄码轮询，Web Flow 的回落通道）。
  Future<void> _loginWithDeviceFlow() async {
    const String clientId = kOgLGitHubClientId;
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = true;
      _oauthError = null;
      _phase = '';
      _oauthStatus = GhOAuthStatus.pending;
    });
    try {
      final GhOAuthDeviceFlow flow = GhOAuthDeviceFlow(clientId: clientId);
      final GhOAuthCode code = await flow.start();
      if (!mounted) {
        return;
      }
      setState(() => _oauthCode = code);
      final String raw = await flow.poll(
        code,
        onStatus: (GhOAuthStatus status) {
          if (mounted) {
            setState(() => _oauthStatus = status);
          }
        },
      );
      if (!mounted) {
        return;
      }
      setState(() => _oauthCode = null);
      await _finishLogin(GhToken(raw));
    } on GhAuthException catch (error) {
      if (mounted) {
        setState(() {
          _oauthError = ogLUserError(
            error,
            area: '登录', // i18n-allow: 日志区域名
            action: 'OAuth 授权', // i18n-allow: 日志动作名
          );
          _busy = false;
          _oauthCode = null;
        });
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _oauthError = ogLUserError(error);
          _busy = false;
          _oauthCode = null;
        });
      }
    }
  }

  /// PAT 与 OAuth 共用的验证链：暂存 → 验证 → 转正 → 清缓存 → 回读自检。
  Future<void> _finishLogin(GhToken token) async {
    setState(() {
      _busy = true;
      _error = null;
      _phase = OgLI18n.instance.t('login', 'verifying');
    });

    final auth = widget.surface.domain.auth;
    final api = widget.surface.domain.api;
    final String pendingId = 'pending-${DateTime.now().millisecondsSinceEpoch}';
    // 记住登录前的激活账号：失败回滚时要回到**它**，而不是"最旧的账号"。
    // ★ 读它也必须包在保护内：此前这一行在 try 之外，一旦抛异常
    //   catch/finally 都不执行 → _busy 永久 true（按钮永久禁用、也无提示）。
    String? previousActive;
    String? promotedId;
    bool verified = false;
    try {
      try {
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
      await auth.switchTo(pendingId);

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
        GhAccount(id: promotedId, login: me.login, name: me.name),
        token,
      );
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
      if (mounted) {
        setState(() {
          _error = OgLI18n.instance.t('login', 'verifyFailed',
              args: <String, String>{'error': ogLUserError(error)});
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
    return Scaffold(
      appBar: OgLAppBar(
        title: Text(OgLI18n.instance.t('login', 'title')),
        // 左上角：**重新触发引导**（商业规范：引导只自动弹一次，
        // 之后由用户在这里主动唤起；设置页也有对应入口）。
        automaticallyImplyLeading: false,
        leading: IconButton(
          icon: const Icon(Icons.school_outlined),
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
                  color: Theme.of(context)
                      .colorScheme
                      .primaryContainer
                      .withAlpha(28),
                  borderRadius: OgLRadius.cLg,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const OgLTonalIcon(Icons.security, tone: OgLTone.primary),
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
                decoration: InputDecoration(
                  labelText: OgLI18n.instance.t('login', 'tokenLabel'),
                  hintText: 'ghp_… / github_pat_…',
                  prefixIcon: const Icon(Icons.key),
                  suffixIcon: IconButton(
                    icon: Icon(
                        _obscure ? Icons.visibility : Icons.visibility_off),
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
                  if (_error != null) {
                    setState(() => _error = null);
                  }
                },
              ),
              const SizedBox(height: OgLSpace.md),
              FilledButton(
                onPressed: _busy ? null : _login,
                child: _busy
                    ? Row(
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
                    : Text(OgLI18n.instance.t('login', 'signIn')),
              ),
              if (_phase.isNotEmpty) ...<Widget>[
                const SizedBox(height: OgLSpace.sm),
                Text(_phase, style: Theme.of(context).textTheme.bodySmall),
              ],
              if (_error != null) ...<Widget>[
                const SizedBox(height: OgLSpace.md),
                OgLFormErrorCard(
                  // 错误详情：保留原始异常 + 引导去「关于」页复制。
                  OgLI18n.instance.t(
                    'login',
                    'errorDetail',
                    args: <String, String>{'error': _error ?? ''},
                  ),
                ),
              ],
              // ── OAuth Device Flow（Client ID 未注入时整块隐藏）──────
              if (kOgLGitHubClientId.isNotEmpty) ...<Widget>[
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
                if (_oauthCode != null) ...<Widget>[
                  const SizedBox(height: OgLSpace.lg),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(OgLSpace.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text(
                            OgLI18n.instance.t('login', 'oauthStep1'),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: OgLSpace.sm),
                          SelectableText(
                            _oauthCode!.verificationUri,
                            style: const TextStyle(fontFamily: kOglMonoFamily),
                          ),
                          const SizedBox(height: OgLSpace.md),
                          Text(
                            OgLI18n.instance.t('login', 'oauthStep2'),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: OgLSpace.sm),
                          SelectableText(
                            _oauthCode!.userCode,
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(
                                  fontFamily: kOglMonoFamily,
                                  letterSpacing: 4,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: OgLSpace.md),
                          Text(
                            _oauthStatus == GhOAuthStatus.granted
                                ? OgLI18n.instance.t('login', 'oauthGranted')
                                : OgLI18n.instance.t('login', 'oauthWaiting'),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (_oauthError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: OgLSpace.md),
                    child: Text(
                      _oauthError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ],
          )),
    );
  }
}
