/// L3 展示级 · 提交详情（元信息 + 分色补丁）。
///
/// - 与父提交比较（`parents.first → sha`），列出变更文件；
/// - 补丁按行分色：`+` 绿 / `-` 红 / `@@` 强调色（其余正常）；
/// - 初始提交（无父提交）给出明确说明，而不是空白。
library;

import 'package:flutter/material.dart';

import '../controller/format/gh_format.dart';
import '../controller/state/async_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../types.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/og_l_app_bar.dart';
import '../view/page_kit.dart';
import '../view/theme.dart';
import '../view/tokens/og_l_font.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/content/diff_file_tile.dart';

/// 取 `commit_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'commit_page', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// 提交详情页。
class CommitPage extends StatefulWidget {
  /// 创建页面。
  const CommitPage({
    required this.surface,
    required this.fullName,
    required this.commit,
    super.key,
  });

  /// 表面桥。
  final SurfaceBridge surface;

  /// 仓库全名（`owner/repo`）。
  final String fullName;

  /// 提交对象。
  final GhCommit commit;

  @override
  State<CommitPage> createState() => _CommitPageState();
}

class _CommitPageState extends State<CommitPage> {
  AsyncController<List<Map<String, dynamic>>>? _diff;

  @override
  void initState() {
    super.initState();
    _diffC().loadIfNeeded();
  }

  @override
  void dispose() {
    _diff?.dispose();
    super.dispose();
  }

  AsyncController<List<Map<String, dynamic>>> _diffC() {
    final existing = _diff;
    if (existing != null) {
      return existing;
    }
    final controller = AsyncController<List<Map<String, dynamic>>>(
      label: _t('changes'),
      isEmpty: (List<Map<String, dynamic>> value) => value.isEmpty,
      loader: () {
        final List<String> parents = widget.commit.parentShas;
        if (parents.isEmpty) {
          return Future<List<Map<String, dynamic>>>.value(
            const <Map<String, dynamic>>[],
          );
        }
        return widget.surface.domain.api
            .compare(widget.fullName, parents.first, widget.commit.sha);
      },
    );
    _diff = controller;
    return controller;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final GhCommit commit = widget.commit;
    // ★ v30 批6-C（V-32）：页面壳统一走 `OgLPageScaffold`（限宽 720 / 安全区 /
    //   下拉刷新 / 底部留白一处实现），不再各页手写 `Scaffold + SafeArea +
    //   RefreshIndicator`。刷新逻辑不变（下拉 = 重拉 diff）。
    return OgLPageScaffold(
      appBar: OgLAppBar(
        // ★ v30 批3-B（P1-1）：共享标题文案与仓库提交行同源
        //   （`ogLSharedCommitTitle` = 提交信息首行）——原来这里只显示短 SHA，
        //   两侧文案完全不同 → Hero 起飞瞬间被换字。完整 SHA 在正文卡片里。
        title: OgLSharedTitle(
          tag: ogLSharedTagCommitTitle(widget.fullName, commit.sha),
          child: Text(
            ogLSharedCommitTitle(commit.subject, ghShortSha(commit.sha)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      onRefresh: () => _diffC().load(),
      body: CustomScrollView(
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
                  Card(
                    // ★ v29 P2（V1-16）：Card 主题自带 16dp 水平 margin，叠在页面
                    //   已经给的 lg 内边距上 → 卡片缩进 32dp，紧邻分隔线只有 16dp，
                    //   纵向边缘对不齐。这里归零，让卡片左缘与分隔线同一条竖线。
                    margin: EdgeInsets.zero,
                    elevation: 0,
                    color: theme.colorScheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: OgLRadius.cMd,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(OgLSpace.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          SelectableText(
                            commit.sha,
                            style: const TextStyle(
                              fontFamily: kOglMonoFamily,
                              fontSize: OgLFont.monoSm,
                            ),
                          ),
                          const SizedBox(height: OgLSpace.sm),
                          Text(
                            '${ghCommitAuthor(commit)} · '
                            '${commit.date?.toIso8601String().split('T').first ?? ''}',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: OgLSpace.md),
                          SelectableText(commit.message),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: OgLSpace.lg),
                  // 本页正文整体已有 lg 内边距（卡片/标题/分隔线同一条 16dp 竖线），
                  // 所以这里不再叠 indent（叠了会变成 32dp，反而对不上文字起点）。
                  const Divider(height: 1),
                  // ★ v29 P2（V1-15）：分隔线原本直接跟「Changed Files」标题，
                  //   实测墨迹间距只有 5dp，与页内其它 lg/md 级留白节奏不齐。
                  const SizedBox(height: OgLSpace.md),
                  Text(_t('changedFiles'), style: theme.textTheme.titleMedium),
                  const SizedBox(height: OgLSpace.sm)
                ]),
              ),
            ),
          ),
          OgLAsyncSliver<List<Map<String, dynamic>>>(
            controller: _diffC(),
            padding: const EdgeInsets.symmetric(horizontal: OgLSpace.lg),
            itemCountOf: (List<Map<String, dynamic>> files) => files.length,
            itemBuilder: (
              BuildContext context,
              List<Map<String, dynamic>> files,
              int index,
            ) =>
                _fileTile(files[index]),
            emptyIcon: OgLIcons.history,
            // 批 1a：原「网页查看」CTA 无已验证的查看路由调用，属假 CTA，
            // 按任务书删除按钮、保留空态文案。
            emptyText: (widget.commit.parentShas.isEmpty
                ? _t('initialCommit')
                : _t('noChanges')),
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
    final String subtitle =
        '${ghFileStatusText(ghStr(file, 'status'))} · +$additions / -$deletions';
    return OgLDiffFileTile(
      name: name,
      subtitle: subtitle,
      patch: ghStrOrNull(file, 'patch'),
    );
  }
}
