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
}
