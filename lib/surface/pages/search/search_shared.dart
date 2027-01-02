/// L3 展示级 · 搜索页 Feature Slice 共享小件（`lib/surface/pages/search/`）。
///
/// 从 `pages/search_page.dart` 拆出：发现页与搜索结果页共用的
/// 文案助手、相对时间、加载骨架、仓库推荐卡与搜索结果命中模型。
/// 本文件只依赖公共层，不 import 其它切片。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../core/i18n/og_l_i18n.dart';
import '../../types.dart';
import '../../view/motion/animations.dart';
import '../../view/tokens/file_icons.dart';
import '../../view/tokens/og_l_icons.dart';
import '../../view/tokens/og_l_radius.dart';
import '../../view/tokens/og_l_space.dart';

/// 取 `search_page` 分片文案。
String ogLSearchT(String key, [Map<String, Object?>? args]) =>
    OgLI18n.instance.t(
      'search_page',
      key,
      args:
          args?.map((String k, Object? v) => MapEntry<String, String>(k, '$v')),
    );

/// 紧凑计数（`12345` → `12.3k`、`1234567` → `1.2M`）。
///
/// 发现卡、结果页星标、搜索结果总数共用这一处口径（S-9 / S-3）。
String ogLCompactCount(int n) {
  if (n >= 1000000) {
    final double v = n / 1000000;
    return '${v.toStringAsFixed(v < 10 ? 1 : 0)}M';
  }
  if (n >= 10000) {
    final double v = n / 1000;
    return '${v.toStringAsFixed(v < 100 ? 1 : 0)}k';
  }
  return '$n';
}

/// ISO 8601 时间 → 相对时间（人眼扫信息流时「3 小时前」比「2026-07-14」省力）。
///
/// 现有 `gh_format` 只有绝对日期（[ghDate]），没有相对时间，这里就地补一个
/// 页面级实现：只到天（>30 天回落绝对日期），避免引入新依赖。
String ogLSearchRelativeTime(String iso) {
  final DateTime? time = DateTime.tryParse(iso)?.toLocal();
  if (time == null) {
    return '';
  }
  final Duration delta = DateTime.now().difference(time);
  if (delta.inMinutes < 1) {
    return ogLSearchT('timeJustNow');
  }
  if (delta.inMinutes < 60) {
    return ogLSearchT('timeMinutesAgo', {'count': delta.inMinutes});
  }
  if (delta.inHours < 24) {
    return ogLSearchT('timeHoursAgo', {'count': delta.inHours});
  }
  if (delta.inDays < 30) {
    return ogLSearchT('timeDaysAgo', {'count': delta.inDays});
  }
  return iso.split('T').first;
}

/// 骨架块：加载态统一用主题色圆角块代替转圈。
class OgLSearchSkeletonBox extends StatelessWidget {
  /// 创建骨架块。
  const OgLSearchSkeletonBox({
    required this.height,
    this.width,
    this.radius = OgLRadius.cSm,
    super.key,
  });

  /// 块高。
  final double height;

  /// 块宽（空表示撑满）。
  final double? width;

  /// 圆角（文本条用极小圆角，与胶囊对齐）。
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        width: width,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: radius,
        ),
      );
}

