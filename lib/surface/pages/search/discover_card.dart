/// L3 展示级 · 发现页的统一卡片模型（`lib/surface/pages/search/`）。
///
/// 小红书式双列瀑布流的三类卡片（动态 / 推荐仓库 / Issues）在渲染层统一
/// 成一个 [DiscoverCard]：标题 → 摘要 → meta 的同一套版式，由
/// `discover_card_view.dart` 按 [DiscoverCardKind] 分发渲染。
///
/// 本文件**只做纯映射**（不依赖 `SurfaceBridge`、不 import 任何 widget），
/// 好让 `test/surface/discover_card_test.dart` 直接单测兜底分支。
library;

import '../../controller/format/gh_format.dart';
import '../../types.dart';

/// 卡片种类。
enum DiscoverCardKind {
  /// 动态（GitHub 通知流）。
  feed,

  /// 推荐仓库。
  repo,

  /// Issues 聚合。
  issue,
}

/// 发现页瀑布流里的一张卡。
class DiscoverCard {
  /// 创建卡片。
  const DiscoverCard({
    required this.key,
    required this.kind,
    required this.title,
    required this.estimatedHeight,
    this.body = '',
    this.excerpt = '',
    this.version,
    this.language,
    this.stars,
    this.timeIso = '',
    this.comments = 0,
    this.stateLabel = '',
    this.stateClosed = false,
    this.unread = false,
    this.mine = false,
    this.isPrivate = false,
    this.meta = const <String>[],
    this.source,
  });

  /// 稳定的 `ValueKey`（仓库 `repo-<fullName>` / 动态 `feed-<id>` /
  /// 议题 `issue-<html_url>`）：滚动复用时不丢卡片局部 State（README 展开态）。
  final String key;

  /// 卡片种类。
  final DiscoverCardKind kind;

  /// 标题（仓库全名 / 通知标题 / 议题标题）。
  final String title;

  /// 摘要行（仓库描述 / 通知「仓库 · 类型」）。
  final String body;

  /// README 切片（仅推荐仓库卡）。
  final String excerpt;

  /// 最新版本号（仅推荐仓库卡）。
  final String? version;

  /// 主语言（仅推荐仓库卡）。
  final String? language;

  /// ★ 数（仅推荐仓库卡）。
  final int? stars;

  /// 时间（ISO 8601，供 `ogLSearchRelativeTime`）。
  final String timeIso;

  /// 评论数（仅议题卡）。
  final int comments;

  /// 状态文案（仅议题卡，走 i18n 键）。
  final String stateLabel;

  /// 状态是否 closed（仅议题卡，决定徽标配色）。
  final bool stateClosed;

  /// 动态是否未读。
  final bool unread;

  /// 议题是否「我提出的」。
  final bool mine;

  /// 仓库是否私有。
  final bool isPrivate;

  /// meta 片段（议题卡：`@me` / `repo #n` / 登录名 / 相对时间）。
  final List<String> meta;

  /// 原始数据（`GhRepo` 或 `Map<String, dynamic>`），供给点击回调复用。
  final Object? source;

  /// 装箱用的估算高（dp，随字号缩放）：只影响两列分配，不影响布局正确性。
  final int estimatedHeight;
}

/// 事件流条目是否未读（`unread` 可能是 bool 或字符串 `'true'`）。
bool discoverFeedUnread(Map<String, dynamic> item) =>
    ghStr(item, 'unread') == 'true' || item['unread'] == true;

/// 卡片高度估算（dp）：标题行 + 摘要行 + 可选 README 折叠区 + meta + 内边距。
///
/// 估算只用于「哪张卡进较矮的一列」，估错只会多留点块底空白，不会溢出。
int discoverEstimateHeight({
  required int titleLines,
  required int bodyLines,
  bool hasExcerpt = false,
  int metaLines = 1,
  double textScale = 1,
}) {
  const double cardPadding = 24; // 2 × OgLSpace.md
  const double cardGap = 8; // 卡片垂直间距 × OgLSpace.sm
  const double titleLine = 16; // titleSmall 行高
  const double bodyLine = 14; // bodySmall 行高
  const double metaLine = 16; // labelSmall 行高
  const double excerptBand = 18; // README 折叠区（一行摘要 + 内边距）
  final double height = cardPadding +
      cardGap +
      titleLines * titleLine * textScale +
      bodyLines * bodyLine * textScale +
      metaLines * metaLine * textScale +
      (hasExcerpt ? excerptBand : 0);
  return height.ceil();
}

/// 推荐仓库 → 卡片。
DiscoverCard discoverCardFromRepo(
  GhRepo repo, {
  String excerpt = '',
  String? version,
  double textScale = 1,
}) {
  final String description = repo.description ?? '';
  final int titleLines = repo.fullName.length > 22 ? 2 : 1;
  final int bodyLines = description.isEmpty
      ? 0
      : (description.length > 90 ? 3 : (description.length > 45 ? 2 : 1));
  final DateTime? pushed = repo.pushedAt ?? repo.updatedAt;
  return DiscoverCard(
    key: 'repo-${repo.fullName}',
    kind: DiscoverCardKind.repo,
    title: repo.fullName,
    body: description,
    excerpt: excerpt,
    version: version,
    language: repo.language,
    stars: repo.stars,
    timeIso: pushed?.toIso8601String() ?? '',
    isPrivate: repo.isPrivate,
    source: repo,
    estimatedHeight: discoverEstimateHeight(
      titleLines: titleLines,
      bodyLines: bodyLines,
      hasExcerpt: excerpt.isNotEmpty,
      metaLines: 2,
      textScale: textScale,
    ),
  );
}

/// 通知流条目 → 卡片。
///
/// [title] / [repoName] / [type] 由页面按现有 i18n 规则算好再传入，保持本函数
/// 纯映射；空仓库名时摘要只留类型。
DiscoverCard discoverCardFromFeed(
  Map<String, dynamic> item, {
  required String title,
  required String repoName,
  required String type,
  double textScale = 1,
}) {
  final String body = repoName.isEmpty ? type : '$repoName · $type';
  return DiscoverCard(
    key: 'feed-${ghStr(item, 'id')}',
    kind: DiscoverCardKind.feed,
    title: title,
    body: body,
    timeIso: ghStr(item, 'updated_at'),
    unread: discoverFeedUnread(item),
    source: item,
    estimatedHeight: discoverEstimateHeight(
      titleLines: title.length > 26 ? 2 : 1,
      bodyLines: 1,
      metaLines: 1,
      textScale: textScale,
    ),
  );
}

/// Issues 聚合条目 → 卡片。
DiscoverCard discoverCardFromIssue(
  Map<String, dynamic> item, {
  required String stateLabel,
  required bool closed,
  required bool mine,
  required List<String> meta,
  double textScale = 1,
}) {
  final String title = ghStr(item, 'title');
  return DiscoverCard(
    key: 'issue-${ghStr(item, 'html_url')}',
    kind: DiscoverCardKind.issue,
    title: title,
    comments: ghInt(item, 'comments'),
    stateLabel: stateLabel,
    stateClosed: closed,
    timeIso: ghStr(item, 'created_at'),
    mine: mine,
    meta: meta,
    source: item,
    estimatedHeight: discoverEstimateHeight(
      titleLines: title.length > 26 ? 2 : 1,
      bodyLines: 0,
      metaLines: meta.length > 2 ? 2 : 1,
      textScale: textScale,
    ),
  );
}
