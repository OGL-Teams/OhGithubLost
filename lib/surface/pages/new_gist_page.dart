/// L3 展示级 · 新建 Gist（单文件）。
///
/// 说明：GitHub 支持多文件 Gist，但移动端输入体验有限；
/// 这里先做**单文件**新建，详情页可继续追加/编辑。
///
/// ★ v28（PageKit 迁移）：表单状态改用 [FormController]，页面壳改用
///   [OgLPageScaffold] + [OgLFormSection]：字段错误、提交错误、防重入、脏检查
///   统一由 StateKit 维护，页面不再手写 `_busy / _dirty`。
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
import '../view/theme.dart';
import '../view/tokens/og_l_font.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/forms/og_l_form_padding.dart';

/// 取 `new_gist_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'new_gist_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 表单值（record 自带结构相等，供脏检查）。
typedef _GistForm = ({
  String description,
  String filename,
  String content,
  bool public
});

/// 新建 Gist 页。
class NewGistPage extends StatefulWidget {
  /// 创建页面。
  const NewGistPage({required this.surface, super.key});

  /// 表面桥。
  final SurfaceBridge surface;

  @override
  State<NewGistPage> createState() => _NewGistPageState();
}

class _NewGistPageState extends State<NewGistPage> {
  final TextEditingController _description = TextEditingController();
  final TextEditingController _filename = TextEditingController(
    text: 'snippet.txt',
  );
  final TextEditingController _content = TextEditingController();

  late final FormController<_GistForm> _form = FormController<_GistForm>(
    initial: (
      description: '',
      filename: 'snippet.txt',
      content: '',
      public: false,
    ),
    validators: <String, String? Function(_GistForm)>{
      'filename': (_GistForm v) =>
          v.filename.trim().isEmpty ? _t('fileNameRequired') : null,
      'content': (_GistForm v) =>
          v.content.isEmpty ? _t('contentRequired') : null,
    },
    onSubmit: _onSubmit,
  );

  /// 返回前的「放弃确认」（复用 `code_editor_page` 分片的既有文案，语义一致）。
  Future<bool?> _confirmDiscard() => ogLConfirmDiscardChanges(context);

  /// 文本控件 → 表单控制器（每次输入同步；同时清除已修正字段的错误）。
  void _onFieldChanged() {
    _form.update((
      description: _description.text,
      filename: _filename.text,
      content: _content.text,
      public: _form.value.public,
    ));
    if (_form.fieldErrors['filename'] != null &&
        _filename.text.trim().isNotEmpty) {
      _form.clearFieldError('filename');
    }
    if (_form.fieldErrors['content'] != null && _content.text.isNotEmpty) {
      _form.clearFieldError('content');
    }
  }

  @override
  void initState() {
    super.initState();
    _description.addListener(_onFieldChanged);
    _filename.addListener(_onFieldChanged);
    _content.addListener(_onFieldChanged);
  }

  @override
  void dispose() {
    _description.removeListener(_onFieldChanged);
    _filename.removeListener(_onFieldChanged);
    _content.removeListener(_onFieldChanged);
    _description.dispose();
    _filename.dispose();
    _content.dispose();
    _form.dispose();
    super.dispose();
  }

