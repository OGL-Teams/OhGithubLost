/// L3 展示级 · 搜索结果页（`SearchResultsPage`）：仓库 / 代码 / 用户三种模式，
/// 输入即搜（300ms 防抖）。
///
/// 从 `pages/search_page.dart` 拆出（结果页部分）：本文件只留输入栏 /
/// 模式切换 / 结果列表；命中模型与骨架在 `search_shared.dart`。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../controller/format/gh_format.dart';
import '../../controller/state/async_controller.dart';
import '../../core/i18n/og_l_i18n.dart';
import '../../surface_bridge.dart';
import '../../types.dart';
import '../../view/async/async_view.dart';
import '../../view/motion/animations.dart';
import '../../view/og_l_app_bar.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_radius.dart';
import '../../view/tokens/og_l_space.dart';
import '../../view/widgets/rows/discover_rows.dart';
import '../repo_page.dart';
import '../user_page.dart';
import './search_shared.dart';

/// 取 `search_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
      'search_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 结果行入场错峰的**首屏**行数：其后各行动画延迟一概为 `null`（静态上屏）。
const int _kStaggerRows = 8;

/// 每页条数（GitHub Search 的 `per_page` 上限 100；30 与官方 App 一致）。
const int _kPageSize = 30;

/// 结果缓存的存活时间（S-2）：同一 (范围, 查询, 页) 60s 内不再打网络。
/// ui-allow: debounce；motion-allow: 缓存 TTL（非动画时长）。
const Duration _kCacheTtl = Duration(seconds: 60);

/// 结果缓存容量（按插入序淘汰最旧）。
const int _kCacheCapacity = 16;

/// 一页结果（命中 + 分页元信息）。
class _SearchPage {
  const _SearchPage({
    required this.hits,
    required this.total,
    required this.incomplete,
  });

  final List<OgLSearchHit> hits;

  /// 服务端 `total_count`；`-1` = 拿不到（用户搜索的响应被丢弃了 total）。
  final int total;

  /// `incomplete_results`：服务端超时只返回了部分结果。
  final bool incomplete;
}

/// 累积结果（控制器持有的值：已加载的命中 + 页号 + 元信息）。
class _Results {
  const _Results({
    required this.query,
    required this.hits,
    required this.total,
    required this.incomplete,
    required this.page,
  });

  /// 这批结果对应的查询词（旧查询的在途结果不得混进新查询）。
  final String query;

  /// 已加载的命中（第 1..page 页拼接）。
  final List<OgLSearchHit> hits;

  /// 总条数（`-1` = 未知）。
  final int total;

  /// 结果是否不完整（服务端超时）。
  final bool incomplete;

  /// 已加载到第几页。
  final int page;

  /// 是否还能再要一页。
  ///
  /// 总数已知 → 已加载数 < 总数；总数未知 → 「本页是否满页」推断
  /// （不满页 = 到底了；满页再多给一次机会）。
  bool get hasMore {
    if (hits.isEmpty) {
      return false;
    }
    if (total >= 0) {
      return hits.length < total;
    }
    return hits.length >= page * _kPageSize;
  }
}

/// 带时间戳的缓存项。
class _CachedPage {
  const _CachedPage(this.page, this.at);

  final _SearchPage page;
  final DateTime at;
}

