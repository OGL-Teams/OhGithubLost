/// L3 展示级 · Actions 运行详情（作业 + 步骤 + 重跑 / 取消）。
///
/// 补齐"Actions 只列运行、点不动"的缺口：现在能看到每个 job 的每一步，
/// 并支持对已结束的运行**重新运行**、对进行中的运行**取消**。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/feedback/download_proxy.dart';
import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/link_opener.dart';
import '../controller/feedback/notifier.dart';
import '../controller/feedback/overlays.dart';
import '../controller/format/gh_format.dart';
import '../controller/guard/accel.dart';
// TOKEN-EXIT-01: 下载令牌出设备警告弹窗（不可关闭）。
import '../controller/guard/token_exit_warning.dart';
import '../controller/notice_center.dart';
import '../controller/state/async_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/refresh_indicator.dart';
import '../view/theme.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/actions/og_l_run_status.dart';
import '../view/widgets/rows/flat_list.dart';
import '../view/widgets/rows/og_l_list.dart';
import './action_log_page.dart';
import './download_manager_page.dart';

/// 取 `action_run_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'action_run_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 一次运行 + 它的作业列表。
class _RunDetail {
  const _RunDetail(this.run, this.jobs, this.artifacts);

  final Map<String, dynamic> run;
  final List<Map<String, dynamic>> jobs;

  /// 本次运行的构建产物（可能为空）。产物端点需认证，下载前先在本地换签名地址。
  final List<Map<String, dynamic>> artifacts;
}

