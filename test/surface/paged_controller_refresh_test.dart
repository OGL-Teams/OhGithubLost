/// 展示层 · 分页控制器刷新回归（第 9 批 · 9B）。
///
/// 回归重点：
/// 1. `onManualRefresh` 抛错时 `loading` 必须复位（此前永久为 true，
///    后续 refresh / loadMore 全被挡住）；
/// 2. 刷新失败必须**保留旧 items**（此前刷新前先清空，失败整页变空）；
/// 3. 等待 `onManualRefresh` 期间 loading 已置位，并发 loadMore / refresh 不得写同一代数据；
/// 4. 失败后下一次刷新仍能成功回源。
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/surface/controller/state/paged_controller.dart';

class _Item {
  const _Item(this.id);
  final String id;
}

void main() {
  group('PagedController · onManualRefresh 抛错', () {
    test('回调抛错：loading 复位、记录 error、不调用 loader、保留旧 items', () async {
      int loaderCalls = 0;
      final PagedController<_Item> p = PagedController<_Item>(
        pageSize: 2,
        keyOf: (_Item e) => e.id,
        onManualRefresh: () async => throw StateError('invalidate failed'),
        loader: (int page) async {
          loaderCalls++;
          return page == 1
              ? <_Item>[const _Item('a'), const _Item('b')]
              : <_Item>[const _Item('c')];
        },
      );

      await p.loadMore();
      expect(p.items.map((_Item e) => e.id).toList(), <String>['a', 'b']);
      expect(loaderCalls, 1);

      await p.refresh();

      expect(p.loading, isFalse,
          reason: 'onManualRefresh 抛错后 loading 必须复位，否则后续刷新全被挡');
      expect(p.error, isNotNull);
      expect(loaderCalls, 1, reason: '缓存失效失败就不该继续请求');
      expect(p.items.map((_Item e) => e.id).toList(), <String>['a', 'b'],
          reason: '刷新失败不能清空已展示的旧数据');
    });

    test('回调抛错后，下一次刷新仍能成功并替换 items', () async {
      bool fail = true;
      int page1Calls = 0;
      final PagedController<_Item> p = PagedController<_Item>(
        pageSize: 2,
        keyOf: (_Item e) => e.id,
        onManualRefresh: () async {
          if (fail) {
            throw StateError('invalidate failed');
          }
        },
        loader: (int page) async {
          if (page == 2) {
            return <_Item>[];
          }
          page1Calls++;
          if (fail) {
            return <_Item>[const _Item('a'), const _Item('b')];
          }
          return <_Item>[const _Item('x'), const _Item('y')];
        },
      );

      await p.loadMore();
      expect(p.items.map((_Item e) => e.id).toList(), <String>['a', 'b']);

      await p.refresh();
      expect(p.loading, isFalse);
      expect(p.error, isNotNull);
      expect(p.items.map((_Item e) => e.id).toList(), <String>['a', 'b']);

      fail = false;
      await p.refresh();

      expect(p.loading, isFalse);
      expect(p.error, isNull, reason: '成功刷新应清掉上一次的错误');
      expect(p.items.map((_Item e) => e.id).toList(), <String>['x', 'y'],
          reason: '刷新成功后才用第一页替换旧数据');
      expect(page1Calls, 2);
    });

    test('等待回调期间 loading 已置位，并发 loadMore 被挡', () async {
      final Completer<void> gate = Completer<void>();
      int loaderCalls = 0;
      final PagedController<_Item> p = PagedController<_Item>(
        pageSize: 2,
        onManualRefresh: () => gate.future,
        loader: (int page) async {
          loaderCalls++;
          return <_Item>[const _Item('a'), const _Item('b')];
        },
      );

      await p.loadMore();
      expect(loaderCalls, 1);

      final Future<void> pending = p.refresh();
      expect(p.loading, isTrue,
          reason: 'loading 必须在 await onManualRefresh 之前置位');

      // 等待回调期间并发 loadMore：必须被 loading 挡住，不得进入同一代。
      await p.loadMore();
      expect(loaderCalls, 1);

      gate.complete();
      await pending;

      expect(p.loading, isFalse);
      expect(loaderCalls, 2);
      expect(p.error, isNull);
    });
  });

  group('PagedController · 刷新失败保留旧 items', () {
    test('loader 抛错：旧 items 原样保留、loading 复位、error 有值', () async {
      bool fail = false;
      final PagedController<_Item> p = PagedController<_Item>(
        pageSize: 2,
        keyOf: (_Item e) => e.id,
        loader: (int page) async {
          if (fail) {
            throw StateError('network down');
          }
          return page == 1
              ? <_Item>[const _Item('a'), const _Item('b')]
              : <_Item>[const _Item('c')];
        },
      );

      await p.loadMore();
      await p.loadMore();
      expect(p.items.map((_Item e) => e.id).toList(), <String>['a', 'b', 'c']);
      expect(p.done, isTrue);

      fail = true;
      await p.refresh();

      expect(p.loading, isFalse);
      expect(p.error, isNotNull);
      expect(p.items.map((_Item e) => e.id).toList(), <String>['a', 'b', 'c'],
          reason: '刷新失败保留旧 items，不能整页变空');
    });

    test('刷新失败后再刷新成功：按第一页重建', () async {
      bool fail = false;
      final PagedController<_Item> p = PagedController<_Item>(
        pageSize: 2,
        keyOf: (_Item e) => e.id,
        loader: (int page) async {
          if (fail) {
            throw StateError('network down');
          }
          return page == 1
              ? <_Item>[const _Item('a'), const _Item('b')]
              : <_Item>[const _Item('c')];
        },
      );

      await p.loadMore();
      await p.loadMore();

      fail = true;
      await p.refresh();
      expect(p.error, isNotNull);
      expect(p.items.length, 3);

      fail = false;
      await p.refresh();

      expect(p.error, isNull);
      expect(p.loading, isFalse);
      expect(p.items.map((_Item e) => e.id).toList(), <String>['a', 'b']);
    });
  });
}
