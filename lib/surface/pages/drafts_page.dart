/// L3 展示级 · 草稿箱（本机未提交的编辑）。
///
/// - 列出本机草稿：仓库 / 路径 / 修订 / 更新时间；
/// - 查看内容（可复制）、删除草稿；
/// - 数据来自 `GhApi.drafts`（与编辑器写入同一套键）；
/// - **订阅草稿变更**：提交清稿 / 新草稿落盘后列表自动刷新。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/feedback/clipboard_x.dart';
import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/notifier.dart';
import '../controller/feedback/overlays.dart';
import '../controller/notice_center.dart';
import '../controller/state/async_controller.dart';
import '../controller/state/selection_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/page_kit.dart';
import '../view/refresh_indicator.dart';
import '../view/theme.dart';
import '../view/tokens/og_l_font.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/widgets/rows/og_l_list.dart';
import './code_editor_page.dart';

/// 取 `drafts_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'drafts_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 草稿箱页。
class DraftsPage extends StatefulWidget {
  /// 创建页面。
  const DraftsPage({required this.surface, super.key});

  /// 表面桥。
  final SurfaceBridge surface;

  @override
  State<DraftsPage> createState() => _DraftsPageState();
}

class _DraftsPageState extends State<DraftsPage> {
  AsyncController<List<GhDraft>>? _drafts;

  /// 多选状态（草稿 id = 仓库 + 分支 + 路径）。
  final SelectionController<String> _selection = SelectionController<String>();

  /// 草稿在列表里的稳定 id（同一路径不同分支是两份草稿）。
  static String _keyOf(GhDraft draft) =>
      '${draft.repo}\n${draft.branch}\n${draft.path}';

  @override
  void initState() {
    super.initState();
    _controller().loadIfNeeded();
    // 草稿变更可观察：提交清稿 / 新草稿落盘后列表自动刷新。
    widget.surface.domain.api.draftsChanged.addListener(_onDraftsChanged);
  }

  @override
  void dispose() {
    widget.surface.domain.api.draftsChanged.removeListener(_onDraftsChanged);
    _selection.dispose();
    _drafts?.dispose();
    super.dispose();
  }

  void _onDraftsChanged() {
    if (mounted) {
      unawaited(_reload());
    }
  }

  /// 刷新草稿列表，并剔除已不存在的选中 id（避免"选了 5 个实际 3 个"）。
  Future<void> _reload() async {
    await _controller().load();
    final List<GhDraft>? rows = _controller().data;
    if (mounted && rows != null) {
      _selection.retainExisting(rows.map(_keyOf));
    }
  }

  AsyncController<List<GhDraft>> _controller() {
    final existing = _drafts;
    if (existing != null) {
      return existing;
    }
    final controller = AsyncController<List<GhDraft>>(
      label: _t('draft'),
      isEmpty: (List<GhDraft> value) => value.isEmpty,
      loader: () => widget.surface.domain.api.drafts(),
    );
    _drafts = controller;
    return controller;
  }

