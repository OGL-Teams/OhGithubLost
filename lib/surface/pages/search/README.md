# `search/` — 搜索页 Feature Slice

从 `lib/surface/pages/search_page.dart` 拆出的发现页 / 搜索结果页切片（总纲见 `archive/plans/ARCHITECTURE_REORG_PLAN.md`）。

| 文件 | 职责 |
| --- | --- |
| `search_discover.dart` | 发现页：确认 `DiscoverPage` 路由；「动态 / 推荐 / Issues」三标签及其加载 / 分页；推荐卡动作菜单；进入仓库、议题或搜索页（**只做状态机 / 数据 / 路由**） |
| `search_results.dart` | 搜索结果页：确认 `SearchResultsPage`；仓库 / 代码 / 用户三模式切换；300ms 防抖输入即搜；结果列表与打开仓库或用户主页 |
| `search_shared.dart` | 共用小件：**确认 `ogLSearchT` / `ogLSearchRelativeTime` / 骨架 / 推荐卡 `OgLSearchRepoCard` / 搜索命中 `OgLSearchHit`** |
| `discover_card.dart` | 发现页统一卡片模型 `DiscoverCard` + 三类映射纯函数（动态 / 仓库 / 议题）+ 高度估算 |
| `discover_layout.dart` | 小红书式双列瀑布流：`discoverColumnsForWidth` / `packDiscoverChunks`（纯函数）+ `DiscoverWaterfall`（分块 `SliverList`） |
| `discover_card_view.dart` | 卡片渲染：仓库委托 `OgLSearchRepoCard`，动态 / 议题自绘（圆角 `Card` + 按压缩放 + meta `Wrap`） |
| `discover_skeleton.dart` | 瀑布流骨架 `OgLDiscoverSkeleton` + 尾部骨架 `OgLDiscoverTail` |

v29 重写（小红书式双列瀑布流）的文件依赖方向：
`search_discover.dart` → `discover_layout.dart` / `discover_card_view.dart` / `discover_skeleton.dart`
→ `discover_card.dart` / `search_shared.dart`。`discover_card.dart` 与
`discover_layout.dart` 的装箱 / 列数判定是**纯函数**（可单测，不依赖 `SurfaceBridge`）。

约定：

- 本目录内的切片**不得** import `lib/surface/pages/*_page.dart` 私有实现；需要跨切片共享的件放 `search_shared.dart` 或公共层；
- 单文件 ≤ 1500 行（`tool/size_audit.py` 硬阈值），≤ 800 行为提醒线；
- 新增文件须在 `tool/arch_audit.py` 的分层矩阵内（`surface` 只依赖 `kernel / platform / surface` + 白名单 `types.dart` / `surface_bridge.dart`）。
