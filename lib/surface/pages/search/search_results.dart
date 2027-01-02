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
  AsyncController<List<OgLSearchHit>>? _results;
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
    _results?.dispose();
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
    if (q.isEmpty) {
      // ★ 清空搜索词：必须清掉上一次结果，否则输入框空了却还显示旧命中。
      _debounce?.cancel();
      _results?.dispose();
      if (mounted) {
        setState(() {
          _results = null;
          _query = '';
        });
      }
      return;
    }
    if (q == _query && _results != null) {
      return;
    }
    _query = q;
    final AsyncController<List<OgLSearchHit>> controller =
        AsyncController<List<OgLSearchHit>>(
      label: _t(
        _mode == 0
            ? 'repoSearch'
            : _mode == 1
                ? 'codeSearch'
                : 'userSearch',
      ),
      isEmpty: (List<OgLSearchHit> value) => value.isEmpty,
      loader: () async {
        if (_mode == 0) {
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
        if (_mode == 2) {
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
      },
    );
    final AsyncController<List<OgLSearchHit>>? old = _results;
    setState(() => _results = controller);
    old?.dispose();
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

  @override
  Widget build(BuildContext context) {
    final AsyncController<List<OgLSearchHit>>? controller = _results;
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
            child: controller == null
                ? OgLAsyncEmptyPane(
                    icon: OgLIcons.search,
                    text: _t('startHint'),
                    topAligned: true,
                  )
                : AsyncView<List<OgLSearchHit>>(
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
                    builder: (BuildContext context, List<OgLSearchHit> hits) =>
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
                          delay: OgLAnim.staggerOf(context, index),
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
                                      errorBuilder: (BuildContext _, Object __,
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
                                                : OgLIcons.descriptionOutlined,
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
        ],
      ),
    );
  }
}