  static String _fmt(DateTime time) {
    final DateTime t = time.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  /// 删除前的二次确认（与其它破坏性操作一致）。
  ///
  /// 删除草稿**无法恢复**（内容不落任何远端），所以必须先问一句。
  Future<void> _confirmDelete(GhDraft draft) async {
    final bool? confirmed = await ogLDangerConfirm(
      context: context,
      title: _t('deleteDraft'),
      body: _t('deleteDraftDesc'),
      actionText: OgLI18n.instance.t('common', 'delete'),
    );
    if (confirmed == true && mounted) {
      await _delete(draft);
    }
  }

  Future<void> _delete(GhDraft draft) async {
    try {
      await widget.surface.domain.api.discardDraft(
        draft.repo,
        draft.path,
        branch: draft.branch.isEmpty ? null : draft.branch,
      );
    } catch (error) {
      // ★ 5B P2-11：磁盘失败必留痕 + 如实可见（此前未捕获异常）。
      // ★ 审计 b3c #13：同一次失败只翻译一次（ogLUserError 已落一次日志）。
      final String reason = ogLUserError(error);
      OgLAppLog.instance.add('Drafts', '${_t('deleted')} · $reason',
          severity: OgLNoticeSeverity.critical);
      if (mounted) {
        OgLNotifier.of(context).warning(reason);
      }
      return;
    }
    if (mounted) {
      OgLNotifier.of(context).info(_t('deleted'));
      await _reload();
    }
  }

  /// 批量删除所选草稿：逐条删、失败计数，结束后汇总提示。
  Future<void> _deleteSelected() async {
    List<GhDraft> picked = _pickedDrafts();
    if (picked.isEmpty) {
      return;
    }
    final bool? confirmed = await ogLDangerConfirm(
      context: context,
      title: _t('deleteDraft'),
      body: _t('deleteDraftDesc'),
      actionText: OgLI18n.instance.t('common', 'delete'),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    // ★ 审计 b3b #25：确认期间列表可能已变（草稿被提交清掉 / 别处删除）——
    //   重新按最新行过滤，避免对已不存在的草稿再删一次并计入 failed。
    picked = _pickedDrafts();
    if (picked.isEmpty) {
      _selection.exitMode();
      return;
    }
    int failed = 0;
    String? lastError;
    for (final GhDraft draft in picked) {
      try {
        await widget.surface.domain.api.discardDraft(
          draft.repo,
          draft.path,
          branch: draft.branch.isEmpty ? null : draft.branch,
        );
      } catch (error) {
        failed++;
        lastError = ogLUserError(error);
        // ★ 磁盘失败必留痕（与单条删除同一纪律）。
        OgLAppLog.instance.add('Drafts', '${_t('deleted')} · $lastError',
            severity: OgLNoticeSeverity.critical);
      }
    }
    if (!mounted) {
      return;
    }
    await _reload();
    if (!mounted) {
      return;
    }
    if (failed == 0) {
      _selection.exitMode();
      OgLNotifier.of(context).info(_t('deleted'));
    } else {
      // ★ 审计 b3b #25：此前只报最后一条原因，用户不知道删掉了几条。
      //   如实给出「成功 / 总数」（不新增 i18n 键，复用既有文案拼装）。
      final int done = picked.length - failed;
      OgLNotifier.of(context).warning(
        '${_t('deleted')} $done/${picked.length} · '
        '${lastError ?? _t('draftGone')}',
      );
    }
  }

  /// 当前选中的草稿（按最新列表过滤）。
  List<GhDraft> _pickedDrafts() {
    final List<GhDraft> rows = _controller().data ?? const <GhDraft>[];
    return rows
        .where((GhDraft draft) => _selection.isSelected(_keyOf(draft)))
        .toList(growable: false);
  }

  /// 在编辑器中打开该草稿（带上草稿内容与**它起草时的基线**）。
  ///
  /// 基线必须取草稿记录里的 baseSha——用当前远端 sha 会绕过冲突检查，
  /// 覆盖别人在起草之后的修改。
  Future<void> _openInEditor(GhDraft draft) async {
    final GhDraftRecord? record;
    try {
      record = await widget.surface.domain.api.loadDraftRecord(
        draft.repo,
        draft.path,
        branch: draft.branch.isEmpty ? null : draft.branch,
      );
    } catch (error) {
      // ★ 5B P2-11：读草稿失败必留痕 + 如实可见。
      final String reason = ogLUserError(error);
      OgLAppLog.instance
          .add('Drafts', reason, severity: OgLNoticeSeverity.critical);
      if (mounted) {
        OgLNotifier.of(context).warning(reason);
      }
      return;
    }
    if (!mounted) {
      return;
    }
    if (record == null) {
      OgLNotifier.of(context).warning(_t('draftGone'));
      return;
    }
    final GhDraftRecord rec = record;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => CodeEditorPage(
          surface: widget.surface,
          fullName: draft.repo,
          path: draft.path,
          branch: draft.branch.isEmpty ? null : draft.branch,
          initialText: rec.content,
          // B2-B-01：这份 initialText 是草稿正文而非远端内容，
          // 禁止编辑器按「与 initialText 相等」清掉草稿。
          initialTextIsRemote: false,
          baseSha: rec.baseSha ?? '',
        ),
      ),
    );
  }

