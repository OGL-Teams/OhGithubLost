/// L3 展示级 · 搜索页入口壳（`lib/surface/pages/search_page.dart`）。
///
/// 本文件只做路由入口与 Feature Slice 透出，实体已按主从结构拆到
/// `pages/search/`（行为 / 文案 / i18n 分片 `search_page` 零变化）：
///
/// - `search/search_discover.dart`：发现页 [DiscoverPage]（动态 / 推荐 / Issues）；
/// - `search/search_results.dart`：搜索结果页 [SearchResultsPage]
///   （仓库 / 代码 / 用户，输入即搜，300ms 防抖）；
/// - `search/search_shared.dart`：共用小件（`ogLSearchT` / 相对时间 / 骨架 /
///   推荐仓库卡 [OgLSearchRepoCard] / 搜索命中 [OgLSearchHit]）。
///
/// 外部 `import 'package:ohgithublost/surface/pages/search_page.dart'` 与
/// `import './search_page.dart'` 的可见符号保持不变（export 透出）。
library;

export 'search/search_discover.dart' show DiscoverPage;
export 'search/search_results.dart' show SearchResultsPage;
export 'search/search_shared.dart'
    show
        OgLSearchHit,
        OgLSearchRepoCard,
        OgLSearchSkeletonBox,
        OgLSearchSkeletonList,
        OgLSearchSkeletonRow,
        ogLSearchRelativeTime,
        ogLSearchT;
