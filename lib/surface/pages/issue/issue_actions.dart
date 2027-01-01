/// L3 展示级 · 议题页（issue_page）的 AppBar「更多」操作菜单构件。
///
/// 从 `pages/issue_page.dart` 拆出：只负责菜单项的展示与所选动作标识
/// （`edit` / `labels` / `milestone` / `milestones` / `assignees` / `lock` /
/// `toggle`）的弹出；真正的写操作仍在页面 State 内执行。
library;

import 'package:flutter/material.dart';

import '../../controller/feedback/overlays.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_space.dart';
import './issue_meta.dart';

/// 弹出 AppBar 更多操作菜单；返回所选动作标识（取消 / 点外部关闭返回空串）。
///
/// [open] 决定显示「关闭议题」还是「重开」；[milestoneTitle] 为空时不拼后缀；
/// [labels] / [assignees] 只用于在菜单项上附数量提示。
Future<String> ogLIssueOverflowAction({
  required BuildContext context,
  required bool open,
  required String milestoneTitle,
  required List<String> labels,
  required List<String> assignees,
  required bool locked,
}) async {
  final String action = await ogLShowSheet<String>(
        context: context,
        builder: (BuildContext sheetContext) => SafeArea(
          top: false,
          // ★ 7批C P1-2：横屏/大字号下多项目菜单会超过面板上限，必须可滚。
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    OgLSpace.lg,
                    OgLSpace.sm,
                    OgLSpace.lg,
                    OgLSpace.sm,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      ogLIssueT('menu'),
                      style: Theme.of(sheetContext).textTheme.titleMedium,
                    ),
                  ),
                ),
                ListTile(
                  leading: const Icon(OgLIcons.editOutlined),
                  title: Text(ogLIssueT('editIssue')),
                  onTap: () => Navigator.of(sheetContext).pop('edit'),
                ),
                ListTile(
                  leading: const Icon(OgLIcons.taskAlt),
                  title: Text(
                    '${ogLIssueT('milestone')}'
                    '${milestoneTitle.isEmpty ? '' : '：$milestoneTitle'}',
                  ),
                  onTap: () => Navigator.of(sheetContext).pop('milestone'),
                ),
                ListTile(
                  leading: const Icon(OgLIcons.flagOutlined),
                  title: Text(
                      '${ogLIssueT('manage')} · ${ogLIssueT('milestone')}'),
                  onTap: () => Navigator.of(sheetContext).pop('milestones'),
                ),
                ListTile(
                  leading: const Icon(OgLIcons.labelOutline),
                  title: Text(
                    '${ogLIssueT('manage')} · ${ogLIssueT('labels')}'
                    '${labels.isEmpty ? '' : ' (${labels.length})'}',
                  ),
                  onTap: () => Navigator.of(sheetContext).pop('labels'),
                ),
                ListTile(
                  leading: const Icon(OgLIcons.personOutline),
                  title: Text(
                    '${ogLIssueT('manage')} · ${ogLIssueT('assignees')}'
                    '${assignees.isEmpty ? '' : ' (${assignees.length})'}',
                  ),
                  onTap: () => Navigator.of(sheetContext).pop('assignees'),
                ),
                ListTile(
                  leading: Icon(open ? OgLIcons.taskAlt : OgLIcons.undo),
                  title: Text(open
                      ? ogLIssueT('closeIssueTitle')
                      : ogLIssueT('reopen')),
                  onTap: () => Navigator.of(sheetContext).pop('toggle'),
                ),
                ListTile(
                  leading:
                      Icon(locked ? OgLIcons.lockOpen : OgLIcons.lockOutline),
                  title: Text(locked ? ogLIssueT('unlock') : ogLIssueT('lock')),
                  onTap: () => Navigator.of(sheetContext).pop('lock'),
                ),
                const SizedBox(height: OgLSpace.sm),
              ],
            ),
          ),
        ),
      ) ??
      '';
  return action;
}
