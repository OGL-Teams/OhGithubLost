/// L3 展示级 · 首次引导（分步）。
///
/// ## 分步设计
/// 用 `PageView` 把引导拆成 5 步：
/// **语言与外观** → 欢迎 → 权限 → 隐私 → 完成。
///
/// - 「语言与外观」放**第一步**：这两件事必须在用户看懂任何文案之前定下来；
/// - **不含登录**：按商业规范，登录不属于引导流程（登录页左上角可随时重看引导，
///   设置页也有全部设置项）。
///
/// ## 权限是「真请求」
/// 权限获取走 [OgLPermissionGateway]（不同平台不同网关）：
/// - 存储：用真实写入探针**主动获取**；失败则**弹窗**说明并**跳转**系统设置；
/// - 通知：弹窗说明后跳转系统设置（纯 Dart 无法直接申请）。
/// 拿不到就如实告诉用户，绝不自称已授权。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/notifier.dart';
import '../controller/feedback/overlays.dart';
import '../controller/notice_center.dart';
import '../controller/permissions.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/async/skeleton.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/rows/og_l_list.dart';

/// 取 `onboarding` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'onboarding', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 取 `settings` 分片文案（引导里的「语言 / 外观」直接复用设置页的词条）。
/// 首次引导页。
class OnboardingPage extends StatefulWidget {
  /// 创建引导页。
  const OnboardingPage({
    required this.surface,
    required this.onFinished,
    this.review = false,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 完成回调（首次引导点「开始使用」/ 回顾模式点「完成」）。
  final VoidCallback onFinished;

  /// 是否「回顾模式」（从设置页进入；完成时不改动引导标志）。
  final bool review;

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  static const int _stepCount = 3;

  /// 「权限」页在 3 步中的下标（第 2 步）。
  ///
  /// 只有这一步需要等 `_infos`（权限探测结果）；其余步骤不应被它连累。
  static const int _permissionStepIndex = 1;

  late final OgLPermissionGateway _gateway = ogLPermissionGateway(
    storageProbe: widget.surface.ensureStorage,
    storageLocation: widget.surface.appStoragePath,
  );
  final PageController _page = PageController();

  int _step = 0;
  List<OgLPermissionInfo>? _infos;
  String? _error;
  OgLPermission? _busyPermission;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final List<OgLPermissionInfo> infos = await _gateway.describe();
      if (!mounted) {
        return;
      }
      setState(() {
        _infos = infos;
        _error = null;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        // 读 permissions 失败必须让用户看见并可重试，不能伪装成"没有权限项"。
        _error = _t('permissionListFailed', {'error': ogLUserError(error)});
        _infos = null;
      });
      OgLAppLog.instance.add(
        _t('title'),
        _t('permissionListFailed', {'error': ogLUserError(error)}),
        severity: OgLNoticeSeverity.warning,
      );
    }
  }

  Future<void> _request(OgLPermissionInfo info) async {
    if (_busyPermission != null) {
      return;
    }
    setState(() => _busyPermission = info.permission);
    OgLAppLog.instance.add(
      _t('title'),
      _t('requestingPermission',
          {'title': info.title, 'platform': _gateway.platformLabel}),
    );
    OgLPermissionStatus status;
    try {
      status = await _gateway.request(info.permission);
    } catch (error) {
      OgLAppLog.instance.add(
        _t('title'),
        _t('permissionRequestFailed', {'error': ogLUserError(error)}),
        severity: OgLNoticeSeverity.warning,
      );
      status = OgLPermissionStatus.needsUserAction;
    }
    if (!mounted) {
      return;
    }
    setState(() => _busyPermission = null);
    await _load();
    if (!mounted) {
      return;
    }
    await _explain(info, status);
  }

