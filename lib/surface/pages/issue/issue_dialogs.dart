/// L3 展示级 · 议题页（issue_page）的四个对话框：编辑标题/正文、标签多选、
/// 指派人、编辑评论。
///
/// 从 `pages/issue_page.dart` 拆出，避免页面体量继续膨胀；控制器由页面
/// State 持有并释放（P1-2：不能在 `await ogLShowDialog` 返回当帧 dispose）。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../controller/feedback/error_presenter.dart';
import '../../controller/feedback/notifier.dart';
import '../../controller/feedback/overlays.dart';
import '../../core/i18n/og_l_i18n.dart';
import '../../view/async/async_view.dart';
import '../../view/tokens/og_l_icons.dart';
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

/// 里程碑管理对话框（列表 + 新建 + 改名 + 关闭/重开 + 删除）。
///
/// CRUD 请求由页面经回调注入（本文件不直连 domain API）；每次成功都会
/// 通知页面刷新详情并重新拉取列表。列表处于有界滚动区，避免 `shrinkWrap`。
class OgLIssueMilestonesDialog extends StatefulWidget {
  /// 创建对话框。
  const OgLIssueMilestonesDialog({
    required this.load,
    required this.create,
    required this.update,
    required this.remove,
    required this.onChanged,
    super.key,
  });

  /// 拉取仓库里程碑（含开放与关闭）。
  final Future<List<Map<String, dynamic>>> Function() load;

  /// 新建里程碑（标题必填）。
  final Future<void> Function(String title) create;

  /// 更新里程碑（改名 / 关闭或重开）。
  final Future<void> Function(int number, {String? title, bool? closed}) update;

  /// 删除里程碑。
  final Future<void> Function(int number) remove;

  /// 成功后通知页面刷新详情（标题 / 当前里程碑可能受影响）。
  final VoidCallback onChanged;

  @override
  State<OgLIssueMilestonesDialog> createState() =>
      _OgLIssueMilestonesDialogState();
}

class _OgLIssueMilestonesDialogState extends State<OgLIssueMilestonesDialog> {
  final TextEditingController _createCtrl = TextEditingController();
  final TextEditingController _editCtrl = TextEditingController();
  List<Map<String, dynamic>>? _items;
  String? _loadError;
  bool _busy = false;
  int? _editing;

  @override
  void initState() {
    super.initState();
    _busy = true;
    unawaited(_fetch());
  }

  @override
  void dispose() {
    _createCtrl.dispose();
    _editCtrl.dispose();
    super.dispose();
  }

  static String _strOf(Map<String, dynamic> item, String key) {
    final Object? value = item[key];
    return value is String ? value : '';
  }

  static int _intOf(Map<String, dynamic> item, String key) {
    final Object? value = item[key];
    return value is int ? value : 0;
  }

  Future<void> _fetch() async {
    try {
      final List<Map<String, dynamic>> loaded = await widget.load();
      if (!mounted) {
        return;
      }
      setState(() {
        _items = loaded;
        _loadError = null;
        _busy = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _loadError = _t('actionFailed', {'error': ogLUserError(error)});
      });
    }
  }

