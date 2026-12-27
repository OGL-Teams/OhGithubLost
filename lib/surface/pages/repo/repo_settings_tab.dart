/// L3 展示级 · 仓库页「设置」标签切片（`lib/surface/pages/repo/`）。
///
/// 由 `repo_page.dart` 拆出：只依赖 [repo_shared] 与公共层。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../controller/feedback/error_presenter.dart';
import '../../controller/feedback/notifier.dart';
import '../../controller/feedback/overlays.dart';
import '../../controller/format/gh_format.dart';
import '../../controller/notice_center.dart';
import '../../core/i18n/og_l_i18n.dart';
import '../../surface_bridge.dart';
import '../../types.dart';
import '../../view/async/async_view.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_radius.dart';
import '../../view/tokens/og_l_space.dart';
import '../../view/widgets/rows/og_l_list.dart';
import '../../view/widgets/settings/settings_group.dart';
import './repo_shared.dart';

class RepoSettingsTab extends StatefulWidget {
  const RepoSettingsTab({
    required this.surface,
    required this.repo,
    required this.onRepoChanged,
    super.key,
  });

  final SurfaceBridge surface;
  final GhRepo repo;
  final ValueChanged<GhRepo> onRepoChanged;

  @override
  State<RepoSettingsTab> createState() => RepoSettingsTabState();
}

