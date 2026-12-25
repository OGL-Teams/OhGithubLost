# `search/` — 搜索页 Feature Slice

从 `lib/surface/pages/search_page.dart` 拆出的发现页 / 搜索结果页切片（总纲见 `docs/plans/ARCHITECTURE_REORG_PLAN.md`）。

| 文件 | 职责 |
| --- | --- |
| `search_discover.dart` | 发现页：确认 `DiscoverPage` 路由；「动态 / 推荐 / Issues」三标签及其加载 / 分页；推荐卡动作菜单；进入仓库、议题或搜索页 |
| `search_results.dart` | 搜索结果页：确认 `SearchResultsPage`；仓库 / 代码 / 用户三模式切换；300ms 防抖输入即搜；结果列表与打开仓库或用户主页 |
| `search_shared.dart` | 共用小件：**确认 `ogLSearchT` / `ogLSearchRelativeTime` / 骨架 / 推荐卡 `OgLSearchRepoCard` / 搜索命中 `OgLSearchHit`** |

约定：

- 本目录内的切片**不得** import `lib/surface/pages/*_page.dart` 私有实现；需要跨切片共享的件放 `search_shared.dart` 或公共层；
- 单文件 ≤ 1500 行（`tool/size_audit.py` 硬阈值），≤ 800 行为提醒线；
- 新增文件须在 `tool/arch_audit.py` 的分层矩阵内（`surface` 只依赖 `kernel / platform / surface` + 白名单 `types.dart` / `surface_bridge.dart`）。