  void _view(GhDraft draft) {
    ogLShowDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(
          draft.fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: SelectableText(
              draft.content,
              style: const TextStyle(
                fontFamily: kOglMonoFamily,
                fontSize: OgLFont.monoSm,
              ),
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              unawaited(_copyDraft(draft));
            },
            child: Text(_t('copyContent')),
          ),
          // 草稿箱此前只能"看"和"删"——真正要接着改，必须能进编辑器。
          FilledButton.tonal(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              unawaited(_openInEditor(draft));
            },
            child: Text(_t('openInEditor')),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              unawaited(_confirmDelete(draft));
            },
            child: Text(_t('deleteDraft')),
          ),
        ],
      ),
    );
  }

  /// 复制草稿正文：按真实结果提示，tag 走 i18n。
  ///
  /// ★ 审计 b3b #24：此前 `unawaited(ogLCopyText(...))` 不看返回值、无提示，
  /// 且 tag 是硬编码中文。
  Future<void> _copyDraft(GhDraft draft) async {
    final bool copied =
        await ogLCopyText(draft.content, tag: _t('copyContent'));
    if (!mounted) {
      return;
    }
    if (copied) {
      OgLNotifier.of(context).info(OgLI18n.instance.t('common', 'copied'));
    } else {
      OgLNotifier.of(context)
          .warning(OgLI18n.instance.t('common', 'copyFailed'));
    }
  }

  /// 选择态顶栏动作：全选/取消全选 · 删除所选 · 退出选择。
  List<Widget> _selectActions() {
    final List<GhDraft> rows = _controller().data ?? const <GhDraft>[];
    final bool all = rows.isNotEmpty && _selection.count >= rows.length;
    return <Widget>[
      IconButton(
        tooltip: OgLI18n.instance.t('repo', 'all'),
        icon: Icon(all ? OgLIcons.checkCircle : OgLIcons.doneAll),
        onPressed: () => _selection.toggleAll(rows.map(_keyOf)),
      ),
      IconButton(
        tooltip: _t('delete'),
        icon: const Icon(OgLIcons.delete),
        onPressed:
            _selection.hasSelection ? () => unawaited(_deleteSelected()) : null,
      ),
      IconButton(
        tooltip: OgLI18n.instance.t('common', 'close'),
        icon: const Icon(OgLIcons.close),
        onPressed: _selection.exitMode,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _selection,
      builder: (BuildContext context, Widget? _) {
        final bool selecting = _selection.selectionMode;
        return PopScope<Object?>(
          // 选择态下返回键先退出选择态（不直接离开草稿箱）。
          canPop: !selecting,
          onPopInvokedWithResult: (bool didPop, Object? _) {
            if (!didPop && _selection.selectionMode) {
              _selection.exitMode();
            }
          },
          // ★ v30 批6-C（V-32）：页面壳走 `OgLPageScaffold`（限宽 720 / 安全区 /
          //   底部留白一处实现）。`PopScope` 仍在壳外：选择态返回键优先退出选择态。
          child: OgLPageScaffold(
            title: Text(_t('title')),
            // ★ 批5-A（AA-19）：选择态整体形态变化 —— 此前右侧动作组
            //   「凭空出现 / 凭空消失」（AppBar 宽度瞬跳）。两态包进
            //   `OgLSurfaceSwitch`，各带一个 key；非选择态保留零宽占位，
            //   保证切换时是淡入淡出而非硬切。
            actions: <Widget>[
              OgLSurfaceSwitch(
                child: selecting
                    ? KeyedSubtree(
                        key: const ValueKey<String>('draft-sel-on'),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: _selectActions(),
                        ),
                      )
                    : const KeyedSubtree(
                        key: ValueKey<String>('draft-sel-off'),
                        child: SizedBox.shrink(),
                      ),
              ),
            ],
            body: AsyncView<List<GhDraft>>(
              controller: _controller(),
              emptyIcon: OgLIcons.editNote,
              emptyText: _t('empty'),
              emptyAction: FilledButton.tonal(
                // 批 1a：接真——草稿页无「新建草稿」入口，改为刷新草稿列表
                // （复用下拉刷新同一逻辑）。
                onPressed: () => unawaited(_reload()),
                child: Text(OgLI18n.instance.t('common', 'emptyActionRefresh')),
              ),
              builder: (BuildContext context, List<GhDraft> drafts) =>
                  OgLRefreshIndicator(
                onRefresh: _reload,
                child: ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: drafts.length,
                  separatorBuilder: (BuildContext context, int index) =>
                      const Divider(height: 1),
                  itemBuilder: (BuildContext context, int index) {
                    final GhDraft draft = drafts[index];
                    final String key = _keyOf(draft);
                    final bool picked = _selection.isSelected(key);
                    return OgLReveal(
                      // ★ 批5-A（AA-20 的最小一步）：稳定 Key = 草稿身份。
                      //   此前按位置复用 Element → 删除后上面一行的
                      //   `_shown/_settled` 落到下一行，行身份错位。
                      key: ValueKey<String>('draft-$key'),
                      delay: OgLAnim.staggerOf(context, index),
                      allowBlur: index < 6,
                      child: OgLListRow(
                        // ★ 批5-A（AA-19）：行首图标在 勾选/未选/非选择态
                        //   三形之间硬换。三形同为 40dp 方底 → 包
                        //   `OgLSurfaceSwitch` 不产生布局跳动。
                        leading: OgLSurfaceSwitch(
                          child: KeyedSubtree(
                            key: ValueKey<String>(
                              'draft-lead-$selecting-$picked',
                            ),
                            child: selecting
                                ? OgLTonalIcon(
                                    picked
                                        ? OgLIcons.checkCircle
                                        : OgLIcons.radioButtonUnchecked,
                                    tone: picked
                                        ? OgLTone.primary
                                        : OgLTone.neutral,
                                  )
                                : const OgLTonalIcon(OgLIcons.editNote),
                          ),
                        ),
                        title: draft.path,
                        titleMono: true,
                        subtitle:
                            '${draft.repo}${draft.branch.isEmpty ? '' : '@${draft.branch}'} · '
                            'rev ${draft.revision} · ${_fmt(draft.updatedAt)}',
                        // ★ 批5-A（AA-19）：删除钮整块消失会把标题行宽瞬推一段；
                        //   用 `AnimatedSize` 做高度/宽度收拢（时长走档位表，
                        //   档位 0 为 Duration.zero → 与今天等价）。
                        trailing: AnimatedSize(
                          duration: OgLAnim.fast(context),
                          curve: OgLAnim.curve(context),
                          alignment: AlignmentDirectional.centerEnd,
                          child: selecting
                              ? const SizedBox.shrink()
                              : IconButton(
                                  tooltip: _t('delete'),
                                  icon: const Icon(OgLIcons.delete),
                                  onPressed: () =>
                                      unawaited(_confirmDelete(draft)),
                                ),
                        ),
                        // 选择态下点击切换选中；否则打开预览。
                        onTap: selecting
                            ? () => _selection.toggle(key)
                            : () => _view(draft),
                        // 长按进入选择态并选中该条。
                        onLongPress: () => _selection.toggle(key),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
