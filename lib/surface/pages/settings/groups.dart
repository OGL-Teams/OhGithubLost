/// L3 展示级 · 设置页的**各分组构建与交互**（`groups.dart`）。
///
/// 从 `settings_page.dart` 拆出：界面 / 代码 / 账户 / 关于 / 日志分组及
/// 分组摘要、字体管理、语言切换、许可与捐赠弹窗；通过 [OgLSettingsGroupsHost]
/// 接收宿主 shell（value / theme / callbacks），行为与文案零变化。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../kernel/kernel.dart';
import '../../../kernel/log/og_l_log_file.dart';
import '../../controller/feedback/choice_dialog.dart';
import '../../controller/feedback/clipboard_x.dart';
import '../../controller/feedback/error_presenter.dart';
import '../../controller/feedback/notifier.dart';
import '../../controller/feedback/overlays.dart';
import '../../controller/font_loader.dart';
import '../../controller/font_pick.dart';
import '../../controller/format/project_info.dart';
import '../../controller/guard/accel.dart';
import '../../controller/guard/star_signal.dart';
import '../../controller/notice_center.dart';
import '../../core/i18n/og_l_i18n.dart';
import '../../core/i18n/og_l_language_names.dart';
import '../../settings.dart';
import '../../surface_bridge.dart';
import '../../types.dart';
import '../../view/async/async_view.dart';
import '../../view/motion/animations.dart';
import '../../view/theme.dart';
import '../../view/tokens/og_l_code_palette.dart';
import '../../view/tokens/og_l_font.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_radius.dart';
import '../../view/tokens/og_l_space.dart';
import '../../view/widgets/code_editor_field.dart';
import '../../view/widgets/settings/settings_group.dart';
import '../about_page.dart';
import '../legal_text_page.dart';
import '../onboarding_page.dart';
import '../profile_page.dart';
import './rows.dart';
import './storage.dart';

/// 分组宿主契约：由 `_SettingsPageState` 实现并透传。
abstract class OgLSettingsGroupsHost {
  /// 表面桥。
  SurfaceBridge get surface;

  /// 启动报告（关于页透传）。
  KernelReport? get report;

  /// 设置控制器（由宿主 State 持有，重建后仍是同一个监听对象）。
  OgLSettingsController get settingsController;

  /// 统一提示通道。
  OgLNotifier get notifier;

  /// 宿主是否仍挂载。
  bool get hostMounted;

  /// 分组展开偏好（入口行箭头用）。
  String get openGroup;

  /// 账户行 Future（由宿主 State 持有，账号增删后重建）。
  Future<GhAccount?>? get accountFuture;

  /// 重建账户行 Future。
  void refreshAccount();

  /// 统一弹窗入口（档位动效）。
  Future<T?> showOgLDialog<T>({
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  });

  /// 弹窗内容宽度。
  double dialogWidth(BuildContext context, {double max = 520});

  /// 日志最多展示行数。
  int get logTailShown;

  /// 存储与网络段宿主（由同一 State 实现）。
  OgLSettingsStorageHost get storageHost;
}

/// 设置页各分组的构建与交互（纯展示级，状态由宿主 State 持有）。
class OgLSettingsGroups {
  /// 创建。
  const OgLSettingsGroups(this.host);

  /// 宿主 shell。
  final OgLSettingsGroupsHost host;

  /// 统一提示入口。
  OgLNotifier get notifier => host.notifier;

  /// 宿主是否仍挂载。
  bool get mounted => host.hostMounted;

  /// 设置控制器。
  OgLSettingsController get settings => host.settingsController;

  /// 统一弹窗入口。
  Future<T?> showDialog<T>({
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  }) =>
      host.showOgLDialog<T>(
        builder: builder,
        barrierDismissible: barrierDismissible,
      );

  /// 弹窗内容宽度。
  double dialogWidth(BuildContext context, {double max = 520}) =>
      host.dialogWidth(context, max: max);

  /// 日志最多展示行数。
  int get logTailShown => host.logTailShown;

  String ogLSettingsModeLabel(OgLSettings value) => switch (value.mode) {
        OgLThemeMode.system => OgLI18n.instance.t('settings', 'followSystem'),
        OgLThemeMode.light => OgLI18n.instance.t('settings', 'light'),
        OgLThemeMode.dark => OgLI18n.instance.t('settings', 'dark'),
      };

  /// 折叠摘要：界面分组（明暗 · 主题色 · 文字缩放）。
  String ogLSettingsInterfaceSummary(OgLSettings value) =>
      '${ogLSettingsModeLabel(value)} · ${ogLSeedColorLabel(value.seedColorId)} · '
      '${(100 * value.fontScale).round()}%';

  /// 折叠摘要：代码分组（高亮主题 · 代码字号）。
  String ogLSettingsCodeSummary(OgLSettings value) =>
      '${ogLCodePresetLabel(value.codeThemePreset)} · '
      '${OgLI18n.instance.t('settings', 'codeFontSize')} ${value.codeFontSize.round()}';

  /// 折叠摘要：关于与帮助（项目名 · 版本；无报告只留项目名）。
  String ogLSettingsAboutSummary() {
    final String version = host.report?.appVersion ?? '';
    return version.isEmpty
        ? OgLProjectInfo.name
        : '${OgLProjectInfo.name} · $version';
  }

  /// 折叠摘要：日志（是否落盘 · 行数）。
  String ogLSettingsLogsSummary() {
    if (!OgLLogFile.isEnabled) {
      return OgLI18n.instance.t('settings', 'logDisabled');
    }
    final int count = OgLAppLog.instance.entries.length;
    final String lines = OgLI18n.instance
        .t('settings', 'logsLineCount', <String, Object?>{'count': count});
    return '${OgLI18n.instance.t('settings', 'logsSaving')} · $lines';
  }

  /// 动效档位短标签（与 [OgLSettings.motionLevelIds] 一一对应）。
  List<String> get ogLSettingsMotionShort => <String>[
        OgLI18n.instance.t('settings', 'motionMin'),
        OgLI18n.instance.t('settings', 'motionLow'),
        OgLI18n.instance.t('settings', 'motionMiddle'),
        OgLI18n.instance.t('settings', 'motionHigh'),
        OgLI18n.instance.t('settings', 'motionXHigh'),
        OgLI18n.instance.t('settings', 'motionMax'),
        OgLI18n.instance.t('settings', 'motionUltra'),
      ];

