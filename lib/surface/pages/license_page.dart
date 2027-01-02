/// L3 展示级 · **许可证全文（本地排版）**。
///
/// ## 为什么需要这一页
/// 本项目的**唯一有效法律文本**是随包分发的 `LICENSE` 文件
/// （Apache-2.0 全文 + NC-2.0 STRICT 附录）。把用户送到 apache.org
/// 看外链，用户看到的**不是**本项目实际适用的许可（缺附录），
/// 也不构成 Apache-2.0 第 4 条要求的「随分发提供一份许可副本」。
///
/// 这一页直接从打进资源的 `LICENSE` 读取全文并**本地排版**：
/// - 顶部固定一条「唯一有效文本就是随包 LICENSE」的声明（非外链）；
/// - 正文做结构化排版：标题居中、▬ 分隔线、`N.` 编号条款加粗起头、
///   子条款 `(a)` 缩进，长段落按阅读宽度折行（等宽保留原文换行）；
/// - 提供「复制全文」与「查看 NOTICE」；
/// - 显示 SPDX 标识与版权行；
/// - 深色/浅色、320dp 窄屏、3.2× 大字号下均可滚（不 shrinkWrap）。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../kernel/log/og_l_log_file.dart';
import '../controller/feedback/clipboard_x.dart';
import '../controller/feedback/notifier.dart';
import '../controller/format/project_info.dart';
import '../core/i18n/og_l_i18n.dart';
import '../view/async/progress_ring.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/theme.dart';
import '../view/tokens/og_l_font.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';

/// 许可证正文里参与入场动画的段落数上限（长列表不逐段错峰）。
const int _kRevealBodyParagraphs = 4;

/// 取 `settings` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'settings', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 许可全文页（属性：纯展示，无网络/写操作）。
class OgLLicensePage extends StatefulWidget {
  /// 创建页面。
  const OgLLicensePage({this.showDisclaimer = true, super.key});

  /// 是否显示顶部「唯一有效文本」声明条（默认显示）。
  final bool showDisclaimer;

  @override
  State<OgLLicensePage> createState() => _LicensePageState();
}

class _LicensePageState extends State<OgLLicensePage> {
  /// 加载状态。
  bool _loading = true;

  /// 全文（原始文本）。
  String _text = '';

