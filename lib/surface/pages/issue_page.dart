/// L3 展示级 · 议题详情（正文 + 标签 + 指派人 + 评论 + 写操作）。
///
/// - 正文与评论都按 Markdown 渲染（README 同一条渲染管线）；
/// - 写操作统一走「先确认 / 先编辑 → 再请求 → 失败可见（横幅 + 日志）」；
/// - 有权限才显示入口：权限判据唯一为 `repo.permissions.push`（canPush），
///   游客 / 无权限用户不看到点了就 403 的按钮；
/// - 拆分布局（Feature Slice）：元信息构件在 `issue/issue_meta.dart`，评论卡片在
///   `issue/issue_comments.dart`，AppBar 更多操作菜单在 `issue/issue_actions.dart`，
///   对话框在 `issue/issue_dialogs.dart`；本文件只留页面壳（State + build + 写操作）。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/link_opener.dart';
import '../controller/feedback/notifier.dart';
import '../controller/feedback/overlays.dart';
import '../controller/format/gh_format.dart';
import '../controller/notice_center.dart';
import '../controller/state/async_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/content/readme_view.dart';
import '../view/widgets/rows/flat_list.dart';
import '../view/widgets/rows/og_l_list.dart';
import 'issue/issue_actions.dart';
import 'issue/issue_comments.dart';
import 'issue/issue_dialogs.dart';
import 'issue/issue_meta.dart';
import 'readme_image_viewer_page.dart';

/// 取 `issue_page` 分片文案（本文件用；拆出的构件走同分片的 `ogLIssueT`）。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'issue_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 评论文本上限（字符数）。
///
/// GitHub 对正文有长度限制，这里取一个留有余量的本地阈值：
/// 超限时本地即可给出清晰提示，而不是把请求打出去再被服务端拒绝。
const int _kMaxCommentChars = 60000;

/// 议题页 MD3 列表行（对齐 repo_page 批 7B 的 `_Md3Row`：ListTile，
/// 56dp 单行 / 72dp 双行）。
///
/// 额外支持长按（评论操作入口）与整行禁用态。
class _Md1Row extends StatelessWidget {
  const _Md1Row({required this.title, this.leading, this.onTap});

  /// 主文。
  final String title;

  /// 前置图标（可空）。
  final Widget? leading;

