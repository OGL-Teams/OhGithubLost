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
  final Map<int, AsyncController<List<OgLSearchHit>>> _controllers =
      <int, AsyncController<List<OgLSearchHit>>>{};

  /// 每个模式最近一次请求用的查询词（loader 按模式读它，避免切模式时串台）。
  final Map<int, String> _queryByMode = <int, String>{};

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
  AsyncController<List<OgLSearchHit>> _controllerFor(int mode) {
    final AsyncController<List<OgLSearchHit>>? existing = _controllers[mode];
    if (existing != null) {
      return existing;
    }
    final AsyncController<List<OgLSearchHit>> created =
        AsyncController<List<OgLSearchHit>>(
      label: _t(
        mode == 0
            ? 'repoSearch'
            : mode == 1
                ? 'codeSearch'
                : 'userSearch',
      ),
      isEmpty: (List<OgLSearchHit> value) => value.isEmpty,
      loader: () async {
        final List<OgLSearchHit> hits =
            await _fetch(mode, _queryByMode[mode] ?? '');
        // 数据落地后再自增：结果区 key 只在"拿到新结果"时变（换查询词那一刻
        // 不变），这样淡入发生在旧结果 → 新结果之间，而不是请求发出那一刻。
        _dataStamp++;
        return hits;
      },
    );
    _controllers[mode] = created;
    return created;
  }

  Future<List<OgLSearchHit>> _fetch(int mode, String q) async {
    if (mode == 0) {
      final List<GhRepo> repos =
          await widget.surface.domain.api.searchRepos(q, perPage: 30);
      return repos
          .map(
            (GhRepo repo) => OgLSearchHit(
              title: repo.fullName,
              subtitle: _repoSubtitle(repo),
              repo: repo,
            ),
          )
          .toList();
    }
    if (mode == 2) {
      final List<Map<String, dynamic>> items =
          await widget.surface.domain.api.searchUsers(q, perPage: 30);
      return items.map((Map<String, dynamic> item) {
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
      }).toList();
    }
    final List<Map<String, dynamic>> items =
        await widget.surface.domain.api.searchCode(q, perPage: 30);
    return items.map(_hitFromCode).toList();
  }

  Future<void> _run() async {
    final String rawQuery = _input.text.trim();
    // ★ 6A-01：空查询不得拼出 `repo:owner/repo `（否则进页即搜代码）。
    final String q = rawQuery.isEmpty
        ? ''
        : (widget.repoScope != null &&
                widget.repoScope!.isNotEmpty &&
                _mode == 1 &&
                !rawQuery.contains('repo:'))
            ? 'repo:${widget.repoScope} $rawQuery'
            : rawQuery;
    _debounce?.cancel();
    if (q.isEmpty) {
      // ★ 清空搜索词：必须清掉上一次结果，否则输入框空了却还显示旧命中。
      //   结果区回到「开始搜索」空态（由 `OgLSurfaceSwitch` 淡入切换）。
      _controllers[_mode]?.reset();
      if (mounted) {
        setState(() => _query = '');
      }
      return;
    }
    if (q == _query && _controllers.containsKey(_mode)) {
      return;
    }
    _queryByMode[_mode] = q;
    final AsyncController<List<OgLSearchHit>> controller =
        _controllerFor(_mode);
    if (mounted) {
      setState(() => _query = q);
    }
    unawaited(controller.load());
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
      subtitle: fragment.isEmpty ? _t('openFileHint') : fragment,
      repo: repo.fullName.isEmpty ? null : repo,
      initialPath: path.isEmpty ? null : path,
    );
  }

  String _repoSubtitle(GhRepo repo) {
    final List<String> meta = <String>[
      if (repo.language != null && repo.language!.isNotEmpty) repo.language!,
      _t('starsCount', {'count': repo.stars}),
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
    final AsyncController<List<OgLSearchHit>>? controller =
        _query.isEmpty ? null : _controllers[_mode];
    return Scaffold(
      appBar: OgLAppBar(title: Text(_t('searchResults'))),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              OgLSpace.lg,
              OgLSpace.md,
              OgLSpace.lg,
              OgLSpace.xxs,
            ),
            child: Column(
              children: <Widget>[
                SegmentedButton<int>(
                  segments: <ButtonSegment<int>>[
                    ButtonSegment<int>(value: 0, label: Text(_t('tabRepos'))),
                    ButtonSegment<int>(value: 1, label: Text(_t('tabCode'))),
                    ButtonSegment<int>(value: 2, label: Text(_t('tabUsers'))),
                  ],
                  selected: <int>{_mode},
                  showSelectedIcon: false,
                  onSelectionChanged: (Set<int> selection) {
                    if (selection.isNotEmpty && selection.first != _mode) {
                      setState(() {
                        _mode = selection.first;
                        _query = '';
                      });
                      unawaited(_run());
                    }
                  },
                ),
                const SizedBox(height: OgLSpace.md),
                TextField(
                  controller: _input,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: _t('queryHint'),
                    prefixIcon: const Icon(OgLIcons.search),
                  ),
                  onChanged: (String _) => _scheduleSearch(),
                  onSubmitted: (String _) => unawaited(_run()),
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
                      child: AsyncView<List<OgLSearchHit>>(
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
                        builder:
                            (BuildContext context, List<OgLSearchHit> hits) =>
                                ListView.separated(
                          itemCount: hits.length,
                          separatorBuilder: (BuildContext context, int index) =>
                              const Divider(height: 1),
                          itemBuilder: (BuildContext context, int index) {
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
                                                  Object __, StackTrace? ___) =>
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
                                subtitle: Text(
                                  hit.subtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () => unawaited(_open(hit)),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
