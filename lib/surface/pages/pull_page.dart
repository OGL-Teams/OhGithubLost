/// L3 展示级 · PR 详情（描述 + 变更文件）。
///
/// - 描述按 Markdown 渲染；
/// - 文件列表带 `+N / -M` 统计；有补丁文本时可展开查看（等宽）。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/async_controller.dart';
import '../controller/gh_format.dart';
import '../controller/link_opener.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/theme.dart';
import '../view/tokens/og_l_font.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/og_l_list.dart';
import '../view/widgets/readme_view.dart';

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

  @override
  void initState() {
    super.initState();
    _filesC().loadIfNeeded();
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
      loader: () =>
          widget.surface.domain.api.pullFiles(widget.fullName, widget.number),
    );
    _files = controller;
    return controller;
  }

  /// PR 状态 → 中文（打开 / 已合并 / 草稿 / 已关闭）。
  String _stateText() {
    final String state = ghStr(widget.pull, 'state');
    // 列表接口（Pull Request Simple）没有布尔 merged；靠 merged_at / merge_commit_sha。
    final bool merged = ghStr(widget.pull, 'merged_at').isNotEmpty ||
        ghStr(widget.pull, 'merge_commit_sha').isNotEmpty;
    final bool draft = widget.pull['draft'] == true;
    if (merged) {
      return _t('merged');
    }
    if (state == 'closed') {
      return _t('closed');
    }
    if (draft) {
      return _t('draft');
    }
    return state == 'open' ? _t('open') : state;
  }

  OgLTone _stateTone() {
    if (ghStr(widget.pull, 'merged_at').isNotEmpty ||
        widget.pull['merged'] == true ||
        ghStr(widget.pull, 'merge_commit_sha').isNotEmpty) {
      return OgLTone.primary;
    }
    return ghStr(widget.pull, 'state') == 'open'
        ? OgLTone.primary
        : OgLTone.neutral;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String title = ghStr(widget.pull, 'title');
    final String body = ghStrOrNull(widget.pull, 'body') ?? '';
    return Scaffold(
      appBar: OgLAppBar(
        title: Text(
          '#${widget.number}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: CustomScrollView(
        slivers: <Widget>[
          // 头部：常量级 widget 数量，一次性构建即可；
          // 数据行交给下面的 sliver 懒加载（长列表不再一次性构建）。
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
                OgLSpace.lg, OgLSpace.lg, OgLSpace.lg, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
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
                          '${_t('byAuthor', {
                                'login': ghLogin(widget.pull)
                              })} · '
                          '${ghDate(widget.pull, 'created_at')}',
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
                        borderRadius: OgLRadius.cLg,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(OgLSpace.lg),
                        child: ReadmeView(
                          markdown: body,
                          onOpenLink: (Uri uri) {
                            unawaited(openExternalLink(uri, tag: 'PR'));
                          },
                        ),
                      ),
                    ),
                  const SizedBox(height: OgLSpace.lg),
                  const OgLDivider(height: 1),
                  Text(_t('changedFiles'), style: theme.textTheme.titleMedium),
                  const SizedBox(height: OgLSpace.sm)
                ],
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
            emptyIcon: Icons.description_outlined,
            emptyText: _t('noChangedFiles'),
            emptyAction: FilledButton.tonal(
              onPressed: () => unawaited(_filesC().load()),
              child: Text(OgLI18n.instance.t('common', 'emptyActionRefresh')),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: OgLSpace.xl)),
        ],
      ),
    );
  }

  Widget _fileTile(Map<String, dynamic> file) {
    final String name = ghStr(file, 'filename');
    final int additions = ghInt(file, 'additions');
    final int deletions = ghInt(file, 'deletions');
    final String? patch = ghStrOrNull(file, 'patch');
    final String subtitle =
        '${ghFileStatusText(ghStr(file, 'status'))} · +$additions / -$deletions';
    if (patch == null || patch.trim().isEmpty) {
      return ListTile(
        leading: const Icon(Icons.description_outlined),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(subtitle),
      );
    }
    return ExpansionTile(
      leading: const Icon(Icons.description_outlined),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle),
      childrenPadding:
          const EdgeInsets.fromLTRB(OgLSpace.lg, 0, OgLSpace.lg, OgLSpace.lg),
      children: <Widget>[
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(OgLSpace.md),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: OgLRadius.cSm,
          ),
          child: SelectableText(
            patch,
            style: const TextStyle(
                fontFamily: kOglMonoFamily, fontSize: OgLFont.monoSm),
          ),
        ),
      ],
    );
  }
}