  /// 动效档位说明（0 关闭 … 6 ultra）。
  String ogLSettingsMotionDesc(int level) {
    switch (level) {
      case 0:
        return OgLI18n.instance.t('settings', 'motionMinDesc');
      case 1:
        return OgLI18n.instance.t('settings', 'motionLowDesc');
      case 2:
        return OgLI18n.instance.t('settings', 'motionMiddleDesc');
      case 3:
        return OgLI18n.instance.t('settings', 'motionHighDesc');
      case 4:
        return OgLI18n.instance.t('settings', 'motionXHighDesc');
      case 5:
        return OgLI18n.instance.t('settings', 'motionMaxDesc');
      default:
        return OgLI18n.instance.t('settings', 'motionUltraDesc');
    }
  }

  /// 预览当前动效档位：用一张临时卡片做一次入场动画。

  Future<void> ogLSettingsPreviewMotion(BuildContext context) =>
      showDialog<void>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: Text(OgLI18n.instance.t('settings', 'motionPreview')),
          content: OgLReveal(
            delay: OgLAnim.staggerOf(dialogContext, 0),
            child: Text(OgLI18n.instance.t('settings', 'motionPreviewBody')),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(OgLI18n.instance.t('settings', 'close')),
            ),
          ],
        ),
      );

  Future<void> ogLSettingsPickCodeColor(
      String field, int current, String title) async {
    final int? picked = await showDialog<int>(
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: Text(title),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.all(OgLSpace.lg),
            // 色板宽度：280 保持为**下限**（随字号放大），并受屏宽约束。
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: dialogWidth(dialogContext, max: 280),
              ),
              child: Wrap(
                spacing: OgLSpace.sm,
                runSpacing: OgLSpace.sm,
                children: <Widget>[
                  for (final int argb in kOgLCodePalette)
                    Semantics(
                      // 色板是「可选项」：屏幕阅读器要能念出颜色名与选中态，
                      // 否则用户只能靠肉眼分辨哪个被选中；
                      // `inMutuallyExclusiveGroup` 声明"这一组里只会选中一个"。
                      button: true,
                      selected: argb == current,
                      inMutuallyExclusiveGroup: true,
                      label: OgLI18n.instance
                          .t('settings', 'colorSwatch', <String, Object?>{
                        'color':
                            '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
                      }),
                      child: InkWell(
                        borderRadius: OgLRadius.cXl,
                        onTap: () => Navigator.of(dialogContext).pop(argb),
                        // 触控命中区 48dp（视觉圆仍 34dp）：34dp 低于 Material
                        // 的最小触控目标，密集点按容易点错。
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: Center(
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: Color(argb),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: argb == current
                                      ? Theme.of(dialogContext)
                                          .colorScheme
                                          .primary
                                      : Theme.of(dialogContext)
                                          .colorScheme
                                          .outlineVariant,
                                  width: argb == current ? 3 : 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    if (picked == null || !host.hostMounted) {
      return;
    }
    await settings.setCodeColor(field, picked);
  }

  Future<void> ogLSettingsReset() async {
    final bool? confirmed = await showDialog<bool>(
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(OgLI18n.instance.t('settings', 'resetSettings')),
        content: Text(OgLI18n.instance.t('settings', 'resetDesc')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(OgLI18n.instance.t('settings', 'cancel')),
          ),
          // 破坏性操作确认键统一红色（与删除文件 / 移除账号一致）。
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(OgLI18n.instance.t('settings', 'reset')),
          ),
        ],
      ),
    );
    if (confirmed != true || !host.hostMounted) {
      return;
    }
    await settings.reset();
    // ★ 2批A P2-1：重置后语言/并发要随重置值即刻生效。
    await host.surface.setLanguage(settings.settings.languageCode);
    host.surface.applyDns();
    await host.surface
        .setDownloadConnections(settings.settings.downloadConnections);
    if (host.hostMounted) {
      notifier.success(OgLI18n.instance.t('settings', 'resetDone'));
    }
  }

  Future<void> ogLSettingsSetLanguage(String code) async {
    if (code == settings.settings.languageCode) {
      return;
    }
    await host.surface.setLanguage(code);
    if (host.hostMounted) {
      notifier.info(
          '${OgLI18n.instance.t('settings', 'language')}: ${OgLI18n.instance.localeLabel}');
    }
  }

  void ogLSettingsOpenOnboarding(BuildContext context) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => OnboardingPage(
          surface: host.surface,
          review: true,
          onFinished: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }

  /// 打开关于页（全屏子页面）。

  void ogLSettingsOpenAbout(BuildContext context) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => AboutPage(
          report: host.report,
          runtimeGate: host.surface.runtimeGateSnapshot,
          surface: host.surface,
        ),
      ),
    );
  }

  /// 捐赠一颗心：二次确认后，用当前登录令牌给项目仓库加星。
  ///
  /// 已 star 时不重复操作，直接给出提示（幂等，不制造"操作了但没变化"的疑惑）。

  Future<void> ogLSettingsDonateStar() async {
    final GhAccount? account = await host.surface.domain.auth.activeAccount();
    if (!host.hostMounted) {
      return;
    }
    if (account == null) {
      notifier.warning(OgLI18n.instance.t('settings', 'starLoginFirst'));
      return;
    }
    final bool? confirmed = await showDialog<bool>(
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(OgLI18n.instance.t('settings', 'donateHeart')),
        content: Text(
          OgLI18n.instance
                  .t('settings', 'donateDesc1', {'login': account.login}) +
              OgLI18n.instance.t('settings', 'donateDesc2',
                  {'repo': OgLProjectInfo.repoFullName}) +
              OgLI18n.instance.t('settings', 'donateDesc3'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(OgLI18n.instance.t('settings', 'thinkAgain')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(OgLI18n.instance.t('settings', 'donateHeart')),
          ),
        ],
      ),
    );
    if (confirmed != true || !host.hostMounted) {
      return;
    }
    try {
      final bool already = await host.surface.domain.api.isRepoStarred(
        OgLProjectInfo.repoFullName,
      );
      if (already) {
        if (host.hostMounted) {
          notifier.info(OgLI18n.instance.t('settings', 'alreadyStarred'));
        }
        return;
      }
      await host.surface.domain.api.setStarred(
        OgLProjectInfo.repoFullName,
        true,
      );
      ogLStarChanged();
      if (host.hostMounted) {
        notifier.success(OgLI18n.instance.t('settings', 'starredThanks'));
      }
    } catch (error) {
      if (host.hostMounted) {
        notifier.warning(OgLI18n.instance
            .t('settings', 'actionFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  /// 复制全部日志到剪贴板。

  Future<void> ogLSettingsCopyLogs(List<String> lines) async {
    await ogLCopyText(lines.join('\n'), tag: '日志');
    if (!host.hostMounted) {
      return;
    }
    notifier.success(OgLI18n.instance
        .t('settings', 'copiedLogLines', {'count': lines.length}));
  }

  // ───────────────────────── 各分组 ─────────────────────────

  /// **界面**分组：明暗 / 主题色 / 密度 / 文字缩放 / 动效档位 / 减少动效 / 语言。
  Widget ogLSettingsInterfaceGroup(
      BuildContext context, ThemeData theme, OgLSettings value) {
    final int motion =
        value.motionLevel.clamp(0, ogLSettingsMotionShort.length - 1).toInt();
    return OgLSettingsGroup(
      children: <Widget>[
        OgLSettingsChoiceRow<OgLThemeMode>(
          title: OgLI18n.instance.t('settings', 'themeMode'),
          valueLabel: ogLSettingsModeLabel(value),
          current: value.mode,
          options: <OgLSettingsChoice<OgLThemeMode>>[
            OgLSettingsChoice<OgLThemeMode>(
              value: OgLThemeMode.system,
              label: OgLI18n.instance.t('settings', 'followSystem'),
            ),
            OgLSettingsChoice<OgLThemeMode>(
              value: OgLThemeMode.light,
              label: OgLI18n.instance.t('settings', 'light'),
            ),
            OgLSettingsChoice<OgLThemeMode>(
              value: OgLThemeMode.dark,
              label: OgLI18n.instance.t('settings', 'dark'),
            ),
          ],
          onSelected: (OgLThemeMode mode) => unawaited(settings.setMode(mode)),
        ),
        const OgLSettingsInsetDivider(),
        OgLSettingsChoiceRow<String>(
          title: OgLI18n.instance.t('settings', 'themeColor'),
          // 色点本身就是最强的选中线索（沿用原色板的取舍：不用勾号）。
          leading:
              OgLSettingsColorDot(color: ogLSeedColorOf(value.seedColorId)),
          valueLabel: ogLSeedColorLabel(value.seedColorId),
          current: value.seedColorId,
          options: <OgLSettingsChoice<String>>[
            for (final MapEntry<String, Color> entry in kOgLSeedColors.entries)
              OgLSettingsChoice<String>(
                value: entry.key,
                label: ogLSeedColorLabel(entry.key),
                leading: OgLSettingsColorDot(color: entry.value),
              ),
          ],
          onSelected: (String id) => unawaited(settings.setSeedColor(id)),
        ),
        const OgLSettingsInsetDivider(),
        OgLSettingsChoiceRow<String>(
          title: OgLI18n.instance.t('settings', 'density'),
          valueLabel: value.density == 'compact'
              ? OgLI18n.instance.t('settings', 'compact')
              : OgLI18n.instance.t('settings', 'comfortable'),
          current: value.density,
          options: <OgLSettingsChoice<String>>[
            OgLSettingsChoice<String>(
              value: 'comfortable',
              label: OgLI18n.instance.t('settings', 'comfortable'),
            ),
            OgLSettingsChoice<String>(
                value: 'compact',
                label: OgLI18n.instance.t('settings', 'compact')),
          ],
          onSelected: (String id) => unawaited(settings.setDensity(id)),
        ),
        const OgLSettingsInsetDivider(),
        OgLSettingsSliderRow(
          title: OgLI18n.instance.t('settings', 'fontScale'),
          value: value.fontScale,
          min: OgLSettings.minFontScale,
          max: OgLSettings.maxFontScale,
          divisions: 16,
          display: (double v) => '${(100 * v).round()}%',
          onCommit: settings.setFontScale,
        ),
        const OgLSettingsInsetDivider(),
        OgLSettingsChoiceRow<int>(
          title: OgLI18n.instance.t('settings', 'motionLevel'),
          valueLabel: ogLSettingsMotionShort[motion],
          current: motion,
          // 档位语义（"静默 / 保守 / 标准 / 拉满"各是什么）收进选项说明：
          // 平铺时这四行说明是页面变长最大的来源之一。
          options: <OgLSettingsChoice<int>>[
            // 每档带一句"它到底做了什么"，让分档可理解而不是抽象数字。
            for (int i = 0; i < ogLSettingsMotionShort.length; i++)
              OgLSettingsChoice<int>(
                value: i,
                label: ogLSettingsMotionShort[i],
                hint: ogLSettingsMotionDesc(i),
              ),
          ],
          onSelected: (int level) => unawaited(settings.setMotionLevel(level)),
        ),
        const OgLSettingsInsetDivider(),
        // 预览：切档后立即重放一次"列表入场 + 抽屉"演示，避免用户"改了看不出差别"。
        OgLSettingsActionRow(
          title: OgLI18n.instance.t('settings', 'motionPreview'),
          icon: OgLIcons.playCircleOutline,
          onTap: () => unawaited(ogLSettingsPreviewMotion(context)),
        ),
        const OgLSettingsInsetDivider(),
        OgLSettingsSwitchRow(
          title: OgLI18n.instance.t('settings', 'startupSound'),
          value: value.startupSoundEnabled,
          onChanged: (bool on) => unawaited(
              settings.apply(value.copyWith(startupSoundEnabled: on))),
        ),
        const OgLSettingsInsetDivider(),
        // ★ MD3 dynamic color：跟随系统动态配色（Android 12+ Material You）。
        //   仅在支持的平台生效；不支持时开关保留但无视觉变化（回落种子色）。
        OgLSettingsSwitchRow(
          title: OgLI18n.instance.t('settings', 'dynamicColor'),
          value: value.dynamicColor,
          onChanged: (bool on) => unawaited(settings.setDynamicColor(on)),
        ),
        const OgLSettingsInsetDivider(),
        OgLSettingsSwitchRow(
          title: OgLI18n.instance.t('settings', 'reduceMotionA11y'),
          value: value.reduceMotion,
          onChanged: (bool on) => unawaited(settings.setReduceMotion(on)),
        ),
        const OgLSettingsInsetDivider(),
        OgLSettingsChoiceRow<String>(
          title: OgLI18n.instance.t('settings', 'language'),
          leading: const Icon(OgLIcons.translate),
          valueLabel: OgLI18n.instance.localeLabel,
          current: settings.settings.languageCode,
          options: <OgLSettingsChoice<String>>[
            for (final OgLLocale item in OgLI18n.locales)
              OgLSettingsChoice<String>(
                value: item.code,
                label: ogLLanguageOptionLabel(
                  code: item.code,
                  nativeLabel: item.label,
                  uiLocale: OgLI18n.instance.locale,
                ),
              ),
          ],
          onSelected: (String code) => unawaited(ogLSettingsSetLanguage(code)),
        ),
        const OgLSettingsInsetDivider(),
        OgLSettingsChoiceRow<String>(
          title: OgLI18n.instance.t('settings', 'uiFont'),
          valueLabel: ogLSettingsUiFontLabel(value),
          current: value.uiFontId,
          options: <OgLSettingsChoice<String>>[
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.system,
              label: OgLI18n.instance.t('settings', 'uiFontSystem'),
            ),
            const OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.ubuntuMono,
              label: 'Ubuntu Mono',
            ),
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.mixed,
              label: OgLI18n.instance.t('settings', 'uiFontMixed'),
            ),
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.notoSerifSc,
              label: OgLI18n.instance.t('settings', 'uiFontNotoSerif'),
            ),
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.notoSansSc,
              label: OgLI18n.instance.t('settings', 'uiFontNotoSans'),
            ),
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.lxgwWenkai,
              label: OgLI18n.instance.t('settings', 'uiFontLxgw'),
            ),
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.jetbrainsMono,
              label: 'JetBrains Mono',
            ),
            for (final OgLCustomFont font in value.customFonts)
              OgLSettingsChoice<String>(value: font.id, label: font.name),
          ],
          onSelected: (String id) =>
              unawaited(ogLSettingsApplyUiFont(id, value)),
        ),
        // ★ 字体管理子项：仅当字体为思源宋体（需下载）或已添加私有字体时
        //   展开——层级跟随父项（OgLSettingsIndent.step），归属一眼可见。
        if (OgLBuiltinFonts.urlsOf(value.uiFontId).isNotEmpty &&
            !OgLFontLoader.instance.isLoaded(value.uiFontId)) ...<Widget>[
          const OgLSettingsInsetDivider(),
          OgLSettingsActionRow(
            indent: OgLSettingsIndent.step,
            title: OgLI18n.instance.t('settings', 'uiFontDownload'),
            icon: OgLIcons.download,
            onTap: () => unawaited(
                ogLSettingsDownloadBuiltinFont(theme, value.uiFontId)),
          ),
        ],
        // ★ 6C P1-2：字体管理是添加私有字体的唯一入口，不能按「已有字体」
        //   条件隐藏——否则新用户永远加不了第一个字体。
        ...<Widget>[
          const OgLSettingsInsetDivider(),
          OgLSettingsActionRow(
            indent: OgLSettingsIndent.step,
            title: OgLI18n.instance.t('settings', 'uiFontManage'),
            icon: OgLIcons.folderSpecialOutlined,
            onTap: () => ogLSettingsManageCustomFonts(context, value),
          ),
        ],
      ],
    );
  }

  /// 字体选择行的当前值文案。

  String ogLSettingsUiFontLabel(OgLSettings value) {
    switch (value.uiFontId) {
      case OgLBuiltinFonts.system:
        return OgLI18n.instance.t('settings', 'uiFontSystem');
      case OgLBuiltinFonts.ubuntuMono:
        return 'Ubuntu Mono';
      case OgLBuiltinFonts.mixed:
        return OgLI18n.instance.t('settings', 'uiFontMixed');
      case OgLBuiltinFonts.notoSerifSc:
        return OgLI18n.instance.t('settings', 'uiFontNotoSerif');
      case OgLBuiltinFonts.notoSansSc:
        return OgLI18n.instance.t('settings', 'uiFontNotoSans');
      case OgLBuiltinFonts.lxgwWenkai:
        return OgLI18n.instance.t('settings', 'uiFontLxgw');
      case OgLBuiltinFonts.jetbrainsMono:
        return 'JetBrains Mono'; // 品牌名，各语言同形
    }
    for (final OgLCustomFont font in value.customFonts) {
      if (font.id == value.uiFontId) {
        return font.name;
      }
    }
    return value.uiFontId;
  }

  /// 应用界面字体：思源宋体需先下载注册；私有字体需已在清单中注册。
  Future<void> ogLSettingsApplyUiFont(String id, OgLSettings value) async {
    try {
      if (id == OgLBuiltinFonts.notoSerifSc) {
        notifier.info(OgLI18n.instance.t('settings', 'uiFontLoading'));
        await OgLFontLoader.instance.ensureNotoSerifSc();
      } else if (OgLBuiltinFonts.urlsOf(id).isNotEmpty) {
        // ★ 其余「链接加载」内置字体（思源黑体/霞鹜文楷/JetBrains Mono）：
        //   此前什么都没下载就写入 uiFontId → 主题编译器发现未加载只写
        //   WARN 并回落系统字体（选了没反应）。必须先加载，失败不写入。
        notifier.info(OgLI18n.instance.t('settings', 'uiFontLoading'));
        await OgLFontLoader.instance.ensureLoaded(OgLCustomFont(
          id: id,
          name: id,
          source: OgLBuiltinFonts.urlsOf(id).first,
        ));
      } else {
        for (final OgLCustomFont font in value.customFonts) {
          if (font.id == id) {
            notifier.info(OgLI18n.instance.t('settings', 'uiFontLoading'));
            await OgLFontLoader.instance.ensureLoaded(font);
            break;
          }
        }
      }
      await settings.setUiFont(id);
    } catch (error) {
      if (host.hostMounted) {
        notifier.warning(OgLI18n.instance
            .t('settings', 'uiFontFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  /// 下载并注册思源宋体（设置页入口；正文随主题重建生效）。
  /// 下载并应用一个"链接加载"的内置字体（多镜像顺序尝试）。
  Future<void> ogLSettingsDownloadBuiltinFont(
      ThemeData theme, String id) async {
    try {
      notifier.info(OgLI18n.instance.t('settings', 'uiFontLoading'));
      // ★ v28.4（审计 B1#9）：走多镜像顺序尝试（此前只取第一个地址，
      //   `ensureBuiltinFont` 的镜像回退成了死代码）。
      await OgLFontLoader.instance.ensureBuiltinFont(id);
      await settings.setUiFont(id);
      if (host.hostMounted) {
        notifier.success(OgLI18n.instance.t('settings', 'uiFontDone'));
      }
    } catch (error) {
      // 下载失败不假装成功：提示可改为本地导入。
      if (host.hostMounted) {
        notifier.warning(OgLI18n.instance
            .t('settings', 'uiFontFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  /// 私有字体管理：添加（本地文件 / 链接）与删除。
  Future<void> ogLSettingsManageCustomFonts(
      BuildContext context, OgLSettings value) async {
    final String? action = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: Text(OgLI18n.instance.t('settings', 'uiFontManage')),
        children: <Widget>[
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop('file'),
            child: OgLSettingsRow(
              leading: const Icon(OgLIcons.fileOpenOutlined),
              title: OgLI18n.instance.t('settings', 'uiFontAddLocal'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop('url'),
            child: OgLSettingsRow(
              leading: const Icon(OgLIcons.link),
              title: OgLI18n.instance.t('settings', 'uiFontAddUrl'),
            ),
          ),
          for (final OgLCustomFont font in value.customFonts)
            SimpleDialogOption(
              onPressed: () =>
                  Navigator.of(dialogContext).pop('del:${font.id}'),
              child: OgLSettingsRow(
                leading: const Icon(OgLIcons.delete),
                title: font.name,
                subtitle: font.source,
              ),
            ),
        ],
      ),
    );
    if (action == null || !host.hostMounted) {
      return;
    }
    if (action == 'file') {
      await ogLSettingsAddFontFromLocal();
    } else if (action == 'url') {
      await ogLSettingsAddFontFromUrl(context);
    } else if (action.startsWith('del:')) {
      final String id = action.substring(4);
      try {
        await settings.removeCustomFont(id);
        if (host.hostMounted) {
          notifier.success(OgLI18n.instance.t('settings', 'uiFontRemoved'));
        }
      } catch (error) {
        if (host.hostMounted) {
          notifier.warning(OgLI18n.instance
              .t('settings', 'uiFontFailed', {'error': ogLUserError(error)}));
        }
      }
    }
  }

  /// 从本地字体文件添加（.ttf / .otf）：读字节 → 落盘到应用字体目录 → 注册。
  Future<void> ogLSettingsAddFontFromLocal() async {
    try {
      final Uint8List? bytes = await OgLFontPickers.pickFontBytes(this);
      if (bytes == null || bytes.isEmpty) {
        return;
      }
      await ogLSettingsRegisterPickedFont(bytes, source: 'local');
    } catch (error) {
      if (host.hostMounted) {
        notifier.warning(OgLI18n.instance
            .t('settings', 'uiFontFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  /// 从链接添加：下载字节 → 落盘 → 注册。
  Future<void> ogLSettingsAddFontFromUrl(BuildContext context) async {
    final TextEditingController controller = TextEditingController();
    final String? url = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(OgLI18n.instance.t('settings', 'uiFontAddUrl')),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(hintText: 'https://…'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(OgLI18n.instance.t('settings', 'cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('ok'),
            child: Text(OgLI18n.instance.t('settings', 'ok')),
          ),
        ],
      ),
    );
    // ★ 先读出文本并立即释放 controller，再判断取消 / host.hostMounted —— 此前
    //   `url != 'ok'` 和 `!host.hostMounted` 两条 return 都在 dispose 之前，每次取消
    //   对话框都泄漏一个 controller。
    final String link = controller.text.trim();
    controller.dispose();
    if (url != 'ok' || !host.hostMounted) {
      return;
    }
    if (link.isEmpty) {
      return;
    }
    try {
      notifier.info(OgLI18n.instance.t('settings', 'uiFontLoading'));
      final OgLCustomFont probe = OgLCustomFont(
        id: 'pending',
        name: link,
        source: link,
      );
      final Uint8List bytes = await OgLFontLoader.instance.bytesOf(probe);
      await ogLSettingsRegisterPickedFont(bytes, source: link);
    } catch (error) {
      if (host.hostMounted) {
        notifier.warning(OgLI18n.instance
            .t('settings', 'uiFontFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  /// 注册：落盘 → 设置清单 → FontLoader 加载 → 提示。
  Future<void> ogLSettingsRegisterPickedFont(
    Uint8List bytes, {
    required String source,
  }) async {
    final OgLCustomFont font = await OgLFontLoader.instance.savePrivateFont(
      bytes,
      source: source,
    );
    await settings.upsertCustomFont(font);
    if (host.hostMounted) {
      notifier.success(OgLI18n.instance.t('settings', 'uiFontDone'));
    }
  }

  /// **代码与文件**分组：高亮 / 高亮主题 / （自定义配色）/ 换行 / 代码字号 / 排序。
  ///
  /// 层级：**依赖主题的子项紧跟父项并缩进** —— 选到"自定义"高亮主题时，
  /// 7 个色值行才出现在父项（高亮主题）正下方，缩进一级

  /// （[OgLSettingsIndent.step]）并用紧凑行，归属一眼可见。
  Widget ogLSettingsCodeGroup(
          BuildContext context, ThemeData theme, OgLSettings value) =>
      OgLSettingsGroup(
        children: <Widget>[
          // 分组说明：展开后给一行解释（与日志组同一写法）。
          OgLSettingsRow(title: OgLI18n.instance.t('settings', 'codeDesc')),
          OgLSettingsChoiceRow<String>(
            title: OgLI18n.instance.t('settings', 'tagSort'),
            valueLabel: value.tagSort == 'nameDesc'
                ? OgLI18n.instance.t('settings', 'tagSortNameDesc')
                : OgLI18n.instance.t('settings', 'tagSortName'),
            current: value.tagSort,
            options: <OgLSettingsChoice<String>>[
              OgLSettingsChoice<String>(
                value: 'name',
                label: OgLI18n.instance.t('settings', 'tagSortName'),
              ),
              OgLSettingsChoice<String>(
                value: 'nameDesc',
                label: OgLI18n.instance.t('settings', 'tagSortNameDesc'),
              ),
            ],
            onSelected: (String v) => unawaited(settings.setTagSort(v)),
          ),
          const OgLSettingsInsetDivider(),
          OgLSettingsChoiceRow<int>(
            title: OgLI18n.instance.t('settings', 'tagsPerPage'),
            valueLabel: '${value.tagsPerPage}',
            current: value.tagsPerPage,
            options: <OgLSettingsChoice<int>>[
              for (final int n in const <int>[20, 30, 50, 100])
                OgLSettingsChoice<int>(value: n, label: '$n'),
            ],
            onSelected: (int v) => unawaited(settings.setTagsPerPage(v)),
          ),
          const OgLSettingsInsetDivider(),
          OgLSettingsSwitchRow(
            title: OgLI18n.instance.t('settings', 'tagDeleteConfirm'),
            subtitle: OgLI18n.instance.t('settings', 'tagDeleteConfirmDesc'),
            value: value.tagDeleteConfirm,
            onChanged: (bool on) => unawaited(settings.setTagDeleteConfirm(on)),
          ),
          const OgLSettingsInsetDivider(),
          OgLSettingsSwitchRow(
            title: OgLI18n.instance.t('settings', 'syntaxHighlight'),
            value: value.codeHighlight,
            onChanged: (bool on) => unawaited(settings.setCodeHighlight(on)),
          ),
          const OgLSettingsInsetDivider(),
          OgLSettingsSwitchRow(
            title: OgLI18n.instance.t('settings', 'tokenScan'),
            subtitle: OgLI18n.instance.t('settings', 'tokenScanDesc'),
            value: value.tokenScanEnabled,
            onChanged: (bool on) => unawaited(settings.setTokenScanEnabled(on)),
          ),
          const OgLSettingsInsetDivider(),
          OgLSettingsChoiceRow<String>(
            title: OgLI18n.instance.t('settings', 'highlightTheme'),
            valueLabel: ogLCodePresetLabel(value.codeThemePreset),
            current: value.codeThemePreset,
            options: <OgLSettingsChoice<String>>[
              for (final MapEntry<String, String> entry
                  in kOgLCodePresetLabels.entries)
                OgLSettingsChoice<String>(
                  value: entry.key,
                  label: ogLCodePresetLabel(entry.key),
                ),
            ],
            onSelected: (String id) =>
                unawaited(settings.setCodeThemePreset(id)),
          ),
          // 条件子项：常驻 AnimatedSize 承载（带过渡，档位 0 = 立即插拔）。
          AnimatedSize(
            duration: OgLAnim.medium(context),
            curve: OgLAnim.curve(context),
            alignment: Alignment.topCenter,
            child: value.codeThemePreset == kOgLCodePresetCustom
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      ogLSettingsCodeColorTile(
                        theme,
                        OgLI18n.instance.t('settings', 'tokenBackground'),
                        'background',
                        value.codeColorBackground,
                      ),
                      ogLSettingsCodeColorTile(
                        theme,
                        OgLI18n.instance.t('settings', 'tokenForeground'),
                        'foreground',
                        value.codeColorForeground,
                      ),
                      ogLSettingsCodeColorTile(
                        theme,
                        OgLI18n.instance.t('settings', 'tokenKeyword'),
                        'keyword',
                        value.codeColorKeyword,
                      ),
                      ogLSettingsCodeColorTile(
                        theme,
                        OgLI18n.instance.t('settings', 'tokenType'),
                        'typeName',
                        value.codeColorTypeName,
                      ),
                      ogLSettingsCodeColorTile(
                        theme,
                        OgLI18n.instance.t('settings', 'tokenString'),
                        'string',
                        value.codeColorString,
                      ),
                      ogLSettingsCodeColorTile(
                        theme,
                        OgLI18n.instance.t('settings', 'tokenComment'),
                        'comment',
                        value.codeColorComment,
                      ),
                      ogLSettingsCodeColorTile(
                        theme,
                        OgLI18n.instance.t('settings', 'tokenNumber'),
                        'number',
                        value.codeColorNumber,
                      ),
                    ],
                  )
                : const SizedBox(width: double.infinity),
          ),
          const OgLSettingsInsetDivider(),
          OgLSettingsSwitchRow(
            title: OgLI18n.instance.t('settings', 'codeWrap'),
            value: value.codeWrap,
            onChanged: (bool on) => unawaited(settings.setCodeWrap(on)),
          ),
          const OgLSettingsInsetDivider(),
          OgLSettingsSliderRow(
            title: OgLI18n.instance.t('settings', 'codeFontSize'),
            value: value.codeFontSize,
            min: OgLSettings.minCodeFontSize,
            max: OgLSettings.maxCodeFontSize,
            divisions: 12,
            display: (double v) => '${v.round()}',
            onCommit: settings.setCodeFontSize,
          ),
          const OgLSettingsInsetDivider(),
          OgLSettingsSwitchRow(
            title: OgLI18n.instance.t('settings', 'foldersFirst'),
            value: value.foldersFirst,
            onChanged: (bool on) => unawaited(settings.setFoldersFirst(on)),
          ),
        ],
      );

  Widget ogLSettingsSubTitle(ThemeData theme, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(
          OgLSpace.lg,
          OgLSpace.xxs,
          OgLSpace.lg,
          0,
        ),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(text, style: theme.textTheme.labelLarge),
        ),
      );

  /// 自定义配色的一行：名称 + 当前颜色 + 选择入口。
  Widget ogLSettingsCodeColorTile(
    ThemeData theme,
    String label,
    String field,
    int argb,
  ) =>
      OgLSettingsRow(
        title: label,
        // 父项（高亮主题）的子项：缩进一级，归属一眼可见。
        indent: OgLSettingsIndent.step,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // 色块进无障碍语义：屏幕阅读器能念出当前颜色的十六进制值，
            // 而不是只报一个装饰性容器（写法对照色板的 Semantics）。
            Semantics(
              label: OgLI18n.instance
                  .t('settings', 'colorSwatch', <String, Object?>{
                'color':
                    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
              }),
              child: Container(
                width: OgLSpace.lg,
                height: OgLSpace.lg,
                decoration: BoxDecoration(
                  color: Color(argb),
                  borderRadius: OgLRadius.cSm,
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
              ),
            ),
            const SizedBox(width: OgLSpace.sm),
            const Icon(OgLIcons.chevronRight),
          ],
        ),
        onTap: () => ogLSettingsPickCodeColor(field, argb,
            OgLI18n.instance.t('settings', 'chooseColor', {'label': label})),
      );

  /// 一眼知道"现在是谁登录着"（退出登录在「用户页」，那里才是危险动作的归属地）。
  Widget ogLSettingsAccountRows(ThemeData theme) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // 卡片小标题：只有一行的卡片也把"这是什么"写出来 ——
          // 否则那只是一个带钥匙图标的 @名字，新用户不知道它指谁。
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OgLSpace.lg,
              OgLSpace.md,
              OgLSpace.lg,
              0,
            ),
            child: Text(
              OgLI18n.instance.t('settings', 'account'),
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          AnimatedSize(
            duration: OgLAnim.medium(context),
            curve: OgLAnim.curve(context),
            alignment: Alignment.topCenter,
            // 「读取中 → 已登录 / 未登录」切换的是**高度不同**的行：
            // 用常驻 AnimatedSize 承载这次换挡（档位 0 → 零时长 = 立即跳变）。
            child: FutureBuilder<GhAccount?>(
              future: host.accountFuture,
              builder:
                  (BuildContext context, AsyncSnapshot<GhAccount?> snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return OgLSettingsRow(
                    title: OgLI18n.instance.t('settings', 'readingAccount'),
                    leading: const Icon(OgLIcons.key),
                    // 读取中：MD1 自绘环形进度（不确定态）。
                    trailing: Semantics(
                      label: OgLI18n.instance.t('settings', 'readingAccount'),
                      child: const SizedBox(
                        width: OgLIconSize.md,
                        height: OgLIconSize.md,
                        child: OgLInlineSpinner(),
                      ),
                    ),
                  );
                }
                final GhAccount? account = snapshot.data;
                if (account == null) {
                  return OgLSettingsRow(
                    title: OgLI18n.instance.t('settings', 'notLoggedIn'),
                    subtitle: OgLI18n.instance.t('settings', 'notLoggedInHint'),
                    leading: const Icon(OgLIcons.key),
                  );
                }
                return OgLSettingsRow(
                  title: '@${account.login}',
                  subtitle: OgLI18n.instance.t('settings', 'accountId',
                      <String, Object?>{'id': account.id}),
                  leading: const Icon(OgLIcons.key),
                  // 账户管理（切换 / 移除 / 退出）在「个人」页——
                  // 此前这条不可点、也无跳转，用户找不到退出登录入口。
                  trailing: const Icon(OgLIcons.chevronRight),
                  onTap: () => unawaited(
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (BuildContext context) => ProfilePage(
                          surface: host.surface,
                          report: host.report,
                          // 账户变更后本页已监听 auth 通知（host.refreshAccount），
                          // 这里再显式重建一次账户 Future，双保险。
                          onAccountsChanged: () async => host.refreshAccount(),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );

  /// **关于与帮助**分组：权限与引导 / 关于 / 捐赠 / 开源许可 / 法律文本。
  ///
  /// 五项原先散在三个卡片里（"维护"里的权限引导、"捐赠"卡片、"关于"卡片、
  /// "许可"卡片）。它们同属"看说明 / 找人帮忙"，合并后根级少三个卡片；
  /// 顺带把危险动作（重置）从"维护"里摘出去 —— 它现在单独在危险区，

  /// 不再和"权限与引导"当邻居。
  Widget ogLSettingsAboutGroup(BuildContext context) => OgLSettingsGroup(
        children: <Widget>[
          ogLSettingsNavTile(
            icon: OgLIcons.privacyTipOutlined,
            title: OgLI18n.instance.t('settings', 'permissionsGuide'),
            onTap: () => ogLSettingsOpenOnboarding(context),
          ),
          const OgLSettingsInsetDivider(),
          ogLSettingsNavTile(
            icon: OgLIcons.infoOutline,
            title: OgLI18n.instance.t('shell', 'about'),
            onTap: () => ogLSettingsOpenAbout(context),
          ),
          const OgLSettingsInsetDivider(),
          ogLSettingsNavTile(
            icon: OgLIcons.favoriteOutline,
            title: OgLI18n.instance.t('settings', 'donateHeart'),
            // 捐赠入口：README 一直承诺此项，实现早已写好却没接线，
            // 这里把它接上（用当前登录令牌给项目仓库加星，含二次确认）。
            // 该键 30 种语言都没有 {repo} 占位符（多余实参曾留在调用点）。
            subtitle: OgLI18n.instance.t('settings', 'donateTileDesc'),
            onTap: () => unawaited(ogLSettingsDonateStar()),
          ),
          const OgLSettingsInsetDivider(),
          ogLSettingsNavTile(
            icon: OgLIcons.gavelOutlined,
            title: OgLI18n.instance.t('settings', 'licenses'),
            onTap: () => unawaited(ogLSettingsShowLicenses()),
          ),
          const OgLSettingsInsetDivider(),
          // 法律文本：**逐语言对照查看**。引导页那份面向首次阅读（重点 +
          // 折叠全文），这里面向查阅 —— 可以把全部可用语言逐个调出来。
          // 效力以中文为准的声明在该页顶部常驻。
          ogLSettingsNavTile(
            icon: OgLIcons.translate,
            title: OgLI18n.instance.t('settings', 'legalText'),
            onTap: () => unawaited(
              Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (BuildContext context) =>
                      LegalTextPage(surface: host.surface),
                ),
              ),
            ),
          ),
        ],
      );

  /// 展示 **Apache-2.0 全文**（从打进资源的 `LICENSE` 读取）。
  ///
  /// 为什么不只显示标识：Apache-2.0 第 4 条要求随分发提供本许可的副本
  /// （并在存在 NOTICE 时一并提供）。只写 `Apache-2.0` 几个字不构成提供副本
  /// —— 许可全文与 NOTICE 现在都随构建产物分发，
  /// 这一层负责把它呈现给用户。
  Future<void> ogLSettingsShowFullLicense() async {
    String text = '';
    try {
      text = await rootBundle.loadString('LICENSE');
    } catch (error) {
      OgLAppLog.instance.add(
        '许可',
        '读取 LICENSE 失败：$error',
        severity: OgLNoticeSeverity.warning,
      );
    }
    if (!host.hostMounted) {
      return;
    }
    await showDialog<void>(
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(
          '${OgLProjectInfo.licenseId} · ${OgLProjectInfo.licenseName}',
        ),
        content: ConstrainedBox(
          // ★ 不写死 `height: 460`：小屏（如 480×800 的设备、被系统放大
          //   字体、或横屏）上 460 会超出 AlertDialog 可用高度，直接溢出。
          //   按视口比例给上限，宽度同样受约束，内容内部自己滚。
          constraints: BoxConstraints(
            maxWidth: dialogWidth(context),
            maxHeight: MediaQuery.sizeOf(context).height * 0.6,
          ),
          child: text.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(OgLSpace.sm),
                  child: Text(
                      OgLI18n.instance.t('settings', 'licenseTextMissing')),
                )
              : SingleChildScrollView(
                  child: SelectableText(
                    text,
                    style: const TextStyle(
                      fontFamily: kOglMonoFamily,
                      fontSize: OgLFont.monoSm,
                      height: 1.5,
                    ),
                  ),
                ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(OgLI18n.instance.t('settings', 'close')),
          ),
        ],
      ),
    );
  }

  /// 许可弹窗：本项目许可 + 第三方依赖清单（**合并为一个入口**）。
  Future<void> ogLSettingsShowLicenses() async {
    await showDialog<void>(
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(OgLI18n.instance.t('settings', 'licenses')),
        content: SizedBox(
          width: dialogWidth(dialogContext),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                OgLSettingsRow(
                  title: OgLI18n.instance.t(
                      'settings', 'licenseSelf', {'name': OgLProjectInfo.name}),
                  subtitle:
                      '${OgLProjectInfo.licenseId} · ${OgLProjectInfo.licenseName}',
                  leading: const Icon(OgLIcons.gavelOutlined),
                  trailing: const Icon(OgLIcons.chevronRight),
                  // ★ 提供**全文**，而不是只给标识：Apache-2.0 第 4 条要求
                  //   向接收者提供许可副本。此时 `LICENSE` 已打进资源，
                  //   随构建产物一起分发。
                  onTap: () => unawaited(ogLSettingsShowFullLicense()),
                ),
                const OgLSettingsInsetDivider(),
                OgLSettingsRow(
                  title: OgLI18n.instance.t('settings', 'thirdPartyDeps'),
                  subtitle: OgLI18n.instance.t('settings', 'depsCount', {
                    'count': ogLDependencyLicenses().length,
                  }),
                  leading: const Icon(OgLIcons.inventory2Outlined),
                ),
                for (final OgLDependencyLicense dep in ogLDependencyLicenses())
                  OgLSettingsRow(
                    title: dep.name,
                    subtitle: '${dep.license} · ${dep.purpose}',
                  ),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(OgLI18n.instance.t('settings', 'close')),
          ),
        ],
      ),
    );
  }

  /// **日志**分组：当前文件 + 未落盘原因 + 末尾若干行 + 复制全部。
  Widget ogLSettingsLogsGroup(ThemeData theme) => ListenableBuilder(
        listenable: OgLAppLog.instance,
        builder: (BuildContext context, Widget? _) =>
            ogLSettingsLogsRows(theme),
      );

  /// 日志分组卡片本体。
  Widget ogLSettingsLogsRows(ThemeData theme) => OgLSettingsGroup(
        children: <Widget>[
          // 分组说明：收起时标题下是**当前值**摘要，展开后才给这段解释。
          OgLSettingsRow(title: OgLI18n.instance.t('settings', 'logs')),
          ListenableBuilder(
            listenable: OgLAppLog.instance,
            builder: (BuildContext context, Widget? _) {
              final List<String> allLines = OgLAppLog.instance.entries
                  .map((OgLAppLogEntry entry) => entry.toDisplay())
                  .toList();
              final int shown = allLines.length > logTailShown
                  ? logTailShown
                  : allLines.length;
              final List<String> tail =
                  allLines.sublist(allLines.length - shown);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  OgLSettingsRow(
                    title: OgLI18n.instance.t('settings', 'currentLogFile'),
                    subtitle: OgLLogFile.filePath ??
                        OgLI18n.instance.t('settings', 'logDisabled'),
                    leading: const Icon(OgLIcons.descriptionOutlined),
                  ),
                  if (!OgLLogFile.isEnabled)
                    OgLSettingsRow(
                      title:
                          OgLI18n.instance.t('settings', 'logDisabledReason'),
                      subtitle: OgLLogFile.lastError ??
                          OgLI18n.instance.t('settings', 'unknown'),
                      leading: Icon(
                        OgLIcons.errorOutline,
                        color: theme.colorScheme.error,
                      ),
                    ),
                  // 空态 ↔ 正文的切换由常驻 `AnimatedSize` 承载：
                  // 两种状态高度不同，不再瞬间跳变（档位 0 → 零时长 = 立即切换）。
                  AnimatedSize(
                    duration: OgLAnim.medium(context),
                    curve: OgLAnim.curve(context),
                    alignment: Alignment.topCenter,
                    child: tail.isEmpty
                        ? OgLSettingsRow(
                            title: OgLI18n.instance.t('settings', 'noLogs'))
                        : Padding(
                            padding: const EdgeInsets.fromLTRB(
                              OgLSpace.lg,
                              OgLSpace.sm,
                              OgLSpace.lg,
                              OgLSpace.sm,
                            ),
                            child: SelectableText(
                              tail.join('\n'),
                              style: const TextStyle(
                                fontFamily: kOglMonoFamily,
                                fontSize: OgLFont.monoSm,
                              ),
                            ),
                          ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(
                        right: OgLSpace.sm,
                        bottom: OgLSpace.sm,
                      ),
                      child: FilledButton.tonal(
                        child:
                            Text(OgLI18n.instance.t('settings', 'copyAllLogs')),
                        onPressed: () => ogLSettingsCopyLogs(allLines),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      );
  // ───────────────────────── 通用零件 ─────────────────────────
}