  /// 提交回调（由 [FormController] 在本地校验通过后调用）。
  Future<FormSubmitResult> _onSubmit(_GistForm v) async {
    final String filename = v.filename.trim();
    try {
      await widget.surface.domain.api.createGist(
        files: <String, String>{filename: v.content},
        description: v.description,
        public: v.public,
      );
      OgLAppLog.instance.result('Gist', _t('created'), filename);
      return const FormSubmitOk();
    } on Object catch (error) {
      final String message =
          _t('createFailed', <String, Object?>{'error': ogLUserError(error)});
      OgLAppLog.instance.add(
        'Gist',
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
    final ThemeData theme = Theme.of(context);
    return ListenableBuilder(
      listenable: _form,
      builder: (BuildContext context, Widget? _) {
        final bool busy = _form.busy;
        return PopScope(
          // 返回时若表单已输入内容，先确认再离开 —— 不允许静默丢弃。
          // ★ 7批C P2-3：提交中禁止返回。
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
            body: ListView(
              padding: ogLFormPadding(context),
              children: OgLRevealList.of(context, <Widget>[
                // ★ v30 批5-B（AB-19）：`OgLFormSection` 的提交错误卡是
                //   `if (submitError != null)` 裸条件插在分组末尾（共享件，不改）；
                //   外层套 `AnimatedSize` 让「错误出现 → 分组长高」有过渡
                //   （档位 0 瞬时）。
                AnimatedSize(
                  duration: OgLAnim.medium(context),
                  curve: OgLAnim.curve(context),
                  alignment: Alignment.topCenter,
                  child: OgLFormSection(
                    controller: _form,
                    showSubmit: false,
                    children: <Widget>[
                      TextField(
                        controller: _description,
                        enabled: !busy,
                        decoration: InputDecoration(
                          labelText: _t('description'),
                          prefixIcon: const Icon(OgLIcons.notes),
                        ),
                      ),
                      const SizedBox(height: OgLSpace.md),
                      TextField(
                        controller: _filename,
                        enabled: !busy,
                        decoration: InputDecoration(
                          // ★ v29 P1（V2-01/V2-02）：原来把整句
                          //   "Filename (include extension to determine highlight language)"
                          //   塞进 labelText —— 浮起后一行放不下，屏幕上是
                          //   "Filename (include extension to determine highligh…"，
                          //   关键校验信息被省略号吃掉，而同一句话在页尾还重复了一遍。
                          //   现在：标签用现成的短词（`repo.file` = "File"，不新增键），
                          //   完整提示下沉到 helperText（可达多行，不再被截断），
                          //   页尾那条重复的 Note 一并删掉。
                          labelText: OgLI18n.instance.t('repo', 'file'),
                          helperText: _t('fileNameHint'),
                          errorText: _form.fieldErrors['filename'],
                          prefixIcon:
                              const Icon(OgLIcons.insertDriveFileOutlined),
                        ),
                      ),
                      const SizedBox(height: OgLSpace.md),
                      Text(_t('content'), style: theme.textTheme.labelLarge),
                      const SizedBox(height: OgLSpace.sm),
                      TextField(
                        controller: _content,
                        enabled: !busy,
                        // ★ v29 P2（V2-03）：8 行空框把版面重心顶到上半屏，
                        //   收到 6 行（大窗仍可长到 20 行），页面留白更匀。
                        minLines: 6,
                        maxLines:
                            MediaQuery.sizeOf(context).height < 500 ? 6 : 20,
                        style: const TextStyle(
                          fontFamily: kOglMonoFamily,
                          fontSize: OgLFont.monoMd,
                        ),
                        decoration: InputDecoration(
                          hintText: _t('contentHint'),
                          errorText: _form.fieldErrors['content'],
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(_t('isPublic')),
                        subtitle: Text(_t('isPublicDesc')),
                        value: _form.value.public,
                        onChanged: busy
                            ? null
                            : (bool on) => _form.update((
                                  description: _form.value.description,
                                  filename: _form.value.filename,
                                  content: _form.value.content,
                                  public: on,
                                )),
                      ),
                      const SizedBox(height: OgLSpace.md),
                    ],
                  ),
                ),
                const SizedBox(height: OgLSpace.lg),
                SizedBox(
                  width: double.infinity,
                  // ★ v30 批5-B（AB-21）：提交中此前只有文案变化（无进度
                  //   指示、无过渡）；现在补行内转圈 + 两态淡入。
                  child: FilledButton(
                    onPressed: busy ? null : _submit,
                    child: AnimatedSwitcher(
                      duration: OgLAnim.fast(context),
                      switchInCurve: OgLAnim.curve(context),
                      switchOutCurve: OgLAnim.curve(context),
                      layoutBuilder: (Widget? current, List<Widget> previous) =>
                          Stack(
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
                                const SizedBox(width: OgLSpace.sm),
                                Text(_t('creating')),
                              ],
                            )
                          : Text(
                              _t('create'),
                              key: const ValueKey<String>('idle'),
                            ),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}
