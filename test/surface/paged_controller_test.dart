/// 展示层 · 分页控制器：去重与竞态语义。
///
/// 重点回归：**翻页期间游标位移导致的重复条目**。重复条目不只是"看着重复"：
/// 展示层用条目键做跨页共享元素（Hero）时，同一路由出现两个同 tag 会直接
/// 触发 debug 断言（multiple heroes share the same tag）。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/controller/state/paged_controller.dart';

class _Item {
  const _Item(this.id);
  final String id;
}

void main() {
  group('PagedController · 去重', () {
    test('未给 keyOf：保持原有"逐条追加"语义（含重复）', () async {
      final PagedController<_Item> p = PagedController<_Item>(
        pageSize: 2,
        loader: (int page) async => page == 1
            ? <_Item>[const _Item('a'), const _Item('b')]
            : <_Item>[const _Item('b'), const _Item('c')],
      );
      await p.loadMore();
      await p.loadMore();
      expect(p.items.map((_Item e) => e.id).toList(),
          <String>['a', 'b', 'b', 'c']);
    });

    test('给了 keyOf：跨页重复条目被跳过，顺序保持首次出现', () async {
      final PagedController<_Item> p = PagedController<_Item>(
        pageSize: 2,
        keyOf: (_Item e) => e.id,
        loader: (int page) async => page == 1
            ? <_Item>[const _Item('a'), const _Item('b')]
            : <_Item>[const _Item('b'), const _Item('c')],
      );
      await p.loadMore();
      await p.loadMore();
      expect(p.items.map((_Item e) => e.id).toList(), <String>['a', 'b', 'c']);
    });

    test('keyOf 返回 null 的条目一律追加（语义：无法判重就不判）', () async {
      final PagedController<_Item> p = PagedController<_Item>(
        pageSize: 2,
        keyOf: (_Item e) => e.id == 'x' ? null : e.id,
        loader: (int page) async => page == 1
            ? <_Item>[const _Item('x'), const _Item('x')]
            : <_Item>[const _Item('x')],
      );
      await p.loadMore();
      await p.loadMore();
      expect(p.items.length, 3);
    });

    test('去重后 done 判定仍按本页条数（不看去重结果）', () async {
      // 第 1 页 2 条（= pageSize，还有更多）；第 2 页 1 条（< pageSize，结束）。
      final PagedController<_Item> p = PagedController<_Item>(
        pageSize: 2,
        keyOf: (_Item e) => e.id,
        loader: (int page) async => page == 1
            ? <_Item>[const _Item('a'), const _Item('b')]
            : <_Item>[const _Item('a')],
      );
      await p.loadMore();
      expect(p.done, isFalse);
      await p.loadMore();
      expect(p.done, isTrue, reason: '本页 1 条 < pageSize，视为到底');
      expect(p.items.map((_Item e) => e.id).toList(), <String>['a', 'b']);
    });
  });

  group('PagedController · 去重不影响刷新', () {
    test('刷新会清空并按第一页重建', () async {
      int calls = 0;
      final PagedController<_Item> p = PagedController<_Item>(
        pageSize: 2,
        keyOf: (_Item e) => e.id,
        loader: (int page) async {
          calls++;
          return page == 1
              ? <_Item>[const _Item('a'), const _Item('b')]
              : <_Item>[const _Item('c'), const _Item('d')];
        },
      );
      await p.loadMore();
      await p.loadMore();
      expect(p.items.length, 4);
      await p.refresh();
      expect(p.items.map((_Item e) => e.id).toList(), <String>['a', 'b'],
          reason: '刷新后只剩第一页');
      expect(calls, greaterThan(2));
    });
  });

  // ★ v29 2批A B2：命中 6s 快照后必须**后台静默回源**（旧行为是命中即
  //   `return`，6 秒内切回来永远看旧列表且不会自动纠正 —— "严重缓存"）。
  group('PagedController · 快照后台回源（v29 2批A）', () {
    test('命中快照：先秒开，再静默回源替换（全程不清空 items / 不置 loading）', () async {
      PagedController.clearCaches();
      addTearDown(PagedController.clearCaches);
      int calls = 0;
      final PagedController<_Item> first = PagedController<_Item>(
        pageSize: 2,
        cacheKey: 'snap:k',
        loader: (int page) async {
          calls++;
          return <_Item>[const _Item('a'), const _Item('b')];
        },
      );
      await first.refresh();
      expect(calls, 1);
      first.dispose();

      // TabBarView 销毁后重建的新实例：同 cacheKey。
      final PagedController<_Item> second = PagedController<_Item>(
        pageSize: 2,
        cacheKey: 'snap:k',
        loader: (int page) async {
          calls++;
          return <_Item>[const _Item('fresh')];
        },
      );
      bool emptiedWhileLoading = false;
      bool loadingSeen = false;
      second.addListener(() {
        if (second.loading) {
          loadingSeen = true;
          if (second.items.isEmpty) {
            emptiedWhileLoading = true;
          }
        }
      });

      await second.refresh();
      expect(second.items.map((_Item e) => e.id).toList(), <String>['a', 'b'],
          reason: '命中快照必须立刻出内容（秒开）');
      // 命中快照「当场」不等待网络（items 已是快照内容，见上一条断言）；
      // 静默回源排在微任务里，断言时可能已经启动 → 这里只断言此刻没有
      // loading/空屏（避免对微任务调度顺序做脆弱假设）。
      expect(second.loading, isFalse);

      // 静默回源是后台任务：给它几拍时间跑完。
      for (int i = 0; i < 6; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(calls, 2, reason: '命中快照后必须后台回源一次');
      expect(second.items.map((_Item e) => e.id).toList(), <String>['fresh'],
          reason: '回源结果必须替换旧快照');
      expect(loadingSeen, isFalse, reason: '静默回源不得把页面置成 loading（会闪骨架）');
      expect(emptiedWhileLoading, isFalse);
      expect(second.loading, isFalse);
    });

    // ★ v30 批8-C（RP-1）：静默回源**不得**调用 `onManualRefresh` —— 那条回调
    //   是「用户显式刷新 → 全局失效只读缓存」（各标签页注入的都是
    //   `api.invalidateReadCache()`）。此前静默回源也走 `force: true` 分支，
    //   一次普通切标签（命中 6s 快照 → 后台回源）就把 30s/60s 只读缓存与
    //   L1 HTTP 缓存全部清空（缓存自伤）。
    test('命中快照的静默回源不触发 onManualRefresh；显式刷新才触发', () async {
      PagedController.clearCaches();
      addTearDown(PagedController.clearCaches);
      int manualRefreshes = 0;
      final PagedController<_Item> first = PagedController<_Item>(
        pageSize: 2,
        cacheKey: 'snap:rp1',
        onManualRefresh: () async => manualRefreshes++,
        loader: (int page) async => <_Item>[const _Item('a'), const _Item('b')],
      );
      await first.refresh();
      expect(manualRefreshes, 1, reason: '显式刷新必须调用 onManualRefresh');
      first.dispose();

      // 重建（切标签）：命中快照 → 静默回源。
      final PagedController<_Item> second = PagedController<_Item>(
        pageSize: 2,
        cacheKey: 'snap:rp1',
        onManualRefresh: () async => manualRefreshes++,
        loader: (int page) async => <_Item>[const _Item('fresh')],
      );
      await second.refresh();
      for (int i = 0; i < 6; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(manualRefreshes, 1, reason: '快照静默回源不得失效全站只读缓存（RP-1）');
      expect(second.items.map((_Item e) => e.id).toList(), <String>['fresh'],
          reason: '静默回源本身仍要跑（只是不做全局清缓存）');
      // 用户显式刷新仍要真的回源（失效缓存）。
      await second.refresh();
      expect(manualRefreshes, 2, reason: '用户下拉刷新必须仍然失效只读缓存');
      second.dispose();
    });

    test('clearCaches 之后新实例既不读也不写旧快照（账号世代）', () async {
      PagedController.clearCaches();
      addTearDown(PagedController.clearCaches);
      final PagedController<_Item> first = PagedController<_Item>(
        pageSize: 2,
        cacheKey: 'snap:epoch',
        loader: (int page) async => <_Item>[const _Item('a'), const _Item('b')],
      );
      await first.refresh();
      first.dispose();

      // 切号 → 清缓存。
      PagedController.clearCaches();

      int calls = 0;
      final PagedController<_Item> second = PagedController<_Item>(
        pageSize: 2,
        cacheKey: 'snap:epoch',
        loader: (int page) async {
          calls++;
          return <_Item>[const _Item('x')];
        },
      );
      await second.refresh();
      expect(calls, 1, reason: '清缓存后必须回源，不得命中上一账号的快照');
      expect(second.items.map((_Item e) => e.id).toList(), <String>['x']);
    });
  });
}
