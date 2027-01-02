/// L3 展示级 · 通用分页控制器（首屏 + 加载更多 + 下拉刷新）。
///
/// ## 来源
/// 原为 `pages/repo_page.dart` 的私有 `_Paged<T>`（约 :534-698）。
/// Phase 5 架构收敛把它提取为 app 层公共控件 —— 页面层不再各自持有
/// 一份分页 + 快照 + 竞态防护的实现，统一从本文件引用。
///
/// ## 语义清单（提取时逐条保留，勿在别处"顺手改"）
/// - **快照**：按 `cacheKey` 隔离、TTL 6 秒；命中即展示、不发请求；
///   失效由 [PagedController.clearCaches] 统一执行（切号必须调用）。
/// - **刷新排队**：刷新请求在途时重放（不静默丢弃）。
/// - **请求代次**：刷新 +1，过期响应一律丢弃（防重复条目 / 第一页缺失）。
/// - **释放保护**：`dispose` 之后不再通知、不再回写快照。
///
/// ## 用法
/// ```dart
/// late final PagedController<GhBranch> _paged = PagedController<GhBranch>(
///   loader: (int page) => api.branches(name, perPage: kPagedPageSize, page: page),
///   cacheKey: 'branches:$name',
///   onManualRefresh: () => api.invalidateReadCache(),
/// );
/// ```
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../view/widgets/content/readme_view.dart';
import '../feedback/error_presenter.dart';

/// 默认每页条数（调用方未显式传 [PagedController.pageSize] 时生效）。
///
/// **必须与调用方实际请求的 `per_page` 一致**。
/// 30 与仓库页的统一每页条数（`_kPageSize`）相同。
const int kPagedPageSize = 30;

// ─────────────────────────────────────────────────────────────────────────────
// 分页快照缓存（进程内共享）
// ─────────────────────────────────────────────────────────────────────────────

/// 一次成功的分页快照（供同目标的标签页重建后"秒开"，避免重复请求）。
class _CachedPage {
  const _CachedPage(this.at, this.items, this.done, this.page);

  final DateTime at;
  final List<Object?> items;
  final bool done;
  final int page;
}

/// 分页快照缓存（按 `cacheKey` 隔离）。
///
/// **保持文件级（= 进程内共享）而非实例级**：快照的意义就是跨实例 ——
/// `TabBarView` 会销毁不可见标签，切回来时重建的是**新的**控制器实例，
/// 只有实例之间共享同一份快照，重建才能"秒开"、不再重复请求；
/// 失效由 [PagedController.clearCaches] 统一执行（切号必须调用）。
final Map<String, _CachedPage> _recentPage = <String, _CachedPage>{};

/// 快照所属的**账号世代**（审计 audit15 b1c #1）。
///
/// 为什么需要：`_recentPage` 是进程级的，而键（`releases:o/r`、`code:o/r:b:`…）
/// **不含账号**。切号时 `clearCaches()` 会被调用一次，但随后重建的标签页可能
/// 在 6s TTL 内再次写入新账号的快照 —— 若此时另一处仍持有**旧账号**的控制器
/// 实例（keepAlive 标签 / 栈底仓库页），它拿同一个键读到的就是**上一个账号**
/// 的私有数据/权限快照（"用 B 账号看到 A 账号的数据"）。
///
/// 方案：每次 `clearCaches()` 让世代自增。控制器在构造时记下换代次，
/// 凡是跨世代（= 切号后还没重新清过）的控制器，读快照一律不命中、写快照
/// 一律丢弃 —— 等价于「键里带 accountId 前缀」，但不需要把账号传进每个页面。
int _cacheEpoch = 0;

/// 快照有效期：过期即回源。
const Duration _kPageCacheTtl = Duration(seconds: 6);

/// 进程级快照上限（审计 b4b #1，与 `CacheTransport._entries` 的 LRU 对齐）。
///
/// 键按目录 / 分支动态生成（`code:owner/repo:branch:path`），长会话浏览多个
/// 仓库与目录时条目单调增长；此前 6s TTL 只在读路径判、过期条目永不移除。
const int _kMaxRecentPages = 32;

