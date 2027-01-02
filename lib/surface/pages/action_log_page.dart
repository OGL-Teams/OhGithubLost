/// L3 展示级 · Actions 运行日志（按 job 分组折叠 + 日志内查找 + 下载到本地）。
///
/// 数据来自中枢层 `IxActionLogs`（带令牌下载日志 zip 并解压），
/// 页面只负责呈现、检索与落盘。
///
/// ## 分组语义（与运行详情页对齐）
/// - job 名与 `action_run_page` 的作业列表同名（日志 zip 的 `job/步骤.txt` 目录名）；
/// - **失败 job 置顶 + 默认展开**，全部成功则默认折叠（失败的现场不该被收起来）；
/// - 组前的状态点按 job 名对齐运行详情页的 job 结论（本页自取 jobs 接口，
///   失败不阻断日志展示——结论缺失按"未知"灰点，不猜成功）。
///
/// ## 性能边界
/// 日志可能几百 KB：正文渲染继续交给 `OgLLogBody` 分块虚拟化；
/// 查找做**计数 + 命中行高亮**（命中行以高亮片段渲染），不在全文上铺
/// 装饰——全文高亮会把"输入一个字符"变成一次全量排版。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../controller/feedback/clipboard_x.dart';
import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/notifier.dart';
import '../controller/format/gh_format.dart';
import '../controller/notice_center.dart';
import '../controller/state/async_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/actions/og_l_run_status.dart';
import '../view/widgets/content/log_body.dart';
import '../view/widgets/content/log_search.dart';
import '../view/widgets/rows/og_l_list.dart';

/// 取 `action_log_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'action_log_page', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 一次查找的快照：关键词 + 命中（job 名 → 命中偏移列表）+ 命中总数。
class _SearchState {
  const _SearchState(this.query, this.matches, this.total);

  /// 关键词（小写；空 = 未查找）。
  final String query;

  /// job 名 → 命中偏移列表（按出现顺序）。
  final Map<String, List<int>> matches;

  /// 命中总数。
  final int total;

  /// 是否处于"已输入但零命中"（用于提示）。
  bool get noHit => query.isNotEmpty && total == 0;

  /// 无查找状态。
  static const _SearchState empty = _SearchState('', <String, List<int>>{}, 0);
}

