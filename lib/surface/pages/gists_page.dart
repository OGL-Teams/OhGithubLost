/// L3 展示级 · Gist 列表。
///
/// - 一行一条：描述（缺省用首个文件名）/ 文件数 / 可见性 / 更新时间；
/// - 点击进入详情页（详情页支持查看、编辑、删除）；
/// - 右上角可新建；也可用系统浏览器打开。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../controller/feedback/link_opener.dart';
import '../controller/feedback/notifier.dart';
import '../controller/format/gh_format.dart';
import '../controller/state/paged_controller.dart';
import '../core/i18n/og_l_i18n.dart';
import '../surface_bridge.dart';
import '../view/async/async_view.dart';
import '../view/motion/animations.dart';
import '../view/page_kit.dart';
import '../view/refresh_indicator.dart';
import '../view/tokens/og_l_icons.dart';
import '../view/tokens/og_l_radius.dart';
import '../view/tokens/og_l_space.dart';
import '../view/widgets/actions/scroll_aware_action.dart';
import '../view/widgets/rows/og_l_list.dart';
import './gist_detail_page.dart';
import './new_gist_page.dart';

/// 取 `gists_page` 分片文案。
String _t(String key, [Map<String, Object?>? args]) => OgLI18n.instance.t(
    'gists_page', key,
    args:
        args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')));

/// Gist 列表页。
class GistsPage extends StatefulWidget {
  /// 创建页面。
  const GistsPage({required this.surface, super.key});

  /// 表面桥。
  final SurfaceBridge surface;

  @override
  State<GistsPage> createState() => _GistsPageState();
}

class _GistsPageState extends State<GistsPage> {
  /// 每页条数（也是「可能还有更多」的判据：本页返回数 < perPage 即到底）。
  static const int _perPage = 100;

  /// 分页控制器：累积列表 + 加载更多 + 请求代次（旧响应丢弃）。
  PagedController<Map<String, dynamic>>? _paged;

  /// 列表滚动位置：交给 [ScrollAwareAction] 判定「下滑收边 / 上滑弹回」。
  /// （此前 FAB 未包 ScrollAwareAction，与首页/仓库页的滚动手势反馈不一致。）
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    unawaited(_pagedC().refresh());
  }

  @override
  void dispose() {
    _scroll.dispose();
    _paged?.dispose();
    super.dispose();
  }

  PagedController<Map<String, dynamic>> _pagedC() {
    final PagedController<Map<String, dynamic>>? existing = _paged;
    if (existing != null) {
      return existing;
    }
    final PagedController<Map<String, dynamic>> controller =
        PagedController<Map<String, dynamic>>(
      loader: (int page) =>
          widget.surface.domain.api.gists(perPage: _perPage, page: page),
      pageSize: _perPage,
      // 翻页期间有新 Gist 时条目会整体位移：按 id 去重，避免重复行。
      keyOf: (Map<String, dynamic> gist) => gist['id'],
    );
    _paged = controller;
    return controller;
  }

  /// 描述缺省时用文件名（GitHub 网页端也是这个行为）。
  String _titleOf(Map<String, dynamic> gist) {
    final Object? description = gist['description'];
    if (description is String && description.trim().isNotEmpty) {
      return description.trim();
    }
    final Object? files = gist['files'];
    if (files is Map<Object?, Object?> && files.isNotEmpty) {
      return '${files.keys.first}';
    }
    return _t('noDescription');
  }

  int _fileCountOf(Map<String, dynamic> gist) {
    final Object? files = gist['files'];
    return files is Map<Object?, Object?> ? files.length : 0;
  }

  Future<void> _openDetail(Map<String, dynamic> gist) async {
    final String id = ghStr(gist, 'id');
    if (id.isEmpty) {
      if (mounted) {
        OgLNotifier.of(context).info(_t('missingId'));
      }
      return;
    }
    final bool? changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => GistDetailPage(
          sharedGistId: '${gist['id']}',
          surface: widget.surface,
          gistId: id,
        ),
      ),
    );
    if (changed == true && mounted) {
      await _pagedC().refresh();
    }
  }

  Future<void> _create() async {
    final bool? created = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => NewGistPage(surface: widget.surface),
      ),
    );
    if (created == true && mounted) {
      OgLNotifier.of(context).info(_t('created'));
      await _pagedC().refresh();
    }
  }

  Future<void> _openInBrowser(Map<String, dynamic> gist) async {
    final String url = ghStr(gist, 'html_url');
    if (url.isEmpty) {
      if (mounted) {
        OgLNotifier.of(context).info(_t('noOpenLink'));
      }
      return;
    }
    await openLinkOrCopy(context, url, tag: 'Gist');
  }

  /// 列表尾部：分页错误（可重试）/ 加载下一页 / 「可能还有更多 + 加载更多」。
  ///
  /// ★ v30 批5-B（AB-08）：三种尾部形态此前是整块硬换（`itemCount` 不变时
  ///   直接换 Widget），现在套档位化淡入（`OgLSurfaceSwitch`，档位 0 瞬时）。
  Widget? _footer(
    BuildContext context,
    ThemeData theme,
    PagedController<Map<String, dynamic>> paged,
  ) {
    final String? error = paged.error;
    if (error != null) {
      return _footerPane(
        'error',
        Padding(
          padding: const EdgeInsets.all(OgLSpace.md),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Flexible(
                child: Text(error, style: theme.textTheme.bodySmall),
              ),
              const SizedBox(width: OgLSpace.sm),
              TextButton(
                onPressed:
                    paged.loading ? null : () => unawaited(paged.loadMore()),
                child: Text(OgLI18n.instance.t('common', 'retry')),
              ),
            ],
          ),
        ),
      );
    }
    if (paged.loading) {
      return _footerPane(
        'loading',
        const Padding(
          padding: EdgeInsets.all(OgLSpace.md),
          child: Center(child: OgLInlineSpinner()),
        ),
      );
    }
    if (paged.done) {
      return null;
    }
    return _footerPane(
      'more',
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: OgLSpace.lg,
          vertical: OgLSpace.md,
        ),
        child: Column(
          children: <Widget>[
            Text(
              _t('gistsMore'),
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: OgLSpace.sm),
            OutlinedButton(
              onPressed: () => unawaited(paged.loadMore()),
              child: Text(_t('gistsLoadMore')),
            ),
          ],
        ),
      ),
    );
  }

  /// 尾部形态切换包装（错 / 转圈 / 加载更多三态互换走档位化过渡）。
  Widget _footerPane(String state, Widget child) => OgLSurfaceSwitch(
        child: KeyedSubtree(
          key: ValueKey<String>('gists-footer-$state'),
          child: child,
        ),
      );

  /// 列表级错误的口径校正（★ v29 P2 · V1-31，不新增 i18n 键）。
  ///
  /// `ogLUserError` 把 404 一律说成「请求的内容已不存在」——这对**详情页**是对的，
  /// 对**列表页**（整表没拉到）是误导。这里只把这一种说法换成通用的
  /// `shell.errorUnknown`，其余原因原样保留。
  String _listErrorMessage(String message) {
    final OgLI18n i18n = OgLI18n.instance;
    final String notFound = i18n.t('shell', 'errorNotFound');
    if (notFound.isEmpty || message != notFound) {
      return message;
    }
    final String fallback = i18n.t('shell', 'errorUnknown');
    return fallback.isEmpty ? message : fallback;
  }

  /// 四态（骨架 / 整表错误 / 空 / 数据）切换包装（★ v30 批5-B · AB-09）。
  ///
  /// 只包「骨架 / 错 / 空」三态（同 `async_view.dart` 的取舍）：`OgLSurfaceSwitch`
  /// 内部是 `Stack`，数据态里的 `OgLRefreshIndicator > ListView` 若进 `Stack`
  /// 会有无界高 / 双重滚动的问题；数据态改用单子层 `OgLReveal` 淡入。
  Widget _statePane(String state, Widget child) => OgLSurfaceSwitch(
        child: KeyedSubtree(
          key: ValueKey<String>('gists-$state'),
          child: child,
        ),
      );

  /// 首屏行数账本（★ v30 批5-B · AB-11）：错峰入场只给**首个有内容的帧**的
  /// 那些行；`loadMore` 追加的行 `delay: null`（静态上屏），否则满档
  /// （`revealAll`）下 `staggerOf` 被钳制而非 `null` ⇒ 追加行会重播入场。
  int _entranceLimit = 0;
  bool _entranceDone = false;

  int _entranceCount(int count) {
    if (!_entranceDone && count > 0) {
      _entranceLimit = count;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _entranceDone = true;
      });
    }
    return _entranceLimit;
  }

  Widget _body(BuildContext context, ThemeData theme) {
    final PagedController<Map<String, dynamic>> paged = _pagedC();
    if (paged.items.isEmpty && paged.loading) {
      return _statePane(
        'loading',
        const Align(
          alignment: Alignment.topCenter,
          // 真实行 = OgLListRow（音调图标 40 + 标题 + 副标题 + 状态药丸 trailing）。
          child: OgLAsyncSkeleton(
            rows: 4,
            showLeading: true,
            showTrailing: true,
          ),
        ),
      );
    }
    if (paged.error != null && paged.items.isEmpty) {
      return _statePane(
        'error',
        OgLAsyncErrorPane(
          // ★ v29 P2（V1-31）：列表页原样透出 `shell.errorNotFound`
          //   （「The requested content no longer exists.」）——那是**详情页 404**的口径，
          //   用在整表没拉到时读起来像「某一条被删了」。列表级失败统一换既有通用键
          //   `shell.errorUnknown`（「操作未能完成，请重试」），不新增 i18n 键；
          //   网络/限流/权限等其它原因仍如实展示（信息不丢）。
          message: _listErrorMessage(paged.error!),
          onRetry: paged.refresh,
        ),
      );
    }
    if (paged.items.isEmpty) {
      return _statePane(
        'empty',
        OgLAsyncEmptyPane(
          icon: OgLIcons.articleOutlined,
          text: _t('empty'),
          // ★ v30 批6-C（V-43）：滚动列表页的空态置顶（首屏上方锚定）。
          topAligned: true,
          action: FilledButton.tonal(
            onPressed: _create,
            child: Text(OgLI18n.instance.t('common', 'emptyActionGoCreate')),
          ),
        ),
      );
    }
    final List<Map<String, dynamic>> gists = paged.items;
    final int entranceLimit = _entranceCount(gists.length);
    final Widget? footer = _footer(context, theme, paged);
    // 数据态单子层入场（骨架 → 列表也有过渡；档位 0 直接返回子控件）。
    return OgLReveal(
      delay: Duration.zero,
      child: OgLRefreshIndicator(
        onRefresh: paged.refresh,
        child: NotificationListener<ScrollNotification>(
          onNotification: (ScrollNotification n) {
            if (n.metrics.pixels >= n.metrics.maxScrollExtent - 300 &&
                !paged.loading &&
                !paged.done &&
                paged.error == null) {
              unawaited(paged.loadMore());
            }
            return false;
          },
          child: ListView.separated(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: gists.length + (footer == null ? 0 : 1),
            separatorBuilder: (BuildContext context, int index) =>
                const Divider(height: 1),
            itemBuilder: (BuildContext context, int index) {
              if (index >= gists.length) {
                return footer ?? const SizedBox.shrink();
              }
              final Map<String, dynamic> gist = gists[index];
              final bool isPublic = gist['public'] == true;
              // ★ v30 批5-B（AB-10）：行此前**没有 Key** —— 新建 / 删除后刷新
              //   按位置复用 `OgLReveal` 的 State，新行继承旧的"已播"标记（不播
              //   入场），旧行状态错配。按 gist id 给稳定 Key，入场状态随行。
              return OgLReveal(
                key: ValueKey<String>('gist-${gist['id']}'),
                delay: index < entranceLimit
                    ? OgLAnim.staggerOf(context, index)
                    : null,
                allowBlur: index < 6,
                child: OgLListRow(
                  // ★ v29 B10 批2-A（P1-2）：与详情页应用栏**同一形态**（裸图标 /
                  //   同尺寸同色）。Hero 飞行只淡入目标子控件 —— 源侧带 40dp 音调
                  //   方形底时方形底会在起飞瞬间消失、图标尺寸跳变。
                  leading: OgLSharedElement(
                    tag: ogLSharedTagGistIcon('${gist['id']}'),
                    material: false,
                    child: Icon(
                      OgLIcons.articleOutlined,
                      size: OgLIconSize.md,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  title: _titleOf(gist),
                  subtitle: '${_t('fileCount', {'count': _fileCountOf(gist)})}'
                      ' · ${ghDate(gist, 'updated_at')}',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      OgLStatusPill(
                        isPublic ? _t('public') : _t('private'),
                        tone: isPublic ? OgLTone.primary : OgLTone.neutral,
                      ),
                      IconButton(
                        icon: const Icon(OgLIcons.openExternal),
                        tooltip: _t('openInBrowser'),
                        onPressed: () => unawaited(_openInBrowser(gist)),
                      ),
                    ],
                  ),
                  onTap: () => unawaited(_openDetail(gist)),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // ★ v30 批6-C（V-32）：页面壳走 `OgLPageScaffold`（限宽 720 / 安全区 /
    //   底部留白一处实现）；此前每页各写一遍 `Scaffold + OgLAppBar`。
    return OgLPageScaffold(
      title: Text(_t('title')),
      floatingActionButton: ScrollAwareAction(
        controller: _scroll,
        child: FloatingActionButton.extended(
          onPressed: _create,
          icon: const Icon(OgLIcons.add),
          label: Text(_t('new')),
        ),
      ),
      body: ListenableBuilder(
        listenable: _pagedC(),
        builder: (BuildContext context, Widget? child) => _body(context, theme),
      ),
    );
  }
}
