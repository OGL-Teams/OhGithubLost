/// L3 展示级 · 关于（项目信息 + 启动诊断）。
///
/// ## 它展示什么
/// - 项目名称、主要开发者、版本、仓库地址（事实来自 [OgLProjectInfo]）；
/// - 启动诊断（启动报告 / 信任告警 / 依赖图 / 启动阶段），来自 [KernelReport]。
///
/// ## 它不展示什么
/// 日志、开源许可与捐赠入口都在设置页；关于页保持"一个身份页"的定位。
/// 不放任何预留位：没有内容的东西不占屏幕。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../kernel/kernel.dart';
import '../controller/feedback/clipboard_x.dart';
import '../controller/feedback/notifier.dart';
import '../controller/format/project_info.dart';
import '../controller/guard/app_update.dart';
import '../controller/guard/permission_selftest.dart';
import '../controller/permissions.dart';
import '../core/i18n/og_l_i18n.dart';
import '../core/quote.dart';
import '../surface_bridge.dart';
import '../view/async/progress_ring.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/theme.dart';
import '../view/tokens/og_l_font.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/rows/flat_list.dart';
import '../view/widgets/rows/og_l_list.dart';
import '../view/widgets/rows/og_l_md3_row.dart';
import 'license_page.dart';

/// 取 `about_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'about_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 关于页。
class AboutPage extends StatelessWidget {
  /// 创建页面。
  ///
  /// [report] 可为 `null`（例如未启动内核的预览场景）：此时不展示启动诊断段。
  const AboutPage({this.report, this.runtimeGate, this.surface, super.key});

  /// 表面桥（用于「检查更新」；为 null 时不显示该行）。
  final SurfaceBridge? surface;

  /// 启动报告（内核在启动时定格的快照）。
  final KernelReport? report;

  /// 运行时门禁快照（net/disk 两层 guard 的实时状态；由设置页经层桥传入）。
  /// 可在页面构建时取一次——门禁告警已通过通知中心实时触达，此处仅作
  /// 「关于页自检」的静态快照，不轮询（避免常驻重建）。
  final Map<String, Object?>? runtimeGate;

  /// 统一提示入口（与设置页同一纪律）：提示长什么样、什么语气只有一处定义
  /// （见 [OgLNotifier]）。本页是 `StatelessWidget`，因此入口带 `context` 入参，
  /// 而不是 State 上的 getter。
  OgLNotifier _notifier(BuildContext context) =>
      OgLNotifier(ScaffoldMessenger.of(context));