  /// 请求后的弹窗说明：能自动获取就报喜；否则说明为什么要手动、如何跳转。
  Future<void> _explain(
    OgLPermissionInfo info,
    OgLPermissionStatus status,
  ) async {
    switch (status) {
      case OgLPermissionStatus.granted:
        OgLNotifier.of(context).info(_t('ready', {'title': info.title}));
        return;
      case OgLPermissionStatus.notRequired:
        OgLNotifier.of(context).info(_t('noAuthNeeded', {'title': info.title}));
        return;
      case OgLPermissionStatus.needsUserAction:
      case OgLPermissionStatus.unsupported:
        await ogLShowDialog<void>(
          context: context,
          builder: (BuildContext dialogContext) => AlertDialog(
            title: Text(info.title),
            content: Text(
              status == OgLPermissionStatus.unsupported
                  ? _t('cannotInApp', {'rationale': info.rationale})
                  : _t('enableInSettings', {'rationale': info.rationale}),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(_t('gotIt')),
              ),
              if (_gateway.canOpenSettings)
                FilledButton(
                  onPressed: () async {
                    Navigator.of(dialogContext).pop();
                    await _gateway.request(info.permission);
                    await _load();
                  },
                  child: Text(_t('openSettings')),
                ),
            ],
          ),
        );
        return;
    }
  }

  Future<void> _next() async {
    if (_step >= _stepCount - 1) {
      await _finish();
      return;
    }
    await _page.nextPage(
      duration: OgLAnim.pageViewDuration(context),
      curve: OgLAnim.largeCurve(context),
    );
  }

  Future<void> _back() async {
    if (_step <= 0) {
      return;
    }
    await _page.previousPage(
      duration: OgLAnim.pageViewDuration(context),
      curve: OgLAnim.largeCurve(context),
    );
  }

  /// 完成闸门：连点「完成」只执行一次（异步写盘期间第二次点击会二次 pop）。
  bool _finishing = false;

  Future<void> _finish() async {
    if (_finishing) {
      return;
    }
    _finishing = true;
    if (!widget.review) {
      // ★ 写"已引导"标志失败不能把用户卡在引导页：此前无 try，抛错后
      //   onFinished() 永不调用，用户进不去应用也没提示。
      try {
        await widget.surface.settings.setOnboardingDone(true);
      } on Object catch (error) {
        OgLAppLog.instance.add(
          _t('onboardingTitle'),
          '写入引导完成标志失败（仍进入应用）：$error',
          severity: OgLNoticeSeverity.warning,
        );
      }
    }
    if (mounted) {
      widget.onFinished();
    } else {
      _finishing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar:
          widget.review ? OgLAppBar(title: Text(_t('permissionGuide'))) : null,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            const SizedBox(height: OgLSpace.sm),
            _progress(theme),
            Expanded(
              child: PageView(
                controller: _page,
                onPageChanged: (int value) => setState(() => _step = value),
                children: <Widget>[
                  // 简化后的三步：欢迎+偏好合并 → 权限+隐私合并 → 许可+完成。
                  // 原 6 步把"欢迎"与"外观偏好"拆开、又单独一页隐私说明，
                  // 新用户要点 6 次才能开始用——没人读，也没人想读。
                  _welcomeStep(theme),
                  _permissionStep(theme),
                  _licenseStep(theme),
                ],
              ),
            ),
            _navBar(theme),
          ],
        ),
      ),
    );
  }

  Widget _progress(ThemeData theme) => Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: OgLSpace.xl, vertical: OgLSpace.sm),
        child: Row(
          children: <Widget>[
            for (int i = 0; i < _stepCount; i++)
              Expanded(
                child: Container(
                  height: 4,
                  margin: const EdgeInsets.symmetric(horizontal: OgLSpace.xxs),
                  decoration: BoxDecoration(
                    color: i <= _step
                        ? theme.colorScheme.primary
                        : theme.colorScheme.surfaceContainerHighest,
                    borderRadius: OgLRadius.cXs,
                  ),
                ),
              ),
          ],
        ),
      );

  Widget _navBar(ThemeData theme) {
    // 仅「权限」页在探测完成前禁用「下一步」，并**说明原因**；
    // 其余步骤不因 `_infos == null` 被莫名禁用（以前是全部步骤一起禁用）。
    final bool permissionPending =
        _step == _permissionStepIndex && _infos == null && _error == null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          OgLSpace.xl, OgLSpace.sm, OgLSpace.xl, OgLSpace.lg),
      child: Row(
        children: <Widget>[
          if (_step > 0)
            TextButton(onPressed: _back, child: Text(_t('previous'))),
          // ★ 7批C P1-1：中点与提示可收缩，避免 320dp × 3.2x 溢出。
          Expanded(
            child: Center(
              child: Text(
                '${_step + 1} / $_stepCount',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ),
          ),
          if (permissionPending)
            Flexible(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: OgLSpace.sm),
                child: Text(
                  _t('detectingPermissions'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
          FilledButton(
            onPressed: permissionPending ? null : _next,
            child: Text(
              _step >= _stepCount - 1
                  ? (widget.review ? _t('finish') : _t('getStarted'))
                  : _t('next'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepBody(ThemeData theme, {required List<Widget> children}) =>
      ListView(
        padding: const EdgeInsets.all(OgLSpace.xl),
        // 三个步骤共用此入口：逐项错峰入场，翻页时内容不再整块"啪"地出现。
        children: OgLRevealList.of(context, children),
      );

  /// 第 1 步：**语言与外观**。
  ///
  /// 放在最前面：语言决定用户能不能看懂后面的每一步，外观决定整体观感。
  /// 两者都**即时生效**（改完立刻能看到），并复用设置页的同一套状态与词条。

  Widget _welcomeStep(ThemeData theme) => _stepBody(
        theme,
        children: <Widget>[
          const SizedBox(height: OgLSpace.xl),
          Icon(OgLIcons.hubOutlined,
              size: OgLIconSize.hero, color: theme.colorScheme.primary),
          const SizedBox(height: OgLSpace.lg),
          Text(
            _t('welcomeTitle'),
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: OgLSpace.sm),
          Text(
            // 亲人版：三句以内，口语、温和、不官话。
            _t('welcomeLine'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: OgLSpace.lg),
          Container(
            padding: const EdgeInsets.all(OgLSpace.md),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: OgLRadius.cMd,
            ),
            child: Row(
              children: <Widget>[
                const OgLTonalIcon(OgLIcons.phoneAndroid,
                    tone: OgLTone.primary),
                const SizedBox(width: OgLSpace.md),
                Expanded(
                  child: Text(
                    _t('currentPlatform', {'platform': _gateway.platformLabel}),
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
              ],
            ),
          ),
        ],
      );

  Widget _permissionStep(ThemeData theme) => _stepBody(
        theme,
        children: <Widget>[
          Text(_t('permissionIntro'), style: theme.textTheme.titleMedium),
          const SizedBox(height: OgLSpace.sm),
          if (_error != null)
            OgLAsyncErrorPane(message: _error!, onRetry: _load)
          else if (_infos == null)
            const Padding(
              padding: EdgeInsets.all(OgLSpace.xl),
              // 真实内容 = 权限卡（surfaceContainerLow 卡片 + 音调方块 40 +
              // 标题 + 说明行）。
              child: Align(
                alignment: Alignment.topCenter,
                child: OgLSkeletonCards(
                  cards: 3,
                  leading: true,
                  leadingRadius: OgLRadius.cMd,
                  lines: 1,
                  padding: EdgeInsets.zero,
                ),
              ),
            )
          else
            for (final OgLPermissionInfo info in _infos!)
              Padding(
                padding: const EdgeInsets.only(bottom: OgLSpace.sm),
                child: Container(
                  padding: const EdgeInsets.all(OgLSpace.md),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: OgLRadius.cMd,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          OgLTonalIcon(
                            _statusIcon(info.status),
                            tone: info.status == OgLPermissionStatus.granted
                                ? OgLTone.primary
                                : OgLTone.neutral,
                          ),
                          const SizedBox(width: OgLSpace.sm),
                          Expanded(
                            child: Text(
                              info.title,
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                          Flexible(
                            child: OgLStatusPill(
                              _statusText(info.status),
                              tone: info.status == OgLPermissionStatus.granted
                                  ? OgLTone.primary
                                  : OgLTone.neutral,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: OgLSpace.sm),
                      Text(info.rationale, style: theme.textTheme.bodySmall),
                      const SizedBox(height: OgLSpace.sm),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: FilledButton.tonal(
                          onPressed: _busyPermission == null && !info.ready
                              ? () => _request(info)
                              : null,
                          child: Text(
                            _busyPermission == info.permission
                                ? _t('fetching')
                                : info.ready
                                    ? _t('readyState')
                                    : _t('fetchOrSettings'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      );

  Widget _licenseStep(ThemeData theme) => _stepBody(
        theme,
        children: <Widget>[
          const SizedBox(height: OgLSpace.sm),
          Row(
            children: <Widget>[
              Icon(OgLIcons.gavelOutlined, color: theme.colorScheme.primary),
              const SizedBox(width: OgLSpace.sm),
              Expanded(
                child: Text(
                  _t('licenseTitle'),
                  style: theme.textTheme.headlineSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: OgLSpace.md),
          // 亲人版：三句以内，短、温和、不官话。
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(OgLSpace.md),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer,
              borderRadius: OgLRadius.cSm,
            ),
            child: Text(
              _t('licenseSimple'),
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSecondaryContainer),
            ),
          ),
          const SizedBox(height: OgLSpace.md),
          // 权威声明：唯一生效的是仓库 LICENSE 全文；本页只是说明。
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(OgLSpace.md),
            decoration: BoxDecoration(
              color: theme.colorScheme.errorContainer,
              borderRadius: OgLRadius.cSm,
            ),
            child: Text(
              _t('licenseAuthoritativeLine'),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onErrorContainer),
            ),
          ),
          const SizedBox(height: OgLSpace.sm),
          Text(
            _t('licenseOfficialLine'),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: OgLSpace.lg),
          // 条款全文默认折叠；细节一条不少。
          Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            color: theme.colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(borderRadius: OgLRadius.cMd),
            child: ExpansionTile(
              leading: const OgLTonalIcon(OgLIcons.descriptionOutlined),
              title: Text(
                _t('licenseFullText'),
                style: theme.textTheme.titleSmall,
              ),
              childrenPadding: const EdgeInsets.fromLTRB(
                  OgLSpace.lg, 0, OgLSpace.lg, OgLSpace.lg),
              children: <Widget>[
                SelectableText(
                  _t('onboardingLicenseBody'),
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.6),
                ),
              ],
            ),
          ),
          const SizedBox(height: OgLSpace.xl),
        ],
      );

  String _statusText(OgLPermissionStatus status) {
    switch (status) {
      case OgLPermissionStatus.granted:
        return _t('stateGranted');
      case OgLPermissionStatus.needsUserAction:
        return _t('stateManual');
      case OgLPermissionStatus.notRequired:
        return _t('stateNotNeeded');
      case OgLPermissionStatus.unsupported:
        return _t('stateUnsupported');
    }
  }

  IconData _statusIcon(OgLPermissionStatus status) {
    switch (status) {
      case OgLPermissionStatus.granted:
        return OgLIcons.checkCircleOutline;
      case OgLPermissionStatus.needsUserAction:
        return OgLIcons.privacyTipOutlined;
      case OgLPermissionStatus.notRequired:
        return OgLIcons.removeCircleOutline;
      case OgLPermissionStatus.unsupported:
        return OgLIcons.blockOutlined;
    }
  }
}
