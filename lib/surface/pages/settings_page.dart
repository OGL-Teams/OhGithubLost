/// L3 展示级 · 设置（**根级不折叠，常展开**）。
///
/// ## 为什么折叠
/// 设置项持续增多（外观 / 语言 / 代码与文件 / 网络 / 账户 / 维护 /
/// 许可 / 日志），平铺会让用户在一屏里被几十个控件淹没、找不到目标。
/// 折叠分组让"每一屏只展开一件关心的事"，同时保留全部能力；默认收起，
/// 进入设置页看到的是**分组标题清单**，而不是一长串控件。
///
/// ## 子条目
/// 分组内允许二级结构：先放"开关 / 选择"，再放"依赖它的子项"
/// （例如自定义 DNS 打开后才出现 DNS 服务器与 DoH）。
///
/// ## 关于与捐赠
/// - "关于"是设置页内的**全屏子页面**（不塞进折叠菜单）；
/// - "捐赠一颗心"用**当前登录令牌**给项目仓库加星，含二次确认与已 star 处理。
///
/// ## 只留"真选项"
/// 每个条目都必须**接到真实行为**上（外观→主题/缩放/动效；代码→高亮/字号/
/// 换行/排序；网络→DNS 即时生效；账户→退出；维护→重置/权限引导）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../../kernel/kernel.dart';
import '../../kernel/log/og_l_log_file.dart';
import '../controller/feedback/choice_dialog.dart';
import '../controller/feedback/clipboard_x.dart';
import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/notifier.dart';
import '../controller/feedback/overlays.dart';
import '../controller/font_loader.dart';
import '../controller/font_pick.dart';
import '../controller/format/project_info.dart';
import '../controller/guard/accel.dart';
import '../controller/guard/star_signal.dart';
import '../controller/notice_center.dart';
import '../controller/permissions.dart';
import '../core/i18n/og_l_i18n.dart';
import '../core/i18n/og_l_language_names.dart';
import '../settings.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/theme.dart';
import '../view/tokens/og_l_code_palette.dart';
import '../view/tokens/og_l_font.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/code_editor_field.dart';
import '../view/widgets/flat_list.dart';
import '../view/widgets/og_l_list.dart';
import '../view/widgets/settings/settings_group.dart';
import './about_page.dart';
import './legal_text_page.dart';
import './network_page.dart';
import './onboarding_page.dart';
import './profile_page.dart';
import './settings/mod_slot_section.dart';
import './settings_section_page.dart';

/// 设置页。
class SettingsPage extends StatefulWidget {
  /// 创建页面。
  ///
  /// [report] 可为 `null`（未启动内核的预览场景）：关于页仍可打开，
  /// 只是不展示启动诊断段。
  const SettingsPage({required this.surface, this.report, super.key});

  /// 表面桥。
  final SurfaceBridge surface;

  /// 启动报告（透传给关于页）。
  final KernelReport? report;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  /// 根页入场动画只在首帧播放；设置变化触发的重建不再重播（防卡顿）。
  bool _animateIn = true;

  /// 分组展开偏好：`group.<id>`（无记录时默认「界面」一组）。
  String _openGroup = 'interface';

  OgLSettingsController get _settings => widget.surface.settings;

  /// 日志栏目最多展示的行数（复制仍带走全部）。
  static const int _logTailShown = 80;

  /// 账户行的 Future（**State 持有**，只创建一次）。
  ///
  /// 原实现把 `auth.activeAccount()` 写在 `build` 里：每次重建都会重新发请求，
  /// 账户行因此反复闪「读取中」。账号增删后（见 [_refreshAccount]）重建它即可。
  Future<GhAccount?>? _accountFuture;

  @override
  void dispose() {
    widget.surface.domain.auth.removeListener(_refreshAccount);
    super.dispose();
  }

  /// 重建账户行 Future（账号状态变化后调用）。
  void _refreshAccount() {
    if (!mounted) {
      return;
    }
    setState(() {
      _accountFuture = widget.surface.domain.auth.activeAccount();
    });
  }