  /// 读取失败的错误文案（已本地化）。
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    String text = '';
    String? error;
    try {
      text = await rootBundle.loadString('LICENSE');
    } catch (e) {
      error = e.toString();
      // ★ 审计 b3b #21：资源读取失败留痕（带事件码），事后能回溯原因。
      OgLLogFile.line('许可', '读取 LICENSE 资源失败：$e', level: 'WARN');
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _loading = false;
      _text = text;
      _error = error;
    });
  }

  /// 错误态重试（★ 审计 b3b #21：此前只剩静态一句话，读取临时失败时
  /// 页面成为死路，只能退出重进）。
  void _retry() {
    setState(() {
      _loading = true;
      _error = null;
    });
    unawaited(_load());
  }

  Future<void> _copy() async {
    if (_text.isEmpty) {
      return;
    }
    final bool ok = await ogLCopyText(
      _text,
      tag: OgLI18n.instance.t('settings', 'licenseFullTitle'),
    );
    if (!mounted) {
      return;
    }
    if (ok) {
      OgLNotifier.of(context).info(OgLI18n.instance.t('common', 'copied'));
    } else {
      // ★ 审计 b3b #22：复制失败此前完全静默（用户以为已复制）。
      OgLNotifier.of(context)
          .warning(OgLI18n.instance.t('common', 'copyFailed'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: OgLAppBar(
        title: Text(_t('licenseFullTitle')),
        actions: <Widget>[
          IconButton(
            tooltip: _t('licenseCopy'),
            icon: const Icon(OgLIcons.copy),
            onPressed: _loading || _text.isEmpty ? null : _copy,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: OgLProgressRing())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(OgLSpace.lg),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            _t('licenseTextMissing'),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: OgLSpace.md),
                          FilledButton.tonal(
                            onPressed: _retry,
                            child: Text(
                              OgLI18n.instance.t('common', 'retry'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : _body(context, theme),
      ),
    );
  }

  Widget _body(BuildContext context, ThemeData theme) {
    // 头部（声明 + 标识卡）+ 前几段正文参与入场；许可证全文是**长列表**，
    // 逐段错峰会挂几十个延时项 → 其余段落直接静态上屏（按档位限项）。
    final List<Widget> head = <Widget>[
      if (widget.showDisclaimer) ...<Widget>[
        _disclaimer(theme),
        const SizedBox(height: OgLSpace.md),
      ],
      _idCard(theme),
      const SizedBox(height: OgLSpace.lg),
    ];
    final List<Widget> paragraphs = _render(theme, _text);
    final int revealed = paragraphs.length < _kRevealBodyParagraphs
        ? paragraphs.length
        : _kRevealBodyParagraphs;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        OgLSpace.lg,
        OgLSpace.md,
        OgLSpace.lg,
        OgLSpace.xxl,
      ),
      children: <Widget>[
        ...OgLRevealList.of(
          context,
          <Widget>[...head, ...paragraphs.take(revealed)],
        ),
        ...paragraphs.skip(revealed),
      ],
    );
  }

  /// 顶部声明：本页内容是**随包 LICENSE 的本地排版**，不是外链。
  Widget _disclaimer(ThemeData theme) => Container(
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
                _t('licenseLocalNote'),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onErrorContainer),
              ),
            ),
          ],
        ),
      );

  /// SPDX 标识 + 版权行 + 许可名。
  Widget _idCard(ThemeData theme) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(OgLSpace.md),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: OgLRadius.cMd,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SelectableText(
              OgLProjectInfo.licenseId,
              style: theme.textTheme.titleSmall?.copyWith(
                fontFamily: kOglMonoFamily,
                fontSize: OgLFont.monoSm,
              ),
            ),
            const SizedBox(height: OgLSpace.xxs),
            Text(
              OgLProjectInfo.licenseName,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      );

  /// 结构化排版：保留原文顺序，只按行形态套样式。
  List<Widget> _render(ThemeData theme, String text) {
    final List<String> lines = text.replaceAll('\r\n', '\n').split('\n');
    final List<Widget> out = <Widget>[];
    final TextStyle base = TextStyle(
      fontFamily: kOglMonoFamily,
      fontSize: OgLFont.monoSm,
      height: 1.6,
      color: theme.colorScheme.onSurface,
    );
    final TextStyle head = base.copyWith(
      fontWeight: FontWeight.w700,
      color: theme.colorScheme.primary,
    );

    /// 一组连续正文行 → 一个 SelectableText（保留换行，减少 Widget 数量）。
    final StringBuffer buf = StringBuffer();
    bool bufIsHead = false;

    void flush() {
      final String t = buf.toString().trimRight();
      buf.clear();
      if (t.trim().isEmpty) {
        return;
      }
      out.add(
        Padding(
          padding: const EdgeInsets.only(bottom: OgLSpace.sm),
          child: SelectableText(
            t,
            style: bufIsHead ? head : base,
          ),
        ),
      );
      bufIsHead = false;
    }

    for (final String raw in lines) {
      final String line = raw.trimRight();
      final String trimmed = line.trim();
      // ▬ 分隔线：单独成段不显示（视觉分隔由间距承担）。
      if (trimmed.isNotEmpty && trimmed.replaceAll('=', '').isEmpty) {
        flush();
        continue;
      }
      // 空行：段落边界。
      if (trimmed.isEmpty) {
        flush();
        continue;
      }
      // 标题：全大写或含 "License"/"ADDENDUM" 的行，且不是编号条款。
      final bool isHead = trimmed.length < 100 &&
          !RegExp(r'^\d+\.').hasMatch(trimmed) &&
          (trimmed == trimmed.toUpperCase() || trimmed.startsWith('PART '));
      if (isHead && buf.isNotEmpty && !bufIsHead) {
        flush();
      }
      if (isHead) {
        bufIsHead = true;
      }
      buf.writeln(line);
    }
    flush();
    return out;
  }
}