class RepoSettingsTabState extends State<RepoSettingsTab>
    with AutomaticKeepAliveClientMixin {
  late final TextEditingController _name =
      TextEditingController(text: widget.repo.name);
  final TextEditingController _cname = TextEditingController();

  /// 仓库描述的临时值（点击行弹编辑框，确认后落状态，保存时提交）。
  String? _descriptionValue;

  /// 主页 URL 的临时值。
  String? _homepageValue;

  /// Topics 的临时值（已归一化的小写列表）。
  List<String> _topicsValue = const <String>[];

  /// 仓库对象是否真的带 topics 字段（列表/搜索入口可能没有）。
  bool _topicsKnown = false;

  bool _busy = false;
  Future<Map<String, dynamic>?>? _pagesFuture;

  /// 自定义域名的初始值（异步读回后记录，用于脏检查）。
  String? _cnameInitial;

  String get _full => widget.repo.fullName;

  /// 所有可编辑草稿（仓库名 / 描述 / 主页 / Topics / CNAME）是否有未保存改动；
  /// 可见性开关即时生效带确认，不进入草稿。CNAME 初始值未读回时非空输入也算脏。
  ///
  /// ★ audit15 b1c #64：名称 / 描述 / 主页按 **trim 后**比较——纯首尾空白
  ///   不是改动（且保存时本来就会 trim），否则会误报"有未保存修改"。
  bool get _dirty =>
      _name.text.trim() != widget.repo.name.trim() ||
      (_descriptionValue ?? '').trim() !=
          (widget.repo.description ?? '').trim() ||
      (_homepageValue ?? '').trim() != (widget.repo.homepage ?? '').trim() ||
      _topicsValue.join(',') != _topicsOf(widget.repo).join(',') ||
      _cname.text.trim() != (_cnameInitial ?? '').trim();

  /// 返回前的「放弃确认」（复用 `code_editor_page` 分片的既有文案，语义一致）。
  Future<bool?> _confirmDiscard() => ogLConfirmDiscardChanges(context);

  void _onFieldChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant RepoSettingsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 仓库改名（fullName 变化）：分支下拉/Pages 未来缓存都是按旧路径取的。
    // Pages 在 _saveBasic 里已按新路径重建；分支缓存一并作废。
    if (oldWidget.repo.fullName != widget.repo.fullName) {
      _branchesFuture = null;
      // ★ audit15 b1c #63：改名后 CNAME 仍显示**旧仓库**的自定义域名（新仓库
      //   可能根本没有），且 `_cnameInitial` 还是旧值 → 脏判定也失真。
      //   这里清空并按新全名重新读回。
      _cnameInitial = null;
      _cname.clear();
      unawaited(_loadCname());
    }
    // ★ 3批C P1-1：fresh 仓库对象晚到/更新时，同步「用户尚未改动」的字段，
    //   避免把旧/空 topics、description 回写覆盖服务端。
    if (oldWidget.repo != widget.repo) {
      // ★ audit15 b1c #8/#9：`_name` 此前**没有**做"未改动同步"——服务端改名
      //   （或详情晚到拿到另一个名字）后 `_name.text` 仍停在旧值，`_dirty`
      //   因此恒为真 → PopScope 每次返回都弹「放弃修改？」，用户明明没改。
      //   只在"用户没动过名称"（文本仍等于旧仓库名）时才跟随，草稿不覆盖。
      if (_name.text == oldWidget.repo.name && widget.repo.name.isNotEmpty) {
        _name.text = widget.repo.name;
      }
      if (_descriptionValue == (oldWidget.repo.description ?? '')) {
        _descriptionValue = widget.repo.description ?? '';
      }
      if (_homepageValue == (oldWidget.repo.homepage ?? '')) {
        _homepageValue = widget.repo.homepage ?? '';
      }
      if (_topicsValue.join(',') == _topicsOf(oldWidget.repo).join(',')) {
        _topicsValue = _topicsOf(widget.repo);
      }
      if (widget.repo.raw.containsKey('topics')) {
        _topicsKnown = true;
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _name.addListener(_onFieldChanged);
    _cname.addListener(_onFieldChanged);
    _descriptionValue = widget.repo.description ?? '';
    _homepageValue = widget.repo.homepage ?? '';
    _topicsValue = _topicsOf(widget.repo);
    _topicsKnown = widget.repo.raw.containsKey('topics');
    _pagesFuture = _loadPages();
    unawaited(_loadCname());
  }

  @override
  void dispose() {
    _name.removeListener(_onFieldChanged);
    _cname.removeListener(_onFieldChanged);
    _name.dispose();
    _cname.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>?> _loadPages([String? fullName]) async {
    try {
      return await widget.surface.domain.api.pagesInfo(fullName ?? _full);
    } on GhNotFoundException {
      // 只有 404 才是「未启用 Pages」；403/限流/断网照常抛出交给错误分支。
      return null;
    }
  }

  Future<void> _loadCname() async {
    try {
      final String? cname = await widget.surface.domain.api.readCname(_full);
      if (mounted && cname != null) {
        setState(() {
          _cnameInitial = cname;
          // 用户在异步读回前已经输入时，不覆盖其草稿。
          if (_cname.text.isEmpty) {
            _cname.text = cname;
          }
        });
      }
    } catch (_) {
      // 大多数仓库没有自定义域名。
    }
  }

  Future<void> _saveBasic() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final GhRepo updated = await widget.surface.domain.api.updateRepo(
        _full,
        name: _name.text.trim().isEmpty ? null : _name.text.trim(),
        description: _descriptionValue?.trim() ?? '',
        homepage: _homepageValue?.trim() ?? '',
      );
      // ★ 6B P0：topics 必须单独 PUT /topics（PATCH /repos 会静默忽略）。
      // ★ F11：回填以 PUT /topics 的返回值为准——`updated` 是 PATCH 时的旧快照，
      //   拿它的 topics 回填会把刚保存的新值又盖回旧值（用户看到「保存后丢了」）。
      // ★ 审计 b2c #31（v28.13）：改名与 topics 同一次保存时，topics 的 PUT
      //   必须打到**新** fullName 上；此前仍用旧 `_full` → 405/404。
      final String afterFull =
          updated.fullName.isEmpty ? _full : updated.fullName;
      // ★ audit15 b1c #58：PATCH 一旦成功，改名/描述/主页**已经生效**。
      //   此前整段回填放在 PUT topics 之后 —— 若 topics 失败就走 catch，
      //   界面仍显示旧名（顶部标题 via onRepoChanged 也没更新）→ 用户看到
      //   「保存失败」但服务端其实已改名。现在 PATCH 成功即回填 + 通知父页，
      //   topics 失败只报 topics 的失败（已有的改名不丢）。
      OgLAppLog.instance.result('仓库', repoT('basicInfoUpdated'), _full);
      if (mounted) {
        setState(() {
          // 服务端返回值回显：改名（可能被规范化）与其余字段一并刷新。
          if (_name.text != updated.name) {
            _name.text = updated.name;
          }
          _descriptionValue = updated.description ?? '';
          _homepageValue = updated.homepage ?? '';
          // 改名后 Pages 地址随仓库路径变化，按新路径重新拉取。
          _pagesFuture = _loadPages(updated.fullName);
        });
        widget.onRepoChanged(updated);
      }
      List<String>? savedTopics;
      if (_topicsKnown) {
        // ★ v28.4（审计 A#12）：话题保存走领域端口（DomainResult 结果化）。
        final tr = await widget.surface.domain.repoPorts
            .updateTopics(afterFull, _topicsValue);
        if (tr.isOk) {
          savedTopics = tr.valueOrNull;
        } else {
          throw tr.errorOrNull ?? StateError('topics');
        }
      }
      if (mounted) {
        setState(() {
          if (savedTopics != null) {
            _topicsValue = savedTopics;
            _topicsKnown = true;
          } else {
            _topicsValue = _topicsOf(updated);
            if (updated.raw.containsKey('topics')) {
              _topicsKnown = true;
            }
          }
        });
        OgLNotifier.of(context).success(repoT('saved'));
      }
    } catch (error) {
      _notifyError('saveFailed', error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 从仓库 raw 里取 topics（不扩展 GhRepo 模型）。
  static List<String> _topicsOf(GhRepo repo) {
    final Object? topics = repo.raw['topics'];
    if (topics is List<Object?>) {
      return topics.whereType<String>().toList(growable: false);
    }
    return const <String>[];
  }

  /// 归一化 Topics 输入：GitHub 只接受小写字母 / 数字 / 连字符。
  ///
  /// 返回（合法列表, 被丢弃的个数）；空串、重复项都收掉。
  static (List<String>, int) _normalizeTopics(String input) {
    final RegExp valid = RegExp(r'^[a-z0-9][a-z0-9-]*$');
    final List<String> result = <String>[];
    int dropped = 0;
    for (final String raw in input.split(RegExp(r'[,\s]+'))) {
      final String topic = raw.trim().toLowerCase();
      if (topic.isEmpty) {
        continue;
      }
      if (!valid.hasMatch(topic) || result.contains(topic)) {
        dropped++;
        continue;
      }
      result.add(topic);
    }
    return (result, dropped);
  }

  /// 弹多行编辑框；确认返回输入值，取消返回 null。
  Future<String?> _promptText({
    required String title,
    required String hint,
    required String initial,
    int maxLines = 3,
    TextInputType? keyboardType,
  }) {
    final TextEditingController controller =
        TextEditingController(text: initial);
    return ogLShowDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          maxLines: maxLines,
          autofocus: true,
          keyboardType: keyboardType,
          decoration: InputDecoration(
            hintText: hint,
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(repoT('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: Text(repoT('confirm')),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }

  /// 统一失败提示：取当前语言的人话错误，带 mounted 守卫。
  void _notifyError(String key, Object error) {
    if (mounted) {
      OgLNotifier.of(context).warning(
        repoT(key, {'error': ogLUserError(error)}),
      );
    }
  }

  /// 危险操作确认框：标题 + 后果说明 + 可选红色确认按钮。
  Future<bool?> _confirmDanger({
    required String title,
    required String message,
    String? confirmLabel,
    bool destructive = true,
  }) {
    return ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(repoT('cancel')),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: Theme.of(dialogContext).colorScheme.error,
                  )
                : null,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmLabel ?? repoT('confirm')),
          ),
        ],
      ),
    );
  }

  /// 仓库描述：行控件点开编辑框，确认落状态（随「保存基本信息」提交）。
  Future<void> _editDescription() async {
    final String? next = await _promptText(
      title: repoT('editDescription'),
      hint: repoT('editDescriptionDesc'),
      initial: _descriptionValue ?? '',
      maxLines: 4,
    );
    if (next == null || !mounted) {
      return;
    }
    setState(() => _descriptionValue = next);
  }

  /// 主页 URL：同描述模式。
  Future<void> _editHomepage() async {
    final String? next = await _promptText(
      title: repoT('editHomepage'),
      hint: repoT('editHomepageDesc'),
      initial: _homepageValue ?? '',
      maxLines: 1,
      keyboardType: TextInputType.url,
    );
    if (next == null || !mounted) {
      return;
    }
    setState(() => _homepageValue = next);
  }

  /// Topics：逗号 / 空格分隔 → 归一化 → 回显 chips。
  Future<void> _editTopics() async {
    final String? next = await _promptText(
      title: repoT('editTopics'),
      hint: repoT('editTopicsDesc'),
      initial: _topicsValue.join(', '),
      maxLines: 2,
    );
    if (next == null || !mounted) {
      return;
    }
    final (List<String> topics, int dropped) = _normalizeTopics(next);
    setState(() => _topicsValue = topics);
    if (dropped > 0) {
      OgLNotifier.of(context)
          .info(repoT('topicsInvalidIgnored', {'count': dropped}));
    }
  }

  /// 可见性切换（**危险操作**：二次确认 + 影响面说明）。
  Future<void> _setVisibility(bool priv) async {
    if (_busy) {
      return;
    }
    if (priv == widget.repo.isPrivate) {
      return;
    }
    final bool? confirmed = await _confirmDanger(
      title: repoT('visibility'),
      message: priv
          ? repoT('visibilityChangeConfirmPrivate', {'full': _full})
          : repoT('visibilityChangeConfirmPublic', {'full': _full}),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      final GhRepo updated =
          await widget.surface.domain.api.updateRepo(_full, private: priv);
      OgLAppLog.instance.result('仓库', repoT('visibilityChanged'), _full);
      if (mounted) {
        widget.onRepoChanged(updated);
        OgLNotifier.of(context).success(repoT('visibilityChanged'));
      }
    } catch (error) {
      _notifyError('saveFailed', error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 转移仓库（**危险操作**：二次确认 + 输入目标账号名）。
  Future<void> _transferRepo() async {
    if (_busy) {
      return;
    }
    final String? owner = await _promptText(
      title: repoT('transferTitle'),
      hint: repoT('transferNewOwnerLabel'),
      initial: '',
      maxLines: 1,
    );
    if (owner == null || !mounted) {
      return;
    }
    final String target = owner.trim();
    if (target.isEmpty) {
      OgLNotifier.of(context).info(repoT('transferNewOwnerRequired'));
      return;
    }
    final bool? confirmed = await _confirmDanger(
      title: repoT('transferTitle'),
      message: '${repoT('transferDesc', {'full': _full})}\n\n'
          '${repoT('transferWarning')}\n${repoT('transferTo', {
            'owner': target
          })}',
      confirmLabel: repoT('transferTo', {'owner': target}),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.surface.domain.api.transferRepo(_full, newOwner: target);
      OgLAppLog.instance.result(
        '仓库',
        repoT('transferred', {'owner': target}),
        _full,
      );
      if (mounted) {
        // 202 = 待对方接受，仓库此刻仍在本账号名下；不退出详情页，
        // 不谎称已换址（B3-A-05）。
        OgLNotifier.of(context)
            .success(repoT('transferred', {'owner': target}));
      }
    } catch (error) {
      _notifyError('transferFailed', error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 分支列表（默认分支下拉用；懒加载一次）。
  Future<List<GhBranch>>? _branchesFuture;

  /// 设置默认分支（GitHub 侧 PATCH default_branch）。
  Future<void> _setDefaultBranch(String branch) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final GhRepo updated = await widget.surface.domain.api.updateRepo(
        _full,
        defaultBranch: branch,
      );
      if (mounted) {
        widget.onRepoChanged(updated);
        OgLNotifier.of(context).success(repoT('saved'));
      }
    } catch (error) {
      _notifyError('saveFailed', error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 归档 / 取消归档（归档后仓库只读，属重要状态变更）。
  Future<void> _toggleArchive() async {
    if (_busy) {
      return;
    }
    final bool target = !widget.repo.isArchived;
    final bool? ok = await _confirmDanger(
      title: target ? repoT('archiveRepo') : repoT('unarchiveRepo'),
      message: target ? repoT('archiveConfirm') : repoT('unarchiveConfirm'),
      confirmLabel: OgLI18n.instance.t('common', 'confirm'),
      destructive: false,
    );
    if (ok != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      final GhRepo updated = await widget.surface.domain.api.updateRepo(
        _full,
        archived: target,
      );
      if (mounted) {
        widget.onRepoChanged(updated);
        OgLNotifier.of(context).success(repoT('saved'));
      }
    } catch (error) {
      _notifyError('saveFailed', error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _saveCname() async {
    if (_busy) {
      return;
    }
    final String domain = _cname.text.trim();
    if (domain.isEmpty) {
      OgLNotifier.of(context).info(repoT('domainRequired'));
      return;
    }
    setState(() => _busy = true);
    // 列表/搜索来的 repo 可能没有 defaultBranch（空串）。空串原样放进 PATCH body
    // 会 422；传 null 让服务端走默认分支（读路径本来就忽略空串）。
    final String? cnameBranch =
        widget.repo.defaultBranch.isEmpty ? null : widget.repo.defaultBranch;
    try {
      final GhContent? existing = await widget.surface.domain.api
          .content(_full, 'CNAME', branch: cnameBranch);
      if (existing == null) {
        await widget.surface.domain.api.putContent(
          _full,
          'CNAME',
          content: '$domain\n',
          message: 'chore: configure custom domain',
          branch: cnameBranch,
        );
      } else {
        final GhWriteResult result =
            await widget.surface.domain.api.putContentLocked(
          _full,
          'CNAME',
          content: '$domain\n',
          message: 'chore: configure custom domain',
          baseSha: existing.sha,
          branch: cnameBranch,
        );
        if (!result.ok) {
          // ★ 4A P1-5：detail 里是领域层原始异常文本，界面只放人话，
          //   原始值进日志（此前直接把「写入失败：NetException…」显示给用户）。
          if (result.detail != null) {
            OgLAppLog.instance.add(
              'CNAME',
              result.detail!,
              severity: OgLNoticeSeverity.warning,
            );
          }
          if (mounted) {
            OgLNotifier.of(context).warning(
              repoT('cnameSaveFailed', {
                'error': ogLUserError(
                  result.detail ?? ghWriteConflictText(result.conflict),
                ),
              }),
            );
          }
          return;
        }
      }
      OgLAppLog.instance.result('仓库', repoT('cnameSaved'), domain);
      if (mounted) {
        setState(() {
          _cname.text = domain;
          _cnameInitial = domain;
        });
        OgLNotifier.of(context).success(repoT('cnameSavedShort'));
      }
    } catch (error) {
      _notifyError('cnameSaveFailed', error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 启用 / 停用 Pages：统一成功与失败反馈，并重新拉取状态。
  Future<void> _setPagesEnabled(bool enable) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      if (enable) {
        await widget.surface.domain.api
            .enablePages(_full, branch: widget.repo.defaultBranch);
      } else {
        await widget.surface.domain.api.disablePages(_full);
      }
      OgLAppLog.instance.result(
          '仓库', repoT(enable ? 'pagesEnabled' : 'pagesDisabledHint'), _full);
      if (mounted) {
        setState(() => _pagesFuture = _loadPages());
        OgLNotifier.of(context).success(
          repoT(enable ? 'pagesEnabledHint' : 'pagesDisabledHint'),
        );
      }
    } catch (error) {
      _notifyError(enable ? 'enableFailed' : 'disableFailed', error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 删除仓库（**危险操作**：说明后果 + 输入仓库名才放行）。
  Future<void> _deleteRepo() async {
    if (_busy) {
      return;
    }
    final TextEditingController typed = TextEditingController();
    bool matched = false;
    final bool? confirmed = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) =>
            AlertDialog(
          title: Text(repoT('deleteRepo')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(repoT('deleteRepoDesc', {'full': _full})),
              const SizedBox(height: OgLSpace.md),
              Text(repoT('deleteTypeConfirm', {'name': widget.repo.name})),
              const SizedBox(height: OgLSpace.sm),
              TextField(
                controller: typed,
                autofocus: true,
                onChanged: (String value) {
                  final bool next = value.trim() == widget.repo.name;
                  if (next != matched) {
                    setDialogState(() => matched = next);
                  }
                },
                decoration: InputDecoration(hintText: widget.repo.name),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(repoT('cancel')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
              ),
              onPressed:
                  matched ? () => Navigator.of(dialogContext).pop(true) : null,
              child: Text(repoT('deleteForever')),
            ),
          ],
        ),
      ),
    ).whenComplete(typed.dispose);
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.surface.domain.api.deleteRepo(_full);
      OgLAppLog.instance.add('仓库', repoT('repoDeleted', {'full': _full}),
          severity: OgLNoticeSeverity.warning);
      if (mounted) {
        // 带返回值：调用方（首页 / 搜索）据此刷新，已删仓库不再留在列表里。
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      _notifyError('deleteRepoFailed', error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 字段标题下的只读预览（空值显示提示文案）。
  Widget _fieldPreview(String value, String hint) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding:
          const EdgeInsets.fromLTRB(OgLSpace.lg, 0, OgLSpace.lg, OgLSpace.sm),
      child: Text(
        value.trim().isEmpty ? hint : value,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  // ★ 保持存活：TabBarView 会销毁不可见标签页。本页表单是 State 级草稿
  //   （输入到一半的改名/描述/homepage/topics/CNAME），被销毁即静默丢失，
  //   PopScope 的「放弃修改？」拦截也随之失效。切走不销毁。
  @override
  bool get wantKeepAlive => true;

  /// 设置页顶部的仓库概览卡：一眼确认正在修改哪个仓库（名称 / 可见性 /
  /// 默认分支 / 体量），避免在长表单里"改错仓库"。
  Widget _settingsOverview(ThemeData theme) {
    final ColorScheme scheme = theme.colorScheme;
    Widget metric(IconData icon, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: OgLIconSize.xs, color: scheme.onSurfaceVariant),
            const SizedBox(width: OgLSpace.xxs),
            Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        );
    return Container(
      padding: const EdgeInsets.all(OgLSpace.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: OgLRadius.cLg,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                widget.repo.isPrivate
                    ? OgLIcons.lockOutline
                    : OgLIcons.folderOutlined,
                size: OgLIconSize.md,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: OgLSpace.sm),
              Expanded(
                child: Text(
                  widget.repo.fullName,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              OgLStatusPill(
                widget.repo.isPrivate
                    ? repoT('privateRepo')
                    : OgLI18n.instance.t('gists_page', 'public'),
              ),
            ],
          ),
          const SizedBox(height: OgLSpace.sm),
          Wrap(
            spacing: OgLSpace.md,
            runSpacing: OgLSpace.xxs,
            children: <Widget>[
              metric(OgLIcons.starBorder, '${widget.repo.stars}'),
              metric(
                OgLIcons.callSplit,
                '${widget.repo.forks}',
              ),
              metric(
                OgLIcons.accountTreeOutlined,
                '${repoT('defaultBranchLabel')}: ${widget.repo.defaultBranch}',
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ThemeData theme = Theme.of(context);
    // 返回拦截：表单有未保存内容时先确认再离开（该标签页在仓库页内，
    // 拦截的是整个仓库页的后退，效果与代码编辑器一致）。
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop) {
          return;
        }
        final NavigatorState navigator = Navigator.of(context);
        final bool? leave = await _confirmDiscard();
        if (leave == true && mounted) {
          navigator.pop();
        }
      },
      child: ListView(
        padding: const EdgeInsets.all(OgLSpace.lg),
        children: <Widget>[
          // 仓库设置属 **admin** 级操作（改名/Pages/CNAME 都需要管理员权限）。
          // push-only 协作者与游客此前能看到整页表单，点下去才 403；现在直接说明。
          if (widget.repo.canAdmin != true)
            OgLAsyncEmptyPane(
              icon: OgLIcons.lockOutline,
              text: repoT('settingsNeedAdmin'),
            )
          else ...<Widget>[
            _settingsOverview(theme),
            const SizedBox(height: OgLSpace.lg),
            Text(repoT('basicInfo'), style: theme.textTheme.titleMedium),
            const SizedBox(height: OgLSpace.sm),
            TextField(
              controller: _name,
              decoration: InputDecoration(
                labelText: repoT('repoName'),
              ),
            ),
            const SizedBox(height: OgLSpace.md),
            Text(repoT('detailInfo'), style: theme.textTheme.titleMedium),
            const SizedBox(height: OgLSpace.sm),
            OgLSettingsActionRow(
              title: repoT('description'),
              onTap: _busy ? () {} : () => unawaited(_editDescription()),
            ),
            _fieldPreview(
                _descriptionValue ?? '', repoT('editDescriptionDesc')),
            OgLSettingsActionRow(
              title: repoT('homepageLabel'),
              onTap: _busy ? () {} : () => unawaited(_editHomepage()),
            ),
            _fieldPreview(_homepageValue ?? '', repoT('editHomepageDesc')),
            OgLSettingsActionRow(
              title: repoT('topicsLabel'),
              onTap: _busy ? () {} : () => unawaited(_editTopics()),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  OgLSpace.lg, 0, OgLSpace.lg, OgLSpace.sm),
              child: _topicsValue.isEmpty
                  ? Text(
                      repoT('topicsEmptyHint'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  : Wrap(
                      spacing: OgLSpace.xxs,
                      runSpacing: OgLSpace.xxs,
                      children: <Widget>[
                        for (final String topic in _topicsValue)
                          Chip(
                            label: Text(topic),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: OgLSpace.md),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: _busy ? null : _saveBasic,
                child: Text(repoT('saveBasicInfo')),
              ),
            ),
            const Divider(height: 32),
            // ── 可见性：即时生效（带确认），不随「保存基本信息」提交 ──
            Text(repoT('visibility'), style: theme.textTheme.titleMedium),
            const SizedBox(height: OgLSpace.sm),
            // 写操作在途：可见性开关进禁用态（AbsorbPointer 吞事件 + 降透明度，
            // 不再用「空回调假可交互」）。OgLSettingsSwitchRow.onChanged 为
            // 非空类型、定义在 widgets 层（本批次改动范围外），故在调用点禁用。
            Opacity(
              opacity: _busy ? 0.55 : 1.0,
              child: AbsorbPointer(
                absorbing: _busy,
                child: OgLSettingsSwitchRow(
                  title: repoT('privateRepo'),
                  subtitle: widget.repo.isPrivate
                      ? repoT('privateHint')
                      : repoT('publicHint'),
                  value: widget.repo.isPrivate,
                  onChanged: (bool value) => _setVisibility(value),
                ),
              ),
            ),
            const SizedBox(height: OgLSpace.md),
            const Divider(height: 32),
            // ── 其他仓库设置（此前只有改名/描述、Pages、CNAME、删除）──
            // GitHub 网页端还有两项最常用的：默认分支、归档。
            Text(repoT('otherSettings'), style: theme.textTheme.titleMedium),
            const SizedBox(height: OgLSpace.sm),
            Text(
              repoT('defaultBranchLabel'),
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: OgLSpace.xxs),
            FutureBuilder<List<GhBranch>>(
              future: _branchesFuture ??=
                  widget.surface.domain.api.branches(_full, perPage: 100),
              builder: (BuildContext context,
                  AsyncSnapshot<List<GhBranch>> snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return Text(repoT('reading'));
                }
                if (snapshot.hasError) {
                  return Text(
                    repoT('branchesFailed', {
                      'error': ogLUserError(snapshot.error ?? ''),
                    }),
                    style: TextStyle(color: theme.colorScheme.error),
                  );
                }
                final List<GhBranch> list = snapshot.data ?? const <GhBranch>[];
                if (list.isEmpty) {
                  return Text(repoT('notEnabled'));
                }
                final String current = widget.repo.defaultBranch;
                final bool exists = list.any((GhBranch b) => b.name == current);
                return DropdownButtonFormField<String>(
                  // ★ 第8批：FormField 的 initialValue 只在首次挂载生效——
                  //   改默认分支后 widget 重建但下拉仍显示旧值。用 key 重建。
                  key: ValueKey<String>('default-branch-$current'),
                  initialValue: exists ? current : null,
                  isExpanded: true,
                  decoration: const InputDecoration(),
                  items: <DropdownMenuItem<String>>[
                    for (final GhBranch b in list)
                      DropdownMenuItem<String>(
                        value: b.name,
                        child: Text(b.name),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (String? value) {
                          if (value != null && value != current) {
                            unawaited(_setDefaultBranch(value));
                          }
                        },
                );
              },
            ),
            const SizedBox(height: OgLSpace.md),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    widget.repo.isArchived
                        ? repoT('archivedHint')
                        : repoT('archiveHint'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: OgLSpace.md),
                OutlinedButton(
                  onPressed: _busy ? null : () => unawaited(_toggleArchive()),
                  child: Text(
                    widget.repo.isArchived
                        ? repoT('unarchiveRepo')
                        : repoT('archiveRepo'),
                  ),
                ),
              ],
            ),
            const Divider(height: 32),
            Text(repoT('pagesSection'), style: theme.textTheme.titleMedium),
            const SizedBox(height: OgLSpace.sm),
            FutureBuilder<Map<String, dynamic>?>(
              future: _pagesFuture,
              builder: (BuildContext context,
                  AsyncSnapshot<Map<String, dynamic>?> snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return Text(repoT('reading'));
                }
                if (snapshot.hasError) {
                  // ★ 4A P1-3：失败不能再伪装成「未启用 Pages」。
                  return Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(repoT('readFailed', {
                          'error': ogLUserError(snapshot.error ?? ''),
                        })),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() => _pagesFuture = _loadPages()),
                        child: Text(repoT('retry')),
                      ),
                    ],
                  );
                }
                final Map<String, dynamic>? info = snapshot.data;
                if (info == null) {
                  return Text(repoT('notEnabled'));
                }
                final String url = ghStr(info, 'html_url');
                final String status = ghStr(info, 'status');
                final String statusPart =
                    status.isEmpty ? repoT('enabled') : status;
                final String urlPart =
                    url.isEmpty ? '' : '\n${repoT('address', {'url': url})}';
                return Text(repoT('statusLabel', {
                  'status': '$statusPart$urlPart',
                }));
              },
            ),
            const SizedBox(height: OgLSpace.sm),
            Wrap(
              spacing: 8,
              children: <Widget>[
                FilledButton.tonal(
                  onPressed:
                      _busy ? null : () => unawaited(_setPagesEnabled(true)),
                  child: Text(repoT('enableDefaultBranch')),
                ),
                OutlinedButton(
                  onPressed:
                      _busy ? null : () => unawaited(_setPagesEnabled(false)),
                  child: Text(repoT('disable')),
                ),
              ],
            ),
            const Divider(height: 32),
            Text(repoT('cnameSection'), style: theme.textTheme.titleMedium),
            const SizedBox(height: OgLSpace.sm),
            TextField(
              controller: _cname,
              decoration: InputDecoration(
                labelText: repoT('customDomain'),
                hintText: 'example.com',
              ),
            ),
            const SizedBox(height: OgLSpace.sm),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonal(
                onPressed: _busy ? null : _saveCname,
                child: Text(repoT('saveCname')),
              ),
            ),
            const Divider(height: 32),
            Text(
              repoT('dangerZone'),
              style: theme.textTheme.titleMedium
                  ?.copyWith(color: theme.colorScheme.error),
            ),
            const SizedBox(height: OgLSpace.sm),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(OgLSpace.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(repoT('deleteRepoWarning')),
                    const SizedBox(height: OgLSpace.md),
                    OgLSettingsActionRow(
                      title: repoT('transfer'),
                      icon: OgLIcons.driveFileMoveOutline,
                      onTap: _busy ? () {} : () => unawaited(_transferRepo()),
                    ),
                    const SizedBox(height: OgLSpace.sm),
                    // A1：删除仓库需要 **admin** 权限——仅 push 的协作者此前
                    // 也能看到按钮，点了只会 403。按权限收敛。
                    if (widget.repo.canAdmin == true)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: theme.colorScheme.error,
                        ),
                        onPressed: _busy ? null : _deleteRepo,
                        icon: _busy
                            ? const SizedBox(
                                width: OgLIconSize.sm,
                                height: OgLIconSize.sm,
                                child: SizedBox(
                                  width: OgLIconSize.sm,
                                  height: OgLIconSize.sm,
                                  child: OgLInlineSpinner(),
                                ),
                              )
                            : const Icon(OgLIcons.delete, size: OgLIconSize.md),
                        label: Text(repoT('deleteRepo')),
                      )
                    else
                      Text(
                        repoT('deleteRepoNoPermission'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: OgLSpace.xl),
          ], // ← admin 分支结束
        ],
      ),
    );
  }
}
