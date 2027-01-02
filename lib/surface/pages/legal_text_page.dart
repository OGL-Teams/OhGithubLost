/// L3 展示级 · 法律文本（**多语言对照查看**）。
///
/// ## 为什么单独开一页
/// 引导页那份是「重点 + 折叠全文」，面向**首次阅读**；这一页面向**查阅**：
/// 可以把全部可用语言的法律文本逐个调出来对照。
///
/// ## 为什么不切界面语言
/// `OgLI18n.load()` 会**替换当前语言**（影响整个界面）。这里要的是"只看某个
/// 语言的正文、界面语言不动"，所以直接读 `assets/i18n/<code>/…` 资源，
/// 不去碰 i18n 的全局状态。
///
/// ## 效力声明
/// 唯一具有法律效力的是随包分发的 LICENSE（Apache-2.0 全文 + No Claude 附录
/// NC-2.0 STRICT，英文原文）；译本仅供理解。这一条在页面顶部常驻显示。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/feedback/error_presenter.dart';
import '../controller/notice_center.dart';
import '../core/i18n/og_l_i18n.dart';
import '../core/i18n/og_l_language_names.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/async/skeleton.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';

/// 取 `settings` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'settings', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 法律文本查看页（可切换全部可用语言）。
class LegalTextPage extends StatefulWidget {
  /// 创建页面。
  const LegalTextPage({required this.surface, super.key});

  /// 表面桥（保留，便于后续按订阅状态决定是否高亮某段）。
  final SurfaceBridge surface;

  @override
  State<LegalTextPage> createState() => _LegalTextPageState();
}

class _LegalTextPageState extends State<LegalTextPage> {
  /// 当前查看的语言（默认 `zh` —— 效力以它为准）。
  String _locale = 'zh';
  String? _body;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load(_locale));
  }

  /// 直接读资源里的正文，**不改动界面语言**。
  Future<void> _load(String code) async {
    setState(() {
      _loading = true;
      _locale = code;
      _error = null;
    });
    String body = '';
    String? error;
    try {
      final String raw =
          await rootBundle.loadString('assets/i18n/$code/onboarding.json');
      final Object? json = jsonDecode(raw);
      if (json is Map) {
        body = '${json['onboardingLicenseBody'] ?? ''}';
      }
    } catch (e) {
      error = _t('actionFailed', {'error': ogLUserError(e)});
      body = '';
      OgLAppLog.instance.add(
        '法律文本',
        '读取 $code 失败：$e',
        severity: OgLNoticeSeverity.warning,
      );
    }
    if (!mounted || code != _locale) {
      // 过期响应：期间用户已切到别的语言，写回会让正文与所选语言不符。
      return;
    }
    setState(() {
      _body = body;
      _error = error;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: OgLAppBar(title: Text(_t('legalText'))),
      body: ListView(
        children: OgLRevealList.of(context, <Widget>[
          // ── 权威声明：唯一具法律效力的是随包 LICENSE 全文（含 NC 附录）──
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(
                OgLSpace.lg, OgLSpace.md, OgLSpace.lg, OgLSpace.xxs),
            padding: const EdgeInsets.all(OgLSpace.md),
            decoration: BoxDecoration(
              color: theme.colorScheme.errorContainer.withAlpha(28),
              borderRadius: OgLRadius.cMd,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(OgLIcons.gavel,
                    size: OgLIconSize.md, color: theme.colorScheme.error),
                const SizedBox(width: OgLSpace.sm),
                Expanded(
                  child: Text(
                    OgLI18n.instance
                        .t('onboarding', 'licenseAuthoritativeLine'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // ── 效力与译本：以英文原文为准 ──
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(
                OgLSpace.lg, OgLSpace.xxs, OgLSpace.lg, OgLSpace.sm),
            padding: const EdgeInsets.all(OgLSpace.md),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer.withAlpha(28),
              borderRadius: OgLRadius.cMd,
            ),
            child: Text(
              OgLI18n.instance.t('onboarding', 'licenseOfficialLine'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
          ),
          // ── 语言选择：列出**全部可用语言** ──
          Container(
            margin: const EdgeInsets.fromLTRB(
                OgLSpace.lg, OgLSpace.md, OgLSpace.lg, OgLSpace.xxs),
            padding: const EdgeInsets.symmetric(
              horizontal: OgLSpace.md,
              vertical: OgLSpace.xxs,
            ),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: OgLRadius.cMd,
            ),
            // ★ 窄屏 / 3.2× 大字号：标签与下拉纵向排布，避免横向挤压溢出。
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  _t('legalLanguages'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge,
                ),
                const SizedBox(height: OgLSpace.xxs),
                DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: _locale,
                    onChanged: (String? value) {
                      if (value != null && value != _locale) {
                        unawaited(_load(value));
                      }
                    },
                    items: <DropdownMenuItem<String>>[
                      for (final OgLLocale item in OgLI18n.locales)
                        DropdownMenuItem<String>(
                          value: item.code,
                          child: Text(
                            ogLLanguageOptionLabel(
                              code: item.code,
                              nativeLabel: item.label,
                              uiLocale: OgLI18n.instance.locale,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          // ★ 窄屏 + 3.2× 大字号：正文块不再用 Expanded（整页 ListView 可滚）。
          // ★ v30 批5-B（AB-26）：四态此前是裸 if 串联（骨架「啪」地变正文，
          //   换语言时整个正文区硬切）；改走档位化的 `OgLSurfaceSwitch`。
          _bodyPane(theme),
        ]),
      ),
    );
  }

  /// 正文区四态（错 / 骨架 / 空 / 正文）的状态切换（★ v30 批5-B · AB-26）。
  ///
  /// 「切换语言」= 本页的筛选/搜索词：key 含**语言 + 状态**两个维度 ⇒ 换语言
  /// 与换状态都会触发档位化的状态互换（`stateSwapDuration` + `settleCurve`，
  /// 档位 0 瞬时）。正文是"大体积内容"，正合 `OgLSurfaceSwitch` 的定位。
  Widget _bodyPane(ThemeData theme) {
    final String state;
    final Widget child;
    if (_error != null && !_loading) {
      state = 'error';
      child = OgLAsyncErrorPane(
        message: _error!,
        onRetry: () => _load(_locale),
      );
    } else if (_loading) {
      state = 'loading';
      // 批 1b：正文加载骨架化。
      child = const Align(
        alignment: Alignment.topCenter,
        child: OgLSkeletonParagraph(lines: 7),
      );
    } else if (_body == null || _body!.isEmpty) {
      state = 'empty';
      child = Padding(
        padding: const EdgeInsets.all(OgLSpace.xl),
        child: Text(
          _t('legalTextEmpty'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
      );
    } else {
      state = 'data';
      child = Padding(
        padding: const EdgeInsets.all(OgLSpace.lg),
        child: SelectableText(
          _body!,
          style: theme.textTheme.bodySmall?.copyWith(height: 1.6),
        ),
      );
    }
    return OgLSurfaceSwitch(
      child: KeyedSubtree(
        key: ValueKey<String>('legal-$_locale-$state'),
        child: child,
      ),
    );
  }
}