  Future<bool> _run(Future<void> Function() action) async {
    if (_busy) {
      return false;
    }
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) {
        return false;
      }
      widget.onChanged();
      OgLNotifier.of(context).info(_t('milestone'));
      await _fetch();
      return true;
    } catch (error) {
      if (!mounted) {
        return false;
      }
      setState(() => _busy = false);
      OgLNotifier.of(context)
          .warning(_t('actionFailed', {'error': ogLUserError(error)}));
      return false;
    }
  }

  Future<void> _create() async {
    final String title = _createCtrl.text.trim();
    if (title.isEmpty) {
      OgLNotifier.of(context).info(_t('titleRequired'));
      return;
    }
    final bool ok = await _run(() async {
      await widget.create(title);
    });
    if (ok && mounted) {
      _createCtrl.clear();
    }
  }

  void _startEdit(Map<String, dynamic> item) {
    final int number = _intOf(item, 'number');
    if (number <= 0) {
      return;
    }
    _editCtrl.text = _strOf(item, 'title');
    setState(() => _editing = number);
  }

  Future<void> _commitEdit(int number) async {
    final String title = _editCtrl.text.trim();
    if (title.isEmpty) {
      OgLNotifier.of(context).info(_t('titleRequired'));
      return;
    }
    final bool ok = await _run(() async {
      await widget.update(number, title: title);
    });
    if (ok && mounted) {
      setState(() => _editing = null);
    }
  }

  Future<void> _toggleClosed(Map<String, dynamic> item) async {
    final int number = _intOf(item, 'number');
    if (number <= 0) {
      return;
    }
    final bool closed = _strOf(item, 'state') == 'closed';
    await _run(() async {
      await widget.update(number, closed: !closed);
    });
  }

  Future<void> _confirmDelete(Map<String, dynamic> item) async {
    final int number = _intOf(item, 'number');
    if (number <= 0 || _busy) {
      return;
    }
    final String title = _strOf(item, 'title');
    final bool? confirmed = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('delete')),
        content: Text(title.isEmpty ? _t('milestone') : title),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_t('delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    await _run(() async {
      await widget.remove(number);
    });
  }

  Widget _editingRow(int number) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: OgLSpace.xxs),
      child: Row(
        children: <Widget>[
          Expanded(
            child: TextField(
              controller: _editCtrl,
              autofocus: true,
              enabled: !_busy,
              onSubmitted: (_) => unawaited(_commitEdit(number)),
              decoration: InputDecoration(labelText: _t('title')),
            ),
          ),
          IconButton(
            icon: const Icon(OgLIcons.check),
            tooltip: _t('save'),
            onPressed: _busy ? null : () => unawaited(_commitEdit(number)),
          ),
          IconButton(
            icon: const Icon(OgLIcons.close),
            tooltip: _t('cancel'),
            onPressed: _busy ? null : () => setState(() => _editing = null),
          ),
        ],
      ),
    );
  }

  Widget _milestoneRow(ThemeData theme, Map<String, dynamic> item) {
    final int number = _intOf(item, 'number');
    final String title = _strOf(item, 'title');
    final bool closed = _strOf(item, 'state') == 'closed';
    if (_editing == number) {
      return _editingRow(number);
    }
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        closed ? _t('closed') : _t('openNow'),
        style: theme.textTheme.bodySmall,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            icon: Icon(closed ? OgLIcons.undo : OgLIcons.check),
            tooltip: closed ? _t('reopen') : _t('close'),
            onPressed: _busy ? null : () => unawaited(_toggleClosed(item)),
          ),
          IconButton(
            icon: const Icon(OgLIcons.editOutlined),
            tooltip: _t('edit'),
            onPressed: _busy ? null : () => _startEdit(item),
          ),
          IconButton(
            icon: const Icon(OgLIcons.delete),
            tooltip: _t('delete'),
            onPressed: _busy ? null : () => unawaited(_confirmDelete(item)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<Map<String, dynamic>>? items = _items;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text(_t('milestone')),
        content: SizedBox(
          width: double.maxFinite,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.6,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  TextField(
                    controller: _createCtrl,
                    enabled: !_busy,
                    onSubmitted: (_) => unawaited(_create()),
                    decoration: InputDecoration(
                      labelText: _t('title'),
                      suffixIcon: IconButton(
                        icon: const Icon(OgLIcons.add),
                        tooltip: _t('save'),
                        onPressed: _busy ? null : () => unawaited(_create()),
                      ),
                    ),
                  ),
                  const SizedBox(height: OgLSpace.sm),
                  if (_loadError != null)
                    Padding(
                      padding:
                          const EdgeInsets.symmetric(vertical: OgLSpace.sm),
                      child:
                          Text(_loadError!, style: theme.textTheme.bodySmall),
                    )
                  else if (items == null)
                    const Padding(
                      padding: EdgeInsets.all(OgLSpace.md),
                      child: Center(child: OgLInlineSpinner()),
                    )
                  else
                    for (final Map<String, dynamic> item in items)
                      _milestoneRow(theme, item),
                ],
              ),
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: Text(_t('close')),
          ),
        ],
      ),
    );
  }
}