/// Actions 日志页。
class ActionLogPage extends StatefulWidget {
  /// 创建页面。
  const ActionLogPage({
    required this.surface,
    required this.fullName,
    required this.runId,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 仓库全名。
  final String fullName;

  /// 运行 ID。
  final int runId;

  @override
  State<ActionLogPage> createState() => _ActionLogPageState();
}

class _ActionLogPageState extends State<ActionLogPage> {
  AsyncController<Map<String, String>>? _logs;
  AsyncController<List<Map<String, dynamic>>>? _jobs;

  /// 结论表最近一次加载是否失败（★ 批2C #12：失败时如实可见 + 刷新可重试）。
  bool _jobsFailed = false;
  final TextEditingController _query = TextEditingController();
  String _filter = '';
  Timer? _debounce;

  /// 查找防抖窗口（打字节流，非动效时长；与 search_page 同豁免口径）。
  static const Duration _debounceWindow = Duration(milliseconds: 300);
  _SearchState _search = _SearchState.empty;

  /// 查找条展开状态（默认收起，不占纵向空间）。
  bool _searchOpen = false;

  /// 当前第几处命中（1 起；0 = 无）。
  int _searchIndex = 0;

  /// 跳转令牌（值变化触发 `OgLLogBody` 内滚动；每次跳转 +1 或 -1）。
  int _jumpToken = 0;

  /// 最近一次查找关键词（日志数据到达/刷新后据此重算命中）。
  String _queryText = '';

  @override
  void initState() {
    super.initState();
    final AsyncController<Map<String, String>> logs = _logsC();
    logs.addListener(_onLogsChanged);
    logs.loadIfNeeded();
    // jobs 结论表必须加载，否则失败 job 置顶/默认展开永不触发（B7-B P1-4）。
    _jobsC().loadIfNeeded();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _logs?.removeListener(_onLogsChanged);
    _logs?.dispose();
    _jobs?.dispose(); // 此前遗漏：在途 jobs 请求返回后仍 notifyListeners
    _query.dispose();
    super.dispose();
  }

  /// job 结论表（job 名 → `success` / `failure` / …；取不到返回空表）。
  ///
  /// 为什么本页再拉一次 jobs：状态点是"运行详情页同源"的结论，而日志 zip
  /// 的文件名只有 job 名没有结论。jobs 接口轻量（每运行几十条），
  /// **失败不阻断日志展示**——结论缺失按未知灰点（这是降级，但要可见：
  /// 灰点本身就是"未知"的如实表达，不伪装成成功/失败）。
  AsyncController<List<Map<String, dynamic>>> _jobsC() {
    final existing = _jobs;
    if (existing != null) {
      return existing;
    }
    final controller = AsyncController<List<Map<String, dynamic>>>(
      label: _t('title'),
      isEmpty: (List<Map<String, dynamic>> value) => value.isEmpty,
      // ★ 批2C #12：不再用 `catch (_) => const []` 把失败伪装成"空结论表"
      //   （整页永久灰点、刷新按钮也不重试）。失败置 `_jobsFailed` 并如实
      //   返回空表（结论按未知灰点降级展示），刷新按钮会再次尝试。
      loader: () async {
        try {
          final List<Map<String, dynamic>> jobs = await widget
              .surface.domain.api
              .workflowRunJobs(widget.fullName, widget.runId);
          _jobsFailed = false;
          return jobs;
        } catch (_) {
          _jobsFailed = true;
          return const <Map<String, dynamic>>[];
        }
      },
    );
    _jobs = controller;
    return controller;
  }

  /// 复制当前已加载的全部日志（按 job 分段拼接）。
  Future<void> _copyAll() async {
    final Map<String, String>? data = _logs?.data;
    if (data == null || data.isEmpty) {
      OgLNotifier.of(context).info(_t('nothingToCopy'));
      return;
    }
    final bool ok = await ogLCopyText(
      widget.surface.domain.actionLogs.joinLogs(data),
      tag: _t('title'),
    );
    if (!mounted) {
      return;
    }
    if (ok) {
      OgLNotifier.of(context).info(_t('copied', {'label': _t('title')}));
    } else {
      OgLNotifier.of(context)
          .warning(OgLI18n.instance.t('common', 'copyFailed'));
    }
  }

  /// 下载整份日志到本地可见目录（`actions/<safe-repo>-run<id>.log`）。
  ///
  /// 为什么不走 `IxDownloadManager`：下载器是"从 URL 拉字节"，而日志文本
  /// 已在内存里——直接落盘才是如实的路径。Web 无文件系统 → 中枢层抛
  /// 类型化异常，这里如实提示（不静默降级）。
  Future<void> _download() async {
    final Map<String, String>? data = _logs?.data;
    if (data == null || data.isEmpty) {
      OgLNotifier.of(context).info(_t('nothingToDownload'));
      return;
    }
    final Future<String?> Function()? probe = widget.surface.storageRoot;
    if (probe == null) {
      OgLNotifier.of(context).warning(_t('downloadUnavailable'));
      return;
    }
    try {
      final String? root = await probe();
      if (root == null || root.isEmpty) {
        if (mounted) {
          OgLNotifier.of(context).warning(_t('downloadUnavailable'));
        }
        return;
      }
      // 文件名净化：repo 全名可能含 `/` 等路径字符。
      final String safeRepo =
          widget.fullName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '-');
      final String path = await widget.surface.domain.actionLogs.saveToDisk(
        root: root,
        fileName: '$safeRepo-run${widget.runId}.log',
        text: widget.surface.domain.actionLogs.joinLogs(data),
      );
      OgLAppLog.instance.result('Actions', _t('downloaded'), path);
      if (mounted) {
        OgLNotifier.of(context)
            .success(_t('downloadedAt', <String, Object?>{'path': path}));
      }
    } catch (error) {
      OgLAppLog.instance.add(
        'Actions',
        _t('downloadFailed', <String, Object?>{'error': ogLUserError(error)}),
        severity: OgLNoticeSeverity.critical,
      );
      if (mounted) {
        OgLNotifier.of(context).warning(_t(
            'downloadFailed', <String, Object?>{'error': ogLUserError(error)}));
      }
    }
  }

  /// 日志数据变化（首次到达 / 刷新）：按已输入的关键词重算命中，
  /// 否则日志晚到或刷新后命中数永久为 0 / 陈旧（5A P2-4）。
  void _onLogsChanged() {
    if (!mounted || _queryText.isEmpty) {
      return;
    }
    setState(() {
      _search = _scan(_queryText);
      _searchIndex = _search.total > 0 ? 1 : 0;
      _jumpToken++;
    });
  }

  /// 关键词变化：防抖后全量扫描计数（纯内存字符串扫描，成本可接受）。
  void _onSearchChanged(String value) {
    _queryText = value;
    _debounce?.cancel();
    _debounce = Timer(_debounceWindow, () {
      if (!mounted) {
        return;
      }
      setState(() {
        _search = _scan(value);
        _searchIndex = _search.total > 0 ? 1 : 0;
        _jumpToken++;
      });
    });
  }

  /// 上一处（-1）/ 下一处（+1）：在**命中总数**上循环。
  ///
  /// 命中分布在多个 job 时循环跨 job——正文都渲染着，跳到哪组都看得见。
  void _jumpTo(int delta) {
    if (_search.total <= 0) {
      return;
    }
    setState(() {
      _searchIndex =
          ((_searchIndex - 1 + delta) % _search.total + _search.total) %
                  _search.total +
              1;
      _jumpToken++;
    });
  }

  /// 扫描全部 job（大小写不敏感）：job 名 → 命中偏移列表。
  _SearchState _scan(String raw) {
    final Map<String, String>? data = _logs?.data;
    final String needle = raw.trim().toLowerCase();
    if (data == null || needle.isEmpty) {
      return _SearchState.empty;
    }
    final Map<String, List<int>> out = <String, List<int>>{};
    var total = 0;
    data.forEach((String job, String text) {
      final String hay = text.toLowerCase();
      final List<int> hits = <int>[];
      var cursor = 0;
      while (cursor <= hay.length - needle.length) {
        final int hit = hay.indexOf(needle, cursor);
        if (hit < 0) {
          break;
        }
        hits.add(hit);
        cursor = hit + needle.length;
      }
      if (hits.isNotEmpty) {
        out[job] = hits;
        total += hits.length;
      }
    });
    return _SearchState(needle, out, total);
  }

  AsyncController<Map<String, String>> _logsC() {
    final existing = _logs;
    if (existing != null) {
      return existing;
    }
    final controller = AsyncController<Map<String, String>>(
      label: _t('title'),
      isEmpty: (Map<String, String> value) => value.isEmpty,
      loader: () =>
          widget.surface.domain.actionLogs.fetch(widget.fullName, widget.runId),
    );
    _logs = controller;
    return controller;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: OgLAppBar(
        title: Text(_t('title')),
        actions: <Widget>[
          // 日志内查找：开关查找条（计数与命中行高亮在组内生效）。
          IconButton(
            icon: Icon(_searchOpen ? OgLIcons.searchOff : OgLIcons.search),
            tooltip: _t('toggleSearch'),
            onPressed: () => setState(() {
              _searchOpen = !_searchOpen;
              if (!_searchOpen) {
                _debounce?.cancel();
                _search = _SearchState.empty;
                // ★ 5批A P2-2：关闭查找时清关键词，否则日志刷新会重建命中。
                _queryText = '';
                _searchIndex = 0;
              }
            }),
          ),
          // 复制整份日志：排查问题要把它贴给别人，逐块手选太笨。
          IconButton(
            icon: const Icon(OgLIcons.copyAll),
            tooltip: _t('copyAll'),
            onPressed: () => unawaited(_copyAll()),
          ),
          // 下载到本地：整份日志落盘 actions/ 目录（Web 无文件系统 → 如实报错）。
          IconButton(
            icon: const Icon(OgLIcons.downloadOutlined),
            tooltip: _t('downloadLog'),
            onPressed: () => unawaited(_download()),
          ),
          IconButton(
            icon: const Icon(OgLIcons.refresh),
            tooltip: _t('reload'),
            // ★ 批2C #12：刷新同时重拉 jobs 结论表（此前只刷 logs，jobs 一次
            //   失败后整页永远没有结论）。
            onPressed: () {
              unawaited(Future.wait<void>(<Future<void>>[
                _logsC().load(),
                _jobsC().load(),
              ]));
              if (_jobsFailed) {
                // 既有键拼接（不新增 i18n 键）：如实提示结论表暂不可用 + 可重试。
                OgLNotifier.of(context).warning(
                  '${_t('title')} · ${OgLI18n.instance.t('common', 'retry')}',
                );
              }
            },
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg, OgLSpace.md, OgLSpace.lg, OgLSpace.sm),
            child: TextField(
              controller: _query,
              style: Theme.of(context).textTheme.bodyMedium,
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: Theme.of(context).colorScheme.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: OgLRadius.cLg,
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: OgLRadius.cLg,
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: OgLRadius.cLg,
                  borderSide: BorderSide(
                    color: Theme.of(context).colorScheme.primary,
                    width: 1.5,
                  ),
                ),
                prefixIcon: const Icon(OgLIcons.search, size: OgLIconSize.sm),
                hintText: _t('searchJobHint'),
              ),
              onChanged: (String value) => setState(() => _filter = value),
            ),
          ),
          // ★ 批5-A（AA-04）：查找条 / 无命中提示此前直接插进 `Column`，
          //   下方 `Expanded` 的列表被瞬时顶下去。两者合成一个条件子树，
          //   外层 `AnimatedSize` 做高度让位（档位 0 即瞬时）。
          AnimatedSize(
            // 区块级展开/收起 → `medium`（docs/UI_GRADING.md §5.1）。
            duration: OgLAnim.medium(context),
            curve: OgLAnim.curve(context),
            alignment: Alignment.topCenter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (_searchOpen)
                  Padding(
                    // ★ v30 批6-C（V-48）：页面级横向边距唯一 = `lg`(16)
                    //   （与上方搜索框 / 下方日志条目同一条竖线）。
                    padding:
                        const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
                    child: OgLLogSearchBar(
                      hintText: _t('searchLogHint'),
                      total: _search.total,
                      current: _search.total > 0 ? _searchIndex : 0,
                      onSubmit: _onSearchChanged,
                      onJump: _jumpTo,
                    ),
                  ),
                if (_search.noHit)
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(_t('noLogMatch'),
                          style: Theme.of(context).textTheme.bodySmall),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: AsyncView<Map<String, String>>(
              controller: _logsC(),
              emptyIcon: OgLIcons.receiptLong,
              emptyText: _t('noLogs'),
              builder: (BuildContext context, Map<String, String> logs) {
                final List<String> keys = logs.keys
                    .where((String k) =>
                        _filter.isEmpty ||
                        k.toLowerCase().contains(_filter.toLowerCase()))
                    .toList();
                // ★ 批5-A（AA-03）：此前「无匹配空态 ↔ 结果列表」是硬切。
                //   两态包进 `OgLSurfaceSwitch`（文中唯一的状态枚举 =
                //   no-match / list），键只区分两态 —— 同一态内过滤词变化时
                //   键不变 → 不重播、列表元素与滚动位置照常复用。
                final String state;
                final Widget data;
                if (keys.isEmpty) {
                  state = 'no-match';
                  data = OgLAsyncEmptyPane(
                    icon: OgLIcons.filterAltOffOutlined,
                    text: _t('noMatchingJob'),
                    action: TextButton(
                      // 复用本页 _filter 字段（空串 = 全部），无新路由。
                      onPressed: () => setState(() => _filter = ''),
                      child: Text(OgLI18n.instance
                          .t('common', 'emptyActionClearFilter')),
                    ),
                  );
                } else {
                  state = 'list';
                  // 结论表：jobs 数据可用则对齐运行详情页；不可用则全按"未知"。
                  final Map<String, String> conclusions = <String, String>{};
                  final List<Map<String, dynamic>>? jobs = _jobsC().data;
                  if (jobs != null) {
                    for (final Map<String, dynamic> job in jobs) {
                      conclusions[ghStr(job, 'name')] =
                          ghStr(job, 'conclusion');
                    }
                  }
                  data = _JobGroupList(
                    logs: logs,
                    keys: keys,
                    conclusions: conclusions,
                    search: _search,
                    searchIndex: _searchIndex,
                    jumpToken: _jumpToken,
                  );
                }
                return OgLSurfaceSwitch(
                  child: KeyedSubtree(
                    key: ValueKey<String>(state),
                    child: data,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 按 job 分组的折叠列表。
///
/// - **失败 job 置顶 + 默认展开**：失败的现场不该被收起来；
/// - 全部成功 → 默认全部折叠（展开一份几百 KB 的日志是有成本的动作）；
/// - 组前状态点：成功 / 失败 / 进行中 / 未知（与运行详情页同规则）。
class _JobGroupList extends StatefulWidget {
  const _JobGroupList({
    required this.logs,
    required this.keys,
    required this.conclusions,
    required this.search,
    required this.searchIndex,
    required this.jumpToken,
  });

  /// job 名 → 日志文本。
  final Map<String, String> logs;

  /// 过滤后的 job 名（顺序将被失败置顶重排）。
  final List<String> keys;

  /// job 名 → 结论（缺失 = 未知）。
  final Map<String, String> conclusions;

  /// 当前查找状态（空 = 无查找）。
  final _SearchState search;

  /// 当前第几处命中（1 起）。
  final int searchIndex;

  /// 跳转令牌（透传给正文触发滚动）。
  final int jumpToken;

  @override
  State<_JobGroupList> createState() => _JobGroupListState();
}

class _JobGroupListState extends State<_JobGroupList> {
  /// 排序结果缓存：此前每帧都 where+sort 两遍（日志页滚动时会重复触发
  /// 父级重建）。只有 keys / conclusions 变化才需要重算。
  List<String>? _ordered;
  Set<String>? _open;
  List<String>? _byKeys;
  Map<String, String>? _byConclusions;

  static bool _isFailed(String conclusion) => ogLIsFailedConclusion(conclusion);

  @override
  void didUpdateWidget(covariant _JobGroupList oldWidget) {
    super.didUpdateWidget(oldWidget);
    // ★ 5批A P2-1：查找到的命中若在折叠的 job 里，自动展开该 job。
    if (oldWidget.searchIndex != widget.searchIndex ||
        oldWidget.jumpToken != widget.jumpToken) {
      _ensureSorted();
      final List<String> ordered = _ordered ?? const <String>[];
      int before = 0;
      for (final String n in ordered) {
        final int len = widget.search.matches[n]?.length ?? 0;
        if (len == 0) {
          continue;
        }
        if (widget.searchIndex >= before + 1 &&
            widget.searchIndex <= before + len) {
          _open?.add(n);
          break;
        }
        before += len;
      }
    }
  }

  void _ensureSorted() {
    // ★ 5A P2-5：父级每次 build 都新建 List/Map——identical 永远 false。
    if (_byKeys != null &&
        _ordered != null &&
        listEquals(_byKeys, widget.keys) &&
        mapEquals(_byConclusions, widget.conclusions)) {
      return;
    }
    final Map<String, String> c = widget.conclusions;
    bool failed(String name) => _isFailed(c[name] ?? '');
    final List<String> bad = widget.keys.where(failed).toList()..sort();
    final List<String> rest =
        widget.keys.where((String k) => !failed(k)).toList()..sort();
    _ordered = <String>[...bad, ...rest];
    _open = <String>{...bad};
    _byKeys = widget.keys;
    _byConclusions = widget.conclusions;
  }

  @override
  Widget build(BuildContext context) {
    _ensureSorted();
    final Map<String, String> logs = widget.logs;
    final Map<String, String> conclusions = widget.conclusions;
    final List<String> ordered = _ordered!;
    final Set<String> open = _open!;
    final int searchIndex = widget.searchIndex;
    final int jumpToken = widget.jumpToken;
    // ★ 5A P1-1：全局命中序号按**显示顺序**折算为 (job, 局部序号)。
    //   此前把全局序号原样塞给每个 job，越界不滚动 / 跳错 job。
    int before = 0;
    final Map<String, int> localIndexOf = <String, int>{};
    for (final String name in ordered) {
      final int n = widget.search.matches[name]?.length ?? 0;
      if (n == 0) {
        continue;
      }
      final int local = searchIndex - before;
      if (local >= 1 && local <= n) {
        localIndexOf[name] = local;
      }
      before += n;
    }
    return ListView(
      padding: const EdgeInsets.all(OgLSpace.lg),
      children: <Widget>[
        for (int i = 0; i < ordered.length; i++)
          OgLReveal(
            // ★ 批5-A（AA-03）：稳定 Key = job 名。缺 Key 时过滤后同一位置换成
            //   另一个 job，按位置复用的 `_shown/_settled` 会落到新卡上 →
            //   瞬间换字；有了 Key，新命中的卡获得新 State，自动淡入一次。
            key: ValueKey<String>('log-job-${ordered[i]}'),
            delay: OgLAnim.staggerOf(context, i),
            allowBlur: i < 6,
            child: _JobCard(
              name: ordered[i],
              text: logs[ordered[i]] ?? '',
              conclusion: conclusions[ordered[i]] ?? '',
              initiallyExpanded: open.contains(ordered[i]),
              search: widget.search,
              jumpIndex: localIndexOf[ordered[i]] ?? 0,
              jumpToken: jumpToken,
            ),
          ),
      ],
    );
  }
}

/// 单个 job 的折叠卡（状态点 + 标题 + 命中计数 + 分块日志正文）。
class _JobCard extends StatelessWidget {
  const _JobCard({
    required this.name,
    required this.text,
    required this.conclusion,
    required this.initiallyExpanded,
    required this.search,
    required this.jumpIndex,
    required this.jumpToken,
  });

  final String name;
  final String text;
  final String conclusion;
  final bool initiallyExpanded;
  final _SearchState search;

  /// 本 job 内的目标命中序号（1 起；0 = 不在本 job）。
  final int jumpIndex;

  /// 跳转令牌（nonce）。
  final int jumpToken;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<int>? hits =
        search.query.isEmpty ? null : (search.matches[name] ?? const <int>[]);
    final bool failed = ogLIsFailedConclusion(conclusion);
    final bool ok = conclusion == 'success';
    final String conclusionLabel = ogLRunStatusLabel('', conclusion);
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: OgLRadius.cMd),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        // key 含初始展开态：失败置顶重排后能以正确展开态重建。
        key: ValueKey<String>('log-job-$name-$initiallyExpanded'),
        initiallyExpanded: initiallyExpanded,
        leading: OgLTonalIcon(
          ok
              ? OgLIcons.checkCircleOutline
              : failed
                  ? OgLIcons.errorOutline
                  : OgLIcons.schedule,
          // ★ v30 批6-C（V-47）：tone 走唯一映射表（含「跳过/取消 → neutral」）。
          tone: ogLRunTone('', conclusion),
          size: OgLIconSize.avatar,
          iconSize: OgLIconSize.lg,
        ),
        // ★ 5批A P2-3：命中计数放标题行（trailing 留给框架的展开箭头）。
        title: Row(
          children: <Widget>[
            Expanded(
              child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            if (hits != null && hits.isNotEmpty)
              Flexible(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: OgLSpace.sm),
                  child: Text(
                    '${hits.length}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ),
          ],
        ),
        // ★ 3.2× 大字号：状态徽标可缩放（Row 单子项在窄宽下会横向溢出）。
        // ★ v30 批6-C（V-44）：文案走本地化标签（此前裸显示 GitHub 原始小写
        //   枚举，空结论兜底成 `—`）；无状态可显示时不占位。
        subtitle: conclusionLabel.isEmpty
            ? null
            : Align(
                alignment: AlignmentDirectional.centerStart,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: OgLStatusPill(
                    conclusionLabel,
                    tone: ogLRunTone('', conclusion),
                  ),
                ),
              ),
        trailing: null,
        childrenPadding:
            const EdgeInsets.fromLTRB(OgLSpace.md, 0, OgLSpace.md, OgLSpace.md),
        children: <Widget>[
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 420),
            padding: const EdgeInsets.all(OgLSpace.md),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: OgLRadius.cMd,
            ),
            // 长日志分块虚拟化（几万行 Actions 日志按需排版，展开不卡顿）。
            // 查找激活：本组有命中才传关键词（高亮 + 跳转定位都在组内生效）。
            child: OgLLogBody(
              text: text,
              query: hits != null && hits.isNotEmpty ? search.query : '',
              jumpToken: hits != null && hits.isNotEmpty ? jumpToken : 0,
              jumpIndex: hits != null && hits.isNotEmpty ? jumpIndex : 0,
            ),
          ),
          const SizedBox(height: OgLSpace.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              _t('linesCount', <String, Object?>{
                'count': text.split('\n').length,
              }),
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
