/// L3 展示级 · PR 详情（描述 + 变更文件）。
///
/// - 描述按 Markdown 渲染；
/// - 文件列表带 `+N / -M` 统计；有补丁文本时可展开查看（等宽）。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/feedback/error_presenter.dart';
import '../controller/feedback/link_opener.dart';
import '../controller/feedback/notifier.dart';
import '../controller/format/gh_format.dart';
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
import '../view/widgets/actions/og_l_run_status.dart';
import '../view/widgets/content/diff_file_tile.dart';
import '../view/widgets/content/readme_view.dart';
import '../view/widgets/rows/flat_list.dart';
import '../view/widgets/rows/og_l_list.dart';
import 'readme_image_viewer_page.dart';

/// 取 `pull_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'pull_page', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// PR 详情页。
class PullPage extends StatefulWidget {
  /// 创建页面。
  const PullPage({
    required this.surface,
    required this.fullName,
    required this.pull,
    required this.number,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 仓库全名（`owner/repo`）。
  final String fullName;

  /// PR 原始对象（列表接口返回的 Map）。
  final Map<String, dynamic> pull;

  /// PR 编号。
  final int number;

  @override
  State<PullPage> createState() => _PullPageState();
}

class _PullPageState extends State<PullPage> {
  AsyncController<List<Map<String, dynamic>>>? _files;

  /// PR 详情镜像：列表项（Pull Request Simple）没有布尔 `merged` / `mergeable`，
  /// 打开后取一次 `GET pulls/{n}` 回填（P2-1）；通知入口只有 number 也能用。
  late Map<String, dynamic> _pull = widget.pull;

  @override
  void initState() {
    super.initState();
    _filesC().loadIfNeeded();
    unawaited(_loadDetail());
  }

  Future<void> _loadDetail() async {
    try {
      final Map<String, dynamic>? detail =
          await widget.surface.domain.api.pull(widget.fullName, widget.number);
      if (!mounted || detail == null) {
        return;
      }
      setState(() => _pull = detail);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      OgLNotifier.of(context).warning(ogLUserError(error));
    }
  }

  Future<void> _refresh() async {
    await Future.wait<void>(<Future<void>>[
      _filesC().load(),
      _loadDetail(),
    ]);
  }

  @override
  void dispose() {
    _files?.dispose();
    super.dispose();
  }

  AsyncController<List<Map<String, dynamic>>> _filesC() {
    final existing = _files;
    if (existing != null) {
      return existing;
    }
    final controller = AsyncController<List<Map<String, dynamic>>>(
      label: _t('changedFiles'),
      isEmpty: (List<Map<String, dynamic>> value) => value.isEmpty,
      // 超过 100 个文件的 PR 不能只取第 1 页（P1-3）。
      loader: () => _allPullFiles(),
    );
    _files = controller;
    return controller;
  }

  Future<List<Map<String, dynamic>>> _allPullFiles() async {
    final List<Map<String, dynamic>> all = <Map<String, dynamic>>[];
    const int perPage = 100;
    for (int page = 1; page <= 10; page++) {
      if (!mounted) {
        break;
      }
      final List<Map<String, dynamic>> chunk = await widget.surface.domain.api
          .pullFiles(widget.fullName, widget.number,
              perPage: perPage, page: page);
      all.addAll(chunk);
      if (chunk.length < perPage) {
        break;
      }
    }
    return all;
  }

  /// PR 状态 → 中文（打开 / 已合并 / 草稿 / 已关闭）。
  String _stateText() {
    final String state = ghStr(_pull, 'state');
    if (_isMerged) {
      return _t('merged');
    }
    if (state == 'closed') {
      return _t('closed');
    }
    if (_pull['draft'] == true) {
      return _t('draft');
    }
    return state == 'open' || state.isEmpty ? _t('open') : _t('closed');
  }

  bool get _isMerged =>
      _pull['merged'] == true || ghStr(_pull, 'merged_at').isNotEmpty;

  // ★ v30 批6-C（V-47）：状态 → tone 走唯一映射表（open / merged → primary，
  //   其余 → neutral）。
  OgLTone _stateTone() =>
      ogLStateTone(ghStr(_pull, 'state'), merged: _isMerged);

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String title = ghStr(_pull, 'title');
    final String body = ghStrOrNull(_pull, 'body') ?? '';
    return Scaffold(
      appBar: OgLAppBar(
        // ★ v30 批3-B（P1-1）：与仓库 PR 行同一文案函数（`#N 标题`）——
        //   原来这里只有 `#N`，Hero 起飞瞬间文字被换掉。
        title: OgLSharedTitle(
          tag: ogLSharedTagPullTitle(widget.fullName, widget.number),
          child: Text(
            ogLSharedNumberedTitle(widget.number, title),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      body: OgLRefreshIndicator(
        onRefresh: _refresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            // 头部：常量级 widget 数量，一次性构建即可；
            // 数据行交给下面的 sliver 懒加载（长列表不再一次性构建）。
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                  OgLSpace.lg, OgLSpace.lg, OgLSpace.lg, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  // ★ v30 批6-C（V-56）：详情页首屏补错峰入场（档位 0 直接渲染）。
                  children: OgLRevealList.of(context, <Widget>[
                    Text(title, style: theme.textTheme.titleLarge),
                    const SizedBox(height: OgLSpace.sm),
                    Row(
                      children: <Widget>[
                        OgLStatusPill(
                          _stateText(),
                          tone: _stateTone(),
                        ),
                        const SizedBox(width: OgLSpace.sm),
                        Expanded(
                          child: Text(
                            '${_t('byAuthor', {'login': ghLogin(_pull)})} · '
                            '${ghDate(_pull, 'created_at')}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: OgLSpace.md),
                    if (body.trim().isNotEmpty)
                      Card(
                        elevation: 0,
                        color: theme.colorScheme.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: OgLRadius.cMd,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(OgLSpace.lg),
                          child: ReadmeView(
                            markdown: body,
                            // 相对链接 / 锚点基址（HEAD → 默认分支）。
                            linkBase: githubBlobBase(widget.fullName),
                            // 相对图（`![](docs/a.png)`）按仓库 raw 取。
                            imageBase: githubRawBase(widget.fullName),
                            // 此前缺 onInvalidLink：无效链接点了没有任何反馈。
                            onInvalidLink: (String m) =>
                                OgLNotifier.of(context).warning(m),
                            onOpenLink: (Uri uri) {
                              unawaited(openExternalLink(uri, tag: 'PR'));
                            },
                            onOpenImage: (BuildContext ctx,
                                    ReadmeImageSource source,
                                    String alt,
                                    String? tag) =>
                                showReadmeImageViewer(ctx,
                                    source: source, alt: alt, heroTag: tag),
                          ),
                        ),
                      ),
                    const SizedBox(height: OgLSpace.lg),
                    const OgLDivider(height: 1),
                    OgLSectionHeader(_t('changedFiles'), inset: true),
                  ]),
                ),
              ),
            ),
            OgLAsyncSliver<List<Map<String, dynamic>>>(
              controller: _filesC(),
              padding: const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
              itemCountOf: (List<Map<String, dynamic>> files) => files.length,
              itemBuilder: (
                BuildContext context,
                List<Map<String, dynamic>> files,
                int index,
              ) =>
                  _fileTile(files[index]),
              emptyIcon: OgLIcons.descriptionOutlined,
              emptyText: _t('noChangedFiles'),
              emptyAction: FilledButton.tonal(
                onPressed: () => unawaited(_filesC().load()),
                child: Text(OgLI18n.instance.t('common', 'emptyActionRefresh')),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: OgLSpace.xl)),
          ],
        ),
      ),
    );
  }

  Widget _fileTile(Map<String, dynamic> file) {
    final String name = ghStr(file, 'filename');
    final int additions = ghInt(file, 'additions');
    final int deletions = ghInt(file, 'deletions');
    final String subtitle =
        '${ghFileStatusText(ghStr(file, 'status'))} · +$additions / -$deletions';
    return OgLDiffFileTile(
      name: name,
      subtitle: subtitle,
      patch: ghStrOrNull(file, 'patch'),
    );
  }
}
