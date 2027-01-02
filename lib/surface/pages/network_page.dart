/// L3 展示级 · **网络设置**（独立页面）。
///
/// 从设置页抽出来：网络相关项（DNS / 下载并发 / Release 加速通道）
/// **不再是一个"可折叠分组"**，而是一整页 —— 层级清楚、不再需要展开。
///
/// 分节内容由设置页以闭包传入（复用同一套逻辑与文案），本页只负责"壳"：
/// `AppBar` + 常驻状态摘要 + 网络体检（DNS 缓存 / 最近解析通道 / 传输统计 /
/// 一键自检）+ 滚动 + 档位化入场动画。
///
/// ## 首屏摘要（批 1 · A 席 P0-2）
/// 网络状态摘要 + 两个关键开关（DNS / 下载并发）在首帧即可见，
/// 不等待 builder 产出；设置未加载时只局部显示骨架，不再整屏白。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/notifier.dart';
import '../core/i18n/og_l_i18n.dart';
import '../settings.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/async/progress_ring.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/theme.dart';
import '../view/tokens/og_l_font.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/rows/og_l_list.dart';

/// 取 `settings` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'settings',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 网络设置页。
class NetworkSettingsPage extends StatefulWidget {
  /// 创建页面。
  const NetworkSettingsPage({
    required this.surface,
    required this.builder,
    super.key,
  });

  /// 表面桥（与设置页同一个）。
  final SurfaceBridge surface;

  /// 由设置页提供的网络分节（保证逻辑 / 文案只有一份）。
  final Widget Function(BuildContext context, OgLSettings value) builder;

  @override
  State<NetworkSettingsPage> createState() => _NetworkSettingsPageState();
}

class _NetworkSettingsPageState extends State<NetworkSettingsPage> {
  /// 自检进行中。
  bool _testing = false;

  /// 最近一次自检报告（`null` = 尚未运行；失败时存失败文案）。
  String? _report;

  /// 清空 DNS 缓存并刷新诊断快照。
  void _clearDnsCache() {
    widget.surface.netSettings.clearDnsCache();
    if (mounted) {
      setState(() {});
      OgLNotifier.of(context).info(_t('netDiagCacheCleared'));
    }
  }