/// 统一加载骨架行（三 tab 共用）：与紧凑行式对齐——
/// 左侧状态条占位 + 标题行 + 元信息行。
class OgLSearchSkeletonRow extends StatelessWidget {
  /// 创建骨架行。
  const OgLSearchSkeletonRow({required super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: OgLSpace.lg,
          vertical: OgLSpace.sm,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const OgLSearchSkeletonBox(
                height: OgLSpace.xxl, width: OgLSpace.xxs),
            const SizedBox(width: OgLSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const OgLSearchSkeletonBox(
                    height: OgLSpace.md,
                    radius: OgLRadius.cPill,
                  ),
                  const SizedBox(height: OgLSpace.xxs),
                  Row(
                    children: <Widget>[
                      const Expanded(
                        flex: 3,
                        child: OgLSearchSkeletonBox(
                          height: OgLSpace.sm,
                          radius: OgLRadius.cPill,
                        ),
                      ),
                      const SizedBox(width: OgLSpace.sm),
                      const Expanded(
                        flex: 2,
                        child: OgLSearchSkeletonBox(
                          height: OgLSpace.sm,
                          radius: OgLRadius.cPill,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

/// 统一加载骨架列表（三 tab 共用）。
///
/// ★ 与真实列表的节奏对齐：动态 / Issues 的数据态用 `ListView.separated`
///   的 `Divider(height: 1)` 分隔行，骨架态此前的 `ListView.builder` 没有
///   分隔符——加载完成时每行间多出 1px，整列累计 5px 的闪跳。
///   这里同样用 `separated` 补上等高分隔符，行块总高与数据态一致。
class OgLSearchSkeletonList extends StatelessWidget {
  /// 创建骨架列表。
  const OgLSearchSkeletonList({super.key});

  @override
  Widget build(BuildContext context) => ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: OgLSpace.sm),
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 6,
        separatorBuilder: (BuildContext context, int index) =>
            const Divider(height: 1),
        itemBuilder: (BuildContext context, int index) =>
            OgLSearchSkeletonRow(key: ValueKey<String>('skeleton-$index')),
      );
}

/// 一条搜索命中（结果页共用）。
class OgLSearchHit {
  /// 创建一条搜索命中。
  const OgLSearchHit({
    required this.title,
    required this.subtitle,
    this.repo,
    this.initialPath,
    this.user,
    this.avatarUrl,
  });

  /// 主标题。
  final String title;

  /// 副标题。
  final String subtitle;

  /// 命中的仓库（仓库 / 代码模式）。
  final GhRepo? repo;

  /// 代码命中的文件路径（进入仓库页后直达该文件）。
  final String? initialPath;

  /// 用户搜索命中：登录名（非空时点击进入用户主页）。
  final String? user;

  /// 用户搜索命中的头像地址。
  final String? avatarUrl;
}

/// 推荐仓库卡（网格单元）：仓库名 + 两行描述 + 折叠的 README 切片 +
/// meta 行（★数 · 语言 · 版本号）。README 默认折叠，点击展开。
class OgLSearchRepoCard extends StatefulWidget {
  /// 创建推荐仓库卡。
  const OgLSearchRepoCard({
    required this.repo,
    required this.excerpt,
    required this.version,
    required this.onOpen,
    required this.onActions,
    super.key,
  });

  /// 仓库。
  final GhRepo repo;

  /// README 切片。
  final String excerpt;

  /// 最新版本号。
  final String? version;

  /// 点击打开仓库。
  final Future<void> Function(GhRepo) onOpen;

  /// 长按 / 菜单动作。
  final Future<void> Function(BuildContext, GhRepo) onActions;

  @override
  State<OgLSearchRepoCard> createState() => _OgLSearchRepoCardState();
}

class _OgLSearchRepoCardState extends State<OgLSearchRepoCard> {
  bool _readmeExpanded = false;

  /// ★ 数紧凑记法：12345 → 12.3k；1234567 → 1.2M。不足 1 万原样。
  /// 星标数是推荐卡最重的信号，裸数字在双列网格里会把 meta 行挤满。
  // ★ S-9：紧凑计数提为全页共用口径（[ogLCompactCount]）—— 结果页的星标
  //   此前用裸整数（`123456`），与发现卡的 `12.3k` 不是一套口径。
  static String _compactCount(int n) => ogLCompactCount(n);

  /// 语言 → GitHub 品牌色（经 token 层取色，不在页面里裸写色值）。
  /// 借 `ogLFileVisualFor` 的扩展名映射：把语言名映射成典型扩展名后取色；
  /// 未知语言返回 `null`（跟随主题前景色），不硬编码兜底色。
  static Color? _languageColor(String? language) {
    if (language == null || language.isEmpty) {
      return null;
    }
    final String ext = switch (language.toLowerCase()) {
      'dart' => 'dart',
      'typescript' => 'ts',
      'javascript' => 'js',
      'rust' => 'rs',
      'python' => 'py',
      'go' => 'go',
      'java' => 'java',
      'c++' => 'cpp',
      'c' => 'c',
      'swift' => 'swift',
      'kotlin' => 'kt',
      'ruby' => 'rb',
      'php' => 'php',
      _ => language.toLowerCase(),
    };
    return ogLFileVisualFor('lang.$ext').color;
  }

  /// 最新提交（`pushedAt`）的相对时间；无提交时间返回空串。
  String get _lastPush {
    final DateTime? pushed = widget.repo.pushedAt ?? widget.repo.updatedAt;
    return pushed == null
        ? ''
        : ogLSearchRelativeTime(pushed.toIso8601String());
  }

  String get _subtitle {
    final String? desc = widget.repo.description;
    return (desc == null || desc.isEmpty) ? (widget.repo.language ?? '') : desc;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final GhRepo repo = widget.repo;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: OgLRadius.cMd),
      // a11y：可点击仓库行补 button 语义，读屏用户知道「这行能点」
      // 并念出标题与副标题（F-22 / 5-B A-S4）。
      child: Semantics(
        button: true,
        label: '${repo.fullName}, $_subtitle',
        onTap: () => unawaited(widget.onOpen(repo)),
        onLongPress: () => unawaited(widget.onActions(context, repo)),
        // excludeSemantics 会连卡片内「更多操作」按钮一起排除，读屏用户
        // 无法触达——把该动作补进自定义语义动作。
        customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
          CustomSemanticsAction(
            label: OgLI18n.instance.t('search_page', 'actions'),
          ): () => unawaited(widget.onActions(context, repo)),
        },
        excludeSemantics: true,
        child: OgLPressScale(
          // 整卡可点：Material 水波在卡片上偏弱，补按压缩放给出更明确的
          // "按住了"反馈；静默档位 OgLPressScale 内部不缩放。
          onTap: () => unawaited(widget.onOpen(repo)),
          onLongPress: () => unawaited(widget.onActions(context, repo)),
          child: InkWell(
            // ★ 批 9 · B18：Card 有圆角，水波纹必须同圆角裁剪，
            //   否则按下时方角溢出卡片轮廓。
            borderRadius: OgLRadius.cMd,
            onTap: () => unawaited(widget.onOpen(repo)),
            onLongPress: () => unawaited(widget.onActions(context, repo)),
            child: Padding(
              padding: const EdgeInsets.all(OgLSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      // ★ 与仓库页应用栏共享（scope: search）：底栏 IndexedStack
                      //   让首页与本页同时存活，必须用**独立 tag 组**才不会撞车。
                      // ★ v29 2批A C2：共享图标的**两端形态必须一致**。
                      //   源侧此前是 `OgLTonalIcon(size: 36, iconSize: 18)`
                      //   （带 tonal 方形底），目标侧（repo_page 应用栏）是
                      //   裸 `Icon(size: OgLIconSize.md)`；Hero 飞行期间只
                      //   淡入 `toHero.child` → 方形底瞬间消失、图标尺寸跳变。
                      //   这里改成与目标侧**同一 IconData + 同一尺寸**（也与
                      //   首页仓库行一致），两端几何相同，飞行不再变形。
                      OgLSharedElement(
                        tag: ogLSharedTagRepoIcon(repo.fullName,
                            scope: 'search'),
                        material: false,
                        child: Icon(
                          repo.isPrivate
                              ? OgLIcons.lockOutline
                              : OgLIcons.folderOutlined,
                          size: OgLIconSize.md,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: OgLSpace.sm),
                      Expanded(
                        child: OgLSharedTitle(
                          tag: ogLSharedTagRepoTitle(repo.fullName,
                              scope: 'search'),
                          child: Text(
                            repo.fullName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      ),
                      // ★ IN-02：动作面板必须有**可见入口**——旧实现只留
                      //   onLongPress，桌面鼠标没有长按习惯 → 事实不可达。
                      //   双入口模式对齐 issue_page 评论操作（长按 + IconButton）。
                      // ★ v29 B6：去掉 `VisualDensity.compact`（IconButton 命中区
                      //   被削到 40dp）；48dp 由 iconButtonTheme 的 minTouch 兜底。
                      IconButton(
                        icon: const Icon(OgLIcons.moreHoriz,
                            size: OgLIconSize.md),
                        tooltip: OgLI18n.instance.t('search_page', 'actions'),
                        onPressed: () =>
                            unawaited(widget.onActions(context, repo)),
                      ),
                    ],
                  ),
                  const SizedBox(height: OgLSpace.xxs),
                  Text(
                    _subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                  _buildReadmeSlice(theme),
                  const SizedBox(height: OgLSpace.sm),
                  _buildMeta(theme, repo),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// README 切片：默认折叠（点击展开 / 再点收起），长文本不刷屏。
  Widget _buildReadmeSlice(ThemeData theme) {
    if (widget.excerpt.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: OgLSpace.xxs),
      child: Semantics(
        button: true,
        expanded: _readmeExpanded,
        label: widget.excerpt,
        child: InkWell(
          onTap: () => setState(() => _readmeExpanded = !_readmeExpanded),
          borderRadius: OgLRadius.cXs,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              vertical: OgLSpace.xxs,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  // ★ v30 批5-C（AC-24）：展开/收起此前靠 `maxLines` 硬切 →
                  //   高度瞬跳、牵动整条瀑布流列重排。常驻 `AnimatedSize`
                  //   （与设置页 parts 同款：`OgLAnim.medium/curve`，档位 0 瞬时）。
                  child: AnimatedSize(
                    duration: OgLAnim.medium(context),
                    curve: OgLAnim.curve(context),
                    alignment: Alignment.topCenter,
                    child: Text(
                      widget.excerpt,
                      maxLines: _readmeExpanded ? null : 2,
                      overflow: _readmeExpanded ? null : TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: OgLSpace.xxs),
                // ★ 展开指示图标同批（AC-24）：换图标淡入，不再硬跳。
                OgLSurfaceSwitch(
                  child: KeyedSubtree(
                    key: ValueKey<bool>(_readmeExpanded),
                    child: Icon(
                      _readmeExpanded
                          ? OgLIcons.expandLess
                          : OgLIcons.expandMore,
                      size: OgLIconSize.sm,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ), // Semantics README 折叠切片
    );
  }

  /// meta 行：★数 · [语言色点] 语言 · 版本号；下一行补最新提交。
  ///
  /// ★ 精修：语言前加 GitHub 品牌色点（经 OgLFileVisual 取色，
  ///   页面不裸写色值），star / 语言 / 版本均省略防长值挤爆双列。
  Widget _buildMeta(ThemeData theme, GhRepo repo) {
    final bool hasLang = repo.language != null && repo.language!.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(
              OgLIcons.starBorder,
              size: OgLIconSize.sm,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: OgLSpace.xxs),
            Text(
              _compactCount(repo.stars),
              style: theme.textTheme.bodySmall,
            ),
            if (hasLang)
              Padding(
                padding: const EdgeInsets.only(
                  left: OgLSpace.sm,
                ),
                child: Container(
                  width: OgLSpace.xxs,
                  height: OgLSpace.xxs,
                  decoration: BoxDecoration(
                    color: _languageColor(repo.language) ??
                        theme.colorScheme.onSurfaceVariant,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            if (hasLang) const SizedBox(width: OgLSpace.xxs),
            if (hasLang)
              Flexible(
                child: Text(
                  repo.language!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (widget.version != null && widget.version!.isNotEmpty)
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(
                    left: OgLSpace.xxs,
                  ),
                  child: Text(
                    widget.version!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
          ],
        ),
        // 最新提交：把「最近有动静」提到卡片上，双列也能一眼扫到。
        if (_lastPush.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: OgLSpace.xxs),
            child: Text(
              ogLSearchT('repoUpdated', {'time': _lastPush}),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}
