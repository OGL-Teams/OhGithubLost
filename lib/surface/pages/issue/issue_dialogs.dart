/// L3 展示级 · 议题页（issue_page）的四个对话框：编辑标题/正文、标签多选、
/// 指派人、编辑评论。
///
/// 从 `pages/issue_page.dart` 拆出，避免页面体量继续膨胀；控制器由页面
/// State 持有并释放（P1-2：不能在 `await ogLShowDialog` 返回当帧 dispose）。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/i18n/og_l_i18n.dart';
import '../../view/async/async_view.dart';
import '../../view/tokens/og_l_radius.dart';
import '../../view/tokens/og_l_space.dart';

/// 取 `issue_page` 分片文案（与页面内同名助手一致）。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'issue_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 保存期间禁止系统返回键 / 返回手势关闭对话框（P1-2）：否则请求仍在飞、
/// 对话框已消失，用户不知道结果。
Widget _busyPopScope(ValueListenable<bool> busy, Widget child) {
  return ValueListenableBuilder<bool>(
    valueListenable: busy,
    builder: (BuildContext context, bool saving, Widget? inner) =>
        PopScope(canPop: !saving, child: inner!),
    child: child,
  );
}

/// 对话框「取消」按钮：保存进行中禁用（避免中途关框后请求完成时误判）。
Widget _dialogCancelButton(ValueListenable<bool> busy) {
  return ValueListenableBuilder<bool>(
    valueListenable: busy,
    builder: (BuildContext context, bool saving, Widget? child) {
      return TextButton(
        onPressed: saving ? null : () => Navigator.of(context).pop(false),
        child: child ?? Text(_t('cancel')),
      );
    },
    child: Text(_t('cancel')),
  );
}

/// 对话框「保存」按钮：忙碌时原地显示 spinner 并禁用，不立即 pop（F-01）。
///
/// 复用现有 `OgLInlineSpinner()` 规格（对齐
/// `code_editor_page.dart:601`），文案复用 common 分片已有的 `loading` 键，
/// 不新增键。忙碌时 `onPressed: null` 同时防重入。
Widget _dialogSaveButton(
  ValueListenable<bool> busy, {
  required VoidCallback onSaved,
}) {
  return ValueListenableBuilder<bool>(
    valueListenable: busy,
    builder: (BuildContext context, bool saving, Widget? child) {
      return FilledButton(
        onPressed: saving ? null : onSaved,
        child: saving
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox(
                    width: OgLIconSize.sm,
                    height: OgLIconSize.sm,
                    child: OgLInlineSpinner(),
                  ),
                  const SizedBox(width: OgLSpace.xxs),
                  Text(OgLI18n.instance.t('common', 'loading')),
                ],
              )
            : child,
      );
    },
    child: Text(_t('save')),
  );
}

/// 编辑议题对话框（标题 + 正文）。
class OgLIssueEditDialog extends StatelessWidget {
  const OgLIssueEditDialog({
    required this.titleController,
    required this.bodyController,
    required this.busy,
    required this.onSave,
    super.key,
  });

  final TextEditingController titleController;
  final TextEditingController bodyController;

  /// 写操作进度（由页面的 [_dialogBusy] 提供）。
  final ValueListenable<bool> busy;

  /// 点保存的回调：由页面校验输入并发起写操作，成功后才 pop 对话框。
  final void Function(BuildContext) onSave;

  @override
  Widget build(BuildContext context) {
    return _busyPopScope(
        busy,
        AlertDialog(
          title: Text(_t('editIssue')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                TextField(
                  controller: titleController,
                  decoration: InputDecoration(
                    labelText: _t('title'),
                  ),
                ),
                const SizedBox(height: OgLSpace.md),
                TextField(
                  controller: bodyController,
                  minLines: 4,
                  maxLines: 10,
                  decoration: InputDecoration(
                    labelText: _t('bodyHint'),
                    helperText: _t('bodyMarkdownHint'),
                  ),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            _dialogCancelButton(busy),
            _dialogSaveButton(busy, onSaved: () => onSave(context)),
          ],
        ));
  }
}

/// 标签多选对话框（PATCH 全量替换语义：勾选集合即目标集合）。
class OgLIssueLabelsDialog extends StatefulWidget {
  const OgLIssueLabelsDialog({
    required this.allNames,
    required this.selected,
    required this.busy,
    required this.onSave,
    super.key,
  });

  final List<String> allNames;
  final Set<String> selected;
  final ValueListenable<bool> busy;
  final void Function(BuildContext) onSave;

  @override
  State<OgLIssueLabelsDialog> createState() => OgLIssueLabelsDialogState();
}

class OgLIssueLabelsDialogState extends State<OgLIssueLabelsDialog> {
  @override
  Widget build(BuildContext context) {
    // ★ 4批A P2-2：保存中禁止系统返回关闭（与其它对话框一致）。
    return _busyPopScope(
        widget.busy,
        AlertDialog(
          title: Text(_t('labels')),
          content: SizedBox(
            width: 320,
            child: widget.allNames.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(OgLSpace.md),
                    child: Text(_t('noLabels')),
                  )
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        for (final String name in widget.allNames)
                          CheckboxListTile(
                            key: ValueKey<String>('label-$name'),
                            value: widget.selected.contains(name),
                            onChanged: (bool? checked) {
                              setState(() {
                                if (checked == true) {
                                  widget.selected.add(name);
                                } else {
                                  widget.selected.remove(name);
                                }
                              });
                            },
                            title: Text(
                              name,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          actions: <Widget>[
            _dialogCancelButton(widget.busy),
            _dialogSaveButton(widget.busy,
                onSaved: () => widget.onSave(context)),
          ],
        ));
  }
}

/// 指派人编辑对话框（登录名逗号分隔；PATCH 全量替换）。
class OgLIssueAssigneesDialog extends StatelessWidget {
  const OgLIssueAssigneesDialog({
    required this.controller,
    required this.busy,
    required this.onSave,
    super.key,
  });

  final TextEditingController controller;
  final ValueListenable<bool> busy;
  final void Function(BuildContext) onSave;

  @override
  Widget build(BuildContext context) {
    return _busyPopScope(
        busy,
        AlertDialog(
          title: Text(_t('assignees')),
          content: TextField(
            controller: controller,
            decoration: InputDecoration(
              hintText: _t('assigneesHint'),
            ),
          ),
          actions: <Widget>[
            _dialogCancelButton(busy),
            _dialogSaveButton(busy, onSaved: () => onSave(context)),
          ],
        ));
  }
}

/// 编辑评论对话框。
class OgLIssueEditCommentDialog extends StatelessWidget {
  const OgLIssueEditCommentDialog({
    required this.controller,
    required this.busy,
    required this.onSave,
    super.key,
  });

  final TextEditingController controller;
  final ValueListenable<bool> busy;
  final void Function(BuildContext) onSave;

  @override
  Widget build(BuildContext context) {
    return _busyPopScope(
        busy,
        AlertDialog(
          title: Text(_t('commentEdit')),
          content: TextField(
            controller: controller,
            minLines: 4,
            maxLines: 10,
            decoration: InputDecoration(
              hintText: _t('bodyHint'),
            ),
          ),
          actions: <Widget>[
            _dialogCancelButton(busy),
            _dialogSaveButton(busy, onSaved: () => onSave(context)),
          ],
        ));
  }
}
