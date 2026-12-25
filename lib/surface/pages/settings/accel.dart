/// L3 展示级 · 设置页的 **Release 下载加速**段（`accel.dart`）。
///
/// 从 `settings_page.dart` 拆出，行为与文案零变化；由宿主 State 提供
/// `surface` / `notifier` / `showDialog` / `dialogWidth` / `mounted` 回调。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../../controller/feedback/notifier.dart';
import '../../controller/feedback/overlays.dart';
import '../../controller/guard/accel.dart';
import '../../controller/notice_center.dart';
import '../../core/i18n/og_l_i18n.dart';
import '../../settings.dart';
import '../../surface_bridge.dart';
import '../../view/motion/animations.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_radius.dart';
import '../../view/tokens/og_l_space.dart';
import '../../view/widgets/flat_list.dart';
import './rows.dart';

/// 加速段宿主契约：由 `_SettingsPageState` 实现并透传。
abstract class OgLSettingsAccelHost {
  /// 表面桥。
  SurfaceBridge get surface;

  /// 统一提示通道。
  OgLNotifier get notifier;

  /// 宿主是否仍挂载（异步返回后判定）。
  bool get hostMounted;

  /// 统一弹窗入口（档位动效）。
  Future<T?> showOgLDialog<T>({
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  });

  /// 弹窗内容宽度。
  double dialogWidth(BuildContext context, {double max = 520});
}

/// 加速通道段构建与交互（纯展示级；状态仍由宿主 State 持有）。
class OgLSettingsAccelSection {
  /// 创建。
  const OgLSettingsAccelSection(this.host);

  /// 宿主 shell。
  final OgLSettingsAccelHost host;

  /// 统一提示入口。
  OgLNotifier get _notifier => host.notifier;

  /// 最近一次 `tiles(context, …)` 传入的上下文（弹窗类方法在里面用）。
  BuildContext? _currentContext;

  /// 小标题行（与 settings/rows.dart 的副标题同样式）。
  Widget _subTitle(ThemeData theme, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(
            OgLSpace.lg, OgLSpace.md, OgLSpace.lg, OgLSpace.xxs),
        child: Text(
          text,
          style: theme.textTheme.labelLarge
              ?.copyWith(color: theme.colorScheme.primary),
        ),
      );

