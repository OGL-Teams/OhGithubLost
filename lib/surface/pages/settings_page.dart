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
import '../view/widgets/editor/code_editor_field.dart';
import '../view/widgets/rows/flat_list.dart';
import '../view/widgets/rows/og_l_list.dart';
import '../view/widgets/settings/settings_group.dart';
import './about_page.dart';
import './legal_text_page.dart';
import './license_page.dart';
import './network_page.dart';
import './onboarding_page.dart';
import './profile_page.dart';
import './settings/mod_slot_section.dart';
import './settings_section_page.dart';

part './settings/settings_accel_part.dart';
part './settings/settings_storage_part.dart';
part './settings/settings_network_part.dart';
part './settings/settings_code_part.dart';
part './settings/settings_fonts_part.dart';
part './settings/settings_appearance_part.dart';
part './settings/settings_about_part.dart';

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
    _startAccountLoad();
    // 账号增删（登录页 / 用户页）会通知：重建 Future，账户行跟上变化。
    widget.surface.domain.auth.addListener(_refreshAccount);
    unawaited(_loadOpenGroup());
  }

  /// 读分组展开偏好（`group.<id>`；无记录沿用默认「界面」一组）。
  ///
  /// ★ 审计 b3b #9：多个分组同时为 '1'（并发写 / 崩溃遗留）时不再让
  /// 「最后一个」胜出 —— 唯一 '1' 才采用，多个时取第一个并清掉其余。
  Future<void> _loadOpenGroup() async {
    const List<String> ids = <String>[
      'account',
      'interface',
      'code',
      'storage',
      'about',
      'logs',
      'danger',
    ];
    final List<String> open = <String>[];
    for (final String id in ids) {
      if (await widget.surface.readUiPref('group.$id') == '1') {
        open.add(id);
      }
    }
    final String pick = open.isEmpty ? _openGroup : open.first;
    for (final String extra in open.skip(1)) {
      await widget.surface.writeUiPref('group.$extra', '0');
    }
    if (mounted && pick != _openGroup) setState(() => _openGroup = pick);
  }

  /// 打开别的分组：先清 `group.<prev>` 再置 `group.<id>`（**串行**；此前用
  /// `unawaited` 并发写，两个分组会同时留下 '1'）。
  Future<void> _openGroupPref(String id) async {
    final String prev = _openGroup;
    if (id == prev) {
      return;
    }
    setState(() => _openGroup = id);
    await widget.surface.writeUiPref('group.$prev', '0');
    await widget.surface.writeUiPref('group.$id', '1');
  }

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
      // ★ 审计 b3b #1：写盘失败只记 lastError 不抛异常 → 按结果分流提示。
      final String? shownMsg = _settings.lastError;
      if (shownMsg == null) {
        _notifier.success(_t('resetDone'));
      } else {
        _notifier.warning(_t('actionFailed', {'error': shownMsg}));
      }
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

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return ListenableBuilder(
      listenable: _settings,
      builder: (BuildContext context, Widget? _) {
        final OgLSettings value = _settings.settings;
        final String? saveError = _settings.lastError;
        // ★ v29 2批A A1：加载门控 —— `loadPending && !isLoaded`（首次加载在途）
        //   时显示占位骨架，而不是把 `OgLSettings.defaults` 算出的摘要
        //   （`100% · 默认主题色 · 系统解析`）当真实值画给用户（"默认值先闪"）。
        //   必须用 `loadPending` 而非裸 `!isLoaded`：从不调用 `load()` 的
        //   页面/测试要照常渲染内容，否则截图基线全变骨架。
        final bool settingsLoading =
            _settings.loadPending && !_settings.isLoaded;
        final Widget settingsList = ListView(
          padding: const EdgeInsets.fromLTRB(
            OgLSpace.lg,
            OgLSpace.md,
            OgLSpace.lg,
            OgLSpace.xl,
          ),
          children: OgLRevealList.of(context, <Widget>[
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
                    _interfaceGroup(Theme.of(c), _settings.settings),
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
          ]),
        );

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
              // ★ v30 批5-C（AC-03）：错误条此前硬插在 AppBar 下（整块下移）；
              //   现在槽位常驻、由 `AnimatedSize` 收拢高度（档位 0 瞬时）。
              AnimatedSize(
                duration: OgLAnim.medium(context),
                curve: OgLAnim.curve(context),
                alignment: Alignment.topCenter,
                child: saveError == null
                    ? const SizedBox.shrink()
                    : _SettingsRow(
                        title: saveError,
                        titleColor: theme.colorScheme.error,
                        leading: Icon(OgLIcons.errorOutline,
                            color: theme.colorScheme.error),
                        // ★ v29 2批A A3：加载失败给「重试」入口（此时显示的是回落
                        //   默认值，不能只让用户关掉错误条）。
                        trailing: _settings.loadFailed
                            ? TextButton(
                                onPressed: () => unawaited(_settings.load()),
                                child: Text(_tc('retry')),
                              )
                            : IconButton(
                                tooltip: _t('close'),
                                icon: const Icon(OgLIcons.close),
                                onPressed: () => _settings.clearLastError(),
                              ),
                      ),
              ),
              Expanded(
                // ★ v30 批5-C（AC-02）：骨架 ↔ 入口列表走统一淡入切换（此前硬切）。
                child: OgLSurfaceSwitch(
                  child: KeyedSubtree(
                    key: ValueKey<bool>(settingsLoading),
                    // 设置入口行 = 72 高 + 音调方块 leading + 摘要副标题。
                    child: settingsLoading
                        ? const OgLAsyncSkeleton(rows: 6, showLeading: true)
                        : settingsList,
                  ),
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
        // v29 P1(V2-48)：一律「进入」箭头（上箭头=收起，onTap 却是导航）。
        OgLIcons.chevronRight,
        size: OgLIconSize.sm,
        color: id.isNotEmpty && id == _openGroup
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurfaceVariant,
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
  Widget? _backLeading(BuildContext context) {
    if (!Navigator.of(context).canPop()) {
      return null;
    }
    return IconButton(
      icon: const Icon(OgLIcons.arrowBack),
      // ★ 审计 b3b #14：读屏提示不能是「关闭」；不新增键，复用既有「返回」键。
      tooltip: OgLI18n.instance.t('action_run_page', 'back'),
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
          // ★ 审计 b3b #3：valueLabel 可能很长（自定义字体名 / DNS 名），窄屏或
          //   大字号下无 Flexible + 省略会 RenderFlex overflow。
          if (valueLabel != null)
            Flexible(
              child: Text(
                valueLabel!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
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
        padding: const EdgeInsetsDirectional.only(start: OgLSpace.lg),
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
