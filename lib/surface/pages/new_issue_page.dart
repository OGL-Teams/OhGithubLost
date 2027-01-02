/// L3 展示级 · 新建议题（表单）。
///
/// - 标题必填；正文可选（Markdown）；
/// - 成功后 `pop(true)`，由上一页决定如何刷新。
///
/// ★ v28（PageKit 迁移）：表单状态改用 [FormController]，页面壳改用
///   [OgLPageScaffold]；字段错误（必填/超长）与服务端提交错误都由 StateKit 统一承载。
library;

import 'package:flutter/material.dart';

import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/overlays.dart';
import '../controller/notice_center.dart';
import '../controller/state/form_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/page_kit.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/forms/og_l_form_error.dart';
import '../view/widgets/forms/og_l_form_padding.dart';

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

/// 表单值（record 自带结构相等，供脏检查）。
typedef _IssueForm = ({String title, String body});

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

  late final FormController<_IssueForm> _form = FormController<_IssueForm>(
    initial: (title: '', body: ''),
    validators: <String, String? Function(_IssueForm)>{
      'title': (_IssueForm v) {
        final String t = v.title.trim();
        if (t.isEmpty) {
          return _t('titleRequired');
        }
        if (t.length > _kMaxTitleChars) {
          return _t('titleTooLong', <String, Object?>{
            'length': t.length,
            'max': _kMaxTitleChars,
          });
        }
        return null;
      },
      'body': (_IssueForm v) => v.body.trim().length > _kMaxBodyChars
          ? _t('bodyTooLong', <String, Object?>{
              'length': v.body.trim().length,
              'max': _kMaxBodyChars,
            })
          : null,
    },
    onSubmit: _onSubmit,
  );

  /// 返回前的「放弃确认」（复用 `code_editor_page` 分片的既有文案，语义一致）。
  Future<bool?> _confirmDiscard() => ogLConfirmDiscardChanges(context);

  /// 文本控件 → 表单控制器；用户开始修改后清除该字段的过期错误。
  void _onFieldChanged() {
    _form.update((title: _title.text, body: _body.text));
    if (_form.fieldErrors['title'] != null &&
        _title.text.trim().isNotEmpty &&
        _title.text.trim().length <= _kMaxTitleChars) {
      _form.clearFieldError('title');
    }
    if (_form.fieldErrors['body'] != null &&
        _body.text.trim().length <= _kMaxBodyChars) {
      _form.clearFieldError('body');
    }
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
    _form.dispose();
    super.dispose();
  }

  /// 提交回调（本地校验通过后由 [FormController] 调用）。
  Future<FormSubmitResult> _onSubmit(_IssueForm v) async {
    final String title = v.title.trim();
    final String body = v.body.trim();
    try {
      await widget.surface.domain.api.createIssue(
        widget.fullName,
        title: title,
        body: body.isEmpty ? null : body,
      );
      OgLAppLog.instance.result('议题', _t('created'), title);
      return const FormSubmitOk();
    } on Object catch (error) {
      final String message =
          _t('createFailed', <String, Object?>{'error': ogLUserError(error)});
      OgLAppLog.instance.add(
        '议题',
        message,
        severity: OgLNoticeSeverity.critical,
      );
      return FormSubmitRejected(message);
    }
  }

  /// 提交按钮 → 成功即返回上一页（`pop(true)`）。
  Future<void> _submit() async {
    final FormSubmitResult? result = await _form.submitForResult();
    if (!mounted) {
      return;
    }
    if (result is FormSubmitOk) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _form,
      builder: (BuildContext context, Widget? _) {
        final bool busy = _form.busy;
        return PopScope(
          // 返回时若表单已输入内容，先确认再离开 —— 不允许静默丢弃。
          // 提交中也禁止返回：请求已发出，放行「放弃」会让用户以为取消成功、实则已建单。
          canPop: !_form.dirty && !busy,
          onPopInvokedWithResult: (bool didPop, Object? result) async {
            if (didPop || busy) {
              return;
            }
            final bool? leave = await _confirmDiscard();
            if (leave == true && context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: OgLPageScaffold(
            appBar: OgLAppBar(title: Text(_t('title'))),
            body: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                // 横屏（矮窗）下把正文框收窄到 4 行，让底部提交按钮完整进入首屏；
                // 竖屏保持 8 行。按可用高度而非平台判定（MD3 窗口尺寸类精神）。
                final int bodyLines = constraints.maxHeight < 500 ? 4 : 8;
                return ListView(
                  padding: ogLFormPadding(context),
                  children: OgLRevealList.of(context, <Widget>[
                    OgLFormSection(
                      controller: _form,
                      showSubmit: false,
                      children: <Widget>[
                        TextField(
                          controller: _title,
                          autofocus: true,
                          enabled: !busy,
                          decoration: InputDecoration(
                            labelText: _t('titleLabel'),
                            helperText: _t('titleHelper'),
                            errorText: _form.fieldErrors['title'],
                            prefixIcon: const Icon(OgLIcons.title),
                          ),
                        ),
                        const SizedBox(height: OgLSpace.md),
                        TextField(
                          controller: _body,
                          enabled: !busy,
                          minLines: bodyLines,
                          maxLines: bodyLines + 4,
                          decoration: InputDecoration(
                            labelText: _t('bodyLabel'),
                            helperText: _t('bodyHelper'),
                            errorText: _form.fieldErrors['body'],
                            alignLabelWithHint: true,
                            // ★ v29 P1（V2-05）：多行框不要用 prefixIcon ——
                            //   InputDecorator 会把 prefixIcon 在整块高度里垂直居中，
                            //   于是「≡ 图标飘在框正中、标签贴顶」错位 80dp。
                            //   标签已 alignLabelWithHint 贴首行，图标去掉语义不缺
                            //   （Title 行仍有 title 图标）。
                          ),
                        ),
                      ],
                    ),
                    // ★ 固定槽位（不是 `if ...`）：提交错误出现时后续子项下标
                    //   必须保持不变，否则包在 `OgLRevealList` 里的提交按钮会
                    //   被当成新项重播一次入场。
                    // ★ v30 批5-B（AB-20）：槽里此前**只显示「重试」按钮、不显示
                    //   失败原因**（其它三页都是 `OgLFormErrorCard`）—— 失败原因
                    //   看不到。现在与其它三页对齐：错误卡 + 重试（次按钮）。
                    //   （AB-19）槽外 `AnimatedSize` 平滑长高、槽内淡入。
                    AnimatedSize(
                      duration: OgLAnim.medium(context),
                      curve: OgLAnim.curve(context),
                      alignment: Alignment.topCenter,
                      child: AnimatedSwitcher(
                        duration: OgLAnim.fast(context),
                        switchInCurve: OgLAnim.curve(context),
                        switchOutCurve: OgLAnim.curve(context),
                        child: _form.submitError == null
                            ? const SizedBox(
                                key: ValueKey<String>('submit-error-none'),
                                width: double.infinity,
                              )
                            : Column(
                                key: const ValueKey<String>('submit-error-on'),
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Padding(
                                    padding:
                                        const EdgeInsets.only(top: OgLSpace.md),
                                    child: OgLFormErrorCard(
                                      _form.submitError!,
                                    ),
                                  ),
                                  Align(
                                    alignment: AlignmentDirectional.centerEnd,
                                    child: TextButton.icon(
                                      onPressed: busy ? null : _submit,
                                      icon: const Icon(OgLIcons.refresh),
                                      label: Text(_t('retry')),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                    const SizedBox(height: OgLSpace.lg),
                    // ★ v30 批5-B（AB-21）：提交中两态此前是整块硬换；
                    //   现在淡入淡出（档位 0 瞬时）。
                    FilledButton(
                      onPressed: busy ? null : _submit,
                      child: AnimatedSwitcher(
                        duration: OgLAnim.fast(context),
                        switchInCurve: OgLAnim.curve(context),
                        switchOutCurve: OgLAnim.curve(context),
                        layoutBuilder:
                            (Widget? current, List<Widget> previous) => Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            ...previous,
                            if (current != null) current,
                          ],
                        ),
                        child: busy
                            ? Row(
                                key: const ValueKey<String>('busy'),
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  const SizedBox(
                                    width: OgLIconSize.sm,
                                    height: OgLIconSize.sm,
                                    child: OgLInlineSpinner(
                                      size: OgLIconSize.sm,
                                    ),
                                  ),
                                  const SizedBox(width: OgLSpace.xxs),
                                  Text(_t('submitting')),
                                ],
                              )
                            : Text(
                                _t('submit'),
                                key: const ValueKey<String>('idle'),
                              ),
                      ),
                    ),
                  ]),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