  /// 展示加速段（总开关 + 条件内容）。
  List<Widget> tiles(
    BuildContext context,
    ThemeData theme,
    OgLSettings value,
  ) {
    _currentContext = context;
    final List<Widget> tiles = <Widget>[
      OgLSettingsSwitchRow(
        title: OgLI18n.instance.t('settings', 'accelTitle'),
        value: value.releaseProxyEnabled,
        onChanged: (bool on) => unawaited(ogLSettingsToggleAccel(on)),
      ),
    ];
    // 总开关之后的条件内容（约 120 行的插拔）挂**过渡**：开关一拨
    // 不再瞬间撑开 / 收起整块内容。
    tiles.add(
      AnimatedSize(
        duration: OgLAnim.medium(context),
        curve: OgLAnim.curve(context),
        alignment: Alignment.topCenter,
        child: !value.releaseProxyEnabled
            ? const SizedBox(width: double.infinity)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // ── 风险警示：API 兼容性 + 易泄露（放在最前，先读再开）──
                  Padding(
                    padding: kOgLFlatRowPadding,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Icon(
                              OgLIcons.warningAmberRounded,
                              size: OgLIconSize.md,
                              color: theme.colorScheme.onErrorContainer,
                            ),
                            const SizedBox(width: OgLSpace.sm),
                            Expanded(
                              child: Text(
                                OgLI18n.instance
                                    .t('settings', 'accelCompatWarning'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onErrorContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: OgLSpace.sm),
                        Text(
                          OgLI18n.instance.t('settings', 'accelLeakWarning'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onErrorContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // ── 适用范围：哪些资源允许走通道 ──────────────────────
                  // 前缀式代理开放的端点有限（有的能转 Release 附件却转不了仓库图片），
                  // 写死"哪些加速"必然有人用不了，所以逐项可关。
                  _subTitle(
                      theme, OgLI18n.instance.t('settings', 'accelScopes')),
                  OgLSettingsRow(
                      title: OgLI18n.instance.t('settings', 'accelScopesHint')),
                  // ★ 4批C P2-1：未接入的适用域不渲染（假选项比没有更糟）。
                  for (final OgLAccelScope scope in OgLAccelScope.values)
                    if (scope.id != 'actionLog' && scope.id != 'avatarImage')
                      OgLSettingsSwitchRow(
                        title: OgLI18n.instance.t('settings', scope.labelKey),
                        value: value.accelScopeEnabled(scope),
                        onChanged: (bool on) =>
                            unawaited(host.surface.setAccelScope(scope, on)),
                      ),
                  const OgLSettingsInsetDivider(height: 24),
                  _subTitle(
                      theme, OgLI18n.instance.t('settings', 'accelChannels')),
                  // 说明一行：通道由用户自备，本应用不预置任何通道。
                  OgLSettingsRow(
                      title: OgLI18n.instance.t('common', 'accelSelfProvided')),
                  // 私有仓库加速 = 把令牌交给第三方代理。这里给一个**永久开关**：
                  // 关掉 = 不再询问**且**不再加速（而不是"别问了但照旧送令牌"）。
                  OgLSettingsSwitchRow(
                    leading: const Icon(OgLIcons.privacyTipOutlined),
                    title: OgLI18n.instance.t('settings', 'accelPrivateRepo'),
                    value: value.accelPrivateRepoAccepted,
                    onChanged: (bool on) =>
                        unawaited(ogLSettingsSetPrivateAccelAccepted(on)),
                  ),
                  // 空态 / 通道列表的**增删**都不单独包动画：它们与上面这一整块
                  // 同处外层 `AnimatedSize` 的覆盖内 —— 新增 / 删除通道时整块
                  // 高度变化由它平滑过渡（档位 0 → 零时长 = 立即变化）。
                  if (value.allAccelChannels.isEmpty)
                    // 空态必须说清楚：**本应用不提供通道**，想加速得自己填一个。
                    OgLSettingsRow(
                      title:
                          OgLI18n.instance.t('common', 'accelNoChannelTitle'),
                      subtitle:
                          OgLI18n.instance.t('common', 'accelNoChannelBody'),
                      leading: const Icon(OgLIcons.infoOutline),
                    ),
                  for (final OgLAccelChannel channel in value.allAccelChannels)
                    OgLSettingsRow(
                      title: channel.name,
                      subtitle: channel.baseUrl,
                      // 单选状态进无障碍语义：屏幕阅读器能念出"已选中"，
                      // 而不是只报一个图标（写法对照色板的 Semantics）；
                      // `inMutuallyExclusiveGroup` 声明通道是一组互斥单选。
                      leading: Semantics(
                        selected: channel.id == value.releaseProxySelectedId,
                        inMutuallyExclusiveGroup: true,
                        label: channel.name,
                        child: Icon(
                          channel.id == value.releaseProxySelectedId
                              ? OgLIcons.radioButtonChecked
                              : OgLIcons.radioButtonUnchecked,
                        ),
                      ),
                      trailing: IconButton(
                        icon: const Icon(OgLIcons.delete),
                        tooltip:
                            OgLI18n.instance.t('settings', 'removeChannel'),
                        onPressed: () => unawaited(
                          host.surface.removeAccelChannel(channel.id),
                        ),
                      ),
                      onTap: () => unawaited(
                        host.surface.setReleaseProxySelected(channel.id),
                      ),
                    ),
                  OgLSettingsRow(
                    title: OgLI18n.instance.t('settings', 'addCustomChannel'),
                    // 说明**不截断**（"需自行确认可信"是安全提示，
                    // 被省略号吃掉就等于没写）。
                    subtitle: OgLI18n.instance.t('settings', 'accelAddHint'),
                    leading: const Icon(OgLIcons.add),
                    onTap: ogLSettingsAddAccelChannel,
                  ),
                  OgLSettingsRow(
                    title: OgLI18n.instance.t('settings', 'viewAccelAgreement'),
                    subtitle: value.accelConsentCurrent
                        ? (value.releaseProxyConsentAt == null
                            ? OgLI18n.instance.t('settings', 'consented', {
                                'version':
                                    '${value.releaseProxyConsentVersion}',
                              })
                            : OgLI18n.instance.t('settings', 'consentedAt', {
                                'version':
                                    '${value.releaseProxyConsentVersion}',
                                'at': '${value.releaseProxyConsentAt}',
                              }))
                        : OgLI18n.instance.t('settings', 'notConsented'),
                    leading: const Icon(OgLIcons.gavelOutlined),
                    trailing: const Icon(OgLIcons.chevronRight),
                    onTap: () => unawaited(
                        ogLSettingsShowAccelAgreement(requireConsent: true)),
                  ),
                ],
              ),
      ),
    );
    return tiles;
  }

  /// 打开总开关：必须先同意当前版本协议。
  Future<void> ogLSettingsToggleAccel(bool on) async {
    if (!on) {
      await host.surface.setReleaseProxyEnabled(false);
      return;
    }
    final OgLSettings value = host.surface.settings.settings;
    if (!value.accelConsentCurrent) {
      final bool accepted =
          await ogLSettingsShowAccelAgreement(requireConsent: true);
      if (!accepted) {
        return;
      }
    }
    await host.surface.setReleaseProxyEnabled(true);
  }

  /// 切换「私有仓库是否允许走加速」。
  ///
  /// ## 两个方向不对称，是刻意的
  /// - **关掉**：直接生效，不再询问。语义是「我不要这个风险」 =
  ///   「不要加速」，所以关掉之后私有仓库回退到 API 直取（不加速）。
  /// - **打开**：必须先过警告弹窗 —— 这是**唯一一次**让人看清
  ///   「令牌会离开设备」的机会，不能一键滑过去。
  Future<void> ogLSettingsSetPrivateAccelAccepted(bool on) async {
    if (!on) {
      await host.surface.setAccelPrivateRepoAccepted(false);
      return;
    }
    final bool ok = await ogLSettingsShowPrivateAccelWarning();
    if (ok) {
      await host.surface.setAccelPrivateRepoAccepted(true);
    }
  }

  /// 私有仓库加速的**知情警告**。
  ///
  /// ## 为什么强制 3 秒
  /// 这不是普通确认框，而是「把令牌交给第三方」这件事的**唯一一道闸门**。
  /// 手滑连点就能通过的话，这道闸门等于没有。前 3 秒按钮禁用，并在按钮上
  /// 显示剩余秒数 —— 让人看得见自己在等什么，而不是干瞪眼。
  ///
  /// ## 文案必须讲清的事实（都是实测结论）
  /// 内置通道会**原样转发** `Authorization` 头给 GitHub（带令牌 200 /
  /// 不带 404），所以这确实是「令牌离开设备」，不是理论风险。
  Future<bool> ogLSettingsShowPrivateAccelWarning() async {
    const int holdSeconds = 3;
    int remain = holdSeconds;
    // 本次弹窗是否已启动倒计时（builder 会被 setState 重建，不能每次都起）。
    bool timerStarted = false;
    final bool? ok = await host.showOgLDialog<bool>(
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setLocal) {
          void tick() {
            Future<void>.delayed(const Duration(seconds: 1), () {
              // setState 在弹窗销毁后会抛，不能让它炸掉。这不是"静默吞错"：
              // 弹窗都没了，再改它的状态没有任何用户可见的意义。
              try {
                if (remain > 0) {
                  setLocal(() => remain -= 1);
                  tick(); // 继续下一秒，直到归零。
                }
              } catch (_) {
                // 弹窗已销毁：停止倒计时。
              }
            });
          }

          // 只在第一次构建时启动（builder 会因 setState 重建，不能每次都起一个）。
          if (remain == holdSeconds && !timerStarted) {
            timerStarted = true;
            tick();
          }
          final bool ready = remain <= 0;
          return PopScope<Object?>(
            canPop: false,
            child: AlertDialog(
              icon: const Icon(OgLIcons.privacyTipOutlined),
              title:
                  Text(OgLI18n.instance.t('settings', 'accelPrivateWarnTitle')),
              content: SizedBox(
                width: host.dialogWidth(context),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        OgLI18n.instance.t('settings', 'accelPrivateWarnBody'),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: OgLSpace.md),
                      for (final String key in <String>[
                        'accelPrivateWarnPoint1',
                        'accelPrivateWarnPoint2',
                        'accelPrivateWarnPoint3',
                      ])
                        Padding(
                          padding: const EdgeInsets.only(bottom: OgLSpace.sm),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const Text('· '),
                              Expanded(
                                  child: Text(
                                      OgLI18n.instance.t('settings', key))),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: Text(OgLI18n.instance.t('settings', 'cancel')),
                ),
                FilledButton(
                  // 没到时间就是禁用 —— 防手滑，也防"不看就点"。
                  onPressed: ready
                      ? () => Navigator.of(dialogContext).pop(true)
                      : null,
                  child: Text(
                    ready
                        ? OgLI18n.instance
                            .t('settings', 'accelPrivateWarnAccept')
                        : OgLI18n.instance.t('settings',
                            'accelPrivateWarnWait', <String, Object?>{
                            'seconds': remain,
                          }),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    return ok == true;
  }

  /// 展示协议；[requireConsent] 为真时返回"是否勾选并同意"。
  ///
  /// v6.4.3 起只有**一种**协议（外来服务自负责任）—— 内置通道被删除后，
  /// "本应用自建通道"的声明不复存在。
  Future<bool> ogLSettingsShowAccelAgreement(
      {required bool requireConsent}) async {
    bool agreed = false;
    final bool? ok = await host.showOgLDialog<bool>(
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setLocal) => AlertDialog(
          title: Text(OgLI18n.instance.t('settings', 'accelThirdPartyTitle')),
          content: SizedBox(
            width: host.dialogWidth(context),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  // 先定性：本文不产生法律效力，唯一生效的是 Apache-2.0。
                  Text(
                    OgLI18n.instance.t(
                      'onboarding',
                      'licenseAuthoritativeLine',
                    ),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: Theme.of(context).colorScheme.error),
                  ),
                  const OgLSettingsInsetDivider(height: 24),
                  MarkdownBody(
                    data: ogLAccelAgreement(),
                    selectable: true,
                    shrinkWrap: true,
                  ),
                  const OgLSettingsInsetDivider(height: 28),
                  // 语言效力：以中文文本为准。放在正文最后、勾选之前。
                  MarkdownBody(
                    data: OgLI18n.instance.t('common', 'accelLangNote'),
                    selectable: true,
                    shrinkWrap: true,
                  ),
                  const SizedBox(height: OgLSpace.sm),
                  Text(
                    OgLI18n.instance.t('onboarding', 'licenseOfficialLine'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                  ),
                  // 勾选框紧贴声明文字（阅读顺序：先读文，再勾选）——
                  // 原来塞在 `actions` 里，屏幕阅读器与视觉顺序都是倒的。
                  if (requireConsent) ...<Widget>[
                    const SizedBox(height: OgLSpace.md),
                    OgLSettingsRow(
                      title: OgLI18n.instance.t('settings', 'agreeRead'),
                      trailing: Checkbox(
                        value: agreed,
                        onChanged: (bool? v) => setLocal(() => agreed = v!),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(OgLI18n.instance.t('settings', 'disagree')),
            ),
            FilledButton(
              onPressed:
                  agreed ? () => Navigator.of(dialogContext).pop(true) : null,
              child: Text(OgLI18n.instance.t('settings', 'agreeContinue')),
            ),
          ],
        ),
      ),
    );
    if (ok == true && agreed) {
      await host.surface.acceptAccelConsent();
      if (host.hostMounted) {
        // v6.4.3：只有一种协议（外来服务自负责任），不再按通道类型区分。
        OgLAppLog.instance.result(OgLI18n.instance.t('settings', 'title'),
            OgLI18n.instance.t('settings', 'agreedAccel'));
      }
      return true;
    }
    return false;
  }

  /// 添加自定义通道（名称 + https 地址）。
  Future<void> ogLSettingsAddAccelChannel() async {
    // 原实现从 State 取 context；这里由 tiles() 传入的宿主 context 缓存。
    final BuildContext? ctx = _currentContext;
    final TextEditingController name = TextEditingController();
    final TextEditingController url = TextEditingController();
    final bool? ok = await host.showOgLDialog<bool>(
      builder: (BuildContext dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(OgLI18n.instance.t('settings', 'addCustomChannel')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // 先讲清约束再让人填：自定义通道**只支持前缀式代理**
            // （如 GHproxy 项目），且可能缺失部分代理端点。
            Builder(builder: (BuildContext c) {
              return Text(
                OgLI18n.instance.t('common', 'accelPrefixOnlyTitle'),
                style: Theme.of(c).textTheme.titleSmall,
              );
            }),
            const SizedBox(height: OgLSpace.sm),
            MarkdownBody(
              data: OgLI18n.instance.t('common', 'accelPrefixOnlyBody'),
              selectable: true,
              shrinkWrap: true,
            ),
            const OgLSettingsInsetDivider(height: 20),
            TextField(
              controller: name,
              decoration: InputDecoration(
                labelText: OgLI18n.instance.t('settings', 'channelName'),
                hintText: OgLI18n.instance.t('settings', 'channelNameHint'),
              ),
            ),
            const SizedBox(height: OgLSpace.md),
            TextField(
              controller: url,
              decoration: InputDecoration(
                labelText: OgLI18n.instance.t('settings', 'channelUrl'),
                hintText: 'https://example.com/',
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(OgLI18n.instance.t('settings', 'cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(OgLI18n.instance.t('settings', 'add')),
          ),
        ],
      ),
    );
    if (ok != true || !host.hostMounted) {
      name.dispose();
      url.dispose();
      return;
    }
    final String? error = ogLValidateAccelBaseUrl(url.text);
    if (error != null) {
      name.dispose();
      url.dispose();
      _notifier.warning(error);
      return;
    }
    final String label = name.text.trim().isEmpty
        ? OgLI18n.instance.t('settings', 'customChannel')
        : name.text.trim();
    final String id = 'custom-${DateTime.now().millisecondsSinceEpoch}';
    await host.surface.upsertAccelChannel(
      OgLAccelChannel(id: id, name: label, baseUrl: url.text),
    );
    name.dispose();
    url.dispose();
    if (host.hostMounted) {
      _notifier.success(
          OgLI18n.instance.t('settings', 'channelAdded', {'label': label}));
    }
  }

  /// **账户**条（常驻，不做成折叠分组）。
  ///
  /// 只有一个分组却要折叠，反而多一次点击；身份信息放在设置页最上方，
}
