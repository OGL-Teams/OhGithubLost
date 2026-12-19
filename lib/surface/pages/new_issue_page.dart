/// L3 展示级 · 新建议题（表单）。
///
/// - 标题必填；正文可选（Markdown）；
/// - 成功后 `pop(true)`，由上一页决定如何刷新。
library;

import 'package:flutter/material.dart';

import '../controller/error_presenter.dart';
import '../controller/notice_center.dart';
import '../controller/overlays.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/og_l_app_bar.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/og_l_form_error.dart';
import '../view/widgets/og_l_form_padding.dart';

/// 取 `new_issue_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'new_issue_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 正文字符上限（与 issue_page 的评论上限同量级；本地先拦，避免超大请求）。
const int _kMaxBodyChars = 60000;

/// 标题字符上限（GitHub API 限制 256）。
const int _kMaxTitleChars = 256;

/// 新建议题页。
class NewIssuePage extends StatefulWidget {
  /// 创建页面。
  const NewIssuePage({
    required this.surface,
    required this.fullName,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 仓库全名（`owner/repo`）。
  final String fullName;

  @override
  State<NewIssuePage> createState() => _NewIssuePageState();
}

class _NewIssuePageState extends State<NewIssuePage> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _body = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _titleError;
  String? _bodyError;

  /// 初始值（用于「返回时是否确认」的脏检查）。
  late final String _initialTitle = _title.text;
  late final String _initialBody = _body.text;

  /// 表单是否已输入内容。
  bool get _dirty => _title.text != _initialTitle || _body.text != _initialBody;

  /// 返回前的「放弃确认」（复用 `code_editor_page` 分片的既有文案，语义一致）。
  Future<bool?> _confirmDiscard() => ogLConfirmDiscardChanges(context);

  /// 任一字段变化 → 重建：`PopScope` 的 `canPop` 依赖文本内容，
  /// 否则输入后返回键仍按「未修改」直接放行（静默丢失输入）。
  /// 同时就地清理该字段的错误提示：用户开始修改后不再显示过期错误。
  void _onFieldChanged() {
    if (!mounted) {
      return;
    }
    setState(() {
      if (_title.text.trim().isNotEmpty) {
        _titleError = null;
      }
      if (_body.text.trim().length <= _kMaxBodyChars) {
        _bodyError = null;
      }
      if (_title.text.trim().length <= _kMaxTitleChars) {
        _titleError = null;
      }
      // 字段改动后旧提交错误不再成立，一并清除。
      _error = null;
    });
  }

  @override
  void initState() {
    super.initState();
    _title.addListener(_onFieldChanged);
    _body.addListener(_onFieldChanged);
  }

  @override
  void dispose() {
    _title.removeListener(_onFieldChanged);
    _body.removeListener(_onFieldChanged);
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) {
      return;
    }
    final String title = _title.text.trim();
    final String body = _body.text.trim();
    // 本地先校验，错误直接落在对应字段下方（不弹 toast，滚动后仍可见）。
    final String? titleError = title.isEmpty
        ? _t('titleRequired')
        : title.length > _kMaxTitleChars
            ? _t('titleTooLong', {
                'length': title.length,
                'max': _kMaxTitleChars,
              })
            : null;
    final String? bodyError = body.length > _kMaxBodyChars
        ? _t('bodyTooLong', {'length': body.length, 'max': _kMaxBodyChars})
        : null;
    if (titleError != null || bodyError != null) {
      setState(() {
        _titleError = titleError;
        _bodyError = bodyError;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _titleError = null;
      _bodyError = null;
    });
    try {
      await widget.surface.domain.api.createIssue(
        widget.fullName,
        title: title,
        body: body.isEmpty ? null : body,
      );
      OgLAppLog.instance.result('议题', _t('created'), title);
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(true);
    } catch (error) {
      OgLAppLog.instance.add(
        '议题',
        _t('createFailed', {'error': ogLUserError(error)}),
        severity: OgLNoticeSeverity.critical,
      );
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _t('createFailed', {'error': ogLUserError(error)});
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // 返回时若表单已输入内容，先确认再离开 —— 不允许静默丢弃。
      // 提交中也禁止返回：请求已发出，放行「放弃」会让用户以为取消成功、实则已建单。
      canPop: !_dirty && !_busy,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop || _busy) {
          return;
        }
        final bool? leave = await _confirmDiscard();
        if (leave == true && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: OgLAppBar(title: Text(_t('title'))),
        body: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            // 横屏（矮窗）下把正文框收窄到 4 行，让底部提交按钮完整进入首屏；
            // 竖屏保持 8 行。按可用高度而非平台判定（MD3 窗口尺寸类精神）。
            final int bodyLines = constraints.maxHeight < 500 ? 4 : 8;
            return ListView(
              padding: ogLFormPadding(context),
              children: <Widget>[
                TextField(
                  controller: _title,
                  autofocus: true,
                  enabled: !_busy,
                  decoration: InputDecoration(
                    labelText: _t('titleLabel'),
                    helperText: _t('titleHelper'),
                    errorText: _titleError,
                    prefixIcon: const Icon(Icons.title),
                  ),
                ),
                const SizedBox(height: OgLSpace.md),
                TextField(
                  controller: _body,
                  enabled: !_busy,
                  minLines: bodyLines,
                  maxLines: bodyLines + 4,
                  decoration: InputDecoration(
                    labelText: _t('bodyLabel'),
                    helperText: _t('bodyHelper'),
                    errorText: _bodyError,
                    alignLabelWithHint: true,
                    prefixIcon: const Icon(Icons.notes),
                  ),
                ),
                if (_error != null) ...<Widget>[
                  const SizedBox(height: OgLSpace.md),
                  OgLFormErrorCard(_error!),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _busy ? null : _submit,
                      icon: const Icon(OgLIcons.refresh),
                      label: Text(_t('retry')),
                    ),
                  ),
                ],
                const SizedBox(height: OgLSpace.lg),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            SizedBox(
                              width: OgLIconSize.sm,
                              height: OgLIconSize.sm,
                              child: OgLInlineSpinner(),
                            ),
                            const SizedBox(width: OgLSpace.xxs),
                            Text(_t('submitting')),
                          ],
                        )
                      : Text(_t('submit')),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