  void _startAccountLoad() =>
      _accountFuture = widget.surface.domain.auth.activeAccount();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _animateIn) {
        setState(() => _animateIn = false);
      }
    });
    _startAccountLoad();
    // 账号增删（登录页 / 用户页）会通知：重建 Future，账户行跟上变化。
    widget.surface.domain.auth.addListener(_refreshAccount);
    unawaited(_loadOpenGroup());
  }

  /// 读分组展开偏好（`group.<id>`；无记录沿用默认「界面」一组）。
  Future<void> _loadOpenGroup() async {
    String open = _openGroup;
    for (final String id in <String>[
      'account',
      'interface',
      'code',
      'storage',
      'about',
      'logs',
      'danger',
    ]) {
      if (await widget.surface.readUiPref('group.$id') == '1') open = id;
    }
    if (mounted && open != _openGroup) setState(() => _openGroup = open);
  }

  /// 打开别的分组：写 `group.<id>`（新的 '1'、原来的 '0'）。
  Future<void> _openGroupPref(String id) async {
    final String prev = _openGroup;
    if (id == prev) {
      return;
    }
    setState(() => _openGroup = id);
    unawaited(widget.surface.writeUiPref('group.$prev', '0'));
    await widget.surface.writeUiPref('group.$id', '1');
  }

  String _modeLabel(OgLSettings value) => switch (value.mode) {
        OgLThemeMode.system => _t('followSystem'),
        OgLThemeMode.light => _t('light'),
        OgLThemeMode.dark => _t('dark'),
      };

  /// 折叠摘要：界面分组（明暗 · 主题色 · 文字缩放）。
  String _interfaceSummary(OgLSettings value) =>
      '${_modeLabel(value)} · ${ogLSeedColorLabel(value.seedColorId)} · '
      '${(100 * value.fontScale).round()}%';

  /// 折叠摘要：代码分组（高亮主题 · 代码字号）。
  String _codeSummary(OgLSettings value) =>
      '${ogLCodePresetLabel(value.codeThemePreset)} · '
      '${_t('codeFontSize')} ${value.codeFontSize.round()}';

  /// 折叠摘要：存储与网络（DNS 方式 · 下载线程）。
  String _storageSummary(OgLSettings value) {
    final String dns = value.dnsMode == 'custom'
        ? '${_t('customDns')} · ${widget.surface.dnsServerChoices[value.dnsServerId] ?? value.dnsServerId}'
        : _tc('systemResolve');
    return '$dns · ${_t('downloadConnections')} ${value.downloadConnections}';
  }

  /// 折叠摘要：关于与帮助（项目名 · 版本；无报告只留项目名）。
  String _aboutSummary() {
    final String version = widget.report?.appVersion ?? '';
    return version.isEmpty
        ? OgLProjectInfo.name
        : '${OgLProjectInfo.name} · $version';
  }

  /// 折叠摘要：日志（是否落盘 · 行数）。
  String _logsSummary() {
    if (!OgLLogFile.isEnabled) {
      return _t('logDisabled');
    }
    final int count = OgLAppLog.instance.entries.length;
    final String lines = _t('logsLineCount', <String, Object?>{'count': count});
    return '${_t('logsSaving')} · $lines';
  }

  /// 动效档位短标签（与 [OgLSettings.motionLevelIds] 一一对应）。
  List<String> get _motionShort => <String>[
        _t('motionMin'),
        _t('motionLow'),
        _t('motionMiddle'),
        _t('motionHigh'),
        _t('motionXHigh'),
        _t('motionMax'),
        _t('motionUltra'),
      ];

  /// 动效档位说明（0 关闭 … 6 ultra）。
  String _motionDesc(int level) {
    switch (level) {
      case 0:
        return _t('motionMinDesc');
      case 1:
        return _t('motionLowDesc');
      case 2:
        return _t('motionMiddleDesc');
      case 3:
        return _t('motionHighDesc');
      case 4:
        return _t('motionXHighDesc');
      case 5:
        return _t('motionMaxDesc');
      default:
        return _t('motionUltraDesc');
    }
  }

  /// 预览当前动效档位：用一张临时卡片做一次入场动画。
  Future<void> _previewMotion() => showDialog<void>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: Text(_t('motionPreview')),
          content: OgLReveal(
            delay: OgLAnim.staggerOf(dialogContext, 0),
            child: Text(_t('motionPreviewBody')),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(_t('close')),
            ),
          ],
        ),
      );

  Future<void> _pickCodeColor(String field, int current, String title) async {
    final int? picked = await _showOgLDialog<int>(
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: Text(title),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.all(OgLSpace.lg),
            // 色板宽度：280 保持为**下限**（随字号放大），并受屏宽约束。
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: _dialogWidth(dialogContext, max: 280),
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
                      label: _t('colorSwatch', <String, Object?>{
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
    if (picked == null || !mounted) {
      return;
    }
    await _settings.setCodeColor(field, picked);
  }

  Future<void> _reset() async {
    final bool? confirmed = await _showOgLDialog<bool>(
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('resetSettings')),
        content: Text(_t('resetDesc')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('cancel')),
          ),
          // 破坏性操作确认键统一红色（与删除文件 / 移除账号一致）。
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_t('reset')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    await _settings.reset();
    // ★ 2批A P2-1：重置后语言/并发要随重置值即刻生效。
    await widget.surface.setLanguage(_settings.settings.languageCode);
    widget.surface.applyDns();
    await widget.surface
        .setDownloadConnections(_settings.settings.downloadConnections);
    if (mounted) {
      _notifier.success(_t('resetDone'));
    }
  }

  /// 设置页文案取用（统一 `settings` 分片）。
  String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
        'settings',
        key,
        args: args
            ?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
      );

  /// `common` 分片文案（加速协议 / 通用按钮等）。
  String _tc(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
        'common',
        key,
        args: args
            ?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
      );

  /// 切换界面语言（选择行回调；i18n 立刻重载，提示带回新语言的自称）。
  Future<void> _setLanguage(String code) async {
    if (code == _settings.settings.languageCode) {
      return;
    }
    await widget.surface.setLanguage(code);
    if (mounted) {
      _notifier.info('${_t('language')}: ${OgLI18n.instance.localeLabel}');
    }
  }

  void _openOnboarding() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => OnboardingPage(
          surface: widget.surface,
          review: true,
          onFinished: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }

  /// 打开关于页（全屏子页面）。
  void _openAbout() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => AboutPage(
          report: widget.report,
          runtimeGate: widget.surface.runtimeGateSnapshot,
          surface: widget.surface,
        ),
      ),
    );
  }

  /// 捐赠一颗心：二次确认后，用当前登录令牌给项目仓库加星。
  ///
  /// 已 star 时不重复操作，直接给出提示（幂等，不制造"操作了但没变化"的疑惑）。
  Future<void> _donateStar() async {
    final GhAccount? account = await widget.surface.domain.auth.activeAccount();
    if (!mounted) {
      return;
    }
    if (account == null) {
      _notifier.warning(_t('starLoginFirst'));
      return;
    }
    final bool? confirmed = await _showOgLDialog<bool>(
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('donateHeart')),
        content: Text(
          _t('donateDesc1', {'login': account.login}) +
              _t('donateDesc2', {'repo': OgLProjectInfo.repoFullName}) +
              _t('donateDesc3'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('thinkAgain')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_t('donateHeart')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    try {
      final bool already = await widget.surface.domain.api.isRepoStarred(
        OgLProjectInfo.repoFullName,
      );
      if (already) {
        if (mounted) {
          _notifier.info(_t('alreadyStarred'));
        }
        return;
      }
      await widget.surface.domain.api.setStarred(
        OgLProjectInfo.repoFullName,
        true,
      );
      ogLStarChanged();
      if (mounted) {
        _notifier.success(_t('starredThanks'));
      }
    } catch (error) {
      if (mounted) {
        _notifier.warning(_t('actionFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  /// 复制全部日志到剪贴板。
  Future<void> _copyLogs(List<String> lines) async {
    await ogLCopyText(lines.join('\n'), tag: '日志');
    if (!mounted) {
      return;
    }
    _notifier.success(_t('copiedLogLines', {'count': lines.length}));
  }

  /// ★ 单层进入式：根页**只有入口**，没有任何折叠组。
  /// 点分类 → SettingsSectionPage（子页内部分组可折叠）。
  /// 子页只是展示容器，不复制状态。
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return ListenableBuilder(
      listenable: _settings,
      builder: (BuildContext context, Widget? _) {
        final OgLSettings value = _settings.settings;
        final String? saveError = _settings.lastError;
        return Scaffold(
          // MD3 应用栏：走统一 OgLAppBar（theme.appBarTheme 接管色阶与标题
          // 字阶）；滚动抬升由 MD3 原生 scrolledUnderElevation 表达。
          // 返回键只在"确实能 pop"时出现（根路由上不摆会把整个应用退掉的
          // 箭头）。
          body: Column(
            children: <Widget>[
              OgLAppBar(
                title: Text(_t('title')),
                leading: _backLeading(context),
              ),
              if (saveError != null)
                _SettingsRow(
                  title: saveError,
                  titleColor: theme.colorScheme.error,
                  leading: Icon(
                    OgLIcons.errorOutline,
                    color: theme.colorScheme.error,
                  ),
                  trailing: IconButton(
                    tooltip: _t('close'),
                    icon: const Icon(OgLIcons.close),
                    onPressed: () => _settings.clearLastError(),
                  ),
                ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    OgLSpace.lg,
                    OgLSpace.md,
                    OgLSpace.lg,
                    OgLSpace.xl,
                  ),
                  children: OgLRevealList.of(
                      context,
                      <Widget>[
                        OgLSettingsInsetGroup(
                          children: <Widget>[
                            _entryRow(
                              context,
                              icon: OgLIcons.personOutline,
                              title: _t('account'),
                              sharedTag: 'sect:account',
                              subtitle: _accountSummary(),
                              buildSections: (BuildContext c) =>
                                  <Widget>[_accountCard(Theme.of(c))],
                            ),
                            _entryRow(
                              context,
                              icon: OgLIcons.tune,
                              title: _t('groupInterface'),
                              sharedTag: 'sect:interface',
                              subtitle: _interfaceSummary(value),
                              buildSections: (BuildContext c) => <Widget>[
                                _interfaceGroup(
                                    Theme.of(c), _settings.settings),
                              ],
                            ),
                            _entryRow(
                              context,
                              icon: OgLIcons.code,
                              title: _t('codeAndFiles'),
                              sharedTag: 'sect:code',
                              subtitle: _codeSummary(value),
                              buildSections: (BuildContext c) => <Widget>[
                                _codeGroup(c, Theme.of(c), _settings.settings),
                              ],
                            ),
                            _entryRow(
                              context,
                              icon: OgLIcons.storage,
                              title: _t('groupStorageNetwork'),
                              sharedTag: 'sect:storage',
                              subtitle: _storageSummary(value),
                              buildSections: (BuildContext c) =>
                                  <Widget>[_storageGroup(_settings.settings)],
                            ),
                            _entryRow(
                              context,
                              icon: OgLIcons.helpOutline,
                              title: _t('groupAboutHelp'),
                              sharedTag: 'sect:about',
                              subtitle: _aboutSummary(),
                              buildSections: (BuildContext c) => <Widget>[
                                _aboutGroup(),
                                OgLModSlotSection(surface: widget.surface),
                              ],
                            ),
                            _entryRow(
                              context,
                              icon: OgLIcons.descriptionOutlined,
                              title: _t('logs'),
                              sharedTag: 'sect:logs',
                              subtitle: _logsSummary(),
                              buildSections: (BuildContext c) =>
                                  <Widget>[_logsGroup(Theme.of(c))],
                            ),
                          ],
                        ),
                        const SizedBox(height: OgLSpace.lg),
                        OgLSettingsInsetGroup(
                          danger: true,
                          children: <Widget>[
                            _entryRow(
                              context,
                              icon: OgLIcons.warningAmberOutlined,
                              title: _t('dangerZone'),
                              sharedTag: 'sect:danger',
                              subtitle: _t('resetSettings'),
                              danger: true,
                              buildSections: (BuildContext c) => <Widget>[
                                _SettingsDangerCard(
                                  title: _t('dangerZone'),
                                  actionTitle: _t('resetSettings'),
                                  actionSubtitle: _t('restoreDefaults'),
                                  onTap: _reset,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                      animate: _animateIn),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 单个入口行：点进子页（`group.<id>` 展开偏好见 [_openSection]）。
  Widget _entryRow(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required List<Widget> Function(BuildContext context) buildSections,
    bool danger = false,
    String? sharedTag,
  }) {
    final ThemeData theme = Theme.of(context);
    // 分组 id（`sect:interface` → `interface`）：trailing 与点按都用它。
    final String id = (sharedTag ?? '').replaceFirst('sect:', '');
    final Color fg =
        danger ? theme.colorScheme.error : theme.colorScheme.onSurface;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: OgLSpace.lg,
        vertical: OgLSpace.xxs,
      ),
      minTileHeight: 72,
      // ★ 入口行 ↔ 子页应用栏共享元素（与仓库页同一套机制）。
      leading: sharedTag == null
          ? OgLTonalIcon(icon, tone: danger ? OgLTone.error : OgLTone.neutral)
          : OgLSharedElement(
              tag: ogLSharedTagSettingsIcon(sharedTag),
              material: false,
              child: OgLTonalIcon(
                icon,
                tone: danger ? OgLTone.error : OgLTone.neutral,
              ),
            ),
      title: sharedTag == null
          ? Text(
              title,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: fg,
                fontWeight: FontWeight.w500,
              ),
            )
          : OgLSharedTitle(
              tag: ogLSharedTagSettingsTitle(sharedTag),
              child: Text(
                title,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
      subtitle: Text(
        subtitle,
        style: theme.textTheme.bodySmall
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Icon(
        // 展开过的（正在看的）分组给「收起」箭头，其余给进入箭头。
        id.isNotEmpty && id == _openGroup
            ? OgLIcons.expandLess
            : OgLIcons.chevronRight,
        size: OgLIconSize.sm,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      onTap: () => _openSection(
        context,
        id: id,
        child: MaterialPageRoute<void>(
          // 传「监听 + 回调」：子页自己重建，拨开关立即反映新状态。
          builder: (BuildContext _) => SettingsSectionPage(
            title: title,
            listenable: _settings,
            buildSections: buildSections,
            sharedTag: sharedTag,
            sharedIcon: icon,
            sharedTone: danger ? OgLTone.error : OgLTone.neutral,
          ),
        ),
      ),
    );
  }

  /// 打开分组：写展开偏好（`group.<id>`）并推入子页。
  void _openSection(
    BuildContext context, {
    required String id,
    required Route<void> child,
  }) {
    if (id.isNotEmpty) {
      unawaited(_openGroupPref(id));
    }
    unawaited(Navigator.of(context).push<void>(child));
  }

  /// 账户入口摘要（登录状态由 _accountFuture 决定，这里只给静态兜底）。
  String _accountSummary() => _t('accountSummary');

  // ───────────────────────── 各分组 ─────────────────────────

  /// **界面**分组：明暗 / 主题色 / 密度 / 文字缩放 / 动效档位 / 减少动效 / 语言。
  Widget _interfaceGroup(ThemeData theme, OgLSettings value) {
    final int motion =
        value.motionLevel.clamp(0, _motionShort.length - 1).toInt();
    return OgLSettingsGroup(
      children: <Widget>[
        _SettingsChoiceRow<OgLThemeMode>(
          title: _t('themeMode'),
          valueLabel: _modeLabel(value),
          current: value.mode,
          options: <OgLSettingsChoice<OgLThemeMode>>[
            OgLSettingsChoice<OgLThemeMode>(
              value: OgLThemeMode.system,
              label: _t('followSystem'),
            ),
            OgLSettingsChoice<OgLThemeMode>(
              value: OgLThemeMode.light,
              label: _t('light'),
            ),
            OgLSettingsChoice<OgLThemeMode>(
              value: OgLThemeMode.dark,
              label: _t('dark'),
            ),
          ],
          onSelected: (OgLThemeMode mode) => unawaited(_settings.setMode(mode)),
        ),
        const _SettingsInsetDivider(),
        _SettingsChoiceRow<String>(
          title: _t('themeColor'),
          // 色点本身就是最强的选中线索（沿用原色板的取舍：不用勾号）。
          leading: _SettingsColorDot(color: ogLSeedColorOf(value.seedColorId)),
          valueLabel: ogLSeedColorLabel(value.seedColorId),
          current: value.seedColorId,
          options: <OgLSettingsChoice<String>>[
            for (final MapEntry<String, Color> entry in kOgLSeedColors.entries)
              OgLSettingsChoice<String>(
                value: entry.key,
                label: ogLSeedColorLabel(entry.key),
                leading: _SettingsColorDot(color: entry.value),
              ),
          ],
          onSelected: (String id) => unawaited(_settings.setSeedColor(id)),
        ),
        const _SettingsInsetDivider(),
        _SettingsChoiceRow<String>(
          title: _t('density'),
          valueLabel:
              value.density == 'compact' ? _t('compact') : _t('comfortable'),
          current: value.density,
          options: <OgLSettingsChoice<String>>[
            OgLSettingsChoice<String>(
              value: 'comfortable',
              label: _t('comfortable'),
            ),
            OgLSettingsChoice<String>(value: 'compact', label: _t('compact')),
          ],
          onSelected: (String id) => unawaited(_settings.setDensity(id)),
        ),
        const _SettingsInsetDivider(),
        OgLSettingsSliderRow(
          title: _t('fontScale'),
          value: value.fontScale,
          min: OgLSettings.minFontScale,
          max: OgLSettings.maxFontScale,
          divisions: 16,
          display: (double v) => '${(100 * v).round()}%',
          onCommit: _settings.setFontScale,
        ),
        const _SettingsInsetDivider(),
        _SettingsChoiceRow<int>(
          title: _t('motionLevel'),
          valueLabel: _motionShort[motion],
          current: motion,
          // 档位语义（"静默 / 保守 / 标准 / 拉满"各是什么）收进选项说明：
          // 平铺时这四行说明是页面变长最大的来源之一。
          options: <OgLSettingsChoice<int>>[
            // 每档带一句"它到底做了什么"，让分档可理解而不是抽象数字。
            for (int i = 0; i < _motionShort.length; i++)
              OgLSettingsChoice<int>(
                value: i,
                label: _motionShort[i],
                hint: _motionDesc(i),
              ),
          ],
          onSelected: (int level) => unawaited(_settings.setMotionLevel(level)),
        ),
        const _SettingsInsetDivider(),
        // 预览：切档后立即重放一次"列表入场 + 抽屉"演示，避免用户"改了看不出差别"。
        _SettingsActionRow(
          title: _t('motionPreview'),
          icon: OgLIcons.playCircleOutline,
          onTap: () => unawaited(_previewMotion()),
        ),
        const _SettingsInsetDivider(),
        _SettingsSwitchRow(
          title: _t('startupSound'),
          value: value.startupSoundEnabled,
          onChanged: (bool on) => unawaited(
              _settings.apply(value.copyWith(startupSoundEnabled: on))),
        ),
        const _SettingsInsetDivider(),
        // ★ MD3 dynamic color：跟随系统动态配色（Android 12+ Material You）。
        //   仅在支持的平台生效；不支持时开关保留但无视觉变化（回落种子色）。
        _SettingsSwitchRow(
          title: _t('dynamicColor'),
          value: value.dynamicColor,
          onChanged: (bool on) => unawaited(_settings.setDynamicColor(on)),
        ),
        const _SettingsInsetDivider(),
        _SettingsSwitchRow(
          title: _t('reduceMotionA11y'),
          value: value.reduceMotion,
          onChanged: (bool on) => unawaited(_settings.setReduceMotion(on)),
        ),
        const _SettingsInsetDivider(),
        _SettingsChoiceRow<String>(
          title: _t('language'),
          leading: const Icon(OgLIcons.translate),
          valueLabel: OgLI18n.instance.localeLabel,
          current: _settings.settings.languageCode,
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
          onSelected: (String code) => unawaited(_setLanguage(code)),
        ),
        const _SettingsInsetDivider(),
        _SettingsChoiceRow<String>(
          title: _t('uiFont'),
          valueLabel: _uiFontLabel(value),
          current: value.uiFontId,
          options: <OgLSettingsChoice<String>>[
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.system,
              label: _t('uiFontSystem'),
            ),
            const OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.ubuntuMono,
              label: 'Ubuntu Mono',
            ),
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.mixed,
              label: _t('uiFontMixed'),
            ),
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.notoSerifSc,
              label: _t('uiFontNotoSerif'),
            ),
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.notoSansSc,
              label: _t('uiFontNotoSans'),
            ),
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.lxgwWenkai,
              label: _t('uiFontLxgw'),
            ),
            OgLSettingsChoice<String>(
              value: OgLBuiltinFonts.jetbrainsMono,
              label: 'JetBrains Mono',
            ),
            for (final OgLCustomFont font in value.customFonts)
              OgLSettingsChoice<String>(value: font.id, label: font.name),
          ],
          onSelected: (String id) => unawaited(_applyUiFont(id, value)),
        ),
        // ★ 字体管理子项：仅当字体为思源宋体（需下载）或已添加私有字体时
        //   展开——层级跟随父项（OgLSettingsIndent.step），归属一眼可见。
        if (OgLBuiltinFonts.urlsOf(value.uiFontId).isNotEmpty &&
            !OgLFontLoader.instance.isLoaded(value.uiFontId)) ...<Widget>[
          const _SettingsInsetDivider(),
          _SettingsActionRow(
            indent: OgLSettingsIndent.step,
            title: _t('uiFontDownload'),
            icon: OgLIcons.download,
            onTap: () => unawaited(_downloadBuiltinFont(theme, value.uiFontId)),
          ),
        ],
        // ★ 6C P1-2：字体管理是添加私有字体的唯一入口，不能按「已有字体」
        //   条件隐藏——否则新用户永远加不了第一个字体。
        ...<Widget>[
          const _SettingsInsetDivider(),
          _SettingsActionRow(
            indent: OgLSettingsIndent.step,
            title: _t('uiFontManage'),
            icon: OgLIcons.folderSpecialOutlined,
            onTap: () => _manageCustomFonts(value),
          ),
        ],
      ],
    );
  }

  /// 字体选择行的当前值文案。
  String _uiFontLabel(OgLSettings value) {
    switch (value.uiFontId) {
      case OgLBuiltinFonts.system:
        return _t('uiFontSystem');
      case OgLBuiltinFonts.ubuntuMono:
        return 'Ubuntu Mono';
      case OgLBuiltinFonts.mixed:
        return _t('uiFontMixed');
      case OgLBuiltinFonts.notoSerifSc:
        return _t('uiFontNotoSerif');
      case OgLBuiltinFonts.notoSansSc:
        return _t('uiFontNotoSans');
      case OgLBuiltinFonts.lxgwWenkai:
        return _t('uiFontLxgw');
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
  Future<void> _applyUiFont(String id, OgLSettings value) async {
    try {
      if (id == OgLBuiltinFonts.notoSerifSc) {
        _notifier.info(_t('uiFontLoading'));
        await OgLFontLoader.instance.ensureNotoSerifSc();
      } else if (OgLBuiltinFonts.urlsOf(id).isNotEmpty) {
        // ★ 其余「链接加载」内置字体（思源黑体/霞鹜文楷/JetBrains Mono）：
        //   此前什么都没下载就写入 uiFontId → 主题编译器发现未加载只写
        //   WARN 并回落系统字体（选了没反应）。必须先加载，失败不写入。
        _notifier.info(_t('uiFontLoading'));
        await OgLFontLoader.instance.ensureLoaded(OgLCustomFont(
          id: id,
          name: id,
          source: OgLBuiltinFonts.urlsOf(id).first,
        ));
      } else {
        for (final OgLCustomFont font in value.customFonts) {
          if (font.id == id) {
            _notifier.info(_t('uiFontLoading'));
            await OgLFontLoader.instance.ensureLoaded(font);
            break;
          }
        }
      }
      await _settings.setUiFont(id);
    } catch (error) {
      if (mounted) {
        _notifier.warning(_t('uiFontFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  /// 下载并注册思源宋体（设置页入口；正文随主题重建生效）。
  /// 下载并应用一个"链接加载"的内置字体（多镜像顺序尝试）。
  Future<void> _downloadBuiltinFont(ThemeData theme, String id) async {
    try {
      _notifier.info(_t('uiFontLoading'));
      // ★ v28.4（审计 B1#9）：走多镜像顺序尝试（此前只取第一个地址，
      //   `ensureBuiltinFont` 的镜像回退成了死代码）。
      await OgLFontLoader.instance.ensureBuiltinFont(id);
      await _settings.setUiFont(id);
      if (mounted) {
        _notifier.success(_t('uiFontDone'));
      }
    } catch (error) {
      // 下载失败不假装成功：提示可改为本地导入。
      if (mounted) {
        _notifier.warning(_t('uiFontFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  /// 私有字体管理：添加（本地文件 / 链接）与删除。
  Future<void> _manageCustomFonts(OgLSettings value) async {
    final String? action = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: Text(_t('uiFontManage')),
        children: <Widget>[
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop('file'),
            child: _SettingsRow(
              leading: const Icon(OgLIcons.fileOpenOutlined),
              title: _t('uiFontAddLocal'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop('url'),
            child: _SettingsRow(
              leading: const Icon(OgLIcons.link),
              title: _t('uiFontAddUrl'),
            ),
          ),
          for (final OgLCustomFont font in value.customFonts)
            SimpleDialogOption(
              onPressed: () =>
                  Navigator.of(dialogContext).pop('del:${font.id}'),
              child: _SettingsRow(
                leading: const Icon(OgLIcons.delete),
                title: font.name,
                subtitle: font.source,
              ),
            ),
        ],
      ),
    );
    if (action == null || !mounted) {
      return;
    }
    if (action == 'file') {
      await _addFontFromLocal();
    } else if (action == 'url') {
      await _addFontFromUrl();
    } else if (action.startsWith('del:')) {
      final String id = action.substring(4);
      try {
        await _settings.removeCustomFont(id);
        if (mounted) {
          _notifier.success(_t('uiFontRemoved'));
        }
      } catch (error) {
        if (mounted) {
          _notifier.warning(_t('uiFontFailed', {'error': ogLUserError(error)}));
        }
      }
    }
  }

  /// 从本地字体文件添加（.ttf / .otf）：读字节 → 落盘到应用字体目录 → 注册。
  Future<void> _addFontFromLocal() async {
    try {
      final Uint8List? bytes = await OgLFontPickers.pickFontBytes(this);
      if (bytes == null || bytes.isEmpty) {
        return;
      }
      await _registerPickedFont(bytes, source: 'local');
    } catch (error) {
      if (mounted) {
        _notifier.warning(_t('uiFontFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  /// 从链接添加：下载字节 → 落盘 → 注册。
  Future<void> _addFontFromUrl() async {
    final TextEditingController controller = TextEditingController();
    final String? url = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('uiFontAddUrl')),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(hintText: 'https://…'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('ok'),
            child: Text(_t('ok')),
          ),
        ],
      ),
    );
    // ★ 先读出文本并立即释放 controller，再判断取消 / mounted —— 此前
    //   `url != 'ok'` 和 `!mounted` 两条 return 都在 dispose 之前，每次取消
    //   对话框都泄漏一个 controller。
    final String link = controller.text.trim();
    controller.dispose();
    if (url != 'ok' || !mounted) {
      return;
    }
    if (link.isEmpty) {
      return;
    }
    try {
      _notifier.info(_t('uiFontLoading'));
      final OgLCustomFont probe = OgLCustomFont(
        id: 'pending',
        name: link,
        source: link,
      );
      final Uint8List bytes = await OgLFontLoader.instance.bytesOf(probe);
      await _registerPickedFont(bytes, source: link);
    } catch (error) {
      if (mounted) {
        _notifier.warning(_t('uiFontFailed', {'error': ogLUserError(error)}));
      }
    }
  }

  /// 注册：落盘 → 设置清单 → FontLoader 加载 → 提示。
  Future<void> _registerPickedFont(
    Uint8List bytes, {
    required String source,
  }) async {
    final String id =
        sha1.convert(utf8.encode(source)).toString().substring(0, 16);
    final Directory dir = await OgLFontLoader.instance.privateFontsDirectory();
    final String ext = source.toLowerCase().endsWith('.otf') ? '.otf' : '.ttf';
    final File file = File('${dir.path}${Platform.pathSeparator}$id$ext');
    await file.writeAsBytes(bytes, flush: true);
    final String name =
        source.split(Platform.pathSeparator).last.split('/').last;
    final OgLCustomFont font = OgLCustomFont(
      id: id,
      name: name.isEmpty ? id : name,
      source: source,
      filePath: file.path,
    );
    await OgLFontLoader.instance.ensureLoaded(font);
    await _settings.upsertCustomFont(font);
    if (mounted) {
      _notifier.success(_t('uiFontDone'));
    }
  }

  /// **代码与文件**分组：高亮 / 高亮主题 / （自定义配色）/ 换行 / 代码字号 / 排序。
  ///
  /// 层级：**依赖主题的子项紧跟父项并缩进** —— 选到"自定义"高亮主题时，
  /// 7 个色值行才出现在父项（高亮主题）正下方，缩进一级
  /// （[OgLSettingsIndent.step]）并用紧凑行，归属一眼可见。
  Widget _codeGroup(BuildContext context, ThemeData theme, OgLSettings value) =>
      OgLSettingsGroup(
        children: <Widget>[
          // 分组说明：展开后给一行解释（与日志组同一写法）。
          _SettingsRow(title: _t('codeDesc')),
          _SettingsChoiceRow<String>(
            title: _t('tagSort'),
            valueLabel: value.tagSort == 'nameDesc'
                ? _t('tagSortNameDesc')
                : _t('tagSortName'),
            current: value.tagSort,
            options: <OgLSettingsChoice<String>>[
              OgLSettingsChoice<String>(
                value: 'name',
                label: _t('tagSortName'),
              ),
              OgLSettingsChoice<String>(
                value: 'nameDesc',
                label: _t('tagSortNameDesc'),
              ),
            ],
            onSelected: (String v) => unawaited(_settings.setTagSort(v)),
          ),
          const _SettingsInsetDivider(),
          _SettingsChoiceRow<int>(
            title: _t('tagsPerPage'),
            valueLabel: '${value.tagsPerPage}',
            current: value.tagsPerPage,
            options: <OgLSettingsChoice<int>>[
              for (final int n in const <int>[20, 30, 50, 100])
                OgLSettingsChoice<int>(value: n, label: '$n'),
            ],
            onSelected: (int v) => unawaited(_settings.setTagsPerPage(v)),
          ),
          const _SettingsInsetDivider(),
          _SettingsSwitchRow(
            title: _t('tagDeleteConfirm'),
            subtitle: _t('tagDeleteConfirmDesc'),
            value: value.tagDeleteConfirm,
            onChanged: (bool on) =>
                unawaited(_settings.setTagDeleteConfirm(on)),
          ),
          const _SettingsInsetDivider(),
          _SettingsSwitchRow(
            title: _t('syntaxHighlight'),
            value: value.codeHighlight,
            onChanged: (bool on) => unawaited(_settings.setCodeHighlight(on)),
          ),
          const _SettingsInsetDivider(),
          _SettingsSwitchRow(
            title: _t('tokenScan'),
            subtitle: _t('tokenScanDesc'),
            value: value.tokenScanEnabled,
            onChanged: (bool on) =>
                unawaited(_settings.setTokenScanEnabled(on)),
          ),
          const _SettingsInsetDivider(),
          _SettingsChoiceRow<String>(
            title: _t('highlightTheme'),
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
                unawaited(_settings.setCodeThemePreset(id)),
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
                      _codeColorTile(
                        theme,
                        _t('tokenBackground'),
                        'background',
                        value.codeColorBackground,
                      ),
                      _codeColorTile(
                        theme,
                        _t('tokenForeground'),
                        'foreground',
                        value.codeColorForeground,
                      ),
                      _codeColorTile(
                        theme,
                        _t('tokenKeyword'),
                        'keyword',
                        value.codeColorKeyword,
                      ),
                      _codeColorTile(
                        theme,
                        _t('tokenType'),
                        'typeName',
                        value.codeColorTypeName,
                      ),
                      _codeColorTile(
                        theme,
                        _t('tokenString'),
                        'string',
                        value.codeColorString,
                      ),
                      _codeColorTile(
                        theme,
                        _t('tokenComment'),
                        'comment',
                        value.codeColorComment,
                      ),
                      _codeColorTile(
                        theme,
                        _t('tokenNumber'),
                        'number',
                        value.codeColorNumber,
                      ),
                    ],
                  )
                : const SizedBox(width: double.infinity),
          ),
          const _SettingsInsetDivider(),
          _SettingsSwitchRow(
            title: _t('codeWrap'),
            value: value.codeWrap,
            onChanged: (bool on) => unawaited(_settings.setCodeWrap(on)),
          ),
          const _SettingsInsetDivider(),
          OgLSettingsSliderRow(
            title: _t('codeFontSize'),
            value: value.codeFontSize,
            min: OgLSettings.minCodeFontSize,
            max: OgLSettings.maxCodeFontSize,
            divisions: 12,
            display: (double v) => '${v.round()}',
            onCommit: _settings.setCodeFontSize,
          ),
          const _SettingsInsetDivider(),
          _SettingsSwitchRow(
            title: _t('foldersFirst'),
            value: value.foldersFirst,
            onChanged: (bool on) => unawaited(_settings.setFoldersFirst(on)),
          ),
        ],
      );

  /// 网络 / DNS / 下载并发 / 加速通道。
  ///
  /// 这些内容渲染在**独立的网络设置页**里（见 `network_page.dart`），
  /// 不再是一个"可折叠分组"。
  ///
  /// ## 行型与设置页同一套零件
  /// 开关走 [OgLSettingsSwitchRow]、可选值走 [_SettingsChoiceRow] ——
  /// 子页面不再自造第二种内边距（原来自带默认 16/16，与设置页的 16/12
  /// 不一致），也不再各自手写选择弹窗（选 DNS 的弹窗与设置页的选择行
  /// 是同一个 [ogLShowSettingsChoice]）。
  List<Widget> _networkTiles(
    BuildContext context,
    ThemeData theme,
    OgLSettings value,
  ) =>
      <Widget>[
        _SettingsSwitchRow(
          title: _t('customDns'),
          value: value.dnsMode == 'custom',
          onChanged: (bool on) => unawaited(_toggleDnsMode(on)),
        ),
        // 自定义 DNS 子项：条件内容带**过渡**（不再瞬间插拔）。
        AnimatedSize(
          duration: OgLAnim.medium(context),
          curve: OgLAnim.curve(context),
          alignment: Alignment.topCenter,
          child: value.dnsMode == 'custom'
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _SettingsChoiceRow<String>(
                      title: _t('dnsServer'),
                      dialogTitle: _t('selectDns'),
                      leading: const Icon(OgLIcons.dnsOutlined),
                      // 父项（自定义 DNS 开关）的子项：缩进一级，归属一眼可见。
                      indent: OgLSettingsIndent.step,
                      valueLabel:
                          widget.surface.dnsServerChoices[value.dnsServerId] ??
                              value.dnsServerId,
                      current: value.dnsServerId,
                      options: <OgLSettingsChoice<String>>[
                        for (final MapEntry<String, String> entry
                            in widget.surface.dnsServerChoices.entries)
                          OgLSettingsChoice<String>(
                            value: entry.key,
                            label: entry.value,
                          ),
                      ],
                      // 一个可选项都没有（预览 / 中枢未起来）时先给一句提示，
                      // 而不是弹一个空气泡。
                      onTap: widget.surface.dnsServerChoices.isEmpty
                          ? () => _notifier.warning(_t('noDnsServers'))
                          : null,
                      onSelected: (String id) => unawaited(_applyDnsServer(id)),
                    ),
                    _SettingsSwitchRow(
                      title: _t('doh'),
                      indent: OgLSettingsIndent.step,
                      value: value.dnsPreferDoh,
                      onChanged: (bool on) => unawaited(_toggleDoh(on)),
                    ),
                    // ★ 自定义 DNS 服务器（IP + 可选 DoH 端点）。
                    //   内置五家覆盖不了所有网络（企业内网 / 自建解析器），
                    //   这里把"用什么解析"完全交给用户——与内置选择平级，
                    //   不新增设置层级。
                    _SettingsRow(
                      title: _t('dnsCustom'),
                      subtitle: value.dnsCustomIp.isEmpty
                          ? _t('dnsCustomHint')
                          : '${value.dnsCustomIp}'
                              // ★ DoH 徽标必须按「可用 DoH 端点」判定：此前
                              //   只要非空就标 DoH，http:// 这类被底座拒绝的
                              //   值也让界面声称走加密解析（实际明文 UDP）。
                              '${widget.surface.netSettings.isUsableDohEndpoint(value.dnsCustomDohUrl) ? ' · DoH' : ''}',
                      leading: const Icon(OgLIcons.editLocationAltOutlined),
                      trailing: const Icon(OgLIcons.chevronRight),
                      onTap: () => unawaited(_editCustomDns(value)),
                    ),
                  ],
                )
              : const SizedBox(width: double.infinity),
        ),
        const _SettingsInsetDivider(),
        ..._downloadTiles(value),
        ..._accelTiles(context, theme, value),
      ];

  /// 落盘 DNS 服务器选择（选择弹窗已收口到 [_SettingsChoiceRow]）。
  Future<void> _applyDnsServer(String serverId) async {
    final bool ok = await widget.surface.setDnsServer(serverId);
    if (!mounted) {
      return;
    }
    if (ok) {
      _notifier.success(_t('dnsSaved'));
    } else {
      _notifier.warning(_t('dnsCustomInvalid'));
    }
  }

  /// 开关自定义 DNS（★ 4批C P1-1：消费底座「是否已应用」结果）。
  Future<void> _toggleDnsMode(bool on) async {
    final bool ok = await widget.surface.setDnsMode(on ? 'custom' : 'system');
    if (!mounted) {
      return;
    }
    if (ok) {
      _notifier.success(_t('dnsSaved'));
    } else {
      _notifier.warning(_t('dnsCustomInvalid'));
    }
  }

  /// 开/关 DoH 优先（失败如实提示）。
  Future<void> _toggleDoh(bool on) async {
    final bool ok = await widget.surface.setDnsPreferDoh(on);
    if (!mounted) {
      return;
    }
    if (!ok) {
      _notifier.warning(_t('dnsCustomInvalid'));
    }
  }

  /// 编辑自定义 DNS（IP 必填，DoH 端点可选）。
  ///
  /// 约束与底座一致：IP 走明文 UDP；DoH 端点必须是 `https://`（明文 HTTP 的
  /// DoH 等于不设防）。清空 IP = 取消自定义。
  Future<void> _editCustomDns(OgLSettings value) async {
    final TextEditingController ip = TextEditingController(
      text: value.dnsCustomIp,
    );
    final TextEditingController doh = TextEditingController(
      text: value.dnsCustomDohUrl,
    );
    final bool? ok = await _showOgLDialog<bool>(
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('dnsCustom')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              _t('dnsCustomHint'),
              style: Theme.of(dialogContext).textTheme.bodySmall,
            ),
            const SizedBox(height: OgLSpace.md),
            TextField(
              controller: ip,
              keyboardType: TextInputType.text,
              decoration: InputDecoration(
                labelText: _t('dnsCustomIpLabel'),
                hintText: '223.5.5.5',
              ),
            ),
            const SizedBox(height: OgLSpace.md),
            TextField(
              controller: doh,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: _t('dnsCustomDohLabel'),
                hintText: 'https://dns.example.com/resolve',
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_t('save')),
          ),
        ],
      ),
    );
    // ★ 立刻读出并释放控制器（await 之后 dispose 会让抛错路径泄漏）。
    final String ipText = ip.text.trim();
    final String dohText = doh.text.trim();
    ip.dispose();
    doh.dispose();
    if (ok != true) {
      return;
    }
    // ★ 输入校验与底座同口径（归一化/DoH 仅 https）：此前零校验直接
    //   "保存成功"，底层静默拒绝、解析策略不变。
    final String? normalizedIp = ipText.isEmpty
        ? null
        : widget.surface.netSettings.normalizeDnsIp(ipText);
    if (ipText.isNotEmpty && normalizedIp == null) {
      _notifier.warning(_t('dnsCustomInvalid'));
      return;
    }
    if (dohText.isNotEmpty &&
        !widget.surface.netSettings.isUsableDohEndpoint(dohText)) {
      _notifier.warning(_t('dnsCustomInvalid'));
      return;
    }
    // ★ 1D P1：自定义服务器必须有 IP（底座以 IP 构造服务器，DoH 只是加成）。
    //   只填 DoH 留空 IP 会被 setDnsCustomIp('') 退回内置服务器、DoH 永不生效。
    if (normalizedIp == null && dohText.isNotEmpty) {
      _notifier.warning(_t('dnsCustomInvalid'));
      return;
    }
    // 先写 DoH 再写 IP：setDnsCustomIp 会把 serverId 切到 'custom'，
    // 顺序反了会让"填了 IP 但 DoH 还没落盘"的瞬间以明文生效。
    final bool dohOk = await widget.surface.setDnsCustomDohUrl(dohText);
    final bool ipOk = await widget.surface.setDnsCustomIp(normalizedIp ?? '');
    if (mounted) {
      if (dohOk && ipOk) {
        _notifier.success(_t('dnsCustomSaved'));
      } else {
        _notifier.warning(_t('dnsCustomInvalid'));
      }
    }
  }

  /// 打开**网络设置页**（独立页面；不再是可折叠分组）。
  ///
  /// 分节内容仍由本页闭包生成——逻辑与文案只有一份。
  void _openNetwork() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => NetworkSettingsPage(
          surface: widget.surface,
          builder: (BuildContext context, OgLSettings value) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _networkTiles(context, Theme.of(context), value),
          ),
        ),
      ),
    );
  }

  /// **存储与网络**分组：存储位置（权限档位 + SAF）/ 网络设置（DNS / 下载 / 加速）。
  ///
  /// 两项各自是"独立设置面"：一个决定文件落到哪里，一个决定请求怎么出去。
  /// 网络那页内容多（DNS / 下载并发 / 加速通道），仍是**独立子页面**，
  /// 这里只留入口，组内不再重复它的条目。
  Widget _storageGroup(OgLSettings value) => OgLSettingsGroup(
        children: <Widget>[
          _navTile(
            icon: OgLIcons.folderOutlined,
            title: OgLI18n.instance.t('shell', 'storageAccess'),
            subtitle: OgLI18n.instance.t('shell', 'storageGrantDesc1'),
            onTap: _showStorage,
          ),
          const _SettingsInsetDivider(),
          _navTile(
            icon: OgLIcons.dnsOutlined,
            title: _t('network'),
            subtitle: _t('dnsMode'),
            onTap: _openNetwork,
          ),
        ],
      );

  /// 统一的"点开就跑"条目行：内边距 / 箭头 / 说明行数**只有一处定义**。
  ///
  /// 说明一律限一行并省略：长说明文字不该把条目挤出屏幕
  /// （要读全文的点进去看，弹窗 / 子页面里是完整的）。
  Widget _navTile({
    required IconData icon,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
  }) =>
      _SettingsRow(
        title: title,
        subtitle: subtitle,
        leading: Icon(icon),
        trailing: const Icon(OgLIcons.chevronRight, size: OgLIconSize.md),
        onTap: onTap,
      );

  /// 存储弹窗。
  Future<void> _showStorage() async {
    // 每次都**重新探测**（用户可能刚在系统设置里改过权限）。
    final String mode = await widget.surface.appStorageMode();
    final ({String path, bool visible}) info =
        await widget.surface.appStorageInfo();
    final String? saf = await widget.surface.safTreeUri();
    if (!mounted) {
      return;
    }
    final String modeText = switch (mode) {
      'public' => _t('storageModePublic'),
      'saf' => _t('storageModeSaf'),
      _ => _t('storageModeInternal'),
    };
    await _showOgLDialog<void>(
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(OgLI18n.instance.t('shell', 'storageAccess')),
        content: SizedBox(
          width: _dialogWidth(dialogContext),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  modeText,
                  style: Theme.of(dialogContext).textTheme.titleSmall,
                ),
                const SizedBox(height: OgLSpace.sm),
                Text(
                  '${OgLI18n.instance.t('shell', 'storageWhere')}：${info.path}',
                ),
                if (!info.visible) ...<Widget>[
                  const SizedBox(height: OgLSpace.sm),
                  Text(OgLI18n.instance.t('shell', 'storageHintModern')),
                ],
                if (saf != null) ...<Widget>[
                  const SizedBox(height: OgLSpace.sm),
                  Text(
                    saf,
                    style: Theme.of(dialogContext).textTheme.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: <Widget>[
          if (!info.visible)
            TextButton(
              onPressed: () => unawaited(_requestAllFiles(dialogContext)),
              child: Text(_t('storageOpenAllFiles')),
            ),
          TextButton(
            onPressed: () => unawaited(_pickSafFolder(dialogContext)),
            child: Text(_t('storagePickFolder')),
          ),
          if (saf != null)
            TextButton(
              onPressed: () => unawaited(_clearSafFolder(dialogContext)),
              child: Text(_t('storageClearFolder')),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(_tc('close')),
          ),
        ],
      ),
    );
  }

  /// 请求「所有文件访问」（Android 11+ 会跳到特殊设置页）。
  Future<void> _requestAllFiles(BuildContext dialogContext) async {
    Navigator.of(dialogContext).pop();
    final OgLPermissionGateway gateway = ogLPermissionGateway(
      storageProbe: widget.surface.ensureStorage,
      storageLocation: widget.surface.appStoragePath,
    );
    final OgLPermissionStatus status = await gateway.request(
      OgLPermission.storage,
    );
    if (!mounted) {
      return;
    }
    if (status == OgLPermissionStatus.granted) {
      _notifier.success(_t('storageAllFilesGranted'));
    } else {
      // 未拿到授权 → 下载落点受限，属"需要用户留意"，用告警语气而不是普通提示。
      _notifier.warning(OgLI18n.instance.t('shell', 'storageHintModern'));
    }
  }

  /// 选一个文件夹（SAF）并持久化授权。
  Future<void> _pickSafFolder(BuildContext dialogContext) async {
    Navigator.of(dialogContext).pop();
    final bool ok = await widget.surface.pickSafDirectory();
    if (!mounted) {
      return;
    }
    if (ok) {
      _notifier.success(_t('storageModeSaf'));
    } else {
      _notifier.warning(OgLI18n.instance.t('shell', 'storageHintModern'));
    }
  }

  /// 取消 SAF 授权。
  Future<void> _clearSafFolder(BuildContext dialogContext) async {
    Navigator.of(dialogContext).pop();
    final bool ok = await widget.surface.clearSafDirectory();
    if (!mounted) {
      return;
    }
    // ★ 4批C P1-2：写盘失败必须如实提示（否则重启后授权会复活）。
    if (ok) {
      _notifier.success(_t('storageClearFolder'));
    } else {
      _notifier.warning(_t(
        'actionFailed',
        {'error': OgLI18n.instance.t('shell', 'permStorageProblem')},
      ));
    }
  }

  /// 应用栏返回键（MD3 IconButton）：只在"确实能 pop"时出现 —— 根路由上摆
  /// 一个会把整个应用退掉的箭头是错的。
  Widget? _backLeading(BuildContext context) {
    if (!Navigator.of(context).canPop()) {
      return null;
    }
    return IconButton(
      icon: const Icon(OgLIcons.arrowBack),
      tooltip: _tc('close'),
      onPressed: () => Navigator.of(context).maybePop(),
    );
  }

  /// 统一提示入口（Phase 5 后半收敛）：**提示长什么样、什么语气只有一处定义**
  /// （见 [OgLNotifier]，即 `surface/app/notifier.dart`）—— 本页不再自造 SnackBar。
  ///
  /// 语气分工：[OgLNotifier.success] 操作已生效 / [OgLNotifier.info] 普通说明 /
  /// [OgLNotifier.warning] 失败与"被拦下"（权限不足、目标不存在、写回失败…）。
  OgLNotifier get _notifier => OgLNotifier(ScaffoldMessenger.of(context));

  /// 统一弹窗入口：所有弹窗都接**动效档位**（时长 / 曲线取自质量表；
  /// 档位 0 为零时长 = 立即打开）。收口后不再各处手写 `showDialog`。
  Future<T?> _showOgLDialog<T>({
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  }) =>
      ogLShowDialog<T>(
        context: context,
        barrierDismissible: barrierDismissible,
        builder: builder,
      );

  /// 弹窗内容宽度统一收口（原来 460 / 520 两种写法并存）：
  /// 大屏上限 [max]，小屏取 90% 屏宽；色板的 280 是**下限**（随字号放大）。
  double _dialogWidth(BuildContext context, {double max = 520}) {
    final double byScreen = MediaQuery.sizeOf(context).width * 0.9;
    return byScreen < max ? byScreen : max;
  }

  /// ── 下载（并发连接数）──────────────────────────────────────────────
  ///
  /// 只给固定档位（1 / 2 / 4 / 8）：用户不需要理解 TCP，只需要「快一点 / 稳一点」。
  /// 服务端不支持 Range 时中枢层会自动回退单连接，所以调高并发不会把下载搞坏。
  ///
  /// 行型用共享的 [_SettingsChoiceRow]（原来自己搭 ListTile + 自己写弹窗，
  /// 与设置页的选择行是两套外观）。
  List<Widget> _downloadTiles(OgLSettings value) => <Widget>[
        _SettingsChoiceRow<int>(
          title: _t('downloadConnections'),
          leading: const Icon(OgLIcons.downloadOutlined),
          valueLabel: _t('connectionsCount', <String, Object?>{
            'count': value.downloadConnections,
          }),
          current: value.downloadConnections,
          options: <OgLSettingsChoice<int>>[
            for (final int choice in OgLSettings.downloadConnectionChoices)
              OgLSettingsChoice<int>(
                value: choice,
                label:
                    _t('connectionsCount', <String, Object?>{'count': choice}),
              ),
          ],
          onSelected: (int picked) =>
              unawaited(_applyDownloadConnections(picked)),
        ),
      ];

  /// 落盘并发连接数（选择弹窗已收口到 [_SettingsChoiceRow]）。
  Future<void> _applyDownloadConnections(int picked) async {
    await widget.surface.setDownloadConnections(picked);
    if (mounted) {
      // 并发数已落盘生效 → 成功语气（不是普通说明）。
      _notifier.success(
        _t('connectionsCount', <String, Object?>{'count': picked}),
      );
    }
  }

  /// ── Release 下载加速（总开关 + 多通道 + 协议同意）────────────────────
  ///
  /// 设计：**只有一个总开关**；下面是通道列表（内置 + 自定义），可多选一。
  /// 开启总开关前若尚未同意当前版本协议，会先弹出协议并要求勾选同意
  /// （同意版本与时间会落盘，作为凭据）。
  List<Widget> _accelTiles(
    BuildContext context,
    ThemeData theme,
    OgLSettings value,
  ) {
    final List<Widget> tiles = <Widget>[
      _SettingsSwitchRow(
        title: _t('accelTitle'),
        value: value.releaseProxyEnabled,
        onChanged: (bool on) => unawaited(_toggleAccel(on)),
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
                                _t('accelCompatWarning'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onErrorContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: OgLSpace.sm),
                        Text(
                          _t('accelLeakWarning'),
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
                  _subTitle(theme, _t('accelScopes')),
                  _SettingsRow(title: _t('accelScopesHint')),
                  // ★ 4批C P2-1：未接入的适用域不渲染（假选项比没有更糟）。
                  for (final OgLAccelScope scope in OgLAccelScope.values)
                    if (scope.id != 'actionLog' && scope.id != 'avatarImage')
                      _SettingsSwitchRow(
                        title: _t(scope.labelKey),
                        value: value.accelScopeEnabled(scope),
                        onChanged: (bool on) =>
                            unawaited(widget.surface.setAccelScope(scope, on)),
                      ),
                  const _SettingsInsetDivider(height: 24),
                  _subTitle(theme, _t('accelChannels')),
                  // 说明一行：通道由用户自备，本应用不预置任何通道。
                  _SettingsRow(title: _tc('accelSelfProvided')),
                  // 私有仓库加速 = 把令牌交给第三方代理。这里给一个**永久开关**：
                  // 关掉 = 不再询问**且**不再加速（而不是"别问了但照旧送令牌"）。
                  _SettingsSwitchRow(
                    leading: const Icon(OgLIcons.privacyTipOutlined),
                    title: _t('accelPrivateRepo'),
                    value: value.accelPrivateRepoAccepted,
                    onChanged: (bool on) =>
                        unawaited(_setPrivateAccelAccepted(on)),
                  ),
                  // 空态 / 通道列表的**增删**都不单独包动画：它们与上面这一整块
                  // 同处外层 `AnimatedSize` 的覆盖内 —— 新增 / 删除通道时整块
                  // 高度变化由它平滑过渡（档位 0 → 零时长 = 立即变化）。
                  if (value.allAccelChannels.isEmpty)
                    // 空态必须说清楚：**本应用不提供通道**，想加速得自己填一个。
                    _SettingsRow(
                      title: _tc('accelNoChannelTitle'),
                      subtitle: _tc('accelNoChannelBody'),
                      leading: const Icon(OgLIcons.infoOutline),
                    ),
                  for (final OgLAccelChannel channel in value.allAccelChannels)
                    _SettingsRow(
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
                        tooltip: _t('removeChannel'),
                        onPressed: () => unawaited(
                          widget.surface.removeAccelChannel(channel.id),
                        ),
                      ),
                      onTap: () => unawaited(
                        widget.surface.setReleaseProxySelected(channel.id),
                      ),
                    ),
                  _SettingsRow(
                    title: _t('addCustomChannel'),
                    // 说明**不截断**（"需自行确认可信"是安全提示，
                    // 被省略号吃掉就等于没写）。
                    subtitle: _t('accelAddHint'),
                    leading: const Icon(OgLIcons.add),
                    onTap: _addAccelChannel,
                  ),
                  _SettingsRow(
                    title: _t('viewAccelAgreement'),
                    subtitle: value.accelConsentCurrent
                        ? (value.releaseProxyConsentAt == null
                            ? _t('consented', {
                                'version':
                                    '${value.releaseProxyConsentVersion}',
                              })
                            : _t('consentedAt', {
                                'version':
                                    '${value.releaseProxyConsentVersion}',
                                'at': '${value.releaseProxyConsentAt}',
                              }))
                        : _t('notConsented'),
                    leading: const Icon(OgLIcons.gavelOutlined),
                    trailing: const Icon(OgLIcons.chevronRight),
                    onTap: () =>
                        unawaited(_showAccelAgreement(requireConsent: true)),
                  ),
                ],
              ),
      ),
    );
    return tiles;
  }

  /// 打开总开关：必须先同意当前版本协议。
  Future<void> _toggleAccel(bool on) async {
    if (!on) {
      await widget.surface.setReleaseProxyEnabled(false);
      return;
    }
    final OgLSettings value = widget.surface.settings.settings;
    if (!value.accelConsentCurrent) {
      final bool accepted = await _showAccelAgreement(requireConsent: true);
      if (!accepted) {
        return;
      }
    }
    await widget.surface.setReleaseProxyEnabled(true);
  }

  /// 切换「私有仓库是否允许走加速」。
  ///
  /// ## 两个方向不对称，是刻意的
  /// - **关掉**：直接生效，不再询问。语义是「我不要这个风险」 =
  ///   「不要加速」，所以关掉之后私有仓库回退到 API 直取（不加速）。
  /// - **打开**：必须先过警告弹窗 —— 这是**唯一一次**让人看清
  ///   「令牌会离开设备」的机会，不能一键滑过去。
  Future<void> _setPrivateAccelAccepted(bool on) async {
    if (!on) {
      await widget.surface.setAccelPrivateRepoAccepted(false);
      return;
    }
    final bool ok = await _showPrivateAccelWarning();
    if (ok) {
      await widget.surface.setAccelPrivateRepoAccepted(true);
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
  Future<bool> _showPrivateAccelWarning() async {
    const int holdSeconds = 3;
    int remain = holdSeconds;
    // 本次弹窗是否已启动倒计时（builder 会被 setState 重建，不能每次都起）。
    bool timerStarted = false;
    final bool? ok = await _showOgLDialog<bool>(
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
              title: Text(_t('accelPrivateWarnTitle')),
              content: SizedBox(
                width: _dialogWidth(context),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        _t('accelPrivateWarnBody'),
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
                              Expanded(child: Text(_t(key))),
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
                  child: Text(_t('cancel')),
                ),
                FilledButton(
                  // 没到时间就是禁用 —— 防手滑，也防"不看就点"。
                  onPressed: ready
                      ? () => Navigator.of(dialogContext).pop(true)
                      : null,
                  child: Text(
                    ready
                        ? _t('accelPrivateWarnAccept')
                        : _t('accelPrivateWarnWait', <String, Object?>{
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
  Future<bool> _showAccelAgreement({required bool requireConsent}) async {
    bool agreed = false;
    final bool? ok = await _showOgLDialog<bool>(
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setLocal) => AlertDialog(
          title: Text(_t('accelThirdPartyTitle')),
          content: SizedBox(
            width: _dialogWidth(context),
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
                  const _SettingsInsetDivider(height: 24),
                  MarkdownBody(
                    data: ogLAccelAgreement(),
                    selectable: true,
                    shrinkWrap: true,
                  ),
                  const _SettingsInsetDivider(height: 28),
                  // 语言效力：以中文文本为准。放在正文最后、勾选之前。
                  MarkdownBody(
                    data: _tc('accelLangNote'),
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
                    _SettingsRow(
                      title: _t('agreeRead'),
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
              child: Text(_t('disagree')),
            ),
            FilledButton(
              onPressed:
                  agreed ? () => Navigator.of(dialogContext).pop(true) : null,
              child: Text(_t('agreeContinue')),
            ),
          ],
        ),
      ),
    );
    if (ok == true && agreed) {
      await widget.surface.acceptAccelConsent();
      if (mounted) {
        // v6.4.3：只有一种协议（外来服务自负责任），不再按通道类型区分。
        OgLAppLog.instance.result(_t('title'), _t('agreedAccel'));
      }
      return true;
    }
    return false;
  }

  /// 添加自定义通道（名称 + https 地址）。
  Future<void> _addAccelChannel() async {
    final TextEditingController name = TextEditingController();
    final TextEditingController url = TextEditingController();
    final bool? ok = await _showOgLDialog<bool>(
      builder: (BuildContext dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(_t('addCustomChannel')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // 先讲清约束再让人填：自定义通道**只支持前缀式代理**
            // （如 GHproxy 项目），且可能缺失部分代理端点。
            Text(
              _tc('accelPrefixOnlyTitle'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: OgLSpace.sm),
            MarkdownBody(
              data: _tc('accelPrefixOnlyBody'),
              selectable: true,
              shrinkWrap: true,
            ),
            const _SettingsInsetDivider(height: 20),
            TextField(
              controller: name,
              decoration: InputDecoration(
                labelText: _t('channelName'),
                hintText: _t('channelNameHint'),
              ),
            ),
            const SizedBox(height: OgLSpace.md),
            TextField(
              controller: url,
              decoration: InputDecoration(
                labelText: _t('channelUrl'),
                hintText: 'https://example.com/',
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_t('add')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) {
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
    final String label =
        name.text.trim().isEmpty ? _t('customChannel') : name.text.trim();
    final String id = 'custom-${DateTime.now().millisecondsSinceEpoch}';
    await widget.surface.upsertAccelChannel(
      OgLAccelChannel(id: id, name: label, baseUrl: url.text),
    );
    name.dispose();
    url.dispose();
    if (mounted) {
      _notifier.success(_t('channelAdded', {'label': label}));
    }
  }

  /// **账户**条（常驻，不做成折叠分组）。
  ///
  /// 只有一个分组却要折叠，反而多一次点击；身份信息放在设置页最上方，
  /// 一眼知道"现在是谁登录着"（退出登录在「用户页」，那里才是危险动作的归属地）。
  Widget _accountCard(ThemeData theme) => Column(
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
              _t('account'),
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
              future: _accountFuture,
              builder:
                  (BuildContext context, AsyncSnapshot<GhAccount?> snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return _SettingsRow(
                    title: _t('readingAccount'),
                    leading: const Icon(OgLIcons.key),
                    // 读取中：MD1 自绘环形进度（不确定态）。
                    trailing: Semantics(
                      label: _t('readingAccount'),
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
                  return _SettingsRow(
                    title: _t('notLoggedIn'),
                    subtitle: _t('notLoggedInHint'),
                    leading: const Icon(OgLIcons.key),
                  );
                }
                return _SettingsRow(
                  title: '@${account.login}',
                  subtitle:
                      _t('accountId', <String, Object?>{'id': account.id}),
                  leading: const Icon(OgLIcons.key),
                  // 账户管理（切换 / 移除 / 退出）在「个人」页——
                  // 此前这条不可点、也无跳转，用户找不到退出登录入口。
                  trailing: const Icon(OgLIcons.chevronRight),
                  onTap: () => unawaited(
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (BuildContext context) => ProfilePage(
                          surface: widget.surface,
                          report: widget.report,
                          // 账户变更后本页已监听 auth 通知（_refreshAccount），
                          // 这里再显式重建一次账户 Future，双保险。
                          onAccountsChanged: () async => _refreshAccount(),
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
  Widget _aboutGroup() => OgLSettingsGroup(
        children: <Widget>[
          _navTile(
            icon: OgLIcons.privacyTipOutlined,
            title: _t('permissionsGuide'),
            onTap: _openOnboarding,
          ),
          const _SettingsInsetDivider(),
          _navTile(
            icon: OgLIcons.infoOutline,
            title: OgLI18n.instance.t('shell', 'about'),
            onTap: _openAbout,
          ),
          const _SettingsInsetDivider(),
          _navTile(
            icon: OgLIcons.favoriteOutline,
            title: _t('donateHeart'),
            // 捐赠入口：README 一直承诺此项，实现早已写好却没接线，
            // 这里把它接上（用当前登录令牌给项目仓库加星，含二次确认）。
            // 该键 30 种语言都没有 {repo} 占位符（多余实参曾留在调用点）。
            subtitle: _t('donateTileDesc'),
            onTap: () => unawaited(_donateStar()),
          ),
          const _SettingsInsetDivider(),
          _navTile(
            icon: OgLIcons.gavelOutlined,
            title: _t('licenses'),
            onTap: () => unawaited(_showLicenses()),
          ),
          const _SettingsInsetDivider(),
          // 法律文本：**逐语言对照查看**。引导页那份面向首次阅读（重点 +
          // 折叠全文），这里面向查阅 —— 可以把全部可用语言逐个调出来。
          // 效力以中文为准的声明在该页顶部常驻。
          _navTile(
            icon: OgLIcons.translate,
            title: _t('legalText'),
            onTap: () => unawaited(
              Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (BuildContext context) =>
                      LegalTextPage(surface: widget.surface),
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
  Future<void> _showFullLicense() async {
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
    if (!mounted) {
      return;
    }
    await _showOgLDialog<void>(
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(
          '${OgLProjectInfo.licenseId} · ${OgLProjectInfo.licenseName}',
        ),
        content: ConstrainedBox(
          // ★ 不写死 `height: 460`：小屏（如 480×800 的设备、被系统放大
          //   字体、或横屏）上 460 会超出 AlertDialog 可用高度，直接溢出。
          //   按视口比例给上限，宽度同样受约束，内容内部自己滚。
          constraints: BoxConstraints(
            maxWidth: _dialogWidth(context),
            maxHeight: MediaQuery.sizeOf(context).height * 0.6,
          ),
          child: text.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(OgLSpace.sm),
                  child: Text(_t('licenseTextMissing')),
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
            child: Text(_tc('close')),
          ),
        ],
      ),
    );
  }

  /// 许可弹窗：本项目许可 + 第三方依赖清单（**合并为一个入口**）。
  Future<void> _showLicenses() async {
    await _showOgLDialog<void>(
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('licenses')),
        content: SizedBox(
          width: _dialogWidth(dialogContext),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _SettingsRow(
                  title: _t('licenseSelf', {'name': OgLProjectInfo.name}),
                  subtitle:
                      '${OgLProjectInfo.licenseId} · ${OgLProjectInfo.licenseName}',
                  leading: const Icon(OgLIcons.gavelOutlined),
                  trailing: const Icon(OgLIcons.chevronRight),
                  // ★ 提供**全文**，而不是只给标识：Apache-2.0 第 4 条要求
                  //   向接收者提供许可副本。此时 `LICENSE` 已打进资源，
                  //   随构建产物一起分发。
                  onTap: () => unawaited(_showFullLicense()),
                ),
                const _SettingsInsetDivider(),
                _SettingsRow(
                  title: _t('thirdPartyDeps'),
                  subtitle: _t('depsCount', {
                    'count': ogLDependencyLicenses().length,
                  }),
                  leading: const Icon(OgLIcons.inventory2Outlined),
                ),
                for (final OgLDependencyLicense dep in ogLDependencyLicenses())
                  _SettingsRow(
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
            child: Text(_tc('close')),
          ),
        ],
      ),
    );
  }

  /// **日志**分组：当前文件 + 未落盘原因 + 末尾若干行 + 复制全部。
  Widget _logsGroup(ThemeData theme) => ListenableBuilder(
        listenable: OgLAppLog.instance,
        builder: (BuildContext context, Widget? _) => _logsCard(theme),
      );

  /// 日志分组卡片本体。
  Widget _logsCard(ThemeData theme) => OgLSettingsGroup(
        children: <Widget>[
          // 分组说明：收起时标题下是**当前值**摘要，展开后才给这段解释。
          _SettingsRow(title: _t('logs')),
          ListenableBuilder(
            listenable: OgLAppLog.instance,
            builder: (BuildContext context, Widget? _) {
              final List<String> allLines = OgLAppLog.instance.entries
                  .map((OgLAppLogEntry entry) => entry.toDisplay())
                  .toList();
              final int shown = allLines.length > _logTailShown
                  ? _logTailShown
                  : allLines.length;
              final List<String> tail =
                  allLines.sublist(allLines.length - shown);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _SettingsRow(
                    title: _t('currentLogFile'),
                    subtitle: OgLLogFile.filePath ?? _t('logDisabled'),
                    leading: const Icon(OgLIcons.descriptionOutlined),
                  ),
                  if (!OgLLogFile.isEnabled)
                    _SettingsRow(
                      title: _t('logDisabledReason'),
                      subtitle: OgLLogFile.lastError ?? _t('unknown'),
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
                        ? _SettingsRow(title: _t('noLogs'))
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
                        child: Text(_t('copyAllLogs')),
                        onPressed: () => _copyLogs(allLines),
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

  /// 分组内的二级小标题。
  Widget _subTitle(ThemeData theme, String text) => Padding(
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
  Widget _codeColorTile(
    ThemeData theme,
    String label,
    String field,
    int argb,
  ) =>
      _SettingsRow(
        title: label,
        // 父项（高亮主题）的子项：缩进一级，归属一眼可见。
        indent: OgLSettingsIndent.step,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // 色块进无障碍语义：屏幕阅读器能念出当前颜色的十六进制值，
            // 而不是只报一个装饰性容器（写法对照色板的 Semantics）。
            Semantics(
              label: _t('colorSwatch', <String, Object?>{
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
        onTap: () =>
            _pickCodeColor(field, argb, _t('chooseColor', {'label': label})),
      );
}

// ───────────────────────── MD3 本地行型 ─────────────────────────

/// MD3 列表行（设置页本地行型）。
///
/// 文本部分走 Material `ListTile`（theme.listTileTheme 统一内边距/字形，
/// 字阶一律 textTheme 派生 —— GAP-13 Dynamic Type）；行尾控件（开关 /
/// 当前值 + 箭头 / 删除按钮）由 ListTile 的 trailing 槽承载，不再自绘
/// "同一张 card 底色" 的拼接结构。`titleColor` 非空时（危险区）主文换
/// 语义色，其余版式与普通行一致。
class _SettingsRow extends StatelessWidget {
  /// 创建。
  const _SettingsRow({
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.titleColor,
    this.indent = 0,
  });

  /// 主文。
  final String title;

  /// 副文（可空）。
  final String? subtitle;

  /// 前置图标（可空）。
  final Widget? leading;

  /// 行尾控件（可空）。
  final Widget? trailing;

  /// 整行点击（可空）。
  final VoidCallback? onTap;

  /// 主文语义色（可空；给危险区用）。
  final Color? titleColor;

  /// 缩进台阶（子项用）。
  final double indent;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(start: indent),
      child: ListTile(
        contentPadding: kOgLFlatRowPadding,
        leading: leading,
        title: Text(
          title,
          style: theme.textTheme.bodyLarge?.copyWith(color: titleColor),
        ),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle!,
                style: theme.textTheme.bodySmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
        trailing: trailing,
        onTap: onTap,
      ),
    );
  }
}

/// MD3 选择行：标题 + 当前值 + 箭头；点开仍走共享的选择弹窗
/// [ogLShowSettingsChoice]（弹窗文案与行为不变，只换行的外观）。
class _SettingsChoiceRow<T> extends StatelessWidget {
  /// 创建。
  const _SettingsChoiceRow({
    required this.title,
    required this.options,
    required this.current,
    required this.onSelected,
    this.subtitle,
    this.leading,
    this.valueLabel,
    this.indent = 0,
    this.dialogTitle,
    this.onTap,
  });

  /// 行标题（同时作为弹窗标题）。
  final String title;

  /// 说明（可空）。
  final String? subtitle;

  /// 前置图标（可空）。
  final Widget? leading;

  /// 可选值。
  final List<OgLSettingsChoice<T>> options;

  /// 当前值。
  final T current;

  /// 当前值的展示文本（右对齐）。
  final String? valueLabel;

  /// 选中回调（值未变化时不触发）。
  final ValueChanged<T> onSelected;

  /// 缩进台阶（子项用）。
  final double indent;

  /// 选择弹窗的标题（默认与 [title] 相同）。
  final String? dialogTitle;

  /// 覆盖默认的点开行为（默认：弹出选择列表）。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return _SettingsRow(
      title: title,
      subtitle: subtitle,
      leading: leading,
      indent: indent,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (valueLabel != null)
            Text(
              valueLabel!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          const SizedBox(width: OgLSpace.xxs),
          const Icon(OgLIcons.chevronRight, size: OgLIconSize.md),
        ],
      ),
      onTap: onTap ??
          () async {
            final T? picked = await ogLShowSettingsChoice<T>(
              showChoice: ogLShowDialog<T>,
              context: context,
              title: dialogTitle ?? title,
              options: options,
              current: current,
            );
            if (!context.mounted || picked == null || picked == current) {
              return;
            }
            onSelected(picked);
          },
    );
  }
}

/// MD3 开关行：标题 + 说明 + Material Switch（MD3 形态，主题接管色与形状）。
class _SettingsSwitchRow extends StatelessWidget {
  /// 创建。
  const _SettingsSwitchRow({
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.leading,
    this.indent = 0,
  });

  /// 行标题。
  final String title;

  /// 说明（可空）。
  final String? subtitle;

  /// 前置图标（可空）。
  final Widget? leading;

  /// 当前值。
  final bool value;

  /// 变更回调。
  final ValueChanged<bool> onChanged;

  /// 缩进台阶（子项用）。
  final double indent;

  @override
  Widget build(BuildContext context) => _SettingsRow(
        title: title,
        subtitle: subtitle,
        leading: leading,
        indent: indent,
        trailing: Switch(value: value, onChanged: onChanged),
        // 整行可点：与 iOS / Material 分组列表一致。此前只有尾部开关可点，
        // 用户点标题文字毫无反应，被普遍反馈为"条目失去交互能力"。
        onTap: () => onChanged(!value),
      );
}

/// MD3 动作行：图标 + 标题 + 箭头（点一下做一件事）。
class _SettingsActionRow extends StatelessWidget {
  /// 创建。
  const _SettingsActionRow({
    required this.title,
    required this.onTap,
    this.icon,
    this.indent = 0,
  });

  /// 标题。
  final String title;

  /// 点击回调。
  final VoidCallback onTap;

  /// 前置图标（可空）。
  final IconData? icon;

  /// 缩进台阶（子项用）。
  final double indent;

  @override
  Widget build(BuildContext context) => _SettingsRow(
        title: title,
        leading: icon == null ? null : Icon(icon),
        indent: indent,
        trailing: const Icon(OgLIcons.chevronRight, size: OgLIconSize.lg),
        onTap: onTap,
      );
}

/// inset grouped 列表内缩分割线：左缘对齐行内容（与 iOS 分组列表一致），
/// 颜色走语义强描边，不自绘阴影。
class _SettingsInsetDivider extends StatelessWidget {
  const _SettingsInsetDivider({this.height = 1});

  /// 含上下留白的总高度（>1 时承担段间分隔职责）。
  final double height;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: OgLSpace.lg),
        child: OgLDivider(
          height: height,
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      );
}

/// 危险区卡片：不透明分组卡（[OgLSettingsInsetGroup] 语义色变体）+
/// 语义色标题与动作行 —— 颜色走 `colorScheme.error`，不自绘投影。
class _SettingsDangerCard extends StatelessWidget {
  /// 创建。
  const _SettingsDangerCard({
    required this.title,
    required this.actionTitle,
    required this.actionSubtitle,
    required this.onTap,
  });

  /// 卡片内标题（"危险区"）。
  final String title;

  /// 危险条目标题。
  final String actionTitle;

  /// 危险条目说明。
  final String actionSubtitle;

  /// 点击回调（二次确认由调用方负责）。
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return OgLSettingsInsetGroup(
      danger: true,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            OgLSpace.lg,
            OgLSpace.md,
            OgLSpace.lg,
            OgLSpace.xxs,
          ),
          child: Text(
            title,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ),
        ListTile(
          contentPadding: kOgLFlatRowPadding,
          leading: Icon(
            OgLIcons.settingsBackupRestore,
            color: theme.colorScheme.error,
          ),
          title: Text(
            actionTitle,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
          subtitle: Text(
            actionSubtitle,
            style: theme.textTheme.bodySmall,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: onTap,
        ),
      ],
    );
  }
}

/// 主题色色点（自绘圆点，替代 Material 的 CircleAvatar）。
class _SettingsColorDot extends StatelessWidget {
  /// 创建。
  const _SettingsColorDot({required this.color});

  /// 色点颜色。
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: OgLSpace.lg,
        height: OgLSpace.lg,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
}