/// 运行详情页。
class ActionRunPage extends StatefulWidget {
  /// 创建页面。
  const ActionRunPage({
    required this.surface,
    required this.fullName,
    required this.run,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 仓库全名。
  final String fullName;

  /// 运行对象（列表接口返回）。
  final Map<String, dynamic> run;

  /// 运行 ID。
  int get runId => ghInt(run, 'id');

  @override
  State<ActionRunPage> createState() => _ActionRunPageState();
}

class _ActionRunPageState extends State<ActionRunPage> {
  AsyncController<_RunDetail>? _detail;
  bool _busy = false;

  /// 日志下载进行中（与详情刷新互不阻塞，但同一动作防重）。
  bool _busyLogs = false;

  @override
  void initState() {
    super.initState();
    _detailC().loadIfNeeded();
  }

  @override
  void dispose() {
    _detail?.dispose();
    super.dispose();
  }

  AsyncController<_RunDetail> _detailC() {
    final existing = _detail;
    if (existing != null) {
      return existing;
    }
    final controller = AsyncController<_RunDetail>(
      label: _t('title'),
      isEmpty: (_RunDetail value) => false,
      loader: () async {
        // ★ 5A P2-7：runId 无效（缺 id / 脏数据）时不发 `/runs/0`。
        if (widget.runId <= 0) {
          throw const FormatException('run id missing');
        }
        final Map<String, dynamic>? run = await widget.surface.domain.api
            .workflowRun(widget.fullName, widget.runId);
        final List<Map<String, dynamic>> jobs = await widget.surface.domain.api
            .workflowRunJobs(widget.fullName, widget.runId);
        // 产物列表：**失败不阻断**（老运行的产物会被 GitHub 清理，接口可能 404）。
        List<Map<String, dynamic>> artifacts = const <Map<String, dynamic>>[];
        try {
          artifacts = await widget.surface.domain.api.workflowRunArtifacts(
            widget.fullName,
            widget.runId,
          );
        } catch (_) {
          artifacts = const <Map<String, dynamic>>[];
        }
        return _RunDetail(run ?? widget.run, jobs, artifacts);
      },
    );
    _detail = controller;
    return controller;
  }

  Future<void> _rerun() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.surface.domain.api.rerunWorkflowRun(
        widget.fullName,
        widget.runId,
      );
      OgLAppLog.instance.result(
        'Actions',
        _t('rerunTriggered'),
        '#${widget.runId}',
      );
      if (mounted) {
        OgLNotifier.of(context).info(_t('rerunTriggered'));
      }
      await _detailC().load();
    } catch (error) {
      OgLAppLog.instance.add(
        'Actions',
        _t('rerunFailed', {'error': ogLUserError(error)}),
        severity: OgLNoticeSeverity.critical,
      );
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('rerunFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _cancel() async {
    if (_busy) {
      return;
    }
    final bool? confirmed = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('cancelRun')),
        content: Text(_t('cancelRunDesc')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('back')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_t('cancelRun')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.surface.domain.api.cancelWorkflowRun(
        widget.fullName,
        widget.runId,
      );
      OgLAppLog.instance.result(
        'Actions',
        _t('cancelRequested'),
        '#${widget.runId}',
      );
      // ★ 5A P2-8：取消是异步的，成功要有可见反馈（对齐 rerun）。
      if (mounted) {
        OgLNotifier.of(context).info(_t('cancelRequested'));
      }
      await _detailC().load();
    } catch (error) {
      OgLAppLog.instance.add(
        'Actions',
        _t('cancelFailed', {'error': ogLUserError(error)}),
        severity: OgLNoticeSeverity.critical,
      );
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('cancelFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 统一提示入口（Phase 5 后半收敛）：**提示长什么样、什么语气只有一处定义**
  /// （见 [OgLNotifier]，即 `surface/app/notifier.dart`）—— 本页不再自造 SnackBar。
  ///
  /// 语气分工：[OgLNotifier.success] 操作已生效 / [OgLNotifier.info] 普通说明 /
  /// [OgLNotifier.warning] 失败与"被拦下"（权限不足、目标不存在、写回失败…）。
  OgLNotifier get _notifier => OgLNotifier(ScaffoldMessenger.of(context));

  /// 重新运行**失败的 job**（写操作，需确认）。
  ///
  /// 端点：`POST .../runs/{id}/rerun-failed-jobs`。与整跑重跑分开：
  /// 大多数时候用户只想重跑挂掉的那个 job，全量重跑既贵又慢。
  /// 403（无 `actions: write`）等失败如实提示，不降级猜测。
  Future<void> _rerunFailed() async {
    if (_busy) {
      return;
    }
    final bool? confirmed = await ogLShowDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(_t('rerunFailedJobs')),
        content: Text(_t('rerunFailedJobsDesc')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(_t('back')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(_t('rerunFailedJobs')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.surface.domain.actionLogs.rerunFailedJobs(
        widget.fullName,
        widget.runId,
      );
      OgLAppLog.instance.result(
        'Actions',
        _t('rerunFailedTriggered'),
        '#${widget.runId}',
      );
      if (mounted) {
        OgLNotifier.of(context).info(_t('rerunFailedTriggered'));
      }
      await _detailC().load();
    } catch (error) {
      OgLAppLog.instance.add(
        'Actions',
        _t('rerunFailedJobError', {'error': ogLUserError(error)}),
        severity: OgLNoticeSeverity.critical,
      );
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('rerunFailedJobError', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// 下载整份运行日志到本地（经 [IxActionLogs.saveToDisk]，落盘 `actions/`）。
  ///
  /// 日志文本在 [ActionLogPage] 里加载；这里直接**取一份新的**（运行可能
  /// 已更新，旧文本不一定是现场），落盘成功提示路径，失败如实报错。
  Future<void> _downloadLogs() async {
    if (_busyLogs) {
      return;
    }
    setState(() => _busyLogs = true);
    try {
      final Map<String, String> logs = await widget.surface.domain.actionLogs
          .fetch(widget.fullName, widget.runId);
      if (logs.isEmpty) {
        if (mounted) {
          OgLNotifier.of(context).info(_t('logEmpty'));
        }
        return;
      }
      final Future<String?> Function()? probe = widget.surface.storageRoot;
      if (probe == null) {
        if (mounted) {
          OgLNotifier.of(context).warning(_t('logDownloadUnavailable'));
        }
        return;
      }
      final String? root = await probe();
      if (root == null || root.isEmpty) {
        if (mounted) {
          OgLNotifier.of(context).warning(_t('logDownloadUnavailable'));
        }
        return;
      }
      // 文件名净化：`<owner>-<repo>-run<id>.log`（全名中的 `/` 等一律替换）。
      final String safeRepo = widget.fullName.replaceAll(
        RegExp(r'[^A-Za-z0-9._-]'),
        '-',
      );
      final String path = await widget.surface.domain.actionLogs.saveToDisk(
        root: root,
        fileName: '$safeRepo-run${widget.runId}.log',
        text: widget.surface.domain.actionLogs.joinLogs(logs),
      );
      OgLAppLog.instance.result('Actions', _t('logDownloaded'), path);
      if (mounted) {
        OgLNotifier.of(context)
            .success(_t('logDownloadedAt', <String, Object?>{'path': path}));
      }
    } catch (error) {
      OgLAppLog.instance.add(
        'Actions',
        _t('logDownloadFailed', {'error': ogLUserError(error)}),
        severity: OgLNoticeSeverity.critical,
      );
      if (mounted) {
        OgLNotifier.of(context)
            .warning(_t('logDownloadFailed', {'error': ogLUserError(error)}));
      }
    } finally {
      if (mounted) {
        setState(() => _busyLogs = false);
      }
    }
  }

  /// 单个构建产物条目：名称 / 大小 / 有效期 + 下载按钮。
  Widget _artifactTile(ThemeData theme, Map<String, dynamic> artifact) {
    final String name = ghStr(artifact, 'name');
    final int size = ghInt(artifact, 'size_in_bytes');
    final bool expired = artifact['expired'] == true;
    final String expires = ghDate(artifact, 'expires_at');
    final String sizeText = size > 0 ? ghSizeText(size) : '';
    final String meta = <String>[
      if (sizeText.isNotEmpty) sizeText,
      if (expired)
        _t('artifactExpired')
      else if (expires.isNotEmpty)
        _t('artifactExpiresAt', <String, Object?>{'at': expires}),
    ].join(' · ');
    return Card(
      shape: const RoundedRectangleBorder(borderRadius: OgLRadius.cMd),
      margin: const EdgeInsets.only(bottom: OgLSpace.sm),
      child: ListTile(
        leading: const Icon(OgLIcons.inventory2Outlined),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: meta.isEmpty ? null : Text(meta),
        trailing: IconButton(
          icon: const Icon(OgLIcons.downloadOutlined),
          // 已过期的产物点了也只是失败，直接禁用比让它报错更诚实。
          tooltip: _t('downloadArtifact'),
          onPressed:
              expired ? null : () => unawaited(_downloadArtifact(artifact)),
        ),
      ),
    );
  }

  /// 下载一个构建产物。
  ///
  /// 产物端点在 `api.github.com` 上、**必须带令牌**，因此走与 Release 相同的
  /// 两步：① 本地解 302 换签名地址（令牌不出设备）；② 按加速策略决定是否交给
  /// 代理。产物大小拿不到（要先下才知道），按「值得加速」处理。
  Future<void> _downloadArtifact(Map<String, dynamic> artifact) async {
    final int id = ghInt(artifact, 'id');
    final String name = ghStr(artifact, 'name');
    if (id <= 0 || name.isEmpty) {
      _notifier.warning(_t('artifactNoUrl'));
      return;
    }
    try {
      final String first = widget.surface.domain.api.artifactDownloadUrl(
        widget.fullName,
        id,
      );
      final String direct = await widget.surface.resolveDownloadUrl(first);
      final bool presigned = direct != first;
      final List<String> urls = ogLAccelCandidates(
        url: direct,
        // 预解析失败时**放弃加速**：否则等于把令牌送给代理。
        // 适用范围：Action 构建产物（运行日志不走加速，见 OgLAccelScope）。
        prefixes: presigned
            ? widget.surface.settings.settings.accelPrefixesFor(
                OgLAccelScope.actionArtifact,
              )
            : const <String>[],
        family: OgLAccelFamily.signed,
      );
      final Map<String, String> headers = presigned
          ? const <String, String>{}
          : await widget.surface.downloadAuthHeaders();
      // TOKEN-EXIT-01: 带令牌发往非 GitHub 主机前先警告（未预解析即直连私有 raw）。
      if (!mounted) {
        return;
      }
      final bool allowed = await ogLGuardTokenExitDownload(
        context,
        url: urls.first,
        headers: headers,
        targetSummary: name,
      );
      if (!allowed) {
        if (mounted) {
          _notifier.warning(
            _t('tokenExitCancelled', <String, Object?>{
              'host': Uri.tryParse(urls.first)?.host ?? urls.first,
            }),
          );
        }
        return;
      }
      await widget.surface.domain.downloads.enqueue(
        url: urls.first,
        fallbackUrls: urls.skip(1).toList(),
        headers: headers,
        fileName: name,
        category: IxDownloadCategory.artifact,
        connections: widget.surface.settings.settings.downloadConnections,
      );
      if (mounted) {
        OgLDownloadNotice.instance.show(
          context,
          widget.surface,
          message: _t('artifactAdded', <String, Object?>{'name': name}),
        );
      }
    } catch (error) {
      // ★ 5A P2-9：失败必留痕（此前只弹警告不写日志）。
      OgLAppLog.instance.add(
        'Actions',
        _t('artifactAddFailed',
            <String, Object?>{'error': ogLUserError(error)}),
        severity: OgLNoticeSeverity.critical,
      );
      if (mounted) {
        _notifier.warning(
          _t('artifactAddFailed',
              <String, Object?>{'error': ogLUserError(error)}),
        );
      }
    }
  }

  /// 是否存在失败的 job（`failure` / `timed_out` / `startup_failure`）。
  static bool _hasFailedJobs(_RunDetail detail) => detail.jobs.any(
        (Map<String, dynamic> job) =>
            ogLIsFailedConclusion(ghStr(job, 'conclusion')),
      );

  /// 作业排序：失败的排最前（失败的现场最需要被看见），其余保持接口顺序。
  List<Map<String, dynamic>> _orderedJobs(List<Map<String, dynamic>> jobs) {
    bool failed(Map<String, dynamic> job) =>
        ogLIsFailedConclusion(ghStr(job, 'conclusion'));
    return <Map<String, dynamic>>[
      ...jobs.where(failed),
      ...jobs.where((Map<String, dynamic> j) => !failed(j)),
    ];
  }

  // ★ v30 批6-C（V-47）：状态 → 图标 / 颜色 / tone 的映射统一到
  //   `view/widgets/actions/og_l_run_status.dart`（唯一事实来源）——
  //   此前 4 个文件各写一份，加一个枚举必漏一处。
  IconData _statusIcon(String status, String conclusion) =>
      ogLRunIcon(status, conclusion);

  Color _statusColor(ThemeData theme, String status, String conclusion) =>
      ogLRunColor(theme, status, conclusion);

  /// 把步骤/作业的 `started_at` → `completed_at` 折成"耗时"（缺失返回空串）。
  static String _durationText(Map<String, dynamic> node) {
    final DateTime? start = DateTime.tryParse(ghStr(node, 'started_at'));
    final DateTime? end = DateTime.tryParse(ghStr(node, 'completed_at'));
    if (start == null || end == null) {
      return '';
    }
    final Duration d = end.difference(start);
    if (d.isNegative) {
      return '';
    }
    if (d.inSeconds < 60) {
      return _t('durationSecs', {'secs': d.inSeconds});
    }
    return _t('durationMinSecs', {
      'mins': d.inMinutes,
      'secs': d.inSeconds % 60,
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: OgLAppBar(
        // ★ v30 批3-B（P1-1）：共享标题文案与仓库运行行同源
        //   （`ogLSharedRunTitle` = display_title，缺失回落 name）——原来这里
        //   只显示 `#N`，两侧完全不同 → Hero 起飞瞬间换字。
        //   运行编号挪到正文首行（非共享元素），信息不丢。
        title: OgLSharedTitle(
          tag: ogLSharedTagRunTitle(widget.fullName, widget.runId),
          child: Text(
            ogLSharedRunTitle(
              ghStr(widget.run, 'display_title'),
              ghStr(widget.run, 'name'),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        actions: <Widget>[
          // 下载日志到本地（actions/<repo>-run<id>.log）：与「查看日志」并存，
          // 详情页就能落盘，不必先开日志页。
          IconButton(
            // ★ 批5-A（AA-08）：下载日志的 spinner 此前与图标硬换；包一层
            //   `OgLSurfaceSwitch`（两子项尺寸相近，不会撑动应用栏）。
            icon: OgLSurfaceSwitch(
              child: KeyedSubtree(
                key: ValueKey<String>(_busyLogs ? 'arun-dl-busy' : 'arun-dl'),
                child: _busyLogs
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: OgLInlineSpinner(),
                      )
                    : const Icon(OgLIcons.downloadOutlined),
              ),
            ),
            tooltip: _t('downloadLog'),
            onPressed: _busyLogs ? null : () => unawaited(_downloadLogs()),
          ),
          IconButton(
            icon: const Icon(OgLIcons.receiptLong),
            tooltip: _t('viewLogs'),
            onPressed: () {
              Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (BuildContext context) => ActionLogPage(
                    surface: widget.surface,
                    fullName: widget.fullName,
                    runId: widget.runId,
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: AsyncView<_RunDetail>(
        controller: _detailC(),
        emptyText: _t('noRunDetail'),
        emptyAction: FilledButton.tonal(
          onPressed: () => unawaited(_detailC().load()),
          child: Text(OgLI18n.instance.t('common', 'emptyActionRefresh')),
        ),
        builder: (BuildContext context, _RunDetail detail) {
          final Map<String, dynamic> run = detail.run;
          final String status = ghStr(run, 'status');
          final String conclusion = ghStr(run, 'conclusion');
          final String htmlUrl = ghStr(run, 'html_url');
          final bool running = status != 'completed';
          return OgLRefreshIndicator(
            onRefresh: () => _detailC().load(),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: <Widget>[
                // 头部（常量级）：状态 / 操作按钮 /「作业」标题 /（空态提示）。
                SliverPadding(
                  padding: const EdgeInsets.all(OgLSpace.lg),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Icon(
                              _statusIcon(status, conclusion),
                              color: _statusColor(theme, status, conclusion),
                            ),
                            const SizedBox(width: OgLSpace.sm),
                            Expanded(
                              child: Text(
                                ghStr(run, 'display_title').isEmpty
                                    ? ghStr(run, 'name')
                                    : ghStr(run, 'display_title'),
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: OgLSpace.sm),
                        // ★ v30 批3-B（P1-1）：运行编号原本只在应用栏标题里
                        //   （与应用栏共享标题冲突：两侧文案必须一致）。挪到这里
                        //   ——正文是**非共享**元素，编号信息不丢。
                        Text(
                          '${_t('runNumber', {
                                'number': '${ghInt(run, 'run_number')}'
                              })}'
                          ' · ${ghStr(run, 'name')} · ${ghStr(run, 'event')} · '
                          '${ghStr(run, 'head_branch')} · ${ghShortSha(ghStr(run, 'head_sha'))}',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: OgLSpace.xxs),
                        Text(
                          // ★ v30 批6-C（V-44）：状态行也不再透出 GitHub 原始
                          //   小写枚举（`in_progress` / `success` / `—`）。
                          '${_t('status', {
                                'status': ogLRunStatusLabel(status, '')
                              })}'
                          '${conclusion.isEmpty ? '' : ' / ${ogLRunStatusLabel(status, conclusion)}'} · '
                          '${ghDate(run, 'created_at')}',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: OgLSpace.md),
                        // ★ 批5-A（AA-07）：操作区随状态整组换形（running →
                        //   completed 时「取消」消失、「重跑」出现，失败 job
                        //   还会多一颗）—— 此前 `Wrap` 内按钮数变化是整组瞬移。
                        //   键 = 状态 + 是否有失败 job + 是否有链接（**不含 _busy**：
                        //   忙碌只置灰按钮，不该让整组重播）。`SizedBox` 撑满宽度，
                        //   Stack 下仍保持左对齐（Wrap 否则会被居中）。
                        OgLSurfaceSwitch(
                          child: KeyedSubtree(
                            key: ValueKey<String>(
                              'arun-actions-$running-'
                              '${_hasFailedJobs(detail)}-${htmlUrl.isNotEmpty}',
                            ),
                            child: SizedBox(
                              width: double.infinity,
                              child: Wrap(
                                // ★ v30 批6-C（V-50）：裸数字 8 → 令牌。
                                spacing: OgLSpace.sm,
                                runSpacing: OgLSpace.sm,
                                children: <Widget>[
                                  if (!running) ...<Widget>[
                                    TextButton(
                                      onPressed: _busy ? null : _rerun,
                                      child: Text(_t('rerun')),
                                    ),
                                    // 只重跑失败的 job：有失败 job 才显示（有权限判定
                                    // 见下——无 `actions: write` 时 GitHub 会 403，
                                    // 与整跑重跑同一暴露面，不本地猜权限）。
                                    if (_hasFailedJobs(detail))
                                      TextButton(
                                        onPressed: _busy ? null : _rerunFailed,
                                        child: Text(_t('rerunFailedJobs')),
                                      ),
                                  ],
                                  if (running)
                                    TextButton(
                                      onPressed: _busy ? null : _cancel,
                                      child: Text(_t('cancelRun')),
                                    ),
                                  if (htmlUrl.isNotEmpty)
                                    TextButton(
                                      onPressed: () {
                                        unawaited(
                                          openLinkOrCopy(
                                            context,
                                            htmlUrl,
                                            tag: 'Actions',
                                          ),
                                        );
                                      },
                                      child: Text(_t('openInBrowser')),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: OgLSpace.lg),
                        const Divider(height: 1),
                        // 构建产物：有才显示（老运行的产物已被 GitHub 清理时不留空位）。
                        if (detail.artifacts.isNotEmpty) ...<Widget>[
                          OgLSectionHeader(_t('artifacts'), inset: true),
                          for (final Map<String, dynamic> artifact
                              in detail.artifacts)
                            _artifactTile(theme, artifact),
                          const SizedBox(height: OgLSpace.lg),
                          const Divider(height: 1),
                        ],
                        OgLSectionHeader(_t('jobs'), inset: true),
                        if (detail.jobs.isEmpty)
                          // ★ v30 批6-C（V-41）：内嵌空态走 `compact` 变体
                          //   （图标 + T2 文案），不再是一句灰字。
                          OgLAsyncEmptyPane(
                            icon: OgLIcons.schedule,
                            text: _t('noJobs'),
                            compact: true,
                          ),
                      ],
                    ),
                  ),
                ),
                // 作业：按需构建（作业/步骤可以很多）。失败 job 置顶
                //（排序只做一次，不放在 itemBuilder 里反复算）。
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
                  sliver: Builder(
                    builder: (BuildContext context) {
                      final List<Map<String, dynamic>> ordered = _orderedJobs(
                        detail.jobs,
                      );
                      return OgLSliverReveal(
                        sliver: SliverList.builder(
                          itemCount: ordered.length,
                          itemBuilder: (BuildContext context, int index) {
                            final Map<String, dynamic> job = ordered[index];
                            final String conclusion = ghStr(job, 'conclusion');
                            final OgLTone tone = ogLRunTone(
                              ghStr(job, 'status'),
                              conclusion,
                            );
                            return Card(
                              elevation: 0,
                              color: theme.colorScheme.surfaceContainerLow,
                              shape: RoundedRectangleBorder(
                                borderRadius: OgLRadius.cMd,
                              ),
                              child: ExpansionTile(
                                key: ValueKey<String>(
                                  'run-job-${ghInt(job, 'id')}-${ghStr(job, 'name')}',
                                ),
                                leading: OgLTonalIcon(
                                  _statusIcon(
                                    ghStr(job, 'status'),
                                    conclusion,
                                  ),
                                  color: _statusColor(
                                    theme,
                                    ghStr(job, 'status'),
                                    conclusion,
                                  ),
                                  size: OgLIconSize.avatar,
                                  iconSize: OgLIconSize.lg,
                                ),
                                title: Text(
                                  ghStr(job, 'name'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Row(
                                  children: <Widget>[
                                    // ★ v30 批6-C（V-44）：胶囊文案走本地化
                                    //   标签（此前裸显示 GitHub 原始小写枚举，
                                    //   空结论还兜底成 `—`）。
                                    OgLStatusPill(
                                      ogLRunStatusLabel(
                                        ghStr(job, 'status'),
                                        conclusion,
                                      ),
                                      tone: tone,
                                    ),
                                    const SizedBox(width: OgLSpace.sm),
                                    Expanded(
                                      child: Text(
                                        // ★ v30 批6-C（V-44）：状态同样走本地化
                                        //   标签（此前裸 `in_progress`/`completed`）。
                                        ogLRunStatusLabel(
                                          ghStr(job, 'status'),
                                          '',
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                childrenPadding: const EdgeInsets.fromLTRB(
                                  OgLSpace.lg,
                                  0,
                                  OgLSpace.lg,
                                  OgLSpace.md,
                                ),
                                children: <Widget>[
                                  for (final Object? rawStep
                                      in (job['steps'] is List
                                          ? job['steps'] as List<Object?>
                                          : const <Object?>[]))
                                    if (rawStep is Map<Object?, Object?>)
                                      Builder(
                                        builder: (BuildContext context) {
                                          final Map<String, dynamic> step =
                                              Map<String, dynamic>.from(
                                                  rawStep);
                                          final String stepConclusion =
                                              ghStr(step, 'conclusion');
                                          final String stepDuration =
                                              _durationText(step);
                                          return ListTile(
                                            dense: true,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                              horizontal: OgLSpace.sm,
                                            ),
                                            leading: OgLTonalIcon(
                                              _statusIcon(
                                                ghStr(step, 'status'),
                                                stepConclusion,
                                              ),
                                              color: _statusColor(
                                                theme,
                                                ghStr(step, 'status'),
                                                stepConclusion,
                                              ),
                                              // ★ v30 批6-C（V-52）：裸 28/14
                                              //   → 档位 xl(24)/xs(14)。
                                              size: OgLIconSize.xl,
                                              iconSize: OgLIconSize.xs,
                                            ),
                                            trailing: stepDuration.isEmpty
                                                ? null
                                                : Text(
                                                    stepDuration,
                                                    style: theme
                                                        .textTheme.bodySmall
                                                        ?.copyWith(
                                                      fontFamily:
                                                          kOglMonoFamily,
                                                      color: theme.colorScheme
                                                          .onSurfaceVariant,
                                                    ),
                                                  ),
                                            title: Text(
                                              '${ghInt(step, 'number')}. ${ghStr(step, 'name')}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            subtitle: Text(
                                              <String>[
                                                ogLRunStatusLabel(
                                                  ghStr(step, 'status'),
                                                  '',
                                                ),
                                                if (ghStr(
                                                  step,
                                                  'conclusion',
                                                ).isNotEmpty)
                                                  ogLRunStatusLabel(
                                                    ghStr(step, 'status'),
                                                    ghStr(step, 'conclusion'),
                                                  ),
                                              ].join(' · '),
                                            ),
                                          );
                                        },
                                      ),
                                ],
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: OgLSpace.xl)),
              ],
            ),
          );
        },
      ),
    );
  }
}