  /// 整行点击（可空）。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
      minTileHeight: 56,
      onTap: onTap,
      leading: leading,
      title: Text(
        title,
        style: theme.textTheme.bodyLarge,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// 议题详情页。
class IssuePage extends StatefulWidget {
  /// 创建页面。
  const IssuePage({
    required this.surface,
    required this.fullName,
    required this.issue,
    this.sharedTitleKey,
    super.key,
  });

  /// 与来源列表行共享的 key（通常为 `<repo>#<number>`）；为空则不参与接力。
  final String? sharedTitleKey;

  /// 表面桥。
  final SurfaceBridge surface;

  /// 仓库全名（`owner/repo`）。
  final String fullName;

  /// 议题原始对象（列表接口返回的 Map）。
  final Map<String, dynamic> issue;

  @override
  State<IssuePage> createState() => _IssuePageState();
}

class _IssuePageState extends State<IssuePage> {
  AsyncController<List<Map<String, dynamic>>>? _comments;

  /// 当前详情镜像：列表/通知可能只给定位字段（number），initState 里
  /// 取一次 `GET issues/{n}` 回填（此前整页只读 _issue → 状态/标题/
  /// 正文/作者/时间/评论数全部空白或错误）。
  late Map<String, dynamic> _issue = widget.issue;
  late String _state = ghStr(_issue, 'state');
  bool _busy = false;
  bool _locked = false;

  /// 对话框内进度闸门：点保存后对话框不立即关闭，原地显示 spinner。
  ///
  /// 与 `_busy` 的区别：`_busy` 由 [_runWrite] 在页面级设置（防重入），
  /// 这个 notifier 在「请求发起前」就置位、在 [_runWrite] 结束后复位，
  /// 供对话框的 `ValueListenableBuilder` 监听——避免「点了保存 → 对话框秒关
  /// → 异步期屏幕零反馈」（F-01）。页面 dispose 时一并释放。
  final ValueNotifier<bool> _dialogBusy = ValueNotifier<bool>(false);

  /// 评论输入。
  final TextEditingController _comment = TextEditingController();

  /// 对话框控制器（P1-2）：必须随 State 释放，不能在 `await ogLShowDialog`
  /// 返回当帧 dispose——对话框退场动画期间 TextField 仍会访问 controller。
  TextEditingController? _editTitleCtrl;
  TextEditingController? _editBodyCtrl;
  TextEditingController? _editCommentCtrl;

  TextEditingController _takeCtrl(TextEditingController? old, String text) {
    old?.dispose();
    return TextEditingController(text: text);
  }

  /// 评论输入框焦点：空态「写评论」CTA 滚动到输入区后聚焦（批 1a 接真）。
  final FocusNode _commentFocus = FocusNode();

  /// 评论「写评论」CTA 用：滚到底再聚焦（此前 ensureVisible 用 `_commentFocus.context`
  /// 在输入框未被懒加载时为空、兜底 context 又找不到 Scrollable，完全不生效）。
  final ScrollController _scroll = ScrollController();
  bool _posting = false;

  /// 评论增删改的过渡账本（★ v30 批5-B · AB-12）：删除先收拢再 `load()`；
  /// 新增 / 被编辑的 id 播一次入场淡入，播完即撤（滚动回收不重播）。
  final Set<int> _collapsingComments = <int>{};
  final Set<int> _freshComments = <int>{};

  /// 把 [ids] 记入 [_freshComments]，播完一次入场后清掉。
  void _markFresh(Set<int> ids) {
    if (ids.isEmpty || !mounted) {
      return;
    }
    final Duration reveal = OgLAnim.medium(context);
    _freshComments
      ..clear()
      ..addAll(ids);
    unawaited(
      Future<void>.delayed(reveal, () {
        if (mounted) {
          setState(_freshComments.clear);
        }
      }),
    );
  }

  /// 当前登录名（从登录态懒取；取不到视为游客，按空串处理）。
  String _viewerLogin = '';

  /// 写权限：`null` = 尚未判定（详情请求进行中）⇒ 不显示入口；
  /// `true` 才展示。判据唯一：`GET /repos` 的 `permissions.push`。
  bool? _canWrite;

  /// 详情页可变字段的本地镜像（编辑 / 标签 / 指派人成功后刷新）。
  late String _title = ghStr(_issue, 'title');

  /// 正文本地镜像：编辑成功后立即回显（此前只更新 _title，正文读 _issue）。
  late String _body = ghStrOrNull(_issue, 'body') ?? '';
  late List<String> _labels = _labelNamesOf(_issue);
  late List<String> _assignees = _loginsOf(_issue, 'assignees');

  /// 列表接口给出的评论数；本地发表成功后自增，保持头部计数与列表一致。
  late int _commentCount = ghInt(_issue, 'comments');

  int get _number => ghInt(_issue, 'number');

  /// 当前里程碑编号（`null` = 无）。
  int? get _milestoneNumber {
    final Object? m = _issue['milestone'];
    if (m is Map<Object?, Object?>) {
      final int n = ghInt(Map<String, dynamic>.from(m), 'number');
      return n > 0 ? n : null;
    }
    return null;
  }

  /// 当前里程碑标题（无则空串）。
  String get _milestoneTitle {
    final Object? m = _issue['milestone'];
    if (m is Map<Object?, Object?>) {
      return ghStr(Map<String, dynamic>.from(m), 'title');
    }
    return '';
  }

  @override
  void initState() {
    super.initState();
    _locked = _issue['locked'] == true;
    _commentsC().loadIfNeeded();
    _resolveCanWrite();
    _resolveViewerLogin();
    // 精简对象（只有 number/title/html_url）必须补详情；完整列表对象跳过。
    if (_state.isEmpty ||
        _title.isEmpty ||
        _issue['user'] == null ||
        !_issue.containsKey('created_at')) {
      _loadIssueDetail();
    }
  }

  /// 详情请求代次（★ 批2C #13）：初始化与里程碑对话框改动可能各发一次，
  /// 早发的旧数据晚到不得覆盖新结果。
  int _detailRev = 0;

  /// 拉取一次 Issue 详情并回填本地镜像与编辑态字段。
  Future<void> _loadIssueDetail() async {
    final int rev = ++_detailRev;
    try {
      final Map<String, dynamic>? detail =
          await widget.surface.domain.api.issue(widget.fullName, _number);
      if (!mounted || detail == null || rev != _detailRev) {
        return;
      }
      setState(() {
        _issue = detail;
        _state = ghStr(detail, 'state');
        _title = ghStr(detail, 'title');
        _body = ghStrOrNull(detail, 'body') ?? '';
        _labels = _labelNamesOf(detail);
        _assignees = _loginsOf(detail, 'assignees');
        _commentCount = ghInt(detail, 'comments');
        _locked = detail['locked'] == true;
      });
    } catch (error) {
      if (rev != _detailRev) {
        return; // 已被更新的请求取代：过期错误不外发
      }
      final String msg = ogLUserError(error);
      if (mounted) {
        OgLNotifier.of(context).warning(msg);
      }
    }
  }

  @override
  void dispose() {
    _comments?.dispose();
    _editTitleCtrl?.dispose();
    _editBodyCtrl?.dispose();
    _editCommentCtrl?.dispose();
    _comment.dispose();
    _commentFocus.dispose();
    _scroll.dispose();
    _dialogBusy.dispose();
    super.dispose();
  }

  /// 滚到列表底部（评论输入区所在），再请求焦点。
  Future<void> _focusComposer() async {
    if (_scroll.hasClients) {
      await _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: OgLAnim.fast(context),
        curve: OgLAnim.curve(context),
      );
    }
    if (mounted) {
      _commentFocus.requestFocus();
    }
  }

  AsyncController<List<Map<String, dynamic>>> _commentsC() {
    final existing = _comments;
    if (existing != null) {
      return existing;
    }
    final controller = AsyncController<List<Map<String, dynamic>>>(
      label: _t('comments'),
      isEmpty: (List<Map<String, dynamic>> value) => value.isEmpty,
      loader: _allComments,
    );
    _comments = controller;
    return controller;
  }

  /// 当前已加载评论的 id 集合（★ v30 批5-B · AB-12：刷新前后做 id 差集，
  /// 找出新增 / 被编辑的那条来做入场过渡）。
  Set<int> _commentIds() {
    final List<Map<String, dynamic>>? data = _commentsC().data;
    if (data == null) {
      return <int>{};
    }
    return <int>{
      for (final Map<String, dynamic> c in data) ghInt(c, 'id'),
    };
  }

  Future<List<Map<String, dynamic>>> _allComments() async {
    final List<Map<String, dynamic>> all = <Map<String, dynamic>>[];
    const int perPage = 100;
    for (int page = 1; page <= 20; page++) {
      if (!mounted) {
        break;
      }
      final List<Map<String, dynamic>> chunk = await widget.surface.domain.api
          .issueComments(widget.fullName, _number,
              perPage: perPage, page: page);
      all.addAll(chunk);
      if (chunk.length < perPage) {
        break;
      }
    }
    return all;
  }

  /// 判定写权限：`GET /repos/{o}/{r}` 返回 `permissions.push`。
  ///
  /// 请求失败按「不可写」收敛（少显示一个入口，绝不误放行）。
  Future<void> _resolveCanWrite() async {
    try {
      final repo = await widget.surface.domain.api.repo(widget.fullName);
      if (!mounted) {
        return;
      }
      setState(() => _canWrite = repo.isWritable);
    } catch (_) {
      // 权限探测失败不是页面级错误：按不可写收敛即可（入口不出现）。
      if (!mounted) {
        return;
      }
      setState(() => _canWrite = false);
    }
  }

  /// 取当前登录名（用于「自己的评论」判断；失败按游客收敛）。
  Future<void> _resolveViewerLogin() async {
    try {
      final account = await widget.surface.domain.auth.activeAccount();
      if (!mounted) {
        return;
      }
      setState(() => _viewerLogin = account?.login ?? '');
    } catch (_) {
      // 登录态读不出 ⇒ 按游客处理（评论菜单仅对协作者入口开放）。
      if (!mounted) {
        return;
      }
      setState(() => _viewerLogin = '');
    }
  }

  /// 异步回调后的 mounted 校验统一收口。
  static List<String> _labelNamesOf(Map<String, dynamic> issue) =>
      _loginsOf(issue, 'labels');

  /// 取 `key` 下的对象数组里每项的 `name` / `login`。
  static List<String> _loginsOf(Map<String, dynamic> node, String key) {
    final Object? raw = node[key];
    if (raw is! List) {
      return const <String>[];
    }
    return raw
        .whereType<Map<Object?, Object?>>()
        .map(Map<String, dynamic>.from)
        .map(
          (Map<String, dynamic> item) => ghStr(item, 'name').isNotEmpty
              ? ghStr(item, 'name')
              : ghLogin(item),
        )
        .toList();
  }

  // ───────────────────────── 写操作公共收尾 ─────────────────────────

  /// 失败转用户可见提示（横幅 + 日志）；成功记结果日志。
  ///
  /// [dialogBusy] 非空时，写操作发起前先置 `true`、结束后置 `false`，
  /// 让对话框的 `ValueListenableBuilder` 在异步期原地显示进度（F-01）。
  Future<bool> _runWrite(
    String okLogDomain,
    String okMessage,
    String okTag,
    Future<void> Function() action, {
    ValueNotifier<bool>? dialogBusy,
  }) async {
    if (_busy) {
      return false;
    }
    dialogBusy?.value = true;
    setState(() => _busy = true);
    try {
      await action();
      OgLAppLog.instance.result(okLogDomain, okMessage, okTag);
      return true;
    } catch (error) {
      OgLAppLog.instance.add(
        okLogDomain,
        _t('actionFailed', {'error': ogLUserError(error)}),
        severity: OgLNoticeSeverity.critical,
      );
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('actionFailed', {'error': ogLUserError(error)}));
      }
      return false;
    } finally {
      // ★ 4批A P2-1：dispose 后 dialogBusy 已释放，不得再写值。
      if (mounted) {
        dialogBusy?.value = false;
        setState(() => _busy = false);
      }
    }
  }

  // ───────────────────────── 编辑标题 / 正文 ─────────────────────────

  Future<void> _editIssue() async {
    if (_busy) {
      return;
    }
    final titleController = _editTitleCtrl = _takeCtrl(_editTitleCtrl, _title);
    final bodyController = _editBodyCtrl = _takeCtrl(_editBodyCtrl, _body);

    // 写在对话框内原地发起：保存后不立即 pop，_runWrite 期间 _dialogBusy
    // 驱动按钮内 spinner；成功才 pop(true)，失败则对话框留着让用户修改重试（F-01）。
    //
    // ★ 用 [dialogContext] 而不是页面 context pop：对话框若已被取消/点外部关闭，
    //   `Navigator.of(pageContext).pop()` 会把 IssuePage 自己弹掉。
    Future<void> saveInDialog(BuildContext dialogContext) async {
      final String newTitle = titleController.text.trim();
      final String newBody = bodyController.text.trim();
      if (newTitle.isEmpty) {
        if (context.mounted) {
          OgLNotifier.of(context).info(_t('titleRequired'));
        }
        return;
      }
      // 只改标题时不传 body：否则会剥掉尾换行、把 null 正文写成空串。
      final bool bodyChanged = newBody != _body.trim();
      final bool ok = await _runWrite(
        // i18n-allow: 日志领域标签（开发者上下文，非界面文案）
        '议题',
        _t('issueEdited'),
        '#$_number',
        () => widget.surface.domain.api.updateIssue(
          widget.fullName,
          _number,
          title: newTitle,
          body: bodyChanged ? newBody : null,
        ),
        dialogBusy: _dialogBusy,
      );
      if (ok) {
        if (!mounted) return;
        setState(() {
          _title = newTitle;
          _body = newBody;
        });
        OgLNotifier.of(context).info(_t('issueEdited'));
        if (dialogContext.mounted) {
          Navigator.of(dialogContext).pop(true);
        }
      }
    }

    await ogLShowDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => OgLIssueEditDialog(
        titleController: titleController,
        bodyController: bodyController,
        busy: _dialogBusy,
        onSave: saveInDialog,
      ),
    );
  }

  // ───────────────────────── 标签管理 ─────────────────────────

  Future<void> _manageLabels() async {
    if (_busy) {
      return;
    }
    List<Map<String, dynamic>> allLabels;
    try {
      allLabels = <Map<String, dynamic>>[];
      const int perPage = 100;
      for (int page = 1; page <= 10; page++) {
        if (!mounted) {
          break;
        }
        final List<Map<String, dynamic>> chunk = await widget.surface.domain.api
            .labels(widget.fullName, perPage: perPage, page: page);
        allLabels.addAll(chunk);
        if (chunk.length < perPage) {
          break;
        }
      }
    } catch (error) {
      // 标签清单拉取失败：写日志留痕，并给用户可见提示（此前完全静默）。
      OgLAppLog.instance.add(
        'issue',
        '标签清单拉取失败：$error',
        severity: OgLNoticeSeverity.critical,
      );
      if (mounted) {
        OgLNotifier.of(context).warning(
          _t('actionFailed', {'error': ogLUserError(error)}),
        );
      }
      return;
    }
    if (!mounted) {
      return;
    }
    final List<String> allNames = <String>[
      for (final Map<String, dynamic> label in allLabels)
        if (ghStr(label, 'name').isNotEmpty) ghStr(label, 'name'),
    ];
    final Set<String> selected = Set<String>.from(_labels);
    Future<void> saveInDialog(BuildContext dialogContext) async {
      final List<String> target = selected.toList();
      final bool ok = await _runWrite(
        // i18n-allow: 日志领域标签（开发者上下文，非界面文案）
        '议题',
        _t('labelsUpdated'),
        '#$_number',
        () => widget.surface.domain.api.updateIssueLabels(
          widget.fullName,
          _number,
          labels: target,
        ),
        dialogBusy: _dialogBusy,
      );
      if (ok) {
        if (!mounted) return;
        setState(() => _labels = target);
        OgLNotifier.of(context).info(_t('labelsUpdated'));
        if (dialogContext.mounted) {
          Navigator.of(dialogContext).pop(true);
        }
      }
    }

    await ogLShowDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => OgLIssueLabelsDialog(
        allNames: allNames,
        selected: selected,
        busy: _dialogBusy,
        onSave: saveInDialog,
      ),
    );
  }

  // ───────────────────────── 指派人 ─────────────────────────

  /// 指派人候选多选（★ 审计 B1#3：此前是自由文本逗号输入，无候选人列表/校验）。
  Future<void> _manageAssignees() async {
    if (_busy) {
      return;
    }
    final List<String> candidates;
    try {
      candidates = (await widget.surface.domain.api.assignees(widget.fullName))
          .map((Map<String, dynamic> m) => ghStr(m, 'login'))
          .where((String s) => s.isNotEmpty)
          .toList(growable: false);
    } catch (error) {
      if (mounted) {
        OgLNotifier.of(context).warning(ogLUserError(error));
      }
      return;
    }
    if (!mounted) {
      return;
    }
    // 当前已指派但候选接口缺的登录名保留在列表里（避免保存时丢掉）。
    final List<String> all = <String>[
      ...candidates,
      for (final String login in _assignees)
        if (!candidates.contains(login)) login,
    ];
    final Set<String> chosen = <String>{..._assignees};
    // ★ 批2C #6：改为与 `_manageLabels` 同构——**弹窗内原地写**：`_dialogBusy`
    //   经 ValueListenableBuilder 驱动按钮/勾选禁用，成功才 pop，失败留在弹窗
    //   保留用户勾选。此前 `_dialogBusy.value` 读的是没人监听的 notifier
    //   （永远 false），且弹窗先关再写，失败后用户得重选一遍。
    Future<bool> saveInDialog(BuildContext dialogContext) async {
      final List<String> target = chosen.toList();
      final bool unchanged = target.length == _assignees.length &&
          target.every(_assignees.contains);
      if (unchanged && dialogContext.mounted) {
        Navigator.of(dialogContext).pop(true);
        return true;
      }
      final bool ok = await _runWrite(
        // i18n-allow: 日志领域标签（开发者上下文，非界面文案）
        '议题',
        _t('assigneesUpdated'),
        '#$_number',
        () => widget.surface.domain.api.updateIssueAssignees(
          widget.fullName,
          _number,
          assignees: target,
        ),
        dialogBusy: _dialogBusy,
      );
      if (ok && mounted) {
        setState(() => _assignees = target);
        OgLNotifier.of(context).info(_t('assigneesUpdated'));
        if (dialogContext.mounted) {
          Navigator.of(dialogContext).pop(true);
        }
      }
      return ok;
    }

    await ogLShowDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setLocal) {
          return ValueListenableBuilder<bool>(
            valueListenable: _dialogBusy,
            builder: (BuildContext context, bool busy, Widget? _) =>
                AlertDialog(
              title: Text(_t('assignees')),
              content: SizedBox(
                width: double.maxFinite,
                child: all.isEmpty
                    ? Text(_t('assigneesHint'))
                    // ★ perf_audit 禁止 shrinkWrap：有界高度 + 滚动列（内容少时高度自适应）。
                    : ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight:
                              MediaQuery.sizeOf(dialogContext).height * 0.5,
                        ),
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              for (final String login in all)
                                CheckboxListTile(
                                  value: chosen.contains(login),
                                  dense: true,
                                  title: Text(login),
                                  onChanged: busy
                                      ? null
                                      : (bool? value) {
                                          setLocal(() {
                                            if (value ?? false) {
                                              chosen.add(login);
                                            } else {
                                              chosen.remove(login);
                                            }
                                          });
                                        },
                                ),
                            ],
                          ),
                        ),
                      ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: busy
                      ? null
                      : () => Navigator.of(dialogContext).pop(false),
                  child: Text(_t('cancel')),
                ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () => unawaited(saveInDialog(dialogContext)),
                  child: Text(_t('save')),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// 里程碑管理（★ 审计 B1#1/#2：列表 / 新建 / 改名 / 关闭重开 / 删除）。
  ///
  /// 读写都经 `GhApiMilestonesMixin`；弹窗内的列表状态与操作进度由
  /// [OgLIssueMilestonesDialog] 持有，成功后回调刷新当前议题详情。
  Future<void> _manageMilestones() async {
    if (_busy) {
      return;
    }
    await ogLShowDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => OgLIssueMilestonesDialog(
        // ★ 批2C #8：管理里程碑对话框同样要拉全（分页循环），
        //   此前只拿第 1 页 100 条，删不到/改不到更早的里程碑。
        load: () async {
          final List<Map<String, dynamic>> all = <Map<String, dynamic>>[];
          const int perPage = 100;
          for (int page = 1; page <= 10; page++) {
            final List<Map<String, dynamic>> chunk =
                await widget.surface.domain.api.milestones(
              widget.fullName,
              state: 'all',
              perPage: perPage,
              page: page,
            );
            all.addAll(chunk);
            if (chunk.length < perPage) {
              break;
            }
          }
          return all;
        },
        create: (String title) async {
          await widget.surface.domain.api.createMilestone(
            widget.fullName,
            title: title,
          );
        },
        update: (int number, {String? title, bool? closed}) async {
          await widget.surface.domain.api.updateMilestone(
            widget.fullName,
            number,
            title: title,
            state: closed == null ? null : (closed ? 'closed' : 'open'),
          );
        },
        remove: (int number) =>
            widget.surface.domain.api.deleteMilestone(widget.fullName, number),
        onChanged: () {
          if (mounted) {
            unawaited(_loadIssueDetail());
          }
        },
      ),
    );
  }

  /// 里程碑选择（★ 审计 B1#1/#2：详情只读展示 → 现在可设置/清除）。
  Future<void> _manageMilestone() async {
    if (_busy) {
      return;
    }
    final List<Map<String, dynamic>> list;
    try {
      // ★ 批2C #8：里程碑清单分页拉全（每页 100，与 `_manageLabels` 同写法）——
      //   此前只取第 1 页，>100 个里程碑时第 101 个之后既看不到也选不到。
      list = <Map<String, dynamic>>[];
      const int perPage = 100;
      for (int page = 1; page <= 10; page++) {
        if (!mounted) {
          break;
        }
        final List<Map<String, dynamic>> chunk = await widget.surface.domain.api
            .milestones(widget.fullName, perPage: perPage, page: page);
        list.addAll(chunk);
        if (chunk.length < perPage) {
          break;
        }
      }
    } catch (error) {
      if (mounted) {
        OgLNotifier.of(context).warning(ogLUserError(error));
      }
      return;
    }
    if (!mounted) {
      return;
    }
    final int? current = _milestoneNumber;
    final Object? picked = await ogLShowDialog<Object>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('milestone')),
        content: SizedBox(
          width: double.maxFinite,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.5,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  ListTile(
                    title: const Text('—'),
                    trailing: current == null
                        ? const Icon(OgLIcons.check, size: OgLIconSize.sm)
                        : null,
                    onTap: () => Navigator.of(dialogContext).pop(0),
                  ),
                  for (final Map<String, dynamic> m in list)
                    ListTile(
                      title: Text(ghStr(m, 'title'),
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                      trailing: current == ghInt(m, 'number')
                          ? const Icon(OgLIcons.check, size: OgLIconSize.sm)
                          : null,
                      onTap: () =>
                          Navigator.of(dialogContext).pop(ghInt(m, 'number')),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(_t('cancel')),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) {
      return;
    }
    final int selected = picked as int;
    final int? target = selected <= 0 ? null : selected;
    if (target == current) {
      return;
    }
    final bool ok = await _runWrite(
      // i18n-allow: 日志领域标签（开发者上下文，非界面文案）
      '议题',
      // ★ 批2C #7：日志动作不再只写名词「里程碑」，用既有键组合出动作语义。
      _t('milestone') + OgLI18n.instance.t('common', 'updated'),
      '#$_number',
      () => widget.surface.domain.api.setIssueMilestone(
        widget.fullName,
        _number,
        target,
      ),
      dialogBusy: _dialogBusy,
    );
    if (ok && mounted) {
      setState(() {
        final Map<String, dynamic> next = Map<String, dynamic>.from(_issue);
        if (target == null) {
          next.remove('milestone');
        } else {
          next['milestone'] = list.firstWhere(
            (Map<String, dynamic> m) => ghInt(m, 'number') == target,
            orElse: () => <String, dynamic>{'number': target},
          );
        }
        _issue = next;
      });
      // ★ 批2C #7：提示改为「里程碑 · 已更新」（既有键拼接，不新增 i18n 键）。
      OgLNotifier.of(context).info(
        '${_t('milestone')} · ${OgLI18n.instance.t('common', 'updated')}',
      );
    }
  }

  // ───────────────────────── 锁定 / 解锁 ─────────────────────────

  Future<void> _toggleLock() async {
    if (_busy) {
      return;
    }
    final bool locking = !_locked;
    final bool? confirmed = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(locking ? _t('lock') : _t('unlock')),
        content: Text(locking ? _t('lockConfirm') : _t('unlockConfirm')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(locking ? _t('lock') : _t('unlock')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    final bool ok = await _runWrite(
      // i18n-allow: 日志领域标签（开发者上下文，非界面文案）
      '议题',
      locking ? _t('locked') : _t('unlocked'),
      '#$_number',
      () => locking
          ? widget.surface.domain.api.lockIssue(widget.fullName, _number)
          : widget.surface.domain.api.unlockIssue(widget.fullName, _number),
    );
    if (ok) {
      if (!mounted) return;
      setState(() => _locked = locking);
      OgLNotifier.of(context).info(locking ? _t('locked') : _t('unlocked'));
    }
  }

  // ───────────────────────── 评论编辑 / 删除 ─────────────────────────

  Future<void> _showCommentActions(Map<String, dynamic> comment) async {
    final String action = await ogLShowSheet<String>(
          context: context,
          builder: (BuildContext sheetContext) => SafeArea(
            top: false,
            // 矮窗（横屏/分屏）下 5 行 + 标题会超过默认 9/16 高度上限 → 可滚动。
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
                        _t('commentMenu'),
                        style: Theme.of(sheetContext).textTheme.titleMedium,
                      ),
                    ),
                  ),
                  _Md1Row(
                    title: _t('commentEdit'),
                    leading: const Icon(OgLIcons.editOutlined),
                    onTap: () => Navigator.of(sheetContext).pop('edit'),
                  ),
                  _Md1Row(
                    title: _t('delete'),
                    leading: const Icon(OgLIcons.delete),
                    onTap: () => Navigator.of(sheetContext).pop('delete'),
                  ),
                  const SizedBox(height: OgLSpace.sm),
                ],
              ),
            ),
          ),
        ) ??
        '';
    if (!mounted || action.isEmpty) {
      return;
    }
    if (action == 'edit') {
      await _editComment(comment);
    } else if (action == 'delete') {
      await _deleteComment(comment);
    }
  }

  Future<void> _editComment(Map<String, dynamic> comment) async {
    if (_busy) {
      return;
    }
    final int commentId = ghInt(comment, 'id');
    final controller =
        _editCommentCtrl = _takeCtrl(_editCommentCtrl, ghStr(comment, 'body'));
    Future<void> saveInDialog(BuildContext dialogContext) async {
      final String body = controller.text.trim();
      if (body.isEmpty) {
        if (context.mounted) {
          OgLNotifier.of(context).info(_t('commentRequired'));
        }
        return;
      }
      if (body.length > _kMaxCommentChars) {
        if (!context.mounted) {
          return;
        }
        OgLNotifier.of(context).warning(
          _t('commentTooLong', {
            'length': body.length,
            'max': _kMaxCommentChars,
          }),
        );
        return;
      }
      final bool ok = await _runWrite(
        // i18n-allow: 日志领域标签（开发者上下文，非界面文案）
        '议题',
        _t('commentEdited'),
        '#$_number',
        () => widget.surface.domain.api.updateIssueComment(
          widget.fullName,
          commentId,
          body: body,
        ),
        dialogBusy: _dialogBusy,
      );
      if (ok) {
        if (!mounted) return;
        OgLNotifier.of(context).info(_t('commentEdited'));
        // 先 pop 再刷新：刷新期间对话框已关，不存在「保存被二次点击」的窗口。
        if (dialogContext.mounted) {
          Navigator.of(dialogContext).pop(true);
        }
        await _commentsC().load();
        // ★ v30 批5-B（AB-12）：被编辑的那条刷新后淡入一次（正文换字有过渡）。
        if (mounted) {
          final Set<int> edited = <int>{commentId};
          setState(() {
            _freshComments
              ..clear()
              ..addAll(edited);
          });
          _markFresh(edited);
        }
      }
    }

    await ogLShowDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => OgLIssueEditCommentDialog(
        controller: controller,
        busy: _dialogBusy,
        onSave: saveInDialog,
      ),
    );
  }

  Future<void> _deleteComment(Map<String, dynamic> comment) async {
    if (_busy) {
      return;
    }
    final int commentId = ghInt(comment, 'id');
    final bool? confirmed = await ogLDangerConfirm(
      context: context,
      title: _t('delete'),
      body: _t('commentDeleteConfirm'),
      actionText: _t('delete'),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    final bool ok = await _runWrite(
      // i18n-allow: 日志领域标签（开发者上下文，非界面文案）
      '议题',
      _t('commentDeleted'),
      '#$_number',
      () => widget.surface.domain.api.deleteIssueComment(
        widget.fullName,
        commentId,
      ),
    );
    if (ok) {
      if (!mounted) return;
      setState(() {
        _commentCount = _commentCount > 0 ? _commentCount - 1 : 0;
        // ★ v30 批5-B（AB-12）：被删的那条先收拢（档位时长，档位 0 为 0），
        //   收拢完再整表刷新 —— 此前是"啪"地消失。
        _collapsingComments.add(commentId);
      });
      OgLNotifier.of(context).info(_t('commentDeleted'));
      await Future<void>.delayed(OgLAnim.medium(context));
      if (!mounted) return;
      // 不 setState：紧接着的 load() 会把这一行从数据里去掉。
      _collapsingComments.remove(commentId);
      await _commentsC().load();
    }
  }

  // ───────────────────────── 关闭 / 重开（既有） ─────────────────────────

  Future<void> _toggleState() async {
    if (_busy) {
      return;
    }
    final bool closing = _state != 'closed';
    final bool? confirmed = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(
          closing
              ? _t('closeIssue', {'number': _number})
              : _t('reopenIssue', {'number': _number}),
        ),
        content: Text(closing ? _t('closeHint') : _t('reopenHint')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(closing ? _t('close') : _t('reopen')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    final bool closingState = closing;
    final bool ok = await _runWrite(
      // i18n-allow: 日志领域标签（开发者上下文，非界面文案）
      '议题',
      closingState ? _t('closed') : _t('reopened'),
      '#$_number',
      () => widget.surface.domain.api.updateIssue(
        widget.fullName,
        _number,
        state: closingState ? 'closed' : 'open',
      ),
    );
    if (ok) {
      if (!mounted) return;
      setState(() => _state = closingState ? 'closed' : 'open');
    }
  }

  // ───────────────────────── 发表评论（既有） ─────────────────────────

  Future<void> _postComment() async {
    // 兜底：游客/锁定议题不发注定失败的请求。
    if (_viewerLogin.isEmpty || _locked) {
      return;
    }
    final String body = _comment.text.trim();
    if (body.isEmpty) {
      if (context.mounted) {
        OgLNotifier.of(context).info(_t('commentRequired'));
      }
      return;
    }
    // 护栏：GitHub 对评论正文有长度上限；本地先拦，避免把超大负载发出去
    // 后被服务端拒绝（浪费一次往返，且错误信息不如本地清晰）。
    if (body.length > _kMaxCommentChars) {
      if (!context.mounted) {
        return;
      }
      OgLNotifier.of(context).warning(
        _t('commentTooLong', {'length': body.length, 'max': _kMaxCommentChars}),
      );
      return;
    }
    if (_posting) {
      return;
    }
    setState(() => _posting = true);
    try {
      await widget.surface.domain.api.createIssueComment(
        widget.fullName,
        _number,
        body: body,
      );
      // i18n-allow: 日志领域标签（开发者上下文，非界面文案）
      OgLAppLog.instance.result('议题', _t('commentPosted'), '#$_number');
      if (!mounted) {
        return;
      }
      _comment.clear();
      // ★ v30 批5-B（AB-12）：发表前先记下已有评论 id，刷新后按 id 差集找出
      //   新增的那条，给它一次入场淡入（此前是整表重建、新评论"啪"地出现）。
      final Set<int> before = _commentIds();
      await _commentsC().load();
      if (!mounted) return;
      final Set<int> fresh = _commentIds().difference(before);
      setState(() {
        _commentCount++;
        _freshComments
          ..clear()
          ..addAll(fresh);
      });
      if (fresh.isNotEmpty) {
        _markFresh(fresh);
      }
      OgLNotifier.of(context).info(_t('commentPosted'));
    } catch (error) {
      OgLAppLog.instance.add(
        // i18n-allow: 日志领域标签（开发者上下文，非界面文案）
        '议题',
        _t('commentPostFailed', {'error': ogLUserError(error)}),
        severity: OgLNoticeSeverity.critical,
      );
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('commentFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _posting = false);
      }
    }
  }

  // ───────────────────────── 入口导航（菜单动作分派）─────────────────────────

  /// AppBar 的更多操作菜单（有权限才有可选项）：菜单项由 `issue_actions.dart`
  /// 的 `ogLIssueOverflowAction` 弹出并返回动作标识，这里只按标识分派。
  Future<void> _showOverflow() async {
    final String action = await ogLIssueOverflowAction(
      context: context,
      // 详情未回填时 state 为空：按「未关闭」处理（不能误显已关闭）。
      open: _state != 'closed',
      milestoneTitle: _milestoneTitle,
      labels: _labels,
      assignees: _assignees,
      locked: _locked,
    );
    if (!mounted || action.isEmpty) {
      return;
    }
    switch (action) {
      case 'edit':
        await _editIssue();
        break;
      case 'labels':
        await _manageLabels();
        break;
      case 'milestone':
        await _manageMilestone();
        break;
      case 'milestones':
        await _manageMilestones();
        break;
      case 'assignees':
        await _manageAssignees();
        break;
      case 'lock':
        await _toggleLock();
        break;
      case 'toggle':
        await _toggleState();
        break;
    }
  }

  /// 标签 / 指派人一行摘要（详情见 AppBar 更多操作；首屏不再铺 chip 墙）。
  Widget _metaSummaryRow(ThemeData theme, bool open) => ogLIssueMetaSummaryRow(
        theme,
        open: open,
        labelCount: _labels.length,
        assigneeCount: _assignees.length,
        locked: _locked,
      );

  /// 里程碑行（仅当数据带对象时插入；标题缺失不渲染空行）。
  List<Widget> _milestoneRows(ThemeData theme, Map<Object?, Object?> raw) =>
      ogLIssueMilestoneRows(theme, raw);

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // ★ 4批A P1-1：正文读本地镜像 _body（编辑成功后立即回显）。
    final String body = _body;
    // 详情未回填时 state 为空：按「未关闭」处理（不能误显已关闭）。
    final bool open = _state != 'closed';
    final bool canWrite = _canWrite == true;
    return Scaffold(
      // MD3 统一应用栏：OgLAppBar（PreferredSizeWidget），原生返回键 +
      // actions（进度 / 更多操作），不再用 body Column + Builder hack。
      appBar: OgLAppBar(
        title: widget.sharedTitleKey == null
            ? Text(ogLSharedNumberedTitle(_number, _title),
                maxLines: 1, overflow: TextOverflow.ellipsis)
            : OgLSharedTitle(
                tag: ogLSharedTagIssueTitle(widget.fullName, _number),
                child: Text(ogLSharedNumberedTitle(_number, _title),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
        actions: <Widget>[
          // 写操作异步期的页面级进度（锁/删评/开关等确认型写用；
          // 编辑/标签/指派/编评四类还在对话框内原地显示 spinner，F-01）。
          // ★ v30 批5-B（AB-14）：此前 `if (_busy)` 硬插 / 硬删（标题栏右侧
          //   控件会左右跳）；现在档位化淡入淡出 + 宽度收拢（档位 0 瞬时）。
          AnimatedSwitcher(
            duration: OgLAnim.fast(context),
            switchInCurve: OgLAnim.curve(context),
            switchOutCurve: OgLAnim.curve(context),
            transitionBuilder: (Widget child, Animation<double> animation) =>
                SizeTransition(
              sizeFactor: animation,
              axis: Axis.horizontal,
              alignment: Alignment.centerRight,
              child: FadeTransition(opacity: animation, child: child),
            ),
            layoutBuilder: (Widget? current, List<Widget> previous) => Stack(
              alignment: Alignment.center,
              children: <Widget>[
                ...previous,
                if (current != null) current,
              ],
            ),
            child: _busy
                ? const Padding(
                    key: ValueKey<String>('busy-spinner'),
                    padding: EdgeInsets.symmetric(horizontal: OgLSpace.sm),
                    child: SizedBox(
                      width: OgLIconSize.sm,
                      height: OgLIconSize.sm,
                      child: OgLInlineSpinner(),
                    ),
                  )
                : const SizedBox.shrink(key: ValueKey<String>('busy-none')),
          ),
          if (canWrite)
            IconButton(
              icon: const Icon(OgLIcons.moreVert),
              tooltip: _t('menu'),
              onPressed: _busy ? null : _showOverflow,
            ),
        ],
      ),
      body: OgLRefreshIndicator(
        // ★ 批2C #1：下拉刷新此前只重拉评论——状态 / 标题 / 正文 / 标签 /
        //   指派 / 评论数都来自详情接口，别处改动后刷新看不到。两者一起刷。
        onRefresh: () => Future.wait<void>(
          <Future<void>>[_commentsC().load(), _loadIssueDetail()],
        ),
        child: CustomScrollView(
          controller: _scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            // 头部（常量级）：标题 / 状态 / 标签 / 指派人 / 正文 / 操作按钮。
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg,
                OgLSpace.lg,
                OgLSpace.lg,
                0,
              ),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      _title,
                      style: theme.textTheme.titleLarge,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: OgLSpace.sm),
                    Row(
                      children: <Widget>[
                        // ★ v30 批5-B（AB-15）：关闭 / 重开后状态药丸此前文案与
                        //   色调同时硬换；现在两态淡入淡出（档位 0 瞬时）。
                        AnimatedSwitcher(
                          duration: OgLAnim.fast(context),
                          switchInCurve: OgLAnim.curve(context),
                          switchOutCurve: OgLAnim.curve(context),
                          layoutBuilder:
                              (Widget? current, List<Widget> previous) => Stack(
                            alignment: Alignment.centerLeft,
                            children: <Widget>[
                              ...previous,
                              if (current != null) current,
                            ],
                          ),
                          child: OgLStatusPill(
                            open ? _t('openNow') : _t('closed'),
                            key: ValueKey<bool>(open),
                            tone: open ? OgLTone.primary : OgLTone.neutral,
                          ),
                        ),
                        const SizedBox(width: OgLSpace.sm),
                        Expanded(
                          child: Text(
                            _t('openedBy', {
                              'author': ghLogin(_issue).isEmpty
                                  ? OgLI18n.instance.t('common', 'unknown')
                                  : ghLogin(_issue),
                              'time': ogLIssueRelativeTime(
                                  ghStr(_issue, 'created_at')),
                            }),
                            style: theme.textTheme.bodySmall,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: OgLSpace.sm),
                    // 批 1 · A 席 P1-5：标签 / 指派 / 开关都已在 AppBar
                    // 更多操作里，头部只留一行摘要，评论更早进入首屏。
                    // ★ v30 批5-B（AB-15）：摘要行（标签 N · 指派 N · 已锁定）
                    //   此前是整串硬换；按内容 key 做档位化淡入。
                    AnimatedSwitcher(
                      duration: OgLAnim.fast(context),
                      switchInCurve: OgLAnim.curve(context),
                      switchOutCurve: OgLAnim.curve(context),
                      layoutBuilder: (Widget? current, List<Widget> previous) =>
                          Stack(
                        alignment: Alignment.centerLeft,
                        children: <Widget>[
                          ...previous,
                          if (current != null) current,
                        ],
                      ),
                      child: KeyedSubtree(
                        key: ValueKey<String>(
                          'meta-$open-${_labels.length}-${_assignees.length}-'
                          '$_locked',
                        ),
                        child: _metaSummaryRow(theme, open),
                      ),
                    ),
                    // 里程碑：仅在数据里带 milestone 时展示，缺口不占位。
                    // ★ v30 批5-B（AB-17）：改为**固定槽位 + AnimatedSize**
                    //   （此前条件插入：里程碑出现 / 消失时头部硬跳）。
                    AnimatedSize(
                      duration: OgLAnim.medium(context),
                      curve: OgLAnim.curve(context),
                      alignment: Alignment.topCenter,
                      child: switch (_issue['milestone']) {
                        final Map<Object?, Object?> milestone => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: _milestoneRows(theme, milestone),
                          ),
                        _ => const SizedBox(width: double.infinity),
                      },
                    ),
                    const SizedBox(height: OgLSpace.md),
                    // ★ v30 批5-B（AB-17）：正文卡同样改为固定槽位 + 过渡
                    //   （编辑成功把正文清空 / 首次回填时不再硬出现 / 硬消失）。
                    AnimatedSize(
                      duration: OgLAnim.medium(context),
                      curve: OgLAnim.curve(context),
                      alignment: Alignment.topCenter,
                      child: body.trim().isEmpty
                          ? const SizedBox(width: double.infinity)
                          : Card(
                              elevation: 0,
                              color: theme.colorScheme.surfaceContainerLow,
                              shape: RoundedRectangleBorder(
                                borderRadius: OgLRadius.cMd,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(OgLSpace.md),
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxHeight: 160),
                                  child: SingleChildScrollView(
                                    child: ReadmeView(
                                      markdown: body,
                                      // 无分支信息：用 HEAD（GitHub 解析成默认分支），
                                      // 至少相对链接 / 锚点能打开而不是弹"链接无效"。
                                      linkBase: githubBlobBase(widget.fullName),
                                      // 正文里的相对图（`![](docs/a.png)`）按仓库 raw 取，
                                      // 否则一律退化成一串「（图：a.png）」文案。
                                      imageBase: githubRawBase(widget.fullName),
                                      onInvalidLink: (String m) =>
                                          OgLNotifier.of(context).warning(m),
                                      onOpenLink: (Uri uri) {
                                        // i18n-allow: 日志领域标签（开发者上下文，非界面文案）
                                        unawaited(
                                            openExternalLink(uri, tag: '议题'));
                                      },
                                      onOpenImage: (BuildContext ctx,
                                              ReadmeImageSource source,
                                              String alt,
                                              String? tag) =>
                                          showReadmeImageViewer(ctx,
                                              source: source,
                                              alt: alt,
                                              heroTag: tag),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                    ),
                    const SizedBox(height: OgLSpace.sm),
                    const Divider(height: 1),
                    const SizedBox(height: OgLSpace.md),
                    Row(
                      children: <Widget>[
                        Text(
                          _t('commentCount', {'count': _commentCount}),
                          style: theme.textTheme.titleMedium,
                        ),
                      ],
                    ),
                    const SizedBox(height: OgLSpace.sm),
                  ],
                ),
              ),
            ),
            // 评论：按需构建（评论可以很多）。
            OgLAsyncSliver<List<Map<String, dynamic>>>(
              controller: _commentsC(),
              padding: const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
              emptyIcon: OgLIcons.chatBubbleOutline,
              emptyText: _t('noComments'),
              // 批 1a：接真——滚动到评论输入区并聚焦。评论列表很长时
              // 输入框在视口外，需先确保可见再请求焦点。
              emptyAction: FilledButton.tonal(
                onPressed: () => unawaited(_focusComposer()),
                child: Text(
                  OgLI18n.instance.t('common', 'emptyActionWriteComment'),
                ),
              ),
              itemCountOf: (List<Map<String, dynamic>> comments) =>
                  comments.length,
              itemBuilder: (
                BuildContext context,
                List<Map<String, dynamic>> comments,
                int index,
              ) {
                final Map<String, dynamic> comment = comments[index];
                final int commentId = ghInt(comment, 'id');
                final bool collapsing = _collapsingComments.contains(commentId);
                Widget card = OgLIssueCommentCard(
                  comment: comment,
                  // 评论正文同样按仓库 raw 解析相对图（分支未知 → HEAD）。
                  imageBase: githubRawBase(widget.fullName),
                  isMine: ghLogin(comment) == _viewerLogin &&
                      _viewerLogin.isNotEmpty,
                  canManage: canWrite ||
                      (_viewerLogin.isNotEmpty &&
                          ghLogin(comment) == _viewerLogin),
                  onMenu: () => unawaited(_showCommentActions(comment)),
                );
                // ★ v30 批5-B（AB-12）：新增 / 被编辑的评论淡入一次
                //   （`_freshComments` 播完即撤，滚动回收不会重播）。
                if (_freshComments.contains(commentId)) {
                  card = OgLReveal(
                    delay: OgLAnim.staggerOf(context, 0),
                    child: card,
                  );
                }
                return KeyedSubtree(
                  key: ValueKey<String>('comment-$commentId'),
                  // ★ v30 批5-B（AB-12）：删除中的那一行收拢到 0 高（收拢完
                  //   页面再 `load()` 把它从数据里去掉）；档位 0 瞬时。
                  child: AnimatedSize(
                    duration: OgLAnim.medium(context),
                    curve: OgLAnim.curve(context),
                    alignment: Alignment.topCenter,
                    child: collapsing
                        ? const SizedBox(width: double.infinity)
                        : card,
                  ),
                );
              },
            ),
            // 发表评论（尾部）：输入框 + 提交按钮。
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SizedBox(height: OgLSpace.lg),
                    const Divider(height: 1),
                    OgLSectionHeader(_t('postComment'), inset: true),
                    TextField(
                      controller: _comment,
                      focusNode: _commentFocus,
                      minLines: 3,
                      maxLines: 8,
                      // 游客或锁定议题不可输入（此前可点，必然 401/403）。
                      enabled: !_posting && _viewerLogin.isNotEmpty && !_locked,
                      decoration: InputDecoration(
                        hintText: _t('commentHint'),
                        helperText: _t('commentMarkdownHint'),
                      ),
                    ),
                    const SizedBox(height: OgLSpace.sm),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      // ★ v30 批5-B（AB-13）：提交中此前只有文案变化（无 spinner、
                      //   无过渡）；与 `new_issue` 对齐补行内转圈 + 两态淡入。
                      child: FilledButton(
                        onPressed: (_posting || _viewerLogin.isEmpty || _locked)
                            ? null
                            : _postComment,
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
                          child: _posting
                              ? Row(
                                  key: const ValueKey<String>('posting'),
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
                                    Text(_t('posting')),
                                  ],
                                )
                              : Text(
                                  _t('postComment'),
                                  key: const ValueKey<String>('idle'),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: OgLSpace.xl)),
          ],
        ),
      ),
    );
  }
}
