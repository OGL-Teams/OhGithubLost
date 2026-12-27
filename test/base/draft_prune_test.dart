/// L1 底座 · `DraftStore` 条数/TTL 清理（审计 b2a：此前无任何清理）。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:ohgithublost/base/disk/disk_store.dart';
import 'package:ohgithublost/base/disk/disk_types.dart';
import 'package:ohgithublost/base/disk/draft/disk_draft.dart';
import 'package:ohgithublost/kernel/diagnostics.dart';

const CacheScope _scopeA = CacheScope(
  schemaVersion: 1,
  accountId: 'acctA',
  repo: 'owner/repo',
  branch: 'main',
);

const CacheScope _scopeB = CacheScope(
  schemaVersion: 1,
  accountId: 'acctB',
  repo: 'owner/repo',
  branch: 'main',
);

CacheKey _k(CacheScope scope, String path) =>
    CacheKey(scope: scope, path: path);

void main() {
  group('DraftStore.prune', () {
    test('单账号超量时保留最新 maxDraftsPerAccount 条', () async {
      final DraftStore store = DraftStore(
        store: InMemoryKv(),
        diagnostics: KernelDiagnostics(),
      );
      final int total = DraftStore.maxDraftsPerAccount + 5;
      for (int i = 0; i < total; i++) {
        await store.save(_k(_scopeA, 'f$i.dart'), 'v$i');
      }
      final List<DraftRecord> left = await store.all();
      expect(left.length, DraftStore.maxDraftsPerAccount);
      // 最旧的 5 条被淘汰，最新的仍在。
      final Set<String> paths = left.map((DraftRecord r) => r.key.path).toSet();
      expect(paths.contains('f0.dart'), isFalse);
      expect(paths.contains('f4.dart'), isFalse);
      expect(paths.contains('f5.dart'), isTrue);
    });

    test('按账号分别限额：A 满了不影响 B', () async {
      final DraftStore store = DraftStore(
        store: InMemoryKv(),
        diagnostics: KernelDiagnostics(),
      );
      for (int i = 0; i < 3; i++) {
        await store.save(_k(_scopeB, 'b$i.dart'), 'b$i');
      }
      for (int i = 0; i < DraftStore.maxDraftsPerAccount + 2; i++) {
        await store.save(_k(_scopeA, 'f$i.dart'), 'v$i');
      }
      final List<DraftRecord> left = await store.all();
      final int aCount = left
          .where((DraftRecord r) => r.key.scope.accountId == 'acctA')
          .length;
      final int bCount = left
          .where((DraftRecord r) => r.key.scope.accountId == 'acctB')
          .length;
      expect(aCount, DraftStore.maxDraftsPerAccount);
      expect(bCount, 3);
    });

    test('过期草稿被删除（updatedAt 早于 maxDraftAge）', () async {
      final DraftStore store = DraftStore(
        store: InMemoryKv(),
        diagnostics: KernelDiagnostics(),
      );
      await store.save(_k(_scopeA, 'old.dart'), 'old');
      await store.save(_k(_scopeA, 'new.dart'), 'new');
      final DateTime future = DateTime.now()
          .add(DraftStore.maxDraftAge)
          .add(const Duration(days: 1));
      // 用 prune 的 now 参数把「当前时间」推进到 maxDraftAge 之后：全部过期。
      final int removed = await store.prune(now: future);
      expect(removed, 2);
      expect(await store.all(), isEmpty);
    });

    test('prune 幂等且无草稿时返回 0', () async {
      final DraftStore store = DraftStore(
        store: InMemoryKv(),
        diagnostics: KernelDiagnostics(),
      );
      expect(await store.prune(), 0);
      await store.save(_k(_scopeA, 'a.dart'), 'a');
      expect(await store.prune(), 0);
      expect(await store.prune(), 0);
      expect((await store.all()).length, 1);
    });
  });
}