  /// 打开外链（只放行 http/https；失败时把链接复制到剪贴板并如实提示）。
  Future<void> _openUrl(BuildContext context, String url) async {
    if (url.isEmpty) {
      return;
    }
    // ★ 只放行 http/https：`file://` / `javascript:` 之类一律拒绝并提示，
    //   既不去打开，也不把不安全链接复制给用户。
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      if (context.mounted) {
        _notifier(context).warning(OgLI18n.instance.t('common', 'linkInvalid'));
      }
      return;
    }
    // ★ launchUrl 在"没有应用能处理"时是**返回 false** 而不是抛异常；
    //   此前只 catch 异常 → 返回 false 时静默无动作。另外复制本身也会失败
    //   （ogLCopyText 返回 bool），此前忽略返回值 → 复制失败仍提示"已复制"。
    bool launched = false;
    try {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }
    if (launched) {
      return;
    }
    if (!context.mounted) {
      return;
    }
    await _copyFallback(context, url);
  }

  /// 外链打不开时的兜底：真的复制，并按复制结果如实提示。
  Future<void> _copyFallback(BuildContext context, String url) async {
    final bool copied = await ogLCopyText(url, tag: 'link');
    if (!context.mounted) {
      return;
    }
    if (copied) {
      _notifier(context).warning(_t('copied', {'label': url}));
    } else {
      _notifier(context).warning(OgLI18n.instance.t('common', 'copyFailed'));
    }
  }

  /// 打开仓库页面（赞助 = 给仓库加星，落在 GitHub 上完成）。
  ///
  /// 与 [_openUrl] 同一实现：scheme 白名单（http/https）、打不开时复制兜底
  /// 都只在一处定义。
  Future<void> _openSponsor(BuildContext context) =>
      _openUrl(context, OgLProjectInfo.repositoryUrl);

  Future<void> _copy(BuildContext context, String text, String label) async {
    final bool ok = await ogLCopyText(text, tag: label);
    if (!context.mounted) {
      return;
    }
    // ★ 按真实结果提示：此前忽略 ogLCopyText 的返回值，复制失败也说"已复制"。
    if (ok) {
      _notifier(context).success(_t('copied', {'label': label}));
    } else {
      _notifier(context).warning(OgLI18n.instance.t('common', 'copyFailed'));
    }
  }

  /// OgLAppBar 的返回键：只在"确实能 pop"时出现 —— 根路由上摆一个会把整个
  /// 应用退掉的箭头是错的。
  Widget? _backLeading(BuildContext context) {
    if (!Navigator.of(context).canPop()) {
      return null;
    }
    return IconButton(
      icon: const Icon(OgLIcons.arrowBack),
      // ★ 审计 b3b #14：返回箭头配「关闭」读屏提示语义冲突；common 分片没有
      //   back 键（不新增 i18n 键），复用既有的「返回」键。
      tooltip: OgLI18n.instance.t('action_run_page', 'back'),
      onPressed: () => Navigator.of(context).maybePop(),
    );
  }

  /// 许可族分布（BSD / MIT / Apache）——给「关于」页一个概览级信息锚点。
  Map<String, int> get _licenseBreakdown {
    final Map<String, int> out = <String, int>{};
    for (final OgLDependencyLicense dep in ogLDependencyLicenses()) {
      final String family = dep.license.split('-').first;
      out[family] = (out[family] ?? 0) + 1;
    }
    return out;
  }

  /// 概览卡：一个眼睛能扫完的"这是什么版本、用了什么、什么构建"。
  Widget _overview(ThemeData theme, KernelReport? snapshot) {
    final Map<String, int> breakdown = _licenseBreakdown;
    final List<Widget> stats = <Widget>[
      _stat(theme, '$_depCount', _t('dependencies')),
      _stat(theme, '${breakdown.length}', _t('licenseFamilies')),
      _stat(
        theme,
        snapshot?.safeMode == true ? _t('safeMode') : _t('normalMode'),
        _t('buildMode'),
      ),
    ];
    return Container(
      padding: const EdgeInsets.all(OgLSpace.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: OgLRadius.cMd,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: stats
                .map((Widget w) => Expanded(child: w))
                .toList(growable: false),
          ),
          const SizedBox(height: OgLSpace.md),
          Wrap(
            spacing: OgLSpace.sm,
            runSpacing: OgLSpace.sm,
            children: <Widget>[
              for (final MapEntry<String, int> e in breakdown.entries)
                OgLStatusPill('${e.key} ×${e.value}'),
            ],
          ),
        ],
      ),
    );
  }

  int get _depCount => ogLDependencyLicenses().length;

  Widget _stat(ThemeData theme, String value, String label) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            value,
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: OgLSpace.xxs),
          Text(
            label,
            style: theme.textTheme.labelSmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final KernelReport? snapshot = report;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        // MD3 统一应用栏；底部两个 tab：关于 / 语录。
        appBar: OgLAppBar(
          title: Text(_t('title')),
          leading: _backLeading(context),
          bottom: const _AboutTabBar(),
        ),
        body: TabBarView(
          // ★ v29 B7：档位 0 / 减少动效时禁用拖拽物理（框架拖拽/吸附动画
          //   没有公开时长，无法按档位定速）；点击标签仍可在 `_onAboutTabTap`
          //   里零时长直切。
          physics: OgLAnim.enabled(context)
              ? null
              : const NeverScrollableScrollPhysics(),
          children: <Widget>[
            // 关于：根级子项逐个挂入场动画（[OgLRevealList] 自动错峰）。
            ListView(
              padding: const EdgeInsets.all(OgLSpace.lg),
              children: OgLRevealList.of(context, <Widget>[
                // 身份卡：应用名 / 版本是「关于」页的视觉锚点，先给一张
                // 克制的音调卡，再进入键值行。
                Padding(
                  // 列表本身已有左右 lg：这里只给上下，避免双层水平 padding。
                  padding: const EdgeInsets.symmetric(vertical: OgLSpace.md),
                  child: Row(
                    children: <Widget>[
                      const OgLTonalIcon(
                        OgLIcons.apps,
                        tone: OgLTone.primary,
                        size: 56,
                        iconSize: 28,
                      ),
                      const SizedBox(width: OgLSpace.lg),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              OgLProjectInfo.name,
                              style: theme.textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w600),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: OgLSpace.xxs),
                            OgLStatusPill(
                              _t('version', {
                                'version': snapshot?.appVersion ??
                                    OgLI18n.instance.t('common', 'unknown'),
                              }),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (surface != null)
                  _OgLUpdateTile(
                    surface: surface!,
                    currentVersion: snapshot?.appVersion ?? '',
                    openUrl: (String url) => _openUrl(context, url),
                  ),
                // 落盘路径 + 系统信息（与「检查更新」同一批：真实数据，非占位）。
                if (surface != null) _OgLSysInfoTile(surface: surface!),
                const SizedBox(height: OgLSpace.md),
                // ★ v29 P1（V1-01）：此处原本又套了一层
                //   `OgLReveal(delay: staggerOf(context, 1))` —— 整页 children 已经
                //   被 `OgLRevealList.of` 逐项包过一遍，同一个子树挂两层入场动画
                //   （外层 delay=错峰值、内层 delay=1 档）。
                //   截图里这块正好停在 opacity 0：概览卡明明占了 148dp 高度却一个
                //   像素都不画，读起来就是「版本号下面一大片空白」。
                //   去掉内层，只保留列表那一层错峰（一层动画 = 一次落位）。
                _overview(theme, snapshot),
                const SizedBox(height: OgLSpace.lg),
                // 分隔线统一 32dp 内缩，与下方其余分隔线一致（★ V1-02）。
                const Divider(
                    height: 1, indent: OgLSpace.lg, endIndent: OgLSpace.lg),
                Column(
                  children: <Widget>[
                    OgLMd3Row(
                      title: _t('developer'),
                      subtitle: OgLProjectInfo.mainDeveloper,
                      leading: const OgLTonalIcon(OgLIcons.personOutline),
                    ),
                    OgLMd3Row(
                      title: _t('repo'),
                      subtitle: OgLProjectInfo.repositoryUrl,
                      subtitleMaxLines: 2,
                      leading: const OgLTonalIcon(OgLIcons.openExternal),
                      // 整行可点：仓库地址是"想去看一眼"的东西，只能复制太别扭。
                      onTap: () =>
                          _openUrl(context, OgLProjectInfo.repositoryUrl),
                      trailing: IconButton(
                        icon: const Icon(OgLIcons.copy),
                        tooltip: _t('copyRepoUrl'),
                        onPressed: () => _copy(
                          context,
                          OgLProjectInfo.repositoryUrl,
                          _t('repoUrl'),
                        ),
                      ),
                    ),
                    OgLMd3Row(
                      title: _t('license'),
                      subtitle:
                          '${OgLProjectInfo.licenseId} · ${OgLProjectInfo.licenseName}\n${OgLI18n.instance.t('settings', 'licenseEntryHint')}',
                      subtitleMaxLines: 3,
                      leading: const OgLTonalIcon(OgLIcons.gavelOutlined),
                      // ★ v28.12：唯一有效文本是随包 LICENSE（含 NC 附录），
                      //   不再把用户送去 apache.org 看一份与项目实际许可不同的
                      //   原文 —— 点开即本地排版的全文页。
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (BuildContext context) =>
                              const OgLLicensePage(),
                        ),
                      ),
                      trailing: const Icon(
                        OgLIcons.chevronRight,
                        size: OgLIconSize.md,
                      ),
                    ),
                  ],
                ),
                const Divider(
                    height: 1, indent: OgLSpace.lg, endIndent: OgLSpace.lg),
                // 设置页另有「加星」入口，此处为赞助跳转（用户已拍板两个入口都保留）。
                OgLMd3Row(
                  title: OgLI18n.instance.t('settings', 'donateHeart'),
                  subtitleMaxLines: 2,
                  subtitle: OgLI18n.instance.t(
                    'settings',
                    'donateTileDesc',
                    args: <String, String>{'repo': OgLProjectInfo.repoFullName},
                  ),
                  // ★ v29 P2（V1-03）：赞助是**正向**动作，原本用实心红心 + error 音调
                  //   （M3 里 error = 错误/危险），既读成危险操作，也和同列三行的
                  //   outline 中性图标不齐。改 outline 心形 + primary 音调。
                  leading: const OgLTonalIcon(OgLIcons.favoriteOutline,
                      tone: OgLTone.primary),
                  trailing: const Icon(
                    OgLIcons.openExternal,
                    size: OgLIconSize.md,
                  ),
                  onTap: () => _openSponsor(context),
                ),
                const Divider(
                    height: 1, indent: OgLSpace.lg, endIndent: OgLSpace.lg),
                // ★ 真实内容（替代此前删掉的占位卡片）：致谢 / 协议说明 / 贡献者。
                //   依赖列表取自 project_info.dart 的 ogLDependencyLicenses()
                //   （设置页「开源许可」同一份事实源），不手写第二份。
                ..._creditsRows(theme),
                ..._licenseCareRows(context),
                ..._contributorsRows(),
                if (snapshot != null) ...<Widget>[
                  const SizedBox(height: OgLSpace.lg),
                  Text(
                    _t('bootDiagnostics'),
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: OgLSpace.sm),
                  _diagnosticTile(
                    title: _t('bootReport'),
                    subtitle: snapshot.bootSummary,
                    children: <Widget>[
                      for (final MapEntry<String, String> entry
                          in snapshot.moduleStates.entries)
                        _KeyValueRow(label: entry.key, value: entry.value),
                      _KeyValueRow(
                        label: _t('layerBridges'),
                        value: snapshot.bridges.join(', '),
                      ),
                      _KeyValueRow(
                        label: _t('services'),
                        value: _t('servicesCount', {
                          'count': snapshot.services.length,
                        }),
                      ),
                    ],
                  ),
                  _diagnosticTile(
                    title: _t('trustWarnings'),
                    subtitle: snapshot.trustWarnings.isEmpty
                        ? _t('trustOk')
                        : _t('trustCount', {
                            'count': snapshot.trustWarnings.length,
                          }),
                    children: <Widget>[
                      if (snapshot.trustWarnings.isEmpty)
                        OgLMd3Row(
                          title: _t('trustChainOk'),
                          leading: const Icon(OgLIcons.verifiedOutlined),
                        )
                      else
                        for (final Object warning in snapshot.trustWarnings)
                          OgLMd3Row(
                            title: warning.toString(),
                            leading: Icon(
                              OgLIcons.warningAmberRounded,
                              color: theme.colorScheme.error,
                            ),
                          ),
                    ],
                  ),
                  _diagnosticTile(
                    title: _t('dependencyGraph'),
                    subtitle: _t('dependencyGraphDesc'),
                    children: <Widget>[
                      SelectableText(
                        snapshot.moduleGraph,
                        style: const TextStyle(
                          fontFamily: kOglMonoFamily,
                          fontSize: OgLFont.monoSm,
                        ),
                      ),
                    ],
                  ),
                  _diagnosticTile(
                    title: _t('bootStages'),
                    subtitle: _t('stagesCount', {
                      'count': snapshot.stages.length,
                    }),
                    children: <Widget>[
                      for (final Object stage in snapshot.stages)
                        SelectableText(
                          stage.toString(),
                          style: const TextStyle(
                            fontFamily: kOglMonoFamily,
                            fontSize: OgLFont.monoSm,
                          ),
                        ),
                    ],
                  ),
                  if (runtimeGate != null && runtimeGate!.isNotEmpty)
                    _runtimeGateTile(),
                  _permissionSelfTestTile(theme),
                ],
                const SizedBox(height: OgLSpace.xl),
                Text(
                  _t('logsAndLicenseHint'),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: OgLSpace.xl),
              ]),
            ),
            // 语录 tab（top2）：内置语料，点击/重启换一条，完全离线。
            const _OgLQuoteTab(),
          ],
        ),
      ),
    );
  }

  // ── 真实内容三块：致谢 / 协议重要性 / 贡献者 ───────────────────────

  /// 致谢：按协议分组**直接平铺**。
  ///
  /// 旧实现把 18 个依赖全塞进一个 ExpansionTile，用户要先找到折叠头、
  /// 展开、再在长列表里滚动——交互与信息密度都差。这里按协议分成三组，
  /// 每组一个标题 + 若干行，与页面其它行同一套间距。
  List<Widget> _creditsRows(ThemeData theme) {
    final Map<String, List<OgLDependencyLicense>> byLicense =
        <String, List<OgLDependencyLicense>>{};
    for (final OgLDependencyLicense dep in ogLDependencyLicenses()) {
      byLicense
          .putIfAbsent(dep.license, () => <OgLDependencyLicense>[])
          .add(dep);
    }
    final List<Widget> rows = <Widget>[
      OgLSectionHeader(
        '${_t('credits')} · ${ogLDependencyLicenses().length}',
      ),
    ];
    for (final MapEntry<String, List<OgLDependencyLicense>> group
        in byLicense.entries) {
      rows.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(
            OgLSpace.lg,
            OgLSpace.md,
            OgLSpace.lg,
            OgLSpace.xxs,
          ),
          child: Text(
            '${_t('licenseSection')} · ${group.key}',
            style: theme.textTheme.labelMedium,
          ),
        ),
      );
      for (final OgLDependencyLicense dep in group.value) {
        rows.add(OgLMd3Row(title: dep.name, subtitle: dep.purpose));
        rows.add(const Divider(
            height: 1, indent: OgLSpace.lg, endIndent: OgLSpace.lg));
      }
      // 组尾不留分隔线（下组标题自带间距）：上一行刚 add 过，必有元素。
      rows.removeLast();
    }
    return rows;
  }

  /// 协议说明：平铺行，与致谢同一套间距。
  List<Widget> _licenseCareRows(BuildContext context) => <Widget>[
        OgLSectionHeader(_t('licenseCare')),
        OgLMd3Row(
          title: _t('licenseWhyApache'),
          leading: const Icon(OgLIcons.gavelOutlined),
        ),
        const Divider(height: 1, indent: OgLSpace.lg, endIndent: OgLSpace.lg),
        OgLMd3Row(
          title: _t('licenseWhyOthers'),
          leading: const Icon(OgLIcons.descriptionOutlined),
        ),
        const Divider(height: 1, indent: OgLSpace.lg, endIndent: OgLSpace.lg),
        OgLMd3Row(
          title: _t('licenseWhyNoCopyleft'),
          leading: const Icon(OgLIcons.verifiedOutlined),
        ),
        const Divider(height: 1, indent: OgLSpace.lg, endIndent: OgLSpace.lg),
        OgLMd3Row(
          title: _t('licenseWhyNoClaude'),
          leading: const Icon(OgLIcons.blockOutlined),
        ),
        const Divider(height: 1, indent: OgLSpace.lg, endIndent: OgLSpace.lg),
        OgLMd3Row(
          title: 'Ubuntu Mono · UFL 1.0',
          subtitle: _t('viewLicenses'),
          leading: const Icon(OgLIcons.fontDownloadOutlined),
          trailing: const Icon(OgLIcons.openExternal, size: OgLIconSize.md),
          onTap: () =>
              unawaited(_openUrl(context, 'https://design.ubuntu.com/font/')),
        ),
        const Divider(height: 1, indent: OgLSpace.lg, endIndent: OgLSpace.lg),
      ];

  /// 贡献者：平铺行（据 git 提交记录，如实列出）。
  List<Widget> _contributorsRows() => <Widget>[
        OgLSectionHeader(_t('contributors')),
        OgLMd3Row(
          title: OgLProjectInfo.mainDeveloper,
          subtitle: _t('developer'),
          leading: const Icon(OgLIcons.manageAccountsOutlined),
        ),
        const Divider(height: 1, indent: OgLSpace.lg, endIndent: OgLSpace.lg),
        OgLMd3Row(
          title: 'OGL Bot',
          subtitle: _t('contributorAutomation'),
          leading: const Icon(OgLIcons.smartToyOutlined),
        ),
        const Divider(height: 1, indent: OgLSpace.lg, endIndent: OgLSpace.lg),
        OgLMd3Row(
          title: 'yingo-server',
          subtitle: _t('contributorCommit'),
          leading: const Icon(OgLIcons.personOutline),
        ),
        const Divider(height: 1, indent: OgLSpace.lg, endIndent: OgLSpace.lg),
      ];

  /// 诊断折叠组：**零气泡**——直接用 ExpansionTile，不加 Card / margin。
  /// tilePadding 与页面 ListView 内边距一致，childrenPadding 同样用
  /// OgLSpace.lg，避免同页两种间距。
  Widget _diagnosticTile({
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) =>
      ExpansionTile(
        title: Text(title),
        subtitle: Text(subtitle),
        children: children,
      );

  /// 权限自检折叠组（**每次启动都实测**的结果，见 `OgLPermissionSelfTestReport.last`）。
  ///
  /// 在这里摊开是为了让「为什么日志写不进外部目录 / 为什么没有通知」有据可查：
  /// 用户与排查者看到的是**实测状态 + 事件码**，不是一句“可能没权限”。
  /// 运行时门禁快照（net/disk 两层 guard 的即时状态）。
  ///
  /// 告警已由 diagnostics → 通知中心实时触达；此处只是"关于页自检"的
  /// 静态快照（构建时取一次，不轮询），让技术人员能看到阈值与当前统计。
  Widget _runtimeGateTile() {
    final Map<String, Object?> gate = runtimeGate ?? const <String, Object?>{};
    return _diagnosticTile(
      title: _t('runtimeGates'),
      subtitle: gate.toString(),
      children: <Widget>[
        for (final MapEntry<String, Object?> layer in gate.entries)
          SelectableText(
            '${layer.key}: ${layer.value}',
            style: const TextStyle(
              fontFamily: kOglMonoFamily,
              fontSize: OgLFont.monoSm,
            ),
          ),
      ],
    );
  }

  Widget _permissionSelfTestTile(ThemeData theme) {
    final OgLPermissionSelfTestReport? last = OgLPermissionSelfTestReport.last;
    final String subtitle;
    if (last == null) {
      subtitle = OgLI18n.instance.t('shell', 'permSelfTestPending');
    } else if (last.allReady) {
      subtitle = OgLI18n.instance.t(
        'shell',
        'permSelfTestAllReady',
        args: <String, String>{
          'ready': '${last.readyCount}',
          'total': '${last.infos.length}',
          'ms': '${last.duration.inMilliseconds}',
        },
      );
    } else {
      subtitle = OgLI18n.instance.t(
        'shell',
        'permSelfTestProblems',
        args: <String, String>{'count': '${last.actionable.length}'},
      );
    }
    return _diagnosticTile(
      title: OgLI18n.instance.t('shell', 'permSelfTest'),
      subtitle: subtitle,
      children: <Widget>[
        if (last == null)
          OgLMd3Row(
            title: OgLI18n.instance.t('shell', 'permSelfTestPending'),
            leading: const Icon(OgLIcons.hourglassEmpty),
          )
        else ...<Widget>[
          _KeyValueRow(
            label: OgLI18n.instance.t('shell', 'permPlatform'),
            value: last.platform,
          ),
          for (final OgLPermissionInfo info in last.infos)
            OgLMd3Row(
              title: info.permission.name,
              subtitle: info.actionable
                  ? '${info.status.name} · '
                      '${OgLPermissionSelfTestReport.codeOf(info.permission)}'
                  : info.status.name,
              leading: Icon(
                info.actionable
                    ? OgLIcons.errorOutline
                    : (info.ready
                        ? OgLIcons.checkCircleOutline
                        : OgLIcons.helpOutline),
                color: info.actionable ? theme.colorScheme.error : null,
              ),
            ),
        ],
      ],
    );
  }
}

