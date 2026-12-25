/// L3 展示级 · 设置（**根级不折叠，常展开**）。
///
/// 页面壳只持有状态与导航：各分组构建已拆到 `settings/groups.dart`、
/// `settings/storage.dart`、`settings/accel.dart`，行型在 `settings/rows.dart`。
/// 行为与文案零变化。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../kernel/kernel.dart';
import '../controller/feedback/notifier.dart';
import '../controller/feedback/overlays.dart';
import '../controller/font_loader.dart';
import '../core/i18n/og_l_i18n.dart';
import '../settings.dart';
import '../surface_bridge.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/settings/settings_group.dart';
import './settings/groups.dart';
import './settings/mod_slot_section.dart';
import './settings/rows.dart';
import './settings/storage.dart';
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

/// 设置页状态与导航壳；各分组内容委托给 [OgLSettingsGroups] 等展示对象。
class _SettingsPageState extends State<SettingsPage>
    implements
        OgLSettingsGroupsHost,
        OgLSettingsStorageHost,
        OgLSettingsAccelHost {
  /// 根页入场动画只在首帧播放；设置变化触发的重建不再重播（防卡顿）。
  bool _animateIn = true;

  /// 分组展开偏好：`group.<id>`（无记录时默认「界面」一组）。
  String _openGroup = 'interface';

  OgLSettingsController get ogLSettings => widget.surface.settings;

  /// 日志栏目最多展示的行数（复制仍带走全部）。
  static const int ogLSettingsLogTailShown = 80;

  /// 账户行的 Future（**State 持有**，只创建一次）。
  Future<GhAccount?>? _accountFuture;

  @override
  void dispose() {
    widget.surface.domain.auth.removeListener(refreshAccount);
    super.dispose();
  }

  /// 重建账户行 Future（账号状态变化后调用）。
  @override
  void refreshAccount() {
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
    widget.surface.domain.auth.addListener(refreshAccount);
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

  // ── 宿主契约实现 ──────────────────────────────────────────────────
  @override
  SurfaceBridge get surface => widget.surface;

  @override
  KernelReport? get report => widget.report;

  @override
  OgLSettingsController get settingsController => ogLSettings;

  @override
  OgLNotifier get notifier => OgLNotifier(ScaffoldMessenger.of(context));

  @override
  bool get hostMounted => mounted;

  @override
  String get openGroup => _openGroup;

  @override
  Future<GhAccount?>? get accountFuture => _accountFuture;

  @override
  int get logTailShown => ogLSettingsLogTailShown;

  @override
  OgLSettingsStorageHost get storageHost => this;

  @override
  OgLSettingsAccelHost get accelHost => this;

  @override
  Future<T?> showOgLDialog<T>({
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  }) =>
      ogLShowDialog<T>(
        context: context,
        barrierDismissible: barrierDismissible,
        builder: builder,
      );

  @override
  double dialogWidth(BuildContext context, {double max = 520}) {
    final double byScreen = MediaQuery.sizeOf(context).width * 0.9;
    return byScreen < max ? byScreen : max;
  }

  /// 分组集合（延迟到 build 期创建，确保拿到当前 context 的 notifier）。
  OgLSettingsGroups get _groups => OgLSettingsGroups(this);

  /// 存储与网络分组集合。
  OgLSettingsStorageSection get _storage => OgLSettingsStorageSection(this);

  /// 设置页文案取用（统一 `settings` 分片；子文件经宿主契约调用）。
  String ogLT(String key, [Map<String, Object?>? args]) => _t(key, args);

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

  /// 折叠摘要：存储与网络（DNS 方式 · 下载线程）。
  String _storageSummary(OgLSettings value) {
    final String dns = value.dnsMode == 'custom'
        ? '${_t('customDns')} · ${widget.surface.dnsServerChoices[value.dnsServerId] ?? value.dnsServerId}'
        : _tc('systemResolve');
    return '$dns · ${_t('downloadConnections')} ${value.downloadConnections}';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return ListenableBuilder(
      listenable: ogLSettings,
      builder: (BuildContext context, Widget? _) {
        final OgLSettings value = ogLSettings.settings;
        final String? saveError = ogLSettings.lastError;
        return Scaffold(
          // MD3 应用栏：走统一 OgLAppBar（theme.appBarTheme 接管色阶与标题
          // 字阶）；滚动抬升由 MD3 原生 scrolledUnderElevation 表达。
          // 返回键只在"确实能 pop"时出现（根路由上不摆会把整个应用退掉的
          // 箭头）。
          body: Column(
            children: <Widget>[
              OgLAppBar(
                title: Text(ogLT('title')),
                leading: _backLeading(context),
              ),
              if (saveError != null)
                OgLSettingsRow(
                  title: saveError,
                  titleColor: theme.colorScheme.error,
                  leading: Icon(
                    OgLIcons.errorOutline,
                    color: theme.colorScheme.error,
                  ),
                  trailing: IconButton(
                    tooltip: ogLT('close'),
                    icon: const Icon(OgLIcons.close),
                    onPressed: () => ogLSettings.clearLastError(),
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
                              title: ogLT('account'),
                              sharedTag: 'sect:account',
                              subtitle: ogLSettingsAccountSummary(),
                              buildSections: (BuildContext c) => <Widget>[
                                _groups.ogLSettingsAccountRows(Theme.of(c))
                              ],
                            ),
                            _entryRow(
                              context,
                              icon: OgLIcons.tune,
                              title: ogLT('groupInterface'),
                              sharedTag: 'sect:interface',
                              subtitle:
                                  _groups.ogLSettingsInterfaceSummary(value),
                              buildSections: (BuildContext c) => <Widget>[
                                _groups.ogLSettingsInterfaceGroup(
                                    c, Theme.of(c), ogLSettings.settings),
                              ],
                            ),
                            _entryRow(
                              context,
                              icon: OgLIcons.code,
                              title: ogLT('codeAndFiles'),
                              sharedTag: 'sect:code',
                              subtitle: _groups.ogLSettingsCodeSummary(value),
                              buildSections: (BuildContext c) => <Widget>[
                                _groups.ogLSettingsCodeGroup(
                                    c, Theme.of(c), ogLSettings.settings),
                              ],
                            ),
                            _entryRow(
                              context,
                              icon: OgLIcons.storage,
                              title: ogLT('groupStorageNetwork'),
                              sharedTag: 'sect:storage',
                              subtitle: _storageSummary(value),
                              buildSections: (BuildContext c) => <Widget>[
                                _storage.ogLSettingsStorageGroup(
                                    ogLSettings.settings)
                              ],
                            ),
                            _entryRow(
                              context,
                              icon: OgLIcons.helpOutline,
                              title: ogLT('groupAboutHelp'),
                              sharedTag: 'sect:about',
                              subtitle: _groups.ogLSettingsAboutSummary(),
                              buildSections: (BuildContext c) => <Widget>[
                                _groups.ogLSettingsAboutGroup(c),
                                OgLModSlotSection(surface: widget.surface),
                              ],
                            ),
                            _entryRow(
                              context,
                              icon: OgLIcons.descriptionOutlined,
                              title: ogLT('logs'),
                              sharedTag: 'sect:logs',
                              subtitle: _groups.ogLSettingsLogsSummary(),
                              buildSections: (BuildContext c) => <Widget>[
                                _groups.ogLSettingsLogsGroup(Theme.of(c))
                              ],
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
                              title: ogLT('dangerZone'),
                              sharedTag: 'sect:danger',
                              subtitle: ogLT('resetSettings'),
                              danger: true,
                              buildSections: (BuildContext c) => <Widget>[
                                OgLSettingsDangerBlock(
                                  title: ogLT('dangerZone'),
                                  actionTitle: ogLT('resetSettings'),
                                  actionSubtitle: ogLT('restoreDefaults'),
                                  onTap: _groups.ogLSettingsReset,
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
            listenable: ogLSettings,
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
  /// 统一弹窗入口：所有弹窗都接**动效档位**（时长 / 曲线取自质量表；
  /// 账户入口摘要（登录状态由 _accountFuture 决定，这里只给静态兜底）。
  String ogLSettingsAccountSummary() => ogLT('accountSummary');

  /// 分组展开入口：写 `group.<id>` 并推入子页。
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

  /// 打开**网络设置页**（分组内容由存储与网络段提供）。
  @override
  void openNetwork() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => NetworkSettingsPage(
          surface: widget.surface,
          builder: (BuildContext context, OgLSettings value) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _storage.ogLSettingsNetworkTiles(
              context,
              Theme.of(context),
              value,
            ),
          ),
        ),
      ),
    );
  }
}