/// 搜索结果页（独立路由）：仓库 / 代码 / 用户三种模式，输入即搜（300ms 防抖）。
class SearchResultsPage extends StatefulWidget {
  /// 创建结果页。
  const SearchResultsPage({
    required this.surface,
    required this.query,
    required this.mode,
    this.repoScope,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 初始查询词。
  final String query;

  /// 初始模式（0 仓库 / 1 代码 / 2 用户）。
  final int mode;

  /// 仓库内搜索作用域（`owner/name`）：代码搜索自动附加 `repo:` 限定。
  final String? repoScope;

  @override
  State<SearchResultsPage> createState() => _SearchResultsPageState();
}

class _SearchResultsPageState extends State<SearchResultsPage> {
  late final TextEditingController _input;
  late int _mode;
  late String _query;

  /// 每种模式**各一个**控制器（标签 = 该模式的检索名，日志不丢信息）。
  ///
  /// ★ v30 批5-C（AC-21）：此前每次查询都新建控制器并 dispose 旧的 →
  ///   旧结果整片消失 → 骨架 → 数据重播入场（"数据→骨架→数据"三跳闪回）。
  ///   现在复用同一控制器：换查询词时旧结果留在屏上（`load()` 的软刷新语义），
  ///   新结果落地后由结果区 `OgLSurfaceSwitch` 淡入替换。
  final Map<int, AsyncController<_Results>> _controllers =
      <int, AsyncController<_Results>>{};

  /// 每个模式最近一次请求用的查询词（loader 按模式读它，避免切模式时串台）。
  final Map<int, String> _queryByMode = <int, String>{};

  /// 每个模式当前要加载到的页号（1 = 首页）。
  final Map<int, int> _pageByMode = <int, int>{};

  /// 每个模式当前已上屏的结果（分页拼接与「加载更多」都基于它）。
  final Map<int, _Results> _resultsByMode = <int, _Results>{};

  /// 结果缓存：`模式|查询词|页` → 命中 + 时间戳（S-2）。
  ///
  /// 页面内短时缓存（TTL 60s / 容量 16）：切范围来回一趟、重进同一查询
  /// 都不再重发请求 —— GitHub Search 配额很贵（认证 30/min、游客 10/min），
  /// 而 `/search/*` 在 HTTP 层被明确排除在只读缓存之外（`ttlForPath` 返回
  /// `null`），这里不兜就没有任何兜底。缓存是本页 State 的成员：页面销毁即消失。
  final Map<String, _CachedPage> _cache = <String, _CachedPage>{};

  /// 在途的取数（同一个 `模式|查询|页` 同时只发一个请求）—— S-1。
  final Map<String, Future<_SearchPage>> _inFlight =
      <String, Future<_SearchPage>>{};

  /// 正在「加载更多」（防连点）。
  bool _loadingMore = false;

  /// 上次让结果区换 key 时的签名：签名没变就不自增 `_dataStamp`（避免同一批
  /// 结果被重播两次淡入 —— S-1 的可见后果之一）。
  String _lastStampSig = '';

  /// 结果数据每落地一次自增：结果区切换用的 key（新数据 → 淡入替换旧数据）。
  int _dataStamp = 0;

  Timer? _debounce;

  // ui-allow: debounce；motion-allow: 搜索输入防抖（打字节流，非动效时长）
  static const Duration _debounceWindow = Duration(milliseconds: 300);

  @override
  void initState() {
    super.initState();
    _input = TextEditingController(text: widget.query);
    _mode = widget.mode;
    _query = widget.query;
    _scope = widget.repoScope;
    unawaited(_run());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _input.dispose();
    for (final AsyncController<List<OgLSearchHit>> c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _scheduleSearch() {
    _debounce?.cancel();
    _debounce = Timer(_debounceWindow, () {
      if (mounted) {
        unawaited(_run());
      }
    });
  }

  /// 该模式的控制器（惰性创建，跨查询复用）。
  AsyncController<_Results> _controllerFor(int mode) {
    final AsyncController<_Results>? existing = _controllers[mode];
    if (existing != null) {
      return existing;
    }
    final AsyncController<_Results> created = AsyncController<_Results>(
      label: _t(
        mode == 0
            ? 'repoSearch'
            : mode == 1
                ? 'codeSearch'
                : 'userSearch',
      ),
      isEmpty: (_Results value) => value.hits.isEmpty,
      loader: () async {
        final String q = _queryByMode[mode] ?? '';
        final int page = _pageByMode[mode] ?? 1;
        final _SearchPage fetched = await _fetchPage(mode, q, page);
        final _Results? prev = _resultsByMode[mode];
        // ★ S-3：追加页与首页按 `query` 对齐 —— 换了查询词就从首页重建，
        //   绝不把上一次查询的命中拼到新查询下面。
        final _Results merged = page > 1 && prev != null && prev.query == q
            ? _Results(
                query: q,
                hits: <OgLSearchHit>[...prev.hits, ...fetched.hits],
                total: fetched.total,
                incomplete: fetched.incomplete,
                page: page,
              )
            : _Results(
                query: q,
                hits: fetched.hits,
                total: fetched.total,
                incomplete: fetched.incomplete,
                page: page,
              );
        _resultsByMode[mode] = merged;
        // 数据落地后再自增：结果区 key 只在「拿到新结果」时变（换查询词那一刻
        // 不变），这样淡入发生在旧结果 → 新结果之间，而不是请求发出那一刻。
        // ★ 签名去重：同一批结果（缓存命中 / 排队重放）不再重播淡入。
        final String sig =
            '$mode|$q|$page|${merged.hits.length}|${merged.total}';
        if (sig != _lastStampSig) {
          _lastStampSig = sig;
          _dataStamp++;
        }
        return merged;
      },
    );
    _controllers[mode] = created;
    return created;
  }

  /// 取一页结果：**先查短时缓存，再合并在途请求**（S-1 / S-2）。
  Future<_SearchPage> _fetchPage(int mode, String q, int page) {
    final String key = '$mode\u0000$q\u0000$page';
    final _CachedPage? cached = _cache[key];
    if (cached != null && DateTime.now().difference(cached.at) < _kCacheTtl) {
      return Future<_SearchPage>.value(cached.page);
    }
    final Future<_SearchPage>? pending = _inFlight[key];
    if (pending != null) {
      return pending;
    }
    final Future<_SearchPage> fut = () async {
      try {
        final _SearchPage loaded = await _load(mode, q, page);
        _cache[key] = _CachedPage(loaded, DateTime.now());
        // 容量上限：Map 的迭代序即插入序 → 淘汰最旧的。
        while (_cache.length > _kCacheCapacity) {
          _cache.remove(_cache.keys.first);
        }
        return loaded;
      } finally {
        _inFlight.remove(key);
      }
    }();
    _inFlight[key] = fut;
    return fut;
  }

  /// 真正打网络的一层（不带缓存 / 去重）。
  Future<_SearchPage> _load(int mode, String q, int page) async {
    if (mode == 0) {
      final ({List<GhRepo> items, int totalCount, bool incomplete}) res =
          await widget.surface.domain.api
              .searchReposPaged(q, perPage: _kPageSize, page: page);
      return _SearchPage(
        hits: res.items
            .map(
              (GhRepo repo) => OgLSearchHit(
                title: repo.fullName,
                subtitle: _repoSubtitle(repo),
                repo: repo,
              ),
            )
            .toList(),
        total: res.totalCount,
        incomplete: res.incomplete,
      );
    }
    if (mode == 2) {
      final List<Map<String, dynamic>> items = await widget.surface.domain.api
          .searchUsers(q, perPage: _kPageSize, page: page);
      return _SearchPage(
        hits: items.map((Map<String, dynamic> item) {
          final String login = ghStr(item, 'login');
          final String kind = ghStr(item, 'type') == 'Organization'
              ? _t('orgKind')
              : _t('userKind');
          return OgLSearchHit(
            title: login,
            subtitle: kind,
            user: login,
            avatarUrl: ghStr(item, 'avatar_url'),
          );
        }).toList(),
        // 用户搜索的响应体在 `gh_api_users.dart` 里只取 items（不在本批白名单），
        // 拿不到 total_count → 如实标「未知」，分页按满页推断。
        total: -1,
        incomplete: false,
      );
    }
    final ({
      List<Map<String, dynamic>> items,
      int totalCount,
      bool incomplete
    }) res = await widget.surface.domain.api
        .searchCodePaged(q, perPage: _kPageSize, page: page);
    return _SearchPage(
      hits: res.items.map(_hitFromCode).toList(),
      total: res.totalCount,
      incomplete: res.incomplete,
    );
  }

  /// 用户输入的限定词判断（S-17）：**词法**匹配 `repo:`，不是子串。
  ///
  /// 旧实现用 `rawQuery.contains('repo:')`：用户输入 `myrepo:foo` 也会被判成
  /// 「已带限定」→ 仓库内搜索的作用域被静默丢掉，实际查的是全站。
  static final RegExp _reRepoQualifier =
      RegExp(r'(?:^|\s)repo:\s*\S', caseSensitive: false);

  /// 仓库内搜索的作用域（可在界面上取消，S-16 / U-11）。
  String? _scope;

  Future<void> _run() async {
    final String rawQuery = _input.text.trim();
    final String? scope = _scope;
    // ★ 6A-01：空查询不得拼出 `repo:owner/repo `（否则进页即搜代码）。
    final String q = rawQuery.isEmpty
        ? ''
        : (scope != null &&
                scope.isNotEmpty &&
                _mode == 1 &&
                !_reRepoQualifier.hasMatch(rawQuery))
            ? 'repo:$scope $rawQuery'
            : rawQuery;
    _debounce?.cancel();
    if (q.isEmpty) {
      // ★ 清空搜索词：必须清掉上一次结果，否则输入框空了却还显示旧命中。
      //   结果区回到「开始搜索」空态（由 `OgLSurfaceSwitch` 淡入切换）。
      // ★ U-9：只有空格时把输入框清干净并收键盘 —— 否则用户看到「敲了没反应」。
      if (rawQuery.isEmpty && _input.text.isNotEmpty) {
        _input.clear();
        FocusManager.instance.primaryFocus?.unfocus();
      }
      _controllers[_mode]?.reset();
      _resultsByMode.remove(_mode);
      _pageByMode[_mode] = 1;
      if (mounted) {
        setState(() => _query = '');
      }
      return;
    }
    if (q == _query && _controllers.containsKey(_mode)) {
      return;
    }
    _queryByMode[_mode] = q;
    // 新的查询词（或新的作用域）→ 回到第 1 页。
    _pageByMode[_mode] = 1;
    final AsyncController<_Results> controller = _controllerFor(_mode);
    if (mounted) {
      setState(() => _query = q);
    }
    unawaited(controller.load());
  }

  /// 「加载更多」：把页号 +1 再让控制器重跑一次 loader（S-3）。
  ///
  /// 走**显式按钮**而不是触底自动翻页：Search 配额很贵（认证 30/min），
  /// 用户不点就不烧。
  Future<void> _loadMore() async {
    if (_loadingMore) {
      return;
    }
    final AsyncController<_Results>? controller = _controllers[_mode];
    final _Results? cur = controller?.data;
    if (controller == null || cur == null || !cur.hasMore) {
      return;
    }
    final int prevPage = _pageByMode[_mode] ?? 1;
    _pageByMode[_mode] = cur.page + 1;
    setState(() => _loadingMore = true);
    try {
      await controller.load();
    } on Object catch (_) {
      // 失败由控制器的错误态呈现；页号回退，重试还是同一页。
    } finally {
      if (mounted) {
        setState(() {
          _loadingMore = false;
          if ((_resultsByMode[_mode]?.page ?? 0) < prevPage + 1) {
            _pageByMode[_mode] = prevPage;
          }
        });
      }
    }
  }

  OgLSearchHit _hitFromCode(Map<String, dynamic> item) {
    final String path = ghStr(item, 'path');
    final String name = ghStr(item, 'name');
    final Object? matches = item['text_matches'];
    String fragment = '';
    if (matches is List<Object?>) {
      for (final Object? match in matches) {
        if (match is Map<Object?, Object?>) {
          final String text = ghStr(
            Map<String, dynamic>.from(match),
            'fragment',
          ).trim();
          if (text.isNotEmpty) {
            fragment = text.replaceAll(RegExp(r'\s+'), ' ').trim();
            break;
          }
        }
      }
    }
    final Object? repoRaw = item['repository'];
    final GhRepo repo = repoRaw is Map<Object?, Object?>
        ? GhRepo.fromJson(Map<String, dynamic>.from(repoRaw))
        : GhRepo.fromJson(const <String, dynamic>{});
    return OgLSearchHit(
      title: path.isEmpty ? name : path,
      // ★ S-8：副标题只放**命中片段**。无片段时此前把操作提示
      //   `openFileHint`（"点击可直接打开文件"）当信息塞进副标题槽 ——
      //   白占一行却不给任何可辨信息；该句改由行级 `Semantics.hint` 承担。
      subtitle: fragment,
      repo: repo.fullName.isEmpty ? null : repo,
      initialPath: path.isEmpty ? null : path,
    );
  }

  /// 结果行副标题。
  ///
  /// ★ S-8：代码命中固定两行 —— 第 1 行 `owner/repo`（此前**完全不显示**所属
  ///   仓库，`README.md` / `index.js` 这类路径重名时结果无法分辨），第 2 行是
  ///   命中片段；无片段时只留仓库行，并把操作提示降级为无障碍 `hint`。
  Widget _hitSubtitle(BuildContext context, OgLSearchHit hit) {
    final ThemeData theme = Theme.of(context);
    final String fragment = hit.subtitle;
    final String repoFull =
        hit.initialPath == null ? '' : (hit.repo?.fullName ?? '');
    if (repoFull.isEmpty) {
      return Text(
        fragment,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      );
    }
    final Widget repoLine = Text(
      repoFull,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall
          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (fragment.isEmpty)
          Semantics(hint: _t('openFileHint'), child: repoLine)
        else
          repoLine,
        if (fragment.isNotEmpty)
          Text(
            fragment,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );
  }

  /// 结果列表尾行（S-3）：还能翻页就给「下一页」按钮，到底了给一行计数。
  ///
  /// 计数用 `已显示 / 总数`（总数未知只显示已显示条数）；数字走紧凑记法
  /// （`900k`）。**显式按钮**而非触底自动翻页：Search 配额太贵，用户不点不烧。
  Widget _tailRow(BuildContext context, _Results results) {
    final ThemeData theme = Theme.of(context);
    final String shown = ogLCompactCount(results.hits.length);
    final String count = results.total >= 0
        ? '$shown / ${ogLCompactCount(results.total)}'
        : shown;
    if (!results.hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: OgLSpace.lg,
          vertical: OgLSpace.md,
        ),
        child: Center(
          child: Text(
            count,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(OgLSpace.lg),
      child: Center(
        child: FilledButton.tonalIcon(
          onPressed: _loadingMore ? null : () => unawaited(_loadMore()),
          icon: const Icon(OgLIcons.expandMore, size: OgLIconSize.md),
          label: Text(
            '${OgLI18n.instance.t('common', 'nextMatch')} · $count',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }

  String _repoSubtitle(GhRepo repo) {
    final List<String> meta = <String>[
      if (repo.language != null && repo.language!.isNotEmpty) repo.language!,
      // ★ S-9：与发现卡同一口径（`12.3k` 而不是裸整数 `123456`）。
      _t('starsCount', {'count': ogLCompactCount(repo.stars)}),
      if (repo.isPrivate) _t('private'),
    ];
    final String? desc = repo.description;
    return desc == null || desc.isEmpty
        ? meta.join(' · ')
        : '${meta.join(' · ')} — $desc';
  }

  /// 该命中是否是「仓库命中行」——即行内挂了与仓库页应用栏成对的共享元素。
  ///
  /// 只有仓库命中行（标题就是 `fullName`、无 `initialPath`）才成对；代码命中
  /// 的标题是文件路径，按 gist 先例（`gist_detail_page.dart`）不硬凑标题 Hero。
  bool _isRepoRow(OgLSearchHit hit) {
    final GhRepo? repo = hit.repo;
    return repo != null &&
        hit.user == null &&
        hit.initialPath == null &&
        hit.title == repo.fullName;
  }

  Future<void> _open(OgLSearchHit hit) async {
    final String? user = hit.user;
    if (user != null && user.isNotEmpty) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext context) =>
              UserPage(surface: widget.surface, username: user),
        ),
      );
      return;
    }
    final GhRepo? repo = hit.repo;
    if (repo == null) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => RepoPage(
          surface: widget.surface,
          repo: repo,
          initialPath: hit.initialPath,
          // 与结果行的共享元素 scope 一致（否则 Hero tag 不匹配、静默不飞）；
          // 非仓库命中行没有源侧 Hero → 传空串关闭目标侧 Hero（不留单向死代码）。
          sharedScope: _isRepoRow(hit) ? 'search' : '',
        ),
      ),
    );
  }

  /// 结果区（「开始搜索」↔ 结果 / 旧结果 → 新结果）统一走淡入切换。
  ///
  /// 档位 0 / 系统「减少动效」时直接返回子控件（零时长、不建额外 `Stack`）。
  Widget _switchResult(Widget child) {
    if (!OgLAnim.enabled(context)) {
      return child;
    }
    return OgLSurfaceSwitch(child: child);
  }

  @override
  Widget build(BuildContext context) {
    final AsyncController<_Results>? controller =
        _query.isEmpty ? null : _controllers[_mode];
    return Scaffold(
      appBar: OgLAppBar(title: Text(_t('searchResults'))),
      body: Column(
        children: <Widget>[
          // ★ S-20：范围选择改用全仓统一的 FilterChip 横滑行（与发现页 / 议题
          //   tab 同族）。`SegmentedButton` 三段在 320dp + 德语/俄语下接近溢出
          //   临界，且与全仓筛选控件不同族。chip 行自带左右 `lg` 留白，不再
          //   外套一层 Padding（否则双份留白）。
          OgLIssuesFilterChips(
            selected: _mode,
            labels: <String>[
              _t('tabRepos'),
              _t('tabCode'),
              _t('tabUsers'),
            ],
            onSelect: (int index) {
              if (index != _mode) {
                setState(() {
                  _mode = index;
                  _query = '';
                });
                unawaited(_run());
              }
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OgLSpace.lg,
              0,
              OgLSpace.lg,
              OgLSpace.xxs,
            ),
            child: Column(
              children: <Widget>[
                TextField(
                  controller: _input,
                  // ★ U-1：进页即聚焦（有初始词时不抢焦点，避免结果被键盘盖住）。
                  autofocus: widget.query.isEmpty,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: _t('queryHint'),
                    prefixIcon: const Icon(OgLIcons.search),
                  ),
                  onChanged: (String _) => _scheduleSearch(),
                  onSubmitted: (String _) => unawaited(_run()),
                ),
                // ★ S-16 / U-11：仓库内搜索的作用域必须**可见且可解除** ——
                //   此前作用域只体现在查询串里，界面看不出结果被限在哪个仓库。
                if (_scope != null && _scope!.isNotEmpty && _mode == 1)
                  Padding(
                    padding: const EdgeInsets.only(top: OgLSpace.sm),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: InputChip(
                        label: Text(
                          'repo: $_scope',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onDeleted: () {
                          setState(() => _scope = null);
                          _pageByMode[_mode] = 1;
                          _query = '';
                          unawaited(_run());
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _switchResult(
              controller == null
                  ? KeyedSubtree(
                      key: const ValueKey<String>('start'),
                      child: OgLAsyncEmptyPane(
                        icon: OgLIcons.search,
                        text: _t('startHint'),
                        topAligned: true,
                      ),
                    )
                  : KeyedSubtree(
                      key: ValueKey<String>('results-$_mode-$_dataStamp'),
                      child: AsyncView<_Results>(
                        controller: controller,
                        emptyIcon: OgLIcons.searchOff,
                        emptyText: _t('noResults', {'query': _query}),
                        // 3A-P2-3：重搜必须真正发请求。`_run()` 在 q 未变且
                        //    结果非空时会提前 return，空态按钮因此是空操作。
                        emptyAction: FilledButton.tonal(
                          onPressed: () {
                            _query = '';
                            unawaited(_run());
                          },
                          child: Text(_t('searchAgain')),
                        ),
                        builder: (BuildContext context, _Results results) {
                          final List<OgLSearchHit> hits = results.hits;
                          // ★ S-3：尾行 = 「下一页」按钮 / 「已全部加载」。
                          //   此前固定 30 条、无总数、无截断提示，用户既翻不了页
                          //   也不知道只有 30 条。显式按钮（不自动触底）因为
                          //   Search 配额太贵（认证 30/min、游客 10/min）。
                          final bool showTail =
                              results.hasMore || results.total >= 0;
                          return ListView.separated(
                            // ★ S-25：滚结果时收起键盘，别让最后几条被挡住。
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            itemCount: hits.length + (showTail ? 1 : 0),
                            separatorBuilder:
                                (BuildContext context, int index) =>
                                    const Divider(height: 1),
                            itemBuilder: (BuildContext context, int index) {
                              if (index >= hits.length) {
                                return _tailRow(context, results);
                              }
                              final OgLSearchHit hit = hits[index];
                              // ★ v30 3批A（P0-1a）：仓库命中行与仓库页应用栏**成对**
                              //   共享图标 / 标题——形态与 scope 跟 `search_shared.dart`
                              //   的仓库卡一致（裸 `Icon(size: md, onSurfaceVariant)` +
                              //   `fullName`）。文件 / 用户命中没有对应 Hero，不共享。
                              final bool repoRow = _isRepoRow(hit);
                              final GhRepo? repo = repoRow ? hit.repo : null;
                              return OgLReveal(
                                // ★ v30 批5-C（AC-21）：只有首屏前几行错峰；第 9 项起
                                //   `delay: null` = 静态上屏（避免高档位下尾部整批迟到）。
                                delay: index < _kStaggerRows
                                    ? OgLAnim.staggerOf(context, index)
                                    : null,
                                // 模糊只给前几项：每层 ImageFiltered 都是一次 saveLayer。
                                allowBlur: index < 6,
                                child: ListTile(
                                  leading: hit.user != null &&
                                          hit.avatarUrl != null &&
                                          hit.avatarUrl!.isNotEmpty
                                      ? ClipOval(
                                          child: Image.network(
                                            hit.avatarUrl!,
                                            width: OgLIconSize.avatar,
                                            height: OgLIconSize.avatar,
                                            fit: BoxFit.cover,
                                            // 40dp 头像按 3 倍屏解码（120px）。
                                            cacheWidth: OgLAvatarDecode.avatar,
                                            semanticLabel: hit.title,
                                            errorBuilder: (BuildContext _,
                                                    Object __,
                                                    StackTrace? ___) =>
                                                const Icon(
                                              OgLIcons.personOutline,
                                              size: OgLIconSize.avatar,
                                            ),
                                          ),
                                        )
                                      : repo != null
                                          ? OgLSharedElement(
                                              tag: ogLSharedTagRepoIcon(
                                                repo.fullName,
                                                scope: 'search',
                                              ),
                                              material: false,
                                              child: Icon(
                                                repo.isPrivate
                                                    ? OgLIcons.lockOutline
                                                    : OgLIcons.folderOutlined,
                                                size: OgLIconSize.md,
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                            )
                                          : Icon(
                                              hit.user != null
                                                  ? OgLIcons.personOutline
                                                  : hit.initialPath == null
                                                      ? OgLIcons.folderOutlined
                                                      : OgLIcons
                                                          .descriptionOutlined,
                                            ),
                                  title: repo != null
                                      ? OgLSharedTitle(
                                          tag: ogLSharedTagRepoTitle(
                                            repo.fullName,
                                            scope: 'search',
                                          ),
                                          child: Text(
                                            hit.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        )
                                      : Text(
                                          hit.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                  // ★ S-8：代码命中在标题（文件路径）下面**固定**
                                  //   显示所属仓库（`owner/repo`）—— 此前完全看不出
                                  //   `README.md` 属于哪个仓库，只能逐条点进去。
                                  subtitle: _hitSubtitle(context, hit),
                                  onTap: () => unawaited(_open(hit)),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