  /// 运行网络自检（DNS → TCP → TLS → HTTPS 全链路）。
  Future<void> _runSelfTest() async {
    if (_testing) {
      return;
    }
    // ★ v30 批5-B（AB-24）：自检开始**不再清空旧报告** —— 此前
    //   `_report = null` 让报告区先消失、新报告再出现（数据 → 空 → 数据
    //   的闪回，§5.1 明令禁止）。旧报告留着，等新报告回来再替换（有过渡）。
    setState(() => _testing = true);
    try {
      final String report =
          await widget.surface.netSettings.runNetworkSelfTest();
      if (mounted) {
        setState(() => _report = report);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _report = _t('netDiagFailed', {
              'error': ogLUserError(
                error,
                area: '网络', // i18n-allow: 日志区域名
                action: '网络自检', // i18n-allow: 日志动作名
              ),
            }));
      }
    } finally {
      if (mounted) {
        setState(() => _testing = false);
      }
    }
  }

  /// 解析方式的人类可读文案（与摘要同一口径）。
  String _dnsModeText(OgLSettings value) {
    if (value.dnsMode != 'custom') {
      return OgLI18n.instance.t('common', 'systemResolve');
    }
    final bool isCustomServer =
        value.dnsServerId == 'custom' || value.dnsServerId.isEmpty;
    if (isCustomServer) {
      return value.dnsCustomIp.isEmpty ? _t('dnsCustom') : value.dnsCustomIp;
    }
    return widget.surface.dnsServerChoices[value.dnsServerId] ??
        value.dnsServerId;
  }

  /// 最近解析通道 → 可读文案。
  String _viaText(Object? via) {
    if (via == null || '$via'.isEmpty) {
      return _t('netDiagNone');
    }
    final String s = '$via';
    // 底座实际值是服务器 id（如 alidns / custom），回退为 system(fallback)；
    // 早期代码只认 doh*/udp* 前缀导致恒显示裸 id。
    if (s == 'system(fallback)') {
      return OgLI18n.instance.t('common', 'systemResolve');
    }
    if (s.startsWith('doh')) {
      return 'DoH';
    }
    if (s.startsWith('udp')) {
      return 'UDP';
    }
    if (s.startsWith('system')) {
      return OgLI18n.instance.t('common', 'systemResolve');
    }
    if (s == 'custom') {
      return _t('dnsCustom');
    }
    final String? name = widget.surface.dnsServerChoices[s];
    if (name != null && name.isNotEmpty) {
      return name;
    }
    return s;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: OgLAppBar(title: Text(_t('network'))),
      body: ListenableBuilder(
        listenable: widget.surface.settings,
        builder: (BuildContext context, Widget? _) => ListView(
          padding: OgLSpace.pageHorizontal,
          // 本页会被 settings 变化触发重建（拨开关）：`OgLReveal` 的 State 按
          // 位置复用，重建不会重播入场（结构恒定 —— 下面每个槽位都常在）。
          children: OgLRevealList.of(context, <Widget>[
            const SizedBox(height: OgLSpace.md),
            // 常驻摘要：首帧即给出当前网络状态（不再重复 AppBar 标题）。
            _summaryTile(context),
            const SizedBox(height: OgLSpace.md),
            _diagnosticsCard(context),
            const SizedBox(height: OgLSpace.md),
            if (!widget.surface.settings.isLoaded)
              Padding(
                padding: const EdgeInsets.only(top: OgLSpace.lg),
                child: OgLAsyncSkeleton(
                  rows: 3,
                  showLeading: true,
                  // 父级 ListView 已给页级左右留白，这里只留顶边距，避免 32 双缩进。
                  padding: EdgeInsets.zero,
                ),
              )
            else
              widget.builder(context, widget.surface.settings.settings),
            const SizedBox(height: OgLSpace.xl),
          ]),
        ),
      ),
    );
  }

  /// 网络状态摘要：解析方式 + 下载并发（只读，值来自 settings 默认值或已加载值）。
  Widget _summaryTile(BuildContext context) {
    final OgLSettings value = widget.surface.settings.settings;
    // ★ 5批B P1-1：摘要必须本地化（dnsSummary 是 base 层硬编码中文）。
    final String dns = _dnsModeText(value);
    final ThemeData theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(OgLSpace.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: OgLRadius.cMd,
      ),
      child: Row(
        children: <Widget>[
          const OgLTonalIcon(OgLIcons.publicOutlined, tone: OgLTone.primary),
          const SizedBox(width: OgLSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(_t('dnsMode'), style: theme.textTheme.bodyLarge),
                const SizedBox(height: OgLSpace.xxs),
                Text(
                  dns,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: OgLSpace.sm),
          Text(
            _t('connectionsCount', {'count': value.downloadConnections}),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  /// 网络体检：DNS 策略 / 最近解析通道 / 缓存 / 传输统计 / 一键自检。
  Widget _diagnosticsCard(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Map<String, Object?> diag =
        widget.surface.netSettings.networkDiagnostics;
    final bool attached = diag['dnsAttached'] == true;
    final int cacheEntries = (diag['cacheEntries'] as int?) ?? 0;
    final int requests = (diag['requests'] as int?) ?? 0;
    final int failures = (diag['failures'] as int?) ?? 0;
    final int retries = (diag['retries'] as int?) ?? 0;
    final num avgMs = (diag['avgLatencyMs'] as num?) ?? 0;
    final bool degraded = diag['guardDegraded'] == true;
    final String viaText = _viaText(diag['lastVia']);
    final String statsLine = _t('netDiagStatsLine', {
      'req': requests,
      'fail': failures,
      'retry': retries,
      'ms': avgMs.toStringAsFixed(avgMs >= 100 ? 0 : 1),
    });
    final String modeText = attached
        ? (diag['dnsMode'] == 'custom'
            ? _t('dnsCustom')
            : OgLI18n.instance.t('common', 'systemResolve'))
        : OgLI18n.instance.t('common', 'systemResolve');

    return Container(
      padding: const EdgeInsets.all(OgLSpace.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: OgLRadius.cMd,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const OgLTonalIcon(OgLIcons.speed, tone: OgLTone.primary),
              const SizedBox(width: OgLSpace.md),
              Expanded(
                child: Text(
                  _t('netDiagTitle'),
                  style: theme.textTheme.titleSmall,
                ),
              ),
              // ★ 窄屏 / 3.2× 大字号：状态徽标可缩放，不把标题行撑爆。
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  // ★ v30 批5-B（AB-25）：体检徽标底色与文案此前随降级状态
                  //   硬换；底色走 `AnimatedContainer`、文案淡入（档位 0 瞬时）。
                  child: AnimatedContainer(
                    duration: OgLAnim.fast(context),
                    curve: OgLAnim.curve(context),
                    padding: const EdgeInsets.symmetric(
                      horizontal: OgLSpace.sm,
                      vertical: OgLSpace.xxs,
                    ),
                    decoration: BoxDecoration(
                      color: degraded
                          ? theme.colorScheme.errorContainer
                          : theme.colorScheme.secondaryContainer,
                      borderRadius: OgLRadius.cXs,
                    ),
                    child: AnimatedSwitcher(
                      duration: OgLAnim.fast(context),
                      switchInCurve: OgLAnim.curve(context),
                      switchOutCurve: OgLAnim.curve(context),
                      child: Text(
                        degraded ? _t('netDiagDegraded') : _t('netDiagNormal'),
                        key: ValueKey<bool>(degraded),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: degraded
                              ? theme.colorScheme.onErrorContainer
                              : theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: OgLSpace.md),
          _diagRow(theme, _t('dnsMode'), modeText),
          _diagRow(theme, _t('netDiagVia'), viaText),
          _diagRow(
            theme,
            _t('netDiagCache'),
            _t('netDiagCount', {'count': cacheEntries}),
          ),
          _diagRow(theme, _t('netDiagRequests'), statsLine),
          const SizedBox(height: OgLSpace.sm),
          Wrap(
            spacing: OgLSpace.sm,
            runSpacing: OgLSpace.sm,
            children: <Widget>[
              OutlinedButton.icon(
                onPressed: _clearDnsCache,
                icon:
                    const Icon(OgLIcons.cleaningServices, size: OgLIconSize.sm),
                label: Text(_t('netDiagClearCache')),
              ),
              FilledButton.tonalIcon(
                onPressed: _testing ? null : () => unawaited(_runSelfTest()),
                // ★ v30 批5-B（AB-24）：图标此前在「进度环 ↔ 刷新图标」之间硬换。
                icon: AnimatedSwitcher(
                  duration: OgLAnim.fast(context),
                  switchInCurve: OgLAnim.curve(context),
                  switchOutCurve: OgLAnim.curve(context),
                  child: _testing
                      ? const SizedBox(
                          key: ValueKey<String>('diag-testing'),
                          width: OgLIconSize.sm,
                          height: OgLIconSize.sm,
                          child: OgLProgressRing(strokeWidth: 2),
                        )
                      : const Icon(
                          OgLIcons.refresh,
                          key: ValueKey<String>('diag-idle'),
                          size: OgLIconSize.sm,
                        ),
                ),
                label: Text(_t('netDiagRun')),
              ),
            ],
          ),
          // ★ v30 批5-B（AB-24）：报告块此前是 `if (_report != null)` 硬插
          //   （出现 / 消失时下方内容硬跳）。改为**固定槽位 + 过渡**：
          //   槽外 `AnimatedSize` 平滑长高，槽内按报告内容 key 淡入淡出
          //   （档位 0 瞬时）。
          AnimatedSize(
            duration: OgLAnim.medium(context),
            curve: OgLAnim.curve(context),
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: OgLAnim.fast(context),
              switchInCurve: OgLAnim.curve(context),
              switchOutCurve: OgLAnim.curve(context),
              layoutBuilder: (Widget? current, List<Widget> previous) => Stack(
                alignment: Alignment.topCenter,
                children: <Widget>[
                  ...previous,
                  if (current != null) current,
                ],
              ),
              child: _report == null
                  ? const SizedBox(
                      key: ValueKey<String>('report-none'),
                      width: double.infinity,
                    )
                  : Column(
                      key: ValueKey<String>('report-$_report'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const SizedBox(height: OgLSpace.md),
                        Text(
                          _t('netDiagReport'),
                          style: theme.textTheme.labelLarge,
                        ),
                        const SizedBox(height: OgLSpace.xxs),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(OgLSpace.md),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest,
                            borderRadius: OgLRadius.cSm,
                          ),
                          child: SelectableText(
                            _report!,
                            style: const TextStyle(
                              fontFamily: kOglMonoFamily,
                              fontSize: OgLFont.monoSm,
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
  }

  Widget _diagRow(ThemeData theme, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: OgLSpace.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