/// 写入前顺手做 TTL + 条数淘汰（过期不删 + 无上限 = 持有型内存膨胀）。
void _pruneRecentPages(DateTime now) {
  if (_recentPage.isEmpty) {
    return;
  }
  _recentPage.removeWhere(
    (String key, _CachedPage page) => now.difference(page.at) >= _kPageCacheTtl,
  );
  while (_recentPage.length > _kMaxRecentPages) {
    String oldestKey = _recentPage.keys.first;
    DateTime oldestAt = _recentPage[oldestKey]!.at;
    for (final MapEntry<String, _CachedPage> e in _recentPage.entries) {
      if (e.value.at.isBefore(oldestAt)) {
        oldestKey = e.key;
        oldestAt = e.value.at;
      }
    }
    _recentPage.remove(oldestKey);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 分页控制器
// ─────────────────────────────────────────────────────────────────────────────

/// 通用分页控制器（首屏 + 加载更多 + 下拉刷新）。
///
/// 原为 `pages/repo_page.dart` 的私有 `_Paged<T>`（Phase 5 架构收敛时
/// 提取为 app 层公共控件，供各列表页统一使用）。语义逐条保留：
/// 快照（TTL / cacheKey）/ 刷新排队与请求代次 / 释放保护。
class PagedController<T> extends ChangeNotifier {
  PagedController({
    required this.loader,
    this.pageSize = kPagedPageSize,
    this.cacheKey,
    this.onManualRefresh,
    this.keyOf,
  });

  /// 去重键（可选）。给出时，追加页里**已存在**的条目不重复加入。
  ///
  /// 为什么必须有：分页接口在「翻页期间有新提交」时会整体位移，上一页的最后
  /// 几条会在下一页重复出现。后果有两层：
  /// 1. 用户看到重复行（真实 UX 缺陷）；
  /// 2. 展示层按该条目做**跨页共享元素**（Hero）时，同一路由内出现两个同
  ///    tag 的 Hero → debug 断言「multiple heroes share the same tag」直接崩溃。
  ///
  /// 传 `null` 表示不去重（保持原有行为，逐条追加）。
  final Object? Function(T item)? keyOf;

  /// 清空所有"按目标缓存"的分页快照，并让**所有存活实例**的快照资格失效。
  ///
  /// **切换账号时必须调用**：快照里可能含上一个账号可见的私有数据
  /// （用户要求：切号清除所有缓存）。
  static void clearCaches() {
    _recentPage.clear();
    _cacheEpoch++;
    // ★ v29 2批A B1/B4：同一时刻另外两层"跨账号"的进程级缓存在此一并失效
    //   （`surface_bridge` 的 accountSwitched 只调本方法，无法在别处挂钩）：
    //   1. README 正文图片字节缓存：键含仓库/分支但不含账号 → 不失效的话
    //      B 账号能在 README 里看到 A 账号私有仓库的图片；
    //   2. Flutter 的 `ImageCache`：按 URL 记账，同一 URL 切号后命中内存副本。
    //      `clear()` 不 `clearLiveImages()`（后者会打断正在显示的图）。
    ReadmeView.clearImageCaches();
    try {
      PaintingBinding.instance.imageCache.clear();
    } catch (_) {
      // 未初始化 binding 的纯 Dart 环境（部分单测）：无图片缓存可清。
    }
  }

  /// 加载器：按页码取一页数据（页码从 1 开始）。
  final Future<List<T>> Function(int page) loader;

  /// 每页条数：必须与 [loader] 实际请求的 `per_page` 相同。
  ///
  /// 否则 [done] 的判定（`list.length < pageSize`）会失真：
  /// 提前结束（拉不到后续页）或永不结束（每页都判成"还有更多"）。
  final int pageSize;

  /// 用户在"下拉刷新 / 写后重载"（`force` 为真）时回调：
  /// 用于让**只读端点缓存**失效，确保刷新一定回源（R4）。
  final Future<void> Function()? onManualRefresh;

  /// 快照键：同一目标（仓库 / 分支 / 目录 / 滤器）共用一个键。
  ///
  /// 为什么需要：`TabBarView` 会销毁不可见页，切回来时 State 重建 →
  /// 每个标签都会重新拉取，短时间内把同一端点连打数次（配额与带宽白烧）。
  /// 有了快照，重建即秒开、不再重复请求。目录 / 滤器会变化的目标，
  /// 由调用方在加载前更新本键。
  String? cacheKey;

  final List<T> items = <T>[];
  int _page = 1;
  bool loading = false;
  bool done = false;
  bool _everLoaded = false;
  bool _everFailed = false;
  String? error;

  /// 已释放标记（释放后不再通知 / 不再回写）。
  bool _disposed = false;

  /// 本实例被创建时的快照世代（[PagedController.clearCaches] 会自增）。
  ///
  /// 世代变了 = 期间清过缓存（切号 / 改名 / 清缓存）→ 本实例手上的数据属于
  /// **上一个账号**，既不得读快照（会拿到新账号的快照串台），写回快照也会
  /// 把旧账号的数据污染给随后重建的标签页。这类实例退化为"纯回源"。
  final int _cacheEpochWhenCreated = _cacheEpoch;

  /// 本实例是否仍有权读写进程级快照（见 [_cacheEpochWhenCreated]）。
  bool get _snapshotEligible => _cacheEpochWhenCreated == _cacheEpoch;

  /// 刷新排队标记：刷新请求在途时置位，当前请求结束后**重放**。
  bool _refreshQueued = false;

  /// 排队等待者（★ 审计 b3c #4 / b3a #7）：`refresh()` 在在途期间被再次
  /// 触发时返回它的 future —— `RefreshIndicator` 要等到**重放的那次**结束
  /// 才收起下拉圈（此前立刻返回 `Future.value()`，指示器一闪而过）。
  Completer<void>? _refreshCompleter;

  /// 请求代次：每次刷新 +1；过期响应（旧代次）一律丢弃。
  ///
  /// 修掉两个真实竞态：切「打开 / 已关闭 / 全部」时在途请求未结束 →
  /// 刷新被静默丢弃（按钮与数据不符）；写后重载与在途加载交错 →
  /// 重复条目 / 第一页缺失。
  int _generation = 0;

  /// 追加一页，按 [keyOf] 跳过已存在的条目（保持原有顺序）。
  void _appendDeduped(List<T> page) {
    final Object? Function(T item)? keyOf = this.keyOf;
    if (keyOf == null) {
      items.addAll(page);
      return;
    }
    final Set<Object?> seen = <Object?>{};
    for (final T item in items) {
      final Object? k = keyOf(item);
      if (k != null) {
        seen.add(k);
      }
    }
    for (final T item in page) {
      final Object? k = keyOf(item);
      if (k != null && !seen.add(k)) {
        continue; // 已有同键条目：跳过（不重复、也不覆盖原位置）
      }
      items.add(item);
    }
  }

  /// 释放后不再通知（在途回写静默丢弃）。
  @override
  void dispose() {
    _disposed = true;
    // 排队等待者不能永远挂着。
    _completeQueued(_refreshCompleter);
    super.dispose();
  }

  void _notify() {
    if (_disposed) {
      return;
    }
    notifyListeners();
  }

  /// 未显式要求时：首次加载按"自动"处理（可用快照），
  /// 之后一律按"显式"处理（用户下拉刷新 / 写后重载，必须真的回源）。
  bool get _shouldForce => _everLoaded || _everFailed;

  /// 是否**至少成功加载过一次**（与 `AsyncController.hasLoaded` 同口径）。
  ///
  /// ★ 审计 b4c #20：首屏加载期间 `items` 也是空的，页面若直接用
  /// `items.isEmpty` 判空态，会先闪一屏「暂无内容」再出数据。
  bool get hasLoaded => _everLoaded;

  /// 是否「加载成功且结果为空」（**空态只看这个**，别看 `items.isEmpty`）。
  bool get isEmptyResult => _everLoaded && items.isEmpty;

  Future<void> loadMore() => _load(force: false);

  /// 清掉错误提示（用户已读 / 关闭了 soft error 条）而不重新发请求。
  ///
  /// 对齐 `AsyncController.dismissError` 的口径：错误条上的「关闭」只负责
  /// 把提示收起来，数据保持不动（`items` 仍是上一次成功的内容）。
  void dismissError() {
    if (error == null) {
      return;
    }
    error = null;
    _notify();
  }

  Future<void> refresh() {
    // 先作废在途请求：它的响应属于"上一代"（旧筛选 / 旧快照）。
    _generation++;
    if (loading) {
      // 在途请求未结束：**排队重放**，而不是静默丢弃这次刷新。
      // ★ 返回的是"重放那次完成才 resolve"的 future（审计 b3c #4）。
      _refreshQueued = true;
      return (_refreshCompleter ??= Completer<void>()).future;
    }
    return _load(force: _shouldForce, reset: true);
  }

  Future<void> _load({
    required bool force,
    bool reset = false,
    bool silent = false,
  }) async {
    if (_disposed || loading) {
      return;
    }
    final int generation = _generation;
    final String? key = cacheKey;
    if (!force && reset && key != null && _snapshotEligible) {
      final _CachedPage? cached = _recentPage[key];
      if (cached != null &&
          DateTime.now().difference(cached.at) < _kPageCacheTtl) {
        // 命中快照：直接展示，不发请求（重建的标签页因此"秒开"）。
        items
          ..clear()
          ..addAll(cached.items.whereType<T>());
        done = cached.done;
        _page = cached.page;
        error = null;
        _everLoaded = true;
        _notify();
        // ★ v29 2批A B2：命中快照只是"秒开"，**不等于数据是新的**。
        //   此前命中后直接 return：6 秒 TTL 内切回来永远看旧列表，且不会
        //   自动纠正（只有手动下拉刷新才回源）—— 用户口中的"严重缓存"。
        //   现在补一次**静默回源**：保留当前 items 与 loading 态（不骨架、
        //   不清屏），拿到新数据后原地替换。
        _revalidateAfterSnapshot();
        return;
      }
    }
    // ★ 审计 b3a #8：reset 分支在请求**之前**就把游标重置为第 1 页；
    //   失败时必须回滚（否则 items 还是旧的多页内容、游标却回到 1，
    //   下一次 loadMore 会重复请求第 1 页）。
    final int prevPage = _page;
    final bool prevDone = done;
    if (reset) {
      // ★ 3批B P1-1：loading 必须在 await onManualRefresh 之前置位，
      //   否则等待期间 loadMore / 二次 refresh 可进入同一代并发写数据。
      // 静默回源：不置 loading、不清错误、不通知（页面继续显示快照内容，
      // 不做"旧数据 → 骨架 → 新数据"三跳）。
      if (!silent) {
        loading = true;
        error = null;
        _notify();
      }
      // 用户显式刷新 → 让只读端点缓存失效，保证真的回源（R4）。
      // 回调失败不得让 loading 永久为 true（后续 refresh/loadMore 全被挡）。
      //
      // ★ v30 批8-C（RP-1）：**静默回源不得触发 `onManualRefresh`**。
      //   该回调的语义是「用户显式刷新 → 全局失效只读缓存」（各标签页注入的
      //   都是 `api.invalidateReadCache()`）。此前静默回源也走这条
      //   `force: true` 分支 → 一次普通的切标签重建（命中 6 秒快照 → 后台
      //   回源）就把 30s/60s 只读缓存连同 L1 HTTP 缓存一起清空 —— 这就是
      //   「设了 TTL 却还在反复请求」的根因（缓存自伤）。
      //   静默回源只取自己那一份（命中 TTL 就用缓存，过期才真回源）。
      if (force && !silent && onManualRefresh != null) {
        try {
          await onManualRefresh!();
        } catch (e) {
          if (silent) {
            // 静默回源连缓存失效都失败：不打扰用户（内容仍是快照那份）。
            _replayQueuedRefresh();
            return;
          }
          loading = false;
          error = ogLUserError(e);
          // ★ 审计 b3a #9：失败也要置 `_everFailed`（否则下一次 refresh 以
          //   force=false 进入，可能命中 6 秒旧快照而不回源），并重放排队
          //   中的刷新（此前直接 return，排队的那次被丢掉）。
          _everFailed = true;
          _notify();
          _replayQueuedRefresh();
          return;
        }
      }
      // ★ 8C P1-1：刷新不再先清空 items（失败会整页变空）；成功后再替换。
      _page = 1;
      done = false;
      error = null;
    } else if (done) {
      return;
    } else {
      loading = true;
      error = null;
      _notify();
    }
    try {
      final List<T> list = await loader(_page);
      if (_disposed || generation != _generation) {
        // 过期响应：期间用户已刷新 / 切换筛选，这份数据不再可信。
        return;
      }
      if (reset) {
        items.clear();
      }
      _appendDeduped(list);
      if (list.length < pageSize) {
        done = true;
      }
      _page++;
      _everLoaded = true;
      // ★ 空结果不进快照：一次失败/瞬时空响应不该在 6 秒 TTL 内持续把
      //   页面显示成空（"刷新了还是空白"）。下次重建直接回源，由真实
      //   响应决定空态；snapshot 只用于"确实拿到过数据"的秒开。
      if (key != null && items.isNotEmpty && _snapshotEligible) {
        final DateTime now = DateTime.now();
        _pruneRecentPages(now);
        _recentPage[key] = _CachedPage(
          now,
          List<Object?>.of(items),
          done,
          _page,
        );
      }
    } catch (e) {
      if (_disposed || generation != _generation) {
        return;
      }
      if (silent) {
        // 静默回源失败：保持现有内容/错误态不动，回滚游标，不打扰用户。
        if (reset) {
          _page = prevPage;
          done = prevDone;
        }
        return;
      }
      error = ogLUserError(e);
      _everFailed = true;
      // ★ 审计 b3a #8：失败回滚游标（items 仍是旧内容，游标必须与之一致）。
      if (reset) {
        _page = prevPage;
        done = prevDone;
      }
    } finally {
      // 静默回源从未置位 loading（它是别人随时可能置位），不得替别人清。
      if (!silent) {
        loading = false;
      }
      _notify();
      _replayQueuedRefresh();
    }
  }

  /// 命中快照后的**后台静默回源**（v29 2批A B2）。
  ///
  /// 排在微任务里执行（不在 build / notify 的栈内同步发起请求），
  /// 并且带代次校验：期间用户刷新 / 切换筛选（`_generation` 变）就作废。
  void _revalidateAfterSnapshot() {
    if (_disposed || !_snapshotEligible) {
      return;
    }
    final int gen = _generation;
    unawaited(Future<void>.microtask(() async {
      if (_disposed || gen != _generation || loading) {
        return; // 已有在途请求（用户已手动刷新）：由它负责回源。
      }
      await _load(force: true, reset: true, silent: true);
    }));
  }

  /// 重放在途期间排队的那次刷新；等待者在其**结束**后才拿到结果。
  void _replayQueuedRefresh() {
    final Completer<void>? queued = _refreshCompleter;
    if (_disposed || !_refreshQueued) {
      _refreshQueued = false;
      _completeQueued(queued);
      return;
    }
    // 在途请求结束后重放排队中的刷新（快速操作不再被吞掉）。
    _refreshQueued = false;
    if (identical(_refreshCompleter, queued)) {
      _refreshCompleter = null;
    }
    unawaited(refresh().whenComplete(() => _completeQueued(queued)));
  }

  /// 完成排队等待者（幂等；只清掉自己那一个 completer）。
  void _completeQueued(Completer<void>? queued) {
    if (queued == null) {
      return;
    }
    if (identical(_refreshCompleter, queued)) {
      _refreshCompleter = null;
    }
    if (!queued.isCompleted) {
      queued.complete();
    }
  }
}