/// MD3 列表行（带可选行尾控件）。
///
/// 走 Material 3 [ListTile]：56/72dp、leading 40dp、bodyLarge/bodyMedium
/// 字阶；行尾控件（复制按钮 / 外链箭头）由 ListTile 的 trailing 承载。
/// 键值一行（左列标签、右列等宽值）。
class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: OgLSpace.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 120,
            child: Text(label, style: theme.textTheme.bodySmall),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: const TextStyle(
                fontFamily: kOglMonoFamily,
                fontSize: OgLFont.monoSm,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── 「检查更新」行：进入页面自动查一次（不打扰用户）──────────────────────

/// 检查更新入口。
class _OgLUpdateTile extends StatefulWidget {
  /// 创建。
  const _OgLUpdateTile({
    required this.surface,
    required this.currentVersion,
    required this.openUrl,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 当前版本号。
  final String currentVersion;

  /// 打开外链（失败兜底走 AboutPage 的既有实现）。
  final Future<void> Function(String url) openUrl;

  @override
  State<_OgLUpdateTile> createState() => _OgLUpdateTileState();
}

class _OgLUpdateTileState extends State<_OgLUpdateTile> {
  bool _checking = false;
  bool _done = false;
  OgLAppUpdateInfo? _info;

  /// 当前版本未知（空串 / 纯空白）：没法比较，不该显示成「检查失败」。
  bool get _versionUnknown => widget.currentVersion.trim().isEmpty;

  @override
  void initState() {
    super.initState();
    if (!_versionUnknown) {
      unawaited(_check());
    }
  }

  Future<void> _check() async {
    if (_checking || _versionUnknown) {
      return;
    }
    if (_done) {
      setState(() => _checking = true);
    } else {
      // 首次由 initState 触发：直接赋值（本帧随后就会 build）。
      _checking = true;
    }
    final OgLAppUpdateInfo? info = await ogLCheckForUpdate(
      widget.surface,
      widget.currentVersion,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _checking = false;
      _done = true;
      _info = info;
    });
  }

  String get _subtitle {
    if (_versionUnknown) {
      return _t('checkUpdateUnknownVersion');
    }
    if (_checking) {
      return _t('checkUpdateChecking');
    }
    final OgLAppUpdateInfo? info = _info;
    if (info == null) {
      return _t('checkUpdateFailed');
    }
    if (info.isNewer) {
      return _t(
          'updateAvailable', <String, Object?>{'version': info.latestVersion});
    }
    return _t('upToDate');
  }

  @override
  Widget build(BuildContext context) {
    final OgLAppUpdateInfo? info = _info;
    final bool newer =
        info != null && info.isNewer && info.releaseUrl.isNotEmpty;
    return OgLMd3Row(
      title: _t('checkUpdate'),
      subtitle: _subtitle,
      leading: OgLTonalIcon(
        newer ? OgLIcons.systemUpdateAlt : OgLIcons.update,
        tone: newer ? OgLTone.primary : OgLTone.neutral,
      ),
      subtitleMaxLines: 2,
      onTap: newer
          ? () => unawaited(widget.openUrl(info.releaseUrl))
          : (_versionUnknown ? null : _check),
      trailing: IconButton(
        icon: const Icon(OgLIcons.refresh),
        tooltip: _t('checkUpdate'),
        onPressed: (_checking || _versionUnknown) ? null : _check,
      ),
    );
  }
}

// ── 落盘路径 + 系统信息：进页面读一次（不轮询）──────────────────────────

/// 应用根路径 + 系统信息（设备 / 内存）；读不到一律显示 `-`。
class _OgLSysInfoTile extends StatefulWidget {
  /// 创建。
  const _OgLSysInfoTile({required this.surface});

  /// 表面桥。
  final SurfaceBridge surface;

  @override
  State<_OgLSysInfoTile> createState() => _OgLSysInfoTileState();
}

class _OgLSysInfoTileState extends State<_OgLSysInfoTile> {
  String _root = '-';
  String _platformLine = '-';
  String _memoryLine = '-';
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    String root = '-';
    String platform = '-';
    String memory = '-';
    try {
      root = await widget.surface.appRootPath();
    } catch (_) {
      // 读不到落盘路径：保留占位，不影响页面其它内容。
    }
    try {
      final snapshot = await widget.surface.domain.sysInfo.collect();
      platform = <String>[
        snapshot.device.platform,
        snapshot.device.osVersion,
        if ((snapshot.device.model ?? '').isNotEmpty) snapshot.device.model!,
      ].join(' · ');
      final int? totalKb = snapshot.memory.totalKb;
      final double? ratio = snapshot.memory.usedRatio;
      if (totalKb != null) {
        final double totalGb = totalKb / 1048576;
        memory = ratio == null
            ? '${totalGb.toStringAsFixed(1)} GB'
            : '${(totalGb * ratio).toStringAsFixed(1)} / '
                '${totalGb.toStringAsFixed(1)} GB';
      }
    } catch (_) {
      // 系统信息不可用（Web / 探测受限）：保持占位，如实展示。
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _root = root;
      _platformLine = platform;
      _memoryLine = memory;
      _loaded = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final String loading = OgLI18n.instance.t('common', 'loading');
    return Column(
      children: <Widget>[
        OgLMd3Row(
          title: OgLI18n.instance.t('shell', 'storageWhere'),
          subtitle: _loaded ? _root : loading,
          subtitleMaxLines: 2,
          leading: const OgLTonalIcon(OgLIcons.folderOutlined),
        ),
        OgLMd3Row(
          title: OgLI18n.instance.t('shell', 'permPlatform'),
          subtitle: _loaded ? _platformLine : loading,
          subtitleMaxLines: 2,
          leading: const OgLTonalIcon(OgLIcons.phoneAndroid),
        ),
        if (_memoryLine != '-')
          OgLMd3Row(
            title: _memoryLine,
            leading: const OgLTonalIcon(OgLIcons.speed),
          ),
      ],
    );
  }
}

// ── 语录 tab（top2）：内置语料，点击 / 重启换一条，完全离线 ────────────────

/// 语录页签。
class _OgLQuoteTab extends StatefulWidget {
  /// 创建。
  const _OgLQuoteTab();

  @override
  State<_OgLQuoteTab> createState() => _OgLQuoteTabState();
}

class _OgLQuoteTabState extends State<_OgLQuoteTab>
    with AutomaticKeepAliveClientMixin {
  OgLQuote? _quote;
  bool _loading = true;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    // 语料已加载过：本帧直接给出内容（不闪 spinner；此时尚未 build，
    // 直接赋值即可，不能在 initState 里 setState）。
    if (OgLQuoteService.cached != null) {
      _quote = OgLQuoteService.random();
      _loading = false;
      return;
    }
    unawaited(_load());
  }

  Future<void> _load() async {
    // 语料已加载过：直接给出内容（不闪 spinner）。
    // ★ 走 setState：重试按钮把 `_loading` 置真后调用本方法，若只赋值
    //   不通知，界面会永远停在 spinner 上。
    if (OgLQuoteService.cached != null) {
      setState(() {
        _quote = OgLQuoteService.random();
        _loading = false;
      });
      return;
    }
    try {
      await OgLQuoteService.load();
    } on Object {
      // 语料缺失/损坏：保持 _quote == null，界面显示不可用提示。
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _quote = OgLQuoteService.random();
      _loading = false;
    });
  }

  void _next() {
    final OgLQuote? next = OgLQuoteService.random(exclude: _quote);
    if (next == null) {
      return;
    }
    setState(() => _quote = next);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ThemeData theme = Theme.of(context);
    final OgLQuote? quote = _quote;
    // ★ 批5-A（AA-09）：语录 tab 的三态（载 / 不可用 / 有内容）此前各自
    //   `return`，状态之间是硬切。三态统一由同一个 `OgLSurfaceSwitch` 承接
    //   （它位于 TabBarView 的同一槽位，仅 child 的 key 随状态变 → 才触发
    //   一次切换动画）；档位 0 下组件自身退化为瞬时切换。
    if (_loading) {
      return const OgLSurfaceSwitch(
        child: KeyedSubtree(
          key: ValueKey<String>('quote-loading'),
          child: Center(child: OgLProgressRing()),
        ),
      );
    }
    if (quote == null) {
      return OgLSurfaceSwitch(
        child: KeyedSubtree(
          key: const ValueKey<String>('quote-unavailable'),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(_t('quoteUnavailable')),
                const SizedBox(height: OgLSpace.md),
                FilledButton.tonal(
                  onPressed: () {
                    setState(() => _loading = true);
                    unawaited(_load());
                  },
                  child: Text(_t('quoteHint')),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final String locale = OgLI18n.instance.locale;
    final String primary = quote.displayFor(locale);
    final String secondary = locale.startsWith('zh') ? quote.en : quote.zh;
    // 可滚动（长语录 / 大字号 / 横屏不溢出），内容不足时仍居中。
    return OgLSurfaceSwitch(
      child: KeyedSubtree(
        // 键只区分「有内容」这一态：换语录由卡片内的文本 switcher 承接
        // （整卡换键会让提示行/刷新钮跟着重播，没必要）。
        key: const ValueKey<String>('quote-content'),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints c) =>
              SingleChildScrollView(
            padding: const EdgeInsets.all(OgLSpace.lg),
            child: ConstrainedBox(
              // 矮屏 / 横屏下 `maxHeight - 2*lg` 可能为负（BoxConstraints 会断言），
              // 夹到 0 等价于「内容不足时不额外撑高」。
              constraints: BoxConstraints(
                minHeight: math.max(0.0, c.maxHeight - OgLSpace.lg * 2),
              ),
              child: Center(
                child: Material(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: OgLRadius.cMd,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    borderRadius: OgLRadius.cMd,
                    onTap: _next,
                    child: Padding(
                      padding: const EdgeInsets.all(OgLSpace.xl),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Icon(
                            OgLIcons.formatQuote,
                            size: OgLIconSize.avatar,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(height: OgLSpace.md),
                          // 用 Text 而非 SelectableText：后者自带的点击识别器会吃掉
                          // 点击，导致「点正文换一条」失效（列表页同一教训）。
                          //
                          // ★ 批5-A（AA-09）：「点一下换一条」此前直接换字。两段
                          //   文本合为一个键（= 本条语录的正文），换条才切换 ——
                          //   其余状态（提示行、刷新钮）不动，卡片不抖。
                          OgLSurfaceSwitch(
                            child: KeyedSubtree(
                              key: ValueKey<String>('quote-text-$primary'),
                              // 撑满可用宽度：AnimatedSwitcher 的 Stack 默认居中，
                              // 不撑满会把左对齐的正文挤到中间。
                              child: SizedBox(
                                width: double.infinity,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      primary,
                                      style: theme.textTheme.titleLarge,
                                    ),
                                    if (secondary.isNotEmpty &&
                                        secondary != primary) ...<Widget>[
                                      const SizedBox(height: OgLSpace.md),
                                      Text(
                                        secondary,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                          color: theme
                                              .colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: OgLSpace.lg),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  _t('quoteHint'),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(OgLIcons.refresh),
                                tooltip: _t('quoteHint'),
                                onPressed: _next,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 关于 / 语录 的 TabBar（实现 [PreferredSizeWidget]，可直接给 OgLAppBar.bottom）。
///
/// 用独立控件而不是 `Builder`：`bottom` 的类型是 `PreferredSizeWidget?`，
/// `Builder` 不是；而本控件自己的 build context 天然位于 DefaultTabController 之下。
class _AboutTabBar extends StatelessWidget implements PreferredSizeWidget {
  const _AboutTabBar();

  @override
  Size get preferredSize => const Size.fromHeight(kTextTabBarHeight);

  @override
  Widget build(BuildContext context) {
    return TabBar(
      controller: DefaultTabController.of(context),
      onTap: (int i) => _onAboutTabTap(context, i),
      tabs: <Widget>[
        Tab(text: _t('tabAbout')),
        Tab(text: _t('tabQuotes')),
      ],
    );
  }
}

/// 点击 tab 标签换页：与发现页同一套档位化时长 / 曲线。
void _onAboutTabTap(BuildContext context, int index) {
  final TabController controller = DefaultTabController.of(context);
  if (!OgLAnim.enabled(context)) {
    controller.index = index;
    return;
  }
  controller.animateTo(
    index,
    duration: OgLAnim.shellDuration(context),
    curve: OgLAnim.curve(context),
  );
}
